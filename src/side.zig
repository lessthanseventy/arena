//! The right of the tabs' frame when the thing picked is one ticket, an idea, a thing made or an
//! item of Needs you: its lines, as `win_detail.fill` lays a ticket's out.
const std = @import("std");
const app_mod = @import("app.zig");
const model = @import("model.zig");
const tickets = @import("board.zig");
const sheets = @import("plan.zig");
const picture = @import("picture.zig");
const text_mod = @import("text.zig");
const win_detail = @import("win_detail.zig");
const App = app_mod.App;

/// Whether babylon says the install of a landed ticket failed.
pub fn installFailed(card: *const tickets.Card) bool {
    const l = card.landing orelse return false;
    const words = l.install orelse return false;
    return std.mem.indexOf(u8, words, "fail") != null;
}

/// A ticket babylon sent back (stage `failed`): whether its Claude is at work on it, why it came
/// back, when, and what it waits on before anyone has to act: its `waiting_on`, else an open blocker.
pub const Back = struct {
    fixing: bool,
    idle: bool,
    cause: []const u8,
    at: ?[]const u8,
    waits: ?tickets.WaitingOn = null,
    /// Whether its holder's pane has not read the send-back, and since when in seconds; none
    /// when babylon names no pane.
    unread: ?bool = null,
    unread_at: ?i64 = null,
};

/// How long a send-back may stay unread before its Claude counts as never woken: babylon's wake
/// hook reads it to a session in seconds, whatever the load.
pub const unread_grace_s = 60;

/// What Needs you says of a sent-back ticket whose Claude sits idle with nothing recorded to wait
/// on, or none while the send-back is young and unread, the wake hook still at it.
pub fn idleBackSaid(app: *const App, item: tickets.NowItem) ?[]const u8 {
    const back = sentBack(app, item) orelse return null;
    if (!back.idle or back.waits != null or item.paused) return null;
    const unread = back.unread orelse return "sent back: its Claude is idle";
    if (!unread) return "sent back: read, its Claude stopped";
    if (back.unread_at) |at| if (app.epoch - at < unread_grace_s) return null;
    return "sent back: its Claude never woke";
}

pub fn sentBack(app: *const App, item: tickets.NowItem) ?Back {
    if (!std.mem.eql(u8, item.stage orelse "", "failed")) return null;
    const card = app.cardById(item.ticket);
    const win = if (item.holder()) |held| app.paneWindow(held) else null;
    const mark: model.Mark = if (win) |at| at.session.wins.items[at.index].claude else .waiting;
    return .{
        .fixing = mark == .working or mark == .background,
        .idle = win != null and mark != .waiting and mark != .working and mark != .background,
        .cause = if (card) |c| text_mod.sentBackCause(c.stage_note) else "",
        .at = if (card) |c| c.stage_at orelse item.since else item.since,
        .unread = if (card) |c| c.back_unread else null,
        .unread_at = if (card) |c| tickets.epochOf(c.back_unread_since) else null,
        .waits = item.waiting_on orelse if (card) |c| c.waiting_on orelse
            if (c.blocked_by.len > 0) tickets.WaitingOn{ .ticket = c.blocked_by[0] } else null else null,
    };
}

/// How long a Claude may stay marked background before a stalled ticket of it is stuck again: a
/// hung run, or a finish its session never heard of, would otherwise hide it for good.
pub const run_bound_s = 30 * 60;

/// Whether the Claude holding `item` ended its turn with a background task still running, and
/// not for longer than `run_bound_s`: it is waiting on that run, which is not stuck.
pub fn onItsRun(app: *const App, item: tickets.NowItem) bool {
    const held = item.holder() orelse return false;
    const at = app.paneWindow(held) orelse return false;
    const win = at.session.wins.items[at.index];
    return win.claude == .background and app.epoch - win.since < run_bound_s;
}

