//! Making's body: its head line and repo row, the panels of counts, and under them the list of the
//! tickets of the line picked, grouped by goal, with the card of the one picked beside it. Drawn
//! inside the tab frame; its rows are the sheet's `.line` rows and, gone into a line, its ticket
//! rows. `layout` places any panels over a list and is not Making's alone.
const std = @import("std");
const theme = @import("theme.zig");
const bench = @import("parts.zig");
const app_mod = @import("app.zig");
const keys = @import("keys.zig");
const making = @import("making.zig");
const sheets = @import("plan.zig");
const tabs = @import("tabs.zig");
const draw = @import("draw.zig");
const draw_tabs = @import("draw_tabs.zig");
const plan_ctl = @import("plan_ctl.zig");
const App = app_mod.App;
const Writer = std.Io.Writer;
const cellCount = draw.cellCount;
const Ink = @FieldType(theme.Roles, "text");

pub const Rect = struct { x: u16, y: u16, w: u16, h: u16 };

const panel_w_least = 22;
const panel_w_most = 48;
const box_h_most = 10;
/// The rows of the list, its frame and all, that the panels give way for.
const list_least = 6;
/// From this width the list has the card of the ticket picked beside it.
const card_from = 100;

/// What a panel needs to show whole: the cells across and down, its frame in.
pub const Need = struct { w: u16, h: u16 };

pub const Layout = struct {
    head: u16,
    repo_row: u16,
    boxes: [making.panels.len]Rect,
    /// The panels are left out, the head line and the list kept, when the list would lose rows.
    folded: bool,
    list: Rect,
    card: ?Rect,

    /// The cells across, the list's and the card's.
    pub fn wide(lay: Layout) u16 {
        return if (lay.card) |card| card.x + card.w - lay.list.x else lay.list.w;
    }
};

/// Where the parts sit inside `inner`: the head and repo rows, the panels each as wide and tall
/// as its lines need, wrapped into rows, and the list in all the rows left, the panels folded to
/// the head line before it has fewer than `list_least`. None when `inner` is too small for the
/// list; the plan is drawn as its rail instead.
pub fn layout(inner: Rect, need: [making.panels.len]Need) ?Layout {
    const n = making.panels.len;
    if (inner.h < 2 + list_least or inner.w < 30) return null;
    var out: Layout = .{ .head = inner.y, .repo_row = inner.y + 1, .boxes = undefined, .folded = false, .list = undefined, .card = null };
    var widths: [n]u16 = undefined;
    var row_of: [n]usize = undefined;
    var row_h: [n]u16 = @splat(0);
    var row_n: [n]u16 = @splat(0);
    var row_used: [n]u16 = @splat(0);
    var row: usize = 0;
    var x: u16 = 0;
    for (need, 0..) |each, i| {
        const want = @min(@max(each.w, panel_w_least), inner.w);
        if (x > 0 and x + want > inner.w) {
            row += 1;
            x = 0;
        }
        widths[i] = want;
        row_of[i] = row;
        x += want;
        row_h[row] = @max(row_h[row], @min(each.h, box_h_most));
        row_n[row] += 1;
        row_used[row] += want;
    }
    var total: u16 = 0;
    for (row_h[0 .. row + 1]) |h| total += h;
    out.folded = 2 + total + list_least > inner.h;
    const used_h: u16 = if (out.folded) 0 else total;
    out.list = .{ .x = inner.x, .y = inner.y + 2 + used_h, .w = inner.w, .h = inner.h - 2 - used_h };
    if (inner.w >= card_from) {
        out.list.w = inner.w * 3 / 5;
        out.card = .{ .x = inner.x + out.list.w, .y = out.list.y, .w = inner.w - out.list.w, .h = out.list.h };
    }
    var y = inner.y + 2;
    var at: usize = 0;
    for (0..row + 1) |r| {
        var bx = inner.x;
        const spare = inner.w - row_used[r];
        for (0..row_n[r]) |k| {
            const bw = widths[at] + spare / row_n[r] + (if (k + 1 == row_n[r]) spare % row_n[r] else 0);
            out.boxes[at] = if (out.folded) .{ .x = 0, .y = 0, .w = 0, .h = 0 } else .{ .x = bx, .y = y, .w = bw, .h = row_h[r] };
            bx += bw;
            at += 1;
        }
        y += row_h[r];
    }
    return out;
}

