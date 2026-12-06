//! A ticket in flight, drawn as the rollup of Making's card pane: one row per worker in time order
//! (the runs sent back, the builder, rebase, readers, review, gate, land, install), the running
//! one bright with the spinner and the rest dim, with what it waits on and the keys at the foot.
//! `rows` reads the card's `runs`; `paint` draws them. Rows are plain data so a stack's rollup can
//! take the same ones.
const std = @import("std");
const theme = @import("theme.zig");
const color = @import("color.zig");
const bench = @import("parts.zig");
const draw = @import("draw.zig");
const tickets = @import("board.zig");
const sheets = @import("plan.zig");
const tabs = @import("tabs.zig");
const making = @import("making.zig");
const draw_tabs = @import("draw_tabs.zig");
const app_mod = @import("app.zig");
const Writer = std.Io.Writer;
const App = app_mod.App;

/// Whether Making's card pane draws the rollup for a ticket in flight. Off until the stack's last
/// step turns it on: until then the pane is what it was.
pub const on = false;

/// Where a worker stands: working now, done well, done badly, or not reached.
pub const Mark = enum { running, ok, bad, ahead };

/// One row of the rollup. `past` is a run sent back, folded to one line.
pub const Row = struct {
    mark: Mark,
    name: []const u8,
    said: []const u8 = "",
    time: []const u8 = "",
    /// A second line under the row, dim: what the worker last said, or the gate's train.
    under: []const u8 = "",
    past: bool = false,
    /// The pane of the Claude that works it, on the builder's row while it builds.
    claude: ?u32 = null,
    /// A stack's step row: the ticket it stands for, and where it stands, said at the right.
    ticket: ?u32 = null,
    stage: []const u8 = "",
};

/// The rows of one ticket, the text they point into, and its foot.
pub const Rows = struct {
    items: [16]Row = undefined,
    n: usize = 0,
    buf: [3072]u8 = undefined,
    used: usize = 0,
    waits: []const u8 = "",
    /// ⏎ goes to this pane's Claude; none when it does what it does today.
    go: ?u32 = null,
    /// A stack's card: its head `#epic name`, its pips, its tally and `landed/steps`; the first
    /// `steps` rows are its steps, the rest the ride's workers.
    head: []const u8 = "",
    pips: []const u8 = "",
    tally: []const u8 = "",
    count: []const u8 = "",
    steps: usize = 0,

    fn add(rs: *Rows, row: Row) void {
        if (rs.n == rs.items.len) return;
        rs.items[rs.n] = row;
        rs.n += 1;
    }

    fn print(rs: *Rows, comptime fmt: []const u8, args: anytype) []const u8 {
        const out = std.fmt.bufPrint(rs.buf[rs.used..], fmt, args) catch return "";
        const start = rs.used;
        rs.used += out.len;
        return rs.buf[start..rs.used];
    }

    fn keep(rs: *Rows, text: []const u8) []const u8 {
        return rs.print("{s}", .{text});
    }
};

/// Whether the builder has handed `card` on, so its last run is the one under way: it is in review,
/// tried or done, and not sent back to fix. A held ticket goes by its status too (babylon's
/// `held_human` is a queued ticket as well as one being built).
fn handedOn(card: *const tickets.Card) bool {
    if (std.mem.eql(u8, card.phase orelse "", "fixing")) return false;
    return card.status == .review or card.status == .@"try" or card.status == .done;
}

/// Whether a stage's `result` is a bad end: a send-back, a failure or an interruption. A review's
/// `fix` is not one: babylon says it "approved it after small fixes".
fn badResult(result: []const u8) bool {
    const eql = std.mem.eql;
    inline for (.{ "no", "request_changes", "interrupted", "failed", "red" }) |name| {
        if (eql(u8, result, name)) return true;
    }
    return false;
}

fn running(stage: tickets.RunStage) bool {
    return std.mem.eql(u8, stage.result orelse "", "running") or (stage.result == null and stage.ended_at == null);
}

/// `48s`, `3m` or `1h12` for `secs`.
fn span(buf: []u8, secs: i64) []const u8 {
    const s = @max(secs, 0);
    if (s < 60) return std.fmt.bufPrint(buf, "{d}s", .{s}) catch "";
    const mins = @divFloor(s, 60);
    if (mins < 60) return std.fmt.bufPrint(buf, "{d}m", .{mins}) catch "";
    return std.fmt.bufPrint(buf, "{d}h{d:0>2}", .{ @divFloor(mins, 60), @mod(mins, 60) }) catch "";
}

fn between(rs: *Rows, from: ?[]const u8, to: ?[]const u8) []const u8 {
    const a = tickets.epochOf(from) orelse return "";
    const z = tickets.epochOf(to) orelse return "";
    var buf: [16]u8 = undefined;
    return rs.keep(span(&buf, z - a));
}

fn since(rs: *Rows, from: ?[]const u8, epoch: i64) []const u8 {
    const a = tickets.epochOf(from) orelse return "";
    var buf: [16]u8 = undefined;
    return rs.keep(span(&buf, epoch - a));
}

fn firstLine(text: []const u8) []const u8 {
    return std.mem.trim(u8, text[0 .. std.mem.indexOfScalar(u8, text, '\n') orelse text.len], " \r");
}

/// What a stage says of itself: its result once it has ended, nothing while it runs.
fn stageSaid(stage: tickets.RunStage) []const u8 {
    if (stage.result) |result| if (!running(stage)) return result;
    return "";
}

fn findStage(ride: tickets.Ride, name: []const u8) ?tickets.RunStage {
    var at = ride.stages.len;
    while (at > 0) : (at -= 1) if (std.mem.eql(u8, ride.stages[at - 1].name, name)) return ride.stages[at - 1];
    return null;
}

fn nowItem(b: *const tickets.Board, id: u32) ?tickets.NowItem {
    const given = b.plan() orelse return null;
    for (given.now) |item| if (item.ticket == id) return item;
    return null;
}

/// The pane of the Claude working `card`, when the board names one that is up.
pub fn claudeOf(app: *const App, card: *const tickets.Card) ?u32 {
    const held = (nowItem(&app.board.?, card.id) orelse return null).holder() orelse return null;
    return if (app.paneWindow(held) != null) held else null;
}

