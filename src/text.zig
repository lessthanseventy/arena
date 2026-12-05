const std = @import("std");
const Allocator = std.mem.Allocator;

/// `text` made safe to draw: escape sequences and control characters but newlines dropped, a tab
/// a space, and a byte that is not UTF-8 a `?`.
pub fn appendClean(out: *std.ArrayList(u8), gpa: Allocator, text: []const u8) !void {
    var i: usize = 0;
    while (i < text.len) {
        const b = text[i];
        if (b == 0x1b) {
            i += 1;
            if (i < text.len and text[i] == '[') {
                i += 1;
                while (i < text.len and (text[i] < 0x40 or text[i] > 0x7e)) i += 1;
            } else if (i < text.len and text[i] == ']') {
                while (i < text.len and text[i] != 0x07 and !(text[i] == 0x1b and i + 1 < text.len and text[i + 1] == '\\')) i += 1;
                if (i < text.len and text[i] == 0x1b) i += 1;
            }
            i += 1;
        } else if (b == '\t') {
            try out.append(gpa, ' ');
            i += 1;
        } else if (b < 0x20 and b != '\n' or b == 0x7f) {
            i += 1;
        } else if (b < 0x80) {
            try out.append(gpa, b);
            i += 1;
        } else {
            const len = std.unicode.utf8ByteSequenceLength(b) catch 0;
            const whole = len > 0 and i + len <= text.len and (if (std.unicode.utf8Decode(text[i .. i + len])) |_| true else |_| false);
            if (whole) try out.appendSlice(gpa, text[i .. i + len]) else try out.append(gpa, '?');
            i += if (whole) len else 1;
        }
    }
}

/// A markdown doc made safe to draw and plain: a heading loses its `#`s and a list item's `-` or
/// `*` becomes a `•`.
pub fn appendDoc(out: *std.ArrayList(u8), gpa: Allocator, markdown: []const u8) !void {
    var clean: std.ArrayList(u8) = .empty;
    defer clean.deinit(gpa);
    try appendClean(&clean, gpa, markdown);
    var lines = std.mem.splitScalar(u8, clean.items, '\n');
    var first = true;
    while (lines.next()) |line| {
        if (!first) try out.append(gpa, '\n');
        first = false;
        const body = std.mem.trimStart(u8, line, " ");
        const indent = line[0 .. line.len - body.len];
        const hashes = std.mem.indexOfNone(u8, body, "#") orelse body.len;
        if (hashes > 0 and hashes <= 6 and hashes < body.len and body[hashes] == ' ') {
            try out.appendSlice(gpa, std.mem.trimStart(u8, body[hashes..], " "));
        } else if (body.len > 1 and (body[0] == '-' or body[0] == '*') and body[1] == ' ') {
            try out.appendSlice(gpa, indent);
            try out.appendSlice(gpa, "\u{2022}");
            try out.appendSlice(gpa, body[1..]);
        } else try out.appendSlice(gpa, line);
    }
}

test "a doc's headings lose their hashes and its list items get bullets" {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(std.testing.allocator);
    try appendDoc(&out, std.testing.allocator, "# Title\n\n## Part two\n- one\n  * two\n#tag\n");
    try std.testing.expectEqualStrings("Title\n\nPart two\n\u{2022} one\n  \u{2022} two\n#tag\n", out.items);
}

/// How many cells `text` takes, a cell to a character.
pub fn cells(text: []const u8) usize {
    return std.unicode.utf8CountCodepoints(text) catch text.len;
}

/// The first `max` characters of `text`.
pub fn clip(text: []const u8, max: usize) []const u8 {
    var it = std.unicode.Utf8View.initUnchecked(text).iterator();
    var n: usize = 0;
    while (n < max) : (n += 1) _ = it.nextCodepointSlice() orelse break;
    return text[0..it.i];
}

test "text to draw loses its escapes and controls, and a byte not UTF-8 is a ?" {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(std.testing.allocator);
    try appendClean(&out, std.testing.allocator, "\x1b[31mred\x1b[0m\tok\x07\n\xff é \x1b]0;title\x07end\xe2\x82");
    try std.testing.expectEqualStrings("red ok\n? é end??", out.items);
}

/// A line broken off a text: what is left of it, and the spaces the break took out.
pub const Line = struct { line: []const u8, rest: []const u8, gap: usize };

