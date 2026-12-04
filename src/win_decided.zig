//! What the orchestrator decided for the human, in the middle column: one row per ask it answered
//! as lead on their word, oldest first, each with its ticket. A row opens its ticket's card.
const std = @import("std");
const bench = @import("parts.zig");
const app_mod = @import("app.zig");
const draw = @import("draw.zig");
const plan_ctl = @import("plan_ctl.zig");
const modal_ctl = @import("modal_ctl.zig");
const keys = @import("keys.zig");
const tickets = @import("board.zig");
const App = app_mod.App;
const Writer = std.Io.Writer;
const isOpen = app_mod.isOpen;
const isBack = app_mod.isBack;
const isDown = app_mod.isDown;
const isUp = app_mod.isUp;
const movedPick = app_mod.movedPick;
const cellCount = draw.cellCount;

fn total(app: *const App) usize {
    return (app.board orelse return 0).decidedFor().len;
}

/// The list opened in the middle column, with its first row picked. Nothing opens when there is
/// nothing decided.
pub fn open(app: *App) !void {
    if (app.home == null) try app.goHome();
    if (!plan_ctl.hasPlan(app) or total(app) == 0) return;
    app.dropOwned();
    const view = &app.home.?;
    view.detail = null;
    view.item_open = false;
    view.giving = null;
    view.into = null;
    view.repos = false;
    view.claude = null;
    view.claudes = false;
    view.landing = false;
    view.decided = true;
    view.decided_pick = 0;
    view.focus = .plan;
    app.normal = false;
    app.dirty = true;
}

fn openTicket(app: *App, at: usize) !void {
    const view = &app.home.?;
    view.decided = false;
    _ = try app.openDetail(app.board.?.decidedFor()[at].ticket);
}

/// A key with the list open: `j` `k` pick, `⏎` or space the ticket's card, `esc` back.
pub fn key(app: *App, pressed: []const u8) !void {
    var id_buf: [24]u8 = undefined;
    const view = &app.home.?;
    app.dirty = true;
    const n = total(app);
    view.decided_pick = @min(view.decided_pick, n -| 1);
    if (isBack(pressed) or n == 0) {
        view.reopening_ask = null;
        view.decided = false;
        return;
    }
    for (app.board.?.decidedFor()) |done| app.dropRefusal(refusalId(&id_buf, done.ask));
    if (app_mod.anyKey(pressed, &.{"R"})) return reopenPicked(app);
    view.reopening_ask = null;
    if (isDown(pressed) or isUp(pressed)) {
        view.decided_pick = movedPick(view.decided_pick, n, pressed);
        return;
    }
    if (isOpen(pressed) or app_mod.anyKey(pressed, &.{" "})) try openTicket(app, view.decided_pick);
}

/// Where babylon's refusal to reopen decided ask `ask` is kept.
pub fn refusalId(buf: *[24]u8, ask: u32) []const u8 {
    return std.fmt.bufPrint(buf, "reopen-ask:{d}", .{ask}) catch buf[0..0];
}

/// `R` on the picked row: asks, then on the second `R` has babylon reopen its ask; where babylon
/// would refuse, the foot says why at once.
fn reopenPicked(app: *App) !void {
    const view = &app.home.?;
    const done = app.board.?.decidedFor()[view.decided_pick];
    if (done.refusal()) |why| {
        view.reopening_ask = null;
        var id: [24]u8 = undefined;
        try app.refuse(refusalId(&id, done.ask), why);
        return;
    }
    if (view.reopening_ask != done.ask) {
        view.reopening_ask = done.ask;
        return;
    }
    view.reopening_ask = null;
    var id: [24]u8 = undefined;
    try modal_ctl.reopenAsk(app, refusalId(&id, done.ask), done.ask);
}

/// The first row shown, so the picked one is in view.
fn top(app: *const App, body: usize) usize {
    const n = total(app);
    return @min((app.home.?.decided_pick + 1) -| body, n -| body);
}