/// The rollup rows of `card` at second `epoch`: the runs sent back each as one line, the builder,
/// then the pipeline's workers, a stage not reached as `ahead`. `up` is the pane of the Claude
/// working it, when it has one.
pub fn rows(b: *const tickets.Board, card: *const tickets.Card, epoch: i64, up: ?u32, rs: *Rows) void {
    const phase = card.phase orelse "";
    const eql = std.mem.eql;
    const item = nowItem(b, card.id);

    const handed = handedOn(card);
    const under_way = handed and card.runs.len > 0;
    const past = if (under_way) card.runs[0 .. card.runs.len - 1] else card.runs;
    for (past, 0..) |ride, i| {
        if (ride.stages.len == 0) continue;
        const last = ride.stages[ride.stages.len - 1];
        const first = ride.stages[0];
        rs.add(.{
            .mark = .bad,
            .name = rs.print("run {d}", .{i + 1}),
            .said = rs.print("{s} {s}", .{ last.name, stageSaid(last) }),
            .time = between(rs, first.started_at, last.ended_at),
            .past = true,
        });
    }

    const building = eql(u8, phase, "fixing") or card.status == .doing;
    if (handed) {
        rs.add(.{ .mark = .ok, .name = "builder", .said = "submitted", .time = between(rs, card.claimed_at, card.submitted_at) });
    } else if (building) {
        var said: []const u8 = if (eql(u8, phase, "fixing")) "fixing" else if (std.mem.startsWith(u8, phase, "held_")) "held" else "building";
        var under: []const u8 = "";
        var claude: ?u32 = null;
        if (item) |now_item| {
            if (now_item.session) |at| {
                const tool = at.doing orelse "";
                if (tool.len > 0) said = rs.print("{s} · {s}", .{ said, tool });
                if (at.said) |words| if (words.len > 0) {
                    under = rs.print("\"{s}\"", .{firstLine(words)});
                };
            }
        }
        claude = up;
        const from = if (past.len > 0 and eql(u8, phase, "fixing")) card.stage_at orelse card.claimed_at else card.claimed_at;
        rs.add(.{ .mark = .running, .name = "builder", .said = said, .time = since(rs, from, epoch), .under = under, .claude = claude });
        rs.go = claude;
    } else {
        rs.add(.{ .mark = .ahead, .name = "builder" });
    }

    const names = [_][]const u8{ "rebase", "readers", "review", "gate", "land", "install" };
    const ride: ?tickets.Ride = if (under_way) card.runs[card.runs.len - 1] else null;
    for (names) |name| {
        const found = if (ride) |r| findStage(r, name) else null;
        const stage = found orelse {
            // readers are drawn only where the run has them
            if (!eql(u8, name, "readers")) rs.add(.{ .mark = .ahead, .name = name });
            continue;
        };
        if (running(stage)) {
            var row: Row = .{ .mark = .running, .name = name, .said = stageSaid(stage), .time = since(rs, stage.started_at, epoch) };
            if (eql(u8, name, "gate")) gateRow(rs, card, &row);
            rs.add(row);
        } else {
            const bad = badResult(stage.result orelse "");
            var row: Row = .{ .mark = if (bad) .bad else .ok, .name = name, .said = stageSaid(stage), .time = between(rs, stage.started_at, stage.ended_at) };
            if (eql(u8, name, "gate")) gateRow(rs, card, &row);
            rs.add(row);
        }
    }

    if (b.plan()) |given| for (given.now, 0..) |now_item, at| {
        if (now_item.ticket != card.id) continue;
        var words: tabs.Words = .{};
        const line = tabs.describe(b, .{ .kind = .now, .item = at, .ticket = card.id }, epoch, &words);
        rs.waits = rs.keep(line.state);
        break;
    };
}

/// The gate's own words: how far it has got, its usual time, and the tickets that ride with it.
fn gateRow(rs: *Rows, card: *const tickets.Card, row: *Row) void {
    const run = card.gate_run orelse return;
    if (row.mark == .running) {
        if (run.progress) |progress| if (progress.done != null and progress.total != null) {
            const unit = if (progress.unit.len > 0) progress.unit else "";
            row.said = rs.print("{s} {d}/{d} {s}", .{ run.stage, progress.done.?, progress.total.?, unit });
        };
        if (run.usual_s) |usual| {
            var buf: [16]u8 = undefined;
            row.time = rs.print("{s}/~{s}", .{ row.time, span(&buf, usual) });
        }
    }
    var others: [3]u32 = undefined;
    var n: usize = 0;
    for (run.train) |id| {
        if (id == card.id or n == others.len) continue;
        others[n] = id;
        n += 1;
    }
    if (n == 0) return;
    var w: Writer = .fixed(rs.buf[rs.used..]);
    w.writeAll("one run with") catch return;
    for (others[0..n]) |id| w.print(" #{d}", .{id}) catch return;
    const text = w.buffered();
    rs.used += text.len;
    row.under = text;
}

/// Where the builder's row is drawn, and the pane of its Claude: a click there goes to it. Set by
/// `paint`, which clears it each frame.
pub var builder_at: ?struct { x: u16, y: u16, w: u16, pane: u32 } = null;

const time_w = 9;
const name_w = 9;
const stage_w = 12;

