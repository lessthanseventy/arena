//! babylon's board, from the file it keeps: the tickets every Claude on the machine shares.
const std = @import("std");
const builtin = @import("builtin");
const text_mod = @import("text.zig");
const tabs = @import("tabs.zig");

/// How many times the cards have been walked; in tests only, where a frame's budget of walks is held.
pub var passes: if (builtin.is_test) usize else void = if (builtin.is_test) 0 else {};

/// `try` is landed and waiting on the human's hands: drawn in the done column, above the done cards.
pub const Status = enum {
    todo,
    doing,
    review,
    @"try",
    done,
    backlog,

    /// A status this arena does not know reads as `backlog`, which no column draws, so a new one
    /// babylon adds hides its card instead of failing the board.
    pub fn jsonParse(gpa: std.mem.Allocator, source: anytype, options: std.json.ParseOptions) !Status {
        const word = try std.json.innerParse([]const u8, gpa, source, options);
        return std.meta.stringToEnum(Status, word) orelse .backlog;
    }
};
pub const statuses = [_]Status{ .todo, .doing, .review, .done };

/// A decision a session is waiting on its human for.
pub const Ask = struct {
    id: u32,
    question: []const u8 = "",
    options: []const []const u8 = &.{},
    asked_at: ?[]const u8 = null,
};

/// An ask the human answered, still on its ticket's card: `reopen` is true, or the reason babylon
/// would refuse to reopen it.
pub const Answered = struct {
    id: u32,
    heading: []const u8 = "",
    answer: []const u8 = "",
    reopen: std.json.Value = .{ .bool = true },

    /// Why babylon refuses to reopen it, or null where it would.
    pub fn refusal(a: Answered) ?[]const u8 {
        return switch (a.reopen) {
            .string => |why| why,
            else => null,
        };
    }
};

/// An open ticket of the same repo that edits the same files: `kind` is `lines` where the hunks
/// meet (a conflict is likely) or `file` where only the file is shared.
pub const Overlap = struct {
    ticket: u32,
    kind: []const u8 = "file",
    files: []const []const u8 = &.{},

    /// Whether the hunks meet, which is worse than sharing a file.
    pub fn worse(o: Overlap) bool {
        return std.mem.eql(u8, o.kind, "lines");
    }
};

/// One step of a to-try ticket: `result` is null until tried, then `ok` or `no`.
pub const Check = struct {
    n: u32,
    text: []const u8 = "",
    result: ?[]const u8 = null,
    said: []const u8 = "",

    pub const by_lead_said = "passed by lead, untried";

    /// Whether the orchestrator passed it for a project that leads: it stays the human's to try.
    pub fn byLead(c: Check) bool {
        return std.mem.eql(u8, c.said, by_lead_said);
    }

    /// Whether the human has answered it.
    pub fn tried(c: Check) bool {
        return c.result != null and !c.byLead();
    }
};

/// What the builder wrote for the human to try a landed ticket: what changed, the steps, and what
/// right and wrong look like.
pub const TrySheet = struct {
    changed: []const u8 = "",
    steps: []const []const u8 = &.{},
    right: []const u8 = "",
    wrong: []const u8 = "",
};

/// Whether a ticket's number, title or repo holds `query`, letter case aside; a leading `#` is
/// the number's. Everything holds an empty query.
pub fn holds(query: []const u8, id: u32, title: []const u8, repo: []const u8) bool {
    const q = if (query.len > 0 and query[0] == '#') query[1..] else query;
    if (q.len == 0) return true;
    var number: [12]u8 = undefined;
    const digits = std.fmt.bufPrint(&number, "{d}", .{id}) catch "";
    return std.mem.indexOf(u8, digits, q) != null or
        std.ascii.findIgnoreCase(title, q) != null or
        std.ascii.findIgnoreCase(repo, q) != null;
}

/// A ticket's open review comments, by kind.
pub const OpenComments = struct {
    note: u32 = 0,
    must_answer: u32 = 0,
    must_change: u32 = 0,

    /// The ones the ticket cannot land with.
    pub fn must(c: OpenComments) u32 {
        return c.must_answer + c.must_change;
    }
};

/// One review comment of a ticket: who wrote it and of what `kind`, whether it is still `open`,
/// its `words`, and the `run` it was made on.
pub const Comment = struct {
    run: ?[]const u8 = null,
    kind: []const u8 = "",
    state: []const u8 = "",
    author: []const u8 = "",
    words: []const u8 = "",

    pub fn open(c: Comment) bool {
        return std.mem.eql(u8, c.state, "open");
    }
};

pub const Parked = struct { why: []const u8 = "" };

/// What a phase needs for a tag: `held_ticket` the ticket, `held_human` why (ask, words or hold),
/// `gate_queue` its place and batch, `install_queue` the gates it waits on.
pub const PhaseDetail = struct {
    ticket: ?u32 = null,
    why: ?[]const u8 = null,
    place: ?u32 = null,
    batch: ?u32 = null,
    gates: ?u32 = null,
    waits_on: []const WaitGate = &.{},
};

/// A gate running in a repo's lane that an install waits on: `kind` is `ticket` (its `ticket`
/// at the head, null when none), `main` or `hand`; `started_at` and `cap_s` are null with no run to name.
pub const WaitGate = struct {
    repo: []const u8 = "",
    kind: []const u8 = "",
    ticket: ?u32 = null,
    started_at: ?[]const u8 = null,
    cap_s: ?u32 = null,
    log: ?[]const u8 = null,

    /// Whose gate it is in words: "menard's main gate", "#3074's gate", "a hand gate".
    pub fn say(gate: WaitGate, w: *std.Io.Writer) void {
        if (std.mem.eql(u8, gate.kind, "main")) {
            w.print("{s}'s main gate", .{gate.repo}) catch {};
        } else if (std.mem.eql(u8, gate.kind, "hand")) {
            w.writeAll("a hand gate") catch {};
        } else if (gate.ticket) |t| {
            w.print("#{d}'s gate", .{t}) catch {};
        } else {
            w.print("{s}'s gate", .{gate.repo}) catch {};
        }
    }
};

/// One pipeline stage of a ticket's run: rebase, readers, review, gate, land or install. While it
/// runs its `result` is `running` and it has no `ended_at`.
pub const RunStage = struct {
    name: []const u8 = "",
    started_at: ?[]const u8 = null,
    ended_at: ?[]const u8 = null,
    result: ?[]const u8 = null,
};

/// One ride through the pipeline, its stages in the order they began.
pub const Ride = struct {
    stages: []const RunStage = &.{},
};

/// One Claude session's claim on a ticket: its tmux pane as `%12`, when it took it, and when and why
/// it let go (`landed`, `handoff`, `released` or `died`); `to` is null while it holds it.
pub const Worker = struct {
    pane: []const u8 = "",
    model: ?[]const u8 = null,
    from: ?[]const u8 = null,
    to: ?[]const u8 = null,
    why_ended: ?[]const u8 = null,

    /// The pane's number, which is what a session's tag is made of; null for a pane not named `%N`.
    pub fn number(worker: Worker) ?u32 {
        if (worker.pane.len < 2 or worker.pane[0] != '%') return null;
        return std.fmt.parseInt(u32, worker.pane[1..], 10) catch null;
    }
};

/// A running gate: its stage (own, smoke, check or flaky), seconds in that stage and in the run,
/// the progress line, the repo's usual seconds for the stage, and the tickets riding with it.
pub const GateRun = struct {
    stage: []const u8 = "",
    elapsed_s: struct { stage: u32 = 0, run: u32 = 0 } = .{},
    progress: ?struct { done: ?u32 = null, total: ?u32 = null, unit: []const u8 = "" } = null,
    usual_s: ?u32 = null,
    train: []const u32 = &.{},
};

pub const Card = struct {
    id: u32,
    repo: ?[]const u8 = null,
    title: []const u8 = "",
    /// The ticket's short name, which a row shows; an older babylon sends none.
    short: ?[]const u8 = null,
    kind: []const u8 = "ticket",
    status: Status,
    priority: []const u8 = "med",
    /// The tmux pane holding it, as `%12`.
    claimed_by: ?[]const u8 = null,
    /// When it was filed, and when it was claimed, as `2026-11-21T23:20:05Z`.
    inserted_at: ?[]const u8 = null,
    claimed_at: ?[]const u8 = null,
    /// When it came to its pipeline stage, in the same form.
    stage_at: ?[]const u8 = null,
    /// A sent-back ticket whose holder has a pane: whether that pane has the send-back unread,
    /// and since when (the same form as `stage_at`). None without a pane.
    back_unread: ?bool = null,
    back_unread_since: ?[]const u8 = null,
    /// The Claude model babylon starts it with, when it names one.
    model: ?[]const u8 = null,
    /// When it was handed in to the pipeline, and when it was closed, in the same form.
    submitted_at: ?[]const u8 = null,
    closed_at: ?[]const u8 = null,
    /// When its builder first began on it, in the same form as `claimed_at`.
    started_at: ?[]const u8 = null,
    /// Every Claude session that held it, in the order they took it.
    workers: []const Worker = &.{},
    /// The pane a chain handed it to, as `%7`, until that pane claims it.
    handed_to: ?[]const u8 = null,
    /// The landed ticket whose pane still holds it, while it is handed.
    handed_from: ?u32 = null,
    /// The pane whose session handed it off to this one, as `%407`, and when, in the same form.
    handed_off_from: ?[]const u8 = null,
    handed_off_at: ?[]const u8 = null,
    /// The Claude session with no tmux pane that holds it, as `projects 56be4d61`.
    held_outside_by: ?[]const u8 = null,
    branch: ?[]const u8 = null,
    /// The open tickets it waits on.
    blocked_by: []const u32 = &.{},
    /// How many open tickets wait behind it.
    unblocks: u32 = 0,
    epic_id: ?u32 = null,
    /// An epic that is its repo's loose ends: a bucket of tickets in no other goal, which has no
    /// progress of its own.
    loose: bool = false,
    labels: []const []const u8 = &.{},
    /// Where it is on its way to main: queued, verifying, reviewing, landing, landed or failed.
    stage: ?[]const u8 = null,
    /// Its place from 1 in its repo's landing queue, 0 when it is not in line.
    land_place: u32 = 0,
    /// Its fine step in the whole process (`up_next`, `building`, `held_ticket`, `held_human`,
    /// `fixing`, `reviewing`, `gate_queue`, `verifying`, `landing`, `install_queue`, `installing`,
    /// `installed`); null outside it. The rows of Making's where-it-is panel are read from this.
    phase: ?[]const u8 = null,
    phase_detail: ?PhaseDetail = null,
    /// How often it has stopped: waits recorded and send-backs.
    stops: u32 = 0,
    /// While verifying: the part of its gate that runs, and how far it has got.
    gate_run: ?GateRun = null,
    /// While queued: which coming train it rides in, 1 for the next.
    gate_batch: ?u32 = null,
    /// Its last rides through the pipeline, oldest first.
    runs: []const Ride = &.{},
    /// Where the human put it in that line: "held", "alone" or "with:M"; null when nothing was set.
    line: ?[]const u8 = null,
    /// Since when it is held, in the same form as `claimed_at`.
    line_at: ?[]const u8 = null,
    /// The question about it waiting on an answer, if there is one.
    ask: ?Ask = null,
    /// The newest asks answered on it, newest first.
    answered_asks: []Answered = &.{},
    /// The newest decisions on it, newest first, at most 5.
    decisions: []text_mod.Decision = &.{},
    /// Why babylon left its Claude running once it landed, empty when there is nothing to say:
    /// one line, safe to draw.
    session_note: []const u8 = "",
    /// Why babylon sent it back, or what its pipeline last said of it.
    stage_note: []const u8 = "",
    /// The reviewer's one line to the human on a pass, empty when there is none.
    advice: []const u8 = "",
    open_comments: ?OpenComments = null,
    /// What babylon says of how a done ticket landed, null for one landed before it did.
    landing: ?text_mod.Landing = null,
    /// The orchestrator's open proposal about it, the oldest when there are several; set as the
    /// board is parsed, never read from a card's own fields.
    proposal: ?Proposal = null,

    /// The steps a to-try ticket waits on the human for, and when it landed.
    checks: []Check = &.{},
    @"try": ?TrySheet = null,
    landed_at: ?[]const u8 = null,
    waiting_on: ?WaitingOn = null,
    overlaps: []Overlap = &.{},
    /// For a todo card whose body names a path an open ticket edits: `waiting for #N: src/a.zig`.
    clash: ?[]const u8 = null,
    /// For a todo card nobody holds that is kept out of next on purpose, and why.
    parked: ?Parked = null,
    /// The ticket's body, when babylon sends it: a fix step's says what the last ride found wrong.
    body: []const u8 = "",
    /// Every review comment of it, oldest first.
    comments: []Comment = &.{},

    /// When the stage running on it now began, from the last ride's last stage; null when none runs.
    pub fn runningSince(card: *const Card) ?[]const u8 {
        if (card.runs.len == 0) return null;
        const stages = card.runs[card.runs.len - 1].stages;
        if (stages.len == 0) return null;
        const last = stages[stages.len - 1];
        const result = last.result orelse return null;
        return if (std.mem.eql(u8, result, "running")) last.started_at else null;
    }

    /// Whether it is a planning ticket: its session writes tickets, not code.
    pub fn isPlan(card: *const Card) bool {
        for (card.labels) |label| if (std.mem.eql(u8, label, "plan")) return true;
        return false;
    }

    /// Whether it is an epic: a goal over other tickets, which no session ever holds.
    pub fn isEpic(card: *const Card) bool {
        return std.mem.eql(u8, card.kind, "epic");
    }

    /// Whether it is an epic that has a bar in `bars`.
    pub fn barred(card: *const Card, bars: []const Goal) bool {
        if (!card.isEpic()) return false;
        for (bars) |bar| if (bar.epic == card.id) return true;
        return false;
    }

    /// Landed, and its build not yet installed: what only the new build can show waits.
    pub fn installing(card: *const Card) bool {
        return std.mem.eql(u8, card.stage orelse "", "installing");
    }

    /// Its answered asks babylon would reopen, newest first, in `out`.
    pub fn reopenables(card: *const Card, out: *[3]Answered) []Answered {
        var n: usize = 0;
        for (card.answered_asks) |a| {
            if (a.refusal() != null or n == out.len) continue;
            out[n] = a;
            n += 1;
        }
        return out[0..n];
    }

    /// The pane holding it, as `%12`: the one that claimed it, else the one it was handed to.
    pub fn heldBy(card: *const Card) ?[]const u8 {
        return card.claimed_by orelse card.handed_to;
    }

    /// What a row shows: its short name, else its title.
    pub fn name(card: Card) []const u8 {
        return card.short orelse card.title;
    }

    /// Whether its number, title or repo holds `query`, letter case aside; a leading `#` is the
    /// number's. Everything holds an empty query.
    pub fn finds(card: *const Card, query: []const u8) bool {
        return holds(query, card.id, card.title, card.repo orelse "");
    }

    /// What changed for the human, when the builder wrote a try sheet with one.
    pub fn changed(card: *const Card) ?[]const u8 {
        const sheet = card.@"try" orelse return null;
        return if (sheet.changed.len > 0) sheet.changed else null;
    }

    /// The id of the pane holding it, if one does.
    pub fn holder(card: *const Card) ?u32 {
        const pane = card.heldBy() orelse return null;
        if (pane.len < 2 or pane[0] != '%') return null;
        return std.fmt.parseInt(u32, pane[1..], 10) catch null;
    }

    /// When it was claimed, in seconds since the epoch, if babylon says when.
    pub fn claimedAt(card: *const Card) ?i64 {
        return epochOf(card.claimed_at);
    }
};

/// One of babylon's times, as `2026-11-21T23:20:05Z`, in seconds since the epoch.
pub fn epochOf(given: ?[]const u8) ?i64 {
    const at = given orelse return null;
    if (at.len < 19) return null;
    const int = std.fmt.parseInt;
    const year = int(i64, at[0..4], 10) catch return null;
    const month = int(i64, at[5..7], 10) catch return null;
    const day = int(i64, at[8..10], 10) catch return null;
    const hour = int(i64, at[11..13], 10) catch return null;
    const minute = int(i64, at[14..16], 10) catch return null;
    const second = int(i64, at[17..19], 10) catch return null;
    // days from the civil date, the year counted from March so a leap day ends it
    const y = if (month <= 2) year - 1 else year;
    const era = @divFloor(y, 400);
    const of_era = y - era * 400;
    const of_year = @divFloor(153 * (if (month > 2) month - 3 else month + 9) + 2, 5) + day - 1;
    const days = era * 146097 + of_era * 365 + @divFloor(of_era, 4) - @divFloor(of_era, 100) + of_year - 719468;
    return days * 86400 + hour * 3600 + minute * 60 + second;
}

/// The slots auto has free with nothing in next to start, and why.
pub const Idle = struct { slots: u32, why: []const u8 = "" };

