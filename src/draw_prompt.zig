//! The menu, the prompt and the words modal, and the line the board's find is typed on.
const std = @import("std");
const vt = @import("ghostty-vt");
const text_mod = @import("text.zig");
const menu = @import("menu.zig");
const theme = @import("theme.zig");
const bench = @import("parts.zig");
const app_mod = @import("app.zig");
const draw = @import("draw.zig");
const App = app_mod.App;
const Writer = std.Io.Writer;
const Pen = draw.Pen;
const Cursor = draw.Cursor;
const What = draw.What;
const ink = draw.ink;
const cellCount = draw.cellCount;
const clipMark = draw.clipMark;
const ago = draw.ago;
const heading = draw.heading;
const yours = draw.yours;
const fitted = draw.fitted;
const boxLine = draw.boxLine;
const chip = draw.chip;
const put = draw.put;
const agentGlyph = draw.agentGlyph;
const lastCells = draw.lastCells;
const repoEdge = draw.repoEdge;
const glyph = draw.glyph;
const repoIcon = draw.repoIcon;
const win_scope = @import("win_scope.zig");
const draw_plan = @import("draw_plan.zig");

/// A bordered box over the strip, drawn a row at a time from the top.
const Box = struct {
    app: *const App,
    w: *Writer,
    x: u16,
    y: u16,
    pen: Pen = .{},
    row: u16 = 0,
    width: u16 = menu.width,

    /// False for a row the terminal is too short to show.
    fn begin(b: *Box) !bool {
        defer b.row += 1;
        if (b.y + b.row >= b.app.view_h) return false;
        try b.w.print("\x1b[{d};{d}H", .{ b.y + b.row + 1, b.x + 1 });
        try b.pen.set(b.w, ink(b.app, "dim", 8), null);
        return true;
    }

    fn edge(b: *Box, left: []const u8, right: []const u8) !void {
        if (!try b.begin()) return;
        try b.w.writeAll(left);
        for (0..b.width - 2) |_| try b.w.writeAll("─");
        try b.w.writeAll(right);
    }

    /// A row of the inside, a cell clear of the border: `left` from its left end and `right`
    /// at its right end, each in its style, `left`'s filling the space between.
    fn line(b: *Box, left_style: vt.Style, left: []const u8, right_style: vt.Style, right: []const u8) !void {
        if (!try b.begin()) return;
        try b.w.writeAll("│");
        try b.pen.set(b.w, .{}, null);
        try b.w.writeAll(" ");
        try b.pen.set(b.w, left_style, null);
        try b.w.writeAll(left);
        for (0..(b.width - 4) -| (cellCount(left) + cellCount(right))) |_| try b.w.writeAll(" ");
        try b.pen.set(b.w, right_style, null);
        try b.w.writeAll(right);
        try b.pen.set(b.w, .{}, null);
        try b.w.writeAll(" ");
        try b.pen.set(b.w, ink(b.app, "dim", 8), null);
        try b.w.writeAll("│");
    }

    fn blank(b: *Box) !void {
        try b.line(.{}, "", .{}, "");
    }

    /// A row of two menu columns, each a cell clear of the border and of the other.
    fn pair(b: *Box, cells: [2]MenuCell) !void {
        if (!try b.begin()) return;
        try b.w.writeAll("│");
        for (cells) |c| {
            try b.pen.set(b.w, .{}, null);
            try b.w.writeAll(" ");
            try b.pen.set(b.w, c.left_style, null);
            try b.w.writeAll(c.left);
            for (0..(menu.cell - 2) -| (cellCount(c.left) + cellCount(c.right))) |_| try b.w.writeAll(" ");
            try b.pen.set(b.w, c.right_style, null);
            try b.w.writeAll(c.right);
            try b.pen.set(b.w, .{}, null);
            try b.w.writeAll(" ");
        }
        try b.pen.set(b.w, ink(b.app, "dim", 8), null);
        try b.w.writeAll("│");
    }
};

const MenuCell = struct {
    left_style: vt.Style = .{},
    left: []const u8 = "",
    right_style: vt.Style = .{},
    right: []const u8 = "",
};

