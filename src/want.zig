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
                out.add(.{ .label = goal.name(), .count = countOf(b, scope, panel, at, &found), .epic = goal.epic, .loose = making.isLoose(b, goal) });
            }
            const rest = countOf(b, scope, panel, n + 1, &found);
            if (rest > 0) out.add(.{ .label = "no goal", .count = rest });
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

/// The goals, by their place in the plan with a repo's loose ends after the others, that hold a
/// backlog ticket in scope; the line after them is for the backlog tickets in none.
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
    var sorted: [making.max_lines]usize = undefined;
    var kept: usize = 0;
    for ([_]bool{ false, true }) |loose| for (out[0..n]) |gi| {
        if (making.isLoose(b, given.goals[gi]) != loose) continue;
        sorted[kept] = gi;
        kept += 1;
    };
    @memcpy(out[0..n], sorted[0..n]);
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
            for (given.next, 1..) |item, place| {
                if (inNow(given, item.ticket) or !scope.has(item.repo)) continue;
                out.add(item.ticket, item.repo, item.name(), "next {d}", .{place});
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
        .waits => {
            var links: [tree_max]Link = undefined;
            var n: usize = 0;
            var extra: usize = 0;
            if (line == 0) {
                for (given.next) |item| {
                    if (inNow(given, item.ticket) or !scope.has(item.repo) or making.whyOf(item) != 1) continue;
                    if (!tickets.holds(scope.find, item.ticket, item.name(), item.repo orelse "")) continue;
                    const link: Link = .{ .ticket = item.ticket, .repo = item.repo, .name = item.name(), .on = if (item.held) |held| held.by orelse waitTicket(item) else waitTicket(item) };
                    if (n == links.len) extra += 1 else {
                        links[n] = link;
                        n += 1;
                    }
                }
            } else for (b.cards()) |*card| {
                if (card.status != .todo or card.isEpic() or card.blocked_by.len == 0) continue;
                if (!scope.has(card.repo) or inNow(given, card.id) or inNext(given, card.id)) continue;
                if (!tickets.holds(scope.find, card.id, card.name(), card.repo orelse "")) continue;
                const link: Link = .{ .ticket = card.id, .repo = card.repo, .name = card.name(), .on = card.blocked_by[0] };
                if (n == links.len) extra += 1 else {
                    links[n] = link;
                    n += 1;
                }
            }
            waitTree(links[0..n], out);
            out.total += extra;
        },
        else => {},
    }
}

/// As many as the list has room for: what is past it is counted, not drawn.
const tree_max = sheets.max_rows;

const Link = struct { ticket: u32, repo: ?[]const u8, name: []const u8, on: ?u32, done: bool = false };

/// The waiting tickets as chains: a ticket that waits on nothing listed first, those waiting on it
/// under it, indented by how far down the chain they are. Whatever a cycle leaves is added flat.
fn waitTree(links: []Link, out: *making.Found) void {
    for (links) |*root| {
        const on = root.on orelse {
            addLink(out, root, 0);
            root.done = true;
            walk(links, out, root.ticket, 1);
            continue;
        };
        if (!listed(links, on)) {
            addLink(out, root, 0);
            root.done = true;
            walk(links, out, root.ticket, 1);
        }
    }
    for (links) |*rest| if (!rest.done) addLink(out, rest, 0);
}

fn listed(links: []const Link, ticket: u32) bool {
    for (links) |l| if (l.ticket == ticket) return true;
    return false;
}

fn walk(links: []Link, out: *making.Found, parent: u32, depth: usize) void {
    for (links) |*l| {
        if (l.done or l.on == null or l.on.? != parent) continue;
        addLink(out, l, depth);
        l.done = true;
        walk(links, out, l.ticket, depth + 1);
    }
}

fn addLink(out: *making.Found, l: *const Link, depth: usize) void {
    const before = out.n;
    if (l.on) |t| out.add(l.ticket, l.repo, l.name, "waits on #{d}", .{t}) else out.add(l.ticket, l.repo, l.name, "waits on a ticket", .{});
    if (out.n > before) out.items[before].depth = @intCast(@min(depth, 8));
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
    for (making.want_panels[1..]) |panel| {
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

test "waits on lists a chain as a tree: what waits on nothing listed first, its dependents under it" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\ {"id":11,"repo":"arena","title":"Leaf","status":"todo","blocked_by":[12]},
        \\ {"id":12,"repo":"arena","title":"Middle","status":"todo","blocked_by":[99]},
        \\ {"id":13,"repo":"babylon","title":"Other chain","status":"todo","blocked_by":[98]},
        \\ {"id":14,"repo":"babylon","title":"Sibling","status":"todo","blocked_by":[12]}],
        \\"plan":{"now":[],"next":[],"goals":[],"ideas":[]}}
    );
    defer b.deinit();
    var found: making.Found = .{};
    making.collect(&b, .{}, 0, .waits, 1, &found);
    try std.testing.expectEqual(@as(usize, 4), found.total);
    try std.testing.expectEqual(@as(u32, 12), found.items[0].ticket);
    try std.testing.expectEqual(@as(u32, 11), found.items[1].ticket);
    try std.testing.expectEqual(@as(u8, 0), found.items[0].depth);
    try std.testing.expectEqual(@as(u8, 1), found.items[1].depth);
    try std.testing.expectEqual(@as(u32, 14), found.items[2].ticket);
    try std.testing.expectEqual(@as(u32, 13), found.items[3].ticket);
    try std.testing.expectEqualStrings("waits on #98", found.items[3].why);
}

