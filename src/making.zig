//! Making's panels: counts of what is being made, each a short list of lines, and for one line the
//! tickets it counts with why each is where it is. Everything is read off the board babylon gave;
//! `scope` is the repos the plan is narrowed to (none for all).
const std = @import("std");
const tickets = @import("board.zig");
const sheets = @import("plan.zig");
const wants = @import("want.zig");
const mades = @import("made.zig");
const parts = @import("parts.zig");

pub const Panel = enum(u8) {
    goals,
    where,
    units,
    waiting,
    ideas,
    will_start,
    parked,
    backlog,
    waits,
    verdicts,
    untried,
    days,
    plans,

    pub fn title(p: Panel) []const u8 {
        return switch (p) {
            .where => "where it is",
            .goals => "for what",
            .units => "units",
            .waiting => "waiting on you",
            .ideas => "ideas",
            .will_start => "will start",
            .parked => "parked",
            .backlog => "backlog",
            .waits => "waits on",
            .verdicts => "verdicts",
            .untried => "not tried, by goal",
            .days => "landed",
            .plans => "plans with you",
        };
    }
};

/// Making's panels; the Machine tab's are `machine.panels`.
pub const panels = [_]Panel{ .goals, .where };

/// Want's panels, which the same widget draws.
pub const want_panels = [_]Panel{ .plans, .ideas, .will_start, .parked, .backlog, .waits };

/// Made's panels, which the same widget draws.
pub const made_panels = [_]Panel{ .verdicts, .untried, .days };

/// The most panels any tab draws.
pub const max_panels = want_panels.len;

/// A panel's line: what it counts, and how many tickets it holds. A goal's line says how many of
/// them are moving, and how many of its steps have landed of how many.
pub const Line = struct {
    label: []const u8,
    count: usize = 0,
    moving: ?usize = null,
    epic: ?u32 = null,
    repo: ?[]const u8 = null,
    paused: bool = false,
    landed: u32 = 0,
    total: u32 = 0,
    /// A repo's loose ends: drawn last, with no count of landed.
    loose: bool = false,
    /// A goal's depth in the tree, 0 at the top; a parent goal has child goals, and is `folded`
    /// when they are left out of the lines.
    depth: u8 = 0,
    parent: bool = false,
    folded: bool = false,
    /// Of Making's needs-you line: the planning asks Want holds, said after the label.
    in_want: usize = 0,
    /// Of up next's line: the tickets held by another, which the `waiting` line counts, said after the label.
    behind: usize = 0,
    /// Of a line of `plans with you`: its place in babylon's `needs_you`.
    need: ?usize = null,
};

pub const max_lines = 96;

/// The most planning asks `plans with you` lists.
/// Room for every one a board can hold in practice: Want's tab counts them all, so one past this is counted and not listed.
pub const max_plans = 32;

pub const Lines = struct {
    items: [max_lines]Line = undefined,
    n: usize = 0,
    /// The words of the lines of `plans with you`, which no board text holds whole.
    words: [max_plans][120]u8 = undefined,

    pub fn add(l: *Lines, line: Line) void {
        if (l.n == l.items.len) return;
        l.items[l.n] = line;
        l.n += 1;
    }

    pub fn slice(l: *const Lines) []const Line {
        return l.items[0..l.n];
    }
};

/// A ticket of a line and why it is there.
pub const Entry = struct {
    ticket: u32,
    repo: ?[]const u8,
    name: []const u8,
    why: []const u8,
    /// Its place in `plan.goals`, `no_goal` for a ticket in none; set by `collect`.
    goal: u16 = no_goal,
    /// Its goal is a repo's loose ends, which the list puts after the goals.
    loose: bool = false,
    /// How far along it is, what a goal's tickets are ordered by, then their place in the goal.
    rank: u8 = 0,
    step: u16 = 0,
    /// Its place in the gate line, 0 when it has none; what the reviewed list is ordered by.
    order: u32 = 0,
    /// How far down a chain of waits it is, 0 for the head of the chain: what the waits-on list indents by.
    depth: u8 = 0,
    /// The tickets that move together with it (one gate run, one coming batch), 0 when it rides
    /// alone; `head` is what the box over them says.
    group: u32 = 0,
    head: []const u8 = "",
    /// The place in the gate line of its group's first ticket, its own when it rides alone: boxes
    /// and lone tickets stay in the line's order.
    lead: u32 = 0,
    /// Something is working on it now (`active`); drawn, never what orders the list.
    active: bool = false,
    /// When its builder first began on it, in seconds; the latest value when it has not started.
    /// Every list orders by it, oldest first, so a row keeps its place as its work changes hands.
    started: i64 = no_start,
    /// The earliest `started` of its group (a gate run, a batch), its own when it rides alone.
    began: i64 = no_start,
    /// It landed today: a row of the goals lists babylon keeps sending until midnight, drawn dim.
    landed: bool = false,

    /// Of a row of Made: the second it landed, 0 when babylon sent none.
    landed_at: i64 = 0,
    /// Of a row of the needs-you line: its place in babylon's `needs_you`; `ticket` is 0 when it has none.
    need: ?usize = null,
    /// Of the up-next list: its goal's top goal, its own place in next, and the first place of any
    /// ticket of that top goal, which is where the goal's group stands.
    top: u16 = no_goal,
    /// Its goal's place in a walk of its top goal's tree, parent before children: 0 for the top.
    branch: u32 = 0,
    at: u32 = std.math.maxInt(u32),
    first: u32 = std.math.maxInt(u32),
};

pub const no_goal = std.math.maxInt(u16);

/// Whether the reviewed list gives a together stack one gate place on its box, its first step's,
/// and none on its steps. Off until the stack's last step turns it on.
pub var one_gate_place = false;

const no_start = std.math.maxInt(i64);

pub const Found = struct {
    items: [sheets.max_rows]Entry = undefined,
    n: usize = 0,
    /// How many there are, past the room for them.
    total: usize = 0,
    buf: [16 * 1024]u8 = undefined,
    used: usize = 0,
    find: []const u8 = "",
    repos: []const []const u8 = &.{},
    /// The list is in an order of its own, not grouped by goal: the gate line's.
    flat: bool = false,
    /// A where-it-is list after up next (building to installed): its goals and stacks are always
    /// open, never folded.
    open: bool = false,
    /// Made's list: each group is the goal its landed tickets are under, drawn as a goal's two rows.
    goals: bool = false,
    /// Made's list is one goal's (or no goal's) tickets, which the list's own title names.
    one_goal: bool = false,
    /// Up next's list: it opens with the line of what starts next, and its rows carry their place in next.
    starts: bool = false,
    /// Up next's list: its goal rows say how many steps wait apart from the rows listed.
    up_next: bool = false,
    /// A where-it-is list from building to installing that groups by goal: the stage word of its
    /// line, which its goal rows lead with.
    stage: []const u8 = "",
    /// The reviewed list: a together stack's box says its gate place, so its steps' rows do not.
    boxes_stacks: bool = false,

    pub fn add(f: *Found, ticket: u32, repo: ?[]const u8, name: []const u8, comptime fmt: []const u8, args: anytype) void {
        if (f.find.len > 0 and !tickets.holds(f.find, ticket, name, repo orelse "")) return;
        f.total += 1;
        if (f.n == f.items.len) return;
        const why = std.fmt.bufPrint(f.buf[f.used..], fmt, args) catch "";
        const start = f.used;
        f.used += why.len;
        f.items[f.n] = .{ .ticket = ticket, .repo = repo, .name = name, .why = f.buf[start..f.used] };
        f.n += 1;
    }

    pub fn slice(f: *const Found) []const Entry {
        return f.items[0..f.n];
    }
};

/// Which goal heads of Making's list the human opened or closed, kept while arena runs, each for
/// the filter (`key`) it was done under. The oldest is forgotten when the table is full.
pub const Folds = struct {
    marks: [48]Mark = undefined,
    n: usize = 0,
    next: usize = 0,

    pub const Mark = struct { key: u64, epic: u32, open: bool };

    /// Whether the head of `epic` was left open (true) or closed (false) under `key`; none when untouched.
    pub fn get(f: *const Folds, key: u64, epic: u32) ?bool {
        for (f.marks[0..f.n]) |m| if (m.key == key and m.epic == epic) return m.open;
        return null;
    }

    pub fn set(f: *Folds, key: u64, epic: u32, open: bool) void {
        for (f.marks[0..f.n]) |*m| if (m.key == key and m.epic == epic) {
            m.open = open;
            return;
        };
        if (f.n < f.marks.len) {
            f.marks[f.n] = .{ .key = key, .epic = epic, .open = open };
            f.n += 1;
        } else {
            f.marks[f.next] = .{ .key = key, .epic = epic, .open = open };
            f.next = (f.next + 1) % f.marks.len;
        }
    }
};

/// The filter a list is under: the repo, the goal and the line of the panel it lists.
pub fn foldKey(repos: []const []const u8, goal: ?u16, panel: Panel, line: usize) u64 {
    var h = std.hash.Wyhash.init(0);
    for (repos) |r| h.update(r);
    h.update(std.mem.asBytes(&@as(u16, goal orelse no_goal - 1)));
    h.update(std.mem.asBytes(&@backingInt(panel)));
    h.update(std.mem.asBytes(&line));
    return h.final();
}

/// What decides whether a goal's head of the list is folded.
pub const Fold = struct { folds: *const Folds, key: u64 };

pub const no_folds: Folds = .{};

/// How many goals the list has heads for.
pub fn goalsIn(found: *const Found) usize {
    if (found.flat) return 0;
    var n: usize = 0;
    var last: ?u16 = null;
    for (found.slice()) |e| {
        if (e.goal == no_goal or (last != null and last.? == e.goal)) continue;
        n += 1;
        last = e.goal;
    }
    return n;
}

/// Whether the head of `goal` in the list `found` is folded: as the human left it, else folded
/// when the list has more than one goal.
pub fn isFolded(found: *const Found, given: *const tickets.Plan, fold: Fold, goal: u16) bool {
    if (found.flat or found.open or goal == no_goal or goal >= given.goals.len) return false;
    if (fold.folds.get(fold.key, given.goals[goal].epic)) |open| return !open;
    return given.goals[goal].stack != null or goalsIn(found) > 1;
}

/// A line of the list the keys can be on: a goal's head, or a ticket by its place in the found ones.
pub const Pickable = union(enum) { head: u16, row: usize };

/// What the keys can be on in `found`, in order: each goal's head and, unless it is folded, its
/// tickets; a list in an order of its own has tickets only.
pub fn pickables(found: *const Found, given: *const tickets.Plan, fold: Fold, out: []Pickable) usize {
    var n: usize = 0;
    var last: ?u16 = null;
    for (found.slice(), 0..) |e, i| {
        if (!found.flat and e.goal != no_goal and (last == null or last.? != e.goal)) {
            if (n < out.len) out[n] = .{ .head = e.goal };
            n += 1;
        }
        last = e.goal;
        if (!found.flat and isFolded(found, given, fold, e.goal)) continue;
        if (n < out.len) out[n] = .{ .row = i };
        n += 1;
    }
    return @min(n, out.len);
}

/// What the panels are narrowed to: the repos (none for all) and the find line.
pub const Scope = struct {
    repos: []const []const u8 = &.{},
    find: []const u8 = "",
    /// The goal the counts and the list are narrowed to: its place in `plan.goals`; the goals panel
    /// ignores it so another goal can be picked.
    goal: ?u16 = null,
    /// Which parent goals of the goals panel the human opened or folded, under `tree_key`.
    folds: *const Folds = &no_folds,
    /// The second ages and days are counted from, for the panels that bucket by when.
    epoch: i64 = 0,

    pub fn has(scope: Scope, repo: ?[]const u8) bool {
        if (scope.repos.len == 0) return true;
        for (scope.repos) |r| if (std.mem.eql(u8, r, repo orelse "")) return true;
        return false;
    }
};

/// The stage word a ticket in `plan.now` stands at: building until it is handed to review, then the
/// words of the where-it-is list. Held at the gate queue reads reviewed, as where it is puts it;
/// babylon's `installing` rows (plan_view.ex `now`) and what is past the gate read installing.
pub fn nowWord(item: tickets.NowItem) []const u8 {
    if (std.mem.eql(u8, item.state, "installing")) return "installing";
    if (!std.mem.eql(u8, item.state, "landing")) return "building";
    const stage = item.stage orelse "";
    if (std.mem.eql(u8, stage, "reviewing") or std.mem.eql(u8, stage, "failed")) return "reviewing";
    if (std.mem.eql(u8, stage, "queued") or std.mem.eql(u8, stage, "held")) return "reviewed";
    if (std.mem.eql(u8, stage, "verifying")) return "verifying";
    return "installing";
}

/// The steps of a ticket's way to main in the order the human chose.
const where_labels = [_][]const u8{ "needs you", "up next", "building", "reviewing", "reviewed", "verifying", "installing", "waiting" };

/// The line of what waits on the human: babylon's `needs_you` items, not tickets of the process.
pub const where_needs = 0;

pub const where_up_next = 1;

pub const where_reviewed = 4;

const where_verifying = 5;

const where_installing = 6;

/// The line of tickets another ticket holds: blocked ones, which no stage line counts.
pub const where_waiting = 7;

/// Past the last line of where it is: a ticket that landed and finished installing is on none.
const where_installed = 8;

/// The line of `where_labels` a card's `phase` puts it on; none for a ticket outside the process.
/// A ticket up next that another holds is on the waiting line. One held on a ticket while built,
/// sent back or held for the human stays in the step its work is in
/// (reviewed for one held at the gate queue; else building while a Claude holds it, else up next),
/// and says why in its row.
fn rowOf(card: *const tickets.Card) ?usize {
    const eql = std.mem.eql;
    const phase = card.phase orelse return null;
    if (isBlocked(card)) return where_waiting;
    if (eql(u8, phase, "up_next")) return where_up_next;
    if (eql(u8, phase, "building") or eql(u8, phase, "held_ticket")) return where_up_next + 1;
    if (eql(u8, phase, "reviewing")) return where_up_next + 2;
    if (eql(u8, phase, "gate_queue")) return where_reviewed;
    if (eql(u8, phase, "verifying")) return where_verifying;
    if (eql(u8, phase, "landing") or eql(u8, phase, "install_queue") or eql(u8, phase, "installing")) return where_installing;
    if (eql(u8, phase, "installed")) return where_installed;
    if (eql(u8, phase, "held_human") and card.status == .review) return where_reviewed;
    if (eql(u8, phase, "fixing") or eql(u8, phase, "held_human")) return if (card.heldBy() != null) where_up_next + 1 else where_up_next;
    return null;
}

/// Whether a ticket up next is held by another ticket: the only meaning "waiting" has.
fn isBlocked(card: *const tickets.Card) bool {
    const phase = card.phase orelse return false;
    return std.mem.eql(u8, phase, "up_next") and card.blocked_by.len > 0;
}

/// The line of a ticket in a stack: a blocked step stands on up next, as a step not started does.
fn stageOf(card: *const tickets.Card) ?usize {
    const row = rowOf(card) orelse return null;
    return if (row == where_waiting) where_up_next else row;
}

/// `rowOf`, but a step of a together-stack whose whole-stack review has not approved stays on the
/// reviewing line, as does one that review sent back to its builder: `reviewed` is only what is
/// ready to gate.
fn rowIn(b: *const tickets.Board, card: *const tickets.Card) ?usize {
    const row = rowOf(card) orelse return null;
    const given = b.plan() orelse return row;
    const gi = togetherOf(given, card) orelse return row;
    const ride = b.ride(given.goals[gi].epic);
    if (ride == .approved) return row;
    if (row == where_reviewed) return where_up_next + 2;
    if (ride == .changes and sentBack(card)) return where_up_next + 2;
    return row;
}

/// `stageOf`, with `rowIn`'s rule for a together-stack's steps.
fn stageIn(b: *const tickets.Board, card: *const tickets.Card) ?usize {
    const row = rowIn(b, card) orelse return null;
    return if (row == where_waiting) where_up_next else row;
}

/// Where a together-stack's whole-stack review stands, in words for its row; none for a stack
/// that lands each, which has no such review.
pub fn rideLine(b: *const tickets.Board, goal: tickets.Goal, buf: []u8) ?[]const u8 {
    const land = goal.land orelse return null;
    if (goal.stack == null or !std.mem.eql(u8, land, "together")) return null;
    var w: std.Io.Writer = .fixed(buf);
    switch (b.ride(goal.epic)) {
        .waiting => {
            // reviewed: its own review passed (on the reviewed line by `rowOf`), not one still in review
            var reviewed: usize = 0;
            var place: ?u32 = null;
            for (goal.steps) |step| if (cardOf(b, step.ticket)) |card| {
                reviewed += @intFromBool(rowOf(card) == where_reviewed);
                if (card.phase_detail) |d| if (d.place) |p| {
                    place = @min(place orelse p, p);
                };
            };
            w.print("{d}/{d} reviewed \u{b7} whole-stack review waits", .{ reviewed, goal.steps.len }) catch {};
            if (place) |p| w.print(" (gate place {d})", .{p}) catch {};
        },
        .reviewing => w.writeAll("whole-stack review running") catch {},
        .approved => w.writeAll("whole-stack review approved") catch {},
        .changes => {
            w.writeAll("back to builders:") catch {};
            var first = true;
            for (goal.steps) |step| {
                const card = cardOf(b, step.ticket) orelse continue;
                if (!sentBack(card)) continue;
                w.print("{s} #{d}", .{ if (first) "" else ",", step.ticket }) catch {};
                first = false;
            }
            // every step it sent back is fixed and resubmitted: the review has yet to run again
            if (first) {
                w.end = 0;
                w.writeAll("whole-stack review asked for changes \u{b7} runs again") catch {};
            }
        },
    }
    return w.buffered();
}

/// Whether the whole-stack review sent `card` back to its builder: it is fixing with must-fix comments open.
fn sentBack(card: *const tickets.Card) bool {
    const phase = card.phase orelse return false;
    const open = card.open_comments orelse return false;
    return std.mem.eql(u8, phase, "fixing") and open.must() > 0;
}

/// Whether something is working on `ticket` now, from babylon's own facts: its Claude building it
/// with nothing awaited, stalled or paused, or the pipeline running a stage of it. Queued, held,
/// sent back, awaited and parked are not.
pub fn active(b: *const tickets.Board, ticket: u32) bool {
    const card = cardOf(b, ticket) orelse return false;
    const eql = std.mem.eql;
    const phase = card.phase orelse return false;
    if (card.waiting_on != null) return false;
    if (b.plan()) |given| for (given.now) |item| if (item.ticket == ticket and (item.stalled != null or item.paused)) return false;
    return eql(u8, phase, "building") or eql(u8, phase, "reviewing") or eql(u8, phase, "verifying") or eql(u8, phase, "landing") or eql(u8, phase, "installing");
}

/// A tag drawn red (a ticket sent back) or amber (one that needs the human).
pub const Flag = struct { red: bool, text: []const u8 };

/// Whether a `held_human` ticket waits on the human: an ask, a hold or words that name them; a wait
/// on a run is babylon's `held_human` too, but nothing waits on the human for it.
fn needsYou(card: *const tickets.Card) bool {
    const why = if (card.phase_detail) |d| d.why orelse "" else "";
    if (std.mem.eql(u8, why, "ask") or std.mem.eql(u8, why, "hold")) return true;
    const on = card.waiting_on orelse return true;
    const words = on.@"for" orelse return on.ticket == null;
    return std.mem.startsWith(u8, words, "ask #") or std.mem.startsWith(u8, words, "the human") or std.mem.startsWith(u8, words, "hold");
}

/// The flag of a ticket sent back from its gate or review, with its cause from the stage note, or
/// held for the human, with why; none for any other. Babylon's `stops` counts waits with send-backs,
/// so no count is said.
pub fn flagOf(card: *const tickets.Card, buf: []u8) ?Flag {
    const eql = std.mem.eql;
    const phase = card.phase orelse return null;
    if (eql(u8, phase, "fixing")) {
        const note = std.mem.sliceTo(card.stage_note, '\n');
        const cause = if (note.len > 0) note else "sent back";
        return .{ .red = true, .text = cause };
    }
    if (eql(u8, phase, "held_human") and needsYou(card)) {
        const why = if (card.phase_detail) |d| d.why orelse "" else "";
        if (eql(u8, why, "ask") and (card.isEpic() or card.isPlan())) return .{ .red = false, .text = "asks you in Want" };
        return .{ .red = false, .text = std.fmt.bufPrint(buf, "needs you{s}{s}", .{ if (why.len > 0) ": " else "", why }) catch "needs you" };
    }
    return null;
}

/// `flagOf`, but a step the whole-stack review sent back says so with its comment count, in `buf`.
pub fn flagIn(b: *const tickets.Board, card: *const tickets.Card, buf: []u8) ?Flag {
    if (sentBack(card) and rowIn(b, card) == where_up_next + 2) {
        const text = std.fmt.bufPrint(buf, "\u{25d0} fixing review: {d}", .{card.open_comments.?.must()}) catch return flagOf(card, buf);
        return .{ .red = true, .text = text };
    }
    return flagOf(card, buf);
}

