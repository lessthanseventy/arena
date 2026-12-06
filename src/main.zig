const std = @import("std");
const build_options = @import("build_options");
const layout = @import("layout.zig");
const color = @import("color.zig");
const draw = @import("draw.zig");
const keys = @import("keys.zig");
const control = @import("control.zig");
const tmux_sync = @import("tmux_sync.zig");
const update = @import("update.zig");
const snap = @import("snapshot.zig");
const queues = @import("queues.zig");
const menard_feed = @import("menard_feed.zig");
const Theme = @import("theme.zig").Theme;
const Roles = @import("theme.zig").Roles;
const App = @import("app.zig").App;
const plan_ctl = @import("plan_ctl.zig");
const posix = std.posix;
const picture = @import("picture.zig");
const Diff = @import("diff.zig").Diff;
const parts = @import("parts.zig");
const Writer = std.Io.Writer;

const spin_frame_ms = 100;
const spin_turn_ms = 6000;
/// The least time between two whole frames: a window pouring out text is drawn at this rate,
/// not once for every read of it.
const frame_ms = 8;
const theme_check_ms = 1000;
/// How often tmux is asked what its windows are up to, for their marks.
const list_ms = 2000;
/// The longest the loop sleeps. A resize sets a flag from its signal, and is seen at the next
/// wake: poll, unlike ppoll, is on every system arena builds for, and is not cut short by one.
const idle_ms = 100;

var winch = std.atomic.Value(bool).init(true);

fn onWinch(_: posix.SIG) callconv(.c) void {
    winch.store(true, .release);
}

const tty_restore = "\x1b[>4;0m\x1b[>0s\x1b[?2004l\x1b[?1004l\x1b[?1006l\x1b[?1003l\x1b]22;default\x1b\\\x1b[0m\x1b[?25h\x1b[?1049l";

/// The terminal as it was, set once arena has taken it over: what a panic gives back, as a clean
/// quit does, so a crash leaves no mouse reports typed into the shell.
var saved_tty: ?posix.termios = null;

pub const panic = std.debug.FullPanic(panicRestoring);

/// stderr is arena's screen: a library's log line (ghostty-vt's unimplemented modes) would be drawn
/// over it, so logs go to a file. Tests keep std's logger, which fails a test on an unexpected error.
pub const std_options: std.Options = if (@import("builtin").is_test) .{} else .{ .logFn = @import("logfile.zig").log };

/// Where a stack trace looks for debug info kept apart from a binary: not debuginfod's cache,
/// whose empty file for a library it found nothing for makes std's trace panic in mmap.
pub fn std_options_elf_debug_info_search_paths(exe_path: []const u8) std.debug.ElfFile.DebugInfoSearchPaths {
    return .{
        .debuginfod_client = null,
        .global_debug = &.{"/usr/lib/debug"},
        .exe_dir = std.fs.path.dirname(exe_path) orelse ".",
    };
}

fn panicRestoring(msg: []const u8, first_trace_addr: ?usize) noreturn {
    if (saved_tty) |saved| {
        saved_tty = null;
        _ = posix.system.write(posix.STDOUT_FILENO, tty_restore, tty_restore.len);
        posix.tcsetattr(posix.STDIN_FILENO, .FLUSH, saved) catch {};
    }
    std.debug.defaultPanic(msg, first_trace_addr);
}

/// A signal that ends arena gives the terminal back first, as a quit does: left raw with mouse
/// reports on, the shell under it is unusable.
fn onEnd(sig: posix.SIG) callconv(.c) void {
    if (saved_tty) |saved| {
        saved_tty = null;
        _ = posix.system.write(posix.STDOUT_FILENO, tty_restore, tty_restore.len);
        posix.tcsetattr(posix.STDIN_FILENO, .FLUSH, saved) catch {};
    }
    posix.system.exit(128 + @as(u8, @intCast(@backingInt(sig))));
}

fn winsize() ?posix.winsize {
    var ws: posix.winsize = undefined;
    if (posix.system.ioctl(posix.STDOUT_FILENO, posix.T.IOCGWINSZ, @intFromPtr(&ws)) != 0) return null;
    if (ws.col == 0 or ws.row == 0) return null;
    return ws;
}

/// The machine palette, read again whenever its file changes, so a theme switch reaches a
/// running arena. The terminal is asked for its colours again then too.
const ThemeFile = struct {
    path: ?[]u8,
    text: []u8 = &.{},
    /// The terminal may take the new theme after the file changes: it is asked once more.
    ask_again: bool = false,
    /// The file as last read, none when it changed while being read: a file with the same
    /// stamp is not read again.
    stamp: ?update.Stamp = null,

    fn check(file: *ThemeFile, app: *App, tty: std.Io.File) !void {
        const path = file.path orelse return;
        if (file.ask_again) try tty.writeStreamingAll(app.io, color.Palette.query);
        file.ask_again = false;
        const stamp = update.Stamp.of(app.io, path);
        if (stamp) |now| if (file.stamp) |was| if (now.eql(was)) return;
        const text = std.Io.Dir.cwd().readFileAlloc(app.io, path, app.gpa, .limited(1 << 16)) catch return;
        file.stamp = update.Stamp.settled(stamp, update.Stamp.of(app.io, path));
        if (std.mem.eql(u8, text, file.text)) return app.gpa.free(text);
        app.gpa.free(file.text);
        file.text = text;
        app.theme = Theme.parse(text);
        app.roles = Roles.parse(text);
        app.dirty = true;
        file.ask_again = true;
        try tty.writeStreamingAll(app.io, color.Palette.query);
    }

    fn deinit(file: *ThemeFile, app: *App) void {
        app.gpa.free(file.text);
        if (file.path) |path| app.gpa.free(path);
    }
};

/// babylon's board, read again with the theme, and handed to arena when it changed.
/// Where babylon writes its board: the runtime dir, or beside its database where there is none (the Mac).
/// The human's offset from UTC in seconds, from `date +%z` (`-0700`); 0 when it is not read.
fn utcOffset(gpa: std.mem.Allocator, io: std.Io) i64 {
    const out = std.process.run(gpa, io, .{ .argv = &.{ "date", "+%z" } }) catch return 0;
    defer gpa.free(out.stdout);
    defer gpa.free(out.stderr);
    const z = std.mem.trim(u8, out.stdout, " \n");
    if (z.len != 5 or (z[0] != '+' and z[0] != '-')) return 0;
    const h = std.fmt.parseInt(i64, z[1..3], 10) catch return 0;
    const m = std.fmt.parseInt(i64, z[3..5], 10) catch return 0;
    const secs = h * 3600 + m * 60;
    return if (z[0] == '-') -secs else secs;
}

fn boardPath(gpa: std.mem.Allocator, env: *const std.process.Environ.Map) !?[]u8 {
    if (env.get("XDG_RUNTIME_DIR")) |dir| return try std.fs.path.join(gpa, &.{ dir, "babylon/board.json" });
    if (env.get("XDG_STATE_HOME")) |dir| return try std.fs.path.join(gpa, &.{ dir, "babylon/board.json" });
    if (env.get("HOME")) |home| return try std.fs.path.join(gpa, &.{ home, ".local/state/babylon/board.json" });
    return null;
}

test boardPath {
    const gpa = std.testing.allocator;
    var env: std.process.Environ.Map = .init(gpa);
    defer env.deinit();
    try std.testing.expectEqual(null, try boardPath(gpa, &env));
    try env.put("HOME", "/Users/a");
    const mac = (try boardPath(gpa, &env)).?;
    defer gpa.free(mac);
    try std.testing.expectEqualStrings("/Users/a/.local/state/babylon/board.json", mac);
    try env.put("XDG_RUNTIME_DIR", "/run/user/1000");
    const linux = (try boardPath(gpa, &env)).?;
    defer gpa.free(linux);
    try std.testing.expectEqualStrings("/run/user/1000/babylon/board.json", linux);
}

/// The folder babylon keeps its repos in, by babylon's own rule.
fn projectsPath(gpa: std.mem.Allocator, env: *const std.process.Environ.Map) !?[]u8 {
    if (env.get("BABYLON_PROJECTS")) |dir| return try gpa.dupe(u8, std.mem.trimEnd(u8, dir, "/"));
    if (env.get("HOME")) |home| return try std.fs.path.join(gpa, &.{ home, "projects" });
    return null;
}

