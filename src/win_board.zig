//! The board: Doing's one list across every repo, ordered by time. Landed today lies above the
//! `now` line; below it the pipeline, what is being built, and next. Each row is its state word,
//! `#id`, short name, repo, `◆` when the ticket is a step of the goal driven, one wait word, and
//! its age.
const std = @import("std");
const color = @import("color.zig");
const theme = @import("theme.zig");
const bench = @import("parts.zig");
const app_mod = @import("app.zig");
const model = @import("model.zig");
const tickets = @import("board.zig");
const sheets = @import("plan.zig");
const draw = @import("draw.zig");
const text_mod = @import("text.zig");
const win_detail = @import("win_detail.zig");
const win_next = @import("win_next.zig");
const plan_ctl = @import("plan_ctl.zig");
const App = app_mod.App;
const Writer = std.Io.Writer;
const cellCount = draw.cellCount;
const repoHue = draw.repoHue;

const state_x = 2;
const state_w = 13;
/// Where a row's `#id` starts, and so what an opened row's block is indented to.
pub const id_x = state_x + state_w + 1;
const name_x = id_x + 7;
const repo_w = 10;
/// How far a stack's steps are indented under its row.
const step_indent = 2;
/// How far a group's rows are indented under its heading.
const group_indent = 2;
/// What marks a stack wherever it is drawn.
pub const stack_mark = "▣";
const fix_chip = "fix";
const wait_w = 14;

const Scratch = struct {
    state: [40]u8 = undefined,
    wait: [64]u8 = undefined,
    age: [16]u8 = undefined,
    place: [16]u8 = undefined,
    said: [64]u8 = undefined,
};

/// What a board row says of its ticket.
const Facts = struct {
    id: u32,
    state: []const u8,
    lead: color.RGB,
    repo: ?[]const u8,
    name: []const u8,
    wait: []const u8 = "",
    wait_lead: color.RGB,
    age: []const u8 = "",
};

/// Whether babylon says the install of a landed ticket failed.
pub fn installFailed(card: *const tickets.Card) bool {
    const l = card.landing orelse return false;
    const words = l.install orelse return false;
    return std.mem.indexOf(u8, words, "fail") != null;
}

/// Whether ticket `id` is a step of the goal being driven.
fn inDrivenGoal(given: *const tickets.Plan, id: u32) bool {
    const epic = given.driving orelse return false;
    for (given.goals) |goal| if (goal.epic == epic) for (goal.steps) |step| {
        if (step.ticket == id) return true;
    };
    return false;
}

/// A ticket babylon sent back (stage `failed`): whether its Claude is at work on it, why it came
/// back, when, and what it waits on before anyone has to act: its `waiting_on`, else an open blocker.
pub const Back = struct { fixing: bool, idle: bool, cause: []const u8, at: ?[]const u8, waits: ?tickets.WaitingOn = null };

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
        .waits = item.waiting_on orelse if (card) |c| c.waiting_on orelse
            if (c.blocked_by.len > 0) tickets.WaitingOn{ .ticket = c.blocked_by[0] } else null else null,
    };
}

