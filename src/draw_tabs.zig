//! The plan under its head: Needs you's window, then one frame with the tabs in its top border,
//! the rail of things on the left, the thing picked on the right, and its keys in the bottom border.
const std = @import("std");
const theme = @import("theme.zig");
const color = @import("color.zig");
const bench = @import("parts.zig");
const app_mod = @import("app.zig");
const model = @import("model.zig");
const tickets = @import("board.zig");
const sheets = @import("plan.zig");
const tabs = @import("tabs.zig");
const draw = @import("draw.zig");
const keys = @import("keys.zig");
const keybar = @import("keybar.zig");
const side = @import("side.zig");
const win_move = @import("win_move.zig");
const win_now = @import("win_now.zig");
const text_mod = @import("text.zig");
const plan_ctl = @import("plan_ctl.zig");
const draw_making = @import("draw_making.zig");
const making = @import("making.zig");
const draw_machine = @import("draw_machine.zig");
const draw_lanes = @import("draw_lanes.zig");
const lane_ctl = @import("lane_ctl.zig");
const machine = @import("machine.zig");
const actions = @import("actions.zig");
const App = app_mod.App;
const Writer = std.Io.Writer;
const cellCount = draw.cellCount;

/// The frame on the screen: where it is, and how many cells its rail takes.
pub const Frame = struct {
    x: u16,
    y: u16,
    w: u16,
    h: u16,
    rail: u16,
    /// How many planning asks wait on the human: Want's tab says so.
    asks: usize = 0,

    /// The column of the rule between the rail and the right.
    fn rule(f: Frame) u16 {
        return f.x + f.rail + 1;
    }

    fn rightX(f: Frame) u16 {
        return f.rule() + 2;
    }

    fn rightW(f: Frame) usize {
        return @as(usize, f.x + f.w) -| 2 -| f.rightX();
    }

    fn body(f: Frame) usize {
        return f.h -| 2;
    }

    /// Whether the rail is all the frame holds: its rule is the frame's own right edge.
    fn railOnly(f: Frame) bool {
        return f.rule() + 2 >= f.x + f.w;
    }
};

/// Under this many cells the frame is the rail alone: there is no room for a right pane.
pub const rail_only_below = 60;

/// The frame where it sits. The rail's width goes by the frame's with no card open, never by
/// what is in it, so the rule between the two stays put from tab to tab and as a card opens: 60
/// cells in a frame of 200, 54 of 150, 50 of 110, 40 of 90, and half of a narrower one; under
/// `rail_only_below` cells the rail is the whole of it. An open card is drawn over the frame, so
/// it keeps its width; beside a Claude's column it is the rail alone.
pub fn frame(app: *const App, _: *const sheets.Sheet) Frame {
    const at = plan_ctl.planSlot(app, .rail);
    const rail = @min(railOf(app.columnRoom() -| 2), at.w -| 3);
    const beside = app.boardW() < app.columnRoom();
    const asks = if (app.board) |*b| making.planningAsks(b) else 0;
    if (beside or at.w < rail_only_below) return .{ .x = at.x, .y = at.y, .w = rail + 3, .h = at.h, .rail = rail, .asks = asks };
    return .{ .x = at.x, .y = at.y, .w = at.w, .h = at.h, .rail = rail, .asks = asks };
}

/// The cells Want's tab keeps after its name for the count, whether or not there is one, so a
/// count changing moves nothing.
const count_room = 5;

/// What follows tab `tab`'s name in its label, `count_room` cells of it: the planning asks waiting
/// on Want, as " ◇ 1 " or " ◇ 9+", blank with none.
fn tabCount(f: Frame, tab: tabs.Tab, buf: []u8) []const u8 {
    if (tab != .want) return "";
    if (f.asks == 0) return "     ";
    if (f.asks > 9) return " \u{25c7} 9+";
    return std.fmt.bufPrint(buf, " \u{25c7} {d} ", .{f.asks}) catch "";
}

fn railOf(w: u16) u16 {
    if (w < rail_only_below) return w -| 3;
    return if (w >= 200) 60 else if (w >= 150) 54 else if (w >= 110) 50 else if (w >= 90) 40 else w / 2;
}

/// Where tab `tab`'s label is in the top border: its first cell and its width.
pub fn tabAt(f: Frame, tab: tabs.Tab) struct { x: u16, w: u16 } {
    var x: u16 = f.x + 2;
    for (std.enums.values(tabs.Tab)) |t| {
        const w: u16 = @intCast(cellCount(t.label()) + @as(usize, if (t == .want) count_room else 0) + 2);
        if (t == tab) return .{ .x = x, .w = w };
        x += w + 1;
    }
    unreachable;
}

/// The fewest cells worth giving the name of the thing gone into.
const crumb_least = 12;

/// Whether, gone into a thing, the labels leave its name too little of the border: the labels
/// after the tab shown then give way to it.
pub fn crumbTight(f: Frame, deep: bool, last_tab: tabs.Tab) bool {
    const last = tabAt(f, last_tab);
    return deep and last.x + last.w + 1 + crumb_least > f.rule();
}

/// The first row of `win`'s that a body of `body` lines shows, the pick kept in view.
fn topOf(app: *const App, sheet: *const sheets.Sheet, win: sheets.Window, body: usize) usize {
    const mine = sheet.span(win);
    const natural = natural: {
        const at = sheet.rowOf(app.home.?.plan_pick) orelse break :natural 0;
        if (at < mine.start or at >= mine.start + mine.len) break :natural 0;
        break :natural sheets.windowTop(at - mine.start, mine.len, body, 0);
    };
    return draw_making.shownTop(app, draw_making.list_slot, natural, mine.len, body);
}

/// The plan's windows, under its head.
pub fn paint(app: *App, w: *Writer, r: theme.Roles, sheet: *const sheets.Sheet, view: model.HomeView) !void {
    var y: u16 = 2;
    while (y < app.view_h) : (y += 1) try bench.fill(w, 0, y, app.boardW(), r.ground);
    try tabFrame(app, w, r, sheet, view);
    if (app.sent_refused) |why| {
        try footSay(w, frame(app, sheet), why, "✗", r.failed, r.panel);
    } else if (sheet.picked(view.plan_pick)) |row| if (row.kind == .need) {
        if (app.refusalOf(app.board.?.needsYou()[row.item].id)) |why| try footSay(w, frame(app, sheet), why, "✗", r.failed, r.panel);
    };
    var ask_buf: [240]u8 = undefined;
    if (plan_ctl.askingText(app, &ask_buf)) |question| try footSay(w, frame(app, sheet), question, "?", r.on_accent, r.accent);
}

/// Words across the frame's foot, whole, behind `mark`: the last of their lines in the border's
/// place and the ones before it over the rows above. babylon's refusal, or what the plan asks.
fn footSay(w: *Writer, f: anytype, why: []const u8, mark: []const u8, fg: @FieldType(theme.Roles, "text"), bg: @FieldType(theme.Roles, "text")) !void {
    if (f.h < 4 or f.w < 24) return;
    const room = f.w -| 6;
    var lines: [8][]const u8 = undefined;
    var n: usize = 0;
    var rest = why;
    while (rest.len > 0 and n < lines.len and n + 2 < f.h) : (n += 1) {
        const broken = text_mod.breakLine(rest, if (n == 0) room -| 2 else room);
        lines[n] = broken.line;
        rest = broken.rest;
    }
    for (lines[0..n], 0..) |line, i| {
        const yy = f.y + f.h - n + i;
        try draw.repeat(w, f.x + 1, yy, " ", f.w -| 3, fg, bg);
        if (i == 0) try bench.say(w, f.x + 2, yy, mark, fg, bg, true);
        try bench.say(w, f.x + if (i == 0) @as(usize, 4) else 2, yy, line, fg, bg, false);
    }
}

/// Making's or Want's panels, where the frame is wide and tall enough to hold them: the tab is one
/// of the two and the frame lists its things, not Needs you's or what is being made.
pub fn makingLayout(app: *const App, sheet: *const sheets.Sheet) ?draw_making.Layout {
    if (app.home == null or !plan_ctl.hasPanels(plan_ctl.tabShown(app)) or listed(app, sheet) != .rail) return null;
    const f = frame(app, sheet);
    if (f.h < 4 or f.w < 24) return null;
    var need: [making.max_panels]draw_making.Need = undefined;
    return draw_making.layout(.{ .x = f.x + 1, .y = f.y + 1, .w = f.w - 3, .h = f.h - 2 }, draw_making.needs(app, &need), plan_ctl.tabShown(app) == .making);
}

/// Where the card or head picked up at `from` lands when the pointer lets go at `m`.
pub fn lanesDrop(app: *App, m: keys.Mouse, from: sheets.LanePick) ?lane_ctl.Drop {
    var sheet: sheets.Sheet = undefined;
    if (!plan_ctl.planSheet(app, &sheet)) return null;
    const f = frame(app, &sheet);
    if (!draw_lanes.on(app) or f.w < 40) return null;
    return draw_lanes.dropAt(app, lanesArea(app, f), m.x, m.y, from);
}

