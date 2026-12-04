//! The plan's tabs: Want, what has been asked for; Making, what is being built; Made, what
//! landed; Lately, what happened; and on this computer's project Machine, its units and what of
//! it waits on the human. Each lists its things down the left rail, and the thing picked holds
//! rows of its own for the right; going right on a thing makes its rows the rail.
const std = @import("std");
const tickets = @import("board.zig");
const sheets = @import("plan.zig");
const text_mod = @import("text.zig");
const making = @import("making.zig");
const machine = @import("machine.zig");

pub const Tab = enum {
    want,
    making,
    made,
    lately,
    machine,

    pub fn label(tab: Tab) []const u8 {
        return switch (tab) {
            .want => "Want",
            .making => "Making",
            .made => "Made",
            .lately => "Lately",
            .machine => "Machine",
        };
    }

    /// The tab after `tab`, or before it, round the tabs shown: Machine only `with_machine`.
    pub fn step(tab: Tab, forward: bool, with_machine: bool) Tab {
        const n: usize = if (with_machine) 5 else 4;
        const at: usize = @min(@backingInt(tab), n - 1);
        return @fromBackingInt(@intCast(if (forward) (at + 1) % n else (at + n - 1) % n));
    }

    /// The last tab shown.
    pub fn last(with_machine: bool) Tab {
        return if (with_machine) .machine else .lately;
    }
};

/// The thing gone right into: its rows are the rail, in its own tab.
pub const Deep = struct { kind: sheets.Kind, ticket: ?u32 = null, item: usize = 0 };

/// What the rail is narrowed to: the repos of the scope picked (none for all) and the find line.
pub const See = struct {
    repos: []const []const u8 = &.{},
    find: []const u8 = "",
    /// Making's goal filter, as `making.Scope.goal` has it.
    goal: ?u16 = null,

    fn inScope(see: See, repo: ?[]const u8) bool {
        if (see.repos.len == 0) return true;
        for (see.repos) |r| if (std.mem.eql(u8, r, repo orelse "")) return true;
        return false;
    }

    fn finds(see: See, id: ?u32, name: []const u8, repo: ?[]const u8) bool {
        return see.find.len == 0 or tickets.holds(see.find, id orelse 0, name, repo orelse "");
    }
};

/// Whether a thing of `kind` has rows to go right into.
pub fn opens(kind: sheets.Kind) bool {
    return switch (kind) {
        .goal, .alone, .repo, .shelf, .made_goal, .line => true,
        else => false,
    };
}

/// The rail's rows for `tab` into `s`, in the window it is on: the tab's things, or with `deep`
/// the rows of that thing. A thing that has gone (a goal landed whole) leaves the tab's things.
pub fn rail(s: *sheets.Sheet, b: *const tickets.Board, tab: Tab, deep: ?Deep, see: See) void {
    const given = b.plan() orelse return;
    if (deep) |d| if (settled(given, d)) |there| return items(s, b, there, see, true);
    switch (tab) {
        .making => makingThings(s, given, b, see),
        .want => wantThings(s, given, b, see),
        .made => madeThings(s, given, b, see),
        .lately => latelyThings(s, b, see),
        .machine => machineThings(s, b),
    }
}

/// Machine's things: every line of its panels, the units' first.
fn machineThings(s: *sheets.Sheet, b: *const tickets.Board) void {
    var ls: making.Lines = undefined;
    for (machine.panels) |panel| {
        machine.lines(b, panel, &ls);
        for (ls.slice(), 0..) |line, i| s.add(.{ .kind = .line, .pick = 0, .item = lineItem(panel, i), .text = line.label, .count = line.count });
    }
}

/// Whether `panel` is one of Machine's.
pub fn ofMachine(panel: making.Panel) bool {
    return panel == .units or panel == .waiting;
}

/// Where a row of Lately comes from: the orchestrator's pulse, or the board's events.
const from_pulse = 0;
const from_events = 1;

/// Lately's rows, newest first: the orchestrator's moves, which carry their why, and among them
/// by time what the machine did itself. The board's events repeat the moves as `told`, which are
/// left to the pulse; a message told to a session by its socket says nothing a person can read.
fn latelyThings(s: *sheets.Sheet, b: *const tickets.Board, see: See) void {
    const told = b.pulse();
    const done = b.events();
    const given = b.plan() orelse return;
    const from = s.n;
    var ti: usize = 0;
    var di: usize = 0;
    next: while (true) {
        while (di < done.len and std.mem.eql(u8, done[di].kind, "told")) di += 1;
        const take_done = di < done.len and (ti >= told.len or std.mem.order(u8, done[di].at, told[ti].at) == .gt);
        if (!take_done and ti >= told.len) break;
        var row: sheets.Row = .{ .kind = .event, .pick = 0 };
        if (take_done) {
            const event = done[di];
            row.item = di;
            row.part = from_events;
            row.ticket = event.ticket;
            // babylon's sentence is "#N its name passed the gate": a row is cut before the
            // verb, so the name is the short one, and the number where there is none
            row.text = event.text;
            if (event.ticket) |id| if (event.kind.len > 0) if (std.mem.indexOf(u8, event.text, event.kind)) |verb| {
                row.text = s.print("#{d} {s}", .{ id, event.text[verb..] });
            };
            row.text = byName(s, given, b, row.text, event.ticket);
            di += 1;
        } else {
            const event = told[ti];
            row.item = ti;
            row.part = from_pulse;
            row.ticket = event.ticket;
            row.text = byName(s, given, b, if (event.why.len > 0) event.why else event.what, event.ticket);
            ti += 1;
            if (event.why.len == 0 and std.mem.startsWith(u8, row.text, "told uds:")) continue;
        }
        // one move is often several writes with one why, and a thing that recurs is said at
        // its newest
        for (s.rows[from..s.n]) |had| if (std.mem.eql(u8, had.text, row.text)) continue :next;
        if (!see.finds(row.ticket orelse 0, row.text, null)) continue;
        s.add(row);
    }
    if (s.n == from) s.add(.{ .kind = .note, .text = if (see.find.len > 0) "no match" else "nothing has happened yet" });
}

/// Whether babylon starts nothing new until what is in flight has landed.
fn draining(b: *const tickets.Board) bool {
    const auto = b.autoState() orelse return false;
    return auto.on and auto.drain.on;
}

const name_cells = 24;

/// `text` with the number of ticket `id` said by its short name, cut to leave the rest of the
/// sentence its room; as it is where the ticket has none.
fn byName(s: *sheets.Sheet, given: *const tickets.Plan, b: *const tickets.Board, text: []const u8, id: ?u32) []const u8 {
    var num_buf: [16]u8 = undefined;
    const num = std.fmt.bufPrint(&num_buf, "#{d}", .{id orelse return text}) catch return text;
    var from: usize = 0;
    const at = while (std.mem.indexOfPos(u8, text, from, num)) |found| : (from = found + 1) {
        const end = found + num.len;
        if (end == text.len or !std.ascii.isDigit(text[end])) break found;
    } else return text;
    const after = text[at + num.len ..];
    var name = nameOf(given, b, id.?);
    if (name.len == 0) if (given.madeOf(id.?)) |thing| {
        name = thing.short;
    };
    if (name.len == 0) return text;
    const cut = text_mod.clip(name, name_cells);
    const said = s.print("{s}{s}{s}{s}", .{ text[0..at], cut, if (cut.len < name.len) "…" else "", after });
    return if (said.len > 0) said else text;
}

/// When the thing of Lately's `row` happened, and its kind where the machine did it.
pub fn eventOf(b: *const tickets.Board, row: sheets.Row) struct { at: []const u8, kind: []const u8 } {
    if (row.part == from_events) {
        const all = b.events();
        return if (row.item < all.len) .{ .at = all[row.item].at, .kind = all[row.item].kind } else .{ .at = "", .kind = "" };
    }
    const all = b.pulse();
    return .{ .at = if (row.item < all.len) all[row.item].at else "", .kind = "" };
}

