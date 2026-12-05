//! arena's mouse: where a press, a drag and the wheel land on the strip, the overview, the board and the pane under the pointer.
const std = @import("std");
const vt = @import("ghostty-vt");
const layout = @import("layout.zig");
const keys = @import("keys.zig");
const menu = @import("menu.zig");
const sheets = @import("plan.zig");
const grab_mod = @import("grab.zig");
const model = @import("model.zig");
const Pane = model.Pane;
const Window = model.Window;
const Session = model.Session;
const win_feed = @import("win_feed.zig");
const win_repos = @import("win_repos.zig");
const win_decided = @import("win_decided.zig");
const win_landing = @import("win_landing.zig");
const win_session = @import("win_session.zig");
const keybar = @import("keybar.zig");
const win_into = @import("win_into.zig");
const win_move = @import("win_move.zig");
const win_foot = @import("win_foot.zig");
const win_top = @import("win_top.zig");
const win_scope = @import("win_scope.zig");
const app_mod = @import("app.zig");
const plan_ctl = @import("plan_ctl.zig");
const draw_tabs = @import("draw_tabs.zig");
const lane_ctl = @import("lane_ctl.zig");
const modal_ctl = @import("modal_ctl.zig");
const App = app_mod.App;
const Spot = App.Spot;
const ThumbDrop = App.ThumbDrop;
const Name = App.Name;
const Drop = App.Drop;
const Line = App.Line;
const ModalButton = App.ModalButton;
const max_tabs = app_mod.max_tabs;
const thumb_w = App.thumb_w;
const thumb_h = App.thumb_h;
const tabWidths = App.tabWidths;

/// Wheel and swipe steps that move between windows or sessions are taken this far apart.
const nav_gap_ms = 150;

/// A sideways swipe steps once it has gone this many wheel events one way.
const swipe_events = 3;

/// What ends a word picked by two clicks.
const word_ends = [_]u21{ ' ', '\t', '\'', '"', '`', '|', '│', ':', ';', ',', '(', ')', '[', ']', '{', '}', '<', '>', '$' };

/// Two clicks on a name this close together ask to rename it.
const double_click_ms = 400;

