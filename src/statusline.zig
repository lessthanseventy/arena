//! The plan's top line as a statusline: auto's slots, the gates, the CPU and the heat as chips on
//! the raised ground (`▐ … ▌`). A chip keeps its width while what it says changes, idle or busy, so
//! nothing beside it moves; zero is dim and only a working one turns.
const std = @import("std");
const parts = @import("parts.zig");

/// What a segment is inked in, resolved against the roles where it is drawn.
pub const Tone = union(enum) {
    dim,
    text,
    auto,
    gate,
    cpu,
    /// The machine over what it is held to: the human's amber.
    over,
    /// A repo's hue, by its place in `Roles.repo_names`.
    repo: u8,
    /// Landings: made, and holding.
    landed,
    /// The chip's end caps, on the line's ground.
    cap,
    /// The cell between two chips, on the line's ground.
    gap,
};

pub const Seg = struct { at: u16, len: u16, tone: Tone };

/// A run of chips as segments of one text. Built in place by the functions below and never copied:
/// `plain` is the whole text, which is what the head lays out and hit-tests.
pub const Chips = struct {
    segs: [40]Seg = undefined,
    n: usize = 0,
    bytes: [480]u8 = undefined,
    len: usize = 0,
    cells: usize = 0,
    /// Whether a spinner is in it, so the loop keeps turning it.
    spins: bool = false,

    pub fn plain(c: *const Chips) []const u8 {
        return c.bytes[0..c.len];
    }

    pub fn text(c: *const Chips, s: Seg) []const u8 {
        return c.bytes[s.at..][0..s.len];
    }

    pub fn items(c: *const Chips) []const Seg {
        return c.segs[0..c.n];
    }

    pub fn reset(c: *Chips) void {
        c.n = 0;
        c.len = 0;
        c.cells = 0;
        c.spins = false;
    }

    fn say(c: *Chips, tone: Tone, comptime fmt: []const u8, args: anytype) void {
        const out = std.fmt.bufPrint(c.bytes[c.len..], fmt, args) catch return;
        c.add(tone, out.len);
    }

    /// The `n` bytes after `len`, already written, as one segment.
    fn add(c: *Chips, tone: Tone, n: usize) void {
        if (c.n == c.segs.len) return;
        c.segs[c.n] = .{ .at = @intCast(c.len), .len = @intCast(n), .tone = tone };
        c.n += 1;
        c.cells += std.unicode.utf8CountCodepoints(c.bytes[c.len..][0..n]) catch n;
        c.len += n;
    }

    fn run(c: *Chips, tone: Tone, glyph: []const u8, n: usize) void {
        var at = c.len;
        for (0..n) |_| {
            if (at + glyph.len > c.bytes.len) break;
            @memcpy(c.bytes[at..][0..glyph.len], glyph);
            at += glyph.len;
        }
        if (at > c.len) c.add(tone, at - c.len);
    }
};

const pad_cells = "                                        ";

fn digits(v: u32) usize {
    return std.fmt.count("{d}", .{v});
}

fn padFor(v: u32, wide: u32) []const u8 {
    return pad_cells[0..@min(pad_cells.len, digits(wide) -| digits(v))];
}

/// The most slots drawn as cells.
const max_slots = 12;

pub const Auto = struct {
    working: u32,
    cap: u32,
    tools: ?struct { working: u32, cap: u32 } = null,
    /// Slots in use by the repo of that place in `Roles.repo_names`.
    by_repo: [5]u32 = @splat(0),
};

