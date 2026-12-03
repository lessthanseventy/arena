//! Making's panels: counts of what is being made, each a short list of lines, and for one line the
//! tickets it counts with why each is where it is. Everything is read off the board babylon gave;
//! `scope` is the repos the plan is narrowed to (none for all).
const std = @import("std");
const tickets = @import("board.zig");
const sheets = @import("plan.zig");

pub const Panel = enum(u8) {
    goals,
    where,
    why,
    look,
    units,
    waiting,

    pub fn title(p: Panel) []const u8 {
        return switch (p) {
            .where => "where it is",
            .goals => "for what",
            .why => "why next isn't starting",
            .look => "needs a look",
            .units => "units",
            .waiting => "waiting on you",
        };
    }
};

/// Making's panels; the Machine tab's are `machine.panels`.
pub const panels = [_]Panel{ .goals, .where, .why, .look };

/// A panel's line: what it counts, and how many tickets it holds. A goal's line says how many of
/// them are moving, and how many of its steps have landed of how many.
pub const Line = struct {
    label: []const u8,
    count: usize = 0,
    moving: ?usize = null,
    epic: ?u32 = null,
    repo: ?[]const u8 = null,
    paused: bool = false,
    landed: u32 = 0,
    total: u32 = 0,
};

pub const max_lines = 96;

pub const Lines = struct {
    items: [max_lines]Line = undefined,
    n: usize = 0,

    pub fn add(l: *Lines, line: Line) void {
        if (l.n == l.items.len) return;
        l.items[l.n] = line;
        l.n += 1;
    }

    pub fn slice(l: *const Lines) []const Line {
        return l.items[0..l.n];
    }
};

/// A ticket of a line and why it is there.
pub const Entry = struct {
    ticket: u32,
    repo: ?[]const u8,
    name: []const u8,
    why: []const u8,
    /// Its place in `plan.goals`, `no_goal` for a ticket in none; set by `collect`.
    goal: u16 = no_goal,
    /// How far along it is, what a goal's tickets are ordered by, then their place in the goal.
    rank: u8 = 0,
    step: u16 = 0,
};

pub const no_goal = std.math.maxInt(u16);

pub const Found = struct {
    items: [sheets.max_rows]Entry = undefined,
    n: usize = 0,
    /// How many there are, past the room for them.
    total: usize = 0,
    buf: [16 * 1024]u8 = undefined,
    used: usize = 0,
    find: []const u8 = "",

    fn add(f: *Found, ticket: u32, repo: ?[]const u8, name: []const u8, comptime fmt: []const u8, args: anytype) void {
        if (f.find.len > 0 and !tickets.holds(f.find, ticket, name, repo orelse "")) return;
        f.total += 1;
        if (f.n == f.items.len) return;
        const why = std.fmt.bufPrint(f.buf[f.used..], fmt, args) catch "";
        const start = f.used;
        f.used += why.len;
        f.items[f.n] = .{ .ticket = ticket, .repo = repo, .name = name, .why = f.buf[start..f.used] };
        f.n += 1;
    }

    pub fn slice(f: *const Found) []const Entry {
        return f.items[0..f.n];
    }
};

/// What the panels are narrowed to: the repos (none for all) and the find line.
pub const Scope = struct {
    repos: []const []const u8 = &.{},
    find: []const u8 = "",
    /// The goal the counts and the list are narrowed to: its place in `plan.goals`, or `no_goal` for
    /// tickets in none; the goals panel ignores it so another goal can be picked.
    goal: ?u16 = null,

    fn has(scope: Scope, repo: ?[]const u8) bool {
        if (scope.repos.len == 0) return true;
        for (scope.repos) |r| if (std.mem.eql(u8, r, repo orelse "")) return true;
        return false;
    }
};

/// A ticket's stages in the order the human chose (#2763: verifying before review, over babylon's
/// run of queued, review, gate, land), then installed, then the two off the path.
const where_labels = [_][]const u8{ "building", "gate queue", "verifying", "review", "installing", "installed", "fixing a red gate", "held for you" };

/// The place of the first of the lines off the path, which the where-it-is panel sets apart.
pub const where_off_path = 6;