test projectsPath {
    const gpa = std.testing.allocator;
    var env: std.process.Environ.Map = .init(gpa);
    defer env.deinit();
    try std.testing.expectEqual(null, try projectsPath(gpa, &env));
    try env.put("HOME", "/home/a");
    const home = (try projectsPath(gpa, &env)).?;
    defer gpa.free(home);
    try std.testing.expectEqualStrings("/home/a/projects", home);
    try env.put("BABYLON_PROJECTS", "/srv/code/");
    const set = (try projectsPath(gpa, &env)).?;
    defer gpa.free(set);
    try std.testing.expectEqualStrings("/srv/code", set);
}

/// Whether babylon's port, the loopback one its CLI calls, refuses a connection: its server is
/// down or restarting. Its board file is rewritten only when its bytes change, so the file's age
/// says nothing of it.
fn babylonRefuses(io: std.Io, port: u16) bool {
    const address: std.Io.net.IpAddress = .{ .ip4 = .loopback(port) };
    const stream = address.connect(io, .{ .mode = .stream }) catch |err| return err == error.ConnectionRefused;
    stream.close(io);
    return false;
}

/// Where reports are saved: beside the state babylon keeps, under arena's name.
fn reportsPath(gpa: std.mem.Allocator, env: *const std.process.Environ.Map) !?[]u8 {
    if (env.get("XDG_STATE_HOME")) |dir| return try std.fs.path.join(gpa, &.{ dir, "arena/reports" });
    if (env.get("HOME")) |home| return try std.fs.path.join(gpa, &.{ home, ".local/state/arena/reports" });
    return null;
}

const BoardFile = struct {
    path: ?[]u8,
    text: ?[]u8 = null,
    /// The file could not be read when last looked at.
    unread: bool = false,
    /// The file as last read, none when it changed while being read: a file with the same
    /// stamp is not read again.
    stamp: ?update.Stamp = null,

    fn check(file: *BoardFile, app: *App) !void {
        const path = file.path orelse return;
        const stamp = update.Stamp.of(app.io, path);
        if (stamp) |now| if (file.stamp) |was| if (now.eql(was) and !file.unread) return;
        const text = std.Io.Dir.cwd().readFileAlloc(app.io, path, app.gpa, .limited(1 << 26)) catch |err| switch (err) {
            error.FileNotFound => null,
            else => {
                file.unread = true;
                return if (app.board != null) plan_ctl.boardKept(app, "didn't read", err) else {};
            },
        };
        file.stamp = update.Stamp.settled(stamp, update.Stamp.of(app.io, path));
        if (file.unread) {
            file.unread = false;
            plan_ctl.boardBack(app);
        }
        const same = if (text) |now| (if (file.text) |was| std.mem.eql(u8, now, was) else false) else file.text == null;
        if (same) {
            if (text) |now| app.gpa.free(now);
            return;
        }
        if (file.text) |was| app.gpa.free(was);
        file.text = text;
        try plan_ctl.setBoard(app, text);
    }

    /// Writes the `rev` of the board just drawn to `drawn` beside the board, once per rev, for
    /// babylon to read; a board with no `rev` writes nothing.
    fn noteDrawn(app: *App, last: *?i64) void {
        const rev = (app.board orelse return).rev orelse return;
        if (last.* == rev) return;
        const dir_path = app.board_dir orelse return;
        var dir = std.Io.Dir.cwd().openDir(app.io, dir_path, .{}) catch return;
        defer dir.close(app.io);
        var buf: [24]u8 = undefined;
        const text = std.fmt.bufPrint(&buf, "{d}", .{rev}) catch return;
        dir.writeFile(app.io, .{ .sub_path = "drawn.tmp", .data = text }) catch return;
        dir.rename("drawn.tmp", dir, "drawn", app.io) catch return;
        last.* = rev;
    }

    /// The detail of the card the board shows, once babylon has written it beside the board.
    /// Each detail asked for is taken in, the open card's read: none is left beside the board,
    /// whichever way its box closed, one written after it closed too.
    fn checkDetail(file: *BoardFile, app: *App) void {
        _ = file;
        const open: ?u32 = if (app.home) |view| (if (view.repos and view.detail == null) app.repos_req else if (view.item_open or app.diffShown()) 0 else view.detail) else null;
        var i: usize = 0;
        while (i < app.detail_asked.items.len) {
            const id = app.detail_asked.items[i];
            var buf: [std.fs.max_path_bytes]u8 = undefined;
            const path = app.detailPath(id, &buf) orelse return;
            if (id == open) readDetail(app, path);
            if (std.Io.Dir.cwd().deleteFile(app.io, path)) {
                _ = app.detail_asked.orderedRemove(i);
            } else |_| i += 1;
        }
        i = 0;
        while (i < app.repos_asked.items.len) {
            const id = app.repos_asked.items[i].id;
            var buf: [std.fs.max_path_bytes]u8 = undefined;
            const path = app.detailPath(id, &buf) orelse return;
            if (id == open and !app.repos_asked.items[i].dropped) readDetail(app, path);
            if (std.Io.Dir.cwd().deleteFile(app.io, path)) {
                _ = app.repos_asked.orderedRemove(i);
            } else |_| i += 1;
        }
    }

    /// Deletes the detail files of runs that are no longer running, and no other's.
    fn sweep(app: *App) void {
        const dir_path = app.board_dir orelse return;
        var dir = std.Io.Dir.cwd().openDir(app.io, dir_path, .{ .iterate = true }) catch return;
        defer dir.close(app.io);
        var it = dir.iterate();
        while (it.next(app.io) catch null) |entry| {
            if (!std.mem.startsWith(u8, entry.name, "detail-")) continue;
            const owner = std.mem.sliceTo(entry.name["detail-".len..], '-');
            const pid = std.fmt.parseInt(u32, owner, 10) catch 0;
            if (pid != 0 and running(app, pid)) continue;
            dir.deleteFile(app.io, entry.name) catch {};
        }
    }

    fn running(app: *App, pid: u32) bool {
        var buf: [32]u8 = undefined;
        const proc = std.fmt.bufPrint(&buf, "/proc/{d}", .{pid}) catch return false;
        std.Io.Dir.cwd().access(app.io, proc, .{}) catch return false;
        return true;
    }

    /// The words of the right side's ticket, once babylon has written them beside the board.
    fn checkSide(app: *App) void {
        if (app.side_of == 0) return;
        var buf: [std.fs.max_path_bytes]u8 = undefined;
        const path = app.sidePath(app.side_of, &buf) orelse return;
        const text = std.Io.Dir.cwd().readFileAlloc(app.io, path, app.gpa, .limited(1 << 20)) catch return;
        defer app.gpa.free(text);
        std.Io.Dir.cwd().deleteFile(app.io, path) catch {};
        app.side.clearRetainingCapacity();
        @import("text.zig").appendClean(&app.side, app.gpa, text) catch return app.side.clearRetainingCapacity();
        @import("text.zig").dropBlockers(app.gpa, &app.side) catch return app.side.clearRetainingCapacity();
        @import("draw_tabs.zig").commentsFirst(app.gpa, &app.side) catch {};
        app.dirty = true;
    }

    /// The review pane's `babylon show` answers, once the shell has written them beside the board.
    fn checkReview(app: *App) void {
        if (app.review.asked_n == 0) return;
        var buf: [std.fs.max_path_bytes]u8 = undefined;
        const path = app.reviewPath(&buf) orelse return;
        const text = std.Io.Dir.cwd().readFileAlloc(app.io, path, app.gpa, .limited(8 << 20)) catch return;
        defer app.gpa.free(text);
        std.Io.Dir.cwd().deleteFile(app.io, path) catch {};
        const loaded = @import("review.zig").parse(app.gpa, text, app.review.want_stack) orelse return;
        app.review.deinit();
        app.review.loaded = loaded;
        app.dirty = true;
    }

    fn readDetail(app: *App, path: []const u8) void {
        const text = std.Io.Dir.cwd().readFileAlloc(app.io, path, app.gpa, .limited(1 << 20)) catch return;
        defer app.gpa.free(text);
        var clean: std.ArrayList(u8) = .empty;
        @import("text.zig").appendClean(&clean, app.gpa, text) catch {
            clean.deinit(app.gpa);
            return;
        };
        if (app.home) |view| if (!view.gate and !view.item_open and !view.repos) if (view.detail) |id| {
            const text_mod = @import("text.zig");
            if (text_mod.detailTicket(clean.items) == id) {
                text_mod.dropBlockers(app.gpa, &clean) catch {};
                var tight: std.ArrayList(u8) = .empty;
                const epic = if (app.cardById(id)) |card| card.isEpic() else false;
                if (text_mod.appendTicket(&tight, app.gpa, clean.items, epic)) {
                    clean.deinit(app.gpa);
                    clean = tight;
                } else |_| tight.deinit(app.gpa);
            }
        };
        if (std.mem.eql(u8, clean.items, app.detail.items)) return clean.deinit(app.gpa);
        app.logLine("read detail: {d} bytes, was {d}", .{ clean.items.len, app.detail.items.len });
        app.detail.deinit(app.gpa);
        app.detail = clean;
        app.dirty = true;
    }

    fn deinit(file: *BoardFile, app: *App) void {
        for (app.detail_asked.items) |id| {
            var buf: [std.fs.max_path_bytes]u8 = undefined;
            if (app.detailPath(id, &buf)) |path| std.Io.Dir.cwd().deleteFile(app.io, path) catch {};
        }
        for (app.repos_asked.items) |ask| {
            var buf: [std.fs.max_path_bytes]u8 = undefined;
            if (app.detailPath(ask.id, &buf)) |path| std.Io.Dir.cwd().deleteFile(app.io, path) catch {};
        }
        if (file.text) |was| app.gpa.free(was);
        if (file.path) |path| app.gpa.free(path);
    }
};

