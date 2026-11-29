//! The drawer's foot: the items of Your move the orchestrator points at, between its chat and its
//! prompt. A row opens its item in Your move.
const std = @import("std");
const keys = @import("keys.zig");
const tickets = @import("board.zig");
const app_mod = @import("app.zig");
const draw = @import("draw.zig");
const win_top = @import("win_top.zig");
const App = app_mod.App;
const Writer = std.Io.Writer;
const cellCount = draw.cellCount;

/// One row of the foot: an item the orchestrator points at, and its place in Your move.
pub const Row = struct { need: tickets.Need, at: usize };

/// The foot's `i`th row: the items the orchestrator points at.
pub fn row(app: *const App, i: usize) ?Row {
    const b = if (app.board) |*b| b else return null;
    var n: usize = 0;
    for (b.needsYou(), 0..) |need, at| if (need.orch) {
        if (n == i) return .{ .need = need, .at = at };
        n += 1;
    };
    return null;
}

/// How many rows the foot has.
pub fn count(app: *const App) usize {
    var n: usize = 0;
    while (row(app, n) != null) n += 1;
    return n;
}

/// The rows the foot takes in the column of `height` rows whose chat starts at `top`: none while
/// the orchestrator is off, and never so many that the chat has less than `win_top.keep_chat`.
pub fn height(app: *const App, top: u16) u16 {
    if (app.orchestratorWindow() == null) return 0;
    const room = app.view_h -| 1 -| top -| win_top.keep_chat;
    return @intCast(@min(count(app), room));
}

/// The rows drawn now: none unless the orchestrator's column is beside the board with its window.
pub fn shown(app: *const App) usize {
    const s = app.cur() orelse return 0;
    if (!s.orchestrator() or !app.sided()) return 0;
    return height(app, app.winTop(s, 0));
}

/// Row `i` picked: its item opens in Your move.
pub fn pick(app: *App, i: usize) !void {
    const r = row(app, i) orelse return;
    if (r.need.ticket) |id| _ = try app.openDetail(id) else try app.openItem(r.at);
}

/// A key while the drawer is in normal mode: `1` to `9` pick that row. Whether the key was the foot's.
pub fn press(app: *App, key: []const u8) !bool {
    if (key.len != 1 or key[0] < '1' or key[0] > '9') return false;
    const i = key[0] - '1';
    if (i >= shown(app)) return false;
    try pick(app, i);
    return true;
}

/// A click on a row of the foot. Whether it was one.
pub fn click(app: *App, m: keys.Mouse) !bool {
    const n: u16 = @intCast(shown(app));
    if (n == 0) return false;
    const left = app.term_w - app.view_w;
    if (m.x < left + 1 or m.x + 1 >= app.term_w) return false;
    const first = app.view_h - 1 - n;
    if (m.y < first or m.y >= app.view_h - 1) return false;
    try pick(app, m.y - first);
    return true;
}

/// Row `i` of the foot, `inner` cells wide.
pub fn paint(app: *const App, w: *Writer, pen: *draw.Pen, i: usize, inner: u16) !void {
    const r = row(app, i) orelse return;
    if (inner < 8) return;
    const dim = draw.ink(app, "dim", 8);
    try pen.set(w, draw.onPanel(app, .{}), null);
    try w.writeAll(" ");
    try pen.set(w, draw.onPanel(app, draw.ink(app, "amber", 4)), null);
    try w.writeAll("◆");
    try pen.set(w, draw.onPanel(app, dim), null);
    try w.writeAll(" orch ");
    const cells: usize = 2 + 1 + "orch ".len;
    try pen.set(w, draw.onPanel(app, .{}), null);
    var cut_buf: [256]u8 = undefined;
    const text = draw.clipMark(&cut_buf, r.need.text, @as(usize, inner) -| cells);
    try w.writeAll(text);
    try pen.set(w, draw.onPanel(app, .{}), null);
    for (@min(cells + cellCount(text), inner)..inner) |_| try w.writeAll(" ");
}

test "the foot's rows are the items the orchestrator points at" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"needs_you":[
        \\{"id":"a","kind":"ask","text":"plain item","actions":[]},
        \\{"id":"b","kind":"ask","text":"pointed at","actions":[]}],
        \\"suggestions":[{"id":"s1","kind":"item","text":"pointed at"},{"id":"s2","kind":"text","text":"say this"}]}
    );
    defer board.deinit();
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.board = board;
    try std.testing.expectEqual(@as(usize, 1), count(&app));
    try std.testing.expectEqualStrings("pointed at", row(&app, 0).?.need.text);
    try std.testing.expectEqual(@as(usize, 0), row(&app, 0).?.at);
    try std.testing.expect(row(&app, 1) == null);
}

test "no key is the foot's while no row is drawn" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    for ([_][]const u8{ "1", "\r", "x", "12" }) |k| try std.testing.expect(!try press(&app, k));
}