/// The most planning asks the strip over the lanes lists, before it says how many more.
const strip_asks = 4;

/// The rows over the lanes board that `plans with you` takes, which the board has no panel for:
/// an ask each, and a row for the rest.
fn planStrip(app: *const App) u16 {
    const b = if (app.board) |*b| b else return 0;
    var at: [making.max_plans]usize = undefined;
    const n = making.planningNeeds(b, plan_ctl.planSee(app).scope(), &at);
    return @intCast(@min(n, strip_asks) + @intFromBool(n > strip_asks));
}

/// The frame's interior under the strip, where the lanes board is drawn.
fn lanesArea(app: *const App, f: Frame) sheets.Rect {
    const strip = planStrip(app);
    return .{ .x = f.x + 1, .y = f.y + 1 + strip, .w = f.w - 3, .h = f.h - 2 -| strip };
}

fn paintStrip(app: *const App, w: *Writer, r: theme.Roles, f: Frame) !void {
    var ls: making.Lines = undefined;
    making.lines(&app.board.?, plan_ctl.planSee(app).scope(), .plans, &ls);
    for (ls.slice(), 0..) |line, i| {
        const y: u16 = f.y + 1 + @as(u16, @intCast(i));
        if (i >= strip_asks) {
            var more: [32]u8 = undefined;
            const said = std.fmt.bufPrint(&more, "+{d} more", .{ls.n - strip_asks}) catch "";
            return draw.sayCut(w, f.x + 4, y, said, f.w -| 7, r.dim, r.panel, false);
        }
        try bench.say(w, f.x + 2, y, "\u{25c7}", r.you, r.panel, true);
        try draw.sayCut(w, f.x + 4, y, line.label, f.w -| 7, r.text, r.panel, false);
    }
}

/// A click on the strip over the lanes opens that ask's card; whether it was on one.
fn stripClick(app: *App, f: Frame, m: keys.Mouse) !bool {
    const first = f.y + 1;
    if (m.y < first or m.y >= first + planStrip(app)) return false;
    var ls: making.Lines = undefined;
    making.lines(&app.board.?, plan_ctl.planSee(app).scope(), .plans, &ls);
    const at = m.y - first;
    if (at < ls.n and at < strip_asks) try plan_ctl.openNeed(app, ls.items[at].need.?);
    return true;
}

/// Machine's panels, where the frame is wide and tall enough to hold them, as Making's.
pub fn machineLayout(app: *const App, sheet: *const sheets.Sheet) ?draw_machine.Layout {
    if (app.home == null or plan_ctl.tabShown(app) != .machine or listed(app, sheet) != .rail) return null;
    const f = frame(app, sheet);
    if (f.h < 4 or f.w < 24) return null;
    return draw_machine.layout(.{ .x = f.x + 1, .y = f.y + 1, .w = f.w - 3, .h = f.h - 2 }, machine.units(&app.board.?).len, app.actions.n);
}

fn tabFrame(app: *App, w: *Writer, r: theme.Roles, sheet: *const sheets.Sheet, view: model.HomeView) !void {
    const f = frame(app, sheet);
    if (f.h < 4 or f.w < 24) return;
    const panels = makingLayout(app, sheet);
    const machine_panels = machineLayout(app, sheet);
    const whole = !f.railOnly() and panels == null and machine_panels == null;
    const shown = plan_ctl.tabShown(app);
    const last_tab = tabs.Tab.last(plan_ctl.machineShown(app));
    const picked = sheet.picked(view.plan_pick);
    const focused = !app.columnFocused() and picked != null;
    const edge = if (focused) r.text else r.dim;
    const end = f.x + f.w - 1;
    for (f.y..f.y + f.h) |yy| try bench.fill(w, f.x, yy, f.w - 1, r.panel);

    // the top border: the tabs, where the rail has gone into a thing its name, then the right's title
    try bench.say(w, f.x, f.y, "╭", edge, r.panel, false);
    try draw.repeat(w, f.x + 1, f.y, "─", f.w -| 3, edge, r.panel);
    try bench.say(w, end - 1, f.y, "╮", edge, r.panel, false);
    if (whole) try bench.say(w, f.rule(), f.y, "┬", edge, r.panel, false);
    // with the pick on a Needs-you item the rail lists those, which are no tab's
    const on_needs = if (picked) |row| row.kind == .need else false;
    const tight = crumbTight(f, view.deep, last_tab) and !on_needs;
    for (std.enums.values(tabs.Tab)) |tab| {
        if (@backingInt(tab) > @backingInt(last_tab)) break;
        if (tight and @backingInt(tab) > @backingInt(shown)) break;
        const at = tabAt(f, tab);
        var buf: [16]u8 = undefined;
        const label = std.fmt.bufPrint(&buf, " {s}", .{tab.label()}) catch "";
        const current = tab == shown and !on_needs;
        const ink = if (current) r.on_accent else r.dim;
        const ground = if (current) r.accent else r.panel;
        try bench.say(w, at.x, f.y, label, ink, ground, current);
        var count: [12]u8 = undefined;
        const said = tabCount(f, tab, &count);
        try bench.say(w, at.x + cellCount(label), f.y, said, if (current) r.on_accent else r.you, ground, true);
        try bench.say(w, at.x + cellCount(label) + cellCount(said), f.y, " ", ink, ground, current);
    }
    const b = &app.board.?;
    var head_buf: [160]u8 = undefined;
    if (on_needs) {
        const from = tabAt(f, last_tab).x + tabAt(f, last_tab).w + 1;
        if (from + 14 < f.rule()) try bench.say(w, from, f.y, " ▲ needs you ", r.on_accent, r.accent, true);
    } else if (view.deepThing()) |d| {
        const last = tabAt(f, if (tight) shown else last_tab);
        const from = last.x + last.w + 1;
        var crumb: [168]u8 = undefined;
        const said = std.fmt.bufPrint(&crumb, " › {s} ", .{tabs.title(b, tabs.deepRow(b, d), &head_buf)}) catch "";
        try draw.sayCut(w, from, f.y, said, @as(usize, f.rule()) -| from -| 1, r.text, r.panel, true);
    }
    if (picked) |row| title: {
        if (panels != null or machine_panels != null) break :title;
        var title_buf: [160]u8 = undefined;
        const title = tabs.paneHead(b, row.*, &title_buf);
        if (title.len > 0) {
            var said: [168]u8 = undefined;
            try draw.sayCut(w, f.rightX(), f.y, std.fmt.bufPrint(&said, " {s} ", .{title}) catch "", f.rightW(), r.text, r.panel, true);
        }
    }

    for (f.y + 1..f.y + f.h - 1) |yy| {
        try bench.say(w, f.x, yy, "│", edge, r.panel, false);
        if (whole) try bench.say(w, f.rule(), yy, "│", r.dim, r.panel, false);
        try bench.say(w, end - 1, yy, "│", edge, r.panel, false);
    }
    try bench.say(w, f.x, f.y + f.h - 1, "╰", edge, r.panel, false);
    try draw.repeat(w, f.x + 1, f.y + f.h - 1, "─", f.w -| 3, edge, r.panel);
    if (whole) try bench.say(w, f.rule(), f.y + f.h - 1, "┴", edge, r.panel, false);
    try bench.say(w, end - 1, f.y + f.h - 1, "╯", edge, r.panel, false);
    var key_list: [16]keybar.Key = undefined;
    var keys_buf: [256]u8 = undefined;
    const said = keybar.write(&keys_buf, "", keysOf(app, picked, view, &key_list));
    var spaced: [260]u8 = undefined;
    try draw.sayCut(w, f.x + 1, f.y + f.h - 1, std.fmt.bufPrint(&spaced, " {s} ", .{said}) catch said, f.w -| 4, r.dim, r.panel, false);
    if (app.sentSaid()) |sent| {
        var sent_buf: [140]u8 = undefined;
        const told = std.fmt.bufPrint(&sent_buf, " → babylon {s} ", .{sent}) catch sent;
        const room = f.w -| (cellCount(said) + 8);
        const cut = text_mod.clip(told, room);
        if (cut.len == told.len) try bench.say(w, (end - 2) -| cellCount(told), f.y + f.h - 1, told, r.text, r.panel, false);
    }

    if (draw_lanes.on(app) and f.w >= 40) {
        try draw_lanes.paint(app, w, r, lanesArea(app, f));
        return paintStrip(app, w, r, f);
    }
    if (panels) |lay| return draw_making.paint(app, w, r, lay, sheet);
    if (machine_panels) |lay| return draw_machine.paint(app, w, r, lay, sheet);

    // the rail
    const body = f.body();
    const win = listed(app, sheet);
    const mine = sheet.span(win);
    const top = topOf(app, sheet, win, body);
    app.grab.pane(.{ .x = f.x + 1, .y = f.y + 1, .w = f.rail, .h = @intCast(body) });
    bench.tap = .{ .grab = &app.grab, .gpa = app.gpa };
    for (0..body) |line| {
        const at = top + line;
        if (at >= mine.len) break;
        const row = sheet.rows[mine.start + at];
        const ly = f.y + 1 + @as(u16, @intCast(line));
        if (win == .move) try win_move.paint(app, w, r, sheet, mine.start + at, ly, f.x + 1, f.rail, true) else try rowLine(app, w, r, row, f.x + 1, ly, f.rail, app.planRowLit(row));
    }
    bench.tap = null;

    // the right: the thing's rows, or its lines
    const row = picked orelse return;
    if (!whole) return;
    const rx = f.rightX();
    const rw = f.rightW();
    app.grab.pane(.{ .x = rx, .y = f.y + 1, .w = @intCast(rw), .h = @intCast(body) });
    bench.tap = .{ .grab = &app.grab, .gpa = app.gpa };
    defer bench.tap = null;
    if (row.win == .rail and tabs.opens(row.kind)) {
        var rows: sheets.Sheet = undefined;
        rows.reset();
        tabs.items(&rows, b, plan_ctl.deepOf(row.*), plan_ctl.planSee(app), false);
        if (row.kind == .goal) return goalPane(app, w, r, f, row.*, &rows);
        for (rows.rows[0..@min(rows.n, body)], 0..) |item, line| try rowLine(app, w, r, item, rx - 1, f.y + 1 + @as(u16, @intCast(line)), rw + 1, false);
        return;
    }
    return cardPane(app, w, r, row, rx, f.y + 1, rw, body);
}

