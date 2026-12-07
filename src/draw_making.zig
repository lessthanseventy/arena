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
const flight = @import("rollup.zig");
const tickets_mod = @import("board.zig");
const plan_ctl = @import("plan_ctl.zig");
const win_move = @import("win_move.zig");
const review_mod = @import("review.zig");
const text_mod = @import("text.zig");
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
/// From this inner width (195: a 200-cell screen less the plan's own 5 border and margin cells) the review pane is a third column, 62 cells across; under it the pane is the
/// lower half of the card's column.
pub const review_from = 195;
const review_w = 62;
/// The card's column keeps this many rows to stack the review pane under the card.
const stack_least = 14;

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
    review: ?Rect = null,

    /// The cells across, the list's, the card's and the review pane's.
    pub fn wide(lay: Layout) u16 {
        if (lay.review) |pane| return pane.x + pane.w - lay.list.x;
        return if (lay.card) |card| card.x + card.w - lay.list.x else lay.list.w;
    }
};

/// Where the parts sit inside `inner`: the head and repo rows, the panels each as wide and tall
/// as its lines need, wrapped into rows, and the list in all the rows left, the panels folded to
/// the head line before it has fewer than `list_least`. None when `inner` is too small for the
/// list; the plan is drawn as its rail instead.
pub fn layout(inner: Rect, need: []const Need, with_review: bool) ?Layout {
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
        if (!with_review) {} else if (inner.w >= review_from) {
            out.list.w = (inner.w - review_w) * 3 / 5;
            const card_w = inner.w - review_w - out.list.w;
            out.card = .{ .x = inner.x + out.list.w, .y = out.list.y, .w = card_w, .h = out.list.h };
            out.review = .{ .x = inner.x + out.list.w + card_w, .y = out.list.y, .w = review_w, .h = out.list.h };
        } else if (out.list.h >= stack_least) {
            const top = out.list.h / 2;
            const card = out.card.?;
            out.card = .{ .x = card.x, .y = card.y, .w = card.w, .h = top };
            out.review = .{ .x = card.x, .y = card.y + top, .w = card.w, .h = card.h - top };
        }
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
        out[i] = if (panel == .plans)
            .{ .w = std.math.maxInt(u16), .h = @intCast(@max(ls.n, 1) + 2) }
        else
            .{ .w = @intCast(@min(wide, panel_w_most)), .h = @intCast(ls.n + 2) };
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
    return plan_ctl.planSee(app).scope();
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

/// What the counts are narrowed to, `babylon` or `bus · babylon`; empty for all.
fn narrowedTo(app: *const App, buf: []u8) []const u8 {
    const scope = scopeOf(app);
    var w: Writer = .fixed(buf);
    if (scope.goal) |g| {
        const given = app.board.?.plan() orelse return "";
        if (g < given.goals.len) w.writeAll(given.goals[g].name()) catch {};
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
    if (lay.review) |pane| if (within(pane, m)) {
        if (down) app.review.scroll += wheel_rows else app.review.scroll -|= wheel_rows;
        app.dirty = true;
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
    var disp_buf: [disp_max]Disp = undefined;
    const disp = disp_buf[0..display(&found, app.board.?.plan().?, foldOf(app, scope, line_at), rows, &disp_buf)];
    wheelTo(app, list_slot, listTop(app, disp, app.home.?.deep, pick_at, rows), disp.len, rows, down);
    return true;
}

/// A line of the list: the head of a goal's tickets (with its place among what the keys can be
/// on, none for the head of no goal), the line under a folded head that says what the goal is
/// doing, the line of a parent goal over its child goals' heads (never picked), or a ticket's
/// place in the found ones and among what the keys can be on.
const Disp = union(enum) {
    head: struct { goal: u16, pick: ?usize, folded: bool, nested: bool, open: bool },
    parent: u16,
    sub: u16,
    row: struct { i: usize, pick: usize },
    gap,
    box: usize,
    /// Made's second row of a goal: how its tickets in the list were tried.
    tally: usize,
    /// Up next's first line: what the next free slot takes.
    starts,
};

/// A found ticket opens at most five lines: a gap, its goal's parent line, its goal's head, the
/// line under the head and the ticket's own row; up next opens with one more, its starts-next line.
const disp_max = sheets.max_rows * 5 + 1;

fn foldOf(app: *const App, scope: making.Scope, at: anytype) making.Fold {
    return .{ .folds = &app.folds, .key = making.foldKey(scope.repos, scope.goal, at.panel, at.line) };
}

/// The place among what the keys can be on of line `di` of the list, the head's for the line under it.
fn pickOf(disp: []const Disp, di: usize) ?usize {
    return switch (disp[di]) {
        .head => |h| h.pick,
        .row => |r| r.pick,
        .sub => if (di > 0) pickOf(disp, di - 1) else null,
        .parent => null,
        else => null,
    };
}

/// `found` as the lines of the list: a head where the goal changes, then its tickets unless the
/// head is folded, a blank line before each head but the first while that fits `rows`.
fn display(found: *const making.Found, given: *const @import("board.zig").Plan, fold: making.Fold, rows: usize, out: []Disp) usize {
    const spaced = displayWith(found, given, fold, true, out);
    return if (spaced <= rows) spaced else displayWith(found, given, fold, false, out);
}

fn displayWith(found: *const making.Found, given: *const @import("board.zig").Plan, fold: making.Fold, gaps: bool, out: []Disp) usize {
    var n: usize = 0;
    var last: ?u16 = null;
    var last_top: ?usize = null;
    // the epics whose head or parent line the top goal's group has drawn: each is drawn once
    var drawn: [16]u32 = undefined;
    var drawn_n: usize = 0;
    var boxed: u32 = 0;
    var pick: usize = 0;
    if (found.starts) {
        out[n] = .starts;
        n += 1;
    }
    for (found.slice(), 0..) |e, i| {
        if (found.flat and e.group != boxed and !found.one_goal) {
            boxed = e.group;
            if (found.goals and gaps and n > 0) {
                out[n] = .gap;
                n += 1;
            }
            if (boxed != 0) {
                out[n] = .{ .box = i };
                n += 1;
            }
            if (found.goals) {
                out[n] = .{ .tally = i };
                n += 1;
            }
        }
        // a ticket in no goal gets no head, so it would read as the last goal's row; babylon (#3063) sends none
        if (!found.flat and e.goal == making.no_goal) last = e.goal else if (!found.flat and (last == null or last.? != e.goal)) {
            if (gaps and last != null) {
                out[n] = .gap;
                n += 1;
            }
            const folded = making.isFolded(found, given, fold, e.goal);
            const parent_epic: ?u32 = given.goals[e.goal].goal;
            const parent_at = if (parent_epic) |epic| goalOfEpic(given, epic) else null;
            const top = topGoal(given, e.goal);
            if (last_top != top) drawn_n = 0;
            last_top = top;
            if (parent_at) |pi| if (std.mem.indexOfScalar(u32, drawn[0..drawn_n], parent_epic.?) == null) {
                out[n] = .{ .parent = @intCast(pi) };
                n += 1;
                if (drawn_n < drawn.len) {
                    drawn[drawn_n] = parent_epic.?;
                    drawn_n += 1;
                }
            };
            if (drawn_n < drawn.len) {
                drawn[drawn_n] = given.goals[e.goal].epic;
                drawn_n += 1;
            }
            out[n] = .{ .head = .{ .goal = e.goal, .pick = pick, .folded = folded, .nested = parent_at != null, .open = found.open } };
            n += 1;
            pick += 1;
            out[n] = .{ .sub = e.goal };
            n += 1;
            last = e.goal;
        }
        if (!found.flat and making.isFolded(found, given, fold, e.goal)) continue;
        out[n] = .{ .row = .{ .i = i, .pick = pick } };
        n += 1;
        pick += 1;
    }
    return n;
}

/// The first line of the list shown, the ticket `pick_at` in view when the list is gone into.
fn listTop(app: *const App, disp: []const Disp, deep: bool, pick_at: usize, rows: usize) usize {
    const natural = natural: {
        if (!deep) break :natural 0;
        for (disp, 0..) |d, i| if (d != .sub and pickOf(disp, i) == pick_at) break :natural topOf(i, disp.len, rows);
        break :natural 0;
    };
    return shownTop(app, list_slot, natural, disp.len, rows);
}

fn topGoal(given: anytype, goal: usize) usize {
    var at = goal;
    for (0..8) |_| at = goalOfEpic(given, given.goals[at].goal orelse break) orelse break;
    return at;
}

fn goalOfEpic(given: anytype, epic: ?u32) ?usize {
    for (given.goals, 0..) |goal, i| if (goal.epic == epic) return i;
    return null;
}

/// Most blockers a goal's line names; past it the line says only how many wait.
const max_blockers = 3;

/// What goal `g` is doing in a few words: "2 building · 3 waiting on #2840 · 1 on #2851 · next #2844". A stage
/// word equal to `lead` is left out, for a line that already opens with it.
pub fn doing(given: *const @import("board.zig").Plan, g: @import("board.zig").Goal, lead: []const u8, buf: []u8) []const u8 {
    const stage_words = [_][]const u8{ "building", "reviewing", "reviewed", "verifying", "installing" };
    var staged: [stage_words.len]usize = @splat(0);
    var waiting: usize = 0;
    var blockers: [max_blockers]u32 = undefined;
    var blocked: [max_blockers]usize = @splat(0);
    var kinds: usize = 0;
    var next: ?u32 = null;
    for (g.steps) |step| {
        if (std.mem.eql(u8, step.state, "landed") or std.mem.eql(u8, step.state, "closed")) continue;
        const now = for (given.now) |item| {
            if (item.ticket == step.ticket) break item;
        } else null;
        if (now) |item| {
            const word = making.nowWord(item);
            for (stage_words, 0..) |known, i| if (std.mem.eql(u8, known, word)) {
                staged[i] += 1;
            };
        } else if (@import("board.zig").Wait.first(step.waits_on)) |wait| {
            waiting += 1;
            const id = wait.ticket orelse wait.until.?;
            const at = std.mem.indexOfScalar(u32, blockers[0..kinds], id) orelse if (kinds < max_blockers) at: {
                blockers[kinds] = id;
                kinds += 1;
                break :at kinds - 1;
            } else null;
            if (at) |i| blocked[i] += 1;
        } else if (next == null) for (given.next) |item| {
            if (item.ticket == step.ticket and item.held == null) next = step.ticket;
        };
    }
    var w: Writer = .fixed(buf);
    const sep = struct {
        fn put(wr: *Writer) void {
            if (wr.buffered().len > 0) wr.writeAll(" \u{b7} ") catch {};
        }
    }.put;
    for (stage_words, staged) |word, n| if (n > 0 and !std.mem.eql(u8, word, lead)) {
        sep(&w);
        w.print("{d} {s}", .{ n, word }) catch {};
    };
    if (waiting > 0) {
        sep(&w);
        var named: usize = 0;
        for (blocked[0..kinds]) |n| named += n;
        if (kinds == 0 or named < waiting) w.print("{d} waiting", .{waiting}) catch {} else for (blockers[0..kinds], blocked[0..kinds], 0..) |id, n, i| {
            if (i == 0) w.print("{d} waiting on #{d}", .{ n, id }) catch {} else w.print(" \u{b7} {d} on #{d}", .{ n, id }) catch {};
        }
    }
    if (next) |id| {
        sep(&w);
        w.print("next #{d}", .{id}) catch {};
    }
    if (w.buffered().len == 0 and lead.len == 0) w.writeAll(if (g.landed == g.total) "all landed" else "nothing moving") catch {};
    return w.buffered();
}

/// A goal's head over its tickets in the list: a fold mark, its name in its colour, how far it has
/// got. A folded one has a line under it of what the goal is doing. A list row is never sized
/// text, so its text does not change size with the pick. A child goal is indented under its
/// parent's line, with its repo.
fn groupHead(app: *const App, w: *Writer, r: theme.Roles, x: usize, y: usize, width: usize, head: anytype, lit: bool) !void {
    const goal = head.goal;
    const b = &app.board.?;
    const given = b.plan() orelse return;
    const bg = try bench.pickRow(w, r, x, y, width, if (!lit) .none else if (app.columnFocused()) .resting else .focused);
    const g = given.goals[goal];
    const hue = draw.goalHue(b, r, g);
    if (!head.open) try bench.say(w, x + 1, y, if (head.folded) "\u{25b8}" else "\u{25be}", r.dim, bg, false);
    if (making.isLoose(b, g)) {
        try bench.say(w, x + 3, y, "\u{25c7}", r.dim, bg, true);
        return draw.sayCut(w, x + 5, y, g.name(), width -| 6, r.text, bg, true);
    }
    var buf: [24]u8 = undefined;
    const count = std.fmt.bufPrint(&buf, "{d}/{d}", .{ g.landed, g.total }) catch "";
    const count_x = x + width -| (cellCount(count) + 1);
    try bench.say(w, count_x, y, count, if (g.total > 0 and g.landed == g.total) r.landed else r.text, bg, false);
    const is_stack = g.stack != null;
    var bar_buf: [96]u8 = undefined;
    var bar: []const u8 = undefined;
    if (is_stack) {
        bar = making.stackPips(b, g, &bar_buf);
    } else {
        const filled: usize = if (g.total == 0) 0 else @intCast(@as(u64, g.landed) * 5 / g.total);
        var bw: Writer = .fixed(&bar_buf);
        for (0..5) |i| bw.writeAll(if (i < filled) "━" else "─") catch {};
        bar = bw.buffered();
    }
    const bar_w = cellCount(bar);
    try bench.say(w, count_x -| (bar_w + 1), y, bar, hue, bg, false);
    const name_x = x + 3 + @as(usize, if (head.nested) 2 else 0);
    const left = count_x -| (bar_w + 2 + total_w + 1);
    try sayTotal(app, w, r, left + 1 + total_w, y, g, bg);
    var room = left -| name_x;
    if (g.children.len > 0) {
        const taken = try draw.goalChips(w, r, b, g, left, width / 2, @intCast(y));
        room -|= taken;
    }
    if (head.nested) if (g.repo) |repo| {
        const chip = @min(cellCount(repo), 12);
        try draw.sayCut(w, left -| chip, y, repo, chip, r.dim, bg, false);
        room -|= chip + 1;
    };
    try bench.say(w, name_x, y, if (is_stack) "\u{25a3}" else "\u{25c6}", hue, bg, true);
    if (is_stack) {
        var id_buf: [16]u8 = undefined;
        const id = std.fmt.bufPrint(&id_buf, "#{d} ", .{g.epic}) catch "";
        try draw.sayCut(w, name_x + 2, y, id, room -| 2, r.dim, bg, false);
        return draw.sayCut(w, name_x + 2 + cellCount(id), y, g.name(), room -| (2 + cellCount(id)), hue, bg, true);
    }
    try draw.sayCut(w, name_x + 2, y, g.name(), room -| 2, hue, bg, true);
}

const total_w = 5;

/// The time since a goal's earliest `started_at`, right-aligned to end at `end` in `total_w` cells
/// (the width of `between`'s longest answer, `23h59`), so the name and bar never move as it changes. A
/// goal with all its tickets landed, or none started, leaves the cells empty.
fn sayTotal(app: *const App, w: *Writer, r: theme.Roles, end: usize, y: usize, g: tickets.Goal, bg: theme.RGB) !void {
    if (g.total > 0 and g.landed == g.total) return;
    const began = tickets.epochOf(g.started_at) orelse return;
    var buf: [16]u8 = undefined;
    const said = sheets.between(&buf, began, app.epoch);
    try bench.say(w, end -| cellCount(said), y, said, r.dim, bg, false);
}

/// A goal's head over its landed tickets in Made: its name, `▣ #epic` before a stack's, and how
/// many of the list landed in it; tickets in no goal are under "no goal". Never picked.
fn madeHead(app: *const App, w: *Writer, r: theme.Roles, x: usize, y: usize, width: usize, found: *const making.Found, i: usize) !void {
    const b = &app.board.?;
    const given = b.plan() orelse return;
    const id = found.items[i].group;
    try bench.fill(w, x, y, width, r.panel);
    var buf: [24]u8 = undefined;
    const count = std.fmt.bufPrint(&buf, "{d}", .{mades.tally(given, found, id).landed}) catch "";
    const count_x = x + width -| (cellCount(count) + 1);
    try bench.say(w, count_x, y, count, r.text, r.panel, false);
    const room = count_x -| (x + 6);
    if (id == mades.no_goal) {
        try bench.say(w, x + 3, y, "\u{25c7}", r.dim, r.panel, true);
        return draw.sayCut(w, x + 5, y, "no goal", room, r.text, r.panel, true);
    }
    const title = if (given.madeGoal(id)) |g| g.title else "";
    const open = goalOfEpic(given, id);
    const hue = if (open) |gi| draw.goalHue(b, r, given.goals[gi]) else r.text;
    const stack = if (open) |gi| given.goals[gi].stack != null else false;
    try bench.say(w, x + 3, y, if (stack) "\u{25a3}" else "\u{25c6}", hue, r.panel, true);
    if (!stack) return draw.sayCut(w, x + 5, y, title, room, hue, r.panel, true);
    var id_buf: [16]u8 = undefined;
    const epic = std.fmt.bufPrint(&id_buf, "#{d} ", .{id}) catch "";
    try draw.sayCut(w, x + 5, y, epic, room, r.dim, r.panel, false);
    try draw.sayCut(w, x + 5 + cellCount(epic), y, title, room -| cellCount(epic), hue, r.panel, true);
}

/// The line of a parent goal over its child goals' heads: its name and how far it has got.
fn parentLine(app: *const App, w: *Writer, r: theme.Roles, x: usize, y: usize, width: usize, goal: u16) !void {
    const b = &app.board.?;
    const g = (b.plan() orelse return).goals[goal];
    try bench.fill(w, x, y, width, r.panel);
    var buf: [24]u8 = undefined;
    const count = std.fmt.bufPrint(&buf, "{d}/{d}", .{ g.landed, g.total }) catch "";
    const count_x = x + width -| (cellCount(count) + 1);
    try bench.say(w, count_x, y, count, if (g.total > 0 and g.landed == g.total) r.landed else r.text, r.panel, false);
    const taken = try draw.goalChips(w, r, b, g, count_x -| 1, width / 2, @intCast(y));
    try bench.say(w, x + 3, y, "\u{25c6}", draw.goalHue(b, r, g), r.panel, true);
    try draw.sayCut(w, x + 5, y, g.name(), ((count_x -| 1) -| taken) -| (x + 5), draw.goalHue(b, r, g), r.panel, true);
}

/// What up next's list shows of goal `goal`, and what it leaves out: "3 up next · 6 more waiting".
fn listWords(b: *const tickets.Board, found: *const making.Found, goal: u16, buf: []u8) []const u8 {
    var listed: usize = 0;
    for (found.slice()) |e| listed += @intFromBool(e.goal == goal);
    const apart = making.waitingApart(b, found, goal);
    var w: Writer = .fixed(buf);
    w.print("{d} up next", .{listed}) catch {};
    if (apart > 0) w.print(" \u{b7} {d} more waiting", .{apart}) catch {};
    return w.buffered();
}

/// What a stage's list shows of goal `goal` and the rest of what it is doing: "2 installing · 7 waiting on #2995".
fn stageWords(given: *const @import("board.zig").Plan, found: *const making.Found, goal: u16, buf: []u8) []const u8 {
    var listed: usize = 0;
    for (found.slice()) |e| listed += @intFromBool(e.goal == goal and !e.elsewhere);
    var w: Writer = .fixed(buf);
    w.print("{d} {s}", .{ listed, found.stage }) catch {};
    var rest: [160]u8 = undefined;
    const more = doing(given, given.goals[goal], found.stage, &rest);
    if (more.len > 0) w.print(" \u{b7} {s}", .{more}) catch {};
    return w.buffered();
}

/// The line under a head: what its goal is doing, or in a stage's list what the list shows of it.
fn groupSub(app: *const App, w: *Writer, r: theme.Roles, x: usize, y: usize, width: usize, goal: u16, found: *const making.Found) !void {
    const b = &app.board.?;
    const given = b.plan() orelse return;
    try bench.fill(w, x, y, width, r.panel);
    var said: [160]u8 = undefined;
    const words = if (found.up_next) listWords(b, found, goal, &said) else if (found.stage.len > 0) stageWords(given, found, goal, &said) else doing(given, given.goals[goal], "", &said);
    try draw.sayCut(w, x + 5, y, words, width -| 6, r.dim, r.panel, false);
}

pub fn paint(app: *App, w: *Writer, r: theme.Roles, lay: Layout, sheet: *const sheets.Sheet) !void {
    try paintBody(app, w, r, lay, sheet);
    if (lay.review) |pane| if (app.review.whole) try reviewWhole(app, w, r, lay, pane);
}

/// The picked comment whole, in a box over the body, `space` or `esc` closing it.
fn reviewWhole(app: *App, w: *Writer, r: theme.Roles, lay: Layout, pane: Rect) !void {
    const loaded = app.review.shownFor() orelse return;
    var arena: std.heap.ArenaAllocator = .init(app.gpa);
    defer arena.deinit();
    const built = review_mod.build(arena.allocator(), loaded, 60, app.epoch) catch return;
    const c = review_mod.picked(&built, loaded, app.review.pick) orelse return;
    const box_w: u16 = @min(lay.wide() -| 4, 90);
    const box_h: u16 = @min(pane.h + 2, 24);
    const rect: Rect = .{ .x = lay.list.x + (lay.wide() - box_w) / 2, .y = pane.y, .w = box_w, .h = @max(box_h, 6) };
    try frameBox(w, r, rect, r.accent);
    var head: [160]u8 = undefined;
    const place = if (c.file) |file| std.fmt.bufPrint(&head, " {s}:{d} \u{b7} {s} \u{b7} {s} ", .{ file, c.line orelse 0, c.kind, c.state }) catch "" else " general ";
    try draw.sayCut(w, rect.x + 2, rect.y, place, rect.w -| 4, r.accent, r.panel, true);
    const width: usize = rect.w -| 4;
    const rows: usize = rect.h -| 3;
    var lines: std.ArrayList([]const u8) = .empty;
    const a = arena.allocator();
    for ([_][]const u8{ c.words, review_mod.answerText(a, c) catch "" }) |part| {
        var rest = std.mem.trim(u8, part, " \n");
        while (rest.len > 0) {
            const flat = if (std.mem.indexOfScalar(u8, rest, '\n')) |nl| rest[0..nl] else rest;
            const head_line = text_mod.breakLine(flat, width);
            lines.append(a, head_line.line) catch return;
            rest = if (head_line.rest.len > 0) head_line.rest else std.mem.trimStart(u8, rest[@min(flat.len + 1, rest.len)..], " \n");
        }
        lines.append(a, "") catch return;
    }
    const top = @min(app.review.whole_scroll, lines.items.len -| rows);
    app.review.whole_scroll = top;
    for (0..rows) |k| {
        if (top + k >= lines.items.len) break;
        try draw.sayCut(w, rect.x + 2, rect.y + 1 + k, lines.items[top + k], width, r.text, r.panel, false);
    }
    try draw.sayCut(w, rect.x + 2, rect.y + rect.h - 1, " space close \u{b7} j k read ", width, r.dim, r.panel, false);
}

fn paintBody(app: *App, w: *Writer, r: theme.Roles, lay: Layout, sheet: *const sheets.Sheet) !void {
    const view = app.home.?;
    const b = &app.board.?;
    const scope = scopeOf(app);
    const at = pickedLine(app, sheet);
    const deep = view.deep;
    const inner_x = lay.list.x;
    const inner_w = lay.wide();

    // the head: the CPU, each repo's slots, and how many are in flight; the top bar says what auto started ("for what" has each goal's progress)
    var head_buf: [200]u8 = undefined;
    var auto_buf: [64]u8 = undefined;
    const auto_said = making.autoWords(b, &auto_buf);
    try bench.fill(w, inner_x, lay.head, inner_w, r.panel);
    const head_end = inner_x + inner_w -| (cellCount(auto_said) + 3);
    if (plan_ctl.tabShown(app) == .making) {
        try draw.sayCut(w, inner_x + 1, lay.head, making.headWords(b, scope, app.epoch, &head_buf), head_end -| (inner_x + 1), r.text, r.panel, false);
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
    if (lay.review) |rev| try frameBox(w, r, rev, if (view.review_focus) r.text else r.dim);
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
    if (line_at.panel == .goals and line.epic == null) tw.print(" {s}", .{line.label}) catch {} else tw.print(" {s} \u{b7} {d}", .{ line.label, found.total }) catch {};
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
    const pick_first: usize = if (deep) (if (sheet.pickRange(.rail)) |range| range.first else 0) else 0;
    const pick_at: usize = if (deep) view.plan_pick -| pick_first else 0;
    if (found.n == 0) return bench.say(w, pane.x + 2, pane.y + 1, "nothing", r.dim, r.panel, false);
    var disp_buf: [disp_max]Disp = undefined;
    const given = b.plan() orelse return;
    const disp = disp_buf[0..display(&found, given, foldOf(app, scope, line_at), rows, &disp_buf)];
    var repo_w: usize = 0;
    for (found.items[0..found.n]) |e| repo_w = @max(repo_w, @min(cellCount(e.repo orelse ""), 12));
    const top = listTop(app, disp, deep, pick_at, rows);
    app.grab.pane(.{ .x = pane.x + 1, .y = pane.y + 1, .w = pane.w -| 2, .h = @intCast(rows) });
    bench.tap = .{ .grab = &app.grab, .gpa = app.gpa };
    defer bench.tap = null;
    for (0..rows) |k| {
        const di = top + k;
        if (di >= disp.len) break;
        const y: u16 = pane.y + 1 + @as(u16, @intCast(k));
        switch (disp[di]) {
            .head => |h| try groupHead(app, w, r, pane.x + 1, y, pane.w -| 2, h, deep and h.pick == pick_at),
            .parent => |goal| try parentLine(app, w, r, pane.x + 1, y, pane.w -| 2, goal),
            .sub => |goal| try groupSub(app, w, r, pane.x + 1, y, pane.w -| 2, goal, &found),
            .gap => {},
            .starts => {
                var starts_buf: [200]u8 = undefined;
                try bench.fill(w, pane.x + 1, y, pane.w -| 2, r.panel);
                try draw.sayCut(w, pane.x + 3, y, making.startsWords(given, &starts_buf), pane.w -| 5, r.accent, r.panel, true);
            },
            .box => |i| if (found.goals) try madeHead(app, w, r, pane.x + 1, y, pane.w -| 2, &found, i) else {
                try bench.fill(w, pane.x + 1, y, pane.w -| 2, r.panel);
                try draw.sayCut(w, pane.x + 2, y, "\u{256d}", 1, r.dim, r.panel, false);
                try draw.sayCut(w, pane.x + 4, y, found.items[i].head, pane.w -| 6, r.accent, r.panel, true);
            },
            .tally => |i| {
                try bench.fill(w, pane.x + 1, y, pane.w -| 2, r.panel);
                var said: [96]u8 = undefined;
                try draw.sayCut(w, pane.x + 6, y, mades.tallyWords(mades.tally(given, &found, found.items[i].group), &said), pane.w -| 7, r.dim, r.panel, false);
            },
            .row => |at_row| {
                const i = at_row.i;
                if (found.items[i].need) |need_at| {
                    const need = b.needsYou()[need_at];
                    const row: sheets.Row = .{ .kind = .need, .pick = if (deep) pick_first + at_row.pick else null, .ticket = need.ticket, .item = need_at };
                    try win_move.paintRow(app, w, r, row, y, pane.x + 1, pane.w -| 2, deep and at_row.pick == pick_at);
                    continue;
                }
                const grouped = found.items[i].group != 0 and !found.goals;
                var row = tabs.listRow(given, line_at.panel, found.items[i].ticket, null);
                row.depth = found.items[i].depth;
                row.landed = found.items[i].landed;
                row.elsewhere = found.items[i].elsewhere;
                row.headed = !found.flat and found.items[i].goal != making.no_goal;
                try ticketRow(app, w, r, row, pane.x + 3, y, pane.w -| 4, deep and at_row.pick == pick_at, repo_w, flight.on);
                if (found.starts and found.items[i].at != std.math.maxInt(u32)) {
                    var place_buf: [8]u8 = undefined;
                    const place = if (found.items[i].at < 99) std.fmt.bufPrint(&place_buf, "{d: >2}", .{found.items[i].at + 1}) catch "" else "99";
                    try bench.say(w, pane.x + 1, y, place, r.dim, r.panel, false);
                }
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
        const first_need: ?sheets.Row = if (found.items[0].need) |at_need| .{ .kind = .need, .ticket = b.needsYou()[at_need].ticket, .item = at_need } else null;
        const shown: sheets.Row = if (picked) |row| row else first_need orelse tabs.listRow(given, line_at.panel, found.items[0].ticket, null);
        if (lay.review) |rev| {
            var ids: [review_mod.max_ids]u32 = undefined;
            var n: usize = 0;
            var stack = false;
            if (picked) |row| if (row.kind == .group and given.goals[row.item].stack != null) {
                stack = true;
                for (given.goals[row.item].steps) |step| if (n < ids.len) {
                    ids[n] = step.ticket;
                    n += 1;
                };
            };
            if (n == 0) if (shown.ticket) |id| {
                ids[0] = id;
                n = 1;
            };
            try reviewPane(app, w, r, rev, ids[0..n], stack);
        }
        if (picked) |row| if (row.kind == .group) {
            if (flight.on and given.goals[row.item].stack != null) {
                app.grab.pane(.{ .x = card.x + 1, .y = card.y + 1, .w = card.w -| 2, .h = card.h -| 2 });
                return flight.paintStack(app, w, r, given.goals[row.item], card.x, card.y + 1, card.w -| 1, card.h -| 2);
            }
            return rollup(app, w, r, card, row.item);
        };
        if (shown.ticket != null or shown.kind == .need) {
            app.grab.pane(.{ .x = card.x + 1, .y = card.y + 1, .w = card.w -| 2, .h = card.h -| 2 });
            if (flight.on) if (shown.ticket) |id| if (app.cardById(id)) |flying| if (flying.phase != null) {
                return flight.paint(app, w, r, flying, card.x, card.y + 1, card.w -| 1, card.h -| 2);
            };
            try draw_tabs.cardPane(app, w, r, &shown, card.x, card.y + 1, card.w -| 1, card.h -| 2);
        }
    }
}

/// A ticket's row of a list; with `chips`, the tag of the Claude that held it sits in a slot at its right.
pub fn ticketRow(app: *App, w: *Writer, r: theme.Roles, row: sheets.Row, x: usize, y: u16, width: usize, lit: bool, repo_w: usize, chips: bool) !void {
    if (!chips) return draw_tabs.rowLineWith(app, w, r, row, x, y, width, lit, repo_w);
    try draw_tabs.rowLineWith(app, w, r, row, x, y, width -| flight.chip_w, lit, repo_w);
    try flight.chip(app, w, r, row.ticket, x + width -| flight.chip_w, y, lit);
}

fn reviewInk(r: theme.Roles, ink: review_mod.Ink) Ink {
    return switch (ink) {
        .text, .bright, .pick => r.text,
        .dim => r.dim,
        .warn, .bad => r.failed,
        .ok => r.landed,
    };
}

/// The review pane's lines: what `babylon show` said of the tickets it is for, from the line
/// scrolled to, the picked comment lit while the pane has the keys.
fn reviewPane(app: *App, w: *Writer, r: theme.Roles, pane: Rect, ids: []const u32, stack: bool) !void {
    const focus = app.home.?.review_focus;
    _ = app.review.wants(ids, stack);
    const rows: usize = pane.h -| 2;
    const width: usize = pane.w -| 4;
    app.review.page = @max(rows -| 2, 1);
    var title: [64]u8 = undefined;
    const said = if (ids.len == 0) " review " else if (stack) std.fmt.bufPrint(&title, " review \u{b7} \u{25a3} #{d} ", .{ids[ids.len - 1]}) catch "" else std.fmt.bufPrint(&title, " review \u{b7} #{d} ", .{ids[0]}) catch "";
    try draw.sayCut(w, pane.x + 2, pane.y, said, width, if (focus) r.accent else r.text, r.panel, true);
    app.grab.pane(.{ .x = pane.x + 1, .y = pane.y + 1, .w = pane.w -| 2, .h = @intCast(rows) });
    const loaded = app.review.shownFor() orelse return;
    var arena: std.heap.ArenaAllocator = .init(app.gpa);
    defer arena.deinit();
    const built = review_mod.build(arena.allocator(), loaded, width, app.epoch) catch return;
    const lines = built.lines.items;
    var count: [40]u8 = undefined;
    const counts = std.fmt.bufPrint(&count, " {d} open \u{b7} {d} closed ", .{ built.open, built.closed }) catch "";
    if (built.open + built.closed > 0) try bench.say(w, pane.x + pane.w -| (cellCount(counts) + 2), pane.y, counts, r.dim, r.panel, false);
    const rev = &app.review;
    if (built.picks.items.len > 0) rev.pick = @min(rev.pick, built.picks.items.len - 1);
    if (rev.follow and built.picks.items.len > 0) {
        rev.follow = false;
        const first = built.picks.items[rev.pick].line;
        var last = first;
        while (last + 1 < lines.len and lines[last + 1].of == lines[first].of) last += 1;
        if (first < rev.scroll) rev.scroll = first else if (last >= rev.scroll + rows) rev.scroll = last + 1 -| rows;
    }
    rev.scroll = @min(rev.scroll, lines.len -| rows);
    for (0..rows) |k| {
        const at = rev.scroll + k;
        if (at >= lines.len) break;
        const line = lines[at];
        const lit = focus and line.of != null and line.of.? == rev.pick;
        const face = if (lit) r.pick else r.panel;
        if (lit) try bench.fill(w, pane.x + 1, pane.y + 1 + k, pane.w -| 2, face);
        try draw.sayCut(w, pane.x + 2, pane.y + 1 + k, line.text, width, reviewInk(r, line.ink), face, line.ink == .bright);
        // rule 12: the picked comment's head says it with a glyph, not the lit row alone
        if (lit and line.pick != null) try draw.sayCut(w, pane.x + 2, pane.y + 1 + k, "\u{25b8}", 1, r.text, face, true);
    }
    if (rev.scroll + rows < lines.len) {
        var more: [24]u8 = undefined;
        const text = std.fmt.bufPrint(&more, " \u{2193} {d} more ", .{lines.len - (rev.scroll + rows)}) catch "";
        try bench.say(w, pane.x + pane.w -| (cellCount(text) + 2), pane.y + pane.h - 1, text, r.dim, r.panel, false);
    }
}

/// A goal picked in the list, in the card pane: its title and how far it has got, its steps by
/// where they are, what it waits on or holds up; under them its stack and what waits on the human.
fn rollup(app: *App, w: *Writer, r: theme.Roles, card: Rect, goal: usize) !void {
    const b = &app.board.?;
    const given = b.plan() orelse return;
    const g = given.goals[goal];
    var foot: [3][64]u8 = undefined;
    var lines: [3][]const u8 = undefined;
    var extra: u16 = 0;
    if (g.stack) |mode| {
        const count = tickets_mod.stackCount(given, g);
        lines[extra] = std.fmt.bufPrint(&foot[extra], "stack \u{b7} {d} of {d} built \u{b7} {s}", .{ count.landed, g.steps.len, if (std.mem.eql(u8, mode, "one_session")) "together" else "each" }) catch "stack";
        extra += 1;
        if (making.rideLine(b, g, &foot[extra])) |said| {
            lines[extra] = said;
            extra += 1;
        }
    }
    var asks: usize = 0;
    for (b.needsYou()) |need| if (need.ticket) |id| for (g.steps) |step| if (step.ticket == id) {
        asks += 1;
    };
    if (asks > 0) {
        lines[extra] = std.fmt.bufPrint(&foot[extra], "{d} waiting on you", .{asks}) catch "waiting on you";
        extra += 1;
    }
    var rows: sheets.Sheet = undefined;
    rows.reset();
    tabs.items(&rows, b, .{ .kind = .goal, .ticket = g.epic, .item = goal }, plan_ctl.planSee(app), false);
    app.grab.pane(.{ .x = card.x + 1, .y = card.y + 1, .w = card.w -| 2, .h = card.h -| 2 });
    const f: draw_tabs.Frame = .{ .x = card.x -| 2, .y = card.y, .w = card.w + 2, .h = card.h -| extra, .rail = 0 };
    try draw_tabs.goalPane(app, w, r, f, .{ .kind = .goal, .item = goal }, &rows);
    for (lines[0..extra], 0..) |line, k| try draw.sayCut(w, card.x + 2, card.y + card.h - 1 - extra + @as(u16, @intCast(k)), line, card.w -| 4, if (k == extra - 1 and asks > 0) r.you else r.dim, r.panel, false);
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
    try draw_tabs.panelHead(app, w, rect.x + 2, rect.y, title, rect.w -| 4, if (focused) r.accent else r.dim, r.panel);
    const rows: usize = rect.h - 2;
    const inner_x = rect.x + 1;
    const inner_w = rect.w -| 2;
    if (ls.n == 0) {
        if (panel == .plans) try draw.sayCut(w, inner_x + 2, rect.y + 1, "nothing to plan with you", inner_w -| 3, r.dim, r.panel, false);
        return;
    }
    const top = shownTop(app, @backingInt(panel), topOf(picked orelse 0, ls.n, rows), ls.n, rows);
    for (0..rows) |k| {
        const y: u16 = rect.y + 1 + @as(u16, @intCast(k));
        const i = top + k;
        if (i >= ls.n) break;
        const line = ls.items[i];
        const kept = deep and picked == null and panel == .goals and line.epic != null and line.epic.? == app.home.?.making_goal;
        const bg = try bench.pickRow(w, r, inner_x, y, inner_w, if (kept) .resting else if (picked != i) .none else if (deep) .resting else .focused);
        var right_w: usize = 0;
        var count_buf: [24]u8 = undefined;
        const count = std.fmt.bufPrint(&count_buf, "{d}", .{line.count}) catch "";
        const hue = lineHue(app, r, panel, i, line);
        const count_ink = if (line.count == 0) r.dim else hue;
        if (panel == .goals and line.total > 0) {
            // one fraction of tickets, what it counts said in words; what is building now only above 0
            var done_buf: [32]u8 = undefined;
            const done = (if (inner_w >= 90)
                std.fmt.bufPrint(&done_buf, "{d}/{d} tickets landed", .{ line.landed, line.total })
            else
                std.fmt.bufPrint(&done_buf, "{d}/{d} landed", .{ line.landed, line.total })) catch "";
            try bench.say(w, inner_x + inner_w -| (cellCount(done) + 1), y, done, if (line.landed == line.total) r.landed else hue, bg, false);
            right_w = cellCount(done) + 1;
            if (line.moving) |m| if (m > 0) {
                const now = std.fmt.bufPrint(&count_buf, "{d} building", .{m}) catch "";
                try bench.say(w, inner_x + inner_w -| (right_w + cellCount(now) + 1), y, now, r.building, bg, false);
                right_w += cellCount(now) + 1;
            };
        } else if (panel != .plans and !(panel == .goals and (line.loose or line.epic == null))) {
            try bench.say(w, inner_x + inner_w -| (cellCount(count) + 1), y, count, count_ink, bg, false);
            right_w = cellCount(count) + 1;
        }
        if (panel == .goals and line.parent) if (line.epic) |epic| {
            const b = &app.board.?;
            if (b.plan()) |given| {
                if (goalOfEpic(given, epic)) |gi| {
                    const taken = try draw.goalChips(w, r, b, given.goals[gi], inner_x + inner_w -| right_w, inner_w / 2, y);
                    right_w += taken;
                }
            }
        };
        var label_room = inner_w -| (right_w + 3);
        if (line.paused and label_room > 12) {
            try bench.say(w, inner_x + inner_w -| (right_w + 8), y, "paused", r.you, bg, false);
            label_room -|= 7;
        }
        const ink = if (line.count == 0) r.dim else hue;
        const indent = @as(usize, line.depth) * 2;
        label_room -|= indent;
        var lane_said = false;
        if (panel == .goals and line.depth == 0 and !line.parent) if (line.epic) |epic| for (app.board.?.planLanes()) |lane| if (lane.goal == epic) {
            // a lane's row says where it is, after its name
            var where_buf: [200]u8 = undefined;
            const words = making.laneWhere(lane, &where_buf);
            const name_w = @min(cellCount(line.label), label_room * 2 / 5);
            if (label_room >= 40) {
                try draw.sayCut(w, inner_x + 2 + indent, y, line.label, name_w, ink, bg, true);
                try draw.sayCut(w, inner_x + 4 + indent + name_w, y, words, label_room -| (name_w + 4), r.dim, bg, false);
                lane_said = true;
            }
        };
        if (lane_said) continue;
        if (line.parent) {
            try bench.say(w, inner_x + 2 + indent, y, if (line.folded) "\u{25b8}" else "\u{25be}", r.dim, bg, false);
            try draw.sayCut(w, inner_x + 4 + indent, y, line.label, label_room -| 2, ink, bg, false);
        } else try draw.sayCut(w, inner_x + 2 + indent, y, line.label, label_room, ink, bg, false);
        if (line.behind > 0) {
            var behind_buf: [32]u8 = undefined;
            const said = std.fmt.bufPrint(&behind_buf, " \u{b7} {d} waiting", .{line.behind}) catch "";
            try draw.sayCut(w, inner_x + 2 + indent + cellCount(line.label), y, said, inner_w -| (right_w + 3 + cellCount(line.label)), r.dim, bg, false);
        }
        if (line.in_want > 0) {
            var want_buf: [32]u8 = undefined;
            const said = std.fmt.bufPrint(&want_buf, " \u{b7} {d} in Want", .{line.in_want}) catch "";
            try draw.sayCut(w, inner_x + 2 + indent + cellCount(line.label), y, said, inner_w -| (right_w + 3 + cellCount(line.label)), r.you, bg, false);
        }
    }
    if (top + rows < ls.n) {
        var more: [24]u8 = undefined;
        const said = std.fmt.bufPrint(&more, " \u{2193} {d} more ", .{ls.n - (top + rows)}) catch "";
        try bench.say(w, rect.x + rect.w -| (cellCount(said) + 2), rect.y + rect.h - 1, said, r.dim, r.panel, false);
    }
}

/// The colour a line of a panel says itself in: a goal's own, the stage a place stands for, amber
/// for what holds a ticket back on a limit or on the human, blue-grey for what waits on a ticket,
/// red for what is sent back; dim when nothing is on it.
fn lineHue(app: *const App, r: theme.Roles, panel: making.Panel, i: usize, line: making.Line) Ink {
    if (line.count == 0) return r.dim;
    const b = &app.board.?;
    return switch (panel) {
        .goals => if (line.epic) |epic| (if (goalOfEpic(b.plan() orelse return r.text, epic)) |gi| draw.goalHue(b, r, b.plan().?.goals[gi]) else r.text) else if (i == 0) r.text else r.dim,
        .where => switch (i) {
            making.where_needs => r.you,
            1, making.where_waiting => r.queued,
            2 => r.building,
            3, 4, 5, 6 => r.checking,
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
    const tails = tailsFit(app, lay);
    const n = repoSpans(app, lay, &spans, tails);
    for (spans[0..n], 0..) |span, i| {
        const on = i == view.making_repo;
        const name = if (i == 0) "all" else plan_ctl.repoRow(app)[i - 1];
        if (i > 0) try bench.say(w, x - 2, y, "·", r.dim, r.panel, false);
        var buf: [48]u8 = undefined;
        const label = std.fmt.bufPrint(&buf, " {s} ", .{name}) catch "";
        const hue = draw.repoHue(r, if (i == 0) null else name).hue;
        const name_w: u16 = @intCast(cellCount(label));
        try draw.sayCut(w, span.x, y, label, name_w, if (on) r.on_accent else if (i == 0) r.text else hue, if (on) r.accent else r.panel, on);
        if (i > 0 and tails) if (app.board.?.landedHours(name)) |hours| {
            var blocks: [6 * 3]u8 = undefined;
            const total = sum(&hours);
            const tail = std.fmt.bufPrint(&buf, "{s} {d:>3}", .{ bench.blocks(&blocks, &hours, landedMax(app), tickets.landed_hours), total }) catch "";
            try bench.say(w, span.x + name_w, y, tail, if (total > 0) r.landed else r.dim, r.panel, false);
        };
        x = span.x + span.w + 2;
    }
    const hint = "[ ] repo";
    const room_end = lay.list.x + lay.wide();
    if (x + hint.len + 2 < room_end) try bench.say(w, room_end -| (hint.len + 1), y, hint, r.dim, r.panel, false);
}

/// A repo's landings sparkline: a cell an hour, a space, its count in three cells, and a space after.
const landed_tail = tickets.landed_hours + 5;

/// Whether every repo's name fits the row with its sparkline: when one would be cut off, none
/// draws its sparkline, so a name is never pushed out of the row, out of a click's reach or out of
/// sight of the pick.
fn tailsFit(app: *const App, lay: Layout) bool {
    var spans: [64]Span = undefined;
    return repoSpans(app, lay, &spans, true) == plan_ctl.repoRow(app).len + 1;
}

fn sum(hours: []const u32) u32 {
    var n: u32 = 0;
    for (hours) |h| n += h;
    return n;
}

/// The most any repo landed in an hour, which the repos' sparklines are all scaled to.
fn landedMax(app: *const App) u32 {
    var most: u32 = 0;
    for (plan_ctl.repoRow(app)) |name| {
        for (app.board.?.landedHours(name) orelse continue) |h| most = @max(most, h);
    }
    return most;
}

const Span = struct { x: u16, w: u16 };

/// Where each name of the repo row sits (`all` first): its first cell and its width.
fn repoSpans(app: *const App, lay: Layout, out: *[64]Span, tails: bool) usize {
    const names = plan_ctl.repoRow(app);
    var x: u16 = lay.list.x + 1;
    const end = lay.list.x + lay.wide() -| 10;
    var n: usize = 0;
    var i: usize = 0;
    while (i <= names.len and n < out.len) : (i += 1) {
        const name = if (i == 0) "all" else names[i - 1];
        const tail: u16 = if (tails and i > 0 and app.board.?.landedHours(name) != null) landed_tail else 0;
        const wd: u16 = @intCast(cellCount(name) + 2 + tail);
        if (x + wd > end) break;
        out[n] = .{ .x = x, .w = wd };
        n += 1;
        x += wd + 2;
    }
    return n;
}

/// The list's lines as drawn: `disp` filled in `buf`, `top` the first one shown, `first` the
/// pick of the list's first row.
fn listShown(app: *App, sheet: *const sheets.Sheet, lay: Layout, buf: *[disp_max]Disp) ?struct { disp: []const Disp, top: usize, first: usize } {
    const view = &app.home.?;
    const line_at = pickedLine(app, sheet) orelse return null;
    var found: making.Found = .{};
    making.collect(&app.board.?, scopeOf(app), app.epoch, line_at.panel, line_at.line, &found);
    const rows = lay.list.h - 2;
    const first = (sheet.pickRange(.rail) orelse return null).first;
    const pick_at = if (view.deep) view.plan_pick -| first else 0;
    const fold = foldOf(app, scopeOf(app), line_at);
    const disp = buf[0..display(&found, app.board.?.plan().?, fold, rows, buf)];
    return .{ .disp = disp, .top = listTop(app, disp, view.deep, pick_at, rows), .first = first };
}

/// The screen row the list draws pick `pick` on.
pub fn listY(app: *App, sheet: *const sheets.Sheet, lay: Layout, pick: usize) ?u16 {
    var buf: [disp_max]Disp = undefined;
    const shown = listShown(app, sheet, lay, &buf) orelse return null;
    for (shown.disp[shown.top..], shown.top..) |d, di| {
        if (d == .sub or d == .parent or pickOf(shown.disp, di) != pick -| shown.first) continue;
        if (di - shown.top >= lay.list.h - 2) return null;
        return lay.list.y + 1 + @as(u16, @intCast(di - shown.top));
    }
    return null;
}

/// The index in `sheet` of the row the list draws at (`x`, `y`), for a click with a card open.
pub fn listRowAt(app: *App, sheet: *const sheets.Sheet, lay: Layout, x: u16, y: u16) ?usize {
    const pane = lay.list;
    if (x <= pane.x or x + 1 >= pane.x + pane.w or y <= pane.y or y + 1 >= pane.y + pane.h) return null;
    var buf: [disp_max]Disp = undefined;
    const shown = listShown(app, sheet, lay, &buf) orelse return null;
    const di = shown.top + (y - pane.y - 1);
    if (di >= shown.disp.len) return null;
    const at = pickOf(shown.disp, di) orelse return null;
    const mine = sheet.span(.rail);
    for (sheet.rows[mine.start..][0..mine.len], mine.start..) |row, i| if (row.pick == shown.first + at) return i;
    return null;
}

/// A click inside Making's body: a name of the repo row, a line of a panel, a ticket of the
/// list under. Whether it was one.
/// A click in the review pane lights it and picks the comment under it; a click on the comment
/// picked opens it whole.
fn reviewClick(app: *App, pane: Rect, m: keys.Mouse) !void {
    const view = &app.home.?;
    const rev = &app.review;
    app.dirty = true;
    if (rev.whole) {
        rev.whole = false;
        return;
    }
    view.review_focus = true;
    if (m.y <= pane.y or m.y + 1 >= pane.y + pane.h) return;
    const loaded = rev.shownFor() orelse return;
    var arena: std.heap.ArenaAllocator = .init(app.gpa);
    defer arena.deinit();
    const built = review_mod.build(arena.allocator(), loaded, pane.w -| 4, app.epoch) catch return;
    const at = rev.scroll + (m.y - pane.y - 1);
    if (at >= built.lines.items.len) return;
    const of = built.lines.items[at].of orelse return;
    if (of == rev.pick) {
        rev.whole = true;
        rev.whole_scroll = 0;
    }
    rev.pick = of;
    rev.follow = true;
}

pub fn click(app: *App, sheet: *const sheets.Sheet, lay: Layout, m: keys.Mouse) !bool {
    const view = &app.home.?;
    if (lay.review) |pane| if (within(pane, m)) {
        try reviewClick(app, pane, m);
        return true;
    };
    view.review_focus = false;
    if (m.y == lay.repo_row) {
        var spans: [64]Span = undefined;
        const n = repoSpans(app, lay, &spans, tailsFit(app, lay));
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
        var disp_buf: [disp_max]Disp = undefined;
        const fold = foldOf(app, scope, line_at);
        const disp = disp_buf[0..display(&found, app.board.?.plan().?, fold, rows, &disp_buf)];
        const di = listTop(app, disp, view.deep, pick_at, rows) + (m.y - pane.y - 1);
        if (di >= disp.len) return true;
        const i = pickOf(disp, di) orelse return true;
        const head = if (disp[di] == .sub) disp[di - 1] else disp[di];
        const on_mark = head == .head and m.x <= pane.x + 3;
        if (on_mark) {
            const epic = app.board.?.plan().?.goals[head.head.goal].epic;
            app.folds.set(fold.key, epic, head.head.folded);
            app.dirty = true;
        }
        if (!view.deep) {
            if (!plan_ctl.goDeeper(app)) return true;
            var fresh: sheets.Sheet = undefined;
            if (!plan_ctl.planSheet(app, &fresh)) return true;
            const f = (fresh.pickRange(.rail) orelse return true).first;
            view.plan_pick = f + i;
            app.dirty = true;
            return true;
        }
        const again = !on_mark and view.plan_pick == first + i;
        view.plan_pick = first + i;
        app.dirty = true;
        const row = sheet.picked(view.plan_pick) orelse return true;
        if (!again) return true;
        if (row.kind == .need) {
            if (!try win_move.go(app, row)) try win_move.open(app, row);
        } else try plan_ctl.planAct(app, row, "\r");
        return true;
    }
    return false;
}

test "the review pane is a third column from 200 cells and the lower half of the card's column below" {
    const need: [making.panels.len]Need = @splat(.{ .w = 30, .h = 4 });
    const wide = layout(.{ .x = 0, .y = 0, .w = 195, .h = 40 }, &need, true).?;
    try std.testing.expect(layout(.{ .x = 0, .y = 0, .w = 194, .h = 40 }, &need, true).?.review.?.x < wide.review.?.x);
    try std.testing.expect(wide.review.?.x >= wide.card.?.x + wide.card.?.w);
    try std.testing.expectEqual(wide.card.?.y, wide.review.?.y);
    const narrow = layout(.{ .x = 0, .y = 0, .w = 110, .h = 40 }, &need, true).?;
    try std.testing.expectEqual(narrow.card.?.x, narrow.review.?.x);
    try std.testing.expect(narrow.review.?.y >= narrow.card.?.y + narrow.card.?.h);
    try std.testing.expect(layout(.{ .x = 0, .y = 0, .w = 110, .h = 40 }, &need, false).?.review == null);
}

test "the panels fold to the head line when the list would get under its least rows" {
    const need: [making.panels.len]Need = @splat(.{ .w = 30, .h = 8 });
    const tall = layout(.{ .x = 0, .y = 0, .w = 120, .h = 40 }, &need, true).?;
    try std.testing.expect(!tall.folded);
    const short = layout(.{ .x = 0, .y = 0, .w = 120, .h = 15 }, &need, true).?;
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