/// The line of tickets that have landed and finished installing: made things, not ones in `now`.
const where_installed = 5;

/// Whether `ticket` is in the goal `scope` is narrowed to; every ticket when it is narrowed to none.
fn inGoal(scope: Scope, given: *const tickets.Plan, ticket: u32) bool {
    const g = scope.goal orelse return true;
    if (g == no_goal) return !inGoals(given, ticket);
    if (g >= given.goals.len) return true;
    for (given.goals[g].steps) |step| if (step.ticket == ticket) return true;
    return false;
}

/// `View.making_goal` for the tickets in no goal.
pub const goal_none = std.math.maxInt(u32);

/// What `View.making_goal` holds for goals-panel line `line`: the goal's epic, `goal_none` for the
/// line of no goal, 0 for everything.
pub fn goalEpic(b: *const tickets.Board, repos: []const []const u8, line: usize) u32 {
    const at = goalAt(b, repos, line) orelse return 0;
    if (at == no_goal) return goal_none;
    return b.plan().?.goals[at].epic;
}

/// `Scope.goal` for the goal `epic` names; none while that goal is not on the board.
pub fn goalOfEpic(b: *const tickets.Board, epic: u32) ?u16 {
    if (epic == 0) return null;
    if (epic == goal_none) return no_goal;
    const given = b.plan() orelse return null;
    for (given.goals, 0..) |goal, i| if (goal.epic == epic) return @intCast(i);
    return null;
}

/// The goal line `line` of the goals panel is, as `Scope.goal` has it: none for everything.
fn goalAt(b: *const tickets.Board, repos: []const []const u8, line: usize) ?u16 {
    if (line == 0) return null;
    var which: [max_lines]usize = undefined;
    const n = openGoals(b, .{ .repos = repos }, &which);
    if (line == n + 1) return no_goal;
    return if (line <= n) @intCast(which[line - 1]) else null;
}

/// Whether a Claude is at it: it holds one of its repo's slots.
fn building(item: tickets.NowItem) bool {
    return std.mem.eql(u8, item.state, "building");
}

fn whereOf(item: tickets.NowItem) usize {
    const eql = std.mem.eql;
    const stage = item.stage orelse "";
    if (item.waiting_on != null) return 7;
    if (eql(u8, stage, "failed")) return 6;
    if (eql(u8, stage, "queued")) return 1;
    if (eql(u8, stage, "verifying")) return 2;
    if (eql(u8, stage, "reviewing")) return 3;
    if (item.installing() or eql(u8, stage, "landing") or eql(u8, stage, "landed") or eql(u8, item.state, "landing")) return 4;
    return 0;
}

const why_labels = [_][]const u8{ "slot full", "waits on a ticket", "same files", "load", "you" };

/// Which of `why_labels` holds `item` of next back; none when nothing does (it will start).
fn whyOf(item: tickets.Next) ?usize {
    const eql = std.mem.eql;
    if (item.held) |held| {
        if (eql(u8, held.why, "blocked")) return 1;
        if (eql(u8, held.why, "overlap")) return 2;
        for ([_][]const u8{ "cap", "repo cap", "project cap", "gate queue" }) |cap| if (eql(u8, held.why, cap)) return 0;
        if (std.mem.indexOf(u8, held.why, "load") != null) return 3;
        if (eql(u8, held.why, "asked") or eql(u8, held.why, "sent back")) return 4;
    }
    if (tickets.Wait.first(item.waits_on)) |on| if (on.ticket != null) return 1;
    return null;
}

fn inNow(given: *const tickets.Plan, ticket: u32) bool {
    for (given.now) |item| if (item.ticket == ticket) return true;
    return false;
}

fn cardOf(b: *const tickets.Board, id: u32) ?*const tickets.Card {
    for (b.cards()) |*card| if (card.id == id) return card;
    return null;
}

fn repoOf(b: *const tickets.Board, given: *const tickets.Plan, id: u32) ?[]const u8 {
    if (cardOf(b, id)) |card| return card.repo;
    for (given.now) |item| if (item.ticket == id) return item.repo;
    for (given.next) |item| if (item.ticket == id) return item.repo;
    return null;
}

