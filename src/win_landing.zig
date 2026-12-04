//! The landing queue in the middle column: each repo's tickets in the order babylon lands them,
//! with their stage. A fixing ticket's why sits under its row; `J` `K` move a ticket in its
//! repo's line, `L` lands a held one.
const std = @import("std");
const bench = @import("parts.zig");
const app_mod = @import("app.zig");
const draw = @import("draw.zig");
const plan_ctl = @import("plan_ctl.zig");
const keys = @import("keys.zig");
const keybar = @import("keybar.zig");
const tickets = @import("board.zig");
const sheets = @import("plan.zig");
const App = app_mod.App;
const Card = tickets.Card;
const Writer = std.Io.Writer;
const isOpen = app_mod.isOpen;
const isBack = app_mod.isBack;
const isDown = app_mod.isDown;
const isUp = app_mod.isUp;
const anyKey = app_mod.anyKey;
const movedPick = app_mod.movedPick;
const cellCount = draw.cellCount;

const max_cards = 64;
const held_note = "held for you";

const Line = union(enum) { repo: []const u8, ticket: usize, why: usize };

/// The tickets in a landing queue, a repo after another by name, each in its place.
fn queued(app: *const App, out: *[max_cards]*const Card) []*const Card {
    var n: usize = 0;
    const b = if (app.board) |*b| b else return out[0..0];
    for (b.cards()) |*card| {
        if (card.status != .review or card.land_place == 0 or n == max_cards) continue;
        var at = n;
        while (at > 0 and before(card, out[at - 1])) : (at -= 1) out[at] = out[at - 1];
        out[at] = card;
        n += 1;
    }
    return out[0..n];
}

fn before(a: *const Card, b: *const Card) bool {
    const order = std.mem.order(u8, a.repo orelse "", b.repo orelse "");
    return order == .lt or (order == .eq and a.land_place < b.land_place);
}

fn sameRepo(a: *const Card, b: *const Card) bool {
    return std.mem.eql(u8, a.repo orelse "", b.repo orelse "");
}

fn held(card: *const Card) bool {
    return std.mem.startsWith(u8, card.stage_note, held_note);
}

fn onHold(card: *const Card) bool {
    return std.mem.eql(u8, card.line orelse "", "held");
}

fn fixing(card: *const Card) bool {
    return std.mem.eql(u8, card.stage orelse "", "fixing");
}

/// The first line of a fixing ticket's note, which says what is being fixed; empty for any other.
fn whyOf(card: *const Card) []const u8 {
    if (!fixing(card)) return "";
    return std.mem.sliceTo(card.stage_note, '\n');
}

/// The word for where a ticket in line is.
fn stageWord(card: *const Card) []const u8 {
    if (onHold(card)) return "on hold";
    if (held(card)) return "held ⚑";
    const stage = card.stage orelse return "queued";
    if (std.mem.eql(u8, stage, "verifying")) return "gating";
    return stage;
}

/// The colour of a ticket's stage word, by its role: held is the human's, gating and review are
/// checking, fixing and landing are being made, the rest wait their turn.
fn stageInk(r: @import("theme.zig").Roles, card: *const Card) @TypeOf(r.text) {
    if (held(card) or onHold(card)) return r.you;
    const stage = card.stage orelse return r.queued;
    if (std.mem.eql(u8, stage, "verifying") or std.mem.eql(u8, stage, "reviewing")) return r.checking;
    if (std.mem.eql(u8, stage, "fixing") or std.mem.eql(u8, stage, "landing")) return r.building;
    return r.queued;
}

/// The rows of the window: a repo's name, then its tickets, each fixing one followed by its why.
fn layout(cards: []const *const Card, out: *[3 * max_cards]Line) []Line {
    var n: usize = 0;
    for (cards, 0..) |card, i| {
        if (i == 0 or !sameRepo(cards[i - 1], card)) {
            out[n] = .{ .repo = card.repo orelse "" };
            n += 1;
        }
        out[n] = .{ .ticket = i };
        n += 1;
        if (whyOf(card).len > 0) {
            out[n] = .{ .why = i };
            n += 1;
        }
    }
    return out[0..n];
}

fn lineOf(lines: []const Line, pick: usize) usize {
    for (lines, 0..) |line, i| switch (line) {
        .ticket => |t| if (t == pick) return i,
        else => {},
    };
    return 0;
}

fn top(lines: []const Line, pick: usize, body: usize) usize {
    return @min(lineOf(lines, pick) + 1 -| body, lines.len -| body);
}

