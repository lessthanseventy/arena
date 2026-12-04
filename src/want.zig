//! Want's panels: what is planned and has not started, by state. Each is a few lines and each
//! line holds tickets, as Making's do, so Making's widget draws them. Everything is read off the
//! board babylon gave; `scope` is the repos the panels are narrowed to.
const std = @import("std");
const tickets = @import("board.zig");
const making = @import("making.zig");
const sheets = @import("plan.zig");

const idea_labels = [_][]const u8{ "idea", "planning", "draft" };
const start_labels = [_][]const u8{ "next, in order", "todo, not next" };
const wait_labels = [_][]const u8{ "next, waiting", "todo, waiting" };

/// The lines of `panel`, each with how many tickets it holds.
pub fn lines(b: *const tickets.Board, scope: making.Scope, panel: making.Panel, out: *making.Lines) void {
    out.n = 0;
    const given = b.plan() orelse return;
    var found: making.Found = undefined;
    switch (panel) {
        .ideas => for (idea_labels, 0..) |label, i| out.add(.{ .label = label, .count = countOf(b, scope, panel, i, &found) }),
        .will_start => for (start_labels, 0..) |label, i| out.add(.{ .label = label, .count = countOf(b, scope, panel, i, &found) }),
        .parked => out.add(.{ .label = "parked", .count = countOf(b, scope, panel, 0, &found) }),
        .waits => for (wait_labels, 0..) |label, i| out.add(.{ .label = label, .count = countOf(b, scope, panel, i, &found) }),
        .backlog => {
            var which: [making.max_lines]usize = undefined;
            const n = backlogGoals(b, scope, &which);
            out.add(.{ .label = "everything", .count = countOf(b, scope, panel, 0, &found) });
            for (which[0..n], 1..) |gi, at| {
                const goal = given.goals[gi];
                out.add(.{ .label = goal.name(), .count = countOf(b, scope, panel, at, &found), .epic = goal.epic });
            }
            out.add(.{ .label = "no goal", .count = countOf(b, scope, panel, n + 1, &found) });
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

fn inNow(given: *const tickets.Plan, ticket: u32) bool {
    for (given.now) |item| if (item.ticket == ticket) return true;
    return false;
}

fn inNext(given: *const tickets.Plan, ticket: u32) bool {
    for (given.next) |item| if (item.ticket == ticket) return true;
    return false;
}

/// The place in `plan.goals` of the goal with epic `epic`.
fn goalOf(given: *const tickets.Plan, epic: ?u32) ?usize {
    const id = epic orelse return null;
    for (given.goals, 0..) |goal, i| if (goal.epic == id) return i;
    return null;
}

/// The goals, by their place in the plan, that hold a backlog ticket in scope; the line after
/// them is for the backlog tickets in none.
fn backlogGoals(b: *const tickets.Board, scope: making.Scope, out: *[making.max_lines]usize) usize {
    const given = b.plan() orelse return 0;
    var n: usize = 0;
    for (b.backlog()) |*card| {
        if (card.isEpic() or !scope.has(card.repo)) continue;
        const gi = goalOf(given, card.epic_id) orelse continue;
        if (n == out.len or std.mem.indexOfScalar(usize, out[0..n], gi) != null) continue;
        out[n] = gi;
        n += 1;
    }
    std.mem.sort(usize, out[0..n], {}, std.sort.asc(usize));
    return n;
}

/// The tickets line `line` of `panel` counts.
pub fn collect(b: *const tickets.Board, scope: making.Scope, panel: making.Panel, line: usize, out: *making.Found) void {
    const given = b.plan() orelse return;
    out.find = scope.find;
    switch (panel) {
        .ideas => for (given.ideas) |idea| {
            if (@backingInt(sheets.Sheet.ideaState(idea)) != line) continue;
            out.add(idea.epic, null, idea.name(), "{s}", .{idea_labels[line]});
        },
        .will_start => if (line == 0) {
            const line_at: ?u32 = if (b.autoState()) |a| if (a.stop_after) |s| s.ticket else null else null;
            var past = false;
            for (given.next, 1..) |item, place| {
                const past_here = past;
                past = past or (line_at != null and line_at.? == item.ticket);
                if (inNow(given, item.ticket) or !scope.has(item.repo)) continue;
                const pin: []const u8 = if (item.pinned()) " \u{b7} pinned" else "";
                const stop: []const u8 = if (past_here) " \u{b7} past the line" else if (past) " \u{b7} auto stops after" else "";
                out.add(item.ticket, item.repo, item.name(), "next {d}{s}{s}", .{ place, pin, stop });
                if (out.n > 0 and out.items[out.n - 1].ticket == item.ticket) out.items[out.n - 1].order = @intCast(place);
            }
        } else for (b.cards()) |*card| {
            if (card.status != .todo or card.isEpic() or card.parked != null or card.blocked_by.len > 0) continue;
            if (!scope.has(card.repo) or inNow(given, card.id) or inNext(given, card.id)) continue;
            out.add(card.id, card.repo, card.name(), "", .{});
        },
        .parked => for (b.cards()) |*card| {
            if (card.parked == null or card.isEpic() or !scope.has(card.repo)) continue;
            out.add(card.id, card.repo, card.name(), "parked: {s}", .{card.parked.?.why});
        },
        .backlog => {
            var which: [making.max_lines]usize = undefined;
            const n = backlogGoals(b, scope, &which);
            for (b.backlog()) |*card| {
                if (card.isEpic() or !scope.has(card.repo)) continue;
                const at: usize = if (goalOf(given, card.epic_id)) |g| (std.mem.indexOfScalar(usize, which[0..n], g) orelse continue) + 1 else n + 1;
                if (line != 0 and line != at) continue;
                out.add(card.id, card.repo, card.name(), "", .{});
            }
        },
        .waits => if (line == 0) {
            for (given.next) |item| {
                if (inNow(given, item.ticket) or !scope.has(item.repo) or making.whyOf(item) != 1) continue;
                const on: ?u32 = if (item.held) |held| held.by orelse waitTicket(item) else waitTicket(item);
                if (on) |t| out.add(item.ticket, item.repo, item.name(), "waits on #{d}", .{t}) else out.add(item.ticket, item.repo, item.name(), "waits on a ticket", .{});
            }
        } else for (b.cards()) |*card| {
            if (card.status != .todo or card.isEpic() or card.blocked_by.len == 0) continue;
            if (!scope.has(card.repo) or inNow(given, card.id) or inNext(given, card.id)) continue;
            out.add(card.id, card.repo, card.name(), "waits on #{d}", .{card.blocked_by[0]});
        },
        else => {},
    }
}

fn waitTicket(item: tickets.Next) ?u32 {
    return if (tickets.Wait.first(item.waits_on)) |on| on.ticket else null;
}

const fixture =
    \\{"tickets":[
    \\ {"id":10,"repo":"arena","title":"Loose todo","status":"todo"},
    \\ {"id":11,"repo":"arena","title":"Blocked todo","status":"todo","blocked_by":[10]},
    \\ {"id":12,"repo":"babylon","title":"Parked one","status":"todo","parked":{"why":"needs the human"}}],
    \\"backlog":[
    \\ {"id":20,"repo":"arena","title":"In goal","status":"backlog","epic_id":9},
    \\ {"id":21,"repo":"babylon","title":"In none","status":"backlog"}],
    \\"plan":{"now":[],"next":[
    \\ {"ticket":3,"repo":"arena","title":"Second","waits_on":[]},
    \\ {"ticket":2,"repo":"babylon","title":"First","held":{"why":"blocked","by":3}}],
    \\ "goals":[{"epic":9,"title":"Ship","total":1,"landed":0,"steps":[{"ticket":20,"state":"backlog"}]}],
    \\ "ideas":[{"epic":30,"title":"An idea","state":"planning"}]}}
;

test "each line holds as many tickets as it counts, and will start keeps the order next has" {
    var b = try tickets.Board.parse(std.testing.allocator, fixture);
    defer b.deinit();
    var ls: making.Lines = undefined;
    var found: making.Found = undefined;
    for (making.want_panels) |panel| {
        lines(&b, .{}, panel, &ls);
        try std.testing.expect(ls.n > 0);
        for (ls.slice(), 0..) |line, i| {
            found = .{};
            making.collect(&b, .{}, 0, panel, i, &found);
            try std.testing.expectEqual(line.count, found.total);
        }
    }
    found = .{};
    making.collect(&b, .{}, 0, .will_start, 0, &found);
    try std.testing.expectEqual(@as(u32, 3), found.items[0].ticket);
    try std.testing.expectEqual(@as(u32, 2), found.items[1].ticket);
    found = .{};
    making.collect(&b, .{}, 0, .will_start, 1, &found);
    try std.testing.expectEqual(@as(usize, 1), found.total);
    try std.testing.expectEqual(@as(u32, 10), found.items[0].ticket);
}

test "will start marks a human-placed row, the row the stop line sits after, and the rows past it" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"auto":{"on":true,"stop_after":{"ticket":2,"to_go":2}},
        \\"plan":{"now":[],"next":[
        \\ {"ticket":1,"repo":"arena","title":"A","set_by":"human"},
        \\ {"ticket":2,"repo":"arena","title":"B"},
        \\ {"ticket":3,"repo":"arena","title":"C"}],"goals":[],"ideas":[]}}
    );
    defer b.deinit();
    var found: making.Found = .{};
    making.collect(&b, .{}, 0, .will_start, 0, &found);
    try std.testing.expectEqualStrings("next 1 \u{b7} pinned", found.items[0].why);
    try std.testing.expectEqualStrings("next 2 \u{b7} auto stops after", found.items[1].why);
    try std.testing.expectEqualStrings("next 3 \u{b7} past the line", found.items[2].why);
}