/// One row at (`x`, `ly`) across `width` cells, and the second line under it when it has room for
/// it (`left` rows are left from this one on, the last kept clear): how many rows it took.
fn paintRow(app: *App, w: *Writer, r: theme.Roles, row: Row, x: u16, ly: u16, width: usize, left: usize) !usize {
    try bench.fill(w, x, ly, width, r.panel);
    const live = row.mark == .running;
    const ink = if (live) r.text else r.dim;
    const glyph_ink = switch (row.mark) {
        .running => r.building,
        .bad => r.failed,
        .ok => r.landed,
        .ahead => r.dim,
    };
    if (live) {
        try bench.spin(w, x + 1, ly, app.now, app.motion, glyph_ink, r.panel);
    } else {
        try bench.say(w, x + 1, ly, switch (row.mark) {
            .ok => "✓",
            .bad => "✗",
            else => "○",
        }, glyph_ink, r.panel, false);
    }
    const right = x + width -| (draw.cellCount(row.time) + 1);
    if (row.time.len > 0) try draw.sayCut(w, right, ly, row.time, time_w, r.dim, r.panel, false);
    var said_x = x + 3 + name_w + 1;
    if (row.ticket != null) {
        // a stack's step: its name takes the room, where it stands is said at the right
        const stage_x = x + width -| (stage_w + time_w);
        try draw.sayCut(w, x + 3, ly, row.name, stage_x -| (x + 4), ink, r.panel, live);
        try draw.sayCut(w, stage_x, ly, row.stage, stage_w, ink, r.panel, false);
        said_x = x + 5;
    } else {
        try draw.sayCut(w, x + 3, ly, row.name, name_w, ink, r.panel, live);
        const room = width -| (said_x - x) -| time_w;
        try draw.sayCut(w, said_x, ly, row.said, room, ink, r.panel, live);
    }
    if (row.claude) |pane| builder_at = .{ .x = x, .y = ly, .w = @intCast(width), .pane = pane };
    if (row.under.len == 0 or left <= 2) return 1;
    try draw.sayCut(w, said_x, ly + 1, row.under, width -| (said_x - x), r.dim, r.panel, false);
    return 2;
}

/// The cells a row keeps at its right for a session's tag: a gap, `C` and up to four digits.
pub const chip_w = 6;

/// A session's tag: `C` and the last four digits of its pane's number, so it fits its slot.
fn tagOf(buf: []u8, number: u32) []const u8 {
    return std.fmt.bufPrint(buf, "C{d}", .{number % 10000}) catch "C";
}

fn hueOf(r: theme.Roles, number: u32) color.RGB {
    return r.repo[number % r.repo.len];
}

fn lastWorker(card: *const tickets.Card) ?tickets.Worker {
    return if (card.workers.len > 0) card.workers[card.workers.len - 1] else null;
}

/// The tag of the last session that held ticket `id`, in its slot of `chip_w` cells at (`x`, `y`):
/// bright while that session holds it, dim once it let go; the slot is cleared when there is none.
pub fn chip(app: *const App, w: *Writer, r: theme.Roles, id: ?u32, x: usize, y: u16, lit: bool) !void {
    const bg = try bench.pickRow(w, r, x, y, chip_w, if (!lit) .none else if (app.columnFocused()) .resting else .focused);
    const worker = lastWorker(app.cardById(id orelse return) orelse return) orelse return;
    const number = worker.number() orelse return;
    var buf: [8]u8 = undefined;
    const hue = hueOf(r, number);
    const holds = worker.to == null;
    try bench.say(w, x + 1, y, tagOf(&buf, number), if (holds) hue else color.dimFg(hue, bg), bg, holds);
}

/// The Claude line of `card`: its last session's tag and the path it took, `C4 · built #3043 → now
/// #3044 · next #3046`; after a handoff `C2 → C4, handoff` leads. Null when no session held it.
pub fn claudeLine(b: *const tickets.Board, card: *const tickets.Card, buf: []u8) ?[]const u8 {
    const last = lastWorker(card) orelse return null;
    const pane = last.number() orelse return null;
    var w: Writer = .fixed(buf);
    var tag: [8]u8 = undefined;
    var before: ?tickets.Worker = null;
    var at = card.workers.len - 1;
    while (at > 0) : (at -= 1) {
        const earlier = card.workers[at - 1];
        if (earlier.number() != null and earlier.number().? != pane) {
            before = earlier;
            break;
        }
    }
    if (before) |earlier| {
        w.print("{s} \u{2192} ", .{tagOf(&tag, earlier.number().?)}) catch {};
    }
    w.writeAll(tagOf(&tag, pane)) catch {};
    if (before) |earlier| if (std.mem.eql(u8, earlier.why_ended orelse "", "handoff")) w.writeAll(", handoff") catch {};

    // every ticket this session held, once each, in the order it took them; a ticket it holds again
    // (after a send-back) is now, not built; past the slots the latest kept, so the one it holds stays
    var held: [16]struct { id: u32, from: []const u8, open: bool } = undefined;
    var n: usize = 0;
    for ([_][]const tickets.Card{ b.cards(), b.backlog() }) |list| for (list) |other| for (other.workers) |worker| {
        if (worker.number() != pane) continue;
        const hold: @TypeOf(held[0]) = .{ .id = other.id, .from = worker.from orelse "", .open = worker.to == null };
        const again = for (held[0..n]) |*h| {
            if (h.id == hold.id) break h;
        } else null;
        if (again) |h| {
            h.open = h.open or hold.open;
        } else if (n < held.len) {
            held[n] = hold;
            n += 1;
        } else {
            var oldest: usize = 0;
            for (held, 0..) |h, i| if (std.mem.order(u8, h.from, held[oldest].from) == .lt) {
                oldest = i;
            };
            if (hold.open or std.mem.order(u8, hold.from, held[oldest].from) == .gt) held[oldest] = hold;
        }
    };
    std.mem.sort(@TypeOf(held[0]), held[0..n], {}, struct {
        fn less(_: void, a: @TypeOf(held[0]), c: @TypeOf(held[0])) bool {
            return std.mem.order(u8, a.from, c.from) == .lt;
        }
    }.less);
    var built: usize = 0;
    for (held[0..n]) |h| if (!h.open) {
        w.print("{s}#{d}", .{ if (built == 0) " \u{b7} built " else ", ", h.id }) catch {};
        built += 1;
    };
    var now: ?u32 = null;
    for (held[0..n]) |h| if (h.open) {
        w.print(" {s} now #{d}", .{ if (built == 0) "\u{b7}" else "\u{2192}", h.id }) catch {};
        now = h.id;
    };
    if (now) |id| if (nextStep(b, id)) |step| w.print(" \u{b7} next #{d}", .{step}) catch {};
    return w.buffered();
}

/// The step after `id` in its goal that has not landed or closed.
fn nextStep(b: *const tickets.Board, id: u32) ?u32 {
    const given = b.plan() orelse return null;
    for (given.goals) |goal| for (goal.steps, 0..) |step, i| if (step.ticket == id) {
        for (goal.steps[i + 1 ..]) |after| {
            if (!std.mem.eql(u8, after.state, "landed") and !std.mem.eql(u8, after.state, "closed")) return after.ticket;
        }
        return null;
    };
    return null;
}