/// The landing queue opened in the middle column, its first ticket picked.
pub fn open(app: *App) !void {
    if (app.home == null) try app.goHome();
    if (!plan_ctl.hasPlan(app)) return;
    app.dropOwned();
    const view = &app.home.?;
    view.detail = null;
    view.item_open = false;
    view.giving = null;
    view.into = null;
    view.repos = false;
    view.claude = null;
    view.claudes = false;
    view.decided = false;
    view.landing = true;
    view.landing_pick = 0;
    view.focus = .plan;
    app.normal = false;
    app.dirty = true;
}

/// `babylon queue move` for the picked ticket past its neighbour in the same repo.
fn reorder(app: *App, cards: []const *const Card, pick: usize, down: bool) !void {
    const other = if (down) pick + 1 else pick -| 1;
    if (other == pick or other >= cards.len or !sameRepo(cards[pick], cards[other])) return;
    try app.tellBabylon("babylon queue move {d} {s} {d}", .{ cards[pick].id, if (down) "after" else "before", cards[other].id });
    app.home.?.landing_pick = other;
}

/// A key with the window open: `j` `k` pick, `J` `K` move the ticket, `H` holds it out of the gate
/// line or releases it, `L` lands a held one, `⏎`
/// or space opens its card, `esc` goes back.
pub fn key(app: *App, pressed: []const u8) !void {
    const view = &app.home.?;
    app.dirty = true;
    var buf: [max_cards]*const Card = undefined;
    const cards = queued(app, &buf);
    view.landing_pick = @min(view.landing_pick, cards.len -| 1);
    if (isBack(pressed) or cards.len == 0) {
        view.landing = false;
        return;
    }
    if (isDown(pressed) or isUp(pressed)) {
        view.landing_pick = movedPick(view.landing_pick, cards.len, pressed);
        return;
    }
    const card = cards[view.landing_pick];
    if (anyKey(pressed, &.{ "J", "K" })) return reorder(app, cards, view.landing_pick, anyKey(pressed, &.{"J"}));
    if (anyKey(pressed, &.{"H"})) {
        if (onHold(card)) try app.tellBabylon("babylon gate-release {d}", .{card.id}) else try app.tellBabylon("babylon gate-hold {d}", .{card.id});
        return;
    }
    if (anyKey(pressed, &.{"L"})) {
        if (held(card)) try app.tellBabylon("babylon land {d}", .{card.id});
        return;
    }
    if (isOpen(pressed) or anyKey(pressed, &.{" "})) {
        view.landing = false;
        _ = try app.openDetail(card.id);
    }
}

fn footKeys(out: *[6]keybar.Key) []const keybar.Key {
    out.* = .{
        .{ .key = "J", .label = "lower", .press = "J" },
        .{ .key = "K", .label = "raise", .press = "K" },
        .{ .key = "H", .label = "hold/release", .press = "H" },
        .{ .key = "L", .label = "land held", .press = "L" },
        .{ .key = "⏎", .label = "its card", .press = "\r" },
        .{ .key = "esc", .label = "back", .press = "\x1b" },
    };
    return out;
}

/// A click on a row picks it, and on the picked one opens its card; a click on a key of the
/// foot presses it.
pub fn click(app: *App, m: keys.Mouse) !void {
    const rect = app.columnRect() orelse return;
    const foot = rect.y + rect.h - 1;
    if (m.x <= rect.x or m.x + 1 >= rect.x + rect.w) return;
    if (m.y == foot) {
        var list: [6]keybar.Key = undefined;
        const at = m.x -| (rect.x + 2);
        if (at >= app_mod.detailWidth(app.columnRoom()).inner) return;
        const press = keybar.pressAt(" ", footKeys(&list), at) orelse return;
        return key(app, press);
    }
    if (m.y <= rect.y or m.y > foot) return;
    var buf: [max_cards]*const Card = undefined;
    const cards = queued(app, &buf);
    var lines_buf: [3 * max_cards]Line = undefined;
    const lines = layout(cards, &lines_buf);
    const view = &app.home.?;
    const at = top(lines, @min(view.landing_pick, cards.len -| 1), @as(usize, foot -| rect.y -| 1)) + (m.y - rect.y - 1);
    if (at >= lines.len) return;
    const row = switch (lines[at]) {
        .ticket => |t| t,
        .why => |t| t,
        .repo => return,
    };
    if (view.landing_pick == row) return key(app, "\r");
    view.landing_pick = row;
}

