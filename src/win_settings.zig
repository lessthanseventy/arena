const std = @import("std");
const vt = @import("ghostty-vt");
const bench = @import("parts.zig");
const app_mod = @import("app.zig");
const tickets = @import("board.zig");
const draw = @import("draw.zig");
const plan_ctl = @import("plan_ctl.zig");
const App = app_mod.App;
const Writer = std.Io.Writer;
const Pen = draw.Pen;
const cellCount = draw.cellCount;

pub const Kind = enum { key, repo, project };

/// One pickable row of the card. `name` is the setting's key, the repo's or the project's name.
pub const Row = struct {
    kind: Kind,
    name: []const u8,
    value: []const u8 = "",
    source: []const u8 = "",
    /// Of a project's row on all: its cap and hold. Of a repo's row: its cap.
    cap: []const u8 = "",
    hold: []const u8 = "",
    /// Of a repo's row: its model and where it came from.
    model: []const u8 = "",
    model_source: []const u8 = "",
    /// Of a key row: whether it is a switch, and whether `x` can put it back.
    switch_: bool = false,
    resettable: bool = false,
};

/// What the settings card shows for the scope picked: the keys of its layer, then the repos of the
/// project, or on all the projects. The text of the rows is in `text`.
pub const Card = struct {
    rows: [48]Row = undefined,
    n: usize = 0,
    keys: usize = 0,
    project: ?[]const u8 = null,
    repos: []const []const u8 = &.{},
    text: [4096]u8 = undefined,
    used: usize = 0,

    fn put(card: *Card, comptime fmt: []const u8, args: anytype) []const u8 {
        const out = std.fmt.bufPrint(card.text[card.used..], fmt, args) catch return "";
        card.used += out.len;
        return out;
    }

    fn add(card: *Card, row: Row) void {
        if (card.n == card.rows.len) return;
        card.rows[card.n] = row;
        card.n += 1;
    }

    fn word(card: *Card, v: std.json.Value) []const u8 {
        return switch (v) {
            .bool => |on| if (on) "on" else "off",
            .integer => |n| card.put("{d}", .{n}),
            .string => |s| s,
            .array => |a| card.list(a.items),
            else => "—",
        };
    }

    fn list(card: *Card, items: []const std.json.Value) []const u8 {
        for (items) |item| if (item != .string) return card.put("{d}", .{items.len});
        if (items.len == 0) return "0";
        const start = card.used;
        for (items, 0..) |item, i| _ = card.put("{s}{s}", .{ if (i == 0) "" else ",", item.string });
        return card.text[start..card.used];
    }
};

/// The words a source is shown as. babylon says `global`, `default`, `project NAME` or `repo NAME`;
/// `project_layer` is whether the card shown is a project's, where its own value is `set here`.
pub fn sourceWord(source: []const u8, project_layer: bool) []const u8 {
    const eql = std.mem.eql;
    const starts = std.mem.startsWith;
    if (starts(u8, source, "project ")) return if (project_layer) "set here" else "from project";
    if (starts(u8, source, "repo ")) return "set here";
    if (eql(u8, source, "global")) return "from global";
    if (eql(u8, source, "default")) return "default";
    return "";
}

fn onOff(on: bool) []const u8 {
    return if (on) "on" else "off";
}

const global_keys = [_][]const u8{ "auto", "cap", "gates", "queue_ahead", "runners", "hold", "pace", "lead", "model_orchestrator", "model_planner", "context_orchestrator", "context_planner", "context_builder", "compact_at_orchestrator" };

fn known(name: []const u8) bool {
    for (global_keys) |k| if (std.mem.eql(u8, k, name)) return true;
    return false;
}

/// The global keys `babylon set KEY inherit` takes back to their default; the others have no layer above.
fn resettableGlobal(name: []const u8) bool {
    for ([_][]const u8{ "compact_at_orchestrator", "model_orchestrator", "model_planner", "context_orchestrator", "context_planner", "context_builder" }) |k| if (std.mem.eql(u8, k, name)) return true;
    return false;
}

