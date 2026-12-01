const std = @import("std");

pub const Mouse = struct {
    /// The protocol's button code: bits 0-1 the button, 4/8/16 the modifiers, 32 motion, 64 wheel.
    code: u16,
    x: u16,
    y: u16,
    release: bool,

    pub fn wheel(m: Mouse) bool {
        return m.code & 64 != 0;
    }

    pub fn motion(m: Mouse) bool {
        return m.code & 32 != 0;
    }

    /// The pointer moved with no button held.
    pub fn hover(m: Mouse) bool {
        return m.motion() and !m.wheel() and m.code & 3 == 3;
    }

    pub fn leftPress(m: Mouse) bool {
        return !m.release and m.code & (3 | 32 | 64) == 0;
    }

    pub fn rightPress(m: Mouse) bool {
        return !m.release and m.code & (3 | 32 | 64) == 2;
    }

    pub fn middlePress(m: Mouse) bool {
        return !m.release and m.code & (3 | 32 | 64) == 1;
    }

    /// The wheel turned left or right, as a touchpad's sideways swipe is reported.
    pub fn sideways(m: Mouse) bool {
        return m.wheel() and m.code & 2 != 0;
    }
};

pub const Event = union(enum) {
    /// The letter of an Alt chord arena acts on.
    chord: u8,
    /// Ctrl+Space, which a terminal sends as one NUL byte: insert mode and normal mode swap.
    mode,
    mouse: Mouse,
    /// A terminal's reply to a query, the text between `ESC ]` and its terminator.
    osc: []const u8,
    /// The terminal's reply to a kitty graphics command, whole from `ESC _` to `ESC \`.
    graphics: []const u8,
    /// The terminal window gained (true) or lost focus, as it reports once asked with `?1004h`.
    focus: bool,
};

pub const Part = struct {
    /// Bytes for the focused window, up to the first event.
    text: []const u8,
    event: ?Event,
    rest: []const u8,
    /// The start of a mouse report or reply whose end has not been read yet: the caller keeps it
    /// and passes it again in front of what it reads next.
    held: []const u8 = &.{},
};

/// The keys arena takes with Alt; `\r` is Enter.
pub const chords = "hklHLJKxqzbnN/;'123456789\r!";

/// Splits input at the first thing arena reads itself: Ctrl+Space, an Alt chord (ESC then one of
/// `chords`), an SGR mouse report, or the terminal's reply to a query.
pub fn next(bytes: []const u8) Part {
    const part = nextEscape(bytes);
    const nul = std.mem.indexOfScalar(u8, part.text, 0) orelse return part;
    return .{ .text = bytes[0..nul], .event = .mode, .rest = bytes[nul + 1 ..] };
}

fn nextEscape(bytes: []const u8) Part {
    var i: usize = 0;
    while (std.mem.indexOfScalarPos(u8, bytes, i, 0x1b)) |esc| : (i = esc + 1) {
        const after = bytes[esc + 1 ..];
        if (after.len == 0 or std.mem.eql(u8, after, "[")) {
            return .{ .text = bytes[0..esc], .event = null, .rest = &.{}, .held = bytes[esc..] };
        }
        if (std.mem.indexOfScalar(u8, chords, after[0]) != null) {
            return .{ .text = bytes[0..esc], .event = .{ .chord = after[0] }, .rest = after[1..] };
        }
        if (mouse(after)) |found| {
            return .{ .text = bytes[0..esc], .event = .{ .mouse = found.mouse }, .rest = after[found.len..] };
        }
        if (std.mem.startsWith(u8, after, "[I") or std.mem.startsWith(u8, after, "[O")) {
            return .{ .text = bytes[0..esc], .event = .{ .focus = after[1] == 'I' }, .rest = after[2..] };
        }
        if (std.mem.startsWith(u8, after, "]") and after.len > 1) {
            if (std.mem.indexOfAny(u8, after, "\x07\x1b")) |end| {
                const st = after[end] == 0x1b;
                if (!st or (end + 1 < after.len and after[end + 1] == '\\')) {
                    const len = end + if (st) @as(usize, 2) else 1;
                    return .{ .text = bytes[0..esc], .event = .{ .osc = after[1..end] }, .rest = after[len..] };
                }
            }
        }
        if (std.mem.startsWith(u8, after, "_G")) {
            if (std.mem.indexOf(u8, after, "\x1b\\")) |end| {
                return .{ .text = bytes[0..esc], .event = .{ .graphics = bytes[esc .. esc + 1 + end + 2] }, .rest = after[end + 2 ..] };
            }
            if (after.len < 512) return .{ .text = bytes[0..esc], .event = null, .rest = &.{}, .held = bytes[esc..] };
        }
        const unfinished = (std.mem.startsWith(u8, after, "]") and after.len > 1) or
            (std.mem.startsWith(u8, after, "[<") and std.mem.indexOfAny(u8, after, "Mm") == null);
        if (unfinished and after.len < 64 and std.mem.indexOfScalar(u8, after, 0x1b) == null) {
            return .{ .text = bytes[0..esc], .event = null, .rest = &.{}, .held = bytes[esc..] };
        }
    }
    return .{ .text = bytes, .event = null, .rest = &.{} };
}

