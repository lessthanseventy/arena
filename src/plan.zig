//! Home's plan as rows: Needs you's items, then the tab's rail, and the pick over the rows that can
//! be picked. Everything shown is what babylon gave; what each tab lists is `tabs.zig`'s.
const std = @import("std");
const tickets = @import("board.zig");
const text_mod = @import("text.zig");

pub const max_rows = 320;

/// What a row is. The rail's things: a goal, what stands alone, an idea, a thing made; the rows of one:
/// a ticket in flight, in next, a goal's other step, a ticket to do, one kept in the backlog. Then
/// Needs you's items, headings, gaps and dim notes.
/// `group` is a goal's head in Making's list: it folds the goal's tickets and shows its rollup.
pub const Kind = enum { head, blank, note, need, goal, alone, idea, made, now, next, step, todo, backlog, line, entry, machine, group };
pub const Style = enum { normal, dim, heading, attention };

/// The plan's windows: Needs you's, a fixed slot at the top, and the tabs' frame under it.
pub const Window = enum { move, work, rail };

/// The most detail lines an opened row holds.
/// Room for a pane's own lines and the rows of every picture it can draw.
pub const max_detail = 24 + 6 * 25;

/// A line of an opened row's block: its text, where its label ends (the label is drawn dim) and
/// how many cells in it starts.
/// `size`: a `big` line's letters are two rows tall, and the `under` line after it is the row
/// they reach down into, where nothing is drawn.
/// A `picture` line is the first of the `rows` lines picture `pic` is drawn over.
pub const Line = struct { text: []const u8 = "", label: usize = 0, indent: u8 = 0, size: enum { plain, big, under, picture } = .plain, rows: u16 = 0, pic: u8 = 0 };

/// The detail lines of one ticket, which `win_detail.fill` fills.
pub const Lines = struct {
    items: [max_detail]Line = undefined,
    n: usize = 0,
    buf: [2048]u8 = undefined,
    used: usize = 0,

    pub fn add(l: *Lines, line: Line) void {
        if (l.n == l.items.len) return;
        l.items[l.n] = line;
        l.n += 1;
    }

    /// `fmt` printed into the lines' own space.
    pub fn print(l: *Lines, comptime fmt: []const u8, args: anytype) []const u8 {
        const out = std.fmt.bufPrint(l.buf[l.used..], fmt, args) catch return "";
        const start = l.used;
        l.used += out.len;
        return l.buf[start..l.used];
    }

    /// `text` broken at words into lines of `room` cells, each `indent` cells in.
    pub fn wrap(l: *Lines, text: []const u8, room: usize, indent: u8) void {
        var rest = text;
        while (rest.len > 0) {
            const part = text_mod.breakLine(rest, room);
            l.add(.{ .text = part.line, .indent = indent });
            rest = part.rest;
        }
    }

    /// The name of the thing a pane shows: `wrap`, or where the terminal sizes text (`big`) and
    /// the name fits two lines of it, the name at one and a half times the size.
    pub fn name(l: *Lines, text: []const u8, room: usize, indent: u8, big: bool) void {
        const letters = @import("parts.zig").bigRoom(room);
        // a long name in a narrow pane would fill the pane with itself
        if (!big or !text_mod.fitsTwoLines(text, letters)) return l.wrap(text, room, indent);
        var rest = text;
        while (rest.len > 0) {
            const part = text_mod.breakLine(rest, letters);
            l.add(.{ .text = part.line, .indent = indent, .size = .big });
            l.add(.{ .size = .under });
            rest = part.rest;
        }
    }

    /// `label` then `text` whole, broken at words over as many lines of `room` cells as it
    /// takes, the lines after the first in under the value.
    pub fn fieldWhole(l: *Lines, indent: u8, label: []const u8, text: []const u8, room: usize) void {
        var rest = text;
        var head = label;
        while (rest.len > 0) {
            const part = text_mod.breakLine(rest, @max(room -| 9, 8));
            l.add(.{ .text = l.print("{s: <9}{s}", .{ head, part.line }), .label = 9, .indent = indent });
            rest = part.rest;
            head = "";
        }
    }

    /// `label` then the value `fmt` prints, the values lined up.
    pub fn field(l: *Lines, indent: u8, label: []const u8, comptime fmt: []const u8, args: anytype) void {
        l.add(.{ .text = l.print("{s: <9}" ++ fmt, .{label} ++ args), .label = 9, .indent = indent });
    }
};

pub const Rect = struct { x: u16, y: u16, w: u16, h: u16 };

