//! Workbench's drawing parts: a window, a chip, a button, the switch and a bar, each
//! written as cursor moves and 24-bit colour to a frame. Positions are 0-based cells.
const std = @import("std");
const vt = @import("ghostty-vt");
const color = @import("color.zig");
const theme = @import("theme.zig");
const text_mod = @import("text.zig");
const report = @import("report.zig");
const grab_mod = @import("grab.zig");
const Writer = std.Io.Writer;
const RGB = theme.RGB;
const Roles = theme.Roles;

/// While a window's rows are drawn, where the text they say is recorded for the mouse to select.
pub var tap: ?struct { grab: *grab_mod.Grab, gpa: std.mem.Allocator } = null;

/// A line of sized text a frame draws: the terminal, not the cells, holds it, so a shadow screen
/// cannot see it. `y` is its first row and `rows` how many it covers.
pub const SizedRun = struct { x: u16 = 0, y: u16, cells: u16 = 0, rows: u8, bytes: []const u8 };

/// What a recorded sized line leaves in each cell it covers, so a shadow screen sees whether a
/// later draw wrote over it. Written to the terminal as a space.
pub const sized_mark: u21 = 0x10FFFD;

/// While a frame is drawn, where its sized text is recorded for `diff` to re-send.
pub var sized_tap: ?*std.ArrayList(SizedRun) = null;
pub var sized_gpa: std.mem.Allocator = undefined;

fn tapSized(x: usize, y: usize, cells: usize, rows: u8, bytes: []const u8) !void {
    const list = sized_tap orelse return;
    try list.append(sized_gpa, .{ .x = @intCast(x), .y = @intCast(y), .cells = @intCast(cells), .rows = rows, .bytes = try sized_gpa.dupe(u8, bytes) });
}

// Marks the cells a recorded sized line covers, on the ground it is drawn on.
fn markSized(w: *Writer, x: usize, y: usize, cells: usize, rows: u8, fg: RGB, bg: RGB, bold: bool) !void {
    if (sized_tap == null) return;
    var mark: [4]u8 = undefined;
    const n = std.unicode.utf8Encode(sized_mark, &mark) catch unreachable;
    try paint(w, fg, bg, bold);
    for (0..rows) |dy| {
        try moveTo(w, x, y + dy);
        for (0..cells) |_| try w.writeAll(mark[0..n]);
    }
}

fn paint(w: *Writer, fg: RGB, bg: RGB, bold: bool) !void {
    try w.print("\x1b[0{s};38;2;{d};{d};{d};48;2;{d};{d};{d}m", .{ if (bold) ";1" else "", fg.r, fg.g, fg.b, bg.r, bg.g, bg.b });
}

fn moveTo(w: *Writer, x: usize, y: usize) !void {
    try w.print("\x1b[{d};{d}H", .{ y + 1, x + 1 });
}

fn spaces(w: *Writer, n: usize) !void {
    for (0..n) |_| try w.writeAll(" ");
}

/// `▎label ` on raised, its lead bar in `lead`; filled, `lead` is the face and the label is ink.
/// The cells it took.
pub fn chip(w: *Writer, r: Roles, x: usize, y: usize, label: []const u8, lead: RGB, filled: bool) !usize {
    return chipInk(w, r, x, y, label, lead, if (filled) r.on_accent else r.text, filled);
}

/// `chip`, unfilled, on a pill of `ground`.
pub fn chipAt(w: *Writer, r: Roles, x: usize, y: usize, label: []const u8, lead: RGB, ground: RGB) !usize {
    return chipOn(w, x, y, label, lead, r.text, false, ground);
}

/// A chip whose words are in `words`, as a repo's glyph and number are in its hue.
pub fn chipInk(w: *Writer, r: Roles, x: usize, y: usize, label: []const u8, lead: RGB, words: RGB, filled: bool) !usize {
    return chipOn(w, x, y, label, lead, words, filled, r.raised);
}

/// `chipInk` on a pill of `ground` where it is not filled, for a chip that sits on raised.
pub fn chipOn(w: *Writer, x: usize, y: usize, label: []const u8, lead: RGB, words: RGB, filled: bool, ground: RGB) !usize {
    const face = if (filled) lead else ground;
    try moveTo(w, x, y);
    try paint(w, lead, face, false);
    try w.writeAll("▎");
    try paint(w, words, face, filled);
    try w.print("{s} ", .{label});
    if (tap) |t| try t.grab.note(t.gpa, x + 1, y, label);
    return text_mod.cells(label) + 2;
}

/// `s` at (`x`, `y`) in `fg` on `bg`.
pub fn say(w: *Writer, x: usize, y: usize, s: []const u8, fg: RGB, bg: RGB, bold: bool) !void {
    try moveTo(w, x, y);
    try paint(w, fg, bg, bold);
    try w.writeAll(s);
    if (tap) |t| try t.grab.note(t.gpa, x, y, s);
}

const big_text = .{ .letters = 4, .cells = 6 };