fn nameOf(b: *const tickets.Board, given: *const tickets.Plan, id: u32) []const u8 {
    if (cardOf(b, id)) |card| return card.name();
    for (given.now) |item| if (item.ticket == id) return item.name();
    for (given.next) |item| if (item.ticket == id) return item.name();
    return "";
}

fn isOpen(goal: tickets.Goal) bool {
    return goal.total == 0 or goal.landed < goal.total;
}

fn stepOpen(step: tickets.Step) bool {
    return !std.mem.eql(u8, step.state, "landed") and !std.mem.eql(u8, step.state, "closed");
}

fn goalIn(b: *const tickets.Board, given: *const tickets.Plan, goal: tickets.Goal, scope: Scope) bool {
    if (scope.repos.len == 0) return true;
    for (goal.steps) |step| if (scope.has(repoOf(b, given, step.ticket))) return true;
    return false;
}

/// The open goals in scope, by their place among the plan's; the line after them is for what
/// is in no goal.
fn openGoals(b: *const tickets.Board, scope: Scope, out: *[max_lines]usize) usize {
    const given = b.plan() orelse return 0;
    var n: usize = 0;
    for (given.goals, 0..) |goal, i| {
        if (!isOpen(goal) or !goalIn(b, given, goal, scope) or n == out.len) continue;
        out[n] = i;
        n += 1;
    }
    return n;
}

fn inGoals(given: *const tickets.Plan, ticket: u32) bool {
    for (given.goals) |goal| for (goal.steps) |step| if (step.ticket == ticket) return true;
    return false;
}

fn repoNames(b: *const tickets.Board, scope: Scope) []const []const u8 {
    return if (scope.repos.len > 0) scope.repos else b.names;
}

/// The lines of `panel`, each with how many tickets it holds.
pub fn lines(b: *const tickets.Board, scope: Scope, panel: Panel, out: *Lines) void {
    out.n = 0;
    const given = b.plan() orelse return;
    var found: Found = undefined;
    switch (panel) {
        .where => for (where_labels, 0..) |label, i| out.add(.{ .label = label, .count = countOf(b, scope, panel, i, &found) }),
        .why => for (why_labels, 0..) |label, i| out.add(.{ .label = label, .count = countOf(b, scope, panel, i, &found) }),
        .look => for ([_][]const u8{ "parked", "stuck", "sent back" }, 0..) |label, i| out.add(.{ .label = label, .count = countOf(b, scope, panel, i, &found) }),
        .goals => {
            var which: [max_lines]usize = undefined;
            const n = openGoals(b, scope, &which);
            out.add(.{ .label = "everything", .count = countOf(b, scope, panel, 0, &found) });
            for (which[0..n], 0..) |gi, i| {
                const goal = given.goals[gi];
                var moving: usize = 0;
                for (goal.steps) |step| moving += @intFromBool(inNow(given, step.ticket));
                out.add(.{ .label = goal.name(), .count = countOf(b, scope, panel, i + 1, &found), .moving = moving, .epic = goal.epic, .paused = goal.paused or @import("tabs.zig").pausedWhy(given, b, goal) != null, .landed = goal.landed, .total = goal.total });
            }
            out.add(.{ .label = "no goal", .count = countOf(b, scope, panel, n + 1, &found) });
        },
        .units, .waiting => {},
    }
}

fn countOf(b: *const tickets.Board, scope: Scope, panel: Panel, line: usize, found: *Found) usize {
    found.n = 0;
    found.total = 0;
    found.used = 0;
    collect(b, scope, 0, panel, line, found);
    return found.total;
}

/// The tickets line `line` of `panel` counts, `epoch` the second their ages are counted from, by
/// goal, those of none last, and within a goal by how far along each is.
pub fn collect(b: *const tickets.Board, scope: Scope, epoch: i64, panel: Panel, line: usize, out: *Found) void {
    const given = b.plan() orelse return;
    const from = out.n;
    collectLine(b, scope, epoch, panel, line, out);
    for (out.items[from..out.n]) |*entry| settle(given, entry);
    std.sort.insertion(Entry, out.items[from..out.n], {}, before);
}