/// Rows of a window's slot that are not its body: the title bar, and the shadow's row.
pub const window_chrome = 2;
/// The blank rows between two windows of a column; it comes out of the lower window's height.
pub const gap = 1;

/// Where `win` sits on a plan area `w` by `h` cells: the tabs' frame fills it; Needs you's line
/// and the line of what is being made are not drawn, so their slots hold no rows.
pub fn slot(win: Window, w: u16, h: u16) Rect {
    return switch (win) {
        .move => .{ .x = 0, .y = 0, .w = w, .h = 0 },
        .work => work(w, h),
        .rail => .{ .x = 0, .y = 0, .w = w, .h = h },
    };
}

/// Where the line of what is being made sat: it is not drawn, so it holds no rows.
pub fn work(w: u16, _: u16) Rect {
    return .{ .x = 0, .y = 0, .w = w, .h = 0 };
}

test "the tabs' frame fills the plan, with no line over it" {
    const eq = std.testing.expectEqual;
    for ([_][2]u16{ .{ 220, 49 }, .{ 110, 49 }, .{ 120, 22 }, .{ 120, 10 } }) |size| {
        const rail = slot(.rail, size[0], size[1]);
        try eq(@as(u16, 0), slot(.move, size[0], size[1]).h);
        try eq(@as(u16, 0), work(size[0], size[1]).h);
        try eq(@as(u16, 0), rail.y);
        try eq(size[1], rail.h);
        try eq(size[0], rail.w);
    }
}

/// The first of `len` rows a window of `body` rows shows, the row at `at` kept in view with the
/// `card` rows of its card below it; a body too short for both keeps the row itself.
pub fn windowTop(at: usize, len: usize, body: usize, card: usize) usize {
    return @min((at + 1 + card) -| body, at, len -| body);
}

test "windowTop keeps the picked row in view, with its card below it when the body has room" {
    try std.testing.expectEqual(@as(usize, 0), windowTop(0, 10, 5, 2));
    try std.testing.expectEqual(@as(usize, 3), windowTop(5, 10, 5, 2));
    try std.testing.expectEqual(@as(usize, 5), windowTop(5, 10, 1, 2));
    try std.testing.expectEqual(@as(usize, 5), windowTop(5, 10, 2, 2));
    try std.testing.expectEqual(@as(usize, 4), windowTop(9, 10, 6, 2));
    try std.testing.expectEqual(@as(usize, 2), windowTop(2, 10, 5, 4));
}

pub const Row = struct {
    kind: Kind,
    /// Its place among the rows that can be picked; none for a heading, a note or a gap.
    pick: ?usize = null,
    ticket: ?u32 = null,
    style: Style = .normal,
    text: []const u8 = "",
    /// The index of what the row is among babylon's list of it (now, next, goals, ideas, made,
    /// the repos of not planned, Needs you), and of a goal's step its place in the goal.
    item: usize = 0,
    part: u16 = 0,
    count: usize = 0,
    win: Window = .rail,
    /// The epic of the goal a step row is a step of.
    under: ?u32 = null,
    /// Its name says what it is: the row shows no number.
    named: bool = false,
    /// A ticket of Making's list: its tag is its own goal and stack step, not the goal it waits behind.
    own: bool = false,
    /// Drawn under its own goal's head: the row does not name that goal again.
    headed: bool = false,
    /// How far down a chain of waits it is: its state is drawn indented under the one it waits on.
    depth: u8 = 0,
    /// A ticket that landed today, kept in Making's goal lists: drawn dim, with its total time.
    landed: bool = false,
    /// A step of a stack listed under it in a list its own stage is not: drawn dim.
    elsewhere: bool = false,
};

/// The place (from 1) in next of ticket `id`; none when it is not in next.
pub fn nextPlace(given: *const tickets.Plan, id: u32) ?usize {
    for (given.next, 1..) |item, place_n| if (item.ticket == id) return place_n;
    return null;
}