/// Where a big line sits among the big lines stacked with it. Its letters fill three quarters of
/// its two rows, so a block's lines lean together: the first on the foot of its rows, the last
/// from their top.
pub const Stacked = enum {
    alone,
    first,
    middle,
    last,

    pub fn of(above: bool, below: bool) Stacked {
        if (above and below) return .middle;
        if (below) return .first;
        if (above) return .last;
        return .alone;
    }

    fn meta(at: Stacked) []const u8 {
        return switch (at) {
            .alone, .middle => "s=2:n=3:d=4:w=3:v=2",
            .first => "s=2:n=3:d=4:w=3:v=1",
            .last => "s=2:n=3:d=4:w=3:v=0",
        };
    }
};
// at two thirds, three letters to two cells, kitty cuts the last letter of each run
const small_text = .{ .meta = "n=7:d=10:w=3:v=2", .letters = 4, .cells = 3 };

/// The letters `cells` cells hold at one and a half times the size.
pub fn bigRoom(cells: usize) usize {
    return cells / big_text.cells * big_text.letters;
}

/// The cells `letters` letters take at one and a half times the size: a last run of fewer
/// letters still fills a run's cells.
pub fn bigCells(letters: usize) usize {
    return (letters + big_text.letters - 1) / big_text.letters * big_text.cells;
}

/// The letters `cells` cells hold at seven tenths of the size.
pub fn smallRoom(cells: usize) usize {
    return cells / small_text.cells * small_text.letters;
}

/// The cells `letters` letters take at seven tenths of the size: a last run of fewer letters
/// still fills a run's cells.
pub fn smallCells(letters: usize) usize {
    return (letters + small_text.letters - 1) / small_text.letters * small_text.cells;
}

/// `s` at (`x`, `y`) at one and a half times the size, on that row and the one under it. Only
/// for a terminal that sizes text.
pub fn sayBig(w: *Writer, x: usize, y: usize, s: []const u8, fg: RGB, bg: RGB, at: Stacked) !void {
    const cells = runs(s, big_text.letters) * big_text.cells;
    try markSized(w, x, y, cells, 2, fg, bg, true);
    const start = w.end;
    try moveTo(w, x, y);
    try paint(w, fg, bg, true);
    try sized(w, s, at.meta(), big_text.letters);
    try tapped(w, start, x, y, cells, 2);
    if (tap) |t| try t.grab.note(t.gpa, x, y, s);
}

// A frame's writer is a buffer being filled (the frame's own), so what a call added is its tail.
fn tapped(w: *Writer, start: usize, x: usize, y: usize, cells: usize, rows: u8) !void {
    if (sized_tap != null) try tapSized(x, y, cells, rows, w.buffer[start..w.end]);
}

fn runs(s: []const u8, letters: usize) usize {
    const n = std.unicode.utf8CountCodepoints(s) catch s.len;
    return (n + letters - 1) / letters;
}

/// `s` at (`x`, `y`) at seven tenths of the size. Only for a terminal that sizes text.
pub fn saySmall(w: *Writer, x: usize, y: usize, s: []const u8, fg: RGB, bg: RGB) !void {
    const cells = runs(s, small_text.letters) * small_text.cells;
    try markSized(w, x, y, cells, 1, fg, bg, false);
    const start = w.end;
    try moveTo(w, x, y);
    try paint(w, fg, bg, false);
    try sized(w, s, small_text.meta, small_text.letters);
    try tapped(w, start, x, y, cells, 1);
    if (tap) |t| try t.grab.note(t.gpa, x, y, s);
}

// kitty scales a run of text only into whole cells, so a size between them goes out a few
// letters at a time, each run told the cells it fills.
fn sized(w: *Writer, s: []const u8, meta: []const u8, letters: usize) !void {
    var at: usize = 0;
    while (at < s.len) {
        var end = at;
        var n: usize = 0;
        while (end < s.len and n < letters) : (n += 1) end += std.unicode.utf8ByteSequenceLength(s[end]) catch 1;
        end = @min(end, s.len);
        try w.print("\x1b]66;{s};{s}\x07", .{ meta, s[at..end] });
        at = end;
    }
}

/// `width` cells of `bg` from (`x`, `y`).
pub fn fill(w: *Writer, x: usize, y: usize, width: usize, bg: RGB) !void {
    try moveTo(w, x, y);
    try paint(w, bg, bg, false);
    try spaces(w, width);
}

/// Whether a list's row is its pick, and whether its area has the keys.
pub const Pick = enum { none, focused, resting };

/// A list row's ground across `width` cells from (`x`, `y`), with the `▌` of the focused pick in
/// its first cell. The ground for the row's words.
pub fn pickRow(w: *Writer, r: Roles, x: usize, y: usize, width: usize, pick: Pick) !RGB {
    const bg = switch (pick) {
        .none => r.panel,
        .focused => r.pick,
        .resting => r.raised,
    };
    try fill(w, x, y, width, bg);
    if (pick == .focused) try say(w, x, y, "▌", r.accent, bg, true);
    return bg;
}