fn facts(app: *const App, r: theme.Roles, row: sheets.Row, s: *Scratch) ?Facts {
    const given = app.board.?.plan().?;
    switch (row.kind) {
        .landed => {
            const id = row.ticket.?;
            const card = app.cardById(id);
            const failed = if (card) |c| installFailed(c) else false;
            return .{
                .id = id,
                .state = "✓ landed",
                .lead = r.landed,
                .repo = if (card) |c| c.repo else null,
                .name = if (card) |c| c.name() else "",
                .wait = if (failed) "✗ install" else "",
                .wait_lead = if (failed) r.failed else r.dim,
                .age = sheets.ago(&s.age, if (card) |c| c.closed_at else null, app.epoch),
            };
        },
        .now => {
            const item = given.now[row.item];
            const stage = item.stage orelse item.state;
            const eql = std.mem.eql;
            const back = sentBack(app, item);
            const state: []const u8, const lead: color.RGB = if (item.paused)
                .{ "⏸ paused", r.queued }
            else if (back) |b|
                (if (b.fixing) .{ "↺ fixing", r.building } else .{ if (row.grp > 0) "↺" else "↺ sent back", r.failed })
            else if (item.stalled != null)
                .{ "◇ stuck", r.failed }
            else if (item.waiting_on) |on|
                .{ if (on.ticket) |id| std.fmt.bufPrint(&s.state, "◷ waits #{d}", .{id}) catch "◷ waits" else "◷ waits", r.queued }
            else if (eql(u8, stage, "queued"))
                .{ if (item.place) |n| std.fmt.bufPrint(&s.state, "» queued {s}", .{sheets.place(n, &s.place)}) catch "» queued" else "» queued", r.queued }
            else if (eql(u8, item.state, "landing"))
                .{ std.fmt.bufPrint(&s.state, "◒ {s}", .{stage}) catch stage, r.checking }
            else if (row.grp > 0 and eql(u8, stage, "building"))
                .{ "◐", r.building }
            else
                .{ std.fmt.bufPrint(&s.state, "◐ {s}", .{stage}) catch stage, r.building };
            return .{
                .id = item.ticket,
                .state = state,
                .lead = lead,
                .repo = item.repo,
                .name = item.name(),
                .wait = if (item.paused) "" else if (back) |b| (if (b.waits) |on| on.say(&s.wait) else b.cause) else if (item.waiting_on) |on| (if (on.ticket == null) on.say(&s.wait) else "") else "",
                .wait_lead = r.dim,
                .age = sheets.ago(&s.age, if (back) |b| b.at else item.since, app.epoch),
            };
        },
        .next => {
            const item = given.next[row.item];
            const more = sheets.Sheet.openBlockers(given, row.item);
            const word = if (row.part == 1) "" else if (row.nest > 0) (if (more > 1) std.fmt.bufPrint(&s.wait, "+{d} more", .{more - 1}) catch "" else "") else win_next.nextLabel(item, &s.wait);
            const ready = item.held == null and tickets.Wait.first(item.waits_on) == null;
            return .{
                .id = item.ticket,
                .state = if (row.grp > 0) "·" else "· up next",
                .lead = r.dim,
                .repo = item.repo,
                .name = item.name(),
                .wait = word,
                .wait_lead = if (ready) r.landed else r.dim,
            };
        },
        else => return null,
    }
}

/// `text` in `room` cells, cut at a word with `…` when it does not fit.
fn cutWord(buf: []u8, text: []const u8, room: usize) []const u8 {
    if (cellCount(text) <= room) return text;
    const hard = text_mod.cut(buf, text, room);
    const body = if (std.mem.endsWith(u8, hard, "…")) hard[0 .. hard.len - "…".len] else hard;
    const at = std.mem.lastIndexOfScalar(u8, body, ' ') orelse return hard;
    if (at < 4) return hard;
    const kept = std.mem.trimEnd(u8, body[0..at], " ");
    const mark = std.fmt.bufPrint(buf[kept.len..], "…", .{}) catch return hard;
    return buf[0 .. kept.len + mark.len];
}

fn nameRoom(ww: usize) usize {
    return @max(8, @min(40, ww * 2 / 9));
}

/// Toggles the stack of `epic`'s steps folded under its row or listed, for the session.
pub fn fold(app: *App, epic: u32) void {
    if (std.mem.indexOfScalar(u32, app.stacks_shut[0..app.stacks_shut_n], epic)) |at| {
        app.stacks_shut[at] = app.stacks_shut[app.stacks_shut_n - 1];
        app.stacks_shut_n -= 1;
    } else if (app.stacks_shut_n < app.stacks_shut.len) {
        app.stacks_shut[app.stacks_shut_n] = epic;
        app.stacks_shut_n += 1;
    }
    app.dirty = true;
}

/// Whether ticket `id` is a step of the goal `epic`.
fn stepOf(given: *const tickets.Plan, epic: u32, id: ?u32) bool {
    const step = id orelse return false;
    for (given.goals) |goal| if (goal.epic == epic) for (goal.steps) |s| {
        if (s.ticket == step) return true;
    };
    return false;
}

/// A `+N more` line opens up next whole; a `+N waiting` or `− fewer` line opens or shuts the chain
/// under `ticket`.
pub fn openMore(app: *App, ticket: ?u32) void {
    app.dirty = true;
    const t = ticket orelse {
        app.next_all = !app.next_all;
        return;
    };
    if (std.mem.indexOfScalar(u32, app.chains_open[0..app.chains_open_n], t)) |at| {
        app.chains_open[at] = app.chains_open[app.chains_open_n - 1];
        app.chains_open_n -= 1;
    } else if (app.chains_open_n < app.chains_open.len) {
        app.chains_open[app.chains_open_n] = t;
        app.chains_open_n += 1;
    }
}

/// Folds board group `g` to its heading, or opens it again.
pub fn foldGroup(app: *App, g: usize) void {
    app.groups_shut ^= @as(u8, 1) << @intCast(g);
    app.dirty = true;
}

