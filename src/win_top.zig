//! The drawer's top pane: a tab strip over a fixed slot of rows, above the orchestrator's chat.
//! The pulse is its first tab, what the orchestrator did; Your move, which stood there before,
//! is the second. Another tab is one more entry of `Tab` and a branch of `body`.
const std = @import("std");
const keys = @import("keys.zig");
const tickets = @import("board.zig");
const feed = @import("feed.zig");
const app_mod = @import("app.zig");
const draw = @import("draw.zig");
const win_feed = @import("win_feed.zig");
const plan_ctl = @import("plan_ctl.zig");
const App = app_mod.App;
const anyKey = app_mod.anyKey;
const Writer = std.Io.Writer;
const cellCount = draw.cellCount;

pub const Tab = enum {
    pulse,
    move,

    fn label(t: Tab) []const u8 {
        return @tagName(t);
    }
};

/// Whether Your move is a tab: it is where the drawer holds it, not where Plan's workbench does.
pub fn hasMove(app: *const App) bool {
    return !(plan_ctl.planShown(app) and app.workbench());
}

/// The tabs of the strip now, in order.
fn tabsOf(app: *const App, out: *[tab_count]Tab) []const Tab {
    var n: usize = 0;
    for (std.enums.values(Tab)) |t| if (t != .move or hasMove(app)) {
        out[n] = t;
        n += 1;
    };
    return out[0..n];
}

const tab_count = std.enums.values(Tab).len;

/// The tab shown: the one picked, or the pulse when the picked one is not there.
pub fn current(app: *const App) Tab {
    return if (app.top_tab == .move and !hasMove(app)) .pulse else app.top_tab;
}

const strip_rows = 1;
const rule_rows = 1;

/// The screen row, from the column's top edge, of the feed's first line.
pub const feed_y = 1 + strip_rows;

/// The rows the chat never gives up to the top pane.
pub const keep_chat = 6;

/// How far one step of the wheel scrolls the pulse.
const wheel_rows = 3;

/// The slot's rows: 6, 3 at half a screen, more only for Your move when it needs them, and never
/// so many that the chat has less than `keep_chat`.
pub fn slot(app: *const App) u16 {
    var rows: usize = if (app.halfHome()) 3 else 6;
    var f: feed.Feed = undefined;
    if (hasMove(app) and app.feedBuilt(&f)) rows = @max(rows, f.height());
    return @intCast(@min(rows, app.view_h -| 1 -| 1 -| strip_rows -| rule_rows -| keep_chat));
}

/// Where the chat's pane starts in the orchestrator's window: under the top edge, and when the
/// top pane is drawn, under the strip, the slot and the rule too.
pub fn height(app: *const App) u16 {
    if (!app.topShown()) return 1;
    return 1 + strip_rows + slot(app) + rule_rows;
}

/// The line of the feed that screen row `y` is, when it is in the slot.
pub fn feedLine(app: *const App, y: u16) ?usize {
    if (y < feed_y or y >= feed_y + slot(app)) return null;
    return y - feed_y;
}

const row_max = 64;

pub const Row = struct {
    /// When the newest event of the row was made, in seconds since the epoch.
    at: i64,
    ticket: ?u32,
    why: []const u8,
    what: []const u8,
};

/// The pulse's rows: newest first, the events of one why in one minute one row.
pub const Pulse = struct {
    rows: [row_max]Row = undefined,
    n: usize = 0,
    buf: [8192]u8 = undefined,
    used: usize = 0,

    fn keep(p: *Pulse, parts: []const []const u8) []const u8 {
        const from = p.used;
        for (parts, 0..) |part, i| {
            if (i > 0) p.push(", ");
            p.push(part);
        }
        return p.buf[from..p.used];
    }

    fn push(p: *Pulse, text: []const u8) void {
        const n = @min(text.len, p.buf.len - p.used);
        @memcpy(p.buf[p.used..][0..n], text[0..n]);
        p.used += n;
    }
};