/// What each of Making's panels needs, by its longest line and how many it has.
pub fn needs(app: *const App) [making.panels.len]Need {
    var out: [making.panels.len]Need = undefined;
    var ls: making.Lines = undefined;
    const scope = scopeOf(app);
    for (making.panels, 0..) |panel, i| {
        making.lines(&app.board.?, scope, panel, &ls);
        var wide: usize = cellCount(panel.title()) + 6;
        const extra: usize = switch (panel) {
            .repos => col_w[0] + col_w[1] + col_w[2] + col_w[3] + 4,
            .goals => 18,
            else => 7,
        };
        for (ls.slice()) |line| wide = @max(wide, cellCount(line.label) + extra);
        const head_rows: usize = if (panel == .repos) 1 else 0;
        out[i] = .{ .w = @intCast(@min(wide, panel_w_most)), .h = @intCast(ls.n + 2 + head_rows) };
    }
    return out;
}

/// The line the pick is on: of the panels, or the one gone into.
pub fn pickedLine(app: *const App, sheet: *const sheets.Sheet) ?struct { panel: making.Panel, line: usize } {
    const view = app.home.?;
    if (view.deepThing()) |d| if (d.kind == .line) {
        const at = tabs.lineOf(d);
        return .{ .panel = at.panel, .line = at.line };
    };
    const row = sheet.picked(view.plan_pick) orelse return null;
    if (row.kind != .line) return null;
    const at = tabs.lineRow(row.*);
    return .{ .panel = at.panel, .line = at.line };
}

fn scopeOf(app: *const App) making.Scope {
    const see = plan_ctl.planSee(app);
    return .{ .repos = see.repos, .find = see.find, .goal = see.goal };
}

/// What the counts are narrowed to, `babylon` or `no goal` or `bus · babylon`; empty for all.
fn narrowedTo(app: *const App, buf: []u8) []const u8 {
    const scope = scopeOf(app);
    var w: Writer = .fixed(buf);
    if (scope.goal) |g| {
        const given = app.board.?.plan() orelse return "";
        w.writeAll(if (g == making.no_goal or g >= given.goals.len) "no goal" else given.goals[g].name()) catch {};
    }
    if (scope.repos.len == 1 and plan_ctl.planScope(app).len != 1) w.print("{s}{s}", .{ if (w.buffered().len > 0) " \u{b7} " else "", scope.repos[0] }) catch {};
    return w.buffered();
}

/// The first row of a list of `n` that a body of `rows` shows with `at` in view.
pub fn topOf(at: usize, n: usize, rows: usize) usize {
    return sheets.windowTop(at, n, rows, 0);
}

/// A line of the list: the head of a goal's tickets, or a ticket's place in the found ones.
const Disp = union(enum) { head: u16, row: usize, gap };

/// `found` as the lines of the list: a head where the goal changes, then its tickets, a blank line
/// before each head but the first while that fits `rows`.
fn display(found: *const making.Found, rows: usize, out: []Disp) usize {
    const spaced = displayWith(found, true, out);
    return if (spaced <= rows) spaced else displayWith(found, false, out);
}

fn displayWith(found: *const making.Found, gaps: bool, out: []Disp) usize {
    var n: usize = 0;
    var last: ?u16 = null;
    for (found.slice(), 0..) |e, i| {
        if (last == null or last.? != e.goal) {
            if (gaps and last != null) {
                out[n] = .gap;
                n += 1;
            }
            out[n] = .{ .head = e.goal };
            n += 1;
            last = e.goal;
        }
        out[n] = .{ .row = i };
        n += 1;
    }
    return n;
}

/// The first line of the list shown, the ticket `pick_at` in view when the list is gone into.
fn listTop(disp: []const Disp, deep: bool, pick_at: usize, rows: usize) usize {
    if (!deep) return 0;
    for (disp, 0..) |d, i| if (d == .row and d.row == pick_at) return topOf(i, disp.len, rows);
    return 0;
}

fn goalOfEpic(given: anytype, epic: ?u32) ?usize {
    for (given.goals, 0..) |goal, i| if (goal.epic == epic) return i;
    return null;
}