/// The mouse at home: a box over the plan takes the click, as a key would; on the drawer a click
/// focuses it, as one on any window out of focus, and the wheel, or anything once it is
/// focused, is the drawer's; else it is the plan's.
pub fn homeMouse(app: *App, m: keys.Mouse) !bool {
    if (app.drag != .none) return false;
    if (app.board == null) return true;
    if (m.leftPress() and m.y + 1 == app.view_h and m.x >= app.term_w - app.view_w and app.next_undo != null and app.report_said != null) {
        if (try plan_ctl.undoNext(app)) return true;
    }

    const view = &app.home.?;
    if (m.leftPress()) plan_ctl.markPlace(app);
    if (m.leftPress()) if (@import("rollup.zig").builderUnder(m.x, m.y)) |pane| {
        try app.openClaude(pane);
        return true;
    };
    if (m.leftPress()) if (@import("rollup.zig").stepUnder(m.x, m.y)) |id| if (try plan_ctl.pickStep(app, id)) return true;
    if (!view.boxed()) view.aside = false;
    // a card open beside the column stays; a press on the column's rows gives the column the keys
    if (view.boxed() and m.leftPress() and m.y < app.view_h and m.x >= app.term_w - app.view_w and app.sideShown() and !view.aside) {
        view.focus = .orchestrator;
        view.aside = true;
        app.normal = false;
        app.drag = .focus;
        app.dirty = true;
        return true;
    }
    if (view.aside and view.boxed() and m.x >= app.term_w - app.view_w and app.sideShown()) {
        // a plan action by key can have put the focus back on the board without clearing aside
        if (m.leftPress()) {
            view.focus = .orchestrator;
            app.dirty = true;
        }
        return false;
    }
    if (m.x >= app.term_w - app.view_w and app.sided() and !view.boxed()) {
        if (m.y >= app.view_h) {
            if (m.leftPress() and m.y == app.view_h) if (@import("draw_strip.zig").hintAt(app, m.x)) |key| switch (key) {
                .plan => if (app.drawerOpen()) try app.closeDrawer() else {
                    view.focus = .plan;
                    app.dirty = true;
                },
                .type => {
                    app.normal = false;
                    app.dirty = true;
                },
                .menu => app.openLeader(.root),
            };
            return true;
        }
        if (m.leftPress() and try win_foot.click(app, m)) return true;
        if (m.leftPress()) if (app.grab.refAt(.{ .x = m.x, .y = m.y })) |ref| if (try plan_ctl.goToRef(app, ref)) return true;
        if (try win_top.mouse(app, m)) return true;
        if (m.leftPress() and try win_feed.click(app, m)) return true;

        if (app.sideShown() and (app.sideFocused() or m.wheel())) return false;
        if (m.leftPress()) {
            view.focus = .orchestrator;
            app.drag = .focus;
            app.dirty = true;
        }
        return true;
    }
    // dropped after the press, so the click lands on the rows the wheel left drawn
    defer if (m.leftPress()) {
        app.wheel_top = @splat(null);
    };
    if (m.leftPress()) {
        view.focus = .plan;
        view.aside = false;
    }
    if (m.wheel()) {
        const over = if (app.columnRect()) |rect| rect.contains(m.x, m.y) else false;
        if (view.claude != null and !view.claude_diff and !m.sideways() and over) {
            if (app.paneById(view.claude.?)) |pane| {
                if (pane.term.screens.active_key == .alternate) try wheelToColumnPane(app, m, pane) else {
                    pane.term.scrollViewport(.{ .delta = if (m.code & 1 == 0) -3 else 3 });
                    app.dirty = true;
                }
            }
            return true;
        }
        if (!m.sideways() and !view.boxed() and @import("draw_tabs.zig").wheelOver(app, m)) return true;
        if (navStep(app)) try app.homeKey(if (m.code & 1 == 0) "k" else "j");
        return true;
    }
    if (view.scope_open and m.hover()) app.dirty = true;
    if (!m.leftPress()) return true;
    app.dirty = true;
    if (view.scope_open) {
        win_scope.click(app, m);
        return true;
    }
    const open = &app.home.?;
    // a box over the plan takes the click, so nothing hidden under it is pressed
    if (open.boxed()) {
        if (open.goal_open) {
            try plan_ctl.goalClick(app, m);
            return true;
        }
        if (open.into != null) {
            try win_into.click(app, m);
            return true;
        }
        if (open.draft != null) {
            try plan_ctl.draftClick(app, m);
            return true;
        }
        if (open.settings_pick != null) {
            try plan_ctl.settingsClick(app, m);
            return true;
        }
        if (open.claude != null) if (app.columnRect()) |rect| {
            if (m.y == rect.y and m.x + 4 >= rect.x + rect.w and m.x + 2 <= rect.x + rect.w) {
                app.closeClaude();
            } else if (m.y == rect.y and m.x >= rect.x + 5) {
                try app.sessionPathClick(rect, m.x);
                return true;
            }
            if (rect.contains(m.x, m.y)) {
                // its frame is a cell narrower and a row taller than `rect`: the foot is inside it
                var foot_keys: [6]keybar.Key = undefined;
                const foot_press = if (m.y == rect.y + rect.h - 1 and m.x >= rect.x + 3)
                    win_session.foot(app, app.sessionCard(), &foot_keys).pressAt(m.x - (rect.x + 3))
                else
                    null;
                if (m.y == rect.y + 2) {
                    if (app.normal) try app.paneColumnKey("\r");
                } else if (foot_press) |press| {
                    try app.paneColumnKey(press);
                } else if (m.y > rect.y + 2 and m.x > rect.x and m.x + 2 < rect.x + rect.w and !app.inSessionPanel(rect, m.x, m.y)) {
                    // typing scrolls to the bottom; a press that may begin a drag must not
                    app.normal = false;
                    app.dirty = true;
                }
                return true;
            }
        };
        // a press outside the embedded session leaves it and acts on what it hit
        if (open.claude != null) if (app.columnRect()) |rect| if (!rect.contains(m.x, m.y)) {
            app.closeClaude();
            if (!open.boxed()) try plan_ctl.planClick(app, m);
            return true;
        };
        if ((open.repos and open.detail == null) or open.claudes or open.decided or open.landing) if (app.columnRect()) |rect| {
            if (rect.contains(m.x, m.y)) {
                if (open.repos) try win_repos.click(app, m);
                if (open.decided) try win_decided.click(app, m);
                if (open.landing) try win_landing.click(app, m);
                return true;
            }
        };
        if (open.item_open) if (app.columnRect()) |rect| {
            var items: [16]ModalButton = undefined;
            for (app.itemButtons(&items)) |button| if (button.hit(m.x, m.y)) {
                try app.pressItem(button.action);
                return true;
            };
            if (rect.contains(m.x, m.y)) return true;
        };
        if (modal_ctl.modalRect(app)) |rect| {
            var modal: [48]ModalButton = undefined;
            for (modal_ctl.modalButtons(app, &modal)) |button| if (button.hit(m.x, m.y)) {
                try modal_ctl.pressModal(app, button.action);
                return true;
            };
            if (app.workbench() and !open.gate and m.y == rect.y and m.x + 4 >= rect.x + rect.w and m.x + 2 <= rect.x + rect.w) {
                open.detail = null;
                return true;
            }
            if (open.gate and m.y > rect.y and m.y <= rect.y + app_mod.gate_stages.len and m.x > rect.x and m.x + 1 < rect.x + rect.w) {
                try modal_ctl.pressModal(app, .{ .gate_step = @intCast(m.y - rect.y - 1) });
                return true;
            }
            if (app.grab.refAt(.{ .x = m.x, .y = m.y })) |ref| if (try plan_ctl.goToRef(app, ref)) return true;
            if (rect.contains(m.x, m.y)) return true;
        }
        // the row is found in the layout drawn, with the column open: closing it widens the plan
        const reopens = open.detail != null or app.itemNeed() != null;
        var sheet: sheets.Sheet = undefined;
        const under: ?sheets.Row = if (m.y >= 2 and plan_ctl.planSheet(app, &sheet)) if (plan_ctl.planRowAt(app, &sheet, m.x, m.y) orelse @import("draw_tabs.zig").listRowAt(app, &sheet, m.x, m.y)) |at| sheet.rows[at] else null else null;
        // a press on bare board is a focus change: only the help and legend, which hold no place, close
        if (under == null) {
            open.help = false;
            open.legend = false;
            return true;
        }
        const other = if (under) |row| row.kind == .need and !win_move.isOpen(app, row) else false;
        const was = open.detail;
        open.help = false;
        open.legend = false;
        open.detail = null;
        open.item_open = false;
        open.repos = false;
        open.claudes = false;
        open.decided = false;
        open.landing = false;
        if (open.claude != null) app.dropOwned();
        open.claude = null;
        open.giving = null;
        // a click on another Your move item opens it in the closed one's place
        if (reopens and other) {
            const row = under.?;
            open.plan_pick = row.pick orelse return true;
            try win_move.open(app, &row);
        }
        // and one on another thing of the rail opens that thing's card in its place
        if (was != null and !other) if (under) |row| if (row.win == .rail) {
            open.plan_pick = row.pick orelse return true;
            if (row.ticket) |id| if (id != was.?) {
                _ = try app.openDetail(id);
            };
        };
        return true;
    }
    try plan_ctl.planClick(app, m);
    return true;
}