/// A tile's top row, its bevel's light edge: `width` cells of `▔` in `edge` on `bg`.
pub fn bevel(w: *Writer, x: usize, y: usize, width: usize, edge: RGB, bg: RGB) !void {
    try moveTo(w, x, y);
    try paint(w, edge, bg, false);
    for (0..width) |_| try w.writeAll("▔");
}

/// ` key label ` on raised with the key in amber, and its shadow; the primary one is filled amber
/// with ink. `under` is what the shadow falls on, none for a button on a thing that casts its own.
/// The cells it took, the shadow's included.
pub fn button(w: *Writer, r: Roles, x: usize, y: usize, key: []const u8, label: []const u8, primary: bool, under: ?RGB) !usize {
    const face = if (primary) r.accent else r.raised;
    const words = if (primary) r.on_accent else r.text;
    try moveTo(w, x, y);
    try paint(w, words, face, primary);
    try w.writeAll(" ");
    try paint(w, if (primary) r.on_accent else r.accent, face, true);
    try w.writeAll(key);
    try paint(w, words, face, primary);
    try w.print(" {s} ", .{label});
    const width = text_mod.cells(key) + text_mod.cells(label) + 3;
    const under_ = under orelse return width + 1;
    try paint(w, r.well, under_, false);
    try w.writeAll("▌");
    try moveTo(w, x + 1, y + 1);
    for (0..width) |_| try w.writeAll("▀");
    return width + 1;
}

/// `label ▐ ●▌` on, `label ▐● ▌` off: amber with the knob right, or the well with the knob left.
/// `under` is what the switch's ends sit on. The cells it took.
pub fn toggle(w: *Writer, r: Roles, x: usize, y: usize, label: []const u8, on: bool, under: RGB) !usize {
    const track = if (on) r.accent else r.well;
    const knob = if (on) r.on_accent else r.text;
    try moveTo(w, x, y);
    try paint(w, r.text, under, false);
    try w.print("{s} ", .{label});
    try paint(w, track, under, false);
    try w.writeAll("▐");
    try paint(w, knob, track, false);
    try w.writeAll(if (on) " ●" else "● ");
    try paint(w, track, under, false);
    try w.writeAll("▌");
    return text_mod.cells(label) + 5;
}

/// A progress bar `width` cells wide, `done` of `total` filled in `lead`, on a track in the well.
pub fn bar(w: *Writer, r: Roles, x: usize, y: usize, width: usize, done: u32, total: u32, lead: RGB) !void {
    const eighths: usize = if (total == 0) 0 else @intCast(@as(u64, done) * width * 8 / total);
    const parts = [_][]const u8{ " ", "▏", "▎", "▍", "▌", "▋", "▊", "▉", "█" };
    try moveTo(w, x, y);
    try paint(w, lead, r.well, false);
    for (0..width) |i| try w.writeAll(parts[@min(8, eighths -| i * 8)]);
}

/// `bar`'s cells as text: `width` cells, `done` of `total` filled in eighths, full past `total`.
pub fn barText(buf: []u8, width: usize, done: u32, total: u32) []const u8 {
    const eighths: usize = if (total == 0) 0 else @intCast(@as(u64, done) * width * 8 / total);
    const steps = [_][]const u8{ " ", "▏", "▎", "▍", "▌", "▋", "▊", "▉", "█" };
    var w: Writer = .fixed(buf);
    for (0..width) |i| w.writeAll(steps[@min(8, eighths -| i * 8)]) catch break;
    return w.buffered();
}

/// Off until the live-glyphs stack's last step turns it on: until then a spinner is the turning
/// circle it was.
pub const live_glyphs = false;

const braille_turn = [_]u21{ '⠋', '⠙', '⠹', '⠸', '⠼', '⠴', '⠦', '⠧', '⠇', '⠏' };
const circle_turn = [_]u21{ '◐', '◓', '◑', '◒' };

/// Whether the frame being drawn put a spinner on screen, so the loop keeps turning it.
pub var spun = false;

/// The one spinner's glyph at `now_ms`: every spinner shows the same frame. It stands on its first
/// frame without motion.
pub fn spinner(now_ms: i64, motion: bool) u21 {
    const turn: []const u21 = if (live_glyphs) &braille_turn else &circle_turn;
    const step_ms: i64 = if (live_glyphs) 100 else 200;
    if (!motion) return turn[0];
    return turn[@intCast(@mod(@divFloor(now_ms, step_ms), @as(i64, @intCast(turn.len))))];
}

/// The spinner at (`x`, `y`) in `fg` on `bg`, bold.
pub fn spin(w: *Writer, x: usize, y: usize, now_ms: i64, motion: bool, fg: RGB, bg: RGB) !void {
    var buf: [4]u8 = undefined;
    const n = std.unicode.utf8Encode(spinner(now_ms, motion), &buf) catch unreachable;
    spun = true;
    try say(w, x, y, buf[0..n], fg, bg, true);
}

