//! std.log for a program that owns the terminal: stderr is the screen, so logs go to a file.
const std = @import("std");

/// std_options.logFn: one line to arena.log under the state directory, dropped when it cannot be written.
pub fn log(
    comptime level: std.log.Level,
    comptime scope: @EnumLiteral(),
    comptime format: []const u8,
    args: anytype,
) void {
    var path_buf: [std.fs.max_path_bytes]u8 = undefined;
    const path = logPath(&path_buf) orelse return;
    var line_buf: [1024]u8 = undefined;
    const line = std.fmt.bufPrint(&line_buf, level.asText() ++ " (" ++ @tagName(scope) ++ "): " ++ format ++ "\n", args) catch line_buf[0..];
    append(path, line);
}

fn logPath(buf: []u8) ?[:0]const u8 {
    if (std.c.getenv("XDG_STATE_HOME")) |dir| {
        _ = std.c.mkdir(std.fmt.bufPrintSentinel(buf, "{s}/arena", .{std.mem.span(dir)}, 0) catch return null, 0o755);
        return std.fmt.bufPrintSentinel(buf, "{s}/arena/arena.log", .{std.mem.span(dir)}, 0) catch null;
    }
    const home = std.c.getenv("HOME") orelse return null;
    _ = std.c.mkdir(std.fmt.bufPrintSentinel(buf, "{s}/.local/state/arena", .{std.mem.span(home)}, 0) catch return null, 0o755);
    return std.fmt.bufPrintSentinel(buf, "{s}/.local/state/arena/arena.log", .{std.mem.span(home)}, 0) catch null;
}

fn append(path: [:0]const u8, line: []const u8) void {
    const fd = std.c.open(path, .{ .ACCMODE = .WRONLY, .CREAT = true, .APPEND = true }, @as(std.c.mode_t, 0o644));
    if (fd < 0) return;
    defer _ = std.c.close(fd);
    _ = std.c.write(fd, line.ptr, line.len);
}

test "a log line is appended to the file and nothing else is written" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var dir_buf: [std.fs.max_path_bytes]u8 = undefined;
    const dir_len = try tmp.dir.realPathFile(std.testing.io, ".", &dir_buf);
    var path_buf: [std.fs.max_path_bytes]u8 = undefined;
    const path = try std.fmt.bufPrintSentinel(&path_buf, "{s}/arena.log", .{dir_buf[0..dir_len]}, 0);
    append(path, "warning (stream): unimplemented mode: 34\n");
    append(path, "second\n");
    const text = try tmp.dir.readFileAlloc(std.testing.io, "arena.log", std.testing.allocator, .limited(4096));
    defer std.testing.allocator.free(text);
    try std.testing.expectEqualStrings("warning (stream): unimplemented mode: 34\nsecond\n", text);
}