/// The mouse in the overview: a click on a picture goes to its window; a picture dragged
/// onto another takes its place, in whichever session, and onto the rest of a session's
/// row goes to that session's end; a click anywhere else closes the overview; and the
/// wheel moves between sessions.
fn overviewMouse(app: *App, m: keys.Mouse) !void {
    if (m.wheel()) {
        if (navStep(app)) try app.overviewKey(if (m.code & 1 == 0) "k" else "j");
        return;
    }
    if (app.drag == .thumb) {
        app.dirty = true;
        if (m.motion() and !m.hover()) return;
        const id = app.drag.thumb;
        const drop = overviewDrop(app);
        app.drag = .none;
        if (m.release) try dropThumb(app, id, drop orelse return);
        return;
    }
    if (!m.leftPress() and !m.rightPress()) return;
    app.dirty = true;
    if (m.leftPress()) if (thumbUnder(app, m.x, m.y)) |spot| {
        app.drag = .{ .thumb = app.sessions.items[spot.session].wins.items[spot.win].id };
        return;
    };
    app.overview = null;
}

/// The window whose picture in the overview is at (`x`, `y`) of the terminal.
pub fn thumbUnder(app: *const App, x: u16, y: u16) ?Spot {
    for (app.sessions.items, 0..) |s, si| for (s.wins.items, 0..) |_, wi| {
        const at = app.thumbAt(.{ .session = si, .win = wi }) orelse continue;
        if (x >= at.x and x < at.x + thumb_w and y >= at.y and y < at.y + thumb_h) return .{ .session = si, .win = wi };
    };
    return null;
}

pub fn overviewDrop(app: *const App) ?ThumbDrop {
    if (app.drag != .thumb) return null;
    const at = app.pointer;
    if (thumbUnder(app, at.x, at.y)) |spot| return .{ .session = spot.session, .win = spot.win };
    if (at.x < app.term_w - app.view_w) return null;
    for (app.sessions.items, 0..) |_, si| {
        const row = app.overviewRow(si) orelse continue;
        if (at.y >= row and at.y <= row + thumb_h) return .{ .session = si, .win = null };
    }
    return null;
}

