//! Making's body: its head line and repo row, the panels of counts, and under them the pane of the
//! tickets of the line picked. Drawn inside the tab frame; its rows are the sheet's `.line` rows
//! and, gone into a line, its `.entry` rows.
const std = @import("std");
const theme = @import("theme.zig");
const bench = @import("parts.zig");
const app_mod = @import("app.zig");
const keys = @import("keys.zig");
const making = @import("making.zig");
const sheets = @import("plan.zig");
const tabs = @import("tabs.zig");
const draw = @import("draw.zig");
const plan_ctl = @import("plan_ctl.zig");
const App = app_mod.App;
const Writer = std.Io.Writer;
const cellCount = draw.cellCount;

pub const Rect = struct { x: u16, y: u16, w: u16, h: u16 };

const panel_w_least = 30;
const panel_h_least = 4;
const bottom_h = 7;
const box_h_most = 10;

pub const Layout = struct {
    head: u16,
    repo_row: u16,
    boxes: [making.panels.len]Rect,
    bottom: Rect,
};

/// Where the parts sit inside `inner`; none when it is too small to hold the panels, and the
/// plan is drawn as its rail instead.
pub fn layout(inner: Rect) ?Layout {
    const n = making.panels.len;
    const per_row: u16 = @max(1, @min(n, inner.w / panel_w_least));
    const rows: u16 = @intCast((n + per_row - 1) / per_row);
    const bottom: u16 = @min(bottom_h, inner.h / 3);
    if (inner.h < 2 + bottom + rows * panel_h_least or bottom < 4 or inner.w < panel_w_least) return null;
    const area_h = inner.h - 2 - bottom;
    // a panel is as tall as its longest list, not as the screen: the pane follows right under
    const box_h: u16 = @min(area_h / rows, box_h_most);
    var out: Layout = .{ .head = inner.y, .repo_row = inner.y + 1, .boxes = undefined, .bottom = .{ .x = inner.x, .y = inner.y + 2 + rows * box_h, .w = inner.w, .h = bottom } };
    for (0..n) |i| {
        const row: u16 = @intCast(i / per_row);
        const in_row: u16 = @intCast(@min(per_row, n - row * per_row));
        const col: u16 = @intCast(i % per_row);
        const bw = inner.w / in_row;
        out.boxes[i] = .{
            .x = inner.x + col * bw,
            .y = inner.y + 2 + row * box_h,
            .w = if (col + 1 == in_row) inner.w - col * bw else bw,
            .h = box_h,
        };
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
    return .{ .repos = see.repos, .find = see.find };
}

/// The first row of a list of `n` that a body of `rows` shows with `at` in view.
pub fn topOf(at: usize, n: usize, rows: usize) usize {
    return sheets.windowTop(at, n, rows, 0);
}

pub fn paint(app: *App, w: *Writer, r: theme.Roles, lay: Layout, sheet: *const sheets.Sheet) !void {
    const view = app.home.?;
    const b = &app.board.?;
    const scope = scopeOf(app);
    const at = pickedLine(app, sheet);
    const deep = view.deep;
    const inner_x = lay.boxes[0].x;
    const inner_w = lay.bottom.w;

    // the head: each repo's slots, and what auto started
    var head_buf: [200]u8 = undefined;
    var auto_buf: [64]u8 = undefined;
    const auto_said = making.autoWords(b, &auto_buf);
    try bench.fill(w, inner_x, lay.head, inner_w, r.panel);
    try draw.sayCut(w, inner_x + 1, lay.head, making.headWords(b, scope, app.epoch, &head_buf), inner_w -| (cellCount(auto_said) + 4), r.text, r.panel, false);
    try bench.say(w, inner_x + inner_w -| (cellCount(auto_said) + 1), lay.head, auto_said, r.dim, r.panel, false);

    try repoRow(app, w, r, lay);

    var ls: making.Lines = undefined;
    for (making.panels, 0..) |panel, i| {
        making.lines(b, scope, panel, &ls);
        try box(app, w, r, lay.boxes[i], panel, &ls, if (at) |a| (if (a.panel == panel) a.line else null) else null, deep);
    }

    // the pane under: the tickets of the line picked
    const pane = lay.bottom;
    const line_at = at orelse return paintEmpty(w, r, pane);
    making.lines(b, scope, line_at.panel, &ls);
    const line = ls.items[@min(line_at.line, ls.n -| 1)];
    var found: making.Found = .{};
    making.collect(b, scope, app.epoch, line_at.panel, line_at.line, &found);
    const rows = pane.h - 2;
    const edge = if (deep) r.text else r.dim;
    try frameBox(w, r, pane, edge);
    var title_buf: [96]u8 = undefined;
    const title = std.fmt.bufPrint(&title_buf, " {s} · {d} ", .{ line.label, found.total }) catch "";
    try draw.sayCut(w, pane.x + 2, pane.y, title, pane.w -| 4, if (deep) r.accent else r.text, r.panel, true);
    const pick_at: usize = if (deep) blk: {
        const first = (sheet.pickRange(.rail) orelse break :blk 0).first;
        break :blk view.plan_pick -| first;
    } else 0;
    const top = if (deep) topOf(pick_at, found.n, rows) else 0;
    if (found.n == 0) return bench.say(w, pane.x + 2, pane.y + 1, "nothing", r.dim, r.panel, false);
    app.grab.pane(.{ .x = pane.x + 1, .y = pane.y + 1, .w = pane.w -| 2, .h = @intCast(rows) });
    bench.tap = .{ .grab = &app.grab, .gpa = app.gpa };
    defer bench.tap = null;
    for (0..rows) |k| {
        const i = top + k;
        const y: u16 = pane.y + 1 + @as(u16, @intCast(k));
        if (i >= found.n) break;
        const last = k + 1 == rows and found.total > top + rows;
        if (last and !deep) {
            var more: [48]u8 = undefined;
            try bench.say(w, pane.x + 2, y, std.fmt.bufPrint(&more, "… {d} more  ⏎ opens the list", .{found.total - k}) catch "…", r.dim, r.panel, false);
            break;
        }
        const must: u32 = if (app.cardById(found.items[i].ticket)) |card| (if (card.open_comments) |open| open.must() else 0) else 0;
        try entry(w, r, pane, y, found.items[i], must, deep and i == pick_at);
    }
}

fn paintEmpty(w: *Writer, r: theme.Roles, pane: Rect) !void {
    try frameBox(w, r, pane, r.dim);
}

/// A ticket's line in the pane: its repo named in its hue, its number in the same hue, its name, and why at the right.
fn entry(w: *Writer, r: theme.Roles, pane: Rect, y: u16, e: making.Entry, must: u32, lit: bool) !void {
    const bg = if (lit) r.raised else r.panel;
    try bench.fill(w, pane.x + 1, y, pane.w -| 2, bg);
    if (lit) try bench.say(w, pane.x + 1, y, "▌", r.accent, bg, true);
    const repo_w = 11;
    const hue = draw.repoHue(r, e.repo).hue;
    try draw.sayCut(w, pane.x + 3, y, e.repo orelse "", repo_w - 1, hue, bg, false);
    var id_buf: [16]u8 = undefined;
    const id = std.fmt.bufPrint(&id_buf, "#{d}", .{e.ticket}) catch "";
    const id_x = pane.x + 3 + repo_w;
    try bench.say(w, id_x, y, id, hue, bg, false);
    var name_x = id_x + cellCount(id) + 1;
    if (must > 0) {
        var must_buf: [16]u8 = undefined;
        const said = std.fmt.bufPrint(&must_buf, "!{d}", .{must}) catch "";
        try bench.say(w, name_x, y, said, r.failed, bg, true);
        name_x += cellCount(said) + 1;
    }
    const end = pane.x + pane.w -| 2;
    const room = end -| name_x;
    const why_w = @min(cellCount(e.why), room / 2);
    try draw.sayCut(w, end -| why_w, y, e.why, why_w, r.dim, bg, false);
    try draw.sayCut(w, name_x, y, e.name, room -| (why_w + 2), r.text, bg, false);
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
    var title_buf: [48]u8 = undefined;
    const title = std.fmt.bufPrint(&title_buf, " {s} ", .{panel.title()}) catch "";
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
        const ink = if (line.count == 0) r.dim else r.text;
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
            try bench.say(w, inner_x + 1, y, "▌", draw.repoHue(r, line.repo).hue, bg, true);
            try draw.sayCut(w, inner_x + 3, y, line.label, inner_w -| (right_w + 4), r.text, bg, false);
            continue;
        }
        var count_buf: [24]u8 = undefined;
        const count = if (line.moving) |m| std.fmt.bufPrint(&count_buf, "{d}/{d}", .{ m, line.count }) catch "" else std.fmt.bufPrint(&count_buf, "{d}", .{line.count}) catch "";
        const count_ink = if (line.moving) |m| (if (m == 0) r.dim else r.text) else ink;
        try bench.say(w, inner_x + inner_w -| (cellCount(count) + 1), y, count, count_ink, bg, false);
        right_w = cellCount(count) + 1;
        var label_room = inner_w -| (right_w + 3);
        if (line.paused and label_room > 12) {
            try bench.say(w, inner_x + inner_w -| (right_w + 8), y, "paused", r.you, bg, false);
            label_room -|= 7;
        }
        try draw.sayCut(w, inner_x + 2, y, line.label, label_room, if (line.count == 0 and line.moving == null) r.dim else r.text, bg, false);
    }
    _ = app;
}