/// The rows of thing `d`, `pick` when they are the rail's and can be picked; none for a thing
/// with no rows.
pub fn items(s: *sheets.Sheet, b: *const tickets.Board, d: Deep, see: See, pick: bool) void {
    const given = b.plan() orelse return;
    const p: ?usize = if (pick) 0 else null;
    const from = s.n;
    switch (d.kind) {
        .goal => if (goalAt(given, d)) |at| for (given.goals[at].steps, 0..) |step, i| {
            if (!see.inScope(repoOf(given, b, step.ticket)) or !see.finds(step.ticket, nameOf(given, b, step.ticket), null)) continue;
            s.add(stepRow(given, step.ticket, at, i, p));
        },
        .alone => {
            for (given.now, 0..) |item, i| if (!inGoals(given, item.ticket) and see.inScope(item.repo) and see.finds(item.ticket, item.name(), item.repo))
                s.add(.{ .kind = .now, .pick = p, .ticket = item.ticket, .item = i });
            for (given.next, 0..) |item, i| if (!inGoals(given, item.ticket) and !inNow(given, item.ticket) and see.inScope(item.repo) and see.finds(item.ticket, item.name(), item.repo))
                s.add(.{ .kind = .next, .pick = p, .ticket = item.ticket, .item = i });
        },
        .repo => {
            const repo = repoName(given, d.item) orelse return;
            for ([_]bool{ false, true }) |waiting| for (b.cards()) |*card| {
                if (card.status != .todo or card.isEpic() or (card.blocked_by.len > 0) != waiting) continue;
                if (!std.mem.eql(u8, card.repo orelse "", repo) or inGoals(given, card.id) or !see.finds(card.id, card.name(), card.repo)) continue;
                s.add(.{ .kind = .todo, .pick = p, .ticket = card.id });
            };
        },
        .line => if (ofMachine(lineOf(d).panel)) {
            var found: machine.Found = .{};
            machine.collect(b, lineOf(d).panel, lineOf(d).line, &found);
            for (found.slice(), 0..) |entry, i| s.add(.{ .kind = .machine, .pick = p, .ticket = entry.ticket, .item = i, .part = @intCast(d.item) });
        } else {
            var found: making.Found = .{};
            making.collect(b, .{ .repos = see.repos, .find = see.find, .goal = see.goal }, 0, lineOf(d).panel, lineOf(d).line, &found);
            for (found.slice()) |entry| s.add(entryRow(given, entry.ticket, p));
        },
        .shelf => for (b.backlog()) |*card| {
            if (card.isEpic() or !see.inScope(card.repo) or !see.finds(card.id, card.name(), card.repo)) continue;
            s.add(.{ .kind = .backlog, .pick = p, .ticket = card.id });
        },
        .made_goal => if (given.madeGoal(d.ticket orelse 0)) |goal| for (goal.steps) |step| {
            if (!see.inScope(step.repo) or !see.finds(step.ticket, step.short, step.repo)) continue;
            s.add(.{ .kind = .made, .pick = p, .ticket = step.ticket });
        },
        else => {},
    }
    if (s.n == from) s.add(.{ .kind = .note, .text = if (see.find.len > 0) "no match" else "nothing here" });
}

/// The ticket row `row` waits on, when it waits on one.
pub fn waitsOn(b: *const tickets.Board, row: sheets.Row) ?u32 {
    const given = b.plan() orelse return null;
    const on: []const tickets.Wait = switch (row.kind) {
        .next => given.next[row.item].waits_on,
        .step => given.goals[row.item].steps[row.part].waits_on,
        else => return null,
    };
    for (on) |wait| if (wait.ticket) |id| return id;
    return null;
}

/// The groups a goal's steps stand in on the right, what the human or the machine acts on first
/// and what is over last.
pub const Part = enum {
    to_try,
    building,
    landing,
    ready,
    waiting,
    parked,
    made,
    closed,

    pub fn label(part: Part) []const u8 {
        return switch (part) {
            .to_try => "yours to try",
            .building => "building",
            .landing => "landing",
            .ready => "ready",
            .waiting => "waiting",
            .parked => "parked",
            .made => "made",
            .closed => "closed",
        };
    }

    /// Ready is a step in next that nothing holds, the one thing auto would start now. A step
    /// something holds back waits; one out of next is parked, whatever its why.
    fn of(b: *const tickets.Board, row: sheets.Row, epoch: i64) Part {
        var words: Words = .{};
        const line = describe(b, row, epoch, &words);
        switch (line.mark) {
            .to_try => return .to_try,
            .landed, .works => return .made,
            .closed => return .closed,
            else => {},
        }
        const given = b.plan() orelse return .waiting;
        return switch (row.kind) {
            .now => if (std.mem.eql(u8, given.now[row.item].state, "landing")) .landing else .building,
            .next => if (line.mark == .waiting) .waiting else .ready,
            .step => if (line.mark == .held) .building else if (tickets.Wait.first(given.goals[row.item].steps[row.part].waits_on) != null) .waiting else .parked,
            else => .building,
        };
    }
};

/// The index in the plan's goals of the goal that has ticket `id` as a step.
fn goalOf(given: *const tickets.Plan, id: u32) ?usize {
    for (given.goals, 0..) |goal, at| for (goal.steps) |step| if (step.ticket == id) return at;
    return null;
}

fn nextOf(given: *const tickets.Plan, id: u32) ?*const tickets.Next {
    for (given.next) |*item| if (item.ticket == id) return item;
    return null;
}

/// Whether ticket `own` waits on `on` for the files they both edit and no link of its own.
fn sameFiles(b: *const tickets.Board, own: u32, on: u32) bool {
    const card = cardOf(b, own) orelse return false;
    if (std.mem.indexOfScalar(u32, card.blocked_by, on) != null) return false;
    for (card.overlaps) |clash| if (clash.ticket == on) return true;
    return false;
}

/// Says in `line` that ticket `own`, a step of the goal whose epic is `under`, waits on ticket
/// `on` (`verb` is `waits on` or `after`): the other's goal when it is another goal's, and the
/// files when that is why.
fn waitLine(b: *const tickets.Board, given: *const tickets.Plan, under: ?u32, own: u32, verb: []const u8, on: u32, files: bool, words: *Words, line: *Line) void {
    line.mark = .waiting;
    line.state = std.fmt.bufPrint(&words.state, "{s} #{d}", .{ verb, on }) catch verb;
    if (goalOf(given, on)) |at| if (given.goals[at].epic != (under orelse 0)) {
        line.tag = given.goals[at].name();
        line.tag_goal = at;
    };
    if (files or sameFiles(b, own, on)) line.note = "same files";
}

/// The tickets that hold ticket `id` back: its steps' links, next's waits and holds, its card's blocks.
fn waitsOf(b: *const tickets.Board, given: *const tickets.Plan, id: u32, out: []u32) []u32 {
    var n: usize = 0;
    const add = struct {
        fn one(list: []u32, count: *usize, v: u32) void {
            if (count.* < list.len and std.mem.indexOfScalar(u32, list[0..count.*], v) == null) {
                list[count.*] = v;
                count.* += 1;
            }
        }
    }.one;
    if (goalOf(given, id)) |at| for (given.goals[at].steps) |step| if (step.ticket == id) for (step.waits_on) |wait| {
        if (wait.ticket) |on| add(out, &n, on);
        if (wait.until) |on| add(out, &n, on);
    };
    if (nextOf(given, id)) |item| {
        for (item.waits_on) |wait| {
            if (wait.ticket) |on| add(out, &n, on);
            if (wait.until) |on| add(out, &n, on);
        }
        if (item.held) |held| if (held.by) |on| if (std.mem.eql(u8, held.why, "blocked") or std.mem.eql(u8, held.why, "overlap")) add(out, &n, on);
    }
    if (cardOf(b, id)) |card| for (card.blocked_by) |on| add(out, &n, on);
    return out[0..n];
}

/// What one ticket of a goal holds up in another goal.
pub const Hold = struct { holder: u32, held: u32, goal: usize };

/// The tickets of other goals that wait on a ticket of goal `goal`, in the plan's order.
pub fn holding(b: *const tickets.Board, given: *const tickets.Plan, goal: usize, out: []Hold) []Hold {
    var n: usize = 0;
    for (given.goals, 0..) |other, at| {
        if (at == goal) continue;
        for (other.steps) |step| {
            if (isDone(step.state)) continue;
            var buf: [16]u32 = undefined;
            for (waitsOf(b, given, step.ticket, &buf)) |on| {
                if (n == out.len) return out[0..n];
                const mine = goalOf(given, on) orelse continue;
                if (mine != goal) continue;
                out[n] = .{ .holder = on, .held = step.ticket, .goal = at };
                n += 1;
            }
        }
    }
    return out[0..n];
}