/// Whether the pointer's row lights `row`: itself, a stack's steps when it is the stack's row, and
/// the stack's row when it is one of its steps.
pub fn hoverLit(app: *const App, sheet: *const sheets.Sheet, row: sheets.Row) bool {
    if (app.card_hover != null and row.ticket == app.card_hover and app.home != null and app.home.?.detail != null) return true;
    const over = sheet.picked(app.plan_hover orelse return false) orelse return false;
    if (over.chain != 0 and row.chain == over.chain) return true;
    if (row.pick != null and row.pick == over.pick) return true;
    const given = app.board.?.plan().?;
    if (over.kind == .focal) return (row.under != null and row.under == over.ticket) or stepOf(given, over.ticket.?, row.ticket);
    if (row.kind == .focal) return stepOf(given, row.ticket.?, over.ticket);
    if (over.kind == .stack or over.kind == .goal) return row.under != null and row.under == over.ticket;
    return (row.kind == .stack or row.kind == .goal) and over.under != null and over.under == row.ticket;
}

/// A stack's row: its fold glyph, `building k/n`, the stack mark and `#E` with its name, its repo
/// and how many of its steps are in each state.
fn paintStack(app: *App, w: *Writer, r: theme.Roles, row: sheets.Row, y: u16, x0: usize, ww: usize, bg: color.RGB) !void {
    const given = app.board.?.plan().?;
    const goal = given.goals[row.item];
    const count = tickets.stackCount(given, goal);
    var word_buf: [32]u8 = undefined;
    const word = tickets.stackWord(&word_buf, count);
    const landed = count.open == 0 and count.landed > 0;
    try bench.say(w, x0 + 1, y, if (row.part == 1) "▸" else "▾", r.dim, bg, false);
    try bench.say(w, x0 + state_x, y, word, if (landed) r.landed else if (count.building == 0 and count.submitted > 0) r.checking else r.building, bg, false);
    var idb: [16]u8 = undefined;
    const id = std.fmt.bufPrint(&idb, "#{d}", .{goal.epic}) catch "";
    try bench.say(w, x0 + id_x, y, id, r.accent, bg, true);
    try bench.say(w, x0 + name_x - 2, y, stack_mark, r.accent, bg, false);
    const room = nameRoom(ww);
    var cut_buf: [256]u8 = undefined;
    try bench.say(w, x0 + name_x, y, cutWord(&cut_buf, goal.name(), room), r.text, bg, false);
    const first = if (goal.steps.len > 0) app.cardById(goal.steps[0].ticket) else null;
    const repo = if (first) |c| c.repo else null;
    const repo_x = x0 + name_x + room + 1;
    var rb: [32]u8 = undefined;
    if (repo_x + repo_w <= x0 + ww -| 1) try bench.say(w, repo_x, y, text_mod.cut(&rb, repo orelse "", repo_w - 1), repoHue(r, repo).hue, bg, false);
}

/// A group's heading: its fold glyph, name and count, and the reason the whole group shares.
fn paintGroup(app: *const App, w: *Writer, r: theme.Roles, row: sheets.Row, y: u16, x0: usize, ww: usize, bg: color.RGB) !void {
    _ = app;
    const lead = switch (row.grp) {
        1 => r.checking,
        2 => r.building,
        3 => r.failed,
        else => r.dim,
    };
    try bench.say(w, x0 + 1, y, if (row.part == 1) "▸" else "▾", r.dim, bg, false);
    const name = sheets.group_names[row.grp - 1];
    try bench.say(w, x0 + 3, y, name, lead, bg, false);
    var buf: [96]u8 = undefined;
    const rest = std.fmt.bufPrint(&buf, " · {d}{s}{s}", .{ row.count, if (row.text.len > 0) " · " else "", row.text }) catch "";
    try draw.sayCut(w, x0 + 3 + cellCount(name), y, rest, ww -| 4 -| cellCount(name), r.dim, bg, false);
}