fn claudeLine(app: *const App, lines: *sheets.Lines, item: tickets.NowItem) []const u8 {
    const held = item.holder() orelse return "";
    const at = app.paneWindow(held) orelse return "";
    const win = at.session.wins.items[at.index];
    const word: []const u8 = switch (win.claude) {
        .working, .background => "working",
        .waiting => "waiting on you",
        .stalled => "stopped",
        .done => "done",
        .none => "idle",
    };
    return lines.print("{s} · {s}:{d}", .{ word, at.session.name, win.index });
}

/// `text` without its `<…>` runs (a hook's injected markup), its spaces closed up, in `buf`. A
/// tag opens on `<` and a letter or `/`, so a builder's "a < b" keeps its `<`.
fn untagged(buf: []u8, text: []const u8) []const u8 {
    var n: usize = 0;
    var in_tag = false;
    var space = true;
    for (text, 0..) |c, i| {
        if (c == '<' and i + 1 < text.len and (std.ascii.isAlphabetic(text[i + 1]) or text[i + 1] == '/')) in_tag = true;
        if (in_tag) {
            if (c == '>') in_tag = false;
            continue;
        }
        const blank = c == ' ' or c == '\n' or c == '\t';
        if (blank and space) continue;
        if (n == buf.len) break;
        buf[n] = if (blank) ' ' else c;
        n += 1;
        space = blank;
    }
    return std.mem.trimEnd(u8, buf[0..n], " ");
}

test "a now line drops tag text and keeps the words between the tags" {
    var buf: [64]u8 = undefined;
    try std.testing.expectEqualStrings("Stop hook feedback", untagged(&buf, "<task-notification> <summary>Stop hook feedback</summary> </task-notification>"));
    try std.testing.expectEqualStrings("a b", untagged(&buf, "a <x\ny> b <unclosed"));
    try std.testing.expectEqualStrings("if a < b then", untagged(&buf, "if a < b then"));
}

