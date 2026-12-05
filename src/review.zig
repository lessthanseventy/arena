//! The review pane's data: what `babylon show N` says of a ticket's review runs and comments, and
//! the lines the pane draws from them, one list for the drawing, the scrolling and the picks.
const std = @import("std");
const text_mod = @import("text.zig");
const plan = @import("plan.zig");

pub const Stage = struct {
    name: []const u8 = "",
    started_at: ?[]const u8 = null,
    result: ?[]const u8 = null,
    steps: []const []const u8 = &.{},
    line: ?[]const u8 = null,
};

pub const Run = struct { run: ?[]const u8 = null, stages: []const Stage = &.{} };

/// One review comment as `babylon show` has it: `answer` is `change`, `reply` or `ack`, and
/// `answer_words` the commit or the reply's words.
pub const Comment = struct {
    id: u32 = 0,
    line: ?u32 = null,
    file: ?[]const u8 = null,
    kind: []const u8 = "",
    state: []const u8 = "",
    author: []const u8 = "",
    words: []const u8 = "",
    answer: ?[]const u8 = null,
    answer_words: ?[]const u8 = null,
    ruling: ?[]const u8 = null,

    pub fn open(c: Comment) bool {
        return std.mem.eql(u8, c.state, "open");
    }

    fn must(c: Comment) bool {
        return std.mem.eql(u8, c.kind, "must_change") or std.mem.eql(u8, c.kind, "must_answer");
    }
};

/// One ticket's answer of `babylon show`.
pub const Shown = struct {
    id: u32 = 0,
    short: ?[]const u8 = null,
    title: []const u8 = "",
    comments: []const Comment = &.{},
    runs: []const Run = &.{},
};

/// The tickets the pane reads: one for a ticket, a stack's steps in order for a stack.
pub const Loaded = struct {
    arena: std.heap.ArenaAllocator,
    shown: []const Shown,
    stack: bool,

    pub fn deinit(l: *Loaded) void {
        l.arena.deinit();
    }
};

/// What the shell wrote: a JSON array of `babylon show` answers.
pub fn parse(gpa: std.mem.Allocator, text: []const u8, stack: bool) ?Loaded {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    const shown = std.json.parseFromSliceLeaky([]const Shown, arena.allocator(), text, .{ .ignore_unknown_fields = true, .allocate = .alloc_always }) catch {
        arena.deinit();
        return null;
    };
    return .{ .arena = arena, .shown = shown, .stack = stack };
}

pub const max_ids = 16;
const refresh_s = 10;

