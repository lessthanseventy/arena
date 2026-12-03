//! The Machine tab, on this computer's project alone: its units by the repo that installs each,
//! and what of the machine waits on the human. Read off the board's `machine` and its Needs-you
//! items of an install that failed, a unit on an old build, or a restart waiting on the human.
const std = @import("std");
const tickets = @import("board.zig");
const making = @import("making.zig");

pub const panels = [_]making.Panel{ .units, .waiting };

/// The waiting panel's lines, in its order.
pub const Wait = enum {
    install,
    restart,
    old_build,
    failed_unit,

    pub fn label(wait: Wait) []const u8 {
        return switch (wait) {
            .install => "install failed",
            .restart => "restart",
            .old_build => "old build",
            .failed_unit => "failed unit",
        };
    }
};

/// A row of the pane under the panels: a Needs-you item by its place, or a unit by its place.
pub const Entry = struct {
    what: union(enum) { need: usize, unit: usize },
    ticket: ?u32 = null,
    repo: []const u8 = "",
};

pub const Found = struct {
    items: [32]Entry = undefined,
    n: usize = 0,
    total: usize = 0,

    fn add(f: *Found, e: Entry) void {
        f.total += 1;
        if (f.n == f.items.len) return;
        f.items[f.n] = e;
        f.n += 1;
    }

    pub fn slice(f: *const Found) []const Entry {
        return f.items[0..f.n];
    }
};

pub fn units(b: *const tickets.Board) []const tickets.Machine.Unit {
    return if (b.machine()) |m| m.units else &.{};
}

fn needIs(need: tickets.Need, kind: []const u8) bool {
    return std.mem.eql(u8, need.kind, kind);
}

/// Whether `need` is a restart of an installed change waiting on the human. babylon's own
/// `restart-pending` is its status, not this.
fn isRestart(need: tickets.Need) bool {
    return std.mem.startsWith(u8, need.id, "restart:");
}

/// Whether Needs-you item `need` is of the machine: an install that failed, a unit on an old
/// build, a restart waiting on the human.
fn ofMachine(need: tickets.Need) bool {
    return needIs(need, "install_failed") or needIs(need, "skew") or isRestart(need);
}

/// The lines of `panel`: a unit's line is its repo, counted by what of it waits on the human.
pub fn lines(b: *const tickets.Board, panel: making.Panel, out: *making.Lines) void {
    out.n = 0;
    var found: Found = .{};
    switch (panel) {
        .units => for (units(b), 0..) |u, i| {
            found = .{};
            collect(b, panel, i, &found);
            out.add(.{ .label = u.repo, .repo = u.repo, .count = found.total - 1 });
        },
        .waiting => for (std.enums.values(Wait), 0..) |wait, i| {
            found = .{};
            collect(b, panel, i, &found);
            out.add(.{ .label = wait.label(), .count = found.total });
        },
        else => {},
    }
}

/// The rows line `line` of `panel` holds: a unit and what of its repo waits on the human, or
/// what one kind of waiting holds.
pub fn collect(b: *const tickets.Board, panel: making.Panel, line: usize, out: *Found) void {
    const needs = b.needsYou();
    switch (panel) {
        .units => {
            const all = units(b);
            if (line >= all.len) return;
            const u = all[line];
            out.add(.{ .what = .{ .unit = line }, .repo = u.repo });
            for (needs, 0..) |need, i| if (ofMachine(need) and std.mem.eql(u8, need.repo, u.repo)) {
                out.add(.{ .what = .{ .need = i }, .ticket = need.ticket, .repo = need.repo });
            };
        },
        .waiting => switch (@as(Wait, @fromBackingInt(@intCast(@min(line, 3))))) {
            .install, .old_build => |wait| for (needs, 0..) |need, i| if (needIs(need, if (wait == .install) "install_failed" else "skew")) {
                out.add(.{ .what = .{ .need = i }, .ticket = need.ticket, .repo = need.repo });
            },
            .restart => for (needs, 0..) |need, i| if (isRestart(need)) {
                out.add(.{ .what = .{ .need = i }, .ticket = need.ticket, .repo = need.repo });
            },
            .failed_unit => for (units(b), 0..) |u, i| if (u.failed) out.add(.{ .what = .{ .unit = i }, .repo = u.repo }),
        },
        else => {},
    }
}

/// What row `e` says of itself: the item's words, or the unit's name.
pub fn entryName(b: *const tickets.Board, e: Entry) []const u8 {
    return switch (e.what) {
        .need => |i| unmarked(b.needsYou()[i].text),
        .unit => |i| units(b)[i].unit orelse "restarts itself",
    };
}

/// `text` without the mark babylon leads it with: the row draws its own.
fn unmarked(text: []const u8) []const u8 {
    for ([_][]const u8{ "✗ ", "▲ ", "◇ ", "↻ " }) |mark| if (std.mem.startsWith(u8, text, mark)) return text[mark.len..];
    return text;
}