/// The head line's goals, each in its colour with how many of its steps have landed; the cell
/// the next word starts at.
fn headGoals(app: *const App, w: *Writer, r: theme.Roles, x_from: usize, y: u16, end: usize, scope: making.Scope) !usize {
    const b = &app.board.?;
    const given = b.plan() orelse return x_from;
    var ls: making.Lines = undefined;
    making.lines(b, scope, .goals, &ls);
    var x = x_from;
    for (ls.slice()) |line| {
        const gi = goalOfEpic(given, line.epic orelse continue) orelse continue;
        const goal = given.goals[gi];
        var buf: [16]u8 = undefined;
        const count = std.fmt.bufPrint(&buf, " {d}/{d}", .{ line.landed, line.total }) catch "";
        const name_w = @min(cellCount(line.label), 18);
        if (x + name_w + cellCount(count) + 3 > end) break;
        try draw.sayCut(w, x, y, line.label, name_w, draw.goalHue(b, r, goal), r.panel, true);
        x += name_w;
        try bench.say(w, x, y, count, if (line.total > 0 and line.landed == line.total) r.landed else r.dim, r.panel, false);
        x += cellCount(count);
        try bench.say(w, x, y, " · ", r.dim, r.panel, false);
        x += 3;
    }
    return x;
}

/// A goal's head over its tickets in the list: its name in its colour, how far it has got.
fn groupHead(app: *const App, w: *Writer, r: theme.Roles, x: usize, y: usize, width: usize, goal: u16) !void {
    const b = &app.board.?;
    const given = b.plan() orelse return;
    try bench.fill(w, x, y, width, r.panel);
    if (goal == making.no_goal) return draw.sayCut(w, x + 1, y, "no goal", width -| 2, r.dim, r.panel, true);
    const g = given.goals[goal];
    const hue = draw.goalHue(b, r, g);
    var buf: [24]u8 = undefined;
    const count = std.fmt.bufPrint(&buf, "{d}/{d}", .{ g.landed, g.total }) catch "";
    const count_x = x + width -| (cellCount(count) + 1);
    try bench.say(w, count_x, y, count, if (g.total > 0 and g.landed == g.total) r.landed else r.text, r.panel, false);
    const filled: usize = if (g.total == 0) 0 else @intCast(@as(u64, g.landed) * 5 / g.total);
    var bar_buf: [32]u8 = undefined;
    var bw: Writer = .fixed(&bar_buf);
    for (0..5) |i| bw.writeAll(if (i < filled) "━" else "─") catch {};
    try bench.say(w, count_x -| 6, y, bw.buffered(), hue, r.panel, false);
    try draw.sayCut(w, x + 1, y, g.name(), (count_x -| 7) -| (x + 2), hue, r.panel, true);
}