/// babylon's refusals of what the feed ran, written beside its board, taken in for the feed to say.
fn checkRefusals(app: *App) !void {
    try app.checkPoll();
    @import("win_repos.zig").polled(app);
    @import("actions.zig").polled(app);
    if (!refusalsWaiting(app)) return;
    try takeRefusal(app, "report");
    const b = if (app.board) |*b| b else return;
    for (b.needsYou()) |need| try takeRefusal(app, need.id);
    try takeRefusal(app, "settings");
    for (b.next()) |item| {
        var id: [24]u8 = undefined;
        try takeRefusal(app, std.fmt.bufPrint(&id, "next:{d}", .{item.ticket}) catch continue);
    }
    if (app.home) |view| if (view.detail) |open| {
        var id: [24]u8 = undefined;
        try takeRefusal(app, std.fmt.bufPrint(&id, "close:{d}", .{open}) catch unreachable);
        try takeRefusal(app, std.fmt.bufPrint(&id, "reopen:{d}", .{open}) catch unreachable);
    };
    for (b.decidedFor()) |done| {
        var id: [24]u8 = undefined;
        try takeRefusal(app, @import("win_decided.zig").refusalId(&id, done.ask));
    }
    try takeRefusal(app, "start");
    try takeRefusal(app, "move");
    try takeRefusal(app, "sent");
    try takeRefusal(app, "goal");
}

/// Whether any refusal file lies beside the board: one directory scan instead of an open for each item that could have one.
fn refusalsWaiting(app: *App) bool {
    const dir_path = app.board_dir orelse return false;
    var dir = std.Io.Dir.cwd().openDir(app.io, dir_path, .{ .iterate = true }) catch return false;
    defer dir.close(app.io);
    var it = dir.iterate();
    while (it.next(app.io) catch null) |entry| {
        if (std.mem.startsWith(u8, entry.name, "refused-")) return true;
    }
    return false;
}

/// The machine's 1-minute load from the kernel, redrawn only when it crosses its cores.
fn readLoad(app: *App) void {
    const text = std.Io.Dir.cwd().readFileAlloc(app.io, "/proc/loadavg", app.gpa, .limited(128)) catch return;
    defer app.gpa.free(text);
    const cores: u32 = @intCast(std.Thread.getCpuCount() catch 1);
    const load = queues.parseLoad(text, cores) orelse return;
    const was = if (app.load) |l| l.over() else null;
    app.load = load;
    if (was != load.over()) app.dirty = true;
}

fn takeRefusal(app: *App, id: []const u8) !void {
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const path = app.refusalPath(id, &buf) orelse return;
    const text = std.Io.Dir.cwd().readFileAlloc(app.io, path, app.gpa, .limited(1 << 12)) catch return;
    defer app.gpa.free(text);
    std.Io.Dir.cwd().deleteFile(app.io, path) catch {};
    if (std.mem.eql(u8, id, "start")) return app.startAnswered(text);
    if (std.mem.eql(u8, id, "report")) return app.reportAnswered(text);
    if (std.mem.eql(u8, id, "goal")) return plan_ctl.goalAnswered(app, text);
    if (std.mem.eql(u8, id, "sent")) return app.sentRefused(text);
    if (std.mem.eql(u8, id, "move")) {
        var said: [256]u8 = undefined;
        return app.reportAnswered(std.fmt.bufPrint(&said, "no {s}", .{text}) catch "no babylon refused the move");
    }
    try app.refuse(id, text);
}

pub fn main(init: std.process.Init) !void {
    const exe: ?[:0]u8 = std.process.executablePathAlloc(init.io, init.gpa) catch null;
    defer if (exe) |path| init.gpa.free(path);
    while (true) switch (try run(init, exe)) {
        .shown => return,
        .none => {
            try std.Io.File.stderr().writeStreamingAll(init.io, "arena: tmux gave no session to show\n");
            std.process.exit(1);
        },
        .update => try replaceSelf(init, exe.?),
    };
}

/// Runs the build now at `exe` in this process's place, with the arguments it was given. The
/// new one starts its own watch from what it is, so one install is one restart. A build that
/// will not start is left where it is: this one runs on from the view it kept, and watches for
/// the next.
fn replaceSelf(init: std.process.Init, exe: []const u8) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const argv = try init.arena.allocator().dupe([]const u8, args);
    argv[0] = exe;
    if (update.starts(init, exe)) std.process.replace(init.io, .{ .argv = argv }) catch {};
    update.kept_out = true;
}

fn hasSession(init: std.process.Init, tmux: []const []const u8, target: ?[]const u8) !bool {
    var argv: std.ArrayList([]const u8) = .empty;
    defer argv.deinit(init.gpa);
    try argv.appendSlice(init.gpa, tmux);
    try argv.append(init.gpa, "has-session");
    if (target) |t| try argv.appendSlice(init.gpa, &.{ "-t", t });
    const has = try std.process.run(init.gpa, init.io, .{ .argv = argv.items });
    init.gpa.free(has.stdout);
    init.gpa.free(has.stderr);
    return has.term.success();
}

/// The server option each arena adds its client's name to: a control-mode client not named
/// there, as iTerm's, is no arena. Each arena that attaches leaves there only the names of
/// clients still on the server.
const clients_option = "@arena_clients";
const live_clients = "#{L:#{?#{m:* #{client_name} *,#{" ++ clients_option ++ "}}, #{client_name} ,}}";

const usage =
    \\usage: arena [-L socket] [session]
    \\       arena --version
    \\       arena [-L socket] plan <ticket>          the plan with its pick on that ticket
    \\       arena [-L socket] board <ticket>         the same: board is its old name
    \\       arena [-L socket] planning [ticket]      the Want tab, with its pick on that ticket
    \\       arena [-L socket] show <%pane|#ticket>   that pane, or the Claude holding that ticket, in front
    \\       arena [-L socket] show --project <name>  the plan narrowed to that project
    \\       arena [-L socket] inbox                  home, with what needs you
    \\       arena [-L socket] claudes                home, with what is in flight listed
    \\       arena [-L socket] landing                home, with each repo's landing queue
    \\       arena snapshot want|making|made|machine|needs [--width N] [--height M]
    \\                                                that screen as text, from babylon's board
    \\
    \\plan, board, planning, show, inbox, claudes and landing tell the arena that is running; with none,
    \\plan and planning start one, and show, inbox, claudes and landing exit 3.
    \\
;

/// The exit status of `arena show`, `arena inbox` and `arena claudes` when no arena is running: the caller opens one.
const no_arena = 3;

/// Whether `target` names a pane (`%290`) or a ticket (`#324`).
fn showTarget(target: []const u8) bool {
    return target.len > 1 and (target[0] == '%' or target[0] == '#') and ticketId(target[1..]) != null;
}

/// Whether `arg` is one of arena's verbs, which are reserved: never a session's name.
fn isVerb(arg: []const u8) bool {
    return std.mem.eql(u8, arg, "plan") or std.mem.eql(u8, arg, "board") or std.mem.eql(u8, arg, "planning") or std.mem.eql(u8, arg, "show") or std.mem.eql(u8, arg, "inbox") or std.mem.eql(u8, arg, "claudes") or std.mem.eql(u8, arg, "landing");
}

