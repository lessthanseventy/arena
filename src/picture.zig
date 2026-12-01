//! The pictures of a landed thing's evidence, drawn in its pane by the terminal itself, with
//! kitty's graphics protocol.
const std = @import("std");
const App = @import("app.zig").App;
const plan_ctl = @import("plan_ctl.zig");
const sheets = @import("plan.zig");
const tickets = @import("board.zig");

/// The cells a picture has on the screen, and the picture it is.
pub const Place = struct { x: u16, y: u16, cols: u16, rows: u16, of: u64 };

pub const max_rows = 24;
/// The most pictures of one landed thing drawn at once.
pub const max = 6;
const first_id = 7;

/// A picture's file, and its size in pixels once read.
pub const Pic = struct { path: [512]u8 = undefined, len: usize = 0, w: u32 = 0, h: u32 = 0 };

/// Whether the terminal can draw `item` itself. A gif it cannot: the protocol takes a png.
pub fn draws(item: tickets.Evidence) bool {
    return std.mem.eql(u8, item.kind, "png") and item.path.len > 0;
}

/// The first picture or animation among `evidence`, for a viewer to open at its full size.
pub fn opens(evidence: []const tickets.Evidence) ?[]const u8 {
    for (evidence) |item| {
        if (item.path.len > 0 and (std.mem.eql(u8, item.kind, "png") or std.mem.eql(u8, item.kind, "gif"))) return item.path;
    }
    return null;
}

/// Which of the pictures held is the file at `path`.
pub fn slot(app: *const App, path: []const u8) ?usize {
    for (app.pics[0..app.pics_n], 0..) |p, i| if (std.mem.eql(u8, p.path[0..p.len], path)) return i;
    return null;
}

/// The size in pixels a png says it has, in `head`, its first 24 bytes or more.
pub fn sizeOf(head: []const u8) ?struct { w: u32, h: u32 } {
    if (head.len < 24 or !std.mem.startsWith(u8, head, "\x89PNG\r\n\x1a\n")) return null;
    return .{ .w = std.mem.readInt(u32, head[16..20], .big), .h = std.mem.readInt(u32, head[20..24], .big) };
}

/// The cells the picture at `path` takes in `room` columns, kept to its shape and never made
/// larger than it is: none until its size is read, or where the terminal draws no pictures.
pub fn cells(app: *const App, path: []const u8, room: usize) ?struct { cols: u16, rows: u16 } {
    // a terminal that sizes text is a kitty new enough to draw pictures
    if (!app.sized_text or app.cell_w == 0 or app.cell_h == 0 or room == 0) return null;
    const pic = app.pics[slot(app, path) orelse return null];
    if (pic.w == 0 or pic.h == 0) return null;
    const cw: u64 = app.cell_w;
    const ch: u64 = app.cell_h;
    var cols: u64 = @min(room, (pic.w + cw - 1) / cw);
    var rows: u64 = (cols * cw * pic.h / pic.w + ch - 1) / ch;
    if (rows > max_rows) {
        rows = max_rows;
        cols = @max(1, rows * ch * pic.w / pic.h / cw);
    }
    return .{ .cols = @intCast(cols), .rows = @intCast(@max(rows, 1)) };
}

fn picked(app: *const App) ?[]const tickets.Evidence {
    const view = app.home orelse return null;
    const b = if (app.board) |*b| b else return null;
    var sheet: sheets.Sheet = undefined;
    if (!plan_ctl.planSheet(app, &sheet)) return null;
    const row = sheet.picked(view.plan_pick) orelse return null;
    if (row.kind != .made) return null;
    const thing = (b.plan() orelse return null).madeOf(row.ticket orelse return null) orelse return null;
    return thing.evidence;
}

/// Reads the sizes of the picked landed thing's pictures, once for each set of them.
pub fn check(app: *App) void {
    const evidence = picked(app) orelse return;
    var n: usize = 0;
    var same = true;
    for (evidence) |item| {
        if (!draws(item) or item.path.len > 512 or n == max) continue;
        if (n >= app.pics_n or !std.mem.eql(u8, app.pics[n].path[0..app.pics[n].len], item.path)) same = false;
        n += 1;
    }
    if (same and n == app.pics_n) return;
    app.pics_n = 0;
    for (evidence) |item| {
        if (!draws(item) or item.path.len > 512 or app.pics_n == max) continue;
        const pic = &app.pics[app.pics_n];
        app.pics_n += 1;
        pic.* = .{ .len = item.path.len };
        @memcpy(pic.path[0..item.path.len], item.path);
        var head: [24]u8 = undefined;
        const size = sizeOf(std.Io.Dir.cwd().readFile(app.io, item.path, &head) catch continue) orelse continue;
        pic.w = size.w;
        pic.h = size.h;
    }
    app.dirty = true;
}