/// What the pane is for and how far it is read: the tickets it shows, the data once it came, and
/// the pane's own pick and scroll.
pub const State = struct {
    want: [max_ids]u32 = undefined,
    want_n: usize = 0,
    want_stack: bool = false,
    asked: [max_ids]u32 = undefined,
    asked_n: usize = 0,
    asked_at: i64 = 0,
    loaded: ?Loaded = null,
    /// Which comment the keys act on, by its place in the pane's picks, and the first line shown.
    pick: usize = 0,
    scroll: usize = 0,
    follow: bool = false,
    /// Where a new comment goes: the picked comment's file and line, kept while its words are typed.
    at_buf: [160]u8 = undefined,
    at_len: usize = 0,
    at_line: u32 = 0,
    /// The picked comment is open whole over the pane, and how far down it is read.
    whole: bool = false,
    whole_scroll: usize = 0,
    /// The rows the pane holds, for a page.
    page: usize = 1,

    pub fn ids(s: *const State) []const u32 {
        return s.want[0..s.want_n];
    }

    pub fn deinit(s: *State) void {
        if (s.loaded) |*l| l.deinit();
        s.loaded = null;
    }

    /// The pane is for `list` now; false when it already was.
    pub fn wants(s: *State, list: []const u32, stack: bool) bool {
        const n = @min(list.len, max_ids);
        const unchanged = n == s.want_n and s.want_stack == stack and std.mem.eql(u32, list[0..n], s.want[0..n]);
        if (unchanged) return false;
        @memcpy(s.want[0..n], list[0..n]);
        s.want_n = n;
        s.want_stack = stack;
        return true;
    }

    fn same(s: *const State) bool {
        return s.want_n == s.asked_n and std.mem.eql(u32, s.want[0..s.want_n], s.asked[0..s.asked_n]);
    }

    /// The pane's ids are not the ones last asked of babylon, or the answer is `refresh_s` old.
    pub fn due(s: *const State, epoch: i64) bool {
        return s.want_n > 0 and (!s.same() or epoch - s.asked_at >= refresh_s);
    }

    /// Asked now: the pick and scroll start over for other tickets, and stay for the same ones.
    pub fn asking(s: *State, epoch: i64) void {
        if (!s.same()) {
            s.pick = 0;
            s.scroll = 0;
        }
        @memcpy(s.asked[0..s.want_n], s.want[0..s.want_n]);
        s.asked_n = s.want_n;
        s.asked_at = epoch;
    }

    /// The shell command that writes the pane's tickets' `babylon show` answers as one JSON array
    /// to `path`, in `buf`.
    pub fn command(s: *const State, buf: []u8, path: []const u8) ?[]const u8 {
        var w: std.Io.Writer = .fixed(buf);
        w.writeAll("(printf '['") catch return null;
        for (s.want[0..s.want_n], 0..) |id, i| w.print("; {s}babylon show {d}", .{ if (i > 0) "printf ','; " else "", id }) catch return null;
        w.print("; printf ']') >'{s}.part' 2>&1; mv '{s}.part' '{s}'", .{ path, path, path }) catch return null;
        return w.buffered();
    }

    /// What the pane shows: the data of the tickets it is for, null while it has not come.
    pub fn shownFor(s: *const State) ?*const Loaded {
        const l = if (s.loaded) |*l| l else return null;
        if (l.shown.len != s.want_n) return null;
        for (l.shown, s.want[0..s.want_n]) |got, id| if (got.id != id) return null;
        return l;
    }
};

pub const Ink = enum { text, bright, dim, warn, ok, bad, pick };

pub const Line = struct {
    text: []const u8,
    ink: Ink = .text,
    /// The first line of a comment: its place among the picks.
    pick: ?usize = null,
    /// The lines that belong to the comment `pick` of the same run of lines, for its highlight.
    of: ?usize = null,
};

pub const Pick = struct { shown: usize, comment: usize, line: usize };

pub const Built = struct {
    lines: std.ArrayList(Line) = .empty,
    picks: std.ArrayList(Pick) = .empty,
    open: u32 = 0,
    closed: u32 = 0,
};

pub fn verdictWords(result: []const u8) []const u8 {
    const eql = std.mem.eql;
    if (eql(u8, result, "approve") or eql(u8, result, "approve_with_followups")) return "approve";
    if (eql(u8, result, "request_changes")) return "request changes";
    if (eql(u8, result, "fix")) return "fixed";
    if (eql(u8, result, "running")) return "reviewing";
    return result;
}

fn verdictInk(result: []const u8) Ink {
    const eql = std.mem.eql;
    if (eql(u8, result, "approve") or eql(u8, result, "approve_with_followups") or eql(u8, result, "fix")) return .ok;
    if (eql(u8, result, "running")) return .bright;
    return .bad;
}

fn reviewOf(run: Run) ?Stage {
    for (run.stages) |stage| if (std.mem.eql(u8, stage.name, "review")) return stage;
    return null;
}

fn kindWords(kind: []const u8) []const u8 {
    if (std.mem.eql(u8, kind, "must_change")) return "must change";
    if (std.mem.eql(u8, kind, "must_answer")) return "must answer";
    return kind;
}

fn present(s: ?[]const u8) ?[]const u8 {
    const t = s orelse return null;
    return if (t.len == 0 or std.mem.eql(u8, t, "null")) null else t;
}