/// Whether `verb` is given what it takes as its next argument, `next` (null at the end).
fn verbArgOk(verb: []const u8, next: ?[]const u8) bool {
    if (std.mem.eql(u8, verb, "inbox") or std.mem.eql(u8, verb, "claudes") or std.mem.eql(u8, verb, "landing")) return next == null;
    if (std.mem.eql(u8, verb, "planning")) return next == null or ticketId(next.?) != null;
    const arg = next orelse return false;
    if (std.mem.eql(u8, verb, "plan") or std.mem.eql(u8, verb, "board")) return ticketId(arg) != null;
    return showTarget(arg);
}

test "the repos view reads only its latest git request, whichever answer arrives last" {
    const io = std.testing.io;
    const dir = "arena-test-detail-1287";
    const cwd = std.Io.Dir.cwd();
    try cwd.createDirPath(io, dir);
    defer cwd.deleteTree(io, dir) catch {};
    const sent = try cwd.createFile(io, dir ++ "/tmux", .{ .read = true });
    defer sent.close(io);
    var app: App = .{ .gpa = std.testing.allocator, .io = io, .tmux_in = sent, .board_dir = dir };
    defer app.detail.deinit(std.testing.allocator);
    defer app.repos_asked.deinit(std.testing.allocator);
    app.home = .{ .repos = true };
    app.repos_req = 0x8000_0002;
    try app.repos_asked.appendSlice(std.testing.allocator, &.{ .{ .id = 0x8000_0001, .repo = 1 }, .{ .id = 0x8000_0002, .repo = 2 } });
    var file: BoardFile = undefined;

    var name: [std.fs.max_path_bytes]u8 = undefined;
    try cwd.writeFile(io, .{ .sub_path = app.detailPath(0x8000_0002, &name).?, .data = "second repo's commits\n" });
    file.checkDetail(&app);
    try std.testing.expectEqualStrings("second repo's commits\n", app.detail.items);

    try cwd.writeFile(io, .{ .sub_path = app.detailPath(0x8000_0001, &name).?, .data = "first repo's commits\n" });
    file.checkDetail(&app);
    try std.testing.expectEqualStrings("second repo's commits\n", app.detail.items);
    try std.testing.expectEqual(@as(usize, 0), app.repos_asked.items.len);
}

test "two asks for one ticket's detail write to part files of their own" {
    const io = std.testing.io;
    const dir = "arena-test-detail-2658";
    const cwd = std.Io.Dir.cwd();
    try cwd.createDirPath(io, dir);
    defer cwd.deleteTree(io, dir) catch {};
    const sent = try cwd.createFile(io, dir ++ "/tmux", .{ .read = true });
    defer sent.close(io);
    var app: App = .{ .gpa = std.testing.allocator, .io = io, .tmux_in = sent, .board_dir = dir };
    defer app.detail.deinit(std.testing.allocator);
    defer app.detail_asked.deinit(std.testing.allocator);
    defer app.pending.deinit(std.testing.allocator);
    app.home = .{};
    try std.testing.expect(try app.openDetail(7));
    try std.testing.expect(try app.openDetail(7));

    const text = try cwd.readFileAlloc(io, dir ++ "/tmux", std.testing.allocator, .limited(1 << 16));
    defer std.testing.allocator.free(text);
    var lines = std.mem.splitScalar(u8, text, '\n');
    const first = lines.next().?;
    const second = lines.next().?;
    var path: [std.fs.max_path_bytes]u8 = undefined;
    const target = app.detailPath(7, &path).?;
    var want: [std.fs.max_path_bytes]u8 = undefined;
    try std.testing.expect(std.mem.indexOf(u8, first, try std.fmt.bufPrint(&want, "'{s}.1.part'", .{target})) != null);
    try std.testing.expect(std.mem.indexOf(u8, second, try std.fmt.bufPrint(&want, "'{s}.2.part'", .{target})) != null);
    try std.testing.expect(std.mem.indexOf(u8, second, try std.fmt.bufPrint(&want, "'{s}.1.part'", .{target})) == null);
}

test "a board read and drawn leaves its rev in drawn, written once, and a board with no rev leaves none" {
    const io = std.testing.io;
    const dir = "arena-test-drawn-3449";
    const cwd = std.Io.Dir.cwd();
    try cwd.createDirPath(io, dir);
    defer cwd.deleteTree(io, dir) catch {};
    var app: App = .{ .gpa = std.testing.allocator, .io = io, .tmux_in = undefined, .board_dir = dir };
    var last: ?i64 = null;

    app.board = try @import("board.zig").Board.parse(std.testing.allocator, "{\"tickets\":[]}");
    BoardFile.noteDrawn(&app, &last);
    try std.testing.expectError(error.FileNotFound, cwd.access(io, dir ++ "/drawn", .{}));
    app.board.?.deinit();

    app.board = try @import("board.zig").Board.parse(std.testing.allocator, "{\"rev\":1700,\"tickets\":[]}");
    defer app.board.?.deinit();
    BoardFile.noteDrawn(&app, &last);
    const text = try cwd.readFileAlloc(io, dir ++ "/drawn", std.testing.allocator, .limited(64));
    defer std.testing.allocator.free(text);
    try std.testing.expectEqualStrings("1700", text);
    try std.testing.expectEqual(@as(?i64, 1700), last);

    try cwd.deleteFile(io, dir ++ "/drawn");
    BoardFile.noteDrawn(&app, &last);
    try std.testing.expectError(error.FileNotFound, cwd.access(io, dir ++ "/drawn", .{}));
}

test "a refusal is looked for only when a refused file lies beside the board" {
    const io = std.testing.io;
    const dir = "arena-test-refusals-1577";
    const cwd = std.Io.Dir.cwd();
    try cwd.createDirPath(io, dir);
    defer cwd.deleteTree(io, dir) catch {};
    var app: App = .{ .gpa = std.testing.allocator, .io = io, .tmux_in = undefined, .board_dir = dir };
    try cwd.writeFile(io, .{ .sub_path = dir ++ "/board.json", .data = "{}" });
    try std.testing.expect(!refusalsWaiting(&app));
    try cwd.writeFile(io, .{ .sub_path = dir ++ "/refused-start", .data = "no" });
    try std.testing.expect(refusalsWaiting(&app));
}

test "a key sent after tmux has gone ends the session instead of failing" {
    const io = std.testing.io;
    var fds: [2]i32 = undefined;
    try std.testing.expectEqual(@as(usize, 0), std.os.linux.pipe2(&fds, .{ .CLOEXEC = true }));
    const reader: std.Io.File = .{ .handle = fds[0], .flags = .{ .nonblocking = false } };
    const writer: std.Io.File = .{ .handle = fds[1], .flags = .{ .nonblocking = false } };
    defer writer.close(io);
    reader.close(io);
    var app: App = .{ .gpa = std.testing.allocator, .io = io, .tmux_in = writer };
    defer app.pending.deinit(std.testing.allocator);
    try app.send(.ignore, "send-keys x", .{});
    try std.testing.expect(app.ended);
    try std.testing.expectEqual(@as(usize, 0), app.pending.items.len);
}

test "a tmux that has stopped reading does not stop a send, and takes what was kept once it reads again" {
    var fds: [2]i32 = undefined;
    try std.testing.expectEqual(@as(usize, 0), std.os.linux.pipe2(&fds, .{ .CLOEXEC = true, .NONBLOCK = true }));
    const io = std.testing.io;
    const reader: std.Io.File = .{ .handle = fds[0], .flags = .{ .nonblocking = true } };
    const writer: std.Io.File = .{ .handle = fds[1], .flags = .{ .nonblocking = true } };
    defer reader.close(io);
    defer writer.close(io);
    var app: App = .{ .gpa = std.testing.allocator, .io = io, .tmux_in = writer };
    defer app.pending.deinit(std.testing.allocator);
    defer app.to_tmux.deinit(std.testing.allocator);
    // a pipe holds 64K: far more than that is sent with nobody reading
    for (0..4000) |n| try app.send(.ignore, "send-keys -t %1 a-line-of-keys-{d:0>8}", .{n});
    try std.testing.expectEqual(@as(usize, 4000), app.pending.items.len);
    try std.testing.expect(app.to_tmux.items.len > 0);
    try std.testing.expect(!app.ended);

    var got: std.ArrayList(u8) = .empty;
    defer got.deinit(std.testing.allocator);
    var buf: [65536]u8 = undefined;
    while (true) {
        const rc = std.os.linux.read(fds[0], &buf, buf.len);
        if (std.os.linux.errno(rc) == .AGAIN) {
            if (app.to_tmux.items.len == 0) break;
            try app.drain();
            continue;
        }
        try got.appendSlice(std.testing.allocator, buf[0..rc]);
        try app.drain();
    }
    try std.testing.expectEqual(@as(usize, 4000), std.mem.count(u8, got.items, "\n"));
    try std.testing.expect(std.mem.endsWith(u8, got.items, "a-line-of-keys-00003999\n"));
    try std.testing.expect(std.mem.startsWith(u8, got.items, "send-keys -t %1 a-line-of-keys-00000000\n"));
}