fn isDone(state: []const u8) bool {
    return std.mem.eql(u8, state, "landed") or std.mem.eql(u8, state, "closed");
}

/// Why a goal whose steps auto will not start reads paused: every open step of it is out of next
/// (or held in it) and one of them is parked. The parked why that says most.
pub fn pausedWhy(given: *const tickets.Plan, b: *const tickets.Board, goal: tickets.Goal) ?[]const u8 {
    var why: ?[]const u8 = null;
    for (goal.steps) |step| {
        if (isDone(step.state)) continue;
        if (inNow(given, step.ticket)) return null;
        if (nextOf(given, step.ticket)) |item| {
            if (item.held == null or heldByAll(item.held.?)) return null;
            continue;
        }
        const card = cardOf(b, step.ticket) orelse continue;
        const parked = card.parked orelse continue;
        if (why == null or std.mem.eql(u8, why.?, "not in next")) why = parked.why;
    }
    return why;
}

/// A line of a goal's steps on the right: a group's heading with how many it holds, a step (its
/// place in the rows, and how far in it sits under the step it waits on), the gap between two
/// groups, or how many steps did not fit.
pub const PartLine = union(enum) {
    head: struct { part: Part, n: usize },
    row: struct { at: usize, depth: u8 },
    gap,
    more: usize,
};

/// `rows`, a goal's steps, as the lines of their groups in at most `room` lines of `out`.
pub fn grouped(b: *const tickets.Board, rows: []const sheets.Row, epoch: i64, out: []PartLine, room: usize) []PartLine {
    var n: usize = 0;
    var placed: usize = 0;
    for (std.enums.values(Part)) |part| {
        var count: usize = 0;
        for (rows) |row| {
            if (row.ticket != null and Part.of(b, row, epoch) == part) count += 1;
        }
        if (count == 0) continue;
        if (n + (if (n > 0) @as(usize, 3) else 2) > @min(room, out.len)) break;
        if (n > 0) {
            out[n] = .gap;
            n += 1;
        }
        out[n] = .{ .head = .{ .part = part, .n = count } };
        n += 1;
        const first = n;
        for (rows, 0..) |row, at| {
            if (row.ticket == null or Part.of(b, row, epoch) != part) continue;
            if (n == @min(room, out.len)) break;
            var depth: u8 = 0;
            if (waitsOn(b, row)) |on| for (out[first..n]) |above| {
                if (rows[above.row.at].ticket == on) depth = @min(above.row.depth + 1, 6);
            };
            out[n] = .{ .row = .{ .at = at, .depth = depth } };
            n += 1;
            placed += 1;
        }
    }
    var steps: usize = 0;
    for (rows) |row| steps += @intFromBool(row.ticket != null);
    if (placed < steps and n > 0) {
        // the last line gives way to the count of what did not fit
        if (out[n - 1] == .row) placed -= 1;
        out[n - 1] = .{ .more = steps - placed };
    }
    return out[0..n];
}

/// The rail's row of thing `d`, as it was when it was gone into.
pub fn deepRow(b: *const tickets.Board, d: Deep) sheets.Row {
    var row: sheets.Row = .{ .kind = d.kind, .ticket = d.ticket, .item = d.item };
    const given = b.plan() orelse return row;
    switch (d.kind) {
        .goal => if (goalAt(given, d)) |at| {
            row.item = at;
        },
        .repo => if (repoAt(given, d)) |at| {
            row.item = at;
            row.text = repoName(given, at) orelse "";
            row.ticket = null;
        },
        .shelf => row.text = "backlog",
        else => {},
    }
    return row;
}

/// Thing `d` as it is on this board, a repo found by its name's key; none once it has gone.
fn settled(given: *const tickets.Plan, d: Deep) ?Deep {
    var there = d;
    switch (d.kind) {
        .goal => there.item = goalAt(given, d) orelse return null,
        .repo => there.item = repoAt(given, d) orelse return null,
        .alone, .shelf, .line => {},
        .made_goal => if (given.madeGoal(d.ticket orelse 0) == null) return null,
        else => return null,
    }
    return there;
}

/// Whether the thing gone into is still on the board.
pub fn holds(b: *const tickets.Board, d: Deep) bool {
    return settled(b.plan() orelse return false, d) != null;
}

/// What a repo is held by while gone into: its name's hash, as the view keeps only numbers.
pub fn repoKey(name: []const u8) u32 {
    return @truncate(std.hash.Wyhash.hash(0, name));
}

fn repoAt(given: *const tickets.Plan, d: Deep) ?usize {
    const key = d.ticket orelse return null;
    for (given.not_planned.by_repo.map.keys(), 0..) |name, i| if (repoKey(name) == key) return i;
    return null;
}

fn goalAt(given: *const tickets.Plan, d: Deep) ?usize {
    for (given.goals, 0..) |goal, i| if (goal.epic == d.ticket) return i;
    return null;
}

fn repoName(given: *const tickets.Plan, at: usize) ?[]const u8 {
    const keys = given.not_planned.by_repo.map.keys();
    return if (at < keys.len) keys[at] else null;
}

/// Whether a goal is open: not every step of it has landed.
fn open(goal: tickets.Goal) bool {
    return goal.total == 0 or goal.landed < goal.total;
}

/// A line of Making's panels as a thing gone into: its panel and its place in it, in `item`.
pub fn lineItem(panel: making.Panel, line: usize) usize {
    return @as(usize, @backingInt(panel)) << 8 | line;
}

pub const LineAt = struct { panel: making.Panel, line: usize };

pub fn lineOf(d: Deep) LineAt {
    return .{ .panel = @fromBackingInt(@intCast(@as(u8, @truncate(d.item >> 8)))), .line = d.item & 0xff };
}

/// The line the row picked is, of Making's panels.
pub fn lineRow(row: sheets.Row) LineAt {
    return lineOf(.{ .kind = .line, .item = row.item });
}

/// The machine row `row` is: its line in `part`, its place among the line's in `item`.
pub fn machineEntry(b: *const tickets.Board, row: sheets.Row) ?machine.Entry {
    const at = lineOf(.{ .kind = .line, .item = row.part });
    var found: machine.Found = .{};
    machine.collect(b, at.panel, at.line, &found);
    return if (row.item < found.n) found.items[row.item] else null;
}

/// Making's things: every line of every panel, the first panel's first.
fn makingThings(s: *sheets.Sheet, _: *const tickets.Plan, b: *const tickets.Board, see: See) void {
    var ls: making.Lines = undefined;
    for (making.panels) |panel| {
        making.lines(b, .{ .repos = see.repos, .find = see.find, .goal = see.goal }, panel, &ls);
        for (ls.slice(), 0..) |line, i| {
            s.add(.{ .kind = .line, .pick = 0, .item = lineItem(panel, i), .text = line.label, .count = line.count, .under = line.epic });
        }
    }
}

/// Whether `goal` shows with the scope and the find line: a step of it in scope, and it or a step
/// holding what is found.
fn goalIn(given: *const tickets.Plan, b: *const tickets.Board, goal: tickets.Goal, see: See) bool {
    var scoped = see.repos.len == 0;
    var found = see.finds(goal.epic, goal.title, null);
    for (goal.steps) |step| {
        if (!see.inScope(repoOf(given, b, step.ticket))) continue;
        scoped = true;
        if (see.finds(step.ticket, nameOf(given, b, step.ticket), null)) found = true;
    }
    return scoped and found;
}