fn isSwitch(name: []const u8) bool {
    for ([_][]const u8{ "auto", "hold", "lead", "pace", "pause" }) |k| if (std.mem.eql(u8, k, name)) return true;
    return false;
}

/// One line on what a key does, shown under the card for the row picked.
pub fn meaning(name: []const u8) []const u8 {
    const pairs = [_][2][]const u8{
        .{ "auto", "start a Claude on each free ticket, from the top of next" },
        .{ "cap", "Claudes building at once" },
        .{ "repo cap", "the most Claudes building in this one repo" },
        .{ "gates", "checks run at once" },
        .{ "queue_ahead", "stop starting builds in a repo once this many wait for its gate" },
        .{ "runners", "nodes a gate may run on (a count here)" },
        .{ "hold", "keep the pipeline from landing anything" },
        .{ "pace", "hold back new work when the week's usage runs ahead of the clock; the 90% stop holds either way" },
        .{ "lead", "the orchestrator decides what it would ask you" },
        .{ "pause", "stop starting work; running tickets finish, then it is safe to stop" },
        .{ "model", "the model a ticket's Claude runs on" },
        .{ "model_orchestrator", "the orchestrator's model" },
        .{ "model_planner", "the planner's model" },
        .{ "context_orchestrator", "tokens of context the orchestrator works in; at most its model's window" },
        .{ "context_planner", "tokens of context a planner works in; at most its model's window" },
        .{ "context_builder", "tokens of context a builder works in; at most its model's window" },
        .{ "compact_at_orchestrator", "tokens at which the orchestrator is compacted" },
    };
    for (pairs) |p| if (std.mem.eql(u8, p[0], name)) return p[1];
    return "";
}

pub fn build(b: *const tickets.Board, project: ?usize) Card {
    var card: Card = .{};
    const state = b.autoState() orelse tickets.Auto{};
    if (project) |i| {
        const p = b.projects()[i];
        card.project = p.name;
        card.repos = p.repos;
        const set = p.settings orelse tickets.Project.Settings{};
        const keys = [_]struct { name: []const u8, s: ?tickets.Setting }{
            .{ .name = "auto", .s = set.auto },
            .{ .name = "cap", .s = set.cap },
            .{ .name = "hold", .s = set.hold },
            .{ .name = "model", .s = set.model },
            .{ .name = "lead", .s = set.lead },
        };
        for (keys) |k| {
            const s = k.s orelse tickets.Setting{};
            card.add(.{ .kind = .key, .name = k.name, .value = card.word(s.value), .source = sourceWord(s.source, true), .switch_ = isSwitch(k.name), .resettable = true });
        }
        card.keys = card.n;
        for (p.repos) |repo| {
            const own = if (p.repo_settings) |m| m.map.get(repo) else null;
            var row: Row = .{ .kind = .repo, .name = repo, .hold = "—" };
            if (own) |r| {
                if (r.cap) |s| {
                    row.cap = card.word(s.value);
                    row.source = sourceWord(s.source, false);
                }
                if (r.model) |s| {
                    row.model = card.word(s.value);
                    row.model_source = sourceWord(s.source, false);
                }
            } else if (state.repo_caps.map.get(repo)) |n| {
                row.cap = card.put("{d}", .{n});
                row.source = "set here";
            }
            if (row.cap.len == 0) row.cap = "—";
            if (row.model.len == 0) row.model = "—";
            row.value = row.cap;
            card.add(row);
        }
        return card;
    }
    if (b.globalSettings()) |g| {
        for (global_keys) |name| {
            const s = g.map.get(name) orelse continue;
            card.add(.{ .kind = .key, .name = name, .value = card.word(s.value), .source = sourceWord(s.source, false), .switch_ = isSwitch(name), .resettable = resettableGlobal(name) });
        }
        var it = g.map.iterator();
        while (it.next()) |e| {
            if (known(e.key_ptr.*)) continue;
            card.add(.{ .kind = .key, .name = e.key_ptr.*, .value = card.word(e.value_ptr.value), .source = sourceWord(e.value_ptr.source, false), .switch_ = isSwitch(e.key_ptr.*), .resettable = resettableGlobal(e.key_ptr.*) });
        }
    } else {
        card.add(.{ .kind = .key, .name = "auto", .value = onOff(state.on), .switch_ = true });
        card.add(.{ .kind = .key, .name = "cap", .value = card.put("{d}", .{state.cap}) });
        card.add(.{ .kind = .key, .name = "hold", .value = onOff(b.hold()), .switch_ = true });
    }
    card.add(.{ .kind = .key, .name = "pause", .value = onOff(b.pause().on), .switch_ = true });
    card.keys = card.n;
    for (b.projects()) |p| {
        const set = p.settings orelse tickets.Project.Settings{};
        const own = struct {
            fn of(s: ?tickets.Setting) ?tickets.Setting {
                const got = s orelse return null;
                return if (std.mem.startsWith(u8, got.source, "project ")) got else null;
            }
        }.of;
        const auto = if (own(set.auto)) |s| onOff(s.on()) else "inherit";
        const cap = if (own(set.cap)) |s| card.word(s.value) else "—";
        const hold = if (set.hold) |s| onOff(s.on()) else "off";
        card.add(.{ .kind = .project, .name = p.name, .value = auto, .cap = cap, .hold = hold });
    }
    return card;
}

