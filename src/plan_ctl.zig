//! arena's plan screen, the board's arrival, and the plan's own controls: the settings card, a draft's steps and the goal modal.
const std = @import("std");
const keys = @import("keys.zig");
const menu = @import("menu.zig");
const tickets = @import("board.zig");
const feed = @import("feed.zig");
const sheets = @import("plan.zig");
const model = @import("model.zig");
const Window = model.Window;
const draw_plan = @import("draw_plan.zig");
const win_repos = @import("win_repos.zig");
const win_settings = @import("win_settings.zig");
const win_driving = @import("win_driving.zig");
const win_goals = @import("win_goals.zig");
const win_into = @import("win_into.zig");
const win_board = @import("win_board.zig");
const win_move = @import("win_move.zig");
const win_plan = @import("win_plan.zig");
const win_next = @import("win_next.zig");
const win_now = @import("win_now.zig");
const win_scope = @import("win_scope.zig");
const win_unplanned = @import("win_unplanned.zig");
const win_backlog = @import("win_backlog.zig");
const app_mod = @import("app.zig");
const modal_ctl = @import("modal_ctl.zig");
const App = app_mod.App;
const Writer = std.Io.Writer;
const Opener = App.Opener;
const CardAction = App.CardAction;
const GoalButton = App.GoalButton;
const ModalRect = App.ModalRect;
const doing_tab = App.doing_tab;
const planning_tab = App.planning_tab;
const plan_title = App.plan_title;
const orch_link = App.orch_link;
const first_line = App.first_line;
const keybar = @import("keybar.zig");
const max_repos = app_mod.max_repos;
const anyKey = app_mod.anyKey;
const movedPick = app_mod.movedPick;
const isBack = app_mod.isBack;
const isDown = app_mod.isDown;
const isUp = app_mod.isUp;
const branchTicket = app_mod.branchTicket;
const captured = app_mod.captured;
const cellCount = app_mod.cellCount;
const plainName = app_mod.plainName;
const draft_max = App.draft_max;
const draft_asks_max = App.draft_asks_max;
const auto_confirm_ms = app_mod.auto_confirm_ms;

/// Says in the foot why the board on screen is not babylon's newest: its file `what`, with
/// the board and the view as they were. Said once until a board is read again.
pub fn boardKept(app: *App, what: []const u8, err: anyerror) !void {
    if (app.board_kept) return;
    var said: [128]u8 = undefined;
    const line = if (err == error.BoardNewer) newer_said ++ " · showing the last good one" else try std.fmt.bufPrint(&said, "babylon's board {s}: {s} · showing the last good one", .{ what, @errorName(err) });
    app.clearReportSaid();
    app.report_said = try app.gpa.dupe(u8, line);
    app.report_failed = true;
    app.report_until = 0;
    app.board_kept = true;
    app.dirty = true;
}

pub const newer_said = "babylon's board is newer than this arena";

/// The foot's say of a kept board goes, and only that say: a notice said since stays.
pub fn boardBack(app: *App) void {
    if (!app.board_kept) return;
    app.board_kept = false;
    if (app.report_said) |said| if (std.mem.startsWith(u8, said, "babylon's board ")) app.clearReportSaid();
}

/// The name of pick `at` of `b` kept. All on a board with projects forgets it; all on one
/// without them, which a pick of its project left there, keeps it.
fn keepScope(app: *App, b: *const tickets.Board, at: usize) void {
    const count = if (b.projects().len > 0) b.projects().len else b.names.len;
    if (at == 0 or at > count) {
        if (b.projects().len > 0) app.scope_kept_len = 0;
        return;
    }
    const name = scopeNameIn(b, at);
    const n = @min(name.len, app.scope_kept.len);
    @memcpy(app.scope_kept[0..n], name[0..n]);
    app.scope_kept_len = n;
}

/// The kept pick's place in `b`'s picker; 0 for all. A board with projects that lists it no
/// longer forgets it.
fn scopeAgain(app: *App, b: *const tickets.Board) usize {
    if (app.scope_kept_len == 0) return 0;
    const at = scopeFind(b, app.scope_kept[0..app.scope_kept_len]);
    if (at == 0 and b.projects().len > 0) app.scope_kept_len = 0;
    return at;
}

/// The board file's text as read now: the board it holds takes the place of the one before;
/// there is none when there is no file, and one that does not parse leaves a board there was.
pub fn setBoard(app: *App, text: ?[]const u8) !void {
    var failed: ?anyerror = null;
    var fresh: ?tickets.Board = if (text) |t| tickets.Board.parse(app.gpa, t) catch |err| no: {
        failed = err;
        break :no null;
    } else null;
    if (failed) |err| if (app.board != null) return boardKept(app, "didn't parse", err);
    if (fresh) |*nb| if (app.board) |*ob| if (nb.projects().len == 0 and ob.projects().len > 0 and planProject(app) != null) {
        nb.deinit();
        return boardKept(app, "lists no projects", error.NoProjects);
    };
    boardBack(app);
    var old = app.board;
    if (old) |*ob| if (app.home) |view| keepScope(app, ob, view.plan_repo);
    var id_buf: [128]u8 = undefined;
    const picked_need = app.pickedNeedId(&id_buf);
    app.board_error = failed;
    app.board = fresh;
    if (app.home) |*view| view.plan_repo = if (app.board) |*nb| scopeAgain(app, nb) else 0;
    if (old) |*b| b.deinit();
    // home stays, to say why there is no board, with nothing open over the one that was
    if (app.board == null) if (app.home) |view| {
        app.home = .{ .back = view.back };
    };
    try syncWaiting(app);
    if (picked_need) |id| app.pickNeed(id);
    try app.frameSync();
    // the feed's height may change, and the orchestrator's window with it
    app.want_list = true;
    // the pick stays at its place: the item after one that left takes its place, or the last
    var shown: feed.Feed = undefined;
    if (app.home != null and app.feedOf(&shown) and shown.itemCount() > 0) {
        app.home.?.pick = @min(app.home.?.pick, shown.itemCount() - 1);
    }
    // a refusal goes with its item
    var i: usize = 0;
    while (i < app.refusals.items.len) {
        const r = app.refusals.items[i];
        const needs = if (app.board) |*b| b.needsYou() else &.{};
        const present = if (std.mem.startsWith(u8, r.id, "card:")) app.cardNoteHolds(r) else for (needs) |need| {
            if (std.mem.eql(u8, need.id, r.id)) break true;
        } else false;
        if (present) {
            i += 1;
            continue;
        }
        app.gpa.free(r.id);
        app.gpa.free(r.text);
        _ = app.refusals.orderedRemove(i);
    }
    app.dirty = true;
}

