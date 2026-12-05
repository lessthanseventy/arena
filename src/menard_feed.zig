const std = @import("std");

/// What menard last said of a session's work, from `sessions/<id>.menard`: the last of its
/// edit, test and refusal lines, and the last run it started.
pub const Kind = enum { edit, red, green, refused, quiet };

/// A menard run of the session: its number, what it runs, when it started and how it ended.
pub const Run = struct {
    pub const State = enum { running, green, red, cancelled };
    id: u32,
    started: i64,
    ended: i64 = 0,
    state: State,
    target_len: u8,
    target: [24]u8,

    pub fn what(r: *const Run) []const u8 {
        return r.target[0..r.target_len];
    }
};

pub const Entry = struct {
    pane: u32,
    at: i64,
    kind: Kind,
    len: u8,
    text: [96]u8,
    run: ?Run = null,

    pub fn say(e: *const Entry) []const u8 {
        return e.text[0..e.len];
    }
};

/// The entry a line of `.menard` holds, for the session in `pane`, its `at` left 0; null for a
/// line it cannot read. The line's own `at` is not read: menard puts a failure's location there.
pub fn parseLine(pane: u32, line: []const u8) ?Entry {
    const Line = struct { kind: []const u8 = "", say: []const u8 = "", ok: bool = false };
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const got = std.json.parseFromSliceLeaky(Line, arena.allocator(), line, .{ .ignore_unknown_fields = true }) catch return null;
    const kind: Kind = if (std.mem.eql(u8, got.kind, "edit")) .edit else if (std.mem.eql(u8, got.kind, "refused")) .refused else if (std.mem.eql(u8, got.kind, "test")) (if (got.ok) .green else .red) else return null;
    if (got.say.len == 0) return null;
    var e: Entry = .{ .pane = pane, .at = 0, .kind = kind, .len = 0, .text = undefined };
    var n = @min(got.say.len, e.text.len);
    while (n > 0 and n < got.say.len and (got.say[n] & 0xC0) == 0x80) n -= 1;
    @memcpy(e.text[0..n], got.say[0..n]);
    e.len = @intCast(n);
    return e;
}

/// `run` after a `kind:"run"` line: a start opens a run, a later line of the same number ends
/// it; a line that is no run line, or has no number, leaves `run` as it was. Returns the time
/// a run line was written, null for any other line.
pub fn foldRun(run: *?Run, line: []const u8) ?i64 {
    const Line = struct { kind: []const u8 = "", at: i64 = 0, id: u32 = 0, target: []const u8 = "", started_at: i64 = 0, ended_at: i64 = 0, result: []const u8 = "" };
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const got = std.json.parseFromSliceLeaky(Line, arena.allocator(), line, .{ .ignore_unknown_fields = true }) catch return null;
    if (!std.mem.eql(u8, got.kind, "run") or got.id == 0) return null;
    if (run.*) |*open| if (open.id == got.id) {
        if (got.ended_at != 0) open.ended = got.ended_at;
        if (got.ended_at != 0) open.state = if (std.mem.eql(u8, got.result, "green")) .green else if (std.mem.eql(u8, got.result, "cancelled")) .cancelled else .red;
        return got.at;
    };
    if (got.started_at == 0) return null;
    var fresh: Run = .{ .id = got.id, .started = got.started_at, .state = .running, .target_len = 0, .target = undefined };
    const n = @min(got.target.len, fresh.target.len);
    @memcpy(fresh.target[0..n], got.target[0..n]);
    fresh.target_len = @intCast(n);
    run.* = fresh;
    return got.at;
}

/// The pane a session record names, as its number.
fn paneOf(record: []const u8) ?u32 {
    const Rec = struct { pane: ?[]const u8 = null };
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const got = std.json.parseFromSliceLeaky(Rec, arena.allocator(), record, .{ .ignore_unknown_fields = true }) catch return null;
    const pane = got.pane orelse return null;
    if (pane.len < 2 or pane[0] != '%') return null;
    return std.fmt.parseInt(u32, pane[1..], 10) catch null;
}

fn sameRun(a: ?Run, b: ?Run) bool {
    const x = a orelse return b == null;
    const y = b orelse return false;
    return x.id == y.id and x.state == y.state and x.started == y.started and x.ended == y.ended and std.mem.eql(u8, x.what(), y.what());
}

