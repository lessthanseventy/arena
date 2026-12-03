//! A session opened in the middle column: the path back, its ticket's line, what it needs from the
//! human, and the side panel that fits its ticket's kind.
const std = @import("std");
const theme = @import("theme.zig");
const bench = @import("parts.zig");
const app_mod = @import("app.zig");
const tickets = @import("board.zig");
const sheets = @import("plan.zig");
const draw = @import("draw.zig");
const keybar = @import("keybar.zig");
const App = app_mod.App;
const Writer = std.Io.Writer;

/// The foot of the session column: the mode and its keys, which draw writes and a click presses.
pub const FootBar = struct {
    lead: []const u8,
    keys: []const keybar.Key,

    /// The text of the foot between its one-cell margins.
    pub fn text(bar: FootBar, buf: []u8) []const u8 {
        return keybar.write(buf, bar.lead, bar.keys);
    }

    /// What a click on cell `x` of its text presses, from the session's key handler.
    pub fn pressAt(bar: FootBar, x: usize) ?[]const u8 {
        return keybar.pressAt(bar.lead, bar.keys, x);
    }
};

/// The foot of the open session's column: its keys for the mode, the layout of its panel and an
/// open ask, as `out` holds them.
pub fn foot(app: *const App, card: ?*const tickets.Card, out: *[6]keybar.Key) FootBar {
    const view = app.home.?;
    if (!app.normal) {
        out[0] = .{ .key = "⌃space", .label = "back to arena", .press = "\x00" };
        return .{ .lead = "", .keys = out[0..1] };
    }
    const panel = panelOf(card);
    var n: usize = 0;
    out[n] = .{ .key = "esc", .label = "back", .press = "\x1b" };
    n += 1;
    if (view.claude_diff) {
        out[n] = .{ .key = "d", .label = "pane", .press = "d" };
        n += 1;
        if (panel == .diff) {
            out[n] = .{ .key = "j k", .label = "scroll" };
            n += 1;
        }
    } else {
        out[n] = .{ .key = "i", .label = "type", .press = "i" };
        n += 1;
        if (panel != .none) {
            out[n] = .{ .key = "d", .label = if (panel == .steps) "steps" else "changes", .press = "d" };
            n += 1;
        }
        out[n] = .{ .key = "PgUp PgDn", .label = "scroll" };
        n += 1;
    }
    var buf: [8]u8 = undefined;
    if (needs(card, &buf).open) {
        out[n] = .{ .key = "\u{23ce}", .label = "answer", .press = "\r" };
        n += 1;
    }
    return .{ .lead = "", .keys = out[0..n] };
}

/// What the side panel shows: a build ticket's changes, a plan ticket's steps, nothing for a
/// session with no ticket.
pub const Panel = enum { none, diff, steps };

pub fn panelOf(card: ?*const tickets.Card) Panel {
    const given = card orelse return .none;
    return if (given.isPlan()) .steps else .diff;
}

/// The cells a Claude's pane takes in the column.
pub const pane_cells = 120;
/// The fewest cells a panel beside the pane gets.
pub const panel_min = 40;

pub const Layout = struct { pane: u16, panel: u16 };

/// How `inner` cells are shared: the panel beside the pane when both fit, else one of them takes
/// the column and `turned` says which.
pub fn layout(inner: u16, panel: Panel, turned: bool) Layout {
    if (panel == .none) return .{ .pane = inner, .panel = 0 };
    if (turned) return .{ .pane = 0, .panel = inner };
    if (inner >= pane_cells + 1 + panel_min) return .{ .pane = pane_cells, .panel = inner - pane_cells - 1 };
    return .{ .pane = inner, .panel = 0 };
}

fn goalOf(app: *const App, epic: u32) ?tickets.Goal {
    const b = if (app.board) |*b| b else return null;
    const given = b.plan() orelse return null;
    for (given.goals) |goal| if (goal.epic == epic) return goal;
    return null;
}

fn epicName(app: *const App, epic: u32) []const u8 {
    if (goalOf(app, epic)) |goal| return goal.name();
    const card = app.ticketCard(epic) orelse return "";
    return card.name();
}

/// Where a click on a part of the path goes: back to the board, or to a ticket's card.
pub const Rung = union(enum) { board, ticket: u32 };

const Part = struct { from: usize, to: usize, rung: Rung };

/// The path as text and the cells each clickable part covers.
pub const Path = struct {
    text: []const u8,
    parts: [4]Part = undefined,
    n: usize = 0,

    /// The rung of the part under cell `col` of the text.
    pub fn rungAt(self: Path, col: usize) ?Rung {
        for (self.parts[0..self.n]) |part| if (col >= part.from and col < part.to) return part.rung;
        return null;
    }
};

