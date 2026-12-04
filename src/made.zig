//! Made's panels: what landed, by the human's verdict, by goal for what is not tried yet, and by
//! the day it landed. Each line holds tickets and the widget of Making draws them. Goals of one
//! name are one line. Everything is read off the board babylon gave; `scope` narrows it.
const std = @import("std");
const tickets = @import("board.zig");
const making = @import("making.zig");
const tabs = @import("tabs.zig");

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
};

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
    for (given.made) |m| f(ctx, .{ .ticket = m.ticket, .repo = m.repo, .short = m.short, .verdict = m.verdict, .at = m.at, .goal = goalTitle(given, m.ticket) });
    for (given.made_by_goal) |project| {
        for (project.goals) |goal| for (goal.steps) |s| {
            if (!listed(given, s.ticket)) f(ctx, .{ .ticket = s.ticket, .repo = s.repo, .short = s.short, .verdict = s.verdict, .at = s.landed_at, .goal = goal.title });
        };
        for (project.alone) |s| {
            if (!listed(given, s.ticket)) f(ctx, .{ .ticket = s.ticket, .repo = s.repo, .short = s.short, .verdict = s.verdict, .at = s.landed_at, .goal = null });
        }
    }
}

fn listed(given: *const tickets.Plan, ticket: u32) bool {
    for (given.made) |m| if (m.ticket == ticket) return true;
    return false;
}

fn goalTitle(given: *const tickets.Plan, ticket: u32) ?[]const u8 {
    for (given.made_by_goal) |project| for (project.goals) |goal| for (goal.steps) |s| if (s.ticket == ticket) return goal.title;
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
        if (on) p.out.add(t.ticket, t.repo, t.short, "", .{});
    }
};

/// The tickets line `line` of `panel` counts, newest first as babylon lists them.
pub fn collect(b: *const tickets.Board, scope: making.Scope, panel: making.Panel, line: usize, out: *making.Found) void {
    const given = b.plan() orelse return;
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

test "the repos narrow every line" {
    var b = try tickets.Board.parse(std.testing.allocator, fixture);
    defer b.deinit();
    var ls: making.Lines = undefined;
    lines(&b, .{ .repos = &.{"babylon"} }, .verdicts, &ls);
    try std.testing.expectEqual(@as(usize, 1), ls.items[0].count);
    try std.testing.expectEqual(@as(usize, 1), ls.items[1].count);
    try std.testing.expectEqual(@as(usize, 0), ls.items[2].count);
}
