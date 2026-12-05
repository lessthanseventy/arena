const std = @import("std");
const vt = @import("ghostty-vt");
const control = @import("control.zig");
const text_mod = @import("text.zig");
const queues = @import("queues.zig");
const layout = @import("layout.zig");
const keys = @import("keys.zig");
const menu = @import("menu.zig");
const leader = @import("leader.zig");
const color = @import("color.zig");
const Theme = @import("theme.zig").Theme;
const Roles = @import("theme.zig").Roles;
const Pass = @import("pass.zig").Pass;
const tickets = @import("board.zig");
const feed = @import("feed.zig");
const goal_modal = @import("goal.zig");
const sheets = @import("plan.zig");
const grab_mod = @import("grab.zig");
const parts = @import("parts.zig");
const capture = @import("report.zig");
const model = @import("model.zig");
const menard_feed = @import("menard_feed.zig");
const Pane = model.Pane;
const Window = model.Window;
const Session = model.Session;
const HomeView = model.HomeView;
const Mark = model.Mark;
const Alert = model.Alert;
const Review = model.Review;
const mode_flags = model.mode_flags;
const mode_sets = model.mode_sets;
const draw = @import("draw.zig");
const draw_plan = @import("draw_plan.zig");
const win_feed = @import("win_feed.zig");
const win_repos = @import("win_repos.zig");
const win_session = @import("win_session.zig");
const win_into = @import("win_into.zig");
const win_detail = @import("win_detail.zig");
const win_move = @import("win_move.zig");
const win_foot = @import("win_foot.zig");
const win_top = @import("win_top.zig");
const runcheck = @import("runcheck.zig");
const win_now = @import("win_now.zig");
const win_decided = @import("win_decided.zig");
const win_landing = @import("win_landing.zig");
const win_scope = @import("win_scope.zig");
const build_options = @import("build_options");
const mouse = @import("mouse.zig");
const plan_ctl = @import("plan_ctl.zig");
const modal_ctl = @import("modal_ctl.zig");
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;

pub const history_lines = 5000;
/// How long the pointer or the pick rests on a ticket or a Claude before a peek opens, and how often an open one is drawn again.
const look_ms = 400;
const look_live_ms = 500;
const claude_live_ms = 1000;
pub const stir_s = 60;
/// A tmux `run-shell -b` of `cmd` whose output and failure tmux never shows: either would open view
/// mode on a pane, which swallows every key typed to it. What it prints, a refusal, goes to a
/// notification.
pub fn captured(comptime cmd: []const u8) []const u8 {
    return "run-shell -b \"out=\\$(" ++ cmd ++ " 2>&1) || " ++
        "{{ command -v notify-send && notify-send -a arena -- \\\"\\$out\\\"; }} >/dev/null 2>&1; :\"";
}

/// A tmux `run-shell -b` of `cmd`, a job that leaves its answer in a file, with nothing it prints
/// and no failure reaching tmux: tmux shows either, `'cmd' returned 1` with no output at all, as
/// view mode on a pane, where a key typed to the pane is taken as copy mode's and `t` waits forever
/// on a prompt no control client answers. A `cd` to a repo not there fails, or a `mv` of a part a
/// new arena swept.
pub fn silent(comptime cmd: []const u8) []const u8 {
    return "run-shell -b \"(" ++ cmd ++ ") >/dev/null 2>&1; :\"";
}

fn runJob(comptime job: []const u8) !void {
    const quoted = comptime std.fmt.comptimePrint(job, .{});
    // no notify-send, nor any command, so a failure is the job's own and sends no notification
    var shell: [quoted.len + 32]u8 = undefined;
    var n: usize = 0;
    for ("PATH=/nonexistent-arena; ") |c| {
        shell[n] = c;
        n += 1;
    }
    var i: usize = "run-shell -b \"".len;
    while (i < quoted.len - 1) : (i += 1) {
        if (quoted[i] == '\\') i += 1;
        shell[n] = quoted[i];
        n += 1;
    }
    const ran = try std.process.run(std.testing.allocator, std.testing.io, .{ .argv = &.{ "sh", "-c", shell[0..n] } });
    defer std.testing.allocator.free(ran.stdout);
    defer std.testing.allocator.free(ran.stderr);
    try std.testing.expectEqualStrings("", ran.stdout);
    try std.testing.expectEqualStrings("", ran.stderr);
    try std.testing.expect(ran.term.success());
}

test silent {
    try runJob(silent("cd /nonexistent-arena && mv '/nonexistent-arena/x.part' '/nonexistent-arena/x'; mv '/nonexistent-arena/y.part' '/nonexistent-arena/y'"));
}

test captured {
    try runJob(captured("false"));
}

/// How long arena keeps trying to have a Claude show a subagent, how long it leaves a key to be
/// drawn before it reads the screen again, and how many Downs it sends to reach the list.
const pick_ms = 3000;
/// How long the auto switch, asked "turn off?", waits for the second click.
pub const auto_confirm_ms = 3000;
const pick_key_ms = 150;
const pick_downs = 3;
pub const max_tabs = 32;
pub const tab_name = 16;

/// The least and the most of the view a window's column is given, in hundredths, and how much
/// one press of narrower or wider changes it.
const min_share = 20;
pub const max_share = 100;
const share_step = 10;

pub const Pending = union(enum) {
    ignore,
    switched,
    sessions,
    panes,
    modes: u32,
    capture: u32,
    cursor: u32,
    /// A command started in a session of its own to be shown in the middle column, answered by
    /// its pane and session: the session is closed with the column, or `column_keep` left running.
    column_kill,
    column_keep,
};

/// The cards a column of the board can hold, and the repos it can be narrowed to.
pub const max_cards = 256;
pub const max_ask_options = 9;
/// The Claudes a card can be given to, each picked by its number.
pub const give_rows = 9;
pub const max_repos = 32;
/// The orchestrator's column's width beside the board, kept to 2/5 of the width.
pub const side_w = 60;

pub fn anyKey(pressed: []const u8, names: []const []const u8) bool {
    for (names) |name| if (std.mem.eql(u8, pressed, name)) return true;
    return false;
}

/// The keys that move a list's pick one row, whichever screen it is on.
pub fn isDown(key: []const u8) bool {
    return anyKey(key, &.{ "j", "\x1b[B", "\x1bOB" });
}

pub fn isUp(key: []const u8) bool {
    return anyKey(key, &.{ "k", "\x1b[A", "\x1bOA" });
}

pub fn isOpen(key: []const u8) bool {
    return anyKey(key, &.{"\r"});
}

pub fn isBack(key: []const u8) bool {
    return anyKey(key, &.{ "\x1b", "q" });
}

/// `pick` after `key`, held inside a list of `len` rows.
pub fn movedPick(pick: anytype, len: usize, key: []const u8) @TypeOf(pick) {
    if (isDown(key)) return @intCast(@min(@as(usize, pick) + 1, len -| 1));
    if (isUp(key)) return pick -| 1;
    return pick;
}

/// A repos-view git request: its detail file's id and the hash of the repo it asked about.
pub const RepoAsk = struct { id: u32, repo: u64, dropped: bool = false };
/// A repo's answer from git; `stray` is read from it once, when it arrives, as the plan's head
/// asks on every redraw.
pub const RepoGit = struct { name: [48]u8, len: u8, text: []u8, bad: bool = false, stray: bool = false };
pub const StatusAsk = struct { repo: u64, at: i64 };
/// The files a commit changed, as a hovered commit's peek asked for them: `text` is null until the answer.
pub const CommitFiles = struct { repo: [48]u8, repo_len: u8, sha: [40]u8, sha_len: u8, text: ?[]u8 = null };