fn rank(c: Comment) u8 {
    return if (c.open() and c.must()) 0 else if (c.open()) 1 else 2;
}

const Order = struct {
    comments: []const Comment,
    group: []const u8,

    fn before(o: Order, a: usize, b: usize) bool {
        const ca = o.comments[a];
        const cb = o.comments[b];
        const na = ca.file == null;
        const nb = cb.file == null;
        if (na != nb) return nb;
        if (o.group[a] != o.group[b]) return o.group[a] < o.group[b];
        if (!na) {
            const order = std.mem.order(u8, ca.file.?, cb.file.?);
            if (order != .eq) return order == .lt;
        }
        if (rank(ca) != rank(cb)) return rank(ca) < rank(cb);
        return (ca.line orelse 0) < (cb.line orelse 0);
    }
};

fn basename(path: []const u8) []const u8 {
    return if (std.mem.lastIndexOfScalar(u8, path, '/')) |at| path[at + 1 ..] else path;
}

fn add(a: std.mem.Allocator, b: *Built, text: []const u8, ink: Ink) !void {
    try b.lines.append(a, .{ .text = text, .ink = ink });
}

/// The words of `text` in at most `rows` lines of `width` cells, the last ending in `…` when more
/// is left, each indented two cells.
fn wrapped(a: std.mem.Allocator, b: *Built, text: []const u8, width: usize, rows: usize, ink: Ink, of: ?usize) !void {
    var rest = std.mem.trim(u8, text, " \n");
    var n: usize = 0;
    while (rest.len > 0 and n < rows) : (n += 1) {
        const flat = if (std.mem.indexOfScalar(u8, rest, '\n')) |nl| rest[0..nl] else rest;
        const head = text_mod.breakLine(flat, width -| 8);
        var line = head.line;
        if (n + 1 == rows and (head.rest.len > 0 or flat.len < rest.len)) {
            const buf = try a.alloc(u8, line.len + 4);
            const out = try a.alloc(u8, line.len + 4);
            line = text_mod.cut(out, std.fmt.bufPrint(buf, "{s} …", .{line}) catch line, width -| 8);
            if (!std.mem.endsWith(u8, line, "…")) line = try std.fmt.allocPrint(a, "{s}…", .{text_mod.clip(line, width -| 9)});
        }
        try b.lines.append(a, .{ .text = try std.fmt.allocPrint(a, "        {s}", .{line}), .ink = ink, .of = of });
        rest = if (flat.len < rest.len and head.rest.len == 0) std.mem.trimStart(u8, rest[flat.len..], " \n") else head.rest;
    }
}

/// A comment's answer and the reviewer's ruling, whole, for the box that opens it.
pub fn answerText(a: std.mem.Allocator, c: Comment) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    if (present(c.answer)) |kind| {
        const words = present(c.answer_words) orelse "";
        try out.print(a, "answer ({s}): {s}\n", .{ kind, words });
    }
    if (present(c.ruling)) |ruling| try out.print(a, "ruling: {s}\n", .{ruling});
    return out.items;
}

fn answerLine(a: std.mem.Allocator, c: Comment, width: usize, ruling: bool) !?[]const u8 {
    var joined: []const u8 = undefined;
    if (ruling) {
        joined = try std.fmt.allocPrint(a, "ruling: {s}", .{present(c.ruling) orelse return null});
    } else {
        const kind = present(c.answer) orelse return null;
        const words = present(c.answer_words) orelse "";
        joined = if (std.mem.eql(u8, kind, "change")) try std.fmt.allocPrint(a, "change {s}", .{words}) else if (std.mem.eql(u8, kind, "reply")) try std.fmt.allocPrint(a, "reply: {s}", .{words}) else "acknowledged";
    }
    const flat = try a.dupe(u8, joined);
    for (flat) |*ch| if (ch.* == '\n') {
        ch.* = ' ';
    };
    const buf = try a.alloc(u8, flat.len + 8);
    return try std.fmt.allocPrint(a, "      \u{21b3} {s}", .{text_mod.cut(buf, flat, width -| 8)});
}

