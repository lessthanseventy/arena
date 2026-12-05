//! The leader menu: every action arena has, two keys away. Its root says what is picked, the
//! keys that act on it, and a group of actions under each letter.
const std = @import("std");
const menu = @import("menu.zig");
const nav = @import("app.zig");
const plan_ctl = @import("plan_ctl.zig");
const modal_ctl = @import("modal_ctl.zig");
const sheets = @import("plan.zig");
const draw_lanes = @import("draw_lanes.zig");
const App = nav.App;
const Item = menu.Item;
const CardAction = App.CardAction;

pub const max = 24;

/// What the plan's pick is, as far as the menu's items go.
const Picked = struct {
    kind: ?sheets.Kind = null,
    /// A goal the pick is, or is in.
    goal: bool = false,
    have: []const CardAction = &.{},
    idea: bool = false,
    /// A ticket, not a goal, which the human can comment on.
    ticket: bool = false,
    /// An entry of Making's pane whose ticket is in next.
    in_next: bool = false,

    fn has(p: Picked, action: CardAction) bool {
        return std.mem.indexOfScalar(CardAction, p.have, action) != null;
    }

    fn is(p: Picked, kinds: []const sheets.Kind) bool {
        const kind = p.kind orelse return false;
        return std.mem.indexOfScalar(sheets.Kind, kinds, kind) != null;
    }
};

fn onPlan(app: *const App) bool {
    const view = app.home orelse return false;
    return plan_ctl.planShown(app) and view.focus == .plan;
}

fn pickedOf(app: *const App, have: *[12]CardAction) Picked {
    if (!onPlan(app)) return .{};
    if (draw_lanes.on(app)) {
        const card = plan_ctl.pickedCard(app) orelse return .{};
        return .{ .have = modal_ctl.actionsOf(app, card, have), .ticket = !card.isEpic() };
    }
    const view = app.home.?;
    var sheet: sheets.Sheet = undefined;
    if (!plan_ctl.planSheet(app, &sheet)) return .{};
    const row = sheet.picked(view.plan_pick) orelse return .{};
    var p: Picked = .{ .kind = if (row.kind == .line and row.under != null) .goal else row.kind, .goal = row.kind == .goal or (row.kind == .line and row.under != null) or (view.deep and (view.deep_kind == .goal or (view.deep_kind == .line and view.deep_ticket != null))) };
    p.in_next = row.kind == .entry and sheets.nextPlace(app.board.?.plan().?, row.ticket.?) != null;
    if (row.kind == .idea) p.idea = sheets.Sheet.ideaState(app.board.?.plan().?.ideas[row.item]) == .idea;
    if (plan_ctl.pickedCard(app)) |card| {
        p.have = modal_ctl.actionsOf(app, card, have);
        p.ticket = !card.isEpic();
    }
    return p;
}

/// What the root's heading says is picked, in `buf`: the plan's picked ticket or thing, else
/// the window the keys go to.
pub fn title(app: *const App, group: menu.Group, buf: []u8) []const u8 {
    if (group == .ticket or group == .session or group == .goal) {
        var root_buf: [96]u8 = undefined;
        const root = title(app, .root, &root_buf);
        return std.fmt.bufPrint(buf, "{s} · {s}", .{ @tagName(group), root[0..@min(root.len, buf.len -| 12)] }) catch @tagName(group);
    }
    if (group != .root) return @tagName(group);
    if (onPlan(app) and draw_lanes.on(app)) {
        const card = plan_ctl.pickedCard(app) orelse return "the plan";
        return std.fmt.bufPrint(buf, "#{d} {s}", .{ card.id, card.title }) catch buf;
    }
    if (onPlan(app)) {
        const view = app.home.?;
        var sheet: sheets.Sheet = undefined;
        if (plan_ctl.planSheet(app, &sheet)) if (sheet.picked(view.plan_pick)) |row| {
            if (row.kind == .need) return std.fmt.bufPrint(buf, "needs you: {s}", .{app.board.?.needsYou()[row.item].text}) catch buf;
            if (row.ticket orelse row.under) |id| return std.fmt.bufPrint(buf, "#{d} {s}", .{ id, if (app.cardById(id)) |card| card.title else "" }) catch buf;
            return std.fmt.bufPrint(buf, "{s}", .{row.text}) catch buf;
        };
        return "the plan";
    }
    const s = app.cur() orelse return "arena";
    const win = s.focused() orelse return s.name;
    return std.fmt.bufPrint(buf, "{s}: {s}", .{ s.name, win.name }) catch buf;
}

