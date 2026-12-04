//! A Swarm or Solo project's view, S-A: four panels, what it made, what is running with each
//! session's subagents, what needs the human and its kept sessions, and under them a pane that
//! follows the pick. Everything here is read off the board babylon gave; the subagents of a
//! running session come from the windows, handed in as `Live`.
const std = @import("std");
const tickets = @import("board.zig");

pub const Panel = enum(u8) {
    made,
    running,
    needs,
    sessions,

    pub fn title(p: Panel) []const u8 {
        return switch (p) {
            .made => "made",
            .running => "running",
            .needs => "needs you",
            .sessions => "sessions",
        };
    }

    /// The panel `step` places on, round the four.
    pub fn moved(p: Panel, forward: bool) Panel {
        const at: usize = @backingInt(p);
        const n = panels.len;
        return @fromBackingInt(@intCast(if (forward) (at + 1) % n else (at + n - 1) % n));
    }
};

pub const panels = std.enums.values(Panel);

/// A session's subagents, the descriptions its window lists, by the number of its tmux pane.
pub const Live = struct { pane: u32, subs: []const []const u8 };

/// What a row is of; `at` is the place in the list it names (the made files, the sessions or the
/// board's needs_you).
pub const Kind = enum { file, folder, session, agent, need, heading };

pub const Row = struct {
    kind: Kind,
    label: []const u8,
    /// A folder's files.
    count: usize = 0,
    at: usize = 0,
    since: ?[]const u8 = null,
    /// The state word of a session, or the kind of a need.
    state: []const u8 = "",
    pinned: bool = false,
};

pub const max_rows = 64;

pub const Rows = struct {
    items: [max_rows]Row = undefined,
    n: usize = 0,

    fn add(l: *Rows, row: Row) void {
        if (l.n == l.items.len) return;
        l.items[l.n] = row;
        l.n += 1;
    }

    pub fn slice(l: *const Rows) []const Row {
        return l.items[0..l.n];
    }
};

/// The pane's number of a session's `%12`, 0 when it has none.
pub fn paneNumber(pane: []const u8) u32 {
    if (pane.len < 2 or pane[0] != '%') return 0;
    return std.fmt.parseInt(u32, pane[1..], 10) catch 0;
}

pub fn working(s: tickets.KeptSession) bool {
    return std.mem.eql(u8, s.state, "working");
}

/// A session that waits on the human.
pub fn asks(s: tickets.KeptSession) bool {
    return std.mem.eql(u8, s.state, "asking") or std.mem.eql(u8, s.state, "waiting");
}

fn liveOf(live: []const Live, s: tickets.KeptSession) ?Live {
    const n = paneNumber(s.pane);
    if (n == 0) return null;
    for (live) |l| if (l.pane == n) return l;
    return null;
}

/// The lead: the first pinned session, else the newest working one; its place in `project.sessions`.
pub fn lead(project: tickets.Project) ?usize {
    for (project.sessions, 0..) |s, i| if (s.pinned) return i;
    var best: ?usize = null;
    var best_at: i64 = std.math.minInt(i64);
    for (project.sessions, 0..) |s, i| {
        if (!working(s)) continue;
        const at = tickets.epochOf(s.last_at) orelse 0;
        if (best == null or at > best_at) {
            best = i;
            best_at = at;
        }
    }
    return best;
}

fn repoOf(project: tickets.Project, repo: []const u8) bool {
    for (project.repos) |r| if (std.mem.eql(u8, r, repo)) return true;
    return false;
}

/// The board's needs_you items of the project's repos, by their place in the board's list.
pub fn needsOf(b: *const tickets.Board, project: tickets.Project, out: []usize) usize {
    var n: usize = 0;
    for (b.needsYou(), 0..) |need, i| {
        if (n == out.len) break;
        if (need.repo.len > 0 and repoOf(project, need.repo)) {
            out[n] = i;
            n += 1;
        }
    }
    return n;
}

/// How many of the project's sessions work, how many subagents they have, and how much needs the human.
pub const Counts = struct { working: usize = 0, agents: usize = 0, needs: usize = 0 };

pub fn counts(b: *const tickets.Board, project: tickets.Project, live: []const Live) Counts {
    var c: Counts = .{};
    for (project.sessions) |s| {
        if (working(s)) {
            c.working += 1;
            if (liveOf(live, s)) |l| c.agents += l.subs.len;
        }
        if (asks(s)) c.needs += 1;
    }
    var ids: [max_rows]usize = undefined;
    c.needs += needsOf(b, project, &ids);
    return c;
}

/// `panel`'s rows.
pub fn rows(b: *const tickets.Board, project: tickets.Project, live: []const Live, panel: Panel, out: *Rows) void {
    out.n = 0;
    switch (panel) {
        .made => {
            // newest first as babylon sends them: a folder stands at its newest file
            next: for (project.made, 0..) |file, i| {
                if (file.folder.len == 0) {
                    out.add(.{ .kind = .file, .label = if (file.title.len > 0) file.title else file.path, .at = i, .since = file.changed_at });
                    continue;
                }
                for (out.items[0..out.n]) |*row| if (row.kind == .folder and std.mem.eql(u8, row.label, file.folder)) {
                    row.count += 1;
                    continue :next;
                };
                out.add(.{ .kind = .folder, .label = file.folder, .count = 1, .at = i, .since = file.changed_at });
            }
        },
        .running => for (project.sessions, 0..) |s, i| {
            if (!working(s)) continue;
            out.add(.{ .kind = .session, .label = sessionName(s), .at = i, .since = s.last_at, .state = s.state });
            if (liveOf(live, s)) |l| for (l.subs) |sub| out.add(.{ .kind = .agent, .label = sub, .at = i });
        },
        .needs => {
            for (project.sessions, 0..) |s, i| if (asks(s)) out.add(.{ .kind = .session, .label = sessionName(s), .at = i, .since = s.last_at, .state = s.state });
            var ids: [max_rows]usize = undefined;
            const n = needsOf(b, project, &ids);
            for (ids[0..n]) |i| {
                const need = b.needsYou()[i];
                out.add(.{ .kind = .need, .label = if (need.text.len > 0) need.text else need.about, .at = i, .state = need.kind });
            }
        },
        .sessions => sessionRows(project.sessions, out),
    }
}