/// Needs you's items for the Claudes waiting in their panes and for a ticket babylon calls
/// stalled, put after babylon's: babylon does not know of the first. Each leaves with the state.
pub fn syncWaiting(app: *App) !void {
    const b = if (app.board) |*b| b else return;
    var items: std.ArrayList(tickets.Need) = .empty;
    defer items.deinit(app.gpa);
    var texts: Writer.Allocating = .init(app.gpa);
    defer texts.deinit();
    var ends: std.ArrayList(usize) = .empty;
    defer ends.deinit(app.gpa);
    for (app.sessions.items) |s| for (s.wins.items) |win| {
        if (win.claude != .waiting) continue;
        const ticket = if (branchTicket(win.text(.branch))) |digits| std.fmt.parseInt(u32, digits, 10) catch null else null;
        const on = win.text(.doing);
        if (ticket == null) try texts.writer.print("{s}:{d} ", .{ s.name, win.index });
        try texts.writer.writeAll("waits in its pane");
        if (on.len > 0) try texts.writer.print(": {s}", .{on});
        try ends.append(app.gpa, texts.written().len);
        try items.append(app.gpa, .{
            .id = try std.fmt.allocPrint(app.gpa, "pane:{d}", .{win.id}),
            .kind = "pane",
            .ticket = ticket,
            .repo = if (ticket) |t| if (app.ticketCard(t)) |card| card.repo orelse "" else "" else "",
            .text = "",
        });
    };
    if (b.plan()) |given| for (given.now) |row| {
        const idle_back = if (win_board.sentBack(app, row)) |back| back.idle and back.waits == null and !row.paused else false;
        if (row.stalled == null and !idle_back) continue;
        const said = for (b.needsYou()) |need| {
            if (need.ticket == row.ticket and std.mem.eql(u8, need.kind, "stopped")) break true;
        } else for (items.items) |item| {
            if (item.ticket == row.ticket) break true;
        } else false;
        if (said) continue;
        try texts.writer.writeAll(if (row.stalled != null) "stuck: its Claude has stopped" else "sent back: its Claude is idle");
        try ends.append(app.gpa, texts.written().len);
        try items.append(app.gpa, .{
            .id = try std.fmt.allocPrint(app.gpa, "stuck:{d}", .{row.ticket}),
            .kind = "stuck",
            .ticket = row.ticket,
            .repo = row.repo orelse "",
            .text = "",
            .since = row.since,
            .actions = @constCast(&[_]tickets.Action{.{ .key = "⏎", .label = "open pane" }}),
        });
    };
    defer for (items.items) |item| app.gpa.free(item.id);
    var from: usize = 0;
    for (items.items, ends.items) |*item, end| {
        item.text = texts.written()[from..end];
        from = end;
    }
    try b.setOwn(app.gpa, items.items);
}

/// Home's plan opened with the pick on ticket `id`: what `arena plan <id>` asks for. The find
/// line and the repo filter are cleared, and a window folded over the ticket is opened. A
/// ticket the plan shows in no window opens its detail instead; with no plan, home says why.
pub fn showPlan(app: *App, id: u32) !void {
    try openPlan(app, null, id);
}

/// The plan opened narrowed to the project called `name`; all when the board has none by it.
pub fn showProject(app: *App, name: []const u8) !void {
    try openPlan(app, null, null);
    const view = &(app.home orelse return);
    const b = if (app.board) |*b| b else return;
    for (b.projects(), 0..) |project, i| if (std.mem.eql(u8, project.name, name)) {
        view.plan_repo = i + 1;
        view.plan_pick = 0;
    };
}

/// Home's Planning screen, what `arena planning [<id>]` asks for: opened as `showPlan` opens
/// the plan, with the pick on ticket `id` when given.
pub fn showPlanning(app: *App, id: ?u32) !void {
    try openPlan(app, .planning, id);
}

fn openPlan(app: *App, screen: ?sheets.Screen, id: ?u32) !void {
    if (!hasPlan(app)) return app.goHome();
    app.menu = null;
    app.prompt = null;
    app.overview = null;
    app.orchestrating = false;
    app.normal = false;
    app.dirty = true;
    app.find_len = 0;
    if (app.home == null) app.home = .{};
    const view = &app.home.?;
    view.help = false;
    view.detail = null;
    view.giving = null;
    view.whole = null;
    view.plan_repo = 0;
    view.alone = false;
    view.focus = .plan;
    if (screen) |s| showScreen(app, s);
    if (id) |n| if (!try pickPlanTicket(app, n)) {
        _ = try app.openDetail(n);
    };
    app.reflow();
    try app.toSide();
}

/// The plan's pick put on ticket `id`, the window it is in opened first when it is folded, and
/// its repo's chip in not planned as a click on it leaves it.
/// False when no window of the plan holds it.
pub fn pickPlanTicket(app: *App, id: u32) !bool {
    const here = app.home.?.screen;
    if (try pickOnScreen(app, id)) return true;
    showScreen(app, if (here == .doing) .planning else .doing);
    if (try pickOnScreen(app, id)) return true;
    showScreen(app, here);
    return false;
}

fn pickOnScreen(app: *App, id: u32) !bool {
    const view = &app.home.?;
    var sheet: sheets.Sheet = undefined;
    if (!planSheet(app, &sheet)) return false;
    if (planPickOf(&sheet, id)) |pick| {
        view.plan_pick = pick;
        return true;
    }
    const repo = (app.cardById(id) orelse return false).repo orelse return false;
    if (!app.folded(repo)) return false;
    try app.toggleRepoFold(repo);
    if (planSheet(app, &sheet)) if (planPickOf(&sheet, id)) |pick| {
        view.plan_pick = pick;
        try app.saveFolds();
        return true;
    };
    try app.toggleRepoFold(repo);
    return false;
}

fn planPickOf(sheet: *const sheets.Sheet, id: u32) ?usize {
    for (sheet.rows[0..sheet.n]) |row| if (row.ticket == id) if (row.pick) |pick| return pick;
    return null;
}

/// Whether babylon's file carries a plan.
pub fn hasPlan(app: *const App) bool {
    return if (app.board) |*b| b.plan() != null else false;
}

/// Whether home draws the plan, in the board's place.
pub fn planShown(app: *const App) bool {
    return app.home != null and hasPlan(app);
}

/// The plan laid out in rows for the board's width, less the cell the pick bar takes; false
/// when it is not shown.
pub fn planSheet(app: *const App, sheet: *sheets.Sheet) bool {
    if (!planShown(app)) return false;
    const b = &app.board.?;
    const view = app.home.?;
    var repos: [max_repos][]const u8 = undefined;
    sheet.build(b.plan().?, b, app.boardW() -| 1, app.epoch, view.unfolded, app.oneColumn(), app.workbench(), planSee(app, &repos));
    narrowPlan(app, sheet);
    if (app.workbench()) {
        sheet.withOpen(Opener{ .app = app });
    }
    return true;
}

/// What not planned shows: the repos folded, held in `out`, and the backlog's chip open or not.
pub fn planSee(app: *const App, out: *[max_repos][]const u8) sheets.See {
    for (0..app.fold_n) |i| out[i] = app.folds[i][0..app.fold_lens[i]];
    const screen: sheets.Screen = if (app.home) |view| view.screen else .doing;
    return .{ .screen = screen, .repos_shut = out[0..app.fold_n], .goals_shut = app.goals_shut[0..app.goals_shut_n], .stacks_shut = app.stacks_shut[0..app.stacks_shut_n], .landed_gone = app.landed_gone[0..app.landed_gone_n], .groups_shut = app.groups_shut, .next_all = app.next_all, .chains_open = app.chains_open[0..app.chains_open_n], .room = if (app.workbench() and !app.oneColumn()) planSlot(app, .board).h -| 2 else 0 };
}

/// No goal's chips where they are drawn and clicked, on the screen.
pub fn chipsOf(app: *const App, out: []sheets.Chip) []sheets.Chip {
    const b = if (app.board) |*b| b else return out[0..0];
    const given = b.plan() orelse return out[0..0];
    const rect = planRect(app, .no_goal);
    return sheets.chipsAt(given, rect.x + 3, rect.w -| 6, out);
}

/// The plan shown as `to`: each screen keeps its own pick, and a box in the middle column,
/// which belongs to what was picked, closes.
pub fn showScreen(app: *App, to: sheets.Screen) void {
    const view = &app.home.?;
    app.dirty = true;
    if (view.screen == to) return;
    view.screen = to;
    std.mem.swap(usize, &view.plan_pick, &view.other_pick);
    view.detail = null;
    view.giving = null;
    view.into = null;
    view.whole = null;
    if (to == .doing) app.enterBoard();
}

/// `sheet` narrowed to the plan's repos and to what the find line holds.
pub fn narrowPlan(app: *const App, sheet: *sheets.Sheet) void {
    const b = &app.board.?;
    sheet.narrowTo(b.plan().?, b, planScope(app), app.findText());
}

