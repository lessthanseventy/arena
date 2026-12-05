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
const win_into = @import("win_into.zig");
const tabs = @import("tabs.zig");
const grab_mod = @import("grab.zig");
const making = @import("making.zig");
const draw_tabs = @import("draw_tabs.zig");
const draw_swarm = @import("draw_swarm.zig");
const review_mod = @import("review.zig");
const draw_lanes = @import("draw_lanes.zig");
const lane_ctl = @import("lane_ctl.zig");
const side = @import("side.zig");
const win_move = @import("win_move.zig");
const win_now = @import("win_now.zig");
const win_decided = @import("win_decided.zig");
const win_landing = @import("win_landing.zig");
const win_scope = @import("win_scope.zig");
const app_mod = @import("app.zig");
const modal_ctl = @import("modal_ctl.zig");
const App = app_mod.App;
const Writer = std.Io.Writer;
const CardAction = App.CardAction;
const GoalButton = App.GoalButton;
const ModalRect = App.ModalRect;
const plan_title = App.plan_title;
const orch_link = App.orch_link;
const first_line = App.first_line;
const keybar = @import("keybar.zig");
const actions = @import("actions.zig");
const max_repos = app_mod.max_repos;
const anyKey = app_mod.anyKey;
const movedPick = app_mod.movedPick;
const isBack = app_mod.isBack;
const isDown = app_mod.isDown;
const isOpen = app_mod.isOpen;
const isUp = app_mod.isUp;
const branchTicket = app_mod.branchTicket;
const captured = app_mod.captured;
const silent = app_mod.silent;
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
/// What the plan's pick is on, kept across a change of the rows: the lists shift under a bare
/// place when a thing arrives or leaves above it.
pub const Held = struct {
    win: sheets.Window = .rail,
    ticket: ?u32 = null,
    need_buf: [128]u8 = undefined,
    need_len: usize = 0,
    /// Its place among its own list's rows.
    at: usize = 0,
    on: bool = false,

    fn need(h: *const Held) ?[]const u8 {
        return if (h.need_len > 0) h.need_buf[0..h.need_len] else null;
    }
};

pub fn hold(app: *const App) Held {
    var h: Held = .{};
    const view = app.home orelse return h;
    var sheet: sheets.Sheet = undefined;
    if (app.board == null or !planSheet(app, &sheet)) return h;
    const row = sheet.picked(view.plan_pick) orelse return h;
    const range = sheet.pickRange(row.win) orelse return h;
    h = .{ .win = row.win, .ticket = row.ticket, .at = view.plan_pick - range.first, .on = true };
    if (row.kind == .need) {
        const id = app.board.?.needsYou()[row.item].id;
        if (id.len <= h.need_buf.len) {
            @memcpy(h.need_buf[0..id.len], id);
            h.need_len = id.len;
        }
    }
    return h;
}

/// The pick put back on what `h` held. Gone, the next thing of its list has its place, or the
/// list's last; with its list empty, the first thing of the tab, so the pick is never on nothing
/// and never in a list it was not in while that list has a thing.
pub fn putBack(app: *App, h: Held) void {
    if (!h.on) return;
    const view = if (app.home) |*v| v else return;
    var sheet: sheets.Sheet = undefined;
    if (app.board == null or !planSheet(app, &sheet)) return;
    for (sheet.rows[0..sheet.n]) |row| {
        const pick = row.pick orelse continue;
        if (row.win != h.win) continue;
        const same = if (h.need()) |id|
            row.kind == .need and std.mem.eql(u8, app.board.?.needsYou()[row.item].id, id)
        else
            row.kind != .need and h.ticket != null and row.ticket == h.ticket;
        if (!same) continue;
        view.plan_pick = pick;
        return;
    }
    if (sheet.pickRange(h.win)) |range| {
        view.plan_pick = range.first + @min(h.at, range.n - 1);
    } else if (sheet.pickRange(.rail)) |range| {
        view.plan_pick = range.first;
    } else view.plan_pick = @min(view.plan_pick, sheet.picks -| 1);
}

/// Whether the card open is of a need Your move lists: an item's, or a ticket's that has one.
fn cardOnNeed(app: *const App) bool {
    const view = app.home orelse return false;
    const b = if (app.board) |*b| b else return false;
    if (view.item_open) return app.itemNeed() != null;
    const id = view.detail orelse return false;
    for (b.needsYou()) |need| if (need.ticket == id) return true;
    return false;
}

/// Remembers the plan while its pick is on a row that is not a need, for `afterSettle`.
pub fn markPlace(app: *App) void {
    const view = if (app.home) |*v| v else return;
    var sheet: sheets.Sheet = undefined;
    if (app.board == null or !planSheet(app, &sheet)) return;
    const row = sheet.picked(view.plan_pick) orelse return;
    if (row.kind == .need) return;
    app.came_from = view.*;
}

/// The need whose card was open is settled: the card of the next need opens, and with none left
/// the plan goes back to where it was before its pick went onto the needs. Neither follows the
/// settled ticket to its own place. A drive need is no card: opening it would jump to Making, so
/// it is not opened.
fn afterSettle(app: *App) !void {
    const view = &app.home.?;
    view.detail = null;
    view.item_open = false;
    var sheet: sheets.Sheet = undefined;
    if (planSheet(app, &sheet)) if (sheet.picked(view.plan_pick)) |row| if (row.kind == .need and !win_move.isDrive(app.board.?.needsYou()[row.item])) {
        return win_move.open(app, row);
    };
    const saved = app.came_from orelse return;
    app.came_from = null;
    inline for (.{ "tab", "want_pick", "making_pick", "made_pick", "machine_pick", "deep", "deep_kind", "deep_ticket", "deep_item", "deep_back", "plan_repo", "making_repo", "making_goal" }) |field| {
        @field(view, field) = @field(saved, field);
    }
    view.plan_pick = saved.plan_pick;
    if (view.deepThing()) |d| if (!tabs.holds(&app.board.?, d)) {
        view.deep = false;
    };
    if (planSheet(app, &sheet)) view.plan_pick = @min(view.plan_pick, sheet.picks -| 1);
    app.dirty = true;
}

/// Closes what is open on a thing the board no longer has: an item's card, a draft, a goal or
/// repo gone into. Whether it left a thing gone into, whose rows the rail no longer lists.
fn closeGone(app: *App) bool {
    const view = if (app.home) |*v| v else return false;
    const b = if (app.board) |*b| b else return false;
    if (view.item_open and app.itemNeed() == null) view.item_open = false;
    if (view.draft) |epic| {
        const ideas = if (b.plan()) |given| given.ideas else &.{};
        const there = for (ideas) |idea| {
            if (idea.epic == epic and sheets.Sheet.ideaState(idea) == .draft) break true;
        } else false;
        if (!there) closeDraft(app);
    }
    if (view.deepThing()) |d| if (!tabs.holds(b, d)) {
        view.deep = false;
        return true;
    };
    return false;
}

