//! Machine's body: its head line of heat and slots, the units panel and the waiting panel, and
//! under them the pane of the line picked. Drawn inside the tab frame on Making's boxes; its rows
//! are the sheet's `.line` rows and, gone into a line, its `.machine` rows.
const std = @import("std");
const theme = @import("theme.zig");
const bench = @import("parts.zig");
const app_mod = @import("app.zig");
const keys = @import("keys.zig");
const tickets = @import("board.zig");
const making = @import("making.zig");
const machine = @import("machine.zig");
const actions = @import("actions.zig");
const sheets = @import("plan.zig");
const tabs = @import("tabs.zig");
const draw = @import("draw.zig");
const draw_making = @import("draw_making.zig");
const plan_ctl = @import("plan_ctl.zig");
const App = app_mod.App;
const Writer = std.Io.Writer;
pub const Rect = draw_making.Rect;
const cellCount = draw.cellCount;

const actions_w = 28;
const waiting_w = 30;
const units_w_least = 44;
const bottom_h = 7;

pub const Layout = struct {
    head: u16,
    boxes: [machine.panels.len]Rect,
    /// The actions panel, right of the waiting one; none where there are no actions or no room.
    actions: ?Rect = null,
    bottom: Rect,
};

/// Where the parts sit inside `inner`: the units as tall as they are, the waiting panel and the
/// `actions` panel beside them; none when it is too small, and the tab is drawn as its rail
/// instead. Without room for the actions they are left off.
pub fn layout(inner: Rect, units: usize, listed: usize) ?Layout {
    const with = listed > 0 and inner.w >= units_w_least + waiting_w + actions_w;
    const rows = @max(units, std.enums.values(machine.Wait).len);
    if (with) if (place(inner, @max(rows, @min(listed, actions.max)), true)) |lay| return lay;
    return place(inner, rows, false);
}

fn place(inner: Rect, rows: usize, with: bool) ?Layout {
    if (inner.w < units_w_least + waiting_w) return null;
    const box_h: u16 = @intCast(rows + 2);
    if (inner.h < 1 + box_h + bottom_h) return null;
    const side_w: u16 = if (with) waiting_w + actions_w else waiting_w;
    const units_w = inner.w - side_w;
    const y = inner.y + 1;
    return .{
        .head = inner.y,
        .boxes = .{
            .{ .x = inner.x, .y = y, .w = units_w, .h = box_h },
            .{ .x = inner.x + units_w, .y = y, .w = waiting_w, .h = box_h },
        },
        .actions = if (with) .{ .x = inner.x + units_w + waiting_w, .y = y, .w = actions_w, .h = box_h } else null,
        .bottom = .{ .x = inner.x, .y = y + box_h, .w = inner.w, .h = bottom_h },
    };
}

pub fn paint(app: *App, w: *Writer, r: theme.Roles, lay: Layout, sheet: *const sheets.Sheet) !void {
    const view = app.home.?;
    const b = &app.board.?;
    const at = draw_making.pickedLine(app, sheet);
    const deep = view.deep;

    var head_buf: [128]u8 = undefined;
    const cut = if (b.machine()) |m| m.cut() else false;
    try bench.fill(w, lay.bottom.x, lay.head, lay.bottom.w, r.panel);
    try draw.sayCut(w, lay.bottom.x + 1, lay.head, machine.headWords(b, &head_buf), lay.bottom.w -| 2, if (cut) r.you else r.dim, r.panel, cut);

    try unitsBox(app, w, r, lay.boxes[0], if (at) |a| (if (a.panel == .units) a.line else null) else null, deep);
    var ls: making.Lines = undefined;
    machine.lines(b, .waiting, &ls);
    try draw_making.box(app, w, r, lay.boxes[1], .waiting, &ls, if (at) |a| (if (a.panel == .waiting) a.line else null) else null, deep);

    if (lay.actions) |rect| try actionsBox(app, w, r, rect);

    const pane = lay.bottom;
    if (app.actions.showing(app.home.?.plan_pick)) |run| return runPane(w, r, pane, run);
    const line_at = at orelse return draw_making.frameBox(w, r, pane, r.dim);
    machine.lines(b, line_at.panel, &ls);
    if (ls.n == 0) return draw_making.frameBox(w, r, pane, r.dim);
    const line = ls.items[@min(line_at.line, ls.n - 1)];
    var found: machine.Found = .{};
    machine.collect(b, line_at.panel, line_at.line, &found);
    const rows = pane.h - 2;
    try draw_making.frameBox(w, r, pane, if (deep) r.text else r.dim);
    var title_buf: [96]u8 = undefined;
    const title = if (line_at.panel == .units)
        std.fmt.bufPrint(&title_buf, " {s} ", .{line.label}) catch ""
    else
        std.fmt.bufPrint(&title_buf, " {s} · {d} ", .{ line.label, found.total }) catch "";
    try draw.sayCut(w, pane.x + 2, pane.y, title, pane.w -| 4, if (deep) r.accent else r.text, r.panel, true);
    if (found.n == 0) return bench.say(w, pane.x + 2, pane.y + 1, "nothing", r.dim, r.panel, false);
    const pick_at: usize = if (deep) view.plan_pick -| (sheet.pickRange(.rail) orelse return).first else 0;
    const top = if (deep) draw_making.topOf(pick_at, found.n, rows) else 0;
    for (0..rows) |k| {
        const i = top + k;
        if (i >= found.n) break;
        try entry(app, w, r, pane, pane.y + 1 + @as(u16, @intCast(k)), found.items[i], deep and i == pick_at);
    }
}