/// The argv of `babylon set` for `key` of the layer `scope` names: a project's name, or `--repo`
/// with a repo's.
pub fn setArgv(out: *[7][]const u8, project: ?[]const u8, repo: ?[]const u8, key: []const u8, value: []const u8) []const []const u8 {
    var n: usize = 0;
    for ([_][]const u8{ "babylon", "set" }) |word| {
        out[n] = word;
        n += 1;
    }
    if (repo) |r| {
        out[n] = "--repo";
        out[n + 1] = r;
        n += 2;
    } else if (project) |p| {
        out[n] = "--project";
        out[n + 1] = p;
        n += 2;
    }
    out[n] = key;
    out[n + 1] = value;
    return out[0 .. n + 2];
}

pub const Line = struct { text: []const u8, pick: ?usize = null, tone: enum { plain, dim, head } = .plain };

pub const Lines = struct {
    items: [64]Line = undefined,
    n: usize = 0,
    text: [4096]u8 = undefined,
    used: usize = 0,

    fn add(ls: *Lines, line: Line) void {
        if (ls.n == ls.items.len) return;
        ls.items[ls.n] = line;
        ls.n += 1;
    }

    fn fmt(ls: *Lines, comptime f: []const u8, args: anytype) []const u8 {
        const out = std.fmt.bufPrint(ls.text[ls.used..], f, args) catch return "";
        ls.used += out.len;
        return out;
    }

    fn padded(ls: *Lines, s: []const u8, width: usize) []const u8 {
        const room = ls.text.len - ls.used;
        if (room < s.len + width) return s;
        const start = ls.used;
        @memcpy(ls.text[start..][0..s.len], s);
        var at = start + s.len;
        var cells = cellCount(s);
        while (cells < width and at < ls.text.len) : (cells += 1) {
            ls.text[at] = ' ';
            at += 1;
        }
        ls.used = at;
        return ls.text[start..at];
    }
};

const name_w = 14;
const value_w = 10;