/// The word of the line `step` is on, by the rule `stackPips` and the lists use: `landed` once it is
/// closed, `waiting` when it is up next but a ticket holds it, else the line's own word.
pub fn stepWord(b: *const tickets.Board, step: tickets.Step) []const u8 {
    if (!stepOpen(step)) return step.state;
    const row = if (cardOf(b, step.ticket)) |card| stageIn(b, card) orelse where_up_next else where_up_next;
    if (row == where_up_next and tickets.Wait.first(step.waits_on) != null) return "waiting";
    return if (row < where_labels.len) where_labels[row] else "landed";
}

/// How many of goal `at`'s open steps a ticket holds, by the `waiting` line's own rule, and are none
/// of the rows `found` lists for it. A held step is counted once: by the deepest goal holding it that
/// has a row in `found`, so a child goal with a row counts its own and one with none leaves them here.
pub fn waitingApart(b: *const tickets.Board, found: *const Found, at: u16) usize {
    const given = b.plan() orelse return 0;
    const goal = given.goals[at];
    var n: usize = 0;
    steps: for (goal.steps) |step| {
        if (!stepOpen(step)) continue;
        const card = cardOf(b, step.ticket) orelse continue;
        if (!isBlocked(card)) continue;
        if (!(Scope{ .repos = found.repos }).has(card.repo)) continue;
        if (found.find.len > 0 and !tickets.holds(found.find, card.id, card.name(), card.repo orelse "")) continue;
        for (given.goals, 0..) |child, ci| if (ci != at and below(given, ci, goal.epic) and hasRow(found, ci)) for (child.steps) |s| if (s.ticket == step.ticket) continue :steps;
        for (found.slice()) |e| if (e.goal == at and e.ticket == step.ticket) continue :steps;
        n += 1;
    }
    return n;
}

/// Whether goal `g` sits somewhere under the goal whose epic is `epic`.
fn below(given: *const tickets.Plan, g: usize, epic: u32) bool {
    var at = g;
    for (0..8) |_| {
        const up = given.goals[at].goal orelse return false;
        if (up == epic) return true;
        at = for (given.goals, 0..) |goal, i| {
            if (goal.epic == up) break i;
        } else return false;
    }
    return false;
}

fn hasRow(found: *const Found, g: usize) bool {
    for (found.slice()) |e| if (e.goal == g) return true;
    return false;
}

/// One glyph per step of a stack, in its order: `●` landed, `◐` building, `◒` in review, the gate or
/// landing, `○` waiting; as many as fit `buf`.
pub fn stackPips(b: *const tickets.Board, goal: tickets.Goal, buf: []u8) []const u8 {
    var n: usize = 0;
    for (goal.steps) |step| {
        const pip: []const u8 = if (!stepOpen(step)) "\u{25cf}" else if (cardOf(b, step.ticket)) |card| switch (stageIn(b, card) orelse where_up_next) {
            where_up_next => "\u{25cb}",
            where_up_next + 1 => "\u{25d0}",
            else => "\u{25d2}",
        } else "\u{25cb}";
        if (n + pip.len > buf.len) break;
        @memcpy(buf[n..][0..pip.len], pip);
        n += pip.len;
    }
    return buf[0..n];
}

/// Whether `ticket` is in the goal `scope` is narrowed to; every ticket when it is narrowed to none.
fn inGoal(scope: Scope, given: *const tickets.Plan, ticket: u32) bool {
    const g = scope.goal orelse return true;
    if (g >= given.goals.len) return true;
    for (given.goals[g].steps) |step| if (step.ticket == ticket) return true;
    return false;
}

/// What `View.making_goal` holds for goals-panel line `line`: the goal's epic, 0 for everything.
pub fn goalEpic(b: *const tickets.Board, scope: Scope, line: usize) u32 {
    const at = goalAt(b, scope, line) orelse return 0;
    return b.plan().?.goals[at].epic;
}

/// `Scope.goal` for the goal `epic` names; none while that goal is not on the board.
pub fn goalOfEpic(b: *const tickets.Board, epic: u32) ?u16 {
    if (epic == 0) return null;
    const given = b.plan() orelse return null;
    for (given.goals, 0..) |goal, i| if (goal.epic == epic) return @intCast(i);
    return null;
}

/// The goal line `line` of the goals panel is, as `Scope.goal` has it: none for everything.
fn goalAt(b: *const tickets.Board, scope: Scope, line: usize) ?u16 {
    if (line == 0) return null;
    var which: [max_lines]usize = undefined;
    const n = openGoals(b, scope, &which);
    return if (line <= n) @intCast(which[line - 1]) else null;
}

/// Whether a Claude is at it: it holds one of its repo's slots.
fn building(item: tickets.NowItem) bool {
    return std.mem.eql(u8, item.state, "building");
}

/// Why `item` of next is held back: 0 slot full, 1 waits on a ticket, 2 same files, 3 load, 4 you;
/// none when nothing does (it will start).
pub fn whyOf(item: tickets.Next) ?usize {
    const eql = std.mem.eql;
    if (item.held) |held| {
        if (eql(u8, held.why, "blocked")) return 1;
        if (eql(u8, held.why, "overlap")) return 2;
        for ([_][]const u8{ "cap", "repo cap", "project cap", "gate queue" }) |cap| if (eql(u8, held.why, cap)) return 0;
        if (std.mem.indexOf(u8, held.why, "load") != null) return 3;
        if (eql(u8, held.why, "asked") or eql(u8, held.why, "sent back")) return 4;
    }
    if (tickets.Wait.first(item.waits_on)) |on| if (on.ticket != null) return 1;
    return null;
}

/// Whether a Claude is building `ticket` now: one held for the human or on a ticket is held, not building.
fn buildingNow(b: *const tickets.Board, given: *const tickets.Plan, ticket: u32) bool {
    if (cardOf(b, ticket)) |card| if (card.phase) |phase| return std.mem.eql(u8, phase, "building") and active(b, ticket);
    for (given.now) |item| if (item.ticket == ticket) return building(item) and item.waiting_on == null and item.stalled == null and !item.paused;
    return false;
}

fn inNow(given: *const tickets.Plan, ticket: u32) bool {
    for (given.now) |item| if (item.ticket == ticket) return true;
    return false;
}

pub fn cardOf(b: *const tickets.Board, id: u32) ?*const tickets.Card {
    for (b.cards()) |*card| if (card.id == id) return card;
    return null;
}

fn repoOf(b: *const tickets.Board, given: *const tickets.Plan, id: u32) ?[]const u8 {
    if (cardOf(b, id)) |card| return card.repo;
    for (given.now) |item| if (item.ticket == id) return item.repo;
    for (given.next) |item| if (item.ticket == id) return item.repo;
    return null;
}

fn nameOf(b: *const tickets.Board, given: *const tickets.Plan, id: u32) []const u8 {
    if (cardOf(b, id)) |card| return card.name();
    for (given.now) |item| if (item.ticket == id) return item.name();
    for (given.next) |item| if (item.ticket == id) return item.name();
    return "";
}

fn isOpen(goal: tickets.Goal) bool {
    return goal.total == 0 or goal.landed < goal.total;
}

fn stepOpen(step: tickets.Step) bool {
    return !std.mem.eql(u8, step.state, "landed") and !std.mem.eql(u8, step.state, "closed");
}

fn goalIn(b: *const tickets.Board, given: *const tickets.Plan, goal: tickets.Goal, scope: Scope) bool {
    if (scope.repos.len == 0) return true;
    for (goal.steps) |step| if (scope.has(repoOf(b, given, step.ticket))) return true;
    return false;
}

/// What the goals panel's own folds are kept under, whatever the filter: no list's line is this
/// far down, so no goal head's key is the same.
pub fn treeKey() u64 {
    return foldKey(&.{}, null, .goals, max_lines);
}

/// Past this many goal lines the panel is short of room, and a parent goal starts folded.
pub const fold_over = 6;

const Walk = struct {
    b: *const tickets.Board,
    given: *const tickets.Plan,
    scope: Scope,
    /// Every parent unfolded, whatever the panel's fold says.
    all: bool,
    many: bool = false,
    out: *[max_lines]usize,
    depth: *[max_lines]u8,
    n: usize = 0,

    fn visit(w: *Walk, gi: usize, level: u8) void {
        const goal = w.given.goals[gi];
        if (w.n == max_lines or level > 8 or !isOpen(goal) or !goalIn(w.b, w.given, goal, w.scope)) return;
        w.out[w.n] = gi;
        w.depth[w.n] = level;
        w.n += 1;
        if (!w.all and !w.unfolded(goal)) return;
        for (goal.children) |child| if (placeOf(w.given, child)) |ci| w.visit(ci, level + 1);
    }

    fn unfolded(w: *Walk, goal: tickets.Goal) bool {
        return w.scope.folds.get(treeKey(), goal.epic) orelse !w.many;
    }

    fn isLane(w: *const Walk, goal: tickets.Goal) bool {
        for (w.b.planLanes()) |lane| if (lane.goal == goal.epic) return true;
        return false;
    }

    /// The lanes' goals first, in the lanes' order, then the rest in the plan's.
    fn tops(w: *Walk) void {
        w.n = 0;
        for (w.b.planLanes()) |lane| if (placeOf(w.given, lane.goal)) |i| {
            const goal = w.given.goals[i];
            if (goal.goal == null and !isLoose(w.b, goal)) w.visit(i, 0);
        };
        for ([_]bool{ false, true }) |loose| for (w.given.goals, 0..) |goal, i| {
            if (isLoose(w.b, goal) != loose) continue;
            if (goal.goal == null and !loose and w.isLane(goal)) continue;
            const parent = goal.goal orelse {
                w.visit(i, 0);
                continue;
            };
            if (placeOf(w.given, parent) == null) w.visit(i, 0);
        };
    }
};

/// Whether a child goal of `goal` is open and in scope, so it is a line when the parent is unfolded.
fn shownChild(b: *const tickets.Board, given: *const tickets.Plan, scope: Scope, goal: tickets.Goal) bool {
    for (goal.children) |child| if (placeOf(given, child)) |ci| {
        if (isOpen(given.goals[ci]) and goalIn(b, given, given.goals[ci], scope)) return true;
    };
    return false;
}

/// The goal that holds `ticket` closest to it: of the goals whose steps have it (a parent's are the
/// whole subtree's), the one with the fewest steps, a child before its parent. A ticket linked to
/// a parent itself has the parent.
fn ownerOf(given: *const tickets.Plan, ticket: u32) ?usize {
    var best: ?usize = null;
    for (given.goals, 0..) |goal, gi| for (goal.steps) |step| if (step.ticket == ticket) {
        if (best == null or goal.steps.len <= given.goals[best.?].steps.len) best = gi;
    };
    return best;
}

/// Whether `goal` is its repo's loose ends: babylon flags its epic's card.
pub fn isLoose(b: *const tickets.Board, goal: tickets.Goal) bool {
    return if (cardOf(b, goal.epic)) |card| card.loose else false;
}

fn placeOf(given: *const tickets.Plan, epic: u32) ?usize {
    for (given.goals, 0..) |goal, i| if (goal.epic == epic) return i;
    return null;
}

/// The open goals in scope in the board's tree order, a parent before its children, by their place
/// among the plan's and how deep each is, a repo's loose ends after the others; `all` leaves no
/// parent folded.
fn goalTree(b: *const tickets.Board, scope: Scope, all: bool, out: *[max_lines]usize, depth: *[max_lines]u8) usize {
    const given = b.plan() orelse return 0;
    var w: Walk = .{ .b = b, .given = given, .scope = scope, .all = true, .out = out, .depth = depth };
    w.tops();
    w.many = w.n > fold_over;
    w.all = all;
    w.tops();
    return w.n;
}

fn openGoals(b: *const tickets.Board, scope: Scope, out: *[max_lines]usize) usize {
    var depth: [max_lines]u8 = undefined;
    return goalTree(b, scope, false, out, &depth);
}

/// Whether the ticket that landed today is in the goals list of goal `gi` (every goal when none)
/// and in the repos of `scope`.
fn landedIn(given: *const tickets.Plan, scope: Scope, one: tickets.LandedOne, gi: ?u16) bool {
    if (!scope.has(one.repo)) return false;
    const g = gi orelse return true;
    for (given.goals[g].steps) |step| if (step.ticket == one.ticket) return true;
    return false;
}

fn inGoals(given: *const tickets.Plan, ticket: u32) bool {
    for (given.goals) |goal| for (goal.steps) |step| if (step.ticket == ticket) return true;
    return false;
}

fn repoNames(b: *const tickets.Board, scope: Scope) []const []const u8 {
    return if (scope.repos.len > 0) scope.repos else b.names;
}

/// The lines of `panel`, each with how many tickets it holds.
pub fn lines(b: *const tickets.Board, scope: Scope, panel: Panel, out: *Lines) void {
    out.n = 0;
    const given = b.plan() orelse return;
    var found: Found = undefined;
    switch (panel) {
        .where => {
            for (where_labels, 0..) |label, i| out.add(.{ .label = label, .count = countOf(b, scope, panel, i, &found) });
            var needs: [max_plans]usize = undefined;
            out.items[where_needs].in_want = planningNeeds(b, scope, &needs);
            out.items[where_up_next].behind = out.items[where_waiting].count;
        },
        .plans => {
            var needs: [max_plans]usize = undefined;
            for (needs[0..planningNeeds(b, scope, &needs)], 0..) |at, i| {
                var w: std.Io.Writer = .fixed(&out.words[i]);
                planWords(b, b.needsYou()[at], &w);
                out.add(.{ .label = w.buffered(), .count = 1, .need = at });
            }
        },
        .goals => {
            var which: [max_lines]usize = undefined;
            var depth: [max_lines]u8 = undefined;
            const n = goalTree(b, scope, false, &which, &depth);
            const all = countOf(b, scope, panel, 0, &found);
            const landed = landedRows(&found);
            const said = std.fmt.bufPrint(&out.words[0], "everything \u{b7} {d} open \u{b7} {d} landed today", .{ all - landed, landed }) catch "everything";
            out.add(.{ .label = said, .count = all });
            for (which[0..n], 0..) |gi, i| {
                const goal = given.goals[gi];
                var moving: usize = 0;
                for (goal.steps) |step| for (given.now) |item| if (item.ticket == step.ticket and std.mem.eql(u8, item.state, "building")) {
                    moving += 1;
                };
                const parent = shownChild(b, given, scope, goal);
                const folded = parent and (i + 1 == n or depth[i + 1] <= depth[i]);
                out.add(.{ .label = goal.name(), .count = countOf(b, scope, panel, i + 1, &found), .moving = moving, .epic = goal.epic, .paused = goal.paused or @import("tabs.zig").pausedWhy(given, b, goal) != null, .loose = isLoose(b, goal), .landed = if (isLoose(b, goal)) 0 else goal.landed, .total = if (isLoose(b, goal)) 0 else goal.total, .depth = depth[i], .parent = parent, .folded = folded });
            }
        },
        .units, .waiting => {},
        .ideas, .will_start, .parked, .backlog, .waits => wants.lines(b, scope, panel, out),
        .verdicts, .untried, .days => mades.lines(b, scope, panel, out),
    }
}

/// How many of the rows `found` holds landed today.
fn landedRows(found: *const Found) u32 {
    var n: u32 = 0;
    for (found.slice()) |e| n += @intFromBool(e.landed);
    return n;
}

fn countOf(b: *const tickets.Board, scope: Scope, panel: Panel, line: usize, found: *Found) usize {
    found.n = 0;
    found.total = 0;
    found.used = 0;
    collect(b, scope, 0, panel, line, found);
    return found.total;
}

/// The tickets line `line` of `panel` counts, `epoch` the second their ages are counted from, by
/// goal, those of none last, and within a goal by how far along each is.
pub fn collect(b: *const tickets.Board, scope: Scope, epoch: i64, panel: Panel, line: usize, out: *Found) void {
    const given = b.plan() orelse return;
    const from = out.n;
    collectLine(b, scope, epoch, panel, line, out);
    if (panel == .where and line == where_needs) {
        out.flat = true;
        return;
    }
    // up next is a planning list, which folds (his words, 11:36); the lines after it never fold
    out.open = panel == .where and line != where_up_next;
    if (panel == .verdicts or panel == .untried or panel == .days) {
        out.flat = true;
        out.goals = true;
        out.one_goal = panel == .untried;
        return;
    }
    for (out.items[from..out.n]) |*entry| {
        settle(b, given, entry);
        entry.active = active(b, entry.ticket);
    }
    out.flat = (panel == .where and (line == where_reviewed or line == where_verifying)) or panel == .ideas or panel == .parked or panel == .waits or (panel == .will_start and line == 0);
    if (!out.flat) {
        if (panel == .where and line > where_up_next and line < where_waiting) out.stage = where_labels[line];
        if (panel == .where and line == where_up_next) {
            out.up_next = true;
            out.starts = given.next.len > 0;
            return byNext(given, out.items[from..out.n]);
        }
        for (out.items[from..out.n]) |*e| {
            e.top = if (e.goal == no_goal) no_goal else topOf(given, e.goal);
            e.branch = 0;
            if (e.top != no_goal) _ = branchOf(given, e.top, e.goal, &e.branch, 0);
        }
        return std.sort.insertion(Entry, out.items[from..out.n], {}, before);
    }
    if (panel == .where) groupEntries(b, given, out, from, line);
    for (out.items[from..out.n]) |*e| {
        e.lead = e.order;
        e.began = e.started;
        if (e.group != 0) for (out.items[from..out.n]) |o| if (o.group == e.group) {
            e.lead = @min(e.lead, o.order);
            e.began = @min(e.began, o.started);
        };
    }
    std.sort.insertion(Entry, out.items[from..out.n], {}, inLine);
}

/// The place in `given.goals` of the stack `card` is a step of, when the stack lands together and
/// so rides the gate as one train; a stack that lands each lands step by step.
fn togetherOf(given: *const tickets.Plan, card: *const tickets.Card) ?usize {
    const gi = tickets.stackOf(given, card) orelse return null;
    const land = given.goals[gi].land orelse return null;
    return if (std.mem.eql(u8, land, "together")) gi else null;
}

/// How far its stack has got, when `card`'s stage note says its together stack holds it.
fn stackHold(b: *const tickets.Board, card: *const tickets.Card) ?tickets.StackCount {
    if (std.mem.indexOf(u8, card.stage_note, "its stack") == null) return null;
    const given = b.plan() orelse return null;
    const gi = togetherOf(given, card) orelse return null;
    return tickets.stackCount(given, given.goals[gi]);
}

/// The place among the entries from `from` of the first one of `repo`: one number a repo.
fn repoRank(out: *const Found, from: usize, repo: []const u8) u32 {
    for (out.items[from..out.n], 0..) |o, j| if (std.mem.eql(u8, o.repo orelse "", repo)) return @intCast(j);
    return 0;
}

fn listed(out: *const Found, from: usize, ticket: u32) bool {
    for (out.items[from..out.n]) |o| if (o.ticket == ticket) return true;
    return false;
}

/// Sets `group` and `head` on the entries from `from`: each running gate with its train, and in the
/// reviewed list each repo's coming batch of its own gate line, a stack's queued steps as one group.
/// The reviewed list is ordered repo by repo.
fn groupEntries(b: *const tickets.Board, given: *const tickets.Plan, out: *Found, from: usize, line: usize) void {
    for (out.items[from..out.n]) |*e| {
        const card = cardOf(b, e.ticket) orelse continue;
        if (togetherOf(given, card)) |gi| {
            const epic = given.goals[gi].epic;
            var members: usize = 0;
            for (out.items[from..out.n]) |o| members += @intFromBool(if (cardOf(b, o.ticket)) |other| togetherOf(given, other) == gi else false);
            const repo = card.repo orelse "";
            const sep = if (repo.len > 0) " \u{b7} " else "";
            if (line == where_verifying) {
                e.group = 0x4000_0000 | epic;
                e.head = headFor(out, "gate run \u{b7} stack #{d} \u{b7} {d} steps", .{ epic, members });
            } else {
                const count = tickets.stackCount(given, given.goals[gi]);
                e.group = epic;
                var first_place: ?u32 = null;
                for (out.items[from..out.n]) |o| if (cardOf(b, o.ticket)) |other| if (togetherOf(given, other) == gi) if (other.phase_detail) |d| if (d.place) |p| {
                    first_place = @min(first_place orelse p, p);
                };
                if (one_gate_place and first_place != null)
                    e.head = headFor(out, "{s}{s}stack #{d} \u{b7} {d} of {d} in \u{b7} gate {d} \u{b7} whole-stack review, then gate", .{ repo, sep, epic, count.submitted, count.open, first_place.? })
                else
                    e.head = headFor(out, "{s}{s}stack #{d} \u{b7} {d} of {d} in", .{ repo, sep, epic, count.submitted, count.open });
            }
            continue;
        }

        if (line == where_verifying) {
            var key = e.ticket;
            var n: usize = 1;
            const repo = card.repo orelse "";
            if (card.gate_run) |run| for (run.train) |t| {
                const mate = cardOf(b, t) orelse continue;
                if (!std.mem.eql(u8, mate.repo orelse "", repo) or !listed(out, from, t)) continue;
                key = @min(key, t);
                n += 1;
            };
            e.group = (repoRank(out, from, repo) + 1) << 20 | (key & 0xf_ffff);
            const s = if (n == 1) "" else "s";
            e.head = if (card.gate_run) |run|
                headFor(out, "gate run \u{b7} {d} ticket{s} \u{b7} {f}", .{ n, s, span(run.elapsed_s.run) })
            else
                headFor(out, "gate run \u{b7} {d} ticket{s}", .{ n, s });
        } else if (card.gate_batch) |batch| {
            const repo = card.repo orelse "";
            const sep = if (repo.len > 0) " \u{b7} " else "";
            var n: usize = 0;
            for (out.items[from..out.n]) |o| {
                const other = cardOf(b, o.ticket) orelse continue;
                n += @intFromBool(other.gate_batch == batch and std.mem.eql(u8, other.repo orelse "", repo) and togetherOf(given, other) == null);
            }
            e.group = 0x8000_0000 | (repoRank(out, from, repo) << 16) | (batch & 0xffff);
            const s = if (n == 1) "" else "s";
            var ord: [12]u8 = undefined;
            e.head = if (batch == 1)
                headFor(out, "{s}{s}next gate \u{b7} {d} ticket{s}", .{ repo, sep, n, s })
            else
                headFor(out, "{s}{s}rides together in the {s} gate \u{b7} {d} ticket{s}", .{ repo, sep, sheets.place(batch, &ord), n, s });
        }
    }
    if (line != where_reviewed) return;
    for (out.items[from..out.n]) |*e| e.order = repoRank(out, from, e.repo orelse "") * 1_000_000 + @min(e.order, 999_999);
}