pub const App = struct {
    gpa: Allocator,
    io: std.Io,
    tmux_in: std.Io.File,
    /// What is still to be written to tmux.
    to_tmux: std.ArrayList(u8) = .empty,
    sessions: std.ArrayList(*Session) = .empty,
    current: ?u32 = null,
    /// The session being left while its strip slides out.
    prev: ?u32 = null,
    /// The way the next session change goes, when arena asked for it: 1 down, -1 up.
    slide: i32 = 0,
    /// Rows the current strip still has to travel to its place.
    yoff: i32 = 0,
    menu: ?menu.Menu = null,
    /// A name being typed, over everything else.
    prompt: ?menu.Prompt = null,
    goal: goal_modal.Modal = .{},
    /// What the board is narrowed to by `/`, kept after Enter.
    find: [200]u8 = undefined,
    find_len: usize = 0,
    /// `babylon session list PROJECT --archived`, one session a line, while the archived are shown.
    kept_arch: [4096]u8 = undefined,
    kept_arch_len: usize = 0,
    /// The window picked in the overview, while it is open in place of the strip.
    overview: ?Spot = null,
    /// babylon's board, as its file was last read; null while there is none.
    board: ?tickets.Board = null,
    /// The board while it is open in place of the strip.
    home: ?HomeView = null,
    /// The orchestrator was asked to start: gone to as soon as its session shows, unless the human
    /// has gone somewhere else first.
    orchestrating: bool = false,
    /// The session arena last asked tmux to switch to, until tmux says it is there, and how many
    /// switches tmux has yet to answer.
    heading: ?u32 = null,
    switches: u32 = 0,
    /// The orchestrator's column was folded away: the board opens without it until it is unfolded.
    side_folded: bool = false,
    /// The drawer's top pane: the tab shown, the pulse's pick and its first row shown (0 is the
    /// newest), and the human's offset from UTC in seconds, for the pulse's clock.
    top_tab: win_top.Tab = .pulse,
    pulse_pick: usize = 0,
    pulse_top: usize = 0,
    utc_offset: i64 = 0,

    /// The pointer is on the row under the strip, which then has the windows' names for dots.
    over_dots: bool = false,
    /// Normal mode: keys drive arena and none is typed into a pane. Only held while nothing lies
    /// over the strip, or the orchestrator's column beside the board is focused; otherwise the
    /// overlay is the mode.
    normal: bool = false,

    /// The popup over the strip in normal mode, which holds the keys while it is open.
    popup: ?Popup = null,
    /// The digits typed after `#` in normal mode, a ticket's number to open, while one is being typed.
    hash: [8]u8 = undefined,
    hash_len: ?u8 = null,

    /// The peek open, what the pointer rests on and since when, what Esc put away, where the
    /// pointer was as it opened, and when it was last drawn.
    look: ?Look = null,
    look_rest: ?Look = null,
    look_at: i64 = 0,
    /// How long a rest takes to open a peek; the e2e lengthens it past what its captures take.
    look_after: i64 = look_ms,
    /// How long a move in next or in a lane can be put back, and the foot says so; the e2e lengthens it past what its steps take.
    undo_ms: i64 = 5000,
    look_off: ?Look = null,
    look_here: ?struct { x: u16, y: u16 } = null,
    look_drawn: i64 = 0,
    /// The ref the keys are on, by its place among the frame's refs; ⏎ goes to it, space peeks it.
    ref_on: ?usize = null,
    /// When the Claude in the middle column had its screen captured last.
    claude_at: i64 = 0,
    /// A command's pane started for the middle column, opened there once tmux lists it; and the
    /// session closed with the column, when it is arena's to close.
    column_want: ?ColumnWant = null,
    column_own: ?u32 = null,
    /// The window of a session arena is not attached to that was given the column's size with
    /// `resize-window`, and the size it had, until the column lets it go.
    column_sized: ?struct { id: u32, w: u16, h: u16 } = null,
    /// A cell's size in pixels, as the terminal says it: none from one that does not.
    cell_w: u16 = 0,
    cell_h: u16 = 0,
    /// The picked landed thing's pictures.
    pics: [@import("picture.zig").max]@import("picture.zig").Pic = undefined,
    pics_n: usize = 0,
    /// Where the frame being drawn wants each picture, and where the terminal has it.
    pic_want: [@import("picture.zig").max]?@import("picture.zig").Place = @splat(null),
    pic_shown: [@import("picture.zig").max]?@import("picture.zig").Place = @splat(null),
    /// The orchestrator's window while arena holds its size itself, tmux's `window-size` off it.
    orch_sized: ?u32 = null,
    /// Set when the session's current window changed in tmux, so focus goes to it when listed.
    follow_active: bool = false,
    palette: color.Palette = .{},
    theme: ?Theme = null,
    /// The ticket the plan and the feed light dim for each other, set by `settleLit` each frame.
    lit_ticket: ?u32 = null,
    /// Workbench's roles from the same palette; none draws the board's header in the terminal's own colours.
    roles: ?Roles = null,
    /// Off under ARENA_REDUCED_MOTION: the border stands still and strips jump.
    motion: bool = true,
    /// Whether Plan's top line is the statusline's chips; a seam for tests, as `parts.live_glyphs`.
    statusline: bool = parts.live_glyphs,
    phase: f32 = 0,
    term_w: u16 = 80,
    /// The strip's width: the terminal's, or with the orchestrator beside the board, its window's.
    view_w: u16 = 80,
    /// The strip's height: the terminal's, less the row of dots under it.
    view_h: u16 = 23,
    pending: std.ArrayList(Pending) = .empty,
    /// When tmux last answered with a command still unanswered, or when the first such was sent.
    unanswered_since: ?i64 = null,
    /// The open reply's guard, its time and number, which its end repeats.
    guard: std.ArrayList(u8) = .empty,
    in_block: bool = false,
    /// Whether the open reply answers a command arena sent: tmux also writes replies to
    /// commands it ran itself for the client, as the attach, which answer nothing pending.
    block_mine: bool = false,
    block: std.ArrayList(u8) = .empty,
    /// The text of the ticket the board shows the detail of, as babylon gave it.
    detail: std.ArrayList(u8) = .empty,
    /// Where babylon keeps its board file, and where a card's detail is written to be read.
    board_dir: ?[]const u8 = null,
    /// Where the hooks keep each session's record, and the last of what menard said of its work.
    sessions_dir: ?[]const u8 = null,
    menard: std.ArrayList(menard_feed.Entry) = .empty,
    /// The menard run `x` has asked to cancel, until the feed says it ended.
    cancelling: u32 = 0,
    /// The directory that holds each repo's checkout, where a doc named by a repo is read from.
    projects_dir: ?[]const u8 = null,
    /// The tickets whose detail babylon was asked to write and arena has yet to take in.
    detail_asked: std.ArrayList(u32) = .empty,
    /// Counts the asks for a ticket's text, so each writes its own part file: two for one ticket
    /// share a path, and an older one's `mv` would publish the newer one's file still empty.
    ask_seq: u32 = 0,
    /// The ticket whose words the plan's right side shows under its fields, 0 for none, and those
    /// words once babylon has written them: empty while they are on their way.
    side_of: u32 = 0,
    /// The tickets Making's review pane reads with `babylon show`, what they said, and the pane's pick and scroll.
    review: @import("review.zig").State = .{},
    /// The rows the plan's right pane is scrolled down, the thing it was scrolled for, a
    /// page of it, and whether the last frame left rows of it below the pane.
    side_scroll: usize = 0,
    /// The line of the next picture a page down would cut or pass: the page stops there.
    side_stop: ?usize = null,
    side_scroll_of: u64 = 0,
    side_page: usize = 1,
    side_more: bool = false,
    /// The first row the wheel scrolled each of Making's panels, then the list (or the board's
    /// rail), to; held only while the plan's pick is `wheel_pick`, so a key that moves it takes
    /// the view back to following it.
    wheel_top: [16]?usize = @splat(null),
    wheel_pick: usize = 0,
    side: std.ArrayList(u8) = .empty,
    /// The repos view's git requests not yet taken in, the latest of each repo (by name hash).
    repos_asked: std.ArrayList(RepoAsk) = .empty,
    /// The id of the repos view's latest git request, each with its own detail file: only that
    /// one's answer is read, so a slower earlier answer cannot show.
    repos_req: u32 = 0,
    /// The pushes run from the repos view and not yet answered, as `repos:<repo>:<commits>`, and
    /// what the view says of the last.
    repos_pushing: std.ArrayList([]u8) = .empty,
    /// What git answered of each repo (see win_repos.zig), once asked, and when to ask again.
    repo_git: [max_repos]RepoGit = undefined,
    repo_git_n: usize = 0,
    status_out: [max_repos]StatusAsk = undefined,
    status_out_n: usize = 0,
    repos_next: i64 = 0,
    /// The commits whose files were asked for, the oldest first.
    commit_files: std.ArrayList(CommitFiles) = .empty,
    /// What in the repos view the pointer is on (see `win_repos.hovered`), to redraw when it changes.
    repos_hover: u64 = 0,
    repos_said: [160]u8 = undefined,
    repos_said_len: usize = 0,
    repos_bad: bool = false,
    item_id: [96]u8 = undefined,
    item_id_len: usize = 0,
    /// The plan as it was when its pick was last on something other than a need: where the human
    /// goes back to when the last need is settled.
    came_from: ?model.HomeView = null,
    /// The subagent a click on its row asked its Claude to show.
    pick: ?Pick = null,
    want_list: bool = true,
    listing: bool = false,
    listed: bool = false,
    dirty: bool = true,
    quit: bool = false,
    /// The strip's normal-mode keys shown over it, until the next key.
    strip_help: bool = false,
    /// The open leader menu's items and heading: `menu.items` and `menu.title` point in here.
    leader_items: [leader.max]menu.Item = undefined,
    leader_title: [96]u8 = undefined,
    /// The last command sent to babylon, said on the plan's foot until `sent_until`.
    sent: [120]u8 = undefined,
    sent_len: usize = 0,
    sent_until: i64 = 0,
    /// babylon's refusal of the last command the plan sent it, whole, until the next key.
    sent_refused: ?[]u8 = null,
    /// What the plan asks before it sends: a close, a withdraw or a reopen to confirm, a
    /// priority to choose. The next key answers it.
    asking: ?Asking = null,
    /// The Machine tab's actions and their runs.
    actions: @import("actions.zig").Set = .{},
    /// How to take back the last thing the plan sent, and what the menu calls it.
    undo: ?Undo = null,
    /// tmux ended the client, as it does when the session it was on ends.
    ended: bool = false,
    /// Milliseconds on a clock that only goes forward, set each turn of the loop.
    now: i64 = 0,
    /// Until when a click on the auto switch, which has asked "turn off?", is answered by a second.
    auto_armed_until: i64 = 0,
    /// Seconds since the epoch, set each turn of the loop.
    epoch: i64 = 0,
    /// The machine's load and heat as the board has said them, for the sparklines.
    load_seen: parts.Samples(12) = .{},
    heat_seen: parts.Samples(12) = .{},
    /// The machine's load, read from the kernel every few seconds; none until read.
    load: ?queues.Load = null,
    /// Whether the terminal has focus, from its focus reports.
    term_focus: bool = true,
    /// The pane `@arena_insert` is set on, and the second it was last set, while the human types into it.
    insert_pane: ?u32 = null,
    insert_at: i64 = 0,
    /// When a lone esc was held for a working Claude; a second within `esc_again_ms` sends it.
    esc_held_at: ?i64 = null,

    /// babylon's refusals of what the feed ran for its items, said in their place.
    refusals: std.ArrayList(feed.Refusal) = .empty,
    /// The actions babylon has not answered yet.
    flights: [8]feed.Flight = undefined,
    flights_n: usize = 0,
    /// Whether the input being handled is the mouse's.
    by_mouse: bool = false,
    /// The check whose commands `r` showed, for ⏎ to run.
    check_ask: ?CheckAsk = null,
    /// The checks run in a window of their own, the newest of a check last.
    check_runs: std.ArrayList(CheckRun) = .empty,
    /// Babylon's port refused a connection when last probed: the board shown is the last one read.
    babylon_down: bool = false,
    /// Why the board file last read gave no board.
    board_error: ?anyerror = null,
    /// The foot says babylon's board file could not be read or parsed and the last good one stays.
    board_kept: bool = false,
    /// The name of the plan's pick on the last board that had it, so a board that failed or
    /// lists no projects does not reset it.
    scope_kept: [64]u8 = undefined,
    scope_kept_len: usize = 0,
    /// babylon's refusal of the board's start, drawn on the card's action row until the next key.
    start_refused: ?[]u8 = null,
    /// What babylon said of the last report filed, drawn on the bottom row until the next key.
    report_said: ?[]u8 = null,
    report_failed: bool = false,
    /// When `report_said` goes by itself, in `now`'s milliseconds; 0 for one that stays until a key.
    report_until: i64 = 0,
    /// The last move in next, for `u` to put back until `until`: the ticket and its place (from 1)
    /// before it.
    next_undo: ?struct { ticket: u32, at: usize, until: i64 } = null,
    /// The last move on the lanes board, for `u` to put back until `until`.
    lane_undo: ?LaneUndo = null,
    /// What the held left button is moving: the line after a pane, to resize it, a window by
    /// its title, along the strip.
    drag: union(enum) {
        none,
        divider: struct { pane: u32, upright: bool, asked: i32 = -1 },
        title: u32,
        /// A window by its picture in the overview.
        thumb: u32,
        /// Text being selected in a pane, from the cell of it the button went down on.
        select: struct { pane: u32, x: u16, y: u16 },
        /// A click that focused a window: its program gets none of it, not even the let go.
        focus,
        /// A card, or a lane's head (place 0), of the lanes board by where it was picked up.
        card: @import("plan.zig").LanePick,
    } = .none,
    /// The session the open menu asks about closing.
    doomed: u32 = 0,
    /// The pointer's shape, and whether the next frame is to tell the terminal of it.
    shape: []const u8 = "default",
    shape_due: bool = false,
    /// Whether the terminal has been asked to send Shift+Enter and Ctrl+Enter as their own keys:
    /// an open words modal reads the first as a new line, and a pane typed into gets both.
    words_keys: bool = false,
    /// The text of the window drawn over the rest, and what the mouse has picked of it.
    grab: grab_mod.Grab = .{},
    /// Where the mouse last was.
    pointer: struct { x: u16 = 0, y: u16 = 0 } = .{},
    /// The last input, for a report.
    trail: capture.Trail = .{},
    /// What a report in the making holds, taken when its key was pressed: the summary is the
    /// first `report_summary_len` bytes.
    report_text: []u8 = &.{},
    report_summary_len: usize = 0,
    /// Where reports are saved; none when there is no home to keep them in.
    reports_dir: ?[]const u8 = null,
    /// The ticket of the plan row the pointer is over, to light its step line on an open stack card.
    plan_hover_ticket: ?u32 = null,
    /// Where the ref under the pointer starts, to redraw its underline when it changes.
    ref_hover: ?u32 = null,
    /// Bytes for the terminal arena runs in, written inside the next frame.
    out: std.ArrayList(u8) = .empty,
    /// A piece of a pane's output without what it passes to the terminal, between `Pass` and the pane.
    plain: std.ArrayList(u8) = .empty,
    /// Whether the terminal draws text at more than one size; false until its answers say so.
    sized_text: bool = false,
    /// The goal heads of Making's list the human opened or closed, per filter, while arena runs.
    folds: @import("making.zig").Folds = .{},
    /// The cursor columns answered to `keys.size_probe` so far, and how many.
    probe_cols: [3]u16 = .{ 0, 0, 0 },
    probe_seen: u8 = 3,
    /// The pane that last sent a graphics command, which the terminal's replies go back to: the
    /// terminal does not say which pane asked.
    asker: u32 = std.math.maxInt(u32),
    /// Counts the terminal's answers for its foreground and background; 0 until the first.
    colors_known: u32 = 0,
    /// The name last clicked, a window's or a session's, and when.
    clicked: ?Name = null,
    clicked_at: i64 = 0,
    nav_at: i64 = 0,
    /// When the wheel last went up or down.
    vertical_at: i64 = 0,
    /// The swipe going sideways now: when its last event came, how far it has gone, signed, and
    /// whether it has stepped.
    sideways_at: i64 = 0,
    sideways_run: i32 = 0,
    swiped: bool = false,

    pub fn deinit(app: *App) void {
        for (app.sessions.items) |s| app.destroySession(s);
        app.sessions.deinit(app.gpa);
        app.pending.deinit(app.gpa);
        app.block.deinit(app.gpa);
        app.detail.deinit(app.gpa);
        app.menard.deinit(app.gpa);
        app.side.deinit(app.gpa);
        app.review.deinit();
        app.to_tmux.deinit(app.gpa);
        app.grab.deinit(app.gpa);
        app.detail_asked.deinit(app.gpa);
        app.repos_asked.deinit(app.gpa);
        for (app.repo_git[0..app.repo_git_n]) |g| app.gpa.free(g.text);
        for (app.commit_files.items) |c| if (c.text) |text| app.gpa.free(text);
        app.commit_files.deinit(app.gpa);
        for (app.repos_pushing.items) |id| app.gpa.free(id);
        app.repos_pushing.deinit(app.gpa);
        app.guard.deinit(app.gpa);
        app.out.deinit(app.gpa);
        app.plain.deinit(app.gpa);
        for (app.refusals.items) |r| {
            app.gpa.free(r.id);
            app.gpa.free(r.text);
        }
        app.refusals.deinit(app.gpa);
        if (app.start_refused) |text| app.gpa.free(text);
        if (app.sent_refused) |text| app.gpa.free(text);
        if (app.report_said) |text| app.gpa.free(text);
        if (app.report_text.len > 0) app.gpa.free(app.report_text);
        if (app.board) |*b| b.deinit();
    }

    pub fn destroySession(app: *App, s: *Session) void {
        for (s.wins.items) |win| {
            for (win.panes.items) |pane| pane.destroy(app.gpa);
            win.destroy(app.gpa);
        }
        s.wins.deinit(app.gpa);
        app.gpa.free(s.name);
        app.gpa.destroy(s);
    }

    pub fn send(app: *App, kind: Pending, comptime fmt: []const u8, args: anytype) !void {
        var buf: [1024]u8 = undefined;
        if (std.fmt.bufPrint(&buf, fmt ++ "\n", args)) |line| {
            try app.toTmux(line);
        } else |_| {
            const line = try std.fmt.allocPrint(app.gpa, fmt ++ "\n", args);
            defer app.gpa.free(line);
            try app.toTmux(line);
        }
        if (app.ended) return;
        try app.pending.append(app.gpa, kind);
        if (app.unanswered_since == null) app.unanswered_since = app.now;
    }

    /// tmux answers a command at once: this long without an answer and it is not answering.
    pub const silent_ms = 3000;

    /// How many seconds tmux has left a command unanswered, once that is long enough to say. The
    /// bytes kept for tmux do not show it: its client goes on reading while its server is stopped.
    pub fn tmuxSilent(app: *const App) ?i64 {
        const since = app.unanswered_since orelse return null;
        return if (app.now - since >= silent_ms) @divTrunc(app.now - since, 1000) else null;
    }

    /// `line` to tmux: what it takes now is written, and the rest kept behind what is kept already.
    fn toTmux(app: *App, line: []const u8) !void {
        const took = if (app.to_tmux.items.len == 0) try app.writeNow(line) else 0;
        if (took < line.len and !app.ended) try app.to_tmux.appendSlice(app.gpa, line[took..]);
    }

    /// How many of `bytes` tmux took now. tmux gone between a key and its hangup is the
    /// `.lost` path, not an error exit.
    fn writeNow(app: *App, bytes: []const u8) !usize {
        const linux = std.os.linux;
        var done: usize = 0;
        while (done < bytes.len) {
            const rc = linux.write(app.tmux_in.handle, bytes[done..].ptr, bytes.len - done);
            switch (linux.errno(rc)) {
                .SUCCESS => done += rc,
                .INTR => {},
                .AGAIN => break,
                .PIPE => {
                    app.ended = true;
                    break;
                },
                else => return error.WriteFailed,
            }
        }
        return done;
    }

    /// Writes to tmux what it will take now of what was kept for it: a tmux that has stopped
    /// reading must not stop arena's loop with it.
    pub fn drain(app: *App) !void {
        const took = try app.writeNow(app.to_tmux.items);
        const left = app.to_tmux.items.len - took;
        std.mem.copyForwards(u8, app.to_tmux.items[0..left], app.to_tmux.items[took..]);
        app.to_tmux.items.len = if (app.ended) 0 else left;
    }

    pub fn sessionById(app: *const App, id: ?u32) ?*Session {
        for (app.sessions.items) |s| if (s.id == id) return s;
        return null;
    }

    pub fn cur(app: *const App) ?*Session {
        return app.sessionById(app.current);
    }

    pub fn sessionIndex(app: *const App, id: ?u32) ?usize {
        for (app.sessions.items, 0..) |s, i| if (s.id == id) return i;
        return null;
    }

    pub fn paneById(app: *const App, id: u32) ?*Pane {
        for (app.sessions.items) |s| for (s.wins.items) |win| for (win.panes.items) |pane| {
            if (pane.id == id) return pane;
        };
        return null;
    }

    pub fn colW(app: *const App, s: *const Session, win: *const Window) u16 {
        if (s.full) return app.view_w;
        if (win.share == 0) return layout.colWidth(app.view_w, s.wins.items.len);
        return layout.shareWidth(app.view_w, win.share);
    }

    /// The left edge of column `index` on the strip; of one past the last, where another would go.
    pub fn colX(app: *const App, s: *const Session, index: usize) i32 {
        var x: i32 = 0;
        for (s.wins.items[0..index]) |win| x += @as(i32, app.colW(s, win)) + layout.gap;
        return x;
    }

    pub const ColHit = struct { index: usize, cx: usize };

    /// The column at cell `at` of the strip, and which cell of it; none between two or past the end.
    pub fn colAt(app: *const App, s: *const Session, at: i32) ?ColHit {
        var x: i32 = 0;
        for (s.wins.items, 0..) |win, index| {
            const w = app.colW(s, win);
            if (at >= x and at < x + w) return .{ .index = index, .cx = @intCast(at - x) };
            x += @as(i32, w) + layout.gap;
        }
        return null;
    }

    pub fn target(app: *const App, s: *const Session) i32 {
        const win = s.focused() orelse return 0;
        const strip = app.colX(s, s.wins.items.len) - layout.gap;
        return layout.scrollTarget(app.view_w, app.colX(s, s.focus), app.colW(s, win), strip);
    }

    /// Gives a window's column `share` hundredths of the view, within what is worth having,
    /// and has tmux keep it.
    fn setShare(app: *App, s: *Session, win: *Window, share: i32) !void {
        const to: u8 = @intCast(std.math.clamp(share, min_share, max_share));
        if (to == win.share and !s.full) return;
        s.full = false;
        win.share = to;
        try app.send(.ignore, "set-option -w -t @{d} @arena_width {d}", .{ win.id, to });
        app.want_list = true;
        app.dirty = true;
    }

    /// The hundredths of the view a column `w` cells wide takes, to the nearest.
    fn shareOf(app: *const App, w: i32) i32 {
        return @divTrunc(w * 100 + app.view_w / 2, @max(1, app.view_w));
    }

    /// Makes the focused window's column narrower or wider by `delta` hundredths of the view.
    fn widenBy(app: *App, delta: i32) !void {
        const s = app.cur() orelse return;
        const win = s.focused() orelse return;
        const from = if (win.share != 0 and !s.full) win.share else app.shareOf(app.colW(s, win));
        try app.setShare(s, win, from + delta);
    }

    /// What `win` of `s` has to say; nothing when it is the window in view.
    pub fn mark(app: *const App, s: *const Session, win: *const Window) Mark {
        if (s.id == app.current and s.focused() == win) return .none;
        return win.claude;
    }

    /// The most pressing mark among a session's windows, the one in view included.
    pub fn sessionMark(s: *const Session) Mark {
        var most: Mark = .none;
        for (s.wins.items) |win| {
            if (@backingInt(win.claude) > @backingInt(most)) most = win.claude;
        }
        return most;
    }

    /// How many of a session's windows have its most pressing mark.
    pub fn sessionCount(s: *const Session) usize {
        const most = sessionMark(s);
        var count: usize = 0;
        for (s.wins.items) |win| count += @intFromBool(win.claude == most);
        return count;
    }

    /// The most pressing alert among a session's windows.
    pub fn sessionAlert(s: *const Session) Alert {
        var most: Alert = .none;
        for (s.wins.items) |win| {
            if (@backingInt(win.alert) > @backingInt(most)) most = win.alert;
        }
        return most;
    }

    /// The most pressing review state among a session's windows.
    pub fn sessionReview(s: *const Session) Review {
        var most: Review = .none;
        for (s.wins.items) |win| {
            if (@backingInt(win.review) > @backingInt(most)) most = win.review;
        }
        return most;
    }

    pub const Agent = struct { session: usize, win: *Window };

    /// The windows with a Claude, as many as `out` holds, grouped by session, the one with the
    /// first of its Claudes that most wants looking at first.
    pub fn agents(app: *const App, out: []Agent) usize {
        var n: usize = 0;
        for (app.sessions.items, 0..) |s, si| for (s.wins.items) |win| {
            if (s.unlisted()) break;
            if (!win.agent() or n == out.len) continue;
            out[n] = .{ .session = si, .win = win };
            n += 1;
        };
        std.sort.insertion(Agent, out[0..n], app, agentBefore);
        return n;
    }

    /// How many running Claudes a ticket can be given to now: those not mid-turn, waiting on the
    /// human or stalled, which babylon's give refuses.
    pub fn takers(app: *const App) usize {
        var n: usize = 0;
        for (app.sessions.items) |s| {
            if (s.unlisted()) continue;
            for (s.wins.items) |win| switch (win.claude) {
                .working, .waiting, .stalled => {},
                .none, .background, .done => n += @intFromBool(win.agent()),
            };
        }
        return n;
    }

    /// Whether `action` of a Your move item is shown now: give is not while no Claude can take it.
    pub fn offered(app: *const App, action: tickets.Action) bool {
        const needs = action.needs orelse return true;
        return !std.mem.eql(u8, needs, "pick") or app.takers() > 0;
    }

    /// The Claudes `ticket` can be given to, opened over the board; with none to take it, the
    /// foot says so and what starts one.
    pub fn openGive(app: *App, ticket: u32) !void {
        if (app.takers() == 0) {
            var said: [64]u8 = undefined;
            const line = try std.fmt.bufPrint(&said, "no idle Claude to give #{d} to: ⏎ starts one", .{ticket});
            app.clearReportSaid();
            app.report_said = try app.gpa.dupe(u8, line);
            app.report_failed = true;
            app.dirty = true;
            return;
        }
        app.home.?.giving = 0;
        app.home.?.giving_ticket = ticket;
        app.dirty = true;
    }

    pub const max_others = 16;

    /// The Claudes whose branch names no ticket, as many as `out` holds, the most pressing first.
    pub fn otherClaudes(app: *const App, out: []Agent) []Agent {
        var all: [64]Agent = undefined;
        const total = app.agents(&all);
        var n: usize = 0;
        for (all[0..total]) |a| {
            if (n == out.len) break;
            if (branchTicket(a.win.text(.branch)) != null or app.holdsInFlight(a.win)) continue;
            out[n] = a;
            n += 1;
        }
        std.sort.insertion(Agent, out[0..n], {}, otherBefore);
        return out[0..n];
    }

    fn holdsInFlight(app: *const App, win: *const Window) bool {
        const given = (app.board orelse return false).plan() orelse return false;
        for (given.now) |item| {
            const pane = item.holder() orelse continue;
            for (win.panes.items) |p| if (p.id == pane) return true;
        }
        return false;
    }

    fn otherBefore(_: void, a: Agent, b: Agent) bool {
        const ua = urgency(a.win);
        const ub = urgency(b.win);
        return ua > ub or (ua == ub and a.win.id < b.win.id);
    }

    /// The `at`th of the Claudes with no ticket, as in-flight's group lists them.
    pub fn otherAt(app: *const App, at: usize) ?Agent {
        var others: [max_others]Agent = undefined;
        const found = app.otherClaudes(&others);
        return if (at < found.len) found[at] else null;
    }

    fn agentBefore(app: *const App, a: Agent, b: Agent) bool {
        if (a.session != b.session) {
            const ra = app.sessionRank(a.session);
            const rb = app.sessionRank(b.session);
            return ra > rb or (ra == rb and a.session < b.session);
        }
        return urgency(a.win) > urgency(b.win);
    }

    /// The ticket a window's Claude works, by its branch, and its repo as the board has it.
    const TicketKey = struct { repo: []const u8, id: u32 };

    fn ticketKey(app: *const App, win: *const Window) ?TicketKey {
        const id = std.fmt.parseInt(u32, branchTicket(win.text(.branch)) orelse return null, 10) catch return null;
        const card = app.ticketCard(id) orelse return null;
        return .{ .repo = card.repo orelse "", .id = id };
    }

    pub fn ticketCard(app: *const App, id: u32) ?*const tickets.Card {
        const board = if (app.board) |*b| b else return null;
        for (board.cards()) |*card| if (card.id == id) return card;
        return null;
    }

    fn keyBefore(a: TicketKey, b: TicketKey) bool {
        return switch (std.mem.order(u8, a.repo, b.repo)) {
            .lt => true,
            .gt => false,
            .eq => a.id < b.id,
        };
    }

    /// The repo a path is in, `<projects>/<repo>/…` worktrees included; empty for any other.
    pub fn pathRepo(projects: ?[]const u8, path: []const u8) []const u8 {
        const dir = projects orelse return "";
        if (path.len <= dir.len or !std.mem.startsWith(u8, path, dir) or path[dir.len] != '/') return "";
        const rest = path[dir.len + 1 ..];
        return rest[0 .. std.mem.indexOfScalar(u8, rest, '/') orelse rest.len];
    }

    /// The repo of a session's lowest ticket, empty for a session holding none.
    pub fn sessionRepo(app: *const App, si: usize) []const u8 {
        return if (app.sessionTicket(si)) |key| key.repo else "";
    }

    /// The repo most of a session's Claudes work in, by where their panes are, never by the
    /// session's name; the first of those tied. Empty for a session with no Claude in a repo.
    pub fn workspaceRepo(app: *const App, si: usize) []const u8 {
        const wins = app.sessions.items[si].wins.items;
        var best: []const u8 = "";
        var most: usize = 0;
        for (wins) |win| {
            if (!win.agent()) continue;
            const repo = pathRepo(app.projects_dir, win.text(.path));
            if (repo.len == 0) continue;
            var count: usize = 0;
            for (wins) |other| count += @intFromBool(other.agent() and std.mem.eql(u8, pathRepo(app.projects_dir, other.text(.path)), repo));
            if (count > most) {
                best = repo;
                most = count;
            }
        }
        return best;
    }

    /// Where a Claude's pane is: its session's name, its window's number and its session's repo.
    pub const Workspace = struct { session: []const u8, window: u32, repo: []const u8 };

    pub fn workspace(app: *const App, pane: u32) ?Workspace {
        for (app.sessions.items, 0..) |s, si| for (s.wins.items) |win| for (win.panes.items) |p| {
            if (p.id == pane) return .{ .session = s.name, .window = win.index, .repo = app.workspaceRepo(si) };
        };
        return null;
    }

    /// The lowest ticket among a session's Claudes, null for a session holding none.
    fn sessionTicket(app: *const App, si: usize) ?TicketKey {
        var best: ?TicketKey = null;
        for (app.sessions.items[si].wins.items) |win| if (win.agent()) {
            const key = app.ticketKey(win) orelse continue;
            if (best == null or keyBefore(key, best.?)) best = key;
        };
        return best;
    }

    /// The more pressing its state, the higher; of those alike, the longer in it.
    fn urgency(win: *const Window) u64 {
        const since: u64 = if (win.since == 0) std.math.maxInt(u32) else win.since;
        return @as(u64, @backingInt(win.claude)) << 32 | (std.math.maxInt(u32) - since);
    }

    fn sessionRank(app: *const App, si: usize) u64 {
        var best: u64 = 0;
        for (app.sessions.items[si].wins.items) |win| if (win.agent()) {
            best = @max(best, urgency(win));
        };
        return best;
    }

    /// A subagent of a window's Claude, by its place among those in the background.
    pub const Sub = struct { agent: Agent, index: usize };

    /// The pane of the Claude asked for a subagent and the subagent's description, when arena
    /// stops trying, when it last sent a key, and how many Downs it has sent to reach the list.
    const Pick = struct { pane: u32, name: [320]u8 = undefined, len: usize, until: i64, sent_at: i64 = 0, downs: u8 = 0 };

    /// Opens a subagent's Claude in the column and asks it to show the subagent.
    pub fn goSub(app: *App, sub: Sub) !void {
        try app.openClaude(sub.agent.win.agent_pane);
        const name = sub.agent.win.sub(sub.index);
        var pick: Pick = .{ .pane = sub.agent.win.agent_pane, .len = @min(name.len, 320), .until = app.now + pick_ms };
        @memcpy(pick.name[0..pick.len], name[0..pick.len]);
        app.pick = pick;
    }

    /// Whether `pane` is in the session in view with its screen taken in: tmux sends arena the
    /// output of no other session's panes.
    fn watched(app: *const App, pane: *const Pane) bool {
        const s = app.cur() orelse return false;
        for (s.wins.items) |win| if (std.mem.indexOfScalar(*Pane, win.panes.items, @constCast(pane)) != null) return pane.seed == .done;
        return false;
    }

    /// Whether arena has `pane`'s screen: it is watched, or it is the Claude in the column, whose
    /// screen is captured while tmux streams nothing.
    fn seen(app: *const App, pane: *const Pane) bool {
        if (app.watched(pane)) return true;
        const view = app.home orelse return false;
        return view.claude == pane.id and pane.seed == .done;
    }

    /// Whether a subagent's Claude shows it now, as far as arena has its screen.
    pub fn subShown(app: *const App, sub: Sub) bool {
        const pane = @constCast(app).paneById(sub.agent.win.agent_pane) orelse return false;
        if (!app.seen(pane)) return false;
        const at = listedSub(pane, sub.agent.win.sub(sub.index)) orelse return false;
        return at.shown;
    }

    /// Steps the Claude asked for a subagent toward showing it, by what its screen has: a Down
    /// while its list of agents has no pointer, which the row of shells over the list may take
    /// first, then from the pointer to the subagent's row, and Enter. Returns how long until the
    /// next step.
    pub fn pickStep(app: *App) !i64 {
        const never = std.math.maxInt(i64);
        const pick = if (app.pick) |*p| p else return never;
        const pane = app.paneById(pick.pane);
        if (pane == null or app.now >= pick.until) {
            app.pick = null;
            return never;
        }
        const wait = pick.sent_at + pick_key_ms - app.now;
        if (wait > 0) return wait;
        if (!app.seen(pane.?)) return pick_key_ms;
        const at = listedSub(pane.?, pick.name[0..pick.len]) orelse return pick_key_ms;
        if (at.below) |rows| if (!at.shown) {
            var keys_buf: [3 * 32 + 1]u8 = undefined;
            var typed: Writer = .fixed(&keys_buf);
            for (0..@min(@abs(rows), 32)) |_| try typed.writeAll(if (rows > 0) "\x1b[B" else "\x1b[A");
            try typed.writeAll("\r");
            try app.sendKeys(pane.?, typed.buffered());
        };
        if (at.shown or at.below != null or pick.downs == pick_downs) {
            app.pick = null;
            return never;
        }
        try app.sendKeys(pane.?, "\x1b[B");
        pick.downs += 1;
        pick.sent_at = app.now;
        return pick_key_ms;
    }

    /// Steps `by` through the Claudes waiting or done, the one that most wants looking at first:
    /// from the one in the column to the next or the one before, round; from any other, to the
    /// first or the last.
    fn stepAgent(app: *App, by: i32) !void {
        var found: [64]Agent = undefined;
        const n = app.needy(&found);
        if (n == 0) return;
        const open = app.claudeColumn();
        const here = for (found[0..n], 0..) |a, i| {
            if (open != null and open.?.win == a.win) break i;
        } else null;
        const len: i32 = @intCast(n);
        const to: i32 = if (here) |i| @mod(@as(i32, @intCast(i)) + by, len) else if (by > 0) 0 else len - 1;
        try app.openClaude(found[@intCast(to)].win.agent_pane);
    }

    /// The Claudes waiting or done, as many as `out` holds, the one that most wants looking at first.
    fn needy(app: *const App, out: []Agent) usize {
        var n: usize = 0;
        for (app.sessions.items, 0..) |s, si| for (s.wins.items) |win| {
            if ((win.claude != .waiting and win.claude != .done and win.claude != .stalled) or n == out.len) continue;
            out[n] = .{ .session = si, .win = win };
            n += 1;
        };
        std.sort.insertion(Agent, out[0..n], {}, struct {
            fn before(_: void, a: Agent, b: Agent) bool {
                return urgency(a.win) > urgency(b.win);
            }
        }.before);
        return n;
    }

    /// The popup over the strip: the window of the Claude it shows, and the
    /// viewport of the pane it shows, which it scrolls and puts back.
    pub const Popup = struct {
        entry: u32,
        /// How many rows of the pane's viewport are cut off its top: those under its last line of
        /// text are not shown, and this stays while it is scrolled.
        anchor: usize = 0,
        saved: ?struct { pane: u32, offset: usize, bottom: bool } = null,
        /// What the foot has: the keys, the open question's options, or a reply being typed.
        mode: enum { view, answer, reply } = .view,
        reply: [240]u8 = undefined,
        reply_len: usize = 0,
    };

    /// The question a Claude waits on: babylon's, answered through it, or Claude Code's own on the
    /// pane's screen, answered by typing the option's number into the pane.
    pub const Asked = struct {
        babylon: ?u32 = null,
        question: []const u8 = "",
        options: [9][]const u8 = undefined,
        n: usize = 0,
        text: [6144]u8 = undefined,
        /// Claude Code's `Enter to select · ↑/↓ to navigate` foot is on the screen: its own question box.
        boxed: bool = false,
    };

    fn entryWindow(app: *const App, entry: u32) ?*Window {
        return (app.agentById(entry) orelse return null).win;
    }

    /// The question the popup's Claude waits on, if it waits on one.
    pub fn popupAsk(app: *const App, pane: *const Pane, out: *Asked) bool {
        const win = app.entryWindow((app.popup orelse return false).entry) orelse return false;
        if (std.fmt.parseInt(u32, branchTicket(win.text(.branch)) orelse "", 10)) |id| {
            if (app.ticketCard(id)) |card| if (card.ask) |ask| {
                out.babylon = ask.id;
                out.question = ask.question;
                out.n = @min(ask.options.len, out.options.len);
                for (ask.options[0..out.n], 0..) |option, i| out.options[i] = option;
                return out.n > 0;
            };
        } else |_| {}
        return win.claude == .waiting and screenAsk(pane, out);
    }

    /// Answers babylon's ask `id` with option `choice`; its refusal is said.
    pub fn answerAsk(app: *App, id: u32, choice: u8) !void {
        try app.send(.ignore, captured("babylon answer {d} {d}"), .{ id, choice });
    }

    /// A key while the popup's foot has the question's options: a digit answers, `r` replies
    /// instead and Esc goes back.
    fn answerPopupKey(app: *App, pane: *Pane, key: []const u8) !void {
        const pop = &app.popup.?;
        if (anyKey(key, &.{"\x1b"})) {
            pop.mode = .view;
        } else if (anyKey(key, &.{"r"})) {
            pop.mode = .reply;
            pop.reply_len = 0;
        } else if (key.len == 1 and key[0] >= '1' and key[0] <= '9') {
            var asked: Asked = .{};
            if (!app.popupAsk(pane, &asked) or key[0] - '0' > asked.n) return;
            if (asked.babylon) |id| try app.answerAsk(id, key[0] - '0') else try app.sendKeys(pane, key);
            pop.mode = .view;
        }
    }

    /// A key while the popup's foot has a reply being typed: Enter types it into the pane with an
    /// Enter, Esc goes back.
    fn replyPopupKey(app: *App, pane: *Pane, key: []const u8) !void {
        const pop = &app.popup.?;
        if (anyKey(key, &.{"\x1b"})) {
            pop.mode = .view;
        } else if (isOpen(key)) {
            if (pop.reply_len > 0) try app.sendKeys(pane, pop.reply[0..pop.reply_len]);
            try app.sendKeys(pane, "\r");
            pop.mode = .view;
        } else if (anyKey(key, &.{ "\x7f", "\x08" })) {
            while (pop.reply_len > 0) {
                pop.reply_len -= 1;
                if (pop.reply[pop.reply_len] & 0xc0 != 0x80) break;
            }
        } else if (key.len == 1 and key[0] >= ' ' and pop.reply_len < pop.reply.len) {
            pop.reply[pop.reply_len] = key[0];
            pop.reply_len += 1;
        }
    }

    /// The pane of the Claude in window `entry`.
    fn entryPane(app: *App, entry: u32) ?*Pane {
        const a = app.agentById(entry) orelse return null;
        return app.paneById(a.win.agent_pane) orelse a.win.activePane();
    }

    /// The pane the popup shows.
    pub fn popupPane(app: *App) ?*Pane {
        return app.entryPane((app.popup orelse return null).entry);
    }

    /// Whether the pane's viewport follows it, rather than being scrolled up into its history.
    pub fn following(pane: *const Pane) bool {
        const bar = @constCast(pane).term.screens.active.pages.scrollbar();
        return bar.offset + bar.len >= bar.total;
    }

    pub fn openPopup(app: *App, entry: u32) void {
        if (app.entryPane(entry) == null) return;
        app.popup = .{ .entry = entry };
        app.popupShow(entry);
    }

    /// Shows `entry` in the popup: its pane's viewport is kept and put at its newest. A pane of a
    /// session tmux does not stream is captured again.
    fn popupShow(app: *App, entry: u32) void {
        const pop = &app.popup.?;
        const pane = app.entryPane(entry) orelse return;
        const bar = pane.term.screens.active.pages.scrollbar();
        pop.saved = .{ .pane = pane.id, .offset = bar.offset, .bottom = following(pane) };
        pane.term.scrollViewport(.bottom);
        if (!app.watched(pane) and pane.seed == .done) {
            pane.seed = .wanted;
            app.want_list = true;
        }
        app.dirty = true;
    }

    fn popupRestore(app: *App) void {
        const pop = &app.popup.?;
        const saved = pop.saved orelse return;
        pop.saved = null;
        const pane = app.paneById(saved.pane) orelse return;
        pane.term.scrollViewport(if (saved.bottom) .bottom else .{ .row = saved.offset });
    }

    /// Puts away the popup: the pane has its viewport back.
    pub fn closePopup(app: *App) void {
        if (app.popup == null) return;
        app.popupRestore();
        app.popup = null;
        app.dirty = true;
    }

    /// A key in the popup: `j` `k` `C-d` `C-u` `g` `G` scroll the pane's history, `/` searches it,
    /// Enter goes there into insert, and `q` or Esc close it.
    pub fn popupKey(app: *App, key: []const u8) !void {
        const pop = &app.popup.?;
        const pane = app.entryPane(pop.entry) orelse return app.closePopup();
        app.dirty = true;
        const page: isize = @max(1, pane.term.rows / 2);
        if (pop.mode == .answer) return app.answerPopupKey(pane, key);
        if (pop.mode == .reply) return app.replyPopupKey(pane, key);
        if (isBack(key)) {
            app.closePopup();
        } else if (isOpen(key)) {
            const entry = pop.entry;
            app.closePopup();
            app.normal = false;
            if (app.agentById(entry)) |a| try app.openClaude(a.win.agent_pane);
        } else if (isDown(key)) {
            pane.term.scrollViewport(.{ .delta = 1 });
        } else if (isUp(key)) {
            pane.term.scrollViewport(.{ .delta = -1 });
        } else if (anyKey(key, &.{"\x04"})) {
            pane.term.scrollViewport(.{ .delta = page });
        } else if (anyKey(key, &.{"\x15"})) {
            pane.term.scrollViewport(.{ .delta = -page });
        } else if (anyKey(key, &.{"g"})) {
            pane.term.scrollViewport(.top);
        } else if (anyKey(key, &.{"G"})) {
            pane.term.scrollViewport(.bottom);
        } else if (anyKey(key, &.{"/"})) {
            app.openSearch();
        } else if (anyKey(key, &.{"a"})) {
            var asked: Asked = .{};
            if (app.popupAsk(pane, &asked)) pop.mode = .answer;
        } else if (anyKey(key, &.{"r"})) {
            pop.mode = .reply;
            pop.reply_len = 0;
        }
    }

    /// The Claude whose window has id `id`, in any session.
    pub fn agentById(app: *const App, id: u32) ?Agent {
        for (app.sessions.items, 0..) |s, si| for (s.wins.items) |win| {
            if (win.id == id) return .{ .session = si, .win = win };
        };
        return null;
    }

    /// A key while a ticket's number is typed after `#`: a digit adds to it, backspace takes one
    /// off, Esc drops it and Enter opens that ticket's modal on the board.
    fn hashKey(app: *App, key: []const u8) !void {
        const len = app.hash_len.?;
        app.dirty = true;
        if (anyKey(key, &.{"\x1b"})) {
            app.hash_len = null;
        } else if (anyKey(key, &.{ "\x7f", "\x08" })) {
            app.hash_len = if (len == 0) null else len - 1;
        } else if (key.len == 1 and std.ascii.isDigit(key[0])) {
            if (len < app.hash.len) {
                app.hash[len] = key[0];
                app.hash_len = len + 1;
            }
        } else if (isOpen(key)) {
            app.hash_len = null;
            const id = std.fmt.parseInt(u32, app.hash[0..len], 10) catch return;
            app.normal = false;
            try plan_ctl.showPlan(app, id);
            if (app.home) |view| if (view.detail == null) {
                _ = try app.openDetail(id);
            };
        }
    }

    /// A key in normal mode over the strip: `j` `k` step to the session below or above, `]` `[` go
    /// to the next or previous Claude waiting or done, space opens the Claude in view and Enter
    /// goes into insert. Whether the key was one of them.
    fn sessionKey(app: *App, key: []const u8) !bool {
        if (app.home != null) return false;
        if (isDown(key)) {
            try app.sessionBy(1);
        } else if (isUp(key)) {
            try app.sessionBy(-1);
        } else if (anyKey(key, &.{ "]", "[" })) {
            try app.stepAgent(if (key[0] == ']') 1 else -1);
        } else if (anyKey(key, &.{" "})) {
            const win = (app.cur() orelse return true).focused() orelse return true;
            if (win.agent()) app.openPopup(win.id);
        } else if (isOpen(key)) {
            app.normal = false;
        } else return false;
        app.dirty = true;
        return true;
    }

    /// The peek's target is the ticket's card or the Claude's window.
    pub const Look = union(enum) { ticket: u32, window: u32, commit: struct { repo: u8, row: u16 }, machine, goal: u32 };

    /// The goal whose epic is `id`, as the plan counts it.
    pub fn goalOf(app: *const App, id: u32) ?*const tickets.Goal {
        const given = (app.board orelse return null).plan() orelse return null;
        for (given.goals) |*goal| if (goal.epic == id) return goal;
        return null;
    }

    /// What a ref names to peek: its goal's counts, or its ticket's card; none for one the board lacks.
    pub fn refLook(app: *const App, ref: grab_mod.Ref) ?Look {
        if (ref.goal and app.goalOf(ref.id) != null) return .{ .goal = ref.id };
        return if (app.cardById(ref.id) != null) .{ .ticket = ref.id } else null;
    }

    /// What a peek holds: the ticket and the Claude, either of which may be missing.
    pub const Peek = struct { card: ?*const tickets.Card, win: ?*const Window };

    /// What the pointer rests on, as of `look_at`.
    fn lookUnder(app: *const App, x: u16, y: u16) ?Look {
        if (app.menu != null or app.prompt != null or app.overview != null) return null;
        if (app.home) |view| if (view.repos) return win_repos.lookAt(app, x, y);
        // under a box nothing peeks, as on main, but an open card's own refs do
        if (app.home) |view| if (view.boxed()) {
            if (view.detail == null) return null;
            return if (app.grab.refAt(.{ .x = x, .y = y })) |ref| app.refLook(ref) else null;
        };
        if (y == 0 and plan_ctl.planShown(app) and draw_plan.planHeadHit(app, x) == .machine) return .machine;
        if (app.grab.refAt(.{ .x = x, .y = y })) |ref| if (app.refLook(ref)) |look| return look;
        if (app.feedUnder(x, y)) |look| return look;
        if (plan_ctl.planShown(app)) {
            var sheet: sheets.Sheet = undefined;
            if (!plan_ctl.planSheet(app, &sheet)) return null;
            const row = sheet.rows[plan_ctl.planRowAt(app, &sheet, x, y) orelse return null];
            return if (plan_ctl.opensInPlace(&row)) .{ .ticket = row.ticket.? } else null;
        }
        return null;
    }

    /// The ticket of the feed item at (`x`, `y`), where the orchestrator's column is beside the
    /// board; its buttons are not part of it.
    fn feedUnder(app: *const App, x: u16, y: u16) ?Look {
        if (!app.sided() or y < 1) return null;
        const left = app.term_w - app.view_w;
        if (x < left + 2 or x + 2 > app.term_w) return null;
        var f: feed.Feed = undefined;
        if (!app.feedOf(&f)) return null;
        const line = win_top.feedLine(app, y) orelse return null;
        if (line >= f.shown or f.line(line).kind == .buttons) return null;
        if (isTryRow(f.line(line).kind)) {
            const need = (app.board orelse return null).needsYou()[f.line(line).need orelse return null];
            return if (need.ticket) |id| .{ .ticket = id } else null;
        }
        var held: ?feed.Item = null;
        for (0..f.itemCount()) |i| {
            const item = f.item(i).?;
            if (item.line <= line) held = item;
        }
        const item = held orelse return null;
        return if (item.ticket) |id| .{ .ticket = id } else null;
    }

    /// The pointer moved with no button held: what it rests on starts its pause, and leaving
    /// what a peek is of closes it.
    pub fn hoverLook(app: *App, m: keys.Mouse) void {
        if (app.home) |view| if (view.repos) {
            const on = win_repos.hovered(app, m.x, m.y);
            if (on != app.repos_hover) {
                app.repos_hover = on;
                app.dirty = true;
            }
        };
        app.hoverPlan(m.x, m.y);
        const ref_at: ?u32 = if (app.grab.refAt(.{ .x = m.x, .y = m.y })) |r| @as(u32, r.y) << 16 | r.x else null;
        if (ref_at != app.ref_hover) {
            app.ref_hover = ref_at;
            app.dirty = true;
        }
        const over = app.lookUnder(m.x, m.y);
        if (std.meta.eql(over, app.look_rest)) return;
        app.look_rest = over;
        app.look_at = app.now;
        if (app.look != null and !std.meta.eql(over, app.look)) {
            app.look = null;
            app.dirty = true;
        }
    }

    /// The ticket of the plan row under (`x`, `y`) is what hover lights on an open stack card; a
    /// redraw when it changes.
    fn hoverPlan(app: *App, x: u16, y: u16) void {
        var ticket: ?u32 = null;
        const beside = plan_ctl.planShown(app) and app.home.?.detail != null and !app.home.?.gate and !app.columnTakesPlan();
        if (plan_ctl.planShown(app) and app.menu == null and app.prompt == null and app.overview == null and (beside or !app.home.?.boxed())) {
            var sheet: sheets.Sheet = undefined;
            if (plan_ctl.planSheet(app, &sheet)) if (plan_ctl.planRowAt(app, &sheet, x, y)) |at| {
                ticket = sheet.rows[at].ticket;
            };
        }
        if (ticket == app.plan_hover_ticket) return;
        app.plan_hover_ticket = ticket;
        app.dirty = true;
    }

    /// Puts the peek away, and keeps what it was of from coming back until the pointer has been
    /// elsewhere.
    pub fn lookAway(app: *App) void {
        if (app.look) |was| {
            app.look_off = was;
            app.look = null;
            app.dirty = true;
        } else if (app.look_rest) |rest| app.look_off = rest;
    }

    /// Opens the peek once the pointer has rested on something for `look_ms`, and
    /// redraws it while it is open, for its pane's lines. Returns how long until the next.
    pub fn lookStep(app: *App) i64 {
        const never = std.math.maxInt(i64);
        if (app.menu != null or app.prompt != null or app.overview != null) {
            app.look = null;
            return never;
        }
        if (app.look != null) {
            const left = look_live_ms - (app.now - app.look_drawn);
            if (left > 0) return left;
            app.look_drawn = app.now;
            app.dirty = true;
            return look_live_ms;
        }
        const want = app.look_rest orelse return never;
        const since = app.look_at;
        if (app.look_off) |off| {
            if (std.meta.eql(off, want)) return never;
            app.look_off = null;
        }
        const left = since + app.look_after - app.now;
        if (left > 0) return left;
        app.look = want;
        if (want == .commit) win_repos.askFiles(app, want.commit.repo, want.commit.row) catch {};
        app.look_drawn = app.now;
        app.look_here = .{ .x = app.pointer.x, .y = app.pointer.y };
        app.dirty = true;
        return look_live_ms;
    }

    /// What `look` is of now.
    pub fn peekOf(app: *const App, look: Look) ?Peek {
        switch (look) {
            .ticket => |id| {
                const card = app.ticketCard(id) orelse return null;
                return .{ .card = card, .win = modal_ctl.claudeOf(app, card) };
            },
            .commit, .machine, .goal => return null,
            .window => |id| {
                const a = app.agentById(id) orelse return null;
                const card = if (std.fmt.parseInt(u32, branchTicket(a.win.text(.branch)) orelse "", 10)) |n| app.ticketCard(n) else |_| null;
                return .{ .card = card, .win = a.win };
            },
        }
    }

    /// The last non-blank rows of `pane`'s screen, top to bottom, as many as `out` holds, each
    /// copied into `buf`'s next `row_len` bytes. Returns how many.
    pub fn paneTail(pane: *Pane, buf: []u8, row_len: usize, out: [][]const u8) usize {
        const screen = pane.term.screens.active;
        var n: usize = 0;
        var y: i32 = pane.term.rows;
        while (y > 0 and n < out.len and (n + 1) * row_len <= buf.len) {
            y -= 1;
            const start = screen.pages.pin(.{ .active = .{ .x = 0, .y = @intCast(y) } }) orelse break;
            var end = start;
            end.x = pane.term.cols - 1;
            var row: Writer = .fixed(buf[n * row_len ..][0..row_len]);
            screen.dumpString(&row, .{ .tl = start, .br = end, .unwrap = false }) catch {};
            const text = std.mem.trim(u8, row.buffered(), " \n");
            if (text.len == 0) continue;
            out[n] = text;
            n += 1;
        }
        std.mem.reverse([]const u8, out[0..n]);
        return n;
    }

    /// A key while a peek is open: Esc puts it away, as does any other, which then goes on to do
    /// what it does. ⏎ goes to a Claude's pane, and on a card's peek picks the card and leaves
    /// the key to the board; space opens its card. Returns whether the key was the peek's.
    pub fn lookKey(app: *App, text: []const u8) !bool {
        const look = app.look orelse {
            app.look_rest = null;
            return false;
        };
        const was = app.peekOf(look);
        app.lookAway();
        app.look_rest = null;
        if (std.mem.eql(u8, text, "\x1b") and !app.typing()) return true;
        if (app.typing() or was == null) return false;
        if (std.mem.eql(u8, text, "\r")) {
            if (look == .ticket and app.home != null) {
                app.pickPlan(look.ticket);
                app.home.?.focus = .plan;
                if (was.?.card) |card| if (card.ask != null) {
                    _ = try app.openDetail(card.id);
                    return true;
                };
                return false;
            }
            if (was.?.win) |win| if (win.agent_pane != 0) {
                try app.openClaude(win.agent_pane);
                return true;
            };
        } else if (std.mem.eql(u8, text, " ")) if (was.?.card) |card| if (app.home != null) {
            _ = try app.openDetail(card.id);
            return true;
        };
        return false;
    }

    /// Whether a Claude is working in any window, its mark spinning.
    pub fn working(app: *const App) bool {
        for (app.sessions.items) |s| for (s.wins.items) |win| if (win.claude == .working or win.stirring) return true;
        return false;
    }

    /// A Claude done in the session's focused window has been looked at: its pane's state is
    /// cleared in tmux, unless a hook has moved it on since.
    pub fn see(app: *App, s: *Session) !void {
        const win = s.focused() orelse return;
        if (win.claude != .done) return;
        win.claude = .none;
        // Not `if`: a command it runs has a reply of its own, which arena would take for the
        // reply to the next command it sent.
        for (win.panes.items) |pane| try app.send(
            .ignore,
            "set -pF -t %{d} @arena_claude '#{{?#{{==:#{{@arena_claude}},done}},,#{{@arena_claude}}}}'",
            .{pane.id},
        );
    }

    fn toggleFull(app: *App) void {
        const s = app.cur() orelse return;
        s.full = !s.full;
        app.want_list = true;
        app.dirty = true;
    }

    /// How many items are the human's move.
    pub fn needsCount(app: *const App) usize {
        return if (app.board) |*b| b.needsYou().len else 0;
    }

    /// The strip's width, or with the orchestrator beside the board, its window's.
    pub fn fit(app: *App) void {
        const full = app.term_w;
        app.view_w = if (app.columnAlone()) full else if (app.sided()) @min(side_w, full * 2 / 5) else full;
    }

    /// The terminal width under which home cannot hold the column and the plan side by
    /// side, and shows one at a time.
    pub const half_below = 110;

    /// The least width Plan keeps beside the middle column; under it the column lies over Plan.
    pub const plan_min = 40;

    /// Whether home has the room of half a screen.
    pub fn halfHome(app: *const App) bool {
        return app.home != null and app.term_w < half_below and plan_ctl.hasPlan(app);
    }

    /// Whether home shows the orchestrator's column alone, the plan or the board being one key away.
    pub fn columnAlone(app: *const App) bool {
        return app.halfHome() and app.home.?.alone and !app.side_folded;
    }

    /// The width from which the orchestrator's column is beside the plan always: under it the
    /// plan would keep too little to read, and the column is there once it is asked for.
    pub const beside_from = 160;

    /// Whether the orchestrator's column is beside the open board, unless folded: always where
    /// there is the room, and under `beside_from` once it has been given the keys, until they
    /// go back to the plan. At half a screen it is beside nothing: the plan has the screen, or
    /// it has.
    pub fn sided(app: *const App) bool {
        const view = app.home orelse return false;
        if (app.side_folded) return false;
        return view.alone or app.term_w >= beside_from or !plan_ctl.hasPlan(app);
    }

    /// The orchestrator's drawer opened over home, from the right edge: the whole width at half a
    /// screen. It has the keys, in insert, so typing goes straight to the chat.
    pub fn openDrawer(app: *App) !void {
        if (app.home == null) try app.goHome();
        const view = &app.home.?;
        view.alone = true;
        view.focus = .orchestrator;
        view.help = false;
        view.detail = null;
        app.side_folded = false;
        app.normal = false;
        app.dirty = true;
        app.reflow();
        try app.toSide();
    }

    /// The keyboard back on the plan, in the session arena was in before the column took it. The
    /// column stays beside the plan: the orchestrator is always there, and only folding hides it.
    pub fn closeDrawer(app: *App) !void {
        const view = &app.home.?;
        app.checkCancel();
        view.alone = false;
        view.focus = .plan;
        app.normal = false;
        app.dirty = true;
        app.reflow();
        if (view.back) |id| try app.switchTo(id);
        view.back = null;
    }

    /// Whether the drawer is open over home.
    pub fn drawerOpen(app: *const App) bool {
        return app.home != null and !app.side_folded;
    }

    /// Whether the column has the keys: its window's once arena is in its session, else its own.
    pub fn columnFocused(app: *const App) bool {
        const view = app.home orelse return false;
        return view.focus == .orchestrator and !view.boxed() and app.sided();
    }

    pub const OrchestratorState = enum { working, waiting, stalled, idle, restarting, off, down };

    /// The orchestrator as its column's head says it: its window's Claude while its session is
    /// there, else restarting while babylon keeps it on, else off; down while babylon's port refuses
    /// a connection, whatever its last board says.
    pub fn orchestratorState(app: *const App) OrchestratorState {
        if (app.babylon_down) return .down;
        if (app.orchestratorWindow()) |win| return switch (win.claude) {
            .working => .working,
            .waiting => .waiting,
            .stalled => .stalled,
            else => .idle,
        };
        const state = app.orchestrator() orelse return .off;
        return if (state.on) .restarting else .off;
    }

    /// The feed atop the orchestrator's column, while its tab is the one shown.
    pub fn feedOf(app: *const App, f: *feed.Feed) bool {
        if (win_top.current(app) != .move) return false;
        return app.feedBuilt(f);
    }

    /// Your move's feed from babylon's board, whichever tab is shown: none without one.
    pub fn feedBuilt(app: *const App, f: *feed.Feed) bool {
        const b = if (app.board) |*b| b else return false;
        const pick = if (app.home) |view| view.pick else std.math.maxInt(usize);
        var asks: [box_max]Asked = undefined;
        var boxes: [box_max]feed.Box = undefined;
        const n = app.questionBoxes(&asks, &boxes);
        feed.buildPicked(f, b, app.refusals.items, app.flights[0..app.flights_n], boxes[0..n], app.takers() > 0, app.view_w -| 4, app.view_h -| 2, app.epoch, pick);
        return true;
    }

    pub const box_max = 4;

    /// babylon's refusal of what was asked of Your move item `id`, when it has one.
    pub fn refusalOf(app: *const App, id: []const u8) ?[]const u8 {
        for (app.refusals.items) |r| if (std.mem.eql(u8, r.id, id)) return r.text;
        return null;
    }

    /// The tickets of Your move whose holder's pane shows Claude Code's own question box, with the
    /// options read off it.
    pub fn questionBoxes(app: *const App, asks: *[box_max]Asked, boxes: *[box_max]feed.Box) usize {
        const b = if (app.board) |*b| b else return 0;
        var n: usize = 0;
        for (b.needsYou()) |need| {
            if (n == box_max) break;
            const id = need.ticket orelse continue;
            const pane = app.paneById((app.ticketCard(id) orelse continue).holder() orelse continue) orelse continue;
            asks[n] = .{};
            if (!screenAsk(pane, &asks[n]) or !asks[n].boxed) continue;
            boxes[n] = .{ .ticket = id, .options = asks[n].options[0..asks[n].n] };
            n += 1;
        }
        return n;
    }

    /// Sends option `key` of the question box on the pane of Your move item `need`'s ticket to it:
    /// the human's own keypress, as if typed there. Whether it was one.
    pub fn answerBox(app: *App, need: tickets.Need, key: []const u8) !bool {
        if (key.len != 1 or key[0] < '1' or key[0] > '9') return false;
        const id = need.ticket orelse return false;
        const pane = app.paneById((app.ticketCard(id) orelse return false).holder() orelse return false) orelse return false;
        var asked: Asked = .{};
        if (!screenAsk(pane, &asked) or !asked.boxed or key[0] - '0' > asked.n) return false;
        try app.sendKeys(pane, key);
        return true;
    }

    /// Whether the feed has the keys: the column has them, in normal mode while its window is in it.
    pub fn feedFocused(app: *const App) bool {
        return app.columnFocused() and (app.normal or !app.sideShown());
    }

    pub const FeedLit = enum { none, focused, dim };

    /// How the feed's pick is lit: bright while the feed has the keys, dim while the plan has them.
    pub fn feedLit(app: *const App) FeedLit {
        if (app.feedFocused()) return .focused;
        return if (plan_ctl.planShown(app) and !app.columnFocused()) .dim else .none;
    }

    /// The ticket the side that does not have the keys lights dim: the plan's picked row's while
    /// the plan has them, the feed's picked item's while the feed has them. Worked out each frame
    /// from the picks, so it cannot go stale.
    pub fn settleLit(app: *App) void {
        app.lit_ticket = null;
        if (!plan_ctl.planShown(app)) return;
        if (app.columnFocused()) {
            var f: feed.Feed = undefined;
            if (app.feedOf(&f)) if (app.feedPick(&f)) |on| {
                app.lit_ticket = on.ticket;
            };
            return;
        }
        var sheet: sheets.Sheet = undefined;
        if (!plan_ctl.planSheet(app, &sheet)) return;
        if (sheet.picked(app.home.?.plan_pick)) |row| app.lit_ticket = row.ticket;
    }

    /// The feed's item that is lit: its pick while the feed has the keys, else the one of the
    /// plan's picked ticket.
    pub fn feedLitItem(app: *const App, f: *const feed.Feed) ?feed.Item {
        switch (app.feedLit()) {
            .none => return null,
            .focused => return app.feedPick(f),
            .dim => {
                const id = app.lit_ticket orelse return null;
                for (0..f.itemCount()) |i| if (f.item(i).?.ticket == id) return f.item(i);
                return null;
            },
        }
    }

    /// Whether the plan's `row` is lit: the pick's while the plan has the keys, else the row of
    /// the feed's picked ticket, dim.
    pub fn planRowLit(app: *const App, row: sheets.Row) bool {
        const view = app.home orelse return false;
        if (!app.columnFocused()) return if (row.pick) |p| p == view.plan_pick else false;
        const id = app.lit_ticket orelse return false;
        return row.ticket == id and (row.kind == .now or row.kind == .next or row.kind == .need);
    }

    /// The plan's pick put on the row of ticket `id`, in whichever tab holds it.
    pub fn pickPlan(app: *App, id: u32) void {
        _ = plan_ctl.pickPlanTicket(app, id);
    }

    /// The feed's pick, kept to what the feed has now: none while it has nothing to pick.
    pub fn feedPick(app: *const App, f: *const feed.Feed) ?feed.Item {
        const view = app.home orelse return null;
        const n = f.itemCount();
        return if (n == 0) null else f.item(@min(view.pick, n - 1));
    }

    /// Whether `prompt` is the words of a to-try check that failed.
    pub fn stepWords(prompt: menu.Prompt) bool {
        return prompt.what == .words and std.mem.indexOfScalar(u8, prompt.item(), '#') != null;
    }

    /// The frame of the modal the human's words are written in: over the orchestrator's column, a
    /// fixed size, whatever is typed.
    pub fn wordsRect(app: *const App) ModalRect {
        return app.columnRect() orelse .{ .x = 0, .y = 0, .w = app.columnRoom(), .h = app.view_h };
    }

    /// The cells left of the orchestrator under which Plan has no room for a column beside it.
    pub const column_beside_plan = 72;

    /// Whether the middle column takes Plan's whole place, for want of room beside it: the
    /// orchestrator is never covered.
    pub fn columnTakesPlan(app: *const App) bool {
        return app.home != null and app.columnRoom() < column_beside_plan;
    }

    /// The cells left of the orchestrator's column, where every box that opens from Plan is drawn.
    pub fn columnRoom(app: *const App) u16 {
        return if (app.sided() and app.view_w < app.term_w) app.term_w - app.view_w else app.term_w;
    }

    /// The middle column: what every box opened from Plan is drawn in, beside the orchestrator
    /// and never over it, from Plan's first window's row down.
    pub fn columnRect(app: *const App) ?ModalRect {
        if (app.home == null) return null;
        const room = app.columnRoom();
        const takes = app.columnTakesPlan();
        const session = app.home.?.claude != null and !takes;
        const width = detailWidth(room);
        const col_w = if (session) room else width.box;
        const top: u16 = if (takes) 0 else plan_ctl.planArea(app).y;
        // a box over Plan stops short of the foot row, where the foot's keys and its questions are
        const bottom = if (takes) app.view_h -| 1 else if (session) app.view_h -| 2 else app.view_h -| 3;
        if (bottom < top + 3 or width.inner == 0) return null;
        const x = if (session) 0 else if (app.boardW() < room) app.boardW() else (room -| col_w) / 2;
        return .{ .x = x, .y = top, .w = col_w, .h = bottom - top + 1 };
    }
    /// Rows of what is being answered, quoted above the box, at most.
    pub const words_quote_rows = 5;

    /// The buttons in the foot of the words modal: send, then cancel.
    pub fn wordsButtons(app: *const App, prompt: menu.Prompt, out: *[2]ModalButton) []ModalButton {
        const rect = app.wordsRect();
        var scratch: [1024]u8 = undefined;
        const about = app.wordsAbout(prompt, &scratch);
        const foot = rect.y + rect.h - 1;
        out[0] = .{ .action = .words, .key = "⏎", .label = about.send, .x = rect.x + 2, .y = foot };
        out[1] = .{ .action = .close, .key = "esc", .label = "cancel", .x = out[0].x + out[0].width() + 1, .y = foot };
        return out[0..2];
    }

    /// A click with the words modal open: send and cancel are its buttons; nothing else in it or
    /// behind it answers, so a stray click does not lose what was written.
    pub fn wordsClick(app: *App, prompt: menu.Prompt, m: keys.Mouse) !void {
        var buttons: [2]ModalButton = undefined;
        for (app.wordsButtons(prompt, &buttons)) |button| {
            if (!button.hit(m.x, m.y)) continue;
            app.dirty = true;
            switch (button.action) {
                .words => try app.commit(),
                else => app.endWords(),
            }
            return;
        }
    }

    /// What a words modal says of what it answers: its title, the thing quoted above the box and
    /// what its send button says, all in `buf`.
    pub const WordsAbout = struct { title: []const u8, quote: []const u8, send: []const u8 };

    pub fn wordsAbout(app: *const App, prompt: menu.Prompt, buf: []u8) WordsAbout {
        var w: Writer = .fixed(buf);
        const failed: WordsAbout = .{ .title = "✗ What went wrong?", .quote = "", .send = "send it back" };
        const item = prompt.item();
        const b = if (app.board) |*b| b else return .{ .title = "✎ Your words", .quote = "", .send = "send" };
        if (std.mem.startsWith(u8, item, "comment:")) {
            const rest = item["comment:".len..];
            const id = std.fmt.parseInt(u32, rest[0 .. std.mem.indexOfScalar(u8, rest, ':') orelse rest.len], 10) catch return .{ .title = "✎ Comment", .quote = "", .send = "send" };
            for (b.cards()) |card| if (card.id == id) {
                w.print("#{d} {s}", .{ id, card.title }) catch {};
                break;
            };
            return .{ .title = if (std.mem.endsWith(u8, item, "--must-answer")) "✎ Comment, it must be answered" else if (std.mem.endsWith(u8, item, "--must-change")) "✎ Comment, it must change" else "✎ Comment", .quote = w.buffered(), .send = "send" };
        }
        if (std.mem.startsWith(u8, item, "reply:")) {
            const id = std.fmt.parseInt(u32, item["reply:".len..], 10) catch return .{ .title = "✎ Reply", .quote = "", .send = "send" };
            if (app.review.loaded) |loaded| for (loaded.shown) |shown| for (shown.comments) |c| if (c.id == id) {
                w.print("{s}", .{c.words}) catch {};
            };
            return .{ .title = "✎ Reply, the comment is open again", .quote = w.buffered(), .send = "reply" };
        }
        if (prompt.what == .tried) {
            const colon = std.mem.indexOfScalar(u8, item, ':') orelse return failed;
            const id = std.fmt.parseInt(u32, item[0..colon], 10) catch return failed;
            const n = std.fmt.parseInt(u32, item[colon + 1 ..], 10) catch return failed;
            for (b.cards()) |card| {
                if (card.id != id) continue;
                w.print("#{d} {s}", .{ card.id, card.title }) catch {};
                for (card.checks) |check| if (check.n == n) w.print("\ncheck {d}: {s}", .{ n, check.text }) catch {};
            }
            return .{ .title = failed.title, .quote = w.buffered(), .send = failed.send };
        }
        const hash = std.mem.indexOfScalar(u8, item, '#');
        const need = for (b.needsYou()) |need| {
            if (std.mem.eql(u8, need.id, if (hash) |at| item[0..at] else item)) break need;
        } else return .{ .title = "✎ Your words", .quote = "", .send = "send" };
        w.print("{s}", .{need.text}) catch {};
        if (hash) |at| {
            const n = std.fmt.parseInt(u32, item[at + 1 ..], 10) catch return failed;
            for (need.steps) |step| if (step.n == n) w.print("\ncheck {d}: {s}", .{ n, step.text }) catch {};
            return .{ .title = failed.title, .quote = w.buffered(), .send = failed.send };
        }
        var lead: []const u8 = "\n";
        for (need.actions) |action| {
            if (action.needs != null) continue;
            w.print("{s}{s} {s}", .{ lead, action.key, action.label }) catch {};
            lead = "   ";
        }
        const quote = w.buffered();
        var title: []const u8 = "✎ Your words";
        for (need.actions) |action| {
            const needs = action.needs orelse continue;
            if (!std.mem.eql(u8, needs, "words")) continue;
            title = std.fmt.bufPrint(w.buffer[quote.len..], "✎ {s}", .{action.label}) catch title;
            break;
        }
        return .{ .title = title, .quote = quote, .send = "send" };
    }

    pub fn isTryRow(kind: feed.Kind) bool {
        return switch (kind) {
            .try_title, .try_machine, .try_step, .try_buttons => true,
            else => false,
        };
    }

    /// A line opened at the column's foot for the human's words on Your move item `id`: Enter
    /// runs its words action with them, Escape drops it.
    pub fn openWords(app: *App, id: []const u8) bool {
        if (id.len > @typeInfo(@FieldType(menu.Prompt, "target")).array.len) return true;
        var prompt: menu.Prompt = .{ .what = .words };
        @memcpy(prompt.target[0..id.len], id);
        prompt.target_len = id.len;
        app.prompt = prompt;
        app.normal = false;
        app.dirty = true;
        return true;
    }

    /// Enter on a words line: the item's words action run with what was typed as its last
    /// argument, as babylon's `argv` says. Nothing typed runs nothing.
    fn sendWords(app: *App, prompt: menu.Prompt) !void {
        app.endWords();
        const b = if (app.board) |*b| b else return;
        if (prompt.len == 0) return;
        if (std.mem.startsWith(u8, prompt.item(), "comment:")) return plan_ctl.sendComment(app, prompt);
        if (std.mem.startsWith(u8, prompt.item(), "reply:")) return plan_ctl.sendReply(app, prompt);
        if (std.mem.indexOfScalar(u8, prompt.item(), '#')) |hash| {
            const n = std.fmt.parseInt(u32, prompt.item()[hash + 1 ..], 10) catch return;
            for (b.needsYou()) |need| {
                if (!std.mem.eql(u8, need.id, prompt.item()[0..hash])) continue;
                for (need.steps) |step| {
                    if (step.n != n) continue;
                    for (step.actions) |action| {
                        const needs = action.needs orelse continue;
                        if (!std.mem.eql(u8, needs, "words")) continue;
                        return app.runWords(need.id, action, prompt.text());
                    }
                }
            }
            return;
        }
        for (b.needsYou()) |need| {
            if (!std.mem.eql(u8, need.id, prompt.item())) continue;
            for (need.actions) |action| {
                const needs = action.needs orelse continue;
                if (!std.mem.eql(u8, needs, "words")) continue;
                return app.runWords(need.id, action, prompt.text());
            }
        }
    }

    /// Runs words `action` of need `id` with `text` as its last argument. Without an `argv`
    /// babylon leaves it to arena: `babylon answer N --words TEXT`, N the number after `ask:`.
    fn runWords(app: *App, id: []const u8, action: tickets.Action, text: []const u8) !void {
        if (action.argv) |argv| {
            const full = try app.gpa.alloc([]const u8, argv.len + 1);
            defer app.gpa.free(full);
            @memcpy(full[0..argv.len], argv);
            full[argv.len] = text;
            _ = try app.runNeed(id, full);
            return;
        }
        const rest = if (std.mem.startsWith(u8, id, "ask:")) id["ask:".len..] else return;
        const digits = std.mem.indexOfNone(u8, rest, "0123456789") orelse rest.len;
        if (digits == 0) return;
        _ = try app.runNeed(id, &.{ "babylon", "answer", rest[0..digits], "--words", text });
    }

    /// A line opened at the board's foot for ticket `id`'s why in next, `was` in it to be edited:
    /// Enter puts the ticket in next, or keeps it there, with what is typed; Escape drops it.
    pub fn openWhy(app: *App, id: u32, was: []const u8) bool {
        var prompt: menu.Prompt = .{ .what = .why };
        const number = std.fmt.bufPrint(&prompt.target, "{d}", .{id}) catch return true;
        prompt.target_len = number.len;
        var keep = @min(was.len, prompt.buf.len - 4);
        while (keep < was.len and keep > 0 and was[keep] & 0xC0 == 0x80) keep -= 1;
        @memcpy(prompt.buf[0..keep], was[0..keep]);
        prompt.len = keep;
        app.prompt = prompt;
        app.normal = false;
        app.dirty = true;
        return true;
    }

    /// Enter on a why line: `babylon next N --why TEXT`, which adds the ticket at the bottom of
    /// next or, with it there, changes its why. Nothing typed runs nothing.
    pub fn sendWhy(app: *App, prompt: menu.Prompt) !void {
        if (@import("draw_swarm.zig").sendField(app, prompt)) return;
        app.endWords();
        if (prompt.len == 0) return;
        if (std.mem.startsWith(u8, prompt.item(), "close:")) {
            const id = prompt.item()["close:".len..];
            var said: [40]u8 = undefined;
            const refusal = std.fmt.bufPrint(&said, "close:{s}", .{id}) catch return;
            _ = try app.runWith(refusal, &.{ "babylon", "close", id, "--why", prompt.text() }, true);
            return;
        }
        var said: [40]u8 = undefined;
        const refusal = std.fmt.bufPrint(&said, "next:{s}", .{prompt.item()}) catch return;
        _ = try app.runNeed(refusal, &.{ "babylon", "next", prompt.item(), "--why", prompt.text() });
    }

    /// `/` on the board: a line in its header to type what the cards are narrowed to, what Enter
    /// kept already in it.
    pub fn openFind(app: *App) void {
        var prompt: menu.Prompt = .{ .what = .find };
        @memcpy(prompt.buf[0..app.find_len], app.find[0..app.find_len]);
        prompt.len = app.find_len;
        app.prompt = prompt;
        app.normal = false;
        app.dirty = true;
    }

    /// Enter on the find line: what is typed is kept, and the keys are the board's again.
    fn keepFind(app: *App, prompt: menu.Prompt) void {
        @memcpy(app.find[0..prompt.len], prompt.text());
        app.find_len = prompt.len;
        app.prompt = null;
        app.normal = app.sideDue();
        app.refind();
    }

    /// Escape: nothing is narrowed any more.
    pub fn clearFind(app: *App) void {
        app.find_len = 0;
        app.prompt = null;
        app.normal = app.sideDue();
        app.refind();
    }

    /// The pick back on the first card the narrowing leaves, in the first lane that has one.
    pub fn refind(app: *App) void {
        app.dirty = true;
        const view = if (app.home) |*open| open else return;
        view.plan_pick = 0;
    }

    /// The words line gone, the feed having its keys back.
    pub fn endWords(app: *App) void {
        app.prompt = null;
        app.normal = app.sideDue();
        app.dirty = true;
    }

    /// The doc the needs-you item of ticket `id` names, opened as the inbox's `o` opens it.
    pub fn openAskDoc(app: *App, id: u32) !void {
        const b = if (app.board) |*b| b else return;
        for (b.needsYou()) |need| if (need.ticket == id and need.doc != null) {
            _ = try app.openDoc(need);
            return;
        };
    }

    /// The doc of a row, opened: a link by `xdg-open`, a file of the ticket's worktree (its repo's
    /// checkout when it has none) in the middle column, as text.
    pub fn openDoc(app: *App, need: tickets.Need) !bool {
        const doc = need.doc orelse return true;
        if (std.mem.startsWith(u8, doc, "http://") or std.mem.startsWith(u8, doc, "https://")) {
            return app.runNeed(need.id, &.{ "xdg-open", doc });
        }
        const b = if (app.board) |*b| b else return true;
        const at = for (b.needsYou(), 0..) |n, i| {
            if (std.mem.eql(u8, n.id, need.id)) break i;
        } else return true;
        if (app.home == null) try app.goHome();
        try app.showItem(at, doc);
        return true;
    }

    /// The text of `doc` as the row `need` names it: a path of the working directory when the row
    /// has no repo, else a file of the ticket's worktree, else of its repo's checkout.
    fn readDoc(app: *App, need: tickets.Need, doc: []const u8) ?[]u8 {
        const limit: std.Io.Limit = .limited(1 << 20);
        const cwd = std.Io.Dir.cwd();
        if (need.repo.len == 0) return cwd.readFileAlloc(app.io, doc, app.gpa, limit) catch null;
        const projects = app.projects_dir orelse return null;
        if (!plainName(need.repo)) return null;
        var buf: [std.fs.max_path_bytes]u8 = undefined;
        if (need.ticket) |ticket| found: {
            const trees = std.fmt.bufPrint(&buf, "{s}/{s}/.worktrees", .{ projects, need.repo }) catch break :found;
            var dir = cwd.openDir(app.io, trees, .{ .iterate = true }) catch break :found;
            defer dir.close(app.io);
            var prefix_buf: [16]u8 = undefined;
            const prefix = std.fmt.bufPrint(&prefix_buf, "t{d}-", .{ticket}) catch break :found;
            var it = dir.iterate();
            while (it.next(app.io) catch null) |entry| {
                if (!std.mem.startsWith(u8, entry.name, prefix)) continue;
                var path: [std.fs.max_path_bytes]u8 = undefined;
                const file = std.fmt.bufPrint(&path, "{s}/{s}/{s}", .{ trees, entry.name, doc }) catch continue;
                if (cwd.readFileAlloc(app.io, file, app.gpa, limit)) |body| return body else |_| {}
            }
        }
        const file = std.fmt.bufPrint(&buf, "{s}/{s}/{s}", .{ projects, need.repo, doc }) catch return null;
        return cwd.readFileAlloc(app.io, file, app.gpa, limit) catch null;
    }

    /// meatcheck prints TOON: `comments[N]{cols}:` then a row per comment, a text with a comma,
    /// colon or quote JSON-quoted, its newlines as `\n`. The columns are read from the header.
    const toon_words =
        "function parse(s, f,  n, i, L, c, v, d) { n = 0; i = 1; L = length(s); " ++
        "while (i <= L + 1) { v = \"\"; " ++
        "if (substr(s, i, 1) == q) { i++; while (i <= L) { c = substr(s, i, 1); " ++
        "if (c == bs) { d = substr(s, i + 1, 1); v = v (d ~ /^[nrt]$/ ? \" \" : d); i += 2 } " ++
        "else if (c == q) { i++; break } else { v = v c; i++ } } } " ++
        "else { while (i <= L && substr(s, i, 1) != \",\") { v = v substr(s, i, 1); i++ } } " ++
        "f[++n] = v; i++ } return n } " ++
        "BEGIN { q = sprintf(\"%c\", 34); bs = sprintf(\"%c\", 92) } " ++
        "NR == 1 { s = $0; sub(/^[^{]*\\{/, \"\", s); sub(/\\}:.*$/, \"\", s); n = parse(s, h); for (k = 1; k <= n; k++) col[h[k]] = k } " ++
        "NR > 1 && /^ / { s = $0; sub(/^ +/, \"\", s); parse(s, r); " ++
        "a = r[col[\"start_line\"]]; b = r[col[\"end_line\"]]; " ++
        "printf \"%s:%s: %s\\n\", r[col[\"path\"]], (a == b ? a : a \"-\" b), r[col[\"text\"]] }";

    /// `o` on a check to look at the diff: meatcheck on the landed change, in a window of its own
    /// so no Claude waits on it, its comments back as the ✗'s words, none as ✓.
    pub fn lookAtDiff(app: *App, need: tickets.Need, step: tickets.TryStep) !bool {
        const ticket = need.ticket orelse return true;
        if (!plainName(need.repo)) return true;
        const projects = app.projects_dir orelse return true;
        const script =
            "cd \"$6/$1\" || exit; " ++
            "d=$(mktemp) && git diff \"$2\" >\"$d\" && out=$(meatcheck --diff \"$d\" --prompt \"$3\"); rc=$?; rm -f \"$d\"; " ++
            "[ $rc -eq 0 ] || { echo \"meatcheck failed\"; read _; exit; }; " ++
            "words=$(printf '%s\\n' \"$out\" | awk '" ++ toon_words ++ "'); " ++
            "if [ -z \"$words\" ]; then babylon tried \"$4\" \"$5\" ok; else babylon tried \"$4\" \"$5\" no \"$words\"; fi";
        var id: [12]u8 = undefined;
        var n: [12]u8 = undefined;
        var cmd: Writer.Allocating = .init(app.gpa);
        defer cmd.deinit();
        try cmd.writer.writeAll("sh -c ");
        const args = [_][]const u8{
            script,                                                   "_",
            need.repo,                                                step.range,
            step.text,                                                std.fmt.bufPrint(&id, "{d}", .{ticket}) catch return true,
            std.fmt.bufPrint(&n, "{d}", .{step.n}) catch return true, projects,
        };
        for (args, 0..) |arg, i| {
            if (i > 0) try cmd.writer.writeAll(" ");
            try tmuxQuote(&cmd.writer, arg);
        }
        try app.columnRun(false, cmd.written());
        return true;
    }

    /// The most of one tmux reply, or of a pane's answers to it queued for the terminal, kept: past
    /// it the rest is dropped.
    pub const max_reply = 4 << 20;

    /// How long an action babylon has not answered holds its place.
    pub const flight_ms = 10_000;

    /// The action babylon has not answered yet of Your move item `id` or of ticket `ticket`.
    pub fn flying(app: *const App, id: []const u8, ticket: ?u32) ?*const feed.Flight {
        for (app.flights[0..app.flights_n]) |*f| if (f.of(id, ticket)) return f;
        return null;
    }

    /// What the button `label` of item `id` or of ticket `ticket` says: its action's word while
    /// babylon has not answered it.
    pub fn buttonLabel(app: *const App, id: []const u8, ticket: ?u32, label: []const u8) []const u8 {
        const flight = app.flying(id, ticket) orelse return label;
        return if (std.mem.eql(u8, flight.label(), label)) flight.said() else label;
    }

    /// Action `label` of item `id`, of ticket `ticket`, was pressed: whether it is to run. One
    /// pressed while babylon has not answered another of the item is dropped.
    pub fn takeOff(app: *App, id: []const u8, ticket: ?u32, label: []const u8) bool {
        if (app.flying(id, ticket)) |held| {
            app.logLine("dropped {s} on {s}: {s} is unanswered", .{ label, id, held.label() });
            return false;
        }
        app.dropRefusal(id);
        if (app.flights_n == app.flights.len) return true;
        var flight = feed.Flight.init(id, ticket, label) orelse return true;
        flight.pressed = std.Io.Timestamp.now(app.io, .awake).toMilliseconds();
        flight.until = app.now + flight_ms;
        flight.by_mouse = app.by_mouse;
        flight.view = app.flightView(id, ticket);
        var buf: [std.fs.max_path_bytes]u8 = undefined;
        if (app.donePath(id, &buf)) |path| std.Io.Dir.cwd().deleteFile(app.io, path) catch {};
        app.flights[app.flights_n] = flight;
        app.flights_n += 1;
        app.dirty = true;
        return true;
    }

    /// Ends the actions babylon has refused, and those it has not answered for `flight_ms`. One
    /// it took holds its place until the board shows its item otherwise than at the press, or for
    /// `flight_ms` more.
    pub fn landFlights(app: *App) void {
        var i = app.flights_n;
        while (i > 0) {
            i -= 1;
            const flight = &app.flights[i];
            var buf: [std.fs.max_path_bytes]u8 = undefined;
            const status = if (app.donePath(flight.key(), &buf)) |path| status: {
                const text = std.Io.Dir.cwd().readFileAlloc(app.io, path, app.gpa, .limited(64)) catch break :status null;
                defer app.gpa.free(text);
                // `echo $s >` makes the file before it writes the status: read it again next loop
                if (std.mem.trim(u8, text, " \n").len == 0) break :status null;
                std.Io.Dir.cwd().deleteFile(app.io, path) catch break :status null;
                break :status std.mem.eql(u8, std.mem.trim(u8, text, " \n"), "0");
            } else null;
            if (status == true) {
                flight.answered = true;
                flight.until = app.now + flight_ms;
                if (app.flightView(flight.key(), flight.ticket) == flight.view) continue;
            }
            if (status == null and app.now < flight.until) continue;
            if (status == null and !flight.answered) {
                app.logLine("{s} on {s}: no answer in {d} ms", .{ flight.label(), flight.key(), flight_ms });
                var key_buf: [96]u8 = undefined;
                const key = key_buf[0..flight.key_len];
                @memcpy(key, flight.key());
                if (app.refuse(key, "no answer from babylon")) |_| {
                    if (flight.ticket) |ticket| if (app.ticketCard(ticket)) |card| {
                        app.refusals.items[app.refusals.items.len - 1].state = cardState(card);
                    };
                } else |_| {}
            }
            app.flights_n -= 1;
            app.flights[i] = app.flights[app.flights_n];
            app.dirty = true;
        }
    }

    /// Whether `need` is a notice: an item that waits on the human and was not in the board
    /// before. Arena's first board, with `before` null, notices nothing.
    pub fn isNewNeed(before: ?[]const tickets.Need, need: tickets.Need) bool {
        const was = before orelse return false;
        if (need.status) return false;
        for (was) |w| if (std.mem.eql(u8, w.id, need.id)) return false;
        return true;
    }

    /// One desktop notice, from notify-send where there is one, for each item of the board just read
    /// that `before` lacked. Its words are cut to what the shell takes as they are.
    pub fn announceNeeds(app: *App, before: ?[]const tickets.Need) !void {
        const b = if (app.board) |*b| b else return;
        for (b.needsYou()) |need| {
            if (!isNewNeed(before, need)) continue;
            var words: [80]u8 = undefined;
            const n = @min(words.len, need.text.len);
            for (need.text[0..n], words[0..n]) |c, *out| out.* = if (std.ascii.isAlphanumeric(c) or c == ' ' or c == '.' or c == ',') c else '_';
            var kind: [24]u8 = undefined;
            const k = @min(kind.len, need.kind.len);
            for (need.kind[0..k], kind[0..k]) |c, *out| out.* = if (std.ascii.isAlphanumeric(c)) c else '_';
            try app.send(.ignore, "run-shell -b \"(command -v notify-send && notify-send -a arena -- 'needs you: {s}' '{s}') >/dev/null 2>&1; :\"", .{ kind[0..k], words[0..n] });
        }
    }

    /// A new board was read: the actions babylon took whose item it shows otherwise than at the
    /// press end. A board built before babylon took one shows it as it was, and keeps it.
    pub fn boardRead(app: *App) void {
        var i = app.flights_n;
        while (i > 0) {
            i -= 1;
            const flight = &app.flights[i];
            if (!flight.answered or app.flightView(flight.key(), flight.ticket) == flight.view) continue;
            app.flights_n -= 1;
            app.flights[i] = app.flights[app.flights_n];
            app.dirty = true;
        }
    }

    /// What the board shows of Your move item `id` and of ticket `ticket`, as one number: it
    /// differs when an item of either comes or goes or its words change, or the card's status or
    /// holder.
    fn flightView(app: *const App, id: []const u8, ticket: ?u32) u64 {
        var h = std.hash.Wyhash.init(0);
        if (app.board) |*b| for (b.needsYou()) |need| if (std.mem.eql(u8, need.id, id) or (ticket != null and need.ticket == ticket)) {
            h.update(need.id);
            h.update(need.text);
            h.update(need.about);
            h.update(need.machine);
        };
        if (ticket) |t| if (app.ticketCard(t)) |card| {
            const state = cardState(card);
            h.update(std.mem.asBytes(&state));
        };
        return h.final();
    }

    /// What a card's status and holder are, as one number: it differs when either changes.
    fn cardState(card: *const tickets.Card) u32 {
        return @as(u32, @backingInt(card.status)) * 2 + @intFromBool(card.holder() != null) + 1;
    }

    /// Whether the note of `card:N` still holds: its card is as it was when the note was said.
    pub fn cardNoteHolds(app: *const App, r: feed.Refusal) bool {
        const ticket = std.fmt.parseInt(u32, r.id["card:".len..], 10) catch return false;
        const card = app.ticketCard(ticket) orelse return false;
        return cardState(card) == r.state;
    }

    /// A frame was written: logs how long after its press each new unanswered action was drawn.
    pub fn flightsDrawn(app: *App) void {
        for (app.flights[0..app.flights_n]) |*flight| {
            if (flight.drawn) continue;
            flight.drawn = true;
            const took = std.Io.Timestamp.now(app.io, .awake).toMilliseconds() - flight.pressed;
            app.logLine("{s} on {s}: \"{s}\" drawn {d} ms after the {s}", .{ flight.label(), flight.key(), flight.said(), took, if (flight.by_mouse) "click" else "key" });
        }
    }

    /// Where the command of an unanswered action of `id` says it has ended, with its exit status.
    pub fn donePath(app: *const App, id: []const u8, buf: []u8) ?[]const u8 {
        const dir = app.board_dir orelse return null;
        return std.fmt.bufPrint(buf, "{s}/done-{s}", .{ dir, id }) catch null;
    }

    /// A line added to arena's log, beside its reports.
    pub fn logLine(app: *App, comptime fmt: []const u8, args: anytype) void {
        const dir = std.fs.path.dirname(app.reports_dir orelse return) orelse return;
        var path_buf: [std.fs.max_path_bytes]u8 = undefined;
        const path = std.fmt.bufPrint(&path_buf, "{s}/log", .{dir}) catch return;
        var line_buf: [512]u8 = undefined;
        const line = std.fmt.bufPrint(&line_buf, "{d} " ++ fmt ++ "\n", .{app.epoch} ++ args) catch return;
        const file = std.Io.Dir.cwd().createFile(app.io, path, .{ .truncate = false }) catch return;
        defer file.close(app.io);
        file.writePositionalAll(app.io, line, file.length(app.io) catch return) catch {};
    }

    /// `argv`, run for Your move item `id` through tmux: babylon's refusal is written beside its
    /// board, for the feed to say in place of the item's buttons.
    pub fn runNeed(app: *App, id: []const u8, argv: []const []const u8) !bool {
        return app.runWith(id, argv, false);
    }

    /// `runNeed`, and with `report` also a word on success, `ok`, for arena to read: the board's
    /// start closes it only then.
    pub fn runWith(app: *App, id: []const u8, argv: []const []const u8, report: bool) !bool {
        return app.runMarked(id, argv, report, if (app.flying(id, null) != null) id else null);
    }

    /// How long the plan's foot says what was sent to babylon.
    pub const sent_ms = 6_000;

    /// `argv` was sent: its words, less the program's name, are what the plan's foot says, so a
    /// key that changes nothing on screen at once still answers.
    pub fn noteSent(app: *App, argv: []const []const u8) void {
        var w: Writer = .fixed(&app.sent);
        for (argv[@min(argv.len, 1)..], 0..) |arg, i| {
            if (i > 0) w.writeAll(" ") catch break;
            w.writeAll(text_mod.clip(arg, app.sent.len - w.end)) catch break;
        }
        app.sent_len = w.end;
        app.sent_until = app.now + sent_ms;
        app.clearSentRefused();
    }

    /// babylon refused what the plan sent it: its words, every line of them, take the place of
    /// what the foot said was sent.
    pub fn sentRefused(app: *App, text: []const u8) !void {
        var clean: std.ArrayList(u8) = .empty;
        errdefer clean.deinit(app.gpa);
        var lines = std.mem.tokenizeScalar(u8, text, '\n');
        while (lines.next()) |line| {
            if (clean.items.len > 0) try clean.append(app.gpa, ' ');
            try text_mod.appendClean(&clean, app.gpa, std.mem.trim(u8, line, " "));
        }
        if (clean.items.len == 0) try clean.appendSlice(app.gpa, "babylon refused it and said nothing");
        app.clearSentRefused();
        app.cancelling = 0;
        app.sent_refused = try clean.toOwnedSlice(app.gpa);
        app.sent_len = 0;
        app.dirty = true;
    }

    pub fn clearSentRefused(app: *App) void {
        const text = app.sent_refused orelse return;
        app.gpa.free(text);
        app.sent_refused = null;
        app.dirty = true;
    }

    /// What was sent to babylon, while the foot still says it.
    pub fn sentSaid(app: *const App) ?[]const u8 {
        return if (app.sent_len > 0 and app.now < app.sent_until) app.sent[0..app.sent_len] else null;
    }

    pub const LaneUndo = struct { ticket: u32, move: bool, cmd: [80]u8 = undefined, len: usize, until: i64 };

    pub const Asking = struct { what: enum { close, withdraw, reopen, priority, cut, push, pull, machine, drop, cancel_run }, id: u32, ticket: u32 = 0 };

    pub const Undo = struct {
        said_buf: [48]u8 = undefined,
        said_len: usize = 0,
        cmd_buf: [80]u8 = undefined,
        cmd_len: usize = 0,

        pub fn said(u: *const Undo) []const u8 {
            return u.said_buf[0..u.said_len];
        }

        pub fn cmd(u: *const Undo) []const u8 {
            return u.cmd_buf[0..u.cmd_len];
        }
    };

    /// A babylon command of the plan's, in `fmt`'s words, none of them holding a space: the
    /// foot says it was sent, and a refusal in its place. What could take back the command
    /// before it no longer can.
    pub fn tellBabylon(app: *App, comptime fmt: []const u8, args: anytype) !void {
        app.undo = null;
        var buf: [512]u8 = undefined;
        const line = try std.fmt.bufPrint(&buf, fmt, args);
        var argv: [12][]const u8 = undefined;
        var n: usize = 0;
        var words = std.mem.tokenizeScalar(u8, line, ' ');
        while (words.next()) |word| : (n += 1) argv[n] = word;
        _ = try app.runMarked("sent", argv[0..n], false, null);
    }

    /// `runWith`, the command saying it has ended for the unanswered action `flight`.
    pub fn runMarked(app: *App, id: []const u8, argv: []const []const u8, report: bool, flight: ?[]const u8) !bool {
        app.noteSent(argv);
        // a refusal under a next row stays only until the next key of either
        if (std.mem.startsWith(u8, id, "next:")) {
            var i: usize = app.refusals.items.len;
            while (i > 0) {
                i -= 1;
                const r = app.refusals.items[i];
                if (!std.mem.startsWith(u8, r.id, "next:")) continue;
                app.gpa.free(r.id);
                app.gpa.free(r.text);
                _ = app.refusals.orderedRemove(i);
            }
        }
        app.dropRefusal(id);
        if (report) app.clearStartRefusal();
        var buf: [std.fs.max_path_bytes]u8 = undefined;
        const path = app.refusalPath(id, &buf) orelse "/dev/null";
        var cmd: Writer.Allocating = .init(app.gpa);
        defer cmd.deinit();
        try cmd.writer.writeAll("out=$(");
        for (argv, 0..) |arg, i| {
            if (i > 0) try cmd.writer.writeAll(" ");
            try shellQuote(&cmd.writer, arg);
        }
        try cmd.writer.writeAll(" 2>&1); s=$?; [ $s = 0 ]");
        if (std.mem.eql(u8, id, "report")) {
            try cmd.writer.writeAll(" && printf 'ok %s\\n' \"$out\" >");
            try shellQuote(&cmd.writer, path);
        } else if (report) {
            try cmd.writer.writeAll(" && printf ok >");
            try shellQuote(&cmd.writer, path);
        }
        try cmd.writer.writeAll(if (std.mem.eql(u8, id, "report")) " || printf 'no %s\\n' \"$out\" >" else " || printf '%s\\n' \"$out\" >");
        try shellQuote(&cmd.writer, path);
        var done_buf: [std.fs.max_path_bytes]u8 = undefined;
        if (flight) |key| if (app.donePath(key, &done_buf)) |done| {
            try cmd.writer.writeAll("; echo $s >");
            try shellQuote(&cmd.writer, done);
        };
        // tmux reads the line as a format, in double quotes: # is ##, and \, " and $ escaped
        var line: Writer.Allocating = .init(app.gpa);
        defer line.deinit();
        for (cmd.written()) |c| switch (c) {
            '#' => try line.writer.writeAll("##"),
            '\n' => try line.writer.writeAll("\\n"),
            '\\', '"', '$' => try line.writer.print("\\{c}", .{c}),
            else => try line.writer.writeByte(c),
        };
        try app.send(.ignore, captured("{s}"), .{line.written()});
        app.dirty = true;
        return true;
    }

    /// Where babylon's refusal of Your move item `id` is written for arena to read.
    pub fn refusalPath(app: *const App, id: []const u8, buf: []u8) ?[]const u8 {
        const dir = app.board_dir orelse return null;
        return std.fmt.bufPrint(buf, "{s}/refused-{s}", .{ dir, id }) catch null;
    }

    pub const CheckAsk = struct { ticket: u32, n: u32, cmds: [512]u8 = undefined, len: usize = 0 };
    pub const CheckRun = struct { ticket: u32, n: u32, pane: ?u32 = null, done: bool = false };

    /// What arena says of check `n` of ticket `ticket`, under its tile and in its modal, as the
    /// lines of `text`.
    fn checkNote(app: *App, ticket: u32, comptime fmt: []const u8, args: anytype) !void {
        var id: [24]u8 = undefined;
        var clean: std.ArrayList(u8) = .empty;
        defer clean.deinit(app.gpa);
        var raw: [4096]u8 = undefined;
        const text = std.fmt.bufPrint(&raw, fmt, args) catch return;
        try @import("text.zig").appendClean(&clean, app.gpa, text);
        const owned_id = try app.gpa.dupe(u8, std.fmt.bufPrint(&id, "try:{d}", .{ticket}) catch return);
        errdefer app.gpa.free(owned_id);
        app.dropRefusal(owned_id);
        try app.refusals.append(app.gpa, .{ .id = owned_id, .text = try clean.toOwnedSlice(app.gpa) });
        app.dirty = true;
    }

    /// `r` on check `n` of ticket `ticket`, whose words are `text`: shows the commands in them,
    /// which run only on ⏎. Whether the text held any.
    pub fn checkOffer(app: *App, ticket: u32, n: u32, text: []const u8) !bool {
        var ask: CheckAsk = .{ .ticket = ticket, .n = n };
        const found = runcheck.find(text, &ask.cmds);
        if (found.len == 0) return false;
        ask.len = found.len;
        app.check_ask = ask;
        try app.checkNote(ticket, "run check {d}?\n{s}\n⏎ run · esc cancel", .{ n, found });
        return true;
    }

    /// The ask dropped, with what it said.
    pub fn checkCancel(app: *App) void {
        const ask = app.check_ask orelse return;
        app.check_ask = null;
        var id: [24]u8 = undefined;
        app.dropRefusal(std.fmt.bufPrint(&id, "try:{d}", .{ask.ticket}) catch return);
        app.dirty = true;
    }

    /// Where check `n` of ticket `ticket` writes its exit code and output while it runs.
    fn checkDir(app: *const App, ticket: u32, n: u32, buf: []u8) ?[]const u8 {
        const dir = app.board_dir orelse return null;
        return std.fmt.bufPrint(buf, "{s}/check-{d}-{d}", .{ dir, ticket, n }) catch null;
    }

    /// ⏎ on the ask: its commands run in a window of their own named `check #N`, which stays
    /// open for the output; arena reads the exit code and the last lines off its files.
    pub fn checkStart(app: *App) !void {
        const ask = app.check_ask orelse return;
        app.check_ask = null;
        var dir_buf: [std.fs.max_path_bytes]u8 = undefined;
        const dir = app.checkDir(ask.ticket, ask.n, &dir_buf) orelse return app.checkCancel();
        const script =
            "d=$1; mkdir -p \"$d\" && rm -f \"$d/rc\" \"$d/out\" && printf '%s' \"${TMUX_PANE#%}\" >\"$d/pane\"; " ++
            "{ sh -c \"$2\"; echo $? >\"$d/rc.t\"; } 2>&1 | tee \"$d/out\"; mv \"$d/rc.t\" \"$d/rc\"; " ++
            "printf '\\nexit %s · ⏎ closes\\n' \"$(cat \"$d/rc\")\"; read _";
        var cmd: Writer.Allocating = .init(app.gpa);
        defer cmd.deinit();
        try cmd.writer.writeAll("sh -c ");
        for ([_][]const u8{ script, "_", dir, ask.cmds[0..ask.len] }, 0..) |arg, i| {
            if (i > 0) try cmd.writer.writeAll(" ");
            try tmuxQuote(&cmd.writer, arg);
        }
        for ([_][]const u8{ "rc", "pane", "out" }) |name| {
            var path: [std.fs.max_path_bytes]u8 = undefined;
            const at = std.fmt.bufPrint(&path, "{s}/{s}", .{ dir, name }) catch continue;
            std.Io.Dir.cwd().deleteFile(app.io, at) catch {};
        }
        try app.columnRun(true, cmd.written());
        for (app.check_runs.items, 0..) |run, i| if (run.ticket == ask.ticket and run.n == ask.n) {
            _ = app.check_runs.orderedRemove(i);
            break;
        };
        try app.check_runs.append(app.gpa, .{ .ticket = ask.ticket, .n = ask.n });
        try app.checkNote(ask.ticket, "check {d} running · ⏎ to its window", .{ask.n});
    }

    /// The window a check was run in: its last run's.
    pub fn checkRunOf(app: *const App, ticket: u32, n: u32) ?CheckRun {
        var found: ?CheckRun = null;
        for (app.check_runs.items) |run| if (run.ticket == ticket and run.n == n) {
            found = run;
        };
        return found;
    }

    /// Reads what the running checks wrote: the pane of the window, then the exit code and the
    /// last five lines of output, which are said under the check.
    pub fn checkPoll(app: *App) !void {
        for (app.check_runs.items) |*run| {
            if (run.done) continue;
            var dir_buf: [std.fs.max_path_bytes]u8 = undefined;
            const dir = app.checkDir(run.ticket, run.n, &dir_buf) orelse continue;
            if (run.pane == null) if (app.readCheckFile(dir, "pane")) |text| {
                defer app.gpa.free(text);
                run.pane = std.fmt.parseInt(u32, std.mem.trim(u8, text, " \n"), 10) catch null;
            };
            const rc = app.readCheckFile(dir, "rc") orelse continue;
            defer app.gpa.free(rc);
            run.done = true;
            const out = app.readCheckFile(dir, "out") orelse try app.gpa.dupe(u8, "");
            defer app.gpa.free(out);
            var tail: [2048]u8 = undefined;
            try app.checkNote(run.ticket, "check {d}: exit {s}\n{s}\n⏎ to its window", .{ run.n, std.mem.trim(u8, rc, " \n"), lastLines(out, 5, &tail) });
        }
    }

    fn readCheckFile(app: *const App, dir: []const u8, name: []const u8) ?[]u8 {
        var path: [std.fs.max_path_bytes]u8 = undefined;
        const at = std.fmt.bufPrint(&path, "{s}/{s}", .{ dir, name }) catch return null;
        return std.Io.Dir.cwd().readFileAlloc(app.io, at, app.gpa, .limited(1 << 16)) catch null;
    }

    /// A refusal read for Your move item `id`, said in its place until it is acted on again or
    /// leaves the feed.
    pub fn refuse(app: *App, id: []const u8, text: []const u8) !void {
        app.dropRefusal(id);
        const line = std.mem.trim(u8, text, " \n");
        const first = line[0 .. std.mem.indexOfScalar(u8, line, '\n') orelse line.len];
        var clean: std.ArrayList(u8) = .empty;
        errdefer clean.deinit(app.gpa);
        try @import("text.zig").appendClean(&clean, app.gpa, first);
        const owned_id = try app.gpa.dupe(u8, id);
        errdefer app.gpa.free(owned_id);
        try app.refusals.append(app.gpa, .{ .id = owned_id, .text = try clean.toOwnedSlice(app.gpa) });
        app.dirty = true;
    }

    /// babylon's answer to the board's start: `ok` closes the board, anything else is drawn on
    /// the card where its start button was.
    pub fn startAnswered(app: *App, text: []const u8) !void {
        const line = std.mem.trim(u8, text, " \n");
        if (std.mem.eql(u8, line, "ok")) return;
        if (app.home == null) return;
        const first = line[0 .. std.mem.indexOfScalar(u8, line, '\n') orelse line.len];
        var clean: std.ArrayList(u8) = .empty;
        errdefer clean.deinit(app.gpa);
        try @import("text.zig").appendClean(&clean, app.gpa, first);
        if (clean.items.len == 0) try clean.appendSlice(app.gpa, "babylon refused to start it");
        app.clearStartRefusal();
        app.start_refused = try clean.toOwnedSlice(app.gpa);
        app.dirty = true;
    }

    /// babylon's answer to the report key's filing: `ok` and its words, or `no` and why.
    pub fn reportAnswered(app: *App, text: []const u8) !void {
        const line = std.mem.trim(u8, text, " \n");
        const failed = !(std.mem.eql(u8, line, "ok") or std.mem.startsWith(u8, line, "ok "));
        const body = if (failed) std.mem.trim(u8, line[@min(3, line.len)..], " \n") else std.mem.trim(u8, line[2..], " \n");
        const first = body[0 .. std.mem.indexOfScalar(u8, body, '\n') orelse body.len];
        var clean: std.ArrayList(u8) = .empty;
        errdefer clean.deinit(app.gpa);
        if (failed) {
            try @import("text.zig").appendClean(&clean, app.gpa, first);
            if (clean.items.len == 0) try clean.appendSlice(app.gpa, "babylon refused the report");
        } else if (std.mem.indexOfScalar(u8, first, '#')) |at| {
            var end = at + 1;
            while (end < first.len and std.ascii.isDigit(first[end])) end += 1;
            try clean.print(app.gpa, "filed {s}", .{first[at..end]});
        } else try clean.appendSlice(app.gpa, "filed");
        app.clearReportSaid();
        app.report_said = try clean.toOwnedSlice(app.gpa);
        app.report_failed = failed;
        app.dirty = true;
    }

    /// Says in the foot that arena was replaced by a new build, and which ticket's it was.
    /// Says in the foot, until `until`, that the build installed would not start.
    pub fn notUpdated(app: *App, until: i64) !void {
        app.clearReportSaid();
        app.report_said = try app.gpa.dupe(u8, "the new build would not start: this one stays");
        app.report_failed = true;
        app.report_until = until;
        app.dirty = true;
    }

    pub fn updated(app: *App, ticket: ?u32, until: i64) !void {
        var said: [32]u8 = undefined;
        const line = if (ticket) |id|
            try std.fmt.bufPrint(&said, "arena updated · #{d}", .{id})
        else
            "arena updated";
        app.clearReportSaid();
        app.report_said = try app.gpa.dupe(u8, line);
        app.report_failed = false;
        app.report_until = until;
        app.dirty = true;
    }

    /// Whether nothing is half done that a restart would drop: no drag, no box or prompt over
    /// the screen.
    pub fn quiet(app: *const App) bool {
        if (app.drag != .none or app.menu != null or app.prompt != null) return false;
        if (app.home) |view| if (view.goal_open) return false;
        if (app.overview != null or app.popup != null) return false;
        return if (app.home) |view| !view.boxed() else true;
    }

    pub fn clearReportSaid(app: *App) void {
        const text = app.report_said orelse return;
        app.gpa.free(text);
        app.report_said = null;
        app.report_until = 0;
        app.dirty = true;
    }

    fn clearStartRefusal(app: *App) void {
        const text = app.start_refused orelse return;
        app.gpa.free(text);
        app.start_refused = null;
        app.dirty = true;
    }

    pub fn dropRefusal(app: *App, id: []const u8) void {
        var i: usize = 0;
        while (i < app.refusals.items.len) {
            const r = app.refusals.items[i];
            if (!std.mem.eql(u8, r.id, id)) {
                i += 1;
                continue;
            }
            app.gpa.free(r.id);
            app.gpa.free(r.text);
            _ = app.refusals.orderedRemove(i);
        }
    }

    /// The row of window `index` of `s` its panes start on: under its top edge, and in the
    /// orchestrator's own window beside the board, under the top pane too.
    pub fn winTop(app: *const App, s: *const Session, index: usize) u16 {
        if (index != 0 or !s.orchestrator() or !app.sided()) return 1;
        return win_top.height(app);
    }

    /// Whether the top pane is drawn: babylon's board is there.
    pub fn topShown(app: *const App) bool {
        return app.board != null;
    }

    /// The rows the orchestrator's window gives up at its foot to what it points at.
    pub fn winFoot(app: *const App, s: *const Session, index: usize) u16 {
        if (index != 0 or !s.orchestrator() or !app.sided()) return 0;
        return win_foot.height(app, app.winTop(s, index));
    }

    /// The orchestrator's own window: its session's first.
    pub fn orchestratorWindow(app: *const App) ?*Window {
        const at = app.orchestratorSession() orelse return null;
        const wins = app.sessions.items[at].wins.items;
        return if (wins.len > 0) wins[0] else null;
    }

    /// Whether it is drawn there, arena in its session.
    pub fn sideShown(app: *const App) bool {
        const s = app.cur() orelse return false;
        return app.sided() and s.orchestrator();
    }

    /// Whether arena is in its session once tmux has made the switches asked of it: what is typed
    /// goes by this, so none of it by where arena was while a switch is unanswered.
    pub fn sideDue(app: *const App) bool {
        const s = app.sessionById(app.bound()) orelse return false;
        return app.sided() and s.orchestrator();
    }

    /// Whether its column is the one focused: the keys and the mouse are then its own, as any
    /// window's.
    pub fn sideFocused(app: *const App) bool {
        const view = app.home orelse return false;
        return view.focus == .orchestrator and (!view.boxed() or view.aside) and app.sideDue();
    }

    /// Plan's width: the screen less the drawer's, and less the middle column's when a Claude's is
    /// open and leaves Plan `plan_min` cells; every other box is drawn over Plan, which keeps its width.
    pub fn boardW(app: *const App) u16 {
        const room = app.columnRoom();
        const view = app.home orelse return room;
        if (!view.columnOpen() or view.claude == null) return room;
        const left = room -| detailWidth(room).box;
        return if (left >= plan_min) left else room;
    }

    /// Whether Plan lays out as #905's one column: its own width is under `half_below`.
    pub fn oneColumn(app: *const App) bool {
        return app.home != null and app.boardW() < half_below and plan_ctl.hasPlan(app);
    }

    /// A new terminal size, with its cells' in pixels when the terminal says (0 when not):
    /// every strip is put in place again once tmux has been told.
    pub fn resized(app: *App, cols: u16, rows: u16, cell_w: u16, cell_h: u16) !void {
        // the column that has the keys stays when the screen narrows under it
        const had_keys = app.sided() and app.columnFocused();
        app.term_w = cols;
        app.cell_w = cell_w;
        app.cell_h = cell_h;
        if (had_keys) app.home.?.alone = true;
        app.view_h = @max(1, rows -| 1);
        app.fit();
        // A tmux without the pixels patch refuses the second, and keeps the first.
        try app.send(.ignore, "refresh-client -C {d}x{d}", .{ cols, rows });
        if (cell_w > 0 and cell_h > 0)
            try app.send(.ignore, "refresh-client -C {d}x{d},{d}x{d}", .{ cols, rows, cell_w, cell_h });
        for (app.sessions.items) |s| s.placed = false;
        app.want_list = true;
    }

    /// The cells of each window's tab on the row under the strip: its number, a space, its name
    /// cut to `tab_name`, a space and a cell for its mark. Empty past `max_tabs` windows.
    pub fn tabWidths(s: *const Session, out: *[max_tabs]usize) []const usize {
        if (s.wins.items.len > max_tabs) return &.{};
        for (s.wins.items, 0..) |win, i| {
            const name = std.unicode.utf8CountCodepoints(win.name) catch win.name.len;
            out[i] = std.fmt.count("{d}", .{i + 1}) + 1 + @min(name, tab_name) + 2;
        }
        return out[0..s.wins.items.len];
    }

    fn sessionBy(app: *App, delta: i32) !void {
        const at = app.sessionIndex(app.current) orelse return;
        const next = @as(i32, @intCast(at)) + delta;
        if (next < 0 or next >= app.listedSessions()) return;
        try app.sessionTo(@intCast(next));
    }

    pub fn sessionTo(app: *App, index: usize) !void {
        app.orchestrating = false;
        const to = app.sessions.items[index];
        if (to.id == app.bound()) return;
        if (app.sessionById(app.bound())) |from| try app.see(from);
        app.slide = if (index > app.sessionIndex(app.bound()) orelse index) 1 else -1;
        try app.switchTo(to.id);
    }

    fn switchTo(app: *App, id: u32) !void {
        app.heading = id;
        app.switches += 1;
        try app.send(.switched, "switch-client -t '${d}'", .{id});
    }

    /// The session arena is in once tmux has done what it was asked: the one it last asked for
    /// while that is still there, else the one tmux last said.
    fn bound(app: *const App) ?u32 {
        if (app.heading) |id| if (app.sessionIndex(id) != null) return id;
        return app.current;
    }

    /// A step along the strip of the session arena is bound for: typed while a switch is
    /// unanswered, it is not lost, nor made in the session being left.
    pub fn focusBy(app: *App, delta: i32) !void {
        const s = app.sessionById(app.bound()) orelse return;
        const next = @as(i32, @intCast(s.focus)) + delta;
        if (next < 0 or next >= s.wins.items.len) return;
        try app.focusIn(s, @intCast(next));
    }

    /// To a window of the session shown, which is where a click's index is from.
    pub fn focusTo(app: *App, index: usize) !void {
        const s = app.cur() orelse return;
        try app.focusIn(s, index);
    }

    fn focusIn(app: *App, s: *Session, index: usize) !void {
        app.orchestrating = false;
        try app.see(s);
        s.focus = index;
        try app.send(.ignore, "select-window -t @{d}", .{s.wins.items[index].id});
        app.dirty = true;
    }

    pub const Name = union(enum) { window: u32, pane: u32 };

    /// Puts the pane's selected text on the system clipboard and the primary selection, through
    /// the terminal.
    pub fn copy(app: *App, pane: *Pane) !void {
        const screen = pane.term.screens.active;
        const sel = screen.selection orelse return;
        const text = try screen.selectionString(app.gpa, .{ .sel = sel, .trim = true });
        defer app.gpa.free(text);
        if (text.len == 0) return;
        try app.osc52(text);
    }

    /// Puts `text` on the clipboard and says how much, in the foot, for a moment.
    pub fn copyText(app: *App, text: []const u8) !void {
        if (text.len == 0) return;
        try app.osc52(text);
        var said: [32]u8 = undefined;
        const line = std.fmt.bufPrint(&said, "copied {d} chars", .{cellCount(text)}) catch return;
        app.clearReportSaid();
        app.report_said = try app.gpa.dupe(u8, line);
        app.report_failed = false;
        app.report_until = app.now + copied_ms;
        app.dirty = true;
    }

    /// How long the foot says what was copied.
    const copied_ms = 1500;

    fn osc52(app: *App, text: []const u8) !void {
        const encoder = std.base64.standard.Encoder;
        for ([_][]const u8{ "\x1b]52;c;", "\x1b]52;p;" }) |intro| {
            try app.out.appendSlice(app.gpa, intro);
            _ = encoder.encode(try app.out.addManyAsSlice(app.gpa, encoder.calcSize(text.len)), text);
            try app.out.append(app.gpa, 0x07);
        }
    }

    /// Opens the search prompt. Anything selected is let go, so the search starts from the newest.
    fn openSearch(app: *App) void {
        if (app.searchPane()) |pane| pane.term.screens.active.clearSelection();
        app.prompt = .{ .what = .search };
        app.dirty = true;
    }

    /// The pane a search looks in: the popup's, else the focused window's active one.
    fn searchPane(app: *App) ?*Pane {
        if (app.popup != null) return app.popupPane();
        const s = app.cur() orelse return null;
        return (s.focused() orelse return null).activePane();
    }

    /// Finds the prompt's text in the active pane's history, the match before the one last
    /// found, selects it and brings it into view. Past the oldest it starts again from the newest.
    fn searchNext(app: *App) !void {
        const prompt = &app.prompt.?;
        const pane = app.searchPane() orelse return;
        const query = prompt.text();
        if (query.len == 0) return;
        const screen = pane.term.screens.active;
        const bottom = screen.pages.pin(.{ .active = .{ .x = 0, .y = pane.term.rows - 1 } }) orelse return;
        var passes: u2 = if (screen.selection == null) 1 else 2;
        var at: ?vt.Pin = if (screen.selection) |sel| sel.start().up(1) else bottom;
        var buf: [1024]u8 = undefined;
        while (passes > 0) : ({
            passes -= 1;
            at = bottom;
        }) {
            while (at) |pin| : (at = pin.up(1)) {
                var row: Writer = .fixed(&buf);
                var whole = pin;
                whole.x = 0;
                const last = pane.term.cols - 1;
                var row_end = whole;
                row_end.x = last;
                screen.dumpString(&row, .{ .tl = whole, .br = row_end, .unwrap = false }) catch {};
                const text = row.buffered();
                const found = std.ascii.findIgnoreCase(text, query) orelse continue;
                var start = whole;
                start.x = @intCast(@min(last, std.unicode.utf8CountCodepoints(text[0..found]) catch found));
                var end = whole;
                end.x = @intCast(@min(last, start.x + (std.unicode.utf8CountCodepoints(query) catch query.len) - 1));
                try screen.select(vt.Selection.init(start, end, false));
                if (screen.pages.pointFromPin(.screen, whole)) |point| {
                    // near the top, clear of the prompt in the middle
                    pane.term.scrollViewport(.{ .row = point.coord().y -| 2 });
                }
                prompt.missed = false;
                return;
            }
        }
        prompt.missed = true;
    }

    /// A window by where it is: which session of the list, which window of the session.
    pub const Spot = struct { session: usize, win: usize };

    /// The outer size of a window's picture in the overview.
    pub const thumb_w = 26;
    pub const thumb_h = 7;

    /// The row a session's name is on in the overview, its windows' pictures in the rows under
    /// it; null when it is off the screen. As many sessions show as fit, the picked one among them.
    pub fn overviewRow(app: *const App, session: usize) ?u16 {
        const spot = app.overview orelse return null;
        const block = thumb_h + 1;
        const shown: usize = @max(1, app.view_h / block);
        const first = if (spot.session >= shown) spot.session - shown + 1 else 0;
        if (session < first or session >= first + shown or session >= app.listedSessions()) return null;
        return @intCast((session - first) * block);
    }

    /// The top left corner of a window's picture in the overview; null when it is off the screen.
    pub fn thumbAt(app: *const App, at: Spot) ?struct { x: u16, y: u16 } {
        const spot = app.overview orelse return null;
        const row = app.overviewRow(at.session) orelse return null;
        const stride = thumb_w + 1;
        const across: usize = @max(1, (app.view_w + 1) / stride);
        const first = if (at.session == spot.session and spot.win >= across) spot.win - across + 1 else 0;
        if (at.win < first or at.win >= first + across) return null;
        return .{ .x = @intCast(app.term_w - app.view_w + (at.win - first) * stride), .y = row + 1 };
    }

    /// Opens the overview on the window in view. The other sessions' panes are captured again,
    /// so their pictures are of now and not of when arena was last there.
    pub fn openOverview(app: *App) void {
        const at = app.sessionIndex(app.current) orelse return;
        app.overview = .{ .session = at, .win = app.sessions.items[at].focus };
        for (app.sessions.items) |s| {
            if (s.id == app.current) continue;
            for (s.wins.items) |win| for (win.panes.items) |pane| {
                if (pane.seed == .done) pane.seed = .wanted;
            };
        }
        app.want_list = true;
        app.dirty = true;
    }

    /// A key in the overview: h, j, k, l and the arrows move, Enter goes to the window picked,
    /// Escape and q close.
    pub fn overviewKey(app: *App, key: []const u8) !void {
        app.dirty = true;
        const count = app.listedSessions();
        if (count == 0) {
            app.overview = null;
            return;
        }
        const spot = &app.overview.?;
        spot.session = @min(spot.session, count - 1);
        const is = anyKey;
        if (is(key, &.{ "h", "\x1b[D", "\x1bOD" })) spot.win -|= 1;
        if (is(key, &.{ "l", "\x1b[C", "\x1bOC" })) spot.win += 1;
        spot.session = movedPick(spot.session, count, key);
        const s = app.sessions.items[spot.session];
        spot.win = @min(spot.win, s.wins.items.len -| 1);
        if (isBack(key)) app.overview = null;
        if (isOpen(key) and s.wins.items.len > 0) {
            const win = spot.win;
            app.overview = null;
            try mouse.jumpTo(app, s, win);
        }
    }

    fn toggleHome(app: *App) !void {
        app.orchestrating = false;
        app.dirty = true;
        if (app.home != null) return app.closeBoard();
        try app.goHome();
    }

    /// Ticket `id`'s whole detail asked of babylon and shown over the open board. False with
    /// nowhere for babylon to write it.
    pub fn openDetail(app: *App, id: u32) !bool {
        return app.openText(id, "detail", false);
    }

    /// Ticket `id`'s detail with its open ask shown, not its try sheet.
    pub fn openAsk(app: *App, id: u32) !bool {
        if (!try app.openText(id, "detail", false)) return false;
        app.home.?.ask_first = true;
        return true;
    }

    /// Ticket `id`'s gate run, the run in progress's when it has one, in the modal frame.
    pub fn openGate(app: *App, id: u32) !void {
        _ = try app.openText(id, "gate", true);
    }

    /// The gate's modal on the run in progress; with none, the foot says so.
    pub fn gateModal(app: *App) !void {
        var runs: [1]*const tickets.Card = undefined;
        const b = if (app.board) |*b| b else return;
        if (b.running(&runs) > 0) return app.openGate(runs[0].id);
        app.clearReportSaid();
        app.report_said = try app.gpa.dupe(u8, "no gate running");
        app.report_failed = false;
        app.report_until = app.now + copied_ms;
        app.dirty = true;
    }

    fn openText(app: *App, id: u32, comptime cmd: []const u8, gate: bool) !bool {
        var buf: [std.fs.max_path_bytes]u8 = undefined;
        const path = app.detailPath(id, &buf) orelse return false;
        const view = &app.home.?;
        // tmux gives a control client run-shell's output outside its reply, so it comes by a file
        std.Io.Dir.cwd().deleteFile(app.io, path) catch {};
        if (app.detail_asked.items.len == 16) _ = app.detail_asked.orderedRemove(0);
        try app.detail_asked.append(app.gpa, id);
        view.detail = id;
        view.item_open = false;
        view.detail_scroll = 0;
        view.body_open = false;
        view.ask_first = false;
        view.ask_pick = 1;
        view.q_pick = 0;
        view.picks = 0;
        view.check_pick = if (app.ticketCard(id)) |card| modal_ctl.openFrom(card, 1, true) orelse 1 else 1;
        view.details = false;
        view.sub_pick = 0;
        view.gate = gate;
        view.withdrawing = false;
        view.reopening = false;
        view.reopening_ask = null;
        view.answering = null;
        view.gate_pick = null;
        app.detail.clearRetainingCapacity();
        app.logLine("open {s} of #{d}", .{ cmd, id });
        try app.askText(id, path, cmd, gate);
        return true;
    }

    fn askText(app: *App, id: u32, path: []const u8, comptime cmd: []const u8, gate: bool) !void {
        app.ask_seq +%= 1;
        const n = app.ask_seq;
        if (gate) {
            try app.send(.ignore, silent("{{ babylon " ++ cmd ++ " {d}; echo --live; babylon detail {d}; }} >'{s}.{d}.part' 2>&1; mv '{s}.{d}.part' '{s}'"), .{ id, id, path, n, path, n, path });
        } else try app.send(.ignore, silent("babylon " ++ cmd ++ " {d} >'{s}.{d}.part' 2>&1; mv '{s}.{d}.part' '{s}'"), .{ id, path, n, path, n, path });
    }

    /// The open gate modal's run, asked for again while a stage of it runs, its text kept until
    /// the answer comes.
    pub fn refreshGate(app: *App) !void {
        const view = app.home orelse return;
        const id = view.detail orelse return;
        if (!view.gate or !gateRunning(app.detail.items)) return;
        if (std.mem.indexOfScalar(u32, app.detail_asked.items, id) != null) return;
        var buf: [std.fs.max_path_bytes]u8 = undefined;
        const path = app.detailPath(id, &buf) orelse return;
        std.Io.Dir.cwd().deleteFile(app.io, path) catch {};
        if (app.detail_asked.items.len == 16) _ = app.detail_asked.orderedRemove(0);
        try app.detail_asked.append(app.gpa, id);
        try app.askText(id, path, "gate", true);
    }

    /// The board put away, and the side with it, back in the session the human was in.
    pub fn closeBoard(app: *App) !void {
        const view = app.home orelse return;
        app.dropOwned();
        app.home = null;
        app.find_len = 0;
        app.clearStartRefusal();
        app.dirty = true;
        app.reflow();
        if (view.back) |id| try app.switchTo(id);
    }

    /// With the board open, the orchestrator running and the side not folded, arena goes to the
    /// orchestrator's session, to have its window live beside the board.
    pub fn toSide(app: *App) !void {
        app.reflow();
        if (!app.sided()) return;
        const view = &app.home.?;
        const to = app.sessions.items[app.orchestratorSession() orelse return].id;
        const from = app.bound();
        if (from == to) return;
        if (view.back == null) view.back = from;
        try app.switchTo(to);
    }

    /// The strip's width as it is now, and where it changed the windows sized again to it, once
    /// tmux has listed them.
    pub fn reflow(app: *App) void {
        const was = app.view_w;
        app.fit();
        if (app.view_w == was) return;
        for (app.sessions.items) |s| s.placed = false;
        app.want_list = true;
        app.dirty = true;
    }

    /// The rows the card's detail takes in its box.
    pub fn detailRows(app: *const App) usize {
        const inner = detailWidth(app.columnRoom()).inner;
        if (app.home) |view| if (view.gate) return gateOutputRows(gateShown(app.detail.items, view.gate_pick), inner);
        if (modal_ctl.modalCard(app)) |card| if (modal_ctl.bodyHidden(app, card)) return 0;
        var n: usize = 0;
        const body_folded = if (modal_ctl.modalCard(app)) |card| card.status == .done and !app.home.?.body_open else false;
        const body = if (body_folded) "\n" ++ "details \u{25b8}" else if (app.detail.items.len > 0) app.detail.items else "…";
        var lines = DetailLines.init(body, inner);
        while (lines.next()) |_| n += 1;
        if (modal_ctl.modalCard(app)) |card| if (card.stage_note.len > 0 or card.decisions.len > 0) {
            var note_buf: [4096]u8 = undefined;
            var note = DetailLines.init(text_mod.noted(&note_buf, card.stage_note, card.landing, card.decisions), inner);
            while (note.next()) |_| n += 1;
            if (body[0] != '\n') n += 1;
            if (card.status == .done and !body_folded and text_mod.fullHash(card.stage_note, card.landing) != null) n += 1;
        };
        if (modal_ctl.modalCard(app)) |card| if (app.board) |*b| {
            var history_buf: [4096]u8 = undefined;
            const said = text_mod.history(&history_buf, b.events(), card.id);
            if (said.len > 0) {
                var history = DetailLines.init(said, inner);
                while (history.next()) |_| n += 1;
            }
        };
        return n;
    }

    /// The rows of text the middle column shows at once, which `space` and `b` move by.
    pub fn pageRows(app: *const App) usize {
        const rect = app.columnRect() orelse return 1;
        return @max(1, rect.h -| 4);
    }

    /// The column's text scrolled a page down; false when its last rows are already in view.
    pub fn pageDown(app: *App) bool {
        const view = &app.home.?;
        const page = app.pageRows();
        if (view.detail_scroll + page >= app.detailRows()) return false;
        view.detail_scroll += page;
        return true;
    }

    /// The place in Your move of the item with no ticket whose card is open.
    pub fn itemNeed(app: *const App) ?usize {
        const view = app.home orelse return null;
        if (!view.item_open) return null;
        const b = if (app.board) |*b| b else return null;
        for (b.needsYou(), 0..) |need, at| if (std.mem.eql(u8, need.id, app.item_id[0..app.item_id_len])) return at;
        return null;
    }

    /// Your move item `at`, which has no ticket, opened in the middle column: a digest with its
    /// doc, a push with the commits not yet pushed, any other with its text. A push's commits
    /// are written beside the board, as a ticket's detail is, under the id 0.
    pub fn openItem(app: *App, at: usize) !void {
        try app.showItem(at, null);
    }

    /// Item `at` opened with `doc`, a file its row names, as its text.
    fn showItem(app: *App, at: usize, doc: ?[]const u8) !void {
        const view = &app.home.?;
        const need = app.board.?.needsYou()[at];
        if (need.id.len > app.item_id.len) return;
        @memcpy(app.item_id[0..need.id.len], need.id);
        app.item_id_len = need.id.len;
        view.item_open = true;
        view.detail = null;
        view.detail_scroll = 0;
        app.detail.clearRetainingCapacity();
        const text = @import("text.zig");
        const shown = doc orelse if (std.mem.eql(u8, need.kind, "digest")) need.doc else null;
        if (shown) |name| {
            if (app.readDoc(need, name)) |read| {
                defer app.gpa.free(read);
                try text.appendDoc(&app.detail, app.gpa, read);
                return;
            }
            if (doc != null) {
                try app.detail.print(app.gpa, "no such file: {s}", .{name});
                return;
            }
        }
        if (std.mem.eql(u8, need.kind, "push")) {
            var buf: [std.fs.max_path_bytes]u8 = undefined;
            const projects = app.projects_dir orelse return;
            const path = app.detailPath(0, &buf) orelse return;
            std.Io.Dir.cwd().deleteFile(app.io, path) catch {};
            if (app.detail_asked.items.len == 16) _ = app.detail_asked.orderedRemove(0);
            try app.detail_asked.append(app.gpa, 0);
            try app.send(.ignore, silent("git -C \\\"{s}/{s}\\\" log --oneline origin/main..main >'{s}.part' 2>&1; mv '{s}.part' '{s}'"), .{ projects, need.repo, path, path, path });
            return;
        }
        try text.appendClean(&app.detail, app.gpa, need.text);
    }

    /// The buttons of the open item's card: its actions, then close.
    pub fn itemButtons(app: *const App, out: []ModalButton) []ModalButton {
        const rect = app.columnRect() orelse return out[0..0];
        const at = app.itemNeed() orelse return out[0..0];
        const foot = rect.y + rect.h - 1;
        const right = rect.x + rect.w -| 2;
        var n: usize = 0;
        var x = rect.x + 2;
        const need = app.board.?.needsYou()[at];
        for (need.actions, 0..) |action, i| {
            if (!app.offered(action)) continue;
            const button: ModalButton = .{ .action = .{ .need = @intCast(i) }, .key = action.key, .label = app.buttonLabel(need.id, need.ticket, action.label), .x = x, .y = foot };
            if (x + button.width() > right or n == out.len) break;
            out[n] = button;
            n += 1;
            x += button.width() + 1;
        }
        const close: ModalButton = .{ .action = .close, .key = "q", .label = "close", .x = x, .y = foot };
        if (n < out.len and x + close.width() <= right) {
            out[n] = close;
            n += 1;
        }
        return out[0..n];
    }

    /// A press on a button of the open item's card: close, or one of the item's actions, run as
    /// on its row, which leaves the card.
    pub fn pressItem(app: *App, action: ModalAction) !void {
        const view = &app.home.?;
        const at = app.itemNeed() orelse {
            view.item_open = false;
            return;
        };
        view.item_open = false;
        const i = switch (action) {
            .need => |i| i,
            else => return,
        };
        const need = app.board.?.needsYou()[at];
        if (i >= need.actions.len) return;
        _ = try win_feed.act(app, win_move.itemOf(need, at, null), need.actions[i].key);
    }

    /// A key in the open item's card: `j` `k` scroll, `q` closes, and an action's own key runs it.
    fn itemKey(app: *App, key: []const u8) !void {
        const view = &app.home.?;
        const at = app.itemNeed() orelse {
            view.item_open = false;
            return;
        };
        if (anyKey(key, &.{"b"})) view.detail_scroll -|= app.pageRows();
        if (anyKey(key, &.{" "}) and app.pageDown()) return;
        if (anyKey(key, &.{ "\x1b", "q", " " })) {
            view.item_open = false;
            return;
        }
        if (isDown(key) and view.detail_scroll + 1 < app.detailRows()) view.detail_scroll += 1;
        if (isUp(key)) view.detail_scroll -|= 1;
        const named: []const u8 = if (std.mem.eql(u8, key, "\r")) "⏎" else key;
        for (app.board.?.needsYou()[at].actions, 0..) |action, i| {
            if (std.mem.eql(u8, action.key, named)) return app.pressItem(.{ .need = @intCast(i) });
        }
    }

    /// Where babylon writes ticket `id`'s detail for the board to read.
    /// Where babylon writes the words of ticket `id` for the plan's right side.
    pub fn sidePath(app: *const App, id: u32, buf: []u8) ?[]const u8 {
        const dir = app.board_dir orelse return null;
        return std.fmt.bufPrint(buf, "{s}/detail-{d}-s{d}.txt", .{ dir, std.posix.system.getpid(), id }) catch null;
    }

    /// Where the shell writes the review pane's `babylon show` answers.
    pub fn reviewPath(app: *const App, buf: []u8) ?[]const u8 {
        const dir = app.board_dir orelse return null;
        return std.fmt.bufPrint(buf, "{s}/show-{d}.json", .{ dir, std.posix.system.getpid() }) catch null;
    }

    pub fn detailPath(app: *const App, id: u32, buf: []u8) ?[]const u8 {
        const dir = app.board_dir orelse return null;
        return std.fmt.bufPrint(buf, "{s}/detail-{d}-{d}.txt", .{ dir, std.posix.system.getpid(), id }) catch null;
    }

    /// What the board's cards are narrowed to: what is being typed after `/`, else what Enter kept.
    pub fn findText(app: *const App) []const u8 {
        if (app.prompt) |*prompt| if (prompt.what == .find) return prompt.text();
        return app.find[0..app.find_len];
    }

    /// Whether the board is drawn in Workbench's look, which has geometry of its own.
    pub fn workbench(app: *const App) bool {
        return app.roles != null;
    }

    pub fn cardTitle(card: *const tickets.Card, buf: []u8) []const u8 {
        return std.fmt.bufPrint(buf, "#{d} {s}", .{ card.id, card.title }) catch card.title;
    }

    /// The window with pane `id` in it, and that window's place in its session.
    pub fn paneWindow(app: *const App, id: u32) ?struct { session: *Session, index: usize } {
        for (app.sessions.items) |s| for (s.wins.items, 0..) |win, wi| for (win.panes.items) |pane| {
            if (pane.id == id) return .{ .session = s, .index = wi };
        };
        return null;
    }

    const ColumnWant = struct { pane: u32, session: u32, keep: bool, lists: u8 = 0 };

    /// `tail`, a command, run in a detached session of its own sized to the middle column, whose
    /// pane the column then shows: no window is made on the strip. `keep` leaves it running when the
    /// column closes.
    pub fn columnRun(app: *App, keep: bool, tail: []const u8) !void {
        if (app.home == null) try app.goHome();
        const rect = app.columnRect();
        const cols: u16 = if (rect) |r| r.w -| 4 else 80;
        const rows: u16 = if (rect) |r| r.h -| 2 else 24;
        try app.send(if (keep) .column_keep else .column_kill, "new-session -d -P -F '#{{pane_id}} #{{session_id}}' -x {d} -y {d} -c '#{{pane_current_path}}' {s}", .{ @max(cols, 20), @max(rows, 5), tail });
    }

    /// The answer to `columnRun`: the pane and session it made, wanted in the column.
    pub fn columnStarted(app: *App, keep: bool, body: []const u8) void {
        var it = std.mem.tokenizeAny(u8, body, " \n");
        const pane = std.fmt.parseInt(u32, std.mem.trimStart(u8, it.next() orelse return, "%"), 10) catch return;
        const session = std.fmt.parseInt(u32, std.mem.trimStart(u8, it.next() orelse return, "$"), 10) catch return;
        app.send(.ignore, "set-option -t '${d}' @arena_column 1", .{session}) catch {};
        app.column_want = .{ .pane = pane, .session = session, .keep = keep };
        app.want_list = true;
    }

    /// Opens the wanted command pane in the column once tmux lists it; one that is still unlisted
    /// after a few lists has ended and is given up.
    pub fn takeColumn(app: *App) !void {
        const want = &(app.column_want orelse return);
        if (app.paneWindow(want.pane) == null) {
            want.lists += 1;
            if (want.lists >= 3) app.column_want = null else app.want_list = true;
            return;
        }
        const taken = want.*;
        app.column_want = null;
        if (app.paneWindow(taken.pane)) |at| at.session.column = true;
        try app.openClaude(taken.pane);
        app.column_own = if (taken.keep) null else taken.session;
    }

    /// The session arena started for the column, closed.
    pub fn dropOwned(app: *App) void {
        const id = app.column_own orelse return;
        app.column_own = null;
        app.send(.ignore, "kill-session -t '${d}'", .{id}) catch {};
    }

    /// The ticket of the Claude in the middle column: the one its pane holds, else the one its branch names.
    pub fn sessionCard(app: *const App) ?*const tickets.Card {
        const a = app.claudeColumn() orelse return null;
        const board = if (app.board) |*b| b else return null;
        const pane = (app.home orelse return null).claude orelse return null;
        for (board.cards()) |*card| if (card.holder() == pane) return card;
        if (board.plan()) |given| for (given.now) |item| if (item.holder() == pane) return app.ticketCard(item.ticket);
        const id = std.fmt.parseInt(u32, branchTicket(a.win.text(.branch)) orelse return null, 10) catch return null;
        return app.ticketCard(id);
    }

    /// Whether a cell is in the side panel beside the pane, which takes no typing.
    pub fn inSessionPanel(app: *const App, rect: ModalRect, x: u16, y: u16) bool {
        const lay = app.sessionLayout();
        return y < rect.y + rect.h - 1 and lay.panel > 0 and x >= rect.x + 2 + lay.pane + @as(u16, if (lay.pane > 0) 1 else 0);
    }

    /// A click on the path in the column's title: the part under it opens its rung.
    pub fn sessionPathClick(app: *App, rect: ModalRect, x: u16) !void {
        const a = app.claudeColumn() orelse return;
        var buf: [192]u8 = undefined;
        const found = win_session.pathOf(app, app.sessionCard(), a.win.label(), &buf);
        const rung = found.rungAt(x -| (rect.x + 5)) orelse return;
        app.closeClaude();
        switch (rung) {
            .board => {},
            .ticket => |id| _ = try app.openDetail(id),
        }
    }

    /// How the session's column is shared between its pane and its panel.
    pub fn sessionLayout(app: *const App) win_session.Layout {
        const rect = app.columnRect() orelse return .{ .pane = 0, .panel = 0 };
        const view = app.home orelse return .{ .pane = 0, .panel = 0 };
        return win_session.layout(rect.w -| 4, win_session.panelOf(app.sessionCard()), view.claude_diff);
    }

    /// Whether the session's changes are on screen, and so being read.
    pub fn diffShown(app: *const App) bool {
        const view = app.home orelse return false;
        return view.claude != null and win_session.panelOf(app.sessionCard()) == .diff and app.sessionLayout().panel > 0;
    }

    /// The Claude whose pane is in the middle column, if one is.
    pub fn claudeColumn(app: *const App) ?Agent {
        const view = app.home orelse return null;
        const at = app.paneWindow(view.claude orelse return null) orelse return null;
        return .{ .session = app.sessionIndex(at.session.id) orelse return null, .win = at.session.wins.items[at.index] };
    }

    /// Pane `id`, a Claude's, opened live in the middle column, in normal mode, for watching. The
    /// strip is never visited, and what lay in the column is put away.
    pub fn openClaude(app: *App, id: u32) !void {
        _ = app.paneWindow(id) orelse return;
        if (app.home == null) try app.goHome();
        app.dropOwned();
        const view = &app.home.?;
        view.detail = null;
        view.item_open = false;
        view.giving = null;
        view.into = null;
        view.claude = id;
        view.claudes = false;
        view.decided = false;
        view.landing = false;
        view.claude_diff = false;
        view.detail_scroll = 0;
        view.focus = .plan;
        app.normal = true;
        app.dirty = true;
        app.claude_at = app.now;
        app.want_list = true;
        if (win_session.panelOf(app.sessionCard()) == .diff) try app.askDiff();
        if (app.paneById(id)) |pane| {
            pane.term.scrollViewport(.bottom);
            if (!app.watched(pane) and pane.seed == .done) {
                pane.seed = .wanted;
                app.want_list = true;
            }
        }
    }

    /// The column back to what was under it, normal mode over.
    pub fn closeClaude(app: *App) void {
        const view = &app.home.?;
        view.claude = null;
        app.want_list = true;
        view.claude_diff = false;
        app.dropOwned();
        app.normal = false;
        app.dirty = true;
    }

    /// Turns the column between the Claude's pane and its panel, when its ticket has one.
    fn claudeTurn(app: *App) !void {
        const view = &app.home.?;
        if (win_session.panelOf(app.sessionCard()) == .none) return;
        view.claude_diff = !view.claude_diff;
        view.detail_scroll = 0;
        app.dirty = true;
    }

    /// The branch's diff against main asked of git, written beside the board as text.
    fn askDiff(app: *App) !void {
        const a = app.claudeColumn() orelse return;
        const dir = a.win.text(.path);
        app.detail.clearRetainingCapacity();
        if (dir.len == 0 or std.mem.indexOfScalar(u8, dir, '\'') != null) return;
        var buf: [std.fs.max_path_bytes]u8 = undefined;
        const path = app.detailPath(0, &buf) orelse return;
        std.Io.Dir.cwd().deleteFile(app.io, path) catch {};
        if (app.detail_asked.items.len == 16) _ = app.detail_asked.orderedRemove(0);
        try app.detail_asked.append(app.gpa, 0);
        try app.send(.ignore, silent("git -C '{s}' diff --no-color --no-ext-diff main...HEAD >'{s}.part' 2>&1; mv '{s}.part' '{s}'"), .{ dir, path, path, path });
    }

    /// A key in normal mode with a Claude in the middle column: `esc` closes it, `i` types into
    /// it, `d` turns it to its ticket's changes, `j` `k` scroll.
    pub fn paneColumnKey(app: *App, key: []const u8) !void {
        const view = &app.home.?;
        const pane = app.paneById(view.claude.?) orelse return app.closeClaude();
        app.dirty = true;
        if (isBack(key)) return app.closeClaude();
        if (anyKey(key, &.{"i"})) {
            app.normal = false;
            pane.term.scrollViewport(.bottom);
        } else if (anyKey(key, &.{"d"})) {
            try app.claudeTurn();
        } else if (isOpen(key)) {
            const card = app.sessionCard() orelse return;
            if (card.ask == null) return;
            app.closeClaude();
            _ = try app.openAsk(card.id);
        } else if (anyKey(key, &.{ "\x1b[5~", "\x1b[6~" })) {
            if (!view.claude_diff and pane.term.screens.active_key == .alternate) {
                try app.sendKeys(pane, key);
            } else if (!view.claude_diff) {
                const page: isize = @max(1, @as(isize, pane.term.rows) - 1);
                pane.term.scrollViewport(.{ .delta = if (key[2] == '5') -page else page });
            }
        } else if (isDown(key)) {
            if (view.claude_diff) {
                if (win_session.panelOf(app.sessionCard()) == .diff and view.detail_scroll + 1 < app.detailRows()) view.detail_scroll += 1;
            } else pane.term.scrollViewport(.{ .delta = 1 });
        } else if (isUp(key)) {
            if (view.claude_diff) view.detail_scroll -|= 1 else pane.term.scrollViewport(.{ .delta = -1 });
        }
    }

    /// While a Claude's pane of a session tmux does not stream is in the column, its screen is
    /// captured again each second. Returns how long until the next.
    pub fn claudeStep(app: *App) i64 {
        const never = std.math.maxInt(i64);
        const view = app.home orelse return never;
        const id = view.claude orelse return never;
        const pane = app.paneById(id) orelse return never;
        if (app.watched(pane)) return never;
        const left = claude_live_ms - (app.now - app.claude_at);
        if (left > 0) return left;
        app.claude_at = app.now;
        if (pane.seed == .done) {
            pane.seed = .wanted;
            app.want_list = true;
        }
        return claude_live_ms;
    }

    /// The pane of the Claude holding ticket `id` opened in the column; nothing when none does.
    pub fn showHolder(app: *App, id: u32) !void {
        const b = if (app.board) |*b| b else return;
        for (b.cards()) |*card| if (card.id == id) {
            if (card.holder()) |pane| try app.openClaude(pane);
            return;
        };
    }

    /// Home: the board with the orchestrator's column beside it, which has the keys, in insert.
    /// With no plan it says why; with no board, it only closes.
    pub fn goHome(app: *App) !void {
        app.menu = null;
        app.prompt = null;
        app.overview = null;
        app.orchestrating = false;
        app.normal = false;
        app.dirty = true;
        const fresh = app.home == null;
        if (fresh) app.home = .{};
        const view = &app.home.?;
        view.help = false;
        view.detail = null;
        view.giving = null;
        view.alone = false;
        view.focus = .plan;
        if (fresh) plan_ctl.pickNeedsOnOpen(app);
        app.reflow();
    }

    /// Why home has no plan to draw, in `buf`: babylon's file is not there or did not parse, or
    /// carries no plan.
    pub fn boardWhy(app: *const App, buf: []u8) []const u8 {
        if (app.board_error) |err| {
            if (err == error.BoardNewer) return plan_ctl.newer_said;
            return std.fmt.bufPrint(buf, "babylon's board didn't parse: {s}", .{@errorName(err)}) catch "babylon's board didn't parse";
        }
        if (app.board == null) return "waiting for babylon's board";
        return "babylon's board has no plan yet";
    }

    /// The most cells of a project's name in the scope chip and its dropdown.
    pub const scope_label_w = 14;

    /// The word a card's key says: a free card's `⏎` starts it, a review card's `space` is its log.
    pub fn cardWord(card: *const tickets.Card, action: CardAction) []const u8 {
        return switch (action) {
            .go => if (card.proposal == null and card.holder() == null) "start" else action.label(),
            .open => if (card.status == .review) "log" else action.label(),
            else => action.label(),
        };
    }

    pub const plan_title = " ◆ babylon";

    pub const orch_link = "◈ orchestrator";

    /// The needs-you inbox: home, the feed atop its column.
    pub fn showInbox(app: *App) !void {
        try app.goHome();
    }

    /// What home keeps across tmux ending arena's client, as when the orchestrator's session the
    /// client was in ends: the board as it was, and the column's fold.
    pub const Kept = struct { view: HomeView, folded: bool };

    pub fn kept(app: *const App) ?Kept {
        var view = app.home orelse return null;
        view.help = false;
        view.detail = null;
        view.giving = null;
        view.scope_open = false;
        return .{ .view = view, .folded = app.side_folded };
    }

    /// Home as it was kept, in the new client's sessions.
    pub fn restore(app: *App, was: Kept) !void {
        if (app.board == null) return;
        app.home = was.view;
        app.side_folded = was.folded;
        app.dirty = true;
        try app.toSide();
    }

    /// A key while the column has the keys with no window of the orchestrator's in it: Enter
    /// starts it when it is off, h gives the board the keys, and Escape and q close the board.
    fn columnKey(app: *App, key: []const u8) !void {
        const view = &app.home.?;
        if (anyKey(key, &.{ "h", "\x1b[D", "\x1bOD" })) view.focus = .plan;
        if (anyKey(key, &.{ "q", "\x1b" })) return if (app.drawerOpen()) app.closeDrawer() else {
            view.focus = .plan;
        };
        if (anyKey(key, &.{","})) return plan_ctl.openSettings(app);
        if (isOpen(key) and app.orchestratorState() == .off) {
            return app.tellBabylon("babylon orchestrator", .{});
        }
        if (try win_top.press(app, key)) return;
        if (try win_feed.press(app, key)) return;
        if (try win_foot.press(app, key)) return;
        if (anyKey(key, &.{"o"}) and app.drawerOpen()) return app.closeDrawer();
    }

    /// `]` or `[` from the board: on the plan, the pick goes to Making's `needs you` line; else the
    /// column's feed takes the keys, in normal mode, with the pick on its first item (`]`) or its
    /// last (`[`), or on the one of `ticket` when it has one.
    pub fn toFeed(app: *App, key: []const u8, ticket: ?u32) !void {
        const view = &app.home.?;
        if (plan_ctl.planShown(app) and app.workbench()) return app.toMove();
        if (ticket == null and !app.sided()) try app.openDrawer();
        if (!app.sided()) return;
        app.top_tab = .move;
        view.focus = .orchestrator;
        if (app.sideDue()) app.normal = true;
        app.dirty = true;
        var f: feed.Feed = undefined;
        if (!app.feedOf(&f) or f.items_shown == 0) return;
        view.pick = if (anyKey(key, &.{"["})) f.items_shown - 1 else 0;
        if (ticket) |id| for (0..f.items_shown) |i| if (f.item(i).?.ticket == id) {
            view.pick = i;
            break;
        };
        if (f.item(view.pick).?.ticket) |id| {
            app.pickPlan(id);
        }
    }

    /// `]` or `[` on the plan: Making's `needs you` line picked; the plan has the keys.
    fn toMove(app: *App) void {
        app.home.?.focus = .plan;
        plan_ctl.openNeeds(app);
    }

    /// A key at home: a box over the plan takes it, else the drawer's, else the plan's.
    pub fn homeKey(app: *App, key: []const u8) !void {
        app.clearStartRefusal();
        app.dirty = true;
        const view = &app.home.?;
        plan_ctl.markPlace(app);
        if (app.asking != null) return plan_ctl.answer(app, key);
        if (view.goal_open) return plan_ctl.goalKey(app, key);
        if (view.draft != null) return plan_ctl.draftKey(app, key);
        if (view.settings_pick != null) return plan_ctl.settingsKey(app, key);
        if (view.giving != null) return modal_ctl.giveKey(app, key);
        if (view.into != null) return win_into.key(app, key);
        if (view.help or view.legend) {
            view.legend = view.help and anyKey(key, &.{"?"});
            view.help = false;
            return;
        }
        if (view.claudes) return win_now.key(app, key);
        if (view.decided) return win_decided.key(app, key);
        if (view.landing) return win_landing.key(app, key);
        if (view.repos and view.detail == null) return win_repos.key(app, key);
        if (view.item_open) return app.itemKey(key);
        if (view.detail != null) return modal_ctl.modalKey(app, key);
        if (view.scope_open) return win_scope.key(app, key);
        if (anyKey(key, &.{"s"})) return app.openSwitcher();
        if (app.columnFocused()) return app.columnKey(key);
        if (!plan_ctl.hasPlan(app)) {
            if (anyKey(key, &.{ "q", "\x1b", "b" })) try app.closeBoard();
            return;
        }
        return plan_ctl.planKey(app, key);
    }

    /// The side folded away, or back beside the board; the board opens so from then on.
    pub fn foldSide(app: *App) !void {
        const view = &app.home.?;
        app.dirty = true;
        if (!app.sided()) {
            app.side_folded = false;
            // under `beside_from` unfolding alone would show nothing
            if (!app.halfHome()) view.alone = true;
            return app.toSide();
        }
        app.side_folded = true;
        view.focus = .plan;
        app.reflow();
        if (view.back) |id| try app.switchTo(id);
        view.back = null;
    }

    /// To the orchestrator, started first when it is not running and gone to once its session shows.
    fn toOrchestrator(app: *App) !void {
        if (app.orchestratorSession()) |at| {
            app.home = null;
            app.dirty = true;
            app.reflow();
            return app.sessionTo(at);
        }
        try app.closeBoard();
        app.orchestrating = true;
        try app.tellBabylon("babylon orchestrator", .{});
    }

    /// What babylon's file says of its orchestrator, when it does.
    pub fn orchestrator(app: *const App) ?tickets.Orchestrator {
        return if (app.board) |*b| b.orchestrator() else null;
    }

    /// babylon's auto mode, while it is on.
    pub fn auto(app: *const App) ?tickets.Auto {
        const b = if (app.board) |*b| b else return null;
        const state = b.autoState() orelse return null;
        return if (state.on) state else null;
    }

    /// Whether babylon holds its pipeline.
    pub fn holding(app: *const App) bool {
        const b = if (app.board) |*b| b else return false;
        return b.hold();
    }

    /// babylon's pause, as its last board says it.
    pub fn pausing(app: *const App) ?tickets.Pause {
        const b = if (app.board) |*b| b else return null;
        const state = b.pause();
        return if (state.on) state else null;
    }

    /// The most steps a draft's modal lists.
    pub const draft_max = 24;

    /// The most asks a draft's modal lists.
    pub const draft_asks_max = 3;

    /// The keys at the foot of a draft's modal, each a button a click presses.
    pub const draft_keys = [_]@import("keybar.zig").Key{
        .{ .key = "y", .label = "go", .press = "y" },
        .{ .key = "r", .label = "reply with changes", .press = "r" },
        .{ .key = "e", .label = "edit a step", .press = "e" },
        .{ .key = "space", .label = "its ticket", .press = " " },
        .{ .key = "q", .label = "close", .press = "q" },
    };

    pub const GoalButton = struct { key: []const u8, label: []const u8, x: u16, w: u16 };

    /// What can be done to a card from the board, by its key or its chip.
    pub const CardAction = enum {
        go,
        no,
        give,
        edit,
        priority,
        close,
        reopen,
        to_todo,
        to_next,
        handoff,
        open,
        /// A pipeline row's gate.
        gate,
        /// Into another goal, or out of its goal.
        goal,
        /// A goal's card: drive towards it.
        drive,
        /// A goal's card: a new ticket in it.
        new_ticket,
        /// A ticket held for the human: say land to it.
        land,
        /// A ticket held for the human: send it back.
        send_back,
        /// A ticket in the pipeline: take it back out (asks first).
        pull,
        /// A ticket queued in the pipeline: to the front.
        bump,
        /// A menard run its Claude has going: cancel it (asks first).
        cancel_run,

        /// The key that does it, as the box on the board writes it.
        pub fn key(action: CardAction) []const u8 {
            return switch (action) {
                .go => "⏎",
                .no => "x",
                .give => "G",
                .edit => "e",
                .priority => "p",
                .close => "x",
                .reopen => "r",
                .to_todo => "t",
                .to_next => "w",
                .handoff => "H",
                .open => "space",
                .gate => "g",
                .goal => "a",
                .drive => "d",
                .new_ticket => "+",
                .land => "y",
                .send_back => "s",
                .pull => "w",
                .bump => "u",
                .cancel_run => "x",
            };
        }

        pub fn label(action: CardAction) []const u8 {
            return switch (action) {
                .open => "open",
                .gate => "gate",
                .go => "go",
                .no => "no",
                .give => "give",
                .edit => "edit",
                .priority => "priority",
                .close => "close",
                .reopen => "reopen",
                .to_todo => "to todo",
                .to_next => "next",
                .handoff => "hand off",
                .goal => "goal…",
                .drive => "drive",
                .new_ticket => "ticket",
                .land => "land",
                .send_back => "send back",
                .pull => "withdraw",
                .bump => "bump",
                .cancel_run => "cancel run",
            };
        }
    };

    /// What a modal button does when pressed.
    pub const ModalAction = union(enum) { close, need: u8, card: CardAction, option: u8, sub: u8, step: u8, moved, words, take_all, claude, whole_log, watch, gate_step: ?u8, ticket, bump, withdraw, tried_ok, tried_no, copy_check, run_check, details, try_page, open_check, diff_check, pick: u8, row_ok: u8, row_no: u8, reopen_no, reopen_ask: u8, refs, answer: [2]u8, send_answers };

    /// A button of the modal frame, where it is drawn and clicked: 0-based. It reads ` key label `.
    pub const ModalButton = struct {
        action: ModalAction,
        key: []const u8,
        label: []const u8,
        x: u16,
        y: u16,

        pub fn width(button: ModalButton) u16 {
            return @intCast(cellCount(button.key) + cellCount(button.label) + 3);
        }

        pub fn hit(button: ModalButton, x: u16, y: u16) bool {
            return y == button.y and x >= button.x and x < button.x + button.width();
        }
    };

    /// Where the modal frame is: its corner and size, 0-based.
    pub const ModalRect = struct {
        x: u16,
        y: u16,
        w: u16,
        h: u16,

        pub fn contains(rect: ModalRect, x: u16, y: u16) bool {
            return x >= rect.x and x < rect.x + rect.w and y >= rect.y and y < rect.y + rect.h;
        }
    };

    /// What a card's modal says of it above its body, a line each.
    pub const CardHead = struct {
        pub const Kind = enum { plain, dim, warn, options, check, sub, shell, sheet, fold, page, heading, mark, step, moved, big, under };
        buf: [4096]u8 = undefined,
        used: usize = 0,
        lines: [96][]const u8 = undefined,
        kinds: [96]Kind = undefined,
        /// Of a line arena wrapped from the one before it: the spaces the wrap took out.
        joins: [96]?usize = @splat(null),
        /// Of a check line: the position (from 1) of the check it belongs to, and whether it runs on
        /// from the line before.
        of: [96]u8 = @splat(0),
        more: [96]bool = @splat(false),
        n: usize = 0,
        /// Of a to-try card with a sheet: the line of its `details` button, the facts and body
        /// folded under it.
        fold: ?usize = null,
        /// Of a to-try card with a sheet: the line of its button to babylon's page of the ticket.
        page: ?usize = null,
        /// The first of the lines of the open ask's options, a button each, and its words after.
        options: ?usize = null,
        /// Of an interview given as data: the line of each question's options, one row each.
        qrows: [16]usize = undefined,
        qn: usize = 0,
        /// The first of a to-try ticket's check lines, one each.
        checks: ?usize = null,
        /// The first of its Claude's subagent lines, one each, and how many.
        subs: ?usize = null,
        subs_n: usize = 0,

        /// The rows the checks may wrap into, and the check that is never cut.
        pub const Fit = struct { rows: usize, pick: ?usize, rect_w: usize };

        const max_check_rows = 12;
        const blanks: [8]u8 = @splat(' ');

        /// One line per check, or several when `squeeze` has the rows: the picked check whole, then
        /// the ones nearest it while the rows last, the rest on one line.
        pub fn checkLines(head: *CardHead, kind: Kind, checks: []const tickets.Check, inner: usize, squeeze: ?Fit) void {
            const cap = 32;
            var wanted: [cap]usize = @splat(1);
            var prefix: [cap]usize = @splat(0);
            var width: [cap]usize = @splat(inner);
            if (squeeze) |f| for (checks[0..@min(checks.len, cap)], 0..) |check, i| {
                var lead: [16]u8 = undefined;
                prefix[i] = cellCount(std.fmt.bufPrint(&lead, "x {d} ", .{check.n}) catch "");
                const room = if (kind == .check) modal_ctl.checkRoom(f.rect_w, inner, !check.tried()) else inner;
                width[i] = room -| prefix[i];
                var lines = DetailLines.init(check.text, @max(width[i], 1));
                var n: usize = 0;
                while (lines.next()) |_| n += 1;
                wanted[i] = std.math.clamp(n, 1, max_check_rows);
            };
            var granted: [cap]usize = @splat(1);
            if (squeeze) |f| {
                const total = @min(checks.len, cap);
                var spare = f.rows -| head.n -| checks.len;
                const pick = @min(f.pick orelse 0, total -| 1);
                var step: usize = 0;
                order: while (step < total * 2) : (step += 1) {
                    const dist = (step + 1) / 2;
                    const at: usize = if (step % 2 == 1) pick + dist else if (pick >= dist) pick - dist else continue;
                    if (at >= total) continue;
                    const extra = wanted[at] - 1;
                    if (f.pick != null and at == pick) {
                        granted[at] = wanted[at];
                        spare -|= extra;
                    } else if (extra <= spare) {
                        granted[at] = wanted[at];
                        spare -= extra;
                    } else break :order;
                }
            }
            for (checks, 0..) |check, i| {
                const sign: []const u8 = if (!check.tried()) "\u{25cb}" else if (std.mem.eql(u8, check.result.?, "ok")) "\u{2713}" else "\u{2717}";
                const tail: []const u8 = if (check.byLead()) " \u{b7} " ++ tickets.Check.by_lead_said else "";
                const at = head.n;
                if (i >= cap or granted[i] == 1) {
                    head.add(kind, "{s} {d} {s}{s}", .{ sign, check.n, check.text, tail });
                    if (head.n > at) head.of[at] = @intCast(i + 1);
                    continue;
                }
                var lines = DetailLines.init(check.text, @max(width[i], 1));
                var row: usize = 0;
                while (lines.next()) |piece| : (row += 1) {
                    if (row == granted[i]) break;
                    const line_at = head.n;
                    if (row == 0)
                        head.add(kind, "{s} {d} {s}{s}", .{ sign, check.n, piece, if (row == 0) tail else "" })
                    else
                        head.add(kind, "{s}{s}", .{ blanks[0..@min(prefix[i], blanks.len)], piece });
                    if (head.n > line_at) {
                        head.of[line_at] = @intCast(i + 1);
                        head.more[line_at] = row > 0;
                    }
                }
            }
        }

        pub fn add(head: *CardHead, kind: Kind, comptime fmt: []const u8, args: anytype) void {
            if (head.n == head.lines.len) return;
            const text = std.fmt.bufPrint(head.buf[head.used..], fmt, args) catch return;
            head.used += text.len;
            head.lines[head.n] = text;
            head.kinds[head.n] = kind;
            head.n += 1;
        }

        /// `fmt` run on over lines of `inner` cells, up to `rows` of them.
        pub fn wrapped(head: *CardHead, kind: Kind, inner: usize, rows: usize, comptime fmt: []const u8, args: anytype) void {
            const text = std.fmt.bufPrint(head.buf[head.used..], fmt, args) catch return;
            head.used += text.len;
            head.wrap(kind, text, inner, rows);
        }

        /// `text` run on over lines of `inner` cells, up to `rows` of them.
        pub fn wrap(head: *CardHead, kind: Kind, text: []const u8, inner: usize, rows: usize) void {
            var it = DetailLines.init(text, inner);
            var n: usize = 0;
            while (it.next()) |line| : (n += 1) {
                if (n == rows or head.n == head.lines.len) return;
                const inside = @intFromPtr(line.ptr) >= @intFromPtr(text.ptr) and @intFromPtr(line.ptr) + line.len <= @intFromPtr(text.ptr) + text.len;
                if (!inside and head.used + line.len > head.buf.len) return;
                if (inside) {
                    head.lines[head.n] = line;
                } else {
                    const slot = head.buf[head.used..][0..line.len];
                    @memcpy(slot, line);
                    head.used += line.len;
                    head.lines[head.n] = slot;
                }
                head.kinds[head.n] = kind;
                head.joins[head.n] = it.dropped;
                head.n += 1;
            }
        }

        /// `text` run on over lines of `letters` letters drawn two rows tall: each line is `big`,
        /// and the row its letters reach down into is `under`.
        pub fn wrapBig(head: *CardHead, text: []const u8, letters: usize) void {
            const from = head.n;
            head.wrap(.big, text, letters, (head.lines.len - from) / 2);
            var i = head.n - from;
            head.n = from + 2 * i;
            while (i > 0) {
                i -= 1;
                head.lines[from + 2 * i] = head.lines[from + i];
                head.joins[from + 2 * i] = head.joins[from + i];
                head.kinds[from + 2 * i] = .big;
                head.lines[from + 2 * i + 1] = "";
                head.joins[from + 2 * i + 1] = null;
                head.kinds[from + 2 * i + 1] = .under;
            }
        }
    };

    /// The most subagents a Claude's rows list, in its card and its modal.
    pub const max_sub_rows = 4;

    /// Rows the board's head takes: its title bar, then its tabs. The columns' top edge is the next, and their lines start under it.
    pub const head_rows: u16 = 2;
    pub const first_line: u16 = head_rows + 1;

    /// The run menard says the Claude holding `card` has going, when it has one.
    pub fn runningOf(app: *const App, card: *const tickets.Card) ?menard_feed.Run {
        const run = (menard_feed.of(app.menard.items, card.holder() orelse return null) orelse return null).run orelse return null;
        return if (run.state == .running) run else null;
    }

    /// The run `x` cancels on `card`: its running run, unless the card has a proposal, which `x` answers no.
    pub fn cancellableOf(app: *const App, card: *const tickets.Card) ?menard_feed.Run {
        return if (card.proposal != null) null else app.runningOf(card);
    }

    /// Where ticket `ticket` of `repo` is checked out: its worktree, else the repo's own directory.
    pub fn checkoutOf(app: *const App, repo: []const u8, ticket: u32, buf: []u8) ?[]const u8 {
        const projects = app.projects_dir orelse return null;
        if (!plainName(repo)) return null;
        var trees_buf: [std.fs.max_path_bytes]u8 = undefined;
        const trees = std.fmt.bufPrint(&trees_buf, "{s}/{s}/.worktrees", .{ projects, repo }) catch return null;
        found: {
            var dir = std.Io.Dir.cwd().openDir(app.io, trees, .{ .iterate = true }) catch break :found;
            defer dir.close(app.io);
            var prefix_buf: [16]u8 = undefined;
            const prefix = std.fmt.bufPrint(&prefix_buf, "t{d}-", .{ticket}) catch break :found;
            var it = dir.iterate();
            while (it.next(app.io) catch null) |entry| {
                if (std.mem.startsWith(u8, entry.name, prefix)) return std.fmt.bufPrint(buf, "{s}/{s}", .{ trees, entry.name }) catch null;
            }
        }
        return std.fmt.bufPrint(buf, "{s}/{s}", .{ projects, repo }) catch null;
    }

    /// The run numbered `id` while it is the one its session has going.
    pub fn runById(app: *const App, id: u32) ?menard_feed.Run {
        for (app.menard.items) |e| if (e.run) |run| if (run.id == id and run.state == .running) return run;
        return null;
    }

    /// The card with ticket `id`, on the board or in the backlog.
    pub fn cardById(app: *const App, id: u32) ?*const tickets.Card {
        const b = if (app.board) |*b| b else return null;
        for (b.cards()) |*card| if (card.id == id) return card;
        for (b.backlog()) |*card| if (card.id == id) return card;
        return null;
    }

    /// Where a window held by its picture would go, let go now: the place of the window whose
    /// picture is under the pointer, or with no `win` the end of the session whose row it is.
    pub const ThumbDrop = struct { session: usize, win: ?usize };

    pub const Hit = union(enum) { window: struct { session: *Session, index: usize }, ticket: *const tickets.Card };

    /// What the jump prompt finds for `query`, the closest first, into `out`: the windows of
    /// every session by "session window" and a Claude's branch, then the board's tickets by
    /// `#number title repo`. Returns how many.
    pub fn jumpHits(app: *const App, query: []const u8, out: []Hit) usize {
        var n: usize = 0;
        for ([_]u1{ 0, 1 }) |rank| {
            for (app.sessions.items) |s| for (s.wins.items, 0..) |win, i| {
                if (n == out.len) return n;
                var buf: [160]u8 = undefined;
                const text = std.fmt.bufPrint(&buf, "{s} {s} {s}", .{ s.name, win.name, win.text(.branch) }) catch continue;
                if (menu.fuzzy(query, text) == rank) {
                    out[n] = .{ .window = .{ .session = s, .index = i } };
                    n += 1;
                }
            };
            const b = if (app.board) |*b| b else continue;
            for (b.cards()) |*card| {
                if (n == out.len) return n;
                var buf: [256]u8 = undefined;
                const text = std.fmt.bufPrint(&buf, "#{d} {s} {s}", .{ card.id, card.title, card.repo orelse "" }) catch continue;
                if (menu.fuzzy(query, text) == rank) {
                    out[n] = .{ .ticket = card };
                    n += 1;
                }
            }
        }
        return n;
    }

    /// Goes where a jump hit is: a window of any session, or a ticket's card, its modal open.
    fn jumpHit(app: *App, hit: Hit) !void {
        switch (hit) {
            .window => |at| try mouse.jumpTo(app, at.session, at.index),
            .ticket => |card| {
                app.normal = false;
                try plan_ctl.showPlan(app, card.id);
                if (app.home) |view| if (view.detail == null) {
                    _ = try app.openDetail(card.id);
                };
            },
        }
    }

    /// A row of the switcher: a Claude, a session by its place in tmux's order, the row that makes
    /// a session, or what a typed query finds as the jump prompt does.
    pub const Row = union(enum) { claude: Agent, session: usize, new, hit: Hit };
    pub const max_rows = 128;

    /// The ticket id a Claude's branch names when that ticket has landed or closed: its card is
    /// gone from the board or done. A Claude on `main` or on an open ticket has none, nor any
    /// before a board has come: no board is not a board without its card.
    pub fn landedTicket(app: *const App, win: *const Window) ?u32 {
        if (app.board == null) return null;
        const id = std.fmt.parseInt(u32, branchTicket(win.text(.branch)) orelse return null, 10) catch return null;
        const card = app.ticketCard(id) orelse {
            // a ticket put back to the backlog is off the board's cards but not landed
            for (app.board.?.backlog()) |c| if (c.id == id) return null;
            return id;
        };
        return if (card.status == .done) id else null;
    }

    /// The sooner a Claude wants looking at, the lower: waiting, stalled, done, working, the rest;
    /// one whose ticket has landed is last.
    fn claudeRank(app: *const App, win: *const Window) u8 {
        if (app.landedTicket(win) != null) return 5;
        return switch (win.claude) {
            .waiting => 0,
            .stalled => 1,
            .done => 2,
            .working => 3,
            .background, .none => 4,
        };
    }

    fn claudeBefore(app: *const App, a: Agent, b: Agent) bool {
        const ra = claudeRank(app, a.win);
        const rb = claudeRank(app, b.win);
        return ra < rb or (ra == rb and urgency(a.win) > urgency(b.win));
    }

    /// A Claude as the switcher words it: its ticket and title, else its window and what it is doing.
    pub fn claudeLabel(app: *const App, buf: []u8, a: Agent) []const u8 {
        const win = a.win;
        const card = if (app.ticketKey(win)) |key| app.ticketCard(key.id) else null;
        return (if (app.landedTicket(win)) |id|
            std.fmt.bufPrint(buf, "#{d} landed · {s}", .{ id, if (win.detail().len > 0) win.detail() else win.name })
        else if (card) |c|
            std.fmt.bufPrint(buf, "#{d} {s}", .{ c.id, c.title })
        else if (win.detail().len > 0)
            std.fmt.bufPrint(buf, "{s} · {s}", .{ win.name, win.detail() })
        else
            std.fmt.bufPrint(buf, "{s}", .{win.name})) catch "";
    }

    /// What the switcher is for: every Claude, urgency first, then every session in tmux's order
    /// and `+ new session`; with a query typed, the Claudes and sessions it matches and then the
    /// windows and tickets the jump prompt finds. Into `out`; how many.
    pub fn switcherRows(app: *const App, query: []const u8, out: []Row) usize {
        var found: [max_rows]Agent = undefined;
        var count: usize = 0;
        const sessions = app.listedSessions();
        for (app.sessions.items[0..sessions], 0..) |s, si| for (s.wins.items) |win| {
            if (!win.agent() or count == found.len) continue;
            found[count] = .{ .session = si, .win = win };
            count += 1;
        };
        std.sort.insertion(Agent, found[0..count], app, claudeBefore);
        var n: usize = 0;
        for ([_]u1{ 0, 1 }) |rank| for (found[0..count]) |a| {
            if (n == out.len) return n;
            var label: [200]u8 = undefined;
            var text: [400]u8 = undefined;
            const s = app.sessions.items[a.session];
            const joined = std.fmt.bufPrint(&text, "{s} {s} {s} {s}", .{ app.claudeLabel(&label, a), s.name, a.win.name, a.win.text(.branch) }) catch continue;
            if (menu.fuzzy(query, joined) == rank) {
                out[n] = .{ .claude = a };
                n += 1;
            }
        };
        for ([_]u1{ 0, 1 }) |rank| for (app.sessions.items[0..sessions], 0..) |s, si| {
            if (n == out.len) return n;
            if (menu.fuzzy(query, s.name) == rank) {
                out[n] = .{ .session = si };
                n += 1;
            }
        };
        if (query.len == 0) {
            if (n < out.len) {
                out[n] = .new;
                n += 1;
            }
            return n;
        }
        var hits: [64]Hit = undefined;
        for (hits[0..app.jumpHits(query, &hits)]) |hit| {
            if (n == out.len) return n;
            if (hit == .window and hit.window.session.wins.items[hit.window.index].agent()) continue;
            out[n] = .{ .hit = hit };
            n += 1;
        }
        return n;
    }

    /// Opens the switcher over any view.
    pub fn openSwitcher(app: *App) void {
        app.menu = null;
        app.prompt = .{ .what = .jump };
        app.dirty = true;
    }

    /// Goes where a row of the switcher is.
    fn goRow(app: *App, row: Row) !void {
        if (row == .claude) return app.openClaude(row.claude.win.agent_pane);
        if (app.home != null) try app.closeBoard();
        switch (row) {
            .claude => unreachable,
            .session => |si| try app.sessionTo(si),
            .new => try app.send(.ignore, "new-session", .{}),
            .hit => |hit| try app.jumpHit(hit),
        }
    }

    /// A key in the switcher while nothing is typed: `j` `k` move, `space` opens a Claude's card,
    /// `J` `K` move a session in tmux's order, `x` closes one after asking and `/` begins a filter.
    /// Whether the key was one of them; any other is typed.
    fn switcherKey(app: *App, prompt: *menu.Prompt, key: []const u8) !bool {
        if (prompt.what != .jump or prompt.len > 0 or prompt.filtering or key.len != 1) return false;
        var rows: [max_rows]Row = undefined;
        const n = app.switcherRows("", &rows);
        const row: ?Row = if (prompt.selected < n) rows[prompt.selected] else null;
        switch (key[0]) {
            'j' => prompt.selected = @min(prompt.selected + 1, n -| 1),
            'k' => prompt.selected -|= 1,
            '/' => prompt.filtering = true,
            ' ' => if (row) |r| if (r == .claude) {
                app.prompt = null;
                app.normal = true;
                app.openPopup(r.claude.win.id);
            },
            'J', 'K' => if (row) |r| if (r == .session) {
                const to = if (key[0] == 'J') r.session + 1 else r.session -| 1;
                if (to < app.listedSessions() and to != r.session) {
                    try app.moveSession(r.session, to);
                    prompt.selected = if (key[0] == 'J') prompt.selected + 1 else prompt.selected - 1;
                }
            },
            'x' => if (row) |r| if (r == .session) {
                app.doomed = app.sessions.items[r.session].id;
                app.prompt = null;
                app.openMenu(&menu.confirm_session);
            },
            else => return false,
        }
        return true;
    }

    /// Where a window held by its title would go, let go now: the place of the column under
    /// the pointer.
    pub const Drop = union(enum) { none, column: usize };

    /// The sessions the switcher and the overview list: all but babylon's, which sorts last.
    pub fn listedSessions(app: *const App) usize {
        var n: usize = 0;
        while (n < app.sessions.items.len and !app.sessions.items[n].unlisted()) n += 1;
        return n;
    }

    /// Where the orchestrator's session is, when it is running: the focused card's project's own,
    /// else the machine-wide one.
    pub fn orchestratorSession(app: *const App) ?usize {
        const from = app.listedSessions();
        if (app.pickedProject()) |project| {
            for (from..app.sessions.items.len) |i| if (app.sessions.items[i].orchestratorOf(project)) return i;
        }
        for (from..app.sessions.items.len) |i| if (std.mem.eql(u8, app.sessions.items[i].name, "orchestrator")) return i;
        return null;
    }

    fn pickedProject(app: *const App) ?[]const u8 {
        const repo = (plan_ctl.pickedCard(app) orelse return null).repo orelse return null;
        return if (app.board) |*b| b.projectOf(repo) else null;
    }

    /// Moves a window of `s` to another's place, the ones between shifting along: tmux swaps
    /// two at a time.
    pub fn moveWin(app: *App, s: *const Session, from: usize, to: usize) !void {
        const id = s.wins.items[from].id;
        var at = from;
        while (at != to) {
            at = if (to > at) at + 1 else at - 1;
            try app.send(.ignore, "swap-window -d -s @{d} -t @{d}", .{ id, s.wins.items[at].id });
        }
        app.want_list = true;
    }

    /// Moves a window of `s` to another session: in front of its window `before`, or to its
    /// end. A session's last window takes the session with it, and tmux would detach arena
    /// from a session that ends, so arena goes with the window.
    pub fn sendWin(app: *App, s: *const Session, from: usize, to: *const Session, before: ?u32) !void {
        if (s.id == app.current and s.wins.items.len == 1) {
            try app.sessionTo(app.sessionIndex(to.id) orelse return);
        }
        const id = s.wins.items[from].id;
        if (before) |next| {
            try app.send(.ignore, "move-window -b -s @{d} -t @{d}", .{ id, next });
        } else try app.send(.ignore, "move-window -s @{d} -t '${d}:'", .{ id, to.id });
        app.want_list = true;
    }

    /// Puts the session at `at` at `to`, and has tmux keep every session's place.
    fn moveSession(app: *App, at: usize, to: usize) !void {
        app.sessions.insertAssumeCapacity(to, app.sessions.orderedRemove(at));
        for (app.sessions.items, 1..) |s, place| {
            s.order = @intCast(place);
            try app.send(.ignore, "set-option -t '${d}' @arena_order {d}", .{ s.id, place });
        }
        app.dirty = true;
    }

    /// Moves the current session up or down the order.
    fn sessionSwapBy(app: *App, delta: i32) !void {
        const at = app.sessionIndex(app.current) orelse return;
        const next = @as(i32, @intCast(at)) + delta;
        if (at >= app.listedSessions() or next < 0 or next >= app.listedSessions()) return;
        try app.moveSession(at, @intCast(next));
    }

    /// Ends a session and every window in it. tmux would detach arena from the session it is
    /// on when that ends, so arena moves to a neighbour first.
    fn closeSession(app: *App, id: u32) !void {
        const at = app.sessionIndex(id) orelse return;
        const count = app.sessions.items.len;
        if (id == app.current and count > 1) try app.sessionTo(if (at + 1 < count) at + 1 else at - 1);
        try app.send(.ignore, "kill-session -t '${d}'", .{id});
    }

    /// The line after a pane of the focused window, which is taken hold of to resize the pane.
    pub const Line = struct { pane: u32, upright: bool };

    /// `open` laid out for the view's width.
    pub fn menuFit(app: *const App, open: menu.Menu) menu.Menu {
        var laid = open;
        laid.two = app.view_w >= menu.two_width;
        return laid;
    }

    pub fn openMenu(app: *App, items: []const menu.Item) void {
        app.menu = .{ .items = items };
        app.dirty = true;
    }

    /// The leader menu at `group`, for what is picked now.
    pub fn openLeader(app: *App, group: menu.Group) void {
        app.menu = .{
            .items = leader.items(app, group, &app.leader_items),
            .title = leader.title(app, group, &app.leader_title),
            .group = group,
        };
        app.dirty = true;
    }

    /// Whether the menu, a prompt or the overview has the keys and lies over the strip.
    pub fn overlay(app: *const App) bool {
        return app.menu != null or app.prompt != null or app.overview != null or app.home != null;
    }

    /// Where the top left corner of a menu or prompt `height` rows tall is: centred over the strip.
    pub fn box(app: *const App, height: u16) struct { x: u16, y: u16 } {
        const width = if (app.prompt) |p| (if (p.what == .jump) app.switcherW() else menu.width) else if (app.menu) |open| app.menuFit(open).boxWidth() else menu.width;
        return .{
            .x = app.term_w - app.view_w + (app.view_w -| width) / 2,
            .y = (app.view_h -| height) / 2,
        };
    }

    /// Where the open menu's top left corner is: centred left to right on the whole window,
    /// whichever pane has the keys, and its centre 15% of the window's height above dead centre,
    /// its top kept inside the window.
    pub fn menuBox(app: *const App, height: u16) struct { x: u16, y: u16 } {
        const width = if (app.menu) |open| app.menuFit(open).boxWidth() else menu.width;
        return .{
            .x = (app.term_w -| width) / 2,
            .y = (app.view_h -| height) / 2 -| app.view_h * 15 / 100,
        };
    }

    /// The switcher's box, wide enough for a Claude's ticket, session and age on a row.
    pub fn switcherW(app: *const App) u16 {
        return @min(menu.switcher_w, app.view_w);
    }

    /// Whether what is typed is the focused pane's: nothing lies over the strip, or the board
    /// does with the orchestrator's column beside it focused.
    pub fn typing(app: *const App) bool {
        const column = if (app.home) |view| view.claude != null and !view.aside else false;
        return !app.normal and app.menu == null and app.prompt == null and app.overview == null and (app.home == null or column or app.sideFocused());
    }

    /// Whether a left click at `m` is on the strip or the board's side column, which it makes
    /// insert; the board is chrome.
    pub fn paneClick(app: *const App, m: keys.Mouse) bool {
        if (app.home) |view| return app.sideShown() and !view.boxed() and m.y < app.view_h and m.x >= app.term_w - app.view_w;
        return m.y < app.view_h and m.x >= app.term_w - app.view_w;
    }

    /// Normal mode ends where an overlay has the keys: it is the mode there, and closing it is
    /// back to insert.
    pub fn settleMode(app: *App) void {
        const column = if (app.home) |view| view.claude != null else false;
        if (app.normal and app.overlay() and app.menu == null and !app.sideFocused() and app.popup == null and !column) app.normal = false;
        if (!app.normal) {
            app.hash_len = null;
            app.closePopup();
        }
    }

    /// Ctrl+Space: normal mode to insert, an overlay closed or the board's orchestrator column
    /// focused, or insert to normal.
    pub fn toggleMode(app: *App) !void {
        app.dirty = true;
        if (app.menu != null or app.prompt != null or app.overview != null) {
            app.menu = null;
            app.prompt = null;
            app.overview = null;
            return;
        }
        if (!app.normal) if (app.home) |view| if (view.claude != null and !view.aside) {
            app.normal = true;
            return;
        };
        app.openLeader(.root);
    }

    /// The strip's keys in normal mode that are an Alt chord's too: `h` `l`, `1`…`9`, `H` `L` `J`
    /// `K`, `;` `'`, `c` a new window, `x` `z` `o` `w` `m`, `/` to jump, `n` the inbox, `g` the
    /// gate and `Q` to leave. `q` does nothing here.
    pub fn stripKey(app: *App, key: []const u8) !void {
        if (key.len != 1) return;
        switch (key[0]) {
            'h', 'l', 'H', 'L', 'J', 'K', ';', '\'', 'x', 'z', '1'...'9' => try app.onChord(key[0]),
            'c' => try app.onChord('\r'),
            'o' => try app.openDrawer(),
            'O' => app.openOverview(),

            'm' => app.openLeader(.root),
            '/', 's' => app.openSwitcher(),
            'n' => try app.showInbox(),
            '?' => {
                app.strip_help = true;
                app.dirty = true;
            },
            'g' => {
                if (app.home == null) try app.toggleHome();
                if (app.home != null) try app.gateModal();
            },
            'Q' => app.quit = true,
            else => {},
        }
    }

    /// An arrow is ESC, `[` or `O`, and one more byte; a key with a modifier is ESC, `[`, digits
    /// and semicolons, and `u` or `~`; anything else, a bare Esc included, is a byte.
    pub fn keyLen(text: []const u8) usize {
        if (text.len < 3 or text[0] != 0x1b or (text[1] != '[' and text[1] != 'O')) return 1;
        if (text[1] == '[' and std.ascii.isDigit(text[2])) {
            var n: usize = 2;
            while (n < text.len and (std.ascii.isDigit(text[n]) or text[n] == ';')) n += 1;
            if (n < text.len and (text[n] == 'u' or text[n] == '~')) return n + 1;
        }
        return 3;
    }

    pub fn menuKeys(app: *App, text: []const u8) !void {
        if (app.home) |*view| if (!view.boxed()) {
            view.aside = false;
        };
        var i: usize = 0;
        while (i < text.len) {
            // a key that closed what had the keys ends the read: forwarded, a second Escape of a
            // double Escape would sit in the pane's readline and eat its next letter
            if (app.typing()) {
                if (i == 0) try app.forward(text);
                return;
            }
            const len = keyLen(text[i..]);
            const key = text[i..][0..len];
            i += len;
            // a prompt opened over any of them, as the report's is, has the keys first
            const asking = app.prompt != null;
            if (app.menu != null and !asking) {
                try app.menuResult(app.menu.?.press(key));
            } else if (app.normal and !asking) {
                if (app.strip_help) {
                    app.strip_help = false;
                    app.dirty = true;
                    continue;
                }
                if (app.popup != null) {
                    try app.popupKey(key);
                    continue;
                }
                if (app.home) |view| if (view.claude != null and !view.aside) {
                    try app.paneColumnKey(key);
                    continue;
                };
                if (app.hash_len != null) {
                    try app.hashKey(key);
                    continue;
                }
                if (app.home == null and anyKey(key, &.{"#"})) {
                    app.hash_len = 0;
                    app.dirty = true;
                    continue;
                }
                if (app.sideFocused()) if (app.home) |view| if (view.item_open) {
                    try app.itemKey(key);
                    continue;
                };
                if (app.sideFocused()) if (app.home) |view| if (view.repos) {
                    try win_repos.key(app, key);
                    continue;
                };
                if (app.sideFocused()) if (app.home) |view| if (view.claudes) {
                    try win_now.key(app, key);
                    continue;
                };
                if (app.sideFocused()) if (app.home) |view| if (view.decided) {
                    try win_decided.key(app, key);
                    continue;
                };
                if (app.sideFocused()) if (app.home) |view| if (view.landing) {
                    try win_landing.key(app, key);
                    continue;
                };
                if (app.sideFocused() and app.drawerOpen() and anyKey(key, &.{"\x1b"})) {
                    try app.closeDrawer();
                    continue;
                }
                if (app.sideFocused() and try win_top.press(app, key)) continue;
                if (app.sideFocused() and try win_feed.press(app, key)) continue;
                if (app.sideFocused() and try win_foot.press(app, key)) continue;
                if (app.sideFocused() and app.drawerOpen() and anyKey(key, &.{"o"})) {
                    try app.closeDrawer();
                    continue;
                }
                if (try app.sessionKey(key)) continue;
                if (std.mem.eql(u8, key, "i") or std.mem.eql(u8, key, "\x1b")) {
                    app.normal = false;
                    app.dirty = true;
                }
                if (std.mem.eql(u8, key, "b")) try app.goHome();
                if (app.home == null) {
                    try app.stripKey(key);
                    // a key that opened a menu, prompt or overview leaves the rest of the read to it
                    if (app.overlay()) app.normal = false;
                }
            } else if (app.overview != null and !asking) {
                try app.overviewKey(key);
            } else if (app.home != null and !app.sideFocused() and !asking) {
                try app.homeKey(key);
            } else if (app.prompt) |*prompt| {
                app.dirty = true;
                if (try app.switcherKey(prompt, key)) continue;
                switch (prompt.press(key)) {
                    .none => if (prompt.what == .find) app.refind(),
                    .cancel => if (prompt.what == .find) app.clearFind() else if (prompt.what == .words or prompt.what == .why or prompt.what == .tried or prompt.what == .setting) app.endWords() else {
                        app.prompt = null;
                    },
                    .commit => try app.commit(),
                    .up => prompt.selected -|= 1,
                    .down => {
                        var rows: [max_rows]Row = undefined;
                        if (prompt.selected + 1 < app.switcherRows(prompt.text(), &rows)) prompt.selected += 1;
                    },
                }
            } else unreachable;
        }
    }

    /// Enter in the prompt: goes to the window picked, or gives the focused window or the
    /// session the name typed, an empty one changing nothing.
    pub fn commit(app: *App) !void {
        const prompt = app.prompt orelse return;
        if (prompt.what == .search) return app.searchNext();
        if (prompt.what == .words) return app.sendWords(prompt);
        if (prompt.what == .why) return app.sendWhy(prompt);
        if (prompt.what == .setting) return plan_ctl.sendSetting(app, prompt);
        if (prompt.what == .tried) return modal_ctl.sendTried(app, prompt);
        if (prompt.what == .find) return app.keepFind(prompt);
        app.prompt = null;
        if (prompt.what == .report) return app.fileReport(prompt.text());
        const s = app.cur() orelse return;
        var cmd: Writer.Allocating = .init(app.gpa);
        defer cmd.deinit();
        switch (prompt.what) {
            .jump => {
                var rows: [max_rows]Row = undefined;
                const n = app.switcherRows(prompt.text(), &rows);
                if (prompt.selected < n) try app.goRow(rows[prompt.selected]);
                return;
            },
            .search, .report, .words, .why, .find, .tried, .setting => return,
            .window => try cmd.writer.print("rename-window -t @{d} -- '", .{(s.focused() orelse return).id}),
            .session => try cmd.writer.print("rename-session -t '${d}' -- '", .{s.id}),
        }
        if (prompt.len == 0) return;
        for (prompt.text()) |byte| {
            if (byte == '\'') try cmd.writer.writeAll("'\\''") else try cmd.writer.writeByte(byte);
        }
        try cmd.writer.writeAll("'");
        try app.send(.ignore, "{s}", .{cmd.written()});
    }

    /// Closes the active pane, asking first when it is the window's only one.
    fn closePane(app: *App) !void {
        const s = app.cur() orelse return;
        const win = s.focused() orelse return;
        const pane = win.activePane() orelse return;
        if (win.panes.items.len == 1) return app.openMenu(&menu.confirm);
        try app.send(.ignore, "kill-pane -t %{d}", .{pane.id});
    }

    pub fn menuResult(app: *App, result: menu.Menu.Result) !void {
        app.dirty = true;
        switch (result) {
            .none => {},
            .close => app.menu = null,
            .back => app.openLeader(.root),
            .act => |item| {
                app.menu = null;
                switch (item.action) {
                    .group => app.openLeader(item.sub),
                    .plan => {
                        if (!plan_ctl.planShown(app)) try app.goHome();
                        if (!plan_ctl.hasPlan(app)) return;
                        app.home.?.focus = .plan;
                        try plan_ctl.planDo(app, item.press);
                        // a ticket is moved a place at a time: the menu stays for the next
                        if (anyKey(item.press, &.{ plan_ctl.menu_press ++ "down", plan_ctl.menu_press ++ "up" })) app.openLeader(.ticket);
                    },
                    .new_goal => {
                        if (app.home == null) try app.goHome();
                        try plan_ctl.openGoal(app);
                    },
                    .auto => try plan_ctl.toggleAuto(app),
                    .new_window => try app.newWindow(),
                    .rename_window => app.prompt = .{ .what = .window },
                    .rename_session => app.prompt = .{ .what = .session },
                    .move_left => try app.swapBy(-1),
                    .move_right => try app.swapBy(1),
                    .full_width => app.toggleFull(),
                    .wider => try app.widenBy(share_step),
                    .narrower => try app.widenBy(-share_step),
                    .session_up => try app.sessionSwapBy(-1),
                    .session_down => try app.sessionSwapBy(1),
                    .jump => app.openSwitcher(),
                    .overview => app.openOverview(),
                    .home => try app.toggleHome(),
                    .lists => app.normal = true,
                    .typing => app.normal = false,

                    .report => try app.startReport(),
                    .split_right => try app.send(.ignore, "split-window -h -c '#{{pane_current_path}}'", .{}),
                    .split_below => try app.send(.ignore, "split-window -v -c '#{{pane_current_path}}'", .{}),
                    .browser => {
                        app.follow_active = true;
                        // without the variable a new tab opens terminal-browser.com
                        try app.send(.ignore, "new-window -a -n browser -e TERMINAL_BROWSER_START_PAGE=1 -c '#{{pane_current_path}}' terminal-browser terminal-browser://start", .{});
                    },
                    .close_pane => try app.closePane(),
                    .search => app.openSearch(),
                    .close_window => app.openMenu(&menu.confirm),
                    .confirm_close => try app.closeWindow(),
                    .confirm_close_session => try app.closeSession(app.doomed),
                    .new_session => try app.send(.ignore, "new-session", .{}),
                    .detach => app.quit = true,
                    .cancel => {},
                }
            },
        }
    }

    /// A window after the focused one, in its directory, and focus on it.
    fn newWindow(app: *App) !void {
        app.follow_active = true;
        try app.send(.ignore, "new-window -a -c '#{{pane_current_path}}'", .{});
    }

    /// Closes the focused window. A session's last window takes the session with it, and tmux
    /// would detach arena from a session that ends, so arena moves to a neighbour first.
    fn closeWindow(app: *App) !void {
        const s = app.cur() orelse return;
        const win = s.focused() orelse return;
        const id = win.id;
        if (s.wins.items.len == 1 and app.sessions.items.len > 1) {
            const at = app.sessionIndex(s.id) orelse 0;
            try app.sessionTo(if (at + 1 < app.sessions.items.len) at + 1 else at - 1);
        }
        try app.send(.ignore, "kill-window -t @{d}", .{id});
    }

    fn swapBy(app: *App, delta: i32) !void {
        const s = app.cur() orelse return;
        const next = @as(i32, @intCast(s.focus)) + delta;
        if (next < 0 or next >= s.wins.items.len) return;
        try app.moveWin(s, s.focus, @intCast(next));
    }

    /// What the pointer is over, in words.
    fn writeElement(app: *const App, w: *Writer) !void {
        const p = app.pointer;
        if (app.prompt != null) return w.writeAll("a prompt");
        if (app.menu != null) return w.writeAll("a menu");
        if (app.overview != null) {
            const spot = mouse.thumbUnder(app, p.x, p.y) orelse return w.writeAll("the overview");
            const s = app.sessions.items[spot.session];
            return w.print("the overview's picture of window {s} of session {s}", .{ s.wins.items[spot.win].name, s.name });
        }
        if (app.home) |view| {
            if (view.boxed()) return w.writeAll("a box over the plan");
            if (p.x >= app.boardW()) return w.writeAll(if (app.sided()) "the orchestrator column" else "the plan's edge");
            var sheet: sheets.Sheet = undefined;
            if (plan_ctl.planSheet(app, &sheet)) if (plan_ctl.planRowAt(app, &sheet, p.x, p.y)) |at| if (sheet.rows[at].ticket) |id| if (app.cardById(id)) |c| {
                return w.print("card #{d} {s}", .{ c.id, c.title });
            };
            return w.writeAll("the plan's background");
        }
        const s = app.cur() orelse return w.writeAll("nothing");
        if (p.y == app.view_h) return w.writeAll("the dots under the strip");
        const ox: i32 = app.term_w - app.view_w;
        const hit = app.colAt(s, @as(i32, p.x) - ox + s.scroll) orelse return w.writeAll("the strip between windows");
        const win = s.wins.items[hit.index];
        if (p.y == 0) return w.print("the title of window {s}", .{win.name});
        const top = app.winTop(s, hit.index);
        if (hit.cx > 0 and p.y >= top) if (win.paneAt(hit.cx - 1, p.y - top)) |pane| return w.print("pane %{d} of window {s}", .{ pane.id, win.name });
        return w.print("window {s}", .{win.name});
    }

    /// Which view is showing.
    fn writeView(app: *const App, w: *Writer) !void {
        if (app.overview != null) return w.writeAll("overview");
        if (app.home) |view| {
            try w.writeAll("home");
            if (plan_ctl.planProject(app)) |i| try w.print(", {s} only", .{app.board.?.projects()[i].name}) else if (plan_ctl.planRepo(app)) |repo| try w.print(", {s} only", .{repo});
            if (view.boxed()) try w.writeAll(", a box open");
            if (app.sided()) try w.print(", orchestrator column {s}", .{if (view.focus == .orchestrator) "focused" else "beside"});
            return;
        }
        const s = app.cur() orelse return w.writeAll("no session");
        try w.print("session {s}", .{s.name});
        if (s.focused()) |win| try w.print(", window {s}", .{win.name});
    }

    /// What is picked: the plan's card, the column's feed item or the focused window.
    fn writePicked(app: *const App, w: *Writer) !void {
        if (app.home) |view| {
            if (view.focus == .orchestrator and app.sided()) return w.print("the orchestrator column's feed item {d}", .{view.pick});
            if (plan_ctl.pickedCard(app)) |c| return w.print("card #{d} {s}", .{ c.id, c.title });
            return w.writeAll("no card");
        }
        const s = app.cur() orelse return w.writeAll("nothing");
        if (s.focused()) |win| return w.print("window {s}", .{win.name});
        return w.writeAll("nothing");
    }

    /// Takes what arena shows and the last input for a report, and asks the human what is wrong.
    /// The screen is drawn again with nothing over it, to be read as text.
    fn startReport(app: *App) !void {
        app.menu = null;
        app.dirty = true;
        var shot: Writer.Allocating = .init(app.gpa);
        defer shot.deinit();
        // a frame hands the terminal what is queued for it and the pointer's shape: both stay due
        const queued = app.out;
        const due = app.shape_due;
        app.out = .empty;
        defer {
            app.out.deinit(app.gpa);
            app.out = queued;
            app.shape_due = due;
        }
        try draw.frame(app, &shot.writer, .all);

        var element: [200]u8 = undefined;
        var view: [120]u8 = undefined;
        var picked: [200]u8 = undefined;
        const strings = struct {
            fn of(buf: []u8, app_: *const App, comptime write: fn (*const App, *Writer) anyerror!void) []const u8 {
                var w: Writer = .fixed(buf);
                write(app_, &w) catch {};
                return w.buffered();
            }
        };
        var text: Writer.Allocating = .init(app.gpa);
        defer text.deinit();
        const w = &text.writer;
        try capture.writeSummary(w, .{
            .commit = build_options.commit,
            .cols = app.term_w,
            .rows = app.view_h + 1,

            .mode = if (app.normal) "normal" else "insert",
            .view = strings.of(&view, app, writeView),
            .picked = strings.of(&picked, app, writePicked),
            .pointer = .{ .x = app.pointer.x, .y = app.pointer.y },
            .element = strings.of(&element, app, writeElement),
        });
        const summary_len = w.end;
        try w.writeAll("\ninput, oldest first:\n");
        try app.trail.write(w, app.now);
        try w.writeAll("\n");
        try capture.writeScreen(app.gpa, app.io, w, shot.written(), app.term_w, app.view_h + 1, app.pointer.x, app.pointer.y);
        if (app.report_text.len > 0) app.gpa.free(app.report_text);
        app.report_text = try text.toOwnedSlice();
        app.report_summary_len = summary_len;
        app.prompt = .{ .what = .report };
    }

    /// Writes the capture under a name no earlier report has: `{epoch}-{n}.txt`, n the next free
    /// number in that second.
    pub fn saveCapture(app: *App, line: []const u8, path_buf: []u8) !?[]const u8 {
        const dir = app.reports_dir orelse return null;
        var data: Writer.Allocating = .init(app.gpa);
        defer data.deinit();
        try data.writer.print("what's wrong: {s}\n", .{line});
        try data.writer.writeAll(app.report_text);
        std.Io.Dir.cwd().createDirPath(app.io, dir) catch return null;
        for (0..1000) |n| {
            const path = std.fmt.bufPrint(path_buf, "{s}/{d}-{d}.txt", .{ dir, app.epoch, n }) catch return null;
            std.Io.Dir.cwd().writeFile(app.io, .{ .sub_path = path, .data = data.written(), .flags = .{ .exclusive = true } }) catch |err| switch (err) {
                error.PathAlreadyExists => continue,
                else => return null,
            };
            return path;
        }
        return null;
    }

    /// Saves the capture beside the reports before it and files a ticket in arena with the
    /// human's line and what the capture says first; an empty line files nothing.
    fn fileReport(app: *App, line: []const u8) !void {
        if (line.len == 0) return;
        var path_buf: [std.fs.max_path_bytes]u8 = undefined;
        const saved = try app.saveCapture(line, &path_buf);
        var body: Writer.Allocating = .init(app.gpa);
        defer body.deinit();
        try body.writer.print("{s}\n\nFiled by arena's report key.\n\n{s}", .{ line, app.report_text[0..app.report_summary_len] });
        if (saved) |path| try body.writer.print("capture, with the screen as text and the last input: {s}\n", .{path});
        _ = try app.runNeed("report", &.{ "babylon", "file", line, "--repo", "arena", "--body", body.written() });
    }

    /// Records what was typed, as it came: arena's own keys are kept, a pane's only counted.
    fn trailText(app: *App, text: []const u8) void {
        if (text.len == 0) return;
        if (app.typing()) app.trail.push(app.now, .{ .to_pane = text.len }) else app.trail.pushKeys(app.now, text);
    }

    pub fn onChord(app: *App, letter: u8) !void {
        if (letter == '!') return if (app.prompt == null) app.startReport();
        if (letter == 'l' and app.menu == null and app.prompt == null and plan_ctl.planShown(app) and !app.sided()) {
            const view = &app.home.?;
            if (view.focus == .plan and !view.boxed()) return app.openDrawer();
        }
        if (app.menu == null and app.prompt == null and app.sideDue()) {
            const view = &app.home.?;
            const s = app.sessionById(app.bound()).?;
            const at_board = view.focus == .plan;
            // the board is the column before the orchestrator's first
            if (letter == 'h' and !at_board and s.focus == 0 and app.drawerOpen()) return app.closeDrawer();
            if (!view.boxed() and ((at_board and letter == 'l') or (!at_board and letter == 'h' and s.focus == 0))) {
                view.focus = if (at_board) .orchestrator else .plan;
                app.dirty = true;
                return;
            }
            if (app.sideFocused() and (letter == 'h' or letter == 'l')) return app.focusBy(if (letter == 'h') -1 else 1);
        }
        if (app.home != null and app.menu == null and app.prompt == null and app.overview == null and (letter == 'n' or letter == 'N'))
            return app.stepAgent(if (letter == 'n') 1 else -1);
        if (app.overlay()) {
            app.menu = null;
            app.prompt = null;
            app.overview = null;
            if (app.home != null) try app.closeBoard();
            app.dirty = true;
            return;
        }
        switch (letter) {
            'h' => try app.focusBy(-1),
            'l' => try app.focusBy(1),
            'k' => try app.sessionBy(-1),
            'J' => try app.sessionSwapBy(1),
            'K' => try app.sessionSwapBy(-1),
            'H' => try app.swapBy(-1),
            'L' => try app.swapBy(1),
            'x' => app.openMenu(&menu.confirm),
            'q' => app.quit = true,
            'z' => app.toggleFull(),
            ';' => try app.widenBy(-share_step),
            '\'' => try app.widenBy(share_step),
            'b' => try app.toggleHome(),
            'n' => try app.stepAgent(1),
            'N' => try app.stepAgent(-1),
            '/' => app.openSearch(),
            '\r' => try app.newWindow(),
            else => if (app.sessionById(app.bound())) |s| {
                if (letter - '1' < s.wins.items.len) try app.focusIn(s, letter - '1');
            },
        }
    }

    /// With Alt: h and l move along the strip, k to the session before, 1 to 9 go to a window,
    /// J and K move the session down and up,
    /// H and L move the window, ; and ' make it narrower and wider, Enter opens one, x closes
    /// it, z gives it the whole width, b babylon's board, n and N step the Claudes, /
    /// searches the pane's history and q leaves. The rest is normal mode's.
    /// Everything else is the focused pane's, or the menu's while it is open. Alt is ESC and the
    /// letter together, which a typed Escape then a letter rarely is.
    ///
    /// Returns how many bytes at the end of `bytes` to pass again in front of the next read.
    pub fn onInput(app: *App, bytes: []const u8) !usize {
        var rest = bytes;
        while (rest.len > 0 and !app.quit) {
            if (app.probe_seen < 3) if (keys.cursorReport(rest)) |report| {
                app.probe_cols[app.probe_seen] = report.col;
                app.probe_seen += 1;
                if (app.probe_seen == 3) {
                    app.sized_text = keys.sizesText(app.probe_cols);
                    app.dirty = true;
                }
                rest = rest[report.len..];
                continue;
            };
            const part = keys.next(rest);
            rest = part.rest;
            app.by_mouse = part.event != null and part.event.? == .mouse;
            app.trailText(part.text);
            // the terminal's answers to arena's own questions are no key of the human's
            if (part.event == null or part.event.? != .osc) {
                // a notice that goes by itself outlasts the pointer moving
                const moved = part.event != null and part.event.? == .mouse and app.report_until != 0;
                if (!moved) app.clearReportSaid();
            }
            if (part.text.len > 0 and app.grab.sel != null) {
                app.grab.sel = null;
                app.dirty = true;
            }
            const taken = part.text.len > 0 and try app.lookKey(part.text);
            if (!taken) {
                if (app.typing()) try app.forward(part.text) else try app.menuKeys(part.text);
            }
            defer app.settleMode();
            if (part.event) |event| switch (event) {
                .chord, .mode => _ = try app.lookKey(""),
                else => {},
            };
            switch (part.event orelse return part.held.len) {
                .mouse => |m| {
                    app.trail.push(app.now, .{ .mouse = m });
                    try mouse.onMouse(app, m);
                },
                .chord => |letter| {
                    app.trail.push(app.now, .{ .chord = letter });
                    try app.onChord(letter);
                },
                .mode => {
                    app.trail.push(app.now, .mode);
                    try app.toggleMode();
                },
                .osc => |body| {
                    app.palette.answer(body);
                    app.dirty = true;
                    if (std.mem.startsWith(u8, body, "10;") or std.mem.startsWith(u8, body, "11;")) {
                        app.colors_known += 1;
                        try app.tellColors();
                    }
                },
                .graphics => |reply| if (app.paneById(app.asker)) |pane| try app.sendKeys(pane, reply),
                .focus => |on| {
                    app.term_focus = on;
                    try app.insertSync();
                },
            }
        }
        return 0;
    }

    /// Held input that turned out to be all there was, typed as it is.
    pub fn typedAlone(app: *App, bytes: []const u8) !void {
        app.trailText(bytes);
        if (try app.lookKey(bytes)) return;
        if (app.typing()) try app.forward(bytes) else try app.menuKeys(bytes);
        app.settleMode();
    }

    fn typedPane(app: *const App) ?*Pane {
        const peeked = if (app.home) |view| view.claude != null and !view.aside else false;
        const win = if (peeked and app.claudeColumn() != null) app.claudeColumn().?.win else blk: {
            const s = app.sessionById(app.bound()) orelse return null;
            break :blk s.focused() orelse return null;
        };
        return (if (peeked) app.paneById(app.home.?.claude.?) else null) orelse win.activePane();
    }

    /// How long after a held esc a second one still interrupts the Claude.
    const esc_again_ms = 1000;

    /// Whether a lone esc typed into `pane` is held: only a working Claude interrupts on esc, and
    /// it is easily hit by accident. The second esc within `esc_again_ms` is let through.
    fn escHeld(app: *App, pane: *const Pane, bytes: []const u8) bool {
        const held = app.esc_held_at;
        app.esc_held_at = null;
        if (!std.mem.eql(u8, bytes, "\x1b")) return false;
        const at = app.paneWindow(pane.id) orelse return false;
        const win = at.session.wins.items[at.index];
        if (win.claude != .working) return false;
        if (if (win.agent_pane != 0) win.agent_pane != pane.id else win.panes.items.len != 1) return false;
        if (held) |was| if (app.now - was <= esc_again_ms) return false;
        app.esc_held_at = app.now;
        app.clearReportSaid();
        app.report_said = app.gpa.dupe(u8, "esc again to interrupt") catch return true;
        app.report_failed = false;
        app.report_until = app.now + esc_again_ms;
        app.dirty = true;
        return true;
    }

    pub fn forward(app: *App, bytes: []const u8) !void {
        const pane = app.typedPane() orelse return;
        if (bytes.len == 0) return;
        if (app.escHeld(pane, bytes)) return;
        const screen = pane.term.screens.active;
        // a key the pane echoes is drawn when its echo comes: a frame now would only hold that one back
        if (screen.selection != null or !screen.viewportIsBottom()) app.dirty = true;
        screen.clearSelection();
        pane.term.scrollViewport(.bottom);
        try app.sendKeys(pane, bytes);
        try app.markInsert(pane.id);
        if (app.claudeColumn() != null) app.claude_at = app.now - claude_live_ms + 150;
    }

    /// Tells babylon the human is typing into `pane`: its pane option `@arena_insert` is the unix
    /// second of the last key, which babylon reads to hold its nudge off. Not set while the
    /// terminal is out of focus.
    fn markInsert(app: *App, pane: u32) !void {
        if (!app.term_focus) return;
        if (app.insert_pane == pane and app.insert_at == app.epoch) return;
        if (app.insert_pane) |was| if (was != pane) try app.send(.ignore, "set-option -pu -t %{d} @arena_insert", .{was});
        app.insert_pane = pane;
        app.insert_at = app.epoch;
        try app.send(.ignore, "set-option -p -t %{d} @arena_insert {d}", .{ pane, app.epoch });
    }

    /// Unsets `@arena_insert` once the keys are no longer typed into the pane it was set on: normal
    /// mode, an overlay, another pane, or the terminal out of focus.
    pub fn insertSync(app: *App) !void {
        const was = app.insert_pane orelse return;
        if (app.term_focus and app.typing()) {
            if (app.typedPane()) |pane| if (pane.id == was) return;
        }
        app.insert_pane = null;
        try app.send(.ignore, "set-option -pu -t %{d} @arena_insert", .{was});
    }

    /// The repo colour of the ticket claimed by the Claude in `pane`, if one is.
    fn frameOf(app: *const App, pane: u32) ?color.RGB {
        const r = app.roles orelse return null;
        const b = if (app.board) |*board| board else return null;
        for (b.cards()) |card| {
            if (card.status != .doing or (card.holder() orelse continue) != pane) continue;
            for (Roles.repo_names, 0..) |name, i| if (std.mem.eql(u8, name, card.repo orelse "")) return r.repo[i];
        }
        return null;
    }

    /// The border of each pane holding a claimed ticket in the ticket's repo colour, and tmux's
    /// own again where the claim has ended.
    pub fn frameSync(app: *App) !void {
        for (app.sessions.items) |s| for (s.wins.items) |win| for (win.panes.items) |pane| {
            const want = app.frameOf(pane.id);
            if (std.meta.eql(want, pane.frame)) continue;
            pane.frame = want;
            if (want) |c| {
                try app.send(.ignore, "set -p -t %{d} pane-border-style \"fg=#{x:0>2}{x:0>2}{x:0>2}\"", .{ pane.id, c.r, c.g, c.b });
                try app.send(.ignore, "set -p -t %{d} pane-active-border-style \"fg=#{x:0>2}{x:0>2}{x:0>2}\"", .{ pane.id, c.r, c.g, c.b });
            } else {
                try app.send(.ignore, "set -pu -t %{d} pane-border-style", .{pane.id});
                try app.send(.ignore, "set -pu -t %{d} pane-active-border-style", .{pane.id});
            }
        };
    }

    /// tmux answers a program's question for its foreground and background with what the client
    /// reported for the pane, and a control client that reported nothing gets black for both.
    pub fn tellColors(app: *App) !void {
        if (app.colors_known == 0) return;
        const fg = app.palette.fg;
        const bg = app.palette.bg;
        for (app.sessions.items) |s| for (s.wins.items) |win| for (win.panes.items) |pane| {
            if (pane.colors_told == app.colors_known) continue;
            pane.colors_told = app.colors_known;
            try app.send(.ignore, "refresh-client -r \"%{d}:\\033]10;rgb:{x:0>2}/{x:0>2}/{x:0>2}\\033\\\\\"", .{ pane.id, fg.r, fg.g, fg.b });
            try app.send(.ignore, "refresh-client -r \"%{d}:\\033]11;rgb:{x:0>2}/{x:0>2}/{x:0>2}\\033\\\\\"", .{ pane.id, bg.r, bg.g, bg.b });
        };
    }

    pub fn sendKeys(app: *App, pane: *const Pane, bytes: []const u8) !void {
        var cmd: Writer.Allocating = .init(app.gpa);
        defer cmd.deinit();
        // A pane left in a mode, by tmux's own output or the human's, takes the keys itself. Not
        // `if-shell`: the command it runs answers too, and arena would take that for the next reply.
        try app.send(.ignore, "copy-mode -q -t %{d}", .{pane.id});
        try cmd.writer.print("send-keys -H -t %{d}", .{pane.id});
        for (bytes) |b| try cmd.writer.print(" {x:0>2}", .{b});
        try app.send(.ignore, "{s}", .{cmd.written()});
    }
};