/// The first line of `text` in `width` cells, broken at the last space that fits so a word is
/// never cut; a word longer than the width is the only thing split.
pub fn breakLine(text: []const u8, width: usize) Line {
    const fit = clip(text, @max(width, 1));
    if (fit.len == text.len) return .{ .line = text, .rest = "", .gap = 0 };
    var end = fit.len;
    if (text[end] != ' ') {
        if (std.mem.lastIndexOfScalar(u8, fit, ' ')) |space| {
            if (std.mem.trimStart(u8, fit[0..space], " ").len > 0) end = space;
        }
    }
    const line = std.mem.trimEnd(u8, text[0..end], " ");
    if (line.len == 0) return .{ .line = fit, .rest = text[fit.len..], .gap = 0 };
    const rest = std.mem.trimStart(u8, text[end..], " ");
    return .{ .line = line, .rest = rest, .gap = text.len - line.len - rest.len };
}

/// Whether `text` is over at most two lines of `width` cells once broken at words: a cell
/// count alone says yes to three short words that each take a line. No room (`width` 0) holds
/// nothing, as `cells(text) <= 2 * width` said; `breakLine` would take a letter a line.
pub fn fitsTwoLines(text: []const u8, width: usize) bool {
    return width > 0 and breakLine(breakLine(text, width).rest, width).rest.len == 0;
}

/// How far a continuation of `text` is indented: past its leading spaces and a list marker
/// (`1.`, `2)`, `-`, `*`), so a second line sits under the text and not under the marker.
pub fn hang(text: []const u8) usize {
    var at: usize = 0;
    while (at < text.len and text[at] == ' ') at += 1;
    var end = at;
    while (end < text.len and std.ascii.isDigit(text[end])) end += 1;
    if (end > at and end + 1 < text.len and (text[end] == '.' or text[end] == ')') and text[end + 1] == ' ') {
        end += 1;
    } else if (at + 1 < text.len and (text[at] == '-' or text[at] == '*') and text[at + 1] == ' ') {
        end = at + 1;
    } else end = at;
    while (end > at and end < text.len and text[end] == ' ') end += 1;
    return end;
}

/// `text` in `max` cells: whole when it fits, else broken at a word and ended with `…`. Where
/// the word that does not fit is so long that breaking before it leaves over half the room
/// empty (a path, a link), that word is cut instead. `buf` holds the result.
pub fn cut(buf: []u8, text: []const u8, max: usize) []const u8 {
    if (cells(text) <= max) return text;
    if (max <= 1) return if (max == 0) "" else "…";
    const at_word = breakLine(text, max - 1).line;
    const head = if (cells(at_word) * 2 < max - 1) clip(text, max - 1) else at_word;
    return std.fmt.bufPrint(buf, "{s}…", .{head}) catch head;
}

test "a cut keeps the start of a long word where breaking before it would leave the line near empty" {
    var buf: [64]u8 = undefined;
    try std.testing.expectEqualStrings("told uds:/run/user/1000/cc-sock…", cut(&buf, "told uds:/run/user/1000/cc-socks/3217573.sock", 32));
    try std.testing.expectEqualStrings("the gate answers…", cut(&buf, "the gate answers everything", 20));
}

test "a line breaks at a space, so a word that does not fit goes whole to the next line" {
    const text = "right and wrong, then y/n";
    const first = breakLine(text, 19);
    try std.testing.expectEqualStrings("right and wrong,", first.line);
    try std.testing.expectEqualStrings("then y/n", first.rest);
    try std.testing.expectEqual(@as(usize, 1), first.gap);
    try std.testing.expectEqualStrings("right and wrong, then", breakLine(text, 21).line);
}

test "two lines is what the word breaks leave, not what the cell count allows" {
    try std.testing.expect(fitsTwoLines("aaaaaa bbbbbb", 10));
    try std.testing.expect(fitsTwoLines("one", 10));
    try std.testing.expect(!fitsTwoLines("aaaaaa bbbbbb cccccc", 10));
    try std.testing.expect(!fitsTwoLines("aaaaaaaaaaaaaaaaaaaaaaaaa", 10));
    try std.testing.expect(!fitsTwoLines("ab", 0));
}