fn headFor(out: *Found, comptime fmt: []const u8, args: anytype) []const u8 {
    const said = std.fmt.bufPrint(out.buf[out.used..], fmt, args) catch return "";
    out.used += said.len;
    return out.buf[out.used - said.len .. out.used];
}

fn inLine(_: void, a: Entry, c: Entry) bool {
    if (a.began != c.began) return a.began < c.began;
    if (a.lead != c.lead) return a.lead < c.lead;
    if (a.group != c.group) return if (a.group == 0 or c.group == 0) a.group != 0 else a.group < c.group;
    return a.order < c.order;
}

fn before(_: void, a: Entry, c: Entry) bool {
    const a_last = a.loose or a.goal == no_goal;
    if (a_last != (c.loose or c.goal == no_goal)) return !a_last;
    if (a.top != c.top) return a.top < c.top;
    if (a.branch != c.branch) return a.branch < c.branch;
    if (a.goal != c.goal) return a.goal < c.goal;
    if (a.started != c.started) return a.started < c.started;
    if (a.rank != c.rank) return a.rank < c.rank;
    return a.step < c.step;
}

/// The place in `given.goals` of the goal at the top of the tree `gi` is in.
fn topOf(given: *const tickets.Plan, gi: u16) u16 {
    var at = gi;
    var steps: usize = 0;
    while (given.goals[at].goal) |parent| : (steps += 1) {
        at = @intCast(placeOf(given, parent) orelse break);
        if (steps > 8) break;
    }
    return at;
}

fn branchOf(given: *const tickets.Plan, at: u16, target: u16, n: *u32, level: u8) bool {
    if (at == target) return true;
    n.* += 1;
    if (level > 8) return false;
    for (given.goals[at].children) |child| if (placeOf(given, child)) |ci| {
        if (branchOf(given, @intCast(ci), target, n, level + 1)) return true;
    };
    return false;
}

fn nextPlace(given: *const tickets.Plan, ticket: u32) u32 {
    for (given.next, 0..) |item, i| if (item.ticket == ticket) return @intCast(i);
    return std.math.maxInt(u32);
}

/// Orders the up-next list the way next does: one group a top goal, standing where the first of
/// its tickets stands in next, the goal's tree walked parent before children, the tickets of one
/// goal in next's order.
fn byNext(given: *const tickets.Plan, items: []Entry) void {
    for (items) |*e| {
        e.at = nextPlace(given, e.ticket);
        e.top = if (e.goal == no_goal) no_goal else topOf(given, e.goal);
        e.branch = 0;
        if (e.top != no_goal) _ = branchOf(given, e.top, e.goal, &e.branch, 0);
    }
    for (items) |*e| {
        e.first = e.at;
        if (e.top != no_goal) for (items) |o| if (o.top == e.top) {
            e.first = @min(e.first, o.at);
        };
    }
    std.sort.insertion(Entry, items, {}, inNext);
}

fn inNext(_: void, a: Entry, c: Entry) bool {
    const a_last = a.loose or a.goal == no_goal;
    if (a_last != (c.loose or c.goal == no_goal)) return !a_last;
    if (a.first != c.first) return a.first < c.first;
    if (a.top != c.top) return a.top < c.top;
    if (a.branch != c.branch) return a.branch < c.branch;
    return a.at < c.at;
}

/// Entry `e`'s goal and how far along it is: in flight by its stage, then next, then the rest.
fn settle(b: *const tickets.Board, given: *const tickets.Plan, e: *Entry) void {
    if (ownerOf(given, e.ticket)) |gi| {
        e.goal = @intCast(gi);
        e.loose = isLoose(b, given.goals[gi]);
        for (given.goals[gi].steps, 0..) |step, si| if (step.ticket == e.ticket) {
            e.step = @intCast(si);
        };
    }
    if (e.landed) {
        for (given.landed_today.all) |one| if (one.ticket == e.ticket) {
            e.started = tickets.epochOf(one.started_at) orelse no_start;
        };
    } else if (cardOf(b, e.ticket)) |card| e.started = tickets.epochOf(card.started_at) orelse no_start;
    e.rank = 10;
    for (given.next) |item| if (item.ticket == e.ticket) {
        e.rank = 9;
    };
    if (cardOf(b, e.ticket)) |card| if (rowIn(b, card)) |row| {
        e.rank = if (row == where_up_next or row == where_waiting) 9 else @intCast(row);
    };
    if (e.goal != no_goal and given.goals[e.goal].stack != null) e.rank = 0;
}

fn collectLine(b: *const tickets.Board, scope: Scope, epoch: i64, panel: Panel, line: usize, out: *Found) void {
    const given = b.plan() orelse return;
    out.find = scope.find;
    out.repos = scope.repos;
    out.boxes_stacks = panel == .where and line == where_reviewed;
    switch (panel) {
        .where => if (line == where_needs) needEntries(b, given, scope, out) else for (b.cards()) |*card| {
            if (card.isEpic() or !scope.has(card.repo) or !inGoal(scope, given, card.id)) continue;
            const row = rowIn(b, card) orelse continue;
            if (row != line or row == where_installed) continue;
            cardEntry(b, out, card, epoch, if (line == where_up_next) nextPlace(given, card.id) else std.math.maxInt(u32), std.fmt.count("{d}", .{given.next.len}));
        },
        .goals => {
            var which: [max_lines]usize = undefined;
            var depth: [max_lines]u8 = undefined;
            const n = goalTree(b, scope, line == 0, &which, &depth);
            for (which[0..n], 1..) |gi, at| {
                if (line != 0 and line != at) continue;
                for (given.goals[gi].steps) |step| {
                    if (line == 0 and ownerOf(given, step.ticket) != gi) continue;
                    if (!stepOpen(step) or !scope.has(repoOf(b, given, step.ticket))) continue;
                    stepEntry(b, given, out, step.ticket, step.short orelse "", epoch);
                }
            }
            if (line == 0) {
                for (given.now) |item| if (!inGoals(given, item.ticket) and scope.has(item.repo)) nowEntry(b, out, item, epoch);
                for (given.next) |item| if (!inGoals(given, item.ticket) and !inNow(given, item.ticket) and scope.has(item.repo)) stepEntry(b, given, out, item.ticket, "", epoch);
            }
            // a line past the goals (a pick left on a goal that closed) names none: it lists no landed rows
            const only = if (line == 0) null else goalAt(b, scope, line);
            if (line == 0 or only != null) {
                for (given.landed_today.all) |one| {
                    if (!landedIn(given, scope, one, only) or listed(out, 0, one.ticket)) continue;
                    const at = out.n;
                    out.add(one.ticket, one.repo, one.short, "landed", .{});
                    if (out.n > at) out.items[at].landed = true;
                }
            }
        },
        .units, .waiting => {},
        .plans => planEntries(b, scope, line, out),
        .ideas, .will_start, .parked, .backlog, .waits => wants.collect(b, scope, panel, line, out),
        .verdicts, .untried, .days => mades.collect(b, scope, panel, line, out),
    }
}

/// Whether `need` is getting work into the system, not work waiting on the human: an ask, look or
/// interview on an epic (in the backlog or not) or a `plan` ticket. Those belong to Want, not Making;
/// an ask on a plain backlog ticket is the human's, in Making's needs-you (ask 355).
pub fn isPlanning(b: *const tickets.Board, need: tickets.Need) bool {
    const eql = std.mem.eql;
    if (!(eql(u8, need.kind, "ask") or eql(u8, need.kind, "look") or eql(u8, need.kind, "interview"))) return false;
    const id = need.ticket orelse return false;
    for ([_][]const tickets.Card{ b.cards(), b.backlog() }) |list| for (list) |*card| {
        if (card.id == id) return card.isEpic() or card.isPlan();
    };
    return false;
}

/// The places in `needs_you` of the planning items in scope, the first `out.len` of them, in babylon's order; how many.
pub fn planningNeeds(b: *const tickets.Board, scope: Scope, out: *[max_plans]usize) usize {
    var n: usize = 0;
    for (b.needsYou(), 0..) |need, i| {
        if (n == out.len) break;
        if (!scope.has(if (need.repo.len > 0) need.repo else null) or !isPlanning(b, need)) continue;
        out[n] = i;
        n += 1;
    }
    return n;
}

/// What a line of `plans with you` says: the ticket, its name and what is asked.
fn planWords(b: *const tickets.Board, need: tickets.Need, w: *std.Io.Writer) void {
    const id = need.ticket.?;
    var name: []const u8 = "";
    for ([_][]const tickets.Card{ b.cards(), b.backlog() }) |list| {
        for (list) |*card| if (card.id == id) {
            name = card.name();
        };
    }
    var asked: [40]u8 = undefined;
    const said = if (std.mem.eql(u8, need.kind, "interview"))
        std.fmt.bufPrint(&asked, " \u{b7} interview \u{b7} {d} question{s}", .{ need.question_list.len, if (need.question_list.len == 1) "" else "s" }) catch ""
    else
        std.fmt.bufPrint(&asked, " \u{b7} {s}", .{need.kind}) catch "";
    // what is asked is always whole: the name gives way, cut at a whole character
    var head: [512]u8 = undefined;
    const room = 120 - said.len;
    const full = std.fmt.bufPrint(&head, "#{d} {s}", .{ id, name }) catch head[0..0];
    var cut = @min(full.len, room);
    if (cut < full.len) {
        const ellipsis = "\u{2026}";
        cut = room -| ellipsis.len;
        while (cut > 0 and (full[cut] & 0xc0) == 0x80) cut -= 1;
        while (cut > 0 and full[cut - 1] == ' ') cut -= 1;
        w.print("{s}{s}{s}", .{ full[0..cut], ellipsis, said }) catch {};
    } else w.print("{s}{s}", .{ full, said }) catch {};
}

/// The one item of line `line` of `plans with you`.
fn planEntries(b: *const tickets.Board, scope: Scope, line: usize, out: *Found) void {
    var needs: [max_plans]usize = undefined;
    const n = planningNeeds(b, scope, &needs);
    if (line >= n) return;
    const need = b.needsYou()[needs[line]];
    const before_n = out.n;
    out.add(need.ticket.?, if (need.repo.len > 0) need.repo else null, need.said(), "{s}", .{need.said()});
    if (out.n > before_n) out.items[before_n].need = needs[line];
}

/// How many `needs_you` items block work in flight: all but the planning ones, which Want holds. The top bar's `▲`.
pub fn blockingNeeds(b: *const tickets.Board) usize {
    return b.needsYou().len - planningAsks(b);
}

/// How many planning asks, looks and interviews wait on the human: the count Want's tab carries.
pub fn planningAsks(b: *const tickets.Board) usize {
    var n: usize = 0;
    for (b.needsYou()) |need| {
        if (isPlanning(b, need)) n += 1;
    }
    return n;
}

/// The `needs_you` items in scope, in the board's order (the orchestrator's suggestions first). One
/// with no ticket is in no goal, and in none of the repos when it names none.
fn needEntries(b: *const tickets.Board, given: *const tickets.Plan, scope: Scope, out: *Found) void {
    for (b.needsYou(), 0..) |need, i| {
        if (!scope.has(if (need.repo.len > 0) need.repo else null)) continue;
        if (isPlanning(b, need)) continue;
        const in_goal = if (need.ticket) |t| inGoal(scope, given, t) else scope.goal == null;
        if (!in_goal) continue;
        const before_n = out.n;
        out.add(need.ticket orelse 0, if (need.repo.len > 0) need.repo else null, need.said(), "{s}", .{need.said()});
        if (out.n > before_n) {
            out.items[before_n].need = i;
            out.items[before_n].order = @intCast(i);
        }
    }
}

/// A ticket of the process in the row of its phase, with the tag of what it waits on or how far its
/// gate has got.
/// `place` is the ticket's place in next, said first in `digits` cells so the words after it start in one column.
fn cardEntry(b: *const tickets.Board, out: *Found, card: *const tickets.Card, epoch: i64, place: u32, digits: usize) void {
    var age: [16]u8 = undefined;
    const how = sheets.ago(&age, card.runningSince() orelse card.stage_at orelse card.claimed_at, epoch);
    var tag: [160]u8 = undefined;
    var w: std.Io.Writer = .fixed(&tag);
    const detail = card.phase_detail orelse tickets.PhaseDetail{};
    const phase = card.phase orelse "";
    const eql = std.mem.eql;
    var flag_buf: [96]u8 = undefined;
    var blocker: [32]u8 = undefined;
    if (flagIn(b, card, &flag_buf)) |flag| {
        w.writeAll(flag.text) catch {};
    } else if (eql(u8, phase, "held_ticket")) {
        if (detail.ticket) |t| w.print("on #{d}", .{t}) catch {} else w.writeAll("on a ticket") catch {};
    } else if (card.waiting_on) |on| {
        var said: [96]u8 = undefined;
        w.writeAll(on.say(&said)) catch {};
    } else if (eql(u8, phase, "gate_queue") and stackHold(b, card) != null) {
        const count = stackHold(b, card).?;
        w.print("waits on its stack \u{b7} {d} of {d} in", .{ count.submitted, count.open }) catch {};
    } else if (eql(u8, phase, "gate_queue") and card.blocked_by.len > 0) {
        w.writeAll(blockWords(b, card, &blocker)) catch {};
    } else if (eql(u8, phase, "gate_queue") and one_gate_place and out.boxes_stacks and if (b.plan()) |given| togetherOf(given, card) != null else false) {
        // the stack's box says the one place
    } else if (eql(u8, phase, "gate_queue")) {
        if (detail.place) |p| w.print("{d}", .{p}) catch {};
        if (detail.batch) |n| w.print("{s}batch {d}", .{ if (w.buffered().len > 0) " \u{b7} " else "", n }) catch {};
    } else if (eql(u8, phase, "verifying")) {
        if (card.gate_run) |run| gateWords(&w, run, false);
    } else if (eql(u8, phase, "install_queue") and detail.waits_on.len > 0) {
        waitGateWords(&w, detail.waits_on, epoch);
    } else if (eql(u8, phase, "install_queue")) {
        w.print("waits on {d} gate{s}", .{ detail.gates orelse 0, if ((detail.gates orelse 0) == 1) "" else "s" }) catch {};
    } else if (eql(u8, phase, "landing")) {
        w.writeAll("landing") catch {};
    }
    if (card.stops > 0 and !eql(u8, phase, "installed") and !eql(u8, phase, "fixing")) w.print("{s}stopped {d}\u{d7}", .{ if (w.buffered().len > 0) " \u{b7} " else "", card.stops }) catch {};
    const before_n = out.n;
    var at: [32]u8 = undefined;
    var aw: std.Io.Writer = .fixed(&at);
    if (place != std.math.maxInt(u32)) {
        aw.writeAll("next ") catch {};
        for (std.fmt.count("{d}", .{place + 1})..digits) |_| aw.writeByte(' ') catch {};
        aw.print("{d}", .{place + 1}) catch {};
    }
    const said = aw.buffered();
    const sep = if (said.len > 0 and (w.buffered().len > 0 or how.len > 0)) " \u{b7} " else "";
    out.add(card.id, card.repo, card.name(), "{s}{s}{s}{s}{s}", .{ said, sep, w.buffered(), if (w.buffered().len > 0 and how.len > 0) " \u{b7} " else "", how });
    if (out.n > before_n) out.items[before_n].order = detail.place orelse std.math.maxInt(u32);
}

fn span(s: u32) std.fmt.Alt(u32, formatSpan) {
    return .{ .data = s };
}

/// Seconds as minutes, or as seconds under a minute, so a short stage is not "0m".
fn formatSpan(s: u32, w: *std.Io.Writer) std.Io.Writer.Error!void {
    if (s < 60) try w.print("{d}s", .{s}) else try w.print("{d}m", .{s / 60});
}

const gate_bar_cells = 8;

/// What an install waits on, the first gate of `gates` named and its minutes against its cap when
/// it has started: "waits on menard's main gate · 11 min of 20". The minutes keep the cap's width, and
/// the other gates are the card's to list, so nothing after the words moves as they change.
fn waitGateWords(w: *std.Io.Writer, gates: []const tickets.WaitGate, epoch: i64) void {
    const one = gates[0];
    w.writeAll("waits on ") catch return;
    one.say(w);
    if (tickets.epochOf(one.started_at)) |began| {
        const minutes: u64 = @intCast(@divFloor(@max(epoch - began, 0), 60));
        const cap: u64 = (one.cap_s orelse 0) / 60;
        const room = std.fmt.count("{d}", .{cap});
        w.writeAll(" \u{b7} ") catch return;
        for (std.fmt.count("{d}", .{minutes})..room) |_| w.writeByte(' ') catch return;
        w.print("{d}", .{minutes}) catch return;
        if (one.cap_s != null) w.print(" min of {d}", .{cap}) catch return else w.writeAll(" min") catch return;
    }
}

/// A running gate in words, `with_bar` a bar of its usual time before the time: `check 4m of ~6m, 12 done, with #2601`.
pub fn gateWords(w: *std.Io.Writer, run: tickets.GateRun, with_bar: bool) void {
    w.print("{s} ", .{run.stage}) catch return;
    if (with_bar) if (run.usual_s) |usual| {
        var cells: [32]u8 = undefined;
        w.print("\u{2595}{s}\u{258f} ", .{parts.barText(&cells, gate_bar_cells, run.elapsed_s.stage, usual)}) catch return;
    };
    w.print("{f}", .{span(run.elapsed_s.stage)}) catch return;
    if (run.usual_s) |usual| w.print(" of ~{f}", .{span(usual)}) catch return;
    if (run.progress) |p| if (p.done) |done| {
        if (p.total) |total| w.print(", {d}/{d}", .{ done, total }) catch return else w.print(", {d} done", .{done}) catch return;
    };
    for (run.train, 0..) |t, i| w.print("{s}#{d}", .{ if (i == 0) ", with " else " ", t }) catch return;
}

fn nowEntry(b: *const tickets.Board, out: *Found, item: tickets.NowItem, epoch: i64) void {
    if (cardOf(b, item.ticket)) |card| if (card.phase != null) return cardEntry(b, out, card, epoch, std.math.maxInt(u32), 0);
    var age: [16]u8 = undefined;
    const how = sheets.ago(&age, item.since, epoch);
    if (item.waiting_on) |on| {
        var said: [96]u8 = undefined;
        return out.add(item.ticket, item.repo, item.name(), "{s}", .{on.say(&said)});
    }
    if (item.stalled) |why| return out.add(item.ticket, item.repo, item.name(), "stuck: {s}", .{why});
    out.add(item.ticket, item.repo, item.name(), "{s} {s}", .{ item.stage orelse item.state, how });
}

/// What a ticket's open blockers say: one blocker is followed down its own single blocker to the
/// deepest one still open, and several are counted, `waits on 3`, since no one of them is the answer.
fn blockWords(b: *const tickets.Board, card: *const tickets.Card, buf: []u8) []const u8 {
    if (card.blocked_by.len > 1) return std.fmt.bufPrint(buf, "waits on {d}", .{card.blocked_by.len}) catch "waits on";
    return std.fmt.bufPrint(buf, "waits on #{d}", .{deepestBlocker(b, card.blocked_by[0])}) catch "waits on";
}

/// The ticket a wait on `id` ends at: `id`, or the one it waits on alone, down to the first that
/// is ready or waits on several.
pub fn deepestBlocker(b: *const tickets.Board, id: u32) u32 {
    var on = id;
    for (0..32) |_| {
        const next = cardOf(b, on) orelse break;
        if (next.blocked_by.len != 1) break;
        on = next.blocked_by[0];
    }
    return on;
}