/// What to send a terminal to learn whether it draws text at more than one size, by kitty's
/// text sizing protocol: where the cursor is, a space two cells wide, where it is, a space at
/// twice the size, where it is. The three answers are read by `sizesText`.
pub const size_probe = "\r\x1b[6n\x1b]66;w=2; \x07\x1b[6n\x1b]66;s=2; \x07\x1b[6n\r\x1b[K";

/// The column of a cursor position report at the start of `bytes`, `ESC [ row ; col R`, and
/// its length. A function key with a modifier has this shape too, so it is read only while an
/// answer is waited for.
pub fn cursorReport(bytes: []const u8) ?struct { col: u16, len: usize } {
    if (!std.mem.startsWith(u8, bytes, "\x1b[")) return null;
    const end = std.mem.indexOfScalarPos(u8, bytes, 2, 'R') orelse return null;
    const semi = std.mem.indexOfScalarPos(u8, bytes[0..end], 2, ';') orelse return null;
    _ = std.fmt.parseInt(u16, bytes[2..semi], 10) catch return null;
    const col = std.fmt.parseInt(u16, bytes[semi + 1 .. end], 10) catch return null;
    return .{ .col = col, .len = end + 1 };
}

/// Whether a terminal that put the cursor at these columns for `size_probe` draws sized text:
/// it moved two cells for the wide space and two more for the doubled one.
pub fn sizesText(cols: [3]u16) bool {
    return cols[1] == cols[0] + 2 and cols[2] == cols[1] + 2;
}

test "a terminal sizes text when the probe's two spaces each moved the cursor two cells" {
    try std.testing.expect(sizesText(.{ 1, 3, 5 }));
    try std.testing.expect(!sizesText(.{ 1, 1, 1 }));
    try std.testing.expect(!sizesText(.{ 1, 3, 3 }));
    const report = cursorReport("\x1b[12;5Rj").?;
    try std.testing.expectEqual(@as(u16, 5), report.col);
    try std.testing.expectEqual(@as(usize, 7), report.len);
    try std.testing.expect(cursorReport("\x1b[A") == null);
    try std.testing.expect(cursorReport("j\x1b[1;1R") == null);
}

/// Held bytes that may be all there is, a lone Escape (or Alt+[): typed as they are once nothing
/// more has come for `lone_wait_ms`.
pub fn lone(held: []const u8) bool {
    return std.mem.eql(u8, held, "\x1b") or std.mem.eql(u8, held, "\x1b[");
}

pub const lone_wait_ms = 30;

/// `[<code;x;y` then `M` for a press or motion, `m` for a release; x and y from 1.
fn mouse(after: []const u8) ?struct { mouse: Mouse, len: usize } {
    if (!std.mem.startsWith(u8, after, "[<")) return null;
    const end = std.mem.indexOfAnyPos(u8, after, 2, "Mm") orelse return null;
    var fields = std.mem.splitScalar(u8, after[2..end], ';');
    const code = std.fmt.parseInt(u16, fields.next() orelse return null, 10) catch return null;
    const x = std.fmt.parseInt(u16, fields.next() orelse return null, 10) catch return null;
    const y = std.fmt.parseInt(u16, fields.next() orelse return null, 10) catch return null;
    if (x == 0 or y == 0 or fields.next() != null) return null;
    return .{ .mouse = .{ .code = code, .x = x - 1, .y = y - 1, .release = after[end] == 'm' }, .len = end + 1 };
}

test "a chord is found among other typing" {
    const part = next("echo hi\r\x1bkmore");
    try std.testing.expectEqualStrings("echo hi\r", part.text);
    try std.testing.expectEqual(@as(u8, 'k'), part.event.?.chord);
    try std.testing.expectEqualStrings("more", part.rest);
}

test "Ctrl+Space is the mode event, found among typing and before a later chord" {
    const part = next("ab\x00cd\x1bk");
    try std.testing.expectEqualStrings("ab", part.text);
    try std.testing.expectEqual(Event.mode, part.event.?);
    try std.testing.expectEqualStrings("cd\x1bk", part.rest);
    try std.testing.expectEqual(Event.mode, next("\x00").event.?);
}