test "a word longer than the width is the only thing split" {
    const first = breakLine("abcdefghij kl", 4);
    try std.testing.expectEqualStrings("abcd", first.line);
    try std.testing.expectEqualStrings("efghij kl", first.rest);
    try std.testing.expectEqual(@as(usize, 0), first.gap);
}

test "a step's continuation is indented past its number" {
    try std.testing.expectEqual(@as(usize, 3), hang("1. run the thing"));
    try std.testing.expectEqual(@as(usize, 4), hang("  - a bullet"));
    try std.testing.expectEqual(@as(usize, 0), hang("plain words"));
    try std.testing.expectEqual(@as(usize, 0), hang("1.5 is a number"));
}

test "a cut ends at a word with an ellipsis, and a lone long word is cut in it" {
    var buf: [64]u8 = undefined;
    try std.testing.expectEqualStrings("only your…", cut(&buf, "only your move is shown", 13));
    try std.testing.expectEqualStrings("whole", cut(&buf, "whole", 5));
    try std.testing.expectEqualStrings("Portabl…", cut(&buf, "Portable-transportation", 8));
    try std.testing.expectEqualStrings("é…", cut(&buf, "éééé", 2));
}

/// What a heading line in `landed`'s text starts with, taken off when it is drawn.
pub const heading_mark = '\x01';

/// What a link-group line from `appendTicket` starts with: its `#id`s are drawn in their repo's hue.
pub const links_mark = '\x02';

/// The whole commit hash of a landing, null for a note not in `landed`'s shape.
pub fn fullHash(note: []const u8, landing: ?Landing) ?[]const u8 {
    if (landing) |l| return if (l.sha.len > 0) l.sha else null;
    const lead = "landed on main as ";
    if (!std.mem.startsWith(u8, note, lead)) return null;
    const body = note[lead.len..];
    const hash = body[0 .. std.mem.indexOfAny(u8, body, ",; ") orelse body.len];
    return if (hash.len > 0) hash else null;
}

test "a landing note's full hash stops at its first join" {
    try std.testing.expectEqualStrings("abc", fullHash("landed on main as abc; follow-ups filed: #5 a", null).?);
    try std.testing.expectEqualStrings("abc", fullHash("landed on main as abc, with the review's fixes: x", null).?);
    try std.testing.expectEqualStrings("abc", fullHash("landed on main as abc \u{b7} installing", null).?);
    try std.testing.expect(fullHash("gate ok", null) == null);
}

/// What babylon says of a landing, as board.json's `landing` field.
pub const Landing = struct {
    sha: []const u8,
    fixes: []const []const u8 = &.{},
    follow_ups: []const FollowUp = &.{},
    install: ?[]const u8 = null,

    pub const FollowUp = struct { id: ?u32 = null, title: []const u8 };
};

/// One of the newest decisions on a ticket, as board.json's `decisions` carries them.
pub const Decision = struct {
    by: []const u8 = "",
    kind: []const u8 = "",
    said: []const u8 = "",
    at: []const u8 = "",
};

/// `note` as `landed` draws it, then under it the heading `Decisions` and a bullet for each of
/// `decisions` (who, what kind, the words, the minute), newest first as babylon sends them.
pub fn noted(buf: []u8, note: []const u8, landing: ?Landing, decisions: []const Decision) []const u8 {
    const base = landed(buf, note, landing);
    if (decisions.len == 0) return base;
    var w: std.Io.Writer = .fixed(buf);
    if (base.ptr == buf.ptr) w.end = base.len else w.writeAll(base) catch return w.buffered();
    w.print("\n{c}Decisions", .{heading_mark}) catch return w.buffered();
    for (decisions) |d| {
        w.writeAll("\n  - ") catch return w.buffered();
        for (d.kind) |c| w.writeByte(if (c == '_') ' ' else c) catch return w.buffered();
        if (d.by.len > 0) w.print(" \u{b7} {s}", .{d.by}) catch return w.buffered();
        if (d.said.len > 0) w.print(" \u{b7} {s}", .{d.said}) catch return w.buffered();
        if (d.at.len >= 16) {
            w.writeAll(" \u{b7} ") catch return w.buffered();
            for (d.at[0..16]) |c| w.writeByte(if (c == 'T') ' ' else c) catch return w.buffered();
        }
    }
    return w.buffered();
}