/// The line between a menu's groups.
fn ruleOf(comptime n: usize) []const u8 {
    comptime var text: []const u8 = "  ";
    inline for (0..n) |_| text = text ++ "─";
    return text;
}

const rule = ruleOf(menu.width - 8);
const rule_two = ruleOf(menu.cell - 6);
/// The open menu: a heading, then an item a row with its icon and, at the right, its key, the
/// selected one a chip, and the keys that work the menu along the bottom.
pub fn menuBox(app: *const App, w: *Writer, shown: menu.Menu) !void {
    const open = app.menuFit(shown);
    const at = app.menuBox(open.height());
    var b: Box = .{ .app = app, .w = w, .x = at.x, .y = at.y, .width = open.boxWidth() };
    const dim = ink(app, "dim", 8);
    const session = app.cur();
    const win = if (session) |s| s.focused() else null;
    var buf: [96]u8 = undefined;
    var cb: [96]u8 = undefined;

    try b.edge("╭", "╮");
    try b.blank();
    if (open.title.len > 0) {
        var tb: [96]u8 = undefined;
        try b.line(heading(app), std.fmt.bufPrint(&buf, "  ◆ {s}", .{clipMark(&tb, open.title, open.boxWidth() - 8)}) catch "  ◆", dim, "");
    } else if (open.items.ptr == &menu.confirm) {
        const name = clipMark(&cb, if (win) |found| found.name else "window", 20);
        try b.line(heading(app), std.fmt.bufPrint(&buf, "  Close {s}?", .{name}) catch "  Close?", dim, "");
    } else if (open.items.ptr == &menu.confirm_session) {
        const name = clipMark(&cb, if (app.sessionById(app.doomed)) |s| s.name else "", 12);
        try b.line(heading(app), std.fmt.bufPrint(&buf, "  Close session {s}?", .{name}) catch "  Close?", dim, "");
    } else {
        const name = clipMark(&cb, if (session) |s| s.name else "", 16);
        try b.line(heading(app), "  ◆ arena", dim, std.fmt.bufPrint(&buf, "{s}  ", .{name}) catch "");
    }
    try b.blank();
    if (open.columns() == 2) {
        var bufs: [2][96]u8 = undefined;
        var keys: [2][5]u8 = undefined;
        const rows = open.height() - 3;
        for (b.row..rows) |r| {
            var cells: [2]MenuCell = .{ .{}, .{} };
            for (open.items, 0..) |item, i| {
                const col = open.columnOf(i);
                const picked = i == open.selected and !item.off;
                if (open.row(i) == r) {
                    cells[col] = .{
                        .left_style = if (picked) chip(app) else if (item.off) dim else .{},
                        .left = std.fmt.bufPrint(&bufs[col], "  {s}  {s}", .{ item.icon, item.label }) catch item.label,
                        .right_style = if (picked) chip(app) else dim,
                        .right = item.keyCell(&keys[col]),
                    };
                } else if (open.ruled(i) and open.row(i) == r + 1) {
                    cells[col] = .{ .left_style = dim, .left = rule_two };
                }
            }
            try b.pair(cells);
        }
    } else for (open.items, 0..) |item, i| {
        if (open.ruled(i)) try b.line(dim, rule, dim, "");
        const picked = i == open.selected and !item.off;
        const left = std.fmt.bufPrint(&buf, "  {s}  {s}", .{ item.icon, item.label }) catch item.label;
        var kb: [5]u8 = undefined;
        try b.line(if (picked) chip(app) else if (item.off) dim else .{}, left, if (picked) chip(app) else dim, item.keyCell(&kb));
    }
    try b.blank();
    const deep = if (open.group) |g| g != .root else false;
    var said_buf: [96]u8 = undefined;
    const said = std.fmt.bufPrint(&said_buf, "  ✗ {s}", .{open.said}) catch "";
    try b.line(dim, if (open.said.len > 0) said else if (deep) "  ↑↓ move   ⏎ pick   esc back" else "  ↑↓ move   ⏎ pick   esc close", dim, "");
    try b.edge("╰", "╯");
}

