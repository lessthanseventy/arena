//! The picture of a landed thing's evidence, drawn in its pane by the terminal itself, with
//! kitty's graphics protocol.
const std = @import("std");
const App = @import("app.zig").App;
const plan_ctl = @import("plan_ctl.zig");
const sheets = @import("plan.zig");
const tickets = @import("board.zig");

/// The cells a picture has on the screen, and the picture it is.
pub const Place = struct { x: u16, y: u16, cols: u16, rows: u16, of: u64 };

pub const max_rows = 24;
const id = 7;

/// The first picture among `evidence` that the terminal can draw.
pub fn first(evidence: []const tickets.Evidence) ?[]const u8 {
    for (evidence) |item| if (std.mem.eql(u8, item.kind, "png") and item.path.len > 0) return item.path;
    return null;
}

/// The cells the picture at `path` takes in `room` columns, kept to its shape and never made
/// larger than it is: none until its size is read, or where the terminal draws no pictures.
pub fn cells(app: *const App, path: []const u8, room: usize) ?struct { cols: u16, rows: u16 } {
    // a terminal that sizes text is a kitty new enough to draw pictures
    if (!app.sized_text or app.cell_w == 0 or app.cell_h == 0 or room == 0) return null;
    if (app.pic_w == 0 or app.pic_h == 0 or !std.mem.eql(u8, app.pic_path[0..app.pic_len], path)) return null;
    const cw: u64 = app.cell_w;
    const ch: u64 = app.cell_h;
    var cols: u64 = @min(room, (app.pic_w + cw - 1) / cw);
    var rows: u64 = (cols * cw * app.pic_h / app.pic_w + ch - 1) / ch;
    if (rows > max_rows) {
        rows = max_rows;
        cols = @max(1, rows * ch * app.pic_w / app.pic_h / cw);
    }
    return .{ .cols = @intCast(cols), .rows = @intCast(@max(rows, 1)) };
}

fn picked(app: *const App) ?[]const u8 {
    const view = app.home orelse return null;
    const b = if (app.board) |*b| b else return null;
    var sheet: sheets.Sheet = undefined;
    if (!plan_ctl.planSheet(app, &sheet)) return null;
    const row = sheet.picked(view.plan_pick) orelse return null;
    if (row.kind != .made) return null;
    const thing = (b.plan() orelse return null).madeOf(row.ticket orelse return null) orelse return null;
    return first(thing.evidence);
}

/// Reads the size of the picked landed thing's picture, once for each picture.
pub fn check(app: *App) void {
    const path = picked(app) orelse return;
    if (std.mem.eql(u8, app.pic_path[0..app.pic_len], path) or path.len > app.pic_path.len) return;
    @memcpy(app.pic_path[0..path.len], path);
    app.pic_len = path.len;
    app.pic_w = 0;
    app.pic_h = 0;
    var head: [24]u8 = undefined;
    const got = std.Io.Dir.cwd().readFile(app.io, path, &head) catch return;
    if (got.len < head.len or !std.mem.startsWith(u8, got, "\x89PNG\r\n\x1a\n")) return;
    app.pic_w = std.mem.readInt(u32, head[16..20], .big);
    app.pic_h = std.mem.readInt(u32, head[20..24], .big);
    app.dirty = true;
}

/// Tells the terminal where the picture is now: it is taken away when the frame no longer wants
/// it, or something is open over the plan, and placed again when it moved.
pub fn sync(app: *App, w: *std.Io.Writer) !void {
    const covered = app.menu != null or app.prompt != null or app.overview != null or app.look != null or
        (if (app.home) |view| view.boxed() else true);
    const want: ?Place = if (covered) null else app.pic_want;
    if (std.meta.eql(want, app.pic_shown)) return;
    if (app.pic_shown != null) try w.print("\x1b_Ga=d,d=I,i={d},q=2\x1b\\", .{id});
    app.pic_shown = want;
    const at = want orelse return;
    var b64: [std.base64.standard.Encoder.calcSize(512)]u8 = undefined;
    const path = std.base64.standard.Encoder.encode(&b64, app.pic_path[0..app.pic_len]);
    // C=1: the cursor stays, so the frame's own last cursor move still holds
    try w.print("\x1b7\x1b[{d};{d}H\x1b_Ga=T,t=f,f=100,i={d},c={d},r={d},C=1,q=2;{s}\x1b\\\x1b8", .{ at.y + 1, at.x + 1, id, at.cols, at.rows, path });
}

test "a picture keeps its shape in the room it has, is never made larger, and is no taller than its most rows" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.sized_text = true;
    app.cell_w = 10;
    app.cell_h = 20;
    const path = "/e/6/copy.png";
    @memcpy(app.pic_path[0..path.len], path);
    app.pic_len = path.len;
    app.pic_w = 400;
    app.pic_h = 200;
    try std.testing.expectEqual(@as(u16, 40), cells(&app, path, 60).?.cols);
    try std.testing.expectEqual(@as(u16, 10), cells(&app, path, 60).?.rows);
    try std.testing.expectEqual(@as(u16, 20), cells(&app, path, 20).?.cols);
    try std.testing.expectEqual(@as(u16, 5), cells(&app, path, 20).?.rows);
    app.pic_h = 4000;
    try std.testing.expectEqual(@as(u16, max_rows), cells(&app, path, 60).?.rows);
    try std.testing.expectEqual(@as(u16, 4), cells(&app, path, 60).?.cols);
    try std.testing.expect(cells(&app, "/another.png", 60) == null);
    app.sized_text = false;
    try std.testing.expect(cells(&app, path, 60) == null);
}

test "the terminal is told of the picture once, again when it moves, and to take it away when the frame has none or the plan is covered" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.home = .{};
    const path = "/e/6/copy.png";
    @memcpy(app.pic_path[0..path.len], path);
    app.pic_len = path.len;
    var buf: [1024]u8 = undefined;
    var out: std.Io.Writer = .fixed(&buf);
    app.pic_want = .{ .x = 30, .y = 9, .cols = 40, .rows = 10, .of = 1 };
    try sync(&app, &out);
    try std.testing.expectEqualStrings("\x1b7\x1b[10;31H\x1b_Ga=T,t=f,f=100,i=7,c=40,r=10,C=1,q=2;L2UvNi9jb3B5LnBuZw==\x1b\\\x1b8", out.buffered());
    out = .fixed(&buf);
    try sync(&app, &out);
    try std.testing.expectEqualStrings("", out.buffered());
    app.pic_want.?.y = 12;
    try sync(&app, &out);
    try std.testing.expect(std.mem.startsWith(u8, out.buffered(), "\x1b_Ga=d,d=I,i=7,q=2\x1b\\\x1b7\x1b[13;31H"));
    out = .fixed(&buf);
    app.home.?.help = true;
    try sync(&app, &out);
    try std.testing.expectEqualStrings("\x1b_Ga=d,d=I,i=7,q=2\x1b\\", out.buffered());
    try std.testing.expect(app.pic_shown == null);
}
