//! Doing's queues: who waits on whom for a shared file, each repo's gate train, and the machine's
//! load with what drives it. Each is said once, in a line, where the board says "waits #N" on rows.
const std = @import("std");
const tickets = @import("board.zig");

pub const max_members = 12;
pub const max_queues = 6;
const max_files = 96;
/// Fewest tickets that make a shared file a queue.
const min_queue = 3;

pub const Member = struct { ticket: u32, rank: u16, word: []const u8 };

pub const Kind = enum { file, gate };

pub const Queue = struct {
    kind: Kind,
    /// The file's path, or the gate's repo.
    name: []const u8,
    members: [max_members]Member = undefined,
    n: usize = 0,

    pub fn list(q: *const Queue) []const Member {
        return q.members[0..q.n];
    }
};

/// What the machine is doing: the 1-minute load, its cores, and the repos running a gate.
pub const Load = struct {
    busy: f32,
    cores: u32,

    /// Whether the machine is over its cores, which is when its load is worth a line.
    pub fn over(l: Load) bool {
        return l.busy > @as(f32, @floatFromInt(l.cores));
    }
};

/// `/proc/loadavg`'s text read as the 1-minute load.
pub fn parseLoad(text: []const u8, cores: u32) ?Load {
    var words = std.mem.tokenizeScalar(u8, text, ' ');
    const first = words.next() orelse return null;
    const busy = std.fmt.parseFloat(f32, first) catch return null;
    return .{ .busy = busy, .cores = cores };
}

/// A queue as one line: `src/app.zig  #1403 landing → #1361 building`, `gate arena  #5 landing →
/// #6 queued`; as much as fits `buf`.
pub fn say(buf: []u8, q: *const Queue) []const u8 {
    var at: usize = 0;
    const head = if (q.kind == .gate) "gate " else "";
    at += (std.fmt.bufPrint(buf[at..], "{s}{s} ", .{ head, q.name }) catch return buf[0..at]).len;
    for (q.list(), 0..) |m, i| {
        const arrow = if (i == 0) " " else " → ";
        at += (std.fmt.bufPrint(buf[at..], "{s}#{d} {s}", .{ arrow, m.ticket, m.word }) catch return buf[0..at]).len;
    }
    return buf[0..at];
}

/// The machine's load as one line: `load 46/20 · 2 gates: menard, arena`.
pub fn sayLoad(buf: []u8, l: Load, repos: []const []const u8) []const u8 {
    var at: usize = 0;
    at += (std.fmt.bufPrint(buf[at..], "load {d:.0}/{d}", .{ l.busy, l.cores }) catch return buf[0..at]).len;
    if (repos.len == 0) return buf[0..at];
    at += (std.fmt.bufPrint(buf[at..], " · {d} gate{s}:", .{ repos.len, if (repos.len == 1) "" else "s" }) catch return buf[0..at]).len;
    for (repos, 0..) |repo, i| {
        at += (std.fmt.bufPrint(buf[at..], "{s} {s}", .{ if (i == 0) "" else ",", repo }) catch return buf[0..at]).len;
    }
    return buf[0..at];
}

fn itemOf(given: *const tickets.Plan, ticket: u32) ?tickets.NowItem {
    for (given.now) |item| if (item.ticket == ticket) return item;
    return null;
}

fn eq(a: ?[]const u8, b: []const u8) bool {
    return std.mem.eql(u8, a orelse "", b);
}

/// How far along to main a ticket is, and the word for it: landing first, then the gate's other
/// stages, then building, then everything that waits.
fn standing(given: *const tickets.Plan, ticket: u32) struct { rank: u16, word: []const u8 } {
    const item = itemOf(given, ticket) orelse return .{ .rank = 600, .word = "waiting" };
    if (item.waiting_on != null) return .{ .rank = 500, .word = "waiting" };
    if (eq(item.stage, "failed")) return .{ .rank = 400, .word = "sent back" };
    if (eq(item.stage, "landing")) return .{ .rank = 0, .word = "landing" };
    if (eq(item.stage, "reviewing")) return .{ .rank = 100, .word = "reviewing" };
    if (eq(item.stage, "verifying")) return .{ .rank = 200, .word = "verifying" };
    if (eq(item.stage, "queued")) return .{ .rank = 250 + @as(u16, @intCast(@min(item.place orelse 0, 40))), .word = "queued" };
    if (std.mem.eql(u8, item.state, "building")) return .{ .rank = 300, .word = "building" };
    return .{ .rank = 550, .word = item.stage orelse item.state };
}

fn before(_: void, a: Member, b: Member) bool {
    if (a.rank != b.rank) return a.rank < b.rank;
    return a.ticket < b.ticket;
}