pub fn paint(app: *App, w: *Writer, r: theme.Roles, lay: Layout, sheet: *const sheets.Sheet) !void {
    const view = app.home.?;
    const b = &app.board.?;
    const scope = scopeOf(app);
    const at = pickedLine(app, sheet);
    const deep = view.deep;
    const inner_x = lay.list.x;
    const inner_w = lay.wide();

    // the head: each goal's progress, the CPU, each repo's slots, and what auto started
    var head_buf: [200]u8 = undefined;
    var auto_buf: [64]u8 = undefined;
    const auto_said = making.autoWords(b, &auto_buf);
    try bench.fill(w, inner_x, lay.head, inner_w, r.panel);
    const head_end = inner_x + inner_w -| (cellCount(auto_said) + 3);
    const goals_end = try headGoals(app, w, r, inner_x + 1, lay.head, head_end, scope);
    try draw.sayCut(w, goals_end, lay.head, making.headWords(b, scope, app.epoch, &head_buf), head_end -| goals_end, r.text, r.panel, false);
    try bench.say(w, inner_x + inner_w -| (cellCount(auto_said) + 1), lay.head, auto_said, r.dim, r.panel, false);

    try repoRow(app, w, r, lay);

    var ls: making.Lines = undefined;
    if (!lay.folded) for (making.panels, 0..) |panel, i| {
        making.lines(b, scope, panel, &ls);
        try box(app, w, r, lay.boxes[i], panel, &ls, if (at) |a| (if (a.panel == panel) a.line else null) else null, deep);
    };

    // the list under: the tickets of the line picked, by goal, and beside it the card of the one picked
    const pane = lay.list;
    if (lay.card) |card| try frameBox(w, r, card, if (deep) r.text else r.dim);
    const line_at = at orelse return paintEmpty(w, r, pane);
    making.lines(b, scope, line_at.panel, &ls);
    const line = ls.items[@min(line_at.line, ls.n -| 1)];
    var found: making.Found = .{};
    making.collect(b, scope, app.epoch, line_at.panel, line_at.line, &found);
    const rows = pane.h - 2;
    try frameBox(w, r, pane, if (deep) r.text else r.dim);
    var title_buf: [96]u8 = undefined;
    const title = if (lay.folded)
        std.fmt.bufPrint(&title_buf, " {s} \u{203a} {s} \u{b7} {d} ", .{ line_at.panel.title(), line.label, found.total }) catch ""
    else
        std.fmt.bufPrint(&title_buf, " {s} \u{b7} {d} ", .{ line.label, found.total }) catch "";
    try draw.sayCut(w, pane.x + 2, pane.y, title, pane.w -| 4, if (deep) r.accent else r.text, r.panel, true);
    const pick_at: usize = if (deep) blk: {
        const first = (sheet.pickRange(.rail) orelse break :blk 0).first;
        break :blk view.plan_pick -| first;
    } else 0;
    if (found.n == 0) return bench.say(w, pane.x + 2, pane.y + 1, "nothing", r.dim, r.panel, false);
    var disp_buf: [sheets.max_rows * 2]Disp = undefined;
    const disp = disp_buf[0..display(&found, rows, &disp_buf)];
    var repo_w: usize = 0;
    for (found.items[0..found.n]) |e| repo_w = @max(repo_w, @min(cellCount(e.repo orelse ""), 12));
    const top = listTop(disp, deep, pick_at, rows);
    app.grab.pane(.{ .x = pane.x + 1, .y = pane.y + 1, .w = pane.w -| 2, .h = @intCast(rows) });
    bench.tap = .{ .grab = &app.grab, .gpa = app.gpa };
    defer bench.tap = null;
    const given = b.plan() orelse return;
    for (0..rows) |k| {
        const di = top + k;
        if (di >= disp.len) break;
        const y: u16 = pane.y + 1 + @as(u16, @intCast(k));
        switch (disp[di]) {
            .head => |goal| try groupHead(app, w, r, pane.x + 1, y, pane.w -| 2, goal),
            .gap => {},
            .row => |i| try draw_tabs.rowLineWith(app, w, r, tabs.entryRow(given, found.items[i].ticket, null), pane.x + 3, y, pane.w -| 4, deep and i == pick_at, repo_w),
        }
    }
    if (top + rows < disp.len) {
        var more: [24]u8 = undefined;
        const said = std.fmt.bufPrint(&more, " \u{2193} {d} more ", .{disp.len - (top + rows)}) catch "";
        try bench.say(w, pane.x + pane.w -| (cellCount(said) + 2), pane.y + pane.h - 1, said, r.dim, r.panel, false);
    }
    if (lay.card) |card| if (deep) if (sheet.picked(view.plan_pick)) |row| if (row.ticket != null) {
        app.grab.pane(.{ .x = card.x + 1, .y = card.y + 1, .w = card.w -| 2, .h = card.h -| 2 });
        try draw_tabs.cardPane(app, w, r, row, card.x, card.y + 1, card.w -| 1, card.h -| 2);
    };
}

fn paintEmpty(w: *Writer, r: theme.Roles, pane: Rect) !void {
    try frameBox(w, r, pane, r.dim);
}

pub fn frameBox(w: *Writer, r: theme.Roles, rect: Rect, edge: anytype) !void {
    try bench.say(w, rect.x, rect.y, "╭", edge, r.panel, false);
    try draw.repeat(w, rect.x + 1, rect.y, "─", rect.w -| 2, edge, r.panel);
    try bench.say(w, rect.x + rect.w - 1, rect.y, "╮", edge, r.panel, false);
    for (rect.y + 1..rect.y + rect.h - 1) |y| {
        try bench.say(w, rect.x, y, "│", edge, r.panel, false);
        try bench.fill(w, rect.x + 1, y, rect.w -| 2, r.panel);
        try bench.say(w, rect.x + rect.w - 1, y, "│", edge, r.panel, false);
    }
    try bench.say(w, rect.x, rect.y + rect.h - 1, "╰", edge, r.panel, false);
    try draw.repeat(w, rect.x + 1, rect.y + rect.h - 1, "─", rect.w -| 2, edge, r.panel);
    try bench.say(w, rect.x + rect.w - 1, rect.y + rect.h - 1, "╯", edge, r.panel, false);
}