/// babylon's auto mode: while on, it starts a Claude on each free todo card until `cap` are working.
/// `repo_caps` is each repo's own cap, 0 for one paused.
pub const Auto = struct {
    pub const Tools = struct { working: u32 = 0, cap: u32 = 0 };
    on: bool = false,
    cap: u32 = 0,
    working: u32 = 0,
    tools: ?Tools = null,
    idle: ?Idle = null,
    repo_caps: std.json.ArrayHashMap(u32) = .{},
    drain: Drain = .{},
    /// The stop line: auto starts only the items of next up to and with `ticket`, `to_go` of them.
    stop_after: ?StopAfter = null,

    pub const StopAfter = struct { ticket: u32, to_go: u32 = 0 };

    /// babylon starting nothing new until what is in flight has landed: `why` it does, how many
    /// are still `in_flight`, and `drained` once none is.
    pub const Drain = struct { on: bool = false, why: ?[]const u8 = null, in_flight: u32 = 0, drained: bool = false };
};

/// babylon's pause before a reboot: `tickets` are the ones whose sessions it told to stop, `left`
/// is what it still waits on, and `safe` is true once
/// nothing is.
pub const Pause = struct {
    on: bool = false,
    safe: bool = false,
    left: []const []const u8 = &.{},
    tickets: []const u32 = &.{},

    pub fn holds(p: Pause, id: u32) bool {
        return p.on and std.mem.indexOfScalar(u32, p.tickets, id) != null;
    }
};

/// What holds a ticket of next back, as babylon's auto says: `why` is the reason's name, `by` the
/// ticket, ask or cap it is by when it has one.
pub const Held = struct {
    why: []const u8 = "",
    by: ?u32 = null,
    /// What babylon says more of the reason: `held by #2468, #2483` for a repo cap.
    detail: []const u8 = "",

    /// The one word of the row: `after #1186`, `cap full`, `needs you`. An unknown reason is shown
    /// as babylon spells it.
    pub fn word(h: Held, buf: []u8) []const u8 {
        const eql = std.mem.eql;
        if (eql(u8, h.why, "blocked")) if (h.by) |n| return std.fmt.bufPrint(buf, "waits #{d}", .{n}) catch "waits";
        if ((eql(u8, h.why, "repo cap") and h.detail.len == 0) or eql(u8, h.why, "overlap")) if (h.by) |n| return std.fmt.bufPrint(buf, "after #{d}", .{n}) catch "after";
        const words = [_][2][]const u8{
            .{ "cap", "cap full" },
            .{ "project cap", "cap full" },
            .{ "off", "auto off" },
            .{ "project off", "manual" },
            .{ "project held", "held" },
            .{ "starting", "starting" },
            .{ "asked", "asked" },
            .{ "sent back", "needs you" },
            .{ "repo not ready", "no repo dir" },
            .{ "queued", "queued" },
            .{ "not todo", "not todo" },
        };
        const said = for (words) |pair| {
            if (eql(u8, h.why, pair[0])) break pair[1];
        } else h.why;
        if (h.detail.len > 0 and !eql(u8, h.why, "blocked")) return std.fmt.bufPrint(buf, "{s} \u{b7} {s}", .{ said, h.detail }) catch said;
        return said;
    }
};

/// A ticket in next, the plan's ordered list of what should start soon. `set_by` is who placed it:
/// `human` is a pin, which the orchestrator moves only with a proposal.
pub const Next = struct {
    ticket: u32,
    /// None for a ticket of no repo, as a planning ticket is.
    repo: ?[]const u8 = null,
    title: []const u8 = "",
    short: ?[]const u8 = null,
    why: []const u8 = "",
    set_by: []const u8 = "",
    waits_on: []Wait = &.{},
    /// Null when nothing holds it, or when babylon is too old to say.
    held: ?Held = null,
    actions: []NextAction = &.{},

    /// What a row shows: its short name, else its title.
    pub fn name(n: Next) []const u8 {
        return n.short orelse n.title;
    }

    pub fn pinned(n: Next) bool {
        return std.mem.eql(u8, n.set_by, "human");
    }
};

/// babylon's orchestrator: `running` while its session is there, `on` while babylon keeps it so.
pub const Orchestrator = struct {
    on: bool = true,
    running: bool = true,
    /// Why its last start failed, while it has.
    failed: ?[]const u8 = null,
    /// When it last did something, for each project it leads and for none.
    last_acted: []const struct { at: []const u8 = "", project: ?[]const u8 = null } = &.{},

    /// The second it last did anything at all.
    pub fn actedAt(o: Orchestrator) ?i64 {
        var newest: ?i64 = null;
        for (o.last_acted) |acted| if (epochOf(acted.at)) |at| {
            if (newest == null or at > newest.?) newest = at;
        };
        return newest;
    }
};

/// What one of the human's moves offers: `argv` runs it, or with none, `needs` says what the
/// human must give first (`words`, `pick`) or the surface must do itself (`surface`).
pub const Action = struct {
    /// babylon's pause row gives none; one missing must not lose the whole board.
    key: []const u8 = "",
    label: []const u8 = "",
    /// What pressing it does, in babylon's words.
    does: []const u8 = "",
    argv: ?[]const []const u8 = null,
    needs: ?[]const u8 = null,
};

/// One check of a to-try item, with the actions babylon gives it.
pub const TryStep = struct {
    n: u32,
    text: []const u8 = "",
    /// `look` for a check to be done by reading the landed change; then `range` is its git range.
    kind: []const u8 = "",
    range: []const u8 = "",
    /// A repo path or link the check asks to be read.
    doc: ?[]const u8 = null,
    result: ?[]const u8 = null,
    actions: []Action = &.{},
};

/// One question of an interview, as babylon gives it: its options and the number (from 1) of the one recommended.
pub const Question = struct {
    question: []const u8 = "",
    options: []const []const u8 = &.{},
    recommend: ?u32 = null,
    /// What could go wrong with the recommended option, babylon's first line, or none.
    risks: ?[]const u8 = null,
};

/// One thing that is the human's move, as babylon words it: its first row and its actions.
pub const Need = struct {
    id: []const u8,
    kind: []const u8 = "",
    ticket: ?u32 = null,
    repo: []const u8 = "",
    text: []const u8 = "",
    /// What the item is and why it waits on the human, in babylon's words.
    about: []const u8 = "",
    /// Of a held or to-try item: the reviewer's one line to the human, empty when there is none.
    advice: []const u8 = "",
    /// Of a decision: the option its session recommends, by its number from 1, which is its action's key.
    recommend: ?u32 = null,
    /// Of a decision or a proposal: what could go wrong, in its session's words.
    risks: ?[]const u8 = null,
    /// The file or link of the ask the row is of, a look's or a decision's.
    doc: ?[]const u8 = null,
    /// Of a `try` item: what the machine did, since when it waits, and its checks.
    machine: []const u8 = "",
    since: ?[]const u8 = null,
    steps: []TryStep = &.{},
    actions: []Action = &.{},
    /// Of an interview: its questions with their options, one to a line.
    questions: []const u8 = "",
    /// Of an interview: the same questions as data, for answering them one by one.
    question_list: []Question = &.{},
    /// The orchestrator points at it (an `item` suggestion).
    orch: bool = false,
    /// Babylon says it is only status: arena draws it on the head, not in Your move.
    status: bool = false,

    /// Whether `action` is the option the item's session recommends.
    pub fn recommends(need: Need, action: Action) bool {
        const n = need.recommend orelse return false;
        return n == (std.fmt.parseInt(u32, action.key, 10) catch return false);
    }

    /// The item's text without the mark babylon leads it with: the row draws its own.
    pub fn said(need: Need) []const u8 {
        for ([_][]const u8{ "✗ ", "▲ " }) |mark| if (std.mem.startsWith(u8, need.text, mark)) return need.text[mark.len..];
        return need.text;
    }
};

/// A repo's main against its origin.
pub const RepoState = struct { repo: []const u8, ahead: u32 = 0, behind: u32 = 0 };

/// One line of the orchestrator's: `text` for a line to say to it, `item` for a `needs_you` item it
/// points at, which carries that item's own `ticket` and `text`.
pub const Suggestion = struct {
    id: []const u8 = "",
    kind: []const u8 = "",
    text: []const u8 = "",
    ticket: ?u32 = null,
};

/// A move the orchestrator proposes, waiting on the human's go or no.
pub const Proposal = struct {
    id: u32,
    ticket_id: ?u32 = null,
    why: []const u8 = "",
};

/// What a ticket in next, or a goal's step, waits on: another ticket, or its repo's lane until a
/// ticket lands.
pub const Wait = struct {
    ticket: ?u32 = null,
    lane: ?[]const u8 = null,
    until: ?u32 = null,

    /// The first wait that names a ticket or a landing to wait for; a lane with no `until` is nothing.
    pub fn first(on: []const Wait) ?Wait {
        for (on) |wait| if (wait.ticket != null or wait.until != null) return wait;
        return null;
    }
};

/// Whom a ticket is waiting on: another ticket, or words, since when. Babylon sets it on a ticket
/// card and a `plan.now` row that is parked on purpose, which is not stalled.
pub const WaitingOn = struct {
    ticket: ?u32 = null,
    @"for": ?[]const u8 = null,
    since: ?[]const u8 = null,

    /// `◷ waiting on #829`, or `◷ waiting for <words>`, in `buf`.
    pub fn say(wait: WaitingOn, buf: []u8) []const u8 {
        if (wait.ticket) |id| return std.fmt.bufPrint(buf, "◷ waiting on #{d}", .{id}) catch "◷ waiting";
        if (wait.@"for") |words| return std.fmt.bufPrint(buf, "◷ waiting for {s}", .{words}) catch "◷ waiting";
        return "◷ waiting";
    }
};

/// What the Claude on a ticket is at, as babylon read it from the session.
pub const Doing = struct {
    state: []const u8 = "",
    /// The tool it is in, when it is in one.
    doing: ?[]const u8 = null,
    /// The last thing it said.
    said: ?[]const u8 = null,
};

/// One ticket in `plan.now`: building under a Claude's pane, or in the pipeline at a stage.
pub const NowItem = struct {
    session: ?Doing = null,
    ticket: u32,
    /// None for a ticket of no repo, as a planning ticket is.
    repo: ?[]const u8 = null,
    title: []const u8 = "",
    short: ?[]const u8 = null,
    state: []const u8 = "",
    stage: ?[]const u8 = null,
    since: ?[]const u8 = null,
    pane: ?[]const u8 = null,
    place: ?u32 = null,
    /// Why nothing is moving it (`idle 9m`, `no Claude`), when nothing is.
    stalled: ?[]const u8 = null,
    waiting_on: ?WaitingOn = null,
    /// Set here, not by babylon: its pause told this ticket's session to stop.
    paused: bool = false,

    /// Whether it has landed and waits on its install.
    pub fn installing(item: NowItem) bool {
        return std.mem.eql(u8, item.stage orelse "", "installing");
    }

    /// What a row shows: its short name, else its title.
    pub fn name(item: NowItem) []const u8 {
        return item.short orelse item.title;
    }

    /// The id of the pane working it, if babylon names one.
    pub fn holder(item: *const NowItem) ?u32 {
        const pane = item.pane orelse return null;
        if (pane.len < 2 or pane[0] != '%') return null;
        return std.fmt.parseInt(u32, pane[1..], 10) catch null;
    }
};

pub const NextAction = struct {
    label: []const u8 = "",
    argv: []const []const u8 = &.{},
};

pub const Step = struct {
    ticket: u32,
    short: ?[]const u8 = null,
    state: []const u8 = "",
    waits_on: []Wait = &.{},
};

pub const Goal = struct {
    epic: u32,
    title: []const u8 = "",
    short: ?[]const u8 = null,
    doc: ?[]const u8 = null,
    landed: u32 = 0,
    total: u32 = 0,
    steps: []Step = &.{},
    /// The goal it is a child of, null at the top; `children` are its own child goals, `repo` the
    /// leaf's repo. `steps`, `landed` and `total` are the whole subtree's.
    goal: ?u32 = null,
    children: []u32 = &.{},
    repo: ?[]const u8 = null,
    /// Who builds the stack (`team`, `one_session`, `auto`, `per_step`), null when the goal is not one;
    /// how it lands is `land`.
    stack: ?[]const u8 = null,
    /// `together` or `each` when the goal is a stack: whether its steps land as one train or one by one.
    land: ?[]const u8 = null,
    /// Open steps, none of them in next or moving.
    paused: bool = false,
    /// The first paragraph of the epic's body, on one line: why the goal is there.
    body: []const u8 = "",
    /// When work on it began, in the same form as a card's `claimed_at`.
    started_at: ?[]const u8 = null,

    /// What a row shows: its short name, else its title.
    pub fn name(goal: Goal) []const u8 {
        return goal.short orelse goal.title;
    }
};

/// The label babylon puts on a step it filed on top of a stack after a failed ride.
pub const stack_fix_label = "stack-fix";

/// Whether `card` is a fix step of its stack.
pub fn isFixStep(card: *const Card) bool {
    for (card.labels) |label| if (std.mem.eql(u8, label, stack_fix_label)) return true;
    return false;
}

/// How far a stack has got: its steps still open, of those how many are being built and how many
/// are submitted, and those landed.
pub const StackCount = struct { open: usize = 0, building: usize = 0, submitted: usize = 0, landed: usize = 0 };

/// The place in `given.goals` of the stack `card` is a step of: its epic, when that epic is a stack.
pub fn stackOf(given: *const Plan, card: *const Card) ?usize {
    const epic = card.epic_id orelse return null;
    for (given.goals, 0..) |goal, i| if (goal.epic == epic and goal.stack != null) return i;
    return null;
}

/// The counts of the stack `goal`, one per step in its order; a fix step is one more open step.
pub fn stackCount(given: *const Plan, goal: Goal) StackCount {
    var count: StackCount = .{};
    for (goal.steps) |step| {
        const now = for (given.now) |item| {
            if (item.ticket == step.ticket) break item;
        } else null;
        if (now) |item| {
            const built = std.mem.eql(u8, item.state, "building");
            count.open += 1;
            count.building += @intFromBool(built);
            count.submitted += @intFromBool(!built);
        } else if (std.mem.eql(u8, step.state, "landed") or std.mem.eql(u8, step.state, "to_try")) {
            count.landed += 1;
        } else for (given.next) |item| {
            if (item.ticket == step.ticket) {
                count.open += 1;
                break;
            }
        }
    }
    return count;
}

/// What a stack row says of its state: `building k/n` while a step is still being built,
/// `landing k/n` once none is and k of its n open steps are submitted, `landed n/n` once all have.
pub fn stackWord(buf: []u8, count: StackCount) []const u8 {
    const word, const k, const n = if (count.open == 0 and count.landed > 0)
        .{ "landed", count.landed, count.landed }
    else if (count.building == 0 and count.submitted > 0)
        .{ "landing", count.submitted, count.open }
    else
        .{ "building", count.submitted, count.open };
    return std.fmt.bufPrint(buf, "{s} {d}/{d}", .{ word, k, n }) catch word;
}

/// A question the planning Claude put to the human, and their answer once given.
pub const IdeaAsk = struct {
    id: u32 = 0,
    question: []const u8 = "",
    answer: ?[]const u8 = null,
};

/// An epic that is not yet a goal: kept as `idea`, with a Claude on it as `planning`, or its
/// steps drafted and awaiting the human's look as `draft`.
pub const Idea = struct {
    epic: u32,
    title: []const u8 = "",
    short: ?[]const u8 = null,
    body: []const u8 = "",
    state: []const u8 = "idea",
    plan_ticket: ?u32 = null,
    pane: ?[]const u8 = null,
    asks: u32 = 0,
    ask_list: []IdeaAsk = &.{},
    steps: u32 = 0,
    since: ?[]const u8 = null,

    /// What a row shows: its short name, else its title.
    pub fn name(idea: Idea) []const u8 {
        return idea.short orelse idea.title;
    }

    /// The id of the pane planning it, if babylon names one.
    pub fn holder(idea: *const Idea) ?u32 {
        const pane = idea.pane orelse return null;
        if (pane.len < 2 or pane[0] != '%') return null;
        return std.fmt.parseInt(u32, pane[1..], 10) catch null;
    }
};

/// The hours a landings sparkline shows: the newest of the seven babylon sends, the hour so far last.
pub const landed_hours = 6;

pub const LandedToday = struct {
    count: u32 = 0,
    newest: []u32 = &.{},
    /// Every ticket that landed today, newest first.
    all: []LandedOne = &.{},
};

/// One ticket that landed today: `live` when nothing is left for the human to install or restart.
pub const LandedOne = struct {
    ticket: u32,
    short: []const u8 = "",
    repo: ?[]const u8 = null,
    epic: ?u32 = null,
    started_at: ?[]const u8 = null,
    at: ?[]const u8 = null,
    live: bool = false,
};

/// A thing that landed, as Made lists it: its ticket's short name, what changed in plain words
/// when babylon has them, and the human's verdict on it: `works`, `not_right`, else `untried`.
/// A picture or a note kept for a landed ticket: `line` says what it shows.
pub const Evidence = struct {
    path: []const u8 = "",
    kind: []const u8 = "",
    line: []const u8 = "",
};

