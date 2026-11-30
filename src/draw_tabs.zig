//! The plan under its head: Needs you's window, then one frame with the tabs in its top border,
//! the rail of things on the left, the thing picked on the right, and its keys in the bottom border.
const std = @import("std");
const theme = @import("theme.zig");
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
const plan_ctl = @import("plan_ctl.zig");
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

/// Under this many cells the frame is the rail alone: beside an open card there is no room for
/// a right pane, and the card is the picked thing's detail.
const rail_only_below = 60;

/// The frame where it sits: wide, the rail is 42 cells, else 36, and on a narrow screen half;
/// under `rail_only_below` cells the rail is the whole of it.
pub fn frame(app: *const App, sheet: *const sheets.Sheet) Frame {
    const at = plan_ctl.planSlot(app, .rail);
    if (at.w < rail_only_below) return .{ .x = at.x, .y = at.y, .w = at.w, .h = at.h, .rail = at.w -| 3 };
    const least: u16 = if (at.w >= 150) 42 else if (at.w >= 90) 36 else at.w / 2;
    var widest: usize = 0;
    const mine = sheet.span(.rail);
    for (sheet.rows[mine.start..][0..mine.len]) |row| widest = @max(widest, rowWidth(app, row));
    const most: usize = @as(usize, at.w) * 45 / 100;
    const rail: u16 = @intCast(@max(least, @min(widest, most)));
    return .{ .x = at.x, .y = at.y, .w = at.w, .h = at.h, .rail = rail };
}

/// Where tab `tab`'s label is in the top border: its first cell and its width.
pub fn tabAt(f: Frame, tab: tabs.Tab) struct { x: u16, w: u16 } {
    var x: u16 = f.x + 2;
    for (std.enums.values(tabs.Tab)) |t| {
        const w: u16 = @intCast(cellCount(t.label()) + 2);
        if (t == tab) return .{ .x = x, .w = w };
        x += w + 1;
    }
    unreachable;
}

/// The first row of `win`'s that a body of `body` lines shows, the pick kept in view.
fn topOf(app: *const App, sheet: *const sheets.Sheet, win: sheets.Window, body: usize) usize {
    const mine = sheet.span(win);
    const at = sheet.rowOf(app.home.?.plan_pick) orelse return 0;
    if (at < mine.start or at >= mine.start + mine.len) return 0;
    return sheets.windowTop(at - mine.start, mine.len, body, 0);
}

/// The plan's windows, under its head.
pub fn paint(app: *App, w: *Writer, r: theme.Roles, sheet: *const sheets.Sheet, view: model.HomeView) !void {
    var y: u16 = 2;
    while (y < app.view_h) : (y += 1) try bench.fill(w, 0, y, app.boardW(), r.ground);
    try needs(app, w, r, sheet);
    try tabFrame(app, w, r, sheet, view);
}

fn needs(app: *App, w: *Writer, r: theme.Roles, sheet: *const sheets.Sheet) !void {
    const rect = plan_ctl.planSlot(app, .move);
    if (rect.h == 0 or rect.w < 24) return;
    const count = app.board.?.needsYou().len;
    if (count == 0) return draw.sayCut(w, rect.x + 2, rect.y, "✓ nothing needs you", rect.w -| 3, r.dim, r.ground, false);
    var head_buf: [32]u8 = undefined;
    const head = std.fmt.bufPrint(&head_buf, "{d} need{s} you ·", .{ count, if (count == 1) "s" else "" }) catch "";
    try bench.say(w, rect.x + 1, rect.y, head, r.you, r.ground, true);
    var more_buf: [16]u8 = undefined;
    const more = if (count > 1) std.fmt.bufPrint(&more_buf, "· +{d}", .{count - 1}) catch "" else "";
    const end = rect.x + rect.w -| 2;
    if (more.len > 0) try bench.say(w, end -| cellCount(more), rect.y, more, r.dim, r.ground, false);
    const x = rect.x + 2 + cellCount(head);
    const ww = (end -| cellCount(more) -| 1) -| x;
    app.grab.pane(.{ .x = @intCast(x), .y = rect.y, .w = @intCast(ww), .h = 1 });
    bench.tap = .{ .grab = &app.grab, .gpa = app.gpa };
    defer bench.tap = null;
    try win_move.paint(app, w, r, sheet, shownNeed(app, sheet), rect.y, x, ww, true);
}