/// How many of a ticket's events its card lists.
pub const history_rows = 8;

/// The heading `History` and a bullet for each of ticket `id`'s `events` (board events, newest
/// first), at most `history_rows`, cut before the verb with the minute; then the count of the
/// older ones and the command that lists them. Empty when the ticket has none.
pub fn history(buf: []u8, events: anytype, id: u32) []const u8 {
    var w: std.Io.Writer = .fixed(buf);
    var n: usize = 0;
    for (events) |event| {
        if (event.ticket != id or std.mem.eql(u8, event.kind, "told")) continue;
        n += 1;
        if (n > history_rows) continue;
        if (n == 1) w.print("\n{c}History", .{heading_mark}) catch return w.buffered();
        const said = if (event.kind.len > 0) (if (std.mem.indexOf(u8, event.text, event.kind)) |verb| event.text[verb..] else event.text) else event.text;
        w.print("\n  - {s}", .{said}) catch return w.buffered();
        if (event.at.len >= 16) {
            w.writeAll(" \u{b7} ") catch return w.buffered();
            for (event.at[0..16]) |c| w.writeByte(if (c == 'T') ' ' else c) catch return w.buffered();
        }
    }
    if (n > history_rows) w.print("\n  \u{2193} {d} older \u{b7} babylon history {d}", .{ n - history_rows, id }) catch return w.buffered();
    return w.buffered();
}

test "a card's history lists its ticket's events newest first, eight at most, cut before the verb" {
    const Ev = struct { at: []const u8 = "", ticket: ?u32 = null, kind: []const u8 = "", text: []const u8 = "" };
    var buf: [2048]u8 = undefined;
    try std.testing.expectEqualStrings("", history(&buf, [_]Ev{.{ .ticket = 8, .text = "other" }}, 7));
    var evs: [11]Ev = undefined;
    for (&evs, 0..) |*e, i| e.* = .{ .at = "2026-12-05T07:51:28Z", .ticket = if (i == 2) 8 else 7, .kind = "passed", .text = "#7 its name passed the gate" };
    evs[0].kind = "told";
    const said = history(&buf, evs, 7);
    try std.testing.expect(std.mem.startsWith(u8, said, "\n\x01History\n  - passed the gate \u{b7} 2026-12-05 07:51"));
    try std.testing.expectEqual(@as(usize, 8), std.mem.count(u8, said, "\n  - "));
    try std.testing.expect(std.mem.endsWith(u8, said, "\n  \u{2193} 1 older \u{b7} babylon history 7"));
}

/// A landing as lines to draw, in `buf`: a blank row, the heading `Landed`, `on main`, the short
/// hash and the install state, then the review's fixes and the follow-ups as bullets. Read from
/// `landing` when babylon sent it; else the note, which babylon wrote as one string and which is
/// split on its joins, and a note not in that shape comes back as it was.
pub fn landed(buf: []u8, note: []const u8, landing: ?Landing) []const u8 {
    var w: std.Io.Writer = .fixed(buf);
    if (landing) |l| {
        landedHead(&w, l.sha, l.install orelse "") catch return w.buffered();
        if (l.fixes.len > 0) w.writeAll("\nReview fixes") catch return w.buffered();
        for (l.fixes) |fix| w.print("\n  - {s}", .{fix}) catch return w.buffered();
        if (l.follow_ups.len > 0) w.writeAll("\nFollow-ups") catch return w.buffered();
        for (l.follow_ups) |up| {
            (if (up.id) |id| w.print("\n  - #{d} {s}", .{ id, up.title }) else w.print("\n  - {s}", .{up.title})) catch return w.buffered();
        }
        return w.buffered();
    }
    const lead = "landed on main as ";
    if (!std.mem.startsWith(u8, note, lead)) return note;
    var body = note[lead.len..];
    var state: []const u8 = "";
    if (std.mem.lastIndexOf(u8, body, " \u{b7} install")) |at| {
        state = body[at + 4 ..];
        body = body[0..at];
    }
    var follow: []const u8 = "";
    if (std.mem.indexOf(u8, body, "; follow-ups filed: ")) |at| {
        follow = body[at + 20 ..];
        body = body[0..at];
    }
    const hash_end = std.mem.indexOfAny(u8, body, ", ") orelse body.len;
    var fixes = body[hash_end..];
    const fixes_lead = ", with the review's fixes: ";
    fixes = if (std.mem.startsWith(u8, fixes, fixes_lead)) fixes[fixes_lead.len..] else "";

    landedHead(&w, body[0..hash_end], state) catch return w.buffered();
    inline for (.{ .{ "Review fixes", fixes }, .{ "Follow-ups", follow } }) |part| if (part[1].len > 0) {
        w.print("\n{s}", .{part[0]}) catch return w.buffered();
        var items = std.mem.splitSequence(u8, part[1], "; ");
        while (items.next()) |item| w.print("\n  - {s}", .{item}) catch return w.buffered();
    };
    return w.buffered();
}

