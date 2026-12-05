const std = @import("std");
const vt = @import("ghostty-vt");
const color = @import("color.zig");
const Pass = @import("pass.zig").Pass;
const sheets = @import("plan.zig");
const tabs = @import("tabs.zig");
const swarm = @import("swarm.zig");
const Allocator = std.mem.Allocator;

const quiet_s = 600;

/// What the Claude in a window not being looked at is doing: between turns with work of its own
/// running in the background, working, done and not yet looked at, waiting on an answer, or
/// stalled: its turn ended on an API error. In rising order of how much it wants looking at.
pub const Mark = enum { none, background, working, done, waiting, stalled };
/// What tmux saw in a window out of view: output, where `monitor-activity` is on, or a bell.
pub const Alert = enum { none, activity, bell };
/// Where the branch a window's panes are on stands in code review: landed, approved, in the
/// merge queue, or with changes requested. In rising order of how much it wants looking at.
pub const Review = enum {
    none,
    landed,
    reviewed,
    queued,
    changes,

    /// The state tmux's `review_state` gave as a number; anything else is `none`.
    pub fn of(n: u32) Review {
        return if (n <= @backingInt(Review.changes)) @fromBackingInt(@intCast(n)) else .none;
    }
};
pub const mode_flags = "#{{alternate_on}} #{{?cursor_flag,0,1}} #{{mouse_standard_flag}} #{{mouse_button_flag}} #{{mouse_all_flag}} #{{mouse_sgr_flag}}";
/// What to feed a pane's terminal for each of `mode_flags` that is 1, in the same order.
pub const mode_sets = [_][]const u8{ "\x1b[?1049h", "\x1b[?25l", "\x1b[?1000h", "\x1b[?1002h", "\x1b[?1003h", "\x1b[?1006h" };

pub const Pane = struct {
    id: u32,
    /// Where the pane sits in its window, in cells.
    x: u16 = 0,
    y: u16 = 0,
    term: vt.Terminal,
    stream: vt.TerminalStream,
    render: vt.RenderState = .empty,
    pass: Pass = .{},
    /// A pane's output is dropped until its captured screen has been fed in: the capture holds
    /// it. `wanted` again when arena comes back to a session, whose output it was not sent.
    seed: enum { wanted, asked, done } = .wanted,
    /// The `App.colors_known` this pane's colours were last told to tmux at, 0 for never.
    colors_told: u32 = 0,
    /// The colour of the border arena last set on it, none while tmux's own shows.
    frame: ?color.RGB = null,
    /// What the pane's program had set when last asked, by `mode_sets`.
    modes: [mode_sets.len]bool = @splat(false),

    pub fn create(gpa: Allocator, io: std.Io, id: u32, cols: u16, rows: u16) !*Pane {
        const pane = try gpa.create(Pane);
        errdefer gpa.destroy(pane);
        pane.* = .{
            .id = id,
            .term = try .init(io, gpa, .{ .cols = @max(1, cols), .rows = @max(1, rows), .max_scrollback_bytes = 8 << 20 }),
            .stream = undefined,
        };
        pane.stream = pane.term.vtStream();
        return pane;
    }

    pub fn destroy(pane: *Pane, gpa: Allocator) void {
        pane.pass.deinit(gpa);
        pane.render.deinit(gpa);
        pane.stream.deinit();
        pane.term.deinit(gpa);
        gpa.destroy(pane);
    }

    /// Feeds the pane's program's output to its terminal, as tmux would take it. Where a
    /// character has just filled the last column, tmux holds the cursor one past it, so a step
    /// back lands on the last column; this terminal, like xterm, steps to the one before.
    /// Programs under tmux draw by tmux's rule.
    pub fn feed(pane: *Pane, bytes: []const u8) void {
        var rest = bytes;
        while (std.mem.indexOfAny(u8, rest, "\x08\x1b")) |at| {
            pane.stream.nextSlice(rest[0..at]);
            rest = rest[at..];
            const cursor = &pane.term.screens.active.cursor;
            const back = backBy(rest);
            if (!cursor.pending_wrap or back.len == 0) {
                pane.stream.nextSlice(rest[0..1]);
                rest = rest[1..];
                continue;
            }
            cursor.pending_wrap = false;
            if (back.cells > 1) {
                var buf: [16]u8 = undefined;
                pane.stream.nextSlice(std.fmt.bufPrint(&buf, "\x1b[{d}D", .{back.cells - 1}) catch unreachable);
            }
            rest = rest[back.len..];
        }
        pane.stream.nextSlice(rest);
    }

    /// The step back `bytes` starts with, a backspace or `CSI n D`: its length, 0 when it is
    /// neither, and how many cells it goes.
    fn backBy(bytes: []const u8) struct { len: usize, cells: u16 } {
        if (bytes[0] == 0x08) return .{ .len = 1, .cells = 1 };
        if (!std.mem.startsWith(u8, bytes, "\x1b[")) return .{ .len = 0, .cells = 0 };
        var end: usize = 2;
        while (end < bytes.len and std.ascii.isDigit(bytes[end])) end += 1;
        if (end == bytes.len or bytes[end] != 'D') return .{ .len = 0, .cells = 0 };
        const cells = if (end == 2) 1 else std.fmt.parseInt(u16, bytes[2..end], 10) catch return .{ .len = 0, .cells = 0 };
        return .{ .len = end + 1, .cells = @max(1, cells) };
    }

    pub fn contains(pane: *const Pane, x: usize, y: usize) bool {
        return x >= pane.x and x < pane.x + pane.term.cols and y >= pane.y and y < pane.y + pane.term.rows;
    }
};

