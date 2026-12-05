//! Made's panels: what landed, by the human's verdict, by goal for what is not tried yet, and by
//! the day it landed. Each line holds tickets and the widget of Making draws them. Goals of one
//! name are one line. Everything is read off the board babylon gave; `scope` narrows it.
const std = @import("std");
const tickets = @import("board.zig");
const making = @import("making.zig");
const tabs = @import("tabs.zig");
const sheets = @import("plan.zig");

const verdict_labels = [_][]const u8{ "not tried yet", "works", "not right" };
const day_labels = [_][]const u8{ "today", "yesterday", "this week", "earlier" };

/// A landed ticket, from `plan.made` or from a goal's steps, with the goal it landed under.
const Thing = struct {
    ticket: u32,
    repo: ?[]const u8,
    short: []const u8,
    verdict: []const u8,
    at: ?[]const u8,
    goal: ?[]const u8,
    goal_id: ?u32,
};

/// The group of Made's list a landed ticket in no goal is under.
pub const no_goal = std.math.maxInt(u32);

/// The open release as Made's head says it: its progress, what is left to try, and where it stands
/// for a push.
pub fn releaseWords(rel: tickets.Release, buf: []u8) []const u8 {
    var prog: [32]u8 = undefined;
    var w: std.Io.Writer = .fixed(buf);
    w.print("{s} \u{b7} open {s} \u{b7} {d} to try \u{b7} {d} in line \u{b7} ", .{ rel.name, rel.progress(&prog), rel.to_try, rel.in_line }) catch return w.buffered();
    if (rel.done) w.writeAll("ready to push") catch {} else w.print("not ready to push ({d} left)", .{rel.total -| rel.landed()}) catch {};
    return w.buffered();
}

/// Calls `f` with every landed ticket once: `plan.made`'s, then the steps of babylon's groups that
/// it does not list.
fn each(given: *const tickets.Plan, ctx: anytype, comptime f: fn (@TypeOf(ctx), Thing) void) void {
    for (given.made) |m| {
        const goal = goalOf(given, m.ticket);
        f(ctx, .{ .ticket = m.ticket, .repo = m.repo, .short = m.short, .verdict = m.verdict, .at = m.at, .goal = if (goal) |g| g.title else null, .goal_id = if (goal) |g| g.id else null });
    }
    for (given.made_by_goal) |project| {
        for (project.goals) |goal| for (goal.steps) |s| {
            if (!listed(given, s.ticket)) f(ctx, .{ .ticket = s.ticket, .repo = s.repo, .short = s.short, .verdict = s.verdict, .at = s.landed_at, .goal = goal.title, .goal_id = goal.id });
        };
        for (project.alone) |s| {
            if (!listed(given, s.ticket)) f(ctx, .{ .ticket = s.ticket, .repo = s.repo, .short = s.short, .verdict = s.verdict, .at = s.landed_at, .goal = null, .goal_id = null });
        }
    }
}

fn listed(given: *const tickets.Plan, ticket: u32) bool {
    for (given.made) |m| if (m.ticket == ticket) return true;
    return false;
}

fn goalOf(given: *const tickets.Plan, ticket: u32) ?*const tickets.MadeGoal {
    for (given.made_by_goal) |project| for (project.goals) |*goal| for (goal.steps) |s| if (s.ticket == ticket) return goal;
    return null;
}

/// Whether a landed ticket is still to try: nobody has judged it and it is not installing.
fn toTry(given: *const tickets.Plan, t: Thing) bool {
    return tabs.verdictOf(t.verdict) == .to_try and !given.installing(t.ticket);
}

/// The verdict line a ticket is on: not tried yet, works, not right; none for one landed with no
/// check to try.
fn verdictLine(given: *const tickets.Plan, t: Thing) ?usize {
    return switch (tabs.verdictOf(t.verdict)) {
        .to_try => if (given.installing(t.ticket)) null else 0,
        .works => 1,
        .not_right => 2,
        else => null,
    };
}

/// The day line a ticket landed on, counted in UTC days from `epoch`: one with no time is earlier.
fn dayLine(epoch: i64, at: ?[]const u8) usize {
    const then = tickets.epochOf(at) orelse return 3;
    const ago = @divFloor(epoch, 86400) - @divFloor(then, 86400);
    return if (ago <= 0) 0 else if (ago == 1) 1 else if (ago < 7) 2 else 3;
}