fn landedHead(w: *std.Io.Writer, hash: []const u8, state: []const u8) !void {
    try w.print("\n{c}Landed\non main \u{b7} {s}", .{ heading_mark, hash[0..@min(hash.len, 7)] });
    if (state.len > 0) try w.print(" \u{b7} {s}", .{state});
}

test "decisions follow the landing under a heading, a bullet each with its kind in words" {
    var buf: [512]u8 = undefined;
    const ds = [_]Decision{
        .{ .by = "andrew", .kind = "lead_answer", .said = "go ahead", .at = "2026-12-05T07:51:28Z" },
        .{ .kind = "session_ended" },
    };
    try std.testing.expectEqualStrings(
        "\n\x01Decisions\n  - lead answer \u{b7} andrew \u{b7} go ahead \u{b7} 2026-12-05 07:51\n  - session ended",
        noted(&buf, "", null, &ds),
    );
    try std.testing.expectEqualStrings("sent back", noted(&buf, "sent back", null, &.{}));
    try std.testing.expectEqualStrings(
        "sent back\n\x01Decisions\n  - session ended",
        noted(&buf, "sent back", null, ds[1..]),
    );
}

test "a landing note is split into its hash, fixes and follow-ups, each its own row" {
    var buf: [512]u8 = undefined;
    const note = "landed on main as 70119238def8b48a6c7ce684a4abfbe1e4a75a5e, with the review's fixes: one.; two. \u{b7} installing";
    try std.testing.expectEqualStrings("\n\x01Landed\non main \u{b7} 7011923 \u{b7} installing\nReview fixes\n  - one.\n  - two.", landed(&buf, note, null));
    try std.testing.expectEqualStrings(
        "\n\x01Landed\non main \u{b7} abcdef0\nFollow-ups\n  - #5 a\n  - #6 b",
        landed(&buf, "landed on main as abcdef0123, with the review's fixes: ; follow-ups filed: #5 a; #6 b", null),
    );
    try std.testing.expectEqualStrings("gate ok", landed(&buf, "gate ok", null));
    try std.testing.expectEqualStrings(
        "\n\x01Landed\non main \u{b7} abcdef0\nReview fixes\n  - a \u{b7} b",
        landed(&buf, "landed on main as abcdef0123, with the review's fixes: a \u{b7} b", null),
    );
}

test "a landing from the board is drawn from its fields, a fix with a join staying one fix" {
    var buf: [512]u8 = undefined;
    const l: Landing = .{
        .sha = "abcdef0123",
        .fixes = &.{ "one; still one", "two" },
        .follow_ups = &.{ .{ .id = 5, .title = "a" }, .{ .title = "no id" } },
        .install = "install failed",
    };
    try std.testing.expectEqualStrings(
        "\n\x01Landed\non main \u{b7} abcdef0 \u{b7} install failed\nReview fixes\n  - one; still one\n  - two\nFollow-ups\n  - #5 a\n  - no id",
        landed(&buf, "ignored", l),
    );
    try std.testing.expectEqualStrings("\n\x01Landed\non main \u{b7} abcdef0", landed(&buf, "", .{ .sha = "abcdef0123" }));
}

/// The few words that say why babylon sent a ticket back, from the first line of its stage note;
/// empty when the note is not one babylon writes.
pub fn sentBackCause(note: []const u8) []const u8 {
    const first = std.mem.sliceTo(note, '\n');
    const has = std.mem.startsWith;
    if (has(u8, first, "the review asked")) return "review asked";
    if (has(u8, first, "the gate") or has(u8, first, "it was still running")) return "gate red";
    if (has(u8, first, "it does not rebase") or has(u8, first, "it does not stack")) return "rebase conflict";
    if (std.mem.endsWith(u8, first, "install failed")) return "install failed";
    return "";
}