/// Reads every session's last menard line from `dir_path` into `out`, replacing what it held;
/// returns whether that changed.
pub fn refresh(gpa: std.mem.Allocator, io: std.Io, dir_path: []const u8, out: *std.ArrayList(Entry)) bool {
    var fresh: std.ArrayList(Entry) = .empty;
    defer fresh.deinit(gpa);
    scan(gpa, io, dir_path, &fresh);
    const same = fresh.items.len == out.items.len and for (fresh.items, out.items) |a, b| {
        if (a.pane != b.pane or a.at != b.at or a.kind != b.kind or !std.mem.eql(u8, a.say(), b.say()) or !sameRun(a.run, b.run)) break false;
    } else true;
    if (same) return false;
    out.clearRetainingCapacity();
    out.appendSlice(gpa, fresh.items) catch {};
    return true;
}

fn scan(gpa: std.mem.Allocator, io: std.Io, dir_path: []const u8, out: *std.ArrayList(Entry)) void {
    var dir = std.Io.Dir.cwd().openDir(io, dir_path, .{ .iterate = true }) catch return;
    defer dir.close(io);
    var it = dir.iterate();
    while (it.next(io) catch null) |entry| {
        const suffix = ".menard";
        if (!std.mem.endsWith(u8, entry.name, suffix) or entry.name[0] == '.') continue;
        const stem = entry.name[0 .. entry.name.len - suffix.len];
        var rec_name: [std.fs.max_name_bytes]u8 = undefined;
        const rec_path = std.fmt.bufPrint(&rec_name, "{s}.json", .{stem}) catch continue;
        const record = dir.readFileAlloc(io, rec_path, gpa, .limited(1 << 16)) catch continue;
        defer gpa.free(record);
        const pane = paneOf(record) orelse continue;
        const text = dir.readFileAlloc(io, entry.name, gpa, .limited(1 << 20)) catch continue;
        defer gpa.free(text);
        var said: ?Entry = null;
        var run: ?Run = null;
        var lines = std.mem.tokenizeScalar(u8, text, '\n');
        var after: i64 = 0;
        while (lines.next()) |line| {
            if (parseLine(pane, line)) |got| {
                said = got;
                after = 0;
            }
            if (foldRun(&run, line)) |at| if (after == 0) {
                after = at;
            };
        }
        var e = said orelse (if (run != null) Entry{ .pane = pane, .at = 0, .kind = .quiet, .len = 0, .text = undefined } else continue);
        e.run = run;
        const stat = dir.statFile(io, entry.name, .{}) catch continue;
        // a run line written after the say moves the mtime: the say is no younger than that line
        e.at = if (said != null and after != 0) after else @intCast(@divFloor(stat.mtime.nanoseconds, std.time.ns_per_s));
        out.append(gpa, e) catch return;
    }
}

/// The entry of the session in `pane`, when it has one.
pub fn of(entries: []const Entry, pane: u32) ?*const Entry {
    for (entries) |*e| if (e.pane == pane) return e;
    return null;
}

test "a menard line becomes an entry: a red test, a green one, an edit, a refusal" {
    const red = parseLine(7, "{\"ok\":false,\"at\":\"test/hooks_test.exs:40\",\"failed\":3,\"v\":1,\"kind\":\"test\",\"say\":\"tests red, 3 of 210: hooks_test.exs:40\",\"tests\":210}").?;
    try std.testing.expectEqual(Kind.red, red.kind);
    try std.testing.expectEqualStrings("tests red, 3 of 210: hooks_test.exs:40", red.say());
    try std.testing.expectEqual(Kind.green, parseLine(7, "{\"ok\":true,\"failed\":0,\"v\":1,\"kind\":\"test\",\"say\":\"tests green, 2\",\"tests\":2}").?.kind);
    try std.testing.expectEqual(Kind.edit, parseLine(7, "{\"at\":1,\"kind\":\"edit\",\"say\":\"edited pulse.ex +1\"}").?.kind);
    try std.testing.expectEqual(Kind.refused, parseLine(7, "{\"at\":1,\"kind\":\"refused\",\"say\":\"refused Bash: …\"}").?.kind);
    try std.testing.expect(parseLine(7, "{\"at\":1,\"kind\":\"other\",\"say\":\"x\"}") == null);
    try std.testing.expect(parseLine(7, "not json") == null);
}