/// Want's things: the ideas not yet steps, then what is planned and waits its turn: each repo's
/// tickets in no goal, and the backlog.
fn wantThings(s: *sheets.Sheet, given: *const tickets.Plan, b: *const tickets.Board, see: See) void {
    s.add(.{ .kind = .head, .text = "ideas, not yet steps" });
    const ideas_from = s.n;
    for (given.ideas, 0..) |idea, i| if (see.finds(idea.epic, idea.title, null)) {
        s.add(.{ .kind = .idea, .pick = 0, .ticket = idea.epic, .item = i });
    };
    if (s.n == ideas_from) s.add(.{ .kind = .note, .text = "none" });
    s.add(.{ .kind = .blank });
    s.add(.{ .kind = .head, .text = "planned, waiting its turn" });
    const not = given.not_planned;
    for (not.by_repo.map.keys(), not.by_repo.map.values(), 0..) |repo, n, i| {
        if (!see.inScope(repo)) continue;
        if (see.find.len > 0) {
            var mine: sheets.Sheet = undefined;
            mine.reset();
            items(&mine, b, .{ .kind = .repo, .item = i }, see, false);
            if (mine.rows[0].kind == .note) continue;
        }
        s.add(.{ .kind = .repo, .pick = 0, .item = i, .text = repo, .count = n });
    }
    s.add(.{ .kind = .note, .text = "follow-ups to triage", .count = not.follow_ups });
    var kept: usize = 0;
    for (b.backlog()) |*card| kept += @intFromBool(!card.isEpic() and see.inScope(card.repo) and see.finds(card.id, card.name(), card.repo));
    s.add(.{ .kind = .shelf, .pick = 0, .text = "backlog", .count = kept });
}

/// How many landed things nobody has tried yet, in every repo.
pub fn untriedCount(b: *const tickets.Board) usize {
    const given = b.plan() orelse return 0;
    var n: usize = 0;
    for (given.made) |thing| n += @intFromBool(verdictOf(thing.verdict) == .to_try and !given.installing(thing.ticket));
    return n;
}

/// The release card's rows: its title with the progress on the right (drawn from the board), a
/// row per count, and where it stands for a push. `part` says which row it is.
pub const release_title = 0;
pub const release_count = 1;
pub const release_to_try = 2;
pub const release_ready = 3;

fn releaseCard(s: *sheets.Sheet, b: *const tickets.Board) void {
    const rel = b.release() orelse return;
    s.add(.{ .kind = .release, .part = release_title, .text = s.print("{s} · open", .{rel.name}) });
    s.add(.{ .kind = .release, .part = release_count, .text = "landed, tried", .count = rel.tried });
    s.add(.{ .kind = .release, .part = release_to_try, .text = "landed, to try", .count = rel.to_try });
    s.add(.{ .kind = .release, .part = release_count, .text = "in line", .count = rel.in_line });
    s.add(.{ .kind = .release, .part = release_count, .text = "being built", .count = rel.building });
    s.add(.{ .kind = .release, .part = release_ready, .text = if (rel.done) "ready to push" else s.print("ready to push: not yet ({d} left)", .{rel.total -| rel.landed()}) });
    s.add(.{ .kind = .blank });
}

/// Made's things: what landed, newest first, as babylon lists it.
fn madeThings(s: *sheets.Sheet, given: *const tickets.Plan, b: *const tickets.Board, see: See) void {
    releaseCard(s, b);
    var untried: usize = 0;
    for (given.made) |thing| {
        if (see.inScope(thing.repo) and see.finds(thing.ticket, thing.short, thing.repo) and verdictOf(thing.verdict) == .to_try and !given.installing(thing.ticket)) untried += 1;
    }
    s.add(.{ .kind = .head, .text = if (untried > 0) s.print("landed · {d} not tried yet", .{untried}) else "landed" });
    const from = s.n;
    if (given.made_by_goal.len > 0) {
        var alone: usize = 0;
        for (given.made_by_goal) |project| {
            const head = s.n;
            if (given.made_by_goal.len > 1) s.add(.{ .kind = .head, .text = project.project });
            const first = s.n;
            for (project.goals) |goal| if (madeGoalIn(goal, see)) s.add(.{ .kind = .made_goal, .pick = 0, .ticket = goal.id });
            // a project with nothing to show has no heading either
            if (s.n == first) s.n = head;
            for (project.alone) |step| alone += @intFromBool(madeStepIn(step, see));
        }
        // babylon's groups hold a few per project: what `made` has and no group does stays listed
        for (given.made) |thing| alone += @intFromBool(!inMadeGroups(given, thing.ticket) and see.inScope(thing.repo) and see.finds(thing.ticket, thing.short, thing.repo));
        if (alone > 0) {
            s.add(.{ .kind = .head, .text = "in no goal" });
            for (given.made) |thing| {
                if (inMadeGroups(given, thing.ticket) or !see.inScope(thing.repo) or !see.finds(thing.ticket, thing.short, thing.repo)) continue;
                s.add(.{ .kind = .made, .pick = 0, .ticket = thing.ticket, .named = thing.short.len > 0 });
            }
            for (given.made_by_goal) |project| for (project.alone) |step| {
                if (madeStepIn(step, see)) s.add(.{ .kind = .made, .pick = 0, .ticket = step.ticket, .named = step.short.len > 0 });
            };
        }
    } else for (given.made) |thing| {
        if (!see.inScope(thing.repo) or !see.finds(thing.ticket, thing.short, thing.repo)) continue;
        s.add(.{ .kind = .made, .pick = 0, .ticket = thing.ticket, .named = thing.short.len > 0 });
    }
    if (s.n == from) s.add(.{ .kind = .note, .text = if (see.find.len > 0) "no match" else "nothing landed yet" });
}

/// Whether `ticket` is in one of babylon's groups of what was made: a goal's steps, or a
/// project's in no goal.
fn inMadeGroups(given: *const tickets.Plan, ticket: u32) bool {
    for (given.made_by_goal) |project| {
        for (project.goals) |goal| for (goal.steps) |step| if (step.ticket == ticket) return true;
        for (project.alone) |step| if (step.ticket == ticket) return true;
    }
    return false;
}

fn madeStepIn(step: tickets.MadeStep, see: See) bool {
    return see.inScope(step.repo) and see.finds(step.ticket, step.short, step.repo);
}

/// Whether a made goal shows with the scope and the find line: a landed step of it in scope, and
/// it or one of them holding what is found.
fn madeGoalIn(goal: tickets.MadeGoal, see: See) bool {
    var scoped = false;
    var found = see.finds(goal.id, goal.title, null);
    for (goal.steps) |step| {
        if (!see.inScope(step.repo)) continue;
        scoped = true;
        if (see.finds(step.ticket, step.short, step.repo)) found = true;
    }
    return scoped and found;
}

/// The row of step `i` of goal `goal`: in flight when babylon's now has it, in next when next
/// does, else the goal's own step.
fn stepRow(given: *const tickets.Plan, ticket: u32, goal: usize, i: usize, pick: ?usize) sheets.Row {
    for (given.now, 0..) |item, at| if (item.ticket == ticket) return .{ .kind = .now, .pick = pick, .ticket = ticket, .item = at, .under = given.goals[goal].epic };
    for (given.next, 0..) |item, at| if (item.ticket == ticket) return .{ .kind = .next, .pick = pick, .ticket = ticket, .item = at, .under = given.goals[goal].epic };
    return .{ .kind = .step, .pick = pick, .ticket = ticket, .item = goal, .part = @intCast(i), .under = given.goals[goal].epic };
}

/// A ticket of one of Making's lines as a row: in flight when babylon's now has it, so it is
/// drawn with its stages, else an entry.
pub fn entryRow(given: *const tickets.Plan, ticket: u32, pick: ?usize) sheets.Row {
    var row: sheets.Row = .{ .kind = .entry, .pick = pick, .ticket = ticket, .own = true };
    for (given.now, 0..) |item, at| if (item.ticket == ticket) {
        row.kind = .now;
        row.item = at;
    };
    for (given.goals) |goal| for (goal.steps) |step| if (step.ticket == ticket) {
        row.under = goal.epic;
    };
    return row;
}

fn inGoals(given: *const tickets.Plan, ticket: u32) bool {
    for (given.goals) |goal| for (goal.steps) |step| if (step.ticket == ticket) return true;
    return false;
}

fn inNow(given: *const tickets.Plan, ticket: u32) bool {
    for (given.now) |item| if (item.ticket == ticket) return true;
    return false;
}