test "forty quick repo picks leave one file per repo, and a ticket's pending detail still arrives" {
    const io = std.testing.io;
    const dir = "arena-test-detail-1292";
    const cwd = std.Io.Dir.cwd();
    try cwd.createDirPath(io, dir);
    defer cwd.deleteTree(io, dir) catch {};
    const sent = try cwd.createFile(io, dir ++ "/tmux", .{ .read = true });
    defer sent.close(io);
    var app: App = .{ .gpa = std.testing.allocator, .io = io, .tmux_in = sent, .board_dir = dir, .projects_dir = "/srv/code" };
    defer app.detail.deinit(std.testing.allocator);
    defer app.detail_asked.deinit(std.testing.allocator);
    defer app.repos_asked.deinit(std.testing.allocator);
    defer app.pending.deinit(std.testing.allocator);
    app.home = .{ .detail = 7 };
    try app.detail_asked.append(std.testing.allocator, 7);
    const win_repos = @import("win_repos.zig");
    for (0..40) |i| {
        const repo = if (i % 2 == 0) "arena" else "babylon";
        try win_repos.runGit(&app, repo, "log");
        var buf: [std.fs.max_path_bytes]u8 = undefined;
        try cwd.writeFile(io, .{ .sub_path = app.detailPath(app.repos_req, &buf).?, .data = "x\n" });
    }
    try std.testing.expectEqual(@as(usize, 2), app.repos_asked.items.len);
    var files: usize = 0;
    var d = try cwd.openDir(io, dir, .{ .iterate = true });
    defer d.close(io);
    var it = d.iterate();
    while (try it.next(io)) |entry| files += @intFromBool(std.mem.startsWith(u8, entry.name, "detail-"));
    try std.testing.expectEqual(@as(usize, 2), files);

    var seven: [std.fs.max_path_bytes]u8 = undefined;
    try cwd.writeFile(io, .{ .sub_path = app.detailPath(7, &seven).?, .data = "ticket seven\n" });
    var file: BoardFile = undefined;
    file.checkDetail(&app);
    try std.testing.expectEqualStrings("ticket seven\n", app.detail.items);

    BoardFile.sweep(&app);
    files = 0;
    var d2 = try cwd.openDir(io, dir, .{ .iterate = true });
    defer d2.close(io);
    var it2 = d2.iterate();
    while (try it2.next(io)) |entry| files += @intFromBool(std.mem.startsWith(u8, entry.name, "detail-"));
    try std.testing.expectEqual(@as(usize, 0), files);
}

test "repo answers that land after all forty picks leave no file behind" {
    const io = std.testing.io;
    const dir = "arena-test-detail-1293a";
    const cwd = std.Io.Dir.cwd();
    try cwd.createDirPath(io, dir);
    defer cwd.deleteTree(io, dir) catch {};
    const sent = try cwd.createFile(io, dir ++ "/tmux", .{ .read = true });
    defer sent.close(io);
    var app: App = .{ .gpa = std.testing.allocator, .io = io, .tmux_in = sent, .board_dir = dir, .projects_dir = "/srv/code" };
    defer app.detail.deinit(std.testing.allocator);
    defer app.repos_asked.deinit(std.testing.allocator);
    defer app.pending.deinit(std.testing.allocator);
    app.home = .{ .repos = true };
    const win_repos = @import("win_repos.zig");
    var ids: [40]u32 = undefined;
    for (&ids, 0..) |*id, i| {
        try win_repos.runGit(&app, if (i % 2 == 0) "arena" else "babylon", "log");
        id.* = app.repos_req;
    }
    for (ids) |id| {
        var buf: [std.fs.max_path_bytes]u8 = undefined;
        try cwd.writeFile(io, .{ .sub_path = app.detailPath(id, &buf).?, .data = "late\n" });
    }
    var file: BoardFile = undefined;
    file.checkDetail(&app);
    try std.testing.expectEqual(@as(usize, 0), app.repos_asked.items.len);
    var files: usize = 0;
    var d = try cwd.openDir(io, dir, .{ .iterate = true });
    defer d.close(io);
    var it = d.iterate();
    while (try it.next(io)) |entry| files += @intFromBool(std.mem.startsWith(u8, entry.name, "detail-"));
    try std.testing.expectEqual(@as(usize, 0), files);
}

test "a sweep deletes the detail files of a pid no longer running, never a running one's" {
    const io = std.testing.io;
    const dir = "arena-test-detail-1293b";
    const cwd = std.Io.Dir.cwd();
    try cwd.createDirPath(io, dir);
    defer cwd.deleteTree(io, dir) catch {};
    const sent = try cwd.createFile(io, dir ++ "/tmux", .{ .read = true });
    defer sent.close(io);
    var app: App = .{ .gpa = std.testing.allocator, .io = io, .tmux_in = sent, .board_dir = dir, .projects_dir = "/srv/code" };
    var live: [64]u8 = undefined;
    const live_name = try std.fmt.bufPrint(&live, dir ++ "/detail-{d}-5.txt", .{std.posix.system.getpid()});
    try cwd.writeFile(io, .{ .sub_path = live_name, .data = "mine\n" });
    try cwd.writeFile(io, .{ .sub_path = dir ++ "/detail-2147483646-5.txt", .data = "dead\n" });
    try cwd.writeFile(io, .{ .sub_path = dir ++ "/detail-2147483646-5.txt.part", .data = "dead\n" });
    BoardFile.sweep(&app);
    try cwd.access(io, live_name, .{});
    try std.testing.expectError(error.FileNotFound, cwd.access(io, dir ++ "/detail-2147483646-5.txt", .{}));
    try std.testing.expectError(error.FileNotFound, cwd.access(io, dir ++ "/detail-2147483646-5.txt.part", .{}));
}

test showTarget {
    try std.testing.expect(showTarget("%290"));
    try std.testing.expect(showTarget("#324"));
    try std.testing.expect(!showTarget("#"));
    try std.testing.expect(!showTarget("%"));
    try std.testing.expect(!showTarget("324"));
    try std.testing.expect(!showTarget("#x"));
    try std.testing.expect(!showTarget("#-1"));
}

test isVerb {
    try std.testing.expect(isVerb("plan"));
    try std.testing.expect(isVerb("board"));
    try std.testing.expect(isVerb("planning"));
    try std.testing.expect(isVerb("show"));
    try std.testing.expect(isVerb("inbox"));
    try std.testing.expect(isVerb("claudes"));
    try std.testing.expect(!isVerb("-h"));
    try std.testing.expect(!isVerb("work"));
}

test verbArgOk {
    try std.testing.expect(verbArgOk("inbox", null));
    try std.testing.expect(!verbArgOk("inbox", "foo"));
    try std.testing.expect(verbArgOk("claudes", null));
    try std.testing.expect(!verbArgOk("claudes", "foo"));
    try std.testing.expect(verbArgOk("planning", null));
    try std.testing.expect(verbArgOk("planning", "12"));
    try std.testing.expect(!verbArgOk("planning", "foo"));
    try std.testing.expect(verbArgOk("plan", "12"));
    try std.testing.expect(!verbArgOk("plan", null));
    try std.testing.expect(verbArgOk("board", "12"));
    try std.testing.expect(!verbArgOk("board", "foo"));
    try std.testing.expect(!verbArgOk("board", null));
    try std.testing.expect(verbArgOk("show", "#12"));
    try std.testing.expect(verbArgOk("show", "%290"));
    try std.testing.expect(!verbArgOk("show", "foo"));
    try std.testing.expect(!verbArgOk("show", null));
}