/// The actions panel: a row for each action, its key, its name, and at the right where its run
/// is: running, ok or failed.
pub fn actionsBox(app: *const App, w: *Writer, r: theme.Roles, rect: Rect) !void {
    try draw_making.frameBox(w, r, rect, r.dim);
    try draw.sayCut(w, rect.x + 2, rect.y, " actions ", rect.w -| 4, r.dim, r.panel, true);
    for (app.actions.slice(), 0..) |*a, i| {
        const y: u16 = rect.y + 1 + @as(u16, @intCast(i));
        if (y + 1 >= rect.y + rect.h) break;
        const key = actions.keyOf(a.id());
        try bench.say(w, rect.x + 2, y, key orelse "·", if (key != null) r.accent else r.dim, r.panel, key != null);
        const mark: []const u8 = switch (a.state) {
            .idle => "",
            .running => "…",
            .ok => "✓",
            .failed => "✗",
        };
        const end = rect.x + rect.w -| 2;
        try bench.say(w, end -| cellCount(mark), y, mark, if (a.state == .failed) r.failed else r.dim, r.panel, a.state == .failed);
        try draw.sayCut(w, rect.x + 5, y, a.label(), (end -| cellCount(mark)) -| (rect.x + 6), if (a.state == .running) r.accent else r.text, r.panel, false);
    }
}

/// The pane of a run: the action's name and where it is, then the last lines it printed.
pub fn runPane(w: *Writer, r: theme.Roles, pane: Rect, run: *const actions.Action) !void {
    try draw_making.frameBox(w, r, pane, r.text);
    var title_buf: [64]u8 = undefined;
    const title = std.fmt.bufPrint(&title_buf, " {s} · {s} ", .{ run.label(), switch (run.state) {
        .running => "running",
        .ok => "ok",
        else => "failed",
    } }) catch "";
    try draw.sayCut(w, pane.x + 2, pane.y, title, pane.w -| 4, if (run.state == .failed) r.failed else r.accent, r.panel, true);
    const rows: usize = pane.h - 2;
    var lines: [16][]const u8 = undefined;
    var n: usize = 0;
    var it = std.mem.splitScalar(u8, run.tail(), '\n');
    while (it.next()) |line| {
        if (n == rows) {
            std.mem.copyForwards([]const u8, lines[0 .. n - 1], lines[1..n]);
            n -= 1;
        }
        lines[n] = line;
        n += 1;
    }
    if (run.tail().len == 0) return bench.say(w, pane.x + 2, pane.y + 1, if (run.state == .running) "running…" else "no output", r.dim, r.panel, false);
    for (lines[0..n], 0..) |line, k| try draw.sayCut(w, pane.x + 2, pane.y + 1 + @as(u16, @intCast(k)), line, pane.w -| 4, r.text, r.panel, false);
}

