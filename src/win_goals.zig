const std = @import("std");
const theme = @import("theme.zig");
const bench = @import("parts.zig");
const app_mod = @import("app.zig");
const tickets = @import("board.zig");
const sheets = @import("plan.zig");
const draw = @import("draw.zig");
const win_board = @import("win_board.zig");
const plan_ctl = @import("plan_ctl.zig");
const App = app_mod.App;
const Writer = std.Io.Writer;
const sayCut = draw.sayCut;
const cellCount = draw.cellCount;
const goalHue = draw.goalHue;
const repoHue = draw.repoHue;

/// The cells a goal's bar and its count take against the right edge.
fn barCells(ww: usize) usize {
    return if (ww >= 70) 28 else 22;
}

pub fn paint(app: *App, w: *Writer, r: theme.Roles, sheet: *const sheets.Sheet, at: usize, y: u16, x0: usize, ww: usize, lit: bool) !void {
    const b = &app.board.?;
    const given = b.plan().?;
    const row = sheet.rows[at];
    const picked = lit and app.planRowLit(row);
    const mark = if (app.columnFocused()) r.dim else r.accent;
    const bg = if (picked) r.raised else if (lit and win_board.hoverLit(app, sheet, row)) r.panel.mix(r.raised, 0.6) else r.panel;
    try bench.fill(w, x0, y, ww, bg);
    if (picked) try bench.say(w, x0, y, "▌", mark, bg, true);
    switch (row.kind) {
        .goal => {
            const goal = given.goals[row.item];
            const hue = goalHue(b, r, goal);
            const driving = given.driving == goal.epic;
            try bench.say(w, x0 + 2, y, if (row.part == 1) "▸" else "▾", r.dim, bg, false);
            var x = x0 + 4;
            if (driving) {
                try bench.say(w, x, y, "◆", hue, bg, true);
                x += 2;
            }
            if (goal.stack != null) {
                try bench.say(w, x, y, win_board.stack_mark, r.accent, bg, false);
                x += 2;
            }
            var idb: [16]u8 = undefined;
            const id = std.fmt.bufPrint(&idb, "#{d}", .{goal.epic}) catch "";
            try bench.say(w, x, y, id, hue, bg, true);
            x += cellCount(id) + 1;
            if (builderChip(goal)) |chip| {
                try bench.say(w, x, y, chip, r.dim, bg, false);
                x += cellCount(chip) + 1;
            }
            const bar = barCells(ww);
            const word = "◆ driving";
            const word_w = if (driving) cellCount(word) + 2 else 0;
            const title_room = ww -| (x - x0) -| bar -| word_w -| 1;
            try sayCut(w, x, y, goal.name(), title_room, if (row.dim) r.dim else r.accent, bg, true);
            if (driving) try bench.say(w, x0 + ww -| (bar + word_w), y, word, hue, bg, false);
            try draw.goalBar(w, r, x0 + ww -| bar, y, bar - 2, goal, hue, bg, r.dim, "", r.you);
        },
        .goal_ticket => {
            const card = app.cardById(row.ticket orelse return) orelse return;
            const step = given.goals[row.item].steps[row.count];
            const repo = repoHue(r, card.repo);
            var idb: [16]u8 = undefined;
            const id = std.fmt.bufPrint(&idb, "#{d}", .{card.id}) catch "";
            try bench.say(w, x0 + 4, y, "▌", repo.hue, bg, false);
            try bench.say(w, x0 + 5, y, repo.glyph, repo.hue, bg, false);
            try bench.say(w, x0 + 8, y, id, repo.hue, bg, true);
            var lbuf: [64]u8 = undefined;
            const goal = given.goals[row.item];
            var state = stateWords(&lbuf, step);
            var title_x = x0 + 9 + cellCount(id);
            if (row.under != null) {
                const lit_up = lit and connectorLit(app, sheet, row);
                const last = at + 1 >= sheet.n or sheet.rows[at + 1].kind != .goal_ticket or sheet.rows[at + 1].item != row.item;
                try bench.say(w, x0 + 2, y, if (last) "└" else "│", if (lit_up or picked) r.accent else r.dim, bg, false);
                var nb: [16]u8 = undefined;
                const num = std.fmt.bufPrint(&nb, "{d}/{d}", .{ row.count + 1, goal.steps.len }) catch "";
                try bench.say(w, title_x + 1, y, num, r.dim, bg, false);
                title_x += cellCount(num) + 2;
                if (stepChip(card)) |chip| {
                    try bench.say(w, title_x, y, chip, r.queued, bg, false);
                    title_x += chip.len + 1;
                }
                var wb: [32]u8 = undefined;
                if (std.mem.eql(u8, step.state, "landing")) {
                    const count = tickets.stackCount(given, goal);
                    if (count.building == 0 and count.submitted > 0) {
                        state.text = std.fmt.bufPrint(&lbuf, "{s} {s}", .{ sheets.Sheet.stepMark(step.state), tickets.stackWord(&wb, count) }) catch state.text;
                    }
                }
            }
            const label_x = x0 + ww -| (cellCount(state.text) + 1);
            try bench.say(w, label_x, y, state.text, if (state.attention) r.you else r.dim, bg, false);
            try sayCut(w, title_x, y, card.name(), label_x -| title_x -| 1, if (row.dim) r.dim else r.text, bg, false);
        },
        else => {},
    }
}