fn add(q: *Queue, given: *const tickets.Plan, ticket: u32) void {
    for (q.list()) |m| if (m.ticket == ticket) return;
    if (q.n == max_members) return;
    const at = standing(given, ticket);
    q.members[q.n] = .{ .ticket = ticket, .rank = at.rank, .word = at.word };
    q.n += 1;
}

fn sameSet(a: *const Queue, b: *const Queue) bool {
    if (a.n != b.n) return false;
    for (a.list()) |m| {
        for (b.list()) |o| {
            if (o.ticket == m.ticket) break;
        } else return false;
    }
    return true;
}

/// The queues on the board, in `out`: the files shared by three or more open tickets, most
/// tickets first, one per set of tickets, then each repo's gate train of two or more. `more` is
/// how many file queues did not fit.
pub fn find(given: *const tickets.Plan, b: *const tickets.Board, out: *[max_queues]Queue, more: *usize) []Queue {
    var files: [max_files][]const u8 = undefined;
    var nf: usize = 0;
    for (b.cards()) |card| for (card.overlaps) |o| for (o.files) |file| {
        if (nf < files.len and !hasName(files[0..nf], file)) {
            files[nf] = file;
            nf += 1;
        }
    };
    std.mem.sort([]const u8, files[0..nf], {}, struct {
        fn less(_: void, x: []const u8, y: []const u8) bool {
            return std.mem.lessThan(u8, x, y);
        }
    }.less);
    var found: [max_files]Queue = undefined;
    var n: usize = 0;
    for (files[0..nf]) |file| {
        var q: Queue = .{ .kind = .file, .name = file };
        for (b.cards()) |card| for (card.overlaps) |o| for (o.files) |f| {
            if (!std.mem.eql(u8, f, file)) continue;
            add(&q, given, card.id);
            add(&q, given, o.ticket);
        };
        if (q.n < min_queue) continue;
        if (n < found.len and !hasSet(found[0..n], &q)) {
            found[n] = q;
            n += 1;
        }
    }
    std.mem.sort(Queue, found[0..n], {}, struct {
        fn bigger(_: void, x: Queue, y: Queue) bool {
            return x.n > y.n;
        }
    }.bigger);
    var kept: usize = 0;
    const gates_room = 2;
    for (found[0..n]) |q| {
        if (kept == max_queues - gates_room) break;
        out[kept] = q;
        kept += 1;
    }
    more.* = n - kept;
    for (out[0..kept]) |*q| std.mem.sort(Member, q.members[0..q.n], {}, before);
    kept = gates(given, out, kept);
    return out[0..kept];
}

/// Each repo's gate train, appended to `out` from `at`: its tickets past building, in order.
fn gates(given: *const tickets.Plan, out: *[max_queues]Queue, at: usize) usize {
    var n = at;
    for (given.now) |first| {
        const repo = first.repo orelse continue;
        if (n == max_queues) break;
        if (!inGate(first)) continue;
        if (queued(out[at..n], repo)) continue;
        var q: Queue = .{ .kind = .gate, .name = repo };
        for (given.now) |item| if (inGate(item) and eq(item.repo, repo)) add(&q, given, item.ticket);
        if (q.n < 2) continue;
        std.mem.sort(Member, q.members[0..q.n], {}, before);
        out[n] = q;
        n += 1;
    }
    return n;
}

fn queued(qs: []const Queue, repo: []const u8) bool {
    for (qs) |q| if (std.mem.eql(u8, q.name, repo)) return true;
    return false;
}

fn hasName(names: []const []const u8, name: []const u8) bool {
    for (names) |n| if (std.mem.eql(u8, n, name)) return true;
    return false;
}

fn hasSet(qs: []const Queue, q: *const Queue) bool {
    for (qs) |had| if (sameSet(&had, q)) return true;
    return false;
}

fn inGate(item: tickets.NowItem) bool {
    const stage = item.stage orelse return false;
    for ([_][]const u8{ "landing", "reviewing", "verifying", "queued" }) |s| if (std.mem.eql(u8, stage, s)) return true;
    return false;
}

/// The repos running a gate (landing, reviewing or verifying; not just queued), in `out`, each once.
pub fn gateRepos(given: *const tickets.Plan, out: [][]const u8) [][]const u8 {
    var n: usize = 0;
    for (given.now) |item| {
        const repo = item.repo orelse continue;
        if (!inGate(item) or eq(item.stage, "queued")) continue;
        if (n == out.len) break;
        if (hasName(out[0..n], repo)) continue;
        out[n] = repo;
        n += 1;
    }
    return out[0..n];
}