/// The rollup of `card` in the `rw` cells from column `rx` and the `body` rows from `top`.
pub fn paint(app: *App, w: *Writer, r: theme.Roles, card: *const tickets.Card, rx: u16, top: u16, rw: usize, body: usize) !void {
    builder_at = null;
    var rs: Rows = .{};
    rows(&app.board.?, card, app.epoch, claudeOf(app, card), &rs);
    const x = rx + 1;
    const width = rw -| 1;
    var y: usize = 0;

    var said: [96]u8 = undefined;
    const item = nowItem(&app.board.?, card.id);
    try draw.sayCut(w, x, top, std.fmt.bufPrint(&said, "#{d} {s}", .{ card.id, card.name() }) catch "", width, r.text, r.panel, true);
    y += 1;
    if (item) |now_item| {
        var pips: [96]u8 = undefined;
        try draw.sayCut(w, x, top + @as(u16, @intCast(y)), draw_tabs.stagesSaid(now_item, &pips), width, r.dim, r.panel, false);
    }
    var claude: [160]u8 = undefined;
    if (claudeLine(&app.board.?, card, &claude)) |said_line| try draw.sayCut(w, x, top + 2, said_line, width, r.text, r.panel, false);
    y += 2;

    for (rs.items[0..rs.n]) |row| {
        if (y + 1 >= body) break;
        y += try paintRow(app, w, r, row, x, top + @as(u16, @intCast(y)), width, body -| y);
    }

    y += 1;
    if (y + 1 < body and rs.waits.len > 0) {
        const ly = top + @as(u16, @intCast(y));
        try bench.say(w, x + 1, ly, "waits", r.dim, r.panel, false);
        try draw.sayCut(w, x + 10, ly, rs.waits, width -| 10, r.text, r.panel, false);
        y += 1;
    }
    if (y < body) {
        const ly = top + @as(u16, @intCast(y));
        const keys_said: []const u8 = if (rs.go != null) "⏎ go to its Claude   space the ticket" else "space the ticket";
        try draw.sayCut(w, x + 1, ly, keys_said, width -| 1, r.dim, r.panel, false);
    }
}

/// What a step says it waits on: the one ticket, or how many tickets, never the first of several.
fn blockers(rs: *Rows, step: tickets.Step) []const u8 {
    var n: usize = 0;
    var one: u32 = 0;
    for (step.waits_on) |wait| if (wait.ticket orelse wait.until) |id| {
        n += 1;
        one = id;
    };
    if (n == 0) return "waiting";
    return if (n == 1) rs.print("waits #{d}", .{one}) else rs.print("waits on {d}", .{n});
}

const ride_names = [_][]const u8{ "rebase", "review", "gate", "land", "install" };

/// The rollup rows of the stack `goal` at second `epoch`: a row per step in stack order (running
/// bright, landed and reviewed done, the rest not reached) with its stage and time, then the ride's
/// workers read from the top step's last run, then what the stack waits on.
pub fn stackRows(b: *const tickets.Board, goal: tickets.Goal, epoch: i64, rs: *Rows) void {
    const eql = std.mem.eql;
    var pips: [64]u8 = undefined;
    rs.pips = rs.keep(making.stackPips(b, goal, &pips));
    rs.head = rs.print("#{d} {s}", .{ goal.epic, goal.name() });
    var building: usize = 0;
    var review: usize = 0;
    var waiting: usize = 0;
    var ready: usize = 0;
    var waits_at: ?usize = null;
    for (goal.steps, 0..) |step, at| {
        const word = making.stepWord(b, step);
        const card = making.cardOf(b, step.ticket);
        const item = nowItem(b, step.ticket);
        const done = eql(u8, word, "landed") or eql(u8, word, "closed");
        const live = eql(u8, word, "building") or eql(u8, word, "reviewing") or eql(u8, word, "verifying") or eql(u8, word, "installing");
        // a step up next with nothing open before it is up next, as the list files it, not waiting
        if (done) {} else if (eql(u8, word, "building")) building += 1 else if (live or eql(u8, word, "reviewed")) review += 1 else if (eql(u8, word, "waiting")) waiting += 1 else ready += 1;
        if (!done and waits_at == null) waits_at = at;
        const name = if (step.short) |s| s else if (card) |c| c.name() else "";
        var row: Row = .{
            .mark = if (done or eql(u8, word, "reviewed")) .ok else if (live) .running else .ahead,
            .name = rs.print("#{d} {s}", .{ step.ticket, name }),
            .stage = if (eql(u8, word, "waiting")) blockers(rs, step) else word,
            .ticket = step.ticket,
        };
        if (live) if (card) |c| {
            row.time = since(rs, if (eql(u8, word, "building")) c.claimed_at else c.stage_at orelse c.claimed_at, epoch);
        };
        if (eql(u8, word, "building")) if (item) |now_item| if (now_item.session) |session| {
            if (session.doing) |tool| row.under = rs.keep(tool);
        };
        rs.add(row);
    }
    rs.steps = rs.n;
    // the goal row's one count: babylon's landed of its total, closed steps in neither
    rs.count = rs.print("{d}/{d} landed", .{ goal.landed, goal.total });
    var tally: Writer = .fixed(rs.buf[rs.used..]);
    tally.print("{d} landed", .{goal.landed}) catch {};
    if (building > 0) tally.print(" \u{b7} {d} building", .{building}) catch {};
    if (review > 0) tally.print(" \u{b7} {d} in review", .{review}) catch {};
    if (ready > 0) tally.print(" \u{b7} {d} up next", .{ready}) catch {};
    if (waiting > 0) tally.print(" \u{b7} {d} waiting", .{waiting}) catch {};
    rs.tally = tally.buffered();
    rs.used += rs.tally.len;

    if (goal.steps.len == 0) return;
    const top_id = goal.steps[goal.steps.len - 1].ticket;
    if (making.cardOf(b, top_id)) |top| {
        var ride: Rows = .{};
        rows(b, top, epoch, null, &ride);
        for (ride.items[0..ride.n]) |row| {
            const named = row.past or for (ride_names) |name| {
                if (eql(u8, row.name, name)) break true;
            } else false;
            if (!named) continue;
            var copy = row;
            copy.name = if (row.past) rs.print("ride {s}", .{row.name["run ".len..]}) else rs.keep(row.name);
            copy.said = rs.keep(row.said);
            copy.time = rs.keep(row.time);
            copy.under = rs.keep(row.under);
            if (!row.past and eql(u8, row.name, "land") and goal.land != null and eql(u8, goal.land.?, "together")) copy.said = rs.print("together, {d} steps", .{goal.steps.len});
            if (!row.past and eql(u8, row.name, "review") and row.mark == .ahead) copy.said = "the whole stack";
            rs.add(copy);
        }
    }

    // what the stack waits on: its first step not landed, in #2630's words
    const at = waits_at orelse return;
    const step = goal.steps[at];
    if (b.plan()) |given| for (given.now, 0..) |now_item, k| {
        if (now_item.ticket != step.ticket) continue;
        var words: tabs.Words = .{};
        const line = tabs.describe(b, .{ .kind = .now, .item = k, .ticket = step.ticket }, epoch, &words);
        rs.waits = rs.print("#{d}, {s}", .{ step.ticket, line.state });
        return;
    };
    rs.waits = rs.print("#{d}, {s}", .{ step.ticket, blockers(rs, step) });
}