/// Whether the orchestrator in the drawer is the one `event` is of: a project's own takes its
/// project's, the machine-wide one the events of none.
fn ofThis(app: *const App, event: tickets.PulseEvent) bool {
    const at = app.orchestratorSession() orelse return event.project == null;
    const s = app.sessions.items[at];
    const project = event.project orelse return std.mem.eql(u8, s.name, "orchestrator");
    return s.orchestratorOf(project);
}

fn nextOf(app: *const App, events: []const tickets.PulseEvent, from: usize) ?usize {
    for (events[@min(from, events.len)..], from..) |event, i| if (ofThis(app, event)) return i;
    return null;
}

/// `p` filled from the board: this orchestrator's events, those of one why in one minute joined.
pub fn pulseOf(app: *const App, p: *Pulse) void {
    p.* = .{};
    const b = if (app.board) |*b| b else return;
    const events = b.pulse();
    var at = nextOf(app, events, 0);
    while (at) |first| {
        if (p.n == row_max) return;
        var whats: [16][]const u8 = undefined;
        var n: usize = 0;
        var ticket: ?u32 = null;
        var last = first;
        var i = first;
        // newest first, so the joined words are read back oldest first: the order it happened in
        while (true) {
            if (n < whats.len) {
                whats[n] = events[i].what;
                n += 1;
            }
            if (ticket == null) ticket = events[i].ticket;
            last = i;
            const next = nextOf(app, events, i + 1) orelse break;
            const same = std.mem.eql(u8, events[next].why, events[first].why) and
                @divFloor(events[next].epoch(), 60) == @divFloor(events[first].epoch(), 60);
            if (!same) break;
            i = next;
        }
        std.mem.reverse([]const u8, whats[0..n]);
        p.rows[p.n] = .{ .at = events[first].epoch(), .ticket = ticket, .why = events[first].why, .what = p.keep(whats[0..n]) };
        p.n += 1;
        at = nextOf(app, events, last + 1);
    }
}

/// `HH:MM` of `at`, in the human's own time.
fn clock(buf: *[5]u8, app: *const App, at: i64) []const u8 {
    const day = @mod(at + app.utc_offset, 86400);
    return std.fmt.bufPrint(buf, "{d:0>2}:{d:0>2}", .{ @as(u32, @intCast(@divFloor(day, 3600))), @as(u32, @intCast(@divFloor(@mod(day, 3600), 60))) }) catch buf;
}

/// What the top pane draws its slot from.
pub const Body = struct {
    feed: ?*const feed.Feed = null,
    pulse: ?*const Pulse = null,
};

/// What the column's slot draws as text, recorded for the frame's grab: each pulse line, and the
/// feed's lines that are one run of text, at the cells `paint` puts them in, so a `#N` in either
/// is a target.
pub fn record(app: *App, left: u16) !void {
    if (!app.topShown() or app.view_w < 6) return;
    var f: feed.Feed = undefined;
    var p: Pulse = undefined;
    const body = bodyOf(app, &f, &p);
    const rows = slot(app);
    app.grab.pane(.{ .x = left + 1, .y = feed_y, .w = app.view_w - 2, .h = rows });
    const inner: usize = app.view_w - 2;
    for (0..rows) |line| {
        const y: u16 = @intCast(line + feed_y);
        var full: [512]u8 = undefined;
        var cut: [512]u8 = undefined;
        if (body.pulse) |pulse| {
            const at = app.pulse_top + line;
            if (at >= pulse.n) break;
            const text = draw.clipMark(&cut, pulseSaid(&full, app, pulse.rows[at]), inner -| 2);
            try app.grab.row(app.gpa, left + 2, y, text, null);
        } else if (body.feed) |feed_| {
            if (line >= feed_.count()) break;
            const start = win_feed.textStart(app, feed_, line) orelse continue;
            if (start + 1 >= inner) continue;
            const text = draw.clipMark(&cut, feed_.line(line).text, inner - start - 1);
            try app.grab.row(app.gpa, left + 1 + @as(u16, @intCast(start)), y, text, null);
        }
    }
}

