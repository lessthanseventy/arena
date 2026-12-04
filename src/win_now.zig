//! The in-flight list in the middle column: a row per ticket in flight, with where to type, its
//! Claude's tokens and whether it is stuck, then the Claudes with no ticket folded into one line
//! that opens them.
const std = @import("std");
const color = @import("color.zig");
const theme = @import("theme.zig");
const bench = @import("parts.zig");
const app_mod = @import("app.zig");
const tickets = @import("board.zig");
const sheets = @import("plan.zig");
const draw = @import("draw.zig");
const plan_ctl = @import("plan_ctl.zig");
const modal_ctl = @import("modal_ctl.zig");
const App = app_mod.App;
const Writer = std.Io.Writer;
const anyKey = app_mod.anyKey;
const movedPick = app_mod.movedPick;
const isOpen = app_mod.isOpen;
const isBack = app_mod.isBack;
const isDown = app_mod.isDown;
const isUp = app_mod.isUp;
const cellCount = draw.cellCount;
const repoHue = draw.repoHue;

/// A row of the list: a ticket in flight, the fold of the Claudes with none, or one of them.
const Entry = union(enum) { ticket: usize, fold, other: app_mod.App.Agent };

fn tickets_n(app: *const App) usize {
    return (app.board orelse return 0).plan().?.now.len;
}

/// How many rows the list holds.
fn count(app: *const App) usize {
    var others: [App.max_others]App.Agent = undefined;
    const rest = app.otherClaudes(&others).len;
    if (rest == 0) return tickets_n(app);
    return tickets_n(app) + 1 + if (app.home.?.claudes_others) rest else 0;
}

fn entryAt(app: *const App, at: usize) ?Entry {
    const n = tickets_n(app);
    if (at < n) return .{ .ticket = at };
    // no Claude with no ticket is left: no fold, and nothing under it, whether it was open or not
    if (app.otherAt(0) == null) return null;
    if (at == n) return .fold;
    if (!app.home.?.claudes_others) return null;
    const other = app.otherAt(at - n - 1) orelse return null;
    return .{ .other = other };
}

/// The Claudes list opened in the middle column, the plan's pick where it was.
pub fn open(app: *App) !void {
    if (app.home == null) try app.goHome();
    if (!plan_ctl.hasPlan(app)) return;
    app.dropOwned();
    const view = &app.home.?;
    view.detail = null;
    view.item_open = false;
    view.giving = null;
    view.into = null;
    view.repos = false;
    view.claude = null;
    view.claudes = true;
    view.decided = false;
    view.landing = false;
    view.claudes_pick = 0;
    view.claudes_others = false;
    view.focus = .plan;
    app.normal = false;
    app.dirty = true;
}

/// A key with the list open: `j` `k` pick, `⏎` the pane (or opens the fold of Claudes with no
/// ticket), space the card, `H` hands the ticket off, `esc` folds them again, then goes back.
pub fn key(app: *App, pressed: []const u8) !void {
    const view = &app.home.?;
    app.dirty = true;
    const total = count(app);
    view.claudes_pick = @min(view.claudes_pick, total -| 1);
    if (isBack(pressed)) {
        if (view.claudes_others) {
            view.claudes_others = false;
            view.claudes_pick = @min(view.claudes_pick, count(app) -| 1);
        } else view.claudes = false;
        return;
    }
    if (isDown(pressed) or isUp(pressed)) {
        view.claudes_pick = movedPick(view.claudes_pick, total, pressed);
        return;
    }
    const entry = entryAt(app, view.claudes_pick) orelse return;
    const enter = isOpen(pressed);
    const space = anyKey(pressed, &.{" "});
    switch (entry) {
        .ticket => |at| {
            const item = app.board.?.plan().?.now[at];
            if (anyKey(pressed, &.{"H"})) {
                if (app.cardById(item.ticket)) |card| try modal_ctl.askHandoff(app, card);
                return;
            }
            if (!enter and !space) return;
            view.claudes = false;
            if (space) {
                _ = try app.openDetail(item.ticket);
                return;
            }
            try plan_ctl.goNow(app, item);
        },
        .fold => if (enter) {
            view.claudes_others = !view.claudes_others;
            view.claudes_pick = @min(view.claudes_pick, count(app) -| 1);
        },
        .other => |claude| {
            if (enter) {
                view.claudes = false;
                return app.openClaude(claude.win.agent_pane);
            }
            if (!space) return;
            view.claudes = false;
            try app.closeBoard();
            app.normal = true;
            app.openPopup(claude.win.id);
        },
    }
}