/// `samples` as a braille sparkline `cells` wide, two samples a cell and four dots tall, scaled
/// so `max` fills a cell. The newest is at the right; cells with no sample yet are blank. A
/// sample above nothing shows at least one dot.
pub fn braille(buf: []u8, samples: []const u32, max: u32, cells: usize) []const u8 {
    const left_dots = [_]u8{ 0x40, 0x04, 0x02, 0x01 };
    const right_dots = [_]u8{ 0x80, 0x20, 0x10, 0x08 };
    const shown = samples[samples.len -| cells * 2..];
    const missing = cells * 2 - shown.len;
    var n: usize = 0;
    for (0..cells) |c| {
        var bits: u8 = 0;
        for (0..2) |side| {
            const slot = c * 2 + side;
            if (slot < missing) continue;
            const h = dots(shown[slot - missing], max);
            const col = if (side == 0) &left_dots else &right_dots;
            for (col[0..h]) |bit| bits |= bit;
        }
        n += std.unicode.utf8Encode(@as(u21, 0x2800) + bits, buf[n..]) catch break;
    }
    return buf[0..n];
}

fn dots(v: u32, max: u32) usize {
    if (v == 0 or max == 0) return 0;
    return @min(4, @max(1, (@as(u64, v) * 4 + max / 2) / max));
}

/// `samples` as a block sparkline `cells` wide, `▁` to `█`, one sample a cell, scaled so `max` is
/// `█`. The newest is at the right; cells with no sample yet are spaces. Nothing is `▁` and any
/// sample above it is at least `▂`.
pub fn blocks(buf: []u8, samples: []const u32, max: u32, cells: usize) []const u8 {
    const glyphs = [_][]const u8{ "▁", "▂", "▃", "▄", "▅", "▆", "▇", "█" };
    const shown = samples[samples.len -| cells..];
    var n: usize = 0;
    for (0..cells - shown.len) |_| {
        buf[n] = ' ';
        n += 1;
    }
    for (shown) |v| {
        const at: usize = if (v == 0 or max == 0) 0 else @min(7, @max(1, (@as(u64, v) * 7 + max - 1) / max));
        @memcpy(buf[n..][0..glyphs[at].len], glyphs[at]);
        n += glyphs[at].len;
    }
    return buf[0..n];
}

/// A gauge's last `n` readings for a sparkline, one for each `bucket_s` seconds, oldest first. A
/// reading in the bucket of the last one replaces it; buckets with no reading repeat the one
/// before, so a quiet board draws a flat line rather than squeezing time.
pub fn Samples(comptime n: usize) type {
    return struct {
        const Self = @This();
        pub const bucket_s = 30;

        vals: [n]u32 = undefined,
        len: usize = 0,
        bucket: i64 = 0,

        /// Reading `v` at `epoch` seconds.
        pub fn take(s: *Self, epoch: i64, v: u32) void {
            const b = @divFloor(epoch, bucket_s);
            if (s.len > 0 and b <= s.bucket) {
                s.vals[s.len - 1] = v;
                return;
            }
            if (s.len > 0) for (0..@intCast(@min(b - s.bucket - 1, n))) |_| s.push(s.vals[s.len - 1]);
            s.push(v);
            s.bucket = b;
        }

        fn push(s: *Self, v: u32) void {
            if (s.len == n) {
                std.mem.copyForwards(u32, s.vals[0 .. n - 1], s.vals[1..n]);
                s.len -= 1;
            }
            s.vals[s.len] = v;
            s.len += 1;
        }

        /// The readings, oldest first.
        pub fn items(s: *const Self) []const u32 {
            return s.vals[0..s.len];
        }
    };
}

/// A window `width` by `h` at (`x`, `y`) on the ground: a panel boxed in line-drawing cells, its
/// title and count in the top border (`┌─ ◆ title │ N ──┐`). A focused window's border and
/// diamond are the text's grey, another's dim. The cell after its right edge is the gap to the
/// next window.
pub fn window(w: *Writer, r: Roles, x: usize, y: usize, width: usize, h: usize, title: []const u8, count: ?usize, focused: bool) !void {
    if (width < 6 or h < 2) return;
    const edge = if (focused) r.text else r.dim;
    try paint(w, r.text, r.panel, false);
    for (y..y + h) |yy| {
        try moveTo(w, x, yy);
        try spaces(w, width);
    }
    var nbuf: [20]u8 = undefined;
    const tally = if (count) |n| std.fmt.bufPrint(&nbuf, " │ {d}", .{n}) catch "" else "";
    var named_buf: [256]u8 = undefined;
    const named = text_mod.cut(&named_buf, title, width -| (7 + text_mod.cells(tally)));
    try moveTo(w, x, y);
    try paint(w, edge, r.panel, false);
    try w.writeAll("┌─ ");
    try paint(w, edge, r.panel, false);
    try w.writeAll("◆ ");
    try paint(w, r.text, r.panel, true);
    try w.writeAll(named);
    try paint(w, r.dim, r.panel, false);
    try w.writeAll(tally);
    try paint(w, edge, r.panel, false);
    try w.writeAll(" ");
    const used = 6 + text_mod.cells(named) + text_mod.cells(tally);
    for (used..width - 1) |_| try w.writeAll("─");
    try w.writeAll("┐");
    for (y + 1..y + h - 1) |yy| {
        try moveTo(w, x, yy);
        try w.writeAll("│");
        try moveTo(w, x + width - 1, yy);
        try w.writeAll("│");
    }
    try moveTo(w, x, y + h - 1);
    try w.writeAll("└");
    for (0..width - 2) |_| try w.writeAll("─");
    try w.writeAll("┘");
}