/// The card as lines: its head, the keys, a blank, and the repos or projects. A picked row is
/// `pick` of the line it is on.
pub fn lines(card: *const Card, out: *Lines) void {
    if (card.project) |name| {
        out.add(.{ .text = out.fmt("{s} · {s}", .{ name, "its settings" }), .tone = .dim });
        out.add(.{ .text = "" });
        out.add(.{ .text = "project", .tone = .head });
    } else {
        out.add(.{ .text = "global · this machine", .tone = .dim });
        out.add(.{ .text = "" });
    }
    for (card.rows[0..card.keys], 0..) |row, i| {
        const gap = if (cellCount(row.value) >= value_w) " " else "";
        out.add(.{ .text = out.fmt("{s}{s}{s}{s}", .{ out.padded(row.name, name_w), out.padded(row.value, value_w), gap, row.source }), .pick = i });
    }
    if (card.n > card.keys) out.add(.{ .text = "" });
    if (card.project != null) {
        if (card.n > card.keys) out.add(.{ .text = out.fmt("{s}{s}{s}", .{ out.padded("repos", name_w), out.padded("cap", 20), "model" }), .tone = .head });
        for (card.rows[card.keys..card.n], card.keys..) |row, i| {
            const cap = out.padded(out.fmt("{s}  {s}", .{ row.cap, row.source }), 20);
            out.add(.{ .text = out.fmt("{s}{s}{s}  {s}", .{ out.padded(row.name, name_w), cap, row.model, row.model_source }), .pick = i });
        }
    } else if (card.n > card.keys) {
        out.add(.{ .text = out.fmt("{s}{s}{s}hold", .{ out.padded("projects", name_w), out.padded("auto", value_w), out.padded("cap", 6) }), .tone = .head });
        for (card.rows[card.keys..card.n], card.keys..) |row, i| {
            out.add(.{ .text = out.fmt("{s}{s}{s}{s}", .{ out.padded(row.name, name_w), out.padded(row.value, value_w), out.padded(row.cap, 6), row.hold }), .pick = i });
        }
    }
}

/// The row of the card at line `y` from the first line, if it is on one.
pub fn pickAt(card: *const Card, y: usize) ?usize {
    var out: Lines = .{};
    lines(card, &out);
    return if (y < out.n) out.items[y].pick else null;
}

/// The lines of the card and one more, under them, for what the row picked means.
pub fn lineCount(card: *const Card) usize {
    var out: Lines = .{};
    lines(card, &out);
    return out.n + 1;
}