pub const Window = struct {
    id: u32,
    /// Its place in its session as tmux numbers it, the `2` of `arena:2`.
    index: u32 = 0,
    name: []u8 = &.{},
    panes: std.ArrayList(*Pane) = .empty,
    active: usize = 0,
    /// The size tmux has the window at, which is arena's column unless another client holds it.
    w: u16 = 0,
    h: u16 = 0,
    /// The size of a cell in pixels, as tmux tells the window's programs.
    cell_w: u16 = 16,
    cell_h: u16 = 32,
    /// The size arena last asked tmux for, so one tmux will not give is asked for once.
    asked_w: u16 = 0,
    asked_h: u16 = 0,
    /// The hundredths of the view its column is given, kept in tmux as @arena_width; 0 until
    /// it is made narrower or wider, when the column has the width every such one has.
    share: u8 = 0,
    /// The most pressing state of the Claudes in its panes, the one it had at the list before,
    /// null for a window new to arena, and the pane of the Claude it is marked by.
    claude: Mark = .none,
    /// A subagent of its did something in the last `stir_s`.
    stirring: bool = false,
    agent_pane: u32 = 0,
    review: Review = .none,
    alert: Alert = .none,
    listed: bool = false,
    /// About the Claude it is marked by, as its hook set it, 0 and empty where no hook has: when
    /// its state began and when it or a subagent of its last did anything, in seconds since the
    /// epoch, the tokens of its context and the share of its budget they are, as its status line
    /// set it, how long its last turn took, and its `Info` between tabs.
    since: u32 = 0,
    at: u32 = 0,
    tokens: u32 = 0,
    ctx: u32 = 0,
    took: u32 = 0,
    info: []u8 = &.{},

    pub const Info = enum { doing, prompt, title, said, branch, background, agents, path };

    pub fn text(win: *const Window, field: Info) []const u8 {
        var it = std.mem.splitScalar(u8, win.info, '\t');
        for (0..@backingInt(field)) |_| _ = it.next();
        return it.next() orelse "";
    }

    /// How many subagents its Claude has in the background.
    pub fn subs(win: *const Window) usize {
        const all = win.text(.agents);
        return if (all.len == 0) 0 else std.mem.countScalar(u8, all, '\x1f') + 1;
    }

    /// The description of the `index`th of them.
    pub fn sub(win: *const Window, index: usize) []const u8 {
        var it = std.mem.splitScalar(u8, win.text(.agents), '\x1f');
        for (0..index) |_| _ = it.next();
        return it.next() orelse "";
    }

    /// What a list of Claudes calls it: its conversation's title, or the window's name before
    /// it has one.
    pub fn label(win: *const Window) []const u8 {
        const title = win.text(.title);
        return if (title.len > 0) title else win.name;
    }

    /// What a list of Claudes says its session itself is doing, under it: the tool it is on or
    /// what it waits for, or the first line of its last answer; else what it was last asked.
    pub fn detail(win: *const Window) []const u8 {
        const now = switch (win.claude) {
            .working, .waiting => win.text(.doing),
            .background, .done, .stalled, .none => win.text(.said),
        };
        return if (now.len > 0) now else win.text(.prompt);
    }

    /// Whether a Claude runs in it, one done and looked at included.
    pub fn agent(win: *const Window) bool {
        return win.since != 0 or win.claude != .none;
    }

    pub fn know(win: *Window, gpa: Allocator, since: u32, tokens: u32, at: u32, took: u32, ctx: u32, info: []const u8) !void {
        gpa.free(win.info);
        win.info = &.{};
        win.since = since;
        win.tokens = tokens;
        win.at = at;
        win.took = took;
        win.ctx = ctx;
        win.info = try gpa.dupe(u8, info);
    }

    /// Whether it has been working with nothing heard from it, nor any subagent of its, for
    /// `quiet_s`: a tool hung, or a call that will not come back.
    pub fn quiet(win: *const Window, epoch: i64) bool {
        return win.claude == .working and win.at != 0 and epoch - win.at >= quiet_s;
    }

    pub fn activePane(win: *const Window) ?*Pane {
        return if (win.active < win.panes.items.len) win.panes.items[win.active] else null;
    }

    pub fn paneAt(win: *const Window, x: usize, y: usize) ?*Pane {
        for (win.panes.items) |pane| if (pane.contains(x, y)) return pane;
        return null;
    }

    pub fn destroy(win: *Window, gpa: Allocator) void {
        gpa.free(win.name);
        gpa.free(win.info);
        win.panes.deinit(gpa);
        gpa.destroy(win);
    }
};