test "a send-back's first line says its cause in a few words" {
    const eq = std.testing.expectEqualStrings;
    try eq("review asked", sentBackCause("the review asked for changes.\nfix a"));
    try eq("gate red", sentBackCause("the gate is red (exit 1); its whole output is in /x"));
    try eq("rebase conflict", sentBackCause("it does not rebase onto main cleanly; conflicts in: a"));
    try eq("install failed", sentBackCause("landed on main as abc · install failed"));
    try eq("", sentBackCause("something else"));
}

/// The ticket number a `babylon detail` text opens with (`#12 title`), null for any other text.
pub fn detailTicket(text: []const u8) ?u32 {
    if (text.len < 3 or text[0] != '#') return null;
    const end = std.mem.indexOfScalar(u8, text, ' ') orelse return null;
    return std.fmt.parseInt(u32, text[1..end], 10) catch null;
}

/// Takes what blocks a ticket out of babylon's `detail` text in `text`, in its header block (up
/// to the first blank line): the `blocked by #N` items of the links line, the line when they were
/// all it had, and the `waits on #N, #M` line. The card says the open blockers once itself.
pub fn dropBlockers(gpa: Allocator, text: *std.ArrayList(u8)) !void {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    var header = true;
    var lines = std.mem.splitScalar(u8, text.items, '\n');
    var first = true;
    while (lines.next()) |line| {
        if (header and line.len == 0) header = false;
        if (header and !first) {
            if (std.mem.startsWith(u8, line, "waits on #")) continue;
            if (std.mem.indexOf(u8, line, "blocked by #") != null) {
                var kept: usize = 0;
                var items = std.mem.splitSequence(u8, line, ", ");
                while (items.next()) |item| {
                    if (std.mem.startsWith(u8, item, "blocked by #")) continue;
                    if (kept > 0) try out.appendSlice(gpa, ", ");
                    try out.appendSlice(gpa, item);
                    kept += 1;
                }
                if (kept == 0) continue;
                try out.append(gpa, '\n');
                continue;
            }
        }
        first = false;
        try out.appendSlice(gpa, line);
        if (lines.index != null) try out.append(gpa, '\n');
    }
    text.deinit(gpa);
    text.* = out;
}

test "the header's blockers are taken out of babylon's detail, its other links kept" {
    var text: std.ArrayList(u8) = .empty;
    defer text.deinit(std.testing.allocator);
    try text.appendSlice(std.testing.allocator, "#9 T\nrepo · todo\nblocked by #2999, blocked by #2995, in epic #40\nwaits on #2995, #2996\n\nwaits on #5 is body.\n");
    try dropBlockers(std.testing.allocator, &text);
    try std.testing.expectEqualStrings("#9 T\nrepo · todo\nin epic #40\n\nwaits on #5 is body.\n", text.items);
    text.clearRetainingCapacity();
    try text.appendSlice(std.testing.allocator, "#9 T\nrepo · todo\nblocked by #2999\nwaits on #2995\n\nbody");
    try dropBlockers(std.testing.allocator, &text);
    try std.testing.expectEqualStrings("#9 T\nrepo · todo\n\nbody", text.items);
}

/// One link kind of a ticket and its ids, as `holds 25 · #1 #2`.
const LinkGroup = struct { kind: []const u8, ids: std.ArrayList([]const u8) = .empty };

