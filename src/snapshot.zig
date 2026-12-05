//! `arena snapshot`: a screen of home as plain text, drawn by the same code as the window.
const std = @import("std");
const vt = @import("ghostty-vt");
const App = @import("app.zig").App;
const draw = @import("draw.zig");
const tickets = @import("board.zig");
const tabs = @import("tabs.zig");
const making = @import("making.zig");
const Theme = @import("theme.zig").Theme;
const Roles = @import("theme.zig").Roles;

pub const Screen = enum { want, making, made, machine, needs };

pub fn parseScreen(name: []const u8) ?Screen {
    return std.meta.stringToEnum(Screen, name);
}

/// The view `screen` shows for the board in `board_text`, on a terminal `cols` by `rows`, as one
/// text row per line with no trailing spaces. `palette` is the machine palette's text, which
/// gives Workbench's look: without it the plan is drawn in its older look. `epoch` is the second
/// its ages are counted from. The caller frees the answer.
pub fn render(gpa: std.mem.Allocator, io: std.Io, board_text: []const u8, palette: ?[]const u8, screen: Screen, cols: u16, rows: u16, epoch: i64) ![]u8 {
    var board = try tickets.Board.parse(gpa, board_text);
    var app: App = .{ .gpa = gpa, .io = io, .tmux_in = undefined };
    defer app.deinit();
    app.board = board;
    board = undefined;
    if (palette) |text| {
        app.theme = Theme.parse(text);
        app.roles = Roles.parse(text);
    }
    app.epoch = epoch;
    app.term_w = cols;
    app.view_h = @max(1, rows -| 1);
    switch (screen) {
        .want, .making, .made, .machine => {
            app.home = .{ .tab = switch (screen) {
                .want => .want,
                .making => .making,
                .machine => .machine,
                else => .made,
            }, .alone = false };
            app.side_folded = true;
        },
        .needs => {
            app.home = .{ .alone = false, .focus = .plan, .tab = .making, .deep = true, .deep_kind = .line, .deep_item = tabs.lineItem(.where, making.where_needs) };
            app.side_folded = true;
        },
    }
    app.fit();

    var frame: std.Io.Writer.Allocating = .init(gpa);
    defer frame.deinit();
    try draw.frame(&app, &frame.writer, .all);

    var term: vt.Terminal = try .init(io, gpa, .{ .cols = cols, .rows = rows, .max_scrollback_bytes = 0 });
    defer term.deinit(gpa);
    var stream = term.vtStream();
    defer stream.deinit();
    stream.nextSlice(frame.written());
    const text = try term.plainString(gpa);
    defer gpa.free(text);

    var out: std.Io.Writer.Allocating = .init(gpa);
    errdefer out.deinit();
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        const shown = std.mem.trimEnd(u8, line, " ");
        try out.writer.print("{s}\n", .{shown});
    }
    return out.toOwnedSlice();
}

const parts = @import("parts.zig");

test "a snapshot of the fixture board matches its golden file at each screen" {
    const gpa = std.testing.allocator;
    const board = @embedFile("fixtures/snapshot-board.json");
    const golden = .{
        .{ Screen.want, @embedFile("fixtures/snapshot-want.txt") },
        .{ Screen.making, @embedFile("fixtures/snapshot-making.txt") },
        .{ Screen.made, @embedFile("fixtures/snapshot-made.txt") },
        .{ Screen.machine, @embedFile("fixtures/snapshot-machine.txt") },
        .{ Screen.needs, @embedFile("fixtures/snapshot-needs.txt") },
    };
    inline for (golden) |case| {
        const got = try render(gpa, std.testing.io, board, parts.palette, case[0], if (case[0] == .making) 200 else 140, 40, 1_795_000_000);
        defer gpa.free(got);
        try std.testing.expectEqualStrings(case[1], got);
    }
}

test "Making's repo row draws no landings sparklines while the board lacks landed_hourly, and does not move" {
    const gpa = std.testing.allocator;
    const full = @embedFile("fixtures/snapshot-board.json");
    const cut = std.mem.indexOf(u8, full, ",\"landed_hourly\"").?;
    const bare = try std.fmt.allocPrint(gpa, "{s}}}", .{full[0..cut]});
    defer gpa.free(bare);
    const got = try render(gpa, std.testing.io, bare, parts.palette, Screen.making, 140, 40, 1_795_000_000);
    defer gpa.free(got);
    try std.testing.expect(std.mem.indexOf(u8, got, " all ·  arena ·  babylon  ") != null);
    for ([_][]const u8{ "▁", "▂", "▃", "▄", "▅", "▆", "▇", "█" }) |block| try std.testing.expect(std.mem.indexOf(u8, got, block) == null);
}

test "Making's repo row keeps every repo's name in it, dropping the sparklines when they would not all fit" {
    const gpa = std.testing.allocator;
    const board =
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"a","status":"doing","phase":"building"},
        \\{"id":2,"repo":"babylon","title":"b","status":"doing","phase":"building"},
        \\{"id":3,"repo":"ficciones","title":"c","status":"doing","phase":"building"},
        \\{"id":4,"repo":"asterion","title":"d","status":"doing","phase":"building"},
        \\{"id":5,"repo":"tlon","title":"e","status":"doing","phase":"building"},
        \\{"id":6,"repo":"menard","title":"f","status":"doing","phase":"building"}],
        \\"plan":{"now":[],"next":[],"goals":[],"ideas":[]},
        \\"landed_hourly":{"arena":[1,2,3,4,5,6,7],"babylon":[1,1,1,1,1,1,1],"ficciones":[0,0,0,0,0,0,0],"asterion":[0,0,0,0,0,0,1],"tlon":[0,0,0,0,0,0,0],"menard":[0,0,0,0,0,0,0]}}
    ;
    const got = try render(gpa, std.testing.io, board, parts.palette, Screen.making, 140, 40, 1_795_000_000);
    defer gpa.free(got);
    const at = std.mem.indexOf(u8, got, " all · ").?;
    const start = if (std.mem.lastIndexOfScalar(u8, got[0..at], '\n')) |nl| nl + 1 else 0;
    const row = got[start .. at + (std.mem.indexOfScalar(u8, got[at..], '\n') orelse got.len - at)];
    for ([_][]const u8{ " arena ", " babylon ", " ficciones ", " asterion ", " tlon ", " menard " }) |name| try std.testing.expect(std.mem.indexOf(u8, row, name) != null);
    try std.testing.expect(std.mem.indexOf(u8, got, "▇") == null);
}