fn section(a: std.mem.Allocator, b: *Built, s: Shown, si: usize, width: usize, epoch: i64, head: bool) !void {
    var ago_buf: [16]u8 = undefined;
    var last_review: ?Stage = null;
    var last_at: usize = 0;
    for (s.runs, 0..) |run, i| if (reviewOf(run)) |stage| {
        last_review = stage;
        last_at = i;
    };
    if (head) if (last_review) |stage| {
        const result = stage.result orelse "";
        try add(a, b, try std.fmt.allocPrint(a, "review  {s}  {s}", .{ verdictWords(result), plan.ago(&ago_buf, stage.started_at, epoch) }), verdictInk(result));
    };
    var shown_runs: usize = 0;
    var i = s.runs.len;
    while (i > 0) {
        i -= 1;
        const stage = reviewOf(s.runs[i]) orelse continue;
        const result = stage.result orelse "";
        const mark: []const u8 = if (verdictInk(result) == .bad) "\u{2717}" else if (verdictInk(result) == .ok) "\u{2713}" else "\u{25d0}";
        const age = plan.ago(&ago_buf, stage.started_at, epoch);
        const left = try std.fmt.allocPrint(a, "{s} run {d}  {s}", .{ mark, i + 1, verdictWords(result) });
        const pad = width -| 3 -| text_mod.cells(left) -| age.len;
        try add(a, b, try std.fmt.allocPrint(a, "{s}{s}{s}", .{ left, try spaces(a, pad), age }), verdictInk(result));
        shown_runs += 1;
    }
    if (shown_runs == 0 and s.comments.len == 0) try add(a, b, "not reviewed yet", .dim);

    const n = s.comments.len;
    const idx = try a.alloc(usize, n);
    const group = try a.alloc(u8, n);
    for (idx, 0..) |*slot, k| slot.* = k;
    for (s.comments, 0..) |c, k| {
        group[k] = 3;
        for (s.comments) |o| if (std.mem.eql(u8, o.file orelse "", c.file orelse "")) {
            group[k] = @min(group[k], rank(o));
        };
    }
    std.sort.pdq(usize, idx, Order{ .comments = s.comments, .group = group }, Order.before);
    var file: ?[]const u8 = null;
    var general = false;
    for (idx) |k| {
        const c = s.comments[k];
        if (c.open()) b.open += 1 else b.closed += 1;
        if (c.file) |path| {
            if (file == null or !std.mem.eql(u8, file.?, path)) {
                file = path;
                try add(a, b, try std.fmt.allocPrint(a, "  {s}", .{path}), .dim);
            }
        } else if (!general) {
            general = true;
            try add(a, b, "  general", .dim);
        }
        const open = c.open();
        const ink: Ink = if (!open) .dim else if (c.must()) .warn else .bright;
        const place = if (c.file) |path| (if (c.line) |ln| try std.fmt.allocPrint(a, "{s}:{d}", .{ basename(path), ln }) else basename(path)) else "";
        const at = b.picks.items.len;
        try b.picks.append(a, .{ .shown = si, .comment = k, .line = b.lines.items.len });
        try b.lines.append(a, .{
            .text = try std.fmt.allocPrint(a, "  {s}{s}{s} \u{b7} {s} \u{b7} {s}", .{ place, if (place.len > 0) "  " else "", kindWords(c.kind), if (open) "open" else "closed", c.author }),
            .ink = ink,
            .pick = at,
            .of = at,
        });
        try wrapped(a, b, c.words, width, 3, if (open) .text else .dim, at);
        for ([_]bool{ false, true }) |ruling| {
            if (try answerLine(a, c, width, ruling)) |line| try b.lines.append(a, .{ .text = line, .ink = .dim, .of = at });
        }
    }

    if (last_review) |stage| {
        const live = present(stage.line);
        if (live != null or stage.steps.len > 0) {
            try add(a, b, try std.fmt.allocPrint(a, "the reviewer's steps \u{b7} run {d}", .{last_at + 1}), .dim);
            if (live) |line| try add(a, b, try std.fmt.allocPrint(a, "  {s}", .{line}), .bright);
            for (stage.steps) |step| try add(a, b, try std.fmt.allocPrint(a, "  {s}", .{step}), .dim);
        }
    }
}