/// What the plan says of the ticket or thing `row`, in the `rw` cells from column `rx` and the
/// `body` rows from `top`: its fields, its picture, the words babylon has of it.
pub fn cardPane(app: *App, w: *Writer, r: theme.Roles, row: *const sheets.Row, rx: u16, top: u16, rw: usize, body: usize) !void {
    // every pane's words start one cell in, where a goal's rows have their marks
    const tx = rx + 1;
    const tw = rw -| 1;
    var lines: sheets.Lines = .{};
    side.fill(app, row.*, tw, &lines);
    const of = @as(u64, @backingInt(row.kind)) << 48 | @as(u64, row.ticket orelse 0) << 16 | (@as(u64, row.item) & 0xffff);
    if (app.side_scroll_of != of) {
        app.side_scroll_of = of;
        app.side_scroll = 0;
    }
    const skip = app.side_scroll;
    const was_more = app.side_more;
    app.side_page = @max(body -| 2, 1);
    app.side_more = lines.n > skip + body;
    app.side_stop = for (lines.items[0..lines.n], 0..) |line, i| {
        if (line.size == .picture and i > skip and i <= skip + app.side_page and i - skip + line.rows > body) break i;
    } else null;
    defer if (app.side_more != was_more) {
        app.dirty = true;
    };
    for (@min(skip, lines.n)..@min(lines.n, skip + body)) |i| {
        const line = lines.items[i];
        const ly = top + @as(u16, @intCast(i - skip));
        const x = tx + line.indent;
        if (line.size == .under) continue;
        if (line.size == .picture) {
            const picture = @import("picture.zig");
            const path = app.pics[line.pic].path[0..app.pics[line.pic].len];
            // a picture cut by the pane's end is not drawn: the terminal would draw it over the border
            if (i - skip + line.rows <= body) if (picture.cells(app, path, tw -| 2)) |size| {
                app.pic_want[line.pic] = .{ .x = x, .y = ly, .cols = size.cols, .rows = size.rows, .of = std.hash.Wyhash.hash(0, path) };
            };
            continue;
        }
        if (line.size == .big and i - skip + 1 < body) {
            const above = i >= 2 and lines.items[i - 2].size == .big;
            // the next big line leans up only when it is drawn big, as the card head's does
            const below = i + 2 < lines.n and lines.items[i + 2].size == .big and i + 3 - skip < body;
            try bench.sayBig(w, x, ly, line.text, r.text, r.panel, .of(above, below));
            continue;
        }
        const label = line.text[0..@min(line.label, line.text.len)];
        if (label.len > 0) try bench.say(w, x, ly, label, r.dim, r.panel, false);
        const value = line.text[label.len..];
        try draw.sayCut(w, x + cellCount(label), ly, value, tw -| line.indent -| cellCount(label), if (i == 0 or line.label == 0) r.text else wordHue(r, value), r.panel, i == 0);
    }
    const above = (lines.n + 1) -| skip;
    if (row.ticket == app.side_of and above + 1 < body) {
        if (try ticketWords(app, w, r, tx, top + @as(u16, @intCast(above)), tw, body - above, skip -| (lines.n + 1))) app.side_more = true;
    }
}

/// The colour of a row's state words, by its mark: what is being made, what waits, what is made,
/// what failed and what is the human's to try each have their own; a count or a closed thing is dim.
fn stateHue(r: theme.Roles, mark: tabs.Mark) @TypeOf(r.text) {
    return switch (mark) {
        .to_try => r.you,
        .moving, .planning => r.building,
        .waiting, .draft => r.queued,
        .landed, .works => r.landed,
        .held => r.you,
        .not_right => r.failed,
        else => r.dim,
    };
}

/// A row's state words in their colour: a stage that failed is red whatever the row's mark, since
/// a thing still being made can have failed its gate; else the mark's.
fn stateInk(r: theme.Roles, line: tabs.Line) @TypeOf(r.text) {
    if (std.mem.startsWith(u8, line.state, "failed") or std.mem.startsWith(u8, line.state, "sent back")) return r.failed;
    if (line.gate) return r.checking;
    return stateHue(r, line.mark);
}

/// The colour of what a field or a line of a ticket's words says: green for what is made or
/// works, red for what failed or was sent back, amber for what waits on the human, blue for
/// what is being made, dim for what waits its turn or is closed, else the text's own.
fn wordHue(r: theme.Roles, said: []const u8) @TypeOf(r.text) {
    const has = struct {
        fn any(text: []const u8, comptime needles: []const []const u8) bool {
            inline for (needles) |needle| if (std.mem.indexOf(u8, text, needle) != null) return true;
            return false;
        }
    }.any;
    if (has(said, &.{ "sent back", "failed", "✗", "not right" })) return r.failed;
    if (has(said, &.{ "stuck", "held for you", "paused" })) return r.you;
    if (has(said, &.{ "landed", "✔", "✓", "works", "passed", "made", "installed" })) return r.landed;
    if (has(said, &.{ "waits", "after #", "paused", "held", "queued", "not tried" })) return r.queued;
    if (has(said, &.{ "building", "being made", "reviewing", "verifying", "landing", "starting" })) return r.building;
    if (has(said, &.{ "closed", "backlog" })) return r.dim;
    return r.text;
}