test "the chords Claude Code binds too are not arena's, so they reach it" {
    for ("jmopw") |letter| {
        const bytes = [_]u8{ 0x1b, letter };
        const part = next(&bytes);
        try std.testing.expectEqualStrings(&bytes, part.text);
        try std.testing.expectEqual(@as(?Event, null), part.event);
    }
}

test "the terminal's focus reports are events" {
    const part = next("a\x1b[Ib\x1b[O");
    try std.testing.expectEqualStrings("a", part.text);
    try std.testing.expect(part.event.?.focus);
    try std.testing.expect(!next(part.rest[1..]).event.?.focus);
}

test "Alt+Enter is a chord" {
    try std.testing.expectEqual(@as(u8, '\r'), next("\x1b\r").event.?.chord);
}

test "other escape sequences are the window's" {
    for ([_][]const u8{ "\x1b[A", "\x1bOP", "\x1b~", "\x1b[<0;0;1M", "" }) |bytes| {
        const part = next(bytes);
        try std.testing.expectEqualStrings(bytes, part.text);
        try std.testing.expectEqual(@as(?Event, null), part.event);
    }
}

test "a terminal's reply is an event, ended by ST or BEL" {
    const st = next("a\x1b]4;5;rgb:ff/00/00\x1b\\b");
    try std.testing.expectEqualStrings("a", st.text);
    try std.testing.expectEqualStrings("4;5;rgb:ff/00/00", st.event.?.osc);
    try std.testing.expectEqualStrings("b", st.rest);
    try std.testing.expectEqualStrings("11;rgb:00/00/00", next("\x1b]11;rgb:00/00/00\x07").event.?.osc);
}

test "a graphics reply is an event, whole, and held until its end is read" {
    const part = next("a\x1b_Gi=4207;OK\x1b\\b");
    try std.testing.expectEqualStrings("a", part.text);
    try std.testing.expectEqualStrings("\x1b_Gi=4207;OK\x1b\\", part.event.?.graphics);
    try std.testing.expectEqualStrings("b", part.rest);
    try std.testing.expectEqualStrings("\x1b_Gi=4207;O", next("\x1b_Gi=4207;O").held);
}

test "a report or reply cut off by the read is held, not typed" {
    for ([_][]const u8{ "\x1b[<0;1", "\x1b]4;5;rgb:ff" }) |cut| {
        const part = next(cut);
        try std.testing.expectEqualStrings("", part.text);
        try std.testing.expectEqual(@as(?Event, null), part.event);
        try std.testing.expectEqualStrings(cut, part.held);
    }
    try std.testing.expectEqualStrings("x", next("x\x1b[<0;1").text);
    for ([_][]const u8{ "x\x1b", "x\x1b[" }) |cut| {
        const part = next(cut);
        try std.testing.expectEqualStrings("x", part.text);
        try std.testing.expectEqualStrings(cut[1..], part.held);
        try std.testing.expect(lone(part.held));
    }
    try std.testing.expect(!lone("\x1b[<0;1"));
    try std.testing.expectEqualStrings("\x1b]", next("\x1b]").text);
}

test "a mouse report gives its cell from zero and what happened" {
    const press = next("a\x1b[<0;12;3Mb");
    try std.testing.expectEqualStrings("a", press.text);
    try std.testing.expectEqualStrings("b", press.rest);
    const m = press.event.?.mouse;
    try std.testing.expectEqual(@as(u16, 11), m.x);
    try std.testing.expectEqual(@as(u16, 2), m.y);
    try std.testing.expect(m.leftPress());

    try std.testing.expect(!next("\x1b[<0;1;1m").event.?.mouse.leftPress());
    try std.testing.expect(!next("\x1b[<2;1;1M").event.?.mouse.leftPress());
    try std.testing.expect(next("\x1b[<65;1;1M").event.?.mouse.wheel());
    try std.testing.expect(next("\x1b[<32;1;1M").event.?.mouse.motion());
    try std.testing.expect(next("\x1b[<35;1;1M").event.?.mouse.hover());
    try std.testing.expect(!next("\x1b[<32;1;1M").event.?.mouse.hover());
    try std.testing.expect(next("\x1b[<1;1;1M").event.?.mouse.middlePress());
    try std.testing.expect(next("\x1b[<66;1;1M").event.?.mouse.sideways());
    try std.testing.expect(!next("\x1b[<65;1;1M").event.?.mouse.sideways());
}