const foot_text = " ⏎ its card   R reopen   esc back ";
const foot_open = .{ .from = 1, .to = 11 };
const foot_reopen = .{ .from = 14, .to = 24 };
const foot_back = .{ .from = 27, .to = 35 };

/// The cells every row's `#N` takes: the widest one's.
fn idWidth(list: []const tickets.Decided) usize {
    var wide: usize = 0;
    for (list) |done| {
        var idb: [16]u8 = undefined;
        const id = std.fmt.bufPrint(&idb, "#{d}", .{done.ticket}) catch idb[0..0];
        wide = @max(wide, id.len);
    }
    return wide;
}

/// A click on a row picks it, and on the picked one opens its ticket's card; a click on a key
/// of the foot presses it.
pub fn click(app: *App, m: keys.Mouse) !void {
    const rect = app.columnRect() orelse return;
    const foot = rect.y + rect.h - 1;
    if (m.x <= rect.x or m.x + 1 >= rect.x + rect.w) return;
    if (m.y == foot) {
        const at = m.x -| (rect.x + 2);
        if (at >= foot_open.from and at < foot_open.to) try key(app, "\r");
        if (at >= foot_reopen.from and at < foot_reopen.to) try key(app, "R");
        if (at >= foot_back.from and at < foot_back.to) try key(app, "\x1b");
        return;
    }
    if (m.y <= rect.y or m.y > foot) return;
    const at = top(app, @as(usize, foot -| rect.y -| 1)) + (m.y - rect.y - 1);
    if (at >= total(app)) return;
    const view = &app.home.?;
    if (view.decided_pick == at) return openTicket(app, at);
    view.decided_pick = at;
}

pub fn paint(app: *App, w: *Writer) !void {
    const r = app.roles orelse bench.roles();
    const rect = app.columnRect() orelse return;
    const view = app.home.?;
    const list = app.board.?.decidedFor();
    const inner = app_mod.detailWidth(app.columnRoom()).inner;
    const x0 = rect.x + 2;
    const foot = rect.y + rect.h - 1;
    app.grab.window(.{ .x = x0, .y = rect.y + 1, .w = inner, .h = rect.h -| 2 });
    try bench.window(w, r, rect.x, rect.y, rect.w - 1, rect.h + 1, "decided for you", list.len, true);
    const id_w = idWidth(list);
    const first = top(app, @as(usize, foot -| rect.y -| 1));
    var y = rect.y + 1;
    for (list[first..], first..) |done, i| {
        if (y >= foot) break;
        const picked = i == view.decided_pick;
        const bg = if (picked) r.raised else r.panel;
        try bench.fill(w, rect.x + 1, y, inner + 2, bg);
        if (picked) try bench.say(w, rect.x + 1, y, "▌", r.accent, bg, true);
        var idb: [16]u8 = undefined;
        const id = std.fmt.bufPrint(&idb, "#{d}", .{done.ticket}) catch "";
        try bench.say(w, x0, y, id, r.accent, bg, true);
        const text_x = x0 + id_w + 1;
        try draw.sayCut(w, text_x, y, done.text, (x0 + inner) -| text_x, r.text, bg, false);
        y += 1;
    }
    var foot_buf: [64]u8 = undefined;
    var id_buf: [24]u8 = undefined;
    const pick: ?tickets.Decided = if (list.len > 0) list[@min(view.decided_pick, list.len - 1)] else null;
    const refusal = if (pick) |p| app.refusalOf(refusalId(&id_buf, p.ask)) else null;
    if (pick != null and view.reopening_ask == pick.?.ask) {
        try bench.say(w, x0, foot, std.fmt.bufPrint(&foot_buf, " reopen ask #{d}? R again ", .{pick.?.ask}) catch foot_text, r.accent, r.panel, true);
    } else if (refusal) |why| {
        try draw.sayCut(w, x0, foot, why, inner, r.failed, r.panel, false);
    } else try bench.say(w, x0, foot, foot_text, r.dim, r.panel, false);
}