pub fn paint(app: *App, w: *Writer, r: theme.Roles, sheet: *const sheets.Sheet, at: usize, y: u16, x0_cell: usize, ww_cell: usize, lit: bool) !void {
    const row = sheet.rows[at];
    const picked = lit and app.planRowLit(row);
    const mark = if (app.columnFocused()) r.dim else r.accent;
    const bg = if (picked) r.raised else if (lit and hoverLit(app, sheet, row)) r.panel.mix(r.raised, 0.6) else r.panel;
    try bench.fill(w, x0_cell, y, ww_cell, bg);
    if (picked) try bench.say(w, x0_cell, y, "▌", mark, bg, true);
    if (row.kind == .stack) return paintStack(app, w, r, row, y, x0_cell, ww_cell, bg);
    if (row.kind == .group) return paintGroup(app, w, r, row, y, x0_cell, ww_cell, bg);
    const under: usize = @as(usize, if (row.under != null) step_indent else 0) + @as(usize, if (row.grp > 0) group_indent else 0) + 2 * @as(usize, row.nest);
    const x0 = x0_cell + under;
    const ww = ww_cell - under;
    if (row.nest > 0) try bench.say(w, x0 - 2, y, "↳", r.dim, bg, false);
    if (row.kind == .now_line) {
        try draw.repeat(w, x0 + 1, y, "─", ww -| 2, r.dim, bg);
        if (picked) try bench.say(w, x0, y, "▌", mark, bg, true);
        const label = if (picked) " now · ⏎ today's commits " else " now ";
        try bench.say(w, x0 + ww / 2 -| (cellCount(label) / 2), y, label, r.dim, bg, false);
        return;
    }
    var scratch: Scratch = .{};
    const f = facts(app, r, row, &scratch) orelse return;
    try bench.say(w, x0 + state_x, y, f.state, f.lead, bg, false);
    const hue = repoHue(r, f.repo);
    var idb: [16]u8 = undefined;
    const id = std.fmt.bufPrint(&idb, "#{d}", .{f.id}) catch "";
    try bench.say(w, x0 + id_x, y, id, hue.hue, bg, true);
    const room = nameRoom(ww);
    var cut_buf: [256]u8 = undefined;
    const fix = if (app.cardById(f.id)) |card| tickets.isFixStep(card) else false;
    try bench.say(w, x0 + name_x, y, cutWord(&cut_buf, f.name, if (fix) room - fix_chip.len - 1 else room), if (row.dim) r.dim else r.text, bg, false);
    if (fix) try bench.say(w, x0 + name_x + room - fix_chip.len, y, fix_chip, r.queued, bg, false);
    const end = x0 + ww -| 1;
    const repo_x = x0 + name_x + room + 1;
    var rb: [32]u8 = undefined;
    if (repo_x + repo_w <= end) {
        try bench.say(w, repo_x, y, text_mod.cut(&rb, f.repo orelse "", repo_w - 1), hue.hue, bg, false);
        if (inDrivenGoal(app.board.?.plan().?, f.id)) try bench.say(w, repo_x + repo_w, y, "◆", r.accent, bg, false);
    }
    const age_x = end -| (cellCount(f.age) + 1);
    if (f.age.len > 0 and age_x > repo_x + repo_w) try bench.say(w, age_x, y, f.age, r.dim, bg, false);
    const wait_x = repo_x + repo_w + 3;
    if (f.wait.len > 0 and wait_x + cellCount(f.wait) < (if (f.age.len > 0) age_x else end)) try bench.say(w, wait_x, y, f.wait, f.wait_lead, bg, false);
}

const Tally = struct { text: []const u8, count_x: usize, count_w: usize };

/// The window's title bar's tally, as `58 today · 2 new · 5 moving · 3 next`, and where its
/// first part, the count a click opens the git view on, is: null where it does not fit.
fn tallyOf(app: *const App, sheet: *const sheets.Sheet, buf: []u8, x: u16, ww: usize) ?Tally {
    const mine = sheet.span(.board);
    var landed: usize = 0;
    var fresh: usize = 0;
    var moving: usize = 0;
    var next: usize = 0;
    for (sheet.rows[mine.start..][0..mine.len]) |row| switch (row.kind) {
        .landed => {
            landed += 1;
            fresh += @intFromBool(!app.isSeen(row.ticket orelse 0));
        },
        .now => moving += 1,
        .next => next += 1,
        .stack => if (row.part == 1) {
            const count = tickets.stackCount(app.board.?.plan().?, app.board.?.plan().?.goals[row.item]);
            moving += count.building + count.submitted;
            next += count.open - count.building - count.submitted;
            if (count.open == 0) landed += count.landed;
        },
        else => {},
    };
    const whole = plan_ctl.planScope(app).len == 0 and app.findText().len == 0;
    if (whole) landed = app.board.?.plan().?.landed_today.count;
    const text = std.fmt.bufPrint(buf, " │ {d} today · {d} new · {d} moving · {d} next ", .{ landed, fresh, moving, next }) catch return null;
    const from = x + 3 + 2 + cellCount("board");
    if (from + cellCount(text) + 1 > x + ww) return null;
    var head_buf: [32]u8 = undefined;
    const head = std.fmt.bufPrint(&head_buf, "{d} today · {d} new", .{ landed, fresh }) catch return null;
    return .{ .text = text, .count_x = from + 3, .count_w = cellCount(head) };
}