/// A title bar `width` cells wide at (`x`, `y`): `◆ name`, and, focused, the bar raised and
/// striped `═══` in half-strength amber to its end; what sits on it is drawn after.
pub fn titleBar(w: *Writer, r: Roles, x: usize, y: usize, width: usize, name: []const u8, focused: bool) !void {
    const face = if (focused) r.raised else r.tile;
    try moveTo(w, x, y);
    try paint(w, r.text, face, false);
    try spaces(w, width);
    try moveTo(w, x + 1, y);
    try paint(w, if (focused) r.accent else r.dim, face, false);
    try w.writeAll("◆ ");
    try paint(w, if (focused) r.text else r.dim, face, true);
    var named_buf: [256]u8 = undefined;
    const named = text_mod.cut(&named_buf, name, width -| 4);
    try w.writeAll(named);
    const from = x + 3 + text_mod.cells(named) + 1;
    if (focused and from < x + width) {
        try moveTo(w, from, y);
        try paint(w, r.accent.mix(r.raised, 0.5), face, false);
        for (from..x + width) |_| try w.writeAll("═");
    }
}

/// A row `width` cells wide on the ground, under a title bar, that tabs are drawn on.
pub fn tabRow(w: *Writer, r: Roles, x: usize, y: usize, width: usize) !void {
    try moveTo(w, x, y);
    try paint(w, r.text, r.ground, false);
    try spaces(w, width);
}

/// A tab with `label` as it reads (padded) at (`x`, `y`): the current one is the panel, so it joins
/// the window below it, and the others are tiles.
pub fn tab(w: *Writer, r: Roles, x: usize, y: usize, label: []const u8, current: bool, quiet: bool) !void {
    try moveTo(w, x, y);
    try paint(w, if (current) r.text else if (quiet) r.queued else r.dim, if (current) r.panel else r.tile, current);
    try w.writeAll(label);
}

/// A button of the title bar with `label` as it reads: raised, in `fg`, or, `filled`, `fg` is the
/// face and the words are ink.
pub fn headButton(w: *Writer, r: Roles, x: usize, y: usize, label: []const u8, fg: RGB, filled: bool) !void {
    try moveTo(w, x, y);
    try paint(w, if (filled) r.on_accent else fg, if (filled) fg else r.raised, filled);
    try w.writeAll(label);
}

pub const unset: RGB = .{ .r = 1, .g = 2, .b = 3 };

pub const Cell = struct { cp: u21, fg: RGB, bg: RGB, bold: bool };

/// The cell at (`x`, `y`) of `frame` drawn on a 120 by 40 terminal; a colour never set is `unset`.
pub fn probe(frame: []const u8, x: usize, y: usize) !Cell {
    const gpa = std.testing.allocator;
    var term: vt.Terminal = try .init(std.testing.io, gpa, .{ .cols = 120, .rows = 40, .max_scrollback_bytes = 0 });
    defer term.deinit(gpa);
    var stream = term.vtStream();
    defer stream.deinit();
    stream.nextSlice(frame);
    var state: vt.RenderState = .empty;
    defer state.deinit(gpa);
    try state.update(gpa, &term);
    const line = state.row_data.items(.cells)[state.viewportStart() + y];
    const style = report.cellStyle(line, x);
    const raw = line.items(.raw)[x];
    const rgb = struct {
        fn of(c: vt.Style.Color) RGB {
            return switch (c.value()) {
                .rgb => |v| .{ .r = v.r, .g = v.g, .b = v.b },
                else => unset,
            };
        }
    };
    return .{
        .cp = if (raw.hasText()) raw.content.codepoint.data else ' ',
        .fg = rgb.of(style.fg_color),
        .bg = rgb.of(style.bg_color),
        .bold = style.flags.bold,
    };
}