test "a session's record names its pane" {
    try std.testing.expectEqual(@as(?u32, 1692), paneOf("{\"id\":\"x\",\"pane\":\"%1692\"}"));
    try std.testing.expectEqual(@as(?u32, null), paneOf("{\"id\":\"x\"}"));
}

test "a run's start and end lines fold into one run; the other lines leave it" {
    var run: ?Run = null;
    _ = foldRun(&run, "{\"kind\":\"edit\",\"say\":\"edited a.ex +1\"}");
    try std.testing.expect(run == null);
    try std.testing.expectEqual(@as(?i64, null), foldRun(&run, "{\"kind\":\"test\",\"say\":\"x\"}"));
    _ = foldRun(&run, "{\"v\":1,\"at\":5,\"kind\":\"run\",\"id\":7,\"target\":\"e2e\",\"started_at\":100}");
    try std.testing.expectEqual(Run.State.running, run.?.state);
    try std.testing.expectEqualStrings("e2e", run.?.what());
    _ = foldRun(&run, "{\"kind\":\"test\",\"ok\":true,\"say\":\"tests green, 2\"}");
    try std.testing.expectEqual(Run.State.running, run.?.state);
    _ = foldRun(&run, "{\"v\":1,\"kind\":\"run\",\"id\":7,\"ended_at\":160,\"result\":\"cancelled\"}");
    try std.testing.expectEqual(Run.State.cancelled, run.?.state);
    _ = foldRun(&run, "{\"kind\":\"run\",\"id\":8,\"target\":\"check\",\"started_at\":170}");
    try std.testing.expectEqual(@as(u32, 8), run.?.id);
    try std.testing.expectEqual(Run.State.running, run.?.state);
}

test "a say line followed by a run line is aged by the run line, not by the file" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = std.testing.io;
    try tmp.dir.writeFile(io, .{ .sub_path = "s1.json", .data = "{\"pane\":\"%5\"}" });
    try tmp.dir.writeFile(io, .{ .sub_path = "s1.menard", .data = "{\"at\":1,\"ok\":true,\"kind\":\"test\",\"say\":\"tests green, 2\"}\n{\"v\":1,\"at\":1500,\"kind\":\"run\",\"id\":3,\"target\":\"e2e\",\"started_at\":1500}\n" });
    var path_buf: [std.fs.max_path_bytes]u8 = undefined;
    const len = try tmp.dir.realPath(io, &path_buf);
    var out: std.ArrayList(Entry) = .empty;
    defer out.deinit(std.testing.allocator);
    try std.testing.expect(refresh(std.testing.allocator, io, path_buf[0..len], &out));
    const e = of(out.items, 5).?;
    try std.testing.expectEqualStrings("tests green, 2", e.say());
    try std.testing.expectEqual(@as(i64, 1500), e.at);
    try std.testing.expectEqual(Run.State.running, e.run.?.state);
}

test "refresh pairs each .menard with the pane of its record" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = std.testing.io;
    try tmp.dir.writeFile(io, .{ .sub_path = "s1.json", .data = "{\"pane\":\"%5\"}" });
    try tmp.dir.writeFile(io, .{ .sub_path = "s1.menard", .data = "{\"at\":1,\"kind\":\"edit\",\"say\":\"edited a.ex +1\"}\n{\"at\":2,\"ok\":false,\"kind\":\"test\",\"say\":\"tests red, 1 of 2: a_test.exs:3\"}\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "s2.menard", .data = "{\"at\":1,\"kind\":\"edit\",\"say\":\"no record\"}\n" });
    var path_buf: [std.fs.max_path_bytes]u8 = undefined;
    const len = try tmp.dir.realPath(io, &path_buf);
    var out: std.ArrayList(Entry) = .empty;
    defer out.deinit(std.testing.allocator);
    try std.testing.expect(refresh(std.testing.allocator, io, path_buf[0..len], &out));
    try std.testing.expectEqual(@as(usize, 1), out.items.len);
    try std.testing.expectEqual(Kind.red, of(out.items, 5).?.kind);
    try std.testing.expect(of(out.items, 5).?.at > 1_000_000_000);
    try std.testing.expect(of(out.items, 6) == null);
    try std.testing.expect(!refresh(std.testing.allocator, io, path_buf[0..len], &out));
}