/// The tab's head: `heat 98° · slots 2 of 4 (cut for heat, load)`; empty with no machine.
pub fn headWords(b: *const tickets.Board, buf: []u8) []const u8 {
    const m = b.machine() orelse return "";
    var w: std.Io.Writer = .fixed(buf);
    if (m.temp) |t| w.print("heat {d}°", .{t}) catch {} else w.writeAll("heat ?") catch {};
    if (m.slots.allowed) |n| {
        w.print(" · slots {d} of {d}", .{ n, m.slots.of orelse n }) catch {};
        if (m.slots.cut_for) |why| w.print(" (cut for {s})", .{why}) catch {};
    }
    return w.buffered();
}

/// The first seven of a commit, as git shows it short.
pub fn short(sha: []const u8) []const u8 {
    return sha[0..@min(sha.len, 7)];
}

/// How long ago `since` was, in seconds since the epoch: `now`, `12m`, `3h05`, `2d`.
pub fn ago(buf: []u8, since: ?i64, epoch: i64) []const u8 {
    const then = since orelse return "";
    const mins = @divFloor(@max(epoch - then, 0), 60);
    if (mins < 1) return "now";
    if (mins < 60) return std.fmt.bufPrint(buf, "{d}m", .{mins}) catch "";
    if (mins < 24 * 60) return std.fmt.bufPrint(buf, "{d}h{d:0>2}", .{ @divFloor(mins, 60), @mod(mins, 60) }) catch "";
    return std.fmt.bufPrint(buf, "{d}d", .{@divFloor(mins, 24 * 60)}) catch "";
}

const fixture =
    \\{"tickets":[],"projects":[{"name":"Ficciones","computer":true,"repos":["arena","babylon"]}],
    \\"needs_you":[
    \\ {"id":"restart-pending","kind":"human","repo":"babylon","text":"after #12","status":true},
    \\ {"id":"restart:5","kind":"human","ticket":12,"repo":"arena","text":"↻ restart 1 thing\narena (arena, #12's change)",
    \\  "actions":[{"key":"⏎","label":"restart now","argv":["babylon","restart","5"]}]},
    \\ {"id":"skew:babylon","kind":"skew","repo":"babylon","text":"◇ babylon: babylon.service runs the build from before its install 9m ago","status":true,
    \\  "actions":[{"key":"⏎","label":"restart","argv":["systemctl","--user","restart","babylon.service"]}]},
    \\ {"id":"install_failed:7","kind":"install_failed","ticket":7,"repo":"ficciones","text":"✗ #7 ficciones  install failed: bar"}],
    \\"machine":{"temp":98,"slots":{"allowed":2,"of":4,"cut_for":"heat, load"},"units":[
    \\ {"repo":"arena","unit":null,"active":null,"since":null,"failed":null,"build":"6f2f6c116ffe","main":"6f2f6c116ffe"},
    \\ {"repo":"babylon","unit":"babylon.service","active":"active","since":1795000000,"failed":false,"build":"2f1c0aa99","main":"31a0ce9aa"},
    \\ {"repo":"ficciones","unit":"astal-shell.service","active":"failed","since":null,"failed":true,"build":"ee64c45","main":"ee64c45"}]}}
;

test "the machine's panels count its units' waiting, and each line holds as many rows as it counts" {
    var b = try tickets.Board.parse(std.testing.allocator, fixture);
    defer b.deinit();
    var ls: making.Lines = undefined;
    lines(&b, .waiting, &ls);
    try std.testing.expectEqual(@as(usize, 4), ls.n);
    for (ls.slice(), 0..) |line, i| {
        try std.testing.expectEqual(@as(usize, 1), line.count);
        var found: Found = .{};
        collect(&b, .waiting, i, &found);
        try std.testing.expectEqual(line.count, found.total);
    }
    lines(&b, .units, &ls);
    try std.testing.expectEqual(@as(usize, 3), ls.n);
    try std.testing.expectEqualStrings("arena", ls.items[0].label);
    try std.testing.expectEqual(@as(usize, 1), ls.items[0].count);
    try std.testing.expectEqual(@as(usize, 1), ls.items[1].count);
    var found: Found = .{};
    collect(&b, .waiting, @backingInt(Wait.restart), &found);
    try std.testing.expectEqualStrings("restart:5", b.needsYou()[found.items[0].what.need].id);
    found = .{};
    collect(&b, .units, 1, &found);
    try std.testing.expectEqual(@as(usize, 1), found.items[0].what.unit);
    try std.testing.expectEqualStrings("skew:babylon", b.needsYou()[found.items[1].what.need].id);
    try std.testing.expect(units(&b)[1].old() and !units(&b)[0].old());
}

test "the head says the heat and the slots, and what cut them" {
    var b = try tickets.Board.parse(std.testing.allocator, fixture);
    defer b.deinit();
    var buf: [96]u8 = undefined;
    try std.testing.expectEqualStrings("heat 98° · slots 2 of 4 (cut for heat, load)", headWords(&b, &buf));
    var none = try tickets.Board.parse(std.testing.allocator, "{\"tickets\":[]}");
    defer none.deinit();
    try std.testing.expectEqualStrings("", headWords(&none, &buf));
}
