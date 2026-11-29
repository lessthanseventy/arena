const std = @import("std");
const theme = @import("theme.zig");
const bench = @import("parts.zig");
const app_mod = @import("app.zig");
const sheets = @import("plan.zig");
const tickets = @import("board.zig");
const draw = @import("draw.zig");
const win_board = @import("win_board.zig");
const draw_test = @import("draw_test.zig");
const plan_ctl = @import("plan_ctl.zig");
const App = app_mod.App;
const Writer = std.Io.Writer;
const cellCount = draw.cellCount;
const goalHue = draw.goalHue;
const goalChips = draw.goalChips;

/// Cells of driving towards' bar, before its `N/M  P%`.
const bar_cells = 14;

/// The cells a band line keeps for a goal's name before it gives room to what is moving.
const min_title = 12;

/// What is moving in `goal` and what is next: `#1431 building · next #1432`, from the plan's
/// now and the goal's steps in order; empty when neither is.
fn flightWords(buf: []u8, given: *const tickets.Plan, goal: tickets.Goal) []const u8 {
    var out: Writer = .fixed(buf);
    var next: ?u32 = null;
    var moving = false;
    for (goal.steps) |step| {
        const item = for (given.now) |item| {
            if (item.ticket == step.ticket) break item;
        } else null;
        if (item) |it| {
            if (!moving) out.print("#{d} {s}", .{ it.ticket, it.state }) catch {};
            moving = true;
        } else if (next == null and !std.mem.eql(u8, step.state, "landed") and !std.mem.eql(u8, step.state, "to_try")) next = step.ticket;
    }
    if (next) |id| out.print("{s}next #{d}", .{ if (moving) " · " else "", id }) catch {};
    return out.buffered();
}

/// A line of Heading for's band, `ww` cells wide from `x0`, no body: `◆ heading for  #N title`
/// on its first line and `◆ #N title` on the others, aligned; the goal's repos, what is moving and
/// next, its bar and `N/M  P%` at the right edge. `◆` marks a driven goal, `◇` a stack moving that
/// is not, and `▣` with its builder a stack. With one line it is the whole bar. Its pick is the row.
pub fn paint(app: *App, w: *Writer, r: theme.Roles, sheet: *const sheets.Sheet, at: usize, y: u16, x0: usize, ww: usize, lit: bool, first: bool, many: bool) !void {
    const b = &app.board.?;
    const given = b.plan().?;
    const row = sheet.rows[at];
    const picked = lit and app.planRowLit(row);
    const face = if (picked) r.raised else if (lit and win_board.hoverLit(app, sheet, row)) r.tile.mix(r.raised, 0.6) else r.tile;
    try bench.fill(w, x0, y, ww, face);
    if (picked) try bench.say(w, x0, y, "▌", if (app.columnFocused()) r.dim else r.accent, face, true);
    switch (row.kind) {
        .focal => {
            const goal = given.goals[row.item];
            const driven = goal.stack == null or given.driving == goal.epic or std.mem.indexOfScalar(u32, given.driven, goal.epic) != null;
            try bench.say(w, x0 + 1, y, if (driven) "◆" else "◇", if (picked) r.accent else r.dim, face, false);
            var head: [32]u8 = undefined;
            const lead = if (first) "heading for  " else "             ";
            const towards = std.fmt.bufPrint(&head, "{s}#{d} ", .{ lead, goal.epic }) catch "";
            var label: [32]u8 = undefined;
            const count = std.fmt.bufPrint(&label, "{d}/{d}  {d}%", .{ goal.landed, goal.total, if (goal.total == 0) 0 else goal.landed * 100 / goal.total }) catch "";
            const room = bar_cells + 1 + cellCount(count);
            const bar_x = x0 + ww -| (room + 3);
            const shares = try goalChips(w, r, b, goal, bar_x -| 1, y);
            try draw.goalBar(w, r, bar_x, y, room, goal, goalHue(b, r, goal), face, r.text, "", r.dim);
            try bench.say(w, x0 + 3, y, towards, r.dim, face, false);
            const title_x = x0 + 3 + cellCount(towards);
            var flight_buf: [64]u8 = undefined;
            var more_buf: [96]u8 = undefined;
            const moving = if (many) flightWords(&flight_buf, given, goal) else "";
            const flight = if (row.count > 0) std.fmt.bufPrint(&more_buf, "{s}{s}+{d} moving", .{ moving, if (moving.len > 0) " · " else "", row.count }) catch moving else moving;
            const edge = bar_x -| shares -| 1;
            const flight_w = if (cellCount(flight) + min_title < edge -| title_x) cellCount(flight) else 0;
            const flight_x = edge -| flight_w;
            var name_x = title_x;
            if (goal.stack != null) {
                try bench.say(w, name_x, y, win_board.stack_mark, r.accent, face, false);
                name_x += 2;
            }
            try draw.sayCut(w, name_x, y, goal.name(), (flight_x -| @as(usize, if (flight_w > 0) 2 else 0)) -| name_x, r.accent, face, true);
            if (flight_w > 0) try bench.say(w, flight_x, y, flight, r.dim, face, false);
        },
        .drove => {
            try bench.say(w, x0 + 1, y, "◆", if (picked) r.accent else r.dim, face, false);
            var more_buf: [24]u8 = undefined;
            const more = if (row.count > 0) std.fmt.bufPrint(&more_buf, "+{d} moving", .{row.count}) catch "" else "";
            try draw.sayCut(w, x0 + 3, y, row.text, ww -| (5 + cellCount(more)), r.text, face, true);
            try bench.say(w, x0 + ww -| (cellCount(more) + 1), y, more, r.dim, face, false);
        },
        else => {
            try bench.say(w, x0 + 1, y, "◆", if (picked) r.accent else r.dim, face, false);
            const lead = "heading for  ";
            try bench.say(w, x0 + 3, y, lead, r.dim, face, false);
            try draw.sayCut(w, x0 + 3 + cellCount(lead), y, row.text, ww -| (4 + cellCount(lead)), r.dim, face, false);
        },
    }
}