/// The numbered options of Claude Code's own question on `pane`'s screen, `1. Yes` and the like
/// under a marker or not, the last such list, with the line over them as the question.
fn screenAsk(pane: *const Pane, out: *App.Asked) bool {
    const rows = pane.render.row_data.items(.cells)[pane.render.viewportStart()..];
    const Span = struct { at: usize, len: usize };
    var spans: [64]Span = undefined;
    var n: usize = 0;
    var used: usize = 0;
    for (rows[rows.len -| spans.len..]) |row| {
        const start = used;
        for (row.items(.raw)) |raw| {
            if (raw.wide == .spacer_tail) continue;
            const cp: u21 = if (raw.hasText() and raw.content.codepoint.data != 0) raw.content.codepoint.data else ' ';
            const room = out.text.len - used;
            const len = std.unicode.utf8CodepointSequenceLength(cp) catch 1;
            if (len > room or used - start >= 160) break;
            used += std.unicode.utf8Encode(cp, out.text[used..]) catch 0;
        }
        const line = std.mem.trim(u8, out.text[start..used], " ");
        if (std.mem.indexOf(u8, line, "Enter to select") != null) out.boxed = true;
        spans[n] = .{ .at = @intFromPtr(line.ptr) - @intFromPtr(&out.text), .len = line.len };
        n += 1;
    }
    var found = false;
    var i: usize = 0;
    while (i < n) : (i += 1) {
        const first = optionText(out.text[spans[i].at..][0..spans[i].len], 1) orelse continue;
        var count: usize = 1;
        var options: [9][]const u8 = undefined;
        options[0] = first;
        while (i + count < n and count < 9) : (count += 1) {
            options[count] = optionText(out.text[spans[i + count].at..][0..spans[i + count].len], count + 1) orelse break;
        }
        if (count < 2) continue;
        found = true;
        out.n = count;
        out.options = options;
        var q = i;
        out.question = "";
        while (q > 0) {
            q -= 1;
            if (spans[q].len > 0) {
                out.question = out.text[spans[q].at..][0..spans[q].len];
                break;
            }
        }
        i += count - 1;
    }
    return found;
}