test "backlog lines are the goals that hold some, then the rest" {
    var b = try tickets.Board.parse(std.testing.allocator, fixture);
    defer b.deinit();
    var ls: making.Lines = undefined;
    lines(&b, .{}, .backlog, &ls);
    try std.testing.expectEqual(@as(usize, 3), ls.n);
    try std.testing.expectEqualStrings("Ship", ls.items[1].label);
    try std.testing.expectEqual(@as(usize, 1), ls.items[1].count);
    try std.testing.expectEqual(@as(usize, 1), ls.items[2].count);
    lines(&b, .{ .repos = &.{"babylon"} }, .backlog, &ls);
    try std.testing.expectEqual(@as(usize, 1), ls.items[0].count);
}

test "parked says why, waits names what a ticket waits on" {
    var b = try tickets.Board.parse(std.testing.allocator, fixture);
    defer b.deinit();
    var found: making.Found = .{};
    making.collect(&b, .{}, 0, .parked, 0, &found);
    try std.testing.expectEqualStrings("parked: needs the human", found.items[0].why);
    found = .{};
    making.collect(&b, .{}, 0, .waits, 0, &found);
    try std.testing.expectEqualStrings("waits on #3", found.items[0].why);
    found = .{};
    making.collect(&b, .{}, 0, .waits, 1, &found);
    try std.testing.expectEqualStrings("waits on #10", found.items[0].why);
}