test "waits on of next reads each item's wait, and a cycle is listed flat" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],
        \\"plan":{"now":[],"next":[
        \\ {"ticket":1,"repo":"arena","title":"A","why":"waits","waits_on":[{"ticket":2}]},
        \\ {"ticket":2,"repo":"arena","title":"B","why":"waits","waits_on":[{"ticket":1}]},
        \\ {"ticket":3,"repo":"arena","title":"C","why":"waits","waits_on":[{"ticket":1}]}],"goals":[],"ideas":[]}}
    );
    defer b.deinit();
    var found: making.Found = .{};
    making.collect(&b, .{}, 0, .waits, 0, &found);
    try std.testing.expectEqual(@as(usize, 3), found.total);
    try std.testing.expectEqual(@as(u32, 3), found.items[2].ticket);
    try std.testing.expectEqual(@as(u8, 0), found.items[2].depth);
    try std.testing.expectEqual(@as(u32, 1), found.items[0].ticket);
    try std.testing.expectEqual(@as(u8, 0), found.items[0].depth);
    try std.testing.expectEqual(@as(u32, 2), found.items[1].ticket);
    try std.testing.expectEqual(@as(u8, 0), found.items[1].depth);
}

test "waits on with a find typed counts and lists the matches only, one past the room the list has too" {
    var json: std.ArrayList(u8) = .empty;
    defer json.deinit(std.testing.allocator);
    try json.appendSlice(std.testing.allocator, "{\"tickets\":[");
    for (0..tree_max + 5) |i| {
        if (i > 0) try json.append(std.testing.allocator, ',');
        const title: []const u8 = if (i == tree_max + 2) "Zed late" else "T";
        try json.print(std.testing.allocator, "{{\"id\":{d},\"repo\":\"arena\",\"title\":\"{s}\",\"status\":\"todo\",\"blocked_by\":[1]}}", .{ i + 10, title });
    }
    try json.appendSlice(std.testing.allocator, "],\"plan\":{\"now\":[],\"next\":[],\"goals\":[],\"ideas\":[]}}");
    var b = try tickets.Board.parse(std.testing.allocator, json.items);
    defer b.deinit();
    var found: making.Found = .{};
    making.collect(&b, .{ .find = "zed" }, 0, .waits, 1, &found);
    try std.testing.expectEqual(@as(usize, 1), found.total);
    try std.testing.expectEqual(@as(u32, tree_max + 2 + 10), found.items[0].ticket);
}

test "waits on counts every waiting ticket past the room the list has" {
    var json: std.ArrayList(u8) = .empty;
    defer json.deinit(std.testing.allocator);
    try json.appendSlice(std.testing.allocator, "{\"tickets\":[");
    for (0..tree_max + 5) |i| {
        if (i > 0) try json.append(std.testing.allocator, ',');
        try json.print(std.testing.allocator, "{{\"id\":{d},\"repo\":\"arena\",\"title\":\"T\",\"status\":\"todo\",\"blocked_by\":[1]}}", .{i + 10});
    }
    try json.appendSlice(std.testing.allocator, "],\"plan\":{\"now\":[],\"next\":[],\"goals\":[],\"ideas\":[]}}");
    var b = try tickets.Board.parse(std.testing.allocator, json.items);
    defer b.deinit();
    var found: making.Found = .{};
    making.collect(&b, .{}, 0, .waits, 1, &found);
    try std.testing.expectEqual(tree_max + 5, found.total);
    try std.testing.expectEqual(tree_max, found.n);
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

test "backlog: a repo's loose ends is a bucket after the goals, and no goal is a line only when it holds tickets" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\ {"id":8,"repo":"arena","kind":"epic","loose":true,"status":"doing","title":"arena loose ends"},
        \\ {"id":9,"repo":"arena","kind":"epic","status":"doing","title":"Ship"}],
        \\"backlog":[
        \\ {"id":20,"repo":"arena","title":"One-off","status":"backlog","epic_id":8},
        \\ {"id":21,"repo":"arena","title":"Stepped","status":"backlog","epic_id":9}],
        \\"plan":{"now":[],"next":[],
        \\ "goals":[{"epic":8,"title":"arena loose ends","total":1,"landed":0,"steps":[{"ticket":20,"state":"backlog"}]},
        \\ {"epic":9,"title":"Ship","total":1,"landed":0,"steps":[{"ticket":21,"state":"backlog"}]}],
        \\ "ideas":[]}}
    );
    defer b.deinit();
    var ls: making.Lines = undefined;
    lines(&b, .{}, .backlog, &ls);
    try std.testing.expectEqual(@as(usize, 3), ls.n);
    try std.testing.expectEqualStrings("Ship", ls.items[1].label);
    try std.testing.expect(!ls.items[1].loose);
    try std.testing.expectEqualStrings("arena loose ends", ls.items[2].label);
    try std.testing.expect(ls.items[2].loose);
    var found: making.Found = .{};
    collect(&b, .{}, .backlog, 2, &found);
    try std.testing.expectEqual(@as(u32, 20), found.items[0].ticket);
}