/// The text of option `number` of a list on a line: `2. No`, or `❯ 2. No` with the pointer.
fn optionText(line: []const u8, number: usize) ?[]const u8 {
    var rest = line;
    for ([_][]const u8{ "❯ ", "› ", "> " }) |pointer| {
        if (std.mem.startsWith(u8, rest, pointer)) rest = rest[pointer.len..];
    }
    if (rest.len < 3 or rest[0] != '0' + @as(u8, @intCast(number)) or rest[1] != '.' or rest[2] != ' ') return null;
    return std.mem.trim(u8, rest[3..], " ");
}

/// Where the list of agents Claude Code draws at the foot of its screen has a subagent: whether
/// it is the one shown, and how many rows under the list's pointer it is, null while the list has
/// no pointer.
const Listed = struct { shown: bool, below: ?i32 };

/// The row of `pane`'s list of agents for the subagent described `name`, null when it has none.
/// A row has the pointer or two spaces, `●` for the one shown or `◯`, and the agent.
fn listedSub(pane: *const Pane, name: []const u8) ?Listed {
    const screen = pane.term.screens.active;
    var buf: [1024]u8 = undefined;
    var found: ?struct { y: i32, shown: bool } = null;
    var pointer: ?i32 = null;
    var in_list = false;
    var y: i32 = pane.term.rows;
    while (y > 0) {
        y -= 1;
        const start = screen.pages.pin(.{ .active = .{ .x = 0, .y = @intCast(y) } }) orelse break;
        var end = start;
        end.x = pane.term.cols - 1;
        var row: Writer = .fixed(&buf);
        screen.dumpString(&row, .{ .tl = start, .br = end, .unwrap = false }) catch {};
        const text = std.mem.trimEnd(u8, row.buffered(), " \n");
        if (text.len == 0 and !in_list) continue;
        const pointed = std.mem.startsWith(u8, text, "❯ ");
        const marked = if (pointed) text["❯ ".len..] else if (std.mem.startsWith(u8, text, "  ")) text[2..] else break;
        const shown = std.mem.startsWith(u8, marked, "● ");
        if (!shown and !std.mem.startsWith(u8, marked, "◯ ")) break;
        in_list = true;
        if (pointed) pointer = y;
        if (rowNames(marked["● ".len..], name)) found = .{ .y = y, .shown = shown };
    }
    const at = found orelse return null;
    return .{ .shown = at.shown, .below = if (pointer) |p| at.y - p else null };
}