pub const palette =
    \\PALETTE_AMBER=#FFB000
    \\PALETTE_BG=#000000
    \\PALETTE_CYAN=#33C7FF
    \\PALETTE_GREY=#C7C7C7
    \\PALETTE_INK=#0A0A0A
    \\PALETTE_MOSS=#62A562
    \\PALETTE_PINK=#F06FB6
    \\PALETTE_RED=#FF7575
    \\PALETTE_SURFACE0=#0D0D0D
    \\PALETTE_SURFACE2=#141414
    \\PALETTE_SURFACE3=#1A1A1A
    \\PALETTE_SURFACE4=#2A2A2A
    \\PALETTE_VIOLET=#B98AFF
;

pub fn roles() Roles {
    return Roles.parse(palette).?;
}

pub fn expectCell(frame: []const u8, x: usize, y: usize, cp: u21, fg: RGB, bg: RGB) !void {
    const got = try probe(frame, x, y);
    try std.testing.expectEqual(cp, got.cp);
    try std.testing.expectEqual(fg, got.fg);
    try std.testing.expectEqual(bg, got.bg);
}

test "the roles come from the palette's names, dim stays readable on a tile, and a missing colour is no roles" {
    const r = roles();
    try std.testing.expectEqual(RGB{ .r = 0x0D, .g = 0x0D, .b = 0x0D }, r.ground);
    try std.testing.expectEqual(RGB{ .r = 0x2A, .g = 0x2A, .b = 0x2A }, r.raised);
    try std.testing.expect(!std.meta.eql(r.repo[1], r.you));
    try std.testing.expect(!std.meta.eql(r.repo[1], r.repo[2]));
    for ([_]RGB{ r.ground, r.panel, r.tile, r.raised }) |face| try std.testing.expect(color.contrast(r.repo[1], face) >= color.floor);
    try std.testing.expectEqual(r.repo[0], r.accent);
    try std.testing.expect(color.contrast(r.dim, r.tile) >= color.floor);
    try std.testing.expect(color.contrast(r.dim, r.tile) < color.contrast(r.text, r.tile));
    try std.testing.expectEqual(@as(?Roles, null), Roles.parse("PALETTE_AMBER=#FFB000\n"));
}

test "a window is a box of line-drawing cells with its title and count in the top border" {
    const r = roles();
    var buf: [4096]u8 = undefined;
    var w: Writer = .fixed(&buf);
    try window(&w, r, 10, 3, 30, 6, "todo", 12, false);
    const f = w.buffered();
    try expectCell(f, 10, 3, '┌', r.dim, r.panel);
    try expectCell(f, 13, 3, '◆', r.dim, r.panel);
    try expectCell(f, 15, 3, 't', r.text, r.panel);
    try expectCell(f, 20, 3, '│', r.dim, r.panel);
    try expectCell(f, 22, 3, '1', r.dim, r.panel);
    try expectCell(f, 30, 3, '─', r.dim, r.panel);
    try expectCell(f, 39, 3, '┐', r.dim, r.panel);
    try expectCell(f, 10, 5, '│', r.dim, r.panel);
    try expectCell(f, 39, 5, '│', r.dim, r.panel);
    try expectCell(f, 12, 5, ' ', r.text, r.panel);
    try expectCell(f, 10, 8, '└', r.dim, r.panel);
    try expectCell(f, 25, 8, '─', r.dim, r.panel);
    try expectCell(f, 39, 8, '┘', r.dim, r.panel);
    try expectCell(f, 40, 4, ' ', unset, unset);
    try expectCell(f, 10, 9, ' ', unset, unset);
}

test "a window's top row is one border from corner to corner with its title in it" {
    const r = roles();
    var buf: [4096]u8 = undefined;
    var w: Writer = .fixed(&buf);
    try window(&w, r, 0, 0, 40, 5, "your move", 2, false);
    const f = w.buffered();
    const row = "┌─ ◆ your move │ 2 ────────────────────┐";
    var it = std.unicode.Utf8View.initUnchecked(row).iterator();
    var x: usize = 0;
    while (it.nextCodepoint()) |cp| : (x += 1) {
        try std.testing.expectEqual(cp, (try probe(f, x, 0)).cp);
        try std.testing.expectEqual(r.panel, (try probe(f, x, 0)).bg);
    }
    try std.testing.expectEqual(@as(usize, 40), x);
}

test "a window's title is the text's, focused or not, and a focused one's border is too" {
    const r = roles();
    var buf: [4096]u8 = undefined;
    var w: Writer = .fixed(&buf);
    try window(&w, r, 0, 0, 30, 5, "doing", null, true);
    const f = w.buffered();
    try expectCell(f, 0, 0, '┌', r.text, r.panel);
    try expectCell(f, 3, 0, '◆', r.text, r.panel);
    try expectCell(f, 5, 0, 'd', r.text, r.panel);
    try expectCell(f, 29, 0, '┐', r.text, r.panel);
    try expectCell(f, 0, 2, '│', r.text, r.panel);
    try expectCell(f, 29, 4, '┘', r.text, r.panel);
}

