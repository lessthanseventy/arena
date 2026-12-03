//! The leader menu: every action arena has, two keys away. Its root says what is picked, the
//! keys that act on it, and a group of actions under each letter.
const std = @import("std");
const menu = @import("menu.zig");
const nav = @import("app.zig");
const plan_ctl = @import("plan_ctl.zig");
const modal_ctl = @import("modal_ctl.zig");
const sheets = @import("plan.zig");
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
    const view = app.home.?;
    var sheet: sheets.Sheet = undefined;
    if (!plan_ctl.planSheet(app, &sheet)) return .{};
    const row = sheet.picked(view.plan_pick) orelse return .{};
    var p: Picked = .{ .kind = if (row.kind == .line and row.under != null) .goal else row.kind, .goal = row.kind == .goal or (row.kind == .line and row.under != null) or (view.deep and (view.deep_kind == .goal or (view.deep_kind == .line and view.deep_ticket != null))) };
    p.in_next = row.kind == .entry and sheets.nextPlace(app.board.?.plan().?, row.ticket.?) != null;
    if (row.kind == .idea) p.idea = sheets.Sheet.ideaState(app.board.?.plan().?.ideas[row.item]) == .idea;
    if (plan_ctl.pickedCard(app)) |card| {
        p.have = modal_ctl.cardActions(card, have);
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
    fn plan(l: *List, icon: []const u8, label: []const u8, key: u8, press: []const u8, on: bool) void {
        l.add(.{ .icon = icon, .label = label, .key = key, .action = .plan, .press = press, .off = !on });
    }

    /// `plan`, saying `why` when it is not to be had.
    fn planOr(l: *List, icon: []const u8, label: []const u8, key: u8, press: []const u8, on: bool, why: []const u8) void {
        l.add(.{ .icon = icon, .label = label, .key = key, .action = .plan, .press = press, .off = !on, .why = why });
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
                }, '\r', "\r", true);
            }
            if (p.is(&.{ .now, .next, .todo, .step, .goal, .backlog, .made, .entry })) l.plan("▢", "Its card", ' ', " ", true);
            const first = l.n;
            l.sub("Ticket", 't', .ticket);
            l.sub("Session", 's', .session);
            l.sub("Goal", 'g', .goal);
            l.sub("Pane", 'p', .pane);
            l.sub("Window", 'w', .window);
            l.sub("View", 'v', .view);
            l.sub("Babylon", 'b', .babylon);
            l.plan("◈", "The orchestrator", 'o', "o", true);
            l.add(.{ .icon = "/", .label = "Go to anything", .key = '.', .action = .jump });
            out[first].group = first > 0;
            out[first + 4].column = true;
        },
        .ticket => {
            const moves = p.is(&.{ .next, .todo }) or p.in_next;
            l.planOr("!", "Priority", 'p', "p", p.has(.priority), "only a ticket still open");
            l.planOr("✎", "Edit", 'e', "e", p.has(.edit) or p.idea, "only a ticket not yet done");
            l.planOr("→", "Into a goal", 'a', "a", p.has(.goal) and p.is(&.{ .step, .todo, .next, .entry }), "only a ticket to do");
            l.planOr("○", "To to-do", 't', "t", p.has(.to_todo), "only from the backlog");
            if (p.is(&.{.made})) {
                l.planOr("✔", "It works", 'y', "y", true, "");
                l.planOr("✗", "It is not right", 'n', "n", true, "");
            } else l.planOr("◇", "To next", 'n', "w", p.has(.to_next), "only a ticket to do");
            l.planOr("◆", "To the top of next", 'N', "W", p.has(.to_next), "only a ticket to do");
            l.planOr("−", "Out of next", 'o', "x", p.is(&.{.next}) or p.in_next, "it is not in next");
            l.planOr("↓", "Move down", 'j', "J", moves, "only a row in next or to do");
            l.planOr("↑", "Move up", 'k', "K", moves, "only a row in next or to do");
            l.planOr("×", "Close", 'x', ">", p.has(.close), "only a ticket to do");
            l.planOr("‹", "Reopen", 'r', "<", p.has(.reopen), "only a ticket that is done");
            l.planOr("×", "Withdraw", 'w', "x", p.idea, "only an idea");
            l.planOr("×", "Withdraw from the pipeline", 'd', "w", p.has(.pull), "only a ticket in the pipeline");
            l.planOr("⇡", "Bump in the pipeline", 'b', "b", p.has(.bump), "only a ticket queued in the pipeline");
            l.planOr("↶", if (app.undo) |*undo| undo.said() else "Put it back", 'u', "u", app.next_undo != null or app.undo != null, "nothing to put back");
            l.planOr("+", "New ticket", '+', "+", p.goal or p.is(&.{ .repo, .todo }), "pick a goal, a repo or a to-do");
            l.planOr("✎", "Comment", 'c', "C", p.ticket, "only a ticket");
            l.planOr("?", "Comment, must answer", 'q', "Q", p.ticket, "only a ticket");
            l.planOr("!", "Comment, must change", 'f', "F", p.ticket, "only a ticket");
            // a Made pick has "It works" and "It is not right" where the others have "To next"
            const made: usize = if (p.is(&.{.made})) 1 else 0;
            for ([_]usize{ 7, 9, 14, 16 }) |first| out[first + made].group = true;
        },
        .session => {
            l.planOr("→", "Go to its pane", 'g', "\r", p.is(&.{.now}), "no Claude is on it");
            // on whatever is picked: one that cannot be given or handed off says why
            l.plan("⇢", "Give", 'G', "G", true);
            l.plan("⇠", "Hand off", 'h', "H", true);
            l.add(.{ .icon = "/", .label = "Go to…", .key = '/', .action = .jump, .group = true });
            l.add(.{ .icon = "×", .label = "Close window", .key = 'x', .action = .close_window, .off = app.home != null, .why = "the plan is no window" });
        },
        .goal => {
            l.planOr("▶", "Drive", 'd', "d", p.is(&.{.goal}), "pick a goal");
            l.planOr("+", "New step", 's', "+", p.goal, "pick a goal or one of its steps");
            l.planOr("◇", "Plan it", 'p', "\r", p.idea, "only an idea");
            const whole = p.is(&.{ .goal, .idea });
            l.planOr("◇", "To next", 'N', "w", whole, "only a goal or an idea");
            l.planOr("○", "To to-do", 't', "t", whole, "only a goal or an idea");
            l.planOr("−", "To backlog", 'b', "b", whole, "only a goal or an idea");
            l.add(.{ .icon = "+", .label = "New goal", .key = 'n', .action = .new_goal, .group = true });
        },
        .pane => {
            l.plan("▲", "Needs you", 'n', "N", true);
            l.plan("◐", "Working", 'w', "M", true);
            l.plan("≡", "The list", 'l', "T", true);
            l.plan("◈", "The orchestrator", 'o', "o", true);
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
            l.plan("◇", "Scope", 'r', "r", true);
            l.plan("/", "Find", '/', "/", true);
            l.plan("?", "The keys", '?', "?", true);
            l.plan("≡", "What the marks mean", 'm', "??", true);
            l.add(.{ .icon = "▦", .label = "Overview", .key = 'o', .action = .overview, .group = true });
            l.plan("↑", "The repos", 'u', "u", true);
            l.plan("◈", "The Claudes", 'c', "c", true);
            l.plan("◇", "What was decided for you", 'D', "D", true);
            l.plan("⇉", "The landing queue", 'L', "L", true);
            l.plan("⚙", "Settings", ',', ",", true);
            l.plan("▏", "Fold the side", '`', "`", true);
        },
        .babylon => {
            l.add(.{ .icon = "◐", .label = if (app.auto() != null) "Auto off" else "Auto on", .key = 'a', .action = .auto });
            l.plan("✓", "The gate", 'g', "g", true);
            l.plan("↑", "Push, in the repos", 'p', "u", true);
            l.add(.{ .icon = "!", .label = "Report this", .key = '!', .action = .report, .group = true });
        },
    }
    return out[0..l.n];
}