/// The box a line is typed into: a new name, or part of a window's to jump to, with the windows
/// it matches listed under it. Returns where its cursor goes.
pub fn promptBox(app: *const App, w: *Writer, prompt: *const menu.Prompt) !Cursor {
    const at = app.box(prompt.height());
    var b: Box = .{ .app = app, .w = w, .x = at.x, .y = at.y, .width = if (prompt.what == .jump) app.switcherW() else menu.width };
    const dim = ink(app, "dim", 8);
    var buf: [96]u8 = undefined;
    var cb: [96]u8 = undefined;
    const session = app.cur();
    const was: []const u8 = switch (prompt.what) {
        .window => if (session) |s| (if (s.focused()) |win| win.name else "") else "",
        .session => if (session) |s| s.name else "",
        .jump, .search, .report, .words, .why, .find, .tried, .setting => "",
    };

    try b.edge("╭", "╮");
    try b.blank();
    try b.line(
        heading(app),
        switch (prompt.what) {
            .window => "  ✎ Rename window",
            .session => "  ✎ Rename session",
            .jump => "  → Go to",
            .search => "  / Search history",
            .report => "  ! What's wrong?",
            .words, .why, .find, .tried, .setting => "",
        },
        dim,
        std.fmt.bufPrint(&buf, "{s}  ", .{clipMark(&cb, was, 12)}) catch "",
    );
    try b.blank();
    const shown = lastCells(prompt.text(), b.width - 10);
    try b.line(.{}, std.fmt.bufPrint(&buf, "  › {s}", .{shown}) catch "", .{}, "");
    try b.blank();
    if (prompt.what == .jump) {
        var rows: [App.max_rows]App.Row = undefined;
        const n = app.switcherRows(prompt.text(), &rows);
        for (0..menu.jump_rows) |i| {
            const at_row = prompt.top() + i;
            if (at_row >= n) {
                try b.blank();
                continue;
            }
            try switcherRow(&b, rows[at_row], at_row == prompt.selected);
        }
        try b.blank();
        const asking = prompt.len == 0 and !prompt.filtering;
        try b.line(dim, if (asking) "  j k move  ⏎ go  space card  J K order  x close  / find  esc" else "  ↑↓ move   ⏎ go   esc close", dim, "");
    } else if (prompt.what == .search) {
        try b.line(dim, if (prompt.missed) "  no match" else "  ⏎ older match   esc close", dim, "");
    } else if (prompt.what == .report) {
        try b.line(dim, "  ⏎ file it   esc cancel", dim, "");
    } else try b.line(dim, "  ⏎ rename   esc cancel", dim, "");
    try b.edge("╰", "╯");
    return .{ .x = at.x + 6 + @as(i32, @intCast(cellCount(shown))), .y = at.y + 4 };
}