fn cardOf(b: *const tickets.Board, id: u32) ?*const tickets.Card {
    for (b.cards()) |*card| if (card.id == id) return card;
    for (b.backlog()) |*card| if (card.id == id) return card;
    return null;
}

/// The repo of ticket `id`, from its card, else babylon's now or next.
fn repoOf(given: *const tickets.Plan, b: *const tickets.Board, id: u32) ?[]const u8 {
    if (cardOf(b, id)) |card| return card.repo;
    for (given.now) |item| if (item.ticket == id) return item.repo;
    for (given.next) |item| if (item.ticket == id) return item.repo;
    return null;
}

/// The short name of ticket `id`, from its card, else babylon's now or next.
fn nameOf(given: *const tickets.Plan, b: *const tickets.Board, id: u32) []const u8 {
    if (cardOf(b, id)) |card| return card.name();
    for (given.now) |item| if (item.ticket == id) return item.name();
    for (given.next) |item| if (item.ticket == id) return item.name();
    return "";
}

/// The state a row says, which its mark and its colour say too: being made, landed, next in line,
/// waiting, held back, closed, to try, works, not right, an idea and what is being done with it.
pub const Mark = enum { none, moving, landed, next, waiting, held, closed, to_try, works, not_right, idea, planning, draft, group };

/// A row as it is drawn: its mark, its repo (whose colour the mark is), its name, one state in
/// words and how long; a thing with steps has its bar's landed of total, a group its count.
pub const Line = struct {
    mark: Mark = .none,
    repo: ?[]const u8 = null,
    name: []const u8 = "",
    state: []const u8 = "",
    time: []const u8 = "",
    done: u32 = 0,
    total: u32 = 0,
    bar: bool = false,
    count: ?usize = null,
    /// The name of the other goal a wait is on a ticket of, `tag_goal` its place in the plan.
    tag: []const u8 = "",
    tag_goal: ?usize = null,
    /// Why it waits, after the other goal: `same files`.
    note: []const u8 = "",
};

/// Room for the words a row's line prints.
pub const Words = struct { state: [96]u8 = undefined, time: [16]u8 = undefined, note: [24]u8 = undefined };

/// What row `row` says, for the board `b` at second `epoch`. A row of Making's list is tagged with
/// its own goal, and for a stack's step `step k of n`, whatever it waits behind.
pub fn describe(b: *const tickets.Board, row: sheets.Row, epoch: i64, words: *Words) Line {
    var line = describeRow(b, row, epoch, words);
    if (!row.own) return line;
    line.tag = "";
    line.tag_goal = null;
    const given = b.plan() orelse return line;
    const id = row.ticket orelse return line;
    const at = goalOf(given, id) orelse return line;
    const goal = given.goals[at];
    line.tag = goal.name();
    line.tag_goal = at;
    if (goal.stack != null and line.note.len == 0) for (goal.steps, 1..) |step, k| if (step.ticket == id) {
        line.note = std.fmt.bufPrint(&words.note, "step {d} of {d}", .{ k, goal.steps.len }) catch "";
    };
    return line;
}

fn describeRow(b: *const tickets.Board, row: sheets.Row, epoch: i64, words: *Words) Line {
    const given = b.plan() orelse return .{ .name = row.text };
    switch (row.kind) {
        .goal => {
            const goal = given.goals[row.item];
            var moving = false;
            var repo: ?[]const u8 = null;
            for (goal.steps) |step| {
                if (repo == null) repo = repoOf(given, b, step.ticket);
                if (inNow(given, step.ticket) and isBuilding(given, step.ticket)) {
                    moving = true;
                    repo = repoOf(given, b, step.ticket);
                }
            }
            return .{ .mark = if (moving) .moving else .waiting, .repo = repo, .name = goal.name(), .done = goal.landed, .total = goal.total, .bar = true, .state = if (pausedWhy(given, b, goal) != null) "paused" else "" };
        },
        .alone => return .{ .mark = .group, .name = "standing alone", .count = row.count },
        .line => return .{ .mark = .group, .name = row.text, .count = row.count },
        .entry => {
            const id = row.ticket orelse 0;
            if (cardOf(b, id)) |card| if (making.flagOf(card, &words.state)) |flag| return .{ .mark = if (flag.red) .not_right else .held, .repo = card.repo, .name = card.name(), .state = flag.text };
            if (cardOf(b, id)) |card| if (card.waiting_on) |on| return .{ .mark = .waiting, .repo = card.repo, .name = card.name(), .state = on.say(&words.state) };
            for (given.next, 0..) |item, at| if (item.ticket == id) return describe(b, .{ .kind = .next, .item = at, .ticket = id }, epoch, words);
            for (given.goals, 0..) |goal, gi| for (goal.steps, 0..) |step, si| if (step.ticket == id) {
                return describe(b, .{ .kind = .step, .item = gi, .part = @intCast(si), .ticket = id }, epoch, words);
            };
            const card = cardOf(b, id) orelse return .{ .name = nameOf(given, b, id) };
            if (card.parked) |parked| return .{ .mark = .held, .repo = card.repo, .name = card.name(), .state = std.fmt.bufPrint(&words.state, "parked: {s}", .{parked.why}) catch "parked" };
            if (card.blocked_by.len > 0) return .{ .mark = .waiting, .repo = card.repo, .name = card.name(), .state = std.fmt.bufPrint(&words.state, "waits on #{d}", .{card.blocked_by[0]}) catch "waits" };
            return .{ .mark = .none, .repo = card.repo, .name = card.name() };
        },
        .machine => {
            const e = machineEntry(b, row) orelse return .{ .name = "" };
            return .{ .mark = .none, .repo = e.repo, .name = machine.entryName(b, e) };
        },
        .repo => return .{ .mark = .group, .repo = row.text, .name = row.text, .count = row.count },
        .shelf => return .{ .mark = .group, .name = row.text, .count = row.count },
        .note => return .{ .name = row.text, .count = if (row.text.len > 0 and std.mem.eql(u8, row.text, "follow-ups to triage")) row.count else null },
        .head, .release => return .{ .name = row.text },
        .idea => {
            const idea = given.ideas[row.item];
            const state = sheets.Sheet.ideaState(idea);
            return .{
                .mark = switch (state) {
                    .idea => .idea,
                    .planning => .planning,
                    .draft => .draft,
                },
                .name = idea.name(),
                .state = if (state == .idea) "" else sheets.Sheet.ideaLabel(&words.state, idea, epoch),
            };
        },
        .now => {
            const item = given.now[row.item];
            const stage = item.stage orelse "";
            if (cardOf(b, item.ticket)) |card| if (making.flagOf(card, &words.state)) |flag| return .{ .mark = if (flag.red) .not_right else .held, .repo = item.repo, .name = item.name(), .state = flag.text, .time = sheets.ago(&words.time, item.since, epoch) };
            const state: []const u8 = if (item.paused)
                "paused"
            else if (item.stalled) |why|
                std.fmt.bufPrint(&words.state, "stuck: {s}", .{why}) catch "stuck"
            else if (item.waiting_on) |on|
                on.say(&words.state)
            else if (std.mem.eql(u8, stage, "failed"))
                "sent back"
            else if (item.installing() and item.pane != null and b.movedOnFrom(item.pane.?, item.ticket) != null)
                std.fmt.bufPrint(&words.state, "handed on \u{2192} #{d}", .{b.movedOnFrom(item.pane.?, item.ticket).?.id}) catch "handed on"
            else if (stage.len > 0)
                stage
            else if (std.mem.eql(u8, item.state, "landing")) "landing" else if (draining(b)) "finishing" else "being made";
            return .{ .mark = if (item.stalled != null or item.paused) .held else .moving, .repo = item.repo, .name = item.name(), .state = state, .time = sheets.ago(&words.time, item.since, epoch) };
        },
        .next => {
            const item = given.next[row.item];
            var line: Line = .{ .mark = .next, .repo = item.repo, .name = item.name() };
            const under = if (row.under) |_| row.under else if (goalOf(given, item.ticket)) |at| given.goals[at].epic else null;
            if (tickets.Wait.first(item.waits_on)) |on| {
                if (on.ticket) |t| waitLine(b, given, under, item.ticket, "waits on", t, false, words, &line) else waitLine(b, given, under, item.ticket, "after", on.until.?, false, words, &line);
            } else if (item.held) |held| if (!heldByAll(held)) {
                const files = std.mem.eql(u8, held.why, "overlap");
                if (held.by != null and (files or std.mem.eql(u8, held.why, "blocked"))) {
                    waitLine(b, given, under, item.ticket, "waits on", held.by.?, files, words, &line);
                } else {
                    line.mark = .waiting;
                    line.state = held.word(&words.state);
                }
            };
            return line;
        },
        .step => {
            const step = given.goals[row.item].steps[row.part];
            const card = cardOf(b, step.ticket);
            const repo = if (card) |c| c.repo else null;
            const name = if (card) |c| c.name() else step.short orelse nameOf(given, b, step.ticket);
            if (tickets.Wait.first(step.waits_on)) |wait| {
                var line: Line = .{ .repo = repo, .name = name };
                if (wait.ticket) |on| waitLine(b, given, given.goals[row.item].epic, step.ticket, "waits on", on, false, words, &line) else waitLine(b, given, given.goals[row.item].epic, step.ticket, "after", wait.until.?, false, words, &line);
                return line;
            }
            const eql = std.mem.eql;
            if (eql(u8, step.state, "landed")) return .{ .mark = .landed, .repo = repo, .name = name, .state = "made" };
            if (eql(u8, step.state, "closed")) return .{ .mark = .closed, .repo = repo, .name = name, .state = "closed" };
            if (eql(u8, step.state, "to_try")) return .{ .mark = .to_try, .repo = repo, .name = name, .state = "to try" };
            if (eql(u8, step.state, "failed") or eql(u8, step.state, "sent_back")) return .{ .mark = .held, .repo = repo, .name = name, .state = "sent back" };
            const why = if (card) |c| (if (c.parked) |parked| parked.why else "not in next") else "not in next";
            return .{ .mark = .waiting, .repo = repo, .name = name, .state = why };
        },
        .todo, .backlog => {
            const card = cardOf(b, row.ticket orelse 0) orelse return .{ .name = "" };
            const state = if (card.blocked_by.len > 0) std.fmt.bufPrint(&words.state, "waits on #{d}", .{card.blocked_by[0]}) catch "" else if (sheets.nextPlace(given, card.id)) |at| std.fmt.bufPrint(&words.state, "next {d}", .{at}) catch "" else "";
            return .{ .mark = if (row.kind == .backlog) .idea else if (card.blocked_by.len > 0) .waiting else .next, .repo = card.repo, .name = card.name(), .state = state, .time = sheets.ago(&words.time, card.inserted_at, epoch) };
        },
        .event => {
            const event = eventOf(b, row);
            const eql = std.mem.eql;
            return .{
                .mark = if (eql(u8, event.kind, "failed")) .not_right else if (eql(u8, event.kind, "landed")) .landed else .none,
                .repo = if (row.ticket) |id| repoOf(given, b, id) else null,
                .name = row.text,
                .time = sheets.ago(&words.time, event.at, epoch),
            };
        },
        .made_goal => {
            const goal = given.madeGoal(row.ticket orelse 0) orelse return .{ .name = "" };
            const repo: ?[]const u8 = if (goal.steps.len > 0) goal.steps[0].repo else null;
            return .{ .mark = if (goal.toTry() > 0) .to_try else .landed, .repo = repo, .name = goal.title, .done = goal.done, .total = goal.total, .bar = true };
        },
        .made => {
            const thing = given.madeOf(row.ticket orelse 0) orelse return .{ .name = "" };
            const verdict = verdictOf(thing.verdict);
            return .{
                .mark = if (verdict == .to_try) .none else verdict,
                .repo = thing.repo,
                .name = thing.short,
                .state = switch (verdict) {
                    .works => "works",
                    .not_right => "not right",
                    else => "",
                },
                .time = sheets.ago(&words.time, thing.at, epoch),
            };
        },
        else => return .{ .name = row.text },
    }
}