const Group = struct { title: ?[]const u8, count: usize };

const Groups = struct {
    items: [making.max_lines]Group = undefined,
    n: usize = 0,
    given: *const tickets.Plan,
    scope: making.Scope,

    fn see(g: *Groups, t: Thing) void {
        if (!toTry(g.given, t) or !g.scope.has(t.repo)) return;
        if (g.scope.find.len > 0 and !tickets.holds(g.scope.find, t.ticket, t.short, t.repo orelse "")) return;
        for (g.items[0..g.n]) |*group| if (sameGoal(group.title, t.goal)) {
            group.count += 1;
            return;
        };
        if (g.n == g.items.len) return;
        g.items[g.n] = .{ .title = t.goal, .count = 1 };
        g.n += 1;
    }
};

fn sameGoal(a: ?[]const u8, c: ?[]const u8) bool {
    return if (a) |x| (if (c) |y| std.mem.eql(u8, x, y) else false) else c == null;
}

/// The goals that hold a ticket still to try, one per name, the most first and those in none last.
fn untriedGroups(given: *const tickets.Plan, scope: making.Scope, out: *Groups) void {
    out.* = .{ .given = given, .scope = scope };
    each(given, out, Groups.see);
    std.sort.insertion(Group, out.items[0..out.n], {}, moreFirst);
}

fn moreFirst(_: void, a: Group, c: Group) bool {
    if ((a.title == null) != (c.title == null)) return a.title != null;
    return a.count > c.count;
}

/// The lines of `panel`, each with how many tickets it holds.
pub fn lines(b: *const tickets.Board, scope: making.Scope, panel: making.Panel, out: *making.Lines) void {
    out.n = 0;
    const given = b.plan() orelse return;
    var found: making.Found = undefined;
    switch (panel) {
        .verdicts => for (verdict_labels, 0..) |label, i| out.add(.{ .label = label, .count = countOf(b, scope, panel, i, &found) }),
        .days => for (day_labels, 0..) |label, i| out.add(.{ .label = label, .count = countOf(b, scope, panel, i, &found) }),
        .untried => {
            var groups: Groups = undefined;
            untriedGroups(given, scope, &groups);
            for (groups.items[0..groups.n]) |g| out.add(.{ .label = g.title orelse "no goal", .count = g.count });
        },
        else => {},
    }
}

fn countOf(b: *const tickets.Board, scope: making.Scope, panel: making.Panel, line: usize, found: *making.Found) usize {
    found.n = 0;
    found.total = 0;
    found.used = 0;
    collect(b, scope, panel, line, found);
    return found.total;
}

const Pick = struct {
    given: *const tickets.Plan,
    scope: making.Scope,
    panel: making.Panel,
    line: usize,
    goal: ?[]const u8 = null,
    out: *making.Found,

    fn see(p: *Pick, t: Thing) void {
        if (!p.scope.has(t.repo)) return;
        const on = switch (p.panel) {
            .verdicts => verdictLine(p.given, t) == p.line,
            .days => dayLine(p.scope.epoch, t.at) == p.line,
            else => toTry(p.given, t) and sameGoal(p.goal, t.goal),
        };
        if (!on) return;
        const at = p.out.n;
        p.out.add(t.ticket, t.repo, t.short, "", .{});
        if (p.out.n == at) return;
        p.out.items[at].group = t.goal_id orelse no_goal;
        p.out.items[at].landed_at = tickets.epochOf(t.at) orelse 0;
    }
};

const Latest = struct { group: u32, at: i64 };

/// The newest landing of each group among the entries sorted.
const ByLanding = struct {
    latest: []const Latest,

    fn of(ctx: ByLanding, group: u32) i64 {
        for (ctx.latest) |l| if (l.group == group) return l.at;
        return 0;
    }

    fn before(ctx: ByLanding, a: making.Entry, c: making.Entry) bool {
        const la = ctx.of(a.group);
        const lc = ctx.of(c.group);
        if (la != lc) return la > lc;
        if (a.group != c.group) return a.group < c.group;
        if (a.landed_at != c.landed_at) return a.landed_at > c.landed_at;
        return a.ticket > c.ticket;
    }
};