/// The words babylon has of the right side's ticket, under its fields from row `y` in `rows`
/// rows: its repo, state and labels dim, where it landed and its stage in their colour, its own
/// words as written, and of the gate's last lines the one that says how it went. Its first
/// `skip` rows are scrolled away; true when rows of it are left under the last one drawn.
fn ticketWords(app: *const App, w: *Writer, r: theme.Roles, x: usize, top: u16, width: usize, room: usize, skip: usize) !bool {
    if (app.side.items.len == 0) {
        try bench.say(w, x, top, "…", r.dim, r.panel, false);
        return false;
    }
    const rows = room + skip;
    var at: usize = 0;
    var n: usize = 0;
    var blank = true;
    var in_gate = false;
    var in_comments = false;
    var headed = false;
    var lines = std.mem.splitScalar(u8, app.side.items, '\n');
    _ = lines.next();
    while (lines.next()) |raw| : (n += 1) {
        const line = std.mem.trimEnd(u8, raw, " \r");
        if (std.mem.startsWith(u8, line, "the gate's last lines")) in_gate = true;
        if (in_gate) {
            if (std.mem.indexOf(u8, line, "Result:") == null and std.mem.indexOf(u8, line, " passed") == null and std.mem.indexOf(u8, line, " failed") == null) continue;
            if (at >= rows) return true;
            const said = std.mem.trimStart(u8, line[if (std.mem.indexOf(u8, line, "] ")) |i| i + 2 else 0..], " ");
            if (at >= skip) {
                const ly = top + @as(u16, @intCast(at - skip));
                try bench.say(w, x, ly, "gate     ", r.dim, r.panel, false);
                try draw.sayCut(w, x + 9, ly, said, width -| 9, wordHue(r, said), r.panel, false);
            }
            at += 1;
            continue;
        }
        if (line.len == 0) {
            if (!blank) at += 1;
            blank = true;
            continue;
        }
        // the field above the words says the stage already
        if (std.mem.startsWith(u8, line, "stage:")) continue;
        if (!std.mem.startsWith(u8, line, "  ")) in_comments = false;
        if (std.mem.eql(u8, line, "comments:")) {
            in_comments = true;
            if (at + 1 >= rows) return true;
            if (at >= skip) try heading(w, r, x, top + @as(u16, @intCast(at - skip)), "comments", app.sized_text);
            at += 1;
            blank = false;
            continue;
        }
        blank = false;
        const landed = std.mem.startsWith(u8, line, "landed on");
        const meta = isMeta(n, line);
        if (!meta and !headed and !in_comments) {
            headed = true;
            if (at + 1 >= rows) return true;
            if (at >= skip) try heading(w, r, x, top + @as(u16, @intCast(at - skip)), "its words", app.sized_text);
            at += 1;
        }
        var short_buf: [512]u8 = undefined;
        // a comment's lines come indented under it; wrapped, only the first would be
        const said = if (landed) shortSha(&short_buf, line) else if (in_comments) std.mem.trimStart(u8, line, " ") else line;
        // what it landed as is the news; the follow-ups filed with it are a note under it
        const split = if (landed) std.mem.indexOf(u8, said, "; ") else null;
        // a comment's first line: "[kind, open, who] where", its kind in the kind's colour
        const comment = in_comments and std.mem.startsWith(u8, line, "  [");
        const kind_end = if (comment) (std.mem.indexOfAny(u8, said, ",]") orelse 0) else 0;
        const lead = if (comment) kind_end else if (meta) 0 else leadOf(said);
        const lead_ink = if (!comment) r.dim else if (std.mem.indexOf(u8, said[0..kind_end], "must_change") != null) r.failed else if (std.mem.indexOf(u8, said[0..kind_end], "must_answer") != null) r.you else r.dim;
        var rest = if (split) |i| said[0..i] else said;
        var ink = if (landed) r.landed else if (meta or comment) r.dim else r.text;
        var first = true;
        var noted = false;
        while (true) {
            while (rest.len > 0) {
                if (at >= rows) return true;
                const broke = text_mod.breakLine(rest, @max(width, 8));
                if (at >= skip) {
                    const ly = top + @as(u16, @intCast(at - skip));
                    try bench.say(w, x, ly, broke.line, ink, r.panel, false);
                    if (first and lead > 0 and lead <= broke.line.len) try bench.say(w, x, ly, broke.line[0..lead], lead_ink, r.panel, true);
                }
                first = false;
                rest = broke.rest;
                at += 1;
            }
            if (noted or split == null) break;
            noted = true;
            rest = said[split.? + 2 ..];
            ink = r.dim;
        }
    }
    return false;
}

/// Whether line `n` under a ticket's name, in babylon's words of it, is one of its facts: its
/// repo and state, its labels, its goal, what blocks it and where it landed.
fn isMeta(n: usize, line: []const u8) bool {
    if (n >= 6) return false;
    if (n == 0) return true;
    for ([_][]const u8{ "landed on", "labels:", "in epic", "blocked by", "blocks #" }) |lead| if (std.mem.startsWith(u8, line, lead)) return true;
    return false;
}

/// Moves a ticket's open comments, in babylon's words of it, from after its own words to
/// before them: what a reviewer says must change is not left pages down.
pub fn commentsFirst(gpa: std.mem.Allocator, text: *std.ArrayList(u8)) !void {
    var words: ?usize = null;
    var from: ?usize = null;
    var to: usize = text.items.len;
    var at: usize = 0;
    var n: usize = 0;
    var lines = std.mem.splitScalar(u8, text.items, '\n');
    _ = lines.next();
    at = lines.index orelse return;
    while (lines.next()) |raw| : (n += 1) {
        const start = at;
        at = lines.index orelse text.items.len;
        const line = std.mem.trimEnd(u8, raw, " \r");
        if (from != null) {
            if (line.len > 0 and !std.mem.startsWith(u8, line, "  ")) {
                to = start;
                break;
            }
            continue;
        }
        if (std.mem.eql(u8, line, "comments:")) {
            from = start;
            continue;
        }
        if (words == null and line.len > 0 and !std.mem.startsWith(u8, line, "stage:") and !isMeta(n, line)) words = start;
    }
    const w = words orelse return;
    const f = from orelse return;
    if (f <= w) return;
    const block = try gpa.dupe(u8, text.items[f..to]);
    defer gpa.free(block);
    std.mem.copyBackwards(u8, text.items[w + block.len .. to], text.items[w..f]);
    @memcpy(text.items[w..][0..block.len], block);
}

/// A section's name on the right: capitals, dim, `small` where the terminal sizes text.
fn heading(w: *Writer, r: theme.Roles, x: usize, y: u16, name: []const u8, small: bool) !void {
    var buf: [32]u8 = undefined;
    const caps = std.ascii.upperString(&buf, name[0..@min(name.len, buf.len)]);
    if (small) try bench.saySmall(w, x, y, caps, r.dim, r.panel) else try bench.say(w, x, y, caps, r.dim, r.panel, false);
}

/// A goal's title on the right, on as many of two lines as it takes: big when `big` and it fits
/// two big lines, else plain.
fn goalTitle(title: []const u8, width: usize, want_big: bool) struct { lines: [2][]const u8, n: usize, big: bool } {
    const letters = bench.bigRoom(width);
    const big = want_big and text_mod.fitsTwoLines(title, letters);
    const room = if (big) letters else width;
    const first = text_mod.breakLine(title, room);
    return .{ .lines = .{ first.line, if (big) text_mod.clip(first.rest, room) else first.rest }, .n = if (first.rest.len > 0) 2 else 1, .big = big };
}

/// The rows a goal's pane has above its steps: its title, its bar and a blank one. A `big`
/// title's lines are two rows each.
fn goalTop(title: []const u8, width: usize, want_big: bool) usize {
    const head = goalTitle(title, width, want_big);
    return head.n * (1 + @as(usize, @intFromBool(head.big))) + 2;
}