/// The repos the plan is narrowed to: a project's, or the one repo; none for all.
pub fn planScope(app: *const App) []const []const u8 {
    const view = app.home orelse return &.{};
    const b = if (app.board) |*b| b else return &.{};
    if (view.plan_repo == 0) return &.{};
    if (planProject(app)) |i| return b.projects()[i].repos;
    return if (view.plan_repo <= b.names.len) b.names[view.plan_repo - 1 ..][0..1] else &.{};
}

/// The project the plan is narrowed to, by its place in the board's; null for all.
pub fn planProject(app: *const App) ?usize {
    const view = app.home orelse return null;
    const b = if (app.board) |*b| b else return null;
    return if (view.plan_repo >= 1 and view.plan_repo <= b.projects().len) view.plan_repo - 1 else null;
}

/// The repo the plan is narrowed to: the one repo picked, or the picked project's home repo
/// (its only one, or the one its home directory names, else its first); null for all.
pub fn planRepo(app: *const App) ?[]const u8 {
    const view = app.home orelse return null;
    const b = if (app.board) |*b| b else return null;
    if (planProject(app)) |i| return homeRepo(b.projects()[i]);
    if (b.projects().len > 0) return null;
    return if (view.plan_repo >= 1 and view.plan_repo <= b.names.len) b.names[view.plan_repo - 1] else null;
}

/// `project`'s home repo: its only one, or the one its home directory names, else its first.
pub fn homeRepo(project: tickets.Project) ?[]const u8 {
    if (project.repos.len == 0) return null;
    if (project.home) |home| {
        const dir = std.fs.path.basename(home);
        for (project.repos) |repo| if (std.mem.eql(u8, repo, dir)) return repo;
    }
    return project.repos[0];
}

/// How many things the head's picker has after `all`: the projects, else the repos.
pub fn scopeCount(app: *const App) usize {
    const b = if (app.board) |*b| b else return 0;
    return if (b.projects().len > 0) b.projects().len else b.names.len;
}

/// The head's picker label `i`: `all`, then each project, else `every` and each repo.
pub fn scopeLabel(app: *const App, i: usize) []const u8 {
    return scopeNameIn(&app.board.?, i);
}

fn scopeNameIn(b: *const tickets.Board, i: usize) []const u8 {
    if (b.projects().len == 0) return if (i == 0) "every" else b.names[i - 1];
    return if (i == 0) "all" else b.projects()[i - 1].name;
}

/// The place in `b`'s picker of what `name` says, which `scopeNameIn` gave in the board before.
fn scopeFind(b: *const tickets.Board, name: []const u8) usize {
    const count = if (b.projects().len > 0) b.projects().len else b.names.len;
    for (1..count + 1) |i| if (std.mem.eql(u8, scopeNameIn(b, i), name)) return i;
    return 0;
}

/// The card the keys and buttons act on: the plan's picked row's ticket.
pub fn pickedCard(app: *const App) ?*const tickets.Card {
    const view = app.home orelse return null;
    var sheet: sheets.Sheet = undefined;
    if (!planSheet(app, &sheet)) return null;
    const row = sheet.picked(view.plan_pick) orelse return null;
    if (row.kind != .now and row.kind != .next and row.kind != .landed and row.kind != .todo and row.kind != .backlog) return null;
    return app.cardById(row.ticket orelse return null);
}

/// Whether `item` is in the pipeline: landing, reviewing, verifying or queued.
fn isPipeline(item: tickets.NowItem) bool {
    return std.mem.eql(u8, item.state, "landing");
}

/// Whether `row` opens in place when it is picked: the rows that are one ticket.
pub fn opensInPlace(row: *const sheets.Row) bool {
    return row.ticket != null and (row.kind == .need or row.kind == .now or row.kind == .next or row.kind == .todo or row.kind == .backlog);
}

/// The plan's windows are laid out on this: the cells under the head's rule to the last row.
pub fn planArea(app: *const App) sheets.Rect {
    return .{ .x = 1, .y = 2, .w = app.boardW() -| 2, .h = (app.view_h -| @intFromBool(app.oneColumn())) -| 2 };
}

/// The rows each window holds, as the one column sizes its windows by: what a pick adds to
/// next's or a card's rows is left out, so picking moves nothing. Outside one column only
/// Projects' count is set.
fn planRows(app: *const App) sheets.Rows {
    var rows = sheets.Rows.initFill(0);
    const b = &app.board.?;
    const projects = b.projects().len;
    rows.band = if (projects == 0) sheets.bandHeight(b.plan().?, b) else 0;
    if (!app.oneColumn()) {
        rows.set(.driving, projects);
        return rows;
    }
    var sheet: sheets.Sheet = undefined;
    var repos: [max_repos][]const u8 = undefined;
    sheet.build(b.plan().?, b, app.boardW() -| 1, app.epoch, app.home.?.unfolded, true, app.workbench(), planSee(app, &repos));
    narrowPlan(app, &sheet);
    for (std.enums.values(sheets.Window)) |win| rows.set(win, sheet.span(win).len);
    rows.set(.driving, projects);
    return rows;
}

/// Where `win` is on the screen: its top border, body and bottom border.
pub fn planSlot(app: *const App, win: sheets.Window) sheets.Rect {
    const area = planArea(app);
    const at = sheets.slot(win, if (app.home) |view| view.screen else .doing, area.w, area.h, app.oneColumn(), planRows(app));
    return .{ .x = area.x + at.x, .y = area.y + at.y, .w = at.w, .h = at.h };
}

/// The window shown whole, over the plan: inset from its area.
pub fn planWhole(app: *const App) sheets.Rect {
    const area = planArea(app);
    return .{ .x = area.x + 2, .y = area.y + 1, .w = area.w -| 4, .h = area.h -| 2 };
}

/// The rect `win` is drawn in: its slot, or the modal when it is shown whole.
pub fn planRect(app: *const App, win: sheets.Window) sheets.Rect {
    const view = app.home orelse return planSlot(app, win);
    return if (view.whole == win) planWhole(app) else planSlot(app, win);
}

/// Where the `+ new` button is on not planned's title bar, none where the window is too
/// narrow to hold it beside its title.
pub fn newHead(app: *const App) ?struct { x: u16, y: u16, w: u16 } {
    const rect = planSlot(app, .no_goal);
    if (rect.w < 36) return null;
    return .{ .x = rect.x + rect.w -| 13, .y = rect.y, .w = 7 };
}

/// Where the `+ goal` button is on the goals window's title bar.
pub fn goalHead(app: *const App) struct { x: u16, y: u16, w: u16 } {
    const rect = planSlot(app, .goals);
    return .{ .x = rect.x + rect.w -| 13, .y = rect.y, .w = 8 };
}

/// The first row of `win` drawn in a body of `body` rows: the picked row kept in view when
/// it is the window's, else the window's first.
pub fn planWindowTop(app: *const App, sheet: *const sheets.Sheet, win: sheets.Window, body: usize) usize {
    const pin = planPinned(win);
    const view = app.home orelse return pin;
    const span = sheet.span(win);
    // the board opens with its `now` line two rows from its top
    const base = if (win == .board) (sheet.nowLine(win) orelse 0) -| 2 else pin;
    const at = sheet.rowOf(view.plan_pick) orelse return base;
    if (sheet.rows[at].win != win) return base;
    if (at - span.start < pin) return pin;
    var below: usize = 0;
    while (at + 1 + below < sheet.n and (sheet.rows[at + 1 + below].kind == .detail or sheet.rows[at + 1 + below].kind == .buttons)) below += 1;
    if (win == .board) {
        const line = at - span.start;
        return @min(@max(base, (line + 1 + below) -| body), line);
    }
    return pin + sheets.windowTop(at - span.start - pin, span.len -| pin, body -| pin, below);
}