/// Where the step rows of the stack card drawn last are, and the ticket each goes to: a click on
/// one picks that step in the list. Set by `paintStack`, which clears it each frame.
pub var step_at: struct { x: u16 = 0, w: u16 = 0, ys: [24]u16 = undefined, ids: [24]u32 = undefined, n: usize = 0 } = .{};

/// The ticket of the step row of the stack card a press at (`x`, `y`) is on.
pub fn stepUnder(x: u16, y: u16) ?u32 {
    if (x < step_at.x or x >= step_at.x + step_at.w) return null;
    for (step_at.ys[0..step_at.n], step_at.ids[0..step_at.n]) |at, id| if (at == y) return id;
    return null;
}

/// The stack `goal`'s rollup in the `rw` cells from column `rx` and the `body` rows from `top`.
pub fn paintStack(app: *App, w: *Writer, r: theme.Roles, goal: tickets.Goal, rx: u16, top: u16, rw: usize, body: usize) !void {
    builder_at = null;
    step_at.n = 0;
    var rs: Rows = .{};
    stackRows(&app.board.?, goal, app.epoch, &rs);
    const x = rx + 1;
    const width = rw -| 1;
    var y: usize = 0;

    try draw.sayCut(w, x, top, "\u{25a3}", 1, r.text, r.panel, true);
    const count_w = draw.cellCount(rs.count) + 1;
    try draw.sayCut(w, x + 2, top, rs.head, width -| (count_w + 3), r.text, r.panel, true);
    try draw.sayCut(w, x + width -| count_w, top, rs.count, count_w, r.dim, r.panel, false);
    var line: [160]u8 = undefined;
    const sub = std.fmt.bufPrint(&line, "{s}  {s}", .{ rs.pips, rs.tally }) catch rs.tally;
    try draw.sayCut(w, x + 2, top + 1, sub, width -| 2, r.dim, r.panel, false);
    y = 3;
    try draw.sayCut(w, x + 1, top + @as(u16, @intCast(y)), "steps", width -| 1, r.dim, r.panel, false);
    y += 1;

    step_at.x = x;
    step_at.w = @intCast(width);
    for (rs.items[0..rs.steps]) |*row| {
        if (y + 1 >= body) break;
        const ly = top + @as(u16, @intCast(y));
        if (row.mark == .running and std.mem.eql(u8, row.stage, "building")) if (making.cardOf(&app.board.?, row.ticket.?)) |card| {
            row.claude = claudeOf(app, card);
        };
        if (step_at.n < step_at.ys.len) {
            step_at.ys[step_at.n] = ly;
            step_at.ids[step_at.n] = row.ticket.?;
            step_at.n += 1;
        }
        y += try paintRow(app, w, r, row.*, x, ly, width, body -| y);
    }

    y += 1;
    if (y + 1 < body and rs.n > rs.steps) {
        try draw.sayCut(w, x + 1, top + @as(u16, @intCast(y)), "the ride", width -| 1, r.dim, r.panel, false);
        y += 1;
        for (rs.items[rs.steps..rs.n]) |row| {
            if (y + 1 >= body) break;
            y += try paintRow(app, w, r, row, x, top + @as(u16, @intCast(y)), width, body -| y);
        }
    }
    y += 1;
    if (y + 1 < body and rs.waits.len > 0) {
        const ly = top + @as(u16, @intCast(y));
        try bench.say(w, x + 1, ly, "waits", r.dim, r.panel, false);
        try draw.sayCut(w, x + 10, ly, rs.waits, width -| 10, r.text, r.panel, false);
        y += 1;
    }
    if (y < body) try draw.sayCut(w, x + 1, top + @as(u16, @intCast(y)), "click a step to pick it   space the stack's card", width -| 1, r.dim, r.panel, false);
}

/// Whether a press at (`x`, `y`) is on the builder row of the rollup drawn last: the pane of the
/// Claude it goes to.
pub fn builderUnder(x: u16, y: u16) ?u32 {
    const at = builder_at orelse return null;
    if (y != at.y or x < at.x or x >= at.x + at.w) return null;
    return at.pane;
}

const board_head =
    \\{"tickets":[
;

fn boardOf(comptime ticket: []const u8, comptime now: []const u8) !tickets.Board {
    return tickets.Board.parse(std.testing.allocator, board_head ++ ticket ++ "],\"plan\":{\"now\":[" ++ now ++ "],\"next\":[],\"goals\":[],\"ideas\":[]}}");
}

fn epochAt(at: []const u8) i64 {
    return tickets.epochOf(at).?;
}

test "a session that holds a ticket again after a send-back says it once, as now" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":5,"repo":"arena","title":"A","status":"doing","phase":"building","claimed_by":"%4","workers":[
        \\{"pane":"%4","model":null,"from":"2026-12-05T10:00:00Z","to":"2026-12-05T10:30:00Z","why_ended":"released"},
        \\{"pane":"%4","model":null,"from":"2026-12-05T10:40:00Z","to":null,"why_ended":null}]}]}
    );
    defer b.deinit();
    var buf: [160]u8 = undefined;
    try std.testing.expectEqualStrings("C4 \u{b7} now #5", claudeLine(&b, &b.cards()[0], &buf).?);
}