pub fn tally(app: *const App, w: *Writer, r: theme.Roles, sheet: *const sheets.Sheet, x: u16, y: u16, ww: usize) !void {
    var buf: [96]u8 = undefined;
    const t = tallyOf(app, sheet, &buf, x, ww) orelse return;
    try bench.say(w, t.count_x - 3, y, t.text, r.dim, r.panel, false);
}

/// Whether a click at (`mx`, `my`) is on the board's count of today's landings.
pub fn countHit(app: *const App, mx: u16, my: u16) bool {
    var sheet: sheets.Sheet = undefined;
    if (!plan_ctl.planSheet(app, &sheet)) return false;
    const rect = plan_ctl.planRect(app, .board);
    if (rect.h == 0 or my != rect.y or rect.w < 16) return false;
    var buf: [96]u8 = undefined;
    const t = tallyOf(app, &sheet, &buf, rect.x, rect.w - 1) orelse return false;
    return mx >= t.count_x and mx < t.count_x + t.count_w;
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

/// The block under an opened board row, in a window `ww` cells wide: the title whole, its goal,
/// why, what it waits on, its stage and Claude, and its checks.
pub fn detail(app: *const App, row: sheets.Row, ww: usize, lines: *sheets.Lines) void {
    const given = app.board.?.plan().?;
    const indent: u8 = id_x;
    switch (row.kind) {
        .now => {
            const item = given.now[row.item];
            var age: [16]u8 = undefined;
            const since = sheets.ago(&age, item.since, app.epoch);
            const stage = if (item.paused) "paused" else if (sentBack(app, item)) |b| blk: {
                var back_age: [16]u8 = undefined;
                const when = sheets.ago(&back_age, b.at, app.epoch);
                const ago_word = if (when.len == 0 or std.mem.eql(u8, when, "now")) "" else " ago";
                break :blk lines.print("sent back{s}{s}{s}{s}{s}", .{ if (when.len > 0) " " else "", when, ago_word, if (b.cause.len > 0) " · " else "", b.cause });
            } else lines.print("{s}{s}{s}", .{ item.stage orelse item.state, if (since.len > 0) " · " else "", since });
            var said: [64]u8 = undefined;
            const wait = if (item.stalled) |why| lines.print("stalled · {s}", .{why}) else if (item.waiting_on) |on| lines.print("{s}", .{on.say(&said)}) else "";
            win_detail.fill(app, lines, .{ .ticket = item.ticket, .title = item.name(), .wait = wait, .stage = stage, .claude = claudeLine(app, lines, item) }, ww, indent);
        },
        .next => win_next.detail(app, row, ww, lines),
        .landed => {
            const id = row.ticket orelse return;
            const card = app.cardById(id);
            var age: [16]u8 = undefined;
            const closed = sheets.ago(&age, if (card) |c| c.closed_at else null, app.epoch);
            const failed = if (card) |c| installFailed(c) else false;
            const stage = lines.print("landed{s}{s}{s}", .{ if (failed) " · ✗ install" else "", if (closed.len > 0) " · " else "", closed });
            win_detail.fill(app, lines, .{ .ticket = id, .title = if (card) |c| c.name() else "", .stage = stage }, ww, indent);
        },
        else => {},
    }
}

/// Enter on a landed or pipeline row: its card. On a building or stuck row it goes to the Claude
/// on it; a stuck one with no Claude starts one. An up next row is started by next's own `act`.
pub fn act(app: *App, row: *const sheets.Row) !void {
    const id = row.ticket orelse return;
    if (row.kind == .landed) {
        _ = try app.openDetail(id);
        return;
    }
    const given = app.board.?.plan().?;
    const item = for (given.now) |item| {
        if (item.ticket == id) break item;
    } else return;
    const pane = if (item.holder()) |held| (if (app.paneWindow(held) != null) held else null) else null;
    const building = std.mem.eql(u8, item.state, "building");
    if (pane) |held| if (building or item.stalled != null) return app.openClaude(held);
    if (item.stalled != null) return app.send(.ignore, app_mod.captured("babylon start {d}"), .{id});
    if (!building) _ = try app.openDetail(id);
}

test "the board's rows say their state, a ◆ for the driven goal's step, and one wait word each" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"repo":"arena","title":"one","status":"done"},{"id":2,"repo":"arena","title":"two","status":"done"}],
        \\"plan":{"driving":10,
        \\"now":[
        \\{"ticket":3,"repo":"arena","title":"r","state":"landing","stage":"reviewing"},
        \\{"ticket":4,"repo":"arena","title":"d","state":"building"}],
        \\"next":[{"ticket":5,"repo":"arena","title":"e","held":{"why":"repo cap","by":3}},{"ticket":6,"repo":"menard","title":"f"}],
        \\"goals":[{"epic":10,"title":"g","total":1,"landed":0,"steps":[{"ticket":4,"state":"building"}]}],
        \\"landed_today":{"count":2,"newest":[1,2]}}}
    );
    defer board.deinit();
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.board = board;
    const r = bench.roles();
    const given = app.board.?.plan().?;
    var s: Scratch = .{};
    const eq = std.testing.expectEqualStrings;
    try eq("◒ reviewing", facts(&app, r, .{ .kind = .now, .item = 0, .ticket = 3 }, &s).?.state);
    try eq("◐ building", facts(&app, r, .{ .kind = .now, .item = 1, .ticket = 4 }, &s).?.state);
    try eq("· up next", facts(&app, r, .{ .kind = .next, .item = 0, .ticket = 5 }, &s).?.state);
    try eq("after #3", facts(&app, r, .{ .kind = .next, .item = 0, .ticket = 5 }, &s).?.wait);
    try eq("ready", facts(&app, r, .{ .kind = .next, .item = 1, .ticket = 6 }, &s).?.wait);
    try std.testing.expect(inDrivenGoal(given, 4));
    try std.testing.expect(!inDrivenGoal(given, 3));
}