/// One row of the switcher: a Claude's mark, repo and ticket with its place and age at the right,
/// a session with its windows, the row that makes one, or a window or ticket the query found.
fn switcherRow(b: *Box, row: App.Row, picked: bool) !void {
    const app = b.app;
    var label_buf: [200]u8 = undefined;
    var right_buf: [48]u8 = undefined;
    var age: [8]u8 = undefined;
    var mark: u21 = ' ';
    var repo: ?[]const u8 = null;
    var label: []const u8 = "";
    var right: []const u8 = "";
    var cb: [96]u8 = undefined;
    switch (row) {
        .claude => |a| {
            mark = agentGlyph(app, a.win);
            repo = app.sessionRepo(a.session);
            label = app.claudeLabel(&label_buf, a);
            right = std.fmt.bufPrint(&right_buf, "{s}:{d} {s:>4}", .{ clipMark(&cb, app.sessions.items[a.session].name, 12), a.win.index, ago(&age, app.epoch, a.win.since) }) catch "";
        },
        .session => |si| {
            const s = app.sessions.items[si];
            repo = app.sessionRepo(si);
            label = s.name;
            right = std.fmt.bufPrint(&right_buf, "{d} window{s}", .{ s.wins.items.len, if (s.wins.items.len == 1) "" else "s" }) catch "";
        },
        .new => label = "+ new session",
        .hit => |hit| switch (hit) {
            .window => |found| {
                const win = found.session.wins.items[found.index];
                mark = glyph(app, app.mark(found.session, win));
                label = std.fmt.bufPrint(&label_buf, "{s} › {s}", .{ found.session.name, win.name }) catch "";
            },
            .ticket => |card| label = std.fmt.bufPrint(&label_buf, "#{d} › {s}", .{ card.id, card.title }) catch "",
        },
    }
    if (!try b.begin()) return;
    const base: vt.Style = if (picked) chip(app) else .{};
    const inner: usize = b.width - 4;
    try b.w.writeAll("│");
    try b.pen.set(b.w, .{}, null);
    try b.w.writeAll(" ");
    try b.pen.set(b.w, base, null);
    if (mark != ' ') try b.pen.set(b.w, if (picked) base else ink(app, "amber", 4), null);
    try put(b.w, mark);
    try b.pen.set(b.w, base, null);
    try b.w.writeAll(" ");
    const gone = row == .claude and app.landedTicket(row.claude.win) != null;
    var lead: usize = 2;
    if (repo) |name| {
        lead += 4;
        if (repoEdge(app, name)) |edge| {
            var e = edge;
            e.bg_color = base.bg_color;
            try b.pen.set(b.w, e, null);
            try b.w.writeAll("▌");
            try b.w.writeAll(repoIcon(app, name) orelse "  ");
            try b.pen.set(b.w, base, null);
            try b.w.writeAll(" ");
        } else try b.w.writeAll("    ");
    }
    const tail = clipMark(&cb, right, inner -| lead -| 2);
    const room = inner -| lead -| cellCount(tail) -| 1;
    if (gone and !picked) try b.pen.set(b.w, ink(app, "dim", 8), null);
    try fitted(b.w, label, room);
    try b.pen.set(b.w, base, null);
    try b.w.writeAll(" ");
    try b.pen.set(b.w, if (picked) base else ink(app, "dim", 8), null);
    try b.w.writeAll(tail);
    try b.w.splatByteAll(' ', inner -| (lead + room + 1 + cellCount(tail)));
    try b.pen.set(b.w, .{}, null);
    try b.w.writeAll(" ");
    try b.pen.set(b.w, ink(app, "dim", 8), null);
    try b.w.writeAll("│");
}

/// The line a ticket's why is typed into, at the board's foot. Returns where its cursor goes.
pub fn wordsLine(app: *const App, w: *Writer, prompt: *const menu.Prompt) !Cursor {
    const x: u16 = 0;
    const y = app.view_h -| 2;
    const inner = app.boardW() -| 4;
    var buf: [256]u8 = undefined;
    var label_buf: [64]u8 = undefined;
    const closing = std.mem.startsWith(u8, prompt.item(), "close:");
    // the swarm's name, group and new-session lines are .why too, their targets `name:ID` and
    // the like: only a ticket's number is named as a why
    const ticket = prompt.item().len > 0 and for (prompt.item()) |c| {
        if (!std.ascii.isDigit(c)) break false;
    } else true;
    const label = if (prompt.what != .why or !(closing or ticket))
        "❯ "
    else if (closing)
        std.fmt.bufPrint(&label_buf, "why close #{s}? ", .{prompt.item()["close:".len..]}) catch "why close? "
    else
        std.fmt.bufPrint(&label_buf, "why #{s} is next? ", .{prompt.item()}) catch "why next? ";
    const hint = if (closing) "  ⏎ close, a reason is needed  esc keeps it open" else "  ⏎ save  esc drop";
    const lead = cellCount(label);
    const room = inner -| lead -| cellCount(hint);
    const text = prompt.text();
    var shown = text;
    while (cellCount(shown) > room and shown.len > 0) shown = shown[1..];
    while (shown.len > 0 and shown[0] & 0xC0 == 0x80) shown = shown[1..];
    var pen: Pen = .{};
    try pen.set(w, ink(app, "amber", 4), null);
    try w.print("\x1b[{d};{d}H", .{ y + 1, x + 2 });
    try pen.set(w, yours(app), null);
    try w.writeAll(label);
    try pen.set(w, .{}, null);
    try w.writeAll(std.fmt.bufPrint(&buf, "{s}", .{shown}) catch "");
    const used = lead + cellCount(shown);
    for (used..inner -| cellCount(hint)) |_| try w.writeAll(" ");
    try pen.set(w, ink(app, "dim", 8), null);
    if (inner >= used + cellCount(hint)) try w.writeAll(hint);
    return .{ .x = @as(i32, x) + 1 + @as(i32, @intCast(used)), .y = y };
}

