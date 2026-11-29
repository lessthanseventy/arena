//! The scope chip in the plan's head, `◆ all ▾` or `◆ <project> ▾`, and the dropdown it opens:
//! `all` and each project, a row each with its colour edge, the goal it drives and what is in
//! flight in it.
const std = @import("std");
const color = @import("color.zig");
const theme = @import("theme.zig");
const bench = @import("parts.zig");
const app_mod = @import("app.zig");
const tickets = @import("board.zig");
const sheets = @import("plan.zig");
const draw = @import("draw.zig");
const keys = @import("keys.zig");
const plan_ctl = @import("plan_ctl.zig");
const App = app_mod.App;
const Writer = std.Io.Writer;
const anyKey = app_mod.anyKey;
const movedPick = app_mod.movedPick;
const isOpen = app_mod.isOpen;
const isDown = app_mod.isDown;
const isUp = app_mod.isUp;
const cellCount = draw.cellCount;

/// The dropdown's widest, and the cells of its in-flight count.
const drop_w = 64;
const flight_w = 12;

/// Where the chip is on the head's row: its first cell, the cells it draws, and the cells it keeps,
/// the longest label's, so what follows it does not move when the pick does.
pub const Chip = struct { x: u16, w: u16, room: u16 };

pub fn chipAt(app: *const App) Chip {
    const orch: usize = if (app.oneColumn()) cellCount(App.orch_link) + 2 else 0;
    const x: u16 = @intCast(cellCount(App.plan_title) + orch + 3);
    var longest: usize = 0;
    for (0..plan_ctl.scopeCount(app) + 1) |i| longest = @max(longest, @min(cellCount(plan_ctl.scopeLabel(app, i)), App.scope_label_w));
    var buf: [256]u8 = undefined;
    const picked = cellCount(draw.clipMark(&buf, plan_ctl.scopeLabel(app, app.home.?.plan_repo), App.scope_label_w));
    return .{ .x = x, .w = @intCast(picked + 4), .room = @intCast(longest + 4) };
}

/// The colour of picker entry `i`: the accent for all, a project's home repo's colour (a repo's
/// own with no project), the accent where that repo has none.
fn hue(app: *const App, r: theme.Roles, i: usize) color.RGB {
    if (i == 0) return r.accent;
    const b = &app.board.?;
    const repo = if (b.projects().len > 0) plan_ctl.homeRepo(b.projects()[i - 1]) else b.names[i - 1];
    const got = draw.repoHue(r, repo);
    return if (std.meta.eql(got.hue, r.dim)) r.accent else got.hue;
}

/// The chip, raised as the head's buttons are, in the colour of what the plan is narrowed to.
pub fn paintChip(app: *App, w: *Writer, r: theme.Roles) !void {
    const chip = chipAt(app);
    const i = app.home.?.plan_repo;
    const ink = hue(app, r, i);
    const face = r.raised;
    try bench.say(w, chip.x, 0, "◆ ", ink, face, false);
    try draw.sayCut(w, chip.x + 2, 0, plan_ctl.scopeLabel(app, i), App.scope_label_w, ink, face, true);
    try bench.say(w, chip.x + chip.w - 2, 0, " ▾", r.dim, face, false);
}

/// The dropdown's box under the chip, its border included; null while it is shut.
pub fn rect(app: *const App) ?sheets.Rect {
    const view = app.home orelse return null;
    if (!view.scope_open or app.board == null) return null;
    const x = chipAt(app).x -| 1;
    const w = @min(drop_w, app.boardW() -| x -| 1);
    return .{ .x = x, .y = 1, .w = w, .h = @intCast(plan_ctl.scopeCount(app) + 3) };
}

/// How many of `project`'s tickets are in flight, building or landing; every project's for all.
fn inFlight(b: *const tickets.Board, i: usize) usize {
    const given = b.plan() orelse return 0;
    if (i == 0) return given.now.len;
    var n: usize = 0;
    for (given.now) |item| {
        const repo = item.repo orelse "";
        const in = if (b.projects().len > 0) b.inProject(i - 1, repo) else std.mem.eql(u8, b.names[i - 1], repo);
        n += @intFromBool(in);
    }
    return n;
}

