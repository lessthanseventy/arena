//! Making's body: its head line and repo row, the panels of counts, and under them the list of the
//! tickets of the line picked, grouped by goal, with the card of the one picked beside it. Drawn
//! inside the tab frame; its rows are the sheet's `.line` rows and, gone into a line, its ticket
//! rows. `layout` places any panels over a list and is not Making's alone.
const std = @import("std");
const theme = @import("theme.zig");
const bench = @import("parts.zig");
const app_mod = @import("app.zig");
const keys = @import("keys.zig");
const tickets = @import("board.zig");
const making = @import("making.zig");
const mades = @import("made.zig");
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
const box_h_most = 12;
/// The rows of the list, its frame and all, that the panels give way for.
const list_least = 6;
/// From this width the list has the card of the ticket picked beside it.
const card_from = 100;

/// What a panel needs to show whole: the cells across and down, its frame in.
pub const Need = struct { w: u16, h: u16 };

pub const Layout = struct {
    head: u16,
    repo_row: u16,
    boxes: [making.max_panels]Rect,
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
pub fn layout(inner: Rect, need: []const Need) ?Layout {
    const n = making.max_panels;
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

/// The panels the tab shown draws: Making's, Want's or Made's.
pub fn panelsOf(app: *const App) []const making.Panel {
    return switch (plan_ctl.tabShown(app)) {
        .want => &making.want_panels,
        .made => &making.made_panels,
        else => &making.panels,
    };
}

/// What each of the panels needs, by its longest line and how many it has.
pub fn needs(app: *const App, out: *[making.max_panels]Need) []const Need {
    var ls: making.Lines = undefined;
    const scope = scopeOf(app);
    const panels = panelsOf(app);
    for (panels, 0..) |panel, i| {
        making.lines(&app.board.?, scope, panel, &ls);
        var wide: usize = cellCount(panel.title()) + 6;
        const extra: usize = switch (panel) {
            .goals => 18,
            else => 7,
        };
        for (ls.slice()) |line| wide = @max(wide, cellCount(line.label) + extra);
        out[i] = .{ .w = @intCast(@min(wide, panel_w_most)), .h = @intCast(ls.n + 2) };
    }
    return out[0..panels.len];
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
    return .{ .repos = see.repos, .find = see.find, .goal = see.goal, .epoch = see.epoch };
}

/// The count of `line` with the goal narrowing lifted, found by its label and goal because the
/// lines themselves change with the narrowing; null where the wide lines hold no such line.
fn wideCount(b: *const tickets.Board, scope: making.Scope, panel: making.Panel, line: making.Line) ?usize {
    var wide = scope;
    wide.goal = null;
    var all: making.Lines = undefined;
    making.lines(b, wide, panel, &all);
    for (all.items[0..all.n]) |l| {
        if (l.epic == line.epic and std.mem.eql(u8, l.label, line.label)) return l.count;
    }
    return null;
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

/// Slot of the list, or of the board's rail, in `App.wheel_top`; a panel's is its enum value.
pub const list_slot = 15;

/// The first row a part of `n` rows shows in a body of `rows`: where the wheel left it while the
/// pick has not moved, else `natural`, which follows the pick.
pub fn shownTop(app: *const App, slot: usize, natural: usize, n: usize, rows: usize) usize {
    if (app.wheel_pick != app.home.?.plan_pick) return natural;
    return if (app.wheel_top[slot]) |t| @min(t, n -| rows) else natural;
}

/// The wheel moves a part's view `by` rows, from where it shows now, without touching the pick.
/// Nothing moves when all of it is in view.
pub fn wheelTo(app: *App, slot: usize, shown: usize, n: usize, rows: usize, down: bool) void {
    const pick = app.home.?.plan_pick;
    if (app.wheel_pick != pick) {
        app.wheel_top = @splat(null);
        app.wheel_pick = pick;
    }
    if (n <= rows) return;
    const to = if (down) @min(shown + wheel_rows, n - rows) else shown -| wheel_rows;
    if (to == shown) return;
    app.wheel_top[slot] = to;
    app.dirty = true;
}

const wheel_rows = 3;

fn within(rect: Rect, m: keys.Mouse) bool {
    return m.x >= rect.x and m.x < rect.x + rect.w and m.y >= rect.y and m.y < rect.y + rect.h;
}

/// A vertical wheel step over Making's panels, list or card scrolls the one under the pointer,
/// leaving the pick and the keys where they are. False where the layout draws none of them.
pub fn wheel(app: *App, sheet: *const sheets.Sheet, lay: Layout, m: keys.Mouse) bool {
    const down = m.code & 1 != 0;
    const scope = scopeOf(app);
    const at = pickedLine(app, sheet);
    if (!lay.folded) for (panelsOf(app), 0..) |panel, i| {
        const rect = lay.boxes[i];
        if (!within(rect, m)) continue;
        var ls: making.Lines = undefined;
        making.lines(&app.board.?, scope, panel, &ls);
        const picked: ?usize = if (at) |a| (if (a.panel == panel) a.line else null) else null;
        const rows: usize = rect.h -| 2;
        const slot = @backingInt(panel);
        wheelTo(app, slot, shownTop(app, slot, topOf(picked orelse 0, ls.n, rows), ls.n, rows), ls.n, rows, down);
        return true;
    };
    if (lay.card) |card| if (within(card, m)) {
        plan_ctl.paneScroll(app, wheel_rows, down);
        return true;
    };
    if (!within(lay.list, m)) return false;
    const line_at = at orelse return true;
    var found: making.Found = .{};
    making.collect(&app.board.?, scope, app.epoch, line_at.panel, line_at.line, &found);
    const rows = lay.list.h -| 2;
    const first = (sheet.pickRange(.rail) orelse return true).first;
    const pick_at = if (app.home.?.deep) app.home.?.plan_pick -| first else 0;
    var disp_buf: [sheets.max_rows * 2]Disp = undefined;
    const disp = disp_buf[0..display(&found, rows, &disp_buf)];
    wheelTo(app, list_slot, listTop(app, disp, app.home.?.deep, pick_at, rows), disp.len, rows, down);
    return true;
}

/// A line of the list: the head of a goal's tickets, or a ticket's place in the found ones.
const Disp = union(enum) { head: u16, row: usize, gap, box: usize };

/// `found` as the lines of the list: a head where the goal changes, then its tickets, a blank line
/// before each head but the first while that fits `rows`.
fn display(found: *const making.Found, rows: usize, out: []Disp) usize {
    const spaced = displayWith(found, true, out);
    return if (spaced <= rows) spaced else displayWith(found, false, out);
}

fn displayWith(found: *const making.Found, gaps: bool, out: []Disp) usize {
    var n: usize = 0;
    var last: ?u16 = null;
    var boxed: u32 = 0;
    for (found.slice(), 0..) |e, i| {
        if (found.flat and e.group != boxed) {
            boxed = e.group;
            if (boxed != 0) {
                out[n] = .{ .box = i };
                n += 1;
            }
        }
        if (!found.flat and (last == null or last.? != e.goal)) {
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
fn listTop(app: *const App, disp: []const Disp, deep: bool, pick_at: usize, rows: usize) usize {
    const natural = natural: {
        if (!deep) break :natural 0;
        for (disp, 0..) |d, i| if (d == .row and d.row == pick_at) break :natural topOf(i, disp.len, rows);
        break :natural 0;
    };
    return shownTop(app, list_slot, natural, disp.len, rows);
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
    if (plan_ctl.tabShown(app) == .making) {
        const goals_end = try headGoals(app, w, r, inner_x + 1, lay.head, head_end, scope);
        try draw.sayCut(w, goals_end, lay.head, making.headWords(b, scope, app.epoch, &head_buf), head_end -| goals_end, r.text, r.panel, false);
    }
    if (plan_ctl.tabShown(app) == .made) if (b.release()) |rel| {
        try draw.sayCut(w, inner_x + 1, lay.head, mades.releaseWords(rel, &head_buf), head_end -| (inner_x + 1), if (rel.done) r.landed else r.text, r.panel, false);
    };
    try bench.say(w, inner_x + inner_w -| (cellCount(auto_said) + 1), lay.head, auto_said, r.dim, r.panel, false);

    try repoRow(app, w, r, lay);

    var ls: making.Lines = undefined;
    if (!lay.folded) for (panelsOf(app), 0..) |panel, i| {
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
    var title_buf: [160]u8 = undefined;
    var tw: Writer = .fixed(&title_buf);
    if (lay.folded) tw.print(" {s} \u{203a}", .{line_at.panel.title()}) catch {};
    tw.print(" {s} \u{b7} {d}", .{ line.label, found.total }) catch {};
    // narrowed to a goal, the list says of how many and to what, so a small count is not read as all
    if (scope.goal != null and line_at.panel != .goals) {
        if (wideCount(b, scope, line_at.panel, line)) |of| {
            var narrow_buf: [64]u8 = undefined;
            tw.print(" of {d} \u{b7} \u{25c6} {s}", .{ of, narrowedTo(app, &narrow_buf) }) catch {};
        }
    }
    tw.writeAll(" ") catch {};
    const title = tw.buffered();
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
    const top = listTop(app, disp, deep, pick_at, rows);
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
            .box => |i| {
                try bench.fill(w, pane.x + 1, y, pane.w -| 2, r.panel);
                try draw.sayCut(w, pane.x + 2, y, "\u{256d}", 1, r.dim, r.panel, false);
                try draw.sayCut(w, pane.x + 4, y, found.items[i].head, pane.w -| 6, r.accent, r.panel, true);
            },
            .row => |i| {
                const grouped = found.items[i].group != 0;
                var row = tabs.listRow(given, line_at.panel, found.items[i].ticket, null);
                row.depth = found.items[i].depth;
                try draw_tabs.rowLineWith(app, w, r, row, pane.x + 3, y, pane.w -| 4, deep and i == pick_at, repo_w);
                if (grouped) try bench.say(w, pane.x + 2, y, "\u{2502}", r.dim, r.panel, false);
            },
        }
    }
    if (top + rows < disp.len) {
        var more: [24]u8 = undefined;
        const said = std.fmt.bufPrint(&more, " \u{2193} {d} more ", .{disp.len - (top + rows)}) catch "";
        try bench.say(w, pane.x + pane.w -| (cellCount(said) + 2), pane.y + pane.h - 1, said, r.dim, r.panel, false);
    }
    if (lay.card) |card| {
        const picked: ?sheets.Row = if (deep) (if (sheet.picked(view.plan_pick)) |row| row.* else null) else null;
        const shown: sheets.Row = if (picked) |row| row else tabs.listRow(given, line_at.panel, found.items[0].ticket, null);
        if (shown.ticket != null) {
            app.grab.pane(.{ .x = card.x + 1, .y = card.y + 1, .w = card.w -| 2, .h = card.h -| 2 });
            try draw_tabs.cardPane(app, w, r, &shown, card.x, card.y + 1, card.w -| 1, card.h -| 2);
        }
    }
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

pub fn box(app: *App, w: *Writer, r: theme.Roles, rect: Rect, panel: making.Panel, ls: *const making.Lines, picked: ?usize, deep: bool) !void {
    const focused = picked != null;
    const edge = if (focused and !deep) r.text else r.dim;
    try frameBox(w, r, rect, edge);
    var title_buf: [96]u8 = undefined;
    var narrow_buf: [64]u8 = undefined;
    const narrow = if (panel == .where) narrowedTo(app, &narrow_buf) else "";
    const title = if (narrow.len > 0)
        std.fmt.bufPrint(&title_buf, " {s} \u{b7} {s} ", .{ panel.title(), narrow }) catch ""
    else
        std.fmt.bufPrint(&title_buf, " {s} ", .{panel.title()}) catch "";
    try draw.sayCut(w, rect.x + 2, rect.y, title, rect.w -| 4, if (focused) r.accent else r.dim, r.panel, true);
    const rows: usize = rect.h - 2;
    const inner_x = rect.x + 1;
    const inner_w = rect.w -| 2;
    if (ls.n == 0) return;
    const top = shownTop(app, @backingInt(panel), topOf(picked orelse 0, ls.n, rows), ls.n, rows);
    for (0..rows) |k| {
        const y: u16 = rect.y + 1 + @as(u16, @intCast(k));
        const i = top + k;
        if (i >= ls.n) break;
        const line = ls.items[i];
        const bg = try bench.pickRow(w, r, inner_x, y, inner_w, if (picked != i) .none else if (deep) .resting else .focused);
        var right_w: usize = 0;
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
            0 => r.queued,
            1 => r.building,
            2, 3, 4, 5 => r.checking,
            else => r.landed,
        },
        .verdicts => switch (i) {
            0 => r.you,
            1 => r.landed,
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
    if (!lay.folded) for (panelsOf(app), 0..) |panel, i| {
        const rect = lay.boxes[i];
        if (m.x < rect.x or m.x >= rect.x + rect.w or m.y <= rect.y or m.y + 1 >= rect.y + rect.h) continue;
        var ls: making.Lines = undefined;
        making.lines(&app.board.?, scope, panel, &ls);
        if (m.y < rect.y + 1) return true;
        const picked: ?usize = if (at) |a| (if (a.panel == panel) a.line else null) else null;
        const rows: usize = rect.h - 2;
        const top = shownTop(app, @backingInt(panel), topOf(picked orelse 0, ls.n, rows), ls.n, rows);
        const at_row = m.y - rect.y - 1;
        const line = top + at_row;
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
        const di = listTop(app, disp, view.deep, pick_at, rows) + (m.y - pane.y - 1);
        if (di >= disp.len) return true;
        const i = switch (disp[di]) {
            .head, .gap, .box => return true,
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
    const tall = layout(.{ .x = 0, .y = 0, .w = 120, .h = 40 }, &need).?;
    try std.testing.expect(!tall.folded);
    const short = layout(.{ .x = 0, .y = 0, .w = 120, .h = 15 }, &need).?;
    try std.testing.expect(short.folded);
}

test "the wide count of a narrowed line is found by its label, and none where no such line is" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"Aaa","short":"Aaa","status":"doing","phase":"building"},
        \\{"id":2,"repo":"arena","title":"Bbb","short":"Bbb","status":"doing","phase":"building"},
        \\{"id":10,"repo":"arena","kind":"epic","status":"doing","title":"goal A"},
        \\{"id":20,"repo":"arena","kind":"epic","status":"doing","title":"goal B"}],
        \\"plan":{"now":[],"next":[],"ideas":[],"goals":[
        \\{"epic":10,"title":"goal A","total":1,"landed":0,"steps":[{"ticket":1,"state":"building"}]},
        \\{"epic":20,"title":"goal B","total":1,"landed":0,"steps":[{"ticket":2,"state":"building"}]}]}}
    );
    defer board.deinit();
    const narrowed: making.Scope = .{ .goal = 1 };
    var ls: making.Lines = undefined;
    making.lines(&board, narrowed, .where, &ls);
    var building: ?making.Line = null;
    for (ls.items[0..ls.n]) |l| if (std.mem.eql(u8, l.label, "building")) {
        building = l;
    };
    try std.testing.expectEqual(@as(usize, 1), building.?.count);
    try std.testing.expectEqual(@as(?usize, 2), wideCount(&board, narrowed, .where, building.?));
    try std.testing.expectEqual(@as(?usize, null), wideCount(&board, narrowed, .where, .{ .label = "no such line" }));
}

test "a narrowed backlog line's wide count is its own line's, found by its goal, not the line at its place" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"backlog":[
        \\{"id":1,"repo":"arena","title":"a1","status":"backlog","epic_id":10},
        \\{"id":2,"repo":"arena","title":"a2","status":"backlog","epic_id":20},
        \\{"id":3,"repo":"arena","title":"a3","status":"backlog","epic_id":20},
        \\{"id":4,"repo":"arena","title":"a4","status":"backlog"}],
        \\"plan":{"now":[],"next":[],"ideas":[],"goals":[
        \\{"epic":10,"title":"goal A","total":1,"landed":0,"steps":[]},
        \\{"epic":20,"title":"goal B","total":2,"landed":0,"steps":[]}]}}
    );
    defer board.deinit();
    const narrowed: making.Scope = .{ .goal = 1 };
    var ls: making.Lines = undefined;
    making.lines(&board, narrowed, .backlog, &ls);
    var b_line: ?making.Line = null;
    for (ls.items[0..ls.n]) |l| if (std.mem.eql(u8, l.label, "goal B")) {
        b_line = l;
    };
    try std.testing.expectEqual(@as(?usize, 2), wideCount(&board, narrowed, .backlog, b_line.?));
    try std.testing.expectEqual(@as(?usize, null), wideCount(&board, narrowed, .backlog, .{ .label = "goal Z", .epic = 99 }));
}