/// Newest landing first, each goal's tickets together where its newest one landed.
fn byLanding(entries: []making.Entry) void {
    var latest: [sheets.max_rows]Latest = undefined;
    var n: usize = 0;
    for (entries) |e| {
        const seen = for (latest[0..n]) |*l| {
            if (l.group == e.group) break l;
        } else null;
        if (seen) |l| l.at = @max(l.at, e.landed_at) else {
            latest[n] = .{ .group = e.group, .at = e.landed_at };
            n += 1;
        }
    }
    std.sort.block(making.Entry, entries, ByLanding{ .latest = latest[0..n] }, ByLanding.before);
}

/// The tickets line `line` of `panel` counts, under their goals: newest landing first, a goal
/// where its newest ticket landed.
pub fn collect(b: *const tickets.Board, scope: making.Scope, panel: making.Panel, line: usize, out: *making.Found) void {
    const given = b.plan() orelse return;
    const from = out.n;
    defer byLanding(out.items[from..out.n]);
    out.find = scope.find;
    var pick: Pick = .{ .given = given, .scope = scope, .panel = panel, .line = line, .out = out };
    if (panel == .untried) {
        var groups: Groups = undefined;
        untriedGroups(given, scope, &groups);
        if (line >= groups.n) return;
        pick.goal = groups.items[line].title;
    }
    each(given, &pick, Pick.see);
}

/// How the tickets of one goal in Made's list were tried.
pub const Tally = struct { landed: usize = 0, works: usize = 0, not_right: usize = 0, to_try: usize = 0 };

/// The tally of group `group` of `found`.
pub fn tally(given: *const tickets.Plan, found: *const making.Found, group: u32) Tally {
    var t: Tally = .{};
    for (found.slice()) |e| if (e.group == group) {
        t.landed += 1;
        const thing = given.madeOf(e.ticket) orelse continue;
        switch (tabs.verdictOf(thing.verdict)) {
            .works => t.works += 1,
            .not_right => t.not_right += 1,
            .to_try => t.to_try += 1,
            else => {},
        }
    };
    return t;
}

/// A goal's second row in Made: "4 landed · 2 work · 2 not tried", a verdict none has left out.
pub fn tallyWords(t: Tally, buf: []u8) []const u8 {
    var w: std.Io.Writer = .fixed(buf);
    w.print("{d} landed", .{t.landed}) catch {};
    if (t.works > 0) w.print(" \u{b7} {d} {s}", .{ t.works, if (t.works == 1) "works" else "work" }) catch {};
    if (t.not_right > 0) w.print(" \u{b7} {d} not right", .{t.not_right}) catch {};
    if (t.to_try > 0) w.print(" \u{b7} {d} not tried", .{t.to_try}) catch {};
    return w.buffered();
}

const fixture =
    \\{"tickets":[],"plan":{"now":[],"next":[],"goals":[],"ideas":[],
    \\ "made":[
    \\  {"ticket":1,"repo":"arena","short":"fresh","verdict":"untried","at":"2026-12-03T10:00:00Z"},
    \\  {"ticket":2,"repo":"babylon","short":"good","verdict":"works","at":"2026-12-02T10:00:00Z"},
    \\  {"ticket":3,"repo":"arena","short":"bad","verdict":"not_right","at":"2026-11-20T10:00:00Z"}],
    \\ "made_by_goal":[
    \\  {"project":"P","goals":[{"id":5,"title":"loose ends","total":3,"done":2,"steps":[
    \\    {"ticket":1,"repo":"arena","short":"fresh","verdict":"untried"},
    \\    {"ticket":4,"repo":"arena","short":"four","verdict":"not_tried","landed_at":"2026-11-29T10:00:00Z"}]}],
    \\   "alone":[{"ticket":6,"repo":"arena","short":"six","verdict":"not_tried"}]},
    \\  {"project":"Q","goals":[{"id":8,"title":"loose ends","total":1,"done":1,"steps":[
    \\    {"ticket":7,"repo":"babylon","short":"seven","verdict":"not_tried","landed_at":"2026-12-03T09:00:00Z"}]}],"alone":[]}]}}