/// Has every arena on the server take `message`, and says whether one was told.
fn tell(init: std.process.Init, tmux: []const []const u8, message: []const u8) !bool {
    const gpa = init.gpa;
    var argv: std.ArrayList([]const u8) = .empty;
    defer argv.deinit(gpa);
    try argv.appendSlice(gpa, tmux);
    const arenas = "#{&&:#{client_control_mode},#{m:* #{client_name} *,#{" ++ clients_option ++ "}}}";
    try argv.appendSlice(gpa, &.{ "list-clients", "-F", "#{client_name}", "-f", arenas });
    const clients = try std.process.run(gpa, init.io, .{ .argv = argv.items });
    defer gpa.free(clients.stdout);
    defer gpa.free(clients.stderr);
    if (!clients.term.success()) return false;
    // display-message runs its text through strftime: a pane's % would be taken for a conversion
    const escaped = try std.mem.replaceOwned(u8, gpa, message, "%", "%%");
    defer gpa.free(escaped);
    var told = false;
    var lines = std.mem.tokenizeScalar(u8, clients.stdout, '\n');
    while (lines.next()) |client| {
        argv.items.len = tmux.len;
        try argv.appendSlice(gpa, &.{ "display-message", "-c", client, escaped });
        const said = try std.process.run(gpa, init.io, .{ .argv = argv.items });
        gpa.free(said.stdout);
        gpa.free(said.stderr);
        told = told or said.term.success();
    }
    return told;
}

const Ended = enum { shown, none, update };

/// Runs until the user leaves or tmux has no session left, or a new build is installed: `none`
/// when no session was ever shown.
fn run(init: std.process.Init, exe: ?[]const u8) !Ended {
    const gpa = init.gpa;
    const io = init.io;

    var argv: std.ArrayList([]const u8) = .empty;
    defer argv.deinit(gpa);
    try argv.append(gpa, "tmux");
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len > 1 and std.mem.eql(u8, args[1], "snapshot")) {
        try snapshot(init, args[2..]);
        return .shown;
    }
    var session: ?[]const u8 = null;
    var card: ?u32 = null;
    var planning = false;
    var door: ?[]const u8 = null;
    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        if (std.mem.eql(u8, args[i], "-h") or std.mem.eql(u8, args[i], "--help")) {
            try std.Io.File.stdout().writeStreamingAll(io, usage);
            return .shown;
        } else if (std.mem.eql(u8, args[i], "--version")) {
            try std.Io.File.stdout().writeStreamingAll(io, "arena " ++ build_options.commit ++ "\n");
            return .shown;
        } else if (std.mem.eql(u8, args[i], "-L") and i + 1 < args.len) {
            try argv.appendSlice(gpa, &.{ "-L", args[i + 1] });
            i += 1;
        } else if (isVerb(args[i])) {
            const next: ?[]const u8 = if (i + 1 < args.len) args[i + 1] else null;
            if (std.mem.eql(u8, args[i], "show") and next != null and std.mem.eql(u8, next.?, "--project") and i + 2 < args.len) {
                door = try std.fmt.allocPrint(init.arena.allocator(), control.project_message ++ "{s}", .{args[i + 2]});
                i += 2;
                continue;
            }
            if (!verbArgOk(args[i], next)) {
                try std.Io.File.stderr().writeStreamingAll(io, usage);
                std.process.exit(2);
            }
            if (std.mem.eql(u8, args[i], "plan") or std.mem.eql(u8, args[i], "board")) {
                card = ticketId(next.?);
                i += 1;
            } else if (std.mem.eql(u8, args[i], "planning")) {
                planning = true;
                if (next) |n| {
                    card = ticketId(n);
                    i += 1;
                }
            } else if (std.mem.eql(u8, args[i], "show")) {
                door = try std.fmt.allocPrint(init.arena.allocator(), control.show_message ++ "{s}", .{next.?});
                i += 1;
            } else if (std.mem.eql(u8, args[i], "claudes")) {
                door = control.claudes_message;
            } else if (std.mem.eql(u8, args[i], "landing")) {
                door = control.landing_message;
            } else door = control.inbox_message;
        } else session = args[i];
    }
    if (door) |message| {
        if (try tell(init, argv.items, message)) return .shown;
        try std.Io.File.stderr().writeStreamingAll(io, "arena: none is running there\n");
        std.process.exit(no_arena);
    }
    if (planning) {
        const message = if (card) |id|
            try std.fmt.allocPrint(gpa, control.planning_message ++ " {d}", .{id})
        else
            try gpa.dupe(u8, control.planning_message);
        defer gpa.free(message);
        if (try tell(init, argv.items, message)) return .shown;
    } else if (card) |id| {
        const message = try std.fmt.allocPrint(gpa, control.card_message ++ "{d}", .{id});
        defer gpa.free(message);
        if (try tell(init, argv.items, message)) return .shown;
    }
    // A named session is attached or made. With no name, the most recent one, or a first one
    // when there is none: starting the server is what lets tmux's own restore bring sessions back.
    const tmux = try gpa.dupe([]const u8, argv.items);
    defer gpa.free(tmux);
    if (session) |name| {
        try argv.appendSlice(gpa, &.{ "-C", "new-session", "-A", "-s", name });
    } else {
        try argv.appendSlice(gpa, &.{ "-C", if (try hasSession(init, tmux, null)) "attach" else "new-session" });
    }

    const tty = std.Io.File.stdout();
    const saved = try posix.tcgetattr(posix.STDIN_FILENO);
    var raw = saved;
    raw.lflag.ECHO = false;
    raw.lflag.ICANON = false;
    raw.lflag.ISIG = false;
    raw.lflag.IEXTEN = false;
    raw.iflag.IXON = false;
    raw.iflag.ICRNL = false;
    raw.oflag.OPOST = false;
    raw.cc[@backingInt(posix.V.MIN)] = 1;
    raw.cc[@backingInt(posix.V.TIME)] = 0;
    try posix.tcsetattr(posix.STDIN_FILENO, .FLUSH, raw);
    defer posix.tcsetattr(posix.STDIN_FILENO, .FLUSH, saved) catch {};
    saved_tty = saved;
    // 1003: presses, releases and every move of the pointer, for its shape over what it can
    // take hold of; 1006: the SGR report format, which has no column limit; >1s: shift clicks
    // come here, not to the terminal's own selection
    try tty.writeStreamingAll(io, "\x1b[?1049h\x1b[?1003h\x1b[?1006h\x1b[?1004h\x1b[>1s");
    defer tty.writeStreamingAll(io, tty_restore) catch {};
    if (init.environ_map.get("ARENA_TEST_PANIC") != null) @panic("ARENA_TEST_PANIC");

    posix.sigaction(.WINCH, &.{ .handler = .{ .handler = onWinch }, .mask = posix.sigemptyset(), .flags = 0 }, null);
    for ([_]posix.SIG{ .TERM, .HUP }) |sig| posix.sigaction(sig, &.{ .handler = .{ .handler = onEnd }, .mask = posix.sigemptyset(), .flags = 0 }, null);

    // tmux ends a client whose session ends, as when the last shell in it exits. While there
    // are other sessions that is no reason to leave: arena attaches again, to the most recent.
    var shown = false;
    // with no session named, arena opens home
    var open: Open = if (planning) .{ .planning = card } else if (card) |id| .{ .card = id } else if (session == null) .home else .as_is;
    // an arena that replaced itself opens where the one before it left off, and says so once
    const arrival = update.arrive(init);
    if (arrival.kept) |was| open = .{ .kept = was };
    var told_of: ?update.Arrival = if (arrival.kept != null or arrival.ticket != null or update.kept_out) arrival else null;
    var watch: ?update.Watch = if (exe) |path| update.Watch.init(io, path) else null;
    var target_buf: [16]u8 = undefined;
    while (true) {
        var kept: ?App.Kept = null;
        const began = std.Io.Timestamp.now(io, .awake).toMilliseconds();
        const outcome = try attached(init, argv.items, tty, open, &kept, if (watch) |*w| w else null, told_of);
        told_of = null;
        switch (outcome) {
            .left => return .shown,
            .never => return if (shown) .shown else .none,
            .lost => {
                shown = true;
                // a server that drops each client at once is not attached to in a spin
                if (std.Io.Timestamp.now(io, .awake).toMilliseconds() - began < 1000) std.Io.sleep(io, .fromMilliseconds(250), .awake) catch {};
            },
            .update => {
                try update.save(init, kept);
                return .update;
            },
        }
        open = if (kept) |was| .{ .kept = was } else .as_is;
        if (!try hasSession(init, tmux, null)) return .shown;
        argv.items.len = tmux.len;
        try argv.appendSlice(gpa, &.{ "-C", "attach" });
        // home stays where the human was, not in the session tmux would pick
        if (kept) |was| if (was.view.back) |id| {
            const target = try std.fmt.bufPrint(&target_buf, "${d}", .{id});
            if (try hasSession(init, tmux, target)) try argv.appendSlice(gpa, &.{ "-t", target });
        };
    }
}

const snapshot_usage = "usage: arena snapshot want|making|made|machine|needs [--width N] [--height M]\n";