/// The row of Needs you its one line shows: the picked item, else the first.
fn shownNeed(app: *const App, sheet: *const sheets.Sheet) usize {
    if (sheet.rowOf(app.home.?.plan_pick)) |at| if (sheet.rows[at].win == .move) return at;
    return sheet.span(.move).start;
}

fn tabFrame(app: *App, w: *Writer, r: theme.Roles, sheet: *const sheets.Sheet, view: model.HomeView) !void {
    const f = frame(app, sheet);
    if (f.h < 4 or f.w < 24) return;
    const whole = !f.railOnly();
    const picked = sheet.picked(view.plan_pick);
    const focused = !app.columnFocused() and (if (picked) |row| row.win == .rail else false);
    const edge = if (focused) r.accent else r.dim;
    const end = f.x + f.w - 1;
    for (f.y..f.y + f.h) |yy| try bench.fill(w, f.x, yy, f.w - 1, r.panel);

    // the top border: the tabs, where the rail has gone into a thing its name, then the right's title
    try bench.say(w, f.x, f.y, "╭", edge, r.panel, false);
    try draw.repeat(w, f.x + 1, f.y, "─", f.w -| 3, edge, r.panel);
    try bench.say(w, end - 1, f.y, "╮", edge, r.panel, false);
    if (whole) try bench.say(w, f.rule(), f.y, "┬", edge, r.panel, false);
    for (std.enums.values(tabs.Tab)) |tab| {
        const at = tabAt(f, tab);
        var buf: [16]u8 = undefined;
        const label = std.fmt.bufPrint(&buf, " {s} ", .{tab.label()}) catch "";
        const current = tab == view.tab;
        try bench.say(w, at.x, f.y, label, if (current) r.on_accent else r.dim, if (current) r.accent else r.panel, current);
    }
    const b = &app.board.?;
    var head_buf: [160]u8 = undefined;
    if (view.deepThing()) |d| {
        const from = tabAt(f, .made).x + tabAt(f, .made).w + 1;
        var crumb: [168]u8 = undefined;
        const said = std.fmt.bufPrint(&crumb, " › {s} ", .{tabs.title(b, tabs.deepRow(b, d), &head_buf)}) catch "";
        try draw.sayCut(w, from, f.y, said, @as(usize, f.rule()) -| from -| 1, r.text, r.panel, true);
    }
    if (picked) |row| {
        var title_buf: [160]u8 = undefined;
        const title = tabs.title(b, row.*, &title_buf);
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

    // the rail
    const body = f.body();
    const mine = sheet.span(.rail);
    const top = topOf(app, sheet, .rail, body);
    app.grab.pane(.{ .x = f.x + 1, .y = f.y + 1, .w = f.rail, .h = @intCast(body) });
    bench.tap = .{ .grab = &app.grab, .gpa = app.gpa };
    for (0..body) |line| {
        const at = top + line;
        if (at >= mine.len) break;
        const row = sheet.rows[mine.start + at];
        try rowLine(app, w, r, row, f.x + 1, f.y + 1 + @as(u16, @intCast(line)), f.rail, app.planRowLit(row));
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
        for (rows.rows[0..@min(rows.n, body)], 0..) |item, line| try rowLine(app, w, r, item, rx - 1, f.y + 1 + @as(u16, @intCast(line)), rw + 1, false);
        return;
    }
    var lines: sheets.Lines = .{};
    side.fill(app, row.*, rw, &lines);
    for (lines.items[0..@min(lines.n, body)], 0..) |line, i| {
        const ly = f.y + 1 + @as(u16, @intCast(i));
        const x = rx + line.indent;
        const label = line.text[0..@min(line.label, line.text.len)];
        if (label.len > 0) try bench.say(w, x, ly, label, r.dim, r.panel, false);
        try draw.sayCut(w, x + cellCount(label), ly, line.text[label.len..], rw -| line.indent -| cellCount(label), r.text, r.panel, false);
    }
}

/// One row of the rail, or of a thing on the right, in the `width` cells from `x`: its pick bar,
/// its mark in its repo's colour, its number and name, and on the right its bar and count, its
/// state and how long, or its count.
pub fn rowLine(app: *const App, w: *Writer, r: theme.Roles, row: sheets.Row, x: usize, y: u16, width: usize, lit: bool) !void {
    const bg = if (lit) r.raised else r.panel;
    try bench.fill(w, x, y, width, bg);
    if (lit) try bench.say(w, x, y, "▌", if (app.columnFocused()) r.dim else r.accent, bg, true);
    switch (row.kind) {
        .blank => return,
        .head => return draw.sayCut(w, x + 1, y, row.text, width -| 2, r.accent, bg, true),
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
        .to_try => r.you,
        .works, .landed => r.landed,
        .not_right, .held => r.failed,
        .group, .none, .closed => r.dim,
        else => draw.repoHue(r, line.repo).hue,
    };
    try bench.say(w, x + 1, y, tabs.glyph(line.mark), hue, bg, true);

    var right_buf: [64]u8 = undefined;
    const right = rightOf(line, &right_buf);
    const bar_w: usize = if (line.bar) 6 else 0;
    const right_x = x + width -| (cellCount(right) + 1);
    try bench.say(w, right_x, y, right, if (line.mark == .to_try) r.you else r.dim, bg, false);
    if (line.bar) {
        var bar_buf: [32]u8 = undefined;
        var bw: Writer = .fixed(&bar_buf);
        const filled: usize = if (line.total == 0) 0 else @intCast(@as(u64, line.done) * 5 / line.total);
        for (0..5) |i| bw.writeAll(if (i < filled) "▰" else "▱") catch {};
        try bench.say(w, right_x -| bar_w, y, bw.buffered(), hue, bg, false);
    }

    var name_x = x + 3;
    if (row.ticket) |id| if (showsId(row.kind)) {
        var id_buf: [16]u8 = undefined;
        const said = std.fmt.bufPrint(&id_buf, "#{d}", .{id}) catch "";
        try bench.say(w, name_x, y, said, draw.repoHue(r, line.repo).hue, bg, false);
        name_x += cellCount(said) + 1;
    };
    const room = (right_x -| bar_w) -| name_x -| 1;
    try draw.sayCut(w, name_x, y, line.name, room, r.text, bg, row.kind == .goal or line.mark == .group);
}

fn showsId(kind: sheets.Kind) bool {
    return kind != .goal and kind != .idea;
}

/// What a row says at its right end: its bar's landed of total, its count, or its state and how long.
fn rightOf(line: tabs.Line, buf: []u8) []const u8 {
    if (line.bar) return std.fmt.bufPrint(buf, "{d}/{d}", .{ line.done, line.total }) catch "";
    if (line.count) |n| return std.fmt.bufPrint(buf, "{d}", .{n}) catch "";
    if (line.time.len > 0 and line.state.len > 0) return std.fmt.bufPrint(buf, "{s}  {s}", .{ line.state, line.time }) catch line.state;
    if (line.time.len > 0) return line.time;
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
    const id_w = if (row.ticket) |id| if (showsId(row.kind)) cellCount(std.fmt.bufPrint(&id_buf, "#{d}", .{id}) catch "") + 1 else 0 else 0;
    var right_buf: [64]u8 = undefined;
    const right_w = cellCount(rightOf(line, &right_buf));
    return 3 + id_w + cellCount(line.name) + 2 + (if (line.bar) @as(usize, 6) else 0) + right_w + 1;
}

/// The keys of the bottom border, for the row picked.
fn keysOf(app: *const App, picked: ?*const sheets.Row, view: model.HomeView, out: *[16]keybar.Key) []keybar.Key {
    var n: usize = 0;
    const add = struct {
        fn one(list: *[16]keybar.Key, at: *usize, key: []const u8, label: []const u8, press: []const u8) void {
            if (at.* == list.len) return;
            list[at.*] = .{ .key = key, .label = label, .press = press };
            at.* += 1;
        }
    }.one;
    add(out, &n, "j k", "pick", "j");
    add(out, &n, "tab", "tabs", "\t");
    if (view.deep) add(out, &n, "←", "back", "h");
    if (picked) |row| {
        if (row.win == .rail and tabs.opens(row.kind) and !view.deep) add(out, &n, "→", "open", "l");
        switch (row.kind) {
            .now, .next, .todo, .step => {
                add(out, &n, "⏎", if (row.kind == .now) "go" else "start", "\r");
                add(out, &n, "space", "card", " ");
                add(out, &n, "p", "priority", "p");
                add(out, &n, "e", "edit", "e");
                if (row.kind == .next or row.kind == .todo) add(out, &n, "J K", "move", "J");
            },
            .goal => {
                add(out, &n, "space", "card", " ");
                add(out, &n, "d", "drive", "d");
                add(out, &n, "+", "new step", "+");
            },
            .idea => {
                add(out, &n, "⏎", "plan", "\r");
                add(out, &n, "e", "edit", "e");
                add(out, &n, "x", "withdraw", "x");
            },
            .backlog => {
                add(out, &n, "space", "card", " ");
                add(out, &n, "x", "close", "x");
            },
            .made => add(out, &n, "space", "card", " "),
            .need => add(out, &n, "⏎", "open", "\r"),
            else => {},
        }
    }
    _ = app;
    add(out, &n, "/", "find", "/");
    add(out, &n, "r", "scope", "r");
    add(out, &n, "?", "keys", "?");
    return out[0..n];
}

/// The index in `sheet` of the row of Needs you or of the rail drawn at (`x`, `y`).
pub fn rowAt(app: *const App, sheet: *const sheets.Sheet, x: u16, y: u16) ?usize {
    const move = plan_ctl.planSlot(app, .move);
    if (move.h > 0 and y == move.y and x + 2 < move.x + move.w) {
        const at = shownNeed(app, sheet);
        return if (at < sheet.n and sheet.rows[at].kind == .need) at else null;
    }
    const f = frame(app, sheet);
    if (y <= f.y or y + 1 >= f.y + f.h or x <= f.x or x > f.x + f.rail) return null;
    const mine = sheet.span(.rail);
    const at = topOf(app, sheet, .rail, f.body()) + (y - f.y - 1);
    return if (at < mine.len) mine.start + at else null;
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
        if (row.win == .move) return win_move.open(app, &row);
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
        for (std.enums.values(tabs.Tab)) |tab| {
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
        return plan_ctl.planKey(app, press);
    }
    const line = m.y - f.y - 1;
    if (m.x <= f.rule()) return;
    const picked = sheet.picked(view.plan_pick) orelse return;
    if (picked.win != .rail or !tabs.opens(picked.kind)) return;
    var rows: sheets.Sheet = undefined;
    rows.reset();
    tabs.items(&rows, &app.board.?, plan_ctl.deepOf(picked.*), plan_ctl.planSee(app), true);
    if (line >= rows.n) return;
    const pick = rows.rows[line].pick orelse return;
    if (!plan_ctl.goDeeper(app)) return;
    var deep: sheets.Sheet = undefined;
    if (!plan_ctl.planSheet(app, &deep)) return;
    const first = (deep.pickRange(.rail) orelse return).first;
    view.plan_pick = first + pick;
}