/// Auto's chip: the spinner while any slot builds (a dim `◦` when none), `auto`, a cell a slot,
/// each used one in its repo's hue, then `3/6` and, with room, `· tools 3/12`.
pub fn auto(c: *Chips, in: Auto, glyph: u21, with_tools: bool) void {
    c.reset();
    const live = in.working > 0;
    const tone: Tone = if (live) .auto else .dim;
    c.say(.cap, "▐", .{});
    if (live) {
        c.spins = true;
        c.say(tone, " {u} auto ", .{glyph});
    } else c.say(tone, " ◦ auto ", .{});
    const cells: usize = @min(in.cap, max_slots);
    var left: usize = @min(in.working, cells);
    for (in.by_repo, 0..) |n, i| {
        const k = @min(n, left);
        c.run(.{ .repo = @intCast(i) }, "▰", k);
        left -= k;
    }
    c.run(.text, "▰", left);
    c.run(.dim, "▱", cells -| @min(in.working, cells));
    c.say(tone, " {s}{d}/{d}", .{ padFor(in.working, in.cap), in.working, in.cap });
    if (with_tools) if (in.tools) |t| c.say(tone, " · tools {s}{d}/{d}", .{ padFor(t.working, t.cap), t.working, t.cap });
    c.say(tone, " ", .{});
    c.say(.cap, "▌", .{});
}

/// Auto's chip asking "turn off?", as wide as `width` cells.
pub fn autoAsk(c: *Chips, width: usize) void {
    const ask = "◐ turn off?";
    c.reset();
    c.say(.cap, "▐", .{});
    const inner = width -| 2;
    const pad = inner -| (std.unicode.utf8CountCodepoints(ask) catch 0) - 2;
    c.say(.auto, " {s}{s} ", .{ ask, pad_cells[0..@min(pad, pad_cells.len)] });
    c.say(.cap, "▌", .{});
}

fn gates(c: *Chips, n: u32, glyph: u21) void {
    const tone: Tone = if (n > 0) .gate else .dim;
    c.say(.cap, "▐", .{});
    if (n > 0) {
        c.spins = true;
        c.say(tone, " {u} {s}{d} gates ", .{ glyph, padFor(n, 10), n });
    } else c.say(tone, " ◦ {s}{d} gates ", .{ padFor(0, 10), n });
    c.say(.cap, "▌", .{});
}

/// The load pads to three digits, so a load of more digits than its target does not widen the chip.
const cpu_wide = 999;

/// A reading of the machine against what it is held to: `CPU ⣀⣄⣤⣶⣿⣿ 20/24`.
fn cpu(c: *Chips, load: u32, target: u32, seen: []const u32, busy: bool, over: bool, spark: bool) void {
    const tone: Tone = if (over) .over else if (busy) .cpu else .dim;
    var buf: [32]u8 = undefined;
    c.say(.cap, "▐", .{});
    if (spark) c.say(tone, " CPU {s} {s}{d}/{d} ", .{ parts.braille(&buf, seen, target, 6), padFor(load, cpu_wide), load, target }) else c.say(tone, " CPU {s}{d}/{d} ", .{ padFor(load, cpu_wide), load, target });
    c.say(.cap, "▌", .{});
}

fn heat(c: *Chips, temp: u32, seen: []const u32, busy: bool) void {
    var buf: [16]u8 = undefined;
    c.say(.cap, "▐", .{});
    c.say(if (busy) .text else .dim, " {s} {s}{d}° ", .{ parts.braille(&buf, seen, 100, 3), padFor(temp, 100), temp });
    c.say(.cap, "▌", .{});
}

/// Today's landings with the last hours' as blocks, `✓ 4 today ▁▂▃▄▅█`, then the release being
/// built when there is one. Dim while nothing has landed today or in the hours shown.
pub fn landed(c: *Chips, today: usize, hours: [parts_hours]u32, release: []const u8) void {
    c.reset();
    var most: u32 = 0;
    for (hours) |h| most = @max(most, h);
    var buf: [parts_hours * 3]u8 = undefined;
    c.say(.cap, "▐", .{});
    c.say(if (today > 0 or most > 0) .landed else .dim, " ✓ {s}{d} today {s} ", .{ padFor(@intCast(today), landed_wide), today, parts.blocks(&buf, &hours, most, parts_hours) });
    c.say(.cap, "▌", .{});
    if (release.len > 0) {
        c.say(.gap, " ", .{});
        c.say(.dim, "{s}", .{release});
    }
}

const parts_hours = 6;

/// The count pads to three digits, so a busier day does not widen the chip.
const landed_wide = 999;