test "a chip is a lead bar and its words on raised, and a filled one is its colour with ink" {
    const r = roles();
    var buf: [512]u8 = undefined;
    var w: Writer = .fixed(&buf);
    try std.testing.expectEqual(@as(usize, 6), try chip(&w, r, 5, 2, "opus", r.checking, false));
    try std.testing.expectEqual(@as(usize, 6), try chip(&w, r, 5, 4, "asks", r.you, true));
    const f = w.buffered();
    try expectCell(f, 5, 2, '▎', r.checking, r.raised);
    try expectCell(f, 6, 2, 'o', r.text, r.raised);
    try expectCell(f, 10, 2, ' ', r.text, r.raised);
    try expectCell(f, 5, 4, '▎', r.you, r.you);
    try expectCell(f, 6, 4, 'a', r.on_accent, r.you);
    try std.testing.expect((try probe(f, 6, 4)).bold);
}

test "a button has its key in amber, a primary is filled amber, and both cast a shadow" {
    const r = roles();
    var buf: [1024]u8 = undefined;
    var w: Writer = .fixed(&buf);
    try std.testing.expectEqual(@as(usize, 9), try button(&w, r, 2, 1, "g", "give", false, r.tile));
    try std.testing.expectEqual(@as(usize, 10), try button(&w, r, 2, 6, "⏎", "start", true, r.tile));
    const f = w.buffered();
    try expectCell(f, 2, 1, ' ', r.text, r.raised);
    try expectCell(f, 3, 1, 'g', r.accent, r.raised);
    try expectCell(f, 5, 1, 'g', r.text, r.raised);
    try expectCell(f, 9, 1, ' ', r.text, r.raised);
    try expectCell(f, 10, 1, '▌', r.well, r.tile);
    try expectCell(f, 3, 2, '▀', r.well, r.tile);
    try expectCell(f, 3, 6, '⏎', r.on_accent, r.accent);
    try expectCell(f, 5, 6, 's', r.on_accent, r.accent);
    try expectCell(f, 11, 7, '▀', r.well, r.tile);
}

test "the switch is amber with the knob right when on, and the well with it left when off" {
    const r = roles();
    var buf: [512]u8 = undefined;
    var w: Writer = .fixed(&buf);
    try std.testing.expectEqual(@as(usize, 9), try toggle(&w, r, 0, 0, "auto", true, r.tile));
    try std.testing.expectEqual(@as(usize, 9), try toggle(&w, r, 0, 2, "auto", false, r.tile));
    const f = w.buffered();
    try expectCell(f, 0, 0, 'a', r.text, r.tile);
    try expectCell(f, 5, 0, '▐', r.accent, r.tile);
    try expectCell(f, 6, 0, ' ', r.on_accent, r.accent);
    try expectCell(f, 7, 0, '●', r.on_accent, r.accent);
    try expectCell(f, 8, 0, '▌', r.accent, r.tile);
    try expectCell(f, 5, 2, '▐', r.well, r.tile);
    try expectCell(f, 6, 2, '●', r.text, r.well);
    try expectCell(f, 7, 2, ' ', r.text, r.well);
    try expectCell(f, 8, 2, '▌', r.well, r.tile);
}

test "a bar fills its cells left to right in eighths on a track in the well" {
    const r = roles();
    var buf: [512]u8 = undefined;
    var w: Writer = .fixed(&buf);
    try bar(&w, r, 4, 1, 10, 5, 8, r.repo[2]);
    const f = w.buffered();
    try expectCell(f, 4, 1, '█', r.repo[2], r.well);
    try expectCell(f, 9, 1, '█', r.repo[2], r.well);
    try expectCell(f, 10, 1, '▎', r.repo[2], r.well);
    try expectCell(f, 11, 1, ' ', r.repo[2], r.well);
    try expectCell(f, 13, 1, ' ', r.repo[2], r.well);
}

/// A frame drawn on a 120 by 40 terminal, one codepoint a cell, for tests that read where text sits.
pub const Grid = struct {
    cps: [40][120]u21,
    bgs: [40][120]RGB,

    pub fn init(frame: []const u8) !Grid {
        const gpa = std.testing.allocator;
        var term: vt.Terminal = try .init(std.testing.io, gpa, .{ .cols = 120, .rows = 40, .max_scrollback_bytes = 0 });
        defer term.deinit(gpa);
        var stream = term.vtStream();
        defer stream.deinit();
        stream.nextSlice(frame);
        var state: vt.RenderState = .empty;
        defer state.deinit(gpa);
        try state.update(gpa, &term);
        var g: Grid = .{ .cps = undefined, .bgs = undefined };
        for (0..40) |y| {
            const row = state.row_data.items(.cells)[state.viewportStart() + y];
            const cells = row.items(.raw);
            for (0..120) |x| {
                g.cps[y][x] = if (cells[x].hasText()) cells[x].content.codepoint.data else ' ';
                g.bgs[y][x] = switch (report.cellStyle(row, x).bg_color.value()) {
                    .rgb => |v| .{ .r = v.r, .g = v.g, .b = v.b },
                    else => unset,
                };
            }
        }
        return g;
    }

    /// The column of the first `needle` on row `y` in [`from`, `to`), or null.
    pub fn find(g: *const Grid, y: usize, from: usize, to: usize, needle: []const u8) ?usize {
        var at = from;
        while (at < to) : (at += 1) {
            var it = std.unicode.Utf8View.initUnchecked(needle).iterator();
            var x = at;
            const hit = while (it.nextCodepoint()) |cp| : (x += 1) {
                if (x >= to or g.cps[y][x] != cp) break false;
            } else true;
            if (hit) return at;
        }
        return null;
    }

    /// Row `y`, columns [`from`, `to`), as text.
    pub fn line(g: *const Grid, buf: []u8, y: usize, from: usize, to: usize) []const u8 {
        var n: usize = 0;
        for (from..@min(to, 120)) |x| n += std.unicode.utf8Encode(g.cps[y][x], buf[n..]) catch break;
        return buf[0..n];
    }
};