/// What is moving in `project`: `3 building · 1 landing`, `1 stuck`, `2 paused`, or `idle`.
fn movingWords(buf: []u8, b: *const tickets.Board, given: *const tickets.Plan, project: usize) []const u8 {
    var building: usize = 0;
    var landing: usize = 0;
    var stuck: usize = 0;
    var paused: usize = 0;
    var waits: usize = 0;
    for (given.now) |item| {
        if (!b.inProject(project, item.repo orelse "")) continue;
        if (item.paused) {
            paused += 1;
        } else if (item.waiting_on != null) {
            waits += 1;
        } else if (item.stalled != null) {
            stuck += 1;
        } else if (std.mem.eql(u8, item.state, "building")) {
            building += 1;
        } else landing += 1;
    }
    var out: Writer = .fixed(buf);
    for ([_]struct { n: usize, word: []const u8 }{ .{ .n = building, .word = "building" }, .{ .n = landing, .word = "landing" }, .{ .n = stuck, .word = "stuck" }, .{ .n = waits, .word = "waiting" }, .{ .n = paused, .word = "paused" } }) |part| {
        if (part.n == 0) continue;
        out.print("{s}{d} {s}", .{ if (out.end > 0) " · " else "", part.n, part.word }) catch {};
    }
    return if (out.end == 0) "idle" else out.buffered();
}

const project_name_w = App.scope_label_w + 2;
const moving_w = 24;
const auto_w = 10;
const lead_word = "◆ lead";
const lead_w = 8;