/// The units panel: a row for each repo's unit, with its state, the build it runs and since when.
fn unitsBox(app: *const App, w: *Writer, r: theme.Roles, rect: Rect, picked: ?usize, deep: bool) !void {
    const focused = picked != null;
    try draw_making.frameBox(w, r, rect, if (focused and !deep) r.text else r.dim);
    try draw.sayCut(w, rect.x + 2, rect.y, " units ", rect.w -| 4, if (focused) r.accent else r.dim, r.panel, true);
    const units = machine.units(&app.board.?);
    if (units.len == 0) return bench.say(w, rect.x + 2, rect.y + 1, "none", r.dim, r.panel, false);
    const inner_x = rect.x + 1;
    const inner_w = rect.w -| 2;
    for (units, 0..) |u, i| {
        const y: u16 = rect.y + 1 + @as(u16, @intCast(i));
        if (y + 1 >= rect.y + rect.h) break;
        const bg = try bench.pickRow(w, r, inner_x, y, inner_w, if (picked != i) .none else if (deep) .resting else .focused);
        try unitRow(app, w, r, inner_x + 1, y, inner_w -| 2, u, bg);
    }
}

const repo_w = 11;
const state_w = 10;
const build_w = 16;
const since_w = 6;

/// One unit's row from `x`, `room` cells wide: its repo's edge and name, the unit, and at the
/// right its state, its build against main's and since when.
fn unitRow(app: *const App, w: *Writer, r: theme.Roles, x: usize, y: u16, room: usize, u: tickets.Machine.Unit, bg: anytype) !void {
    const hue = draw.repoHue(r, u.repo).hue;
    try bench.say(w, x, y, "▌", hue, bg, true);
    try draw.sayCut(w, x + 2, y, u.repo, repo_w - 1, hue, bg, false);
    const end = x + room;
    var right = end;

    var since_buf: [16]u8 = undefined;
    const since = machine.ago(&since_buf, u.since, app.epoch);
    right -|= since_w;
    try bench.say(w, end -| cellCount(since), y, since, r.dim, bg, false);

    right -|= build_w;
    if (u.build) |build| {
        const old = u.old();
        try bench.say(w, right, y, machine.short(build), if (old) r.text else r.dim, bg, old);
        try bench.say(w, right + 8, y, if (old) "≠ main" else "= main", if (old) r.you else r.dim, bg, false);
    } else try bench.say(w, right, y, "·", r.dim, bg, false);

    right -|= state_w;
    if (u.failed) {
        try bench.say(w, right, y, "✗ failed", r.failed, bg, true);
    } else if (u.active) |active| try draw.sayCut(w, right, y, active, state_w - 1, if (std.mem.eql(u8, active, "active")) r.dim else r.text, bg, false);

    const name_x = x + 2 + repo_w;
    if (u.unit) |unit| {
        try draw.sayCut(w, name_x, y, unit, right -| name_x -| 1, r.text, bg, false);
    } else try draw.sayCut(w, name_x, y, "restarts itself", right -| name_x -| 1, r.dim, bg, false);
}

/// A row of the pane: an item with its mark and its action's key, or a unit.
fn entry(app: *const App, w: *Writer, r: theme.Roles, pane: Rect, y: u16, e: machine.Entry, lit: bool) !void {
    const b = &app.board.?;
    const bg = try bench.pickRow(w, r, pane.x + 1, y, pane.w -| 2, if (lit) .focused else .none);
    if (e.what == .unit) return unitRow(app, w, r, pane.x + 3, y, pane.w -| 5, machine.units(b)[e.what.unit], bg);
    const need = b.needsYou()[e.what.need];
    const failed = std.mem.eql(u8, need.kind, "install_failed");
    const mark: []const u8 = if (failed) "✗" else if (std.mem.startsWith(u8, need.id, "restart:")) "↻" else "◇";
    try bench.say(w, pane.x + 3, y, mark, if (failed) r.failed else r.you, bg, true);
    const hue = draw.repoHue(r, e.repo).hue;
    try draw.sayCut(w, pane.x + 5, y, e.repo, repo_w - 1, hue, bg, false);
    const end = pane.x + pane.w -| 2;
    var key_buf: [48]u8 = undefined;
    const key: []const u8 = if (plan_ctl.machineAction(b, e)) |action|
        std.fmt.bufPrint(&key_buf, "⏎ {s}", .{action.label}) catch ""
    else if (e.ticket != null) "space card" else "";
    try bench.say(w, end -| cellCount(key), y, key, if (lit) r.you else r.dim, bg, false);
    const name_x = pane.x + 5 + repo_w;
    try draw.sayCut(w, name_x, y, machine.entryName(b, e), end -| name_x -| cellCount(key) -| 2, r.text, bg, false);
}