test "every spinner shows the one frame of the moment, and stands on its first without motion" {
    try std.testing.expectEqual(spinner(0, true), spinner(99, true));
    try std.testing.expect(spinner(0, true) != spinner(if (live_glyphs) 100 else 200, true));
    try std.testing.expectEqual(spinner(0, true), spinner(if (live_glyphs) 1000 else 800, true));
    try std.testing.expectEqual(spinner(0, true), spinner(12345, false));
}

test "a braille sparkline puts two samples in a cell, scaled to its max, the newest at the right" {
    var buf: [64]u8 = undefined;
    // 0 and 4 of 4: an empty left column and a full right one; 2 and 1: two dots and one
    try std.testing.expectEqualStrings("⢸⣄", braille(&buf, &.{ 0, 4, 2, 1 }, 4, 2));
    // a reading over max holds at the top, and one far under it still shows a dot
    try std.testing.expectEqualStrings("⣿⣀", braille(&buf, &.{ 9, 9, 1, 1 }, 4, 2));
    try std.testing.expectEqualStrings("⣀", braille(&buf, &.{ 1, 1 }, 100, 1));
    // too few samples: blank cells on the left; too many: the oldest are left out
    try std.testing.expectEqualStrings("⠀⣿", braille(&buf, &.{ 4, 4 }, 4, 2));
    try std.testing.expectEqualStrings("⣿", braille(&buf, &.{ 0, 0, 4, 4 }, 4, 1));
    try std.testing.expectEqualStrings("⠀⠀", braille(&buf, &.{ 3, 3, 3, 3 }, 0, 2));
}

test "a block sparkline is one sample a cell, nothing is the floor and any landing shows above it" {
    var buf: [64]u8 = undefined;
    try std.testing.expectEqualStrings("▁▂▅█", blocks(&buf, &.{ 0, 1, 9, 18 }, 18, 4));
    try std.testing.expectEqualStrings("  ▁█", blocks(&buf, &.{ 0, 5 }, 5, 4));
    try std.testing.expectEqualStrings("▁█", blocks(&buf, &.{ 7, 7, 0, 5 }, 5, 2));
}

test "samples keep one reading a bucket, repeat the last over a quiet stretch, and drop the oldest" {
    var s: Samples(4) = .{};
    s.take(0, 1);
    s.take(10, 2);
    try std.testing.expectEqualSlices(u32, &.{2}, s.items());
    s.take(30, 3);
    s.take(120, 5);
    try std.testing.expectEqualSlices(u32, &.{ 3, 3, 3, 5 }, s.items());
    s.take(125, 6);
    try std.testing.expectEqualSlices(u32, &.{ 3, 3, 3, 6 }, s.items());
    s.take(10_000, 7);
    try std.testing.expectEqualSlices(u32, &.{ 6, 6, 6, 7 }, s.items());
    // a clock that steps back replaces the last reading
    s.take(5, 8);
    try std.testing.expectEqualSlices(u32, &.{ 6, 6, 6, 8 }, s.items());
}

test "a pick row is the pick ground with ▌ when its area has the keys, raised with none when it rests, and the panel when it is no pick" {
    const r = roles();
    var buf: [4096]u8 = undefined;
    var w: Writer = .fixed(&buf);
    try std.testing.expectEqual(r.pick, try pickRow(&w, r, 2, 1, 10, .focused));
    try std.testing.expectEqual(r.raised, try pickRow(&w, r, 2, 2, 10, .resting));
    try std.testing.expectEqual(r.panel, try pickRow(&w, r, 2, 3, 10, .none));
    const f = w.buffered();
    try expectCell(f, 2, 1, '▌', r.accent, r.pick);
    try expectCell(f, 11, 1, ' ', r.pick, r.pick);
    try expectCell(f, 2, 2, ' ', r.raised, r.raised);
    try expectCell(f, 11, 2, ' ', r.raised, r.raised);
    try expectCell(f, 2, 3, ' ', r.panel, r.panel);
}