const fix_chip = "fix";

/// The chip a stack step wears after its number: `fix` on a fix step, none on another.
pub fn stepChip(card: *const tickets.Card) ?[]const u8 {
    return if (tickets.isFixStep(card)) fix_chip else null;
}

/// Whether the pointer is on a stack's heading or one of its steps, and `row` is one of that
/// stack's steps: the whole connector lights, not only the hovered segment.
fn connectorLit(app: *const App, sheet: *const sheets.Sheet, row: sheets.Row) bool {
    const over = sheet.picked(app.plan_hover orelse return false) orelse return false;
    const epic = if (over.kind == .goal) over.ticket else over.under;
    return epic != null and row.under == epic;
}

/// What a stack goal's builder chip says: `one session` or `per step`; null for a goal that is not a stack.
pub fn builderChip(goal: tickets.Goal) ?[]const u8 {
    const kind = goal.stack orelse return null;
    return if (std.mem.eql(u8, kind, "one_session")) "one session" else "per step";
}

/// What a goal's ticket says of itself on the right: where it is in the pipeline, `← #N` while it
/// waits on one.
pub fn stateWords(buf: []u8, step: tickets.Step) struct { text: []const u8, attention: bool } {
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

/// Enter on a goal or one of its tickets: its card, in the middle column. On Heading for it opens
/// Planning on the goal.
pub fn act(app: *App, row: *const sheets.Row) !void {
    if (row.kind == .focal) return openPlanningOn(app, row.ticket orelse return);
    _ = try app.openDetail(row.ticket orelse return);
}

/// Planning shown with the pick on goal `epic`'s row, on the first goal when it has none.
fn openPlanningOn(app: *App, epic: u32) void {
    openPlanning(app);
    var sheet: sheets.Sheet = undefined;
    if (!plan_ctl.planSheet(app, &sheet)) return;
    for (sheet.rows) |row| if (row.kind == .goal and row.ticket == epic) {
        app.home.?.plan_pick = row.pick orelse return;
        return;
    };
}

/// Planning shown with the pick on goals' first row, where `d` drives one and `+` makes one.
pub fn openPlanning(app: *App) void {
    plan_ctl.showScreen(app, .planning);
    var sheet: sheets.Sheet = undefined;
    if (!plan_ctl.planSheet(app, &sheet)) return;
    const range = sheet.pickRange(.goals) orelse return;
    app.home.?.plan_pick = range.first;
    app.dirty = true;
}

/// The epic of the goal a row of the goals window is, or is a ticket of.
pub fn epicOf(app: *const App, row: *const sheets.Row) ?u32 {
    return switch (row.kind) {
        .goal => row.ticket,
        .goal_ticket => (app.board.?.plan() orelse return null).goals[row.item].epic,
        else => null,
    };
}

/// A click on the title bar: on `+ goal`, a new goal.
pub fn titleClick(app: *App, x: u16) !bool {
    const head = plan_ctl.goalHead(app);
    if (x < head.x or x >= head.x + head.w) return false;
    try plan_ctl.openGoal(app);
    return true;
}

/// The goals window's title-bar extra: its `+ goal` button.
pub fn frame(app: *App, w: *Writer, r: theme.Roles) !void {
    const head = plan_ctl.goalHead(app);
    try bench.headButton(w, r, head.x, head.y, " + goal ", r.accent, false);
}

/// `z` on a goal or one of its tickets: that goal's tickets folded away, or listed again.
pub fn fold(app: *App, epic: u32) void {
    if (std.mem.indexOfScalar(u32, app.goals_shut[0..app.goals_shut_n], epic)) |at| {
        app.goals_shut[at] = app.goals_shut[app.goals_shut_n - 1];
        app.goals_shut_n -= 1;
    } else if (app.goals_shut_n < app.goals_shut.len) {
        app.goals_shut[app.goals_shut_n] = epic;
        app.goals_shut_n += 1;
    }
    app.dirty = true;
}

test "on Planning hovering a stack's heading lights its steps, a step lights its heading, a plain goal's steps stay unlit, and the connector lights whole, and Planning's row for the fix step carries the fix chip, another's none" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":11,"title":"a","status":"doing","epic_id":10},
        \\{"id":13,"title":"fix","status":"todo","epic_id":10,"labels":["stack-fix"]},
        \\{"id":21,"title":"plain","status":"todo","epic_id":20}],
        \\"plan":{"now":[],"next":[],
        \\"goals":[{"epic":10,"title":"s","total":2,"landed":0,"stack":"per_step","steps":[{"ticket":11,"state":"building"},{"ticket":13,"state":"todo"}]},
        \\{"epic":20,"title":"p","total":1,"landed":0,"steps":[{"ticket":21,"state":"todo"}]}],
        \\"landed_today":{"count":0,"newest":[]}}}
    );
    defer board.deinit();
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.board = board;
    var sheet: sheets.Sheet = undefined;
    sheet.build(board.plan().?, &board, 100, 0, 0, false, true, .{ .screen = .planning });
    const mine = sheet.span(.goals);
    const rows = sheet.rows[mine.start..][0..mine.len];
    // stack heading, #11, #13, plain heading, #21
    try std.testing.expectEqual(@as(usize, 5), rows.len);
    app.plan_hover = rows[0].pick;
    try std.testing.expect(win_board.hoverLit(&app, &sheet, rows[1]));
    try std.testing.expect(win_board.hoverLit(&app, &sheet, rows[2]));
    try std.testing.expect(!win_board.hoverLit(&app, &sheet, rows[4]));
    app.plan_hover = rows[2].pick;
    try std.testing.expect(win_board.hoverLit(&app, &sheet, rows[0]));
    try std.testing.expect(!win_board.hoverLit(&app, &sheet, rows[1]));
    try std.testing.expect(!win_board.hoverLit(&app, &sheet, rows[3]));
    app.plan_hover = rows[3].pick;
    try std.testing.expect(!win_board.hoverLit(&app, &sheet, rows[4]));
    app.plan_hover = rows[2].pick;
    try std.testing.expect(connectorLit(&app, &sheet, rows[1]));
    try std.testing.expect(connectorLit(&app, &sheet, rows[2]));
    try std.testing.expect(!connectorLit(&app, &sheet, rows[4]));
    app.plan_hover = rows[0].pick;
    try std.testing.expect(connectorLit(&app, &sheet, rows[1]));
    app.plan_hover = rows[3].pick;
    try std.testing.expect(!connectorLit(&app, &sheet, rows[4]));
    try std.testing.expectEqualStrings("fix", stepChip(app.cardById(rows[2].ticket.?).?).?);
    try std.testing.expectEqual(@as(?[]const u8, null), stepChip(app.cardById(rows[1].ticket.?).?));
}

test "a stack's builder chip says one session or per step, and a plain goal has none" {
    try std.testing.expectEqualStrings("one session", builderChip(.{ .epic = 1, .stack = "one_session" }).?);
    try std.testing.expectEqualStrings("per step", builderChip(.{ .epic = 1, .stack = "per_step" }).?);
    try std.testing.expectEqual(@as(?[]const u8, null), builderChip(.{ .epic = 1 }));
}

test "a closed step reads – closed, dim, and is not a todo" {
    var buf: [64]u8 = undefined;
    const closed = stateWords(&buf, .{ .ticket = 1, .state = "closed" });
    try std.testing.expectEqualStrings("– closed", closed.text);
    try std.testing.expect(!closed.attention);
    const todo = stateWords(&buf, .{ .ticket = 2, .state = "todo" });
    try std.testing.expectEqualStrings("○ todo", todo.text);
}