pub const Made = struct {
    ticket: u32,
    evidence: []Evidence = &.{},
    short: []const u8 = "",
    repo: ?[]const u8 = null,
    at: ?[]const u8 = null,
    changed: ?[]const u8 = null,
    verdict: []const u8 = "untried",
    live: bool = false,
    /// What it still takes to be live: a restart, a switch.
    needs: [][]const u8 = &.{},
};

/// A landed step as `plan.made_by_goal` carries it.
pub const MadeStep = struct {
    ticket: u32,
    evidence: []Evidence = &.{},
    short: []const u8 = "",
    repo: ?[]const u8 = null,
    verdict: []const u8 = "not_tried",
    landed_at: ?[]const u8 = null,
    installed: bool = false,
    changed: []const u8 = "",
};

/// A goal with what of it has landed, newest first.
pub const MadeGoal = struct {
    id: u32,
    title: []const u8 = "",
    total: u32 = 0,
    done: u32 = 0,
    steps: []MadeStep = &.{},

    /// How many of its landed steps the human has not judged.
    pub fn toTry(goal: MadeGoal) usize {
        var n: usize = 0;
        for (goal.steps) |step| n += @intFromBool(tabs.verdictOf(step.verdict) == .to_try);
        return n;
    }
};

/// A project's landed work: its goals, and what landed in no goal.
pub const MadeProject = struct {
    project: []const u8 = "",
    goals: []MadeGoal = &.{},
    alone: []MadeStep = &.{},
};

pub const Unplaced = struct {
    ticket: u32,
    kind: []const u8 = "ticket",
    short: ?[]const u8 = null,
    title: []const u8 = "",
};

pub const NotPlanned = struct {
    count: u32 = 0,
    follow_ups: u32 = 0,
    by_repo: std.json.ArrayHashMap(u32) = .{},
};

/// One thing in a lane: a ticket or a stack, with the role babylon gives it (`build`, `prepare`,
/// `fix`, `waiting`, `held`, `reviewed`, `landed`) and why, the tickets of other lanes it waits on,
/// and the items of other lanes it shares files with that no link orders.
pub const LaneItem = struct {
    ticket: u32,
    /// `ticket` or `stack`.
    kind: []const u8 = "ticket",
    repo: []const u8 = "",
    short: ?[]const u8 = null,
    title: []const u8 = "",
    status: []const u8 = "",
    stage: ?[]const u8 = null,
    /// Which step of the stack runs, `2 of 5`; null for a lone ticket.
    step: ?[]const u8 = null,
    role: []const u8 = "",
    why: []const u8 = "",
    try_first: bool = false,
    set_by: ?[]const u8 = null,
    waits_on: []LaneWait = &.{},
    seams: []LaneSeam = &.{},
    files_unknown: bool = false,

    pub const LaneWait = struct { ticket: u32, goal: u32 };
    pub const LaneSeam = struct { ticket: u32, goal: u32, files: []const []const u8 = &.{} };

    /// What a row shows: its short name, else its title.
    pub fn name(item: LaneItem) []const u8 {
        return item.short orelse item.title;
    }
};

/// A top goal as a lane: its items in the order they go, and the fix items apart. Arena changes a
/// lane only through babylon: `babylon goal order G --at K`, `goal put N --in G --fix`,
/// `goal move N --at K`, `goal try-first N on`, `goal stop G --after N`, and `babylon project flow`
/// for the project's flow.
pub const Lane = struct {
    goal: u32,
    short: ?[]const u8 = null,
    title: []const u8 = "",
    place: ?u32 = null,
    /// Whether this is the lane of fixes, which babylon sends first.
    fixes: bool = false,
    stop_after: ?u32 = null,
    landed: u32 = 0,
    total: u32 = 0,
    items: []LaneItem = &.{},
    fix: []LaneItem = &.{},

    /// What a row shows: its short name, else its title.
    pub fn name(lane: Lane) []const u8 {
        return lane.short orelse lane.title;
    }

    /// Whether `ticket` is one of its items, fix items included.
    pub fn holds(lane: Lane, ticket: u32) bool {
        for (lane.items) |item| if (item.ticket == ticket) return true;
        for (lane.fix) |item| if (item.ticket == ticket) return true;
        return false;
    }
};

/// What babylon says the plan is: what is running, what comes next and why, how far each goal
/// has got, what landed and what is not planned, each in the order to draw it.
pub const Plan = struct {
    /// The epic the human picked to drive towards.
    driving: ?u32 = null,
    /// Every epic driven, in driving order; `driving` is its first.
    driven: []u32 = &.{},
    now: []NowItem = &.{},
    next: []Next = &.{},
    goals: []Goal = &.{},
    /// Each lane of the projects on lanes, the fixes lane first, then the top goals in lane order.
    lanes: []Lane = &.{},
    /// The todo tickets and stacks of the projects on lanes that no lane holds, by repo.
    unplaced: std.json.ArrayHashMap([]Unplaced) = .{},
    ideas: []Idea = &.{},
    landed_today: LandedToday = .{},
    /// How many of today's landed tickets are installed.
    installed_today: u32 = 0,
    made: []Made = &.{},
    made_by_goal: []MadeProject = &.{},
    not_planned: NotPlanned = .{},

    /// Whether `ticket` has landed and waits on its install.
    pub fn installing(p: *const Plan, ticket: u32) bool {
        for (p.now) |item| if (item.ticket == ticket and item.installing()) return true;
        return false;
    }

    /// The goal `id` among what was made.
    pub fn madeGoal(p: *const Plan, id: u32) ?*const MadeGoal {
        for (p.made_by_goal) |project| for (project.goals) |*goal| if (goal.id == id) return goal;
        return null;
    }

    /// The landed thing of `ticket`: from `made`, else as a goal's step or one in no goal
    /// carries it; either way with what changed in words when babylon has them.
    pub fn madeOf(p: *const Plan, ticket: u32) ?Made {
        for (p.made) |thing| if (thing.ticket == ticket) return thing;
        for (p.made_by_goal) |project| {
            for (project.goals) |goal| for (goal.steps) |step| if (step.ticket == ticket) return fromStep(step);
            for (project.alone) |step| if (step.ticket == ticket) return fromStep(step);
        }
        return null;
    }

    fn fromStep(step: MadeStep) Made {
        return .{ .ticket = step.ticket, .evidence = step.evidence, .short = step.short, .repo = step.repo, .at = step.landed_at, .changed = if (step.changed.len > 0) step.changed else null, .verdict = step.verdict, .live = step.installed };
    }
};

/// A project's setting babylon says the value of, and the layer it came from (`project`, `global`
/// or `default`).
pub const Setting = struct {
    value: std.json.Value = .null,
    source: []const u8 = "",

    pub fn on(s: Setting) bool {
        return s.value == .bool and s.value.bool;
    }
};

/// The goal a project is driving: its epic's title and how far it has got.
pub const ProjectGoal = struct { id: u32, title: []const u8 = "", total: u32 = 0, landed: u32 = 0 };

/// A file a Swarm or Solo project has made: its path and folder from the project's home (the
/// folder empty at the top), the title babylon read from it, and when it changed.
pub const MadeFile = struct {
    path: []const u8,
    title: []const u8 = "",
    folder: []const u8 = "",
    changed_at: ?[]const u8 = null,
};

/// A session a Swarm or Solo project keeps, as babylon's board carries it: `state` is the
/// session's own (working, waiting, asking, …) or `stopped`, `pane` its tmux pane (`%12`) or empty.
pub const KeptSession = struct {
    id: []const u8,
    name: []const u8 = "",
    group: []const u8 = "",
    pinned: bool = false,
    state: []const u8 = "",
    pane: []const u8 = "",
    cwd: []const u8 = "",
    last_at: ?[]const u8 = null,
    goal: []const u8 = "",
    next: []const u8 = "",
};

/// A made project: a named set of repos, the goal it drives, and its auto and hold.
pub const Project = struct {
    name: []const u8,
    /// `tickets`, `swarm` or `solo`.
    type: []const u8 = "tickets",
    made: []const MadeFile = &.{},
    sessions: []const KeptSession = &.{},
    sessions_archived: u32 = 0,
    /// The project that is this computer itself: it leads every list of projects.
    computer: bool = false,
    home: ?[]const u8 = null,
    repos: []const []const u8 = &.{},
    /// How the project's work is ordered: `next` (the plan's next list) or `lanes`.
    flow: []const u8 = "next",
    driving: ?u32 = null,
    goal: ?ProjectGoal = null,
    settings: ?Settings = null,
    /// Each repo's own cap and model with where each came from, when babylon says.
    repo_settings: ?std.json.ArrayHashMap(RepoSettings) = null,

    pub const RepoSettings = struct { cap: ?Setting = null, model: ?Setting = null };

    pub const Settings = struct { auto: ?Setting = null, hold: ?Setting = null, cap: ?Setting = null, model: ?Setting = null, lead: ?Setting = null };

    /// Whether the project's work runs in lanes.
    pub fn inLanes(project: Project) bool {
        return std.mem.eql(u8, project.flow, "lanes");
    }

    /// Whether the project is a Swarm or a Solo one, which has its own view in place of the plan's tabs.
    pub fn kept(project: Project) bool {
        return std.mem.eql(u8, project.type, "swarm") or std.mem.eql(u8, project.type, "solo");
    }

    /// Whether the orchestrator decides for this project what it would ask the human.
    pub fn leads(project: Project) bool {
        const set = project.settings orelse return false;
        return if (set.lead) |s| s.on() else false;
    }

    /// `◐ auto`, `○ manual` or `‖ held`, as babylon's settings say; `fallback_auto` stands for an
    /// auto it does not say.
    pub fn autoWord(project: Project, fallback_auto: bool) []const u8 {
        const set = project.settings;
        if (set) |s| if (s.hold) |hold| if (hold.on()) return "‖ held";
        const auto = if (set) |s| if (s.auto) |a| a.on() else fallback_auto else fallback_auto;
        return if (auto) "◐ auto" else "○ manual";
    }
};

/// The newest major version of the board's shape this arena reads; a board above it is kept from.
/// Version 2 only swaps `settings.load` for `settings.memory`, which arena reads as any setting.
/// Version 3 only drops `settings.gates` and `gate_limit`; arena reads neither as a struct field.
/// Version 4 only empties a card's `comments` and trims a run stage to four fields; arena reads
/// neither the list nor the dropped fields.
pub const version = 4;

/// One check on a stack's PR: `step` null is the whole stack's, as the whole-stack review is.
const PrCheck = struct {
    name: []const u8 = "",
    step: ?u32 = null,
    status: []const u8 = "",
};

/// A stack's PR, as babylon's `prs` sends it: what arena reads of the whole-stack review.
const Pr = struct {
    epic_id: ?u32 = null,
    state: []const u8 = "",
    checks: []PrCheck = &.{},
};

/// Where a stack's whole-stack ("ride") review stands.
pub const RideState = enum { waiting, reviewing, changes, approved };

const File = struct {
    v: u32 = 1,
    prs: []Pr = &.{},
    tickets: []Card,
    projects: []Project = &.{},
    backlog: []Card = &.{},
    auto: ?Auto = null,
    hold: bool = false,
    pause: Pause = .{},
    settings: ?std.json.ArrayHashMap(Setting) = null,
    quarantined: []Quarantined = &.{},
    orchestrator: ?Orchestrator = null,
    proposals: []Proposal = &.{},
    needs_you: []Need = &.{},
    decided_for: []Decided = &.{},
    release: ?Release = null,
    machine: ?Machine = null,
    landed_hourly: ?std.json.ArrayHashMap([]u32) = null,
    suggestions: []Suggestion = &.{},
    pulse: []PulseEvent = &.{},
    events: []Event = &.{},
    plan: ?Plan = null,
};

/// One ask the orchestrator answered as lead on the human's word, for them to overrule: `text` is
/// its one line, `ticket` the ticket it was about.
pub const Decided = struct {
    ask: u32 = 0,
    ticket: u32 = 0,
    text: []const u8 = "",
    reopen: std.json.Value = .{ .bool = true },

    /// Why babylon refuses to reopen it, or null where it would.
    pub fn refusal(d: Decided) ?[]const u8 {
        return (Answered{ .id = d.ask, .reopen = d.reopen }).refusal();
    }
};

/// The release being landed, which the landing queue's title names.
pub const Release = struct {
    name: []const u8 = "",
    tried: u32 = 0,
    to_try: u32 = 0,
    in_line: u32 = 0,
    building: u32 = 0,
    to_do: u32 = 0,
    total: u32 = 0,
    done: bool = false,

    pub fn landed(rel: Release) u32 {
        return rel.tried + rel.to_try;
    }

    /// `31/44  70%`: what landed of all, and its share.
    pub fn progress(rel: Release, buf: []u8) []const u8 {
        if (rel.total == 0) return "";
        return std.fmt.bufPrint(buf, "{d}/{d}  {d}%", .{ rel.landed(), rel.total, rel.landed() * 100 / rel.total }) catch "";
    }
};

test "a release's progress is what landed of all, with its share, and says nothing for an empty one" {
    var buf: [32]u8 = undefined;
    const rel: Release = .{ .name = "R7", .tried = 27, .to_try = 4, .in_line = 7, .building = 6, .total = 44 };
    try std.testing.expectEqualStrings("31/44  70%", rel.progress(&buf));
    try std.testing.expectEqualStrings("", (Release{}).progress(&buf));
}

/// This computer, sent only while a project is it: the package's heat in °C, the job slots
/// (`allowed` of `of`, and what cut them), and each repo's unit with the build it runs.
pub const Machine = struct {
    temp: ?u32 = null,
    slots: Slots = .{},
    /// job-slot's 1-minute load and the target it admits work under, and the runs waiting on it.
    load: ?u32 = null,
    target: ?u32 = null,
    waiting: ?u32 = null,
    units: []Unit = &.{},

    pub const Slots = struct { allowed: ?u32 = null, of: ?u32 = null, cut_for: ?[]const u8 = null };

    /// A repo's systemd user unit; `unit` none for a repo whose install restarts itself. `build`
    /// is what its last good install holds and `main` its main's head.
    pub const Unit = struct {
        repo: []const u8 = "",
        unit: ?[]const u8 = null,
        active: ?[]const u8 = null,
        since: ?i64 = null,
        build: ?[]const u8 = null,
        main: ?[]const u8 = null,
        failed: bool = false,

        /// Whether it runs a build other than main's; unknown is not old.
        pub fn old(u: Unit) bool {
            const build = u.build orelse return false;
            const main = u.main orelse return false;
            return !std.mem.eql(u8, build, main);
        }
    };

    /// Whether the slots are fewer than the pool.
    pub fn cut(m: Machine) bool {
        return m.slots.cut_for != null;
    }
};

/// The tests babylon holds out of its gate in one repo: `text` says how many and which, as one line.
pub const Quarantined = struct { repo: []const u8 = "", text: []const u8 = "" };

/// One write an orchestrator made: when (`at`, `YYYY-MM-DDTHH:MM:SSZ`), what it was about, babylon's
/// words for it and the orchestrator's own `why`. `project` is nil for the machine-wide one.
/// What just happened on the machine, as babylon's board lists it: a landing, a gate that failed
/// or passed, an install, or a move the orchestrator told.
pub const Event = struct {
    at: []const u8 = "",
    ticket: ?u32 = null,
    kind: []const u8 = "",
    text: []const u8 = "",
};

pub const PulseEvent = struct {
    at: []const u8 = "",
    ticket: ?u32 = null,
    why: []const u8 = "",
    project: ?[]const u8 = null,
    what: []const u8 = "",

    /// Seconds since the epoch of `at`, 0 when it is not read.
    pub fn epoch(e: PulseEvent) i64 {
        if (e.at.len < 19) return 0;
        const num = struct {
            fn of(s: []const u8) ?i64 {
                return std.fmt.parseInt(i64, s, 10) catch null;
            }
        }.of;
        const y = num(e.at[0..4]) orelse return 0;
        const mo = num(e.at[5..7]) orelse return 0;
        const d = num(e.at[8..10]) orelse return 0;
        const h = num(e.at[11..13]) orelse return 0;
        const mi = num(e.at[14..16]) orelse return 0;
        const s = num(e.at[17..19]) orelse return 0;
        // days from civil (Howard Hinnant)
        const yy = if (mo <= 2) y - 1 else y;
        const era = @divFloor(yy, 400);
        const yoe = yy - era * 400;
        const doy = @divFloor(153 * (if (mo > 2) mo - 3 else mo + 9) + 2, 5) + d - 1;
        const doe = yoe * 365 + @divFloor(yoe, 4) - @divFloor(yoe, 100) + doy;
        const days = era * 146097 + doe - 719468;
        return days * 86400 + h * 3600 + mi * 60 + s;
    }
};