/// What a card's body is made of babylon's `detail` of a ticket: its title and facts line left out
/// (the card's head says both), the links of its first block grouped by kind with a count and
/// each id once, a `##` heading a heading mark, no blank under a heading and one between
/// paragraphs. `epic` leaves out the `holds` ids: its steps are the goal's rows.
pub fn appendTicket(out: *std.ArrayList(u8), gpa: Allocator, text: []const u8, epic: bool) !void {
    var lines = std.mem.splitScalar(u8, text, '\n');
    _ = lines.next();
    _ = lines.next();
    var headed = true;
    var blank = true;
    var block = true;
    var groups: [8]LinkGroup = undefined;
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const tmp = arena_state.allocator();
    while (lines.next()) |raw| {
        const line = std.mem.trimEnd(u8, raw, " \r");
        if (line.len == 0) {
            block = false;
            if (!blank and !headed) try out.append(gpa, '\n');
            blank = true;
            continue;
        }
        if (block) if (try groupLinks(tmp, line, &groups)) |n| {
            for (groups[0..n]) |group| {
                if (epic and std.mem.eql(u8, group.kind, "holds")) continue;
                try appendGroup(out, gpa, group);
                blank = false;
                headed = false;
            }
            continue;
        };
        const hashes = std.mem.indexOfNone(u8, line, "#") orelse line.len;
        if (hashes > 0 and hashes < 4 and line.len > hashes and line[hashes] == ' ') {
            try out.append(gpa, heading_mark);
            try out.appendSlice(gpa, line[hashes + 1 ..]);
            try out.append(gpa, '\n');
            headed = true;
        } else {
            try out.appendSlice(gpa, line);
            try out.append(gpa, '\n');
            headed = false;
        }
        blank = false;
    }
    while (std.mem.endsWith(u8, out.items, "\n\n")) _ = out.pop();
}

fn appendGroup(out: *std.ArrayList(u8), gpa: Allocator, group: LinkGroup) !void {
    try out.append(gpa, links_mark);
    try out.appendSlice(gpa, group.kind);
    if (group.ids.items.len > 1) {
        var buf: [16]u8 = undefined;
        try out.appendSlice(gpa, std.fmt.bufPrint(&buf, " {d} \u{b7}", .{group.ids.items.len}) catch "");
    }
    for (group.ids.items) |id| {
        try out.append(gpa, ' ');
        try out.appendSlice(gpa, id);
    }
    try out.append(gpa, '\n');
}

/// `line` as link groups when every `, `-joined item of it is `words #id`; how many, else null.
fn groupLinks(tmp: Allocator, line: []const u8, groups: *[8]LinkGroup) !?usize {
    var n: usize = 0;
    var items = std.mem.splitSequence(u8, line, ", ");
    while (items.next()) |item| {
        const at = std.mem.lastIndexOf(u8, item, " #") orelse return null;
        const id = item[at + 1 ..];
        if (id.len < 2 or std.mem.indexOfNone(u8, id[1..], "0123456789") != null) return null;
        var kind = item[0..at];
        if (std.mem.endsWith(u8, kind, " to")) kind = kind[0 .. kind.len - 3];
        const group = for (groups[0..n]) |*g| {
            if (std.mem.eql(u8, g.kind, kind)) break g;
        } else blk: {
            if (n == groups.len) return null;
            groups[n] = .{ .kind = kind };
            n += 1;
            break :blk &groups[n - 1];
        };
        for (group.ids.items) |had| {
            if (std.mem.eql(u8, had, id)) break;
        } else try group.ids.append(tmp, id);
    }
    return if (n > 0) n else null;
}

test "a ticket's detail loses its title and facts, groups its links and tightens its markdown" {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(std.testing.allocator);
    const detail = "#9 A title\nrepo · doing · med\nholds #1, holds #2, relates to #3, in epic #7\n\nIntro words.\n\n\n## Part\n\nUnder it.\n\nMore.\n";
    try appendTicket(&out, std.testing.allocator, detail, false);
    try std.testing.expectEqualStrings("\x02holds 2 \u{b7} #1 #2\n\x02relates #3\n\x02in epic #7\n\nIntro words.\n\n\x01Part\nUnder it.\n\nMore.\n", out.items);
    out.clearRetainingCapacity();
    try appendTicket(&out, std.testing.allocator, detail, true);
    try std.testing.expectEqualStrings("\x02relates #3\n\x02in epic #7\n\nIntro words.\n\n\x01Part\nUnder it.\n\nMore.\n", out.items);
    // a labels line before the links leaves them grouped, and an id linked both ways shows once
    out.clearRetainingCapacity();
    try appendTicket(&out, std.testing.allocator, "#9 A title\nrepo · doing\nlabels: ui\nrelates to #3, relates to #3\n\nWords.\n", false);
    try std.testing.expectEqualStrings("labels: ui\n\x02relates #3\n\nWords.\n", out.items);
    try std.testing.expectEqual(@as(?u32, 9), detailTicket(detail));
    try std.testing.expectEqual(@as(?u32, null), detailTicket("the gate ran"));
}