/// The rows a window keeps on its first lines whatever it scrolls to: not planned's chips.
pub fn planPinned(win: sheets.Window) usize {
    return if (win == .no_goal) 1 else 0;
}

/// The sheet's row under (`x`, `y`).
pub fn planRowAt(app: *const App, sheet: *const sheets.Sheet, x: u16, y: u16) ?usize {
    if (!app.workbench()) {
        const at = planTop(app, sheet) + (y -| 2);
        return if (at < sheet.n) at else null;
    }
    const hit = win_plan.planHit(app, sheet, x, y) orelse return null;
    return hit.row;
}

fn openWhole(app: *App, win: sheets.Window) void {
    const view = &app.home.?;
    view.whole = win;
    app.dirty = true;
    var sheet: sheets.Sheet = undefined;
    if (!planSheet(app, &sheet)) return;
    const range = sheet.pickRange(win) orelse return;
    view.plan_pick = std.math.clamp(view.plan_pick, range.first, range.first + range.n - 1);
}

fn closeWhole(app: *App) void {
    const view = &app.home.?;
    view.whole = null;
    app.dirty = true;
}

/// The first of the plan's rows that is drawn: the row picked kept in view, two rows more
/// below it.
pub fn planTop(app: *const App, sheet: *const sheets.Sheet) usize {
    const view = app.home orelse return 0;
    const at = sheet.rowOf(view.plan_pick) orelse return 0;
    return (at + 3) -| (app.view_h -| 2 -| @intFromBool(app.oneColumn()));
}

/// Where the head draws and clicks the name of `screen`.
pub fn screenTab(screen: sheets.Screen) struct { x: u16, w: u16 } {
    const doing_x: u16 = @intCast(cellCount(" ◆ "));
    return switch (screen) {
        .doing => .{ .x = doing_x, .w = @intCast(cellCount(doing_tab)) },
        .planning => .{ .x = doing_x + @as(u16, @intCast(cellCount(doing_tab))) + 1, .w = @intCast(cellCount(planning_tab)) },
    };
}

/// Where the head's `o orchestrator` is drawn and clicked, at half a screen.
pub fn orchLink(_: *const App) struct { x: u16, w: u16 } {
    return .{ .x = @as(u16, @intCast(cellCount(plan_title))) + 2, .w = @intCast(cellCount(orch_link)) };
}

/// A key on the plan, while it has the keys: `j` `k` pick through every row; Enter goes, and
/// space or `t` opens the ticket; `B` is the board. What the board's keys do to a card is not
/// the plan's, the card under them being out of sight.
pub fn planKey(app: *App, key: []const u8) !void {
    const view = &app.home.?;
    const is = anyKey;
    if (is(key, &.{"u"}) and try undoNext(app)) return;
    if (!is(key, &.{ "J", "K" })) app.next_undo = null;
    var sheet: sheets.Sheet = undefined;
    if (!planSheet(app, &sheet)) return;
    // shown whole, the pick stays among its window's rows
    const range = if (view.whole) |win| sheet.pickRange(win) else null;
    const first = if (range) |r| r.first else 0;
    const last = if (range) |r| r.first + r.n - 1 else sheet.picks -| 1;
    view.plan_pick = std.math.clamp(view.plan_pick, first, last);
    const from_board = if (sheet.picked(view.plan_pick)) |row| row.win == .board else false;
    if (isDown(key)) {
        view.plan_pick = @min(view.plan_pick + 1, last);
        const into = if (sheet.picked(view.plan_pick)) |row| row.win == .board else false;
        if (into and !from_board and view.whole == null) view.plan_pick = sheet.boardEntry() orelse view.plan_pick;
    }
    if (isUp(key)) view.plan_pick = @max(view.plan_pick -| 1, first);
    if (isDown(key) or isUp(key)) try app.toSide();
    if (is(key, &.{"?"})) view.help = true;
    if (view.whole == null and is(key, &.{ "\t", "\x1b[Z" })) return showScreen(app, if (view.screen == .doing) .planning else .doing);
    if (view.whole != null and isBack(key)) return closeWhole(app);
    if (view.whole != null and !is(key, &.{ "J", "K", "x", "e", "\r", " ", "t", "o", "p", ">", "<", "G", "w", "W", "H" })) return;
    if (app.workbench()) if (sheet.picked(view.plan_pick)) |row| {
        if (row.kind == .need and !win_move.isDrive(app.board.?.needsYou()[row.item]) and !is(key, &.{ "j", "k", "h", "l", "f", "/", "r", "?", "q", "\x1b", "`", "g", "u", ",", "]", "[", " ", "o", "O", "\x1b[A", "\x1b[B", "\x1b[C", "\x1b[D" }) and try win_move.answer(app, row, key)) return;
        if (row.kind == .chips and try win_unplanned.chipKey(app, key)) return;
        if (is(key, &.{"f"})) return openWhole(app, row.win);
    };
    if (is(key, &.{"+"})) {
        if (view.screen != .planning) return;
        if (sheet.picked(view.plan_pick)) |row| {
            if (win_goals.epicOf(app, row)) |epic| return newTicketIn(app, epic);
            if (row.win == .no_goal and app.workbench()) return newTicket(app);
        }
        return openGoal(app);
    }
    if (is(key, &.{ "a", "p" })) if (sheet.picked(view.plan_pick)) |row| if (row.kind == .project) return toggleProject(app, row.item, is(key, &.{"a"}));
    if (is(key, &.{"a"}) and view.screen == .planning) if (sheet.picked(view.plan_pick)) |row| {
        if (row.kind == .goal_ticket or row.kind == .todo or row.kind == .next) if (row.ticket) |id| return win_into.open(app, id);
    };
    if (app.workbench() and view.whole == null) {
        if (is(key, &.{"/"})) return app.openFind();
        if (is(key, &.{"\x1b"}) and app.find_len > 0) return app.clearFind();
        if (is(key, &.{"r"})) return win_scope.open(app);
        if (is(key, &.{ "l", "\x1b[C", "\x1bOC" })) if (win_plan.planBeside(app, &sheet, true)) |to| {
            view.plan_pick = to;
            return;
        };
        if (is(key, &.{ "h", "\x1b[D", "\x1bOD" })) {
            if (win_plan.planBeside(app, &sheet, false)) |to| view.plan_pick = to;
            return;
        }
    }
    if (is(key, &.{"d"}) and view.screen == .planning) if (sheet.picked(view.plan_pick)) |row| {
        if (row.kind == .goal) return win_driving.drive(app, row.ticket.?);
    };
    if (is(key, &.{"z"})) if (sheet.picked(view.plan_pick)) |row| {
        if (row.kind == .stack) return win_board.fold(app, row.ticket.?);
        if (row.kind == .goal or row.kind == .goal_ticket) return win_goals.fold(app, if (row.kind == .goal) row.ticket.? else app.board.?.plan().?.goals[row.item].epic);
    };
    if (is(key, &.{ "J", "K", "x", "e" })) {
        const row = sheet.picked(view.plan_pick) orelse return;
        if (row.kind == .next and view.screen == .doing and !is(key, &.{"e"})) return;
        if (row.kind == .idea) return win_backlog.ideaKey(app, row, key);
        if (row.kind == .todo and is(key, &.{ "J", "K" })) return win_unplanned.moveTodo(app, &sheet, row, is(key, &.{"J"}));
        if (row.kind == .backlog and is(key, &.{"x"})) return win_backlog.openClose(app, row.ticket orelse return);
        if (row.kind != .next) {
            if (is(key, &.{"e"})) try modal_ctl.act(app, .edit);
            return;
        }
        const b = &app.board.?;
        for (b.next(), 0..) |item, at| {
            if (item.ticket != row.ticket.?) continue;
            if (is(key, &.{"e"})) _ = app.openWhy(item.ticket, item.why) else _ = try win_next.nextKey(app, at, &view.plan_pick, key);
            break;
        }
        return;
    }
    if (is(key, &.{"W"})) if (pickedCard(app)) |card| {
        if (card.status == .todo) return toNext(app, card.id, true);
    };
    const keyed = [_]struct { []const u8, CardAction }{
        .{ "p", .priority }, .{ ">", .close },   .{ "<", .reopen },  .{ "t", .to_todo },
        .{ "G", .give },     .{ "w", .to_next }, .{ "H", .handoff },
    };
    for (keyed) |pair| if (std.mem.eql(u8, key, pair[0])) return modal_ctl.act(app, pair[1]);
    if (is(key, &.{ "\r", " " })) {
        const row = sheet.picked(view.plan_pick) orelse return;
        if (row.kind == .need) return win_move.open(app, row);
        return planAct(app, row, key);
    }
    if (isBack(key)) return app.closeBoard();
    if (is(key, &.{"`"})) return app.foldSide();
    if (is(key, &.{"g"})) {
        if (sheet.picked(view.plan_pick)) |row| if (row.kind == .now and isPipeline(app.board.?.plan().?.now[row.item])) {
            return app.openGate(row.ticket.?);
        };
        return app.gateModal();
    }
    if (is(key, &.{"u"})) return win_repos.open(app);
    if (is(key, &.{"c"})) return win_now.open(app);
    if (is(key, &.{"o"})) return app.openDrawer();
    if (is(key, &.{"O"})) return app.openOverview();
    if (is(key, &.{","})) return openSettings(app);
    if (is(key, &.{ "]", "[" })) return app.toFeed(key, null);
    if (is(key, &.{ "l", "\x1b[C", "\x1bOC" }) and app.sided()) {
        view.focus = .orchestrator;
        if (app.sideDue()) app.normal = true;
    }
}