pub const Machine = struct {
    /// Gates running.
    gates: u32,
    /// Whether anything is being built or gated: the rest of the chips are dim while nothing is.
    busy: bool,
    /// The load is above its target.
    over: bool = false,
    load: ?u32 = null,
    target: ?u32 = null,
    load_seen: []const u32 = &.{},
    temp: ?u32 = null,
    heat_seen: []const u32 = &.{},
};

/// The machine's chips: gates, the CPU against its target, the heat. Compact drops the heat and
/// the CPU's sparkline.
pub fn machine(c: *Chips, in: Machine, glyph: u21, compact: bool) void {
    c.reset();
    gates(c, in.gates, glyph);
    if (in.load) |load| if (in.target) |target| {
        c.say(.gap, " ", .{});
        cpu(c, load, target, in.load_seen, in.busy, in.over, !compact);
    };
    if (!compact) if (in.temp) |temp| {
        c.say(.gap, " ", .{});
        heat(c, temp, in.heat_seen, in.busy);
    };
}

fn toneOf(c: *const Chips, i: usize) Tone {
    return c.segs[i].tone;
}

test "auto's chip fills a slot a cell in its repo's hue, and spins while one builds" {
    var c: Chips = .{};
    auto(&c, .{ .working = 3, .cap = 6, .tools = .{ .working = 3, .cap = 12 }, .by_repo = .{ 1, 2, 0, 0, 0 } }, '⠋', true);
    try std.testing.expectEqualStrings("▐ ⠋ auto ▰▰▰▱▱▱ 3/6 · tools  3/12 ▌", c.plain());
    try std.testing.expect(c.spins);
    // the cap, the spinner and name, a run for arena, one for babylon, the free ones
    try std.testing.expectEqual(Tone{ .repo = 0 }, toneOf(&c, 2));
    try std.testing.expectEqualStrings("▰", c.text(c.segs[2]));
    try std.testing.expectEqual(Tone{ .repo = 1 }, toneOf(&c, 3));
    try std.testing.expectEqualStrings("▰▰", c.text(c.segs[3]));
    try std.testing.expectEqual(Tone.dim, toneOf(&c, 4));
}

test "a working slot of no known repo is drawn in text, and slots past the cells are not drawn" {
    var c: Chips = .{};
    auto(&c, .{ .working = 2, .cap = 3, .by_repo = .{ 1, 0, 0, 0, 0 } }, '⠋', true);
    try std.testing.expectEqualStrings("▐ ⠋ auto ▰▰▱ 2/3 ▌", c.plain());
    try std.testing.expectEqual(Tone.text, toneOf(&c, 3));
    c.reset();
    auto(&c, .{ .working = 20, .cap = 20 }, '⠋', false);
    try std.testing.expectEqualStrings("▐ ⠋ auto ▰▰▰▰▰▰▰▰▰▰▰▰ 20/20 ▌", c.plain());
}

test "idle, auto's chip is dim, does not spin, and is as wide as it is busy" {
    var busy: Chips = .{};
    auto(&busy, .{ .working = 5, .cap = 6, .tools = .{ .working = 11, .cap = 12 } }, '⠋', true);
    var idle: Chips = .{};
    auto(&idle, .{ .working = 0, .cap = 6, .tools = .{ .working = 0, .cap = 12 } }, '⠋', true);
    try std.testing.expectEqualStrings("▐ ◦ auto ▱▱▱▱▱▱ 0/6 · tools  0/12 ▌", idle.plain());
    try std.testing.expect(!idle.spins);
    try std.testing.expectEqual(busy.cells, idle.cells);
    for (idle.items()[1..idle.n -| 1]) |s| try std.testing.expectEqual(Tone.dim, s.tone);
}

test "without room, auto's chip leaves its tools out" {
    var c: Chips = .{};
    auto(&c, .{ .working = 1, .cap = 6, .tools = .{ .working = 3, .cap = 12 } }, '⠋', false);
    try std.testing.expectEqualStrings("▐ ⠋ auto ▰▱▱▱▱▱ 1/6 ▌", c.plain());
}