/// A click inside Machine's body: a line of a panel picks it, and opens it when it was picked; a
/// row of the pane picks it, and acts as ⏎ when it was picked. Whether it was one.
pub fn click(app: *App, sheet: *const sheets.Sheet, lay: Layout, m: keys.Mouse) !bool {
    const view = &app.home.?;
    const b = &app.board.?;
    if (lay.actions) |rect| if (m.x >= rect.x and m.x < rect.x + rect.w and m.y > rect.y and m.y + 1 < rect.y + rect.h) {
        const row = m.y - rect.y - 1;
        if (row < app.actions.n) try actions.press(app, row);
        return true;
    };
    for (machine.panels, 0..) |panel, i| {
        const rect = lay.boxes[i];
        if (m.x < rect.x or m.x >= rect.x + rect.w or m.y <= rect.y or m.y + 1 >= rect.y + rect.h) continue;
        var ls: making.Lines = undefined;
        machine.lines(b, panel, &ls);
        const line = m.y - rect.y - 1;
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
    if (m.x <= pane.x or m.x + 1 >= pane.x + pane.w or m.y <= pane.y or m.y + 1 >= pane.y + pane.h) return false;
    const line_at = draw_making.pickedLine(app, sheet) orelse return true;
    var found: machine.Found = .{};
    machine.collect(b, line_at.panel, line_at.line, &found);
    const rows = pane.h - 2;
    const first = (sheet.pickRange(.rail) orelse return true).first;
    const pick_at = if (view.deep) view.plan_pick -| first else 0;
    const top = if (view.deep) draw_making.topOf(pick_at, found.n, rows) else 0;
    const i = top + (m.y - pane.y - 1);
    if (i >= found.n) return true;
    if (!view.deep) {
        if (!plan_ctl.goDeeper(app)) return true;
        var fresh: sheets.Sheet = undefined;
        if (!plan_ctl.planSheet(app, &fresh)) return true;
        view.plan_pick = (fresh.pickRange(.rail) orelse return true).first + i;
        app.dirty = true;
        return true;
    }
    const again = view.plan_pick == first + i;
    view.plan_pick = first + i;
    app.dirty = true;
    if (again) if (sheet.picked(view.plan_pick)) |row| try plan_ctl.planAct(app, row, "\r");
    return true;
}

test "the units' pick is the pick ground with a ▌ while the panel has the keys, raised with none when gone deeper, and the panel for the rest" {
    const board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"machine":{"temp":60,"slots":{"allowed":4,"of":4,"cut_for":null},"units":[
        \\{"repo":"arena","unit":null,"active":null,"since":null,"failed":null,"build":"6f2f6c1","main":"6f2f6c1"},
        \\{"repo":"babylon","unit":null,"active":null,"since":null,"failed":null,"build":"6f2f6c1","main":"6f2f6c1"}]},
        \\"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.board = board;
    defer app.board.?.deinit();
    const r = bench.roles();
    const rect: Rect = .{ .x = 0, .y = 0, .w = 60, .h = 6 };
    for ([_]bool{ false, true }) |deep| {
        var buf: [8192]u8 = undefined;
        var w: Writer = .fixed(&buf);
        try unitsBox(&app, &w, r, rect, 0, deep);
        const picked = try bench.probe(w.buffered(), 1, 1);
        try std.testing.expectEqual(@as(u21, if (deep) ' ' else '▌'), picked.cp);
        try std.testing.expectEqual(if (deep) r.raised else r.pick, picked.bg);
        try std.testing.expectEqual(if (deep) r.raised else r.pick, (try bench.probe(w.buffered(), 58, 1)).bg);
        try std.testing.expectEqual(r.panel, (try bench.probe(w.buffered(), 1, 2)).bg);
    }
}