/// What a key does on a row of the plan. Space and `t` open its ticket's whole detail. Enter
/// goes: to the Claude building it, or with none and nothing moving it, starts one; to the
/// gate for a ticket in the pipeline; unfolds a folded row; starts a ticket of next now;
/// and from a goal, landed or not planned, to the board on it.
pub fn planAct(app: *App, row: *const sheets.Row, key: []const u8) !void {
    const view = &app.home.?;
    const given = app.board.?.plan().?;
    app.dirty = true;

    if (row.kind == .idea and sheets.Sheet.ideaState(given.ideas[row.item]) == .draft) return openDraft(app, given.ideas[row.item].epic);
    if (!std.mem.eql(u8, key, "\r")) {
        if (row.ticket) |id| _ = try app.openDetail(id);
        return;
    }
    switch (row.kind) {
        .ideas_more => if (row.fold) |bit| {
            view.unfolded ^= @as(u8, 1) << bit;
        },
        .idea => try win_backlog.act(app, row),
        .goal, .goal_ticket, .focal => try win_goals.act(app, row),
        .project => {
            view.plan_repo = if (view.plan_repo == row.item + 1) 0 else row.item + 1;
            view.plan_pick = 0;
        },
        .now, .landed => try win_board.act(app, row),
        .stack => _ = try app.openDetail(row.ticket orelse return),
        .now_line => try win_repos.openCommits(app),
        .next => try win_next.act(app, row),
        .chips, .todo, .unplanned => try win_unplanned.act(app, row),
        .goals_more => openWhole(app, .goals),
        else => {},
    }
}

/// A left click on the plan: on a row its pick, and on the row picked already what Enter does.
pub fn planClick(app: *App, m: keys.Mouse) !void {
    const view = &app.home.?;
    if (m.y == 0) {
        if (draw_plan.planAutoSwitch(app)) |at| if (m.x >= at.x and m.x < at.x + at.w) return planAutoClick(app);
        if (app.workbench() and win_scope.onChip(app, m.x, m.y)) return win_scope.open(app);
        for ([_]sheets.Screen{ .doing, .planning }) |screen| {
            const tab = screenTab(screen);
            if (m.x >= tab.x and m.x < tab.x + tab.w) return showScreen(app, screen);
        }
        const orch = orchLink(app);
        if (app.oneColumn() and m.x >= orch.x and m.x < orch.x + orch.w) return app.openDrawer();
        if (draw_plan.planHeadHit(app, m.x)) |hit| switch (hit) {
            .orch => try app.openDrawer(),
            .menu => app.openMenu(&menu.main),
            .unpushed => try win_repos.open(app),
            .claudes => try win_now.open(app),
            .machine => {},
        };
        return;
    }
    var sheet: sheets.Sheet = undefined;
    if (m.y < 2 or !planSheet(app, &sheet)) return;
    if (app.workbench()) {
        const hit = win_plan.planHit(app, &sheet, m.x, m.y) orelse return closeWhole(app);
        if (hit.title) {
            if (view.whole != null) return;
            _ = switch (hit.win) {
                .goals => try win_goals.titleClick(app, m.x),
                .no_goal => try win_unplanned.titleClick(app, m.x),
                else => false,
            };
            return;
        }
    }
    const at = planRowAt(app, &sheet, m.x, m.y) orelse return;
    const row = sheet.rows[at];

    if (row.kind == .buttons) return win_plan.planButtonClick(app, &sheet, at, m);
    if (row.kind == .group) return win_board.foldGroup(app, row.grp - 1);
    if (row.kind == .note and row.grp > 0) return win_board.openMore(app, row.ticket);
    const pick = row.pick orelse return;
    const picked = view.plan_pick == pick;
    view.plan_pick = pick;
    if (row.kind == .goal and m.x >= planRect(app, row.win).x + 3 and m.x < planRect(app, row.win).x + 5) return win_goals.fold(app, row.ticket.?);
    if (row.kind == .stack and m.x == planRect(app, row.win).x + 2) return win_board.fold(app, row.ticket.?);
    if (row.kind == .chips) return win_unplanned.chipClick(app, m);
    const kept_idea = row.kind == .idea and sheets.Sheet.ideaState(app.board.?.plan().?.ideas[row.item]) == .idea;
    if (row.kind == .backlog or kept_idea) {
        _ = try app.openDetail(row.ticket orelse return);
        return;
    }
    if (row.kind == .todo) {
        win_unplanned.todoPress(app, row);
    } else if (row.kind == .goal_ticket) {
        app.drag = .{ .ticket_row = .{ .id = row.ticket orelse return, .opens = picked } };
    } else if (row.kind == .next) {
        if (view.screen == .planning) win_next.nextPress(app, &sheet, at, m.y) else if (picked) try planAct(app, &row, "\r");
    } else if (row.kind == .need) {
        try win_move.open(app, &row);
    } else if (picked or row.kind == .project) try planAct(app, &row, "\r");
}

/// A click on Plan's auto switch: off turns it on; on asks to turn it off, and a second click
/// within a few seconds does. While babylon is paused it says the pause, and opens the
/// settings card, where resume is.
pub fn planAutoClick(app: *App) !void {
    if (app.pausing() != null) return openSettings(app);
    if (app.auto() != null and app.now >= app.auto_armed_until) {
        app.auto_armed_until = app.now + auto_confirm_ms;
        app.dirty = true;
        return;
    }
    app.auto_armed_until = 0;
    try toggleAuto(app);
}

/// The place (from 0) in next of the next row at `at` of the sheet.
pub fn nextPlace(sheet: *const sheets.Sheet, at: usize) usize {
    var place: usize = 0;
    for (sheet.rows[0..at]) |row| place += @intFromBool(row.kind == .next);
    return place;
}