test "a ticket being built has the builder running with its live line, and every later worker not reached" {
    var b = try boardOf(
        \\{"id":7,"repo":"arena","title":"T","short":"Seven","status":"doing","phase":"building","claimed_at":"2026-12-05T10:00:00Z"}
    ,
        \\{"ticket":7,"repo":"arena","state":"building","pane":"%12","since":"2026-12-05T10:00:00Z","session":{"state":"working","doing":"Edit draw_making.zig","said":"writing the rollup rows"}}
    );
    defer b.deinit();
    var rs: Rows = .{};
    rows(&b, &b.cards()[0], epochAt("2026-12-05T10:12:00Z"), 12, &rs);
    try std.testing.expectEqual(@as(usize, 6), rs.n);
    const builder = rs.items[0];
    try std.testing.expectEqual(Mark.running, builder.mark);
    try std.testing.expectEqualStrings("builder", builder.name);
    try std.testing.expectEqualStrings("building · Edit draw_making.zig", builder.said);
    try std.testing.expectEqualStrings("\"writing the rollup rows\"", builder.under);
    try std.testing.expectEqualStrings("12m", builder.time);
    try std.testing.expectEqual(@as(?u32, 12), builder.claude);
    for (rs.items[1..rs.n]) |row| try std.testing.expectEqual(Mark.ahead, row.mark);
    const order = [_][]const u8{ "builder", "rebase", "review", "gate", "land", "install" };
    for (order, rs.items[0..rs.n]) |name, row| try std.testing.expectEqualStrings(name, row.name);
}

test "⏎ goes to the Claude when the ticket has a pane up, and to nothing when it has none" {
    var b = try boardOf(
        \\{"id":7,"repo":"arena","title":"T","status":"doing","phase":"building","claimed_at":"2026-12-05T10:00:00Z"}
    ,
        \\{"ticket":7,"repo":"arena","state":"building","pane":"%12","session":{"state":"working"}}
    );
    defer b.deinit();
    var with: Rows = .{};
    rows(&b, &b.cards()[0], 0, 12, &with);
    try std.testing.expectEqual(@as(?u32, 12), with.go);
    var without: Rows = .{};
    rows(&b, &b.cards()[0], 0, null, &without);
    try std.testing.expectEqual(@as(?u32, null), without.go);
    try std.testing.expectEqual(@as(?u32, null), without.items[0].claude);
}

test "a ticket in review has the builder done, the review running with its line, and gate, land and install not reached" {
    var b = try boardOf(
        \\{"id":7,"repo":"arena","title":"T","status":"review","phase":"reviewing","claimed_at":"2026-12-05T09:00:00Z","submitted_at":"2026-12-05T10:12:00Z",
        \\ "runs":[{"run":1,"stages":[
        \\ {"name":"rebase","started_at":"2026-12-05T10:12:00Z","ended_at":"2026-12-05T10:12:02Z","result":"ok"},
        \\ {"name":"review","started_at":"2026-12-05T10:12:05Z","result":"running"}]}]}
    ,
        \\{"ticket":7,"repo":"arena","state":"landing","stage":"reviewing","since":"2026-12-05T10:12:00Z"}
    );
    defer b.deinit();
    var rs: Rows = .{};
    rows(&b, &b.cards()[0], epochAt("2026-12-05T10:12:53Z"), null, &rs);
    const order = [_][]const u8{ "builder", "rebase", "review", "gate", "land", "install" };
    const marks = [_]Mark{ .ok, .ok, .running, .ahead, .ahead, .ahead };
    try std.testing.expectEqual(order.len, rs.n);
    for (order, marks, rs.items[0..rs.n]) |name, mark, row| {
        try std.testing.expectEqualStrings(name, row.name);
        try std.testing.expectEqual(mark, row.mark);
    }
    try std.testing.expectEqualStrings("1h12", rs.items[0].time);
    try std.testing.expectEqualStrings("submitted", rs.items[0].said);
    try std.testing.expectEqualStrings("ok", rs.items[1].said);
    try std.testing.expectEqualStrings("2s", rs.items[1].time);
    try std.testing.expectEqualStrings("", rs.items[2].said);
    try std.testing.expectEqualStrings("48s", rs.items[2].time);
}

test "a run sent back is one dim line ahead of the builder fixing, from the last stage it reached" {
    var b = try boardOf(
        \\{"id":7,"repo":"arena","title":"T","status":"doing","phase":"fixing","claimed_at":"2026-12-05T09:00:00Z","stage_at":"2026-12-05T10:30:00Z",
        \\ "runs":[{"run":1,"stages":[
        \\ {"name":"review","started_at":"2026-12-05T10:00:00Z","ended_at":"2026-12-05T10:03:00Z","result":"ok"},
        \\ {"name":"gate","started_at":"2026-12-05T10:03:00Z","ended_at":"2026-12-05T10:11:00Z","result":"no"}]}]}
    ,
        \\{"ticket":7,"repo":"arena","state":"building","pane":"%3","session":{"state":"working","doing":"Edit e2e.zsh"}}
    );
    defer b.deinit();
    var rs: Rows = .{};
    rows(&b, &b.cards()[0], epochAt("2026-12-05T10:32:00Z"), 3, &rs);
    const before = rs.items[0];
    try std.testing.expect(before.past);
    try std.testing.expectEqual(Mark.bad, before.mark);
    try std.testing.expectEqualStrings("run 1", before.name);
    try std.testing.expectEqualStrings("gate no", before.said);
    try std.testing.expectEqualStrings("11m", before.time);
    try std.testing.expectEqualStrings("builder", rs.items[1].name);
    try std.testing.expectEqual(Mark.running, rs.items[1].mark);
    try std.testing.expectEqualStrings("fixing · Edit e2e.zsh", rs.items[1].said);
    try std.testing.expectEqualStrings("2m", rs.items[1].time);
    try std.testing.expectEqual(@as(usize, 7), rs.n);
}