/// The right side of a picked goal, and nothing but that goal: its title whole, how far it has
/// got, then its steps by where they stand, what is the human's or moving first and what is
/// over last, each group under its heading and a step in under the one it waits on.
pub fn goalPane(app: *const App, w: *Writer, r: theme.Roles, f: Frame, row: sheets.Row, rows: *const sheets.Sheet) !void {
    const b = &app.board.?;
    const goal = (b.plan() orelse return).goals[row.item];
    const rx = f.rightX();
    const rw = f.rightW();
    const inner = rw -| 2;
    const head = goalTitle(goal.title, inner, app.sized_text);
    const big = head.big;
    const top = goalTop(goal.title, inner, app.sized_text) + @intFromBool(goal.body.len > 0);
    if (f.body() < top + 2) return;
    var y: u16 = f.y + 1;
    for (head.lines[0..head.n], 0..) |line, i| {
        if (big) try bench.sayBig(w, rx + 1, y, line, r.text, r.panel, .of(i > 0, i + 1 < head.n)) else try draw.sayCut(w, rx + 1, y, line, inner, r.text, r.panel, true);
        y += if (big) 2 else 1;
    }
    if (goal.body.len > 0) {
        try draw.sayCut(w, rx + 1, y, goal.body, inner, r.dim, r.panel, false);
        y += 1;
    }
    var words: tabs.Words = .{};
    const said = tabs.describe(b, row, app.epoch, &words);
    const filled: usize = if (goal.total == 0) 0 else @intCast(@as(u64, goal.landed) * 10 / goal.total);
    var bar_buf: [64]u8 = undefined;
    var bw: Writer = .fixed(&bar_buf);
    for (0..10) |i| bw.writeAll(if (i < filled) "━" else "─") catch {};
    try bench.say(w, rx + 1, y, bw.buffered(), draw.repoHue(r, said.repo).hue, r.panel, false);
    var count_buf: [48]u8 = undefined;
    const stage_words = [_][]const u8{ "building", "reviewing", "reviewed", "verifying", "installing" };
    var staged: [stage_words.len]usize = @splat(0);
    var on: usize = 0;
    for (b.plan().?.now) |item| {
        for (goal.steps) |step| if (step.ticket == item.ticket) {
            const word = making.nowWord(item);
            for (stage_words, 0..) |known, i| if (std.mem.eql(u8, known, word)) {
                staged[i] += 1;
                on += 1;
            };
        };
    }
    const made = std.fmt.bufPrint(&count_buf, "{d} of {d} made", .{ goal.landed, goal.total }) catch "";
    try bench.say(w, rx + 12, y, made, if (goal.landed == goal.total) r.landed else r.dim, r.panel, false);
    if (goal.landed < goal.total) {
        var on_buf: [96]u8 = undefined;
        var ow: Writer = .fixed(&on_buf);
        for (stage_words, staged) |word, n| if (n > 0) ow.print(" · {d} {s}", .{ n, word }) catch {};
        const who = if (on == 0) " · no one is on it" else ow.buffered();
        try draw.sayCut(w, rx + 12 + cellCount(made), y, who, inner -| (11 + cellCount(made)), if (on == 0) r.dim else r.building, r.panel, false);
    }
    y += 1;
    var used: usize = 0;
    if (tabs.pausedWhy(b.plan().?, b, goal)) |why| {
        var why_buf: [128]u8 = undefined;
        try draw.sayCut(w, rx + 1, y, std.fmt.bufPrint(&why_buf, "paused: {s}", .{why}) catch "paused", inner, r.you, r.panel, false);
        y += 1;
        used += 1;
    }
    var holds: [16]tabs.Hold = undefined;
    const held_up = tabs.holding(b, b.plan().?, row.item, &holds);
    for (held_up, 0..) |first, i| {
        // one line for each holder, at its first hold
        if (for (held_up[0..i]) |seen| {
            if (seen.holder == first.holder) break true;
        } else false) continue;
        if (used + 4 >= f.body() - top) break;
        var hx: usize = rx + 1;
        var head_buf: [32]u8 = undefined;
        const head_said = std.fmt.bufPrint(&head_buf, "#{d} holds ", .{first.holder}) catch "";
        try bench.say(w, hx, y, head_said, r.dim, r.panel, false);
        hx += cellCount(head_said);
        var more = false;
        for (held_up[i..]) |other| {
            if (other.holder != first.holder) continue;
            if (hx + 8 > rx + inner) break;
            var id_buf: [32]u8 = undefined;
            const id_said = std.fmt.bufPrint(&id_buf, "{s}#{d} ", .{ if (more) ", " else "", other.held }) catch "";
            try bench.say(w, hx, y, id_said, r.dim, r.panel, false);
            hx += cellCount(id_said);
            var name_buf: [48]u8 = undefined;
            const name_said = std.fmt.bufPrint(&name_buf, "({s})", .{b.plan().?.goals[other.goal].name()}) catch "";
            const room = (rx + inner) -| hx;
            try draw.sayCut(w, hx, y, name_said, room, color.dimFg(draw.goalHue(b, r, b.plan().?.goals[other.goal]), r.panel), r.panel, false);
            hx += @min(cellCount(name_said), room);
            more = true;
        }
        y += 1;
        used += 1;
    }
    y += 1;
    used += 1;

    var buf: [sheets.max_rows]tabs.PartLine = undefined;
    for (tabs.grouped(b, rows.rows[0..rows.n], app.epoch, &buf, f.body() - top -| used)) |line| {
        switch (line) {
            .gap => {},
            .head => |group| {
                var name: [32]u8 = undefined;
                const hue = switch (group.part) {
                    .to_try => r.you,
                    .building, .landing => r.building,
                    .ready => r.text,
                    .waiting => r.queued,
                    .parked => r.dim,
                    .made => r.landed,
                    .closed => r.dim,
                };
                const label = group.part.label();
                try bench.say(w, rx + 1, y, label, hue, r.panel, true);
                try bench.say(w, rx + 2 + cellCount(label), y, std.fmt.bufPrint(&name, "{d}", .{group.n}) catch "", r.dim, r.panel, false);
            },
            .row => |step| {
                // a row's mark stands under its heading's first letter
                const indent: usize = @as(usize, step.depth) * 2;
                try rowLine(app, w, r, rows.rows[step.at], rx + indent, y, rw -| indent, false);
            },
            .more => |left| {
                var more: [32]u8 = undefined;
                try bench.say(w, rx + 1, y, std.fmt.bufPrint(&more, "… {d} more", .{left}) catch "", r.dim, r.panel, false);
            },
        }
        y += 1;
    }
}

/// How many bytes of `line` are its lead-in, the words before a colon that name what the
/// paragraph is ("Done when:", "Today:"): 0 when it has none in its first words.
fn leadOf(line: []const u8) usize {
    if (line.len == 0 or !std.ascii.isUpper(line[0])) return 0;
    const colon = std.mem.indexOf(u8, line[0..@min(line.len, 28)], ": ") orelse return if (line.len <= 28 and line[line.len - 1] == ':') line.len else 0;
    return colon + 1;
}

/// `line` with each 40-digit commit name cut to its first seven, in `buf`.
fn shortSha(buf: []u8, line: []const u8) []const u8 {
    var out: usize = 0;
    var i: usize = 0;
    while (i < line.len and out < buf.len) {
        var run: usize = 0;
        while (i + run < line.len and std.ascii.isHex(line[i + run])) run += 1;
        const keep = if (run == 40) 7 else @max(run, 1);
        const n = @min(keep, buf.len - out);
        @memcpy(buf[out..][0..n], line[i..][0..n]);
        out += n;
        i += @max(run, 1);
    }
    return buf[0..out];
}

/// The cells a row's state may take: a third of the row, and a gate's words with their bar up to
/// 48 but never past what leaves the mark, the number and the name their cells.
fn stateRoom(line: tabs.Line, width: usize) usize {
    if (!line.gate) return @max(width / 3, 8);
    return @max(@min(48, width -| 30), 8);
}

/// One row of the rail, or of a thing on the right, in the `width` cells from `x`: its pick bar,
/// its mark in its repo's colour, its number and name, and on the right its bar and count, its
/// state and how long, or its count.
pub fn rowLine(app: *const App, w: *Writer, r: theme.Roles, row: sheets.Row, x: usize, y: u16, width: usize, lit: bool) !void {
    return rowLineWith(app, w, r, row, x, y, width, lit, 0);
}

/// `rowLine` with its repo's name in a column of `repo_w` cells before the state, when there is room for it.
pub fn rowLineWith(app: *const App, w: *Writer, r: theme.Roles, row: sheets.Row, x: usize, y: u16, width: usize, lit: bool, repo_w: usize) !void {
    const bg = try bench.pickRow(w, r, x, y, width, if (!lit) .none else if (app.columnFocused()) .resting else .focused);
    switch (row.kind) {
        .blank => return,
        .head => return draw.sayCut(w, x + 1, y, row.text, width -| 2, r.dim, bg, true),
        else => {},
    }
    var words: tabs.Words = .{};
    const line = tabs.describe(&app.board.?, row, app.epoch, &words);
    if (row.kind == .note) {
        var buf: [64]u8 = undefined;
        const said = if (line.count) |n| std.fmt.bufPrint(&buf, "{s} {d}", .{ line.name, n }) catch line.name else line.name;
        return draw.sayCut(w, x + 3, y, said, width -| 4, r.dim, bg, false);
    }
    const hue = switch (line.mark) {
        .to_try => r.text,
        .works, .landed => r.landed,
        .not_right => r.failed,
        .held => r.you,
        .group, .none, .closed => r.dim,
        else => draw.repoHue(r, line.repo).hue,
    };
    try bench.say(w, x + 1, y, tabs.glyph(line.mark), if (line.idle) color.dimFg(hue, bg) else hue, bg, true);

    // a state as long as a sentence would run over the name and out of the list
    var state_buf: [96]u8 = undefined;
    var ended = line;
    ended.state = draw.clipMark(&state_buf, line.state, stateRoom(line, width));
    var right_buf: [128]u8 = undefined;
    const right = rightOf(ended, &right_buf);
    const bar_w: usize = if (line.bar) 6 else 0;
    var tag_buf: [24]u8 = undefined;
    const tag = draw.clipMark(&tag_buf, line.tag, 18);
    const tag_w = if (tag.len > 0) 3 + cellCount(tag) else 0;
    const note_w = if (line.note.len > 0) 3 + cellCount(line.note) else 0;
    const lasted_w = if (line.lasted.len > 0) 3 + cellCount(line.lasted) else 0;
    const right_x = x + width -| (cellCount(right) + lasted_w + tag_w + note_w + 1);
    try bench.say(w, right_x, y, right, if (line.idle and line.mark != .not_right and line.mark != .held) r.dim else stateInk(r, line), bg, false);
    var tail_x = right_x + cellCount(right);
    if (lasted_w > 0) {
        try bench.say(w, tail_x, y, " \u{b7} ", r.dim, bg, false);
        try bench.say(w, tail_x + 3, y, line.lasted, r.dim, bg, false);
        tail_x += lasted_w;
    }
    if (tag.len > 0) {
        try bench.say(w, tail_x, y, " \u{b7} ", r.dim, bg, false);
        const goal_hue = if (line.tag_goal) |at| draw.goalHue(&app.board.?, r, app.board.?.plan().?.goals[at]) else r.dim;
        try bench.say(w, tail_x + 3, y, tag, color.dimFg(goal_hue, bg), bg, false);
        tail_x += tag_w;
    }
    if (line.note.len > 0) try bench.say(w, tail_x, y, " \u{b7} ", r.dim, bg, false);
    if (line.note.len > 0) try bench.say(w, tail_x + 3, y, line.note, r.dim, bg, false);
    if (line.bar) {
        var bar_buf: [32]u8 = undefined;
        var bw: Writer = .fixed(&bar_buf);
        const filled: usize = if (line.total == 0) 0 else @intCast(@as(u64, line.done) * 5 / line.total);
        for (0..5) |i| bw.writeAll(if (i < filled) "━" else "─") catch {};
        try bench.say(w, right_x -| bar_w, y, bw.buffered(), hue, bg, false);
    }

    var name_x = x + 3;
    if (row.ticket) |id| if (showsId(row)) {
        var id_buf: [16]u8 = undefined;
        const said = std.fmt.bufPrint(&id_buf, "#{d}", .{id}) catch "";
        try bench.say(w, name_x, y, said, draw.repoHue(r, line.repo).hue, bg, false);
        name_x += cellCount(said) + 1;
        if (app.cardById(id)) |card| if (card.open_comments) |open| if (open.must() > 0) {
            const count = std.fmt.bufPrint(&id_buf, "!{d}", .{open.must()}) catch "";
            try bench.say(w, name_x, y, count, r.failed, bg, true);
            name_x += cellCount(count) + 1;
        };
    };
    var pip_w: usize = 0;
    if (row.kind == .now and right_x > name_x + 24) if (app.board.?.plan()) |given| {
        pip_w = stages + 1;
        try pips(app, w, r, stageOf(given.now[row.item]), right_x - pip_w, y, bg);
    };
    var asks_w: usize = 0;
    if (line.asks and right_x -| bar_w -| pip_w > name_x + 14) {
        asks_w = 7;
        try bench.say(w, right_x - bar_w - pip_w - asks_w, y, "\u{25c6} asks", r.you, bg, true);
    }
    var room = (right_x -| bar_w -| pip_w -| asks_w) -| name_x -| 1;
    if (repo_w > 0) if (line.repo) |repo| if (room > repo_w + 9) {
        const repo_x = name_x + room - repo_w;
        try draw.sayCut(w, repo_x, y, repo, repo_w, draw.repoHue(r, line.repo).hue, bg, false);
        room -= repo_w + 1;
    };
    try draw.sayCut(w, name_x, y, line.name, room, if (line.idle) r.dim else r.text, bg, row.kind == .goal or line.mark == .group);
}

