const std = @import("std");

/// What menard last said of a session's work, from the last line of `sessions/<id>.menard`.
pub const Kind = enum { edit, red, green, refused };

pub const Entry = struct {
    pane: u32,
    at: i64,
    kind: Kind,
    len: u8,
    text: [96]u8,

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

/// The last non-blank line of `text`.
fn lastLine(text: []const u8) []const u8 {
    const trimmed = std.mem.trimEnd(u8, text, " \r\n\t");
    return if (std.mem.lastIndexOfScalar(u8, trimmed, '\n')) |i| trimmed[i + 1 ..] else trimmed;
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

/// Reads every session's last menard line from `dir_path` into `out`, replacing what it held;
/// returns whether that changed.
pub fn refresh(gpa: std.mem.Allocator, io: std.Io, dir_path: []const u8, out: *std.ArrayList(Entry)) bool {
    var fresh: std.ArrayList(Entry) = .empty;
    defer fresh.deinit(gpa);
    scan(gpa, io, dir_path, &fresh);
    const same = fresh.items.len == out.items.len and for (fresh.items, out.items) |a, b| {
        if (a.pane != b.pane or a.at != b.at or a.kind != b.kind or !std.mem.eql(u8, a.say(), b.say())) break false;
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
        var e = parseLine(pane, lastLine(text)) orelse continue;
        const stat = dir.statFile(io, entry.name, .{}) catch continue;
        e.at = @intCast(@divFloor(stat.mtime.nanoseconds, std.time.ns_per_s));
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

test "the last line of a file is the one read, and a session's record names its pane" {
    try std.testing.expectEqualStrings("b", lastLine("a\nb\n\n"));
    try std.testing.expectEqualStrings("a", lastLine("a"));
    try std.testing.expectEqual(@as(?u32, 1692), paneOf("{\"id\":\"x\",\"pane\":\"%1692\"}"));
    try std.testing.expectEqual(@as(?u32, null), paneOf("{\"id\":\"x\"}"));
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
