//! A row of keys along a window's foot, as one list: its text, the cell each key takes and what a
//! click on it presses are all read from the list, so a key drawn is a key that clicks.
const std = @import("std");
const text_mod = @import("text.zig");

/// A key of a foot: what it presses when clicked, none for a word that is no button.
pub const Key = struct { key: []const u8, label: []const u8, press: ?[]const u8 = null };

const gap = "   ";

/// The foot's text: `lead`, two spaces, then each key as `key label` with three spaces between.
pub fn write(buf: []u8, lead: []const u8, keys: []const Key) []const u8 {
    var w: std.Io.Writer = .fixed(buf);
    w.writeAll(lead) catch return w.buffered();
    for (keys, 0..) |k, i| {
        w.writeAll(if (i == 0) (if (lead.len > 0) "  " else "") else gap) catch break;
        w.print("{s} {s}", .{ k.key, k.label }) catch break;
    }
    return w.buffered();
}

/// What a click on cell `x` of the text `write` gives presses, counted from the text's first cell.
pub fn pressAt(lead: []const u8, keys: []const Key, x: usize) ?[]const u8 {
    var at = text_mod.cells(lead) + @as(usize, if (lead.len > 0) 2 else 0);
    for (keys) |k| {
        const w = text_mod.cells(k.key) + 1 + text_mod.cells(k.label);
        if (x >= at and x < at + w) return k.press;
        at += w + gap.len;
    }
    return null;
}

test "a key's cells in the written text press that key, and the gaps and the lead press nothing" {
    const keys = [_]Key{
        .{ .key = "esc", .label = "back", .press = "\x1b" },
        .{ .key = "j k", .label = "scroll" },
        .{ .key = "⏎", .label = "answer", .press = "\r" },
    };
    var buf: [64]u8 = undefined;
    try std.testing.expectEqualStrings("NORMAL  esc back   j k scroll   ⏎ answer", write(&buf, "NORMAL", &keys));
    try std.testing.expect(pressAt("NORMAL", &keys, 3) == null);
    try std.testing.expectEqualStrings("\x1b", pressAt("NORMAL", &keys, 8).?);
    try std.testing.expectEqualStrings("\x1b", pressAt("NORMAL", &keys, 15).?);
    try std.testing.expect(pressAt("NORMAL", &keys, 16) == null);
    try std.testing.expect(pressAt("NORMAL", &keys, 22) == null);
    try std.testing.expectEqualStrings("\r", pressAt("NORMAL", &keys, 32).?);
    try std.testing.expect(pressAt("", &keys, 0) != null);
}