/// A panel's head `title`, spaced either side, at (`x`, `y`) in `cells` cells: bold, or where the
/// terminal sizes text its words in small capitals.
pub fn panelHead(app: *const App, w: *Writer, x: usize, y: u16, title: []const u8, cells: usize, fg: @TypeOf(@as(theme.Roles, undefined).text), bg: @TypeOf(@as(theme.Roles, undefined).text)) !void {
    if (!app.sized_text) return draw.sayCut(w, x, y, title, cells, fg, bg, true);
    var buf: [96]u8 = undefined;
    const name = std.mem.trim(u8, title, " ");
    const caps = std.ascii.upperString(&buf, name[0..@min(name.len, buf.len)]);
    try draw.sayCut(w, x, y, " ", 1, fg, bg, false);
    var end: usize = 0;
    var n: usize = 0;
    const room = bench.smallRoom(cells -| 1);
    while (end < caps.len and n < room) : (n += 1) end += std.unicode.utf8ByteSequenceLength(caps[end]) catch 1;
    try bench.saySmall(w, x + 1, y, caps[0..@min(end, caps.len)], fg, bg);
}

/// The steps a ticket being made goes through, a pip each: built, reviewed, gated, landed.
const stages = 4;

/// A ticket's stages named, each after the pip a row draws for it, in `buf`.
pub fn stagesSaid(item: tickets.NowItem, buf: []u8) []const u8 {
    const at = stageOf(item);
    const names = [stages][]const u8{ "build", "review", "gate", "land" };
    var w: Writer = .fixed(buf);
    for (names, 0..) |name, i| {
        const pip: []const u8 = if (i < at.at) "●" else if (i > at.at) "○" else switch (at.how) {
            .moving => "◐",
            .waits => "◌",
            .yours => "▲",
            .failed => "✗",
        };
        w.print("{s}{s} {s}", .{ if (i > 0) "  " else "", pip, name }) catch break;
    }
    return w.buffered();
}

const Stage = struct {
    at: usize,
    how: enum { moving, waits, yours, failed },
};

/// Where a ticket being made is among its `stages`, and how it stands there. A failed one is
/// shown at its review: babylon says that it failed in the pipeline, not at which step.
fn stageOf(item: tickets.NowItem) Stage {
    const stage = item.stage orelse "";
    const eql = std.mem.eql;
    if (item.installing()) return .{ .at = stages, .how = .moving };
    if (eql(u8, stage, "failed")) return .{ .at = 1, .how = .failed };
    if (eql(u8, stage, "held")) return .{ .at = 3, .how = .yours };
    if (eql(u8, stage, "reviewing")) return .{ .at = 1, .how = .moving };
    if (eql(u8, stage, "verifying")) return .{ .at = 2, .how = .moving };
    if (eql(u8, stage, "queued")) return .{ .at = 1, .how = .waits };
    if (eql(u8, item.state, "landing")) return .{ .at = 3, .how = .moving };
    if (item.stalled != null or item.paused) return .{ .at = 0, .how = .yours };
    return .{ .at = 0, .how = if (item.waiting_on != null) .waits else .moving };
}

/// A ticket's stages as pips from `x`: those behind it filled in the made colour, the one it is
/// at in the colour of how it stands there (turning while it moves and motion is on), those
/// ahead hollow and dim.
fn pips(app: *const App, w: *Writer, r: theme.Roles, stage: Stage, x: usize, y: u16, bg: @TypeOf(r.text)) !void {
    for (0..stages) |i| {
        const at_x = x + i;
        if (i < stage.at) {
            try bench.say(w, at_x, y, "●", r.landed, bg, false);
        } else if (i > stage.at) {
            try bench.say(w, at_x, y, "○", r.dim, bg, false);
        } else switch (stage.how) {
            .moving => try bench.spin(w, at_x, y, app.now, app.motion, r.building, bg),
            .waits => try bench.say(w, at_x, y, "◌", r.queued, bg, false),
            .yours => try bench.say(w, at_x, y, "▲", r.you, bg, true),
            .failed => try bench.say(w, at_x, y, "✗", r.failed, bg, true),
        }
    }
}

fn showsId(row: sheets.Row) bool {
    return row.kind != .goal and row.kind != .idea and !row.named;
}

/// What a row says at its right end: its bar's landed of total, its count, or its state and how long,
/// the age in five cells so a growing one never moves the state.
pub fn rightOf(line: tabs.Line, buf: []u8) []const u8 {
    if (line.bar and line.state.len > 0) return std.fmt.bufPrint(buf, "{s}  {d}/{d}", .{ line.state, line.done, line.total }) catch "";
    if (line.bar) return std.fmt.bufPrint(buf, "{d}/{d}", .{ line.done, line.total }) catch "";
    if (line.count) |n| return std.fmt.bufPrint(buf, "{d}", .{n}) catch "";
    if (line.time.len > 0 and line.state.len > 0) return std.fmt.bufPrint(buf, "{s}  {s:>5}", .{ line.state, line.time }) catch line.state;
    if (line.time.len > 0) return std.fmt.bufPrint(buf, "{s:>5}", .{line.time}) catch line.time;
    return line.state;
}

/// The cells `row` needs for its whole name beside what `rowLine` puts at its right.
fn rowWidth(app: *const App, row: sheets.Row) usize {
    switch (row.kind) {
        .blank => return 0,
        .head => return cellCount(row.text) + 2,
        else => {},
    }
    var words: tabs.Words = .{};
    const line = tabs.describe(&app.board.?, row, app.epoch, &words);
    if (row.kind == .note) return cellCount(line.name) + 8;
    var id_buf: [16]u8 = undefined;
    const id_w = if (row.ticket) |id| if (showsId(row)) cellCount(std.fmt.bufPrint(&id_buf, "#{d}", .{id}) catch "") + 1 else 0 else 0;
    var right_buf: [64]u8 = undefined;
    const right_w = cellCount(rightOf(line, &right_buf));
    const lasted_w = if (line.lasted.len > 0) 3 + cellCount(line.lasted) else 0;
    return 3 + id_w + cellCount(line.name) + 2 + (if (line.bar) @as(usize, 6) else 0) + right_w + lasted_w + 1;
}