/// A step of a goal: where it is, or why it is not moving.
fn stepEntry(b: *const tickets.Board, given: *const tickets.Plan, out: *Found, ticket: u32, step_name: []const u8, epoch: i64) void {
    const repo = repoOf(b, given, ticket);
    const known = nameOf(b, given, ticket);
    const name = if (known.len > 0) known else step_name;
    for (given.now) |item| if (item.ticket == ticket) return nowEntry(b, out, item, epoch);
    for (given.next, 1..) |item, place| if (item.ticket == ticket) {
        if (whyOf(item)) |kind| return whyEntry(b, given, out, item, kind);
        return out.add(ticket, repo, name, "next {d}", .{place});
    };
    if (cardOf(b, ticket)) |card| {
        if (card.parked) |p| return out.add(ticket, repo, name, "parked: {s}", .{p.why});
        if (card.blocked_by.len > 0) {
            var blocker: [32]u8 = undefined;
            return out.add(ticket, repo, name, "{s}", .{blockWords(b, card, &blocker)});
        }
    }
    out.add(ticket, repo, name, "", .{});
}

/// A ticket of next that is not starting, with what holds it.
fn whyEntry(b: *const tickets.Board, given: *const tickets.Plan, out: *Found, item: tickets.Next, kind: usize) void {
    switch (kind) {
        0 => {
            var holders: [120]u8 = undefined;
            var w: std.Io.Writer = .fixed(&holders);
            var held: usize = 0;
            for (given.now) |now| if (building(now) and std.mem.eql(u8, now.repo orelse "", item.repo orelse "")) {
                w.print("{s}#{d}", .{ if (held > 0) " " else "", now.ticket }) catch {};
                held += 1;
            };
            const cap = if (b.autoState()) |auto| auto.repo_caps.map.get(item.repo orelse "") else null;
            if (cap) |c| {
                out.add(item.ticket, item.repo, item.name(), "{s} {d}/{d}: {s}", .{ item.repo orelse "", held, c, w.buffered() });
            } else out.add(item.ticket, item.repo, item.name(), "{s}: {s}", .{ item.repo orelse "", w.buffered() });
        },
        1 => {
            const on: ?u32 = if (item.held) |held| held.by orelse waitTicket(item) else waitTicket(item);
            if (waitCount(item) > 1) out.add(item.ticket, item.repo, item.name(), "waits on {d}", .{waitCount(item)}) else if (on) |t| out.add(item.ticket, item.repo, item.name(), "waits on #{d}", .{t}) else out.add(item.ticket, item.repo, item.name(), "waits on a ticket", .{});
        },
        2 => if (item.held) |held| if (held.by) |t| out.add(item.ticket, item.repo, item.name(), "same files as #{d}", .{t}) else out.add(item.ticket, item.repo, item.name(), "same files", .{}) else out.add(item.ticket, item.repo, item.name(), "same files", .{}),
        3 => out.add(item.ticket, item.repo, item.name(), "{s}", .{item.held.?.why}),
        else => {
            var buf: [64]u8 = undefined;
            out.add(item.ticket, item.repo, item.name(), "{s}", .{item.held.?.word(&buf)});
        },
    }
}

/// The line at the top of up next: the first ticket of next that can start, taking the next free
/// slot, or the first one's reason when nothing can. Empty when next is empty.
pub fn startsWords(given: *const tickets.Plan, buf: []u8) []const u8 {
    if (given.next.len == 0) return "";
    var w: std.Io.Writer = .fixed(buf);
    for (given.next) |item| {
        const free = item.held == null or whyOf(item) == 0;
        if (!free or waitTicket(item) != null) continue;
        w.print("starts next \u{b7} #{d} {s}", .{ item.ticket, item.name() }) catch {};
        if (ownerOf(given, item.ticket)) |gi| w.print(" \u{b7} {s}", .{given.goals[gi].name()}) catch {};
        w.writeAll(" \u{b7} when a slot frees") catch {};
        return w.buffered();
    }
    const first = given.next[0];
    w.print("nothing can start \u{b7} #{d} ", .{first.ticket}) catch {};
    var held: [64]u8 = undefined;
    if (waitCount(first) > 1) w.print("waits on {d}", .{waitCount(first)}) catch {} else if (waitTicket(first)) |on| w.print("waits on #{d}", .{on}) catch {} else if (first.held) |h| w.writeAll(h.word(&held)) catch {};
    return w.buffered();
}

/// How many tickets `item` waits on; with several, none is the first.
fn waitCount(item: tickets.Next) usize {
    var n: usize = 0;
    for (item.waits_on) |wait| n += @intFromBool(wait.ticket != null);
    return n;
}

fn waitTicket(item: tickets.Next) ?u32 {
    return if (tickets.Wait.first(item.waits_on)) |on| on.ticket else null;
}

/// What the head says: the CPU (`cpuWords`), each repo's slots, `arena 1/1 · babylon 2/2`, then the gates running.
pub fn headWords(b: *const tickets.Board, scope: Scope, epoch: i64, buf: []u8) []const u8 {
    const given = b.plan() orelse return "";
    var w: std.Io.Writer = .fixed(buf);
    cpuWords(&w, b);
    runningWords(&w, b, scope);
    for (repoNames(b, scope)) |repo| {
        var working: usize = 0;
        for (given.now) |item| working += @intFromBool(std.mem.eql(u8, item.repo orelse "", repo) and building(item));
        const cap = if (b.autoState()) |auto| auto.repo_caps.map.get(repo) else null;
        if (working == 0 and cap == null) continue;
        if (w.buffered().len > 0) w.writeAll(" · ") catch break;
        if (cap) |c| w.print("{s} {d}/{d}", .{ repo, working, c }) catch break else w.print("{s} {d}", .{ repo, working }) catch break;
    }
    gateSlots(&w, given, scope, epoch);
    return w.buffered();
}

/// `building 4 (2 busy) · running 1 gate · 1 review · idle 14`: what works on a ticket now, by kind, and
/// how many of Making's rows (up next to installing, installed left out) nothing works on and no
/// ticket holds: the rows the list draws dim. Held tickets are the `waiting` line's.
fn runningWords(w: *std.Io.Writer, b: *const tickets.Board, scope: Scope) void {
    const kinds = [_]struct { phase: []const u8, one: []const u8, many: []const u8 }{
        .{ .phase = "verifying", .one = "gate", .many = "gates" },
        .{ .phase = "reviewing", .one = "review", .many = "reviews" },
        .{ .phase = "landing", .one = "landing", .many = "landing" },
        .{ .phase = "installing", .one = "install", .many = "installs" },
    };
    var counts: [kinds.len]usize = @splat(0);
    var waiting: usize = 0;
    var building_n: usize = 0;
    var busy: usize = 0;
    for (b.cards()) |*card| {
        const phase = card.phase orelse continue;
        if (card.isEpic() or !scope.has(card.repo) or rowOf(card) == null or std.mem.eql(u8, phase, "installed")) continue;
        const is_active = active(b, card.id);
        if (std.mem.eql(u8, phase, "building")) {
            building_n += 1;
            busy += @intFromBool(is_active);
            continue;
        }
        if (!is_active) {
            waiting += @intFromBool(!isBlocked(card));
            continue;
        }
        for (kinds, 0..) |k, i| if (std.mem.eql(u8, k.phase, phase)) {
            counts[i] += 1;
        };
    }
    counts[0] = runsOf(b, scope, "verifying");
    counts[1] = runsOf(b, scope, "reviewing");
    var first = true;
    if (building_n > 0) w.print("{s}building {d} ({d} busy)", .{ if (w.buffered().len > 0) " \u{b7} " else "", building_n, busy }) catch return;
    for (kinds, counts) |k, n| {
        if (n == 0) continue;
        const lead = if (!first) " \u{b7} " else if (w.buffered().len == 0) "running " else " \u{b7} running ";
        w.print("{s}{d} {s}", .{ lead, n, if (n == 1) k.one else k.many }) catch return;
        first = false;
    }
    if (waiting > 0) w.print("{s}idle {d}", .{ if (w.buffered().len > 0) " \u{b7} " else "", waiting }) catch return;
}

/// The CPU as the head starts: `CPU: 11/12 · 1 gate, 2 reviews, 4 builds waiting on CPU`, a gate or review per run, from job-slot's
/// load and target on the board; nothing while the board does not carry them.
fn cpuWords(w: *std.Io.Writer, b: *const tickets.Board) void {
    const m = b.machine() orelse return;
    const load = m.load orelse return;
    const target = m.target orelse return;
    const gates = runsOf(b, .{}, "verifying");
    const reviews = runsOf(b, .{}, "reviewing");
    const waiting = m.waiting orelse 0;
    w.print("CPU: {d}/{d}", .{ load, target }) catch return;
    var sep: []const u8 = " · ";
    if (gates > 0) {
        w.print("{s}{d} gate{s}", .{ sep, gates, if (gates == 1) "" else "s" }) catch return;
        sep = ", ";
    }
    if (reviews > 0) {
        w.print("{s}{d} review{s}", .{ sep, reviews, if (reviews == 1) "" else "s" }) catch return;
        sep = ", ";
    }
    if (waiting > 0) w.print("{s}{d} build{s} waiting on CPU", .{ sep, waiting, if (waiting == 1) "" else "s" }) catch return;
}

/// How many runs of the pipeline work now on tickets in `phase` (verifying or reviewing): a gate
/// train or a stack under one run is one, not its tickets, whatever else its steps are doing.
fn runsOf(b: *const tickets.Board, scope: Scope, phase: []const u8) usize {
    const given = b.plan() orelse return 0;
    var keys: [256]u64 = undefined;
    var n: usize = 0;
    for (b.cards()) |*card| {
        const at = card.phase orelse continue;
        if (card.isEpic() or !scope.has(card.repo) or !std.mem.eql(u8, at, phase) or !active(b, card.id)) continue;
        var key: u64 = @as(u64, card.id) << 1;
        if (tickets.stackOf(given, card)) |gi| {
            if (std.mem.eql(u8, phase, "reviewing") or togetherOf(given, card) != null) key = @as(u64, given.goals[gi].epic) << 1 | 1;
        }
        // a step of a stack that lands each rides its gate train like a lone ticket
        if (key & 1 == 0) if (card.gate_run) |run| for (run.train) |t| {
            key = @min(key, @as(u64, t) << 1);
        };
        if (std.mem.indexOfScalar(u64, keys[0..n], key) != null) continue;
        if (n < keys.len) {
            keys[n] = key;
            n += 1;
        }
    }
    return n;
}

pub fn isGate(stage: []const u8) bool {
    return std.mem.eql(u8, stage, "verifying") or std.mem.eql(u8, stage, "reviewing") or std.mem.eql(u8, stage, "landing");
}

/// The gate's slots as the head ends: `gate #2427 verifying 12m · #2539 reviewing 3m`, one per ticket
/// the pipeline has a stage running on; nothing when none is.
fn gateSlots(w: *std.Io.Writer, given: *const tickets.Plan, scope: Scope, epoch: i64) void {
    var first = true;
    for (given.now) |item| {
        const stage = item.stage orelse continue;
        if (!scope.has(item.repo)) continue;
        if (!isGate(stage)) continue;
        var age: [16]u8 = undefined;
        w.print("{s}#{d} {s} {s}", .{ if (first) (if (w.buffered().len > 0) " · gate " else "gate ") else " · ", item.ticket, stage, sheets.ago(&age, item.since, epoch) }) catch return;
        first = false;
    }
}

test "a gate's bar fills by its stage time against the usual, stays full and says so past it, and is none without a usual time" {
    var buf: [96]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    gateWords(&w, .{ .stage = "check", .elapsed_s = .{ .stage = 180 }, .usual_s = 360 }, true);
    try std.testing.expectEqualStrings("check \u{2595}\u{2588}\u{2588}\u{2588}\u{2588}    \u{258f} 3m of ~6m", w.buffered());
    w = .fixed(&buf);
    gateWords(&w, .{ .stage = "check", .elapsed_s = .{ .stage = 420 }, .usual_s = 360 }, true);
    try std.testing.expectEqualStrings("check \u{2595}\u{2588}\u{2588}\u{2588}\u{2588}\u{2588}\u{2588}\u{2588}\u{2588}\u{258f} 7m of ~6m", w.buffered());
    w = .fixed(&buf);
    gateWords(&w, .{ .stage = "check", .elapsed_s = .{ .stage = 240 } }, true);
    try std.testing.expectEqualStrings("check 4m", w.buffered());
}

test "the head names each ticket holding a gate slot, its stage and how long" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"now":[{"ticket":7,"repo":"arena","state":"landing","stage":"verifying","since":"2026-12-03T10:00:00Z"},{"ticket":8,"repo":"arena","state":"landing","stage":"queued"}],"next":[],"goals":[],"ideas":[]}}
    );
    defer b.deinit();
    var buf: [200]u8 = undefined;
    const at = tickets.epochOf("2026-12-03T10:12:00Z").?;
    try std.testing.expectEqualStrings("gate #7 verifying 12m", headWords(&b, .{}, at, &buf));
}

test "the head starts with the CPU: one gate per train and one review per stack or lone ticket, not one per ticket" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"A","status":"review","phase":"verifying","gate_run":{"stage":"check","elapsed_s":{"stage":60,"run":300},"train":[2,3,4]}},
        \\{"id":2,"repo":"arena","title":"B","status":"review","phase":"verifying","gate_run":{"stage":"check","elapsed_s":{"stage":60,"run":300},"train":[1,3,4]}},
        \\{"id":3,"repo":"arena","title":"C","status":"review","phase":"verifying","gate_run":{"stage":"check","elapsed_s":{"stage":60,"run":300},"train":[1,2,4]}},
        \\{"id":4,"repo":"arena","title":"D","status":"review","phase":"verifying","gate_run":{"stage":"check","elapsed_s":{"stage":60,"run":300},"train":[1,2,3]}},
        \\{"id":5,"repo":"arena","title":"E","status":"review","phase":"reviewing","epic_id":20},
        \\{"id":6,"repo":"arena","title":"F","status":"review","phase":"reviewing","epic_id":20},
        \\{"id":7,"repo":"arena","title":"G","status":"review","phase":"reviewing","epic_id":20},
        \\{"id":8,"repo":"arena","title":"H","status":"review","phase":"reviewing","epic_id":20},
        \\{"id":9,"repo":"arena","title":"I","status":"review","phase":"reviewing","epic_id":20},
        \\{"id":10,"repo":"arena","title":"J","status":"review","phase":"reviewing","epic_id":20},
        \\{"id":11,"repo":"arena","title":"K","status":"review","phase":"reviewing","epic_id":20},
        \\{"id":12,"repo":"arena","title":"L","status":"review","phase":"reviewing"}
        \\],"machine":{"load":11,"target":12,"waiting":4},"plan":{"now":[],"next":[],"ideas":[],"goals":[{"epic":20,"title":"S","stack":"team","land":"together","total":7,"landed":0,"steps":[{"ticket":5,"state":"x"},{"ticket":6,"state":"x"},{"ticket":7,"state":"x"},{"ticket":8,"state":"x"},{"ticket":9,"state":"x"},{"ticket":10,"state":"x"},{"ticket":11,"state":"x"}]}]}}
    );
    defer b.deinit();
    var buf: [200]u8 = undefined;
    try std.testing.expect(std.mem.startsWith(u8, headWords(&b, .{}, 0, &buf), "CPU: 11/12 · 1 gate, 2 reviews, 4 builds waiting on CPU"));
}

test "a gate train of steps of a stack that lands each is one gate, not one per step" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"A","status":"review","phase":"verifying","epic_id":20,"gate_run":{"stage":"check","elapsed_s":{"stage":60,"run":300},"train":[2]}},
        \\{"id":2,"repo":"arena","title":"B","status":"review","phase":"verifying","epic_id":20,"gate_run":{"stage":"check","elapsed_s":{"stage":60,"run":300},"train":[1]}}
        \\],"machine":{"load":5,"target":12},"plan":{"now":[],"next":[],"ideas":[],"goals":[{"epic":20,"title":"S","stack":"team","land":"each","total":2,"landed":0,"steps":[{"ticket":1,"state":"x"},{"ticket":2,"state":"x"}]}]}}
    );
    defer b.deinit();
    var buf: [200]u8 = undefined;
    try std.testing.expectEqualStrings("CPU: 5/12 \u{b7} 1 gate \u{b7} running 1 gate", headWords(&b, .{}, 0, &buf));
}

test "the head has no CPU line while the board carries no load and target" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"machine":{"temp":90},"plan":{"now":[],"next":[],"goals":[],"ideas":[]}}
    );
    defer b.deinit();
    var buf: [200]u8 = undefined;
    try std.testing.expectEqualStrings("", headWords(&b, .{}, 0, &buf));
}

/// `6 in flight`; the top bar says what auto started.
pub fn autoWords(b: *const tickets.Board, buf: []u8) []const u8 {
    const given = b.plan() orelse return "";
    return std.fmt.bufPrint(buf, "{d} in flight", .{given.now.len}) catch "";
}

test "the panels count the fixture board's work, and each line's tickets are as many as its count" {
    const gpa = std.testing.allocator;
    var b = try tickets.Board.parse(gpa, @embedFile("fixtures/snapshot-board.json"));
    defer b.deinit();
    var ls: Lines = undefined;
    var found: Found = undefined;
    for (panels) |panel| {
        lines(&b, .{}, panel, &ls);
        try std.testing.expect(ls.n > 0);
        for (ls.slice(), 0..) |line, i| {
            found = .{};
            collect(&b, .{}, 0, panel, i, &found);
            try std.testing.expectEqual(line.count, found.total);
        }
    }
    lines(&b, .{}, .where, &ls);
    try std.testing.expectEqualStrings("up next", ls.items[where_up_next].label);
    try std.testing.expectEqual(@as(usize, 0), ls.items[where_up_next].count);
    try std.testing.expectEqual(@as(usize, 2), ls.items[where_up_next + 1].count);
    try std.testing.expectEqual(@as(usize, 1), ls.items[where_reviewed].count);
}

test "where it is reads each ticket's row off its phase, and a stale stage moves none" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"A","status":"doing","phase":"building"},
        \\{"id":2,"repo":"arena","title":"B","status":"doing","phase":"held_ticket","phase_detail":{"ticket":1},"stops":2},
        \\{"id":3,"repo":"arena","title":"C","status":"review","phase":"gate_queue","phase_detail":{"place":2,"batch":1}},
        \\{"id":4,"repo":"arena","title":"D","status":"review","stage":"verifying","phase":"landing"},
        \\{"id":5,"repo":"arena","title":"E","status":"done","phase":"install_queue","phase_detail":{"gates":2}},
        \\{"id":6,"repo":"arena","title":"F","status":"doing","phase":"held_human","phase_detail":{"why":"ask"}},
        \\{"id":7,"repo":"arena","title":"G","status":"doing","claimed_by":"%1","phase":"fixing","stage_note":"red gate: lane_test\nmore","stops":3},
        \\{"id":10,"repo":"arena","title":"J","status":"todo","phase":"fixing","stage_note":"review: 2 to change"},
        \\{"id":11,"repo":"arena","title":"K","status":"doing","claimed_by":"%2","phase":"held_human","phase_detail":{"why":"words"},"waiting_on":{"for":"run #190 (e2e)"}},
        \\{"id":12,"repo":"arena","title":"L","status":"doing","claimed_by":"%3","phase":"held_human","phase_detail":{"why":"ask"},"waiting_on":{"for":"ask #12"}},
        \\{"id":14,"repo":"arena","title":"N","status":"review","stage":"queued","phase":"held_human","phase_detail":{"why":"hold"}},
        \\{"id":13,"repo":"arena","title":"M","status":"todo","phase":"fixing","stage_note":"red gate: smoke"},
        \\{"id":8,"repo":"arena","title":"H","status":"review","phase":"verifying","gate_run":{"stage":"check","elapsed_s":{"stage":240,"run":300},"progress":{"done":7,"total":null,"unit":"credo"},"usual_s":360,"train":[9]}},
        \\{"id":9,"repo":"arena","title":"I","status":"done","stage":"verifying"}
        \\],"plan":{"now":[{"ticket":9,"repo":"arena","title":"I","state":"landing","stage":"verifying"}],"next":[{"ticket":13,"repo":"arena","title":"M","why":""}],"goals":[{"epic":50,"title":"Goal","total":1,"landed":0,"steps":[{"ticket":13,"state":"next"}]}],"ideas":[],"made":[]}}
    );
    defer b.deinit();
    var ls: Lines = undefined;
    lines(&b, .{}, .where, &ls);
    const want = [_]usize{ 0, 3, 5, 0, 2, 1, 2, 0 };
    for (want, ls.slice()) |n, line| try std.testing.expectEqual(n, line.count);
    var found: Found = .{};
    collect(&b, .{}, 0, .where, where_up_next + 1, &found);
    try std.testing.expectEqualStrings("on #1 \u{b7} stopped 2\u{d7}", found.items[1].why);
    found = .{};
    collect(&b, .{}, 0, .where, where_verifying, &found);
    try std.testing.expectEqualStrings("check 4m of ~6m, 7 done, with #9", found.items[0].why);
    var quick: [64]u8 = undefined;
    var qw: std.Io.Writer = .fixed(&quick);
    gateWords(&qw, .{ .stage = "smoke", .elapsed_s = .{ .stage = 20 }, .usual_s = 45 }, false);
    try std.testing.expectEqualStrings("smoke 20s of ~45s", qw.buffered());
    found = .{};
    collect(&b, .{}, 0, .where, where_reviewed, &found);
    try std.testing.expectEqualStrings("needs you: hold", found.items[1].why);
    found = .{};
    collect(&b, .{}, 0, .where, where_up_next, &found);
    try std.testing.expectEqual(@as(usize, 3), found.n);
    try std.testing.expectEqualStrings("next 1 \u{b7} red gate: smoke", found.items[0].why);
    try std.testing.expectEqualStrings("needs you: ask", found.items[1].why);
    try std.testing.expectEqualStrings("review: 2 to change", found.items[2].why);
    found = .{};
    collect(&b, .{}, 0, .where, where_up_next + 1, &found);
    try std.testing.expectEqualStrings("red gate: lane_test", found.items[2].why);
    try std.testing.expectEqualStrings("\u{25f7} waiting for run #190 (e2e)", found.items[3].why);
    try std.testing.expectEqualStrings("needs you: ask", found.items[4].why);
    const tabs = @import("tabs.zig");
    var words: tabs.Words = undefined;
    const red = tabs.describe(&b, tabs.entryRow(b.plan().?, 7, null), 0, &words);
    try std.testing.expectEqual(tabs.Mark.not_right, red.mark);
    try std.testing.expectEqualStrings("red gate: lane_test", red.state);
    const run = tabs.describe(&b, tabs.entryRow(b.plan().?, 11, null), 0, &words);
    try std.testing.expectEqual(tabs.Mark.waiting, run.mark);
    try std.testing.expectEqualStrings("\u{25f7} waiting for run #190 (e2e)", run.state);
    const in_goal = tabs.describe(&b, tabs.entryRow(b.plan().?, 13, null), 0, &words);
    try std.testing.expectEqual(tabs.Mark.not_right, in_goal.mark);
    try std.testing.expectEqualStrings("red gate: smoke", in_goal.state);
    const amber = tabs.describe(&b, tabs.entryRow(b.plan().?, 6, null), 0, &words);
    try std.testing.expectEqual(tabs.Mark.held, amber.mark);
    try std.testing.expectEqualStrings("needs you: ask", amber.state);
}