/// The window `id`, held by its picture, was let go on `drop`: on its own picture that
/// was a click, and goes to it.
fn dropThumb(app: *App, id: u32, drop: ThumbDrop) !void {
    const to = app.sessions.items[drop.session];
    for (app.sessions.items) |s| for (s.wins.items, 0..) |win, from| {
        if (win.id != id) continue;
        const onto = drop.win orelse {
            if (s != to) try app.sendWin(s, from, to, null);
            return;
        };
        if (s != to) return app.sendWin(s, from, to, to.wins.items[onto].id);
        if (onto != from) return app.moveWin(s, from, onto);
        app.overview = null;
        return jumpTo(app, s, from);
    };
}

/// Whether the pointer at cell `cx` of the foot row is on its windows, which then show their
/// names: on a tab once they are shown, else anywhere but a button.
fn overDots(app: *const App, cx: usize) bool {
    const s = app.cur() orelse return false;
    var widths: [max_tabs]usize = undefined;
    const tabs = tabWidths(s, &widths);
    if (app.over_dots and tabs.len > 0 and layout.tabAt(app.view_w, tabs, cx) != null) return true;
    return switch (footPart(app, cx) orelse layout.FootHit{ .window = 0 }) {
        .home, .go, .menu => false,
        .window => true,
    };
}

/// What of the foot row is at its cell `cx`: a button, or a window's dot.
fn footPart(app: *const App, cx: usize) ?layout.FootHit {
    const s = app.cur() orelse return null;
    return layout.footAt(app.view_w, s.wins.items.len, cx);
}

/// Goes to a window of any session.
pub fn jumpTo(app: *App, s: *Session, index: usize) !void {
    if (s.id == app.current) return app.focusTo(index);
    s.focus = index;
    try app.send(.ignore, "select-window -t @{d}", .{s.wins.items[index].id});
    try app.sessionTo(app.sessionIndex(s.id) orelse return);
}

/// Whether this click on a name is the second of a pair.
fn doubleClick(app: *App, name: Name) bool {
    const again = std.meta.eql(app.clicked, @as(?Name, name)) and app.now - app.clicked_at < double_click_ms;
    app.clicked = if (again) null else name;
    app.clicked_at = app.now;
    return again;
}

/// The held button moved to `m`, or let go, wherever the pointer is by then.
pub fn dragTo(app: *App, m: keys.Mouse) !void {
    const s = app.cur() orelse {
        app.drag = .none;
        return;
    };
    if (m.release or !m.motion() or m.hover()) {
        const held = app.drag;
        const drop = dropAt(app);
        app.drag = .none;
        app.dirty = true;
        switch (held) {
            .select => |from| if (app.paneById(from.pane)) |pane| try app.copy(pane),
            .title => |id| if (m.release) try dropWindow(app, s, id, drop),
            .card => |from| if (m.release) if (draw_tabs.lanesDrop(app, m, from)) |to| try lane_ctl.drop(app, from, to),
            else => {},
        }
        return;
    }
    const ox: i32 = app.term_w - app.view_w;
    switch (app.drag) {
        .none, .thumb, .focus => {},
        .card => app.dirty = true,
        // Past the pane's top or bottom the history scrolls under the pointer.
        .select => |from| {
            const pane = app.paneById(from.pane) orelse return;
            const screen = pane.term.screens.active;
            const left = ox + app.colX(s, s.focus) - s.scroll + 1 + pane.x;
            const x = std.math.clamp(m.x - left, 0, pane.term.cols - 1);
            var y = @as(i32, m.y) - app.winTop(s, s.focus) - pane.y;
            if (y < 0 or y >= pane.term.rows) pane.term.scrollViewport(.{ .delta = if (y < 0) -1 else 1 });
            y = std.math.clamp(y, 0, pane.term.rows - 1);
            const end = screen.pages.pin(.{ .viewport = .{ .x = @intCast(x), .y = @intCast(y) } }) orelse return;
            const start = if (screen.selection) |sel|
                sel.start()
            else
                screen.pages.pin(.{ .viewport = .{ .x = from.x, .y = from.y } }) orelse return;
            try screen.select(vt.Selection.init(start, end, false));
            app.dirty = true;
        },
        .divider => |*line| {
            const win = s.focused() orelse return;
            const pane = for (win.panes.items) |pane| {
                if (pane.id == line.pane) break pane;
            } else {
                app.drag = .none;
                return;
            };
            const inside = ox + app.colX(s, s.focus) - s.scroll + 1;
            const want: i32 = if (line.upright) m.x - inside - pane.x else @as(i32, m.y) - app.winTop(s, s.focus) - pane.y;
            if (want < 1 or want == line.asked) return;
            line.asked = want;
            const axis: u8 = if (line.upright) 'x' else 'y';
            try app.send(.ignore, "resize-pane -t %{d} -{c} {d}", .{ pane.id, axis, want });
        },
        // Nothing moves until it is let go: where it would go is drawn.
        .title => app.dirty = true,
    }
}