/// The keys of the bottom border, for the row picked.
pub fn keysOf(app: *const App, picked: ?*const sheets.Row, view: model.HomeView, out: *[16]keybar.Key) []keybar.Key {
    var n: usize = 0;
    const add = struct {
        fn one(list: *[16]keybar.Key, at: *usize, key: []const u8, label: []const u8, press: []const u8) void {
            if (at.* == list.len) return;
            list[at.*] = .{ .key = key, .label = label, .press = press };
            at.* += 1;
        }
    }.one;
    add(out, &n, "⌃space", "menu", leader_key);
    if (view.review_focus and plan_ctl.tabShown(app) == .making) {
        add(out, &n, "j k", "comment", "j");
        add(out, &n, "space", "whole", " ");
        add(out, &n, "c", "close", "c");
        add(out, &n, "R", "reply", "R");
        add(out, &n, "C Q F", "comment", "C");
        add(out, &n, "pgdn", "more", plan_ctl.page_down);
        add(out, &n, "h", "list", "h");
        return out[0..n];
    }
    if (draw_lanes.on(app)) {
        add(out, &n, "j k", "pick", "j");
        add(out, &n, "h l", "column", "l");
        add(out, &n, "space", "card", " ");
        add(out, &n, "⏎", "go", "\r");
        add(out, &n, "PgDn", "detail", plan_ctl.page_down);
        const running = if (plan_ctl.pickedCard(app)) |card| app.cancellableOf(card) != null else false;
        if (running) add(out, &n, "x", "cancel run", "x");
        const at = view.lanePick();
        const lanes = app.board.?.planLanes();
        if (draw_lanes.nextAtPick(app, at) != null) {
            add(out, &n, "J K", "move", "J");
            if (!running) add(out, &n, "x", "drop", "x");
        } else if (draw_lanes.placeAtPick(app, at)) |row| {
            if (row.kind == .backlog or row.kind == .idea) add(out, &n, "x", if (row.kind == .backlog) "close" else "withdraw", "x");
        } else if (at.lane < lanes.len) {
            if (at.index == 0) {
                if (!lanes[at.lane].fixes) add(out, &n, "H L", "move lane", "L");
                if (lanes[at.lane].stop_after != null) add(out, &n, "S", "stop off", "S");
            } else {
                add(out, &n, "J K", "move", "J");
                add(out, &n, "H L", "to lane", "L");
                add(out, &n, "t", "try first", "t");
                add(out, &n, "S", "stop here", "S");
            }
        }
        add(out, &n, "#", "refs", "#");
        if (app.lane_undo != null and app.now < app.lane_undo.?.until) add(out, &n, "u", "undo", "u");
        return out[0..n];
    }

    if (view.deep) add(out, &n, "←", "back", "h");
    if (picked) |row| {
        if (row.win == .rail and tabs.opens(row.kind) and !view.deep and row.kind != .line) add(out, &n, "→", "open", "l");
        switch (row.kind) {
            .now, .next, .todo => {
                add(out, &n, "⏎", if (row.kind == .now) "go" else "start", "\r");
                add(out, &n, "space", "card", " ");
            },
            // ⏎ on a goal's step opens its card whatever its state: it starts nothing
            .step => {
                add(out, &n, "⏎", "its card", "\r");
                add(out, &n, "space", "card", " ");
            },
            .idea => add(out, &n, "⏎", "plan", "\r"),
            .made => {
                add(out, &n, "y", "works", "y");
                add(out, &n, "n", "not right", "n");
                add(out, &n, "space", "card", " ");
                if (plan_ctl.madePicture(app, row.*) != null) add(out, &n, "v", "picture", "v");
            },
            .backlog => {
                add(out, &n, "t", "to todo", "t");
                add(out, &n, "w", "to next", "w");
                add(out, &n, "space", "card", " ");
            },
            .goal => add(out, &n, "space", "card", " "),
            .group => {
                add(out, &n, "⏎", if (row.part == 1) "open" else "fold", "\r");
                add(out, &n, "space", "card", " ");
            },
            // a line of `plans with you` is one ask: ⏎ and space open its card, where it is answered
            .line => if (!view.deep and tabs.lineRow(row.*).panel == .plans) {
                add(out, &n, "⏎", "its card", "\r");
                add(out, &n, "space", "card", " ");
                add(out, &n, "h l", "panel", "l");
            } else if (!view.deep) {
                const to_want = row.count == 0 and tabs.lineRow(row.*).panel == .where and tabs.lineRow(row.*).line == making.where_needs and making.planningAsks(&app.board.?) > 0;
                add(out, &n, "⏎", if (to_want) "to Want" else "into the list", "\r");
                if (plan_ctl.parentLine(app, row)) |_| add(out, &n, "z", "fold", "z");
                add(out, &n, "h l", "panel", "l");
                if (plan_ctl.hasPanels(plan_ctl.tabShown(app))) add(out, &n, "[ ]", "repo", "]");
            },
            .machine => if (tabs.machineEntry(&app.board.?, row.*)) |e| {
                if (plan_ctl.machineAction(&app.board.?, e)) |action| add(out, &n, "⏎", action.label, "\r");
                if (e.ticket != null) add(out, &n, "space", "card", " ");
            },
            .entry => {
                add(out, &n, "⏎", "its card", "\r");
                add(out, &n, "space", "card", " ");
            },
            .need => add(out, &n, "⏎", "open", "\r"),
            else => {},
        }
    }
    if (plan_ctl.pickedCard(app)) |card| if (app.cancellableOf(card) != null) add(out, &n, "x", "cancel run", "x");
    if (plan_ctl.releaseKeys(app, picked)) |rel| {
        add(out, &n, "c", "cut release", "c");
        if (rel.done) add(out, &n, "p", "push", "p");
    }
    if (plan_ctl.tabShown(app) == .machine) for (app.actions.slice()) |*a| {
        if (actions.keyOf(a.id())) |key| add(out, &n, key, a.label(), key);
    };
    // Named always: the foot is drawn before the body, so the frame's refs are not known yet.
    if (app.ref_on != null) {
        add(out, &n, "⏎", "go to it", "\r");
        add(out, &n, "space", "peek", " ");
    } else add(out, &n, "#", "refs", "#");
    if (app.side_more) add(out, &n, "pgdn", "more", plan_ctl.page_down);
    if (app.side_scroll > 0) add(out, &n, "pgup", "back", plan_ctl.page_up);
    return out[0..n];
}

/// A vertical wheel step at (`m.x`, `m.y`) scrolls the plan's part drawn there, whatever has the
/// keys: a panel, the list, the rail, or the card or right pane. The pick stays. False where the
/// plan draws nothing to scroll (and always for Machine, whose wheel is still the pick's).
pub fn wheelOver(app: *App, m: keys.Mouse) bool {
    var sheet: sheets.Sheet = undefined;
    if (!plan_ctl.planShown(app) or !plan_ctl.planSheet(app, &sheet)) return false;
    const down = m.code & 1 != 0;
    if (makingLayout(app, &sheet)) |lay| return draw_making.wheel(app, &sheet, lay, m);
    if (machineLayout(app, &sheet) != null) return false;
    const f = frame(app, &sheet);
    if (m.x >= f.rightX() and m.x < f.rightX() + f.rightW() and m.y > f.y and m.y < f.y + f.h - 1) {
        plan_ctl.paneScroll(app, 3, down);
        return true;
    }
    if (m.x > f.x and m.x <= f.x + f.rail and m.y > f.y and m.y + 1 < f.y + f.h) {
        const win = listed(app, &sheet);
        const n = sheet.span(win).len;
        draw_making.wheelTo(app, draw_making.list_slot, topOf(app, &sheet, win, f.body()), n, f.body(), down);
        return true;
    }
    return false;
}

/// What a click on the foot's menu key presses: Ctrl+Space, as a terminal sends it.
const leader_key = "\x00";

/// The index in `sheet` of the rail's row drawn at (`x`, `y`).
pub fn rowAt(app: *const App, sheet: *const sheets.Sheet, x: u16, y: u16) ?usize {
    const f = frame(app, sheet);
    if (draw_lanes.on(app) and f.w >= 40) return null;
    if (makingLayout(app, sheet) != null or machineLayout(app, sheet) != null) return null;
    if (y <= f.y or y + 1 >= f.y + f.h or x <= f.x or x > f.x + f.rail) return null;
    const win = listed(app, sheet);
    const mine = sheet.span(win);
    const at = topOf(app, sheet, win, f.body()) + (y - f.y - 1);
    return if (at < mine.len) mine.start + at else null;
}

/// The index in `sheet` of the row Making's list draws at (`x`, `y`).
pub fn listRowAt(app: *App, sheet: *const sheets.Sheet, x: u16, y: u16) ?usize {
    const lay = makingLayout(app, sheet) orelse return null;
    return draw_making.listRowAt(app, sheet, lay, x, y);
}

/// What the frame's left lists: everything that needs the human while the pick is on one of
/// them, so the frame is where they are answered, everything being made while it is on one of
/// those, else the tab's things.
fn listed(app: *const App, sheet: *const sheets.Sheet) sheets.Window {
    const row = sheet.picked(app.home.?.plan_pick) orelse return .rail;
    return row.win;
}