pub const Session = struct {
    id: u32,
    name: []u8 = &.{},
    /// Its place in the order, as arena last left it in tmux; none for a session not yet moved.
    order: u32 = std.math.maxInt(u32),
    wins: std.ArrayList(*Window) = .empty,
    focus: usize = 0,
    scroll: i32 = 0,
    /// False until its strip has been put in place once, and again after a resize.
    placed: bool = false,
    /// Columns take the whole view, with no neighbour peeking.
    full: bool = false,
    /// Made by `columnRun` for the middle column's command: off the lists like the gate. Marked
    /// `@arena_column` in tmux, so it stays off them after arena restarts.
    column: bool = false,

    /// babylon's own session, where its pipeline runs gates: kept last, off the lists and the
    /// agents, and reached from the board.
    pub fn gate(s: *const Session) bool {
        return std.mem.eql(u8, s.name, "babylon-gate");
    }

    /// An orchestrator's session, the machine-wide `orchestrator` (`babylon orchestrator` starts
    /// it) or a project's `orchestrator-<project>`: kept off the lists with the gate.
    pub fn orchestrator(s: *const Session) bool {
        return std.mem.eql(u8, s.name, "orchestrator") or std.mem.startsWith(u8, s.name, "orchestrator-");
    }

    /// The session of `project`'s own orchestrator: its name lowercased, each run of other
    /// characters as one `-`, as babylon's `Orchestrator.name/1` makes it.
    pub fn orchestratorOf(s: *const Session, project: []const u8) bool {
        const prefix = "orchestrator-";
        if (!std.mem.startsWith(u8, s.name, prefix)) return false;
        const name = s.name[prefix.len..];
        var at: usize = 0;
        for (project, 0..) |p, i| {
            const want = if (std.ascii.isAlphanumeric(p)) std.ascii.toLower(p) else if (i > 0 and !std.ascii.isAlphanumeric(project[i - 1])) continue else '-';
            if (at == name.len or name[at] != want) return false;
            at += 1;
        }
        return at == name.len;
    }

    pub fn unlisted(s: *const Session) bool {
        return s.gate() or s.orchestrator() or s.column;
    }

    pub fn focused(s: *const Session) ?*Window {
        return if (s.focus < s.wins.items.len) s.wins.items[s.focus] else null;
    }
};

/// A box over the Swarm view: a session's card, or the question before one's record is deleted.
pub const SwarmBox = enum { none, session, confirm };