fn mark(out: *Path, w: *Writer, from: usize, rung: Rung) void {
    out.parts[out.n] = .{ .from = from, .to = draw.cellCount(w.buffered()), .rung = rung };
    out.n += 1;
}

/// `making › the shop › ◆ #1193 the meta first › #1194 plan`: the way the human came, each part a
/// click to its rung.
pub fn pathOf(app: *const App, card: ?*const tickets.Card, label: []const u8, buf: []u8) Path {
    var w: Writer = .fixed(buf);
    var out: Path = .{ .text = "" };
    const screen = if (app.home) |view| @tagName(view.tab) else "making";
    w.writeAll(screen) catch {};
    mark(&out, &w, 0, .board);
    const given = card orelse {
        w.print(" \u{203a} {s}", .{label}) catch {};
        out.text = w.buffered();
        return out;
    };
    if (app.board) |*b| if (b.projectOf(given.repo orelse "")) |project| {
        w.writeAll(" \u{203a} ") catch {};
        const from = draw.cellCount(w.buffered());
        w.writeAll(project) catch {};
        mark(&out, &w, from, .board);
    };
    if (given.epic_id) |epic| {
        w.writeAll(" \u{203a} ") catch {};
        const from = draw.cellCount(w.buffered());
        w.print("\u{25c6} #{d}", .{epic}) catch {};
        const name = epicName(app, epic);
        if (name.len > 0) w.print(" {s}", .{name}) catch {};
        mark(&out, &w, from, .{ .ticket = epic });
    }
    w.writeAll(" \u{203a} ") catch {};
    const from = draw.cellCount(w.buffered());
    w.print("#{d} {s}", .{ given.id, given.name() }) catch {};
    mark(&out, &w, from, .{ .ticket = given.id });
    out.text = w.buffered();
    return out;
}

pub fn path(app: *const App, card: ?*const tickets.Card, label: []const u8, buf: []u8) []const u8 {
    return pathOf(app, card, label, buf).text;
}

/// `#1194 plan · doing 27m · ◆ #1193`.
pub fn ticketLine(app: *const App, card: *const tickets.Card, buf: []u8) []const u8 {
    var w: Writer = .fixed(buf);
    w.print("#{d} {s} \u{b7} {s}", .{ card.id, card.name(), card.stage orelse @tagName(card.status) }) catch {};
    if (tickets.epochOf(card.claimed_at)) |at| {
        var age: [8]u8 = undefined;
        w.print(" {s}", .{app_mod.waited(&age, app.epoch - at)}) catch {};
    }
    if (card.epic_id) |epic| w.print(" \u{b7} \u{25c6} #{d}", .{epic}) catch {};
    return w.buffered();
}

/// What the human has to do for this session, as one row: its open ask, else nothing.
pub fn needs(card: ?*const tickets.Card, buf: []u8) struct { text: []const u8, open: bool } {
    const ask = (card orelse return .{ .text = "needs you: nothing", .open = false }).ask orelse
        return .{ .text = "needs you: nothing", .open = false };
    return .{ .text = std.fmt.bufPrint(buf, "\u{25b2} ask #{d}: {s}", .{ ask.id, ask.question }) catch "\u{25b2} an ask", .open = true };
}

/// What a goal's ticket says of itself on the right: where it is in the pipeline, `← #N` while it
/// waits on one.
fn stateWords(buf: []u8, step: tickets.Step) struct { text: []const u8, attention: bool } {
    for (step.waits_on) |wait| if (wait.ticket) |on| {
        return .{ .text = std.fmt.bufPrint(buf, "○ ← #{d}", .{on}) catch "", .attention = false };
    };
    const word = switch (std.meta.stringToEnum(enum { building, landing, reviewing, verifying, to_try, failed, sent_back, closed, other }, step.state) orelse .other) {
        .building => "building",
        .landing => "landing",
        .reviewing => "reviewing",
        .verifying => "verifying",
        .to_try => "to try",
        .failed, .sent_back => "sent back",
        .closed => "closed",
        .other => "",
    };
    if (word.len == 0) return .{ .text = "○ todo", .attention = false };
    const attention = std.mem.eql(u8, step.state, "to_try") or std.mem.eql(u8, step.state, "failed") or std.mem.eql(u8, step.state, "sent_back");
    return .{ .text = std.fmt.bufPrint(buf, "{s} {s}", .{ sheets.Sheet.stepMark(step.state), word }) catch "", .attention = attention };
}