test "a sent-back ticket reads ↺ fixing while its Claude works, and ↺ sent back with its cause when none does" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"a","status":"doing","stage":"failed","stage_note":"the review asked for changes.\nfix it","stage_at":"2026-11-27T10:00:00Z"},
        \\{"id":2,"repo":"arena","title":"b","status":"doing","stage":"failed","stage_note":"the gate is red (exit 1); its whole output is in /x","stage_at":"2026-11-27T10:00:00Z"},
        \\{"id":3,"repo":"arena","title":"c","status":"todo","stage":"failed","stage_note":"it does not rebase onto main cleanly; conflicts in: a","stage_at":"2026-11-27T10:00:00Z"},
        \\{"id":4,"repo":"arena","title":"d","status":"doing","stage":"failed","stage_note":"the gate is red (exit 1)","blocked_by":[1370]},
        \\{"id":5,"repo":"arena","title":"e","status":"doing","stage":"failed","stage_note":"the gate is red (exit 1)"}],
        \\"plan":{"now":[
        \\{"ticket":1,"repo":"arena","title":"a","state":"building","stage":"failed","pane":"%11","since":"2026-11-27T09:00:00Z"},
        \\{"ticket":2,"repo":"arena","title":"b","state":"building","stage":"failed","pane":"%12","since":"2026-11-27T09:00:00Z"},
        \\{"ticket":3,"repo":"arena","title":"c","state":"building","stage":"failed","since":"2026-11-27T09:00:00Z"},
        \\{"ticket":4,"repo":"arena","title":"d","state":"building","stage":"failed"},
        \\{"ticket":5,"repo":"arena","title":"e","state":"building","stage":"failed","waiting_on":{"for":"the flaky test's fix"}}],
        \\"next":[],"goals":[],"landed_today":{"count":0,"newest":[]}}}
    );
    defer board.deinit();
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.board = board;
    const busy = try model.Pane.create(app.gpa, app.io, 11, 80, 24);
    defer busy.destroy(std.testing.allocator);
    const quiet = try model.Pane.create(app.gpa, app.io, 12, 80, 24);
    defer quiet.destroy(std.testing.allocator);
    var working: model.Window = .{ .id = 1, .name = @constCast("w"), .claude = .working };
    defer working.panes.deinit(std.testing.allocator);
    try working.panes.append(std.testing.allocator, busy);
    var idle: model.Window = .{ .id = 2, .name = @constCast("i"), .claude = .none };
    defer idle.panes.deinit(std.testing.allocator);
    try idle.panes.append(std.testing.allocator, quiet);
    var s: model.Session = .{ .id = 1, .name = @constCast("s") };
    var wins = [_]*model.Window{ &working, &idle };
    s.wins = .fromOwnedSlice(&wins);
    var sessions = [_]*model.Session{&s};
    app.sessions = .fromOwnedSlice(&sessions);
    const r = bench.roles();
    var sc: Scratch = .{};
    const eq = std.testing.expectEqualStrings;
    const fixing = facts(&app, r, .{ .kind = .now, .item = 0, .ticket = 1 }, &sc).?;
    try eq("↺ fixing", fixing.state);
    try eq("review asked", fixing.wait);
    try std.testing.expectEqual(r.building, fixing.lead);
    const waiting = facts(&app, r, .{ .kind = .now, .item = 1, .ticket = 2 }, &sc).?;
    try eq("↺ sent back", waiting.state);
    try eq("gate red", waiting.wait);
    try std.testing.expectEqual(r.failed, waiting.lead);
    const nobody = facts(&app, r, .{ .kind = .now, .item = 2, .ticket = 3 }, &sc).?;
    try eq("↺ sent back", nobody.state);
    try eq("rebase conflict", nobody.wait);
    try eq("◷ waiting on #1370", facts(&app, r, .{ .kind = .now, .item = 3, .ticket = 4 }, &sc).?.wait);
    try eq("◷ waiting for the flaky test's fix", facts(&app, r, .{ .kind = .now, .item = 4, .ticket = 5 }, &sc).?.wait);
    const given = app.board.?.plan().?;
    try std.testing.expect(!sentBack(&app, given.now[0]).?.idle);
    try std.testing.expect(sentBack(&app, given.now[1]).?.idle);
    try std.testing.expect(!sentBack(&app, given.now[2]).?.idle);
}