/// `landing · R7 31/44 70%`: the release's landed tickets (tried or to try) of all its tickets.
/// With less than `room` cells the release's name goes first, so the count stays.
pub fn releaseTitle(buf: []u8, rel: tickets.Release, room: usize) []const u8 {
    const landed = rel.tried + rel.to_try;
    if (rel.total == 0) return std.fmt.bufPrint(buf, "landing · {s}", .{rel.name}) catch "landing";
    const full = std.fmt.bufPrint(buf, "landing · {s} {d}/{d} {d}%", .{ rel.name, landed, rel.total, landed * 100 / rel.total }) catch "landing";
    if (cellCount(full) <= room) return full;
    return std.fmt.bufPrint(buf, "landing {d}/{d} {d}%", .{ landed, rel.total, landed * 100 / rel.total }) catch "landing";
}

pub fn paint(app: *App, w: *Writer) !void {
    const r = app.roles orelse bench.roles();
    const rect = app.columnRect() orelse return;
    const view = app.home.?;
    var buf: [max_cards]*const Card = undefined;
    const cards = queued(app, &buf);
    var lines_buf: [3 * max_cards]Line = undefined;
    const lines = layout(cards, &lines_buf);
    const inner = app_mod.detailWidth(app.columnRoom()).inner;
    const x0 = rect.x + 2;
    const foot = rect.y + rect.h - 1;
    app.grab.window(.{ .x = x0, .y = rect.y + 1, .w = inner, .h = rect.h -| 2 });
    var title_buf: [64]u8 = undefined;
    const title = if (app.board.?.release()) |rel| releaseTitle(&title_buf, rel, @as(usize, rect.w) -| 14) else "landing";
    try bench.window(w, r, rect.x, rect.y, rect.w - 1, rect.h + 1, title, cards.len, true);
    if (cards.len == 0) {
        try bench.say(w, x0, rect.y + 1, "nothing in line", r.dim, r.panel, false);
        return;
    }
    const pick = @min(view.landing_pick, cards.len - 1);
    const first = top(lines, pick, @as(usize, foot -| rect.y -| 1));
    var y = rect.y + 1;
    for (lines[first..]) |line| {
        if (y >= foot) break;
        switch (line) {
            .repo => |name| {
                var n: usize = 0;
                for (cards) |c| {
                    if (std.mem.eql(u8, c.repo orelse "", name)) n += 1;
                }
                var tally: [24]u8 = undefined;
                const said = std.fmt.bufPrint(&tally, "{d} in line", .{n}) catch "";
                try bench.say(w, x0, y, name, draw.repoHue(r, name).hue, r.panel, true);
                try bench.say(w, x0 + inner -| cellCount(said), y, said, r.dim, r.panel, false);
            },
            .ticket => |i| try paintTicket(app, w, r, cards[i], i == pick, x0, y, inner),
            .why => |i| {
                try draw.sayCut(w, x0 + 4, y, whyOf(cards[i]), inner -| 4, r.dim, r.panel, false);
            },
        }
        y += 1;
    }
    var list: [6]keybar.Key = undefined;
    var foot_buf: [128]u8 = undefined;
    try draw.sayCut(w, x0, foot, keybar.write(&foot_buf, " ", footKeys(&list)), inner, r.dim, r.panel, false);
}

fn paintTicket(app: *App, w: *Writer, r: @import("theme.zig").Roles, card: *const Card, picked: bool, x0: usize, y: u16, inner: usize) !void {
    const bg = if (picked) r.raised else r.panel;
    try bench.fill(w, x0 - 1, y, inner + 2, bg);
    if (picked) try bench.say(w, x0 - 1, y, "▌", r.accent, bg, true);
    var place: [8]u8 = undefined;
    const num = std.fmt.bufPrint(&place, "{d}", .{card.land_place}) catch "";
    try bench.say(w, x0 + 2 -| cellCount(num), y, num, r.dim, bg, false);
    var idb: [16]u8 = undefined;
    const id = std.fmt.bufPrint(&idb, "#{d}", .{card.id}) catch "";
    try bench.say(w, x0 + 3, y, id, draw.repoHue(r, card.repo).hue, bg, true);
    var age_buf: [16]u8 = undefined;
    const age = sheets.ago(&age_buf, if (onHold(card)) card.line_at else card.stage_at, app.epoch);
    const word = stageWord(card);
    const right_x = x0 + inner -| (cellCount(word) + 2 + cellCount(age));
    try bench.say(w, right_x, y, word, stageInk(r, card), bg, held(card));
    try bench.say(w, right_x + cellCount(word) + 2, y, age, r.dim, bg, false);
    const title_x = x0 + 4 + cellCount(id);
    try draw.sayCut(w, title_x, y, card.name(), right_x -| title_x -| 1, r.text, bg, false);
}