pub const HomeView = struct {
    /// Which has the keys and is lit: the board, or the orchestrator's column beside it.
    focus: enum { plan, orchestrator } = .plan,
    /// The column has the keys although a card is open beside it: a click on the column put them there.
    aside: bool = false,
    /// The session the human was in when arena went to the orchestrator's to have its window
    /// live beside the board: gone back to when the board closes or the side is folded.
    back: ?u32 = null,
    /// The Claudes ticket `giving_ticket` can be given to shown over the board, and the one picked.
    giving: ?usize = null,
    giving_ticket: u32 = 0,
    /// The ticket asking `into which goal?` in the middle column, and the place picked.
    into: ?u32 = null,
    into_pick: usize = 0,
    /// The ticket whose whole detail is shown over the board, and how far down it is scrolled.
    detail: ?u32 = null,
    detail_scroll: usize = 0,
    /// The card of the Your move item `App.item_id` names, an item with no ticket, is shown over
    /// the board; its text is scrolled with `detail_scroll`.
    item_open: bool = false,
    /// The repos view fills the middle column: the repo picked, whether the right side (the
    /// repo's status, worktrees and commits) has the keys, the section and the row picked in each
    /// section, whether a diff is shown, and `A` asking to push all.
    repos: bool = false,
    repos_pick: usize = 0,
    repos_in: bool = false,
    repos_section: u8 = 0,
    repos_file: usize = 0,
    repos_tree: usize = 0,
    repos_commit: usize = 0,
    repos_diff: bool = false,
    repos_confirm: bool = false,
    /// The pane of the Claude shown live in the middle column, and whether the column has turned
    /// to its ticket's changes. Typing into it is insert mode, `App.normal` false.
    claude: ?u32 = null,
    claude_diff: bool = false,
    /// The Claudes list fills the middle column, and the one picked in it.
    claudes: bool = false,
    claudes_pick: usize = 0,
    /// The Claudes with no ticket, folded into one line of the list, are opened under it.
    claudes_others: bool = false,
    /// The list of what the orchestrator decided for the human fills the middle column, and the one picked.
    decided: bool = false,
    decided_pick: usize = 0,
    /// The landing queue fills the middle column, and the ticket picked in it.
    landing: bool = false,
    landing_pick: usize = 0,
    /// A landed ticket's body is unfolded: it is one `space` away behind its checks.
    body_open: bool = false,

    /// The modal shows its ticket's open ask, not its try sheet: the ticket's ask row opened it.
    ask_first: bool = false,
    /// The option of the modal's open ask that ⏎ answers, from 1.
    ask_pick: u8 = 1,
    /// Of the modal's open interview: the question the digits pick for, and each question's picked option from 1 (0: its recommended).
    q_pick: u8 = 0,
    picks: u64 = 0,
    /// The check of the modal's to-try ticket that `y` and `n` act on, from 1.
    check_pick: u8 = 1,
    /// The modal's to-try ticket has its `details ▸` row open: its body, stage and facts shown.
    details: bool = false,
    /// The subagent of the modal's Claude that ⏎ shows, from 1; 0 while none is picked and ⏎ goes there.
    sub_pick: u8 = 0,
    /// The open modal is that ticket's gate run, not its detail; and `W` has asked whether to
    /// withdraw it.
    gate: bool = false,
    /// The gate stage picked to read, as an index of `gate_stages`; none follows the running one.
    gate_pick: ?u8 = null,
    withdrawing: bool = false,
    /// `<` on a done card's modal has asked whether to reopen it.
    reopening: bool = false,
    /// `R` on a card, or on a decided row, has asked whether to reopen this ask (by its id).
    reopening_ask: ?u32 = null,
    /// The open card's ask answered from it, and its ticket: the card stays open until babylon
    /// takes it, to say a refusal over the picks.
    answering: ?u32 = null,
    answering_ticket: u32 = 0,
    /// The settings card shown over the board, and the row picked.
    settings_pick: ?usize = null,
    /// The `+ goal` modal is over the plan; what it holds is `App.goal`.
    goal_open: bool = false,
    /// A draft's modal is over the board: its epic, the step picked, and whether the keys were in
    /// the orchestrator's column when it opened.
    draft: ?u32 = null,
    draft_pick: usize = 0,
    draft_from_column: bool = false,
    /// The keys were in the orchestrator's column when it opened, and go back there.
    settings_from_column: bool = false,
    settings_normal: bool = false,
    /// The board's keys shown over it, until the next key.
    help: bool = false,
    /// What the head's marks and the plan's odd words mean, boxed as the keys are.
    legend: bool = false,
    /// The feed's pick, by its place: Your move's items, then next's and auto's line, then
    /// landing's tickets, then building's.
    pick: usize = 0,
    /// The plan's pick among its rows that can be picked: Needs you's items, then the rail's.
    plan_pick: usize = 0,
    /// The tab of the plan shown, and each tab's pick among its rail's rows, kept for when it is
    /// back.
    tab: tabs.Tab = .making,
    want_pick: usize = 0,
    /// The pick on the lanes board, which Want draws when babylon sends lanes.
    lane_at: usize = 0,
    lane_place: usize = 0,
    /// How many rows the detail band under the lanes is scrolled; it starts over with each pick.
    band_top: usize = 0,
    making_pick: usize = 0,
    made_pick: usize = 0,
    lately_pick: usize = 0,
    machine_pick: usize = 0,
    /// The thing gone right into, whose rows are the rail: its kind, ticket and place, and the
    /// pick among the tab's things to come back to.
    deep: bool = false,
    deep_kind: sheets.Kind = .goal,
    deep_ticket: ?u32 = null,
    deep_item: usize = 0,
    deep_back: usize = 0,
    /// What every window of the plan is narrowed to: 0 for all, else its place from 1 in the
    /// board's projects, or in its repos when it has no project.
    plan_repo: usize = 0,
    /// Making's repo row: 0 for all of the scope, else the place from 1 of the repo its panels
    /// are narrowed to.
    making_repo: usize = 0,
    /// The goal Making's counts and list are narrowed to, by its epic (0 for everything): the goal
    /// last picked in the goals panel, which stays that goal when the repo row or the board changes
    /// the panel's lines.
    making_goal: u32 = 0,
    /// A Swarm or Solo project's view: the panel the keys are in, each panel's pick, whether the
    /// bottom pane's list has the keys (`swarm_item` its pick), and the made file read over the view
    /// (its place in the project's made list, plus one) with how far down it is scrolled.
    swarm_panel: swarm.Panel = .made,
    swarm_made: usize = 0,
    swarm_running: usize = 0,
    swarm_needs: usize = 0,
    swarm_sessions: usize = 0,
    swarm_deep: bool = false,
    swarm_item: usize = 0,
    /// The made file read over the view, by a hash of its path (0 none): the list moves under it.
    swarm_read: u64 = 0,
    swarm_scroll: usize = 0,
    /// The sessions panel lists the archived ones (`swarm_arch` the pick), or a box lies over the view.
    swarm_archived: bool = false,
    swarm_arch: usize = 0,
    swarm_box: SwarmBox = .none,
    /// The scope chip's dropdown is open, its keys on row `scope_row` (0 all, then the picker's).
    scope_open: bool = false,
    scope_row: usize = 0,
    /// At home with the room of half a screen: the orchestrator's column alone, else the plan
    /// or the board alone.
    alone: bool = true,

    /// Whether a box sits in the middle column, beside Plan rather than over it.
    pub fn columnOpen(view: HomeView) bool {
        return view.claudes or view.decided or view.landing or view.claude != null or view.detail != null or view.item_open or view.repos or view.giving != null or view.into != null or view.settings_pick != null or view.goal_open or view.draft != null;
    }

    /// Whether a box lies over the board, the keys its own.
    pub fn boxed(view: HomeView) bool {
        return view.help or view.legend or view.claudes or view.decided or view.landing or view.claude != null or view.detail != null or view.item_open or view.repos or view.giving != null or view.into != null or view.settings_pick != null or view.goal_open or view.draft != null;
    }

    pub fn lanePick(view: HomeView) sheets.LanePick {
        return .{ .lane = view.lane_at, .index = view.lane_place };
    }

    pub fn setLanePick(view: *HomeView, pick: sheets.LanePick) void {
        view.lane_at = pick.lane;
        view.lane_place = pick.index;
        view.band_top = 0;
    }

    /// The thing gone right into, while the rail is its rows.
    pub fn deepThing(view: HomeView) ?tabs.Deep {
        return if (view.deep) .{ .kind = view.deep_kind, .ticket = view.deep_ticket, .item = view.deep_item } else null;
    }

    /// The pick of Swarm panel `panel`.
    pub fn swarmPick(view: *HomeView, panel: swarm.Panel) *usize {
        return switch (panel) {
            .made => &view.swarm_made,
            .running => &view.swarm_running,
            .needs => &view.swarm_needs,
            .sessions => &view.swarm_sessions,
        };
    }

    /// The Swarm view back at its first panel and first rows, nothing read.
    pub fn swarmReset(view: *HomeView) void {
        view.swarm_panel = .made;
        view.swarm_made = 0;
        view.swarm_running = 0;
        view.swarm_needs = 0;
        view.swarm_sessions = 0;
        view.swarm_deep = false;
        view.swarm_item = 0;
        view.swarm_read = 0;
        view.swarm_scroll = 0;
        view.swarm_archived = false;
        view.swarm_arch = 0;
        view.swarm_box = .none;
    }

    /// Where tab `tab` keeps its pick while another is shown.
    pub fn tabPick(view: *HomeView, tab: tabs.Tab) *usize {
        return switch (tab) {
            .want => &view.want_pick,
            .making => &view.making_pick,
            .made => &view.made_pick,
            .lately => &view.lately_pick,
            .machine => &view.machine_pick,
        };
    }
};