/// `arena snapshot`: one screen of home drawn from the board file, as text on stdout. It needs no
/// tmux and no running arena.
fn snapshot(init: std.process.Init, args: []const []const u8) !void {
    const gpa = init.gpa;
    const io = init.io;
    var screen: ?snap.Screen = null;
    var cols: u16 = 120;
    var rows: u16 = 40;
    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const dim: ?*u16 = if (std.mem.eql(u8, args[i], "--width")) &cols else if (std.mem.eql(u8, args[i], "--height")) &rows else null;
        if (dim) |at| {
            const given = if (i + 1 < args.len) std.fmt.parseInt(u16, args[i + 1], 10) catch 0 else 0;
            if (given == 0) return snapshotRefused(io, snapshot_usage);
            at.* = given;
            i += 1;
        } else if (screen == null) {
            screen = snap.parseScreen(args[i]) orelse return snapshotRefused(io, snapshot_usage);
        } else return snapshotRefused(io, snapshot_usage);
    }
    const path = try boardPath(gpa, init.environ_map) orelse return snapshotRefused(io, "arena snapshot: no home to find babylon's board in\n");
    defer gpa.free(path);
    const text = std.Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited(1 << 26)) catch |err| {
        var said: [512]u8 = undefined;
        return snapshotRefused(io, std.fmt.bufPrint(&said, "arena snapshot: cannot read {s}: {t}\n", .{ path, err }) catch "arena snapshot: cannot read the board\n");
    };
    defer gpa.free(text);
    const palette = if (init.environ_map.get("HOME")) |home| pal: {
        const file = try std.fs.path.join(gpa, &.{ home, ".config/ficciones/theme/palette.sh" });
        defer gpa.free(file);
        break :pal std.Io.Dir.cwd().readFileAlloc(io, file, gpa, .limited(1 << 16)) catch null;
    } else null;
    defer if (palette) |p| gpa.free(p);
    const shown = try snap.render(gpa, io, text, palette, screen orelse return snapshotRefused(io, snapshot_usage), cols, rows, std.Io.Timestamp.now(io, .real).toSeconds());
    defer gpa.free(shown);
    try std.Io.File.stdout().writeStreamingAll(io, shown);
}

fn snapshotRefused(io: std.Io, message: []const u8) noreturn {
    std.Io.File.stderr().writeStreamingAll(io, message) catch {};
    std.process.exit(2);
}

fn ticketId(arg: []const u8) ?u32 {
    return std.fmt.parseInt(u32, arg, 10) catch null;
}

const Outcome = enum { left, lost, never, update };

/// What a client opens once tmux's sessions are known: as tmux shows it, the board on a ticket,
/// home, or home as the client before it left it.
const Open = union(enum) { as_is, card: u32, planning: ?u32, home, kept: App.Kept };

