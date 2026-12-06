const std = @import("std");
const theme = @import("theme.zig");
const bench = @import("parts.zig");
const app_mod = @import("app.zig");
const tickets = @import("board.zig");
const sheets = @import("plan.zig");
const feed = @import("feed.zig");
const draw = @import("draw.zig");
const draw_test = @import("draw_test.zig");
const plan_ctl = @import("plan_ctl.zig");
const modal_ctl = @import("modal_ctl.zig");
const anyKey = app_mod.anyKey;
const App = app_mod.App;
const Writer = std.Io.Writer;
const clip = draw.clip;
const cellCount = draw.cellCount;
const repoHue = draw.repoHue;

pub fn paint(app: *App, w: *Writer, r: theme.Roles, sheet: *const sheets.Sheet, at: usize, y: u16, x0: usize, ww: usize, lit: bool) !void {
    return paintRow(app, w, r, sheet.rows[at], y, x0, ww, lit);
}

/// A needs-you item's row, from `row` alone: Making's list draws them in its own rows.
pub fn paintRow(app: *App, w: *Writer, r: theme.Roles, row: sheets.Row, y: u16, x0: usize, ww: usize, lit: bool) !void {
    if (row.kind != .need) return;
    const need = app.board.?.needsYou()[row.item];
    const opened = isOpen(app, row);
    const picked = (lit and app.planRowLit(row)) or opened;
    const bg = try bench.pickRow(w, r, x0, y, ww, if (!picked) .none else if (app.columnFocused()) .resting else .focused);
    if (opened) try bench.say(w, x0 + 1, y, "▸", r.accent, bg, true);
    const alone = feed.oneRepo(app.board.?.needsYou());
    const failed = isSendBack(need);
    try bench.say(w, x0 + 2, y, if (failed) "✗" else "▲", if (failed) r.failed else r.you, bg, true);
    var x = x0 + 4;
    if (need.orch) {
        try bench.say(w, x, y, "◆ orch", r.text, bg, true);
        x += cellCount("◆ orch") + 1;
    }
    if (need.ticket) |id| if (std.mem.indexOfScalar(u8, need.text, '#') == null) {
        var buf: [64]u8 = undefined;
        const label = (if (alone) std.fmt.bufPrint(&buf, "#{d}", .{id}) else std.fmt.bufPrint(&buf, "#{d} {s}", .{ id, need.repo })) catch "";
        try bench.say(w, x, y, label, repoHue(r, need.repo).hue, bg, true);
        x += cellCount(label) + 2;
    };
    var age_buf: [8]u8 = undefined;
    const age = sheets.ago(&age_buf, need.since, app.epoch);
    var right = x0 + ww;
    const age_x = right -| (cellCount(age) + 1);
    if (age_x > x + 16) {
        try bench.say(w, age_x, y, age, r.dim, bg, false);
        right = age_x;
    }
    // a project's name tells nothing when every item is of one repo and the plan is not narrowed
    const tagged = !alone or (if (app.home) |view| view.plan_repo != 0 else false);
    if (if (tagged) app.board.?.projectOf(need.repo) else null) |project| {
        var tag_buf: [64]u8 = undefined;
        const tag = draw.clipMark(&tag_buf, project, App.scope_label_w);
        const tag_x = right -| (cellCount(tag) + 2);
        if (tag_x > x + 16) {
            try bench.say(w, tag_x, y, tag, r.dim, bg, false);
            right = tag_x;
        }
    }
    var end = right;
    if (app.flying(need.id, need.ticket)) |flight| {
        const at_x = right -| (cellCount(flight.said()) + 2);
        if (at_x > x + 8) {
            try bench.say(w, at_x, y, flight.said(), r.checking, bg, true);
            end = at_x;
        }
    } else if (app.refusalOf(need.id) != null) {
        const refused = "✗ refused";
        const at_x = right -| (cellCount(refused) + 2);
        if (at_x > x + 8) {
            try bench.say(w, at_x, y, refused, r.failed, bg, true);
            end = at_x;
        }
    } else if (firstOffered(app, need)) |first| if (!opened) {
        var hint_buf: [96]u8 = undefined;
        const hint = if (isDrive(need)) "⏎ making" else std.fmt.bufPrint(&hint_buf, "{s} {s}", .{ first.key, first.label }) catch "";
        const at_x = right -| (cellCount(hint) + 2);
        if (at_x > x + 8) {
            try bench.say(w, at_x, y, hint, if (picked) r.text else r.dim, bg, false);
            end = at_x;
        }
    };
    const said = if (alone) feed.withoutRepo(need.said(), need.repo) else [2][]const u8{ need.said(), "" };
    var text_buf: [512]u8 = undefined;
    const text = std.fmt.bufPrint(&text_buf, "{s}{s}", .{ said[0], said[1] }) catch need.text;
    try draw.sayCut(w, x, y, text, end -| x -| 1, r.text, bg, false);
}

fn firstOffered(app: *const App, need: tickets.Need) ?tickets.Action {
    for (need.actions) |action| if (app.offered(action)) return action;
    return null;
}