test "the gate row names the run's other tickets and a done stage that failed is bad" {
    var b = try boardOf(
        \\{"id":7,"repo":"arena","title":"T","status":"review","phase":"verifying","claimed_at":"2026-12-05T09:00:00Z","submitted_at":"2026-12-05T10:00:00Z",
        \\ "gate_run":{"stage":"check","elapsed_s":{"stage":240,"run":260},"progress":{"done":7,"total":12,"unit":"steps"},"usual_s":360,"train":[7,9,11]},
        \\ "runs":[{"run":1,"stages":[
        \\ {"name":"review","started_at":"2026-12-05T10:00:00Z","ended_at":"2026-12-05T10:03:00Z","result":"request_changes"},
        \\ {"name":"gate","started_at":"2026-12-05T10:03:00Z","result":"running"}]}]}
    ,
        \\{"ticket":7,"repo":"arena","state":"landing","stage":"verifying"}
    );
    defer b.deinit();
    var rs: Rows = .{};
    rows(&b, &b.cards()[0], epochAt("2026-12-05T10:07:00Z"), null, &rs);
    const review = rs.items[2];
    try std.testing.expectEqual(Mark.bad, review.mark);
    try std.testing.expectEqualStrings("3m", review.time);
    const gate = rs.items[3];
    try std.testing.expectEqual(Mark.running, gate.mark);
    try std.testing.expectEqualStrings("check 7/12 steps", gate.said);
    try std.testing.expectEqualStrings("4m/~6m", gate.time);
    try std.testing.expectEqualStrings("one run with #9 #11", gate.under);
}

test "a ticket waiting for a gate slot has every worker not reached but the builder, and says its slot" {
    var b = try boardOf(
        \\{"id":7,"repo":"arena","title":"T","status":"review","phase":"gate_queue","phase_detail":{"place":2},"submitted_at":"2026-12-05T10:00:00Z","claimed_at":"2026-12-05T09:00:00Z",
        \\ "runs":[{"run":1,"stages":[{"name":"review","started_at":"2026-12-05T10:00:00Z","ended_at":"2026-12-05T10:03:00Z","result":"approve"}]}]}
    ,
        \\{"ticket":7,"repo":"arena","state":"landing","stage":"queued"}
    );
    defer b.deinit();
    var rs: Rows = .{};
    rows(&b, &b.cards()[0], 0, null, &rs);
    try std.testing.expectEqual(Mark.ok, rs.items[2].mark);
    for (rs.items[3..rs.n]) |row| try std.testing.expectEqual(Mark.ahead, row.mark);
    try std.testing.expectEqualStrings("gate slot, 2nd", rs.waits);
}

test "a queued ticket the human holds keeps its run under way, and a review that fixed it is done well" {
    var b = try boardOf(
        \\{"id":7,"repo":"arena","title":"T","status":"review","phase":"held_human","phase_detail":{"why":"hold"},"submitted_at":"2026-12-05T10:00:00Z","claimed_at":"2026-12-05T09:00:00Z",
        \\ "runs":[{"run":1,"stages":[{"name":"review","started_at":"2026-12-05T10:00:00Z","ended_at":"2026-12-05T10:03:00Z","result":"fix"}]}]}
    ,
        \\{"ticket":7,"repo":"arena","state":"landing","stage":"queued"}
    );
    defer b.deinit();
    var rs: Rows = .{};
    rows(&b, &b.cards()[0], 0, null, &rs);
    try std.testing.expect(!rs.items[0].past);
    try std.testing.expectEqualStrings("builder", rs.items[0].name);
    try std.testing.expectEqual(Mark.ok, rs.items[0].mark);
    try std.testing.expectEqualStrings("review", rs.items[2].name);
    try std.testing.expectEqual(Mark.ok, rs.items[2].mark);
}

/// A board with one stack, its `landed` of `total` counted as babylon counts them (closed steps in neither).
fn stackOf(comptime landed: u32, comptime total: u32, comptime ticket: []const u8, comptime now: []const u8, comptime steps: []const u8) !tickets.Board {
    const counts = std.fmt.comptimePrint("\"total\":{d},\"landed\":{d}", .{ total, landed });
    return tickets.Board.parse(std.testing.allocator, board_head ++ ticket ++ "],\"plan\":{\"now\":[" ++ now ++ "],\"next\":[],\"ideas\":[],\"goals\":[{\"epic\":9,\"title\":\"Stack\",\"short\":\"the stack\",\"stack\":\"one_session\",\"land\":\"together\"," ++ counts ++ ",\"steps\":[" ++ steps ++ "]}]}}");
}

test "a stack in build has its building step running with its tool, the next step waiting on it, and the ride not reached" {
    var b = try stackOf(0, 2,
        \\{"id":21,"repo":"arena","title":"A","short":"first","status":"doing","phase":"building","claimed_at":"2026-12-05T10:00:00Z","epic_id":9},
        \\{"id":22,"repo":"arena","title":"B","short":"second","status":"todo","phase":"up_next","blocked_by":[21],"epic_id":9}
    ,
        \\{"ticket":21,"repo":"arena","state":"building","pane":"%12","since":"2026-12-05T10:00:00Z","session":{"state":"working","doing":"Edit draw.zig"}}
    ,
        \\{"state":"building","ticket":21,"short":"first"},{"state":"waiting","ticket":22,"short":"second","waits_on":[{"ticket":21}]}
    );
    defer b.deinit();
    var rs: Rows = .{};
    stackRows(&b, b.plan().?.goals[0], epochAt("2026-12-05T10:05:00Z"), &rs);
    try std.testing.expectEqual(@as(usize, 2), rs.steps);
    try std.testing.expectEqualStrings("#9 the stack", rs.head);
    try std.testing.expectEqualStrings("0/2 landed", rs.count);
    try std.testing.expectEqual(Mark.running, rs.items[0].mark);
    try std.testing.expectEqualStrings("building", rs.items[0].stage);
    try std.testing.expectEqualStrings("5m", rs.items[0].time);
    try std.testing.expectEqualStrings("Edit draw.zig", rs.items[0].under);
    try std.testing.expectEqual(Mark.ahead, rs.items[1].mark);
    try std.testing.expectEqualStrings("waits #21", rs.items[1].stage);
    try std.testing.expect(rs.n > rs.steps);
    for (rs.items[rs.steps..rs.n]) |row| try std.testing.expectEqual(Mark.ahead, row.mark);
    try std.testing.expectEqualStrings("#21, Claude", rs.waits);
}