/// Card `id` let go on the way back to the plan: a todo card joins next at its bottom, and
/// its why is asked at the foot, as `n` does; one already there is moved to the bottom.
fn dropOnNext(app: *App, id: u32) !void {
    const card = app.cardById(id) orelse return;
    if (card.status != .todo) return app.reportAnswered("no only a todo card goes in next");
    const queue = app.board.?.next();
    var at = queue.len + 1;
    for (queue) |item| if (item.ticket == id) {
        at = queue.len;
        break;
    };
    var number: [12]u8 = undefined;
    var place: [12]u8 = undefined;
    var said: [24]u8 = undefined;
    const ticket = std.fmt.bufPrint(&number, "{d}", .{id}) catch return;
    const here = std.fmt.bufPrint(&place, "{d}", .{at}) catch return;
    const refusal = std.fmt.bufPrint(&said, "next:{d}", .{id}) catch return;
    _ = try app.runNeed(refusal, &.{ "babylon", "next", ticket, "--at", here });
    if (at > queue.len) _ = app.openWhy(id, "");
}

pub fn dropAt(app: *const App) Drop {
    if (app.drag != .title) return .none;
    const s = app.cur() orelse return .none;
    const ox = app.term_w - app.view_w;
    if (app.pointer.x < ox) return .none;
    const hit = app.colAt(s, @as(i32, app.pointer.x) - ox + s.scroll) orelse return .none;
    return if (s.wins.items[hit.index].id == app.drag.title) .none else .{ .column = hit.index };
}

fn dropWindow(app: *App, s: *Session, id: u32, drop: Drop) !void {
    const from = for (s.wins.items, 0..) |win, index| {
        if (win.id == id) break index;
    } else return;
    // a press that moved a window was not the first of two on its name
    if (drop != .none) app.clicked = null;
    switch (drop) {
        .none => {},
        .column => |to| try app.moveWin(s, from, to),
    }
}

pub fn lineAt(app: *const App, x: u16, y: u16) ?Line {
    const s = app.cur() orelse return null;
    const ox = app.term_w - app.view_w;
    if (x < ox or y == 0 or y + 1 >= app.view_h or app.yoff != 0) return null;
    const hit = app.colAt(s, @as(i32, x) - ox + s.scroll) orelse return null;
    const win = s.wins.items[hit.index];
    if (hit.index != s.focus or hit.cx == 0 or hit.cx == app.colW(s, win) - 1) return null;
    const tx = hit.cx - 1;
    const top = app.winTop(s, hit.index);
    if (y < top) return null;
    const ty = y - top;
    if (win.paneAt(tx, ty) != null) return null;
    if (tx > 0) if (win.paneAt(tx - 1, ty)) |before| return .{ .pane = before.id, .upright = true };
    if (ty > 0) if (win.paneAt(tx, ty - 1)) |above| return .{ .pane = above.id, .upright = false };
    return null;
}

/// Has the terminal show the pointer as what it is over, or holds, can be dragged: by
/// name, as OSC 22 takes them.
fn pointAs(app: *App, m: keys.Mouse) !void {
    const upright: ?bool = switch (app.drag) {
        .divider => |line| line.upright,
        .none => if (app.overlay()) null else if (lineAt(app, m.x, m.y)) |line| line.upright else null,
        else => null,
    };
    const shape: []const u8 = if (upright) |is| (if (is) "ew-resize" else "ns-resize") else "default";
    if (shape.ptr == app.shape.ptr) return;
    app.shape = shape;
    app.shape_due = true;
    app.dirty = true;
}

/// True when a wheel or swipe step may move between windows or sessions: they come in
/// bursts, and each burst is one step.
fn navStep(app: *App) bool {
    if (app.now - app.nav_at < nav_gap_ms) return false;
    app.nav_at = app.now;
    return true;
}

/// A sideways swipe steps one window, once it has gone `swipe_events` one way with no up or
/// down among them, and no more however long its momentum runs.
fn swipe(app: *App, by: i32) !void {
    if (app.now - app.sideways_at >= nav_gap_ms) {
        app.sideways_run = 0;
        app.swiped = false;
    }
    app.sideways_at = app.now;
    // A trackpad's swipe up or down drifts, and the sideways events among its own are not steps.
    if (app.now - app.vertical_at < nav_gap_ms) {
        app.sideways_run = 0;
        return;
    }
    if (app.sideways_run * by < 0) app.sideways_run = 0;
    app.sideways_run += by;
    if (app.swiped or @abs(app.sideways_run) < swipe_events) return;
    app.swiped = true;
    try app.focusBy(by);
}