/// A pulse row as its line says it: the time, its why and what it did.
fn pulseSaid(buf: []u8, app: *const App, r: Row) []const u8 {
    var time: [5]u8 = undefined;
    return (if (r.why.len > 0)
        std.fmt.bufPrint(buf, "{s} {s} → {s}", .{ clock(&time, app, r.at), r.why, r.what })
    else
        std.fmt.bufPrint(buf, "{s} {s}", .{ clock(&time, app, r.at), r.what })) catch buf[0..0];
}

/// The body of the tab shown, built once for the column.
pub fn bodyOf(app: *const App, f: *feed.Feed, p: *Pulse) Body {
    if (current(app) == .pulse) {
        pulseOf(app, p);
        return .{ .pulse = p };
    }
    return .{ .feed = if (app.feedOf(f)) f else null };
}

/// Row `row` of the top pane, `inner` cells wide: 0 is the strip, then the slot, then the rule.
pub fn paint(app: *const App, w: *Writer, pen: *draw.Pen, body: Body, row: usize, inner: u16) !void {
    const dim = draw.ink(app, "dim", 8);
    if (row == 0) return paintStrip(app, w, pen, inner);
    if (row > slot(app)) {
        try pen.set(w, draw.onPanel(app, dim), null);
        for (0..inner) |_| try w.writeAll("─");
        return;
    }
    if (body.pulse) |p| return paintPulse(app, w, pen, p, row - 1, inner);
    if (body.feed) |f| if (row - 1 < f.count()) return win_feed.feedRow(app, w, pen, f, row - 1, inner);
    try pen.set(w, draw.onPanel(app, .{}), null);
    for (0..inner) |_| try w.writeAll(" ");
}

/// A tab's cells in the strip: its name with a cell either side.
fn tabCells(t: Tab) usize {
    return t.label().len + 2;
}

/// The tab of the strip's cell `x`, counted from the column's first inside cell.
fn tabAt(app: *const App, x: usize) ?Tab {
    var buf: [tab_count]Tab = undefined;
    var at: usize = 1;
    for (tabsOf(app, &buf)) |t| {
        if (x >= at and x < at + tabCells(t)) return t;
        at += tabCells(t);
    }
    return null;
}

fn paintStrip(app: *const App, w: *Writer, pen: *draw.Pen, inner: u16) !void {
    const dim = draw.ink(app, "dim", 8);
    var bold = draw.yours(app);
    bold.flags.bold = true;
    try pen.set(w, draw.onPanel(app, .{}), null);
    try w.writeAll(" ");
    var cells: usize = 1;
    var buf: [tab_count]Tab = undefined;
    const tabs = tabsOf(app, &buf);
    for (tabs) |t| {
        const on = tabs.len > 1 and t == current(app);
        try pen.set(w, draw.onPanel(app, if (on) bold else dim), null);
        try w.writeAll(" ");
        try w.writeAll(t.label());
        try w.writeAll(" ");
        cells += tabCells(t);
    }
    try pen.set(w, draw.onPanel(app, .{}), null);
    for (0..@as(usize, inner) -| cells) |_| try w.writeAll(" ");
}