/// The held todo row moved to `m`, or let go: over next it joins next at the place it is let
/// go on, `babylon next N --at K`, or at the bottom over the window's empty rows; let go where
/// it was pressed it opens in place, as a click does.
pub fn dragTicketRow(app: *App, m: keys.Mouse) !void {
    const held = &app.drag.ticket_row;
    app.dirty = true;
    if (!m.release and m.motion() and !m.hover()) {
        held.moved = true;
        return;
    }
    const row = held.*;
    app.drag = .none;
    if (!m.release) return;
    var sheet: sheets.Sheet = undefined;
    if (m.y < 2 or !planSheet(app, &sheet)) return;
    const hit = win_plan.planHit(app, &sheet, m.x, m.y) orelse return;
    if (!row.moved) {
        const at = hit.row orelse return;
        const here = &sheet.rows[at];
        if (here.ticket != row.id) return;
        if (!opensInPlace(here) and row.opens) try planAct(app, here, "\r");
        return;
    }
    if (try win_into.drop(app, &sheet, hit, row.id)) return;
    if (hit.win != .next or hit.title) return;
    const place = if (hit.row) |at| nextPlace(&sheet, at) + 1 else app.board.?.next().len + 1;
    var id: [12]u8 = undefined;
    var here: [12]u8 = undefined;
    var said: [24]u8 = undefined;
    const number = std.fmt.bufPrint(&id, "{d}", .{row.id}) catch return;
    const at_place = std.fmt.bufPrint(&here, "{d}", .{place}) catch return;
    const refusal = std.fmt.bufPrint(&said, "next:{d}", .{row.id}) catch return;
    _ = try app.runNeed(refusal, &.{ "babylon", "next", number, "--at", at_place });
}

/// The held button moved to `m`, or let go, with a row of next in it: let go on another row
/// of next it takes that place, through babylon as the human; let go where it was pressed it
/// goes, as a click on the picked row does.
pub fn dragNextRow(app: *App, m: keys.Mouse) !void {
    const held = &app.drag.next_row;
    app.dirty = true;
    if (!m.release and m.motion() and !m.hover()) {
        if (m.y != held.y) held.moved = true;
        return;
    }
    const row = held.*;
    app.drag = .none;
    if (!m.release or !row.moved) return;
    var sheet: sheets.Sheet = undefined;
    if (m.y < 2 or !planSheet(app, &sheet)) return;
    const at = planRowAt(app, &sheet, m.x, m.y) orelse {
        if (row.moved) if (win_plan.planHit(app, &sheet, m.x, m.y)) |hit| if (row.from < app.board.?.next().len) {
            _ = try win_into.drop(app, &sheet, hit, app.board.?.next()[row.from].ticket);
        };
        return;
    };
    if (sheet.rows[at].kind != .next) {
        if (row.moved) if (win_plan.planHit(app, &sheet, m.x, m.y)) |hit| if (row.from < app.board.?.next().len) {
            _ = try win_into.drop(app, &sheet, hit, app.board.?.next()[row.from].ticket);
        };
        return;
    }
    const to = nextPlace(&sheet, at);
    if (to == row.from) return;
    if (row.from >= app.board.?.next().len) return;
    const view = &app.home.?;
    view.plan_pick = sheet.rows[at].pick orelse return;
    var id: [12]u8 = undefined;
    var place: [12]u8 = undefined;
    var said: [24]u8 = undefined;
    const moved = app.board.?.next()[row.from].ticket;
    const number = std.fmt.bufPrint(&id, "{d}", .{moved}) catch return;
    const here = std.fmt.bufPrint(&place, "{d}", .{to + 1}) catch return;
    const refusal = std.fmt.bufPrint(&said, "next:{d}", .{moved}) catch return;
    if (try app.runNeed(refusal, &.{ "babylon", "next", number, "--at", here })) try movedNext(app, moved, row.from + 1, to + 1);
}

/// How long a move in next can be put back, and the foot says so.
const undo_ms = 5000;

/// How long the foot says a move was put back.
const back_ms = 1500;

/// Says in the foot, for a moment, that `ticket` was moved in next from place `from` to `to`
/// (from 1), and keeps where it was for `u` to put it back. Moves of one ticket in a row are
/// put back to where the first began.
pub fn movedNext(app: *App, ticket: u32, from: usize, to: usize) !void {
    const was = if (app.next_undo) |u| if (u.ticket == ticket and app.now < u.until) u.at else from else from;
    var said: [48]u8 = undefined;
    const line = std.fmt.bufPrint(&said, "#{d} → {d} · u undo", .{ ticket, to }) catch return;
    app.clearReportSaid();
    app.report_said = try app.gpa.dupe(u8, line);
    app.report_failed = false;
    app.report_until = app.now + undo_ms;
    app.next_undo = .{ .ticket = ticket, .at = was, .until = app.report_until };
    app.dirty = true;
}

/// Puts the last move in next back while the foot offers it; false when there is none.
pub fn undoNext(app: *App) !bool {
    const u = app.next_undo orelse return false;
    app.next_undo = null;
    if (app.now >= u.until) return false;
    var id: [12]u8 = undefined;
    var place: [12]u8 = undefined;
    var said: [24]u8 = undefined;
    const number = std.fmt.bufPrint(&id, "{d}", .{u.ticket}) catch return true;
    const here = std.fmt.bufPrint(&place, "{d}", .{u.at}) catch return true;
    const refusal = std.fmt.bufPrint(&said, "next:{d}", .{u.ticket}) catch return true;
    _ = try app.runNeed(refusal, &.{ "babylon", "next", number, "--at", here });
    var line: [48]u8 = undefined;
    app.clearReportSaid();
    app.report_said = try app.gpa.dupe(u8, std.fmt.bufPrint(&line, "#{d} back to {d}", .{ u.ticket, u.at }) catch "put back");
    app.report_failed = false;
    app.report_until = app.now + back_ms;
    app.dirty = true;
    return true;
}

/// The settings card: a window over the board's middle the height of its lines, and the foot.
pub fn settingsRect(app: *const App) ?ModalRect {
    const view = app.home orelse return null;
    if (view.settings_pick == null) return null;
    const b = if (app.board) |*b| b else return null;
    const col = app.columnRect() orelse return null;
    const bottom = app.view_h -| 2;
    if (col.w < 30 or bottom < first_line + 7) return null;
    const want = win_settings.lineCount(&win_settings.build(b, planProject(app))) + 3;
    return .{ .x = col.x, .y = first_line, .w = col.w, .h = @intCast(@min(want, bottom - first_line + 1)) };
}

/// Opens the settings card for the scope picked in the head, with the keys on the board.
pub fn openSettings(app: *App) !void {
    const view = &app.home.?;
    if (app.board == null) return;
    view.settings_pick = 0;
    // too small a screen for the window: no box that takes the keys unseen
    if (settingsRect(app) == null) {
        view.settings_pick = null;
        return;
    }
    view.settings_from_column = view.focus == .orchestrator;
    view.settings_normal = app.normal;
    view.focus = .plan;
    app.dirty = true;
}

fn closeSettings(app: *App) void {
    const view = &app.home.?;
    view.settings_pick = null;
    if (view.settings_from_column) {
        view.focus = .orchestrator;
        app.normal = view.settings_normal;
    }
    app.dirty = true;
}

/// A key in the settings card: `j` `k` pick a row, `⏎` turns it or opens its field, `x` sets it
/// back to inherit, `m` opens a repo's model, and Escape closes it.
pub fn settingsKey(app: *App, key: []const u8) !void {
    const view = &app.home.?;
    const is = anyKey;
    app.dirty = true;
    if (isBack(key)) return closeSettings(app);
    const b = if (app.board) |*b| b else return;
    const card = win_settings.build(b, planProject(app));
    if (card.n == 0) return;
    const pick = &view.settings_pick.?;
    pick.* = @min(pick.*, card.n - 1);
    pick.* = movedPick(pick.*, card.n, key);
    const row = card.rows[pick.*];
    if (is(key, &.{"x"}) and (row.kind == .repo or row.resettable)) try setSetting(app, &card, row, "cap", "inherit");
    if (is(key, &.{"m"}) and row.kind == .repo) try openSetting(app, null, row.name, "model", row.model);
    if (is(key, &.{ "\r", " " })) try turnSetting(app, &card, row);
}

