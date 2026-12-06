//! What the drawer once drew as Your move, kept for what Making's needs you and the cards still
//! share: a refusal babylon gave, an action in flight, and the pieces of a to-try check.
const std = @import("std");
const tickets = @import("board.zig");

/// babylon's refusal of what was asked of a Your move item, by the item's id: said in place of
/// its buttons.
/// What babylon refused, or arena says of a check it runs: a row a line.
pub const Refusal = struct {
    id: []const u8,
    text: []const u8,
    /// For a `card:N` note, the card's state when it was said: the note ends when that changes.
    state: u32 = 0,
};

/// An action of a Your move item or of its ticket's card that babylon has not answered yet: its
/// place says `said` and takes no press until it has, or until `until`.
pub const Flight = struct {
    key_buf: [96]u8 = undefined,
    key_len: usize = 0,
    ticket: ?u32 = null,
    label_buf: [32]u8 = undefined,
    label_len: usize = 0,
    said_buf: [48]u8 = undefined,
    said_len: usize = 0,
    until: i64 = 0,
    pressed: i64 = 0,
    drawn: bool = false,
    by_mouse: bool = false,
    /// babylon took it: it waits only on the board to show what it did.
    answered: bool = false,
    /// What the board showed of its item at the press: `App.flightView`.
    view: u64 = 0,

    pub fn init(id: []const u8, ticket: ?u32, action: []const u8) ?Flight {
        var f: Flight = .{ .ticket = ticket };
        if (id.len > f.key_buf.len or action.len > f.label_buf.len) return null;
        @memcpy(f.key_buf[0..id.len], id);
        f.key_len = id.len;
        @memcpy(f.label_buf[0..action.len], action);
        f.label_len = action.len;
        f.said_len = (std.fmt.bufPrint(&f.said_buf, "{s}…", .{doing(action)}) catch return null).len;
        return f;
    }

    pub fn key(f: *const Flight) []const u8 {
        return f.key_buf[0..f.key_len];
    }

    pub fn label(f: *const Flight) []const u8 {
        return f.label_buf[0..f.label_len];
    }

    pub fn said(f: *const Flight) []const u8 {
        return f.said_buf[0..f.said_len];
    }

    /// Whether it is of the item `id`, or of the ticket the item is about.
    pub fn of(f: *const Flight, id: []const u8, ticket: ?u32) bool {
        if (std.mem.eql(u8, f.key(), id)) return true;
        return if (f.ticket) |mine| mine == ticket else false;
    }

    fn doing(action: []const u8) []const u8 {
        const words = [_][2][]const u8{
            .{ "land", "landing" },   .{ "start", "starting" }, .{ "go", "going" },
            .{ "push", "pushing" },   .{ "close", "closing" },  .{ "send back", "sending back" },
            .{ "adopt", "adopting" }, .{ "no", "saying no" },
        };
        for (words) |word| if (std.mem.eql(u8, word[0], action)) return word[1];
        return action;
    }
};

/// A Your move item, or one of its checks, as the actions are run on it.
pub const Item = struct {
    ticket: ?u32 = null,
    /// Its place in babylon's needs_you.
    need: ?usize = null,
    /// Of a to-try tile's item: its place in the need's steps; none while it has no open step.
    step: ?usize = null,
};

/// Whether every item that names a repo names the same one: then its name tells nothing.
pub fn oneRepo(needs: []const tickets.Need) bool {
    var seen: []const u8 = "";
    for (needs) |need| {
        if (need.repo.len == 0) continue;
        if (seen.len == 0) seen = need.repo;
        if (!std.mem.eql(u8, seen, need.repo)) return false;
    }
    return true;
}

/// `text` as two pieces that leave out the repo's name from its `#N repo  ` lead; the whole text
/// and nothing when it has no such lead.
pub fn withoutRepo(text: []const u8, repo: []const u8) [2][]const u8 {
    if (repo.len == 0) return .{ text, "" };
    const hash = std.mem.indexOfScalar(u8, text, '#') orelse return .{ text, "" };
    const at = std.mem.indexOfScalarPos(u8, text, hash, ' ') orelse return .{ text, "" };
    const rest = text[at..];
    if (!std.mem.startsWith(u8, rest, " ") or !std.mem.startsWith(u8, rest[1..], repo)) return .{ text, "" };
    if (!std.mem.startsWith(u8, rest[1 + repo.len ..], "  ")) return .{ text, "" };
    return .{ text[0..at], rest[1 + repo.len ..] };
}

/// Whether `step` is read off a diff: its change is there to be looked at with `o`.
pub fn isLook(step: tickets.TryStep) bool {
    return std.mem.eql(u8, step.kind, "look") and step.range.len > 0;
}

/// Whether `step` has something `o` opens: its doc, or the landed change of a look.
pub fn opens(step: tickets.TryStep) bool {
    return step.doc != null or isLook(step);
}

pub const try_sample =
    \\{"tickets":[],"needs_you":[
    \\{"id":"ask:3","kind":"ask","ticket":16,"repo":"arena","text":"#16 arena  asks: Blue?","actions":[]},
    \\{"id":"sendback:12","kind":"sendback","ticket":12,"repo":"arena","text":"✗ #12 arena  sent back","actions":[]},
    \\{"id":"try:825","kind":"try","ticket":825,"repo":"tlon","text":"#825 tlon  house soak day","since":"2026-11-21T10:00:00Z",
    \\ "machine":"soak day ✓  gate ✓  review ✓   landed f962a56",
    \\ "steps":[
    \\  {"n":1,"text":"remind me in two minutes: it is told, with buttons","result":null,"actions":[
    \\   {"key":"y","label":"✓","argv":["babylon","tried","825","1","ok"]},
    \\   {"key":"n","label":"✗","argv":["babylon","tried","825","1","no"],"needs":"words"}]},
    \\  {"n":2,"text":"how much have I spent this week","result":"ok","actions":[]},
    \\  {"n":3,"text":"add a to-do from the phone","result":null,"actions":[
    \\   {"key":"y","label":"✓","argv":["babylon","tried","825","3","ok"]},
    \\   {"key":"n","label":"✗","argv":["babylon","tried","825","3","no"],"needs":"words"}]}],
    \\ "actions":[{"key":"x","label":"close untried","argv":["babylon","tried","825","skip"]}]},
    \\{"id":"try:811","kind":"try","ticket":811,"repo":"arena","text":"#811 arena  plan · board tabs","since":"2026-11-10T10:00:00Z",
    \\ "machine":"gate ✓  review ✓   landed 3c1e9a0",
    \\ "steps":[{"n":1,"text":"click plan","result":null,"actions":[
    \\   {"key":"y","label":"✓","argv":["babylon","tried","811","1","ok"]},
    \\   {"key":"n","label":"✗","argv":["babylon","tried","811","1","no"],"needs":"words"}]}],
    \\ "actions":[{"key":"x","label":"close untried","argv":["babylon","tried","811","skip"]}]}
    \\]}
;