const List = struct {
    out: *[max]Item,
    n: usize = 0,

    fn add(l: *List, item: Item) void {
        l.out[l.n] = item;
        l.n += 1;
    }

    /// An item that presses `press` in the plan, to be had when `on`.
    fn plan(l: *List, icon: []const u8, label: []const u8, key: u8, comptime name: []const u8, on: bool) void {
        l.add(.{ .icon = icon, .label = label, .key = key, .action = .plan, .press = plan_ctl.menu_press ++ name, .off = !on });
    }

    /// `plan`, saying `why` when it is not to be had.
    fn planOr(l: *List, icon: []const u8, label: []const u8, key: u8, comptime name: []const u8, on: bool, why: []const u8) void {
        l.add(.{ .icon = icon, .label = label, .key = key, .action = .plan, .press = plan_ctl.menu_press ++ name, .off = !on, .why = why });
    }

    fn sub(l: *List, label: []const u8, key: u8, group: menu.Group) void {
        l.add(.{ .icon = "▸", .label = label, .key = key, .action = .group, .sub = group });
    }
};

/// The items of `group` for what is picked now, in `out`.
pub fn items(app: *const App, group: menu.Group, out: *[max]Item) []const Item {
    var have: [12]CardAction = undefined;
    const p = pickedOf(app, &have);
    var l: List = .{ .out = out };
    switch (group) {
        .root => {
            if (p.is(&.{ .now, .next, .todo, .step, .idea, .need, .entry })) {
                l.plan("⏎", switch (p.kind.?) {
                    .now => "Go to it",
                    .idea => "Plan it",
                    .need, .entry => "Open it",
                    else => "Start it",
                }, '\r', "enter", true);
            }
            if (p.is(&.{ .now, .next, .todo, .step, .goal, .backlog, .made, .entry })) l.plan("▢", "Its card", ' ', "card", true);
            const first = l.n;
            l.sub("Ticket", 't', .ticket);
            l.sub("Session", 's', .session);
            l.sub("Goal", 'g', .goal);
            l.sub("Pane", 'p', .pane);
            l.sub("Window", 'w', .window);
            l.sub("View", 'v', .view);
            l.sub("Babylon", 'b', .babylon);
            l.plan("◈", "The orchestrator", 'o', "orchestrator", true);
            l.add(.{ .icon = "/", .label = "Go to anything", .key = '.', .action = .jump });
            out[first].group = first > 0;
            out[first + 4].column = true;
        },
        .ticket => {
            const moves = p.is(&.{ .next, .todo }) or p.in_next;
            l.planOr("!", "Priority", 'p', "priority", p.has(.priority), "only a ticket still open");
            l.planOr("✎", "Edit", 'e', "edit", p.has(.edit) or p.idea, "only a ticket not yet done");
            l.planOr("→", "Into a goal", 'a', "into_goal", p.has(.goal) and p.is(&.{ .step, .todo, .next, .entry }), "only a ticket to do");
            l.planOr("○", "To to-do", 't', "to_todo", p.has(.to_todo), "only from the backlog");
            if (p.is(&.{.made})) {
                l.planOr("✔", "It works", 'y', "works", true, "");
                l.planOr("✗", "It is not right", 'n', "not_right", true, "");
            } else l.planOr("◇", "To next", 'n', "to_next", p.has(.to_next), "only a ticket to do");
            l.planOr("◆", "To the top of next", 'N', "top_of_next", p.has(.to_next), "only a ticket to do");
            l.planOr("−", "Out of next", 'o', "out_of_next", p.is(&.{.next}) or p.in_next, "it is not in next");
            l.planOr("↓", "Move down", 'j', "down", moves, "only a row in next or to do");
            l.planOr("↑", "Move up", 'k', "up", moves, "only a row in next or to do");
            l.planOr("×", "Close", 'x', "close", p.has(.close), "only a ticket to do");
            l.planOr("‹", "Reopen", 'r', "reopen", p.has(.reopen), "only a ticket that is done");
            l.planOr("×", "Withdraw", 'w', "withdraw", p.idea, "only an idea");
            l.planOr("×", "Withdraw from the pipeline", 'd', "pull", p.has(.pull), "only a ticket in the pipeline");
            l.planOr("⇡", "Bump in the pipeline", 'b', "bump", p.has(.bump), "only a ticket queued in the pipeline");
            l.planOr("↶", if (app.undo) |*undo| undo.said() else "Put it back", 'u', "undo", app.next_undo != null or app.undo != null or app.lane_undo != null, "nothing to put back");
            l.planOr("+", "New ticket", '+', "new", p.goal or p.is(&.{.todo}), "pick a goal or a to-do");
            l.planOr("✎", "Comment", 'c', "comment", p.ticket, "only a ticket");
            l.planOr("?", "Comment, must answer", 'q', "comment_answer", p.ticket, "only a ticket");
            l.planOr("!", "Comment, must change", 'f', "comment_change", p.ticket, "only a ticket");
            // a Made pick has "It works" and "It is not right" where the others have "To next"
            const made: usize = if (p.is(&.{.made})) 1 else 0;
            for ([_]usize{ 7, 9, 14, 16 }) |first| out[first + made].group = true;
        },
        .session => {
            l.planOr("→", "Go to its pane", 'g', "enter", p.is(&.{.now}), "no Claude is on it");
            // on whatever is picked: one that cannot be given or handed off says why
            l.plan("⇢", "Give", 'G', "give", true);
            l.plan("⇠", "Hand off", 'h', "handoff", true);
            l.add(.{ .icon = "/", .label = "Go to…", .key = '/', .action = .jump, .group = true });
            l.add(.{ .icon = "×", .label = "Close window", .key = 'x', .action = .close_window, .off = app.home != null, .why = "the plan is no window" });
        },
        .goal => {
            l.planOr("▶", "Drive", 'd', "drive", p.is(&.{.goal}), "pick a goal");
            l.planOr("+", "New step", 's', "new", p.goal, "pick a goal or one of its steps");
            l.planOr("◇", "Plan it", 'p', "enter", p.idea, "only an idea");
            const whole = p.is(&.{ .goal, .idea });
            l.planOr("◇", "To next", 'N', "to_next", whole, "only a goal or an idea");
            l.planOr("○", "To to-do", 't', "to_todo", whole, "only a goal or an idea");
            l.planOr("−", "To backlog", 'b', "to_backlog", whole, "only a goal or an idea");
            l.add(.{ .icon = "+", .label = "New goal", .key = 'n', .action = .new_goal, .group = true });
        },
        .pane => {
            l.plan("▲", "Needs you", 'n', "needs", true);
            l.plan("≡", "The list", 'l', "list", true);
            l.plan("◈", "The orchestrator", 'o', "orchestrator", true);
            l.plan("▲", "The drawer's feed", 'f', "feed", true);
            const terminal = if (app.home) |view| view.claude != null or app.sideFocused() else true;
            if (app.normal) {
                l.add(.{ .icon = "✎", .label = "Type here", .key = 's', .action = .typing, .off = !terminal, .why = "no terminal has the keys" });
            } else {
                l.add(.{ .icon = "≡", .label = if (app.home == null) "The sessions" else "This column's keys", .key = 's', .action = .lists, .off = !terminal, .why = "no terminal has the keys" });
            }
            l.add(.{ .icon = "◆", .label = if (app.home != null) "The terminals" else "The plan", .key = 't', .action = .home, .group = true });
        },
        .window => return &menu.main,
        .view => {
            l.plan("◇", "Scope", 'r', "scope", true);
            l.plan("/", "Find", '/', "find", true);
            l.plan("?", "The keys", '?', "help", true);
            l.plan("≡", "What the marks mean", 'm', "marks", true);
            l.add(.{ .icon = "▦", .label = "Overview", .key = 'o', .action = .overview, .group = true });
            l.plan("↑", "The repos", 'u', "repos", true);
            l.plan("◈", "The Claudes", 'c', "claudes", true);
            l.plan("◇", "What was decided for you", 'D', "decided", true);
            l.plan("⇉", "The landing queue", 'L', "landing", true);
            l.plan("⚙", "Settings", ',', "settings", true);
            l.plan("▏", "Fold the side", '`', "fold_side", true);
        },
        .babylon => {
            l.add(.{ .icon = "◐", .label = if (app.auto() != null) "Auto off" else "Auto on", .key = 'a', .action = .auto });
            l.plan("✓", "The gate", 'g', "gate", true);
            l.plan("↑", "Push, in the repos", 'p', "repos", true);
            l.add(.{ .icon = "!", .label = "Report this", .key = '!', .action = .report, .group = true });
        },
    }
    if (onPlan(app) and draw_lanes.on(app)) for (out[0..l.n]) |*item| {
        const name = item.press[@min(item.press.len, plan_ctl.menu_press.len)..];
        if (item.action != .plan or nav.anyKey(name, &plan_ctl.unpicked_menu) or nav.anyKey(name, &plan_ctl.card_menu)) continue;
        item.off = true;
        item.why = "the lanes board picks a card, not a plan row";
    };
    return out[0..l.n];
}