/// The cells of a repos panel's columns, right to left: parked, next, moving, slots.
const col_w = [_]u16{ 7, 6, 7, 7 };

pub fn box(app: *App, w: *Writer, r: theme.Roles, rect: Rect, panel: making.Panel, ls: *const making.Lines, picked: ?usize, deep: bool) !void {
    const focused = picked != null;
    const edge = if (focused and !deep) r.text else r.dim;
    try frameBox(w, r, rect, edge);
    var title_buf: [96]u8 = undefined;
    var narrow_buf: [64]u8 = undefined;
    const narrow = if (panel == .where or panel == .why or panel == .look) narrowedTo(app, &narrow_buf) else "";
    const title = if (narrow.len > 0)
        std.fmt.bufPrint(&title_buf, " {s} \u{b7} {s} ", .{ panel.title(), narrow }) catch ""
    else
        std.fmt.bufPrint(&title_buf, " {s} ", .{panel.title()}) catch "";
    try draw.sayCut(w, rect.x + 2, rect.y, title, rect.w -| 4, if (focused) r.accent else r.dim, r.panel, true);
    const head_rows: u16 = if (panel == .repos) 1 else 0;
    const rows: usize = rect.h - 2 - head_rows;
    const inner_x = rect.x + 1;
    const inner_w = rect.w -| 2;
    if (panel == .repos and rect.h > 2) {
        var x: usize = inner_x + inner_w;
        const names = [_][]const u8{ "parked", "next", "moving", "slots" };
        for (col_w, names) |cw, name| {
            x -|= cw;
            try bench.say(w, x + cw - cellCount(name) - 1, rect.y + 1, name, r.dim, r.panel, false);
        }
    }
    if (ls.n == 0) return;
    const top = topOf(picked orelse 0, ls.n, rows);
    for (0..rows) |k| {
        const i = top + k;
        if (i >= ls.n) break;
        const y: u16 = rect.y + 1 + head_rows + @as(u16, @intCast(k));
        const line = ls.items[i];
        const lit = picked == i;
        const bg = if (lit) r.raised else r.panel;
        try bench.fill(w, inner_x, y, inner_w, bg);
        if (lit) try bench.say(w, inner_x, y, "▌", if (deep) r.dim else r.accent, bg, true);
        var right_w: usize = 0;
        if (panel == .repos) {
            var x: usize = inner_x + inner_w;
            var buf: [4][16]u8 = undefined;
            const cap = line.cap;
            const cells = [_][]const u8{
                std.fmt.bufPrint(&buf[0], "{d}", .{line.parked}) catch "",
                std.fmt.bufPrint(&buf[1], "{d}", .{line.next}) catch "",
                std.fmt.bufPrint(&buf[2], "{d}", .{line.moving orelse 0}) catch "",
                if (cap) |c| std.fmt.bufPrint(&buf[3], "{d}/{d}", .{ line.moving orelse 0, c }) catch "" else "-",
            };
            const nums = [_]usize{ line.parked, line.next, line.moving orelse 0, line.moving orelse 0 };
            for (col_w, cells, nums) |cw, text, n| {
                x -|= cw;
                try bench.say(w, x + cw - cellCount(text) - 1, y, text, if (n == 0) r.dim else r.text, bg, false);
                right_w += cw;
            }
            const hue = draw.repoHue(r, line.repo).hue;
            try bench.say(w, inner_x + 1, y, "▌", hue, bg, true);
            try draw.sayCut(w, inner_x + 3, y, line.label, inner_w -| (right_w + 4), hue, bg, false);
            continue;
        }
        var count_buf: [24]u8 = undefined;
        const count = if (line.moving) |m| std.fmt.bufPrint(&count_buf, "{d}/{d}", .{ m, line.count }) catch "" else std.fmt.bufPrint(&count_buf, "{d}", .{line.count}) catch "";
        const hue = lineHue(app, r, panel, i, line);
        const count_ink = if (line.moving) |m| (if (m == 0) r.dim else hue) else if (line.count == 0) r.dim else hue;
        try bench.say(w, inner_x + inner_w -| (cellCount(count) + 1), y, count, count_ink, bg, false);
        right_w = cellCount(count) + 1;
        if (panel == .goals and line.total > 0) {
            var done_buf: [16]u8 = undefined;
            const done = std.fmt.bufPrint(&done_buf, "{d}/{d}", .{ line.landed, line.total }) catch "";
            const done_x = inner_x + inner_w -| (right_w + cellCount(done) + 1);
            try bench.say(w, done_x, y, done, if (line.landed == line.total) r.landed else r.dim, bg, false);
            right_w += cellCount(done) + 1;
        }
        var label_room = inner_w -| (right_w + 3);
        if (line.paused and label_room > 12) {
            try bench.say(w, inner_x + inner_w -| (right_w + 8), y, "paused", r.you, bg, false);
            label_room -|= 7;
        }
        try draw.sayCut(w, inner_x + 2, y, line.label, label_room, if (line.count == 0 and line.moving == null) r.dim else hue, bg, false);
    }
}

