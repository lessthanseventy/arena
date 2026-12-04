//! The ground a frame drew a cell on, read back from the frame's own bytes: a cue drawn over a
//! ref keeps the row's ground (hovered, picked, raised) because the frame says what it was.

const std = @import("std");
const grab = @import("grab.zig");

pub const Color = union(enum) { none, rgb: [3]u8, idx: u8 };

/// The colours a cell was drawn in; with `inverse` the terminal swaps them.
pub const Paint = struct { fg: Color = .none, bg: Color = .none, inverse: bool = false };

/// The colours in effect where `frame` last wrote the cell (`x`, `y`), or null when nothing wrote it.
pub fn at(frame: []const u8, x: u16, y: u16) ?Paint {
    var cx: usize = 0;
    var cy: usize = 0;
    var now: Paint = .{};
    var found: ?Paint = null;
    var i: usize = 0;
    while (i < frame.len) {
        const b = frame[i];
        if (b == 0x1b) {
            if (i + 1 >= frame.len) break;
            switch (frame[i + 1]) {
                '[' => {
                    var j = i + 2;
                    while (j < frame.len and frame[j] < 0x40) j += 1;
                    if (j >= frame.len) break;
                    const params = frame[i + 2 .. j];
                    switch (frame[j]) {
                        'H' => {
                            var it = std.mem.splitScalar(u8, params, ';');
                            cy = (std.fmt.parseInt(usize, it.next() orelse "", 10) catch 1) -| 1;
                            cx = (std.fmt.parseInt(usize, it.next() orelse "", 10) catch 1) -| 1;
                        },
                        'm' => sgr(params, &now),
                        else => {},
                    }
                    i = j + 1;
                },
                ']', '_', 'P' => {
                    var j = i + 2;
                    while (j < frame.len and frame[j] != 0x07 and !(frame[j] == 0x1b and j + 1 < frame.len and frame[j + 1] == '\\')) j += 1;
                    i = if (j < frame.len and frame[j] == 0x1b) j + 2 else j + 1;
                },
                else => i += 2,
            }
            continue;
        }
        if (b < 0x20) {
            i += 1;
            continue;
        }
        const n = std.unicode.utf8ByteSequenceLength(b) catch 1;
        const cp = if (i + n <= frame.len) std.unicode.utf8Decode(frame[i .. i + n]) catch ' ' else ' ';
        if (cx == x and cy == y) found = now;
        cx += grab.cellWidth(cp);
        i += n;
    }
    return found;
}

fn sgr(params: []const u8, now: *Paint) void {
    var it = std.mem.splitScalar(u8, params, ';');
    if (params.len == 0) {
        now.* = .{};
        return;
    }
    while (it.next()) |p| {
        const n = std.fmt.parseInt(u8, p, 10) catch 0;
        switch (n) {
            0 => now.* = .{},
            7 => now.inverse = true,
            27 => now.inverse = false,
            39 => now.fg = .none,
            49 => now.bg = .none,
            38 => now.fg = color(&it) orelse return,
            48 => now.bg = color(&it) orelse return,
            else => {},
        }
    }
}

fn color(it: *std.mem.SplitIterator(u8, .scalar)) ?Color {
    const kind = std.fmt.parseInt(u8, it.next() orelse return null, 10) catch return null;
    if (kind == 5) return .{ .idx = std.fmt.parseInt(u8, it.next() orelse return null, 10) catch return null };
    if (kind != 2) return null;
    var c: [3]u8 = undefined;
    for (&c) |*v| v.* = std.fmt.parseInt(u8, it.next() orelse return null, 10) catch return null;
    return .{ .rgb = c };
}

test "the ground of a cell is the last background set before the text that wrote it" {
    const frame = "\x1b[0;38;2;1;2;3;48;2;10;20;30m\x1b[2;3Hab\x1b[0;48;5;7mcd\x1b[0;7m\x1b[5;1Hx";
    try std.testing.expectEqual(Color{ .rgb = .{ 10, 20, 30 } }, at(frame, 2, 1).?.bg);
    try std.testing.expectEqual(Color{ .rgb = .{ 1, 2, 3 } }, at(frame, 3, 1).?.fg);
    try std.testing.expectEqual(Color{ .idx = 7 }, at(frame, 4, 1).?.bg);
    try std.testing.expect(at(frame, 0, 4).?.inverse);
    try std.testing.expectEqual(@as(?Paint, null), at(frame, 9, 9));
}

test "a wide character takes two cells of the frame" {
    const frame = "\x1b[1;1H\x1b[48;5;2m世\x1b[48;5;3m#";
    try std.testing.expectEqual(Color{ .idx = 3 }, at(frame, 2, 0).?.bg);
}