pub const Board = struct {
    parsed: std.json.Parsed(File),
    /// Babylon's own needs_you while `parsed` holds it with arena's own after it, and the arena
    /// those are copied into.
    given: ?[]Need = null,
    own: ?std.heap.ArenaAllocator = null,
    /// Found once at parse, since a frame asks for them on every line it draws.
    names: []const []const u8 = &.{},
    lane_names: []const []const u8 = &.{},
    /// The `needs_you` items babylon marks `status`: its restart waiting on the gates running, and
    /// a repo's unpushed commits. Taken out of `needs_you` at parse, with its pause's row, which
    /// the head says.
    restart: ?[]const u8 = null,
    repo_states: []const RepoState = &.{},
    /// Babylon's number for the file's content, none when it sends none.
    rev: ?i64 = null,

    /// A JSON null is taken out, so the field it was in takes its default: babylon sending null
    /// for a text it meant empty must not lose the whole board.
    fn dropNulls(value: *std.json.Value) void {
        switch (value.*) {
            .object => |*obj| {
                var i = obj.count();
                while (i > 0) {
                    i -= 1;
                    if (obj.values()[i] == .null) obj.orderedRemoveAt(i) else dropNulls(&obj.values()[i]);
                }
            },
            .array => |*list| {
                var i = list.items.len;
                while (i > 0) {
                    i -= 1;
                    if (list.items[i] == .null) _ = list.orderedRemove(i) else dropNulls(&list.items[i]);
                }
            },
            else => {},
        }
    }

    pub fn parse(gpa: std.mem.Allocator, text: []const u8) !Board {
        var tree = try std.json.parseFromSlice(std.json.Value, gpa, text, .{});
        defer tree.deinit();
        dropNulls(&tree.value);
        const rev: ?i64 = if (tree.value == .object) switch (tree.value.object.get("rev") orelse .null) {
            .integer => |n| n,
            else => null,
        } else null;
        const clean = try std.json.Stringify.valueAlloc(gpa, tree.value, .{});
        defer gpa.free(clean);
        var parsed = try std.json.parseFromSlice(File, gpa, clean, .{ .ignore_unknown_fields = true, .allocate = .alloc_always });
        errdefer parsed.deinit();
        if (parsed.value.v > version) return error.BoardNewer;
        const arena = parsed.arena.allocator();
        dropUnsafeRepos(&parsed.value);
        for (parsed.value.tickets) |*card| {
            card.title = try cleanLine(arena, card.title);
            if (card.short) |short| card.short = try cleanLine(arena, short);
            card.session_note = try cleanLine(arena, card.session_note);
            if (card.held_outside_by) |name| card.held_outside_by = try cleanLine(arena, name);
            card.stage_note = try cleanText(arena, card.stage_note);
            for (card.answered_asks) |*a| {
                a.heading = try cleanLine(arena, a.heading);
                a.answer = try cleanLine(arena, a.answer);
            }
            for (card.decisions) |*d| {
                d.by = try cleanLine(arena, d.by);
                d.kind = try cleanLine(arena, d.kind);
                d.said = try cleanLine(arena, d.said);
                d.at = try cleanLine(arena, d.at);
            }
            if (card.landing) |*l| {
                l.sha = try cleanLine(arena, l.sha);
                if (l.install) |words| l.install = try cleanLine(arena, words);
                const fixes = try arena.alloc([]const u8, l.fixes.len);
                for (l.fixes, fixes) |fix, *slot| slot.* = try cleanLine(arena, fix);
                l.fixes = fixes;
                const ups = try arena.alloc(text_mod.Landing.FollowUp, l.follow_ups.len);
                for (l.follow_ups, ups) |up, *slot| slot.* = .{ .id = up.id, .title = try cleanLine(arena, up.title) };
                l.follow_ups = ups;
            }
            if (card.waiting_on) |*wait| if (wait.@"for") |words| {
                wait.@"for" = try cleanLine(arena, words);
            };
            for (card.checks) |*check| check.text = try cleanLine(arena, check.text);
            if (card.@"try") |*sheet| {
                sheet.changed = try cleanLine(arena, sheet.changed);
                sheet.right = try cleanLine(arena, sheet.right);
                sheet.wrong = try cleanLine(arena, sheet.wrong);
                const steps = try arena.alloc([]const u8, sheet.steps.len);
                for (sheet.steps, steps) |step, *slot| slot.* = try cleanLine(arena, step);
                sheet.steps = steps;
            }
            if (card.clash) |words| card.clash = try cleanLine(arena, words);
            for (card.overlaps) |*overlap| {
                const files = try arena.alloc([]const u8, overlap.files.len);
                for (overlap.files, files) |file, *slot| slot.* = try cleanLine(arena, file);
                overlap.files = files;
            }
        }
        var made: usize = 0;
        for (parsed.value.projects) |project| {
            if (project.repos.len == 0) continue;
            parsed.value.projects[made] = project;
            made += 1;
        }
        parsed.value.projects = parsed.value.projects[0..made];
        for (parsed.value.projects, 0..) |project, i| if (project.computer) {
            std.mem.rotate(Project, parsed.value.projects[0 .. i + 1], i);
            break;
        };
        if (parsed.value.plan) |*given| {
            for (given.lanes) |*lane| {
                lane.title = try cleanLine(arena, lane.title);
                if (lane.short) |short| lane.short = try cleanLine(arena, short);
                for ([_][]LaneItem{ lane.items, lane.fix }) |items| for (items) |*item| {
                    item.title = try cleanLine(arena, item.title);
                    if (item.short) |short| item.short = try cleanLine(arena, short);
                    item.why = try cleanLine(arena, item.why);
                };
            }
            for (given.unplaced.map.values()) |items| for (items) |*item| {
                item.title = try cleanLine(arena, item.title);
                if (item.short) |short| item.short = try cleanLine(arena, short);
            };
            const today = &given.landed_today;
            var kept_ids: usize = 0;
            for (today.newest) |id| {
                const card = for (parsed.value.tickets) |*card| {
                    if (card.id == id) break card;
                } else null;
                if (card) |c| if (c.landing == null and !std.mem.eql(u8, c.stage orelse "", "landed")) continue;
                today.newest[kept_ids] = id;
                kept_ids += 1;
            }
            // the same rule as `newest`: a ticket closed without a landing is not among today's landed
            var kept_all: usize = 0;
            for (today.all) |one| {
                const card = for (parsed.value.tickets) |*card| {
                    if (card.id == one.ticket) break card;
                } else null;
                if (card) |c| if (c.landing == null and !std.mem.eql(u8, c.stage orelse "", "landed")) continue;
                today.all[kept_all] = one;
                today.all[kept_all].short = try cleanLine(arena, one.short);
                kept_all += 1;
            }
            today.all = today.all[0..kept_all];
            today.count -|= @intCast(today.newest.len - kept_ids);
            today.newest = today.newest[0..kept_ids];
        }
        for (parsed.value.backlog) |*card| {
            card.title = try cleanLine(arena, card.title);
            if (card.short) |short| card.short = try cleanLine(arena, short);
        }
        for (parsed.value.needs_you) |*need| {
            // a to-try ticket is closed by answering its checks, or from its card
            if (std.mem.eql(u8, need.kind, "try")) need.actions = &.{};
            if (std.mem.eql(u8, need.kind, "ask")) if (std.mem.indexOfScalar(u8, need.text, '\n')) |nl| {
                need.questions = try cleanText(arena, need.text[nl + 1 ..]);
            };
            for (need.question_list) |*q| {
                q.question = try cleanLine(arena, q.question);
                const options = try arena.alloc([]const u8, q.options.len);
                for (q.options, options) |option, *slot| slot.* = try cleanLine(arena, option);
                q.options = options;
                if (q.risks) |risks| q.risks = try cleanLine(arena, risks);
            }
            if (std.mem.eql(u8, need.kind, "look") and (if (need.doc) |doc| doc.len == 0 else true)) try askedLook(arena, parsed.value.tickets, need);
            need.text = try cleanLine(arena, need.text);
            need.machine = try cleanLine(arena, need.machine);
            for (need.actions) |*action| action.label = try cleanLine(arena, action.label);
            for (need.steps) |*step| {
                step.text = try cleanLine(arena, step.text);
                for (step.actions) |*action| action.label = try cleanLine(arena, action.label);
            }
        }
        for (parsed.value.decided_for) |*done| done.text = try cleanLine(arena, done.text);
        if (parsed.value.release) |*rel| rel.name = try cleanLine(arena, rel.name);
        for (parsed.value.quarantined) |*held| held.text = try cleanLine(arena, held.text);
        var restart: ?[]const u8 = null;
        var states: std.ArrayList(RepoState) = .empty;
        var kept: usize = 0;
        const all = parsed.value.needs_you;
        for (all) |need| {
            if (!need.status) {
                all[kept] = need;
                kept += 1;
            } else if (std.mem.eql(u8, need.kind, "push")) {
                try states.append(arena, .{ .repo = need.repo, .ahead = countBefore(need.text, " unpushed") });
            } else if (std.mem.eql(u8, need.id, "restart-pending")) {
                restart = need.text;
            } else if (std.mem.eql(u8, need.id, "pause")) {} else {
                all[kept] = need;
                kept += 1;
            }
        }
        const told = parsed.value.pause;
        const live = all[0..kept];
        kept = 0;
        for (live) |need| {
            const held = if (need.ticket) |id| told.holds(id) else false;
            if (held and std.mem.eql(u8, need.kind, "stopped")) continue;
            all[kept] = need;
            kept += 1;
        }
        parsed.value.needs_you = all[0..kept];
        const left = try arena.alloc([]const u8, parsed.value.pause.left.len);
        for (parsed.value.pause.left, left) |words, *slot| slot.* = try cleanLine(arena, words);
        parsed.value.pause.left = left;
        try suggest(arena, &parsed.value);
        for (parsed.value.events) |*event| {
            event.kind = try cleanLine(arena, event.kind);
            event.text = try cleanLine(arena, event.text);
        }
        for (parsed.value.pulse) |*event| {
            event.why = try cleanLine(arena, event.why);
            event.what = try cleanLine(arena, event.what);
        }
        if (parsed.value.plan) |*given| {
            for (given.now) |*item| {
                item.title = try cleanLine(arena, item.title);
                if (item.short) |short| item.short = try cleanLine(arena, short);
                if (item.repo) |repo| item.repo = try cleanLine(arena, repo);
                if (item.stalled) |why| item.stalled = try cleanLine(arena, why);
                if (item.waiting_on) |*wait| if (wait.@"for") |words| {
                    wait.@"for" = try cleanLine(arena, words);
                };
                // babylon's row carries only the wait its session recorded: the card's has an open blocker too
                if (item.waiting_on == null and std.mem.eql(u8, item.state, "building")) for (parsed.value.tickets) |card| {
                    if (card.id == item.ticket) item.waiting_on = card.waiting_on;
                };
                item.paused = told.holds(item.ticket);
                if (item.waiting_on != null or item.paused) item.stalled = null;
            }
            for (given.next) |*item| {
                if (item.repo) |repo| item.repo = try cleanLine(arena, repo);
                item.title = try cleanLine(arena, item.title);
                if (item.short) |short| item.short = try cleanLine(arena, short);
                item.why = try cleanLine(arena, item.why);
            }
            for (given.goals) |*goal| {
                goal.title = try cleanLine(arena, goal.title);
                if (goal.short) |short| goal.short = try cleanLine(arena, short);
                // Cleaned first: it drops a CRLF body's \r, so its blank line is a "\n\n" too.
                const paragraph = std.mem.trim(u8, try cleanText(arena, goal.body), " \n");
                goal.body = try cleanLine(arena, paragraph[0 .. std.mem.indexOf(u8, paragraph, "\n\n") orelse paragraph.len]);
                for (goal.steps) |*step| if (step.short) |short| {
                    step.short = try cleanLine(arena, short);
                };
            }
            for (given.made_by_goal) |*project| {
                project.project = try cleanLine(arena, project.project);
                for (project.goals) |*goal| {
                    goal.title = try cleanLine(arena, goal.title);
                    for (goal.steps) |*step| {
                        step.short = try cleanLine(arena, step.short);
                        step.changed = try cleanLine(arena, step.changed);
                        if (step.repo) |repo| step.repo = try cleanLine(arena, repo);
                    }
                }
                for (project.alone) |*step| {
                    step.short = try cleanLine(arena, step.short);
                    step.changed = try cleanLine(arena, step.changed);
                    if (step.repo) |repo| step.repo = try cleanLine(arena, repo);
                }
            }
            for (given.made) |*thing| {
                thing.short = try cleanLine(arena, thing.short);
                if (thing.changed) |words| thing.changed = try cleanLine(arena, words);
                for (thing.needs) |*need| need.* = try cleanLine(arena, need.*);
                if (thing.repo) |repo| thing.repo = try cleanLine(arena, repo);
            }
            for (given.ideas) |*idea| {
                idea.title = try cleanLine(arena, idea.title);
                if (idea.short) |short| idea.short = try cleanLine(arena, short);
                idea.body = try cleanLine(arena, idea.body);
                for (idea.ask_list) |*ask| {
                    ask.question = try cleanLine(arena, ask.question);
                    if (ask.answer) |answer| ask.answer = try cleanLine(arena, answer);
                }
            }
        }
        for (parsed.value.proposals) |*proposal| {
            proposal.why = try cleanLine(arena, proposal.why);
            const id = proposal.ticket_id orelse continue;
            for ([_][]Card{ parsed.value.tickets, parsed.value.backlog }) |list| for (list) |*card| {
                if (card.id == id and card.proposal == null) card.proposal = proposal.*;
            };
        }
        var b: Board = .{ .parsed = parsed, .restart = restart, .repo_states = states.items, .rev = rev };
        b.names = try b.findRepos(arena);
        b.lane_names = try b.findLanes(arena);
        return b;
    }

    /// Whether `name` can stand as a repo name: repo names go into tmux and shell command lines,
    /// so only letters, digits, `.`, `_` and `-` pass.
    pub fn safeRepo(name: []const u8) bool {
        if (name.len == 0) return false;
        for (name) |c| if (!std.ascii.isAlphanumeric(c) and c != '.' and c != '_' and c != '-') return false;
        return true;
    }

    /// Clears every repo name of the board that `safeRepo` refuses: a card, item or need is left
    /// with no repo, a project without it.
    fn dropUnsafeRepos(file: *File) void {
        for (file.tickets) |*card| if (card.repo) |repo| if (!safeRepo(repo)) {
            card.repo = null;
        };
        for (file.backlog) |*card| if (card.repo) |repo| if (!safeRepo(repo)) {
            card.repo = null;
        };
        for (file.needs_you) |*need| if (need.repo.len > 0 and !safeRepo(need.repo)) {
            need.repo = "";
        };
        for (file.projects) |*project| {
            const names = @constCast(project.repos);
            var kept: usize = 0;
            for (names) |repo| if (safeRepo(repo)) {
                names[kept] = repo;
                kept += 1;
            };
            project.repos = names[0..kept];
        }
        if (file.plan) |*given| {
            for (given.now) |*item| if (item.repo) |repo| if (!safeRepo(repo)) {
                item.repo = null;
            };
            for (given.next) |*item| if (item.repo) |repo| if (!safeRepo(repo)) {
                item.repo = null;
            };
        }
    }

    /// The number that ends the words before `word` in `text`, 0 when there is none.
    fn countBefore(text: []const u8, word: []const u8) u32 {
        const at = std.mem.indexOf(u8, text, word) orelse return 0;
        var start = at;
        while (start > 0 and std.ascii.isDigit(text[start - 1])) start -= 1;
        return std.fmt.parseInt(u32, text[start..at], 10) catch 0;
    }

    /// The commits main is ahead of origin's, summed over the repos.
    pub fn unpushed(b: *const Board) u32 {
        var sum: u32 = 0;
        for (b.repo_states) |s| sum += s.ahead;
        return sum;
    }

    /// The repos babylon has quarantined tests in, each with its line; none when there are none.
    pub fn quarantined(b: *const Board) []const Quarantined {
        return b.parsed.value.quarantined;
    }

    /// What babylon says of `repo`'s main against its origin; level when it says nothing.
    pub fn repoState(b: *const Board, repo: []const u8) RepoState {
        for (b.repo_states) |s| if (std.mem.eql(u8, s.repo, repo)) return s;
        return .{ .repo = repo };
    }

    /// The tickets babylon's restart waits on, as `#12, #13`; empty when it says none.
    pub fn restartAfter(b: *const Board) []const u8 {
        const text = b.restart orelse return "";
        const from = (std.mem.indexOf(u8, text, "until ") orelse return "") + "until ".len;
        const to = std.mem.indexOfPos(u8, text, from, " finish") orelse return "";
        return text[from..to];
    }

    fn findRepos(b: *const Board, arena: std.mem.Allocator) ![]const []const u8 {
        var names: std.ArrayList([]const u8) = .empty;
        for (b.cards()) |card| {
            const repo = card.repo orelse continue;
            const seen = for (names.items) |had| {
                if (std.mem.eql(u8, had, repo)) break true;
            } else false;
            if (!seen) try names.append(arena, repo);
        }
        std.mem.sort([]const u8, names.items, {}, struct {
            fn before(_: void, a: []const u8, z: []const u8) bool {
                return std.mem.order(u8, a, z) == .lt;
            }
        }.before);
        return names.items;
    }

    /// How many of the last closed the recent strip shows.
    pub const recent_n = 5;

    fn findLanes(b: *const Board, arena: std.mem.Allocator) ![]const []const u8 {
        var found: std.ArrayList([]const u8) = .empty;
        var recent: [recent_n]*const Card = undefined;
        const shown = @min(b.column(.done, null, "", &recent), recent_n);
        for (b.names) |repo| {
            const live = for (b.cards()) |card| {
                const open = card.status == .todo or card.status == .doing or card.status == .review;
                if (open and std.mem.eql(u8, card.repo orelse "", repo)) break true;
            } else false;
            const closed = for (recent[0..shown]) |card| {
                if (std.mem.eql(u8, card.repo orelse "", repo)) break true;
            } else false;
            if (live or closed) try found.append(arena, repo);
        }
        for (b.cards()) |card| if (card.repo == null and card.status != .done) {
            try found.append(arena, "");
            break;
        };
        return found.items;
    }

    fn cleanText(arena: std.mem.Allocator, text: []const u8) ![]const u8 {
        if (text.len == 0) return text;
        var clean: std.ArrayList(u8) = .empty;
        try @import("text.zig").appendClean(&clean, arena, text);
        return clean.items;
    }

    /// A look with no doc names nothing to read: babylon's row ends "look at:" and its card says its
    /// session asks. Say the ask's question instead, and name no asker: the board does not send who asked.
    fn askedLook(arena: std.mem.Allocator, list: []const Card, need: *Need) !void {
        const id = need.id;
        if (!std.mem.startsWith(u8, id, "ask:")) return;
        const end = std.mem.indexOfScalarPos(u8, id, 4, ':') orelse id.len;
        const ask_id = std.fmt.parseInt(u32, id[4..end], 10) catch return;
        const card = for (list) |*card| {
            if (card.id == need.ticket orelse continue) break card;
        } else return;
        const ask = card.ask orelse return;
        if (ask.id != ask_id or ask.question.len == 0) return;
        const mark = std.mem.indexOf(u8, need.text, "look at:") orelse return;
        // babylon's row is "look at: <doc><reminded><passed>": keep what follows the empty doc.
        const tail = std.mem.trimStart(u8, need.text[mark + "look at:".len ..], " ");
        const sep: []const u8 = if (tail.len == 0 or tail[0] == '\n') "" else " ";
        need.text = try std.fmt.allocPrint(arena, "{s}asks: {s}{s}{s}", .{ need.text[0..mark], ask.question, sep, tail });
        need.about = "A question for you to answer before the ticket goes on: nothing is named to read.";
    }

    fn cleanLine(arena: std.mem.Allocator, text: []const u8) ![]const u8 {
        const clean = try cleanText(arena, text);
        std.mem.replaceScalar(u8, @constCast(clean), '\n', ' ');
        return clean;
    }

    /// Lifts the `needs_you` items the suggestions point at to the top, in the suggestions' order,
    /// marked. A suggestion of another kind, or pointing at an item that is gone, is dropped.
    fn suggest(arena: std.mem.Allocator, file: *File) !void {
        if (file.suggestions.len == 0) return;
        const out = try arena.alloc(Need, file.needs_you.len);
        const taken = try arena.alloc(bool, file.needs_you.len);
        @memset(taken, false);
        var n: usize = 0;
        for (file.suggestions) |s| {
            if (!std.mem.eql(u8, s.kind, "item")) continue;
            const text = try cleanLine(arena, s.text);
            for (file.needs_you, taken, 0..) |need, *gone, at| {
                if (gone.* or need.ticket != s.ticket or !std.mem.eql(u8, need.text, text)) continue;
                gone.* = true;
                out[n] = file.needs_you[at];
                out[n].orch = true;
                n += 1;
                break;
            }
        }
        for (file.needs_you, taken) |need, gone| if (!gone) {
            out[n] = need;
            n += 1;
        };
        file.needs_you = out[0..n];
    }

    pub fn deinit(b: *Board) void {
        if (b.own) |*own| own.deinit();
        b.parsed.deinit();
    }

    /// Puts `items`, copied, after babylon's own in Your move, in place of the ones put there before.
    pub fn setOwn(b: *Board, gpa: std.mem.Allocator, items: []const Need) !void {
        const given = b.given orelse b.parsed.value.needs_you;
        var own = if (b.own) |*old| old.* else std.heap.ArenaAllocator.init(gpa);
        errdefer own.deinit();
        _ = own.reset(.free_all);
        const out = try own.allocator().alloc(Need, given.len + items.len);
        @memcpy(out[0..given.len], given);
        for (items, out[given.len..]) |item, *slot| {
            slot.* = item;
            slot.id = try own.allocator().dupe(u8, item.id);
            slot.text = try own.allocator().dupe(u8, item.text);
            slot.repo = try own.allocator().dupe(u8, item.repo);
        }
        b.given = given;
        b.own = own;
        b.parsed.value.needs_you = out;
    }

    /// The other ticket now claimed by the pane that claimed `card`: its session has moved on to it.
    pub fn movedOn(b: *const Board, card: *const Card) ?*const Card {
        return b.movedOnFrom(card.claimed_by orelse return null, card.id);
    }

    /// The ticket, other than `except`, that pane `pane` (as `%12`) is working now.
    pub fn movedOnFrom(b: *const Board, pane: []const u8, except: u32) ?*const Card {
        for (b.parsed.value.tickets) |*other| {
            if (other.id != except and other.status == .doing and std.mem.eql(u8, other.claimed_by orelse continue, pane)) return other;
        }
        return null;
    }

    pub fn cards(b: *const Board) []const Card {
        if (builtin.is_test) passes += 1;
        return b.parsed.value.tickets;
    }

    /// What is the human's move, in the order babylon gives it.
    pub fn needsYou(b: *const Board) []const Need {
        return b.parsed.value.needs_you;
    }

    /// This computer's heat, slots and units; none when no project is the computer.
    pub fn machine(b: *const Board) ?Machine {
        return b.parsed.value.machine;
    }

    /// Landings an hour for the sparklines: the last `landed_hours` hours, oldest first, of
    /// `repo` or, with none, of all repos summed. Null while babylon's board has no
    /// `landed_hourly`; a repo it does not list landed nothing.
    pub fn landedHours(b: *const Board, repo: ?[]const u8) ?[landed_hours]u32 {
        const given = b.parsed.value.landed_hourly orelse return null;
        var out: [landed_hours]u32 = @splat(0);
        for (given.map.keys(), given.map.values()) |name, counts| {
            if (repo) |only| if (!std.mem.eql(u8, only, name)) continue;
            const shown = counts[counts.len -| landed_hours..];
            for (shown, landed_hours - shown.len..) |n, i| out[i] += n;
        }
        return out;
    }

    /// The release being landed, when babylon names one.
    pub fn release(b: *const Board) ?Release {
        return b.parsed.value.release;
    }

    /// The asks the orchestrator answered for the human, oldest first, as babylon sends them.
    pub fn decidedFor(b: *const Board) []const Decided {
        return b.parsed.value.decided_for;
    }

    /// What the orchestrators did, newest first, as babylon keeps it.
    /// What the machine did lately other than what the orchestrator told, newest first.
    pub fn events(b: *const Board) []const Event {
        return b.parsed.value.events;
    }

    pub fn pulse(b: *const Board) []const PulseEvent {
        return b.parsed.value.pulse;
    }

    /// The Your move item asking what goal to drive towards next, when babylon gives one.
    pub fn driveNeed(b: *const Board) ?*const Need {
        for (b.needsYou()) |*need| {
            if (std.mem.eql(u8, need.kind, "drive")) return need;
        }
        return null;
    }

    /// The Your move item of ticket `id`'s open ask, when babylon gives one.
    pub fn askNeed(b: *const Board, id: u32) ?*const Need {
        for (b.needsYou()) |*need| {
            if (std.mem.eql(u8, need.kind, "ask") and need.ticket == id) return need;
        }
        return null;
    }

    /// The state of the whole-stack review of the stack of epic `epic`: its open PR's check named
    /// `review` with no step (none yet, or waived: waiting; pending: reviewing; green: approved;
    /// red: changes). Not the PR's `changes_requested`: babylon sets that for any step's send-back,
    /// its own review's or its gate's too. A merged PR is an earlier stack's. No PR: waiting.
    pub fn ride(b: *const Board, epic: u32) RideState {
        for (b.parsed.value.prs) |pr| {
            if (pr.epic_id != epic or std.mem.eql(u8, pr.state, "merged")) continue;
            for (pr.checks) |c| {
                if (c.step != null or !std.mem.eql(u8, c.name, "review")) continue;
                if (std.mem.eql(u8, c.status, "green")) return .approved;
                if (std.mem.eql(u8, c.status, "red")) return .changes;
                if (std.mem.eql(u8, c.status, "pending")) return .reviewing;
                return .waiting;
            }
        }
        return .waiting;
    }

    /// What babylon says the plan is, when its file says one.
    pub fn plan(b: *const Board) ?*const Plan {
        return if (b.parsed.value.plan) |*p| p else null;
    }

    /// Auto mode's cap and the Claudes working, while it is on.
    pub fn auto(b: *const Board) ?Auto {
        const state = b.parsed.value.auto orelse return null;
        return if (state.on) state else null;
    }

    /// Auto mode's state on or off, when babylon's file says it.
    pub fn autoState(b: *const Board) ?Auto {
        return b.parsed.value.auto;
    }

    /// Whether babylon holds its pipeline.
    pub fn hold(b: *const Board) bool {
        return b.parsed.value.hold;
    }

    /// The machine's settings with their sources, key by key, when babylon's file carries them.
    pub fn globalSettings(b: *const Board) ?std.json.ArrayHashMap(Setting) {
        return b.parsed.value.settings;
    }

    /// babylon's pause, off when its file says none.
    pub fn pause(b: *const Board) Pause {
        return b.parsed.value.pause;
    }

    /// Whether ticket `id` is one babylon's pause told to stop: it reads `paused`, whatever its Claude does.
    pub fn paused(b: *const Board, id: u32) bool {
        return b.parsed.value.pause.holds(id);
    }

    /// The plan's next, in order.
    pub fn next(b: *const Board) []const Next {
        return if (b.parsed.value.plan) |given| given.next else &.{};
    }

    /// The projects babylon has made, in its order; one with no repo has nothing to narrow to, so
    /// is left out.
    pub fn projects(b: *const Board) []const Project {
        return b.parsed.value.projects;
    }

    /// Whether `repo` is one of project `project`'s.
    pub fn inProject(b: *const Board, project: usize, repo: []const u8) bool {
        for (b.parsed.value.projects[project].repos) |r| if (std.mem.eql(u8, r, repo)) return true;
        return false;
    }

    /// The name of the project `repo` is in, when it is in one.
    pub fn projectOf(b: *const Board, repo: []const u8) ?[]const u8 {
        for (b.parsed.value.projects) |project| for (project.repos) |r| {
            if (std.mem.eql(u8, r, repo)) return project.name;
        };
        return null;
    }

    /// What babylon says of its orchestrator, when its file does.
    pub fn orchestrator(b: *const Board) ?Orchestrator {
        return b.parsed.value.orchestrator;
    }

    /// The cards with a proposal on them.
    pub fn proposedCount(b: *const Board) usize {
        var n: usize = 0;
        for ([_][]const Card{ b.cards(), b.backlog() }) |list| for (list) |card| {
            if (card.proposal != null) n += 1;
        };
        return n;
    }

    /// The id of the card with the oldest open proposal on it.
    pub fn oldestProposed(b: *const Board) ?u32 {
        for (b.parsed.value.proposals) |proposal| {
            const id = proposal.ticket_id orelse continue;
            for ([_][]const Card{ b.cards(), b.backlog() }) |list| for (list) |card| {
                if (card.id == id) return id;
            };
        }
        return null;
    }

    /// The cards waiting to be put on the board, by repo then board order.
    pub fn backlog(b: *const Board) []const Card {
        if (builtin.is_test) passes += 1;
        return b.parsed.value.backlog;
    }

    /// The cards babylon's pipeline is working on now (verifying, reviewing or landing), as many as
    /// fit in `out`; the count of them all.
    pub fn running(b: *const Board, out: []*const Card) usize {
        var n: usize = 0;
        for (b.cards()) |*card| {
            const stage = card.stage orelse continue;
            for ([_][]const u8{ "verifying", "reviewing", "landing" }) |busy| if (std.mem.eql(u8, stage, busy)) {
                if (n < out.len) out[n] = card;
                n += 1;
            };
        }
        return n;
    }

    /// The repos on the board, each once and in order of name, as many as fit in `out`.
    pub fn repos(b: *const Board, out: [][]const u8) usize {
        const n = @min(out.len, b.names.len);
        @memcpy(out[0..n], b.names[0..n]);
        return n;
    }

    /// The repos with a card to do, doing or in review, in order of name, then "" when a card of
    /// none is not done.
    pub fn lanes(b: *const Board) []const []const u8 {
        return b.lane_names;
    }

    /// The lanes babylon sends, in its order (the fixes lane first, then the top goals by place);
    /// none when the board has no plan or no project is on lanes.
    pub fn planLanes(b: *const Board) []const Lane {
        const given = b.plan() orelse return &.{};
        return given.lanes;
    }

    /// The lane that holds `ticket` as an item or a fix, null when none does.
    pub fn laneOf(b: *const Board, ticket: u32) ?*const Lane {
        for (b.planLanes()) |*lane| if (lane.holds(ticket)) return lane;
        return null;
    }

    /// How many cards of `status` are work for a Claude, the epics left out, narrowed by `find`.
    pub fn work(b: *const Board, status: Status, find: []const u8) usize {
        var n: usize = 0;
        for (b.cards()) |*card| n += @intFromBool((card.status == status or (status == .done and card.status == .@"try")) and !card.isEpic() and card.finds(find));
        return n;
    }

    /// How far an epic has got, from the tickets that name it as theirs: those landed of all. An
    /// epic whose children the board does not list has its goal's own count, else none.
    pub fn epicProgress(b: *const Board, epic: u32) ?struct { landed: u32, total: u32 } {
        var landed: u32 = 0;
        var total: u32 = 0;
        for (b.cards()) |card| if (card.epic_id == epic) {
            total += 1;
            landed += @intFromBool(card.status == .done or card.status == .@"try");
        };
        if (total > 0) return .{ .landed = landed, .total = total };
        const given = b.plan() orelse return null;
        for (given.goals) |goal| if (goal.epic == epic) return .{ .landed = goal.landed, .total = goal.total };
        return null;
    }

    /// The cards in `status`'s column, of `repo` alone when given and matching `find`, in board
    /// order with those waiting on others last, as many as fit in `out`; the count of them all.
    pub fn column(b: *const Board, status: Status, repo: ?[]const u8, find: []const u8, out: []*const Card) usize {
        return b.columnBars(status, repo, find, &.{}, out);
    }

    /// `column` without the epics that have a bar in `bars`: an epic with none stays a card.
    pub fn columnBars(b: *const Board, status: Status, repo: ?[]const u8, find: []const u8, bars: []const Goal, out: []*const Card) usize {
        var n: usize = 0;
        const shown: []const Status = if (status == .done) &.{ .@"try", .done } else &.{status};
        for (shown) |of| for ([_]bool{ false, true }) |waiting| for (b.cards()) |*card| {
            if (card.status != of or (card.blocked_by.len > 0) != waiting or card.barred(bars)) continue;
            if (repo) |only| if (!std.mem.eql(u8, card.repo orelse "", only)) continue;
            if (!card.finds(find)) continue;
            if (n < out.len) out[n] = card;
            n += 1;
        };
        return n;
    }
};