test "an install held on gates names the first one and its minutes against its cap, padded to the cap's width" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":5,"repo":"babylon","title":"E","status":"done","phase":"install_queue","phase_detail":{"gates":2,"waits_on":[
        \\{"repo":"menard","kind":"main","started_at":"2026-12-05T18:02:00Z","cap_s":1200,"log":"/x/log"},
        \\{"repo":"app","kind":"ticket","ticket":3074,"started_at":null,"cap_s":600,"log":null}]}},
        \\{"id":6,"repo":"babylon","title":"F","status":"done","phase":"install_queue","phase_detail":{"gates":1,"waits_on":[
        \\{"repo":"app","kind":"ticket","ticket":3074,"started_at":null,"cap_s":600,"log":null}]}},
        \\{"id":7,"repo":"babylon","title":"G","status":"done","phase":"install_queue","phase_detail":{"gates":1,"waits_on":[
        \\{"repo":"menard","kind":"hand","started_at":null,"cap_s":600,"log":null}]}},
        \\{"id":8,"repo":"babylon","title":"H","status":"done","phase":"install_queue","phase_detail":{"gates":2}}
        \\],"plan":{"now":[],"next":[],"goals":[],"ideas":[],"made":[]}}
    );
    defer b.deinit();
    var found: Found = .{};
    const at = tickets.epochOf("2026-12-05T18:11:30Z").?;
    collect(&b, .{}, at, .where, where_installing, &found);
    try std.testing.expectEqual(@as(usize, 4), found.n);
    try std.testing.expectEqualStrings("waits on menard's main gate \u{b7}  9 min of 20", found.items[0].why);
    try std.testing.expectEqualStrings("waits on #3074's gate", found.items[1].why);
    try std.testing.expectEqualStrings("waits on a hand gate", found.items[2].why);
    try std.testing.expectEqualStrings("waits on 2 gates", found.items[3].why);
}

test "where it is ends at installing: what is made and live is Made's, never a line here" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":5,"repo":"arena","title":"Landing","status":"done","phase":"installing"}],"plan":{"now":[],"next":[],"goals":[],"ideas":[],"made":[{"ticket":5,"repo":"arena","short":"Landing","live":false},{"ticket":6,"repo":"arena","short":"Done","live":true}]}}
    );
    defer b.deinit();
    var ls: Lines = undefined;
    lines(&b, .{}, .where, &ls);
    try std.testing.expectEqual(where_installed, ls.n);
    try std.testing.expectEqualStrings("installing", ls.items[where_installing].label);
    try std.testing.expectEqual(@as(usize, 1), ls.items[where_installing].count);
}

test "a goal's step that is no card still shows the name babylon gave it" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"now":[],"next":[],"ideas":[],"goals":[{"epic":1,"title":"g","total":1,"landed":0,"steps":[{"ticket":2563,"short":"retro filed work","state":"waiting"}]}]}}
    );
    defer b.deinit();
    var found: Found = .{};
    collect(&b, .{}, 0, .goals, 0, &found);
    try std.testing.expectEqual(@as(usize, 1), found.total);
    try std.testing.expectEqualStrings("retro filed work", found.items[0].name);
}

test "a repo narrows every panel to its tickets" {
    const gpa = std.testing.allocator;
    var b = try tickets.Board.parse(gpa, @embedFile("fixtures/snapshot-board.json"));
    defer b.deinit();
    var ls: Lines = undefined;
    var in_flight: [2]usize = undefined;
    for ([_][]const []const u8{ &.{"arena"}, &.{"babylon"} }, 0..) |repos, i| {
        lines(&b, .{ .repos = repos }, .where, &ls);
        in_flight[i] = 0;
        for (ls.slice()[where_up_next..]) |line| in_flight[i] += line.count;
    }
    try std.testing.expect(in_flight[0] > 0);
    try std.testing.expectEqual(@as(usize, 0), in_flight[1]);
}

test "where it is lists the steps in the order a ticket passes them, none off the line last" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"now":[],"next":[],"goals":[],"ideas":[]}}
    );
    defer b.deinit();
    var ls: Lines = undefined;
    lines(&b, .{}, .where, &ls);
    const want = [_][]const u8{ "needs you", "up next", "building", "reviewing", "reviewed", "verifying", "installing", "waiting" };
    try std.testing.expectEqual(want.len, ls.n);
    for (want, ls.slice()) |label, line| try std.testing.expectEqualStrings(label, line.label);
}

test "a goal picked narrows the counts and the list to its tickets" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":2,"repo":"arena","title":"Loose","status":"doing","phase":"building"},{"id":3,"repo":"arena","title":"Stepped","status":"doing","phase":"building"},{"id":4,"repo":"arena","title":"Queued","status":"review","phase":"gate_queue"}],"plan":{"now":[],"next":[],"goals":[{"epic":9,"title":"Ship","total":2,"landed":0,"steps":[{"ticket":3,"state":"building"},{"ticket":4,"state":"landing"}]}],"ideas":[]}}
    );
    defer b.deinit();
    var ls: Lines = undefined;
    lines(&b, .{}, .where, &ls);
    try std.testing.expectEqual(@as(usize, 2), ls.items[where_up_next + 1].count);
    lines(&b, .{ .goal = 0 }, .where, &ls);
    try std.testing.expectEqual(@as(usize, 1), ls.items[where_up_next + 1].count);
    try std.testing.expectEqual(@as(usize, 1), ls.items[where_reviewed].count);
    var found: Found = .{};
    collect(&b, .{ .goal = 0 }, 0, .where, where_up_next + 1, &found);
    try std.testing.expectEqual(@as(u32, 3), found.items[0].ticket);
    try std.testing.expectEqual(@as(u32, 9), goalEpic(&b, .{}, 1));
    try std.testing.expectEqual(@as(u32, 0), goalEpic(&b, .{}, 2));
    try std.testing.expectEqual(@as(u32, 0), goalEpic(&b, .{}, 0));
    try std.testing.expectEqual(@as(?u16, 0), goalOfEpic(&b, 9));
    try std.testing.expectEqual(@as(?u16, null), goalOfEpic(&b, 77));
}

test "the goal picked stays that goal when the repo changes the goals panel's lines" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":2,"repo":"arena","title":"A","status":"doing","phase":"building"},{"id":3,"repo":"babylon","title":"B","status":"doing","phase":"building"}],"plan":{"now":[],"next":[],"goals":[{"epic":8,"title":"A","total":1,"landed":0,"steps":[{"ticket":2,"state":"building"}]},{"epic":9,"title":"B","total":1,"landed":0,"steps":[{"ticket":3,"state":"building"}]}],"ideas":[]}}
    );
    defer b.deinit();
    // B is line 2 of all repos, and line 1 of babylon's goals: its epic is what is kept
    try std.testing.expectEqual(@as(u32, 9), goalEpic(&b, .{}, 2));
    try std.testing.expectEqual(@as(?u16, 1), goalOfEpic(&b, 9));
    var ls: Lines = undefined;
    lines(&b, .{ .repos = &.{"babylon"}, .goal = goalOfEpic(&b, 9) }, .where, &ls);
    try std.testing.expectEqual(@as(usize, 1), ls.items[where_up_next + 1].count);
    lines(&b, .{ .repos = &.{"arena"}, .goal = goalOfEpic(&b, 9) }, .where, &ls);
    try std.testing.expectEqual(@as(usize, 0), ls.items[where_up_next + 1].count);
}

test "the list is ordered by goal, what is in no goal last" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"now":[{"ticket":2,"repo":"arena","title":"Loose","state":"building"}],"next":[{"ticket":3,"repo":"arena","title":"Stepped","why":"","waits_on":[]}],"goals":[{"epic":9,"title":"Ship","total":1,"landed":0,"steps":[{"ticket":3,"state":"waiting"}]}],"ideas":[]}}
    );
    defer b.deinit();
    var found: Found = .{};
    collect(&b, .{}, 0, .goals, 0, &found);
    try std.testing.expectEqual(@as(usize, 2), found.n);
    try std.testing.expectEqual(@as(u32, 3), found.items[0].ticket);
    try std.testing.expectEqual(no_goal, found.items[1].goal);
}

pub const next_board =
    \\{"tickets":[
    \\{"id":3,"repo":"arena","title":"Own","status":"todo","phase":"up_next"},
    \\{"id":4,"repo":"arena","title":"Between","status":"todo","phase":"up_next"},
    \\{"id":2,"repo":"arena","title":"Sub","status":"todo","phase":"up_next"}],
    \\"plan":{"now":[],"next":[
    \\{"ticket":3,"repo":"arena","title":"Own","why":"","waits_on":[]},
    \\{"ticket":4,"repo":"arena","title":"Between","why":"","waits_on":[]},
    \\{"ticket":2,"repo":"arena","title":"Sub","why":"","waits_on":[]}],"ideas":[],"goals":[
    \\{"epic":20,"title":"Other","total":1,"landed":0,"steps":[{"ticket":4,"state":"next"}]},
    \\{"epic":10,"title":"Swim","children":[11],"total":2,"landed":0,"steps":[{"ticket":3,"state":"next"},{"ticket":2,"state":"next"}]},
    \\{"epic":11,"title":"Lanes","goal":10,"children":[],"repo":"arena","total":1,"landed":0,"steps":[{"ticket":2,"state":"next"}]}]}}
;

test "starts next names the first ticket that can start, with its goal, else why the first cannot" {
    var b = try tickets.Board.parse(std.testing.allocator, next_board);
    defer b.deinit();
    var buf: [200]u8 = undefined;
    try std.testing.expectEqualStrings("starts next \u{b7} #3 Own \u{b7} Swim \u{b7} when a slot frees", startsWords(b.plan().?, &buf));
    var held_first = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"now":[],"next":[
        \\{"ticket":7,"repo":"arena","title":"A","held":{"why":"overlap","by":15}},
        \\{"ticket":8,"repo":"arena","title":"B","held":{"why":"cap"}}],"ideas":[],"goals":[]}}
    );
    defer held_first.deinit();
    try std.testing.expectEqualStrings("starts next \u{b7} #8 B \u{b7} when a slot frees", startsWords(held_first.plan().?, &buf));
    var off = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"now":[],"next":[
        \\{"ticket":7,"repo":"arena","title":"A","held":{"why":"overlap","by":15}}],"ideas":[],"goals":[]}}
    );
    defer off.deinit();
    try std.testing.expectEqualStrings("nothing can start \u{b7} #7 after #15", startsWords(off.plan().?, &buf));
}

test "up next puts a goal's own ticket and its child goal's together, the group at its first ticket's place in next" {
    var b = try tickets.Board.parse(std.testing.allocator, next_board);
    defer b.deinit();
    var found: Found = .{};
    collect(&b, .{}, 0, .where, where_up_next, &found);
    try std.testing.expectEqual(@as(usize, 3), found.n);
    const want = [_]u32{ 3, 2, 4 };
    for (want, found.slice()) |ticket, e| try std.testing.expectEqual(ticket, e.ticket);
    try std.testing.expectEqualStrings("next 1", found.items[0].why);
    try std.testing.expectEqualStrings("next 3", found.items[1].why);
    try std.testing.expectEqualStrings("next 2", found.items[2].why);
}

/// A top goal T (30) with child C (31), D (32) and C's repo split S (33), the plan listing D
/// before C; next runs D, C, S, T.
pub const deep_board =
    \\{"tickets":[
    \\{"id":1,"repo":"arena","title":"in C","status":"todo","phase":"up_next"},
    \\{"id":2,"repo":"arena","title":"in S","status":"todo","phase":"up_next"},
    \\{"id":3,"repo":"arena","title":"in D","status":"todo","phase":"up_next"},
    \\{"id":5,"repo":"arena","title":"in T","status":"todo","phase":"up_next"}],
    \\"plan":{"now":[],"next":[
    \\{"ticket":3,"repo":"arena","title":"in D","why":"","waits_on":[]},
    \\{"ticket":1,"repo":"arena","title":"in C","why":"","waits_on":[]},
    \\{"ticket":2,"repo":"arena","title":"in S","why":"","waits_on":[]},
    \\{"ticket":5,"repo":"arena","title":"in T","why":"","waits_on":[]}],"ideas":[],"goals":[
    \\{"epic":30,"title":"Topg","children":[31,32],"total":4,"landed":0,"steps":[{"ticket":1,"state":"next"},{"ticket":2,"state":"next"},{"ticket":3,"state":"next"},{"ticket":5,"state":"next"}]},
    \\{"epic":32,"title":"Deeg","goal":30,"children":[],"total":1,"landed":0,"steps":[{"ticket":3,"state":"next"}]},
    \\{"epic":31,"title":"Ceeg","goal":30,"children":[33],"total":2,"landed":0,"steps":[{"ticket":1,"state":"next"},{"ticket":2,"state":"next"}]},
    \\{"epic":33,"title":"Splitg","goal":31,"children":[],"total":1,"landed":0,"steps":[{"ticket":2,"state":"next"}]}]}}
;

test "up next walks a three-level goal in tree order: the goal's own tickets, then each child with its own children" {
    var b = try tickets.Board.parse(std.testing.allocator, deep_board);
    defer b.deinit();
    var found: Found = .{};
    collect(&b, .{}, 0, .where, where_up_next, &found);
    const want = [_]u32{ 5, 1, 2, 3 };
    try std.testing.expectEqual(want.len, found.n);
    for (want, found.slice()) |ticket, e| try std.testing.expectEqual(ticket, e.ticket);
}

test "up next pads the place to the widest, so the words after it start in one column" {
    var json: [8192]u8 = undefined;
    var w: std.Io.Writer = .fixed(&json);
    w.writeAll("{\"tickets\":[") catch unreachable;
    for (1..11) |i| w.print("{s}{{\"id\":{d},\"repo\":\"arena\",\"title\":\"t{d}\",\"status\":\"todo\",\"phase\":\"up_next\"}}", .{ if (i > 1) "," else "", i, i }) catch unreachable;
    w.writeAll("],\"plan\":{\"now\":[],\"ideas\":[],\"goals\":[],\"next\":[") catch unreachable;
    for (1..11) |i| w.print("{s}{{\"ticket\":{d},\"repo\":\"arena\",\"title\":\"t{d}\",\"why\":\"\",\"waits_on\":[]}}", .{ if (i > 1) "," else "", i, i }) catch unreachable;
    w.writeAll("]}}") catch unreachable;
    var b = try tickets.Board.parse(std.testing.allocator, w.buffered());
    defer b.deinit();
    var found: Found = .{};
    collect(&b, .{}, 0, .where, where_up_next, &found);
    try std.testing.expectEqual(@as(usize, 10), found.n);
    try std.testing.expectEqualStrings("next  1", found.items[0].why[0..7]);
    try std.testing.expectEqualStrings("next 10", found.items[9].why[0..7]);
}

test "the reviewed list is in the gate line's order, not grouped by goal" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"A","status":"review","phase":"gate_queue","phase_detail":{"place":2,"batch":1}},
        \\{"id":2,"repo":"arena","title":"B","status":"review","phase":"gate_queue","phase_detail":{"place":3,"batch":2}},
        \\{"id":3,"repo":"arena","title":"C","status":"review","phase":"gate_queue","phase_detail":{"place":1,"batch":1}}
        \\],"plan":{"now":[],"next":[],"goals":[{"epic":9,"title":"G","total":2,"landed":0,"steps":[{"ticket":1,"state":"x"},{"ticket":2,"state":"x"}]}],"ideas":[]}}
    );
    defer b.deinit();
    var found: Found = .{};
    collect(&b, .{}, 0, .where, where_reviewed, &found);
    try std.testing.expect(found.flat);
    try std.testing.expectEqual(@as(u32, 3), found.items[0].ticket);
    try std.testing.expectEqual(@as(u32, 1), found.items[1].ticket);
    try std.testing.expectEqual(@as(u32, 2), found.items[2].ticket);
    try std.testing.expectEqualStrings("1 \u{b7} batch 1", found.items[0].why);
}

test "a later batch's head says which gate it rides in" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"A","status":"review","phase":"gate_queue","gate_batch":1,"phase_detail":{"place":1,"batch":1}},
        \\{"id":2,"repo":"arena","title":"B","status":"review","phase":"gate_queue","gate_batch":2,"phase_detail":{"place":2,"batch":2}},
        \\{"id":3,"repo":"arena","title":"C","status":"review","phase":"gate_queue","gate_batch":2,"phase_detail":{"place":3,"batch":2}}
        \\],"plan":{"now":[],"next":[],"goals":[],"ideas":[]}}
    );
    defer b.deinit();
    var found: Found = .{};
    collect(&b, .{}, 0, .where, where_reviewed, &found);
    try std.testing.expectEqualStrings("arena \u{b7} next gate \u{b7} 1 ticket", found.items[0].head);
    try std.testing.expectEqualStrings("arena \u{b7} rides together in the 2nd gate \u{b7} 2 tickets", found.items[1].head);
    try std.testing.expectEqualStrings(found.items[1].head, found.items[2].head);
}

test "tickets of one batch or one gate run share a box head; every gate run and batch has one" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"A","status":"review","phase":"gate_queue","gate_batch":1,"phase_detail":{"place":1,"batch":1}},
        \\{"id":2,"repo":"arena","title":"B","status":"review","phase":"gate_queue","gate_batch":2,"phase_detail":{"place":3,"batch":2}},
        \\{"id":3,"repo":"arena","title":"C","status":"review","phase":"gate_queue","gate_batch":1,"phase_detail":{"place":2,"batch":1}},
        \\{"id":4,"repo":"arena","title":"D","status":"review","phase":"verifying","gate_run":{"stage":"check","elapsed_s":{"stage":60,"run":300},"train":[5]}},
        \\{"id":5,"repo":"arena","title":"E","status":"review","phase":"verifying","gate_run":{"stage":"check","elapsed_s":{"stage":60,"run":300},"train":[4]}},
        \\{"id":6,"repo":"arena","title":"F","status":"review","phase":"verifying","gate_run":{"stage":"own","elapsed_s":{"stage":5,"run":5}}}
        \\],"plan":{"now":[],"next":[],"goals":[],"ideas":[]}}
    );
    defer b.deinit();
    var queued: Found = .{};
    var ls: Lines = .{};
    lines(&b, .{}, .where, &ls);
    try std.testing.expectEqual(@as(usize, 3), ls.items[where_verifying].count);
    try std.testing.expectEqual(@as(usize, 3), ls.items[where_reviewed].count);
    collect(&b, .{}, 0, .where, where_reviewed, &queued);
    try std.testing.expectEqualStrings("arena \u{b7} next gate \u{b7} 2 tickets", queued.items[0].head);
    try std.testing.expectEqual(queued.items[0].group, queued.items[1].group);
    try std.testing.expectEqualStrings("arena \u{b7} rides together in the 2nd gate \u{b7} 1 ticket", queued.items[2].head);
    var lone = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"A","status":"review","phase":"gate_queue","gate_batch":1,"phase_detail":{"place":1,"batch":1}},
        \\{"id":2,"repo":"arena","title":"B","status":"review","phase":"gate_queue","gate_batch":2,"phase_detail":{"place":2,"batch":2}},
        \\{"id":3,"repo":"arena","title":"C","status":"review","phase":"gate_queue","gate_batch":2,"phase_detail":{"place":3,"batch":2}}
        \\],"plan":{"now":[],"next":[],"goals":[],"ideas":[]}}
    );
    defer lone.deinit();
    var ordered: Found = .{};
    collect(&lone, .{}, 0, .where, where_reviewed, &ordered);
    try std.testing.expectEqual(@as(u32, 1), ordered.items[0].ticket);
    try std.testing.expectEqualStrings("arena \u{b7} next gate \u{b7} 1 ticket", ordered.items[0].head);
    try std.testing.expectEqual(@as(u32, 2), ordered.items[1].ticket);
    try std.testing.expectEqual(@as(u32, 3), ordered.items[2].ticket);
    var running: Found = .{};
    collect(&b, .{}, 0, .where, where_verifying, &running);
    try std.testing.expectEqualStrings("gate run \u{b7} 2 tickets \u{b7} 5m", running.items[0].head);
    try std.testing.expectEqual(running.items[0].group, running.items[1].group);
    try std.testing.expect(running.items[0].group != running.items[2].group);
    try std.testing.expectEqual(@as(u32, 5), running.items[1].ticket);
    try std.testing.expectEqual(@as(u32, 6), running.items[2].ticket);
    try std.testing.expectEqualStrings("gate run \u{b7} 1 ticket \u{b7} 5s", running.items[2].head);
}