/// The colour a line of a panel says itself in: a goal's own, the stage a place stands for, amber
/// for what holds a ticket back on a limit or on the human, blue-grey for what waits on a ticket,
/// red for what is sent back; dim when nothing is on it.
fn lineHue(app: *const App, r: theme.Roles, panel: making.Panel, i: usize, line: making.Line) Ink {
    if (line.count == 0 and line.moving == null) return r.dim;
    const b = &app.board.?;
    return switch (panel) {
        .goals => if (line.epic) |epic| (if (goalOfEpic(b.plan() orelse return r.text, epic)) |gi| draw.goalHue(b, r, b.plan().?.goals[gi]) else r.text) else if (i == 0) r.text else r.dim,
        .where => switch (i) {
            0 => r.building,
            1 => r.queued,
            2, 3, 4 => r.checking,
            5 => r.failed,
            else => r.you,
        },
        .why => switch (i) {
            1, 2 => r.queued,
            else => r.you,
        },
        .look => switch (i) {
            0 => r.queued,
            1 => r.you,
            else => r.failed,
        },
        else => r.text,
    };
}

/// The repo row: `all` and each repo, the one the panels are narrowed to marked.
fn repoRow(app: *const App, w: *Writer, r: theme.Roles, lay: Layout) !void {
    const view = app.home.?;
    const y = lay.repo_row;
    try bench.fill(w, lay.list.x, y, lay.wide(), r.panel);
    var x: usize = lay.list.x + 1;
    var spans: [64]Span = undefined;
    const n = repoSpans(app, lay, &spans);
    for (spans[0..n], 0..) |span, i| {
        const on = i == view.making_repo;
        const name = if (i == 0) "all" else plan_ctl.repoRow(app)[i - 1];
        if (i > 0) try bench.say(w, x - 2, y, "·", r.dim, r.panel, false);
        var buf: [48]u8 = undefined;
        const label = std.fmt.bufPrint(&buf, " {s} ", .{name}) catch "";
        const hue = draw.repoHue(r, if (i == 0) null else name).hue;
        try draw.sayCut(w, span.x, y, label, span.w, if (on) r.on_accent else if (i == 0) r.text else hue, if (on) r.accent else r.panel, on);
        x = span.x + span.w + 2;
    }
    const hint = "[ ] repo";
    const room_end = lay.list.x + lay.wide();
    if (x + hint.len + 2 < room_end) try bench.say(w, room_end -| (hint.len + 1), y, hint, r.dim, r.panel, false);
}

const Span = struct { x: u16, w: u16 };

/// Where each name of the repo row sits (`all` first): its first cell and its width.
fn repoSpans(app: *const App, lay: Layout, out: *[64]Span) usize {
    const names = plan_ctl.repoRow(app);
    var x: u16 = lay.list.x + 1;
    const end = lay.list.x + lay.wide() -| 10;
    var n: usize = 0;
    var i: usize = 0;
    while (i <= names.len and n < out.len) : (i += 1) {
        const name = if (i == 0) "all" else names[i - 1];
        const wd: u16 = @intCast(cellCount(name) + 2);
        if (x + wd > end) break;
        out[n] = .{ .x = x, .w = wd };
        n += 1;
        x += wd + 2;
    }
    return n;
}