pub const Sheet = struct {
    rows: [max_rows]Row = undefined,
    n: usize = 0,
    picks: usize = 0,
    buf: [32 * 1024]u8 = undefined,
    used: usize = 0,
    /// The window rows are being added to.
    cur: Window = .rail,
    from: usize = 0,

    pub fn reset(s: *Sheet) void {
        s.n = 0;
        s.picks = 0;
        s.used = 0;
        s.cur = .rail;
        s.from = 0;
    }

    /// The rows of `win`: where they start and how many.
    pub fn span(s: *const Sheet, win: Window) struct { start: usize, len: usize } {
        var start: usize = s.n;
        var len: usize = 0;
        for (s.rows[0..s.n], 0..) |row, i| if (row.win == win) {
            if (len == 0) start = i;
            len += 1;
        };
        return .{ .start = start, .len = len };
    }

    /// The picks of `win`: the first and how many.
    pub fn pickRange(s: *const Sheet, win: Window) ?struct { first: usize, n: usize } {
        var first: ?usize = null;
        var n: usize = 0;
        for (s.rows[0..s.n]) |row| if (row.win == win) if (row.pick) |p| {
            if (first == null) first = p;
            n += 1;
        };
        return if (first) |f| .{ .first = f, .n = n } else null;
    }

    /// The row picked as `pick`.
    pub fn picked(s: *const Sheet, pick: usize) ?*const Row {
        for (s.rows[0..s.n]) |*row| if (row.pick == pick) return row;
        return null;
    }

    /// The index of the row picked as `pick`.
    pub fn rowOf(s: *const Sheet, pick: usize) ?usize {
        for (s.rows[0..s.n], 0..) |row, i| if (row.pick == pick) return i;
        return null;
    }

    /// `row` added to the window being filled; one with a pick takes the next.
    pub fn add(s: *Sheet, row: Row) void {
        if (s.n == s.rows.len) return;
        var r = row;
        r.win = s.cur;
        if (r.pick != null) {
            r.pick = s.picks;
            s.picks += 1;
        }
        s.rows[s.n] = r;
        s.n += 1;
    }

    pub fn print(s: *Sheet, comptime fmt: []const u8, args: anytype) []const u8 {
        const out = std.fmt.bufPrint(s.buf[s.used..], fmt, args) catch return "";
        const start = s.used;
        s.used += out.len;
        return s.buf[start..s.used];
    }

    /// Starts `win`'s rows.
    pub fn begin(s: *Sheet, win: Window) void {
        s.cur = win;
        s.from = s.n;
    }

    pub const IdeaState = enum { idea, planning, draft };

    /// An idea's state as one of the three drawn; one babylon names otherwise is a plain idea.
    pub fn ideaState(idea: tickets.Idea) IdeaState {
        return std.meta.stringToEnum(IdeaState, idea.state) orelse .idea;
    }

    /// What an idea says of itself on its row, in `buf`: its state, and how long a Claude has
    /// been planning it.
    pub fn ideaLabel(buf: []u8, idea: tickets.Idea, epoch: i64) []const u8 {
        var age: [16]u8 = undefined;
        const out = switch (ideaState(idea)) {
            .idea => std.fmt.bufPrint(buf, "idea", .{}),
            .planning => blk: {
                const how = ago(&age, idea.since, epoch);
                break :blk std.fmt.bufPrint(buf, "planning{s}{s}", .{ if (how.len > 0) " " else "", how });
            },
            .draft => std.fmt.bufPrint(buf, "draft", .{}),
        };
        return out catch "";
    }

    pub fn stepMark(state: []const u8) []const u8 {
        const marks = [_][2][]const u8{
            .{ "landed", "✓" },
            .{ "building", "◐" },
            .{ "landing", "◒" },
            .{ "next", "●" },
            .{ "to_try", "▲" },
            .{ "failed", "✗" },
            .{ "sent_back", "✗" },
            .{ "closed", "–" },
        };
        for (marks) |pair| if (std.mem.eql(u8, state, pair[0])) return pair[1];
        return "○";
    }
};

/// `1st`, `2nd`, `3rd`, `4th`: a place in a queue, in `buf`.
pub fn place(n: u32, buf: []u8) []const u8 {
    const word: []const u8 = if (n % 100 >= 11 and n % 100 <= 13) "th" else switch (n % 10) {
        1 => "st",
        2 => "nd",
        3 => "rd",
        else => "th",
    };
    return std.fmt.bufPrint(buf, "{d}{s}", .{ n, word }) catch "";
}

/// How long ago `since` was, as `6m`, `1h05` or `9d`; nothing when babylon does not say.
pub fn ago(buf: []u8, since: ?[]const u8, epoch: i64) []const u8 {
    return between(buf, tickets.epochOf(since) orelse return "", epoch);
}

/// The time from second `then` to second `epoch` in the same words as `ago`.
pub fn between(buf: []u8, then: i64, epoch: i64) []const u8 {
    const mins = @divFloor(@max(epoch - then, 0), 60);
    if (mins < 1) return "now";
    if (mins < 60) return std.fmt.bufPrint(buf, "{d}m", .{mins}) catch "";
    if (mins < 24 * 60) return std.fmt.bufPrint(buf, "{d}h{d:0>2}", .{ @divFloor(mins, 60), @mod(mins, 60) }) catch "";
    return std.fmt.bufPrint(buf, "{d}d", .{@divFloor(mins, 24 * 60)}) catch "";
}