/// `text` run on over lines of `inner` cells: a newline ends a line, and one at the end leaves an
/// empty line to type on. The lines from `from` are put in `out`; the count of all is returned.
fn wrapLines(text: []const u8, inner: usize, from: usize, out: [][]const u8) usize {
    var n: usize = 0;
    var segments = std.mem.splitScalar(u8, text, '\n');
    while (segments.next()) |segment| {
        var rest = segment;
        while (true) {
            var cut = std.unicode.Utf8View.initUnchecked(rest).iterator();
            var cells: usize = 0;
            while (cells < inner) : (cells += 1) _ = cut.nextCodepointSlice() orelse break;
            if (n >= from and n - from < out.len) out[n - from] = rest[0..cut.i];
            n += 1;
            rest = rest[cut.i..];
            if (rest.len == 0) break;
        }
    }
    return n;
}

/// The modal the human's words are written in: over the orchestrator's column, with what it
/// answers quoted above a box that grows to a fixed height and then scrolls, and send and cancel
/// in its foot. Returns where its cursor goes.
pub fn wordsModal(app: *const App, w: *Writer, prompt: *const menu.Prompt) !Cursor {
    const rect = app.wordsRect();
    const inner: u16 = rect.w -| 4;
    const edge = ink(app, "dim", 8);
    const dim: vt.Style = ink(app, "dim", 8);
    var pen: Pen = .{};
    var scratch: [1024]u8 = undefined;
    const about = app.wordsAbout(prompt.*, &scratch);

    try pen.set(w, edge, null);
    try w.print("\x1b[{d};{d}H╭─", .{ rect.y + 1, rect.x + 1 });
    try pen.set(w, heading(app), null);
    var title_buf: [256]u8 = undefined;
    const title = clipMark(&title_buf, about.title, inner -| 2);
    try w.print(" {s} ", .{title});
    try pen.set(w, edge, null);
    for (cellCount(title) + 4..rect.w -| 1) |_| try w.writeAll("─");
    try w.writeAll("╮");

    var row: u16 = 1;
    var quoted = app_mod.DetailLines.init(about.quote, inner);
    while (quoted.next()) |line| : (row += 1) {
        if (row > App.words_quote_rows) break;
        try boxLine(w, &pen, edge, dim, rect.x, rect.y + row + 1, line, inner);
    }
    if (row > 1) {
        try boxLine(w, &pen, edge, .{}, rect.x, rect.y + row + 1, "", inner);
        row += 1;
    }

    // the last row of the box says its keys: the foot's edge has no room for them in a narrow column
    const room = rect.h -| 2 -| row;
    const text_w = inner -| 2;
    const total = wrapLines(prompt.text(), text_w, 0, &.{});
    const start = total -| room;
    var lines: [32][]const u8 = undefined;
    const shown = lines[0..@min(room, lines.len)];
    _ = wrapLines(prompt.text(), text_w, start, shown);
    var last: []const u8 = "";
    for (0..room) |i| {
        var buf: [512]u8 = undefined;
        const at = start + i;
        const line: []const u8 = if (at < total and i < shown.len) shown[i] else "";
        if (at + 1 == total) last = line;
        const lead: []const u8 = if (at == 0) "❯ " else "  ";
        try boxLine(w, &pen, edge, .{}, rect.x, rect.y + row + 1 + @as(u16, @intCast(i)), std.fmt.bufPrint(&buf, "{s}{s}", .{ lead, line }) catch "", inner);
    }
    const cursor_row: u16 = @intCast(@min(total -| 1 -| start, room -| 1));
    try boxLine(w, &pen, edge, dim, rect.x, rect.y + row + 1 + room, "  shift+⏎ new line", inner);

    const foot = rect.y + rect.h;
    try pen.set(w, edge, null);
    try w.print("\x1b[{d};{d}H╰─", .{ foot, rect.x + 1 });
    for (3..rect.w) |_| try w.writeAll("─");
    try w.writeAll("╯");
    var buttons: [2]App.ModalButton = undefined;
    for (app.wordsButtons(prompt.*, &buttons)) |button| {
        var style = edge;
        style.flags.inverse = true;
        try pen.set(w, style, null);
        try w.print("\x1b[{d};{d}H {s} {s} ", .{ button.y + 1, button.x + 1, button.key, button.label });
    }
    try pen.set(w, .{}, null);
    return .{ .x = @as(i32, rect.x) + 2 + 2 + @as(i32, @intCast(@min(cellCount(last), text_w))), .y = @as(i32, rect.y) + row + @as(i32, cursor_row) };
}