fn before(_: void, a: Entry, c: Entry) bool {
    if (a.goal != c.goal) return a.goal < c.goal;
    if (a.rank != c.rank) return a.rank < c.rank;
    return a.step < c.step;
}

/// Entry `e`'s goal and how far along it is: in flight by its stage, then next, then the rest.
fn settle(given: *const tickets.Plan, e: *Entry) void {
    for (given.goals, 0..) |goal, gi| for (goal.steps, 0..) |step, si| if (step.ticket == e.ticket) {
        e.goal = @intCast(gi);
        e.step = @intCast(si);
    };
    e.rank = 8;
    for (given.now) |item| if (item.ticket == e.ticket) {
        e.rank = @intCast(whereOf(item));
    };
    if (e.rank == 8) for (given.next) |item| if (item.ticket == e.ticket) {
        e.rank = 7;
    };
    if (e.goal != no_goal and given.goals[e.goal].stack != null) e.rank = 0;
}

fn collectLine(b: *const tickets.Board, scope: Scope, epoch: i64, panel: Panel, line: usize, out: *Found) void {
    const given = b.plan() orelse return;
    out.find = scope.find;
    switch (panel) {
        .where => for (given.now) |item| {
            if (!scope.has(item.repo) or !inGoal(scope, given, item.ticket) or whereOf(item) != line) continue;
            nowEntry(out, item, epoch);
        } else if (line == where_installed) for (given.made) |thing| {
            if (!thing.live or !scope.has(thing.repo) or !inGoal(scope, given, thing.ticket)) continue;
            out.add(thing.ticket, thing.repo, thing.short, "installed", .{});
        },
        .goals => {
            var which: [max_lines]usize = undefined;
            const n = openGoals(b, scope, &which);
            for (which[0..n], 1..) |gi, at| {
                if (line != 0 and line != at) continue;
                for (given.goals[gi].steps) |step| {
                    if (!stepOpen(step) or !scope.has(repoOf(b, given, step.ticket))) continue;
                    stepEntry(b, given, out, step.ticket, step.short orelse "", epoch);
                }
            }
            if (line == 0 or line == n + 1) {
                for (given.now) |item| if (!inGoals(given, item.ticket) and scope.has(item.repo)) nowEntry(out, item, epoch);
                for (given.next) |item| if (!inGoals(given, item.ticket) and !inNow(given, item.ticket) and scope.has(item.repo)) stepEntry(b, given, out, item.ticket, "", epoch);
            }
        },
        .why => for (given.next) |item| {
            if (inNow(given, item.ticket) or !scope.has(item.repo) or !inGoal(scope, given, item.ticket) or whyOf(item) != line) continue;
            whyEntry(b, given, out, item, line);
        },
        .look => {
            if (line == 0) for (b.cards()) |*card| {
                if (card.parked == null or card.isEpic() or !scope.has(card.repo) or !inGoal(scope, given, card.id)) continue;
                out.add(card.id, card.repo, card.name(), "{s}", .{card.parked.?.why});
            };
            for (given.now) |item| {
                if (!scope.has(item.repo) or !inGoal(scope, given, item.ticket)) continue;
                const failed = std.mem.eql(u8, item.stage orelse "", "failed");
                if (line == 1 and item.stalled != null) out.add(item.ticket, item.repo, item.name(), "{s}", .{item.stalled.?});
                if (line == 2 and failed) out.add(item.ticket, item.repo, item.name(), "gate red", .{});
            }
            if (line == 2) for (given.next) |item| {
                if (inNow(given, item.ticket) or !scope.has(item.repo) or !inGoal(scope, given, item.ticket)) continue;
                if (item.held) |held| if (std.mem.eql(u8, held.why, "sent back")) out.add(item.ticket, item.repo, item.name(), "sent back, needs you", .{});
            };
        },
        .units, .waiting => {},
    }
}

fn nowEntry(out: *Found, item: tickets.NowItem, epoch: i64) void {
    var age: [16]u8 = undefined;
    const how = sheets.ago(&age, item.since, epoch);
    if (item.waiting_on) |on| {
        var said: [96]u8 = undefined;
        return out.add(item.ticket, item.repo, item.name(), "{s}", .{on.say(&said)});
    }
    if (item.stalled) |why| return out.add(item.ticket, item.repo, item.name(), "stuck: {s}", .{why});
    out.add(item.ticket, item.repo, item.name(), "{s} {s}", .{ where_labels[whereOf(item)], how });
}