/// The lines of the thing `row` is, `ww` cells wide; none for a thing whose right is its rows.
pub fn fill(app: *const App, row_in: sheets.Row, ww: usize, lines: *sheets.Lines) void {
    const b = &app.board.?;
    const given = b.plan().?;
    var age: [16]u8 = undefined;
    var row = row_in;
    // a ticket in flight reads the same whichever list the pick is in: the lists change as the board does
    switch (row.kind) {
        .next, .step, .todo, .backlog => if (row.ticket) |id| for (given.now, 0..) |item, i| {
            if (item.ticket != id) continue;
            row.kind = .now;
            row.item = i;
            break;
        },
        .entry => if (row.ticket) |id| if (app.cardById(id) == null) {
            for (given.next, 0..) |item, i| if (item.ticket == id) {
                row.kind = .next;
                row.item = i;
            };
            if (row.kind == .entry) for (given.goals, 0..) |goal, gi| for (goal.steps, 0..) |step, si| if (step.ticket == id) {
                row.kind = .step;
                row.item = gi;
                row.part = @intCast(si);
            };
        },
        else => {},
    }
    switch (row.kind) {
        .now => {
            const item = given.now[row.item];
            const since = sheets.ago(&age, item.since, app.epoch);
            const stage = if (item.paused) "paused" else if (sentBack(app, item)) |back| blk: {
                var back_age: [16]u8 = undefined;
                const when = sheets.ago(&back_age, back.at, app.epoch);
                const ago_word = if (when.len == 0 or std.mem.eql(u8, when, "now")) "" else " ago";
                break :blk lines.print("sent back{s}{s}{s}{s}{s}", .{ if (when.len > 0) " " else "", when, ago_word, if (back.cause.len > 0) " · " else "", back.cause });
            } else lines.print("{s}{s}{s}", .{ item.stage orelse item.state, if (since.len > 0) " for " else "", since });
            var said: [64]u8 = undefined;
            const wait = if (item.stalled != null and onItsRun(app, item)) "waiting on its run" else if (item.stalled) |why| lines.print("stuck: {s}", .{why}) else if (item.waiting_on) |on| lines.print("{s}", .{on.say(&said)}) else "";
            const doing = if (item.installing()) "installing the landed build" else if (item.session) |at| blk: {
                const tool = at.doing orelse "";
                const words = at.said orelse "";
                var plain: [512]u8 = undefined;
                break :blk lines.print("{s}", .{untagged(&plain, lines.print("{s}{s}{s}", .{ tool, if (tool.len > 0 and words.len > 0) " · " else "", words }))});
            } else "";
            win_detail.fill(app, lines, .{ .ticket = item.ticket, .title = item.name(), .wait = wait, .stage = stage, .claude = claudeLine(app, lines, item), .doing = doing, .steps = lines.print("{s}", .{@import("draw_tabs.zig").stagesSaid(item, &said)}) }, ww, 0);
        },
        .next => {
            const item = given.next[row.item];
            const filed = sheets.ago(&age, if (app.cardById(item.ticket)) |card| card.inserted_at else null, app.epoch);
            const stage = lines.print("todo{s} · next {d}{s}{s}", .{ if (item.pinned()) " · pinned" else "", row.item + 1, if (filed.len > 0) " · filed " else "", filed });
            win_detail.fill(app, lines, .{ .ticket = item.ticket, .title = item.name(), .why = item.why, .wait = win_detail.waitWords(lines, item.waits_on), .stage = stage }, ww, 0);
        },
        .step => {
            const step = given.goals[row.item].steps[row.part];
            const card = app.cardById(step.ticket);
            const stage = lines.print("{s}", .{std.mem.trim(u8, step.state, " ")});
            win_detail.fill(app, lines, .{ .ticket = step.ticket, .title = if (card) |c| c.name() else step.short orelse "", .wait = win_detail.waitWords(lines, step.waits_on), .stage = stage }, ww, 0);
        },
        .todo, .backlog, .entry => {
            const id = row.ticket orelse return;
            const card = app.cardById(id) orelse return;
            const filed = sheets.ago(&age, card.inserted_at, app.epoch);
            var place: [16]u8 = undefined;
            const queued = if (sheets.nextPlace(given, id)) |at| std.fmt.bufPrint(&place, " · next {d}", .{at}) catch "" else "";
            const where: []const u8 = switch (row.kind) {
                .todo => "todo",
                .backlog => "backlog",
                else => @tagName(card.status),
            };
            const stage = lines.print("{s} · {s}{s}{s}{s}", .{ where, card.priority, queued, if (filed.len > 0) " · filed " else "", filed });
            const wait = win_detail.blockerWords(lines, card.blocked_by);
            win_detail.fill(app, lines, .{ .ticket = id, .title = card.title, .wait = wait, .stage = stage }, ww, 0);
        },
        .idea => {
            const idea = given.ideas[row.item];
            lines.name(idea.title, @max(ww -| 2, 8), 0, app.sized_text);
            lines.add(.{});
            var state: [64]u8 = undefined;
            lines.field(0, "state", "{s}", .{sheets.Sheet.ideaLabel(&state, idea, app.epoch)});
            lines.field(0, "do", "{s}", .{switch (sheets.Sheet.ideaState(idea)) {
                .idea => "⏎ plans it into steps",
                .planning => "⏎ goes to the Claude planning it",
                .draft => "⏎ opens the draft's steps",
            }});
        },
        .event => {
            lines.wrap(row.text, @max(ww -| 2, 8), 0);
            const event = @import("tabs.zig").eventOf(b, row);
            lines.add(.{});
            lines.field(0, "when", "{s} ago", .{sheets.ago(&age, event.at, app.epoch)});
        },
        .made => {
            const thing = given.madeOf(row.ticket orelse 0) orelse return;
            const card = app.cardById(thing.ticket);
            lines.name(if (card) |c| c.title else thing.short, @max(ww -| 2, 8), 0, app.sized_text);
            lines.add(.{});
            if (thing.changed) |words| {
                lines.wrap(words, @max(ww -| 2, 8), 0);
                lines.add(.{});
            }
            const landed = sheets.ago(&age, thing.at, app.epoch);
            lines.field(0, "landed", "{s}{s}{s}", .{ landed, if (landed.len > 0) " · " else "", if (thing.live) "live" else "not live yet" });
            for (thing.needs) |need| lines.fieldWhole(0, "needs", need, @max(ww -| 2, 8));
            lines.field(0, "verdict", "{s}", .{switch (@import("tabs.zig").verdictOf(thing.verdict)) {
                .works => "✔ works",
                .not_right => "✗ not right",
                .landed => "✔ landed, nothing to try",
                else => "● not tried yet",
            }});
            if (card) |c| if (installFailed(c)) lines.field(0, "install", "✗ failed", .{});
            if (card) |c| win_detail.commentsField(lines, c, 0);
            for (thing.evidence, 0..) |item, i| {
                if (i == 0) lines.add(.{});
                const note = std.mem.eql(u8, item.kind, "txt");
                lines.fieldWhole(0, if (note) "note" else "picture", if (item.line.len > 0) item.line else std.fs.path.basename(item.path), @max(ww -| 2, 8));
            }
            for (thing.evidence) |item| {
                if (!picture.draws(item)) continue;
                const at = picture.slot(app, item.path) orelse continue;
                const size = picture.cells(app, item.path, ww -| 2) orelse continue;
                lines.add(.{});
                lines.add(.{ .size = .picture, .rows = size.rows, .pic = @intCast(at) });
                for (1..size.rows) |_| lines.add(.{});
            }
        },
        .need => {
            const need = b.needsYou()[row.item];
            lines.wrap(need.said(), @max(ww -| 2, 8), 0);
            lines.add(.{});
            if (need.about.len > 0) {
                lines.wrap(need.about, @max(ww -| 2, 8), 0);
                lines.add(.{});
            }
            if (need.advice.len > 0) {
                lines.fieldWhole(0, "reviewer", need.advice, @max(ww -| 2, 8));
                lines.add(.{});
            }
            for (need.actions) |action| if (need.recommends(action)) lines.wrap(lines.print("Recommended: {s} {s}", .{ action.key, action.label }), @max(ww -| 2, 8), 0);
            if (need.risks) |risks| if (risks.len > 0) lines.fieldWhole(0, "risks", risks, @max(ww -| 2, 8));
            if (need.recommend != null or need.risks != null) lines.add(.{});
            var offered: usize = 0;
            for (need.actions) |action| offered += @intFromBool(app.offered(action));
            if (offered > 0) {
                lines.wrap("Press its key to answer:", @max(ww -| 2, 8), 0);
            } else if (need.ticket != null) {
                lines.wrap(if (std.mem.eql(u8, need.kind, "sendback")) "Nothing to answer here: it was sent back. ⏎ opens its card, which says what went wrong and what can be done." else "Nothing to answer here. ⏎ opens its card.", @max(ww -| 2, 8), 0);
            }
            for (need.actions) |action| if (app.offered(action)) {
                const mark: []const u8 = if (need.recommends(action)) " · recommended" else "";
                if (action.does.len > 0) lines.field(0, action.key, "{s} · {s}{s}", .{ action.label, action.does, mark }) else lines.field(0, action.key, "{s}{s}", .{ action.label, mark });
            };
            if (need.machine.len > 0) {
                lines.add(.{});
                lines.wrap(need.machine, @max(ww -| 2, 8), 0);
            }
            for (need.steps) |step| lines.field(0, "try", "{s}", .{step.text});
            if (need.doc) |doc| lines.field(0, "doc", "{s}", .{doc});
        },
        else => {},
    }
}