/// A project's row on all: its name, the goal it drives with its bar and count, its auto word and
/// what is moving in it.
pub fn paintProject(app: *App, w: *Writer, r: theme.Roles, sheet: *const sheets.Sheet, at: usize, y: u16, x0: usize, ww: usize, lit: bool) !void {
    const b = &app.board.?;
    const given = b.plan().?;
    const row = sheet.rows[at];
    const project = b.projects()[row.item];
    const picked = lit and app.planRowLit(row);
    const bg = if (picked) r.raised else r.panel;
    try bench.fill(w, x0, y, ww, bg);
    if (picked) try bench.say(w, x0, y, "▌", if (app.columnFocused()) r.dim else r.accent, bg, true);
    if (app.home.?.plan_repo == row.item + 1) try bench.say(w, x0 + 1, y, "▸", r.accent, bg, true);
    try draw.sayCut(w, x0 + 2, y, project.name, App.scope_label_w, r.accent, bg, true);
    var moving_buf: [64]u8 = undefined;
    const moving = movingWords(&moving_buf, b, given, row.item);
    const stuck = std.mem.indexOf(u8, moving, "stuck") != null;
    const moving_x = x0 + ww -| (moving_w + 1);
    const auto_x = moving_x -| auto_w;
    try draw.sayCut(w, moving_x, y, moving, moving_w, if (stuck) r.failed else r.dim, bg, false);
    const global = if (b.autoState()) |state| state.on else false;
    try bench.say(w, auto_x, y, project.autoWord(global), r.dim, bg, false);
    const goal = project.goal orelse return bench.say(w, x0 + 2 + project_name_w, y, "nothing driven", r.dim, bg, false);
    const lead_x = auto_x -| lead_w;
    if (project.leads()) try bench.say(w, lead_x, y, lead_word, r.accent, bg, false);
    const bar_room = bar_cells + 1 + 9;
    const bar_x = (if (project.leads()) lead_x else auto_x) -| (bar_room + 2);
    try draw.goalBar(w, r, bar_x, y, bar_room, .{ .epic = goal.id, .title = goal.title, .landed = goal.landed, .total = goal.total }, r.building, bg, r.text, "", r.dim);
    var id_buf: [16]u8 = undefined;
    const id = std.fmt.bufPrint(&id_buf, "#{d}", .{goal.id}) catch "";
    const id_x = x0 + 2 + project_name_w;
    try bench.say(w, id_x, y, id, r.dim, bg, false);
    const title_x = id_x + cellCount(id) + 1;
    try draw.sayCut(w, title_x, y, goal.title, (bar_x -| 1) -| title_x, r.text, bg, false);
}

/// `babylon drive N`: the goal Plan drives towards.
pub fn drive(app: *App, epic: u32) !void {
    app.dirty = true;
    try app.send(.ignore, app_mod.captured("babylon drive {d}"), .{epic});
}

test "what is moving in a project counts its tickets by state, and idle when none" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"projects":[{"name":"A","repos":["a"]},{"name":"B","repos":["b"]}],
        \\"plan":{"now":[
        \\{"ticket":1,"repo":"a","title":"x","state":"building"},
        \\{"ticket":2,"repo":"a","title":"y","state":"building"},
        \\{"ticket":3,"repo":"a","title":"z","state":"landing"},
        \\{"ticket":4,"repo":"a","title":"s","state":"building","paused":true}],
        \\"next":[],"goals":[],"landed_today":{"count":0,"newest":[]}},
        \\"pause":{"on":true,"tickets":[4]}}
    );
    defer board.deinit();
    const given = board.plan().?;
    var buf: [64]u8 = undefined;
    try std.testing.expectEqualStrings("2 building · 1 landing · 1 paused", movingWords(&buf, &board, given, 0));
    try std.testing.expectEqualStrings("idle", movingWords(&buf, &board, given, 1));
}

test "narrowed to a project, its Projects row wears ▸ and still draws its goal's id, title and count" {
    var board = try tickets.Board.parse(std.testing.allocator, draw_test.project_board);
    defer board.deinit();
    var shot = try draw_test.planGridPicked(&board, 140, .doing, 1);
    defer shot.app.grab.deinit(std.testing.allocator);
    const g = &shot.grid;
    const slot = plan_ctl.planSlot(&shot.app, .driving);
    const row = draw_test.rowWith(g, slot, "Shop").?;
    try std.testing.expect(g.find(row, slot.x, slot.x + slot.w, "▸") != null);
    try std.testing.expect(g.find(row, slot.x, slot.x + slot.w, "#410 menard goal") != null);
    try std.testing.expect(g.find(row, slot.x, slot.x + slot.w, "5/12") != null);
}

test "on all, a project's row draws its name, goal, count and what moves in it" {
    var board = try tickets.Board.parse(std.testing.allocator, draw_test.project_board);
    defer board.deinit();
    var shot = try draw_test.planGridOn(&board, 140, .doing);
    defer shot.app.grab.deinit(std.testing.allocator);
    const g = &shot.grid;
    const slot = plan_ctl.planSlot(&shot.app, .driving);
    const row = draw_test.rowWith(g, slot, "Shop").?;
    for ([_][]const u8{ "#410 menard goal", "5/12", "1 building" }) |want| {
        std.testing.expect(g.find(row, slot.x, slot.x + slot.w, want) != null) catch |err| {
            std.debug.print("missing {s}\n", .{want});
            return err;
        };
    }
}