/// Whether what holds a ticket of next holds every ticket alike, auto off or a cap, which the
/// head says once.
fn heldByAll(held: tickets.Held) bool {
    for ([_][]const u8{ "off", "project off", "cap", "project cap" }) |why| if (std.mem.eql(u8, held.why, why)) return true;
    return false;
}

fn isBuilding(given: *const tickets.Plan, ticket: u32) bool {
    for (given.now) |item| if (item.ticket == ticket) return std.mem.eql(u8, item.state, "building") or std.mem.eql(u8, item.state, "landing");
    return false;
}

/// The mark of a landed thing's verdict: babylon's `works`, `not_right` (or `wrong`), landed with
/// no check to try (`no check`, `no_check`), else not yet tried.
pub fn verdictOf(verdict: []const u8) Mark {
    if (std.mem.eql(u8, verdict, "works")) return .works;
    if (std.mem.eql(u8, verdict, "not_right") or std.mem.eql(u8, verdict, "wrong")) return .not_right;
    if (std.mem.eql(u8, verdict, "no check") or std.mem.eql(u8, verdict, "no_check")) return .landed;
    return .to_try;
}

test "a landed thing with no check, or judged wrong, is not counted as to try" {
    try std.testing.expectEqual(Mark.to_try, verdictOf("untried"));
    try std.testing.expectEqual(Mark.to_try, verdictOf("not_tried"));
    try std.testing.expectEqual(Mark.landed, verdictOf("no check"));
    try std.testing.expectEqual(Mark.landed, verdictOf("no_check"));
    try std.testing.expectEqual(Mark.not_right, verdictOf("wrong"));
    var steps = [_]tickets.MadeStep{
        .{ .ticket = 1, .verdict = "no_check" },
        .{ .ticket = 2, .verdict = "wrong" },
        .{ .ticket = 3, .verdict = "not_tried" },
    };
    const goal: tickets.MadeGoal = .{ .id = 1, .steps = &steps };
    try std.testing.expectEqual(@as(usize, 1), goal.toTry());
}

/// The glyph a mark is drawn as.
pub fn glyph(mark: Mark) []const u8 {
    return switch (mark) {
        .none => " ",
        .moving => "◆",
        .landed, .works => "✔",
        .next => "○",
        .waiting => "○",
        .held => "⏸",
        .closed => "✕",
        .to_try => "●",
        .not_right => "✗",
        .idea => "◇",
        .planning => "◐",
        .draft => "✎",
        .group => "▪",
    };
}

/// What the head of the right side says of the thing `row` is: its number and name, and for a
/// goal how many of its steps have landed.
pub fn title(b: *const tickets.Board, row: sheets.Row, buf: []u8) []const u8 {
    const given = b.plan() orelse return "";
    return switch (row.kind) {
        .goal => blk: {
            const goal = given.goals[row.item];
            var count: [32]u8 = undefined;
            break :blk idName(buf, goal.epic, goal.title, std.fmt.bufPrint(&count, " · {d} of {d}", .{ goal.landed, goal.total }) catch "");
        },
        .alone => "standing alone: in no goal",
        .line => lineRow(row).panel.title(),
        .repo => std.fmt.bufPrint(buf, "{s}: to do, in no goal", .{row.text}) catch row.text,
        .shelf => "the backlog: kept for later",
        .idea => idName(buf, given.ideas[row.item].epic, given.ideas[row.item].title, ""),
        .made => if (given.madeOf(row.ticket orelse 0)) |thing| idName(buf, thing.ticket, thing.short, "") else "",
        .made_goal => blk: {
            const goal = given.madeGoal(row.ticket orelse 0) orelse break :blk "";
            break :blk std.fmt.bufPrint(buf, "goal #{d} · {d} of {d} made · {d} to try", .{ goal.id, goal.done, goal.total, goal.toTry() }) catch "";
        },
        .need => std.fmt.bufPrint(buf, "needs you: {s}", .{text_mod.clip(b.needsYou()[row.item].said(), buf.len -| 16)}) catch "",
        else => if (row.ticket) |id| idName(buf, id, if (cardOf(b, id)) |card| card.title else nameOf(given, b, id), "") else "",
    };
}