/// A step of a goal: where it is, or why it is not moving.
fn stepEntry(b: *const tickets.Board, given: *const tickets.Plan, out: *Found, ticket: u32, step_name: []const u8, epoch: i64) void {
    const repo = repoOf(b, given, ticket);
    const known = nameOf(b, given, ticket);
    const name = if (known.len > 0) known else step_name;
    for (given.now) |item| if (item.ticket == ticket) return nowEntry(out, item, epoch);
    for (given.next, 1..) |item, place| if (item.ticket == ticket) {
        if (whyOf(item)) |kind| return whyEntry(b, given, out, item, kind);
        return out.add(ticket, repo, name, "next {d}", .{place});
    };
    if (cardOf(b, ticket)) |card| {
        if (card.parked) |p| return out.add(ticket, repo, name, "parked: {s}", .{p.why});
        if (card.blocked_by.len > 0) return out.add(ticket, repo, name, "waits on #{d}", .{card.blocked_by[0]});
    }
    out.add(ticket, repo, name, "", .{});
}

/// A ticket of next that is not starting, with what holds it.
fn whyEntry(b: *const tickets.Board, given: *const tickets.Plan, out: *Found, item: tickets.Next, kind: usize) void {
    switch (kind) {
        0 => {
            var holders: [120]u8 = undefined;
            var w: std.Io.Writer = .fixed(&holders);
            var held: usize = 0;
            for (given.now) |now| if (building(now) and std.mem.eql(u8, now.repo orelse "", item.repo orelse "")) {
                w.print("{s}#{d}", .{ if (held > 0) " " else "", now.ticket }) catch {};
                held += 1;
            };
            const cap = if (b.autoState()) |auto| auto.repo_caps.map.get(item.repo orelse "") else null;
            if (cap) |c| {
                out.add(item.ticket, item.repo, item.name(), "{s} {d}/{d}: {s}", .{ item.repo orelse "", held, c, w.buffered() });
            } else out.add(item.ticket, item.repo, item.name(), "{s}: {s}", .{ item.repo orelse "", w.buffered() });
        },
        1 => {
            const on: ?u32 = if (item.held) |held| held.by orelse waitTicket(item) else waitTicket(item);
            if (on) |t| out.add(item.ticket, item.repo, item.name(), "waits on #{d}", .{t}) else out.add(item.ticket, item.repo, item.name(), "waits on a ticket", .{});
        },
        2 => if (item.held) |held| if (held.by) |t| out.add(item.ticket, item.repo, item.name(), "same files as #{d}", .{t}) else out.add(item.ticket, item.repo, item.name(), "same files", .{}) else out.add(item.ticket, item.repo, item.name(), "same files", .{}),
        3 => out.add(item.ticket, item.repo, item.name(), "{s}", .{item.held.?.why}),
        else => {
            var buf: [64]u8 = undefined;
            out.add(item.ticket, item.repo, item.name(), "{s}", .{item.held.?.word(&buf)});
        },
    }
}

fn waitTicket(item: tickets.Next) ?u32 {
    return if (tickets.Wait.first(item.waits_on)) |on| on.ticket else null;
}

/// What the head says: the CPU (`cpuWords`), each repo's slots, `arena 1/1 · babylon 2/2`, then the gates running.
pub fn headWords(b: *const tickets.Board, scope: Scope, epoch: i64, buf: []u8) []const u8 {
    const given = b.plan() orelse return "";
    var w: std.Io.Writer = .fixed(buf);
    cpuWords(&w, b, given);
    for (repoNames(b, scope)) |repo| {
        var working: usize = 0;
        for (given.now) |item| working += @intFromBool(std.mem.eql(u8, item.repo orelse "", repo) and building(item));
        const cap = if (b.autoState()) |auto| auto.repo_caps.map.get(repo) else null;
        if (working == 0 and cap == null) continue;
        if (w.buffered().len > 0) w.writeAll(" · ") catch break;
        if (cap) |c| w.print("{s} {d}/{d}", .{ repo, working, c }) catch break else w.print("{s} {d}", .{ repo, working }) catch break;
    }
    gateSlots(&w, given, scope, epoch);
    return w.buffered();
}