fn sessionRow(s: tickets.KeptSession, i: usize) Row {
    return .{ .kind = .session, .label = sessionName(s), .at = i, .since = s.last_at, .state = if (s.state.len > 0) s.state else "stopped", .pinned = s.pinned };
}

/// The pinned sessions, then each group under its heading, then the rest, each part in the board's order.
fn sessionRows(sessions: []const tickets.KeptSession, out: *Rows) void {
    for (sessions, 0..) |s, i| if (s.pinned) out.add(sessionRow(s, i));
    for (sessions, 0..) |s, i| {
        if (s.pinned or s.group.len == 0) continue;
        var seen = false;
        for (sessions[0..i]) |before| {
            if (!before.pinned and std.mem.eql(u8, before.group, s.group)) seen = true;
        }
        if (seen) continue;
        out.add(.{ .kind = .heading, .label = s.group });
        for (sessions[i..], i..) |t, j| {
            if (!t.pinned and std.mem.eql(u8, t.group, s.group)) out.add(sessionRow(t, j));
        }
    }
    for (sessions, 0..) |s, i| if (!s.pinned and s.group.len == 0) out.add(sessionRow(s, i));
}

pub fn sessionName(s: tickets.KeptSession) []const u8 {
    return if (s.name.len > 0) s.name else s.id[0..@min(s.id.len, 8)];
}

/// The made files of folder `folder`, as places in `project.made`.
pub fn filesIn(project: tickets.Project, folder: []const u8, out: []usize) usize {
    var n: usize = 0;
    for (project.made, 0..) |file, i| {
        if (n == out.len) break;
        if (std.mem.eql(u8, file.folder, folder)) {
            out[n] = i;
            n += 1;
        }
    }
    return n;
}

test "a project's made files group by folder at the newest one, a top-level file is its own row" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"projects":[{"name":"bounty","type":"swarm","repos":["bounty_research"],"made":[
        \\{"path":"report.html","title":"report","folder":"","changed_at":"2026-12-01T00:00:00Z"},
        \\{"path":"findings/matomo/a.md","title":"A","folder":"findings/matomo","changed_at":"2026-11-30T00:00:00Z"},
        \\{"path":"findings/matomo/b.md","title":"B","folder":"findings/matomo","changed_at":"2026-11-29T00:00:00Z"}],
        \\"sessions":[{"id":"abcdef123456","name":"lead","pinned":true,"state":"working","pane":"%7","last_at":"2026-12-03T00:00:00Z"},
        \\{"id":"s2","name":"old","state":"stopped","pane":""}]}]}
    );
    defer b.deinit();
    const project = b.projects()[0];
    try std.testing.expect(project.kept());
    var out: Rows = .{};
    rows(&b, project, &.{}, .made, &out);
    try std.testing.expectEqual(@as(usize, 2), out.n);
    try std.testing.expectEqual(Kind.file, out.items[0].kind);
    try std.testing.expectEqual(Kind.folder, out.items[1].kind);
    try std.testing.expectEqual(@as(usize, 2), out.items[1].count);
    try std.testing.expectEqual(@as(?usize, 0), lead(project));
}

test "running holds the working sessions with their subagents under them, and counts say how many" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"projects":[{"name":"p","type":"solo","repos":["r"],"sessions":[
        \\{"id":"s1","name":"one","state":"working","pane":"%7"},{"id":"s2","name":"two","state":"asking","pane":"%8"}]}]}
    );
    defer b.deinit();
    const project = b.projects()[0];
    const live = [_]Live{.{ .pane = 7, .subs = &.{ "map", "triage" } }};
    var out: Rows = .{};
    rows(&b, project, &live, .running, &out);
    try std.testing.expectEqual(@as(usize, 3), out.n);
    try std.testing.expectEqual(Kind.agent, out.items[2].kind);
    const c = counts(&b, project, &live);
    try std.testing.expectEqual(Counts{ .working = 1, .agents = 2, .needs = 1 }, c);
    try std.testing.expectEqual(@as(?usize, 0), lead(project));
}

test "sessions list the pinned first, each group under its heading, then the rest" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"projects":[{"name":"p","type":"swarm","repos":["r"],"sessions":[
        \\{"id":"s1","name":"loose","state":"stopped"},
        \\{"id":"s2","name":"in a","group":"a","state":"stopped"},
        \\{"id":"s3","name":"pin","pinned":true,"group":"a","state":"working"},
        \\{"id":"s4","name":"in a too","group":"a","state":"stopped"},
        \\{"id":"s5","name":"in b","group":"b","state":"stopped"}]}]}
    );
    defer b.deinit();
    var out: Rows = .{};
    rows(&b, b.projects()[0], &.{}, .sessions, &out);
    const want = [_][]const u8{ "pin", "a", "in a", "in a too", "b", "in b", "loose" };
    try std.testing.expectEqual(want.len, out.n);
    for (want, out.slice()) |label, row| try std.testing.expectEqualStrings(label, row.label);
    try std.testing.expect(out.items[0].pinned);
    try std.testing.expectEqual(Kind.heading, out.items[1].kind);
    try std.testing.expectEqual(@as(usize, 1), out.items[2].at);
}
