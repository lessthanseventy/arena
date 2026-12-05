//! What every opened row shows under it, whatever window it is in: its title whole, a blank row,
//! then the lines a window gives it and the ones every ticket has (its goal, its checks).
const std = @import("std");
const app_mod = @import("app.zig");
const tickets = @import("board.zig");
const sheets = @import("plan.zig");
/// What marks a stack wherever it is drawn.
const stack_mark = "▣";
const App = app_mod.App;

/// What a window knows of its row that the card does not: next's why and what it waits on, the
/// stage line, each empty when it has none.
pub const Window = struct {
    ticket: u32,
    title: []const u8,
    why: []const u8 = "",
    wait: []const u8 = "",
    stage: []const u8 = "",
    claude: []const u8 = "",
    /// Its stages, named.
    steps: []const u8 = "",
    /// What its Claude is at now.
    doing: []const u8 = "",
};

/// The block under an opened row, `indent` cells in a window `ww` cells wide: the title wrapped, a
/// blank row, then goal, why, waits, stage and checks, each only when there is one.
pub fn fill(app: *const App, lines: *sheets.Lines, row: Window, ww: usize, indent: u8) void {
    const card = app.cardById(row.ticket);
    lines.name(if (card) |c| c.title else row.title, @max(ww -| @as(usize, indent) -| 2, 8), indent, app.sized_text);
    lines.add(.{});
    if (card) |c| if (c.epic_id) |epic| if (app.cardById(epic)) |goal| lines.field(indent, "goal", "◆ #{d} {s}", .{ goal.id, goal.name() });
    const room = @max(ww -| @as(usize, indent) -| 2, 8);
    lines.fieldWhole(indent, "why", row.why, room);
    lines.fieldWhole(indent, "waits", row.wait, room);
    if (card) |c| if (c.unblocks > 0) lines.field(indent, "unblocks", "{d} waiting behind it", .{c.unblocks});
    if (row.stage.len > 0) lines.field(indent, "stage", "{s}", .{row.stage});
    if (card) |c| commentsField(lines, c, indent);
    if (row.steps.len > 0) lines.field(indent, "", "{s}", .{row.steps});
    if (row.claude.len > 0) lines.field(indent, "Claude", "{s}", .{row.claude});
    lines.fieldWhole(indent, "now", row.doing, @max(ww -| @as(usize, indent) -| 2, 8));
    checksField(lines, card orelse return, indent);
}

/// A line for each of `card`'s checks: ○ not tried, ✓ passed, ✗ not right.
pub fn checksField(lines: *sheets.Lines, card: *const tickets.Card, indent: u8) void {
    for (card.checks, 0..) |check, i| {
        const sign: []const u8 = if (!check.tried()) "○" else if (std.mem.eql(u8, check.result.?, "ok")) "✓" else "✗";
        lines.field(indent, if (i == 0) "checks" else "", "{s} {s}{s}", .{ sign, check.text, if (check.byLead()) " · " ++ tickets.Check.by_lead_said else "" });
    }
}

/// A line saying how many open review comments `card` has, by kind; none when it has none.
pub fn commentsField(lines: *sheets.Lines, card: *const tickets.Card, indent: u8) void {
    const open = card.open_comments orelse return;
    if (open.must() + open.note == 0) return;
    var said: [96]u8 = undefined;
    var sw: std.Io.Writer = .fixed(&said);
    const parts = [_]struct { n: u32, what: []const u8 }{ .{ .n = open.must_change, .what = "must change" }, .{ .n = open.must_answer, .what = "must answer" }, .{ .n = open.note, .what = if (open.note == 1) "note" else "notes" } };
    for (parts) |part| if (part.n > 0) sw.print("{s}{d} {s}", .{ if (sw.end > 0) " · " else "", part.n, part.what }) catch {};
    lines.field(indent, "comments", "{s}", .{sw.buffered()});
}

/// `waits #N` or `after #N`, for the first wait of `on`; empty for none.
pub fn waitWords(lines: *sheets.Lines, on: []const tickets.Wait) []const u8 {
    const first = tickets.Wait.first(on) orelse return "";
    return if (first.ticket) |t| lines.print("waits #{d}", .{t}) else lines.print("after #{d}", .{first.until.?});
}