/// What heads the pane of the picked `row`: the kind of thing and its number. Its name is the
/// pane's own first line, said once.
pub fn paneHead(b: *const tickets.Board, row: sheets.Row, buf: []u8) []const u8 {
    const given = b.plan() orelse return "";
    const kind: []const u8 = switch (row.kind) {
        .need => return "needs you",
        .alone, .repo, .shelf, .made_goal => return title(b, row, buf),
        .goal => return std.fmt.bufPrint(buf, "goal #{d}", .{given.goals[row.item].epic}) catch "",
        .idea => return std.fmt.bufPrint(buf, "idea #{d}", .{given.ideas[row.item].epic}) catch "",
        .made => "made",
        .event => return "what happened",
        else => if (if (row.ticket) |id| cardOf(b, id) else null) |card| (if (card.isEpic()) "goal" else "ticket") else "ticket",
    };
    return std.fmt.bufPrint(buf, "{s} #{d}", .{ kind, row.ticket orelse return "" }) catch "";
}

/// `#id name` then `tail`, in `buf`: the name cut at a whole character where they do not fit.
fn idName(buf: []u8, id: u32, name: []const u8, tail: []const u8) []const u8 {
    const head = std.fmt.bufPrint(buf, "#{d} ", .{id}) catch return "";
    var room = buf.len - head.len -| tail.len;
    if (room < name.len) while (room > 0 and room < name.len and name[room] & 0xC0 == 0x80) {
        room -= 1;
    };
    const kept = name[0..@min(name.len, room)];
    @memcpy(buf[head.len..][0..kept.len], kept);
    const end = head.len + kept.len;
    const tail_n = @min(tail.len, buf.len - end);
    @memcpy(buf[end..][0..tail_n], tail[0..tail_n]);
    return buf[0 .. end + tail_n];
}

const golden = "../babylon/test/fixtures/board.golden.json";

fn goldenBoard() !tickets.Board {
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const checkout = @import("golden_board").checkout;
    const path = if (checkout.len > 0)
        try std.fmt.bufPrint(&buf, "{s}/test/fixtures/board.golden.json", .{checkout})
    else
        golden;
    const text = std.Io.Dir.cwd().readFileAlloc(std.testing.io, path, std.testing.allocator, .limited(1 << 22)) catch |err| {
        std.debug.print("skipped: no golden board at {s} ({t})\n", .{ path, err });
        return error.SkipZigTest;
    };
    defer std.testing.allocator.free(text);
    return tickets.Board.parse(std.testing.allocator, text);
}

fn railOf(b: *const tickets.Board, tab: Tab, deep: ?Deep, see: See) sheets.Sheet {
    var s: sheets.Sheet = undefined;
    s.reset();
    rail(&s, b, tab, deep, see);
    return s;
}

test "golden board: Making's rail is each open goal, then what stands alone; a goal's rows are its steps in its order" {
    var b = try goldenBoard();
    defer b.deinit();
    const s = railOf(&b, .making, null, .{});
    try std.testing.expectEqual(sheets.Kind.goal, s.rows[0].kind);
    try std.testing.expectEqual(@as(?u32, 1), s.rows[0].ticket);
    try std.testing.expectEqual(sheets.Kind.alone, s.rows[s.n - 1].kind);
    var words: Words = .{};
    const goal = describe(&b, s.rows[0], 0, &words);
    try std.testing.expectEqualStrings("The board has three tabs", goal.name);
    try std.testing.expectEqual(Mark.moving, goal.mark);
    try std.testing.expect(goal.bar and goal.total == 3);

    const steps = railOf(&b, .making, .{ .kind = .goal, .ticket = 1 }, .{});
    try std.testing.expectEqual(@as(usize, 3), steps.n);
    try std.testing.expectEqual(sheets.Kind.now, steps.rows[0].kind);
    try std.testing.expectEqual(@as(?u32, 2), steps.rows[0].ticket);
    try std.testing.expectEqual(@as(?u32, 4), steps.rows[1].ticket);
    try std.testing.expectEqual(sheets.Kind.step, steps.rows[2].kind);
    const waits = describe(&b, steps.rows[2], 0, &words);
    try std.testing.expectEqualStrings("waits on #2", waits.state);
    try std.testing.expectEqualStrings("Draw the Made tab", waits.name);
}

test "golden board: Want's rail is the ideas, then each repo's tickets in no goal and the backlog; a repo's rows are its tickets" {
    var b = try goldenBoard();
    defer b.deinit();
    const s = railOf(&b, .want, null, .{});
    try std.testing.expectEqual(sheets.Kind.head, s.rows[0].kind);
    var repo: ?usize = null;
    for (s.rows[0..s.n], 0..) |row, i| if (row.kind == .repo) {
        repo = i;
    };
    const at = repo orelse return error.NoRepo;
    try std.testing.expectEqualStrings("game", s.rows[at].text);
    try std.testing.expectEqual(sheets.Kind.shelf, s.rows[s.n - 1].kind);
    const todo = railOf(&b, .want, .{ .kind = .repo, .ticket = repoKey(s.rows[at].text), .item = s.rows[at].item }, .{});
    try std.testing.expectEqual(s.rows[at].count, todo.n);
    var has_nine = false;
    for (todo.rows[0..todo.n]) |row| {
        try std.testing.expectEqual(sheets.Kind.todo, row.kind);
        if (row.ticket == 9) has_nine = true;
    }
    try std.testing.expect(has_nine);
    // a repo is held by its name, not its place: one gone from the board leaves for the tab's things
    const gone = railOf(&b, .want, .{ .kind = .repo, .ticket = repoKey("no such repo"), .item = s.rows[at].item }, .{});
    try std.testing.expectEqual(sheets.Kind.head, gone.rows[0].kind);
}

test "golden board: Made's rail is each project's goals with what landed of them, then what landed in no goal; a goal holds its landed steps, a verdict in words only where there is one" {
    var b = try goldenBoard();
    defer b.deinit();
    const s = railOf(&b, .made, null, .{});
    // the golden board gains projects and rows: Ficciones' own rows are held, not the board's total
    try std.testing.expect(std.mem.startsWith(u8, s.rows[0].text, "landed · "));
    const at = for (s.rows[0..s.n], 0..) |row, i| {
        if (std.mem.eql(u8, row.text, "Ficciones")) break i;
    } else return error.NoFicciones;
    try std.testing.expect(at + 2 < s.n);
    var words: Words = .{};
    try std.testing.expectEqual(sheets.Kind.made_goal, s.rows[at + 1].kind);
    const goal = describe(&b, s.rows[at + 1], 0, &words);
    try std.testing.expectEqualStrings("Pasting works everywhere", goal.name);
    try std.testing.expectEqual(Mark.landed, goal.mark);
    try std.testing.expect(goal.bar and goal.done == 2 and goal.total == 2);
    try std.testing.expectEqualStrings("in no goal", s.rows[at + 2].text);
    const game = for (s.rows[at + 3 .. s.n]) |row| {
        if (row.ticket == 8) break true;
    } else false;
    try std.testing.expect(game);

    const steps = railOf(&b, .made, .{ .kind = .made_goal, .ticket = 5 }, .{});
    try std.testing.expectEqual(@as(usize, 2), steps.n);
    const tried = describe(&b, steps.rows[0], 0, &words);
    try std.testing.expectEqualStrings("A project has a run command", tried.name);
    try std.testing.expectEqual(Mark.works, tried.mark);
    try std.testing.expectEqualStrings("works", tried.state);
    const no_check = describe(&b, steps.rows[1], 0, &words);
    try std.testing.expectEqualStrings("", no_check.state);
    try std.testing.expectEqual(Mark.landed, no_check.mark);
}

test "a now row installing while its pane works another ticket says it was handed on" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":7,"repo":"arena","title":"Old","status":"try","stage":"installing","claimed_by":"%9"},
        \\{"id":8,"repo":"arena","title":"New","status":"doing","claimed_by":"%9"}],
        \\"plan":{"now":[{"ticket":7,"repo":"arena","title":"Old","state":"landing","stage":"installing","pane":"%9"},
        \\{"ticket":8,"repo":"arena","title":"New","state":"building","pane":"%9"}],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]}}}
    );
    defer b.deinit();
    var words: Words = .{};
    try std.testing.expectEqualStrings("handed on \u{2192} #8", describe(&b, .{ .kind = .now, .item = 0 }, 0, &words).state);
    try std.testing.expect(!std.mem.startsWith(u8, describe(&b, .{ .kind = .now, .item = 1 }, 0, &words).state, "handed on"));
}