/// A click inside Making's body: a name of the repo row, a line of a panel, a ticket of the
/// list under. Whether it was one.
pub fn click(app: *App, sheet: *const sheets.Sheet, lay: Layout, m: keys.Mouse) !bool {
    const view = &app.home.?;
    if (m.y == lay.repo_row) {
        var spans: [64]Span = undefined;
        const n = repoSpans(app, lay, &spans);
        for (spans[0..n], 0..) |span, i| if (m.x >= span.x and m.x < span.x + span.w) {
            view.making_repo = i;
            app.dirty = true;
            var fresh: sheets.Sheet = undefined;
            if (plan_ctl.planSheet(app, &fresh)) view.plan_pick = @min(view.plan_pick, fresh.picks -| 1);
            return true;
        };
        return true;
    }
    const scope = scopeOf(app);
    const at = pickedLine(app, sheet);
    if (!lay.folded) for (making.panels, 0..) |panel, i| {
        const rect = lay.boxes[i];
        if (m.x < rect.x or m.x >= rect.x + rect.w or m.y <= rect.y or m.y + 1 >= rect.y + rect.h) continue;
        var ls: making.Lines = undefined;
        making.lines(&app.board.?, scope, panel, &ls);
        const head_rows: u16 = if (panel == .repos) 1 else 0;
        if (m.y < rect.y + 1 + head_rows) return true;
        const picked: ?usize = if (at) |a| (if (a.panel == panel) a.line else null) else null;
        const top = topOf(picked orelse 0, ls.n, rect.h - 2 - head_rows);
        const line = top + (m.y - rect.y - 1 - head_rows);
        if (line >= ls.n) return true;
        _ = plan_ctl.comeBack(app);
        var fresh: sheets.Sheet = undefined;
        if (!plan_ctl.planSheet(app, &fresh)) return true;
        for (fresh.rows[0..fresh.n]) |row| {
            if (row.kind != .line or row.item != tabs.lineItem(panel, line)) continue;
            const again = view.plan_pick == row.pick.? and !view.deep;
            view.plan_pick = row.pick.?;
            plan_ctl.keepGoal(app);
            app.dirty = true;
            if (again) _ = plan_ctl.goDeeper(app);
            return true;
        }
        return true;
    };
    const pane = lay.list;
    if (m.x > pane.x and m.x + 1 < pane.x + pane.w and m.y > pane.y and m.y + 1 < pane.y + pane.h) {
        const line_at = at orelse return true;
        var found: making.Found = .{};
        making.collect(&app.board.?, scope, app.epoch, line_at.panel, line_at.line, &found);
        const rows = pane.h - 2;
        const first = (sheet.pickRange(.rail) orelse return true).first;
        const pick_at = if (view.deep) view.plan_pick -| first else 0;
        var disp_buf: [sheets.max_rows * 2]Disp = undefined;
        const disp = disp_buf[0..display(&found, rows, &disp_buf)];
        const di = listTop(disp, view.deep, pick_at, rows) + (m.y - pane.y - 1);
        if (di >= disp.len) return true;
        const i = switch (disp[di]) {
            .head, .gap => return true,
            .row => |i| i,
        };
        if (!view.deep) {
            if (!plan_ctl.goDeeper(app)) return true;
            var fresh: sheets.Sheet = undefined;
            if (!plan_ctl.planSheet(app, &fresh)) return true;
            const f = (fresh.pickRange(.rail) orelse return true).first;
            view.plan_pick = f + i;
            app.dirty = true;
            return true;
        }
        const again = view.plan_pick == first + i;
        view.plan_pick = first + i;
        app.dirty = true;
        if (again) if (sheet.picked(view.plan_pick)) |row| try plan_ctl.planAct(app, row, "\r");
        return true;
    }
    return false;
}

test "the panels fold to the head line when the list would get under its least rows" {
    const need: [making.panels.len]Need = @splat(.{ .w = 30, .h = 8 });
    const tall = layout(.{ .x = 0, .y = 0, .w = 120, .h = 40 }, need).?;
    try std.testing.expect(!tall.folded);
    const short = layout(.{ .x = 0, .y = 0, .w = 120, .h = 16 }, need).?;
    try std.testing.expect(short.folded);
}
