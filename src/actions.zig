//! The Machine tab's actions: the machine's one-click actions (switch, update, restart the shell or
//! babylon, a failed unit's log), read from `machine-action list` and run by `machine-action run ID`,
//! the one list the shell's Hub reads too. A run's output is written beside the board and taken in
//! for the bottom pane; its exit code ends it.
const std = @import("std");
const app_mod = @import("app.zig");
const plan_ctl = @import("plan_ctl.zig");
const text_mod = @import("text.zig");
const App = app_mod.App;

pub const max = 12;
const tail_max = 1024;
/// How long a list that came back empty waits before it is asked for again, in milliseconds.
const relist_ms = 30_000;

pub const State = enum { idle, running, ok, failed };

pub const Action = struct {
    id_buf: [24]u8 = undefined,
    id_len: usize = 0,
    label_buf: [32]u8 = undefined,
    label_len: usize = 0,
    state: State = .idle,
    tail_buf: [tail_max]u8 = undefined,
    tail_len: usize = 0,

    pub fn id(a: *const Action) []const u8 {
        return a.id_buf[0..a.id_len];
    }

    pub fn label(a: *const Action) []const u8 {
        return a.label_buf[0..a.label_len];
    }

    /// What the run printed last, as much as is kept.
    pub fn tail(a: *const Action) []const u8 {
        return a.tail_buf[0..a.tail_len];
    }

    fn setTail(a: *Action, text: []const u8) void {
        var from = text.len -| tail_max;
        // a cut tail begins on a line, not inside one
        if (from > 0) from += (std.mem.indexOfScalar(u8, text[from..], '\n') orelse return a.setTail("")) + 1;
        a.tail_len = text.len - from;
        @memcpy(a.tail_buf[0..a.tail_len], text[from..]);
    }
};

pub const Set = struct {
    items: [max]Action = undefined,
    n: usize = 0,
    /// When the list was last asked for, in the app's milliseconds.
    asked_at: ?i64 = null,
    /// The action whose output the bottom pane shows, while the pick stays where it was.
    shown: ?usize = null,
    shown_pick: usize = 0,

    pub fn slice(s: *const Set) []const Action {
        return s.items[0..s.n];
    }

    /// The pane's run: the shown action, while the pick has not moved off the place it started from.
    pub fn showing(s: *const Set, pick: usize) ?*const Action {
        const i = s.shown orelse return null;
        if (s.shown_pick != pick or i >= s.n or s.items[i].state == .idle) return null;
        return &s.items[i];
    }
};

/// The key of the action `id`: a capital the plan has no use for (S U R B, E for the failed unit's errors); an action with no key is a row to click.
pub fn keyOf(id: []const u8) ?[]const u8 {
    const keys = [_][2][]const u8{
        .{ "switch", "S" }, .{ "update", "U" }, .{ "shell", "R" }, .{ "babylon", "B" }, .{ "failed", "E" },
    };
    for (keys) |pair| if (std.mem.eql(u8, pair[0], id)) return pair[1];
    return null;
}

/// Whether running action `id` restarts something, so it asks first.
fn restarts(id: []const u8) bool {
    for ([_][]const u8{ "switch", "update", "shell", "babylon" }) |name| if (std.mem.eql(u8, name, id)) return true;
    return false;
}

/// The place of the action `key` runs.
pub fn byKey(set: *const Set, key: []const u8) ?usize {
    for (set.slice(), 0..) |a, i| if (keyOf(a.id())) |k| if (std.mem.eql(u8, k, key)) return i;
    return null;
}

const Line = struct { id: []const u8, label: []const u8 = "" };

/// The actions of `text`, one JSON object a line, as `machine-action list` prints them. An id that
/// is not plain letters, digits, `_` and `-` is left out: it is put in a shell command.
pub fn parse(set: *Set, gpa: std.mem.Allocator, text: []const u8) void {
    set.n = 0;
    var lines = std.mem.tokenizeScalar(u8, text, '\n');
    while (lines.next()) |line| {
        if (set.n == max) return;
        const parsed = std.json.parseFromSlice(Line, gpa, line, .{ .ignore_unknown_fields = true }) catch continue;
        defer parsed.deinit();
        const id = parsed.value.id;
        if (id.len == 0 or id.len > 24 or !plainId(id)) continue;
        const a = &set.items[set.n];
        a.* = .{};
        a.id_len = id.len;
        @memcpy(a.id_buf[0..id.len], id);
        const label = text_mod.clip(if (parsed.value.label.len > 0) parsed.value.label else id, a.label_buf.len);
        a.label_len = label.len;
        @memcpy(a.label_buf[0..label.len], label);
        set.n += 1;
    }
}

fn plainId(id: []const u8) bool {
    for (id) |c| if (!std.ascii.isAlphanumeric(c) and c != '_' and c != '-') return false;
    return true;
}

fn path(app: *const App, buf: []u8, comptime kind: []const u8, id: []const u8) ?[]const u8 {
    const dir = app.board_dir orelse return null;
    return std.fmt.bufPrint(buf, "{s}/machine-" ++ kind ++ "{s}{s}", .{ dir, if (id.len > 0) "-" else "", id }) catch null;
}