/// Whether `need` is the landed goal's item, asking for the next goal to drive.
pub fn isDrive(need: tickets.Need) bool {
    return std.mem.eql(u8, need.kind, "drive");
}

/// Whether `row`'s item is the one open: its ticket's card is shown in the middle column.
pub fn isOpen(app: *const App, row: sheets.Row) bool {
    const view = app.home orelse return false;
    const id = row.ticket orelse return row.kind == .need and app.itemNeed() == row.item;
    if (view.detail != id or view.gate) return false;
    const shown = modal_ctl.showsAsk(app, id);
    if (!std.mem.eql(u8, app.board.?.needsYou()[row.item].kind, "ask")) return !(view.ask_first and shown);
    return shown or app.cardById(id) == null;
}

fn isSendBack(need: tickets.Need) bool {
    return std.mem.eql(u8, need.kind, "sendback") or std.mem.eql(u8, need.kind, "sent_back");
}

/// The item of Your move that `need` (the `at`th of babylon's) is, for `act`.
pub fn itemOf(need: tickets.Need, at: usize, step: ?usize) feed.Item {
    return .{ .ticket = need.ticket, .need = at, .step = step };
}

/// A key on a Your move row: an action babylon gives the item, through `act`, before the
/// plan's own keys. Whether the key was one.
pub fn answer(app: *App, row: *const sheets.Row, pressed: []const u8) !bool {
    const need = app.board.?.needsYou()[row.item];
    var unsettled: ?usize = null;
    for (need.steps, 0..) |step, i| if (step.result == null) {
        unsettled = i;
        break;
    };
    return act(app, itemOf(need, row.item, unsettled), pressed);
}

/// Space, ⏎ or a click on a Your move row: its ticket's card opens in the middle column, with
/// its checks and the item's buttons; a draft opens its own modal.
/// A click that opens an item which is a Claude waiting in its pane, or a ticket whose Claude has
/// stopped: it goes to that pane, as Enter does. Whether the item was one.
pub fn go(app: *App, row: *const sheets.Row) !bool {
    const need = app.board.?.needsYou()[row.item];
    if (!std.mem.eql(u8, need.kind, "pane") and !std.mem.eql(u8, need.kind, "stuck")) return false;
    return act(app, itemOf(need, row.item, null), "\r");
}

pub fn open(app: *App, row: *const sheets.Row) !void {
    const need = app.board.?.needsYou()[row.item];
    if (isDrive(need)) return plan_ctl.openMaking(app);
    if (std.mem.eql(u8, need.kind, "draft")) {
        _ = try act(app, itemOf(need, row.item, null), " ");
        return;
    }
    const ticket = row.ticket orelse return app.openItem(row.item);
    _ = if (std.mem.eql(u8, need.kind, "ask")) try app.openAsk(ticket) else try app.openDetail(ticket);
}

/// The Your move item of ticket `id` whose buttons its card carries: the first that is not an
/// ask, whose options the card has of its own.
pub fn needOf(app: *const App, id: u32) ?usize {
    const b = if (app.board) |*b| b else return null;
    for (b.needsYou(), 0..) |need, at| {
        if (need.ticket == id and !std.mem.eql(u8, need.kind, "ask")) return at;
    }
    return null;
}

/// Action `i` of the Your move item of the card open, pressed from the card.
pub fn press(app: *App, i: u8) !void {
    const id = app.home.?.detail orelse return;
    const at = needOf(app, id) orelse return;
    const need = app.board.?.needsYou()[at];
    if (i >= need.actions.len) return;
    _ = try act(app, itemOf(need, at, null), need.actions[i].key);
}