/// Tells the terminal where each picture is now: one is taken away when the frame no longer
/// wants it, or something is open over the plan, and placed again when it moved.
pub fn sync(app: *App, w: *std.Io.Writer) !void {
    const covered = app.menu != null or app.prompt != null or app.overview != null or app.look != null or
        (if (app.home) |view| view.boxed() else true);
    for (&app.pic_shown, app.pic_want, 0..) |*shown, wanted, i| {
        const want: ?Place = if (covered or i >= app.pics_n) null else wanted;
        if (std.meta.eql(want, shown.*)) continue;
        if (shown.* != null) try w.print("\x1b_Ga=d,d=I,i={d},q=2\x1b\\", .{first_id + i});
        shown.* = want;
        const at = want orelse continue;
        var b64: [std.base64.standard.Encoder.calcSize(512)]u8 = undefined;
        const path = std.base64.standard.Encoder.encode(&b64, app.pics[i].path[0..app.pics[i].len]);
        // C=1: the cursor stays, so the frame's own last cursor move still holds
        try w.print("\x1b7\x1b[{d};{d}H\x1b_Ga=T,t=f,f=100,i={d},c={d},r={d},C=1,q=2;{s}\x1b\\\x1b8", .{ at.y + 1, at.x + 1, first_id + i, at.cols, at.rows, path });
    }
}

fn hold(app: *App, path: []const u8, w: u32, h: u32) void {
    const pic = &app.pics[app.pics_n];
    app.pics_n += 1;
    pic.* = .{ .len = path.len, .w = w, .h = h };
    @memcpy(pic.path[0..path.len], path);
}

test "a png says its size in its first bytes, and what is not a png says none" {
    const head = "\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR\x00\x00\x07\x80\x00\x00\x04\x38";
    const size = sizeOf(head).?;
    try std.testing.expectEqual(@as(u32, 1920), size.w);
    try std.testing.expectEqual(@as(u32, 1080), size.h);
    try std.testing.expect(sizeOf(head[0..20]) == null);
    try std.testing.expect(sizeOf("GIF89a" ++ head[6..]) == null);
}

test "a viewer is given the first picture or animation, never a note" {
    try std.testing.expectEqualStrings("/e/a.gif", opens(&.{ .{ .kind = "txt", .path = "/e/n.txt" }, .{ .kind = "gif", .path = "/e/a.gif" }, .{ .kind = "png", .path = "/e/b.png" } }).?);
    try std.testing.expect(opens(&.{.{ .kind = "txt", .path = "/e/n.txt" }}) == null);
}

test "a picture keeps its shape in the room it has, is never made larger, and is no taller than its most rows" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.sized_text = true;
    app.cell_w = 10;
    app.cell_h = 20;
    const path = "/e/6/copy.png";
    hold(&app, path, 400, 200);
    try std.testing.expectEqual(@as(u16, 40), cells(&app, path, 60).?.cols);
    try std.testing.expectEqual(@as(u16, 10), cells(&app, path, 60).?.rows);
    try std.testing.expectEqual(@as(u16, 20), cells(&app, path, 20).?.cols);
    try std.testing.expectEqual(@as(u16, 5), cells(&app, path, 20).?.rows);
    app.pics[0].h = 4000;
    try std.testing.expectEqual(@as(u16, max_rows), cells(&app, path, 60).?.rows);
    try std.testing.expectEqual(@as(u16, 4), cells(&app, path, 60).?.cols);
    try std.testing.expect(cells(&app, "/another.png", 60) == null);
    app.sized_text = false;
    try std.testing.expect(cells(&app, path, 60) == null);
}

test "the terminal is told of each picture once, again when it moves, and to take it away when the frame has none or the plan is covered" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.home = .{};
    hold(&app, "/e/6/copy.png", 400, 200);
    hold(&app, "/e/6/copy.png", 400, 200);
    var buf: [1024]u8 = undefined;
    var out: std.Io.Writer = .fixed(&buf);
    app.pic_want[0] = .{ .x = 30, .y = 9, .cols = 40, .rows = 10, .of = 1 };
    app.pic_want[1] = .{ .x = 30, .y = 20, .cols = 40, .rows = 10, .of = 1 };
    try sync(&app, &out);
    try std.testing.expectEqualStrings("\x1b7\x1b[10;31H\x1b_Ga=T,t=f,f=100,i=7,c=40,r=10,C=1,q=2;L2UvNi9jb3B5LnBuZw==\x1b\\\x1b8" ++
        "\x1b7\x1b[21;31H\x1b_Ga=T,t=f,f=100,i=8,c=40,r=10,C=1,q=2;L2UvNi9jb3B5LnBuZw==\x1b\\\x1b8", out.buffered());
    out = .fixed(&buf);
    try sync(&app, &out);
    try std.testing.expectEqualStrings("", out.buffered());
    app.pic_want[0].?.y = 12;
    try sync(&app, &out);
    try std.testing.expect(std.mem.startsWith(u8, out.buffered(), "\x1b_Ga=d,d=I,i=7,q=2\x1b\\\x1b7\x1b[13;31H"));
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "i=8") == null);
    out = .fixed(&buf);
    app.home.?.help = true;
    try sync(&app, &out);
    try std.testing.expectEqualStrings("\x1b_Ga=d,d=I,i=7,q=2\x1b\\\x1b_Ga=d,d=I,i=8,q=2\x1b\\", out.buffered());
    try std.testing.expect(app.pic_shown[0] == null and app.pic_shown[1] == null);
}