/// The goal entry `i` drives, short: a project's, the plan's for all; none for a repo.
fn goalOf(b: *const tickets.Board, i: usize) []const u8 {
    if (i == 0) return "every project";
    if (b.projects().len == 0) return "";
    const goal = b.projects()[i - 1].goal orelse return "nothing driven";
    return goal.title;
}

/// The row of the dropdown at screen row `y`, if any.
fn rowAt(app: *const App, x: u16, y: u16) ?usize {
    const box = rect(app) orelse return null;
    if (x <= box.x or x + 1 >= box.x + box.w or y < box.y + 1 or y + 1 >= box.y + box.h) return null;
    return y - box.y - 1;
}

/// The dropdown over the plan: its box, and a row to `all` and to each project. The row the
/// keys are on wears the accent bar and a raised ground, the row under the pointer a raised ground.
pub fn paint(app: *App, w: *Writer, r: theme.Roles) !void {
    const box = rect(app) orelse return;
    const view = app.home.?;
    const b = &app.board.?;
    app.grab.cover();
    try bench.window(w, r, box.x, box.y, box.w, box.h, "scope", null, true);
    const hovered = rowAt(app, app.pointer.x, app.pointer.y);
    const name_x = box.x + 4;
    const goal_x = name_x + App.scope_label_w + 2;
    const flight_x = box.x + box.w -| (flight_w + 2);
    for (0..plan_ctl.scopeCount(app) + 1) |i| {
        const y = box.y + 1 + i;
        const on_key = view.scope_row == i;
        const face = if (on_key or hovered == i) r.raised else r.panel;
        try bench.fill(w, box.x + 1, y, box.w -| 2, face);
        if (on_key) try bench.say(w, box.x + 1, y, "▌", r.accent, face, true);
        const ink = hue(app, r, i);
        try bench.say(w, box.x + 2, y, "▌", ink, face, false);
        try draw.sayCut(w, name_x, y, plan_ctl.scopeLabel(app, i), App.scope_label_w, ink, face, view.plan_repo == i);
        try draw.sayCut(w, goal_x, y, goalOf(b, i), flight_x -| goal_x -| 1, r.text, face, false);
        const n = inFlight(b, i);
        var buf: [24]u8 = undefined;
        const words = std.fmt.bufPrint(&buf, "{d} in flight", .{n}) catch "";
        try bench.say(w, flight_x + flight_w -| cellCount(words), y, words, if (n == 0) r.dim else r.text, face, false);
    }
}

/// The dropdown opened, the keys on what the plan is narrowed to.
pub fn open(app: *App) void {
    const view = &app.home.?;
    view.scope_open = true;
    view.scope_row = view.plan_repo;
    app.dirty = true;
}

fn close(app: *App) void {
    app.home.?.scope_open = false;
    app.dirty = true;
}

/// The plan narrowed to entry `i`, the dropdown shut.
fn pick(app: *App, i: usize) void {
    const view = &app.home.?;
    view.plan_repo = i;
    view.plan_pick = 0;
    app.enterBoard();
    close(app);
}

/// A key with the dropdown open: `j` `k` move, `⏎` picks, `esc`, `q` and `r` close.
pub fn key(app: *App, pressed: []const u8) void {
    const view = &app.home.?;
    const last = plan_ctl.scopeCount(app);
    app.dirty = true;
    view.scope_row = movedPick(view.scope_row, last + 1, pressed);
    if (isOpen(pressed)) pick(app, @min(view.scope_row, last));
    if (anyKey(pressed, &.{ "\x1b", "q", "r" })) close(app);
}

/// Whether the pointer at (`x`, `y`) is on the chip.
pub fn onChip(app: *const App, x: u16, y: u16) bool {
    const chip = chipAt(app);
    return y == 0 and x >= chip.x and x < chip.x + chip.w;
}

/// A left click with the dropdown open: a row picks it, anywhere else shuts it.
pub fn click(app: *App, m: keys.Mouse) void {
    if (rowAt(app, m.x, m.y)) |i| return pick(app, i);
    close(app);
}