/// Action `i` was pressed, by its key or a click: it runs, after asking when it restarts
/// something. One that is running says so.
pub fn press(app: *App, i: usize) !void {
    const a = &app.actions.items[i];
    if (a.state == .running) {
        var why: [96]u8 = undefined;
        return app.sentRefused(std.fmt.bufPrint(&why, "{s} is running", .{a.label()}) catch return);
    }
    if (restarts(a.id())) return plan_ctl.ask(app, .machine, @intCast(i));
    try start(app, i);
}

/// Runs action `i`: `machine-action run` in a job of tmux's, its output into a file beside the
/// board and, when it ends, its exit code into another.
pub fn start(app: *App, i: usize) !void {
    const a = &app.actions.items[i];
    var out_buf: [std.fs.max_path_bytes]u8 = undefined;
    var rc_buf: [std.fs.max_path_bytes]u8 = undefined;
    const out = path(app, &out_buf, "out", a.id()) orelse return;
    const rc = path(app, &rc_buf, "rc", a.id()) orelse return;
    std.Io.Dir.cwd().deleteFile(app.io, out) catch {};
    std.Io.Dir.cwd().deleteFile(app.io, rc) catch {};
    a.state = .running;
    a.tail_len = 0;
    app.actions.shown = i;
    app.actions.shown_pick = if (app.home) |view| view.plan_pick else 0;
    app.dirty = true;
    try app.send(.ignore, app_mod.silent("machine-action run {s} >'{s}' 2>&1; echo \\$? >'{s}.part'; mv '{s}.part' '{s}'"), .{ a.id(), out, rc, rc, rc });
}

/// Asks for the list while the tab is up and none is held, and takes in the file it was written
/// to; takes in the output of each run and the exit code that ends it.
pub fn polled(app: *App) void {
    const set = &app.actions;
    takeList(app);
    for (set.items[0..set.n]) |*a| if (a.state == .running) take(app, a);
}

fn takeList(app: *App) void {
    const set = &app.actions;
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const file = path(app, &buf, "actions", "") orelse return;
    if (std.Io.Dir.cwd().readFileAlloc(app.io, file, app.gpa, .limited(1 << 16))) |text| {
        defer app.gpa.free(text);
        std.Io.Dir.cwd().deleteFile(app.io, file) catch {};
        parse(set, app.gpa, text);
        app.dirty = true;
        return;
    } else |_| {}
    const home = app.home orelse return;
    if (home.tab != .machine or !plan_ctl.machineShown(app)) return;
    if (set.asked_at) |at| if (set.n > 0 or app.now - at < relist_ms) return;
    set.asked_at = app.now;
    app.send(.ignore, app_mod.silent("machine-action list >'{s}.part'; mv '{s}.part' '{s}'"), .{ file, file, file }) catch {};
}

fn take(app: *App, a: *Action) void {
    var rc_buf: [std.fs.max_path_bytes]u8 = undefined;
    var out_buf: [std.fs.max_path_bytes]u8 = undefined;
    const rc = path(app, &rc_buf, "rc", a.id()) orelse return;
    const out = path(app, &out_buf, "out", a.id()) orelse return;
    // the code first: the output read after it is whole
    const code: ?[]u8 = std.Io.Dir.cwd().readFileAlloc(app.io, rc, app.gpa, .limited(32)) catch null;
    defer if (code) |c| app.gpa.free(c);
    if (std.Io.Dir.cwd().readFileAlloc(app.io, out, app.gpa, .limited(1 << 16))) |text| {
        defer app.gpa.free(text);
        var clean: std.ArrayList(u8) = .empty;
        defer clean.deinit(app.gpa);
        text_mod.appendClean(&clean, app.gpa, text) catch return;
        const kept = std.mem.trimEnd(u8, clean.items, "\n ");
        if (!std.mem.eql(u8, kept, a.tail())) {
            a.setTail(kept);
            app.dirty = true;
        }
    } else |_| {}
    const done = code orelse return;
    std.Io.Dir.cwd().deleteFile(app.io, rc) catch {};
    const status = std.fmt.parseInt(u8, std.mem.trim(u8, done, " \n"), 10) catch 1;
    a.state = if (status == 0) .ok else .failed;
    app.dirty = true;
}

const list =
    \\{"id":"switch","label":"home:switch","does":"installs the checkout"}
    \\{"id":"bad id; rm","label":"nope","does":""}
    \\not json
    \\{"id":"failed","label":"failed unit's journal","does":"shows a log"}
    \\{"id":"hypr","label":"hypr:check","does":"loads the config"}
;

test "the list is read as it prints, an id that is no plain word is left out, and the keys come from the ids" {
    var set: Set = .{};
    parse(&set, std.testing.allocator, list);
    try std.testing.expectEqual(@as(usize, 3), set.n);
    try std.testing.expectEqualStrings("home:switch", set.items[0].label());
    try std.testing.expectEqual(@as(?usize, 1), byKey(&set, "E"));
    try std.testing.expectEqual(@as(?usize, 0), byKey(&set, "S"));
    try std.testing.expectEqual(@as(?usize, null), byKey(&set, "U"));
    try std.testing.expectEqual(@as(?[]const u8, null), keyOf("hypr"));
}

test "a tail keeps the last lines whole" {
    var a: Action = .{};
    var text: [3000]u8 = undefined;
    for (&text, 0..) |*c, i| c.* = if (i % 10 == 9) '\n' else 'x';
    a.setTail(&text);
    try std.testing.expect(a.tail().len <= tail_max);
    try std.testing.expect(a.tail()[0] == 'x');
    try std.testing.expectEqual(@as(usize, 1020), a.tail().len);
}