test "a landed thing babylon's groups leave out is still listed, in no goal" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"made":[{"ticket":9,"repo":"arena","short":"newest"},{"ticket":7,"repo":"arena","short":"in a goal"}],
        \\"made_by_goal":[{"project":"P","goals":[{"id":5,"title":"g","total":1,"done":1,"steps":[{"ticket":7,"repo":"arena","short":"in a goal"}]}],"alone":[]}]}}
    );
    defer b.deinit();
    const s = railOf(&b, .made, null, .{});
    try std.testing.expectEqual(@as(usize, 4), s.n);
    try std.testing.expectEqual(sheets.Kind.made_goal, s.rows[1].kind);
    try std.testing.expectEqualStrings("in no goal", s.rows[2].text);
    try std.testing.expectEqual(@as(?u32, 9), s.rows[3].ticket);
}

test "golden board: the scope keeps the rail to its repos, and the find line to what holds it" {
    var b = try goldenBoard();
    defer b.deinit();
    const only_game = [_][]const u8{"game"};
    const want = railOf(&b, .want, null, .{ .repos = &only_game });
    for (want.rows[0..want.n]) |row| if (row.kind == .repo) try std.testing.expectEqualStrings("game", row.text);
    const made = railOf(&b, .made, null, .{ .repos = &only_game });
    try std.testing.expectEqual(@as(usize, 3), made.n);
    try std.testing.expectEqual(@as(?u32, 8), made.rows[2].ticket);
    const found = railOf(&b, .made, null, .{ .find = "clip" });
    try std.testing.expectEqual(@as(usize, 3), found.n);
    try std.testing.expectEqual(sheets.Kind.made_goal, found.rows[2].kind);
    const inside = railOf(&b, .made, .{ .kind = .made_goal, .ticket = 5 }, .{ .find = "clip" });
    try std.testing.expectEqual(@as(usize, 1), inside.n);
    try std.testing.expectEqual(@as(?u32, 6), inside.rows[0].ticket);
}

test "the tabs step round, Machine among them only where it shows, and only things with rows open" {
    try std.testing.expectEqual(Tab.made, Tab.making.step(true, false));
    try std.testing.expectEqual(Tab.lately, Tab.made.step(true, false));
    try std.testing.expectEqual(Tab.want, Tab.lately.step(true, false));
    try std.testing.expectEqual(Tab.lately, Tab.want.step(false, false));
    try std.testing.expectEqual(Tab.machine, Tab.lately.step(true, true));
    try std.testing.expectEqual(Tab.want, Tab.machine.step(true, true));
    try std.testing.expectEqual(Tab.machine, Tab.want.step(false, true));
    try std.testing.expect(opens(.goal) and opens(.repo) and !opens(.made) and !opens(.idea));
}

test "a goal's card sorts steps by what holds them: held next rows wait with why, parked ones are parked, and waits name the other goal" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"repo":"babylon","title":"A","status":"doing"},
        \\{"id":3,"repo":"babylon","title":"C","status":"todo","overlaps":[{"files":["a.ex"],"kind":"file","ticket":1}]},
        \\{"id":4,"repo":"arena","title":"D","status":"todo"},
        \\{"id":5,"repo":"arena","title":"E","status":"todo","parked":{"why":"paused until pipeline"}},
        \\{"id":6,"repo":"arena","title":"F","status":"todo"},
        \\{"id":7,"repo":"arena","title":"G","status":"todo","parked":{"why":"paused until pipeline"}}],
        \\"plan":{"now":[{"ticket":1,"repo":"babylon","title":"A","state":"landing"}],
        \\"next":[{"ticket":3,"repo":"babylon","title":"C","held":{"why":"overlap","by":1,"detail":""}},
        \\{"ticket":4,"repo":"arena","title":"D","held":{"why":"repo cap","by":8,"detail":"held by #8, #9"}},
        \\{"ticket":6,"repo":"arena","title":"F"}],
        \\"goals":[{"epic":10,"title":"landing queue","total":1,"landed":0,"steps":[{"ticket":1,"state":"landing"}]},
        \\{"epic":20,"title":"loose ends","total":3,"landed":0,"steps":[{"ticket":3,"state":"next"},{"ticket":4,"state":"next"},{"ticket":5,"state":"next"},{"ticket":6,"state":"next"}]},
        \\{"epic":30,"title":"asleep","total":1,"landed":0,"steps":[{"ticket":7,"state":"next"}]}],
        \\"landed_today":{"count":0,"newest":[]}}}
    );
    defer b.deinit();
    const given = b.plan().?;
    var words: Words = .{};

    const now: sheets.Row = .{ .kind = .now, .item = 0, .ticket = 1, .under = 10 };
    try std.testing.expectEqual(Part.landing, Part.of(&b, now, 0));

    const overlap: sheets.Row = .{ .kind = .next, .item = 0, .ticket = 3, .under = 20 };
    const held = describe(&b, overlap, 0, &words);
    try std.testing.expectEqual(Part.waiting, Part.of(&b, overlap, 0));
    try std.testing.expectEqualStrings("waits on #1", held.state);
    try std.testing.expectEqualStrings("landing queue", held.tag);
    try std.testing.expectEqualStrings("same files", held.note);

    const capped: sheets.Row = .{ .kind = .next, .item = 1, .ticket = 4, .under = 20 };
    try std.testing.expectEqual(Part.waiting, Part.of(&b, capped, 0));
    try std.testing.expectEqualStrings("repo cap \u{b7} held by #8, #9", describe(&b, capped, 0, &words).state);

    const parked: sheets.Row = .{ .kind = .step, .item = 1, .part = 2, .ticket = 5, .under = 20 };
    try std.testing.expectEqual(Part.parked, Part.of(&b, parked, 0));
    try std.testing.expectEqualStrings("paused until pipeline", describe(&b, parked, 0, &words).state);

    const free: sheets.Row = .{ .kind = .next, .item = 2, .ticket = 6, .under = 20 };
    try std.testing.expectEqual(Part.ready, Part.of(&b, free, 0));

    var out: [4]Hold = undefined;
    const up = holding(&b, given, 0, &out);
    try std.testing.expectEqual(@as(usize, 1), up.len);
    try std.testing.expectEqual(Hold{ .holder = 1, .held = 3, .goal = 1 }, up[0]);

    try std.testing.expectEqual(@as(?[]const u8, null), pausedWhy(given, &b, given.goals[1]));
    try std.testing.expectEqualStrings("paused until pipeline", pausedWhy(given, &b, given.goals[2]).?);
}

test "a row of Making's list is tagged with its own goal and stack step, not the goal it waits behind" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"repo":"babylon","title":"A","status":"doing"},
        \\{"id":3,"repo":"babylon","title":"C","status":"todo"},
        \\{"id":4,"repo":"babylon","title":"D","status":"todo"}],
        \\"plan":{"now":[],
        \\"next":[{"ticket":3,"repo":"babylon","title":"C","waits_on":[{"ticket":1}]},{"ticket":4,"repo":"babylon","title":"D"}],
        \\"goals":[{"epic":10,"title":"other","total":1,"landed":0,"steps":[{"ticket":1,"state":"next"}]},
        \\{"epic":20,"title":"mine","total":2,"landed":0,"stack":"one_session","steps":[{"ticket":4,"state":"next"},{"ticket":3,"state":"next"}]}],
        \\"landed_today":{"count":0,"newest":[]}}}
    );
    defer b.deinit();
    var words: Words = .{};
    const waiting = describe(&b, entryRow(b.plan().?, 3, null), 0, &words);
    try std.testing.expectEqualStrings("mine", waiting.tag);
    try std.testing.expectEqualStrings("step 2 of 2", waiting.note);
    try std.testing.expect(std.mem.startsWith(u8, waiting.state, "waits on #1") or std.mem.startsWith(u8, waiting.state, "after"));
    const free = describe(&b, entryRow(b.plan().?, 1, null), 0, &words);
    try std.testing.expectEqualStrings("other", free.tag);
    try std.testing.expectEqualStrings("", free.note);
}