test "verifying runs of two repos each keep their own header, whatever their trains list" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":3,"repo":"babylon","title":"A","status":"review","phase":"verifying","gate_run":{"stage":"check","elapsed_s":{"stage":60,"run":300},"train":[7,8]}},
        \\{"id":7,"repo":"babylon","title":"B","status":"review","phase":"verifying","gate_run":{"stage":"check","elapsed_s":{"stage":60,"run":300},"train":[3,8]}},
        \\{"id":8,"repo":"babylon","title":"C","status":"review","phase":"verifying","gate_run":{"stage":"check","elapsed_s":{"stage":60,"run":300},"train":[3,7]}},
        \\{"id":9,"repo":"menard","title":"D","status":"review","phase":"verifying","gate_run":{"stage":"own","elapsed_s":{"stage":5,"run":5},"train":[3]}}
        \\],"plan":{"now":[],"next":[],"goals":[],"ideas":[]}}
    );
    defer b.deinit();
    var found: Found = .{};
    collect(&b, .{}, 0, .where, where_verifying, &found);
    try std.testing.expectEqual(@as(usize, 4), found.n);
    var babylon: u32 = 0;
    var menard: u32 = 0;
    for (found.items[0..found.n]) |e| {
        if (e.ticket == 9) {
            menard = e.group;
            try std.testing.expectEqualStrings("gate run \u{b7} 1 ticket \u{b7} 5s", e.head);
        } else {
            if (babylon != 0) try std.testing.expectEqual(babylon, e.group);
            babylon = e.group;
            try std.testing.expectEqualStrings("gate run \u{b7} 3 tickets \u{b7} 5m", e.head);
        }
    }
    try std.testing.expect(babylon != menard);
}

test "a verifying run's header counts only the tickets of its train the list shows" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":3,"repo":"babylon","title":"Alpha","status":"review","phase":"verifying","gate_run":{"stage":"check","elapsed_s":{"stage":60,"run":300},"train":[7]}},
        \\{"id":7,"repo":"babylon","title":"Beta","status":"review","phase":"verifying","gate_run":{"stage":"check","elapsed_s":{"stage":60,"run":300},"train":[3]}}
        \\],"plan":{"now":[],"next":[],"goals":[],"ideas":[]}}
    );
    defer b.deinit();
    var found: Found = .{};
    collect(&b, .{ .find = "Alpha" }, 0, .where, where_verifying, &found);
    try std.testing.expectEqual(@as(usize, 1), found.n);
    try std.testing.expectEqual(@as(u32, 3), found.items[0].ticket);
    try std.testing.expectEqualStrings("gate run \u{b7} 1 ticket \u{b7} 5m", found.items[0].head);
}

test "each repo's gate line is its own batches, and a held row says what holds it" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"A","status":"review","phase":"gate_queue","gate_batch":1,"phase_detail":{"place":1,"batch":1}},
        \\{"id":2,"repo":"babylon","title":"B","status":"review","phase":"gate_queue","gate_batch":1,"phase_detail":{"place":1,"batch":1}},
        \\{"id":3,"repo":"arena","title":"C","status":"review","phase":"gate_queue","gate_batch":2,"phase_detail":{"place":2,"batch":2},"blocked_by":[9]},
        \\{"id":4,"repo":"babylon","title":"D","status":"review","phase":"gate_queue","gate_batch":2,"epic_id":20,"stage_note":"waiting on its stack: #6 to be submitted","phase_detail":{"place":2,"batch":2}},
        \\{"id":5,"repo":"babylon","title":"E","status":"review","phase":"gate_queue","gate_batch":3,"epic_id":20,"phase_detail":{"place":3,"batch":3}},
        \\{"id":6,"repo":"babylon","title":"F","status":"doing","phase":"building","epic_id":20}
        \\],"plan":{"now":[{"ticket":4,"state":"reviewing"},{"ticket":5,"state":"reviewing"},{"ticket":6,"state":"building"}],"next":[],"goals":[{"epic":20,"title":"S","stack":"team","land":"together","total":3,"landed":0,"steps":[{"ticket":4,"state":"x"},{"ticket":5,"state":"x"},{"ticket":6,"state":"x"}]}],"ideas":[]}}
    );
    defer b.deinit();
    var found: Found = .{};
    collect(&b, .{}, 0, .where, where_reviewed, &found);
    try std.testing.expectEqual(@as(usize, 3), found.n);
    const want = [_]struct { u32, []const u8 }{
        .{ 1, "arena \u{b7} next gate \u{b7} 1 ticket" },
        .{ 3, "arena \u{b7} rides together in the 2nd gate \u{b7} 1 ticket" },
        .{ 2, "babylon \u{b7} next gate \u{b7} 1 ticket" },
    };
    for (want, 0..) |w, i| {
        try std.testing.expectEqual(w[0], found.items[i].ticket);
        try std.testing.expectEqualStrings(w[1], found.items[i].head);
    }
    try std.testing.expect(std.mem.startsWith(u8, found.items[1].why, "waits on #9"));
    var arena_only: Found = .{};
    collect(&b, .{ .repos = &.{"arena"} }, 0, .where, where_reviewed, &arena_only);
    try std.testing.expectEqual(@as(usize, 2), arena_only.n);
}

const stack_board =
    \\{"tickets":[
    \\{"id":1,"repo":"arena","title":"A","status":"done","phase":"installed","epic_id":20},
    \\{"id":2,"repo":"arena","title":"B","status":"doing","phase":"building","epic_id":20},
    \\{"id":3,"repo":"arena","title":"C","status":"review","phase":"gate_queue","gate_batch":1,"epic_id":20,"phase_detail":{"place":1,"batch":1}},
    \\{"id":4,"repo":"arena","title":"D","status":"review","phase":"gate_queue","gate_batch":1,"epic_id":20,"phase_detail":{"place":2,"batch":1}}
    \\],"plan":{"now":[{"ticket":2,"state":"building"},{"ticket":3,"state":"reviewing"},{"ticket":4,"state":"reviewing"}],"next":[],"ideas":[],
    \\"goals":[{"epic":20,"title":"S","stack":"one_session","land":"together","total":4,"landed":1,"steps":[{"ticket":1,"state":"landed"},{"ticket":2,"state":"building"},{"ticket":3,"state":"landing"},{"ticket":4,"state":"landing"}]}]}}
;

test "a stack's steps are each on the line they stand on: one building, two in review" {
    var b = try tickets.Board.parse(std.testing.allocator, stack_board);
    defer b.deinit();
    var ls: Lines = undefined;
    lines(&b, .{}, .where, &ls);
    try std.testing.expectEqual(@as(usize, 1), ls.items[where_up_next + 1].count);
    try std.testing.expectEqual(@as(usize, 2), ls.items[where_up_next + 2].count);
    try std.testing.expectEqual(@as(usize, 0), ls.items[where_reviewed].count);
    var found: Found = .{};
    collect(&b, .{}, 0, .where, where_up_next + 1, &found);
    try std.testing.expectEqual(@as(usize, 1), found.total);
    try std.testing.expectEqual(@as(usize, 1), found.n);
    try std.testing.expect(found.open);

    found = .{};
    collect(&b, .{}, 0, .where, where_reviewed, &found);
    try std.testing.expectEqual(@as(usize, 0), found.n);
    // up next is a planning list: it folds, unlike the lines after it
    found = .{};
    collect(&b, .{}, 0, .where, where_up_next, &found);
    try std.testing.expect(!found.open);
}

test "the reviewed list gives a together stack one gate place, its first step's, on its box and none on its steps" {
    const json =
        \\{"tickets":[
        \\{"id":3,"repo":"arena","title":"C","status":"review","phase":"gate_queue","gate_batch":1,"epic_id":20,"phase_detail":{"place":4,"batch":1}},
        \\{"id":4,"repo":"arena","title":"D","status":"review","phase":"gate_queue","gate_batch":1,"epic_id":20,"phase_detail":{"place":5,"batch":1}}
        \\],"plan":{"now":[{"ticket":3,"state":"landing"},{"ticket":4,"state":"landing"}],"next":[],"ideas":[],
        \\"goals":[{"epic":20,"title":"S","stack":"one_session","land":"together","total":2,"landed":0,"steps":[{"ticket":3,"state":"landing"},{"ticket":4,"state":"landing"}]}]},
        \\"prs":[{"id":5,"epic_id":20,"state":"checks_running","checks":[{"name":"review","step":null,"status":"green"}]}]}
    ;
    var b = try tickets.Board.parse(std.testing.allocator, json);
    defer b.deinit();
    var found: Found = .{};
    collect(&b, .{}, 0, .where, where_reviewed, &found);
    try std.testing.expectEqual(@as(usize, 2), found.n);
    try std.testing.expectEqualStrings("arena \u{b7} stack #20 \u{b7} 2 of 2 in", found.items[0].head);
    try std.testing.expect(std.mem.indexOf(u8, found.items[0].why, "4") != null);
    one_gate_place = true;
    defer one_gate_place = false;
    found = .{};
    collect(&b, .{}, 0, .where, where_reviewed, &found);
    try std.testing.expectEqualStrings("arena \u{b7} stack #20 \u{b7} 2 of 2 in \u{b7} gate 4 \u{b7} whole-stack review, then gate", found.items[0].head);
    for (found.items[0..found.n]) |e| try std.testing.expect(std.mem.indexOfAny(u8, e.why, "45") == null and std.mem.indexOf(u8, e.why, "batch") == null);
    // on reviewing no box is drawn, so the stack's queued steps keep their own place there
    var mixed = try tickets.Board.parse(std.testing.allocator, stack_board);
    defer mixed.deinit();
    found = .{};
    collect(&mixed, .{}, 0, .where, where_up_next + 2, &found);
    try std.testing.expectEqual(@as(usize, 2), found.n);
    for (found.items[0..2]) |e| try std.testing.expect(std.mem.indexOf(u8, e.why, "batch 1") != null);
}

fn rideBoard(comptime prs: []const u8, comptime step2: []const u8) []const u8 {
    return
    \\{"tickets":[
    \\{"id":1,"repo":"arena","title":"A","status":"review","phase":"gate_queue","gate_batch":1,"epic_id":20,"phase_detail":{"place":1,"batch":1}},
    ++ step2 ++
        \\{"id":3,"repo":"arena","title":"C","status":"review","phase":"gate_queue","gate_batch":1,"epic_id":20,"phase_detail":{"place":3,"batch":1}}
        \\],"plan":{"now":[],"next":[],"ideas":[],
        \\"goals":[{"epic":20,"title":"S","stack":"one_session","land":"together","total":3,"landed":0,"steps":[{"ticket":1,"state":"landing"},{"ticket":2,"state":"landing"},{"ticket":3,"state":"landing"}]}]},
        \\"prs":[
    ++ prs ++
        \\]}
    ;
}

const step_reviewed =
    \\{"id":2,"repo":"arena","title":"B","status":"review","phase":"gate_queue","gate_batch":1,"epic_id":20,"phase_detail":{"place":2,"batch":1}},
;

test "a together-stack whose steps all passed review but whose whole-stack review has not run is on reviewing, not reviewed" {
    var b = try tickets.Board.parse(std.testing.allocator, rideBoard("", step_reviewed));
    defer b.deinit();
    var found: Found = .{};
    collect(&b, .{}, 0, .where, where_up_next + 2, &found);
    try std.testing.expectEqual(@as(usize, 3), found.n);
    found = .{};
    collect(&b, .{}, 0, .where, where_reviewed, &found);
    try std.testing.expectEqual(@as(usize, 0), found.n);
}

test "a together-stack whose whole-stack review approved is on reviewed" {
    var b = try tickets.Board.parse(std.testing.allocator, rideBoard(
        \\{"id":5,"epic_id":20,"state":"checks_running","checks":[{"name":"review","step":null,"status":"green"}]}
    , step_reviewed));
    defer b.deinit();
    var found: Found = .{};
    collect(&b, .{}, 0, .where, where_reviewed, &found);
    try std.testing.expectEqual(@as(usize, 3), found.n);
    found = .{};
    collect(&b, .{}, 0, .where, where_up_next + 2, &found);
    try std.testing.expectEqual(@as(usize, 0), found.n);
}

test "a step the whole-stack review sent back stays on reviewing as fixing review, not on building" {
    var b = try tickets.Board.parse(std.testing.allocator, rideBoard(
        \\{"id":5,"epic_id":20,"state":"changes_requested","checks":[{"name":"review","step":null,"status":"red"}]}
    ,
        \\{"id":2,"repo":"arena","title":"B","status":"doing","claimed_by":"%1","phase":"fixing","epic_id":20,"open_comments":{"must_change":2}},
    ));
    defer b.deinit();
    var found: Found = .{};
    collect(&b, .{}, 0, .where, where_up_next + 1, &found);
    for (found.items[0..found.n]) |e| try std.testing.expect(e.ticket != 2);
    found = .{};
    collect(&b, .{}, 0, .where, where_up_next + 2, &found);
    try std.testing.expectEqual(@as(usize, 3), found.n);
    var saw = false;
    for (found.items[0..found.n]) |e| {
        if (e.ticket == 2) saw = std.mem.indexOf(u8, e.why, "fixing review: 2") != null;
    }
    try std.testing.expect(saw);
}

test "a together-stack's ride line counts the steps their own review passed and names its gate place" {
    var b = try tickets.Board.parse(std.testing.allocator, rideBoard("", step_reviewed));
    defer b.deinit();
    var buf: [64]u8 = undefined;
    try std.testing.expectEqualStrings("3/3 reviewed \u{b7} whole-stack review waits (gate place 1)", rideLine(&b, b.plan().?.goals[0], &buf).?);
}

test "a step its own review sent back, the whole-stack review not run, is on building, not fixing review" {
    var b = try tickets.Board.parse(std.testing.allocator, rideBoard(
        \\{"id":5,"epic_id":20,"state":"changes_requested","checks":[{"name":"review","step":2,"status":"red"}]}
    ,
        \\{"id":2,"repo":"arena","title":"B","status":"doing","claimed_by":"%1","phase":"fixing","epic_id":20,"open_comments":{"must_change":2}},
    ));
    defer b.deinit();
    try std.testing.expectEqual(tickets.RideState.waiting, b.ride(20));
    var found: Found = .{};
    collect(&b, .{}, 0, .where, where_up_next + 2, &found);
    for (found.items[0..found.n]) |e| try std.testing.expect(std.mem.indexOf(u8, e.why, "fixing review") == null);
}

test "a stack's building step is listed on building whatever order its cards come in, a landed step's card last" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":2,"repo":"arena","title":"B","status":"doing","phase":"building","epic_id":20},
        \\{"id":3,"repo":"arena","title":"C","status":"review","phase":"gate_queue","gate_batch":1,"epic_id":20,"phase_detail":{"place":1,"batch":1}},
        \\{"id":1,"repo":"arena","title":"A","status":"done","phase":"installed","epic_id":20}
        \\],"plan":{"now":[{"ticket":2,"state":"building"},{"ticket":3,"state":"reviewing"}],"next":[],"ideas":[],
        \\"goals":[{"epic":20,"title":"S","stack":"one_session","land":"together","total":3,"landed":1,"steps":[{"ticket":1,"state":"landed"},{"ticket":2,"state":"building"},{"ticket":3,"state":"landing"}]}]}}
    );
    defer b.deinit();
    var found: Found = .{};
    collect(&b, .{}, 0, .where, where_up_next + 1, &found);
    try std.testing.expectEqual(@as(usize, 1), found.n);
    try std.testing.expectEqual(@as(usize, 1), found.total);
    try std.testing.expectEqual(@as(u32, 2), found.items[0].ticket);
}

test "a stack's pips read one glyph a step: landed, building, in review or the gate" {
    var b = try tickets.Board.parse(std.testing.allocator, stack_board);
    defer b.deinit();
    var buf: [64]u8 = undefined;
    try std.testing.expectEqualStrings("\u{25cf}\u{25d0}\u{25d2}\u{25d2}", stackPips(&b, b.plan().?.goals[0], &buf));
}

test "a stack is a goal list's one row folded, its steps listed in the order they stand when the human opens it" {
    var b = try tickets.Board.parse(std.testing.allocator, stack_board);
    defer b.deinit();
    const given = b.plan().?;
    var found: Found = .{};
    collect(&b, .{}, 0, .goals, 1, &found);
    try std.testing.expectEqual(@as(usize, 3), found.n);
    var folds: Folds = .{};
    const key = foldKey(&.{}, null, .goals, 1);
    var fold: Fold = .{ .folds = &folds, .key = key };
    try std.testing.expect(isFolded(&found, given, fold, 0));
    folds.set(key, 20, true);
    fold = .{ .folds = &folds, .key = key };
    try std.testing.expect(!isFolded(&found, given, fold, 0));
    var shown: [8]Pickable = undefined;
    try std.testing.expectEqual(@as(usize, 4), pickables(&found, given, fold, &shown));
    try std.testing.expect(shown[0] == .head);
    for ([_]u32{ 2, 3, 4 }, shown[1..4]) |ticket, pick| try std.testing.expectEqual(ticket, found.items[pick.row].ticket);
}

test "a stack that lands each stays in its repo's batches, whoever builds it" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":4,"repo":"babylon","title":"D","status":"review","phase":"gate_queue","gate_batch":1,"epic_id":20,"stage_note":"its stack waits","phase_detail":{"place":1,"batch":1}},
        \\{"id":5,"repo":"babylon","title":"E","status":"review","phase":"gate_queue","gate_batch":1,"phase_detail":{"place":2,"batch":1}}
        \\],"plan":{"now":[],"next":[],"goals":[{"epic":20,"title":"S","stack":"one_session","land":"each","total":1,"landed":0,"steps":[{"ticket":4,"state":"x"}]}],"ideas":[]}}
    );
    defer b.deinit();
    var found: Found = .{};
    collect(&b, .{}, 0, .where, where_reviewed, &found);
    try std.testing.expectEqualStrings("babylon \u{b7} next gate \u{b7} 2 tickets", found.items[0].head);
    try std.testing.expectEqualStrings(found.items[0].head, found.items[1].head);
    try std.testing.expectEqualStrings("1 \u{b7} batch 1", found.items[0].why);
}

test "reviewed counts a stack's queued step, not its step already in a gate run" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":3,"repo":"arena","title":"C","status":"review","phase":"gate_queue","gate_batch":1,"epic_id":20,"phase_detail":{"place":1,"batch":1}},
        \\{"id":4,"repo":"arena","title":"D","status":"review","phase":"verifying","epic_id":20,"gate_run":{"stage":"check","elapsed_s":{"stage":60,"run":300},"train":[]}}
        \\],"plan":{"now":[],"next":[],"ideas":[],
        \\"goals":[{"epic":20,"title":"S","stack":"one_session","land":"each","total":2,"landed":0,"steps":[{"ticket":3,"state":"landing"},{"ticket":4,"state":"landing"}]}]}}
    );
    defer b.deinit();
    var found: Found = .{};
    collect(&b, .{}, 0, .where, where_reviewed, &found);
    try std.testing.expectEqual(@as(usize, 1), found.n);
    var ls: Lines = .{};
    lines(&b, .{}, .where, &ls);
    try std.testing.expectEqual(@as(usize, 1), ls.items[where_reviewed].count);
}