/// What the board is narrowed to, after its title in the header: while it is typed, with its
/// cursor and what Enter and Escape do; once kept, with Escape's. Returns where the cursor goes.
pub fn findLine(app: *const App, w: *Writer) !?Cursor {
    const typing = if (app.prompt) |p| p.what == .find else false;
    const text = app.findText();
    if (!typing and text.len == 0) return null;
    var pen: Pen = .{};
    const scope = win_scope.chipAt(app);
    const x: usize = scope.x + scope.room + 2;
    const hint = if (typing) "  ⏎ keep  esc clear" else "  esc clear";
    if (app.roles) |r| return benchFind(app, w, r, x, text, hint, typing);
    const room = @as(usize, app.boardW()) -| cellCount(App.plan_title) -| 3;
    var shown = text;
    while (cellCount(shown) + 2 + cellCount(hint) > room and shown.len > 0) shown = shown[1..];
    while (shown.len > 0 and shown[0] & 0xC0 == 0x80) shown = shown[1..];
    try w.print("\x1b[1;{d}H", .{x + 1});
    try pen.set(w, ink(app, "amber", 4), null);
    try w.writeAll("/ ");
    try pen.set(w, .{}, null);
    try w.writeAll(shown);
    const used = 2 + cellCount(shown);
    try pen.set(w, ink(app, "dim", 8), null);
    try w.writeAll(hint);
    try pen.set(w, .{}, null);
    for (used + cellCount(hint)..room) |_| try w.writeAll(" ");
    return if (typing) .{ .x = @intCast(x + used), .y = 0 } else null;
}

/// The find line on the title bar's raised face, in the room the right group leaves: the hint goes
/// first when it does not fit, then the text, cut with `…`.
fn benchFind(app: *const App, w: *Writer, r: theme.Roles, x: usize, text: []const u8, hint: []const u8, typing: bool) !?Cursor {
    const right = draw_plan.planHeadStart(app);
    const room = right -| x -| 1;
    const lead = 2;
    const hinted = lead + cellCount(text) + cellCount(hint) <= room;
    const left = room -| lead -| (if (hinted) cellCount(hint) else 0);
    var cut: [204]u8 = undefined;
    const shown = text_mod.cut(&cut, text, left);
    try bench.fill(w, x, 0, room, r.raised);
    if (room < lead) return null;
    try bench.say(w, x, 0, "/ ", r.accent, r.raised, true);
    try bench.say(w, x + lead, 0, shown, r.text, r.raised, false);
    if (hinted) try bench.say(w, x + lead + cellCount(shown), 0, hint, r.dim, r.raised, false);
    return if (typing) .{ .x = @intCast(x + lead + cellCount(shown)), .y = 0 } else null;
}