/// The mouse over the text of the window drawn over the rest: a drag selects, and copies on
/// let go; in a modal a second press on the same cell picks its word, a third its line (in
/// Plan's windows a repeated press is a repeated click). A first press is still the press of
/// what is under it. Whether the event was the selection's.
pub fn grabMouse(app: *App, m: keys.Mouse) !bool {
    const g = &app.grab;
    if (g.n_areas == 0 or (!g.modal and (app.menu != null or app.prompt != null or app.popup != null))) {
        g.pressed = null;
        g.dragging = false;
        return false;
    }
    const at: grab_mod.Point = .{ .x = m.x, .y = m.y };
    if (m.leftPress()) g.active = g.paneAt(at) orelse g.active;
    const area = g.areas[g.active];
    if (g.dragging) {
        if (m.release or m.hover()) {
            g.dragging = false;
            try copyPicked(app);
        } else if (m.motion()) {
            g.sel.?.to = area.clamp(at);
        }
        app.dirty = true;
        return true;
    }
    if (m.leftPress()) {
        g.pressed = null;
        if (g.sel != null) {
            g.sel = null;
            app.dirty = true;
        }
        if (g.paneAt(at) == null) return false;
        const clicks = g.press(app.now, at);
        if (clicks == 1 or !g.modal or win_repos.hovered(app, at.x, at.y) != 0) {
            g.pressed = at;
            return false;
        }
        g.sel = (if (clicks == 2) g.word(at) else g.wholeLine(at)) orelse return false;
        g.held_valid = false;
        try copyPicked(app);
        app.dirty = true;
        return true;
    }
    if (g.pressed) |from| {
        if (m.release) g.pressed = null else if (m.motion() and !m.hover() and !m.wheel() and app.drag == .none and (at.x != from.x or at.y != from.y)) {
            g.dragging = true;
            g.pressed = null;
            g.sel = .{ .from = from, .to = area.clamp(at) };
            g.held_valid = false;
            app.dirty = true;
            return true;
        }
    }
    return false;
}

fn copyPicked(app: *App) !void {
    const text = try app.grab.read(app.gpa, app.grab.sel orelse return);
    defer app.gpa.free(text);
    try app.copyText(text);
}

/// A right click nothing else took opens the menu; with the menu open, a click picks from it
/// or, outside it, closes it.
/// A left press while a Claude's popup is open is the popup's: on a key of its foot it presses
/// that key, elsewhere in its box it does nothing, and outside it closes the popup. None reaches
/// the strip under it, where it would make insert and leave the keys in another pane.
fn popupClick(app: *App, m: keys.Mouse) !void {
    const draw_popup = @import("draw_popup.zig");
    app.dirty = true;
    const rect = draw_popup.popupRect(app) orelse return app.closePopup();
    if (m.x < rect.x or m.x >= rect.x + rect.w or m.y < rect.y or m.y >= rect.y + rect.h) return app.closePopup();
    if (app.popup.?.mode != .view or m.y != rect.y + rect.h - 1) return;
    if (draw_popup.footKey(rect, m.x)) |key| try app.popupKey(key);
}

/// A left click that opens a session's view in the column leaves it in insert, its input
/// focused: the click already said where the keys go.
pub fn onMouse(app: *App, m: keys.Mouse) !void {
    const before = if (app.home) |view| view.claude else null;
    try mouseIn(app, m);
    if (!m.leftPress()) return;
    const view = app.home orelse return;
    const opened = view.claude orelse return;
    if (before == opened) return;
    app.normal = false;
    app.dirty = true;
}