/// Whether a row of Claude Code's list of agents, from its agent's type on, is of the subagent
/// described `name`: the type, two spaces, the description, cut with an ellipsis where the pane
/// is narrow, and how long it has run.
pub fn rowNames(row: []const u8, name: []const u8) bool {
    const gap = std.mem.indexOf(u8, row, "  ") orelse return false;
    const rest = row[gap + 2 ..];
    if (std.mem.startsWith(u8, rest, name)) return rest.len == name.len or std.mem.startsWith(u8, rest[name.len..], "  ");
    const cut = std.mem.indexOf(u8, rest, "…") orelse return false;
    return cut > 0 and std.mem.startsWith(u8, name, rest[0..cut]);
}

/// The stages of a gate run, in the order babylon takes them.
pub const gate_stages = [_][]const u8{ "rebase", "gate", "review", "land", "install" };

/// One stage of a gate run as `babylon gate` writes it: its result word, when it started and
/// ended, and the lines indented under it with their indent.
pub const GateStage = struct { result: []const u8, start: ?[]const u8, end: ?[]const u8, body: []const u8 };

/// The last run of `babylon gate`'s text: from its final `run` line to the end.
pub fn gateLastRun(text: []const u8) []const u8 {
    const gate = text[0 .. std.mem.indexOf(u8, text, gate_live_mark) orelse text.len];
    const at = std.mem.lastIndexOf(u8, gate, "\nrun ") orelse return gate;
    return gate[at + 1 ..];
}