/// One tmux client's life: until the user leaves (`left`) or tmux ends it, after showing a
/// session (`lost`) or before (`never`). With `card`, the board opens on that ticket once
/// tmux's sessions are known.
fn attached(init: std.process.Init, argv: []const []const u8, tty: std.Io.File, open: Open, kept: *?App.Kept, watch: ?*update.Watch, arrived: ?update.Arrival) !Outcome {
    const gpa = init.gpa;
    const io = init.io;
    var child = try std.process.spawn(io, .{ .argv = argv, .stdin = .pipe, .stdout = .pipe });
    defer _ = child.wait(io) catch {};
    defer if (child.stdin) |stdin| {
        stdin.close(io);
        child.stdin = null;
    };

    var app: App = .{ .gpa = gpa, .io = io, .tmux_in = child.stdin.? };
    defer app.deinit();
    const flags = std.os.linux.fcntl(child.stdin.?.handle, std.os.linux.F.GETFL, 0);
    _ = std.os.linux.fcntl(child.stdin.?.handle, std.os.linux.F.SETFL, flags | @as(u32, @bitCast(std.os.linux.O{ .NONBLOCK = true })));
    try app.send(.ignore, "set-option -saF " ++ clients_option ++ " ' #{{client_name}} '", .{});
    try app.send(.ignore, "set-option -sF " ++ clients_option ++ " '{s}'", .{live_clients});
    try app.send(.ignore, "set-option -g bell-action none", .{});
    app.utc_offset = utcOffset(gpa, init.io);
    app.motion = init.environ_map.get("ARENA_REDUCED_MOTION") == null;
    if (init.environ_map.get("ARENA_LOOK_MS")) |ms| app.look_after = std.fmt.parseInt(i64, ms, 10) catch app.look_after;
    if (init.environ_map.get("ARENA_UNDO_MS")) |ms| app.undo_ms = std.fmt.parseInt(i64, ms, 10) catch app.undo_ms;
    var theme_file: ThemeFile = .{
        .path = if (init.environ_map.get("HOME")) |home| try std.fs.path.join(gpa, &.{ home, ".config/ficciones/theme/palette.sh" }) else null,
    };
    defer theme_file.deinit(&app);
    var board_file: BoardFile = .{
        .path = try boardPath(gpa, init.environ_map),
    };
    defer board_file.deinit(&app);
    app.board_dir = if (board_file.path) |path| std.fs.path.dirname(path) else null;
    BoardFile.sweep(&app);
    const projects_dir = try projectsPath(gpa, init.environ_map);
    defer if (projects_dir) |dir| gpa.free(dir);
    app.projects_dir = projects_dir;
    const reports_dir = try reportsPath(gpa, init.environ_map);
    defer if (reports_dir) |dir| gpa.free(dir);
    app.reports_dir = reports_dir;
    const sessions_dir = if (init.environ_map.get("XDG_RUNTIME_DIR")) |dir| try std.fs.path.join(gpa, &.{ dir, "sessions" }) else null;
    defer if (sessions_dir) |dir| gpa.free(dir);
    app.sessions_dir = sessions_dir;
    winch.store(true, .release);
    try tty.writeStreamingAll(io, color.Palette.query);
    app.probe_seen = 0;
    try tty.writeStreamingAll(io, keys.size_probe);

    var fds = [_]posix.pollfd{
        .{ .fd = posix.STDIN_FILENO, .events = posix.POLL.IN, .revents = 0 },
        .{ .fd = child.stdout.?.handle, .events = posix.POLL.IN, .revents = 0 },
        .{ .fd = child.stdin.?.handle, .events = 0, .revents = 0 },
    };
    var typed: std.ArrayList(u8) = .empty;
    var held_at: i64 = 0;
    defer typed.deinit(gpa);
    var line: std.ArrayList(u8) = .empty;
    defer line.deinit(gpa);
    var frame: Writer.Allocating = .init(gpa);
    defer frame.deinit();
    var cells: Writer.Allocating = .init(gpa);
    defer cells.deinit();
    var shadow: Diff = .{ .gpa = gpa, .io = io };
    defer shadow.deinit();
    var buf: [65536]u8 = undefined;
    var last_spin: i64 = 0;
    var last_frame: i64 = 0;
    var drawn_rev: ?i64 = null;
    var theme_checked: i64 = -theme_check_ms;
    var listed_at: i64 = 0;
    const babylon_port: u16 = if (init.environ_map.get("BABYLON_PORT")) |p| std.fmt.parseInt(u16, p, 10) catch 4050 else 4050;
    var open_wanted = open;
    var typed_at: i64 = 0;
    if (arrived) |was| {
        const until = std.Io.Timestamp.now(io, .awake).toMilliseconds() + update.notice_ms;
        if (update.kept_out) try app.notUpdated(until) else try app.updated(was.ticket, until);
        update.kept_out = false;
    }

    var was_silent: ?i64 = null;
    var seen_detail: ?u32 = null;
    while (!app.quit) {
        const now = std.Io.Timestamp.now(io, .awake).toMilliseconds();
        app.now = now;
        const shown: ?u32 = if (app.home) |view| view.detail else null;
        if (shown != seen_detail) {
            if (now - typed_at > 2000) app.logLine("card {?d} -> {?d} with no input for {d} ms", .{ seen_detail, shown, now - typed_at });
            seen_detail = shown;
        }
        const silent = app.tmuxSilent();
        if (silent != was_silent) app.dirty = true;
        was_silent = silent;
        app.epoch = std.Io.Timestamp.now(io, .real).toSeconds();
        try app.insertSync();
        if (now - listed_at >= list_ms) {
            listed_at = now;
            app.want_list = true;
        }
        if (winch.swap(false, .acq_rel)) {
            // a resize can cut the terminal's screen and come back to the same size before a frame
            shadow.forget();
            if (winsize()) |ws| try app.resized(ws.col, ws.row, ws.xpixel / ws.col, ws.ypixel / ws.row);
        }
        try plan_ctl.askSide(&app);
        try plan_ctl.askReview(&app);
        BoardFile.checkReview(&app);
        picture.check(&app);
        BoardFile.checkSide(&app);
        if (now - theme_checked >= theme_check_ms) {
            theme_checked = now;
            try theme_file.check(&app, tty);
            try board_file.check(&app);
            board_file.checkDetail(&app);
            const refused = babylonRefuses(io, babylon_port);
            if (refused != app.babylon_down) {
                app.babylon_down = refused;
                app.want_list = true;
                app.dirty = true;
            }
            if (@rem(app.epoch, 2) == 0) try app.refreshGate();
            try checkRefusals(&app);
            readLoad(&app);
            if (app.sessions_dir) |dir| if (menard_feed.refresh(gpa, io, dir, &app.menard)) {
                app.dirty = true;
            };
            if (watch) |w| if (w.changed(io) and app.quiet() and typed.items.len == 0 and now - typed_at >= update.settle_ms) {
                kept.* = app.kept();
                return .update;
            };
        }
        if (app.report_until != 0 and now >= app.report_until) {
            app.report_until = 0;
            app.clearReportSaid();
        }
        // a refusal is written before its flight's done file: taken after a done file is seen, the item never shows its buttons between the two
        const in_air = app.flights_n > 0;
        app.landFlights();
        if (in_air) try checkRefusals(&app);
        if (app.want_list and !app.listing) try tmux_sync.requestList(&app);
        if (app.listed and open_wanted != .as_is) {
            switch (open_wanted) {
                .as_is => {},
                .card => |id| try plan_ctl.showPlan(&app, id),
                .planning => |id| try plan_ctl.showPlanning(&app, id),
                .home => try app.goHome(),
                .kept => |was| try app.restore(was),
            }
            open_wanted = .as_is;
        }

        if (app.yoff != 0) {
            app.yoff = layout.step(app.yoff, 0);
            app.dirty = true;
        }
        if (app.auto_armed_until != 0 and now >= app.auto_armed_until) {
            app.auto_armed_until = 0;
            app.dirty = true;
        }
        const strip = app.cur();
        if (strip) |s| if (s.placed and s.scroll != app.target(s)) {
            s.scroll = if (app.motion) layout.step(s.scroll, app.target(s)) else app.target(s);
            app.dirty = true;
        };
        const moving = app.yoff != 0 or (strip != null and strip.?.scroll != app.target(strip.?));

        const spins = app.motion and (app.theme != null or app.working() or parts.spun) and app.yoff == 0;
        const whole = app.dirty and now - last_frame >= frame_ms;
        const turn = spins and !app.dirty and now - last_spin >= spin_frame_ms;
        if (app.listed and (whole or turn)) {
            if (spins) {
                app.phase = @as(f32, @floatFromInt(@mod(now, spin_turn_ms))) / spin_turn_ms;
                last_spin = now;
            }
            // the menu lies over the border, so a border-only frame would cut through it
            const what: draw.What = if (whole or app.overlay() or app.look != null) .all else .focused_border;
            if (whole) last_frame = now;
            app.dirty = false;
            frame.clearRetainingCapacity();
            if (what == .all) app.pic_want = @splat(null);
            cells.clearRetainingCapacity();
            shadow.begin();
            errdefer parts.sized_tap = null;
            const cursor = try draw.screen(&app, &cells.writer, what);
            try frame.writer.writeAll("\x1b[?2026h\x1b[?25l\x1b[0m");
            try shadow.write(&frame.writer, cells.written(), app.term_w, app.view_h + 1);
            if (what == .all) try picture.sync(&app, &frame.writer);
            try draw.trailer(&app, &frame.writer, cursor);
            try frame.writer.writeAll("\x1b[?2026l");
            try tty.writeStreamingAll(io, frame.written());
            if (whole) app.flightsDrawn();
            if (what == .all) BoardFile.noteDrawn(&app, &drawn_rev);
        }
        if (app.listed and app.out.items.len > 0) app.dirty = true;

        const wait_ms: i64 = if (app.dirty)
            @max(1, frame_ms - (now - last_frame))
        else if (moving)
            16
        else if (spins)
            @max(1, spin_frame_ms - (now - last_spin))
        else
            idle_ms;
        const lone = keys.lone(typed.items);
        const pick_ms = try app.pickStep();
        fds[2].events = if (app.to_tmux.items.len > 0) posix.POLL.OUT else 0;
        _ = try posix.poll(&fds, @intCast(@min(wait_ms, idle_ms, @max(1, app.lookStep()), @max(1, pick_ms), @max(1, app.claudeStep()), if (lone) @as(i64, keys.lone_wait_ms) else idle_ms)));

        if (fds[2].revents & posix.POLL.OUT != 0) try app.drain();
        if (fds[0].revents & posix.POLL.IN != 0) {
            const n = try posix.read(posix.STDIN_FILENO, &buf);
            if (n == 0) return .left;
            typed_at = now;
            try typed.appendSlice(gpa, buf[0..n]);
            const held = try app.onInput(typed.items);
            std.mem.copyForwards(u8, typed.items[0..held], typed.items[typed.items.len - held ..]);
            typed.items.len = held;
            if (held > 0) held_at = std.Io.Timestamp.now(io, .awake).toMilliseconds();
        } else if (lone and std.Io.Timestamp.now(io, .awake).toMilliseconds() - held_at >= keys.lone_wait_ms) {
            try app.typedAlone(typed.items);
            typed.items.len = 0;
        }
        if (fds[1].revents & (posix.POLL.IN | posix.POLL.HUP) != 0) {
            const n = try posix.read(fds[1].fd, &buf);
            if (n == 0) {
                app.ended = true;
                break;
            }
            var rest: []const u8 = buf[0..n];
            while (std.mem.indexOfScalar(u8, rest, '\n')) |nl| {
                if (line.items.len < App.max_reply) try line.appendSlice(gpa, rest[0..nl]);
                // an Escape held to tell it from Alt was typed before what the command line says after it
                if (keys.lone(typed.items) and control.told(line.items)) {
                    try app.typedAlone(typed.items);
                    typed.items.len = 0;
                }
                try tmux_sync.onLine(&app, line.items);
                line.clearRetainingCapacity();
                rest = rest[nl + 1 ..];
            }
            if (line.items.len < App.max_reply) try line.appendSlice(gpa, rest);
        }
    }

    if (!app.ended) {
        tmux_sync.releaseOrch(&app, true) catch {};
        return .left;
    }
    kept.* = app.kept();
    return if (app.listed) .lost else .never;
}

test {
    _ = @import("logfile.zig");
    _ = @import("statusline.zig");
    _ = @import("app.zig");
    _ = @import("snapshot.zig");
    _ = @import("picture.zig");
    _ = @import("draw.zig");
    _ = @import("draw_plan.zig");
    _ = @import("menard_feed.zig");
    _ = @import("app_test.zig");
    _ = @import("draw_test.zig");
    _ = @import("control.zig");
    _ = @import("theme.zig");
    _ = @import("parts.zig");
    _ = @import("diff.zig");
    _ = @import("board.zig");
    _ = @import("feed.zig");
    _ = @import("win_settings.zig");
    _ = @import("plan.zig");
    _ = @import("keys.zig");
    _ = @import("grab.zig");
    _ = @import("ground.zig");
    _ = @import("menu.zig");
    _ = @import("pass.zig");
    _ = @import("report.zig");
    _ = @import("text.zig");
    _ = @import("update.zig");
    _ = @import("tabs.zig");
    _ = @import("win_repos.zig");
    _ = @import("win_modal.zig");
    _ = @import("win_session.zig");
    _ = @import("win_top.zig");
    _ = @import("win_move.zig");
    _ = @import("win_foot.zig");
    _ = @import("win_detail.zig");
    _ = @import("draw_tabs.zig");
    _ = @import("draw_making.zig");
    _ = @import("swarm.zig");
    _ = @import("draw_swarm.zig");
    _ = @import("making.zig");
    _ = @import("rollup.zig");
    _ = @import("made.zig");
    _ = @import("machine.zig");
    _ = @import("draw_machine.zig");
    _ = @import("keybar.zig");
    _ = @import("goal.zig");
    _ = @import("queues.zig");
    _ = @import("win_landing.zig");
    _ = @import("runcheck.zig");
    _ = color;
    _ = layout;
}