fn paintPulse(app: *const App, w: *Writer, pen: *draw.Pen, p: *const Pulse, line: usize, inner: u16) !void {
    const dim = draw.ink(app, "dim", 8);
    const at = app.pulse_top + line;
    if (p.n == 0 or at >= p.n) {
        const text: []const u8 = if (p.n == 0 and line == 0) " nothing done yet" else "";
        try pen.set(w, draw.onPanel(app, dim), null);
        try w.writeAll(text);
        try pen.set(w, draw.onPanel(app, .{}), null);
        for (0..@as(usize, inner) -| cellCount(text)) |_| try w.writeAll(" ");
        return;
    }
    const r = p.rows[at];
    var time: [5]u8 = undefined;
    var full: [512]u8 = undefined;
    const said = if (r.why.len > 0)
        std.fmt.bufPrint(&full, "{s} {s} → {s}", .{ clock(&time, app, r.at), r.why, r.what }) catch full[0..0]
    else
        std.fmt.bufPrint(&full, "{s} {s}", .{ clock(&time, app, r.at), r.what }) catch full[0..0];
    var cut_buf: [512]u8 = undefined;
    const text = draw.clipMark(&cut_buf, said, @as(usize, inner) -| 1);
    const lit = app.feedFocused() and at == app.pulse_pick;
    const quiet = if (lit) draw.chip(app) else dim;
    const loud: @TypeOf(quiet) = if (lit) draw.chip(app) else .{};
    try pen.set(w, draw.onPanel(app, .{}), null);
    try w.writeAll(" ");
    const arrow_at = 5 + 1 + r.why.len + 1;
    const edges = [_]usize{ 0, 5, if (r.why.len > 0) arrow_at else 5, if (r.why.len > 0) arrow_at + "→".len else 5, text.len };
    const styles = [_]@TypeOf(quiet){ quiet, loud, quiet, loud };
    for (styles, 0..) |style, k| {
        const lo = @min(edges[k], text.len);
        const hi = @min(edges[k + 1], text.len);
        if (lo >= hi) continue;
        try pen.set(w, draw.onPanel(app, style), null);
        try w.writeAll(text[lo..hi]);
    }
    try pen.set(w, draw.onPanel(app, if (lit) quiet else .{}), null);
    for (0..@as(usize, inner) -| (1 + cellCount(text))) |_| try w.writeAll(" ");
}

/// The strip's next tab, or the last's successor wrapping.
fn step(app: *App, by: isize) void {
    var buf: [tab_count]Tab = undefined;
    const tabs = tabsOf(app, &buf);
    const now: isize = @intCast(std.mem.indexOfScalar(Tab, tabs, current(app)).?);
    app.top_tab = tabs[@intCast(@mod(now + by, @as(isize, @intCast(tabs.len))))];
    app.dirty = true;
}

/// A key on the top pane, while the drawer has the keys in normal mode: `tab` and `shift+tab`
/// change tab; on the pulse, `j` `k` move the pick and `⏎` or `space` open its ticket's card.
/// Whether the key was its own.
pub fn press(app: *App, key: []const u8) !bool {
    if (!app.topShown()) return false;
    if (anyKey(key, &.{"\t"})) return stepped(app, 1);
    if (anyKey(key, &.{"\x1b[Z"})) return stepped(app, -1);
    if (current(app) != .pulse) return false;
    var p: Pulse = undefined;
    pulseOf(app, &p);
    if (p.n == 0) return false;
    app.pulse_pick = @min(app.pulse_pick, p.n - 1);
    if (anyKey(key, &.{ "j", "\x1b[B", "\x1bOB" })) {
        app.pulse_pick = @min(app.pulse_pick + 1, p.n - 1);
    } else if (anyKey(key, &.{ "k", "\x1b[A", "\x1bOA" })) {
        app.pulse_pick -|= 1;
    } else if (anyKey(key, &.{ "\r", " " })) {
        try open(app, p.rows[app.pulse_pick]);
    } else return false;
    follow(app, p.n);
    app.dirty = true;
    return true;
}

fn stepped(app: *App, by: isize) bool {
    step(app, by);
    return true;
}

/// The pulse scrolled so that the pick is in the slot, and not past its last row.
fn follow(app: *App, n: usize) void {
    const room: usize = slot(app);
    if (app.pulse_pick < app.pulse_top) app.pulse_top = app.pulse_pick;
    if (room > 0 and app.pulse_pick >= app.pulse_top + room) app.pulse_top = app.pulse_pick + 1 - room;
    app.pulse_top = @min(app.pulse_top, n -| room);
}