/// The repo row: `all` and each repo, the one the panels are narrowed to marked.
fn repoRow(app: *const App, w: *Writer, r: theme.Roles, lay: Layout) !void {
    const view = app.home.?;
    const y = lay.repo_row;
    try bench.fill(w, lay.boxes[0].x, y, lay.bottom.w, r.panel);
    var x: usize = lay.boxes[0].x + 1;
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
    const room_end = lay.boxes[0].x + lay.bottom.w;
    if (x + hint.len + 2 < room_end) try bench.say(w, room_end -| (hint.len + 1), y, hint, r.dim, r.panel, false);
}

const Span = struct { x: u16, w: u16 };

/// Where each name of the repo row sits (`all` first): its first cell and its width.
fn repoSpans(app: *const App, lay: Layout, out: *[64]Span) usize {
    const names = plan_ctl.repoRow(app);
    var x: u16 = lay.boxes[0].x + 1;
    const end = lay.boxes[0].x + lay.bottom.w -| 10;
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
/// pane under. Whether it was one.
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
    for (making.panels, 0..) |panel, i| {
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
            app.dirty = true;
            if (again) _ = plan_ctl.goDeeper(app);
            return true;
        }
        return true;
    }
    const pane = lay.bottom;
    if (m.x > pane.x and m.x + 1 < pane.x + pane.w and m.y > pane.y and m.y + 1 < pane.y + pane.h) {
        const line_at = at orelse return true;
        var found: making.Found = .{};
        making.collect(&app.board.?, scope, app.epoch, line_at.panel, line_at.line, &found);
        const rows = pane.h - 2;
        const first = (sheet.pickRange(.rail) orelse return true).first;
        const pick_at = if (view.deep) view.plan_pick -| first else 0;
        const top = if (view.deep) topOf(pick_at, found.n, rows) else 0;
        const i = top + (m.y - pane.y - 1);
        if (i >= found.n) return true;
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