/// `#N #M` for the open blockers `ids`, the whole of what a card waits on; empty for none.
pub fn blockerWords(lines: *sheets.Lines, ids: []const u32) []const u8 {
    var buf: [128]u8 = undefined;
    var wr: std.Io.Writer = .fixed(&buf);
    for (ids, 0..) |id, i| wr.print("{s}#{d}", .{ if (i > 0) " " else "", id }) catch break;
    return lines.print("{s}", .{wr.buffered()});
}

/// The stack goal `card` is the epic of.
pub fn stackGoal(given: *const tickets.Plan, card: *const tickets.Card) ?tickets.Goal {
    for (given.goals) |goal| if (goal.epic == card.id and goal.stack != null) return goal;
    return null;
}

/// The first line of a ticket's body, trimmed.
fn firstLine(body: []const u8) []const u8 {
    return std.mem.trim(u8, body[0 .. std.mem.indexOfScalar(u8, body, '\n') orelse body.len], " \t\r");
}

/// What a step of a stack says of its state: its own word, `landing k/n` once none is still being built.
fn stateWord(buf: []u8, given: *const tickets.Plan, goal: tickets.Goal, step: tickets.Step) []const u8 {
    if (std.mem.eql(u8, step.state, "landing")) {
        const count = tickets.stackCount(given, goal);
        if (count.building == 0 and count.submitted > 0) return tickets.stackWord(buf, count);
    }
    if (std.mem.eql(u8, step.state, "to_try")) return "to try";
    if (std.mem.eql(u8, step.state, "sent_back") or std.mem.eql(u8, step.state, "failed")) return "sent back";
    return step.state;
}

/// The ticket of line `of` (from 1) among a stack card's step lines.
pub fn stepTicket(app: *const App, card: *const tickets.Card, of: usize) ?u32 {
    const goal = stackGoal((app.board orelse return null).plan() orelse return null, card) orelse return null;
    return if (of >= 1 and of <= goal.steps.len) goal.steps[of - 1].ticket else null;
}

/// A stack goal's lines on its card: the builder in words, its steps in order numbered `k/n`, each
/// with its state, `#id` and name, then under `fixes` its fix steps, the newest first, with the
/// first line of each one's body. Each step line is a `.step` whose `of` is its place (from 1) in
/// the goal's steps.
pub fn stackHead(app: *const App, card: *const tickets.Card, head: *App.CardHead) void {
    const given = (app.board orelse return).plan() orelse return;
    const goal = stackGoal(given, card) orelse return;
    const one = std.mem.eql(u8, goal.stack.?, "one_session");
    head.add(.shell, "{s} {s}", .{ stack_mark, if (one) "built in one session" else "a session per step" });
    var total: usize = 0;
    var fixes: usize = 0;
    for (goal.steps) |step| {
        if (app.cardById(step.ticket)) |c| {
            if (tickets.isFixStep(c)) fixes += 1 else total += 1;
        } else total += 1;
    }
    var k: usize = 0;
    var wb: [32]u8 = undefined;
    for (goal.steps, 0..) |step, at| {
        const c = app.cardById(step.ticket);
        if (c) |it| if (tickets.isFixStep(it)) continue;
        k += 1;
        const line = head.n;
        head.add(.step, "{d}/{d} {s} #{d} {s}", .{ k, total, stateWord(&wb, given, goal, step), step.ticket, if (c) |it| it.name() else "" });
        if (head.n > line and at < 255) head.of[line] = @intCast(at + 1);
    }
    if (fixes == 0) return;
    head.add(.heading, "fixes", .{});
    var at = goal.steps.len;
    while (at > 0) {
        at -= 1;
        const step = goal.steps[at];
        const c = app.cardById(step.ticket) orelse continue;
        if (!tickets.isFixStep(c)) continue;
        const line = head.n;
        const why = firstLine(c.body);
        head.add(.step, "{s} #{d} {s}{s}{s}", .{ stateWord(&wb, given, goal, step), step.ticket, c.name(), if (why.len > 0) " · " else "", why });
        if (head.n > line and at < 255) head.of[line] = @intCast(at + 1);
    }
}