test "a row waiting on a ticket reads ◷ waits #N, and one babylon's pause holds reads ⏸ paused, sent back or not" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1200,"repo":"arena","title":"a","status":"doing","waiting_on":{"ticket":1336}},
        \\{"id":1352,"repo":"arena","title":"b","status":"doing","stage":"failed","stage_note":"the gate is red (exit 1)"}],
        \\"plan":{"now":[
        \\{"ticket":1200,"repo":"arena","title":"a","state":"building","since":"2026-11-27T09:00:00Z"},
        \\{"ticket":1352,"repo":"arena","title":"b","state":"building","stage":"failed"},
        \\{"ticket":1336,"repo":"arena","title":"c","state":"building","stalled":"idle 13m"},
        \\{"ticket":9,"repo":"arena","title":"d","state":"building","waiting_on":{"for":"the reboot"}}],
        \\"next":[],"goals":[],"landed_today":{"count":0,"newest":[]}},
        \\"pause":{"on":true,"tickets":[1336,1352]}}
    );
    defer board.deinit();
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.board = board;
    const r = bench.roles();
    var sc: Scratch = .{};
    const eq = std.testing.expectEqualStrings;
    const waits = facts(&app, r, .{ .kind = .now, .item = 0, .ticket = 1200 }, &sc).?;
    try eq("◷ waits #1336", waits.state);
    try eq("", waits.wait);
    try eq("⏸ paused", facts(&app, r, .{ .kind = .now, .item = 1, .ticket = 1352 }, &sc).?.state);
    try eq("⏸ paused", facts(&app, r, .{ .kind = .now, .item = 2, .ticket = 1336 }, &sc).?.state);
    const words = facts(&app, r, .{ .kind = .now, .item = 3, .ticket = 9 }, &sc).?;
    try eq("◷ waits", words.state);
    try eq("◷ waiting for the reboot", words.wait);
}

test "hovering a band line lights its goal's board rows, and hovering a board step lights its band line" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":11,"title":"a","status":"doing","epic_id":10},
        \\{"id":20,"title":"lone","status":"doing"}],
        \\"plan":{"driving":10,"driven":[10],"now":[
        \\{"ticket":11,"title":"a","state":"building"},{"ticket":20,"title":"lone","state":"building"}],
        \\"next":[],
        \\"goals":[{"epic":10,"title":"g","total":1,"landed":0,"steps":[{"ticket":11,"state":"building"}]}],
        \\"landed_today":{"count":0,"newest":[]}}}
    );
    defer board.deinit();
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.board = board;
    var sheet: sheets.Sheet = undefined;
    sheet.build(board.plan().?, &board, 100, 0, 0, false, true, .{ .screen = .doing });
    const band = sheet.rows[sheet.span(.driving).start];
    try std.testing.expectEqual(sheets.Kind.focal, band.kind);
    const mine = sheet.span(.board);
    const rows = sheet.rows[mine.start..][0..mine.len];
    var step: ?sheets.Row = null;
    var lone: ?sheets.Row = null;
    for (rows) |row| {
        if (row.ticket == 11) step = row;
        if (row.ticket == 20) lone = row;
    }
    app.plan_hover = band.pick;
    try std.testing.expect(hoverLit(&app, &sheet, step.?));
    try std.testing.expect(!hoverLit(&app, &sheet, lone.?));
    app.plan_hover = step.?.pick;
    try std.testing.expect(hoverLit(&app, &sheet, band));
    app.plan_hover = lone.?.pick;
    try std.testing.expect(!hoverLit(&app, &sheet, band));
}