/// The card over the board's middle: its lines, the row picked marked, and at the foot babylon's
/// refusal, else the keys.
pub fn paint(app: *const App, w: *Writer) !void {
    const rect = plan_ctl.settingsRect(app) orelse return;
    const view = app.home.?;
    const pick = view.settings_pick.?;
    const card = build(&app.board.?, plan_ctl.planProject(app));
    var out: Lines = .{};
    lines(&card, &out);
    const x0 = rect.x + 2;
    const foot = rect.y + rect.h - 1;
    const said = app.refusalOf("settings");
    const hint = if (card.project != null) " j k pick   ⏎ turn it   x inherit   m model   esc back " else " j k pick   ⏎ turn it   x default   ⏎ on a project opens its card   esc back ";
    const picked_row = if (card.n > 0) card.rows[@min(pick, card.n - 1)] else Row{ .kind = .key, .name = "" };
    const means = if (picked_row.kind == .repo) meaning("repo cap") else if (picked_row.kind == .key) meaning(picked_row.name) else "";
    const means_y = rect.y + 1 + @as(u16, @intCast(out.n));
    var title: [48]u8 = undefined;
    const heading_text = std.fmt.bufPrint(&title, "settings · {s}", .{card.project orelse "all"}) catch "settings";
    if (app.roles) |r| {
        try bench.window(w, r, rect.x, rect.y, rect.w - 1, rect.h + 1, heading_text, null, true);
        try bench.say(w, rect.x + rect.w - 5, rect.y, " × ", r.text, r.panel, true);
        for (out.items[0..out.n], 0..) |line, i| {
            const y = rect.y + 1 + @as(u16, @intCast(i));
            if (y >= foot) break;
            const picked = line.pick != null and line.pick.? == pick;
            if (picked) try bench.say(w, rect.x + 1, y, "▌", r.accent, r.panel, true);
            const fg = if (picked) r.text else if (line.tone == .plain) r.text else r.dim;
            try bench.say(w, x0, y, draw.clipMark(&cut_scratch, line.text, rect.w -| 5), fg, r.panel, picked or line.tone == .head);
        }
        if (means_y < foot) try bench.say(w, x0, means_y, draw.clipMark(&cut_scratch, means, rect.w -| 5), r.dim, r.panel, false);
        if (said) |text| {
            try bench.say(w, x0, foot, draw.clipMark(&cut_scratch, text, rect.w -| 5), r.failed, r.panel, true);
        } else if (cellCount(hint) < rect.w -| 4) try bench.say(w, x0, foot, hint, r.dim, r.panel, false);
        return;
    }
    const edge = draw.ink(app, "dim", 8);
    const dim = draw.ink(app, "dim", 8);
    const inner = rect.w -| 4;
    var pen: Pen = .{};
    try pen.set(w, edge, null);
    try w.print("\x1b[{d};{d}H╭─", .{ rect.y + 1, rect.x + 1 });
    try pen.set(w, draw.heading(app), null);
    try w.print(" {s} ", .{heading_text});
    try pen.set(w, edge, null);
    for (cellCount(heading_text) + 4..rect.w) |_| try w.writeAll("─");
    try w.writeAll("╮");
    var y: u16 = 1;
    while (y < rect.h - 1) : (y += 1) {
        var style: vt.Style = .{};
        var text: []const u8 = "";
        if (y - 1 < out.n) {
            const line = out.items[y - 1];
            if (line.tone != .plain) style = dim;
            if (line.pick != null and line.pick.? == pick) style.flags.bold = true;
            text = line.text;
        } else if (y - 1 == out.n) {
            style = dim;
            text = means;
        }
        try draw.boxLine(w, &pen, edge, style, rect.x, rect.y + y + 1, text, inner);
    }
    try pen.set(w, edge, null);
    try w.print("\x1b[{d};{d}H╰─", .{ rect.y + rect.h, rect.x + 1 });
    for (3..rect.w) |_| try w.writeAll("─");
    try w.writeAll("╯");
    const foot_text = if (said) |text| draw.clipMark(&cut_scratch, text, rect.w -| 5) else hint;
    if (cellCount(foot_text) + 3 < rect.w) {
        try pen.set(w, if (said != null) draw.ink(app, "emberdim", 1) else dim, null);
        try w.print("\x1b[{d};{d}H{s}", .{ rect.y + rect.h, rect.x + 3, foot_text });
    }
    try pen.set(w, .{}, null);
}

var cut_scratch: [512]u8 = undefined;

fn lineWith(out: *const Lines, parts: []const []const u8) bool {
    for (out.items[0..out.n]) |line| {
        var all = true;
        for (parts) |p| all = all and std.mem.indexOf(u8, line.text, p) != null;
        if (all) return true;
    }
    return false;
}

test "a project's card says where each value came from, in the words babylon's sources map to" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"auto":{"on":true,"cap":8},"projects":[
        \\{"name":"P","repos":["x"],"settings":{"auto":{"value":true,"source":"project P"},"cap":{"value":4,"source":"project P"},"hold":{"value":false,"source":"global"},"model":{"value":null,"source":"default"}},
        \\"repo_settings":{"x":{"cap":{"value":2,"source":"repo x"},"model":{"value":"sonnet","source":"project P"}}}}]}
    );
    defer b.deinit();
    const card = build(&b, 0);
    var out: Lines = .{};
    lines(&card, &out);
    try std.testing.expect(lineWith(&out, &.{ "cap", "4", "set here" }));
    try std.testing.expect(lineWith(&out, &.{ "hold", "off", "from global" }));
    try std.testing.expect(lineWith(&out, &.{ "model", "default" }));
    try std.testing.expect(lineWith(&out, &.{ "lead", "—" }));
    try std.testing.expect(lineWith(&out, &.{ "x", "2", "set here", "sonnet", "from project" }));
}