const sample =
    \\{"tickets":[
    \\{"id":3,"repo":"tlon","title":"House","kind":"ticket","status":"todo","priority":"low","labels":[],"claimed_by":null,"branch":null,"blocked_by":[],"epic_id":null},
    \\{"id":1,"repo":"arena","title":"Board","kind":"ticket","status":"doing","priority":"high","labels":["x"],"claimed_by":"%12","branch":"t1-board","blocked_by":[],"epic_id":null},
    \\{"id":2,"repo":"arena","title":"Rail","kind":"ticket","status":"todo","priority":"med","labels":[],"claimed_by":null,"branch":null,"blocked_by":[1],"epic_id":4},
    \\{"id":5,"repo":null,"title":"Loose","kind":"ticket","status":"todo","priority":"med","labels":[],"claimed_by":null,"branch":null,"blocked_by":[],"epic_id":null,"session_note":"its session is left running: it holds #6"}
    \\]}
;

test "a goal's body is cut to its first paragraph on one line, a CRLF body's blank line too" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"goals":[{"epic":1,"title":"g","body":"Why it is\r\nthere.\r\n\r\nNot this."},{"epic":2,"title":"h","body":"One\n\nTwo"},{"epic":3,"title":"i","body":null}]}}
    );
    defer b.deinit();
    const goals = b.plan().?.goals;
    try std.testing.expectEqualStrings("Why it is there.", goals[0].body);
    try std.testing.expectEqualStrings("One", goals[1].body);
    try std.testing.expectEqualStrings("", goals[2].body);
}