pub fn setBoard(app: *App, text: ?[]const u8) !void {
    app.ref_on = null;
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
    const was_on_need = cardOnNeed(app);
    var old = app.board;
    if (old) |*ob| if (app.home) |view| keepScope(app, ob, view.plan_repo);
    const held = hold(app);
    app.board_error = failed;
    app.board = fresh;
    try app.announceNeeds(if (old) |*ob| ob.needsYou() else null);
    if (app.board) |*nb| if (nb.machine()) |m| {
        if (m.load) |load| app.load_seen.take(app.epoch, load);
        if (m.temp) |temp| app.heat_seen.take(app.epoch, temp);
    };
    if (app.home) |*view| view.plan_repo = if (app.board) |*nb| scopeAgain(app, nb) else 0;
    if (old) |*b| b.deinit();
    app.boardRead();
    // home stays, to say why there is no board, with nothing open over the one that was
    if (app.board == null) if (app.home) |view| {
        app.home = .{ .back = view.back };
    };
    try syncWaiting(app);
    const left = closeGone(app);
    putBack(app, held);
    if (left and held.win == .rail) {
        var sheet: sheets.Sheet = undefined;
        if (planSheet(app, &sheet)) if (sheet.pickRange(.rail)) |range| {
            app.home.?.plan_pick = range.first;
        };
    }
    try app.frameSync();
    // the feed's height may change, and the orchestrator's window with it
    app.want_list = true;
    // the pick stays at its place: the item after one that left takes its place, or the last
    var shown: feed.Feed = undefined;
    if (app.home != null and app.feedOf(&shown) and shown.itemCount() > 0) {
        app.home.?.pick = @min(app.home.?.pick, shown.itemCount() - 1);
    }
    if (was_on_need and held.need() != null and app.board != null and !cardOnNeed(app)) try afterSettle(app);
    if (app.home) |*view| if (view.answering) |sent| {
        const on_it = view.detail != null and view.detail.? == view.answering_ticket;
        const open = if (app.ticketCard(view.answering_ticket)) |card| card.ask else null;
        if (!on_it or open == null or open.?.id != sent) {
            if (on_it) view.detail = null;
            view.answering = null;
        }
    };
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
        // babylon's pause stopped it on purpose: there is nothing here for the human to answer
        if (ticket) |id| if (b.paused(id)) continue;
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
        if (side.onItsRun(app, row)) continue;
        const idle_back = side.idleBackSaid(app, row);
        if (row.stalled == null and idle_back == null) continue;
        const said = for (b.needsYou()) |need| {
            if (need.ticket == row.ticket and std.mem.eql(u8, need.kind, "stopped")) break true;
        } else for (items.items) |item| {
            if (item.ticket == row.ticket) break true;
        } else false;
        if (said) continue;
        try texts.writer.writeAll(if (row.stalled != null) "stuck: its Claude has stopped" else idle_back.?);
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
/// line and the scope are cleared, and the tab and the thing that hold the ticket are shown. A
/// ticket the plan shows nowhere opens its detail instead; with no plan, home says why.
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

/// Want, the tab that took Planning's place, what `arena planning [<id>]` asks for: opened as
/// `showPlan` opens the plan, with the pick on ticket `id` when given.
pub fn showPlanning(app: *App, id: ?u32) !void {
    try openPlan(app, .want, id);
}

fn openPlan(app: *App, tab: ?tabs.Tab, id: ?u32) !void {
    if (!hasPlan(app)) return app.goHome();
    app.menu = null;
    app.prompt = null;
    app.overview = null;
    app.orchestrating = false;
    app.normal = false;
    app.dirty = true;
    app.find_len = 0;
    const fresh = app.home == null;
    if (fresh) app.home = .{};
    const view = &app.home.?;
    view.help = false;
    view.detail = null;
    view.giving = null;
    view.plan_repo = 0;
    view.alone = false;
    view.focus = .plan;
    if (tab) |t| showTab(app, t);
    if (fresh and tab == null and id == null) pickNeedsOnOpen(app);
    // `arena planning <id>`, the desktop notice's: a planning item lands on its line of `plans with you`
    if (id) |n| if (!(tab == .want and try pickPlans(app, n)) and !pickPlanTicket(app, n)) {
        _ = try app.openDetail(n);
    };
    app.reflow();
    try app.toSide();
}

/// The plan's pick put on ticket `id`: in the tab shown, else another, a thing of the rail or a
/// row of one, which is then gone right into. False when no tab holds it.
pub fn pickPlanTicket(app: *App, id: u32) bool {
    const view = &app.home.?;
    const b = if (app.board) |*b| b else return false;
    var shown: sheets.Sheet = undefined;
    if (planSheet(app, &shown)) if (pickOf(&shown, id)) |pick| {
        view.plan_pick = pick;
        return true;
    };
    var tab = view.tab;
    for (std.enums.values(tabs.Tab)) |_| {
        defer tab = tab.step(true, true);
        // Machine says what of a ticket waits; the ticket itself is in another tab
        if (tab == .machine) continue;
        var sheet: sheets.Sheet = undefined;
        if (!railOf(app, tab, null, &sheet)) return false;
        if (pickOf(&sheet, id)) |pick| {
            showTab(app, tab);
            leaveDeep(view);
            view.plan_pick = pick;
            return true;
        }
        for (sheet.rows[0..sheet.n]) |thing| {
            if (thing.pick == null or !tabs.opens(thing.kind)) continue;
            var rows: sheets.Sheet = undefined;
            rows.reset();
            const see = seeOf(app, tab);
            tabs.items(&rows, b, deepOf(thing), see, true);
            if (!hasPick(&rows, id)) {
                // a folded goal's step is a row once that head is open; a list that still lacks it is not the one
                const head = foldedHeadHolding(app, &rows, id) orelse continue;
                const at = tabs.lineOf(deepOf(thing));
                const key = making.foldKey(see.repos, see.goal, at.panel, at.line);
                // tried on a copy, so a list that does not hold it leaves no mark nor pushes out the human's
                var tried = app.folds;
                tried.set(key, head.ticket.?, true);
                var opened = see;
                opened.folds = &tried;
                rows.reset();
                tabs.items(&rows, b, deepOf(thing), opened, true);
                if (!hasPick(&rows, id)) continue;
                app.folds.set(key, head.ticket.?, true);
            }
            showTab(app, tab);
            enterDeep(app, thing);
            var deep: sheets.Sheet = undefined;
            if (planSheet(app, &deep)) if (pickOf(&deep, id)) |pick| {
                view.plan_pick = pick;
            };
            return true;
        }
    }
    return false;
}

fn hasPick(rows: *const sheets.Sheet, id: u32) bool {
    for (rows.rows[0..rows.n]) |row| if (row.ticket == id and row.pick != null) return true;
    return false;
}

fn foldedHeadHolding(app: *const App, rows: *const sheets.Sheet, id: u32) ?sheets.Row {
    const given = app.board.?.plan() orelse return null;
    for (rows.rows[0..rows.n]) |row| {
        if (row.kind != .group or row.part != 1) continue;
        for (given.goals[row.item].steps) |s| if (s.ticket == id) return row;
    }
    return null;
}

fn pickOf(sheet: *const sheets.Sheet, id: u32) ?usize {
    for (sheet.rows[0..sheet.n]) |row| if (row.win == .rail and row.ticket == id) if (row.pick) |pick| return pick;
    return null;
}

/// The plan's rows as `planSheet` builds them, for tab `tab` with `deep` gone into.
fn railOf(app: *const App, tab: tabs.Tab, deep: ?tabs.Deep, sheet: *sheets.Sheet) bool {
    if (!planShown(app)) return false;
    const b = &app.board.?;
    sheet.reset();
    sheet.begin(.rail);
    tabs.rail(sheet, b, tab, deep, planSee(app));
    return true;
}

/// Whether babylon's file carries a plan.
pub fn hasPlan(app: *const App) bool {
    return if (app.board) |*b| b.plan() != null else false;
}

/// Whether home draws the plan, in the board's place.
pub fn planShown(app: *const App) bool {
    return app.home != null and hasPlan(app);
}

/// The plan as rows: Needs you's items, then the rail of the tab shown, or of the thing gone
/// into; false when it is not shown.
pub fn planSheet(app: *const App, sheet: *sheets.Sheet) bool {
    const view = app.home orelse return false;
    return railOf(app, tabShown(app), view.deepThing(), sheet);
}

/// Whether the Machine tab is there: babylon sends the machine, and the scope is all or the
/// project that is this computer.
pub fn machineShown(app: *const App) bool {
    const b = if (app.board) |*b| b else return false;
    if (b.machine() == null) return false;
    const view = app.home orelse return false;
    if (view.plan_repo == 0) return true;
    const i = planProject(app) orelse return false;
    return b.projects()[i].computer;
}

/// Whether the head holds the machine and restart chips: on all, with no projects on the board,
/// or under the project that is this computer.
pub fn machineChips(app: *const App) bool {
    const b = if (app.board) |*b| b else return true;
    const i = planProject(app) orelse return true;
    return b.projects()[i].computer;
}

/// The tab drawn: the one picked, but Making for Machine where the scope has none.
pub fn tabShown(app: *const App) tabs.Tab {
    const view = app.home orelse return .making;
    return if (view.tab == .machine and !machineShown(app)) .making else view.tab;
}

/// What the rail is narrowed to: the scope picked and the find line.
pub fn planSee(app: *const App) tabs.See {
    return seeOf(app, tabShown(app));
}

/// What `tab`'s rail is narrowed to.
fn seeOf(app: *const App, tab: tabs.Tab) tabs.See {
    const view = app.home orelse return .{ .find = app.findText() };
    const row = repoRow(app);
    if (hasPanels(tab)) {
        const repos = if (view.making_repo > 0 and view.making_repo <= row.len) row[view.making_repo - 1 ..][0..1] else planScope(app);
        const goal = if (app.board) |*b| making.goalOfEpic(b, view.making_goal) else null;
        return .{ .repos = repos, .find = app.findText(), .goal = goal, .epoch = app.epoch, .folds = &app.folds };
    }
    return .{ .repos = planScope(app), .find = app.findText() };
}

/// The epic of the parent goal that row `row` is, when it is a line of Making's goals panel.
pub fn parentLine(app: *const App, row: *const sheets.Row) ?u32 {
    if (row.kind != .line or row.win != .rail or tabShown(app) != .making or app.home.?.deep) return null;
    const at = tabs.lineRow(row.*);
    if (at.panel != .goals) return null;
    var ls: making.Lines = undefined;
    making.lines(&app.board.?, planSee(app).scope(), .goals, &ls);
    if (at.line >= ls.n or !ls.items[at.line].parent) return null;
    return ls.items[at.line].epic;
}

/// Parent goal `epic` folded if it was open, open if it was folded, kept while arena runs.
fn foldGoal(app: *App, epic: u32) void {
    app.dirty = true;
    var ls: making.Lines = undefined;
    making.lines(&app.board.?, planSee(app).scope(), .goals, &ls);
    const folded = for (ls.slice()) |line| {
        if (line.epic == epic) break line.folded;
    } else return;
    app.folds.set(making.treeKey(), epic, folded);
}

/// Whether `tab` is drawn as panels over a list, under a repo row: Making, Want and Made.
pub fn hasPanels(tab: tabs.Tab) bool {
    return tab == .making or tab == .want or tab == .made;
}

/// The goal the pick is on in Making's goals panel becomes the goal its counts and list are
/// narrowed to, and stays so while the pick moves to the other panels.
pub fn keepGoal(app: *App) void {
    const view = &app.home.?;
    if (tabShown(app) != .making) return;
    var sheet: sheets.Sheet = undefined;
    if (!planSheet(app, &sheet)) return;
    const at = if (view.deepThing()) |d| (if (d.kind == .line) tabs.lineOf(d) else return) else blk: {
        const row = sheet.picked(view.plan_pick) orelse return;
        if (row.kind != .line) return;
        break :blk tabs.lineRow(row.*);
    };
    if (at.panel == .goals) view.making_goal = making.goalEpic(&app.board.?, planSee(app).scope(), at.line);
}

/// The repos Making's repo row lists after "all": the scope's, else every repo of the board.
pub fn repoRow(app: *const App) []const []const u8 {
    const scope = planScope(app);
    if (scope.len > 0) return scope;
    return if (app.board) |*b| b.names else &.{};
}

/// The repo row stepped on, round "all" and the repos; the panels of the new repo, the pick kept
/// on the line it was on.
fn stepRepo(app: *App, forward: bool) void {
    const view = &app.home.?;
    const n = repoRow(app).len + 1;
    view.making_repo = (view.making_repo + (if (forward) 1 else n - 1)) % n;
    app.dirty = true;
    var sheet: sheets.Sheet = undefined;
    if (planSheet(app, &sheet)) view.plan_pick = @min(view.plan_pick, sheet.picks -| 1);
}

/// Left or right from a line of Making's panels: the same place in the next panel, or its last
/// line. Whether there was a panel that way.
fn movePanel(app: *App, sheet: *const sheets.Sheet, forward: bool) bool {
    const view = &app.home.?;
    const row = sheet.picked(view.plan_pick) orelse return false;
    const at = tabs.lineRow(row.*);
    const to: usize = @as(usize, @backingInt(at.panel)) +% (if (forward) @as(usize, 1) else std.math.maxInt(usize));
    if (to >= std.enums.values(making.Panel).len) return false;
    var best: ?usize = null;
    for (sheet.rows[0..sheet.n]) |r| {
        if (r.kind != .line) continue;
        const there = tabs.lineRow(r);
        if (@as(usize, @backingInt(there.panel)) != to or there.line > at.line) continue;
        best = r.pick;
    }
    view.plan_pick = best orelse return false;
    app.dirty = true;
    return true;
}

/// The plan shown on tab `to`: each tab keeps its own pick among its things, and a box in the
/// middle column, which belongs to what was picked, closes.
pub fn showTab(app: *App, to: tabs.Tab) void {
    const view = &app.home.?;
    app.dirty = true;
    const from = tabShown(app);
    if (from == to) return;
    app.wheel_top = @splat(null);
    leaveDeep(view);
    view.tabPick(from).* = view.plan_pick;
    view.tab = to;
    view.plan_pick = view.tabPick(to).*;
    view.detail = null;
    view.giving = null;
    view.into = null;
}

/// Making shown with the pick on its first goal, where `d` drives one and `+` makes one.
pub fn openMaking(app: *App) void {
    showTab(app, .making);
    const view = &app.home.?;
    leaveDeep(view);
    var sheet: sheets.Sheet = undefined;
    if (planSheet(app, &sheet)) if (sheet.pickRange(.rail)) |range| {
        view.plan_pick = range.first;
        for (sheet.rows[0..sheet.n]) |row| if (row.kind == .line and row.under != null) {
            view.plan_pick = row.pick.?;
            break;
        };
    };
    app.dirty = true;
}

/// Making shown with the pick on `needs you`, the first line of "where it is".
pub fn openNeeds(app: *App) void {
    if (app.board.?.needsYou().len == 0) return;
    showTab(app, .making);
    leaveDeep(&app.home.?);
    pickNeedsLine(app);
}

/// A plan just opened on Making picks the needs-you line when something waits on the human.
pub fn pickNeedsOnOpen(app: *App) void {
    const board = if (app.board) |*b| b else return;
    if (board.needsYou().len == 0 or app.home.?.tab != .making) return;
    pickNeedsLine(app);
}

fn pickNeedsLine(app: *App) void {
    const view = &app.home.?;
    var sheet: sheets.Sheet = undefined;
    if (planSheet(app, &sheet)) for (sheet.rows[0..sheet.n]) |row| if (row.kind == .line) {
        const at = tabs.lineRow(row);
        if (at.panel == .where and at.line == making.where_needs) {
            view.plan_pick = row.pick.?;
            break;
        }
    };
    app.dirty = true;
}

pub fn deepOf(row: sheets.Row) tabs.Deep {
    return .{ .kind = row.kind, .ticket = if (row.kind == .line) row.under else row.ticket, .item = row.item };
}

/// The rail made the rows of `thing`, the pick on its first.
fn enterDeep(app: *App, thing: sheets.Row) void {
    const view = &app.home.?;
    view.deep_back = view.plan_pick;
    view.deep = true;
    const d = deepOf(thing);
    view.deep_kind = d.kind;
    view.deep_ticket = d.ticket;
    view.deep_item = d.item;
    var sheet: sheets.Sheet = undefined;
    if (planSheet(app, &sheet)) if (sheet.pickRange(.rail)) |range| {
        view.plan_pick = range.first;
    };
    app.dirty = true;
}

/// The rail back to the tab's things, the pick on the thing that was gone into.
fn leaveDeep(view: *model.HomeView) void {
    if (!view.deep) return;
    view.deep = false;
    view.plan_pick = view.deep_back;
}

/// Right on the picked thing: its rows become the rail. Whether it had rows to go into.
pub fn goDeeper(app: *App) bool {
    const view = &app.home.?;
    if (view.deep) return false;
    var sheet: sheets.Sheet = undefined;
    if (!planSheet(app, &sheet)) return false;
    const row = sheet.picked(view.plan_pick) orelse return false;
    if (row.win != .rail or !tabs.opens(row.kind)) return false;
    enterDeep(app, row.*);
    return true;
}

/// Left from a thing's rows: back to the tab's things. Whether the rail was one thing's rows.
pub fn comeBack(app: *App) bool {
    const view = &app.home.?;
    if (!view.deep) return false;
    leaveDeep(view);
    app.dirty = true;
    return true;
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

/// The head's picker label `i`: `all`, then each project, or each repo where there are none.
pub fn scopeLabel(app: *const App, i: usize) []const u8 {
    return scopeNameIn(&app.board.?, i);
}

fn scopeNameIn(b: *const tickets.Board, i: usize) []const u8 {
    if (b.projects().len == 0) return if (i == 0) "all" else b.names[i - 1];
    return if (i == 0) "all" else b.projects()[i - 1].name;
}

/// The place in `b`'s picker of what `name` says, which `scopeNameIn` gave in the board before.
fn scopeFind(b: *const tickets.Board, name: []const u8) usize {
    const count = if (b.projects().len > 0) b.projects().len else b.names.len;
    for (1..count + 1) |i| if (std.mem.eql(u8, scopeNameIn(b, i), name)) return i;
    return 0;
}

/// The card the keys and buttons act on: the ticket of the plan's picked row.
pub fn pickedCard(app: *const App) ?*const tickets.Card {
    const view = app.home orelse return null;
    if (draw_lanes.on(app)) {
        var span_buf: [draw_lanes.max_cols]usize = undefined;
        const spans = draw_lanes.spans(&app.board.?, &span_buf);
        return app.cardById(draw_lanes.opens(app, sheets.laneKept(spans, view.lanePick())) orelse return null);
    }
    var sheet: sheets.Sheet = undefined;
    if (!planSheet(app, &sheet)) return null;
    const row = sheet.picked(view.plan_pick) orelse return null;
    if (row.kind == .need) return null;
    return app.cardById(row.ticket orelse row.under orelse return null);
}

/// Whether `item` is in the pipeline: landing, reviewing, verifying or queued.
fn isPipeline(item: tickets.NowItem) bool {
    return std.mem.eql(u8, item.state, "landing");
}

/// Whether `row` is one ticket, whose peek a hover shows.
pub fn opensInPlace(row: *const sheets.Row) bool {
    return row.ticket != null and switch (row.kind) {
        .need, .now, .next, .step, .todo, .backlog, .made, .entry => true,
        else => false,
    };
}

pub const planRowAt = draw_tabs.rowAt;

/// The plan's windows are laid out on this: the cells under the head's rule to the last row.
pub fn planArea(app: *const App) sheets.Rect {
    return .{ .x = 1, .y = 2, .w = app.boardW() -| 2, .h = app.view_h -| 2 };
}

/// Where `win` is on the screen: its top border, body and bottom border.
pub fn planSlot(app: *const App, win: sheets.Window) sheets.Rect {
    const area = planArea(app);
    const at = sheets.slot(win, area.w, area.h);
    return .{ .x = area.x + at.x, .y = area.y + at.y, .w = at.w, .h = at.h };
}

/// The ticket whose words the right side shows under its fields: the picked row's, when the row
/// is one ticket and no card is open beside the plan.
pub fn sideTicket(app: *const App) ?u32 {
    const view = app.home orelse return null;
    if (view.columnOpen()) return null;
    var sheet: sheets.Sheet = undefined;
    if (!planSheet(app, &sheet)) return null;
    const row = sheet.picked(view.plan_pick) orelse return null;
    if (row.win != .rail) return null;
    return switch (row.kind) {
        .now, .next, .step, .todo, .backlog, .made => row.ticket,
        else => null,
    };
}

/// Asks babylon for the words of the right side's ticket, once each time the pick comes to
/// another ticket: they are written beside the board and taken in from there.
pub fn askSide(app: *App) !void {
    const id = sideTicket(app) orelse return;
    if (id == app.side_of) return;
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const path = app.sidePath(id, &buf) orelse return;
    app.side_of = id;
    app.side.clearRetainingCapacity();
    try app.send(.ignore, silent("babylon detail {d} >'{s}.part' 2>&1; mv '{s}.part' '{s}'"), .{ id, path, path, path });
}

/// Asks babylon for the review pane's tickets (`babylon show`), once each time the pane comes to
/// other ones: its answer is written beside the board and taken in from there.
pub fn askReview(app: *App) !void {
    if (app.home == null or tabShown(app) != .making or !app.review.due(app.epoch)) return;
    var path_buf: [std.fs.max_path_bytes]u8 = undefined;
    const path = app.reviewPath(&path_buf) orelse return;
    var cmd: [768]u8 = undefined;
    const text = app.review.command(&cmd, path) orelse return;
    app.review.asking(app.epoch);
    try app.send(.ignore, silent("{s}"), .{text});
}

/// Where the line of what is being made is on the screen; no rows of it on a short plan.
pub fn workSlot(app: *const App) sheets.Rect {
    const area = planArea(app);
    const at = sheets.work(area.w, area.h);
    return .{ .x = area.x + at.x, .y = area.y + at.y, .w = at.w, .h = at.h };
}

/// Where the head's link to the orchestrator is drawn and clicked, at half a screen.
pub fn orchLink(_: *const App) struct { x: u16, w: u16 } {
    return .{ .x = @as(u16, @intCast(cellCount(plan_title))) + 2, .w = @intCast(cellCount(orch_link)) };
}

/// A key typed on the plan. The few that move are the plan's own: `j` `k` the pick, `h` `l` into
/// a thing and back, ⏎ and space, tab, `/` and Escape. With the pick on a Needs-you item its own
/// keys answer it. The panes (Needs you, Working, the list) are in the menu, `p`. Everything
/// else is in the menu.
pub const page_down = "\x1b[6~";
pub const page_up = "\x1b[5~";

/// The plan's right pane `rows` further down its text, while there is more of it, or back up.
pub fn paneScroll(app: *App, rows: usize, down: bool) void {
    if (down and !app.side_more) return;
    if (down) app.side_scroll = app.side_stop orelse app.side_scroll + rows else app.side_scroll -|= rows;
    app.dirty = true;
}

/// The open release when `c` and `p` are the release's keys: on Made, with the pick in the rail
/// or none. A Needs-you item keeps its own `c`, which a cut must never take.
pub fn releaseKeys(app: *const App, picked: ?*const sheets.Row) ?tickets.Release {
    const view = app.home orelse return null;
    if (view.tab != .made or view.deep) return null;
    if (picked) |row| if (row.win != .rail) return null;
    return (app.board orelse return null).release();
}

pub fn planKey(app: *App, key: []const u8) !void {
    const before = if (app.home) |view| .{ view.plan_pick, view.making_repo } else .{ 0, 0 };
    try planKeyIn(app, key);
    // only a pick the person moved names a goal: stepping the repo row changes the panel's lines under it
    if (app.home) |view| {
        if (view.plan_pick != before[0]) app.wheel_top = @splat(null);
        if (view.making_repo == before[1] and view.plan_pick != before[0]) keepGoal(app);
    }
}

/// Keys the lanes board takes without acting: they would act on the plan's picked row or on a
/// repo scope, neither of which the board draws.
const blind_keys = [_][]const u8{ ">", "<", "p", "w", "t", "b", "G", "H", "W", "d", "C", "Q", "F", "e", "a", "+", "y", "n", "z", "g", "[", "]" };

/// The keys of the lanes board: `j` `k` down and up a column, `h` `l` to the column beside, `⏎`
/// goes to a lane's item, space opens the picked card or row, PgUp PgDn scroll the detail, and on a row of a next list `J` `K` `x` act as they do on
/// next; on a backlog row `x` closes and on a kept idea it withdraws. Everything else is the
/// plan's own.
pub fn lanesKey(app: *App, key: []const u8) !bool {
    const view = &app.home.?;
    if (view.columnOpen()) return false;
    const is = anyKey;
    var span_buf: [draw_lanes.max_cols]usize = undefined;
    const spans = draw_lanes.spans(&app.board.?, &span_buf);
    const pick = sheets.laneKept(spans, view.lanePick());
    if (isDown(key) or isUp(key)) {
        view.setLanePick(sheets.laneStep(spans, pick, isDown(key)));
    } else if (is(key, &.{ "h", "l", "\x1b[C", "\x1bOC" })) {
        view.setLanePick(sheets.laneSide(spans, pick, is(key, &.{ "l", "\x1b[C", "\x1bOC" })));
    } else if (is(key, &.{ page_down, page_up })) {
        view.band_top = if (is(key, &.{page_down})) view.band_top + 4 else view.band_top -| 4;
    } else if (is(key, &.{"\r"}) and try lanesGo(app, pick)) {
        // the picked item's Claude, or its start
    } else if (is(key, &.{ "\r", " " })) {
        if (draw_lanes.opens(app, pick)) |id| _ = try app.openDetail(id);
    } else if (is(key, &.{"x"}) and (if (pickedCard(app)) |card| app.cancellableOf(card) != null else false)) {
        try modal_ctl.act(app, .cancel_run);
    } else if (is(key, &.{ "J", "K", "x" }) and (draw_lanes.nextAtPick(app, pick) != null or draw_lanes.placeAtPick(app, pick) != null)) {
        try sideRowKey(app, pick, key);
    } else if (pick.lane < app.board.?.planLanes().len and try lane_ctl.key(app, key)) {} else if (is(key, &blind_keys)) {
        // keys that act on the plan's picked row, which this board does not draw
    } else return false;
    app.dirty = true;
    return true;
}

/// `J` `K` `x` on the board's pick. A row of a next list is moved in next, the pick going with it
/// while its neighbour is in the same list; a backlog row asks why it closes; a kept idea is
/// withdrawn. On a lane's card they do nothing: the invisible plan rows under the board must not
/// take them.
fn sideRowKey(app: *App, pick: sheets.LanePick, key: []const u8) !void {
    const view = &app.home.?;
    if (draw_lanes.nextAtPick(app, pick)) |at| {
        var index = pick.index;
        _ = try nextKey(app, at, &index, key);
        if (index != pick.index and draw_lanes.nextAtPick(app, .{ .lane = pick.lane, .index = index }) != null) {
            view.setLanePick(.{ .lane = pick.lane, .index = index });
        }
        return;
    }
    const row = draw_lanes.placeAtPick(app, pick) orelse return;
    if (!anyKey(key, &.{"x"})) return;
    switch (row.kind) {
        .backlog => openClose(app, row.id),
        .idea => for (app.board.?.plan().?.ideas) |idea| {
            if (idea.epic == row.id and sheets.Sheet.ideaState(idea) == .idea) ask(app, .withdraw, idea.epic);
        },
        .unplaced, .todo, .parked, .loose_next => {},
    }
}

/// `⏎` on a lane's item goes to the Claude holding it, or starts it when it is free, as `⏎` does
/// on every other list; false on a head, an item the board has no card for, or a side column.
fn lanesGo(app: *App, pick: sheets.LanePick) !bool {
    const lanes = app.board.?.planLanes();
    if (pick.lane >= lanes.len) return false;
    const item = sheets.laneItemAt(lanes[pick.lane], pick.index) orelse return false;
    const card = app.cardById(item.ticket) orelse return false;
    try modal_ctl.goCard(app, card);
    return true;
}

fn planKeyIn(app: *App, key: []const u8) !void {
    app.clearSentRefused();
    const view = &app.home.?;
    const is = anyKey;
    if (view.review_focus) {
        if (!reviewShown(app)) view.review_focus = false else if (try reviewKey(app, key)) return;
    } else if (view.deep and is(key, &.{ "l", "\x1b[C", "\x1bOC" }) and reviewShown(app)) {
        view.review_focus = true;
        app.review.follow = true;
        app.dirty = true;
        return;
    }
    if (draw_swarm.on(app) and try draw_swarm.key(app, key)) return;
    if (draw_lanes.on(app) and try lanesKey(app, key)) return;
    if (try refKey(app, key)) return;
    if (is(key, &.{page_down})) return paneScroll(app, app.side_page, true);
    if (is(key, &.{page_up})) return paneScroll(app, app.side_page, false);
    const moves = isDown(key) or isUp(key) or isBack(key) or is(key, &.{ "h", "l", "/", " ", "\t", "\x1b[Z", "\x1b[C", "\x1bOC", "\x1b[D", "\x1bOD", "]", "[" });
    if (!moves) {
        var sheet: sheets.Sheet = undefined;
        if (!planSheet(app, &sheet)) return;
        if (releaseKeys(app, sheet.picked(@min(view.plan_pick, sheet.picks -| 1)))) |rel| {
            if (is(key, &.{"c"})) return ask(app, .cut, 0);
            if (is(key, &.{"p"}) and rel.done) return ask(app, .push, 0);
        }
        if (sheet.picked(@min(view.plan_pick, sheet.picks -| 1))) |row| {
            if (row.kind == .need and try win_move.answer(app, row, key)) return;
            if (row.kind == .made and is(key, &.{ "y", "n" })) return planDo(app, key);
            if (row.kind == .backlog and is(key, &.{ "t", "w" })) return planDo(app, key);
            if (is(key, &.{"z"}) and parentLine(app, row) != null) return planDo(app, key);
            if (row.kind == .made and is(key, &.{"v"})) {
                if (madePicture(app, row.*)) |path| _ = try app.runMarked("sent", &.{ "xdg-open", path }, false, null);
                return;
            }
        }
    }
    // after the picked row's own answer keys; capitals, which the plan has no use for
    if (tabShown(app) == .machine) if (actions.byKey(&app.actions, key)) |i| return actions.press(app, i);
    if (is(key, &.{"G"})) {
        var sheet: sheets.Sheet = undefined;
        if (!planSheet(app, &sheet)) return;
        const row = sheet.picked(@min(view.plan_pick, sheet.picks -| 1)) orelse return;
        if (sheet.pickRange(row.win)) |range| view.plan_pick = range.first + range.n - 1;
        return app.toSide();
    }
    if (is(key, &.{"?"})) return planDo(app, "?");
    if (is(key, &.{"."})) return app.openSwitcher();
    if (moves or isOpen(key)) return planDo(app, key);
}

/// What `key` does on the plan, as the menu presses it: the typed keys, and every action under
/// the letter it had before the menu held them.
/// The plan asks before it sends: the next key is the answer.
pub fn ask(app: *App, what: @FieldType(App.Asking, "what"), id: u32) void {
    app.asking = .{ .what = what, .id = id };
    app.dirty = true;
}

/// What the plan is asking, in `buf`, with the keys that answer it.
pub fn askingText(app: *const App, buf: []u8) ?[]const u8 {
    const asked = app.asking orelse return null;
    const card = app.cardById(asked.id);
    var name_buf: [64]u8 = undefined;
    const name = @import("text.zig").cut(&name_buf, if (card) |it| it.name() else "", 40);
    return switch (asked.what) {
        .cut => std.fmt.bufPrint(buf, "cut the release, what has not landed moves to the next?  y cut · n keep", .{}),
        .push => std.fmt.bufPrint(buf, "push every repo of the release?  y push · n keep", .{}),
        .pull => std.fmt.bufPrint(buf, "withdraw #{d} {s} from the pipeline? a green gate run is lost  y withdraw · n keep", .{ asked.id, name }),
        .machine => std.fmt.bufPrint(buf, "run {s}?  y run · n keep", .{app.actions.items[asked.id].label()}),
        .priority => std.fmt.bufPrint(buf, "priority of #{d} {s}, now {s}:  l low · m med · h high · n keep", .{ asked.id, name, if (card) |it| it.priority else "?" }),
        .drop => std.fmt.bufPrint(buf, "drop #{d} {s} from next?  x again · esc keep", .{ asked.id, name }),
        .cancel_run => if (app.runById(asked.id)) |run| blk: {
            var age: [8]u8 = undefined;
            break :blk std.fmt.bufPrint(buf, "cancel run #{d} ({s}, {s})?  y cancel · n keep", .{ run.id, run.what(), @import("draw.zig").ago(&age, app.epoch, @intCast(@max(1, run.started))) });
        } else std.fmt.bufPrint(buf, "run #{d} has ended  n ok", .{asked.id}),
        inline else => |what| std.fmt.bufPrint(buf, @tagName(what) ++ " #{d} {s}?  y " ++ @tagName(what) ++ " · n keep", .{ asked.id, name }),
    } catch null;
}

/// The key that answers what the plan asked: y sends a close, a withdraw or a reopen, and l, m
/// or h a priority. Any other key sends nothing. What was sent can be taken back by name where
/// babylon has a way back.
pub fn answer(app: *App, key: []const u8) !void {
    const asked = app.asking orelse return;
    app.asking = null;
    app.dirty = true;
    const is = anyKey;
    const id = asked.id;
    switch (asked.what) {
        .withdraw => if (is(key, &.{"y"})) try app.tellBabylon("babylon withdraw {d}", .{id}),
        .pull => if (is(key, &.{"y"})) {
            try app.tellBabylon("babylon withdraw {d} --force", .{id});
            if (app.home) |*view| if (view.detail == id) {
                view.detail = null;
            };
        },
        .machine => if (is(key, &.{"y"})) try actions.start(app, id),
        // menard ends the runs of the checkout it is called in, so the call names the ticket's
        .cancel_run => if (is(key, &.{"y"}) and app.runById(id) != null) {
            const card = app.cardById(asked.ticket) orelse return;
            var where: [std.fs.max_path_bytes]u8 = undefined;
            const dir = app.checkoutOf(card.repo orelse return, card.id, &where) orelse return;
            try app.tellBabylon("menard run --in {s} cancel {d}", .{ dir, id });
            app.cancelling = id;
        },
        .drop => if (is(key, &.{"x"})) try dropNext(app, id),
        .cut => if (is(key, &.{"y"})) {
            _ = try app.runNeed("release", &.{ "babylon", "release", "cut" });
        },
        .push => if (is(key, &.{"y"})) {
            _ = try app.runNeed("release", &.{ "babylon", "release", "push" });
        },
        .close, .reopen => {
            if (!is(key, &.{"y"})) return;
            const card = app.cardById(id) orelse return;
            const was = @tagName(card.status);
            const closing = asked.what == .close;
            try app.tellBabylon("babylon update {d} --status {s}", .{ id, if (closing) "done" else "todo" });
            setUndo(app, "{s} #{d}", .{ if (closing) "reopen" else "close", id }, "babylon update {d} --status {s}", .{ id, was });
            if (app.home) |*view| if (view.detail == id) {
                view.detail = null;
            };
        },
        .priority => {
            const to = if (is(key, &.{"l"})) "low" else if (is(key, &.{"m"})) "med" else if (is(key, &.{"h"})) "high" else return;
            const card = app.cardById(id) orelse return;
            if (std.mem.eql(u8, card.priority, to)) return;
            var was_buf: [16]u8 = undefined;
            const was = std.fmt.bufPrint(&was_buf, "{s}", .{card.priority}) catch return;
            try app.tellBabylon("babylon update {d} --priority {s}", .{ id, to });
            if (plainName(was)) setUndo(app, "#{d} back to {s}", .{ id, was }, "babylon update {d} --priority {s}", .{ id, was });
        },
    }
}

/// The picture or animation of the landed thing on `row` that a viewer opens at its full size.
pub fn madePicture(app: *const App, row: sheets.Row) ?[]const u8 {
    const b = if (app.board) |*b| b else return null;
    const thing = (b.plan() orelse return null).madeOf(row.ticket orelse return null) orelse return null;
    return @import("picture.zig").opens(thing.evidence);
}

/// The human's word on a landed thing: that it works is sent at once and can be taken back;
/// that it is not right asks for the sentence babylon files as a want.
fn verdict(app: *App, id: u32, works: bool) !void {
    if (works) {
        try app.tellBabylon("babylon verdict {d} works", .{id});
        return setUndo(app, "#{d} back to not tried", .{id}, "babylon verdict {d} untried", .{id});
    }
    var prompt: menu.Prompt = .{ .what = .tried };
    prompt.target_len = (std.fmt.bufPrint(&prompt.target, "{d}:wrong", .{id}) catch return).len;
    app.prompt = prompt;
    app.normal = false;
    app.dirty = true;
}

fn setUndo(app: *App, comptime said_fmt: []const u8, said_args: anytype, comptime cmd_fmt: []const u8, cmd_args: anytype) void {
    var undo: App.Undo = .{};
    undo.said_len = (std.fmt.bufPrint(&undo.said_buf, said_fmt, said_args) catch return).len;
    undo.cmd_len = (std.fmt.bufPrint(&undo.cmd_buf, cmd_fmt, cmd_args) catch return).len;
    app.undo = undo;
}

pub fn planDo(app: *App, key: []const u8) !void {
    const view = &app.home.?;
    const is = anyKey;
    app.asking = null;
    if (std.mem.startsWith(u8, key, menu_press)) return planMenu(app, key[menu_press.len..]);
    if (is(key, &.{"u"}) and try undoNext(app)) return;
    if (is(key, &.{"u"})) if (app.undo) |undo| {
        return app.tellBabylon("{s}", .{undo.cmd()});
    };
    if (!is(key, &.{ "J", "K" })) app.next_undo = null;
    var sheet: sheets.Sheet = undefined;
    if (!planSheet(app, &sheet)) return;
    view.plan_pick = @min(view.plan_pick, sheet.picks -| 1);
    if (isDown(key)) view.plan_pick = @min(view.plan_pick + 1, sheet.picks -| 1);
    if (isUp(key)) view.plan_pick -|= 1;
    if (isDown(key) or isUp(key)) return app.toSide();
    if (is(key, &.{"?"})) view.help = true;
    if (is(key, &.{"??"})) view.legend = true;
    if (is(key, &.{ "\t", "\x1b[Z" })) return showTab(app, tabShown(app).step(is(key, &.{"\t"}), machineShown(app)));
    // straight to a pane, from anywhere in the plan
    if (is(key, &.{"N"})) {
        openNeeds(app);
        return app.toSide();
    }
    if (is(key, &.{"T"})) {
        if (sheet.pickRange(.rail)) |range| {
            leaveDeep(view);
            view.plan_pick = range.first;
            return app.toSide();
        }
        return;
    }
    const picked = sheet.picked(view.plan_pick);
    if (is(key, &.{ "y", "n" })) {
        const row = picked orelse return;
        if (row.kind != .made) return;
        return verdict(app, row.ticket orelse return, is(key, &.{"y"}));
    }
    const on_panels = (hasPanels(tabShown(app)) or tabShown(app) == .machine) and !view.deep and if (picked) |row| row.kind == .line else false;
    if (is(key, &.{ "l", "\x1b[C", "\x1bOC" })) {
        if (on_panels) {
            if (movePanel(app, &sheet, true)) return;
        } else if (goDeeper(app)) return;
    }
    if (is(key, &.{ "h", "\x1b[D", "\x1bOD" })) {
        if (on_panels) _ = movePanel(app, &sheet, false) else _ = comeBack(app);
        return;
    }
    if (hasPanels(view.tab) and is(key, &.{ "]", "[" }) and if (picked) |row| row.win == .rail and row.kind != .need else false) {
        leaveDeep(view);
        return stepRepo(app, is(key, &.{"]"}));
    }
    if (is(key, &.{"+"})) return newStep(app, picked);
    if (is(key, &.{"a"})) if (picked) |row| {
        if (row.kind == .step or row.kind == .todo or row.kind == .next or row.kind == .entry) if (row.ticket) |id| return win_into.open(app, id);
    };
    if (is(key, &.{"/"})) return app.openFind();
    if (is(key, &.{"\x1b"}) and app.find_len > 0) return app.clearFind();
    if (is(key, &.{"r"})) return win_scope.open(app);
    if (is(key, &.{"d"})) return driveRow(app, picked);
    if (is(key, &.{ "C", "Q", "F" })) return commentPicked(app, key);
    if (is(key, &.{ "w", "t", "b" })) if (picked) |row| {
        if (try moveWhole(app, row, if (is(key, &.{"w"})) "next" else if (is(key, &.{"t"})) "todo" else "backlog")) return;
    };
    if (is(key, &.{"x"})) if (pickedCard(app)) |card| if (app.cancellableOf(card) != null) return modal_ctl.act(app, .cancel_run);
    if (is(key, &.{ "J", "K", "x", "e" })) return rowKey(app, &sheet, key);
    if (is(key, &.{"W"})) if (pickedCard(app)) |card| {
        if (card.status == .todo) return toNext(app, card.id, true);
    };
    if (is(key, &.{ "w", "b" })) if (pickedCard(app)) |card| if (card.status == .review) return modal_ctl.act(app, if (is(key, &.{"w"})) .pull else .bump);
    const keyed = [_]struct { []const u8, CardAction }{
        .{ "p", .priority }, .{ ">", .close },   .{ "<", .reopen },  .{ "t", .to_todo },
        .{ "G", .give },     .{ "w", .to_next }, .{ "H", .handoff },
    };
    for (keyed) |pair| if (std.mem.eql(u8, key, pair[0])) return modal_ctl.act(app, pair[1]);
    if (is(key, &.{"z"})) if (picked) |row| if (parentLine(app, row)) |epic| return foldGoal(app, epic);
    if (is(key, &.{ "\r", " " })) return enterPicked(app, picked, key);
    // at the tab's own things there is nothing to come back from: the plan stays
    if (isBack(key)) {
        _ = comeBack(app);
        return;
    }
    if (is(key, &.{"`"})) return app.foldSide();
    if (is(key, &.{"g"})) return gatePicked(app, picked);
    if (is(key, &.{"u"})) return win_repos.open(app);
    if (is(key, &.{"c"})) return win_now.open(app);
    if (is(key, &.{"D"})) return win_decided.open(app);
    if (is(key, &.{"L"})) return win_landing.open(app);
    if (is(key, &.{"o"})) return app.openDrawer();
    if (is(key, &.{"O"})) return app.openOverview();
    if (is(key, &.{","})) return openSettings(app);
    if (is(key, &.{ "]", "[" })) return app.toFeed(key, null);
    if (is(key, &.{ "l", "\x1b[C", "\x1bOC" }) and app.sided()) {
        view.focus = .orchestrator;
        if (app.sideDue()) app.normal = true;
    }
}

/// The press of a leader-menu item: `menu_press` and the item's name. planDo handles it before
/// any key, so a view that binds the item's old key cannot change what the item does.
pub const menu_press = "menu:";

/// The menu's plan items that need no pick: the only ones that run on the lanes board, where the
/// plan's pick is not drawn.
pub const unpicked_menu = [_][]const u8{ "help", "marks", "undo", "needs", "list", "find", "scope", "fold_side", "repos", "claudes", "decided", "landing", "orchestrator", "settings", "feed" };

/// The menu's plan items that act on a ticket, not a plan row: on the lanes board they act on the
/// card the lane pick is on.
pub const card_menu = [_][]const u8{ "priority", "edit", "to_todo", "to_next", "top_of_next", "close", "reopen", "pull", "bump", "comment", "comment_answer", "comment_change", "give", "handoff" };

/// A card item of the menu on the lanes board, on the lane-picked card.
fn cardMenu(app: *App, name: []const u8) !void {
    const card = pickedCard(app) orelse return;
    if (anyKey(name, &.{"top_of_next"})) return if (card.status == .todo) toNext(app, card.id, true) else {};
    if (anyKey(name, &.{ "pull", "bump" })) return if (card.status == .review) modal_ctl.act(app, if (anyKey(name, &.{"pull"})) .pull else .bump) else {};
    if (anyKey(name, &.{"comment"})) return commentPicked(app, "C");
    if (anyKey(name, &.{"comment_answer"})) return commentPicked(app, "Q");
    if (anyKey(name, &.{"comment_change"})) return commentPicked(app, "F");
    if (anyKey(name, &.{"edit"})) return modal_ctl.act(app, .edit);
    for (card_actions_by_name) |pair| if (std.mem.eql(u8, name, pair[0])) return modal_ctl.act(app, pair[1]);
}

const card_actions_by_name = [_]struct { []const u8, CardAction }{
    .{ "priority", .priority }, .{ "close", .close },     .{ "reopen", .reopen },   .{ "to_todo", .to_todo },
    .{ "give", .give },         .{ "to_next", .to_next }, .{ "handoff", .handoff },
};

/// What each plan menu item does, by name. Each is what its key does on the pick, called
/// directly so no key handling of the view stands between.
fn planMenu(app: *App, name: []const u8) !void {
    const view = &app.home.?;
    const is = anyKey;
    if (is(name, &.{"undo"}) and try lane_ctl.undo(app)) return;
    if (is(name, &.{"undo"}) and try undoNext(app)) return;
    if (is(name, &.{"undo"})) {
        const undo = app.undo orelse return;
        return app.tellBabylon("{s}", .{undo.cmd()});
    }
    if (!is(name, &.{ "down", "up" })) app.next_undo = null;
    if (is(name, &.{ "help", "marks" })) {
        if (is(name, &.{"help"})) view.help = true else view.legend = true;
        return;
    }
    if (draw_lanes.on(app) and is(name, &card_menu)) return cardMenu(app, name);
    if (draw_lanes.on(app) and !is(name, &unpicked_menu)) return;
    var sheet: sheets.Sheet = undefined;
    if (!planSheet(app, &sheet)) return;
    view.plan_pick = @min(view.plan_pick, sheet.picks -| 1);
    const picked = sheet.picked(view.plan_pick);
    if (is(name, &.{"needs"})) {
        openNeeds(app);
        return app.toSide();
    }
    if (is(name, &.{"list"})) {
        if (sheet.pickRange(.rail)) |range| {
            leaveDeep(view);
            view.plan_pick = range.first;
            return app.toSide();
        }
        return;
    }
    if (is(name, &.{ "works", "not_right" })) {
        const row = picked orelse return;
        if (row.kind != .made) return;
        return verdict(app, row.ticket orelse return, is(name, &.{"works"}));
    }
    if (is(name, &.{"new"})) return newStep(app, picked);
    if (is(name, &.{"into_goal"})) {
        const row = picked orelse return;
        if (row.kind == .step or row.kind == .todo or row.kind == .next or row.kind == .entry) if (row.ticket) |id| return win_into.open(app, id);
        return;
    }
    if (is(name, &.{"find"})) return app.openFind();
    if (is(name, &.{"scope"})) return win_scope.open(app);
    if (is(name, &.{"drive"})) return driveRow(app, picked);
    if (is(name, &.{"comment"})) return commentPicked(app, "C");
    if (is(name, &.{"comment_answer"})) return commentPicked(app, "Q");
    if (is(name, &.{"comment_change"})) return commentPicked(app, "F");
    if (is(name, &.{ "to_next", "to_todo", "to_backlog" })) {
        const row = picked orelse return;
        if (try moveWhole(app, row, if (is(name, &.{"to_next"})) "next" else if (is(name, &.{"to_todo"})) "todo" else "backlog")) return;
        if (is(name, &.{"to_backlog"})) return;
    }
    if (is(name, &.{ "down", "up" })) return rowKey(app, &sheet, if (is(name, &.{"down"})) "J" else "K");
    if (is(name, &.{ "out_of_next", "withdraw" })) return rowKey(app, &sheet, "x");
    if (is(name, &.{"edit"})) return rowKey(app, &sheet, "e");
    if (is(name, &.{"top_of_next"})) {
        const card = pickedCard(app) orelse return;
        if (card.status == .todo) return toNext(app, card.id, true);
        return;
    }
    if (is(name, &.{ "pull", "bump" })) {
        const card = pickedCard(app) orelse return;
        if (card.status == .review) return modal_ctl.act(app, if (is(name, &.{"pull"})) .pull else .bump);
        return;
    }
    for (card_actions_by_name) |pair| if (std.mem.eql(u8, name, pair[0])) return modal_ctl.act(app, pair[1]);
    if (is(name, &.{ "enter", "card" })) return enterPicked(app, picked, if (is(name, &.{"enter"})) "\r" else " ");
    if (is(name, &.{"fold_side"})) return app.foldSide();
    if (is(name, &.{"gate"})) return gatePicked(app, picked);
    if (is(name, &.{"repos"})) return win_repos.open(app);
    if (is(name, &.{"claudes"})) return win_now.open(app);
    if (is(name, &.{"decided"})) return win_decided.open(app);
    if (is(name, &.{"landing"})) return win_landing.open(app);
    if (is(name, &.{"orchestrator"})) return app.openDrawer();
    if (is(name, &.{"settings"})) return openSettings(app);
    if (is(name, &.{"feed"})) return app.toFeed("feed", null);
    return error.UnknownMenuPress;
}

/// What `+` does on the pick: a step into the goal it is on or in, a to-do beside a to-do, else a goal.
fn newStep(app: *App, picked: ?*const sheets.Row) !void {
    const view = &app.home.?;
    if (deepEpic(view, picked)) |epic| return newTicketIn(app, epic);
    if (picked) |row| if (row.kind == .todo) return newTicket(app);
    return openGoal(app);
}

/// A goal's drive; a picked line drives the goal it is under.
fn driveRow(app: *App, picked: ?*const sheets.Row) !void {
    const row = picked orelse return;
    if (row.kind == .goal) return drive(app, row.ticket.?);
    if (row.kind == .line) if (row.under) |epic| return drive(app, epic);
}

/// A comment on the picked ticket: `C` plain, `Q` must answer, `F` must change.
fn commentPicked(app: *App, key: []const u8) void {
    const card = pickedCard(app) orelse return;
    if (card.isEpic()) return;
    app.review.at_len = 0;
    openComment(app, card.id, if (anyKey(key, &.{"Q"})) "--must-answer" else if (anyKey(key, &.{"F"})) "--must-change" else "");
}

/// The picked goal's, or kept idea's, open steps all moved to `to`; false when the row is neither.
fn moveWhole(app: *App, row: *const sheets.Row, to: []const u8) !bool {
    const epic = if (row.kind == .line) row.under else row.ticket;
    if (row.kind == .goal or row.kind == .idea or (row.kind == .line and epic != null)) {
        try moveGoal(app, epic.?, to);
        return true;
    }
    return false;
}

/// Enter and space on the pick.
fn enterPicked(app: *App, picked: ?*const sheets.Row, key: []const u8) !void {
    const row = picked orelse return;
    if (row.kind == .need) return win_move.open(app, row);
    return planAct(app, row, key);
}

/// `g`: the gate of the picked ticket in the pipeline, else the gate's list.
fn gatePicked(app: *App, picked: ?*const sheets.Row) !void {
    if (picked) |row| {
        if (row.kind == .now and isPipeline(app.board.?.plan().?.now[row.item])) return app.openGate(row.ticket.?);
        if (row.kind == .entry) for (app.board.?.plan().?.now) |item| {
            if (item.ticket == row.ticket.? and isPipeline(item)) return app.openGate(item.ticket);
        };
    }
    return app.gateModal();
}

/// `J` `K` `x` `e` on the pick: move it, close it, withdraw it or edit it, by what it is.
fn rowKey(app: *App, sheet: *sheets.Sheet, key: []const u8) !void {
    const view = &app.home.?;
    const is = anyKey;
    const row = sheet.picked(view.plan_pick) orelse return;
    if (row.kind == .idea) return ideaKey(app, row, key);
    if (row.kind == .todo and is(key, &.{ "J", "K" })) return moveTodo(app, sheet, row, is(key, &.{"J"}));
    if (row.kind == .backlog and is(key, &.{"x"})) return openClose(app, row.ticket orelse return);
    const b = &app.board.?;
    // a ticket of next listed in Making's pane is moved in next, the pick staying on its line
    const listed = row.kind == .entry and sheets.nextPlace(b.plan().?, row.ticket.?) != null;
    if (row.kind != .next and !listed) {
        if (is(key, &.{"e"})) try modal_ctl.act(app, .edit);
        return;
    }
    var kept = view.plan_pick;
    for (b.next(), 0..) |item, at| {
        if (item.ticket != row.ticket.?) continue;
        if (is(key, &.{"e"})) _ = app.openWhy(item.ticket, item.why) else _ = try nextKey(app, at, if (listed) &kept else &view.plan_pick, key);
        break;
    }
}

/// The goal a new ticket goes into from the pick: the picked goal, or the one gone into.
fn deepEpic(view: *const model.HomeView, picked: ?*const sheets.Row) ?u32 {
    if (picked) |row| if (row.kind == .goal) return row.ticket else if (row.kind == .line or row.kind == .entry) return row.under;
    if (view.deep and (view.deep_kind == .goal or view.deep_kind == .line)) return view.deep_ticket;
    return null;
}

/// What a key does on a row of the rail. Space and `t` open its ticket's whole detail, and on a
/// thing with no ticket of its own go into it. Enter goes: to the Claude building it, or with
/// none and nothing moving it, starts one; starts a ticket of next now; plans an idea; and on a
/// group of tickets, goes into it.
pub fn planAct(app: *App, row: *const sheets.Row, key: []const u8) !void {
    const given = app.board.?.plan().?;
    app.dirty = true;

    if (row.kind == .idea and sheets.Sheet.ideaState(given.ideas[row.item]) == .draft) return openDraft(app, given.ideas[row.item].epic);
    if (row.kind == .line and tabs.lineRow(row.*).panel == .plans) return openPlansLine(app, row);
    if (row.kind == .line and row.count == 0 and tabs.lineRow(row.*).panel == .where and tabs.lineRow(row.*).line == making.where_needs) {
        if (try pickPlans(app, null)) return;
    }
    if (row.ticket == null and tabs.opens(row.kind)) {
        _ = goDeeper(app);
        return;
    }
    if (row.kind == .group and std.mem.eql(u8, key, "\r")) return toggleFold(app, row.*);
    if (!std.mem.eql(u8, key, "\r")) {
        if (row.kind == .idea) if (planAsked(app, given.ideas[row.item])) |plan| {
            _ = try app.openDetail(plan);
            return;
        };
        if (row.ticket) |id| _ = try app.openDetail(id);
        return;
    }
    switch (row.kind) {
        .idea => {
            const idea = given.ideas[row.item];
            switch (sheets.Sheet.ideaState(idea)) {
                .idea => try app.tellBabylon("babylon idea {d} --plan", .{idea.epic}),
                .planning => if (idea.holder()) |held| if (app.paneWindow(held) != null) return app.openClaude(held),
                .draft => unreachable,
            }
        },
        .now => try goNow(app, given.now[row.item]),
        .next => try app.tellBabylon("babylon start {d}", .{row.ticket.?}),
        .todo => try modal_ctl.act(app, .go),
        .machine => try machineGo(app, row.*),
        .entry => for (given.now) |item| {
            if (item.ticket == row.ticket.?) return goNow(app, item);
        } else {
            _ = try app.openDetail(row.ticket.?);
        },
        else => if (row.ticket) |id| {
            _ = try app.openDetail(id);
        },
    }
}

/// Want shown with the pick on the line of `plans with you` for ticket `id`, or its first line
/// for none. False when it holds no such line.
pub fn pickPlans(app: *App, id: ?u32) !bool {
    const b = if (app.board) |*b| b else return false;
    var ls: making.Lines = undefined;
    making.lines(b, planSee(app).scope(), .plans, &ls);
    const at = for (ls.slice(), 0..) |line, i| {
        if (id == null or b.needsYou()[line.need.?].ticket == id) break i;
    } else return false;
    const was = app.home.?.tab;
    showTab(app, .want);
    const view = &app.home.?;
    leaveDeep(view);
    // Want on lanes draws a strip of them, no pick: the card opens at once
    if (b.planLanes().len > 0) {
        try openNeed(app, ls.items[at].need.?);
        return true;
    }
    var sheet: sheets.Sheet = undefined;
    if (planSheet(app, &sheet)) for (sheet.rows[0..sheet.n]) |row| {
        if (row.kind != .line or tabs.lineRow(row).panel != .plans or tabs.lineRow(row).line != at) continue;
        view.plan_pick = row.pick.?;
        return true;
    };
    showTab(app, was);
    return false;
}

/// The card of `needs_you` item `need`, where it is answered.
pub fn openNeed(app: *App, need: usize) !void {
    try win_move.open(app, &.{ .kind = .need, .item = need, .ticket = app.board.?.needsYou()[need].ticket });
}

/// A line of `plans with you`: its item's card, where it is answered.
fn openPlansLine(app: *App, row: *const sheets.Row) !void {
    var ls: making.Lines = undefined;
    making.lines(&app.board.?, planSee(app).scope(), .plans, &ls);
    const at = tabs.lineRow(row.*).line;
    if (at >= ls.n) return;
    const need = ls.items[at].need orelse return;
    try openNeed(app, need);
}

/// The plan ticket of a planning `idea` while it holds an open ask: babylon puts the planning
/// session's asks on it, not on the epic, so its card is where they are answered.
fn planAsked(app: *const App, idea: tickets.Idea) ?u32 {
    const plan = idea.plan_ticket orelse return null;
    const card = app.cardById(plan) orelse return null;
    return if (card.ask != null) plan else null;
}

/// Opens the goal head `row` of Making's list when it is folded, folds it when it is open.
pub fn toggleFold(app: *App, row: sheets.Row) void {
    const view = &app.home.?;
    const d = view.deepThing() orelse return;
    if (d.kind != .line) return;
    const see = planSee(app);
    const at = tabs.lineOf(d);
    app.folds.set(making.foldKey(see.repos, see.goal, at.panel, at.line), row.ticket.?, row.part == 1);
    app.dirty = true;
}

/// A click on a step row of a stack's card: the list picks that step, folding the stack out first
/// when its steps are folded. False when the list has no such row.
pub fn pickStep(app: *App, id: u32) !bool {
    const view = &app.home.?;
    var sheet: sheets.Sheet = undefined;
    const before = app.folds;
    for (0..2) |_| {
        if (!planSheet(app, &sheet)) break;
        for (sheet.rows[0..sheet.n]) |row| if (row.kind != .group and row.ticket == id) if (row.pick) |at| {
            view.plan_pick = at;
            app.dirty = true;
            return true;
        };
        const head = sheet.picked(view.plan_pick) orelse break;
        if (head.kind != .group or head.part != 1) break;
        toggleFold(app, head.*);
    }
    // a list that does not hold the step keeps the fold it had
    app.folds = before;
    return false;
}

/// Enter on a row of the Machine tab: an item's own action, as Needs you offers it; else its card.
fn machineGo(app: *App, row: sheets.Row) !void {
    const b = &app.board.?;
    const e = tabs.machineEntry(b, row) orelse return;
    if (machineAction(b, e)) |action| {
        _ = try app.runNeed(b.needsYou()[e.what.need].id, action.argv.?);
        return;
    }
    if (e.ticket) |id| _ = try app.openDetail(id);
}

/// The action ⏎ runs on machine row `e`: its item's first that runs a command.
pub fn machineAction(b: *const tickets.Board, e: @import("machine.zig").Entry) ?tickets.Action {
    const i = switch (e.what) {
        .need => |i| i,
        else => return null,
    };
    for (b.needsYou()[i].actions) |action| if (action.argv != null and action.needs == null) return action;
    return null;
}

/// Enter on a ticket in flight: to the Claude building it, or on a stalled one with no Claude a
/// new start; a ticket in the pipeline opens its card.
pub fn goNow(app: *App, item: tickets.NowItem) !void {
    const pane = if (item.holder()) |held| (if (app.paneWindow(held) != null) held else null) else null;
    const building = std.mem.eql(u8, item.state, "building");
    if (pane) |held| if (building or item.stalled != null) return app.openClaude(held);
    if (item.stalled != null) return app.tellBabylon("babylon start {d}", .{item.ticket});
    if (!building) _ = try app.openDetail(item.ticket);
}

/// `d` on a goal: babylon drives towards it.
pub fn drive(app: *App, epic: u32) !void {
    app.dirty = true;
    try app.tellBabylon("babylon drive {d}", .{epic});
}

/// Whether Making draws its review pane now.
pub fn reviewShown(app: *App) bool {
    if (app.home == null or tabShown(app) != .making) return false;
    var sheet: sheets.Sheet = undefined;
    if (!planSheet(app, &sheet)) return false;
    const lay = draw_tabs.makingLayout(app, &sheet) orelse return false;
    return lay.review != null;
}

const ReviewPick = struct { ticket: u32, comment: ?review_mod.Comment };

/// The ticket the review pane's keys act on and the comment picked in it, when it has any.
fn reviewPicked(app: *App) ?ReviewPick {
    const loaded = app.review.shownFor() orelse return null;
    if (loaded.shown.len == 0) return null;
    var arena: std.heap.ArenaAllocator = .init(app.gpa);
    defer arena.deinit();
    const built = review_mod.build(arena.allocator(), loaded, 60, app.epoch) catch return null;
    return .{
        .ticket = review_mod.pickedTicket(&built, loaded, app.review.pick) orelse loaded.shown[loaded.shown.len - 1].id,
        .comment = review_mod.picked(&built, loaded, app.review.pick),
    };
}

/// A key with the review pane lit: `j` `k` pick a comment, PgUp and PgDn scroll, space opens it
/// whole, `c` closes it, `R` replies, `C` `Q` `F` add a comment at its file and line, `h` goes
/// back to the list. False for a key that is not the pane's.
fn reviewKey(app: *App, key: []const u8) !bool {
    const view = &app.home.?;
    const rev = &app.review;
    const is = anyKey;
    app.dirty = true;
    if (rev.whole) {
        if (isBack(key) or is(key, &.{ " ", "\r" })) rev.whole = false else if (isDown(key)) rev.whole_scroll += 1 else if (isUp(key)) rev.whole_scroll -|= 1;
        return true;
    }
    if (is(key, &.{ "h", "\x1b[D", "\x1bOD", "\x1b" })) {
        view.review_focus = false;
        return true;
    }
    if (is(key, &.{page_down})) {
        rev.scroll += rev.page;
        return true;
    }
    if (is(key, &.{page_up})) {
        rev.scroll -|= rev.page;
        return true;
    }
    if (isDown(key)) {
        rev.pick += 1;
        rev.follow = true;
        return true;
    }
    if (isUp(key)) {
        rev.pick -|= 1;
        rev.follow = true;
        return true;
    }
    const at = reviewPicked(app) orelse return false;
    if (is(key, &.{" "})) {
        if (at.comment == null) return true;
        rev.whole = true;
        rev.whole_scroll = 0;
        return true;
    }
    if (is(key, &.{"c"})) {
        const c = at.comment orelse return true;
        if (!c.open()) return true;
        var id: [16]u8 = undefined;
        const said = std.fmt.bufPrint(&id, "{d}", .{c.id}) catch return true;
        _ = try app.runMarked("sent", &.{ "babylon", "comment-close", said }, false, null);
        rev.asked_at = app.epoch - 8;
        return true;
    }
    if (is(key, &.{"R"})) {
        const c = at.comment orelse return true;
        var target: [32]u8 = undefined;
        _ = app.openWords(std.fmt.bufPrint(&target, reply_prefix ++ "{d}", .{c.id}) catch return true);
        return true;
    }
    if (is(key, &.{ "C", "Q", "F" })) {
        rev.at_len = 0;
        if (at.comment) |c| if (c.file) |file| if (file.len <= rev.at_buf.len) {
            @memcpy(rev.at_buf[0..file.len], file);
            rev.at_len = file.len;
            rev.at_line = c.line orelse 0;
        };
        openComment(app, at.ticket, if (is(key, &.{"Q"})) "--must-answer" else if (is(key, &.{"F"})) "--must-change" else "");
        return true;
    }
    return false;
}

const reply_prefix = "reply:";

/// Enter on a reply's words line: `babylon comment-reply ID WORDS`, which opens the comment again.
pub fn sendReply(app: *App, prompt: menu.Prompt) !void {
    if (prompt.len == 0) return;
    _ = try app.runMarked("sent", &.{ "babylon", "comment-reply", prompt.item()[reply_prefix.len..], prompt.text() }, false, null);
    app.review.asked_at = app.epoch - 8;
}

const comment_prefix = "comment:";

/// A words line for the human's comment on ticket `id`, which `flag` (`--must-answer`,
/// `--must-change` or none) marks.
fn openComment(app: *App, id: u32, flag: []const u8) void {
    var target: [32]u8 = undefined;
    const item = std.fmt.bufPrint(&target, comment_prefix ++ "{d}:{s}", .{ id, flag }) catch return;
    _ = app.openWords(item);
}

/// Enter on a comment's words line: `babylon comment ID [FLAG] WORDS`. Nothing typed runs nothing.
pub fn sendComment(app: *App, prompt: menu.Prompt) !void {
    if (prompt.len == 0) return;
    const rest = prompt.item()[comment_prefix.len..];
    const colon = std.mem.indexOfScalar(u8, rest, ':') orelse return;
    const flag = rest[colon + 1 ..];
    var argv: [9][]const u8 = undefined;
    var n: usize = 0;
    for ([_][]const u8{ "babylon", "comment", rest[0..colon] }) |word| {
        argv[n] = word;
        n += 1;
    }
    var line_buf: [12]u8 = undefined;
    const rev = &app.review;
    if (rev.at_len > 0) {
        argv[n] = "--file";
        argv[n + 1] = rev.at_buf[0..rev.at_len];
        n += 2;
        if (rev.at_line > 0) {
            argv[n] = "--line";
            argv[n + 1] = std.fmt.bufPrint(&line_buf, "{d}", .{rev.at_line}) catch "1";
            n += 2;
        }
        rev.at_len = 0;
        rev.asked_at = app.epoch - 8;
    }
    if (flag.len > 0) {
        argv[n] = flag;
        n += 1;
    }
    argv[n] = prompt.text();
    n += 1;
    _ = try app.runMarked("sent", argv[0..n], false, null);
}

/// A goal's open steps, or a kept idea's, all moved to `to`: `next`, `todo` or `backlog`.
fn moveGoal(app: *App, epic: u32, to: []const u8) !void {
    app.dirty = true;
    try app.tellBabylon("babylon move-goal {d} --to {s}", .{ epic, to });
}

/// `e` and `x` on an idea's row: a kept idea's text edited in $EDITOR as a card's is, or the
/// idea withdrawn. One with a Claude on it or a draft is left to its own keys.
fn ideaKey(app: *App, row: *const sheets.Row, key: []const u8) !void {
    const idea = app.board.?.plan().?.ideas[row.item];
    if (sheets.Sheet.ideaState(idea) != .idea) return;
    if (anyKey(key, &.{"e"})) return modal_ctl.ticketWindow(app, "babylon edit {d}", .{idea.epic});
    if (anyKey(key, &.{"x"})) ask(app, .withdraw, idea.epic);
}

/// `x` on a backlog row: a line for why it is closed, which Enter sends with the close.
pub fn openClose(app: *App, id: u32) void {
    var prompt: menu.Prompt = .{ .what = .why };
    const said = std.fmt.bufPrint(&prompt.target, "close:{d}", .{id}) catch return;
    prompt.target_len = said.len;
    app.prompt = prompt;
    app.normal = false;
    app.dirty = true;
}

/// `J` `K` on a ticket to do: it moves down or up its repo's order, `babylon move N down|up
/// --repo R`, and the pick goes with it while the next row is one to do.
fn moveTodo(app: *App, sheet: *const sheets.Sheet, row: *const sheets.Row, down: bool) !void {
    const view = &app.home.?;
    const card = app.cardById(row.ticket orelse return) orelse return;
    const repo = card.repo orelse return;
    if (!plainName(repo)) return;
    try app.tellBabylon("babylon move {d} {s} --repo {s}", .{ card.id, if (down) "down" else "up", repo });
    const to = if (down) view.plan_pick + 1 else view.plan_pick -| 1;
    if (sheet.picked(to)) |near| if (near.kind == .todo) {
        view.plan_pick = to;
    };
}

/// A key on a ticket of next, the `at`th: `J` and `K` move it down and up, `x` asks at the foot
/// and a second `x` drops it from next. Each goes through babylon as the human, which marks the ticket as the human's, so the
/// orchestrator moves it only with a proposal. The pick goes with a moved one.
pub fn nextKey(app: *App, at: usize, pick: *usize, key: []const u8) !bool {
    const b = if (app.board) |*b| b else return false;
    const plan = b.next();
    if (at >= plan.len) return false;
    var id: [12]u8 = undefined;
    var place: [12]u8 = undefined;
    const ticket = std.fmt.bufPrint(&id, "{d}", .{plan[at].ticket}) catch return true;
    var said: [24]u8 = undefined;
    const refusal = std.fmt.bufPrint(&said, "next:{d}", .{plan[at].ticket}) catch return true;
    if (anyKey(key, &.{"x"})) {
        ask(app, .drop, plan[at].ticket);
        return true;
    }
    const down = anyKey(key, &.{"J"});
    if (!down and !anyKey(key, &.{"K"})) return false;
    if (if (down) at + 1 >= plan.len else at == 0) return true;
    const to = std.fmt.bufPrint(&place, "{d}", .{if (down) at + 2 else at}) catch return true;
    pick.* = if (down) pick.* + 1 else pick.* -| 1;
    const ran = try app.runNeed(refusal, &.{ "babylon", "next", ticket, "--at", to });
    if (ran) try movedNext(app, plan[at].ticket, at + 1, if (down) at + 2 else at);
    return ran;
}

/// A left click on the plan's head: its auto switch, the scope chip, the orchestrator's state
/// and the menu; under it, the tabs' frame and Needs you.
pub fn planClick(app: *App, m: keys.Mouse) !void {
    if (m.y == 0) {
        if (draw_plan.planAutoSwitch(app)) |at| if (m.x >= at.x and m.x < at.x + at.w) return planAutoClick(app);
        if (win_scope.onChip(app, m.x, m.y)) return win_scope.open(app);
        const orch = orchLink(app);
        if (app.oneColumn() and m.x >= orch.x and m.x < orch.x + orch.w) return app.openDrawer();
        if (draw_plan.planHeadHit(app, m.x)) |hit| switch (hit) {
            .orch => try app.openDrawer(),
            .menu => app.openLeader(.root),
            .unpushed => try win_repos.open(app),
            .claudes => try win_now.open(app),
            .decided => try win_decided.open(app),
            .machine => {},
        };
        return;
    }
    if (draw_swarm.on(app) and draw_swarm.fits(app)) return draw_swarm.click(app, m);
    var sheet: sheets.Sheet = undefined;
    if (m.y < 2 or !planSheet(app, &sheet)) return;
    if (app.grab.refAt(.{ .x = m.x, .y = m.y })) |ref| if (try goToRef(app, ref)) return;
    try draw_tabs.click(app, &sheet, m);
}

/// A click, or ⏎ with the keys on it, goes to the ticket or goal a ref names: a ticket's card
/// opens in place as space on its row does, a goal is gone into. False for one the board lacks.
pub fn goToRef(app: *App, ref: grab_mod.Ref) !bool {
    const look = app.refLook(ref) orelse return false;
    switch (look) {
        .goal => {
            app.home.?.detail = null;
            if (!enterGoal(app, ref.id)) return false;
        },
        else => {
            if (!pickPlanTicket(app, ref.id)) return false;
            _ = try app.openDetail(ref.id);
        },
    }
    app.ref_on = null;
    app.dirty = true;
    return true;
}

/// Making narrowed to goal `id`, over every repo, the pick on its line of the goals panel.
fn enterGoal(app: *App, id: u32) bool {
    const view = &app.home.?;
    showTab(app, .making);
    leaveDeep(view);
    view.making_repo = 0;
    view.making_goal = id;
    var sheet: sheets.Sheet = undefined;
    if (!planSheet(app, &sheet)) return false;
    for (sheet.rows[0..sheet.n]) |row| {
        if (row.kind != .line or row.under != id or tabs.lineRow(row).panel != .goals) continue;
        view.plan_pick = row.pick orelse continue;
        return true;
    }
    return false;
}

/// `#` puts the keys on the next ref drawn, wrapping; with them on one, ⏎ goes to it, space
/// peeks it and esc lets go. Any other key lets go and is the plan's own. Whether it took the key.
pub fn refKey(app: *App, key: []const u8) !bool {
    const n = app.grab.refCount();
    const is = anyKey;
    if (is(key, &.{"#"}) and n > 0) {
        app.ref_on = if (app.ref_on) |at| (at + 1) % n else 0;
        app.dirty = true;
        return true;
    }
    const at = app.ref_on orelse return false;
    if (at >= n) {
        app.ref_on = null;
        app.dirty = true;
        return false;
    }
    if (is(key, &.{"\r"})) {
        if (!try goToRef(app, app.grab.refNth(at).?)) app.ref_on = null;
        return true;
    }
    if (is(key, &.{" "})) {
        if (app.refLook(app.grab.refNth(at).?)) |look| {
            app.look = look;
            app.look_drawn = app.now;
            app.dirty = true;
        }
        return true;
    }
    app.ref_on = null;
    app.dirty = true;
    return is(key, &.{"\x1b"});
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
    app.report_until = app.now + app.undo_ms;
    app.next_undo = .{ .ticket = ticket, .at = was, .until = app.report_until };
    app.dirty = true;
}

/// Takes `ticket` out of next, through babylon, and says so in the foot with `u` to put it back
/// at the place it had.
fn dropNext(app: *App, ticket: u32) !void {
    const b = if (app.board) |*b| b else return;
    const at = for (b.next(), 0..) |item, at| {
        if (item.ticket == ticket) break at;
    } else return;
    var id: [12]u8 = undefined;
    var said: [24]u8 = undefined;
    const number = std.fmt.bufPrint(&id, "{d}", .{ticket}) catch return;
    const refusal = std.fmt.bufPrint(&said, "next:{d}", .{ticket}) catch return;
    if (!try app.runNeed(refusal, &.{ "babylon", "next", number, "--drop" })) return;
    var line: [56]u8 = undefined;
    app.clearReportSaid();
    app.report_said = try app.gpa.dupe(u8, std.fmt.bufPrint(&line, "dropped #{d} from next — u to undo", .{ticket}) catch "dropped · u undo");
    app.report_failed = false;
    app.report_until = app.now + app.undo_ms;
    app.next_undo = .{ .ticket = ticket, .at = at + 1, .until = app.report_until };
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

pub fn toggleAuto(app: *App) !void {
    try app.tellBabylon("babylon auto {s}", .{if (app.auto() == null) "on" else "off"});
}

/// The todo card picked put in next at its top, or at its bottom once its why is typed.
pub fn toNext(app: *App, id: u32, top: bool) !void {
    if (!top) {
        _ = app.openWhy(id, "");
        return;
    }
    try app.tellBabylon("babylon next {d} --at 1", .{id});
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