/// The pick on the lanes board: a lane, and a place in it. Place 0 is the lane's head; then its
/// fix items, then its plan items, the order the board draws them.
pub const LanePick = struct { lane: usize = 0, index: usize = 0 };

/// How many places a lane has to pick: its head, then each fix item and plan item.
pub fn laneSpan(lane: tickets.Lane) usize {
    return 1 + lane.fix.len + lane.items.len;
}

/// The item at place `index` of `lane`; null at the head or past its end.
pub fn laneItemAt(lane: tickets.Lane, index: usize) ?*const tickets.LaneItem {
    if (index == 0) return null;
    if (index <= lane.fix.len) return &lane.fix[index - 1];
    if (index - 1 - lane.fix.len < lane.items.len) return &lane.items[index - 1 - lane.fix.len];
    return null;
}

/// The ticket opening the place `index` of `lane` opens: its item's, or its goal's at the head.
pub fn laneOpens(lane: tickets.Lane, index: usize) u32 {
    return if (laneItemAt(lane, index)) |item| item.ticket else lane.goal;
}

/// `pick` kept inside the columns, `spans` their places each (a head and then its rows), so a
/// board that changed under it never leaves it past an edge.
pub fn laneKept(spans: []const usize, pick: LanePick) LanePick {
    if (spans.len == 0) return .{};
    const at = @min(pick.lane, spans.len - 1);
    return .{ .lane = at, .index = @min(pick.index, @max(spans[at], 1) - 1) };
}

/// The pick one place down or up its column, stopping at the ends.
pub fn laneStep(spans: []const usize, pick: LanePick, down: bool) LanePick {
    const kept = laneKept(spans, pick);
    if (spans.len == 0) return kept;
    const last = @max(spans[kept.lane], 1) - 1;
    return .{ .lane = kept.lane, .index = if (down) @min(kept.index + 1, last) else kept.index -| 1 };
}

/// The pick in the column left or right, at the same place or the last one there.
pub fn laneSide(spans: []const usize, pick: LanePick, right: bool) LanePick {
    const kept = laneKept(spans, pick);
    if (spans.len == 0) return kept;
    const to = if (right) @min(kept.lane + 1, spans.len - 1) else kept.lane -| 1;
    return laneKept(spans, .{ .lane = to, .index = kept.index });
}

test "the lanes pick steps down a column, stops at its ends and crosses to the column beside at the same place" {
    var fix = [_]tickets.LaneItem{.{ .ticket = 1 }};
    var items = [_]tickets.LaneItem{ .{ .ticket = 2 }, .{ .ticket = 3 } };
    var other = [_]tickets.LaneItem{.{ .ticket = 4 }};
    const lanes = [_]tickets.Lane{ .{ .goal = 10, .fix = &fix, .items = &items }, .{ .goal = 11, .items = &other } };
    // a third column that is not a lane: its head and five rows
    const spans = [_]usize{ laneSpan(lanes[0]), laneSpan(lanes[1]), 6 };
    var pick: LanePick = .{};
    pick = laneStep(&spans, pick, false);
    try std.testing.expectEqual(@as(usize, 0), pick.index);
    pick = laneStep(&spans, laneStep(&spans, laneStep(&spans, laneStep(&spans, pick, true), true), true), true);
    try std.testing.expectEqual(@as(usize, 3), pick.index);
    try std.testing.expectEqual(@as(u32, 3), laneItemAt(lanes[0], pick.index).?.ticket);
    pick = laneSide(&spans, pick, true);
    try std.testing.expectEqual(LanePick{ .lane = 1, .index = 1 }, pick);
    pick = laneSide(&spans, pick, true);
    try std.testing.expectEqual(LanePick{ .lane = 2, .index = 1 }, pick);
    try std.testing.expectEqual(LanePick{ .lane = 2, .index = 1 }, laneSide(&spans, pick, true));
    try std.testing.expectEqual(LanePick{ .lane = 2, .index = 5 }, laneStep(&spans, .{ .lane = 2, .index = 9 }, true));
    try std.testing.expectEqual(@as(u32, 1), laneItemAt(lanes[0], 1).?.ticket);
    try std.testing.expectEqual(@as(u32, 10), laneOpens(lanes[0], 0));
    try std.testing.expectEqual(@as(u32, 2), laneOpens(lanes[0], 2));
}