/// A plan ticket's panel: its epic's steps as the board has them, one row each.
pub fn paintSteps(app: *const App, w: *Writer, r: theme.Roles, card: *const tickets.Card, x: usize, y: usize, width: usize, rows: usize) !void {
    const epic = card.epic_id orelse return bench.say(w, x, y, "no epic yet", r.dim, r.panel, false);
    const goal = goalOf(app, epic) orelse return bench.say(w, x, y, "no steps yet", r.dim, r.panel, false);
    var head: [96]u8 = undefined;
    const title = std.fmt.bufPrint(&head, "steps \u{b7} {s} \u{b7} {d}/{d}", .{ goal.name(), goal.landed, goal.total }) catch "steps";
    try draw.sayCut(w, x, y, title, width, r.dim, r.panel, false);
    for (goal.steps, 0..) |step, i| {
        if (i + 1 >= rows) break;
        const row = y + 1 + i;
        var line: [96]u8 = undefined;
        const name = if (app.ticketCard(step.ticket)) |c| c.name() else "";
        const left = std.fmt.bufPrint(&line, "#{d} {s}", .{ step.ticket, name }) catch "";
        var state_buf: [48]u8 = undefined;
        const state = stateWords(&state_buf, step);
        const state_w = draw.cellCount(state.text);
        try draw.sayCut(w, x, row, left, width -| state_w -| 1, r.text, r.panel, false);
        try bench.say(w, x + width -| state_w, row, state.text, if (state.attention) r.accent else r.dim, r.panel, false);
    }
}

test "the panel fits the ticket's kind" {
    const build: tickets.Card = .{ .id = 1, .title = "b", .status = .doing };
    const plan: tickets.Card = .{ .id = 2, .title = "p", .status = .doing, .labels = &.{"plan"} };
    try std.testing.expectEqual(Panel.diff, panelOf(&build));
    try std.testing.expectEqual(Panel.steps, panelOf(&plan));
    try std.testing.expectEqual(Panel.none, panelOf(null));
}

test "the pane and the panel share the column, or take it in turn" {
    try std.testing.expectEqual(Layout{ .pane = 216, .panel = 0 }, layout(216, .none, false));
    try std.testing.expectEqual(Layout{ .pane = 120, .panel = 95 }, layout(216, .diff, false));
    try std.testing.expectEqual(Layout{ .pane = 106, .panel = 0 }, layout(106, .diff, false));
    try std.testing.expectEqual(Layout{ .pane = 0, .panel = 106 }, layout(106, .diff, true));
    try std.testing.expectEqual(Layout{ .pane = 0, .panel = 216 }, layout(216, .steps, true));
}

test "the ticket's line and what it needs" {
    const card: tickets.Card = .{
        .id = 1194,
        .title = "plan the epic",
        .short = "plan",
        .status = .doing,
        .epic_id = 1193,
        .ask = .{ .id = 59, .question = "look at the epic" },
    };
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    var buf: [128]u8 = undefined;
    try std.testing.expectEqualStrings("#1194 plan \u{b7} doing \u{b7} \u{25c6} #1193", ticketLine(&app, &card, &buf));
    var nb: [128]u8 = undefined;
    const need = needs(&card, &nb);
    try std.testing.expect(need.open);
    try std.testing.expectEqualStrings("\u{25b2} ask #59: look at the epic", need.text);
    try std.testing.expectEqualStrings("needs you: nothing", needs(null, &nb).text);
}

test "the path reads the project, the goal and the ticket, and a plan's panel lists the goal's steps" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1194,"repo":"arena","title":"plan the epic","short":"plan","kind":"ticket","status":"doing","labels":["plan"],"epic_id":1193},
        \\{"id":1195,"repo":"arena","title":"the doc","short":"the doc","kind":"ticket","status":"doing","labels":[],"epic_id":1193}],
        \\"projects":[{"name":"the shop","repos":["arena"]}],
        \\"plan":{"now":[],"next":[],"goals":[{"epic":1193,"title":"x","short":"the meta first","total":2,"landed":0,
        \\"steps":[{"ticket":1194,"state":"building"},{"ticket":1195,"state":"waiting"}]}],
        \\"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined, .board = board };
    const card = app.ticketCard(1194).?;
    try std.testing.expectEqual(Panel.steps, panelOf(card));
    var pb: [160]u8 = undefined;
    try std.testing.expectEqualStrings("making \u{203a} the shop \u{203a} \u{25c6} #1193 the meta first \u{203a} #1194 plan", path(&app, card, "x", &pb));
    var lone: [64]u8 = undefined;
    try std.testing.expectEqualStrings("making \u{203a} a window", path(&app, null, "a window", &lone));
    app.board = null;
}