test "a stack riding the gate has its landed step done and the ride's gate running, read from the top step" {
    var b = try stackOf(1, 2,
        \\{"id":31,"repo":"arena","title":"A","short":"first","status":"done","phase":"installed","epic_id":9},
        \\{"id":32,"repo":"arena","title":"B","short":"second","status":"review","phase":"gate_queue","phase_detail":{"place":1,"batch":1},"submitted_at":"2026-12-05T10:00:00Z","claimed_at":"2026-12-05T09:00:00Z","epic_id":9,
        \\ "runs":[{"run":1,"stages":[
        \\ {"name":"rebase","started_at":"2026-12-05T10:00:00Z","ended_at":"2026-12-05T10:00:02Z","result":"ok"},
        \\ {"name":"review","started_at":"2026-12-05T10:00:05Z","ended_at":"2026-12-05T10:02:00Z","result":"ok"},
        \\ {"name":"gate","started_at":"2026-12-05T10:02:00Z","result":"running"}]}]}
    ,
        \\{"ticket":32,"repo":"arena","state":"landing","stage":"verifying","since":"2026-12-05T10:00:00Z"}
    ,
        \\{"state":"landed","ticket":31,"short":"first"},{"state":"landing","ticket":32,"short":"second"}
    );
    defer b.deinit();
    var rs: Rows = .{};
    stackRows(&b, b.plan().?.goals[0], epochAt("2026-12-05T10:05:00Z"), &rs);
    try std.testing.expectEqual(Mark.ok, rs.items[0].mark);
    try std.testing.expectEqualStrings("landed", rs.items[0].stage);
    try std.testing.expectEqualStrings("1/2 landed", rs.count);
    var gate: ?Row = null;
    var land: ?Row = null;
    for (rs.items[rs.steps..rs.n]) |row| {
        if (std.mem.eql(u8, row.name, "gate")) gate = row;
        if (std.mem.eql(u8, row.name, "land")) land = row;
    }
    try std.testing.expectEqual(Mark.running, gate.?.mark);
    try std.testing.expectEqualStrings("together, 2 steps", land.?.said);
}

test "a stack whose step 2 was sent back shows the run sent back as a dim ride line and the step building again" {
    var b = try stackOf(1, 2,
        \\{"id":41,"repo":"arena","title":"A","short":"first","status":"done","phase":"installed","epic_id":9},
        \\{"id":42,"repo":"arena","title":"B","short":"second","status":"doing","phase":"building","claimed_at":"2026-12-05T09:00:00Z","epic_id":9,
        \\ "runs":[{"run":1,"stages":[{"name":"review","started_at":"2026-12-05T10:00:00Z","ended_at":"2026-12-05T10:02:00Z","result":"request_changes"}]}]}
    ,
        \\{"ticket":42,"repo":"arena","state":"building","pane":"%3","since":"2026-12-05T10:03:00Z"}
    ,
        \\{"state":"landed","ticket":41,"short":"first"},{"state":"building","ticket":42,"short":"second"}
    );
    defer b.deinit();
    var rs: Rows = .{};
    stackRows(&b, b.plan().?.goals[0], epochAt("2026-12-05T10:05:00Z"), &rs);
    try std.testing.expectEqual(Mark.running, rs.items[1].mark);
    try std.testing.expectEqualStrings("building", rs.items[1].stage);
    try std.testing.expect(rs.items[rs.steps].past);
    try std.testing.expectEqual(Mark.bad, rs.items[rs.steps].mark);
    try std.testing.expectEqualStrings("ride 1", rs.items[rs.steps].name);
}

test "a step with two open blockers says how many, not the first" {
    var b = try stackOf(0, 3,
        \\{"id":51,"repo":"arena","title":"A","short":"a","status":"doing","phase":"building","epic_id":9},
        \\{"id":52,"repo":"arena","title":"B","short":"b","status":"doing","phase":"building","epic_id":9},
        \\{"id":53,"repo":"arena","title":"C","short":"c","status":"todo","phase":"up_next","blocked_by":[51,52],"epic_id":9}
    , "",
        \\{"state":"building","ticket":51},{"state":"building","ticket":52},{"state":"waiting","ticket":53,"waits_on":[{"ticket":51},{"ticket":52}]}
    );
    defer b.deinit();
    var rs: Rows = .{};
    stackRows(&b, b.plan().?.goals[0], 0, &rs);
    try std.testing.expectEqualStrings("waits on 2", rs.items[2].stage);
}

test "a stack's count is the goal row's landed of its total, a closed step in neither, and a step up next is not filed as waiting" {
    var b = try stackOf(1, 3,
        \\{"id":61,"repo":"arena","title":"A","short":"a","status":"done","phase":"installed","epic_id":9},
        \\{"id":62,"repo":"arena","title":"B","short":"b","status":"done","epic_id":9},
        \\{"id":63,"repo":"arena","title":"C","short":"c","status":"todo","phase":"up_next","epic_id":9},
        \\{"id":64,"repo":"arena","title":"D","short":"d","status":"todo","phase":"up_next","blocked_by":[63],"epic_id":9}
    , "",
        \\{"state":"landed","ticket":61},{"state":"closed","ticket":62},{"state":"up_next","ticket":63},{"state":"waiting","ticket":64,"waits_on":[{"ticket":63}]}
    );
    defer b.deinit();
    var rs: Rows = .{};
    stackRows(&b, b.plan().?.goals[0], 0, &rs);
    try std.testing.expectEqualStrings("1/3 landed", rs.count);
    try std.testing.expectEqualStrings("1 landed \u{b7} 1 up next \u{b7} 1 waiting", rs.tally);
}
