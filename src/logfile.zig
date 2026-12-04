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
    const path = logPath(&path_buf, envValue("XDG_STATE_HOME"), envValue("HOME")) orelse return;
    var line_buf: [1024]u8 = undefined;
    const line = std.fmt.bufPrint(&line_buf, level.asText() ++ " (" ++ @tagName(scope) ++ "): " ++ format ++ "\n", args) catch return;
    append(path, line);
}

/// An unset variable and an empty one are both "not given".
fn envValue(name: [:0]const u8) ?[]const u8 {
    const value = std.mem.span(std.c.getenv(name) orelse return null);
    return if (value.len == 0) null else value;
}

/// The log's path, with the directories above it made.
fn logPath(buf: []u8, state: ?[]const u8, home: ?[]const u8) ?[:0]const u8 {
    const path = if (state) |dir|
        std.fmt.bufPrintSentinel(buf, "{s}/arena/arena.log", .{dir}, 0) catch return null
    else if (home) |dir|
        std.fmt.bufPrintSentinel(buf, "{s}/.local/state/arena/arena.log", .{dir}, 0) catch return null
    else
        return null;
    var end: usize = 1;
    while (std.mem.indexOfScalarPos(u8, path, end, '/')) |slash| : (end = slash + 1) {
        buf[slash] = 0;
        _ = std.c.mkdir(@ptrCast(buf.ptr), 0o755);
        buf[slash] = '/';
    }
    return path;
}

fn append(path: [:0]const u8, line: []const u8) void {
    const fd = std.c.open(path, .{ .ACCMODE = .WRONLY, .CREAT = true, .APPEND = true }, @as(std.c.mode_t, 0o644));
    if (fd < 0) return;
    defer _ = std.c.close(fd);
    _ = std.c.write(fd, line.ptr, line.len);
}

extern "c" fn setenv(name: [*:0]const u8, value: [*:0]const u8, overwrite: c_int) c_int;
extern "c" fn unsetenv(name: [*:0]const u8) c_int;

fn tmpPath(buf: []u8, tmp: anytype) ![]const u8 {
    return buf[0..try tmp.dir.realPathFile(std.testing.io, ".", buf)];
}

test "a log call writes its line to arena.log under XDG_STATE_HOME, and nowhere else" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var dir_buf: [std.fs.max_path_bytes]u8 = undefined;
    const dir = try tmpPath(&dir_buf, tmp);
    const dir_z = try std.testing.allocator.dupeSentinel(u8, dir, 0);
    defer std.testing.allocator.free(dir_z);
    const was = std.c.getenv("XDG_STATE_HOME");
    _ = setenv("XDG_STATE_HOME", dir_z, 1);
    defer if (was) |w| {
        _ = setenv("XDG_STATE_HOME", w, 1);
    } else {
        _ = unsetenv("XDG_STATE_HOME");
    };
    log(.warn, .stream, "unimplemented mode: {d}", .{34});
    const text = try tmp.dir.readFileAlloc(std.testing.io, "arena/arena.log", std.testing.allocator, .limited(4096));
    defer std.testing.allocator.free(text);
    try std.testing.expectEqualStrings("warning (stream): unimplemented mode: 34\n", text);
}

test "with no state directory the log goes under HOME, its parents made, and an empty one counts as unset" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var dir_buf: [std.fs.max_path_bytes]u8 = undefined;
    const dir = try tmpPath(&dir_buf, tmp);
    var path_buf: [std.fs.max_path_bytes]u8 = undefined;
    const path = logPath(&path_buf, null, dir) orelse return error.NoPath;
    append(path, "x\n");
    const text = try tmp.dir.readFileAlloc(std.testing.io, ".local/state/arena/arena.log", std.testing.allocator, .limited(64));
    defer std.testing.allocator.free(text);
    try std.testing.expectEqualStrings("x\n", text);
    try std.testing.expect(logPath(&path_buf, null, null) == null);

    const was = std.c.getenv("XDG_STATE_HOME");
    _ = setenv("XDG_STATE_HOME", "", 1);
    defer if (was) |w| {
        _ = setenv("XDG_STATE_HOME", w, 1);
    } else {
        _ = unsetenv("XDG_STATE_HOME");
    };
    try std.testing.expect(envValue("XDG_STATE_HOME") == null);
}