;

fn ticketsOf(b: *const tickets.Board, scope: making.Scope, panel: making.Panel, line: usize, buf: []u32) []const u32 {
    var found: making.Found = undefined;
    found.n = 0;
    found.total = 0;
    found.used = 0;
    collect(b, scope, panel, line, &found);
    for (found.slice(), 0..) |e, i| buf[i] = e.ticket;
    return buf[0..found.n];
}

test "verdicts count what landed by the human's word, and goals of one name are one line, those in none last" {
    var b = try tickets.Board.parse(std.testing.allocator, fixture);
    defer b.deinit();
    var ls: making.Lines = undefined;
    var buf: [16]u32 = undefined;
    lines(&b, .{}, .verdicts, &ls);
    try std.testing.expectEqual(@as(usize, 3), ls.n);
    // #1, #4, #6, #7 are not tried; #1 is in `made` and in a goal and counts once
    try std.testing.expectEqual(@as(usize, 4), ls.items[0].count);
    try std.testing.expectEqual(@as(usize, 1), ls.items[1].count);
    try std.testing.expectEqual(@as(usize, 1), ls.items[2].count);
    lines(&b, .{}, .untried, &ls);
    try std.testing.expectEqual(@as(usize, 2), ls.n);
    try std.testing.expectEqualStrings("loose ends", ls.items[0].label);
    try std.testing.expectEqual(@as(usize, 3), ls.items[0].count);
    try std.testing.expectEqualStrings("no goal", ls.items[1].label);
    try std.testing.expectEqualSlices(u32, &.{ 1, 4, 7 }, ticketsOf(&b, .{}, .untried, 0, &buf));
    try std.testing.expectEqualSlices(u32, &.{6}, ticketsOf(&b, .{}, .untried, 1, &buf));
}

test "a ticket lands under today, yesterday, this week or earlier by its UTC day, and one with no time is earlier" {
    var b = try tickets.Board.parse(std.testing.allocator, fixture);
    defer b.deinit();
    var buf: [16]u32 = undefined;
    const scope: making.Scope = .{ .epoch = tickets.epochOf("2026-12-03T12:00:00Z").? };
    try std.testing.expectEqualSlices(u32, &.{ 1, 7 }, ticketsOf(&b, scope, .days, 0, &buf));
    try std.testing.expectEqualSlices(u32, &.{2}, ticketsOf(&b, scope, .days, 1, &buf));
    try std.testing.expectEqualSlices(u32, &.{4}, ticketsOf(&b, scope, .days, 2, &buf));
    try std.testing.expectEqualSlices(u32, &.{ 3, 6 }, ticketsOf(&b, scope, .days, 3, &buf));
}

test "a list is under its goals, a goal where its newest ticket landed, each newest first, and none under no goal" {
    var b = try tickets.Board.parse(std.testing.allocator, fixture);
    defer b.deinit();
    var found: making.Found = .{};
    collect(&b, .{}, .verdicts, 0, &found);
    // #1 (goal 5, 12-03 10:00) and #4 (goal 5, 11-29), #7 (goal 8, 12-03 09:00), #6 in none with no time
    const want = [_]struct { u32, u32 }{ .{ 1, 5 }, .{ 4, 5 }, .{ 7, 8 }, .{ 6, no_goal } };
    try std.testing.expectEqual(want.len, found.n);
    for (want, found.slice()) |w, e| {
        try std.testing.expectEqual(w[0], e.ticket);
        try std.testing.expectEqual(w[1], e.group);
    }
    var buf: [64]u8 = undefined;
    try std.testing.expectEqualStrings("2 landed \u{b7} 2 not tried", tallyWords(tally(b.plan().?, &found, 5), &buf));
}

test "the repos narrow every line" {
    var b = try tickets.Board.parse(std.testing.allocator, fixture);
    defer b.deinit();
    var ls: making.Lines = undefined;
    lines(&b, .{ .repos = &.{"babylon"} }, .verdicts, &ls);
    try std.testing.expectEqual(@as(usize, 1), ls.items[0].count);
    try std.testing.expectEqual(@as(usize, 1), ls.items[1].count);
    try std.testing.expectEqual(@as(usize, 0), ls.items[2].count);
}