/// Written by the gate modal's command between `babylon gate` and `babylon detail`.
const gate_live_mark = "\n--live\n";

/// The running gate's last lines, as `babylon detail` prints them under "the gate's last lines".
pub fn gateLive(text: []const u8) []const u8 {
    const at = std.mem.indexOf(u8, text, gate_live_mark) orelse return "";
    const detail = text[at + gate_live_mark.len ..];
    const head = std.mem.indexOf(u8, detail, "the gate's last lines") orelse return "";
    const eol = std.mem.indexOfScalarPos(u8, detail, head, '\n') orelse return "";
    if (!gateGoing(gateLastRun(text))) return "";
    return std.mem.trimEnd(u8, detail[eol + 1 ..], "\n");
}

/// Whether the gate of `run` is running now: its stage has no end, or it has none yet and every
/// stage written has ended well. `babylon detail` prints the newest gate log whether or not one
/// runs, so a leftover log must not read as live.
fn gateGoing(run: []const u8) bool {
    if (run.len == 0) return false;
    if (gateStage(run, "gate")) |stage| return stage.end == null;
    var any = false;
    for (gate_stages) |name| {
        const stage = gateStage(run, name) orelse continue;
        const eql = std.mem.eql;
        if (stage.end == null or eql(u8, name, "land") or eql(u8, name, "install")) return false;
        if (eql(u8, stage.result, "failed") or eql(u8, stage.result, "error") or eql(u8, stage.result, "request_changes")) return false;
        any = true;
    }
    return any;
}