/// A ticket's row in the list: its Claude's mark, `#id`, name, state and age, and where its
/// Claude runs.
fn paintTicket(app: *App, w: *Writer, r: theme.Roles, item: tickets.NowItem, x0: usize, y: u16, ww: usize, bg: color.RGB) !void {
    const hue = repoHue(r, item.repo);
    const held = if (item.holder()) |pane| app.paneWindow(pane) else null;
    var mark: [4]u8 = undefined;
    const lead = if (item.stalled != null) r.you else r.building;
    if (held) |at| {
        const win = at.session.wins.items[at.index];
        const n = std.unicode.utf8Encode(draw.agentGlyph(app, win), &mark) catch 0;
        try bench.say(w, x0, y, mark[0..n], lead, bg, true);
    } else try bench.say(w, x0, y, "·", r.dim, bg, false);
    var idb: [16]u8 = undefined;
    const id = std.fmt.bufPrint(&idb, "#{d}", .{item.ticket}) catch "";
    try bench.say(w, x0 + 2, y, id, hue.hue, bg, true);
    var age: [16]u8 = undefined;
    const since = sheets.ago(&age, item.since, app.epoch);
    var place_buf: [64]u8 = undefined;
    const place = if (held) |at| std.fmt.bufPrint(&place_buf, "{s}:{d}", .{ at.session.name, at.session.wins.items[at.index].index }) catch "" else "";
    var right_buf: [160]u8 = undefined;
    const stage = if (item.paused) "⏸ paused" else if (item.waiting_on != null) "◷ waits" else item.stage orelse item.state;
    var tok_buf: [8]u8 = undefined;
    const tokens = if (held) |at| draw.tokenCount(&tok_buf, at.session.wins.items[at.index].tokens) else "";
    const right = std.fmt.bufPrint(&right_buf, "{s}{s}  {s}  {s}  {s}", .{ if (item.stalled != null) "◇ stuck · " else "", stage, tokens, place, since }) catch "";
    const right_x = x0 + ww -| cellCount(right);
    const title_x = x0 + 3 + cellCount(id);
    try bench.say(w, right_x, y, right, if (item.stalled != null) r.you else r.dim, bg, false);
    try draw.sayCut(w, title_x, y, item.name(), right_x -| title_x -| 1, r.text, bg, false);
}

/// A Claude with no ticket: its mark, label, and where it runs and for how long.
fn paintOther(app: *App, w: *Writer, r: theme.Roles, claude: App.Agent, x0: usize, y: u16, ww: usize, bg: color.RGB) !void {
    const win = claude.win;
    const lead = switch (win.claude) {
        .stalled, .waiting => r.you,
        .done => r.landed,
        .working, .background => r.building,
        .none => r.dim,
    };
    var mark: [4]u8 = undefined;
    const n = std.unicode.utf8Encode(draw.agentGlyph(app, win), &mark) catch 0;
    try bench.say(w, x0, y, mark[0..n], lead, bg, true);
    var place_buf: [64]u8 = undefined;
    const place = std.fmt.bufPrint(&place_buf, "{s}:{d}", .{ app.sessions.items[claude.session].name, win.index }) catch "";
    var age_buf: [16]u8 = undefined;
    const age = draw.ago(&age_buf, app.epoch, win.since);
    const age_x = x0 + ww -| cellCount(age);
    const place_x = age_x -| (cellCount(place) + 2);
    try bench.say(w, age_x, y, age, r.dim, bg, false);
    try bench.say(w, place_x, y, place, r.dim, bg, false);
    try draw.sayCut(w, x0 + 2, y, win.label(), place_x -| (x0 + 3), r.text, bg, false);
}

pub fn paint(app: *App, w: *Writer) !void {
    const r = app.roles orelse bench.roles();
    const rect = app.columnRect() orelse return;
    const view = app.home.?;
    const given = app.board.?.plan().?;
    var others: [App.max_others]App.Agent = undefined;
    const rest = app.otherClaudes(&others);
    const total = count(app);
    const inner = app_mod.detailWidth(app.columnRoom()).inner;
    const x0 = rect.x + 2;
    const foot = rect.y + rect.h - 1;
    app.grab.window(.{ .x = x0, .y = rect.y + 1, .w = inner, .h = rect.h -| 2 });
    try bench.window(w, r, rect.x, rect.y, rect.w - 1, rect.h + 1, "doing › in flight", given.now.len, true);

    const body = @as(usize, foot -| rect.y -| 1);
    const top = @min((view.claudes_pick + 1) -| body, total -| body);
    var y = rect.y + 1;
    for (top..total) |i| {
        if (y >= foot) break;
        const picked = i == view.claudes_pick;
        const bg = if (picked) r.raised else r.panel;
        try bench.fill(w, rect.x + 1, y, inner + 2, bg);
        if (picked) try bench.say(w, rect.x + 1, y, "▌", r.accent, bg, true);
        switch (entryAt(app, i).?) {
            .ticket => |at| try paintTicket(app, w, r, given.now[at], x0, y, inner, bg),
            .fold => {
                var line: [64]u8 = undefined;
                const words = std.fmt.bufPrint(&line, "{s} {d} Claude{s} with no ticket", .{ if (view.claudes_others) "▾" else "▸", rest.len, if (rest.len == 1) "" else "s" }) catch "";
                try bench.say(w, x0, y, words, r.dim, bg, false);
            },
            .other => |claude| try paintOther(app, w, r, claude, x0, y, inner, bg),
        }
        y += 1;
    }
    if (total == 0) try bench.say(w, x0, rect.y + 1, "nothing in flight", r.dim, r.panel, false);
    const on_fold = if (entryAt(app, view.claudes_pick)) |e| e == .fold else false;
    const keys = if (on_fold)
        (if (view.claudes_others) " ⏎ fold   esc fold " else " ⏎ open   esc back ")
    else
        " ⏎ type   space card   H hand off   esc back ";
    try bench.say(w, x0, foot, keys, r.dim, r.panel, false);
}