/// The CPU as the head starts: `CPU: 11/12 · 3 gates, 4 builds waiting on CPU`, from job-slot's
/// load and target on the board; nothing while the board does not carry them.
fn cpuWords(w: *std.Io.Writer, b: *const tickets.Board, given: *const tickets.Plan) void {
    const m = b.machine() orelse return;
    const load = m.load orelse return;
    const target = m.target orelse return;
    var gates: usize = 0;
    for (given.now) |item| gates += @intFromBool(isGate(item.stage orelse ""));
    const waiting = m.waiting orelse 0;
    w.print("CPU: {d}/{d}", .{ load, target }) catch return;
    if (gates > 0) w.print(" · {d} gate{s}", .{ gates, if (gates == 1) "" else "s" }) catch return;
    if (waiting > 0) w.print("{s}{d} build{s} waiting on CPU", .{ if (gates > 0) ", " else " · ", waiting, if (waiting == 1) "" else "s" }) catch return;
}

fn isGate(stage: []const u8) bool {
    return std.mem.eql(u8, stage, "verifying") or std.mem.eql(u8, stage, "reviewing") or std.mem.eql(u8, stage, "landing");
}

/// The gate's slots as the head ends: `gate #2427 verifying 12m · #2539 reviewing 3m`, one per ticket
/// the pipeline has a stage running on; nothing when none is.
fn gateSlots(w: *std.Io.Writer, given: *const tickets.Plan, scope: Scope, epoch: i64) void {
    var first = true;
    for (given.now) |item| {
        const stage = item.stage orelse continue;
        if (!scope.has(item.repo)) continue;
        if (!isGate(stage)) continue;
        var age: [16]u8 = undefined;
        w.print("{s}#{d} {s} {s}", .{ if (first) (if (w.buffered().len > 0) " · gate " else "gate ") else " · ", item.ticket, stage, sheets.ago(&age, item.since, epoch) }) catch return;
        first = false;
    }
}

test "the head names each ticket holding a gate slot, its stage and how long" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"now":[{"ticket":7,"repo":"arena","state":"landing","stage":"verifying","since":"2026-12-03T10:00:00Z"},{"ticket":8,"repo":"arena","state":"landing","stage":"queued"}],"next":[],"goals":[],"ideas":[]}}
    );
    defer b.deinit();
    var buf: [200]u8 = undefined;
    const at = tickets.epochOf("2026-12-03T10:12:00Z").?;
    try std.testing.expectEqualStrings("gate #7 verifying 12m", headWords(&b, .{}, at, &buf));
}

test "the head starts with the CPU: load of target, the gates running and the builds waiting on it" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"machine":{"load":11,"target":12,"waiting":4},"plan":{"now":[{"ticket":7,"repo":"arena","state":"landing","stage":"verifying"},{"ticket":8,"repo":"arena","state":"landing","stage":"reviewing"},{"ticket":9,"repo":"arena","state":"landing","stage":"landing"}],"next":[],"goals":[],"ideas":[]}}
    );
    defer b.deinit();
    var buf: [200]u8 = undefined;
    try std.testing.expect(std.mem.startsWith(u8, headWords(&b, .{}, 0, &buf), "CPU: 11/12 · 3 gates, 4 builds waiting on CPU"));
}

test "the head has no CPU line while the board carries no load and target" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"machine":{"temp":90},"plan":{"now":[],"next":[],"goals":[],"ideas":[]}}
    );
    defer b.deinit();
    var buf: [200]u8 = undefined;
    try std.testing.expectEqualStrings("", headWords(&b, .{}, 0, &buf));
}

/// `auto started 2 of 3 · 6 in flight`.
pub fn autoWords(b: *const tickets.Board, buf: []u8) []const u8 {
    const given = b.plan() orelse return "";
    if (b.autoState()) |auto| if (auto.on) return std.fmt.bufPrint(buf, "auto started {d} of {d} · {d} in flight", .{ auto.working, auto.cap, given.now.len }) catch "";
    return std.fmt.bufPrint(buf, "{d} in flight", .{given.now.len}) catch "";
}