/// `⏎` on a row: a switch is turned, a number or a model opens its field, and a project's row
/// on all opens that project's card.
fn turnSetting(app: *App, card: *const win_settings.Card, row: win_settings.Row) !void {
    const view = &app.home.?;
    switch (row.kind) {
        .project => {
            view.plan_repo = scopeFind(&app.board.?, row.name);
            view.plan_pick = 0;
            view.settings_pick = 0;
        },
        .repo => try openSetting(app, null, row.name, "cap", row.value),
        .key => if (row.switch_)
            try setSetting(app, card, row, "", if (std.mem.eql(u8, row.value, "on")) "off" else "on")
        else
            try openSetting(app, card.project, null, row.name, row.value),
    }
}

/// `babylon set` for `row` of the card, `value` for its key (a repo's row is its cap).
fn setSetting(app: *App, card: *const win_settings.Card, row: win_settings.Row, cap: []const u8, value: []const u8) !void {
    if (row.kind == .key and card.project == null and std.mem.eql(u8, row.name, "pause")) {
        _ = try app.runNeed("settings", &.{ "babylon", if (std.mem.eql(u8, value, "on")) "pause" else "resume" });
        return;
    }
    var argv: [7][]const u8 = undefined;
    const repo: ?[]const u8 = if (row.kind == .repo) row.name else null;
    const key = if (row.kind == .repo) cap else row.name;
    _ = try app.runNeed("settings", win_settings.setArgv(&argv, if (repo == null) card.project else null, repo, key, value));
}

/// A line at the board's foot for `key` of a project's or a repo's layer, `was` in it to edit.
fn openSetting(app: *App, project: ?[]const u8, repo: ?[]const u8, key: []const u8, was: []const u8) !void {
    var prompt: menu.Prompt = .{ .what = .setting };
    const set = std.fmt.bufPrint(&prompt.target, "{s}|{s}|{s}", .{ project orelse "", repo orelse "", key }) catch return;
    prompt.target_len = set.len;
    if (!std.mem.eql(u8, was, "—") and was.len < prompt.buf.len) {
        @memcpy(prompt.buf[0..was.len], was);
        prompt.len = was.len;
    }
    app.prompt = prompt;
    app.normal = false;
    app.dirty = true;
}

/// Enter on a setting's line: `babylon set` with what is typed. Nothing typed runs nothing.
pub fn sendSetting(app: *App, prompt: menu.Prompt) !void {
    app.endWords();
    if (prompt.len == 0) return;
    var parts = std.mem.splitScalar(u8, prompt.item(), '|');
    const project = parts.next() orelse return;
    const repo = parts.next() orelse return;
    const key = parts.next() orelse return;
    var argv: [7][]const u8 = undefined;
    _ = try app.runNeed("settings", win_settings.setArgv(&argv, if (project.len > 0) project else null, if (repo.len > 0) repo else null, key, prompt.text()));
}

/// `a` and `p` on a project's row: its auto or its hold turned the other way, as babylon's
/// last board says it is. The row's word changes with the next board read.
fn toggleProject(app: *App, i: usize, auto_key: bool) !void {
    const b = if (app.board) |*b| b else return;
    var argv: [7][]const u8 = undefined;
    _ = try app.runNeed("settings", win_settings.toggleArgv(&argv, b, i, auto_key));
}

/// A click in the settings card: a row picks, the row picked turns, and outside it closes.
pub fn settingsClick(app: *App, m: keys.Mouse) !void {
    const view = &app.home.?;
    const rect = settingsRect(app) orelse return closeSettings(app);
    const close = m.y == rect.y and m.x + 4 >= rect.x + rect.w and m.x + 2 <= rect.x + rect.w;
    if (close or !rect.contains(m.x, m.y)) return closeSettings(app);
    if (m.y <= rect.y) return;
    const card = win_settings.build(&app.board.?, planProject(app));
    const at = win_settings.pickAt(&card, m.y - rect.y - 1) orelse return;
    if (view.settings_pick.? == at) return turnSetting(app, &card, card.rows[at]);
    view.settings_pick = at;
}

/// The backlog tickets filed under epic `epic`: a draft's steps, in the order babylon gives them.
pub fn draftSteps(app: *const App, epic: u32, out: *[draft_max]*const tickets.Card) []*const tickets.Card {
    const b = if (app.board) |*b| b else return out[0..0];
    var n: usize = 0;
    for (b.backlog()) |*card| {
        if (card.epic_id != epic or n == out.len) continue;
        out[n] = card;
        n += 1;
    }
    return out[0..n];
}

/// The epic's title: the outcome the draft promises.
pub fn draftTitle(app: *const App, epic: u32) []const u8 {
    const b = if (app.board) |*b| b else return "";
    for ([_][]const tickets.Card{ b.cards(), b.backlog() }) |list| for (list) |card| {
        if (card.id == epic) return card.title;
    };
    return "";
}

/// The idea behind epic `epic`'s draft, when babylon lists it.
pub fn draftIdea(app: *const App, epic: u32) ?tickets.Idea {
    const plan = if (app.board) |*b| b.plan() orelse return null else return null;
    for (plan.ideas) |idea| if (idea.epic == epic) return idea;
    return null;
}

/// The asks the planning Claude made, the first few, for the modal's foot.
pub fn draftAsks(app: *const App, epic: u32) []const tickets.IdeaAsk {
    const idea = draftIdea(app, epic) orelse return &.{};
    return idea.ask_list[0..@min(idea.ask_list.len, draft_asks_max)];
}

/// The Your move item of epic `epic`'s look, when babylon gives one.
fn draftNeed(app: *const App, epic: u32) ?*const tickets.Need {
    const b = if (app.board) |*b| b else return null;
    for (b.needsYou()) |*need| {
        if (std.mem.eql(u8, need.kind, "draft") and need.ticket == epic) return need;
    }
    return null;
}

/// A draft's modal over the board: a title bar, the outcome, a line of its count, a row for
/// each step, a blank one and the foot.
pub fn draftRect(app: *const App) ?ModalRect {
    const view = app.home orelse return null;
    const epic = view.draft orelse return null;
    var steps: [draft_max]*const tickets.Card = undefined;
    const n = draftSteps(app, epic, &steps).len;
    const col = app.columnRect() orelse return null;
    const bottom = app.view_h -| 2;
    if (col.w < 40 or bottom < first_line + 7) return null;
    const h: u16 = @intCast(@min(6 + n + draftAsks(app, epic).len, bottom - first_line + 1));
    return .{ .x = col.x, .y = first_line, .w = col.w, .h = h };
}

pub fn openDraft(app: *App, epic: u32) void {
    const view = &app.home.?;
    view.draft = epic;
    view.draft_pick = 0;
    if (draftRect(app) == null) {
        view.draft = null;
        return;
    }
    view.draft_from_column = view.focus == .orchestrator;
    view.focus = .plan;
    app.dirty = true;
}