test "the board parses babylon's file, fields it does not draw left out" {
    var b = try Board.parse(std.testing.allocator, sample);
    defer b.deinit();
    try std.testing.expectEqual(@as(usize, 4), b.cards().len);
    try std.testing.expectEqual(@as(?u32, null), b.cards()[0].handed_from);
    try std.testing.expectEqual(@as(?u32, 12), b.cards()[1].holder());
    try std.testing.expectEqual(@as(?u32, null), b.cards()[0].holder());
    try std.testing.expectEqualSlices(u32, &.{1}, b.cards()[2].blocked_by);
    try std.testing.expectEqualStrings("its session is left running: it holds #6", b.cards()[3].session_note);
    try std.testing.expectEqualStrings("", b.cards()[0].session_note);
}

test "a todo card handed to a pane is held by it until the pane claims it" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":6,"title":"Handed","status":"todo","handed_to":"%7","handed_from":4},
        \\{"id":7,"title":"Claimed","status":"doing","claimed_by":"%9","handed_to":null,"handed_from":null}]}
    );
    defer b.deinit();
    try std.testing.expectEqual(@as(?u32, 7), b.cards()[0].holder());
    try std.testing.expectEqual(@as(?u32, 4), b.cards()[0].handed_from);
    try std.testing.expectEqual(@as(?u32, 9), b.cards()[1].holder());
}

test "a repo name outside letters, digits, dot, underscore and dash is dropped at parse" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"repo":"ar\"; touch x; \"","title":"a","status":"todo"},{"id":2,"repo":"are-na_1.x","title":"b","status":"todo"}],
        \\"needs_you":[{"id":"n","kind":"stopped","repo":"a\nb","text":"t"},{"id":"m","kind":"stopped","repo":"$(id)","text":"t"}],
        \\"projects":[{"name":"P","repos":["ok","a b","$(x)"]}],
        \\"plan":{"now":[{"ticket":1,"repo":"x\ny","title":"t","state":"building"}],"next":[{"ticket":2,"repo":"`id`","title":"t","why":"w"}]}}
    );
    defer b.deinit();
    try std.testing.expect(b.cards()[0].repo == null);
    try std.testing.expectEqualStrings("are-na_1.x", b.cards()[1].repo.?);
    try std.testing.expectEqualStrings("", b.parsed.value.needs_you[0].repo);
    try std.testing.expectEqualStrings("", b.parsed.value.needs_you[1].repo);
    try std.testing.expectEqual(@as(usize, 1), b.parsed.value.projects[0].repos.len);
    try std.testing.expectEqualStrings("ok", b.parsed.value.projects[0].repos[0]);
    try std.testing.expect(b.parsed.value.plan.?.now[0].repo == null);
    try std.testing.expect(b.parsed.value.plan.?.next[0].repo == null);
}

test "a ticket whose pane is now working another has moved on to it" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"title":"Old","status":"try","claimed_by":"%9"},
        \\{"id":2,"title":"New","status":"doing","claimed_by":"%9"},
        \\{"id":3,"title":"Other","status":"doing","claimed_by":"%8"}]}
    );
    defer b.deinit();
    try std.testing.expectEqual(@as(u32, 2), b.movedOn(&b.cards()[0]).?.id);
    try std.testing.expectEqual(@as(?*const Card, null), b.movedOn(&b.cards()[2]));
    try std.testing.expectEqual(@as(?*const Card, null), b.movedOn(&b.cards()[1]));
}

test "a card says which pane handed it off and when" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":6,"title":"Fresh","status":"doing","claimed_by":"%9","handed_off_from":"%407","handed_off_at":"2026-11-24T21:00:00Z"},
        \\{"id":7,"title":"Plain","status":"doing","claimed_by":"%8","handed_off_from":null,"handed_off_at":null}]}
    );
    defer b.deinit();
    try std.testing.expectEqualStrings("%407", b.cards()[0].handed_off_from.?);
    try std.testing.expectEqualStrings("2026-11-24T21:00:00Z", b.cards()[0].handed_off_at.?);
    try std.testing.expectEqual(@as(?[]const u8, null), b.cards()[1].handed_off_from);
}

test "a note's escapes and control characters are gone once the board is parsed, and it is one line" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"title":"Board","status":"done","session_note":"\u001b[31mit holds\u0007\n#6\u001b]0;t\u0007"}]}
    );
    defer b.deinit();
    try std.testing.expectEqualStrings("it holds #6", b.cards()[0].session_note);
}

test "a stage note's escapes and control characters are gone once the board is parsed, and its lines are kept" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"title":"Board","status":"doing","stage_note":"\u001b[31msent back\u0007\nwhy\u001b]0;t\u0007"}]}
    );
    defer b.deinit();
    try std.testing.expectEqualStrings("sent back\nwhy", b.cards()[0].stage_note);
}

test "a project's goal and settings are read, and its auto word is held, auto or manual" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[],"projects":[
        \\{"name":"A","repos":["x"],"driving":7,"goal":{"id":7,"title":"G","total":4,"landed":1},"settings":{"auto":{"value":true},"hold":{"value":true}}},
        \\{"name":"B","repos":["y"],"settings":{"auto":{"value":false}}},
        \\{"name":"C","repos":[]}]}
    );
    defer b.deinit();
    const ps = b.projects();
    try std.testing.expectEqual(@as(u32, 4), ps[0].goal.?.total);
    try std.testing.expectEqualStrings("‖ held", ps[0].autoWord(false));
    try std.testing.expectEqualStrings("○ manual", ps[1].autoWord(true));
    try std.testing.expectEqual(@as(usize, 2), ps.len);
    try std.testing.expect(b.inProject(1, "y") and !b.inProject(1, "x"));
}

test "a ticket closed without a landing is not among today's landed, nor in its count" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"title":"Landed","status":"done","stage":"landed"},{"id":2,"title":"Folded","status":"done","stage_note":"folded into #1"},{"id":3,"title":"Shipped","status":"done","landing":{"sha":"abc","fixes":[],"follow_ups":[],"install":null}}],
        \\"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":3,"newest":[3,2,1],"all":[{"ticket":3},{"ticket":2},{"ticket":1}]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer b.deinit();
    const today = b.plan().?.landed_today;
    try std.testing.expectEqual(@as(u32, 2), today.count);
    try std.testing.expectEqualSlices(u32, &.{ 3, 1 }, today.newest);
    try std.testing.expectEqual(@as(usize, 2), today.all.len);
    try std.testing.expect(today.all[0].ticket == 3 and today.all[1].ticket == 1);
}

test "a landing is parsed from the board, its words cleaned, an unfiled follow-up without an id" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"title":"Board","status":"done","landing":{"sha":"abc","fixes":["one; \u001b[31mstill one"],"follow_ups":[{"id":5,"title":"a"},{"id":null,"title":"b\u0007"}],"install":null}},{"id":2,"title":"Old","status":"done","landing":null}]}
    );
    defer b.deinit();
    const l = b.cards()[0].landing.?;
    try std.testing.expectEqualStrings("abc", l.sha);
    try std.testing.expectEqualStrings("one; still one", l.fixes[0]);
    try std.testing.expectEqual(@as(?u32, 5), l.follow_ups[0].id);
    try std.testing.expectEqual(@as(?u32, null), l.follow_ups[1].id);
    try std.testing.expectEqualStrings("b", l.follow_ups[1].title);
    try std.testing.expect(l.install == null);
    try std.testing.expect(b.cards()[1].landing == null);
}

test "a title's escapes and control characters are gone once the board is parsed" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"title":"\u001b[31mBo\u0007ard\n2","status":"done"}],"backlog":[{"id":7,"title":"\u001b]0;t\u0007later","status":"backlog"}]}
    );
    defer b.deinit();
    try std.testing.expectEqualStrings("Board 2", b.cards()[0].title);
    try std.testing.expectEqualStrings("later", b.parsed.value.backlog[0].title);
}

test "a claim's time is read as seconds since the epoch, and one unsaid or unread is none" {
    var card: Card = .{ .id = 1, .title = "Board", .status = .doing };
    try std.testing.expectEqual(@as(?i64, null), card.claimedAt());
    card.claimed_at = "2026-11-21T23:20:05Z";
    try std.testing.expectEqual(@as(?i64, 1795303205), card.claimedAt());
    card.claimed_at = "2024-02-29T00:00:00Z";
    try std.testing.expectEqual(@as(?i64, 1709164800), card.claimedAt());
    card.claimed_at = "soon";
    try std.testing.expectEqual(@as(?i64, null), card.claimedAt());
}

test "a column is narrowed to one repo, in board order, those waiting last" {
    var b = try Board.parse(std.testing.allocator, sample);
    defer b.deinit();
    var out: [8]*const Card = undefined;
    try std.testing.expectEqual(@as(usize, 3), b.column(.todo, null, "", &out));
    try std.testing.expectEqual(@as(u32, 3), out[0].id);
    try std.testing.expectEqual(@as(u32, 2), out[2].id);
    try std.testing.expectEqual(@as(usize, 1), b.column(.todo, "arena", "", &out));
    try std.testing.expectEqual(@as(u32, 2), out[0].id);
    try std.testing.expectEqual(@as(usize, 0), b.column(.done, null, "", &out));
}

test "an epic is left out of a column only while it has a bar, and counted from its children" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"kind":"epic","title":"goal","status":"doing"},{"id":2,"title":"step","status":"doing","epic_id":1},{"id":3,"title":"landed","status":"done","epic_id":1}]}
    );
    defer b.deinit();
    var out: [4]*const Card = undefined;
    try std.testing.expectEqual(@as(usize, 2), b.column(.doing, null, "", &out));
    const bars = [_]Goal{.{ .epic = 1 }};
    try std.testing.expectEqual(@as(usize, 1), b.columnBars(.doing, null, "", &bars, &out));
    try std.testing.expectEqual(@as(u32, 2), out[0].id);
    try std.testing.expectEqual(@as(usize, 1), b.work(.doing, ""));
    const progress = b.epicProgress(1).?;
    try std.testing.expectEqual(@as(u32, 1), progress.landed);
    try std.testing.expectEqual(@as(u32, 2), progress.total);
}

test "a check the lead passed stays untried for the human, and a project says whether it leads" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":3,"title":"f","status":"try","checks":[
        \\{"n":1,"text":"a","result":"ok","said":"passed by lead, untried"},{"n":2,"text":"b","result":"ok"}]}],
        \\"projects":[{"name":"A","repos":["a"],"settings":{"lead":{"value":true}}},{"name":"B","repos":["b"]}]}
    );
    defer b.deinit();
    const checks = b.cards()[0].checks;
    try std.testing.expect(checks[0].byLead() and !checks[0].tried());
    try std.testing.expect(checks[1].tried());
    try std.testing.expect(b.projects()[0].leads());
    try std.testing.expect(!b.projects()[1].leads());
}

test "a try card parses its checks, counts as landed, and is first in the done column" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"title":"e","kind":"epic","status":"doing"},
        \\{"id":2,"epic_id":1,"title":"old","status":"done"},
        \\{"id":3,"epic_id":1,"title":"fresh","status":"try","landed_at":"2026-11-24T21:02:00Z",
        \\ "checks":[{"n":1,"text":"it is told","result":null},{"n":2,"text":"spend matches","result":"ok"}]}
        \\]}
    );
    defer b.deinit();
    var out: [4]*const Card = undefined;
    try std.testing.expectEqual(@as(usize, 2), b.column(.done, null, "", &out));
    try std.testing.expectEqual(@as(u32, 3), out[0].id);
    try std.testing.expectEqual(Status.@"try", out[0].status);
    try std.testing.expectEqual(@as(usize, 2), out[0].checks.len);
    try std.testing.expectEqualStrings("it is told", out[0].checks[0].text);
    try std.testing.expectEqual(@as(?[]const u8, null), out[0].checks[0].result);
    try std.testing.expectEqualStrings("ok", out[0].checks[1].result.?);
    try std.testing.expectEqualStrings("2026-11-24T21:02:00Z", out[0].landed_at.?);
    try std.testing.expectEqual(@as(usize, 0), b.column(.review, null, "", &out));
    try std.testing.expectEqual(@as(u32, 2), b.epicProgress(1).?.landed);
}

test "find keeps the cards whose number, title or repo hold it, letter case aside" {
    var b = try Board.parse(std.testing.allocator, sample);
    defer b.deinit();
    var out: [8]*const Card = undefined;
    try std.testing.expectEqual(@as(usize, 1), b.column(.todo, null, "hous", &out));
    try std.testing.expectEqual(@as(u32, 3), out[0].id);
    try std.testing.expectEqual(@as(usize, 1), b.column(.todo, null, "ARENA", &out));
    try std.testing.expectEqual(@as(u32, 2), out[0].id);
    try std.testing.expectEqual(@as(usize, 1), b.column(.todo, null, "#5", &out));
    try std.testing.expectEqual(@as(u32, 5), out[0].id);
    try std.testing.expectEqual(@as(usize, 0), b.column(.todo, null, "nothing", &out));
}

test "the backlog is its own list: the columns leave it out, and a file without one parses" {
    const gpa = std.testing.allocator;
    var b = try Board.parse(gpa,
        \\{"tickets":[{"id":1,"title":"a","status":"todo"}],"backlog":[{"id":7,"repo":"arena","title":"later","status":"backlog"}]}
    );
    defer b.deinit();
    try std.testing.expectEqual(@as(usize, 1), b.backlog().len);
    try std.testing.expectEqual(Status.backlog, b.backlog()[0].status);
    var out: [4]*const Card = undefined;
    for (statuses) |status| try std.testing.expectEqual(@as(usize, if (status == .todo) 1 else 0), b.column(status, null, "", &out));
    var old = try Board.parse(gpa, sample);
    defer old.deinit();
    try std.testing.expectEqual(@as(usize, 0), old.backlog().len);
}

test "auto mode is read while on, and a file without it or with it off has none" {
    const gpa = std.testing.allocator;
    var on = try Board.parse(gpa,
        \\{"tickets":[],"auto":{"on":true,"cap":2,"working":1}}
    );
    defer on.deinit();
    try std.testing.expectEqual(@as(u32, 2), on.auto().?.cap);
    try std.testing.expectEqual(@as(u32, 1), on.auto().?.working);
    var off = try Board.parse(gpa,
        \\{"tickets":[],"auto":{"on":false,"cap":2,"working":0}}
    );
    defer off.deinit();
    try std.testing.expectEqual(@as(?Auto, null), off.auto());
    var old = try Board.parse(gpa, sample);
    defer old.deinit();
    try std.testing.expectEqual(@as(?Auto, null), old.auto());
    try std.testing.expectEqual(@as(?Auto.Tools, null), on.auto().?.tools);
}

test "auto's tools slots are read when babylon gives them" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[],"auto":{"on":true,"cap":4,"working":4,"tools":{"working":1,"cap":2}}}
    );
    defer b.deinit();
    try std.testing.expectEqual(@as(u32, 1), b.auto().?.tools.?.working);
    try std.testing.expectEqual(@as(u32, 2), b.auto().?.tools.?.cap);
}

test "next, hold and auto's repo caps are read as babylon gives them" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[],"hold":true,"auto":{"on":true,"cap":6,"working":5,"idle":{"slots":2,"why":"next empty"},"repo_caps":{"arena":3,"tlon":0}},
        \\"plan":{"next":[{"ticket":655,"repo":"arena","title":"Typing\nreaches","why":"third sighting","set_by":"human"},{"ticket":9}]}}
    );
    defer b.deinit();
    try std.testing.expect(b.hold());
    try std.testing.expectEqual(@as(u32, 2), b.autoState().?.idle.?.slots);
    try std.testing.expectEqual(@as(u32, 0), b.autoState().?.repo_caps.map.get("tlon").?);
    try std.testing.expectEqual(@as(usize, 2), b.next().len);
    try std.testing.expectEqualStrings("Typing reaches", b.next()[0].title);
    try std.testing.expect(b.next()[0].pinned() and !b.next()[1].pinned());
}

test "the project that is this computer leads the projects, the rest in babylon's order" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[],"projects":[{"name":"Game","repos":["game"]},{"name":"Warehouse","repos":["warehouse"]},
        \\{"name":"Ficciones","computer":true,"repos":["arena"]}]}
    );
    defer b.deinit();
    try std.testing.expectEqualStrings("Ficciones", b.projects()[0].name);
    try std.testing.expectEqualStrings("Game", b.projects()[1].name);
    try std.testing.expectEqualStrings("Warehouse", b.projects()[2].name);
}