test "a +N more line opens up next whole and again shuts it, a +N waiting line opens the chain under its ticket and shuts it" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    openMore(&app, null);
    try std.testing.expect(app.next_all);
    openMore(&app, null);
    try std.testing.expect(!app.next_all);
    openMore(&app, 5);
    try std.testing.expectEqualSlices(u32, &.{5}, app.chains_open[0..app.chains_open_n]);
    openMore(&app, 5);
    try std.testing.expectEqual(@as(usize, 0), app.chains_open_n);
}

test "hovering a ticket in a chain of waiting tickets lights the whole chain and nothing else" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"now":[{"ticket":1,"repo":"arena","title":"a","state":"building"}],
        \\"next":[{"ticket":2,"repo":"arena","title":"b","waits_on":[{"ticket":1}]},
        \\{"ticket":3,"repo":"arena","title":"c","waits_on":[{"ticket":2}]},
        \\{"ticket":4,"repo":"arena","title":"d"}],
        \\"goals":[],"landed_today":{"count":0,"newest":[]}}}
    );
    defer board.deinit();
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.board = board;
    var sheet: sheets.Sheet = undefined;
    sheet.build(board.plan().?, &board, 100, 0, 0, false, true, .{ .screen = .doing });
    var one: ?sheets.Row = null;
    var two: ?sheets.Row = null;
    var three: ?sheets.Row = null;
    var four: ?sheets.Row = null;
    for (sheet.rows[0..sheet.n]) |row| switch (row.ticket orelse continue) {
        1 => one = row,
        2 => two = row,
        3 => three = row,
        4 => four = row,
        else => {},
    };
    try std.testing.expect(one.?.chain != 0);
    app.plan_hover = three.?.pick;
    try std.testing.expect(hoverLit(&app, &sheet, one.?));
    try std.testing.expect(hoverLit(&app, &sheet, two.?));
    try std.testing.expect(!hoverLit(&app, &sheet, four.?));
    app.plan_hover = four.?.pick;
    try std.testing.expect(!hoverLit(&app, &sheet, two.?));
}

test "hovering a stack's row lights its steps, and hovering a step lights its stack's row" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":11,"title":"a","status":"doing","epic_id":10},
        \\{"id":13,"title":"fix","status":"todo","epic_id":10,"labels":["stack-fix"]},
        \\{"id":20,"title":"lone","status":"doing"}],
        \\"plan":{"now":[
        \\{"ticket":11,"title":"a","state":"building"},{"ticket":20,"title":"lone","state":"building"}],
        \\"next":[{"ticket":13,"title":"fix"}],
        \\"goals":[{"epic":10,"title":"s","total":2,"landed":0,"stack":"per_step","steps":[{"ticket":11,"state":"building"},{"ticket":13,"state":"waiting"}]}],
        \\"landed_today":{"count":0,"newest":[]}}}
    );
    defer board.deinit();
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.board = board;
    var sheet: sheets.Sheet = undefined;
    sheet.build(board.plan().?, &board, 100, 0, 0, false, true, .{ .screen = .doing });
    const mine = sheet.span(.board);
    const rows = sheet.rows[mine.start..][0..mine.len];
    // now_line, building, stack, #11, #13, #20
    app.plan_hover = rows[2].pick;
    try std.testing.expect(hoverLit(&app, &sheet, rows[2]));
    try std.testing.expect(hoverLit(&app, &sheet, rows[3]));
    try std.testing.expect(hoverLit(&app, &sheet, rows[4]));
    try std.testing.expect(!hoverLit(&app, &sheet, rows[5]));
    app.plan_hover = rows[4].pick;
    try std.testing.expect(hoverLit(&app, &sheet, rows[2]));
    try std.testing.expect(hoverLit(&app, &sheet, rows[4]));
    try std.testing.expect(!hoverLit(&app, &sheet, rows[3]));
    app.plan_hover = rows[5].pick;
    try std.testing.expect(!hoverLit(&app, &sheet, rows[2]));
    fold(&app, 10);
    try std.testing.expectEqual(@as(usize, 1), app.stacks_shut_n);
    fold(&app, 10);
    try std.testing.expectEqual(@as(usize, 0), app.stacks_shut_n);
}