/// A click on a draft's modal: a word of its foot does its key, a step's row picks it, the
/// `×` or a click off it closes it.
pub fn draftClick(app: *App, m: keys.Mouse) !void {
    const rect = draftRect(app) orelse return closeDraft(app);
    const close = app.workbench() and m.y == rect.y and m.x + 5 >= rect.x + rect.w and m.x + 3 <= rect.x + rect.w;
    if (close or !rect.contains(m.x, m.y)) return closeDraft(app);
    const view = &app.home.?;
    const epic = view.draft.?;
    // the foot's words are drawn in rect.w - 5 cells from rect.x + 2: a click on the frame past them is no key
    if (m.y == rect.y + rect.h - 2 and m.x >= rect.x + 2 and m.x < rect.x + rect.w - 3) {
        return draftKey(app, keybar.pressAt("", &App.draft_keys, m.x - (rect.x + 2)) orelse return);
    }
    var steps: [draft_max]*const tickets.Card = undefined;
    const n = draftSteps(app, epic, &steps).len;
    const shown = @min(n, rect.h -| 6 -| draftAsks(app, epic).len);
    if (m.y >= rect.y + 3 and m.y - rect.y - 3 < shown) {
        view.draft_pick = m.y - rect.y - 3;
        app.dirty = true;
    }
}

fn closeDraft(app: *App) void {
    const view = &app.home.?;
    view.draft = null;
    if (view.draft_from_column) view.focus = .orchestrator;
    app.dirty = true;
}

/// A key in a draft's modal: `j` `k` pick a step, space opens its ticket, `e` edits it, `y`
/// goes (`babylon adopt`), `r` replies with changes on the line at the foot, `q` closes.
pub fn draftKey(app: *App, key: []const u8) !void {
    const view = &app.home.?;
    const is = anyKey;
    const epic = view.draft.?;
    app.dirty = true;
    var steps: [draft_max]*const tickets.Card = undefined;
    const list = draftSteps(app, epic, &steps);
    if (isBack(key)) return closeDraft(app);
    view.draft_pick = movedPick(view.draft_pick, list.len, key);
    if (is(key, &.{"y"})) {
        var number: [12]u8 = undefined;
        var named: [16]u8 = undefined;
        const id = std.fmt.bufPrint(&number, "{d}", .{epic}) catch return;
        const refusal = if (draftNeed(app, epic)) |need| need.id else std.fmt.bufPrint(&named, "draft:{d}", .{epic}) catch return;
        closeDraft(app);
        _ = try app.runNeed(refusal, &.{ "babylon", "adopt", id });
        return;
    }
    if (is(key, &.{"r"})) {
        const need = draftNeed(app, epic) orelse return;
        closeDraft(app);
        _ = app.openWords(need.id);
        return;
    }
    if (list.len == 0) return;
    const step = list[@min(view.draft_pick, list.len - 1)];
    if (is(key, &.{" "})) {
        closeDraft(app);
        _ = try app.openDetail(step.id);
    } else if (is(key, &.{"e"})) {
        closeDraft(app);
        try modal_ctl.ticketWindow(app, "babylon edit {d}", .{step.id});
    }
}

/// The `+ goal` modal over Plan's middle: a title bar, a prompt, a field of four lines, the
/// buttons with a line under them, and the foot. None where the screen is too small for it.
pub fn goalRect(app: *const App) ?ModalRect {
    const col = app.columnRect() orelse return null;
    const h: u16 = 12;
    if (col.w < 30 or app.view_h < first_line + h + 2) return null;
    return .{ .x = col.x, .y = first_line, .w = col.w, .h = h };
}

/// The modal's three buttons on its row 8, left to right: plan it now, just keep it, cancel.
pub fn goalButtons(rect: ModalRect) [3]GoalButton {
    var out = [3]GoalButton{
        .{ .key = "\r", .label = "⏎ plan it now", .x = 0, .w = 0 },
        .{ .key = "k", .label = "k just keep it", .x = 0, .w = 0 },
        .{ .key = "q", .label = "q cancel", .x = 0, .w = 0 },
    };
    var x = rect.x + 3;
    for (&out) |*button| {
        button.x = x;
        button.w = @intCast(cellCount(button.label) + 2);
        x += button.w + 2;
    }
    return out;
}

pub fn openGoal(app: *App) !void {
    const view = &app.home.?;
    if (goalRect(app) == null) return;
    app.goal = .{};
    view.goal_open = true;
    app.dirty = true;
}

/// A key in the `+ goal` modal; `⏎` and `k` send what is typed to babylon, and the modal waits
/// for its answer.
pub fn goalKey(app: *App, key: []const u8) !void {
    const view = &app.home.?;
    app.dirty = true;
    switch (app.goal.press(key)) {
        .none => {},
        .cancel => view.goal_open = false,
        .plan => try goalSend(app, true),
        .keep => try goalSend(app, false),
    }
}

/// `babylon idea TEXT`, with `--plan` to plan it now. The modal stays until babylon answers.
fn goalSend(app: *App, plan_now: bool) !void {
    app.goal.busy = true;
    app.goal.said_len = 0;
    const idea = std.mem.trim(u8, app.goal.text(), " ");
    _ = try app.runWith("goal", if (plan_now) &.{ "babylon", "idea", idea, "--plan" } else &.{ "babylon", "idea", idea }, true);
}

/// babylon's answer to the modal: `ok` closes it, anything else is said in it, the text kept.
pub fn goalAnswered(app: *App, text: []const u8) !void {
    const view = if (app.home) |*open| open else return;
    if (!view.goal_open) return;
    app.dirty = true;
    const line = std.mem.trim(u8, text, " \n");
    if (std.mem.eql(u8, line, "ok")) {
        view.goal_open = false;
        return;
    }
    var clean: std.ArrayList(u8) = .empty;
    defer clean.deinit(app.gpa);
    try @import("text.zig").appendClean(&clean, app.gpa, line[0 .. std.mem.indexOfScalar(u8, line, '\n') orelse line.len]);
    app.goal.refuse(if (clean.items.len > 0) clean.items else "babylon refused the idea");
}

/// A click in the `+ goal` modal: a button is its key, and outside it, or its ✕, cancels.
pub fn goalClick(app: *App, m: keys.Mouse) !void {
    const view = &app.home.?;
    const rect = goalRect(app) orelse {
        view.goal_open = false;
        return;
    };
    const close = m.y == rect.y and m.x + 4 >= rect.x + rect.w and m.x + 2 <= rect.x + rect.w;
    if (close or !rect.contains(m.x, m.y)) {
        view.goal_open = false;
        return;
    }
    if (app.goal.typing) return;
    if (m.y >= rect.y + 3 and m.y <= rect.y + 6) {
        app.goal.typing = true;
        return;
    }
    if (m.y != rect.y + 8) return;
    for (goalButtons(rect)) |button| if (m.x >= button.x and m.x < button.x + button.w) return goalKey(app, button.key);
}

fn toggleAuto(app: *App) !void {
    try app.send(.ignore, captured("babylon auto {s}"), .{if (app.auto() == null) "on" else "off"});
}

/// The todo card picked put in next at its top, or at its bottom once its why is typed.
pub fn toNext(app: *App, id: u32, top: bool) !void {
    if (!top) {
        _ = app.openWhy(id, "");
        return;
    }
    try app.send(.ignore, captured("babylon next {d} --at 1"), .{id});
}

pub fn newTicket(app: *App) !void {
    var buf: [80]u8 = undefined;
    const narrowed = if (planRepo(app)) |r| (if (plainName(r)) std.fmt.bufPrint(&buf, " --repo {s}", .{r}) catch "" else "") else "";
    try modal_ctl.ticketWindow(app, "babylon new{s}", .{narrowed});
}

/// `babylon new --epic M`: a new ticket in goal `epic`, in the repo the plan is narrowed to.
pub fn newTicketIn(app: *App, epic: u32) !void {
    var buf: [80]u8 = undefined;
    const narrowed = if (planRepo(app)) |r| (if (plainName(r)) std.fmt.bufPrint(&buf, " --repo {s}", .{r}) catch "" else "") else "";
    try modal_ctl.ticketWindow(app, "babylon new --epic {d}{s}", .{ epic, narrowed });
}