fn spaces(a: std.mem.Allocator, n: usize) ![]const u8 {
    const out = try a.alloc(u8, n);
    @memset(out, ' ');
    return out;
}

/// The pane's lines for `loaded` in `width` cells: a ticket's own review, or for a stack its top
/// step's whole-stack review first and then each step under `#N short`.
pub fn build(a: std.mem.Allocator, loaded: *const Loaded, width: usize, epoch: i64) !Built {
    var b: Built = .{};
    const all = loaded.shown;
    if (all.len == 0) {
        try add(a, &b, "not reviewed yet", .dim);
        return b;
    }
    if (!loaded.stack) {
        try section(a, &b, all[0], 0, width, epoch, true);
        return b;
    }
    const top = all.len - 1;
    try add(a, &b, try std.fmt.allocPrint(a, "whole stack \u{b7} read at the top, #{d}", .{all[top].id}), .bright);
    try section(a, &b, all[top], top, width, epoch, false);
    for (all[0..top], 0..) |s, si| {
        try add(a, &b, "", .text);
        try add(a, &b, try std.fmt.allocPrint(a, "#{d} {s}", .{ s.id, s.short orelse s.title }), .bright);
        try section(a, &b, s, si, width, epoch, false);
    }
    return b;
}

/// The comment the pick is on, for the keys that act on it.
pub fn picked(built: *const Built, loaded: *const Loaded, at: usize) ?Comment {
    if (built.picks.items.len == 0) return null;
    const p = built.picks.items[@min(at, built.picks.items.len - 1)];
    return loaded.shown[p.shown].comments[p.comment];
}

/// The ticket the comment `at` is on.
pub fn pickedTicket(built: *const Built, loaded: *const Loaded, at: usize) ?u32 {
    if (built.picks.items.len == 0) return null;
    return loaded.shown[built.picks.items[@min(at, built.picks.items.len - 1)].shown].id;
}

const fixture = @embedFile("fixtures/show-3002.json");

test "a stack's steps and a lone ticket's comments come out by file, the open must-change first" {
    const gpa = std.testing.allocator;
    var loaded = parse(gpa, fixture, false).?;
    defer loaded.deinit();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const built = try build(arena.allocator(), &loaded, 62, 1_796_500_000);
    const lines = built.lines.items;
    try std.testing.expect(std.mem.startsWith(u8, lines[0].text, "review  "));
    var must_at: ?usize = null;
    var general_at: ?usize = null;
    var closed_at: ?usize = null;
    for (lines, 0..) |line, i| {
        if (std.mem.indexOf(u8, line.text, "must change \u{b7} open") != null) must_at = i;
        if (std.mem.eql(u8, line.text, "  general")) general_at = i;
        if (std.mem.indexOf(u8, line.text, "closed") != null and closed_at == null) closed_at = i;
    }
    try std.testing.expect(must_at.? < closed_at.?);
    try std.testing.expect(closed_at.? < general_at.?);
    try std.testing.expectEqual(Ink.warn, lines[must_at.?].ink);
    try std.testing.expectEqual(Ink.dim, lines[closed_at.?].ink);
}

test "what parse keeps does not point into the text it was given" {
    const gpa = std.testing.allocator;
    const text = try gpa.dupe(u8, fixture);
    var loaded = parse(gpa, text, false).?;
    defer loaded.deinit();
    @memset(text, 0xff);
    gpa.free(text);
    try std.testing.expect(std.unicode.utf8ValidateSlice(loaded.shown[0].comments[0].words));
}