fn mouseIn(app: *App, m: keys.Mouse) !void {
    app.pointer = .{ .x = m.x, .y = m.y };
    if (app.popup != null and app.prompt == null and m.leftPress()) return popupClick(app, m);
    if (try grabMouse(app, m)) return;
    if (m.leftPress() and app.menu == null and app.prompt == null and app.overview == null) {
        // with the board open, where a click puts the keys is the board's to say: a click on
        // its chrome must not leave the focused column in normal mode, drawn as insert
        if (app.paneClick(m)) {
            app.normal = false;
        } else if (app.home == null) app.normal = true;
        app.dirty = true;
    }
    try pointAs(app, m);
    if (m.hover()) {
        app.hoverLook(m);
    } else if (m.leftPress() or m.rightPress()) {
        app.lookAway();
    }
    const over_dots = m.y == app.view_h and m.x >= app.term_w - app.view_w and overDots(app, m.x - (app.term_w - app.view_w));
    if (over_dots != app.over_dots) {
        app.over_dots = over_dots;
        app.dirty = true;
    }
    if (app.overview != null) return overviewMouse(app, m);
    if (app.prompt) |prompt| if (prompt.multiline()) {
        if (m.leftPress()) try app.wordsClick(prompt, m);
        return;
    };
    if (app.home != null) if (try homeMouse(app, m)) return;
    if (app.prompt) |*prompt| {
        if (!m.leftPress() and !m.rightPress()) return;
        app.dirty = true;
        const at = app.box(prompt.height());
        const first = at.y + menu.Prompt.list_row;
        const wide = app.switcherW();
        const listed = prompt.what == .jump and m.leftPress() and m.x > at.x and m.x + 1 < at.x + wide and
            m.y >= first and m.y < first + menu.jump_rows;
        if (!listed) {
            if (prompt.what == .words or prompt.what == .why or prompt.what == .tried or prompt.what == .setting) app.endWords() else {
                app.prompt = null;
            }
            return;
        }
        prompt.selected = prompt.top() + m.y - first;
        return app.commit();
    }
    if (app.menu) |picked| {
        if (!m.leftPress() and !m.rightPress()) return;
        const open = app.menuFit(picked);
        const at = app.menuBox(open.height());
        const inside = m.x >= at.x and m.x < at.x + open.boxWidth() and m.y >= at.y and m.y < at.y + open.height();
        try app.menuResult(if (inside and m.leftPress()) open.click(m.x - at.x, m.y - at.y) else .close);
        return;
    }
    if (!try mouseHit(app, m) and m.rightPress()) app.openLeader(.root);
}

/// Whether the mouse event was for something. On the strip: a click goes to that window, dot
/// or pane; a title is dragged onto another column, clicked twice to
/// rename its window, middle clicked to close it; the line between panes is dragged to
/// resize them; a sideways wheel steps through windows; and anything inside a pane is its
/// program's or scrolls it, but for a shift drag, which selects, a middle click, which
/// pastes the primary selection, and a hover.
fn mouseHit(app: *App, m: keys.Mouse) !bool {
    const ox = app.term_w - app.view_w;
    if (m.wheel() and !m.sideways()) app.vertical_at = app.now;
    if (app.drag != .none and !m.wheel()) {
        try dragTo(app, m);
        return true;
    }
    if (m.x < ox) return m.wheel() or m.leftPress();
    const s = app.cur() orelse return false;
    if (app.yoff != 0) return false;
    if (m.y == app.view_h) {
        if (m.wheel() and !m.sideways()) {
            if (navStep(app)) try app.focusBy(if (m.code & 1 == 0) -1 else 1);
            return true;
        }
        var widths: [max_tabs]usize = undefined;
        const tabs = tabWidths(s, &widths);
        const tab = if (app.over_dots and tabs.len > 0) layout.tabAt(app.view_w, tabs, m.x - ox) else null;
        const part = if (tab) |at| layout.FootHit{ .window = at } else footPart(app, m.x - ox) orelse return false;
        if (!m.leftPress()) return false;
        switch (part) {
            .home => try app.goHome(),
            .go => app.openSwitcher(),
            .menu => app.openLeader(.root),
            .window => |at| try app.focusTo(at),
        }
        return true;
    }
    if (m.sideways()) {
        try swipe(app, if (m.code & 1 == 0) -1 else 1);
        return true;
    }
    if (m.leftPress()) if (lineAt(app, m.x, m.y)) |line| {
        app.drag = .{ .divider = .{ .pane = line.pane, .upright = line.upright } };
        return true;
    };
    const hit = app.colAt(s, @as(i32, m.x) - ox + s.scroll) orelse return false;
    const index = hit.index;
    const cx = hit.cx;
    const win = s.wins.items[index];
    const col_w = app.colW(s, win);
    const focused = index == s.focus;
    if (m.y == 0 and m.middlePress()) {
        try app.focusTo(index);
        app.openMenu(&menu.confirm);
        return true;
    }
    if (m.y == 0 and m.leftPress()) {
        if (!focused) try app.focusTo(index);
        if (doubleClick(app, .{ .window = win.id })) {
            app.prompt = .{ .what = .window };
            app.dirty = true;
        } else app.drag = .{ .title = win.id };
        return true;
    }
    if (!focused and !m.wheel()) {
        if (!m.leftPress()) return false;
        try app.focusTo(index);
        app.drag = .focus;
        return true;
    }
    const top = app.winTop(s, index);
    if (cx == 0 or cx == col_w - 1 or m.y < top) return false;
    const pane = win.paneAt(cx - 1, m.y - top) orelse return false;
    if (focused) {
        if (m.leftPress() and pane != win.activePane()) {
            win.active = std.mem.indexOfScalar(*Pane, win.panes.items, pane).?;
            try app.send(.ignore, "select-pane -t %{d}", .{pane.id});
            app.dirty = true;
        }
        const px: u16 = @intCast(cx - 1 - pane.x);
        const py: u16 = @intCast(m.y - top - pane.y);
        if (m.code & (3 | 32 | 64) == 1) {
            if (!m.release) try app.send(.ignore, app_mod.silent("wl-paste -p -n | tmux load-buffer -b arena-primary - && tmux paste-buffer -p -d -b arena-primary -t %{d}"), .{pane.id});
            return true;
        }
        const shift = m.code & 4 != 0 and !m.wheel();
        if (!shift and try mouseToPane(app, win, pane, m, px, py)) return true;
        // The program takes no mouse, or shift is held: the button selects text, which is
        // copied when it is let go, and two clicks pick a word.
        if (m.leftPress()) {
            const screen = pane.term.screens.active;
            screen.clearSelection();
            app.dirty = true;
            if (!doubleClick(app, .{ .pane = pane.id })) {
                app.drag = .{ .select = .{ .pane = pane.id, .x = px, .y = py } };
                return true;
            }
            const pin = screen.pages.pin(.{ .viewport = .{ .x = px, .y = py } }) orelse return true;
            try screen.select(screen.selectWord(pin, &word_ends) orelse return true);
            try app.copy(pane);
            return true;
        }
    }
    if (!m.wheel()) return false;
    const up = m.code & 1 == 0;
    // A full-screen program with no mouse of its own has no history to scroll: the wheel is
    // its arrow keys, as terminals do.
    if (focused and pane.term.screens.active_key == .alternate) {
        const app_keys = pane.term.modes.get(.cursor_keys);
        const arrow: []const u8 = if (app_keys) (if (up) "\x1bOA" else "\x1bOB") else if (up) "\x1b[A" else "\x1b[B";
        for (0..3) |_| try app.sendKeys(pane, arrow);
        return true;
    }
    pane.term.scrollViewport(.{ .delta = if (up) -3 else 3 });
    app.dirty = true;
    return true;
}