test "a file three tickets share is a queue in landing order, each saying where it is" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"a","status":"doing","overlaps":[{"ticket":2,"kind":"file","files":["src/app.zig"]},{"ticket":3,"kind":"file","files":["src/app.zig"]}]},
        \\{"id":2,"repo":"arena","title":"b","status":"review","overlaps":[{"ticket":1,"kind":"file","files":["src/app.zig"]},{"ticket":3,"kind":"file","files":["src/app.zig"]}]},
        \\{"id":3,"repo":"arena","title":"c","status":"todo","overlaps":[{"ticket":1,"kind":"file","files":["src/app.zig","src/x.zig"]},{"ticket":2,"kind":"file","files":["src/app.zig"]}]}],
        \\"plan":{"now":[{"ticket":1,"repo":"arena","state":"building"},{"ticket":2,"repo":"arena","state":"landing","stage":"verifying"}]}}
    );
    defer b.deinit();
    var out: [max_queues]Queue = undefined;
    var more: usize = 0;
    const qs = find(b.plan().?, &b, &out, &more);
    try std.testing.expectEqual(@as(usize, 1), qs.len);
    try std.testing.expectEqualStrings("src/app.zig", qs[0].name);
    const got = qs[0].list();
    try std.testing.expectEqual(@as(u32, 2), got[0].ticket);
    try std.testing.expectEqualStrings("verifying", got[0].word);
    try std.testing.expectEqual(@as(u32, 1), got[1].ticket);
    try std.testing.expectEqualStrings("building", got[1].word);
    try std.testing.expectEqual(@as(u32, 3), got[2].ticket);
    try std.testing.expectEqualStrings("waiting", got[2].word);
}

test "two tickets sharing a file are no queue, and a repo's gate with two tickets is a train" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"a","status":"review","overlaps":[{"ticket":2,"kind":"file","files":["src/a.zig"]}]},
        \\{"id":2,"repo":"arena","title":"b","status":"review","overlaps":[{"ticket":1,"kind":"file","files":["src/a.zig"]}]}],
        \\"plan":{"now":[{"ticket":1,"repo":"arena","state":"landing","stage":"queued","place":2},{"ticket":2,"repo":"arena","state":"landing","stage":"landing"}]}}
    );
    defer b.deinit();
    var out: [max_queues]Queue = undefined;
    var more: usize = 0;
    const qs = find(b.plan().?, &b, &out, &more);
    try std.testing.expectEqual(@as(usize, 1), qs.len);
    try std.testing.expectEqual(Kind.gate, qs[0].kind);
    try std.testing.expectEqualStrings("arena", qs[0].name);
    try std.testing.expectEqual(@as(u32, 2), qs[0].list()[0].ticket);
    try std.testing.expectEqualStrings("queued", qs[0].list()[1].word);
}

test "a queue is a line of its tickets in order, and the load names the gates" {
    var q: Queue = .{ .kind = .file, .name = "src/app.zig" };
    q.members[0] = .{ .ticket = 1403, .rank = 0, .word = "landing" };
    q.members[1] = .{ .ticket = 1361, .rank = 300, .word = "building" };
    q.n = 2;
    var buf: [128]u8 = undefined;
    try std.testing.expectEqualStrings("src/app.zig  #1403 landing → #1361 building", say(&buf, &q));
    q.kind = .gate;
    q.name = "arena";
    try std.testing.expectEqualStrings("gate arena  #1403 landing → #1361 building", say(&buf, &q));
    try std.testing.expectEqualStrings("load 46/20 · 2 gates: menard, arena", sayLoad(&buf, .{ .busy = 46.1, .cores = 20 }, &.{ "menard", "arena" }));
    try std.testing.expectEqualStrings("load 46/20", sayLoad(&buf, .{ .busy = 46.1, .cores = 20 }, &.{}));
}

test "a repo whose gate is reviewing is running a gate, one only queued is not" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"now":[{"ticket":1,"repo":"arena","stage":"reviewing"},{"ticket":2,"repo":"menard","stage":"queued"},{"ticket":3,"repo":"arena","stage":"verifying"}]}}
    );
    defer b.deinit();
    var out: [4][]const u8 = undefined;
    const repos = gateRepos(b.plan().?, &out);
    try std.testing.expectEqual(@as(usize, 1), repos.len);
    try std.testing.expectEqualStrings("arena", repos[0]);
}

test "load is the first word of /proc/loadavg, and worth a line only over the cores" {
    const l = parseLoad("46.12 30.1 20.0 3/900 1234\n", 20).?;
    try std.testing.expect(l.over());
    try std.testing.expect(!parseLoad("3.00 1 1 1/1 1", 20).?.over());
    try std.testing.expectEqual(@as(?Load, null), parseLoad("", 20));
}