/// A line of the gate's log as the modal says it: menard's progress JSON as `unit result time`,
/// any other line as it is.
pub fn gatePlain(raw: []const u8, buf: []u8) []const u8 {
    if (!std.mem.startsWith(u8, raw, "{\"progress\"")) return raw;
    const unit = jsonField(raw, "unit") orelse return raw;
    const result = jsonField(raw, "result") orelse "";
    const secs = jsonField(raw, "elapsed_s") orelse "";
    return std.fmt.bufPrint(buf, "{s} {s}{s}{s}{s}", .{ unit, result, if (secs.len > 0) " " else "", secs, if (secs.len > 0) "s" else "" }) catch raw;
}

fn jsonField(raw: []const u8, comptime key: []const u8) ?[]const u8 {
    const at = std.mem.indexOf(u8, raw, "\"" ++ key ++ "\":") orelse return null;
    var rest = raw[at + key.len + 3 ..];
    if (rest.len > 0 and rest[0] == '"') rest = rest[1..];
    const end = std.mem.indexOfAny(u8, rest, "\",}") orelse return null;
    return rest[0..end];
}

/// What stage `name` says: its own lines, or for a gate not ended the live ones.
fn stageOutput(run: []const u8, live: []const u8, name: []const u8) []const u8 {
    const stage = gateStage(run, name);
    if (std.mem.eql(u8, name, "gate") and live.len > 0 and (stage == null or stage.?.end == null)) return live;
    return std.mem.trimEnd(u8, (stage orelse return "").body, "\n");
}