test "the panels count the fixture board's work, and each line's tickets are as many as its count" {
    const gpa = std.testing.allocator;
    var b = try tickets.Board.parse(gpa, @embedFile("fixtures/snapshot-board.json"));
    defer b.deinit();
    var ls: Lines = undefined;
    var found: Found = undefined;
    for (panels) |panel| {
        lines(&b, .{}, panel, &ls);
        try std.testing.expect(ls.n > 0);
        for (ls.slice(), 0..) |line, i| {
            found = .{};
            collect(&b, .{}, 0, panel, i, &found);
            try std.testing.expectEqual(line.count, found.total);
        }
    }
    lines(&b, .{}, .where, &ls);
    // two building, one gate queue, one verifying, 1436 held on the human: the 6 in flight
    try std.testing.expectEqualStrings("building", ls.items[0].label);
    try std.testing.expectEqual(@as(usize, 3), ls.items[0].count);
    try std.testing.expectEqual(@as(usize, 1), ls.items[1].count);
    try std.testing.expectEqual(@as(usize, 1), ls.items[2].count);
    try std.testing.expectEqual(@as(usize, 1), ls.items[7].count);
}

test "installed counts the landed things that are live, and not the ones still installing" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"now":[{"ticket":5,"repo":"arena","title":"Landing","state":"landing","stage":"installing"}],"next":[],"goals":[],"ideas":[],"made":[{"ticket":5,"repo":"arena","short":"Landing","live":false},{"ticket":6,"repo":"arena","short":"Done","live":true}]}}
    );
    defer b.deinit();
    var ls: Lines = undefined;
    lines(&b, .{}, .where, &ls);
    try std.testing.expectEqual(@as(usize, 1), ls.items[4].count);
    try std.testing.expectEqual(@as(usize, 1), ls.items[5].count);
    var found: Found = .{};
    collect(&b, .{}, 0, .where, 5, &found);
    try std.testing.expectEqual(@as(u32, 6), found.items[0].ticket);
}

test "a goal's step that is no card still shows the name babylon gave it" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"now":[],"next":[],"ideas":[],"goals":[{"epic":1,"title":"g","total":1,"landed":0,"steps":[{"ticket":2563,"short":"retro filed work","state":"waiting"}]}]}}
    );
    defer b.deinit();
    var found: Found = .{};
    collect(&b, .{}, 0, .goals, 0, &found);
    try std.testing.expectEqual(@as(usize, 1), found.total);
    try std.testing.expectEqualStrings("retro filed work", found.items[0].name);
}

test "a repo narrows every panel to its tickets" {
    const gpa = std.testing.allocator;
    var b = try tickets.Board.parse(gpa, @embedFile("fixtures/snapshot-board.json"));
    defer b.deinit();
    var ls: Lines = undefined;
    lines(&b, .{ .repos = &.{"babylon"} }, .where, &ls);
    var all: usize = 0;
    for (ls.slice(), 0..) |line, i| {
        if (i != where_installed) all += line.count;
    }
    try std.testing.expectEqual(@as(usize, 1), all);
}

test "where it is lists the stages in the order a ticket passes them, the two off the path last" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"now":[],"next":[],"goals":[],"ideas":[]}}
    );
    defer b.deinit();
    var ls: Lines = undefined;
    lines(&b, .{}, .where, &ls);
    const want = [_][]const u8{ "building", "gate queue", "verifying", "review", "installing", "installed", "fixing a red gate", "held for you" };
    try std.testing.expectEqual(want.len, ls.n);
    for (want, ls.slice()) |label, line| try std.testing.expectEqualStrings(label, line.label);
}