/// `key` on Your move item `item` (or one of its checks): babylon's action on that key, or
/// arena's own (open a doc or diff, run a check, go to a pane). Whether the key was one.
pub fn act(app: *App, item: feed.Item, key: []const u8) !bool {
    const b = if (app.board) |*b| b else return false;
    const named: []const u8 = if (std.mem.eql(u8, key, "\r")) "⏎" else key;

    if (app.check_ask) |ask| {
        var same = false;
        if (item.need) |at| if (item.step) |s| {
            const need = b.needsYou()[at];
            same = s < need.steps.len and need.ticket == ask.ticket and need.steps[s].n == ask.n;
        };
        if (same and std.mem.eql(u8, named, "⏎")) {
            try app.checkStart();
            return true;
        }
        app.checkCancel();
        if (anyKey(key, &.{"\x1b"})) return true;
    }
    const at = item.need orelse {
        if (!std.mem.eql(u8, named, "⏎")) return false;
        const id = item.ticket orelse return true;
        for (b.cards()) |card| if (card.id == id) if (card.holder()) |pane| try app.openClaude(pane);
        return true;
    };
    const need = b.needsYou()[at];
    if (std.mem.eql(u8, need.kind, "pane")) {
        if (!std.mem.eql(u8, named, "⏎")) return false;
        const win = std.fmt.parseInt(u32, need.id["pane:".len..], 10) catch return true;
        for (app.sessions.items) |s| for (s.wins.items) |w| if (w.id == win) try app.openClaude(w.agent_pane);
        return true;
    }
    if (std.mem.eql(u8, need.kind, "stuck")) {
        if (!std.mem.eql(u8, named, "⏎")) return false;
        const given = b.plan() orelse return true;
        for (given.now) |row| if (row.ticket == need.ticket) {
            try plan_ctl.goNow(app, row);
            break;
        };
        return true;
    }
    if (std.mem.eql(u8, need.kind, "draft") and anyKey(key, &.{" "})) {
        plan_ctl.openDraft(app, need.ticket orelse return true);
        return true;
    }
    if (item.step) |s| if (s < need.steps.len) {
        if (anyKey(key, &.{"o"})) {
            const step = need.steps[s];
            if (step.doc) |doc| {
                var of_step = need;
                of_step.doc = doc;
                return app.openDoc(of_step);
            }
            if (feed.isLook(step)) return app.lookAtDiff(need, step);
        }
        if (anyKey(key, &.{"d"}) and feed.isLook(need.steps[s])) return app.lookAtDiff(need, need.steps[s]);
        if (need.ticket) |ticket| {
            const step = need.steps[s];
            if (anyKey(key, &.{"r"}) and try app.checkOffer(ticket, step.n, step.text)) return true;
            if (std.mem.eql(u8, named, "⏎")) if (app.checkRunOf(ticket, step.n)) |run| if (run.pane) |pane| {
                try app.openClaude(pane);
                return true;
            };
        }
    };
    if (item.step) |s| if (s < need.steps.len) for (need.steps[s].actions) |action| {
        if (!std.mem.eql(u8, action.key, named)) continue;
        if (action.needs) |needs| if (std.mem.eql(u8, needs, "words")) {
            var id: [32]u8 = undefined;
            return app.openWords(std.fmt.bufPrint(&id, "{s}#{d}", .{ need.id, need.steps[s].n }) catch return true);
        };
        if (action.argv) |argv| return app.runNeed(need.id, argv);
        return true;
    };
    const found = for (need.actions) |action| {
        if (std.mem.eql(u8, action.key, named)) break action;
    } else if (std.mem.eql(u8, named, "⏎")) for (need.actions) |action| { // babylon's keyless action is ⏎'s
        if (action.key.len == 0) break action;
    } else null else null;
    if (std.mem.eql(u8, need.kind, "drive") and found == null and std.mem.eql(u8, named, "⏎")) {
        plan_ctl.openMaking(app);
        return true;
    }
    // an action on a key is babylon's: opening the doc only has the keys it leaves
    if (need.doc != null and found == null and anyKey(key, &.{ "o", "\r" })) return app.openDoc(need);
    const action = found orelse return app.answerBox(need, key);
    if (action.needs) |needs| if (std.mem.eql(u8, needs, "words")) return app.openWords(need.id);
    if (action.argv) |argv| {
        // only babylon answers: a popup or a pager it opens holds nothing
        if (argv.len > 0 and std.mem.eql(u8, argv[0], "babylon") and !app.takeOff(need.id, need.ticket, action.label)) return true;
        return app.runNeed(need.id, argv);
    }
    const ticket = need.ticket orelse return goPane(app, need);
    const needs = action.needs orelse return goPane(app, need);
    if (std.mem.eql(u8, needs, "surface")) {
        if (!app.takeOff(need.id, need.ticket, action.label)) return true;
        var id_buf: [12]u8 = undefined;
        return app.runNeed(need.id, &.{ "babylon", "start", std.fmt.bufPrint(&id_buf, "{d}", .{ticket}) catch return true });
    }
    if (std.mem.eql(u8, needs, "pick")) {
        app.pickPlan(ticket);
        try app.openGive(ticket);
    }
    return true;
}

/// An action with no command goes to its item's pane, the one holding its ticket, opened as a
/// session row opens it; with none to go to, the plan's foot says so. Always true: the key is spent.
fn goPane(app: *App, need: tickets.Need) !bool {
    if (need.ticket) |id| {
        if (app.ticketCard(id)) |card| if (card.holder()) |pane| if (app.paneWindow(pane) != null) {
            try app.openClaude(pane);
            return true;
        };
        if (app.board.?.plan()) |given| for (given.now) |row| if (row.ticket == id) if (row.holder()) |pane| if (app.paneWindow(pane) != null) {
            try app.openClaude(pane);
            return true;
        };
    }
    try app.sentRefused("this item has no command and no pane to go to");
    return true;
}

test "an item that needs the human draws its ▲ mark and its text in the needs-you window" {
    var board = try tickets.Board.parse(std.testing.allocator, draw_test.project_board);
    defer board.deinit();
    var shot = try draw_test.planGridHome(&board, 140, draw_test.inNeeds());
    defer shot.app.grab.deinit(std.testing.allocator);
    const g = &shot.grid;
    const row = for (2..38) |y| {
        if (g.find(y, 0, 120, "babylon asks: B?") != null) break y;
    } else return error.NoRow;
    try std.testing.expect(g.find(row, 0, 140, "▲") != null);
}