test "the orchestrator's state is read as babylon gives it, and a file without it has none" {
    const gpa = std.testing.allocator;
    var kept_off = try Board.parse(gpa,
        \\{"tickets":[],"orchestrator":{"on":false,"running":false}}
    );
    defer kept_off.deinit();
    try std.testing.expect(!kept_off.orchestrator().?.on and !kept_off.orchestrator().?.running);
    var acted = try Board.parse(gpa,
        \\{"tickets":[],"orchestrator":{"on":true,"running":false,"failed":"no claude on PATH",
        \\"last_acted":[{"at":"2026-12-01T15:00:00Z","project":null},{"at":"2026-12-01T15:03:56Z","project":"Ficciones"}]}}
    );
    defer acted.deinit();
    try std.testing.expectEqualStrings("no claude on PATH", acted.orchestrator().?.failed.?);
    try std.testing.expectEqual(epochOf("2026-12-01T15:03:56Z"), acted.orchestrator().?.actedAt());
    var old = try Board.parse(gpa, sample);
    defer old.deinit();
    try std.testing.expectEqual(@as(?Orchestrator, null), old.orchestrator());
}

test "the cards the pipeline is working on are those verifying, reviewing or landing" {
    const gpa = std.testing.allocator;
    var idle = try Board.parse(gpa,
        \\{"tickets":[{"id":1,"title":"a","status":"review","stage":"queued"},{"id":2,"title":"b","status":"doing","stage":"failed"}]}
    );
    defer idle.deinit();
    var out: [2]*const Card = undefined;
    try std.testing.expectEqual(@as(usize, 0), idle.running(&out));
    var busy = try Board.parse(gpa,
        \\{"tickets":[{"id":1,"title":"a","status":"review","stage":"queued"},{"id":3,"title":"c","status":"review","stage":"reviewing"},{"id":4,"title":"d","status":"review","stage":"verifying"}]}
    );
    defer busy.deinit();
    try std.testing.expectEqual(@as(usize, 2), busy.running(&out));
    try std.testing.expectEqual(@as(u32, 3), out[0].id);
    try std.testing.expectEqual(@as(u32, 4), out[1].id);
}

test "proposals are read, each found by its ticket, and counted only where the board has the ticket" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"title":"a","status":"todo"},{"id":2,"title":"b","status":"doing"}],
        \\"proposals":[{"id":9,"action":"close","ticket_id":3,"what":"x","why":"gone"},
        \\{"id":10,"action":"start","ticket_id":2,"what":"y","why":"Next\nin line"},
        \\{"id":11,"action":"start","ticket_id":1,"what":"z"},{"id":12,"action":"note","what":"w"}]}
    );
    defer b.deinit();
    try std.testing.expectEqual(@as(usize, 2), b.proposedCount());
    try std.testing.expectEqual(@as(?u32, 2), b.oldestProposed());
    try std.testing.expectEqual(@as(u32, 11), b.cards()[0].proposal.?.id);
    try std.testing.expectEqualStrings("Next in line", b.cards()[1].proposal.?.why);
    var old = try Board.parse(std.testing.allocator, sample);
    defer old.deinit();
    try std.testing.expectEqual(@as(usize, 0), old.proposedCount());
    try std.testing.expectEqual(@as(?u32, null), old.oldestProposed());
}

test "the repos are each named once, in order" {
    var b = try Board.parse(std.testing.allocator, sample);
    defer b.deinit();
    var out: [8][]const u8 = undefined;
    const n = b.repos(&out);
    try std.testing.expectEqual(@as(usize, 2), n);
    try std.testing.expectEqualStrings("arena", out[0]);
    try std.testing.expectEqualStrings("tlon", out[1]);
}

test "overlaps and clash come from the board json, and a clash is one clean line" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"title":"A","status":"doing","overlaps":[{"ticket":7,"kind":"lines","files":["src/draw.zig","src/app.zig"]}]},
        \\{"id":2,"title":"B","status":"todo","clash":"waiting for #7:\u001b[31m src/a.zig\n"},
        \\{"id":3,"title":"C","status":"todo"}]}
    );
    defer b.deinit();
    const cards = b.cards();
    try std.testing.expectEqual(@as(usize, 1), cards[0].overlaps.len);
    try std.testing.expect(cards[0].overlaps[0].worse());
    try std.testing.expectEqualStrings("src/app.zig", cards[0].overlaps[0].files[1]);
    try std.testing.expectEqualStrings("waiting for #7: src/a.zig ", cards[1].clash.?);
    try std.testing.expect(cards[2].clash == null and cards[2].overlaps.len == 0);
}

test "waiting_on says whom a card or a now row waits on, ticket or words" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"title":"A","status":"doing","waiting_on":{"ticket":829,"for":null,"since":"2026-11-24T21:00:00Z"}},
        \\{"id":2,"title":"B","status":"doing","waiting_on":{"ticket":null,"for":"the human","since":null}},
        \\{"id":3,"title":"C","status":"doing","waiting_on":null}],
        \\"plan":{"now":[{"ticket":1,"waiting_on":{"ticket":829}}]}}
    );
    defer b.deinit();
    var buf: [96]u8 = undefined;
    try std.testing.expectEqualStrings("◷ waiting on #829", b.cards()[0].waiting_on.?.say(&buf));
    try std.testing.expectEqualStrings("◷ waiting for the human", b.cards()[1].waiting_on.?.say(&buf));
    try std.testing.expectEqual(@as(?WaitingOn, null), b.cards()[2].waiting_on);
    try std.testing.expectEqualStrings("◷ waiting on #829", b.plan().?.now[0].waiting_on.?.say(&buf));
}

test "a null where babylon meant a text, or a status arena does not know, does not lose the board" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"title":null,"kind":null,"status":"todo","body":null},
        \\ {"id":2,"title":"new","status":"parked","labels":[null,"a"]}],
        \\ "needs_you":[{"id":"n","kind":null,"repo":null,"text":null}]}
    );
    defer b.deinit();
    try std.testing.expectEqual(@as(usize, 2), b.cards().len);
    try std.testing.expectEqualStrings("", b.cards()[0].title);
    try std.testing.expectEqualStrings("ticket", b.cards()[0].kind);
    try std.testing.expectEqual(Status.backlog, b.cards()[1].status);
    try std.testing.expectEqual(@as(usize, 1), b.cards()[1].labels.len);
    // the unknown status's card is in no column; only the todo one is drawn
    var out: [4]*const Card = undefined;
    var drawn: usize = 0;
    for (statuses) |status| drawn += b.column(status, null, "", &out);
    try std.testing.expectEqual(@as(usize, 1), drawn);
}

test "a board's lanes are read in babylon's order, each item finds its lane, and a project says its flow" {
    var b = try Board.parse(std.testing.allocator,
        \\{"v":4,"tickets":[],"projects":[{"name":"P","repos":["arena"],"flow":"lanes"},{"name":"Q","repos":["menard"]}],
        \\"plan":{"lanes":[
        \\{"goal":10,"short":"fixes","title":"Fixes\u001b[31m","place":null,"fixes":true,"stop_after":null,"landed":0,"total":1,
        \\ "items":[],"fix":[{"ticket":50,"kind":"ticket","repo":"arena","short":null,"title":"Fix it","status":"todo","stage":null,"step":null,"role":"fix","why":"fix first","try_first":true,"set_by":null,"waits_on":[],"seams":[],"files_unknown":false}]},
        \\{"goal":20,"short":"lane","title":"A lane","place":1,"fixes":false,"stop_after":61,"landed":1,"total":3,
        \\ "items":[{"ticket":60,"kind":"stack","repo":"arena","short":"s","title":"Stack","status":"doing","stage":"building","step":"2 of 5","role":"build","why":"first","try_first":false,"set_by":"human","waits_on":[{"ticket":70,"goal":30}],"seams":[{"ticket":71,"goal":30,"files":["a.zig"]}],"files_unknown":true}],"fix":[]}],
        \\"unplaced":{"arena":[{"ticket":80,"kind":"ticket","short":"loose","title":"Loose\u001b[31m"}]}}}
    );
    defer b.deinit();
    const lanes = b.planLanes();
    try std.testing.expectEqual(@as(usize, 2), lanes.len);
    try std.testing.expect(lanes[0].fixes);
    try std.testing.expectEqualStrings("Fixes", lanes[0].title);
    try std.testing.expectEqual(@as(?u32, 61), lanes[1].stop_after);
    try std.testing.expectEqual(@as(u32, 20), b.laneOf(60).?.goal);
    try std.testing.expectEqual(@as(u32, 10), b.laneOf(50).?.goal);
    try std.testing.expectEqual(@as(?*const Lane, null), b.laneOf(999));
    const item = lanes[1].items[0];
    try std.testing.expectEqualStrings("2 of 5", item.step.?);
    try std.testing.expectEqual(@as(u32, 30), item.waits_on[0].goal);
    try std.testing.expectEqualStrings("a.zig", item.seams[0].files[0]);
    try std.testing.expect(item.files_unknown);
    try std.testing.expectEqual(@as(u32, 80), b.plan().?.unplaced.map.get("arena").?[0].ticket);
    try std.testing.expectEqualStrings("Loose", b.plan().?.unplaced.map.get("arena").?[0].title);
    try std.testing.expect(b.parsed.value.projects[0].inLanes());
    try std.testing.expect(!b.parsed.value.projects[1].inLanes());
    var bare = try Board.parse(std.testing.allocator, "{\"tickets\":[]}");
    defer bare.deinit();
    try std.testing.expectEqual(@as(usize, 0), bare.planLanes().len);
    try std.testing.expectEqual(@as(?*const Lane, null), bare.laneOf(60));
}

test "a board says its version: none reads as 1, 2 reads with memory for load, 3 reads without gates, 4 reads alike, and one above this arena's is refused" {
    var old = try Board.parse(std.testing.allocator, "{\"tickets\":[]}");
    defer old.deinit();
    try std.testing.expectEqual(@as(u32, 1), old.parsed.value.v);
    var v1 = try Board.parse(std.testing.allocator, "{\"v\":1,\"tickets\":[],\"settings\":{\"load\":{\"value\":8,\"source\":\"default\"}}}");
    defer v1.deinit();
    try std.testing.expect(v1.globalSettings().?.map.contains("load"));
    var v2 = try Board.parse(std.testing.allocator, "{\"v\":2,\"tickets\":[],\"settings\":{\"memory\":{\"value\":8,\"source\":\"default\"}}}");
    defer v2.deinit();
    try std.testing.expectEqual(@as(u32, 2), v2.parsed.value.v);
    try std.testing.expect(v2.globalSettings().?.map.contains("memory"));
    try std.testing.expect(!v2.globalSettings().?.map.contains("load"));
    var v3 = try Board.parse(std.testing.allocator, "{\"v\":3,\"tickets\":[],\"settings\":{\"memory\":{\"value\":8,\"source\":\"default\"}}}");
    defer v3.deinit();
    try std.testing.expectEqual(@as(u32, 3), v3.parsed.value.v);
    try std.testing.expect(v3.globalSettings().?.map.contains("memory"));
    var v4 = try Board.parse(std.testing.allocator, "{\"v\":4,\"tickets\":[{\"id\":1,\"title\":\"t\",\"status\":\"todo\",\"comments\":[],\"runs\":[{\"stages\":[{\"name\":\"gate\",\"started_at\":\"2026-12-05T09:00:00Z\",\"ended_at\":null,\"result\":null}]}]}],\"settings\":{\"memory\":{\"value\":8,\"source\":\"default\"}}}");
    defer v4.deinit();
    try std.testing.expectEqual(@as(u32, 4), v4.parsed.value.v);
    try std.testing.expect(v4.globalSettings().?.map.contains("memory"));
    try std.testing.expectError(error.BoardNewer, Board.parse(std.testing.allocator, "{\"v\":5,\"tickets\":[]}"));
}

/// babylon's golden board, which its own suite builds and holds to, in babylon's checkout.
const golden_file = "babylon/test/fixtures/board.golden.json";

/// The golden board's text: from BABYLON_CHECKOUT when set (babylon's gate sets it to the
/// worktree it is gating), else from the human's checkout of babylon, whose main is what runs, and
/// else from the checkout beside this one. Beside babylon's gate copy of arena sits its gate copy
/// of babylon, which is at whatever that gate last ran and not at main.
pub fn goldenText(gpa: std.mem.Allocator) ![]u8 {
    const dir = std.Io.Dir.cwd();
    if (@import("golden_board").checkout.len > 0) {
        var buf: [std.fs.max_path_bytes]u8 = undefined;
        const path = try std.fmt.bufPrint(&buf, "{s}/test/fixtures/board.golden.json", .{@import("golden_board").checkout});
        return dir.readFileAlloc(std.testing.io, path, gpa, .limited(1 << 22));
    }
    if (std.c.getenv("HOME")) |home| {
        var buf: [std.fs.max_path_bytes]u8 = undefined;
        const path = try std.fmt.bufPrint(&buf, "{s}/projects/" ++ golden_file, .{std.mem.span(home)});
        if (dir.readFileAlloc(std.testing.io, path, gpa, .limited(1 << 22))) |text| return text else |_| {}
    }
    return dir.readFileAlloc(std.testing.io, "../" ++ golden_file, gpa, .limited(1 << 22));
}

/// The paths of the fields arena reads that babylon's JSON has somewhere, and of those it lacks
/// somewhere: a field missing from one item of a list may be in another.
const Fields = struct {
    had: std.ArrayList([]const u8) = .empty,
    lacked: std.ArrayList([]const u8) = .empty,

    fn note(list: *std.ArrayList([]const u8), gpa: std.mem.Allocator, path: []const u8) !void {
        for (list.items) |seen| if (std.mem.eql(u8, seen, path)) return;
        try list.append(gpa, path);
    }

    /// The fields of `T` in `value`, babylon's JSON for one, by their path from `at`; a field
    /// that is a struct, or a list of them, is walked in what babylon gave for it.
    fn walk(f: *Fields, comptime T: type, comptime at: []const u8, value: std.json.Value, gpa: std.mem.Allocator) !void {
        const obj = switch (value) {
            .object => |o| o,
            else => return,
        };
        const info = @typeInfo(T).@"struct";
        inline for (info.field_names, info.field_types) |name, F| {
            const path = at ++ "." ++ name;
            if (obj.get(name)) |v| {
                try note(&f.had, gpa, path);
                try f.walkIn(F, path, v, gpa);
            } else try note(&f.lacked, gpa, path);
        }
    }

    fn walkIn(f: *Fields, comptime F: type, comptime at: []const u8, value: std.json.Value, gpa: std.mem.Allocator) !void {
        switch (@typeInfo(F)) {
            .optional => |o| try f.walkIn(o.child, at, value, gpa),
            .pointer => |p| if (p.size == .slice and p.child != u8 and value == .array) for (value.array.items) |item| try f.walkIn(p.child, at, item, gpa),
            .@"struct" => if (F != std.json.Value and !@hasField(F, "map")) try f.walk(F, at, value, gpa),
            else => {},
        }
    }

    /// The paths lacked everywhere, one space after each, in `w`.
    fn missing(f: *const Fields, w: *std.Io.Writer) !void {
        for (f.lacked.items) |path| {
            for (f.had.items) |seen| {
                if (std.mem.eql(u8, seen, path)) break;
            } else try w.print("{s} ", .{path});
        }
    }
};