const queued_stack_board =
    \\{"tickets":[
    \\{"id":1,"repo":"arena","title":"s1","status":"review","phase":"gate_queue","gate_batch":1,"epic_id":20,"phase_detail":{"place":1,"batch":1}},
    \\{"id":2,"repo":"arena","title":"s2","status":"review","phase":"gate_queue","gate_batch":1,"epic_id":20,"phase_detail":{"place":1,"batch":1}},
    \\{"id":3,"repo":"arena","title":"s3","status":"review","phase":"gate_queue","gate_batch":1,"epic_id":20,"phase_detail":{"place":1,"batch":1}},
    \\{"id":4,"repo":"arena","title":"s4","status":"review","phase":"gate_queue","gate_batch":1,"epic_id":20,"phase_detail":{"place":1,"batch":1}},
    \\{"id":5,"repo":"arena","title":"s5","status":"review","phase":"gate_queue","gate_batch":1,"epic_id":20,"phase_detail":{"place":1,"batch":1}},
    \\{"id":6,"repo":"arena","title":"s6","status":"review","phase":"gate_queue","gate_batch":1,"epic_id":20,"phase_detail":{"place":1,"batch":1}},
    \\{"id":7,"repo":"arena","title":"s7","status":"review","phase":"gate_queue","gate_batch":1,"epic_id":20,"phase_detail":{"place":1,"batch":1}},
    \\{"id":8,"repo":"arena","title":"s8","status":"review","phase":"gate_queue","gate_batch":1,"epic_id":20,"phase_detail":{"place":1,"batch":1}},
    \\{"id":9,"repo":"arena","title":"B1","status":"review","phase":"gate_queue","gate_batch":2,"phase_detail":{"place":2,"batch":2}},
    \\{"id":10,"repo":"arena","title":"B2","status":"review","phase":"gate_queue","gate_batch":2,"phase_detail":{"place":3,"batch":2}},
    \\{"id":11,"repo":"arena","title":"R1","status":"review","phase":"verifying","gate_run":{"stage":"check","elapsed_s":{"stage":60,"run":300},"train":[12]}},
    \\{"id":12,"repo":"arena","title":"R2","status":"review","phase":"verifying","gate_run":{"stage":"check","elapsed_s":{"stage":60,"run":300},"train":[11]}}
    \\],"plan":{"now":[],"next":[],"ideas":[],
    \\"goals":[{"epic":20,"title":"S","stack":"one_session","land":"together","total":8,"landed":0,"steps":[{"ticket":1,"state":"landing"},{"ticket":2,"state":"landing"},{"ticket":3,"state":"landing"},{"ticket":4,"state":"landing"},{"ticket":5,"state":"landing"},{"ticket":6,"state":"landing"},{"ticket":7,"state":"landing"},{"ticket":8,"state":"landing"}]}]},
    \\"prs":[{"epic_id":20,"state":"open","checks":[{"name":"review","status":"green"}]}]}
;

test "a together stack of eight steps all queued reads reviewed 8, and every where-it-is line is as many as its list holds" {
    var b = try tickets.Board.parse(std.testing.allocator, queued_stack_board);
    defer b.deinit();
    var ls: Lines = undefined;
    lines(&b, .{}, .where, &ls);
    try std.testing.expectEqual(@as(usize, 10), ls.items[where_reviewed].count);
    try std.testing.expectEqual(@as(usize, 2), ls.items[where_verifying].count);
    for (ls.slice(), 0..) |line, i| {
        var found: Found = .{};
        collect(&b, .{}, 0, .where, i, &found);
        try std.testing.expectEqual(found.total, line.count);
    }
}

const active_board =
    \\{"tickets":[
    \\{"id":1,"repo":"arena","title":"A","status":"doing","phase":"building"},
    \\{"id":2,"repo":"arena","title":"B","status":"doing","phase":"held_ticket","phase_detail":{"ticket":1}},
    \\{"id":3,"repo":"arena","title":"C","status":"review","phase":"verifying","runs":[{"run":null,"stages":[{"name":"review","started_at":"2026-12-03T10:00:00Z","ended_at":"2026-12-03T10:03:00Z","result":"approve"},{"name":"gate","started_at":"2026-12-03T10:05:00Z","ended_at":null,"result":"running"}]}]},
    \\{"id":4,"repo":"arena","title":"D","status":"review","phase":"gate_queue","phase_detail":{"place":2}},
    \\{"id":5,"repo":"arena","title":"E","status":"review","phase":"reviewing"},
    \\{"id":6,"repo":"arena","title":"F","status":"try","phase":"installing"}
    \\],"plan":{"now":[],"next":[],"goals":[],"ideas":[]}}
;

test "a ticket is active when a Claude or a pipeline stage works it, and waiting when queued or held" {
    var b = try tickets.Board.parse(std.testing.allocator, active_board);
    defer b.deinit();
    const want = [_]bool{ true, false, true, false, true, true };
    for (want, 1..) |expected, id| try std.testing.expectEqual(expected, active(&b, @intCast(id)));
}

fn startedBoard(first_phase: []const u8) ![]u8 {
    return std.fmt.allocPrint(std.testing.allocator,
        \\{{"tickets":[
        \\{{"id":1,"repo":"arena","title":"A","status":"doing","phase":"{s}","phase_detail":{{"ticket":2}},"started_at":"2026-12-03T09:00:00Z"}},
        \\{{"id":2,"repo":"arena","title":"B","status":"doing","phase":"building","started_at":"2026-12-03T10:00:00Z"}},
        \\{{"id":3,"repo":"arena","title":"C","status":"doing","phase":"building"}}
        \\],"plan":{{"now":[],"next":[],"goals":[],"ideas":[]}}}}
    , .{first_phase});
}

test "a list is in the order the work started, so a row that becomes active keeps its index; one not started goes after" {
    for ([_][]const u8{ "held_ticket", "building" }) |phase| {
        const json = try startedBoard(phase);
        defer std.testing.allocator.free(json);
        var b = try tickets.Board.parse(std.testing.allocator, json);
        defer b.deinit();
        var found: Found = .{};
        collect(&b, .{}, 0, .where, where_up_next + 1, &found);
        try std.testing.expectEqual(@as(usize, 3), found.n);
        try std.testing.expectEqual(@as(u32, 1), found.items[0].ticket);
        try std.testing.expectEqual(@as(u32, 2), found.items[1].ticket);
        try std.testing.expectEqual(@as(u32, 3), found.items[2].ticket);
        try std.testing.expectEqual(phase.len == 8, found.items[0].active);
    }
}

test "a gate-queued row names the deepest open blocker of a chain, or counts several" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":9,"repo":"arena","title":"root","status":"todo","phase":"up_next","blocked_by":[]},
        \\{"id":10,"repo":"arena","title":"middle","status":"todo","phase":"up_next","blocked_by":[9]},
        \\{"id":11,"repo":"arena","title":"chained","status":"review","phase":"gate_queue","gate_batch":1,"phase_detail":{"place":1,"batch":1},"blocked_by":[10]},
        \\{"id":12,"repo":"arena","title":"crowded","status":"review","phase":"gate_queue","gate_batch":1,"phase_detail":{"place":2,"batch":1},"blocked_by":[9,10,11]}
        \\],"plan":{"now":[],"next":[],"goals":[],"ideas":[],"made":[]}}
    );
    defer b.deinit();
    var found: Found = .{};
    collect(&b, .{}, 0, .where, where_reviewed, &found);
    try std.testing.expectEqual(@as(usize, 2), found.n);
    try std.testing.expectEqualStrings("waits on #9", found.items[0].why);
    try std.testing.expectEqualStrings("waits on 3", found.items[1].why);
}

test "a waiting row names the deepest open blocker of a chain, or counts several" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"Root","status":"doing","phase":"building","claimed_by":"%1"},
        \\{"id":2,"repo":"arena","title":"Mid","status":"todo","phase":"up_next","blocked_by":[1]},
        \\{"id":3,"repo":"arena","title":"Top","status":"todo","phase":"up_next","blocked_by":[2]},
        \\{"id":4,"repo":"arena","title":"Many","status":"todo","phase":"up_next","blocked_by":[1,2,3]}
        \\],"plan":{"now":[{"ticket":1,"repo":"arena","title":"Root","state":"building"}],"next":[],"goals":[],"ideas":[],"made":[]}}
    );
    defer b.deinit();
    const given = b.plan().?;
    var found: Found = .{};
    for ([_]u32{ 2, 3, 4 }) |id| stepEntry(&b, given, &found, id, "", 0);
    try std.testing.expectEqualStrings("waits on #1", found.items[0].why);
    try std.testing.expectEqualStrings("waits on #1", found.items[1].why);
    try std.testing.expectEqualStrings("waits on 3", found.items[2].why);
}

test "a stack's step past the gate is on its own line, with no gate-run head" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"A","status":"review","phase":"verifying","epic_id":20,"gate_run":{"stage":"check","elapsed_s":{"stage":60,"run":300}}},
        \\{"id":2,"repo":"arena","title":"B","status":"review","phase":"installing","epic_id":20}
        \\],"plan":{"now":[],"next":[],"ideas":[],
        \\"goals":[{"epic":20,"title":"S","stack":"one_session","land":"each","total":2,"landed":0,"steps":[{"ticket":1,"state":"landing"},{"ticket":2,"state":"landing"}]}]}}
    );
    defer b.deinit();
    var found: Found = .{};
    collect(&b, .{}, 0, .where, where_verifying, &found);
    try std.testing.expectEqual(@as(usize, 1), found.n);
    try std.testing.expectEqualStrings("gate run \u{b7} 1 ticket \u{b7} 5m", found.items[0].head);
    found = .{};
    collect(&b, .{}, 0, .where, where_installing, &found);
    try std.testing.expectEqual(@as(usize, 1), found.n);
    try std.testing.expectEqual(@as(u32, 2), found.items[0].ticket);
    try std.testing.expectEqualStrings("", found.items[0].head);
}

test "a goal's waiting-apart count follows the scope's repo and search" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"Free","status":"todo","phase":"up_next","blocked_by":[]},
        \\{"id":2,"repo":"arena","title":"Held here","status":"todo","phase":"up_next","blocked_by":[1]},
        \\{"id":3,"repo":"babylon","title":"Held there","status":"todo","phase":"up_next","blocked_by":[1]}
        \\],"plan":{"now":[],"next":[{"ticket":1,"repo":"arena","title":"Free","why":"","waits_on":[]}],"ideas":[],
        \\"goals":[{"epic":50,"title":"G","total":3,"landed":0,"steps":[{"ticket":1,"state":"todo"},{"ticket":2,"state":"waiting","waits_on":[{"ticket":1}]},{"ticket":3,"state":"waiting","waits_on":[{"ticket":1}]}]}]}}
    );
    defer b.deinit();
    var found: Found = .{};
    collect(&b, .{}, 0, .where, where_up_next, &found);
    try std.testing.expectEqual(@as(usize, 2), waitingApart(&b, &found, 0));
    found = .{};
    collect(&b, .{ .repos = &.{"arena"} }, 0, .where, where_up_next, &found);
    try std.testing.expectEqual(@as(usize, 1), waitingApart(&b, &found, 0));
    found = .{};
    collect(&b, .{ .find = "there" }, 0, .where, where_up_next, &found);
    try std.testing.expectEqual(@as(usize, 1), waitingApart(&b, &found, 0));
}

test "the nothing-can-start head says how many tickets the first waits on when there are several" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"now":[],"next":[
        \\{"ticket":7,"repo":"arena","title":"A","why":"","waits_on":[{"ticket":3},{"ticket":4}]}],"ideas":[],"goals":[]}}
    );
    defer b.deinit();
    var buf: [120]u8 = undefined;
    try std.testing.expectEqualStrings("nothing can start \u{b7} #7 waits on 2", startsWords(b.plan().?, &buf));
}

test "a verifying row counts its age from the gate's own start, not the stage's" {
    var b = try tickets.Board.parse(std.testing.allocator, active_board);
    defer b.deinit();
    var found: Found = .{};
    const at = tickets.epochOf("2026-12-03T10:09:00Z").?;
    collect(&b, .{}, at, .where, where_verifying, &found);
    try std.testing.expectEqualStrings("4m", found.items[0].why);
}

test "a lone ticket another holds is on the waiting line, not up next, and its lines sum to the rows the head counts" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"Free","status":"todo","phase":"up_next","blocked_by":[]},
        \\{"id":2,"repo":"arena","title":"Held","status":"todo","phase":"up_next","blocked_by":[1]},
        \\{"id":3,"repo":"arena","title":"Held too","status":"todo","phase":"up_next","blocked_by":[2]},
        \\{"id":4,"repo":"arena","title":"Built","status":"doing","phase":"building","claimed_by":"%1"}
        \\],"plan":{"now":[{"ticket":4,"repo":"arena","title":"Built","state":"building"}],"next":[],"goals":[],"ideas":[],"made":[]}}
    );
    defer b.deinit();
    var ls: Lines = undefined;
    lines(&b, .{}, .where, &ls);
    try std.testing.expectEqualStrings("waiting", ls.items[where_waiting].label);
    try std.testing.expectEqual(@as(usize, 2), ls.items[where_waiting].count);
    try std.testing.expectEqual(@as(usize, 1), ls.items[where_up_next].count);
    var sum: usize = 0;
    for (ls.slice()[where_up_next..]) |line| sum += line.count;
    try std.testing.expectEqual(@as(usize, 4), sum);
    var found: Found = .{};
    collect(&b, .{}, 0, .where, where_waiting, &found);
    try std.testing.expectEqual(@as(usize, 2), found.n);
    var buf: [200]u8 = undefined;
    try std.testing.expect(std.mem.startsWith(u8, headWords(&b, .{}, 0, &buf), "building 1 (1 busy) \u{b7} idle 1"));
}

test "the head counts what runs by kind and what idles; a ticket another holds is the waiting line's" {
    var b = try tickets.Board.parse(std.testing.allocator, active_board);
    defer b.deinit();
    var buf: [200]u8 = undefined;
    try std.testing.expectEqualStrings("building 1 (1 busy) · running 1 gate · 1 review · 1 install · idle 2", headWords(&b, .{}, 0, &buf));
}

test "a review on one step of a stack counts whatever its other steps do, and the CPU is the machine's whatever repo is picked" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"A","status":"doing","phase":"building","epic_id":20},
        \\{"id":2,"repo":"arena","title":"B","status":"review","phase":"reviewing","epic_id":20},
        \\{"id":3,"repo":"babylon","title":"C","status":"review","phase":"reviewing"}
        \\],"machine":{"load":5,"target":12},"plan":{"now":[],"next":[],"ideas":[],"goals":[{"epic":20,"title":"S","stack":"team","land":"each","total":2,"landed":0,"steps":[{"ticket":1,"state":"x"},{"ticket":2,"state":"x"}]}]}}
    );
    defer b.deinit();
    var buf: [200]u8 = undefined;
    try std.testing.expectEqualStrings("CPU: 5/12 \u{b7} 2 reviews \u{b7} building 1 (1 busy) \u{b7} running 2 reviews", headWords(&b, .{}, 0, &buf));
    try std.testing.expectEqualStrings("CPU: 5/12 \u{b7} 2 reviews \u{b7} building 1 (1 busy) \u{b7} running 1 review", headWords(&b, .{ .repos = &.{"arena"} }, 0, &buf));
}

test "the head's building count says how many Claudes of them are busy; a stalled one is building, not busy, and a held one is neither" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"A","status":"doing","phase":"building"},
        \\{"id":2,"repo":"arena","title":"B","status":"doing","phase":"building"},
        \\{"id":3,"repo":"arena","title":"C","status":"doing","phase":"held_ticket","phase_detail":{"ticket":1}}
        \\],"plan":{"now":[{"ticket":1,"repo":"arena","state":"building"},{"ticket":2,"repo":"arena","state":"building","stalled":"idle 9m"}],"next":[],"goals":[],"ideas":[]}}
    );
    defer b.deinit();
    var buf: [200]u8 = undefined;
    try std.testing.expect(std.mem.startsWith(u8, headWords(&b, .{}, 0, &buf), "building 2 (1 busy)"));
}

test "the needs-you line counts and lists the human's items under the repo and goal picked" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"needs_you":[
        \\{"id":"a","kind":"ask","ticket":3,"repo":"arena","text":"arena asks: B?"},
        \\{"id":"b","kind":"hold","ticket":4,"repo":"babylon","text":"held"},
        \\{"id":"c","kind":"push","repo":"arena","text":"unpushed"}
        \\],"plan":{"now":[],"next":[],"goals":[{"epic":9,"title":"Ship","total":1,"landed":0,"steps":[{"ticket":3,"state":"building"}]}],"ideas":[]}}
    );
    defer b.deinit();
    var ls: Lines = undefined;
    lines(&b, .{}, .where, &ls);
    try std.testing.expectEqualStrings("needs you", ls.items[where_needs].label);
    try std.testing.expectEqual(@as(usize, 3), ls.items[where_needs].count);
    lines(&b, .{ .repos = &.{"arena"} }, .where, &ls);
    try std.testing.expectEqual(@as(usize, 2), ls.items[where_needs].count);
    lines(&b, .{ .goal = 0 }, .where, &ls);
    try std.testing.expectEqual(@as(usize, 1), ls.items[where_needs].count);
    var found: Found = .{};
    collect(&b, .{ .repos = &.{"arena"} }, 0, .where, where_needs, &found);
    try std.testing.expect(found.flat);
    try std.testing.expectEqual(@as(usize, 2), found.n);
    try std.testing.expectEqual(@as(?usize, 0), found.items[0].need);
    try std.testing.expectEqual(@as(?usize, 2), found.items[1].need);
    try std.testing.expectEqual(@as(u32, 0), found.items[1].ticket);
}

test "the needs-you line keeps the board's order, whatever its tickets are doing" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":3,"repo":"arena","title":"idle","kind":"ticket","status":"todo","priority":"med","blocked_by":[]},
        \\{"id":4,"repo":"arena","title":"busy","kind":"ticket","status":"doing","priority":"med","blocked_by":[],"claimed_by":"%1","branch":"t4"}],
        \\"needs_you":[
        \\{"id":"a","kind":"ask","ticket":3,"repo":"arena","text":"first"},
        \\{"id":"b","kind":"ask","ticket":4,"repo":"arena","text":"second"}
        \\],"plan":{"now":[],"next":[],"goals":[],"ideas":[]}}
    );
    defer b.deinit();
    var found: Found = .{};
    collect(&b, .{}, 0, .where, where_needs, &found);
    try std.testing.expectEqual(@as(usize, 2), found.n);
    try std.testing.expectEqual(@as(?usize, 0), found.items[0].need);
    try std.testing.expectEqual(@as(?usize, 1), found.items[1].need);
}

test "the needs-you line leaves out planning, asks on an epic or a plan ticket, and keeps an ask on a plain backlog ticket" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":3,"repo":"arena","title":"build","kind":"ticket","status":"doing","priority":"med","blocked_by":[],"claimed_by":"%1","branch":"t3"},
        \\{"id":5,"repo":"arena","title":"goal","kind":"epic","status":"doing","priority":"med","blocked_by":[]},
        \\{"id":6,"repo":"arena","title":"planning","kind":"ticket","status":"doing","priority":"med","blocked_by":[],"labels":["plan"],"claimed_by":"%2","branch":"t6"}],
        \\"backlog":[{"id":7,"repo":"arena","title":"idea","kind":"ticket","status":"backlog","priority":"med","blocked_by":[]},
        \\{"id":8,"repo":"arena","title":"idea epic","kind":"epic","status":"backlog","priority":"med","blocked_by":[]}],
        \\"needs_you":[
        \\{"id":"a","kind":"ask","ticket":3,"repo":"arena","text":"builder asks"},
        \\{"id":"b","kind":"ask","ticket":8,"repo":"arena","text":"interview on a backlog epic","question_list":[{"question":"Which?","options":["x","y"],"recommend":1}]},
        \\{"id":"c","kind":"ask","ticket":5,"repo":"arena","text":"ask on an epic"},
        \\{"id":"d","kind":"look","ticket":6,"repo":"arena","text":"look on a plan ticket"},
        \\{"id":"e","kind":"ask","ticket":7,"repo":"","text":"#7   asks: ask on a backlog ticket"},
        \\{"id":"f","kind":"hold","ticket":5,"repo":"arena","text":"a held landing stays"}
        \\],"plan":{"now":[],"next":[],"goals":[],"ideas":[]}}
    );
    defer b.deinit();
    var ls: Lines = undefined;
    lines(&b, .{}, .where, &ls);
    try std.testing.expectEqual(@as(usize, 3), ls.items[where_needs].count);
    var found: Found = .{};
    collect(&b, .{}, 0, .where, where_needs, &found);
    try std.testing.expectEqual(@as(usize, 3), found.n);
    try std.testing.expectEqual(@as(?usize, 0), found.items[0].need);
    try std.testing.expectEqual(@as(?usize, 4), found.items[1].need);
    try std.testing.expectEqual(@as(?usize, 5), found.items[2].need);
    try std.testing.expectEqual(@as(usize, 3), planningAsks(&b));
}

test "an interview on a backlog epic is in Want's window and not in the top bar's count; a builder's ask on a doing ticket is the other way" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":7,"repo":"arena","title":"build","kind":"ticket","status":"doing","priority":"med","blocked_by":[],"claimed_by":"%2","branch":"t7"}],
        \\"backlog":[{"id":8,"repo":"arena","title":"idea epic","kind":"epic","status":"backlog","priority":"med","blocked_by":[]}],
        \\"needs_you":[{"id":"a","kind":"interview","ticket":8,"repo":"arena","text":"interview","question_list":[{"question":"Which?","options":["x"],"recommend":1}]},
        \\{"id":"b","kind":"ask","ticket":7,"repo":"arena","text":"#7 asks: Blue?"}],
        \\"plan":{"now":[],"next":[],"goals":[],"ideas":[]}}
    );
    defer b.deinit();
    var at: [max_plans]usize = undefined;
    try std.testing.expectEqual(@as(usize, 1), planningNeeds(&b, .{}, &at));
    try std.testing.expectEqual(@as(usize, 0), at[0]);
    try std.testing.expectEqual(@as(usize, 1), blockingNeeds(&b));
    var ls: Lines = undefined;
    lines(&b, .{}, .plans, &ls);
    try std.testing.expectEqual(@as(usize, 1), ls.n);
    try std.testing.expectEqualStrings("#8 idea epic \u{b7} interview \u{b7} 1 question", ls.items[0].label);
    lines(&b, .{}, .where, &ls);
    try std.testing.expectEqual(@as(usize, 1), ls.items[where_needs].in_want);
}