test "the global card reads babylon's settings, and `x` is for the keys that can go back" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"settings":{"auto":{"value":true,"source":"global"},"cap":{"value":8,"source":"global"},"context_builder":{"value":60000,"source":"default"}},"projects":[
        \\{"name":"A","repos":["a"],"settings":{"auto":{"value":false,"source":"project A"},"cap":{"value":3,"source":"project A"},"hold":{"value":true,"source":"project A"}}},
        \\{"name":"B","repos":["b"],"settings":{"auto":{"value":true,"source":"global"}}}]}
    );
    defer b.deinit();
    const card = build(&b, null);
    try std.testing.expectEqual(@as(usize, 6), card.n);
    try std.testing.expectEqualStrings("context_builder", card.rows[2].name);
    try std.testing.expect(card.rows[2].resettable);
    try std.testing.expect(!card.rows[0].resettable);
    try std.testing.expectEqualStrings("pause", card.rows[3].name);
    try std.testing.expect(!card.rows[3].resettable);
    try std.testing.expectEqualStrings("off", card.rows[4].value);
    try std.testing.expectEqualStrings("3", card.rows[4].cap);
    try std.testing.expectEqualStrings("on", card.rows[4].hold);
    try std.testing.expectEqualStrings("inherit", card.rows[5].value);
}

fn expectArgv(want: []const []const u8, got: []const []const u8) !void {
    try std.testing.expectEqual(want.len, got.len);
    for (want, got) |w, g| try std.testing.expectEqualStrings(w, g);
}

test "a set builds babylon's argv for each layer" {
    var buf: [7][]const u8 = undefined;
    const project = setArgv(&buf, "P", null, "auto", "off");
    try expectArgv(&.{ "babylon", "set", "--project", "P", "auto", "off" }, project);
    const repo = setArgv(&buf, null, "arena", "cap", "inherit");
    try expectArgv(&.{ "babylon", "set", "--repo", "arena", "cap", "inherit" }, repo);
    const global = setArgv(&buf, null, null, "hold", "on");
    try expectArgv(&.{ "babylon", "set", "hold", "on" }, global);
}

test "pace is a switch with its meaning, drawn among the known keys" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"settings":{"zeta":{"value":"x","source":"global"},"pace":{"value":true,"source":"global"}}}
    );
    defer b.deinit();
    const card = build(&b, null);
    try std.testing.expectEqualStrings("pace", card.rows[0].name);
    try std.testing.expect(card.rows[0].switch_);
    try std.testing.expectEqualStrings("hold back new work when the week's usage runs ahead of the clock; the 90% stop holds either way", meaning("pace"));
    try std.testing.expectEqualStrings("zeta", card.rows[1].name);
}

test "the global card draws every key babylon sends, the ones arena has no word for after the others" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"settings":{"zeta":{"value":"x","source":"global"},"cap":{"value":8,"source":"global"},"model_reviewer":{"value":["claude-sonnet-5-5","claude-opus-5-5"],"source":"default"},"model_deep":{"value":"claude-opus-5-5","source":"default"},"outside_idle":{"value":240,"source":"global"},"runners":{"value":[],"source":"global"}}}
    );
    defer b.deinit();
    const card = build(&b, null);
    var out: Lines = .{};
    lines(&card, &out);
    try std.testing.expect(lineWith(&out, &.{ "model_reviewer", "claude-sonnet-5-5,claude-opus-5-5", "default" }));
    try std.testing.expect(lineWith(&out, &.{ "model_deep", "claude-opus-5-5 default" }));
    try std.testing.expect(lineWith(&out, &.{ "outside_idle", "240", "from global" }));
    try std.testing.expect(lineWith(&out, &.{ "zeta", "x", "from global" }));
    try std.testing.expectEqualStrings("cap", card.rows[0].name);
    try std.testing.expectEqualStrings("runners", card.rows[1].name);
    try std.testing.expectEqualStrings("zeta", card.rows[2].name);
    try std.testing.expectEqualStrings("pause", card.rows[card.n - 1].name);
}