test "asking to turn auto off is as wide as the chip it replaces" {
    var c: Chips = .{};
    auto(&c, .{ .working = 3, .cap = 6, .tools = .{ .working = 3, .cap = 12 } }, '⠋', true);
    const width = c.cells;
    autoAsk(&c, width);
    try std.testing.expectEqual(width, c.cells);
    try std.testing.expect(std.mem.indexOf(u8, c.plain(), "◐ turn off?") != null);
}

test "the machine's chips keep their widths from idle to busy" {
    var busy: Chips = .{};
    machine(&busy, .{ .gates = 2, .busy = true, .load = 20, .target = 24, .load_seen = &.{ 14, 16, 18, 21, 23, 24, 26, 25, 22, 20, 21, 20 }, .temp = 99, .heat_seen = &.{ 90, 94, 97, 99, 99, 99 } }, '⠋', false);
    try std.testing.expectEqualStrings("▐ ⠋  2 gates ▌ ▐ CPU ⣴⣾⣿⣿⣷⣷  20/24 ▌ ▐ ⣿⣿⣿  99° ▌", busy.plain());
    var idle: Chips = .{};
    machine(&idle, .{ .gates = 0, .busy = false, .load = 2, .target = 24, .load_seen = &.{ 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2 }, .temp = 49, .heat_seen = &.{ 50, 49, 49 } }, '⠋', false);
    try std.testing.expectEqual(busy.cells, idle.cells);
    try std.testing.expect(!idle.spins);
    for (idle.items()) |s| switch (s.tone) {
        .cap, .gap, .dim => {},
        else => return error.IdleChipLit,
    };
}

test "the landings chip draws the hours as blocks in landed green, dim when none landed, and the release after" {
    var c: Chips = .{};
    landed(&c, 4, .{ 0, 1, 2, 4, 3, 8 }, "R1 363/446  81%");
    try std.testing.expectEqualStrings("▐ ✓   4 today ▁▂▃▅▄█ ▌ R1 363/446  81%", c.plain());
    try std.testing.expectEqual(Tone.landed, toneOf(&c, 1));
    try std.testing.expectEqual(Tone.dim, toneOf(&c, 4));
    var idle: Chips = .{};
    landed(&idle, 0, @splat(0), "");
    try std.testing.expectEqualStrings("▐ ✓   0 today ▁▁▁▁▁▁ ▌", idle.plain());
    try std.testing.expectEqual(Tone.dim, toneOf(&idle, 1));

    var busy: Chips = .{};
    landed(&busy, 268, .{ 5, 9, 12, 20, 31, 40 }, "");
    try std.testing.expectEqual(idle.cells, busy.cells);
    var yesterday: Chips = .{};
    landed(&yesterday, 0, .{ 0, 0, 0, 0, 0, 2 }, "");
    try std.testing.expectEqual(Tone.landed, toneOf(&yesterday, 1));
}

test "a board without load or heat has no CPU or heat chip, and compact leaves heat out" {
    var c: Chips = .{};
    machine(&c, .{ .gates = 1, .busy = true }, '⠋', false);
    try std.testing.expectEqualStrings("▐ ⠋  1 gates ▌", c.plain());
    c.reset();
    machine(&c, .{ .gates = 0, .busy = false, .load = 3, .target = 24, .load_seen = &.{ 3, 3 }, .temp = 50 }, '⠋', true);
    try std.testing.expectEqualStrings("▐ ◦  0 gates ▌ ▐ CPU   3/24 ▌", c.plain());
}

test "over its target the CPU chip is the human's amber, and a load of more digits than its target does not widen it" {
    var under: Chips = .{};
    machine(&under, .{ .gates = 0, .busy = true, .load = 9, .target = 24 }, '⠋', false);
    var over: Chips = .{};
    machine(&over, .{ .gates = 0, .busy = true, .over = true, .load = 120, .target = 24 }, '⠋', false);
    var amber = false;
    for (over.items()) |s| amber = amber or s.tone == .over;
    try std.testing.expect(amber);
    for (under.items()) |s| try std.testing.expect(s.tone != .over);
    try std.testing.expectEqual(under.cells, over.cells);
}