test "a goal picked narrows the counts and the list to its tickets, no goal to the ones in none" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"now":[{"ticket":2,"repo":"arena","title":"Loose","state":"building"},{"ticket":3,"repo":"arena","title":"Stepped","state":"building"},{"ticket":4,"repo":"arena","title":"Queued","state":"landing","stage":"queued"}],"next":[],"goals":[{"epic":9,"title":"Ship","total":2,"landed":0,"steps":[{"ticket":3,"state":"building"},{"ticket":4,"state":"landing"}]}],"ideas":[]}}
    );
    defer b.deinit();
    var ls: Lines = undefined;
    lines(&b, .{}, .where, &ls);
    try std.testing.expectEqual(@as(usize, 2), ls.items[0].count);
    lines(&b, .{ .goal = 0 }, .where, &ls);
    try std.testing.expectEqual(@as(usize, 1), ls.items[0].count);
    try std.testing.expectEqual(@as(usize, 1), ls.items[1].count);
    lines(&b, .{ .goal = no_goal }, .where, &ls);
    try std.testing.expectEqual(@as(usize, 1), ls.items[0].count);
    try std.testing.expectEqual(@as(usize, 0), ls.items[1].count);
    var found: Found = .{};
    collect(&b, .{ .goal = 0 }, 0, .where, 0, &found);
    try std.testing.expectEqual(@as(u32, 3), found.items[0].ticket);
    try std.testing.expectEqual(@as(u32, 9), goalEpic(&b, &.{}, 1));
    try std.testing.expectEqual(goal_none, goalEpic(&b, &.{}, 2));
    try std.testing.expectEqual(@as(u32, 0), goalEpic(&b, &.{}, 0));
    try std.testing.expectEqual(@as(?u16, 0), goalOfEpic(&b, 9));
    try std.testing.expectEqual(@as(?u16, no_goal), goalOfEpic(&b, goal_none));
    try std.testing.expectEqual(@as(?u16, null), goalOfEpic(&b, 77));
}

test "the goal picked stays that goal when the repo changes the goals panel's lines" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"now":[{"ticket":2,"repo":"arena","state":"building"},{"ticket":3,"repo":"babylon","state":"building"}],"next":[],"goals":[{"epic":8,"title":"A","total":1,"landed":0,"steps":[{"ticket":2,"state":"building"}]},{"epic":9,"title":"B","total":1,"landed":0,"steps":[{"ticket":3,"state":"building"}]}],"ideas":[]}}
    );
    defer b.deinit();
    // B is line 2 of all repos, and line 1 of babylon's goals: its epic is what is kept
    try std.testing.expectEqual(@as(u32, 9), goalEpic(&b, &.{}, 2));
    try std.testing.expectEqual(@as(?u16, 1), goalOfEpic(&b, 9));
    var ls: Lines = undefined;
    lines(&b, .{ .repos = &.{"babylon"}, .goal = goalOfEpic(&b, 9) }, .where, &ls);
    try std.testing.expectEqual(@as(usize, 1), ls.items[0].count);
    lines(&b, .{ .repos = &.{"arena"}, .goal = goalOfEpic(&b, 9) }, .where, &ls);
    try std.testing.expectEqual(@as(usize, 0), ls.items[0].count);
}

test "the list is ordered by goal, what is in no goal last" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"now":[{"ticket":2,"repo":"arena","title":"Loose","state":"building"}],"next":[{"ticket":3,"repo":"arena","title":"Stepped","why":"","waits_on":[]}],"goals":[{"epic":9,"title":"Ship","total":1,"landed":0,"steps":[{"ticket":3,"state":"waiting"}]}],"ideas":[]}}
    );
    defer b.deinit();
    var found: Found = .{};
    collect(&b, .{}, 0, .goals, 0, &found);
    try std.testing.expectEqual(@as(usize, 2), found.n);
    try std.testing.expectEqual(@as(u32, 3), found.items[0].ticket);
    try std.testing.expectEqual(no_goal, found.items[1].goal);
}

test "a ticket installing while its state still says building counts under installing only" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"now":[{"ticket":5,"repo":"arena","title":"A","state":"building","stage":"installing"},{"ticket":6,"repo":"arena","title":"B","state":"building"}],"next":[],"goals":[],"ideas":[],"made":[]}}
    );
    defer b.deinit();
    var ls: Lines = undefined;
    lines(&b, .{}, .where, &ls);
    try std.testing.expectEqual(@as(usize, 1), ls.items[0].count);
    try std.testing.expectEqual(@as(usize, 1), ls.items[4].count);
}