fn open(app: *App, row: Row) !void {
    const id = row.ticket orelse return;
    app.pickPlan(id);
    _ = try app.openDetail(id);
}

/// The mouse on the top pane: a click on a tab changes it, one on a pulse row picks it and opens
/// its ticket's card, the wheel over the pulse scrolls it. Whether the mouse was its own; Your
/// move's rows are the feed's.
pub fn mouse(app: *App, m: keys.Mouse) !bool {
    if (!app.sided() or !app.topShown() or m.y < 1) return false;
    const left = app.term_w - app.view_w;
    if (m.x < left + 2 or m.x + 2 > app.term_w) return false;
    const y: u16 = m.y;
    if (y > strip_rows + slot(app)) return false;
    var p: Pulse = undefined;
    if (m.wheel()) {
        if (current(app) != .pulse or m.sideways()) return false;
        pulseOf(app, &p);
        const room: usize = slot(app);
        if (m.code & 1 == 0) app.pulse_top -|= wheel_rows else app.pulse_top += wheel_rows;
        app.pulse_top = @min(app.pulse_top, p.n -| room);
        app.dirty = true;
        return true;
    }
    if (!m.leftPress()) return false;
    const view = &app.home.?;
    if (y == strip_rows) {
        if (tabAt(app, m.x - (left + 1))) |t| {
            app.top_tab = t;
            app.dirty = true;
        }
        return true;
    }
    if (current(app) != .pulse) return false;
    pulseOf(app, &p);
    const at = app.pulse_top + (y - 1 - strip_rows);
    view.focus = .orchestrator;
    if (app.sideDue()) app.normal = true;
    app.dirty = true;
    if (at >= p.n) return true;
    app.pulse_pick = at;
    try open(app, p.rows[at]);
    return true;
}

fn testBoard(json: []const u8) !tickets.Board {
    return tickets.Board.parse(std.testing.allocator, json);
}

test "events of one why in one minute are one row, oldest what first, newest row first" {
    var board = try testBoard(
        \\{"tickets":[],"pulse":[
        \\{"at":"2026-11-29T19:22:50Z","ticket":1230,"why":"#1224 landed","project":null,"what":"3rd in next"},
        \\{"at":"2026-11-29T19:22:40Z","ticket":1230,"why":"#1224 landed","project":null,"what":"#1230 freed"},
        \\{"at":"2026-11-29T19:22:10Z","ticket":1224,"why":"#1224 landed","project":null,"what":"check passed"},
        \\{"at":"2026-11-29T19:21:10Z","ticket":7,"why":"","project":null,"what":"answered ask"},
        \\{"at":"2026-11-29T19:20:10Z","ticket":8,"why":"","project":"tlon","what":"not mine"}]}
    );
    defer board.deinit();
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.board = board;
    var p: Pulse = undefined;
    pulseOf(&app, &p);
    try std.testing.expectEqual(@as(usize, 2), p.n);
    try std.testing.expectEqualStrings("check passed, #1230 freed, 3rd in next", p.rows[0].what);
    try std.testing.expectEqualStrings("#1224 landed", p.rows[0].why);
    try std.testing.expectEqual(@as(?u32, 1230), p.rows[0].ticket);
    try std.testing.expectEqualStrings("answered ask", p.rows[1].what);
}

test "the tabs are laid along the strip, each a click; Your move is one only where the drawer holds it" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    try std.testing.expectEqual(@as(?Tab, null), tabAt(&app, 0));
    try std.testing.expectEqual(@as(?Tab, .pulse), tabAt(&app, 1));
    try std.testing.expectEqual(@as(?Tab, .pulse), tabAt(&app, 7));
    try std.testing.expectEqual(@as(?Tab, .move), tabAt(&app, 8));
    try std.testing.expectEqual(@as(?Tab, null), tabAt(&app, 14));
}