/// A left click under the plan's head: a tab, a row of Needs you or the rail (a second click on
/// a row picked is its Enter), a row of a thing on the right, which goes into it with the pick on
/// that row, or a key of the bottom border.
pub fn click(app: *App, sheet: *const sheets.Sheet, m: keys.Mouse) !void {
    const view = &app.home.?;
    const f = frame(app, sheet);
    if (rowAt(app, sheet, m.x, m.y)) |at| {
        const row = sheet.rows[at];
        const pick = row.pick orelse return;
        const again = view.plan_pick == pick;
        view.plan_pick = pick;
        app.dirty = true;
        if (row.kind == .need and again) if (try win_move.go(app, &row)) return;
        const kept_idea = row.kind == .idea and sheets.Sheet.ideaState(app.board.?.plan().?.ideas[row.item]) == .idea;
        if (row.kind == .backlog or kept_idea) {
            _ = try app.openDetail(row.ticket orelse return);
            return;
        }
        if (again) try plan_ctl.planAct(app, &row, "\r");
        return;
    }
    if (m.y < f.y or m.y >= f.y + f.h or m.x < f.x or m.x + 1 >= f.x + f.w) return;
    if (m.y == f.y) {
        const last_tab = tabs.Tab.last(plan_ctl.machineShown(app));
        const tight = crumbTight(f, view.deep, last_tab);
        for (std.enums.values(tabs.Tab)) |tab| {
            if (@backingInt(tab) > @backingInt(last_tab)) break;
            if (tight and @backingInt(tab) > @backingInt(plan_ctl.tabShown(app))) break;
            const at = tabAt(f, tab);
            if (m.x >= at.x and m.x < at.x + at.w) return plan_ctl.showTab(app, tab);
        }
        if (view.deep and m.x < f.rule()) _ = plan_ctl.comeBack(app);
        return;
    }
    if (m.y == f.y + f.h - 1) {
        if (m.x < f.x + 2) return;
        var key_list: [16]keybar.Key = undefined;
        const press = keybar.pressAt("", keysOf(app, sheet.picked(view.plan_pick), view.*, &key_list), m.x - f.x - 2) orelse return;
        if (std.mem.eql(u8, press, leader_key)) return app.openLeader(.root);
        return plan_ctl.planKey(app, press);
    }
    if (draw_lanes.on(app) and f.w >= 40) {
        if (try stripClick(app, f, m)) return;
        const at = draw_lanes.pickAt(app, lanesArea(app, f), m.x, m.y) orelse return;
        const again = std.meta.eql(view.lanePick(), at);
        view.setLanePick(at);
        app.dirty = true;
        const lanes = app.board.?.planLanes();
        if (at.lane < lanes.len and !(at.index == 0 and lanes[at.lane].fixes)) app.drag = .{ .card = at };
        if (!again) return;
        if (draw_lanes.opens(app, at)) |id| _ = try app.openDetail(id);
        return;
    }
    if (makingLayout(app, sheet)) |lay| {
        _ = try draw_making.click(app, sheet, lay, m);
        return;
    }
    if (machineLayout(app, sheet)) |lay| {
        _ = try draw_machine.click(app, sheet, lay, m);
        return;
    }
    const line = m.y - f.y - 1;
    if (m.x <= f.rule()) return;
    const picked = sheet.picked(view.plan_pick) orelse return;
    if (picked.win != .rail or !tabs.opens(picked.kind)) return;
    var rows: sheets.Sheet = undefined;
    rows.reset();
    tabs.items(&rows, &app.board.?, plan_ctl.deepOf(picked.*), plan_ctl.planSee(app), true);
    var at: usize = line;
    if (picked.kind == .goal) {
        const goal = (app.board.?.plan() orelse return).goals[picked.item];
        const top = goalTop(goal.title, f.rightW() -| 2, app.sized_text) + @intFromBool(goal.body.len > 0);
        if (line < top or f.body() < top + 2) return;
        var buf: [sheets.max_rows]tabs.PartLine = undefined;
        const lines = tabs.grouped(&app.board.?, rows.rows[0..rows.n], app.epoch, &buf, f.body() - top);
        if (line - top >= lines.len) return;
        at = switch (lines[line - top]) {
            .row => |step| step.at,
            else => return,
        };
    }
    if (at >= rows.n) return;
    const pick = rows.rows[at].pick orelse return;
    if (!plan_ctl.goDeeper(app)) return;
    var deep: sheets.Sheet = undefined;
    if (!plan_ctl.planSheet(app, &deep)) return;
    const first = (deep.pickRange(.rail) orelse return).first;
    view.plan_pick = first + pick;
}

test "a commit's forty digits are cut to seven and other words are left, and a lead-in is the words before a colon" {
    var buf: [128]u8 = undefined;
    try std.testing.expectEqualStrings("landed on main as 164be56; follow-ups filed: #1812 refused", shortSha(&buf, "landed on main as 164be56cda796d8452c7a1e05f12f29192781ac4; follow-ups filed: #1812 refused"));
    try std.testing.expectEqualStrings("a deadbeef face", shortSha(&buf, "a deadbeef face"));
    try std.testing.expectEqual(@as(usize, 10), leadOf("Done when: a request is refused"));
    try std.testing.expectEqual(@as(usize, 0), leadOf("the README calls these guards: not walls"));
    try std.testing.expectEqual(@as(usize, 0), leadOf("A long sentence that only much later has one: a colon"));
}

test "a gate row's words stay inside the row and leave its mark and name their cells" {
    const gate: tabs.Line = .{ .gate = true };
    try std.testing.expectEqual(@as(usize, 48), stateRoom(gate, 120));
    try std.testing.expectEqual(@as(usize, 20), stateRoom(gate, 50));
    try std.testing.expectEqual(@as(usize, 8), stateRoom(gate, 30));
    for ([_]usize{ 40, 50, 60, 80 }) |width| try std.testing.expect(width - stateRoom(gate, width) >= 30 or stateRoom(gate, width) == 8);
    try std.testing.expectEqual(@as(usize, 16), stateRoom(.{}, 48));
}

test "a failed stage is red on a row still being made, what is held is the human's colour, and words that mention failing are not red" {
    const r = bench.roles();
    try std.testing.expectEqual(r.failed, stateInk(r, .{ .mark = .moving, .state = "failed" }));
    try std.testing.expectEqual(r.building, stateInk(r, .{ .mark = .moving, .state = "reviewing" }));
    try std.testing.expectEqual(r.you, stateInk(r, .{ .mark = .held, .state = "paused" }));
    try std.testing.expectEqual(r.checking, stateInk(r, .{ .mark = .moving, .state = "check 7m of ~6m", .gate = true }));
    try std.testing.expectEqual(r.you, wordHue(r, "stuck: idle 12m"));
    try std.testing.expectEqual(r.text, wordHue(r, "a reply is refused like a write's"));
    try std.testing.expectEqual(r.failed, wordHue(r, "sent back · the gate"));
}

test "a ticket being made is at one of four stages: building, in review, in the gate, landing, and stands there moving, waiting, the human's or failed" {
    const S = Stage;
    try std.testing.expectEqual(S{ .at = 0, .how = .moving }, stageOf(.{ .ticket = 1, .state = "building" }));
    try std.testing.expectEqual(S{ .at = 1, .how = .waits }, stageOf(.{ .ticket = 1, .state = "landing", .stage = "queued" }));
    try std.testing.expectEqual(S{ .at = 1, .how = .moving }, stageOf(.{ .ticket = 1, .state = "landing", .stage = "reviewing" }));
    try std.testing.expectEqual(S{ .at = 2, .how = .moving }, stageOf(.{ .ticket = 1, .state = "landing", .stage = "verifying" }));
    try std.testing.expectEqual(S{ .at = 3, .how = .yours }, stageOf(.{ .ticket = 1, .state = "landing", .stage = "held" }));
    try std.testing.expectEqual(S{ .at = 1, .how = .failed }, stageOf(.{ .ticket = 1, .state = "building", .stage = "failed" }));
    try std.testing.expectEqual(S{ .at = stages, .how = .moving }, stageOf(.{ .ticket = 1, .state = "installing", .stage = "installing" }));
}

test "a goal's title is big only when it fits two big lines, else plain with its rest uncut" {
    const long = "one two three four five six seven eight nine ten";
    const plain = goalTitle(long, 30, true);
    try std.testing.expect(!plain.big);
    try std.testing.expectEqual(@as(usize, 2), plain.n);
    try std.testing.expectEqualStrings("seven eight nine ten", plain.lines[1]);
    try std.testing.expectEqual(@as(usize, 4), goalTop(long, 30, true));
    try std.testing.expect(goalTitle("one two three four", 30, true).big);
    try std.testing.expectEqual(@as(usize, 4), goalTop("one two three four", 30, true));
    try std.testing.expect(!goalTitle("one two three four", 30, false).big);
    try std.testing.expectEqual(@as(usize, 3), goalTop("one two three four", 30, false));
}