test "a long ticket name gives way in a line of the plans window, cut at a whole character, and what is asked stays whole" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"backlog":[{"id":8,"repo":"arena","title":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa——————————","kind":"epic","status":"backlog","priority":"med","blocked_by":[]}],
        \\"needs_you":[{"id":"a","kind":"interview","ticket":8,"repo":"arena","text":"interview","question_list":[{"question":"Which?","options":["x"],"recommend":1}]}],
        \\"plan":{"now":[],"next":[],"goals":[],"ideas":[]}}
    );
    defer b.deinit();
    var ls: Lines = undefined;
    lines(&b, .{}, .plans, &ls);
    const label = ls.items[0].label;
    try std.testing.expect(std.mem.endsWith(u8, label, "\u{2026} \u{b7} interview \u{b7} 1 question"));
    try std.testing.expect(std.unicode.utf8ValidateSlice(label));
}

test "Want's count is the planning asks only: an ask on a builder's ticket and a hold are not in it" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":3,"repo":"arena","title":"build","kind":"ticket","status":"doing","priority":"med","blocked_by":[],"claimed_by":"%1","branch":"t3"}],
        \\"backlog":[{"id":8,"repo":"arena","title":"idea epic","kind":"epic","status":"backlog","priority":"med","blocked_by":[]}],
        \\"needs_you":[
        \\{"id":"a","kind":"ask","ticket":3,"repo":"arena","text":"builder asks"},
        \\{"id":"b","kind":"ask","ticket":8,"repo":"arena","text":"interview","question_list":[{"question":"Which?","options":["x","y"],"recommend":1}]}
        \\],"plan":{"now":[],"next":[],"goals":[],"ideas":[]}}
    );
    defer b.deinit();
    try std.testing.expectEqual(@as(usize, 1), planningAsks(&b));
}

test "a planning ticket held on an ask says it asks in Want, a builder's says needs you: ask" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":3,"repo":"arena","title":"build","kind":"ticket","status":"doing","priority":"med","blocked_by":[],"phase":"held_human","phase_detail":{"why":"ask"}},
        \\{"id":6,"repo":"arena","title":"planning","kind":"ticket","status":"doing","priority":"med","blocked_by":[],"labels":["plan"],"phase":"held_human","phase_detail":{"why":"ask"}}],
        \\"plan":{"now":[],"next":[],"goals":[],"ideas":[]}}
    );
    defer b.deinit();
    var buf: [64]u8 = undefined;
    try std.testing.expectEqualStrings("needs you: ask", flagOf(cardOf(&b, 3).?, &buf).?.text);
    try std.testing.expectEqualStrings("asks you in Want", flagOf(cardOf(&b, 6).?, &buf).?.text);
}

test "a fold is kept under its filter and does not apply under another" {
    var f: Folds = .{};
    const repos: []const []const u8 = &.{};
    const everything = foldKey(repos, null, .goals, 0);
    const one_goal = foldKey(repos, 1, .goals, 1);
    try std.testing.expect(everything != one_goal);
    try std.testing.expect(everything != foldKey(&.{"arena"}, null, .goals, 0));
    f.set(everything, 8, true);
    try std.testing.expectEqual(@as(?bool, true), f.get(everything, 8));
    try std.testing.expectEqual(@as(?bool, null), f.get(one_goal, 8));
}

const tree_board =
    \\{"tickets":[{"id":21,"repo":"arena","title":"A","status":"doing","phase":"building"},{"id":22,"repo":"babylon","title":"B","status":"todo"}],"plan":{"now":[{"ticket":21,"repo":"arena","title":"A","state":"building"}],"next":[{"ticket":22,"repo":"babylon","title":"B","why":""}],"goals":[
    \\{"epic":10,"title":"Lanes","goal":null,"children":[11,12],"total":2,"landed":0,"steps":[{"ticket":21,"state":"building"},{"ticket":22,"state":"next"}]},
    \\{"epic":11,"title":"In arena","goal":10,"children":[],"repo":"arena","total":1,"landed":0,"steps":[{"ticket":21,"state":"building"}]},
    \\{"epic":12,"title":"In babylon","goal":10,"children":[],"repo":"babylon","total":1,"landed":0,"steps":[{"ticket":22,"state":"next"}]},
    \\{"epic":30,"title":"Alone","total":0,"landed":0,"steps":[]}],"ideas":[]}}
;

test "the goals panel lists the tree in the board's order, each line at its depth, an old board's goals flat" {
    var b = try tickets.Board.parse(std.testing.allocator, tree_board);
    defer b.deinit();
    var ls: Lines = undefined;
    lines(&b, .{}, .goals, &ls);
    const want = [_][]const u8{ "everything \u{b7} 2 open \u{b7} 0 landed today", "Lanes", "In arena", "In babylon", "Alone" };
    try std.testing.expectEqual(want.len, ls.n);
    for (want, ls.slice()) |label, line| try std.testing.expectEqualStrings(label, line.label);
    const depths = [_]u8{ 0, 0, 1, 1, 0 };
    for (depths, ls.slice()) |d, line| try std.testing.expectEqual(d, line.depth);
    try std.testing.expect(ls.items[1].parent and !ls.items[1].folded and !ls.items[2].parent);
    try std.testing.expectEqual(@as(u32, 2), ls.items[1].total);
}

test "a ticket in a child goal is counted once: by the parent, by its leaf, and by everything" {
    var b = try tickets.Board.parse(std.testing.allocator, tree_board);
    defer b.deinit();
    var ls: Lines = undefined;
    lines(&b, .{}, .goals, &ls);
    try std.testing.expectEqual(@as(usize, 2), ls.items[0].count);
    try std.testing.expectEqual(@as(usize, 2), ls.items[1].count);
    try std.testing.expectEqual(@as(usize, 1), ls.items[2].count);
    try std.testing.expectEqual(@as(usize, 1), ls.items[3].count);
    var found: Found = undefined;
    found = .{};
    collect(&b, .{}, 0, .goals, 0, &found);
    try std.testing.expectEqual(@as(usize, 2), found.n);
    try std.testing.expectEqual(@as(u16, 1), found.items[0].goal);
    try std.testing.expectEqual(@as(u16, 2), found.items[1].goal);
}

test "a parent folded by the human folds its children out of the lines, and the lines after it keep their places" {
    var closed: Folds = .{};
    closed.set(treeKey(), 10, false);
    var b = try tickets.Board.parse(std.testing.allocator, tree_board);
    defer b.deinit();
    var ls: Lines = undefined;
    lines(&b, .{ .folds = &closed }, .goals, &ls);
    const want = [_][]const u8{ "everything \u{b7} 2 open \u{b7} 0 landed today", "Lanes", "Alone" };
    try std.testing.expectEqual(want.len, ls.n);
    for (want, ls.slice()) |label, line| try std.testing.expectEqualStrings(label, line.label);
    try std.testing.expect(ls.items[1].folded);
    try std.testing.expectEqual(@as(usize, 2), ls.items[0].count);
    try std.testing.expectEqual(@as(u32, 30), goalEpic(&b, .{ .folds = &closed }, 2));
    try std.testing.expectEqual(@as(u32, 11), goalEpic(&b, .{}, 2));
}

test "a short panel keeps its parents open and a long one starts them folded" {
    var json: [4096]u8 = undefined;
    var w: std.Io.Writer = .fixed(&json);
    w.writeAll("{\"tickets\":[],\"plan\":{\"now\":[],\"next\":[],\"ideas\":[],\"goals\":[{\"epic\":1,\"title\":\"P\",\"children\":[2,3,4,5,6,7,8],\"total\":7,\"steps\":[]}") catch unreachable;
    for (2..9) |i| w.print(",{{\"epic\":{d},\"title\":\"c{d}\",\"goal\":1,\"total\":1,\"steps\":[]}}", .{ i, i }) catch unreachable;
    w.writeAll("]}}") catch unreachable;
    var b = try tickets.Board.parse(std.testing.allocator, w.buffered());
    defer b.deinit();
    var ls: Lines = undefined;
    lines(&b, .{}, .goals, &ls);
    try std.testing.expect(ls.items[1].folded);
    try std.testing.expectEqual(@as(usize, 2), ls.n);
    var opened: Folds = .{};
    opened.set(treeKey(), 1, true);
    lines(&b, .{ .folds = &opened }, .goals, &ls);
    try std.testing.expectEqual(@as(usize, 9), ls.n);
}

test "a parent none of whose children is a line is no fold: no mark, nothing for z to do" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"now":[],"next":[],"ideas":[],"goals":[
        \\{"epic":1,"title":"P","children":[2],"total":2,"landed":1,"steps":[{"ticket":5,"state":"next"}]},
        \\{"epic":2,"title":"Done child","goal":1,"children":[],"total":1,"landed":1,"steps":[]}]}}
    );
    defer b.deinit();
    var ls: Lines = undefined;
    lines(&b, .{}, .goals, &ls);
    try std.testing.expectEqualStrings("P", ls.items[1].label);
    try std.testing.expect(!ls.items[1].parent and !ls.items[1].folded);
}

test "a ticket linked to a parent beside its child goals is counted and listed once, in the parent" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"now":[{"ticket":21,"repo":"arena","title":"A","state":"building"}],"next":[{"ticket":23,"repo":"arena","title":"Own","why":""}],"ideas":[],"goals":[
        \\{"epic":10,"title":"P","children":[11],"total":2,"landed":0,"steps":[{"ticket":21,"state":"building"},{"ticket":23,"state":"next"}]},
        \\{"epic":11,"title":"C","goal":10,"children":[],"repo":"arena","total":1,"landed":0,"steps":[{"ticket":21,"state":"building"}]}]}}
    );
    defer b.deinit();
    var ls: Lines = undefined;
    lines(&b, .{}, .goals, &ls);
    try std.testing.expectEqual(@as(usize, 2), ls.items[0].count);
    try std.testing.expectEqual(@as(usize, 2), ls.items[1].count);
    var found: Found = .{};
    collect(&b, .{}, 0, .goals, 0, &found);
    try std.testing.expectEqual(@as(usize, 2), found.n);
    for (found.items[0..found.n]) |e| try std.testing.expectEqual(@as(u16, if (e.ticket == 23) 0 else 1), e.goal);
}

/// Where a lane is, in one line: what builds or runs, what prepares, its fix, then a hold or its
/// stop line; `clean` for a lane with no item.
pub fn laneWhere(lane: tickets.Lane, buf: []u8) []const u8 {
    var w: std.Io.Writer = .fixed(buf);
    var any = false;
    const roles = [_]struct { role: []const u8, mark: []const u8, word: []const u8 }{
        .{ .role = "build", .mark = "◐", .word = "building" },
        .{ .role = "reviewed", .mark = "◒", .word = "in review" },
        .{ .role = "prepare", .mark = "◔", .word = "preparing" },
        .{ .role = "fix", .mark = "◬", .word = "fixing" },
    };
    for (roles) |entry| for ([2][]tickets.LaneItem{ lane.fix, lane.items }) |part| for (part) |item| {
        if (!std.mem.eql(u8, item.role, entry.role)) continue;
        w.print("{s}{s} {s} #{d}", .{ if (any) " · " else "", entry.mark, entry.word, item.ticket }) catch return w.buffered();
        any = true;
        break;
    };
    for (lane.items) |item| if (std.mem.eql(u8, item.role, "held")) {
        w.print("{s}⊘ #{d} held: {s}", .{ if (any) " · " else "", item.ticket, item.why }) catch return w.buffered();
        any = true;
        break;
    };
    if (lane.stop_after) |n| {
        w.print("{s}stop after #{d}", .{ if (any) " · " else "", n }) catch return w.buffered();
        any = true;
    }
    if (!any) w.writeAll("clean") catch {};
    return w.buffered();
}

test "a lane says where it is: what builds, what prepares, its fix, a hold and its stop line" {
    var items = [_]tickets.LaneItem{
        .{ .ticket = 1, .role = "build" },
        .{ .ticket = 2, .role = "prepare" },
        .{ .ticket = 3, .role = "held", .why = "stop line" },
        .{ .ticket = 4, .role = "waiting" },
    };
    var fix = [_]tickets.LaneItem{.{ .ticket = 9, .role = "fix" }};
    var buf: [200]u8 = undefined;
    try std.testing.expectEqualStrings("◐ building #1 · ◔ preparing #2 · ◬ fixing #9 · ⊘ #3 held: stop line · stop after #2", laneWhere(.{ .goal = 5, .items = &items, .fix = &fix, .stop_after = 2 }, &buf));
    try std.testing.expectEqualStrings("clean", laneWhere(.{ .goal = 5 }, &buf));
}

const landed_board =
    \\{"tickets":[
    \\{"id":1,"repo":"arena","title":"A","status":"doing","phase":"building","started_at":"2026-12-05T10:00:00Z"},
    \\{"id":2,"repo":"arena","title":"B","status":"doing","phase":"building","started_at":"2026-12-05T12:00:00Z"},
    \\{"id":3,"repo":"babylon","title":"C","status":"doing","phase":"building","started_at":"2026-12-05T13:00:00Z"},
    \\{"id":4,"repo":"arena","title":"D","status":"doing","phase":"building","started_at":"2026-12-05T14:00:00Z"}
    \\],"plan":{"now":[
    \\{"ticket":1,"repo":"arena","title":"A","state":"building"},{"ticket":2,"repo":"arena","title":"B","state":"building"},
    \\{"ticket":3,"repo":"babylon","title":"C","state":"building"},{"ticket":4,"repo":"arena","title":"D","state":"building"}],
    \\"next":[],"goals":[],"ideas":[],"installed_today":2,
    \\"landed_today":{"count":2,"newest":[],"all":[
    \\{"ticket":9,"short":"done","repo":"arena","epic":null,"started_at":"2026-12-05T11:00:00Z","at":"2026-12-05T11:50:00Z","live":true},
    \\{"ticket":8,"short":"other","repo":"babylon","epic":null,"started_at":"2026-12-05T09:00:00Z","at":"2026-12-05T09:50:00Z","live":false}]}}}
;

test "everything lists a ticket landed today at its start's place, and says open and landed today in words" {
    var b = try tickets.Board.parse(std.testing.allocator, landed_board);
    defer b.deinit();
    var ls: Lines = undefined;
    lines(&b, .{ .repos = &.{"arena"} }, .goals, &ls);
    try std.testing.expectEqualStrings("everything \u{b7} 3 open \u{b7} 1 landed today", ls.items[0].label);
    var found: Found = .{};
    collect(&b, .{ .repos = &.{"arena"} }, 0, .goals, 0, &found);
    const want = [_]u32{ 1, 9, 2, 4 };
    try std.testing.expectEqual(want.len, found.n);
    for (want, found.slice()) |ticket, e| try std.testing.expectEqual(ticket, e.ticket);
    try std.testing.expect(found.items[1].landed and !found.items[0].landed);
    try std.testing.expectEqualStrings("landed", found.items[1].why);
    lines(&b, .{}, .goals, &ls);
    try std.testing.expectEqualStrings("everything \u{b7} 4 open \u{b7} 2 landed today", ls.items[0].label);
}

test "a goal's list shows only what landed today in its own steps" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"now":[],"next":[],"ideas":[],"goals":[
        \\{"epic":1,"title":"g","total":2,"landed":1,"steps":[{"ticket":9,"state":"landed"},{"ticket":2,"state":"waiting"}]},
        \\{"epic":3,"title":"h","total":1,"landed":0,"steps":[{"ticket":5,"state":"waiting"}]}],
        \\"landed_today":{"count":2,"newest":[],"all":[
        \\{"ticket":9,"short":"mine","repo":"arena","epic":1,"started_at":null,"at":"2026-12-05T11:50:00Z","live":true},
        \\{"ticket":8,"short":"not","repo":"arena","epic":null,"started_at":null,"at":"2026-12-05T11:50:00Z","live":true}]}}}
    );
    defer b.deinit();
    var found: Found = .{};
    collect(&b, .{}, 0, .goals, 1, &found);
    try std.testing.expectEqual(@as(usize, 2), found.n);
    for (found.slice()) |e| try std.testing.expectEqual(e.ticket == 9, e.landed);
    found = .{};
    collect(&b, .{}, 0, .goals, 2, &found);
    try std.testing.expectEqual(@as(usize, 1), found.n);
    try std.testing.expect(found.items[0].ticket == 5 and !found.items[0].landed);
    found = .{};
    collect(&b, .{}, 0, .goals, 3, &found);
    try std.testing.expectEqual(@as(usize, 0), found.n);
}

test "a goal's building count is the steps plan.now has building, the stack row's own count" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"A","status":"doing","phase":"building"},
        \\{"id":2,"repo":"arena","title":"B","status":"doing","phase":"held_human","waiting_on":{"for":"ask #2"}},
        \\{"id":3,"repo":"arena","title":"C","status":"doing","phase":"held_ticket","phase_detail":{"ticket":1}}
        \\],"plan":{"now":[{"ticket":1,"repo":"arena","title":"A","state":"building"},{"ticket":2,"repo":"arena","title":"B","state":"building"},{"ticket":3,"repo":"arena","title":"C","state":"building"}],"next":[],"ideas":[],
        \\"goals":[{"epic":9,"title":"g","total":3,"landed":0,"steps":[{"ticket":1,"state":"x"},{"ticket":2,"state":"x"},{"ticket":3,"state":"x"}]}]}}
    );
    defer b.deinit();
    var ls: Lines = undefined;
    lines(&b, .{}, .goals, &ls);
    try std.testing.expectEqual(@as(usize, 3), ls.items[1].moving.?);
}

test "a ticket in plan.now is said by the where-it-is stage words, never `landing`" {
    const word = nowWord;
    try std.testing.expectEqualStrings("building", word(.{ .ticket = 1, .state = "building" }));
    try std.testing.expectEqualStrings("reviewing", word(.{ .ticket = 1, .state = "landing", .stage = "reviewing" }));
    try std.testing.expectEqualStrings("reviewed", word(.{ .ticket = 1, .state = "landing", .stage = "queued" }));
    try std.testing.expectEqualStrings("verifying", word(.{ .ticket = 1, .state = "landing", .stage = "verifying" }));
    try std.testing.expectEqualStrings("installing", word(.{ .ticket = 1, .state = "landing", .stage = "landing" }));
    // babylon's held_stage and its installing rows, as plan_view.ex sends them
    try std.testing.expectEqualStrings("reviewed", word(.{ .ticket = 1, .state = "landing", .stage = "held" }));
    try std.testing.expectEqualStrings("installing", word(.{ .ticket = 1, .state = "installing", .stage = "installing" }));
}

test "where it is counts the steps of a stack under a picked goal, at any depth" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":3,"repo":"arena","title":"Q","status":"review","phase":"gate_queue","gate_batch":1,"epic_id":11,"phase_detail":{"place":1,"batch":1}},
        \\{"id":4,"repo":"arena","title":"R","status":"review","phase":"gate_queue","gate_batch":2,"epic_id":11,"phase_detail":{"place":2,"batch":2}},
        \\{"id":5,"repo":"arena","title":"B","status":"doing","phase":"building","claimed_by":"%1","epic_id":11},
        \\{"id":6,"repo":"arena","title":"W","status":"todo","phase":"up_next","epic_id":11}
        \\],"plan":{"now":[{"ticket":3,"repo":"arena","title":"Q","state":"landing","stage":"queued"},{"ticket":4,"repo":"arena","title":"R","state":"landing","stage":"queued"},{"ticket":5,"repo":"arena","title":"B","state":"building"}],
        \\"next":[{"ticket":6,"repo":"arena","title":"W","why":"","waits_on":[{"ticket":5}]}],"ideas":[],
        \\"goals":[{"epic":10,"title":"Top","children":[11],"total":4,"landed":0,"steps":[{"ticket":3,"state":"landing"},{"ticket":4,"state":"landing"},{"ticket":5,"state":"building"},{"ticket":6,"state":"waiting"}]},
        \\{"epic":11,"title":"Stack","goal":10,"stack":"team","land":"each","children":[],"total":4,"landed":0,"steps":[{"ticket":3,"state":"landing"},{"ticket":4,"state":"landing"},{"ticket":5,"state":"building"},{"ticket":6,"state":"waiting"}]}]}}
    );
    defer b.deinit();
    var ls: Lines = undefined;
    for ([_]u16{ 0, 1 }) |g| {
        lines(&b, .{ .goal = g }, .where, &ls);
        try std.testing.expectEqual(@as(usize, 1), ls.items[where_up_next + 1].count);
        // the two queued steps ride gate batches 1 and 2 of arena's line: two units, none hidden
        try std.testing.expectEqual(@as(usize, 2), ls.items[where_reviewed].count);
    }
    lines(&b, .{}, .goals, &ls);
    for (ls.slice()[1..]) |line| try std.testing.expectEqual(@as(usize, 1), line.moving.?);
}