/// An epic's one line of progress on its card, `12 of 25 made · 3 being made · 10 waiting`, for a
/// goal that is not a stack (a stack's card has its steps as lines); its steps are the goal's rows.
pub fn epicHead(app: *const App, card: *const tickets.Card, head: *App.CardHead) void {
    const given = (app.board orelse return).plan() orelse return;
    for (given.goals) |goal| if (goal.epic == card.id and goal.stack == null and goal.total > 0) {
        var building: u32 = 0;
        for (goal.steps) |step| building += @intFromBool(std.mem.eql(u8, step.state, "building"));
        const waiting = goal.total -| goal.landed -| building;
        var said: [96]u8 = undefined;
        var sw: std.Io.Writer = .fixed(&said);
        sw.print("{d} of {d} made", .{ goal.landed, goal.total }) catch {};
        if (building > 0) sw.print(" \u{b7} {d} being made", .{building}) catch {};
        if (waiting > 0) sw.print(" \u{b7} {d} waiting", .{waiting}) catch {};
        head.add(.shell, "{s}", .{sw.buffered()});
        return;
    };
}

/// Whether the step line of `ticket` on a stack's card is lit: the pointer is on that step's row
/// of the plan.
pub fn stepLit(app: *const App, ticket: ?u32) bool {
    return ticket != null and app.plan_hover_ticket == ticket;
}

test "a stack card's lines: the builder in words, its steps numbered in order, fixes apart newest first" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":10,"title":"the stack","status":"doing","kind":"epic"},
        \\{"id":11,"title":"one","short":"first","status":"doing","epic_id":10},
        \\{"id":12,"title":"two","status":"todo","epic_id":10},
        \\{"id":13,"title":"fix a","status":"todo","epic_id":10,"labels":["stack-fix"],"body":"red gate\nmore"},
        \\{"id":14,"title":"fix b","status":"todo","epic_id":10,"labels":["stack-fix"]}],
        \\"plan":{"now":[{"ticket":11,"title":"one","state":"building"}],"next":[],
        \\"goals":[{"epic":10,"title":"s","total":4,"landed":0,"stack":"per_step","steps":[{"ticket":11,"state":"building"},{"ticket":12,"state":"waiting"},{"ticket":13,"state":"waiting"},{"ticket":14,"state":"waiting"}]}],
        \\"landed_today":{"count":0,"newest":[]}}}
    );
    defer board.deinit();
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.board = board;
    var head: App.CardHead = .{};
    stackHead(&app, &board.cards()[0], &head);
    const want = [_][]const u8{ "▣ a session per step", "1/2 building #11 first", "2/2 waiting #12 two", "fixes", "waiting #14 fix b", "waiting #13 fix a · red gate" };
    try std.testing.expectEqual(want.len, head.n);
    for (want, head.lines[0..want.len]) |line, got| try std.testing.expectEqualStrings(line, got);
    try std.testing.expectEqual(@as(u8, 1), head.of[1]);
    try std.testing.expectEqual(@as(u8, 2), head.of[2]);
    try std.testing.expectEqual(@as(u8, 4), head.of[4]);
    try std.testing.expectEqual(@as(u8, 3), head.of[5]);
    try std.testing.expectEqual(@as(?u32, 13), stepTicket(&app, &board.cards()[0], 3));
}

test "a stack with no fix steps shows no fixes heading, a one-session stack says so, a plain goal has no lines" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":10,"title":"s","status":"doing","kind":"epic"},{"id":11,"title":"a","status":"doing","epic_id":10},{"id":20,"title":"g","status":"doing","kind":"epic"}],
        \\"plan":{"now":[],"next":[],
        \\"goals":[{"epic":10,"title":"s","total":1,"landed":0,"stack":"one_session","steps":[{"ticket":11,"state":"landed"}]},{"epic":20,"title":"g","total":0,"landed":0,"steps":[]}],
        \\"landed_today":{"count":0,"newest":[]}}}
    );
    defer board.deinit();
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.board = board;
    var head: App.CardHead = .{};
    stackHead(&app, &board.cards()[0], &head);
    try std.testing.expectEqual(@as(usize, 2), head.n);
    try std.testing.expectEqualStrings("▣ built in one session", head.lines[0]);
    try std.testing.expectEqualStrings("1/1 landed #11 a", head.lines[1]);
    var plain: App.CardHead = .{};
    stackHead(&app, &board.cards()[2], &plain);
    try std.testing.expectEqual(@as(usize, 0), plain.n);
}