test "babylon's golden board parses, with every field arena reads in it but those named" {
    const gpa = std.testing.allocator;
    const text = try goldenText(gpa);
    defer gpa.free(text);
    var b = try Board.parse(gpa, text);
    defer b.deinit();
    try std.testing.expect(b.plan() != null);

    var raw = try std.json.parseFromSlice(std.json.Value, gpa, text, .{});
    defer raw.deinit();
    var fields: Fields = .{};
    defer fields.had.deinit(gpa);
    defer fields.lacked.deinit(gpa);
    try fields.walk(File, "board", raw.value, gpa);
    var said: std.Io.Writer.Allocating = .init(gpa);
    defer said.deinit();
    try fields.missing(&said.writer);
    // proposal is set at parse, not read; babylon's board may carry no submitted_at; the rest are
    // kinds of thing the golden board's seed may have none of (a backlog card is never in line, handed, tried
    // or commented on; a next step's wait may name a lane, not a ticket; an idea not yet planned
    // carries no short, plan ticket, pane, asks or steps; machine load, target and waiting wait on
    // babylon #2760)
    const may_lack = "board.tickets.line board.tickets.line_at board.backlog.line board.backlog.line_at board.tickets.submitted_at board.tickets.proposal board.tickets.try.steps board.tickets.try.right board.tickets.try.wrong board.backlog.submitted_at board.backlog.proposal board.backlog.try.steps board.backlog.try.right board.backlog.try.wrong board.backlog.land_place board.backlog.decisions board.backlog.handed_to board.backlog.parked board.backlog.parked.why board.backlog.handed_from board.backlog.open_comments board.backlog.comments board.plan.next.waits_on.ticket board.plan.ideas.short board.plan.ideas.plan_ticket board.plan.ideas.pane board.plan.ideas.asks board.plan.ideas.ask_list board.plan.ideas.steps board.needs_you.orch board.needs_you.questions board.needs_you.question_list board.needs_you.question_list.recommend board.needs_you.question_list.risks board.needs_you.status board.plan.now.place board.plan.goals.doc board.plan.goals.steps.waits_on.lane board.plan.goals.steps.waits_on.until board.machine.load board.machine.target board.machine.waiting board.tickets.phase_detail.ticket board.tickets.phase_detail.place board.tickets.phase_detail.batch board.tickets.phase_detail.gates board.tickets.phase_detail.waits_on board.tickets.phase_detail.waits_on.repo board.tickets.phase_detail.waits_on.kind board.tickets.phase_detail.waits_on.ticket board.tickets.phase_detail.waits_on.started_at board.tickets.phase_detail.waits_on.cap_s board.tickets.phase_detail.waits_on.log board.backlog.phase_detail.waits_on.log board.backlog.phase_detail.waits_on board.backlog.phase_detail.waits_on.repo board.backlog.phase_detail.waits_on.kind board.backlog.phase_detail.waits_on.ticket board.backlog.phase_detail.waits_on.started_at board.backlog.phase_detail.waits_on.cap_s board.tickets.gate_run board.tickets.gate_run.stage board.tickets.gate_run.elapsed_s board.tickets.gate_run.elapsed_s.stage board.tickets.gate_run.elapsed_s.run board.tickets.gate_run.progress board.tickets.gate_run.progress.done board.tickets.gate_run.progress.total board.tickets.gate_run.progress.unit board.tickets.gate_run.usual_s board.tickets.gate_run.train board.tickets.gate_batch board.backlog.phase board.backlog.phase_detail board.backlog.phase_detail.ticket board.backlog.phase_detail.why board.backlog.phase_detail.place board.backlog.phase_detail.batch board.backlog.phase_detail.gates board.backlog.back_unread board.backlog.back_unread_since board.backlog.stops board.backlog.answered_asks board.backlog.gate_run board.backlog.gate_run.stage board.backlog.gate_run.elapsed_s board.backlog.gate_run.elapsed_s.stage board.backlog.gate_run.elapsed_s.run board.backlog.gate_run.progress board.backlog.gate_run.progress.done board.backlog.gate_run.progress.total board.backlog.gate_run.progress.unit board.backlog.gate_run.usual_s board.backlog.gate_run.train board.backlog.gate_batch board.backlog.runs board.backlog.runs.stages board.backlog.runs.stages.name board.backlog.runs.stages.started_at board.backlog.runs.stages.ended_at board.backlog.runs.stages.result board.tickets.runs.stages.ended_at board.landed_hourly board.backlog.started_at board.tickets.workers board.tickets.workers.pane board.tickets.workers.model board.tickets.workers.from board.tickets.workers.to board.tickets.workers.why_ended board.backlog.workers board.backlog.workers.pane board.backlog.workers.model board.backlog.workers.from board.backlog.workers.to board.backlog.workers.why_ended ";
    var lacked = std.mem.tokenizeScalar(u8, said.written(), ' ');
    while (lacked.next()) |path| {
        var allowed = std.mem.tokenizeScalar(u8, may_lack, ' ');
        while (allowed.next()) |named| {
            if (std.mem.eql(u8, named, path)) break;
        } else {
            std.debug.print("babylon's golden board has no {s}\n", .{path});
            return error.TestExpectedEqual;
        }
    }
}

test "a card's decisions are read and their words cleaned, and a card without them has none" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"title":"t","status":"todo","decisions":[{"by":"an\u001b[31mdrew","kind":"lead_answer","said":"yes\nplease","at":"2026-12-05T07:51:28Z"}]},{"id":2,"title":"u","status":"todo"}]}
    );
    defer b.deinit();
    try std.testing.expectEqual(@as(usize, 1), b.cards()[0].decisions.len);
    try std.testing.expectEqualStrings("andrew", b.cards()[0].decisions[0].by);
    try std.testing.expectEqualStrings("yes please", b.cards()[0].decisions[0].said);
    try std.testing.expectEqualStrings("lead_answer", b.cards()[0].decisions[0].kind);
    try std.testing.expectEqual(@as(usize, 0), b.cards()[1].decisions.len);
}

test "landings an hour are the last six of babylon's seven, per repo or summed, and none while the board lacks them" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[],"landed_hourly":{"arena":[9,0,1,2,3,4,5],"babylon":[0,0,0,0,0,1,1],"menard":[0,0,0,0,0,0,0]}}
    );
    defer b.deinit();
    try std.testing.expectEqualSlices(u32, &.{ 0, 1, 2, 3, 4, 5 }, &b.landedHours("arena").?);
    try std.testing.expectEqualSlices(u32, &.{ 0, 0, 0, 0, 0, 0 }, &b.landedHours("nobody").?);
    try std.testing.expectEqualSlices(u32, &.{ 0, 1, 2, 3, 5, 6 }, &b.landedHours(null).?);
    var bare = try Board.parse(std.testing.allocator, "{\"tickets\":[]}");
    defer bare.deinit();
    try std.testing.expectEqual(@as(?[landed_hours]u32, null), bare.landedHours(null));
    try std.testing.expectEqual(@as(?[landed_hours]u32, null), bare.landedHours("arena"));
}

test "a card's answered asks are read, and the first babylon would reopen is found" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"title":"t","status":"todo","answered_asks":[{"id":5,"heading":"Old\nq","answer":"no","reopen":"the plan is adopted"},{"id":6,"heading":"Q","answer":"yes","reopen":true}]},{"id":2,"title":"u","status":"todo"}],
        \\"decided_for":[{"ask":7,"ticket":1,"text":"x","reopen":"ticket closed"},{"ask":8,"ticket":1,"text":"y"}]}
    );
    defer b.deinit();
    try std.testing.expectEqualStrings("the plan is adopted", b.cards()[0].answered_asks[0].refusal().?);
    try std.testing.expectEqualStrings("Old q", b.cards()[0].answered_asks[0].heading);
    var found: [3]Answered = undefined;
    try std.testing.expectEqual(@as(u32, 6), b.cards()[0].reopenables(&found)[0].id);
    try std.testing.expectEqual(@as(usize, 0), b.cards()[1].reopenables(&found).len);
    try std.testing.expectEqualStrings("ticket closed", b.decidedFor()[0].refusal().?);
    try std.testing.expect(b.decidedFor()[1].refusal() == null);
}

test "a board's decided_for is read with its text cleaned, and is empty when babylon sends none" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[],"decided_for":[{"ask":7,"ticket":2256,"text":"Ship it?\u001b[31m: yes\nmore"}]}
    );
    defer b.deinit();
    try std.testing.expectEqual(@as(usize, 1), b.decidedFor().len);
    try std.testing.expectEqual(@as(u32, 2256), b.decidedFor()[0].ticket);
    try std.testing.expectEqualStrings("Ship it?: yes more", b.decidedFor()[0].text);
    var none = try Board.parse(std.testing.allocator,
        \\{"tickets":[]}
    );
    defer none.deinit();
    try std.testing.expectEqual(@as(usize, 0), none.decidedFor().len);
}

test "a board's quarantined list is read per repo with its text cleaned, and is empty when babylon sends none" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[],"quarantined":[{"repo":"babylon","text":"1 quarantined: reap test, #1462\u001b[31m","tickets":[{"ticket":1462,"short":"reap test","since":"2026-11-28T07:55:24Z"}]}]}
    );
    defer b.deinit();
    try std.testing.expectEqual(@as(usize, 1), b.quarantined().len);
    try std.testing.expectEqualStrings("babylon", b.quarantined()[0].repo);
    try std.testing.expect(std.mem.startsWith(u8, b.quarantined()[0].text, "1 quarantined: reap test, #1462"));
    try std.testing.expect(std.mem.indexOfScalar(u8, b.quarantined()[0].text, 0x1b) == null);
    var none = try Board.parse(std.testing.allocator,
        \\{"tickets":[],"quarantined":[]}
    );
    defer none.deinit();
    try std.testing.expectEqual(@as(usize, 0), none.quarantined().len);
}

test "a landed step's changed line reaches madeOf, and an empty one is none" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"made":[],"made_by_goal":[{"project":"P","goals":[{"id":5,"title":"g","total":2,"done":2,"steps":[{"ticket":7,"short":"a","changed":"Made shows the words"},{"ticket":8,"short":"b","changed":""}]}],"alone":[{"ticket":9,"short":"c","changed":"Alone words"}]}]}}
    );
    defer b.deinit();
    const given = b.plan().?;
    try std.testing.expectEqualStrings("Made shows the words", given.madeOf(7).?.changed.?);
    try std.testing.expectEqual(@as(?[]const u8, null), given.madeOf(8).?.changed);
    try std.testing.expectEqualStrings("Alone words", given.madeOf(9).?.changed.?);
}

test "a now row reads its card's wait, and one babylon's pause holds is paused: neither is stalled" {
    const json =
        \\{"tickets":[{"id":1200,"title":"A","status":"doing","waiting_on":{"ticket":1336}},
        \\{"id":1336,"title":"B","status":"doing"},{"id":7,"title":"C","status":"review","waiting_on":{"ticket":1336}}],
        \\"plan":{"now":[{"ticket":1200,"state":"building","stalled":"idle 1h"},
        \\{"ticket":1336,"state":"building","stalled":"idle 13m"},{"ticket":7,"state":"landing"}]},
        \\"pause":{"on":
    ;
    var b = try Board.parse(std.testing.allocator, json ++ "true,\"tickets\":[1336]}}");
    defer b.deinit();
    const now = b.plan().?.now;
    try std.testing.expectEqual(@as(?u32, 1336), now[0].waiting_on.?.ticket);
    try std.testing.expectEqual(@as(?[]const u8, null), now[0].stalled);
    try std.testing.expect(now[1].paused and !now[0].paused);
    try std.testing.expectEqual(@as(?[]const u8, null), now[1].stalled);
    try std.testing.expectEqual(@as(?WaitingOn, null), now[2].waiting_on);
    try std.testing.expect(b.paused(1336) and !b.paused(1200));
    var off = try Board.parse(std.testing.allocator, json ++ "false,\"tickets\":[1336]}}");
    defer off.deinit();
    try std.testing.expect(!off.plan().?.now[1].paused);
    try std.testing.expectEqualStrings("idle 13m", off.plan().?.now[1].stalled.?);
}

test "babylon's pause is read with what it waits on, and its status row is left out of needs_you" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[],"needs_you":[
        \\{"id":"pause","kind":"human","ticket":null,"repo":"babylon","status":true,"text":"⏸ pausing: waits on #12 installing",
        \\ "actions":[{"label":"resume","argv":["babylon","resume"]}]}],
        \\"pause":{"on":true,"since":"2026-11-27T22:00:00Z","safe":false,"left":["#12 installing"],"tickets":[12]}}
    );
    defer b.deinit();
    try std.testing.expect(b.pause().on);
    try std.testing.expect(!b.pause().safe);
    try std.testing.expectEqualStrings("#12 installing", b.pause().left[0]);
    try std.testing.expectEqual(@as(usize, 0), b.needsYou().len);
    var none = try Board.parse(std.testing.allocator,
        \\{"tickets":[]}
    );
    defer none.deinit();
    try std.testing.expect(!none.pause().on);
}

test "an item suggestion lifts and marks the needs_you item it copies, a text one is a row of its own, and others are dropped" {
    var b = try Board.parse(std.testing.allocator,
        \\{"tickets":[],"needs_you":[
        \\{"id":"a","kind":"push","ticket":1,"repo":"arena","text":"push one"},
        \\{"id":"b","kind":"proposal","ticket":2,"repo":"arena","text":"go two"}],
        \\"suggestions":[
        \\{"id":"suggestion:1","kind":"item","text":"go two","ticket":2,"actions":[]},
        \\{"id":"suggestion:2","kind":"text","text":"rebase #7","ticket":null,"actions":[]},
        \\{"id":"suggestion:3","kind":"item","text":"gone","ticket":9,"actions":[]},
        \\{"id":"suggestion:4","kind":"new-kind","text":"x"}]}
    );
    defer b.deinit();
    const needs = b.needsYou();
    try std.testing.expectEqual(@as(usize, 2), needs.len);
    try std.testing.expectEqualStrings("b", needs[0].id);
    try std.testing.expect(needs[0].orch and !needs[1].orch);
    try std.testing.expectEqualStrings("a", needs[1].id);
    var old = try Board.parse(std.testing.allocator, sample);
    defer old.deinit();
    try std.testing.expectEqual(@as(usize, 0), old.needsYou().len);
}

test "a stack's word counts its open steps: building, landing, landed, and a fix step one more" {
    var board = try Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":11,"title":"a","status":"doing","epic_id":10},
        \\{"id":12,"title":"b","status":"doing","epic_id":10},
        \\{"id":13,"title":"fix","status":"todo","epic_id":10,"labels":["stack-fix"]},
        \\{"id":20,"title":"lone","status":"doing","epic_id":30}],
        \\"plan":{"now":[
        \\{"ticket":11,"title":"a","state":"landing","stage":"queued"},
        \\{"ticket":12,"title":"b","state":"building"}],
        \\"next":[{"ticket":13,"title":"fix"}],
        \\"goals":[
        \\{"epic":10,"title":"s","total":3,"landed":0,"stack":"one_session","steps":[{"ticket":11,"state":"building"},{"ticket":12,"state":"building"},{"ticket":13,"state":"waiting"}]},
        \\{"epic":30,"title":"plain","total":1,"landed":0,"steps":[{"ticket":20,"state":"building"}]}],
        \\"landed_today":{"count":0,"newest":[]}}}
    );
    defer board.deinit();
    const given = board.plan().?;
    var buf: [32]u8 = undefined;
    const eq = std.testing.expectEqualStrings;
    try eq("building 1/3", stackWord(&buf, stackCount(given, given.goals[0])));
    try std.testing.expectEqual(@as(?usize, 0), stackOf(given, &board.cards()[0]));
    try std.testing.expectEqual(@as(?usize, null), stackOf(given, &board.cards()[3]));
    try std.testing.expect(isFixStep(&board.cards()[2]));
    try std.testing.expect(!isFixStep(&board.cards()[0]));

    try eq("landing 2/3", stackWord(&buf, .{ .open = 3, .building = 0, .submitted = 2 }));
    try eq("landed 3/3", stackWord(&buf, .{ .landed = 3 }));
    try eq("building 0/3", stackWord(&buf, .{ .open = 3 }));
}

test "a card's and a goal's started_at, today's landed list and installed count are read, and an older board has none" {
    const eq = std.testing.expectEqualStrings;
    var board = try Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"title":"a","status":"doing","started_at":"2026-11-26T17:10:00Z"},{"id":2,"title":"older","status":"doing"}],
        \\"plan":{"goals":[
        \\{"epic":1,"title":"g","started_at":"2026-11-26T17:20:00Z","steps":[]},{"epic":2,"title":"h","steps":[]}],
        \\"installed_today":3,
        \\"landed_today":{"count":2,"newest":[],"all":[
        \\{"ticket":5,"short":"live\u0007 one","repo":"arena","epic":1,"started_at":"2026-11-26T17:20:00Z","at":"2026-11-26T17:55:00Z","live":true},
        \\{"ticket":6,"short":"waits","repo":null,"epic":null,"started_at":null,"at":"2026-11-26T18:00:00Z","live":false}]}}}
    );
    defer board.deinit();
    try eq("2026-11-26T17:10:00Z", board.cards()[0].started_at.?);
    try std.testing.expect(board.cards()[1].started_at == null);
    const given = board.plan().?;
    try eq("2026-11-26T17:20:00Z", given.goals[0].started_at.?);
    try std.testing.expect(given.goals[1].started_at == null);
    try std.testing.expectEqual(@as(u32, 3), given.installed_today);
    const all = given.landed_today.all;
    try std.testing.expectEqual(@as(usize, 2), all.len);
    try std.testing.expect(std.mem.indexOfScalar(u8, all[0].short, 7) == null);
    try std.testing.expectEqual(@as(?u32, 1), all[0].epic);
    try std.testing.expect(all[0].live and !all[1].live);
    try std.testing.expect(all[1].repo == null and all[1].started_at == null);

    var older = try Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"landed_today":{"count":1,"newest":[]}}}
    );
    defer older.deinit();
    try std.testing.expectEqual(@as(usize, 0), older.plan().?.landed_today.all.len);
    try std.testing.expectEqual(@as(u32, 0), older.plan().?.installed_today);
}

test "the snapshot board carries a four-step stack, a lone ticket in review and today's landed list" {
    var board = try Board.parse(std.testing.allocator, @embedFile("fixtures/snapshot-board.json"));
    defer board.deinit();
    const given = board.plan().?;
    const goal = for (given.goals) |g| {
        if (g.epic == 1600) break g;
    } else return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(usize, 4), goal.steps.len);
    try std.testing.expect(goal.started_at != null);
    var queued: usize = 0;
    var lone: ?*const Card = null;
    for (board.cards()) |*card| {
        if (std.mem.eql(u8, card.phase orelse "", "gate_queue") and card.epic_id == 1600) queued += 1;
        if (card.id == 1610) lone = card;
    }
    try std.testing.expectEqual(@as(usize, 2), queued);
    try std.testing.expectEqual(@as(usize, 2), lone.?.runs.len);
    try std.testing.expectEqual(@as(u32, 1), lone.?.open_comments.?.must_change);
    try std.testing.expectEqual(@as(usize, 2), given.landed_today.all.len);
    try std.testing.expect(given.landed_today.all[0].live and !given.landed_today.all[1].live);
}