/// What the gate modal scrolls: stage `pick`'s output, or with none picked the stage running now,
/// else what `gateOutput` says.
pub fn gateShown(text: []const u8, pick: ?u8) []const u8 {
    const run = gateLastRun(text);
    const live = gateLive(text);
    if (pick) |at| return stageOutput(run, live, gate_stages[@min(at, gate_stages.len - 1)]);
    for (gate_stages) |name| {
        const stage = gateStage(run, name) orelse {
            if (std.mem.eql(u8, name, "gate") and live.len > 0) return live;
            continue;
        };
        if (stage.end == null) return stageOutput(run, live, name);
    }
    return gateOutput(run);
}

/// Whether a stage of the modal's gate run is still going, so its lines are asked for again.
pub fn gateRunning(text: []const u8) bool {
    const run = gateLastRun(text);
    if (run.len == 0) return false;
    for (gate_stages) |name| {
        const stage = gateStage(run, name) orelse {
            if (std.mem.eql(u8, name, "gate") and gateLive(text).len > 0) return true;
            continue;
        };
        if (stage.end == null) return true;
    }
    return false;
}

/// Stage `name` in `run`, `  name: result (start to end)` and the lines under it.
pub fn gateStage(run: []const u8, name: []const u8) ?GateStage {
    var at: usize = 0;
    while (at < run.len) {
        const end = std.mem.indexOfScalarPos(u8, run, at, '\n') orelse run.len;
        const line = run[at..end];
        const next = @min(end + 1, run.len);
        defer at = next;
        if (line.len <= 3 + name.len or !std.mem.startsWith(u8, line, "  ") or line[2] == ' ') continue;
        if (!std.mem.startsWith(u8, line[2..], name) or line[2 + name.len] != ':') continue;
        const rest = std.mem.trim(u8, line[3 + name.len ..], " ");
        const paren = std.mem.indexOfScalar(u8, rest, '(');
        const result = std.mem.trim(u8, rest[0 .. paren orelse rest.len], " ");
        var start: ?[]const u8 = null;
        var stop: ?[]const u8 = null;
        if (paren) |open| {
            const inside = std.mem.trimEnd(u8, rest[open + 1 ..], ") ");
            if (std.mem.indexOf(u8, inside, " to ")) |sep| {
                start = inside[0..sep];
                stop = std.mem.trim(u8, inside[sep + 4 ..], " ");
            } else start = inside;
        }
        var body_end = next;
        while (body_end < run.len and std.mem.startsWith(u8, run[body_end..], "    ")) {
            body_end = @min((std.mem.indexOfScalarPos(u8, run, body_end, '\n') orelse run.len) + 1, run.len);
        }
        return .{ .result = result, .start = start, .end = if (stop != null and stop.?.len > 0) stop else null, .body = run[next..body_end] };
    }
    return null;
}

/// What a gate run's modal scrolls: the output of the first stage that failed, else the review's
/// once it has ended.
pub fn gateOutput(run: []const u8) []const u8 {
    var review: []const u8 = "";
    for (gate_stages) |name| {
        const stage = gateStage(run, name) orelse continue;
        if (std.mem.eql(u8, stage.result, "failed") or std.mem.eql(u8, stage.result, "error")) return std.mem.trimEnd(u8, stage.body, "\n");
        if (std.mem.eql(u8, name, "review") and stage.end != null) review = std.mem.trimEnd(u8, stage.body, "\n");
    }
    return review;
}

/// The rows `output` takes in `inner` cells, each line's indent under its stage taken off.
pub fn gateOutputRows(output: []const u8, inner: usize) usize {
    var n: usize = 0;
    var lines = std.mem.splitScalar(u8, output, '\n');
    while (lines.next()) |raw| {
        var plain: [256]u8 = undefined;
        var wrapped = DetailLines.init(gatePlain(if (std.mem.startsWith(u8, raw, "    ")) raw[4..] else raw, &plain), inner);
        var any = false;
        while (wrapped.next()) |_| {
            any = true;
            n += 1;
        }
        if (!any) n += 1;
    }
    return n;
}

/// How long ago `secs` seconds is, as a wait reads: `45s`, `12m`, `3h`, `2d`.
pub fn waited(buf: []u8, secs: i64) []const u8 {
    const s = @max(0, secs);
    return (if (s < 60) std.fmt.bufPrint(buf, "{d}s", .{s}) else if (s < 3600) std.fmt.bufPrint(buf, "{d}m", .{@divFloor(s, 60)}) else if (s < 86400) std.fmt.bufPrint(buf, "{d}h", .{@divFloor(s, 3600)}) else std.fmt.bufPrint(buf, "{d}d", .{@divFloor(s, 86400)})) catch "";
}

/// The detail box's width, and the text's within its border: what the room leaves Plan its
/// least, or the whole room where there is not enough for both.
pub fn detailWidth(view_w: u16) struct { box: u16, inner: u16 } {
    const box = @min(if (view_w < App.column_beside_plan) view_w -| 4 else view_w - App.plan_min, 100);
    return .{ .box = box, .inner = box -| 4 };
}

/// A card's title on two rows of `width`: the first cut at its last space that fits, the second
/// the rest, for the drawing to cut.
pub fn titleLines(title: []const u8, width: usize) [2][]const u8 {
    const broken = text_mod.breakLine(title, width);
    return .{ broken.line, broken.rest };
}

/// A title wrapped to `width` characters a line at a time, cut at spaces where it can.
pub const TitleLines = struct {
    rest: []const u8,
    width: usize,

    pub fn init(title: []const u8, width: usize) TitleLines {
        return .{ .rest = title, .width = @max(1, width) };
    }

    pub fn next(it: *TitleLines) ?[]const u8 {
        if (it.rest.len == 0) return null;
        const lines = titleLines(it.rest, it.width);
        if (lines[0].len == 0) return null;
        it.rest = lines[1];
        return lines[0];
    }
};

/// A card's detail as the box shows it: each of its lines broken to `inner` cells at words and
/// run on under one another, under the text of a numbered or bulleted one, the space at a break
/// dropped. A line returned lasts until the next.
pub const DetailLines = struct {
    lines: std.mem.SplitIterator(u8, .scalar),
    rest: ?[]const u8 = null,
    inner: usize,
    /// Of the line last returned: set when it runs on from the one before, to the spaces the wrap
    /// took out between them.
    dropped: ?usize = null,
    gap: usize = 0,
    indent: usize = 0,
    buf: [256]u8 = undefined,

    pub fn init(text: []const u8, inner: usize) DetailLines {
        return .{ .lines = std.mem.splitScalar(u8, std.mem.trimEnd(u8, text, "\n"), '\n'), .inner = inner };
    }

    pub fn next(it: *DetailLines) ?[]const u8 {
        it.dropped = if (it.rest != null) it.gap else null;
        var margin: usize = 0;
        const text = if (it.rest) |rest| blk: {
            margin = it.indent;
            break :blk rest;
        } else blk: {
            const line = it.lines.next() orelse return null;
            const hung = text_mod.hang(line);
            it.indent = if (hung * 2 < it.inner) hung else 0;
            break :blk line;
        };
        const broken = text_mod.breakLine(text, it.inner -| margin);
        it.gap = broken.gap;
        it.rest = if (broken.rest.len > 0) broken.rest else null;
        if (margin == 0 or margin + broken.line.len > it.buf.len) return broken.line;
        @memset(it.buf[0..margin], ' ');
        @memcpy(it.buf[margin..][0..broken.line.len], broken.line);
        return it.buf[0 .. margin + broken.line.len];
    }
};

/// The cells `text` takes, a character a cell.
pub fn cellCount(text: []const u8) usize {
    return std.unicode.utf8CountCodepoints(text) catch text.len;
}

/// The number of the ticket a branch named `t<number>-...` works, null for any other branch.
pub fn branchTicket(branch: []const u8) ?[]const u8 {
    if (branch.len < 2 or branch[0] != 't') return null;
    var n: usize = 1;
    while (n < branch.len and std.ascii.isDigit(branch[n])) n += 1;
    if (n == 1 or (n < branch.len and branch[n] != '-')) return null;
    return branch[1..n];
}

/// The last `n` lines of `text`, each cut to 100 characters, in `buf`.
pub fn lastLines(text: []const u8, n: usize, buf: []u8) []const u8 {
    const body = std.mem.trimEnd(u8, text, " \r\n");
    var from: usize = 0;
    var seen: usize = 0;
    var i = body.len;
    while (i > 0) : (i -= 1) if (body[i - 1] == '\n') {
        seen += 1;
        if (seen == n) {
            from = i;
            break;
        }
    };
    var w: Writer = .fixed(buf);
    var lines = std.mem.splitScalar(u8, body[from..], '\n');
    var first = true;
    while (lines.next()) |line| {
        if (!first) w.writeByte('\n') catch break;
        first = false;
        w.writeAll(@import("text.zig").clip(std.mem.trimEnd(u8, line, "\r"), 100)) catch break;
    }
    return w.buffered();
}

/// `arg` as one argument of a tmux command: in double quotes, with `\`, `"` and `$` escaped and
/// `#` doubled, which tmux would read as a format.
pub fn tmuxQuote(w: *Writer, arg: []const u8) !void {
    try w.writeByte('"');
    for (arg) |c| switch (c) {
        '#' => try w.writeAll("##"),
        '\\', '"', '$' => try w.print("\\{c}", .{c}),
        else => try w.writeByte(c),
    };
    try w.writeByte('"');
}

/// `arg` as one word to the shell, whatever is in it.
pub fn shellQuote(w: *Writer, arg: []const u8) !void {
    try w.writeByte('\'');
    for (arg) |c| if (c == '\'') try w.writeAll("'\\''") else try w.writeByte(c);
    try w.writeByte('\'');
}

/// A card babylon would let a Claude claim, or start one on: to do, held by no one, waiting on
/// nothing, and no epic. babylon says why when it refuses what this lets through.
pub fn givable(card: *const tickets.Card) bool {
    return card.holder() == null and card.status == .todo and card.blocked_by.len == 0 and !std.mem.eql(u8, card.kind, "epic");
}

/// A repo's name safe in a tmux command unquoted, as directory names are.
pub fn plainName(name: []const u8) bool {
    return tickets.Board.safeRepo(name);
}