/// A wheel step over a Claude on the alternate screen, which has no history here to scroll: the
/// program scrolls itself, told as the strip tells it, else by arrow keys.
fn wheelToColumnPane(app: *App, m: keys.Mouse, pane: *Pane) !void {
    const rect = app.columnRect() orelse return;
    const win = (app.claudeColumn() orelse return).win;
    const x: usize = @intCast(@max(0, @as(i32, m.x) - (rect.x + 2)));
    const y: usize = @intCast(@max(0, @as(i32, m.y) - (rect.y + 3)));
    if (try mouseToPane(app, win, pane, m, @min(x, pane.term.cols - 1), @min(y, pane.term.rows - 1))) return;
    const up = m.code & 1 == 0;
    const app_keys = pane.term.modes.get(.cursor_keys);
    const arrow: []const u8 = if (app_keys) (if (up) "\x1bOA" else "\x1bOB") else if (up) "\x1b[A" else "\x1b[B";
    for (0..3) |_| try app.sendKeys(pane, arrow);
}

/// Reports the mouse to the pane's program in the mode and format it asked tmux for; false
/// when it asked for none.
fn mouseToPane(app: *App, win: *const Window, pane: *Pane, m: keys.Mouse, x: usize, y: usize) !bool {
    const mode = pane.term.flags.mouse_event;
    if (mode == .none) return false;
    if (m.motion() and mode != .button and mode != .any) return true;
    if (m.hover()) return true;
    if (m.release and mode == .x10) return true;
    var buf: [32]u8 = undefined;
    switch (pane.term.flags.mouse_format) {
        .sgr => {
            const end: u8 = if (m.release) 'm' else 'M';
            try app.sendKeys(pane, try std.fmt.bufPrint(&buf, "\x1b[<{d};{d};{d}{c}", .{ m.code, x + 1, y + 1, end }));
        },
        .sgr_pixels => {
            // the middle of the cell, in the pixels tmux tells the program its cells are
            const end: u8 = if (m.release) 'm' else 'M';
            const px = x * win.cell_w + win.cell_w / 2;
            const py = y * win.cell_h + win.cell_h / 2;
            try app.sendKeys(pane, try std.fmt.bufPrint(&buf, "\x1b[<{d};{d};{d}{c}", .{ m.code, px, py, end }));
        },
        else => {
            // one byte a coordinate, offset by 32: cells past 222 cannot be said
            if (x > 222 or y > 222) return true;
            const code = if (m.release) m.code | 3 else m.code;
            buf[0..3].* = "\x1b[M".*;
            buf[3] = @intCast(code + 32);
            buf[4] = @intCast(x + 33);
            buf[5] = @intCast(y + 33);
            try app.sendKeys(pane, buf[0..6]);
        },
    }
    return true;
}
