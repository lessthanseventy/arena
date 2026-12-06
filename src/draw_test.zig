const std = @import("std");
const vt = @import("ghostty-vt");
const menu = @import("menu.zig");
const leader = @import("leader.zig");
const theme = @import("theme.zig");
const bench = @import("parts.zig");
const tickets = @import("board.zig");
const feed = @import("feed.zig");
const sheets = @import("plan.zig");
const win_decided = @import("win_decided.zig");
const win_landing = @import("win_landing.zig");
const win_scope = @import("win_scope.zig");
const win_move = @import("win_move.zig");
const tabs = @import("tabs.zig");
const draw_tabs = @import("draw_tabs.zig");
const win_foot = @import("win_foot.zig");
const win_top = @import("win_top.zig");
const win_feed = @import("win_feed.zig");
const app_mod = @import("app.zig");
const model = @import("model.zig");
const making_mod = @import("making.zig");
const draw_mod = @import("draw.zig");
const draw_strip = @import("draw_strip.zig");
const draw_prompt = @import("draw_prompt.zig");
const draw_popup = @import("draw_popup.zig");
const draw_plan = @import("draw_plan.zig");
const draw_lanes = @import("draw_lanes.zig");
const mouse = @import("mouse.zig");
const plan_ctl = @import("plan_ctl.zig");
const review_mod = @import("review.zig");
const modal_ctl = @import("modal_ctl.zig");
const App = app_mod.App;
const Session = model.Session;
const Window = model.Window;
const Pane = model.Pane;
const Writer = std.Io.Writer;
const Pen = draw_mod.Pen;
const What = draw_mod.What;
const PeekRows = draw_popup.PeekRows;
const auto_ask = draw_plan.auto_ask;
const autoPiece = draw_plan.autoPiece;
const benchState = draw_mod.benchState;
const menard_feed = @import("menard_feed.zig");
const cellCount = draw_mod.cellCount;
const clipMark = draw_mod.clipMark;
const dots = draw_strip.dots;
const frame = draw_mod.frame;
const lookBox = draw_popup.lookBox;
const menuBox = draw_prompt.menuBox;
const paintStyle = draw_mod.paintStyle;
const planAutoSwitch = draw_plan.planAutoSwitch;
const planHeadHit = draw_plan.planHeadHit;
const planView = draw_plan.planView;
const promptBox = draw_prompt.promptBox;
const sideEmpty = draw_mod.sideEmpty;
const stepChip = draw_mod.stepChip;
const strip = draw_strip.strip;

test "sized text goes out a few letters at a time, each run told its cells" {
    var buf: [256]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try bench.sayBig(&out, 0, 0, "a·cdef", .{ .r = 1, .g = 2, .b = 3 }, .{ .r = 0, .g = 0, .b = 0 }, .alone);
    try std.testing.expect(std.mem.endsWith(u8, out.buffered(), "\x1b]66;s=2:n=3:d=4:w=3:v=2;a·cd\x07\x1b]66;s=2:n=3:d=4:w=3:v=2;ef\x07"));
    try std.testing.expectEqual(@as(usize, 40), bench.bigRoom(62));
    out = .fixed(&buf);
    try bench.sayBig(&out, 0, 0, "ab", .{ .r = 1, .g = 2, .b = 3 }, .{ .r = 0, .g = 0, .b = 0 }, .of(false, true));
    try bench.sayBig(&out, 0, 2, "cd", .{ .r = 1, .g = 2, .b = 3 }, .{ .r = 0, .g = 0, .b = 0 }, .of(true, false));
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "v=1;ab") != null);
    try std.testing.expect(std.mem.endsWith(u8, out.buffered(), "v=0;cd\x07"));
    try std.testing.expectEqual(bench.Stacked.middle, bench.Stacked.of(true, true));
    try std.testing.expectEqual(@as(usize, 84), bench.smallRoom(63));
}

test "a big title's every line has the row under it" {
    var head: app_mod.App.CardHead = .{};
    head.add(.warn, "first", .{});
    head.wrapBig("one two three four", 10);
    try std.testing.expectEqual(@as(usize, 5), head.n);
    try std.testing.expectEqualStrings("one two", head.lines[1]);
    try std.testing.expectEqualStrings("three four", head.lines[3]);
    try std.testing.expectEqual(app_mod.App.CardHead.Kind.under, head.kinds[2]);
    try std.testing.expectEqual(app_mod.App.CardHead.Kind.under, head.kinds[4]);
}

test "a card's title over two big lines is drawn plain" {
    var card: tickets.Card = .{ .id = 1, .title = "one two three four five six seven eight nine ten", .status = .todo };
    var head: app_mod.App.CardHead = .{};
    modal_ctl.cardHeadOpen(&card, 30, 0, false, null, false, false, null, true, null, &head);
    try std.testing.expectEqual(app_mod.App.CardHead.Kind.plain, head.kinds[0]);
    card.title = "one two three four";
    modal_ctl.cardHeadOpen(&card, 30, 0, false, null, false, false, null, true, null, &head);
    try std.testing.expectEqual(app_mod.App.CardHead.Kind.big, head.kinds[0]);
}

test "a pane's name is big only where the terminal sizes text, and keeps the row under each line" {
    var plain: sheets.Lines = .{};
    plain.name("one two three four", 15, 0, false);
    try std.testing.expectEqual(@as(usize, 2), plain.n);
    try std.testing.expect(plain.items[0].size == .plain);
    var big: sheets.Lines = .{};
    big.name("one two three four", 24, 0, true);
    try std.testing.expectEqual(@as(usize, 4), big.n);
    try std.testing.expectEqualStrings("one two three", big.items[0].text);
    try std.testing.expect(big.items[0].size == .big and big.items[1].size == .under);
    try std.testing.expectEqualStrings("four", big.items[2].text);
    var long: sheets.Lines = .{};
    long.name("one two three four five six", 15, 0, true);
    try std.testing.expect(long.items[0].size == .plain);
    var three: sheets.Lines = .{};
    // 16 cells, which the old cell count let through at 8 letters a line, but three words
    three.name("aaaaaa bb cccccc", 15, 0, true);
    try std.testing.expect(three.items[0].size == .plain);
}

test "auto's piece keeps one width asking and not" {
    var a: [64]u8 = undefined;
    var b: [64]u8 = undefined;
    for ([_][]const u8{ "◐ auto", "◐ auto 2/4", "◐ auto 4/4 · tools 1/1" }) |plain| {
        try std.testing.expectEqual(cellCount(autoPiece(&a, plain, false)), cellCount(autoPiece(&b, plain, true)));
    }
    try std.testing.expect(std.mem.startsWith(u8, autoPiece(&a, "◐ auto", true), auto_ask));
}

fn sgr(buf: []u8, style: vt.Style) ![]const u8 {
    var out: Writer = .fixed(buf);
    var pen: Pen = .{};
    try pen.set(&out, style, null);
    return out.buffered();
}

pub fn homeApp(board: *tickets.Board) App {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.term_w = 120;
    app.view_w = 60;
    app.view_h = 24;
    app.board = board.*;
    app.home = .{ .focus = .orchestrator };
    return app;
}

test "the orchestrator's head says why its start failed and when it last acted, the last first to give way" {
    var failed = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"orchestrator":{"on":true,"running":false,"failed":"no claude on PATH",
        \\"last_acted":[{"at":"2026-12-01T15:00:00Z","project":null}]}}
    );
    defer failed.deinit();
    var app = homeApp(&failed);
    defer app.grab.deinit(std.testing.allocator);
    app.epoch = tickets.epochOf("2026-12-01T15:03:00Z").?;
    var buf: [256]u8 = undefined;
    try std.testing.expectEqualStrings(" ◌ orchestrator · failed: no claude on PATH · acted 3m ago ", @import("draw.zig").sideHead(&app, &buf, 80));
    try std.testing.expectEqualStrings(" ◌ orchestrator · failed: no claude on PATH ", @import("draw.zig").sideHead(&app, &buf, 52));
    try std.testing.expectEqualStrings(" ◌ ", @import("draw.zig").sideHead(&app, &buf, 20));
}

test "a stalled orchestrator's head says stalled in the frame" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"orchestrator":{"on":true,"running":true}}
    );
    defer board.deinit();
    var orch: Session = .{ .id = 2, .name = @constCast("orchestrator") };
    var win: Window = .{ .id = 1, .name = @constCast("orch"), .claude = .stalled };
    var wins = [_]*Window{&win};
    orch.wins = .fromOwnedSlice(&wins);
    var sessions = [_]*Session{&orch};
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.sessions = .fromOwnedSlice(&sessions);
    var buf: [65536]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try frame(&app, &out, .all);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "orchestrator · stalled") != null);
}

test "a frame of the board with an orchestrator column draws at every width from 40 to 120" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"orchestrator":{"on":true,"running":true}}
    );
    defer board.deinit();
    var orch: Session = .{ .id = 2, .name = @constCast("orchestrator") };
    var win: Window = .{ .id = 1, .name = @constCast("orch"), .claude = .working };
    var wins = [_]*Window{&win};
    orch.wins = .fromOwnedSlice(&wins);
    var sessions = [_]*Session{&orch};
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.sessions = .fromOwnedSlice(&sessions);
    var out: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer out.deinit();
    for (40..121) |term_w| {
        app.term_w = @intCast(term_w);
        app.fit();
        out.clearRetainingCapacity();
        try frame(&app, &out.writer, .all);
    }
}

test "the report's answer is drawn under the picked feed line" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"needs_you":[
        \\{"id":"ask:3","kind":"ask","ticket":16,"repo":"arena","text":"#16 arena  asks: Blue?",
        \\ "actions":[{"key":"1","label":"Blue","argv":["babylon","answer","3","1"]}]}]}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.report_said = try std.testing.allocator.dupe(u8, "filed #9");
    defer std.testing.allocator.free(app.report_said.?);
    app.top_tab = .move;
    var f: feed.Feed = undefined;
    try std.testing.expect(app.feedOf(&f));
    const pick = app.feedPick(&f).?;
    var buf: [65536]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try frame(&app, &out, .all);
    var want: [48]u8 = undefined;
    const under = try std.fmt.bufPrint(&want, "\x1b[{d};{d}Hfiled #9", .{ pick.line + win_top.feed_y + 2, app.term_w - app.view_w + 3 });
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), under) != null);
}

test "the feed draws at every width and with every item picked, with a long next and every line present" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":338,"repo":"arena","title":"a","status":"doing","stage":"failed","claimed_by":"%3","claimed_at":"2026-11-21T11:23:00Z"},
        \\{"id":757,"repo":"arena","title":"a","status":"doing","claimed_by":"%3","claimed_at":"2026-11-21T11:48:00Z"},
        \\{"id":759,"repo":"arena","title":"b","status":"doing","claimed_by":"%4","claimed_at":"2026-11-21T11:54:00Z"},
        \\{"id":760,"repo":"arena","title":"c","status":"doing","claimed_by":"%5","claimed_at":"2026-11-21T11:59:00Z"},
        \\{"id":619,"repo":"arena","title":"e","status":"review","stage":"queued","submitted_at":"2026-11-21T11:30:00Z"}],
        \\"needs_you":[],"hold":false,
        \\"auto":{"on":true,"cap":6,"working":4,"repo_caps":{"arena":3,"babylon":2,"tlon":0}},
        \\"plan":{"next":[
        \\{"ticket":346,"repo":"arena","title":"Board 13: / finds cards by number, title or repo, live","why":"the board's / finds cards by number, title or repo"},
        \\{"ticket":758,"repo":"arena","title":"The board is laggy: measure where a frame's time goes and fix it","why":"the board is laggy; measure where each frame goes and fix it"},
        \\{"ticket":459,"repo":"arena","title":"Normal mode 7: the gate's modal, a run's stages with times, the failing check's output and the review's verdict","why":"normal mode step 7: the gate's modal, a run's stages with times and the failing check; after #338"}]}}
    );
    defer b.deinit();
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    var buf: [4096]u8 = undefined;
    for (8..120) |width| {
        var f: feed.Feed = undefined;
        feed.build(&f, &b, &.{}, width, 80, 1795262400);
        for (0..f.itemCount() + 1) |pick| {
            app.home = .{ .focus = .orchestrator, .pick = pick };
            app.top_tab = .move;
            for (0..f.count() + 1) |row| {
                for (2..140) |inner| {
                    var out: Writer = .fixed(&buf);
                    var pen: Pen = .{};
                    try win_feed.feedRow(&app, &out, &pen, &f, row, @intCast(inner));
                }
            }
        }
    }
}

/// A board the size of the one the human called laggy: five repos, 23 to do, 7 doing, 2 in
/// review and 330 done, titles long enough to wrap.
fn bigBoard(gpa: std.mem.Allocator) !tickets.Board {
    var json: std.Io.Writer.Allocating = .init(gpa);
    defer json.deinit();
    const w = &json.writer;
    try w.writeAll("{\"tickets\":[");
    const repos = [_][]const u8{ "arena", "babylon", "ficciones", "menard", "tlon" };
    const counts = [_]struct { []const u8, usize }{ .{ "todo", 23 }, .{ "doing", 7 }, .{ "review", 2 }, .{ "done", 330 } };
    var id: usize = 1;
    for (counts) |count| for (0..count[1]) |k| {
        if (id > 1) try w.writeAll(",");
        try w.print(
            \\{{"id":{d},"repo":"{s}","title":"A ticket title long enough to wrap twice in a column, as the board's titles do, number {d}","status":"{s}","priority":"{s}","claimed_by":{s},"blocked_by":{s},"closed_at":"2026-11-20T10:00:00Z","inserted_at":"2026-11-20T09:00:00Z"}}
        , .{ id, repos[k % repos.len], id, count[0], if (k % 3 == 0) "high" else "med", if (std.mem.eql(u8, count[0], "doing")) "\"%3\"" else "null", if (k % 7 == 1 and std.mem.eql(u8, count[0], "todo")) "[1]" else "[]" });
        id += 1;
    };
    try w.writeAll("],\"needs_you\":[]}");
    return tickets.Board.parse(gpa, json.written());
}

test "a draft's modal draws the outcome, a row to each step with what it waits on, the pick, and the keys" {
    const gpa = std.testing.allocator;
    var board = try tickets.Board.parse(gpa,
        \\{"tickets":[],"backlog":[
        \\{"id":830,"repo":"tlon","kind":"epic","title":"The bar shows what is safe to spend","status":"backlog"},
        \\{"id":832,"repo":"tlon","model":"claude-sonnet-5-5","title":"safe-to-spend as a file","status":"backlog","epic_id":830},
        \\{"id":833,"repo":"ficciones","model":"claude-haiku-5-5","title":"the bar reads it","status":"backlog","epic_id":830,"blocked_by":[832]}],
        \\"plan":{"ideas":[{"epic":830,"title":"The bar","state":"draft","steps":2,"body":"the bar shows spend",
        \\"ask_list":[{"id":1,"question":"tlon or ficciones?","answer":"tlon"},{"id":2,"question":"which timer?","answer":null}]}]}}
    );
    defer board.deinit();
    var app: App = .{ .gpa = gpa, .io = std.testing.io, .tmux_in = undefined };
    app.term_w = 160;
    app.view_w = 100;
    app.view_h = 40;
    app.board = board;
    app.home = .{ .draft = 830, .draft_pick = 1 };
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    try frame(&app, &out.writer, .all);
    const drawn = out.written();
    for ([_][]const u8{ "draft #830", "The bar shows what is safe to spend", "from your idea: \"the bar shows spend\"", "asked you: \"tlon or ficciones?\" you: \"tlon\"", "asked you: \"which timer?\" (open)", "1 #832 tlon", "sonnet", "free", "2 #833 ficciones", "haiku", "← #832", "y go   r reply with changes" }) |want| {
        std.testing.expect(std.mem.indexOf(u8, drawn, want) != null) catch |err| {
            std.debug.print("missing {s}\n", .{want});
            return err;
        };
    }
}

fn wordsFrame(gpa: std.mem.Allocator, json: []const u8, prompt: menu.Prompt, out: *std.Io.Writer.Allocating) !App {
    var app: App = .{ .gpa = gpa, .io = std.testing.io, .tmux_in = undefined };
    app.term_w = 160;
    app.view_w = 60;
    app.view_h = 40;
    app.board = try tickets.Board.parse(gpa, json);
    app.home = .{ .focus = .orchestrator };
    app.prompt = prompt;
    try frame(&app, &out.writer, .all);
    return app;
}

test "a ✗'s words are a modal over the column: its title, the check quoted, the box, send and cancel, and no line at the column's foot" {
    const gpa = std.testing.allocator;
    var prompt: menu.Prompt = .{ .what = .words };
    const item = "try:825#3";
    @memcpy(prompt.target[0..item.len], item);
    prompt.target_len = item.len;
    for ("it never answers") |byte| _ = prompt.press(&.{byte});
    _ = prompt.press("\n");
    for ("not even once") |byte| _ = prompt.press(&.{byte});
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    var app = try wordsFrame(gpa, feed.try_sample, prompt, &out);
    defer app.board.?.deinit();
    const drawn = out.written();
    for ([_][]const u8{ "✗ What went wrong?", "check 3: add a to-do from the phone", "❯ it never answers", "  not even once", " ⏎ send it back ", " esc cancel ", "shift+⏎ new line" }) |want| {
        std.testing.expect(std.mem.indexOf(u8, drawn, want) != null) catch |err| {
            std.debug.print("missing {s}\n", .{want});
            return err;
        };
    }
    try std.testing.expect(std.mem.indexOf(u8, drawn, "esc not ✗") == null);
    try std.testing.expect(std.mem.indexOf(u8, drawn, "\x1b[>4;1m") != null);
}

test "an ask's own words are a modal with the question and its options quoted; the frame is the same size for one line and for a long text, which scrolls to its end" {
    const gpa = std.testing.allocator;
    const json =
        \\{"tickets":[],"needs_you":[{"id":"ask:6","kind":"ask","ticket":307,"repo":"tlon","text":"#307 tlon  asks: Blue or green?",
        \\ "actions":[{"key":"1","label":"Blue","argv":["babylon","answer","6","1"]},{"key":"c","label":"in my own words","argv":["babylon","answer","6","--words"],"needs":"words"}]}]}
    ;
    var short: menu.Prompt = .{ .what = .words };
    @memcpy(short.target[0..5], "ask:6");
    short.target_len = 5;
    _ = short.press("a");
    var long = short;
    for (0..40) |i| {
        var line: [16]u8 = undefined;
        for (std.fmt.bufPrint(&line, "line {d}", .{i}) catch "") |byte| _ = long.press(&.{byte});
        _ = long.press("\n");
    }
    var one: std.Io.Writer.Allocating = .init(gpa);
    defer one.deinit();
    var app_one = try wordsFrame(gpa, json, short, &one);
    defer app_one.board.?.deinit();
    var many: std.Io.Writer.Allocating = .init(gpa);
    defer many.deinit();
    var app_many = try wordsFrame(gpa, json, long, &many);
    defer app_many.board.?.deinit();

    const has = std.mem.indexOf;
    for ([_][]const u8{ "✎ in my own words", "#307 tlon  asks: Blue or green?", "1 Blue", " ⏎ send ", " esc cancel " }) |want| {
        std.testing.expect(has(u8, one.written(), want) != null) catch |err| {
            std.debug.print("missing {s}\n", .{want});
            return err;
        };
    }
    // the frame's top and foot edges are drawn at the same place whatever is typed
    const rect = app_one.wordsRect();
    var top: [32]u8 = undefined;
    const edge = try std.fmt.bufPrint(&top, "\x1b[{d};{d}H╭─", .{ rect.y + 1, rect.x + 1 });
    try std.testing.expect(has(u8, one.written(), edge) != null);
    try std.testing.expect(has(u8, many.written(), edge) != null);
    var foot: [32]u8 = undefined;
    const base = try std.fmt.bufPrint(&foot, "\x1b[{d};{d}H╰─", .{ rect.y + rect.h, rect.x + 1 });
    try std.testing.expect(has(u8, many.written(), base) != null);
    // a box of a fixed height scrolls: the last lines are shown, the first are not
    try std.testing.expect(has(u8, many.written(), "line 39") != null);
    try std.testing.expect(has(u8, many.written(), "line 0 ") == null);
}

/// Row `y` of `frame_bytes` on a terminal `cols` wide, from cell `from` on.
fn rowFrom(frame_bytes: []const u8, cols: u16, y: usize, from: usize, buf: []u8) ![]const u8 {
    const row = try screenRow(frame_bytes, cols, y, buf);
    var it = std.unicode.Utf8View.initUnchecked(row).iterator();
    for (0..from) |_| _ = it.nextCodepointSlice() orelse return "";
    return row[it.i..];
}

/// Fails when any cell from `from` on differs between two frames of `rows` rows.
fn expectSameFrom(a: []const u8, b: []const u8, cols: u16, rows: usize, from: usize) !void {
    for (0..rows) |y| {
        var buf_a: [1024]u8 = undefined;
        var buf_b: [1024]u8 = undefined;
        try std.testing.expectEqualStrings(try rowFrom(a, cols, y, from, &buf_a), try rowFrom(b, cols, y, from, &buf_b));
    }
}

test "a check's words prompt leaves the orchestrator's cells as they were, and the gate box stays left of them" {
    const gpa = std.testing.allocator;
    var prompt: menu.Prompt = .{ .what = .words };
    const item = "try:825#3";
    @memcpy(prompt.target[0..item.len], item);
    prompt.target_len = item.len;
    for ("it never answers") |byte| _ = prompt.press(&.{byte});
    var shut: std.Io.Writer.Allocating = .init(gpa);
    defer shut.deinit();
    var app = try wordsFrame(gpa, feed.try_sample, prompt, &shut);
    defer app.board.?.deinit();
    app.view_h = 28;
    app.prompt = null;
    shut.clearRetainingCapacity();
    try frame(&app, &shut.writer, .all);
    var open: std.Io.Writer.Allocating = .init(gpa);
    defer open.deinit();
    app.prompt = prompt;
    try frame(&app, &open.writer, .all);
    try std.testing.expect(std.mem.indexOf(u8, open.written(), "✗ What went wrong?") != null);
    const left = app.term_w - app.view_w;
    try expectSameFrom(shut.written(), open.written(), app.term_w, app.view_h, left);
    try std.testing.expect(app.wordsRect().x + app.wordsRect().w <= left);

    app.prompt = null;
    app.home.?.detail = 825;
    app.home.?.gate = true;
    var gate: std.Io.Writer.Allocating = .init(gpa);
    defer gate.deinit();
    try frame(&app, &gate.writer, .all);
    try expectSameFrom(shut.written(), gate.written(), app.term_w, app.view_h, left);
    const rect = modal_ctl.modalRect(&app).?;
    try std.testing.expect(rect.x + rect.w <= left);
}

test "too narrow for Plan, the orchestrator and a column, the words prompt takes Plan's place and leaves the orchestrator's cells" {
    const gpa = std.testing.allocator;
    var board = try tickets.Board.parse(gpa, grid_board);
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(gpa);
    app.term_w = 112;
    app.view_w = 60;
    app.view_h = 28;
    app.home = .{ .focus = .plan };
    app.side_folded = false;
    try std.testing.expect(app.sided() and app.columnTakesPlan());
    var shut: std.Io.Writer.Allocating = .init(gpa);
    defer shut.deinit();
    try frame(&app, &shut.writer, .all);
    var first: [1024]u8 = undefined;
    var plan_rows: usize = 0;
    for (0..app.view_h) |y| plan_rows += @intFromBool(std.mem.indexOf(u8, try screenRow(shut.written(), app.term_w, y, &first), "Making") != null);
    try std.testing.expect(plan_rows > 0);

    var prompt: menu.Prompt = .{ .what = .words };
    const item = "try:825#3";
    @memcpy(prompt.target[0..item.len], item);
    prompt.target_len = item.len;
    app.prompt = prompt;
    var open: std.Io.Writer.Allocating = .init(gpa);
    defer open.deinit();
    try frame(&app, &open.writer, .all);
    try std.testing.expect(std.mem.indexOf(u8, open.written(), " esc cancel ") != null);
    const left = app.term_w - app.view_w;
    try expectSameFrom(shut.written(), open.written(), app.term_w, app.view_h, left);
    for (0..app.view_h) |y| {
        var buf: [1024]u8 = undefined;
        const row = try screenRow(open.written(), app.term_w, y, &buf);
        try std.testing.expect(std.mem.indexOf(u8, row, "Making") == null);
    }
}

/// An epic with seven children, three done, one doing and three todo, its goal's own count wrong
/// so that a count read from the children shows; the epic itself doing, and one more in the backlog.
const epic_board =
    \\{"tickets":[
    \\{"id":326,"repo":"arena","kind":"epic","status":"doing","title":"The board, redesigned"},
    \\{"id":11,"repo":"arena","title":"done a","status":"done","stage":"landed","epic_id":326,"closed_at":"2026-11-24T00:00:00Z"},
    \\{"id":12,"repo":"arena","title":"done b","status":"done","stage":"landed","epic_id":326,"closed_at":"2026-11-24T00:00:00Z"},
    \\{"id":13,"repo":"arena","title":"done c","status":"done","stage":"landed","epic_id":326,"closed_at":"2026-11-24T00:00:00Z"},
    \\{"id":14,"repo":"arena","title":"building one","status":"doing","epic_id":326,"claimed_by":"%3"},
    \\{"id":15,"repo":"arena","title":"todo a","status":"todo","epic_id":326},
    \\{"id":16,"repo":"arena","title":"todo b","status":"todo","epic_id":326},
    \\{"id":17,"repo":"arena","title":"todo c","status":"todo","epic_id":326}],
    \\"backlog":[{"id":500,"repo":"arena","kind":"epic","status":"backlog","title":"Later goal"}],
    \\"plan":{"goals":[{"epic":326,"title":"The board, redesigned","landed":0,"total":99,"steps":[]}]}}
;

fn epicApp(roles: bool, view_h: u16, width: u16) !App {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.term_w = width;
    app.view_w = width;
    app.view_h = view_h;
    if (roles) app.roles = bench.roles();
    app.board = try tickets.Board.parse(std.testing.allocator, epic_board);
    app.home = .{};
    app.side_folded = true;
    return app;
}

test "G on a sent-back item draws the give box for its ticket while the plan's pick is the item's row" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":12,"repo":"arena","title":"Free after a send-back","status":"todo","stage":"failed"}],
        \\"needs_you":[{"id":"sendback:12","kind":"sendback","ticket":12,"repo":"arena","text":"✗ #12 arena  sent back, free: red",
        \\ "actions":[{"key":"G","label":"give","argv":null,"needs":"pick"},{"key":"⏎","label":"start","argv":null,"needs":"surface"}]}],
        \\"plan":{}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.view_h = 31;
    app.roles = bench.roles();
    app.home = inNeeds();
    app.home.?.giving = 0;
    app.home.?.giving_ticket = 12;
    app.side_folded = true;
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    app.home.?.plan_pick = for (0..sheet.picks) |i| {
        if (sheet.picked(i).?.kind == .need) break i;
    } else return error.NoNeedRow;
    try std.testing.expect(plan_ctl.pickedCard(&app) == null);
    var buf: [65536]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "give #12 to") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "no Claude is running") != null);
}

test "babylon's refusal, said while the plan is shown, is on screen" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":760,"repo":"arena","status":"doing","title":"Visual redesign"}],
        \\"plan":{"now":[{"ticket":760,"repo":"arena","title":"Visual redesign","state":"building","since":"2026-11-24T04:38:21Z"}],
        \\"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 80;
    app.view_w = 80;
    app.view_h = 23;
    app.roles = bench.roles();
    app.home = .{ .alone = false, .focus = .plan };
    app.side_folded = true;
    try std.testing.expect(plan_ctl.planShown(&app));
    app.report_said = try std.testing.allocator.dupe(u8, "babylon: repo arena is held");
    defer std.testing.allocator.free(app.report_said.?);
    var buf: [65536]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try frame(&app, &out, .all);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "babylon: repo arena is held") != null);
}

test "the main menu in two columns shows every item on a 24-row view" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 100;
    app.view_w = 100;
    app.view_h = 24;
    app.roles = bench.roles();
    app.menu = .{ .items = &menu.main };
    var buf: [65536]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try menuBox(&app, &out, app.menu.?);
    const drawn = out.buffered();
    for (menu.main) |item| try std.testing.expect(std.mem.indexOf(u8, drawn, item.label) != null);
}

test "the main menu keeps to the view: two columns from 58 cells, one under that" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    defer app.grab.deinit(std.testing.allocator);
    const open: menu.Menu = .{ .items = &menu.main };
    for ([_]u16{ 40, 57, 58, 60, 100 }) |view_w| {
        app.term_w = 100;
        app.view_w = view_w;
        const laid = app.menuFit(open);
        try std.testing.expectEqual(@as(u16, if (view_w >= 58) 2 else 1), laid.columns());
        try std.testing.expect(laid.boxWidth() <= view_w);
    }
}

test "a card's popup in Workbench's look: a window with its ✕, the title whole, the ask's options as buttons and the facts as chips" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 100;
    app.view_w = 100;
    app.view_h = 24;
    app.roles = bench.roles();
    const r = app.roles.?;
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":4,"repo":"tlon","title":"Which direction should the board take","status":"doing","priority":"high","model":"claude-opus-5-5","claimed_by":"%12","claimed_at":"2026-11-24T00:00:00Z",
        \\ "ask":{"id":9,"question":"Which one?","options":["Phosphor","Workbench"]}}
        \\],"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer app.board.?.deinit();
    app.home = .{ .detail = 4 };
    var buf: [65536]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    const drawn = out.buffered();
    const eq = std.testing.expectEqual;
    const rect = modal_ctl.modalRect(&app).?;

    // the title in the top border with its × at the right, the face below it the panel, a side border beside
    try eq(@as(u21, '◆'), (try bench.probe(drawn, rect.x + 3, rect.y)).cp);
    const close = try bench.probe(drawn, rect.x + rect.w - 4, rect.y);
    try eq(@as(u21, '×'), close.cp);
    try eq(r.panel, close.bg);
    try eq(r.panel, (try bench.probe(drawn, rect.x + 3, rect.y + 8)).bg);
    try eq(@as(u21, '│'), (try bench.probe(drawn, rect.x + rect.w - 2, rect.y + 3)).cp);

    // the whole title in bold, then the facts: the repo's chip in its hue, the high dot in red
    const title = try bench.probe(drawn, rect.x + 2, rect.y + 1);
    try eq(@as(u21, 'W'), title.cp);
    try std.testing.expect(title.bold);
    const repo = try bench.probe(drawn, rect.x + 2 + 1, rect.y + 2);
    try eq(@as(u21, 't'), repo.cp);
    try eq(r.repo[4], repo.fg);

    // the ask in violet, its options buttons: the first filled amber, the next raised
    var buttons: [48]App.ModalButton = undefined;
    var options: [2]App.ModalButton = undefined;
    var n: usize = 0;
    for (modal_ctl.modalButtons(&app, &buttons)) |b| if (b.action == .option and b.y < rect.y + rect.h - 1) {
        options[n] = b;
        n += 1;
    };
    try eq(@as(usize, 2), n);
    try eq(r.you, (try bench.probe(drawn, rect.x + 2, options[0].y - 1)).fg);
    try eq(r.accent, (try bench.probe(drawn, options[0].x, options[0].y)).bg);
    try eq(r.raised, (try bench.probe(drawn, options[1].x, options[1].y)).bg);
}

test "an interview's card in Workbench shows the focused question's options, lights the picked one, the recommended until another is picked, and counts the change" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 100;
    app.view_w = 100;
    app.view_h = 30;
    app.roles = bench.roles();
    const r = app.roles.?;
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":4,"repo":"tlon","title":"d","status":"doing","priority":"med","ask":{"id":9,"question":"Two things","options":[]}}],
        \\"needs_you":[{"id":"ask:9","kind":"ask","ticket":4,"repo":"tlon","text":"#4 tlon  asks: Two things\n1. A?\n2. B?",
        \\"question_list":[{"question":"A?","options":["x","y","z"],"recommend":1},{"question":"B?","options":["x","y","z"],"recommend":2}],
        \\"actions":[{"key":"y","label":"take every recommended","argv":["babylon","call","answer_ask","{}"]}]}],
        \\"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer app.board.?.deinit();
    app.home = .{ .detail = 4 };
    try modal_ctl.modalKey(&app, "3");
    var buf: [65536]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    const drawn = out.buffered();

    var buttons: [48]App.ModalButton = undefined;
    // only the question in focus is drawn: its three options, the picked one on its own ground
    var seen: usize = 0;
    var lit_bg: ?@TypeOf(r.accent) = null;
    var other_bg: ?@TypeOf(r.accent) = null;
    for (modal_ctl.modalButtons(&app, &buttons)) |b| {
        if (b.action != .answer) continue;
        seen += 1;
        try std.testing.expectEqual(@as(u8, 0), b.action.answer[0]);
        const bg = (try bench.probe(drawn, b.x, b.y)).bg;
        if (b.action.answer[1] == 3) lit_bg = bg else if (other_bg) |was| try std.testing.expect(std.meta.eql(was, bg)) else other_bg = bg;
    }
    try std.testing.expectEqual(@as(usize, 3), seen);
    try std.testing.expect(!std.meta.eql(lit_bg.?, other_bg.?));
    var head: App.CardHead = undefined;
    modal_ctl.modalHead(&app, app.cardById(4).?, 70, false, &head);
    var named = false;
    for (head.lines[0..head.n]) |line| named = named or std.mem.indexOf(u8, line, "1 changed from recommended") != null;
    try std.testing.expect(named);
}

const seven_questions =
    \\{"tickets":[{"id":4,"repo":"tlon","title":"d","status":"doing","priority":"med","ask":{"id":9,"question":"Seven things","options":[]}}],
    \\"needs_you":[{"id":"ask:9","kind":"ask","ticket":4,"repo":"tlon","text":"#4 tlon  asks: Seven things\n1. A",
    \\"question_list":[
    \\{"question":"arena has no docs/what-it-is.md, but it has docs/what-arena-is.md, from 2026-11-26 and partly superseded by meta-first.md. The plan's first step writes the what-it-is page with you, and the page is the one every later step is held to. Which way should it go?","options":["Rewrite docs/what-arena-is.md under the five headings, folding in what meta-first.md superseded and the tab list from this design; you read it as a check","Write a new docs/what-it-is.md, as the other repos have","Leave the page as it is"],"recommend":1,"risks":"the rewrite costs one read of yours; on no, the old page stays half superseded"},
    \\{"question":"Second?","options":["x","y"],"recommend":2},{"question":"Third?","options":["x","y"],"recommend":1},{"question":"Fourth?","options":["x","y"],"recommend":1},
    \\{"question":"Fifth?","options":["x","y"],"recommend":2},{"question":"Sixth?","options":["x","y"],"recommend":1},{"question":"Seventh?","options":["x","y"],"recommend":1}],
    \\"actions":[{"key":"y","label":"take every recommended","argv":["babylon","call","answer_ask","{}"]}]}],
    \\"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
;

test "a seven-question interview's card shows question 1 whole at 110 wide, its options whole and its risks under the picked one, and l shows question 2" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 110;
    app.view_w = 110;
    app.view_h = 40;
    app.roles = bench.roles();
    app.board = try tickets.Board.parse(std.testing.allocator, seven_questions);
    defer app.board.?.deinit();
    app.home = .{ .detail = 4 };
    const card = app.cardById(4).?;
    var head: App.CardHead = undefined;
    modal_ctl.modalHead(&app, card, 100, false, &head);
    var question: [512]u8 = undefined;
    var joined: Writer = .fixed(&question);
    var heading = false;
    var risks = false;
    var option_rows: usize = 0;
    for (head.lines[0..head.n], head.kinds[0..head.n]) |line, kind| {
        try std.testing.expect(std.mem.indexOf(u8, line, "\u{2026}") == null);
        heading = heading or std.mem.eql(u8, line, "question 1 of 7");
        risks = risks or std.mem.indexOf(u8, line, "risks: the rewrite costs one read of yours") != null;
        if (kind == .plain) try joined.print("{s} ", .{line});
        option_rows += @intFromBool(kind == .choice);
    }
    try std.testing.expect(heading);
    try std.testing.expect(risks);
    try std.testing.expect(std.mem.indexOf(u8, joined.buffered(), "Which way should it go?") != null);
    // the first option runs on over rows, the others are one row each
    try std.testing.expect(option_rows >= 4);

    try modal_ctl.modalKey(&app, "l");
    modal_ctl.modalHead(&app, card, 100, false, &head);
    var second = false;
    var first = false;
    for (head.lines[0..head.n]) |line| {
        second = second or std.mem.eql(u8, line, "question 2 of 7");
        first = first or std.mem.indexOf(u8, line, "Which way should it go?") != null;
    }
    try std.testing.expect(second);
    try std.testing.expect(!first);
}

test "the orchestrator's column in Workbench: Your move's three items are tiles led by their kind's chip, each with its buttons raised" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"orchestrator":{"on":true,"running":true},
        \\"needs_you":[
        \\{"id":"ask-52","kind":"ask","ticket":760,"repo":"arena","text":"Which visual direction should the board and Home take?",
        \\ "actions":[{"key":"1","label":"Phosphor"},{"key":"2","label":"Workbench"},{"key":"c","label":"in words","needs":"words"}]},
        \\{"id":"back-338","kind":"sent_back","ticket":338,"repo":"arena","text":"sent back, free: the review asked for the action row",
        \\ "actions":[{"key":"G","label":"give"},{"key":"⏎","label":"start"},{"key":"x","label":"close"}]},
        \\{"id":"prop-41","kind":"proposal","ticket":612,"repo":"tlon","text":"start #612 next: high, two days old",
        \\ "actions":[{"key":"⏎","label":"go"},{"key":"x","label":"no"}]}]}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 80;
    app.view_w = 80;
    app.view_h = 23;
    app.top_tab = .move;
    app.roles = bench.roles();
    const r = bench.roles();
    var f: feed.Feed = undefined;
    try std.testing.expect(app.feedOf(&f));
    var buf: [262144]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try sideEmpty(&app, &out);
    const frame_out = out.buffered();

    const head = try bench.probe(frame_out, 2, win_top.feed_y);
    try std.testing.expectEqual(@as(u21, '▲'), head.cp);
    try std.testing.expectEqual(r.you, head.fg);
    try std.testing.expectEqual(r.panel, head.bg);

    // each item's row: the pick on the first, its chip filled in its kind's colour
    const kinds = [_]theme.RGB{ r.you, r.failed, r.accent };
    var seen: usize = 0;
    for (0..f.count()) |i| {
        if (f.line(i).kind != .item) continue;
        const y = i + win_top.feed_y;
        const lit = seen == 0;
        const bg = if (lit) r.raised else r.tile;
        const lead = try bench.probe(frame_out, 2, y);
        try std.testing.expectEqual(@as(u21, if (lit) '▌' else ' '), lead.cp);
        try std.testing.expectEqual(bg, lead.bg);
        const chip_cell = try bench.probe(frame_out, 4, y);
        try std.testing.expectEqual(@as(u21, '▎'), chip_cell.cp);
        try std.testing.expectEqual(kinds[seen], chip_cell.fg);
        try std.testing.expectEqual(kinds[seen], chip_cell.bg);
        // its buttons on the row under: raised with the key in amber, a proposal's ⏎ the filled primary
        const button = try bench.probe(frame_out, 5, y + 1);
        try std.testing.expectEqual(if (seen == 2) r.accent else r.raised, button.bg);
        try std.testing.expectEqual(if (seen == 2) r.on_accent else r.accent, button.fg);
        seen += 1;
    }
    try std.testing.expectEqual(@as(usize, 3), seen);

    // the foot is a well
    const foot = try bench.probe(frame_out, 5, app.view_h - 1);
    try std.testing.expectEqual(r.well, foot.bg);
}

test "a title too long for its slot is cut at a word boundary and ends in …, and one that fits is whole" {
    var buf: [64]u8 = undefined;
    try std.testing.expectEqualStrings("only your move", clipMark(&buf, "only your move", 14));
    try std.testing.expectEqualStrings("only your…", clipMark(&buf, "only your move is shown", 13));
    try std.testing.expectEqualStrings("Portable:…", clipMark(&buf, "Portable: transportation", 19));
    try std.testing.expectEqualStrings("é…", clipMark(&buf, "éééé", 2));
}

fn wrapApp(board: *tickets.Board, view_h: u16) App {
    var app = homeApp(board);
    app.view_w = 200;
    app.term_w = 200;
    app.view_h = view_h;
    app.roles = bench.roles();
    app.home = .{ .alone = false, .focus = .plan };
    app.side_folded = true;
    return app;
}

const long_title = "The orchestrator's suggest tool: 1–6 suggestions it writes after each turn, carried in board.json, wrapped";

fn nextBoard(comptime extra_rows: usize) ![]const u8 {
    comptime var text: []const u8 = "{\"tickets\":[],\"plan\":{\"now\":[],\"next\":[";
    inline for (0..extra_rows + 1) |i| {
        text = text ++ (if (i == 0) "" else ",") ++ std.fmt.comptimePrint("{{\"ticket\":{d},\"repo\":\"arena\",\"title\":\"{s}\"}}", .{ i + 1, long_title });
    }
    return text ++ "],\"goals\":[],\"landed_today\":{\"count\":0,\"newest\":[]},\"not_planned\":{\"count\":0,\"follow_ups\":0,\"by_repo\":{}}}}";
}

/// The details of the block under the next row of `ticket`, and the kind of the row after them.
fn blockOf(sheet: *const sheets.Sheet, ticket: u32, out: [][]const u8) struct { n: usize, last: sheets.Kind } {
    var n: usize = 0;
    var at: usize = 0;
    while (at < sheet.n) : (at += 1) {
        if (sheet.rows[at].kind == .next and sheet.rows[at].ticket.? == ticket) break;
    }
    at += 1;
    while (at < sheet.n and sheet.rows[at].kind == .detail) : (at += 1) {
        out[n] = sheet.rows[at].text;
        n += 1;
    }
    return .{ .n = n, .last = if (at < sheet.n) sheet.rows[at].kind else .blank };
}

/// Drags the mouse over the recorded text that starts with `from`, to the end of the line it is on.
fn dragOver(app: *App, from: []const u8) !void {
    const g = &app.grab;
    var found: ?struct { x: u16, y: u16 } = null;
    for (g.rows.items) |r| {
        if (std.mem.startsWith(u8, g.bytes.items[r.at..][0..r.len], from)) found = .{ .x = r.x, .y = r.y };
    }
    const at = found.?;
    try std.testing.expect(!try mouse.grabMouse(app, .{ .code = 0, .x = at.x, .y = at.y, .release = false }));
    try std.testing.expect(try mouse.grabMouse(app, .{ .code = 32, .x = at.x + 1, .y = at.y, .release = false }));
    try std.testing.expect(try mouse.grabMouse(app, .{ .code = 32, .x = 900, .y = at.y, .release = false }));
    _ = try mouse.grabMouse(app, .{ .code = 0, .x = 900, .y = at.y, .release = true });
}

test "a selection is dropped when a redraw puts other text under it" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],
        \\"plan":{"now":[],"next":[
        \\{"ticket":1,"repo":"arena","title":"one thing","why":"why one","held":{"why":"cap"}},
        \\{"ticket":2,"repo":"arena","title":"two things","why":"why two","held":{"why":"cap"}}],
        \\"goals":[],"landed_today":{"count":0,"newest":[]},
        \\"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    defer app.out.deinit(std.testing.allocator);
    defer if (app.report_said) |said| std.testing.allocator.free(said);
    app.view_w = 100;
    app.term_w = 100;
    app.view_h = 31;
    app.roles = bench.roles();
    app.home = .{ .alone = false, .focus = .plan, .plan_pick = 1, .deep = true, .deep_kind = .line, .deep_item = tabs.lineItem(.goals, 0) };
    app.side_folded = true;
    var shot: Writer.Allocating = .init(std.testing.allocator);
    defer shot.deinit();
    try frame(&app, &shot.writer, .all);
    try dragOver(&app, "#2");
    try std.testing.expect(app.grab.sel != null);

    shot.clearRetainingCapacity();
    try frame(&app, &shot.writer, .all);
    try std.testing.expect(app.grab.sel != null);

    var swapped = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],
        \\"plan":{"now":[],"next":[
        \\{"ticket":2,"repo":"arena","title":"two things","why":"why two","held":{"why":"cap"}},
        \\{"ticket":1,"repo":"arena","title":"one thing","why":"why one","held":{"why":"cap"}}],
        \\"goals":[],"landed_today":{"count":0,"newest":[]},
        \\"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer swapped.deinit();
    app.board = swapped;
    shot.clearRetainingCapacity();
    try frame(&app, &shot.writer, .all);
    try std.testing.expect(app.grab.sel == null);
}

test "a peek row too long for its slot is cut at a whole character and ends in …" {
    var p: PeekRows = .{};
    var long: [250]u8 = undefined;
    @memset(&long, 'x');
    p.add(.head, "#1 {s}", .{long});
    var multi: [300]u8 = undefined;
    for (0..150) |i| @memcpy(multi[i * 2 ..][0..2], "é");
    p.add(.dim, "{s}", .{multi});
    p.add(.plain, "short", .{});
    for (p.rows[0..2]) |row| {
        try std.testing.expect(row.text.len <= 200);
        try std.testing.expect(std.mem.endsWith(u8, row.text, "…"));
        try std.testing.expect(std.unicode.utf8ValidateSlice(row.text));
    }
    try std.testing.expect(std.mem.startsWith(u8, p.rows[0].text, "#1 xxx"));
    try std.testing.expectEqualStrings("short", p.rows[2].text);
}

test "a ticket's peek names its branch" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"repo":"arena","title":"Board","kind":"ticket","status":"doing","priority":"high","labels":[],"claimed_by":null,"branch":"t1-board","blocked_by":[],"epic_id":null}],
        \\"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var app = wrapApp(&board, 40);
    var buf: [8192]u8 = undefined;
    var w: Writer = .fixed(&buf);
    try lookBox(&app, &w, .{ .ticket = 1 });
    try std.testing.expect(std.mem.indexOf(u8, w.buffered(), "⎇ t1-board") != null);
}

test "auto is in Plan's head alone, with its tools; the orchestrator's column, the rail and the feed lack it" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"needs_you":[
        \\{"id":"ask:3","kind":"ask","ticket":16,"repo":"arena","text":"#16 arena  asks: Blue?",
        \\ "actions":[{"key":"1","label":"Blue","argv":["babylon","answer","3","1"]}]}],
        \\"auto":{"on":true,"cap":6,"working":4,"idle":{"slots":2,"why":"next empty"},"tools":{"working":1,"cap":2}},
        \\"plan":{"now":[],"next":[]}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 140;
    app.view_w = 60;
    app.home = .{ .focus = .plan };
    var buf: [1 << 17]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try frame(&app, &out, .all);
    const drawn = out.buffered();
    const count = struct {
        fn of(hay: []const u8, needle: []const u8) usize {
            return std.mem.count(u8, hay, needle);
        }
    }.of;
    try std.testing.expectEqual(@as(usize, 1), count(drawn, "auto 4/6"));
    try std.testing.expectEqual(@as(usize, 1), count(drawn, "tools 1/2"));
    try std.testing.expectEqual(@as(usize, 0), count(drawn, "slots idle"));
    try std.testing.expectEqual(@as(usize, 0), count(drawn, "idle"));
    app.term_w = 80;
    app.view_w = 80;
    app.home = .{ .alone = false, .focus = .plan };
    app.side_folded = true;
    var head_out: Writer = .fixed(&buf);
    try planView(&app, &head_out, app.home.?);
    const at = planAutoSwitch(&app).?;
    const mark = try bench.probe(head_out.buffered(), at.x, 0);
    try std.testing.expectEqual(@as(u21, '◐'), mark.cp);
}

test "Plan's head always holds the machine chip once the load is read, in words and one width, and its hover names the gates driving it" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"needs_you":[],"auto":{"on":true,"cap":6,"working":1},
        \\"plan":{"now":[{"ticket":1,"repo":"arena","stage":"verifying"},{"ticket":2,"repo":"menard","stage":"reviewing"}],"next":[]}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 160;
    app.view_w = 160;
    app.home = .{ .alone = false, .focus = .plan };
    app.side_folded = true;
    var buf: [1 << 17]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "machine") == null);
    app.load = .{ .busy = 4, .cores = 20 };
    var calm: [1 << 17]u8 = undefined;
    out = .fixed(&calm);
    try planView(&app, &out, app.home.?);
    const calm_text = out.buffered();
    try std.testing.expect(std.mem.indexOf(u8, calm_text, "◔ machine ok  ") != null);
    var x: u16 = 0;
    while (x < 160 and planHeadHit(&app, x) != .machine) x += 1;
    try std.testing.expect(x < 160);
    app.load = .{ .busy = 46, .cores = 20 };
    out = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "◔ machine busy") != null);
    try std.testing.expectEqual(@as(?@TypeOf(planHeadHit(&app, x).?), .machine), planHeadHit(&app, x));
}

test "Plan's head drops the machine and restart chips under a project that is not this computer, and keeps the pieces after them where they were" {
    const json =
        \\{"tickets":[],"projects":[{"name":"Ficciones","computer":true,"repos":["arena"]},{"name":"Shop","repos":["babylon"]}],
        \\"needs_you":[{"id":"restart-pending","kind":"human","repo":"babylon","text":"↻ restart pending: holding new gates","status":true,"actions":[]}],
        \\"auto":{"on":true,"cap":6,"working":1},
        \\"plan":{"now":[],"next":[],"landed_today":{"count":0,"newest":[]}}}
    ;
    var board = try tickets.Board.parse(std.testing.allocator, json);
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 160;
    app.view_w = 160;
    app.side_folded = true;
    app.load = .{ .busy = 4, .cores = 20 };
    var buf: [1 << 17]u8 = undefined;
    // projects lead with the computer: 1 is Ficciones, 2 is Shop; 0 is all
    var menu_at: ?u16 = null;
    for ([_]struct { scope: usize, chips: bool }{ .{ .scope = 0, .chips = true }, .{ .scope = 1, .chips = true }, .{ .scope = 2, .chips = false } }) |case| {
        app.home = .{ .alone = false, .focus = .plan, .plan_repo = case.scope };
        var out: Writer = .fixed(&buf);
        try planView(&app, &out, app.home.?);
        const text = out.buffered();
        try std.testing.expectEqual(case.chips, std.mem.indexOf(u8, text, "↻ restarting") != null);
        try std.testing.expectEqual(case.chips, std.mem.indexOf(u8, text, "◔ machine ok") != null);
        try std.testing.expect(std.mem.indexOf(u8, text, "◐ auto 1/6") != null);
        var x: u16 = 0;
        var hit = false;
        var menu_x: ?u16 = null;
        while (x < 160) : (x += 1) {
            hit = hit or planHeadHit(&app, x) == .machine;
            if (menu_x == null and planHeadHit(&app, x) == .menu) menu_x = x;
        }
        try std.testing.expectEqual(case.chips, hit);
        // the pieces right of the machine's place hold their cells whichever scope
        if (menu_at == null) menu_at = menu_x;
        try std.testing.expect(menu_x != null);
        try std.testing.expectEqual(menu_at, menu_x);
    }
}

test "babylon refusing connections, Plan's head says babylon restarting and its board the last read, whatever the orchestrator was" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"needs_you":[],"orchestrator":{"on":false,"running":false},"plan":{"now":[],"next":[]}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 160;
    app.view_w = 160;
    app.home = .{ .alone = false, .focus = .plan };
    app.side_folded = true;
    var buf: [1 << 17]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "◆ orch off") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "babylon restarting") == null);
    app.babylon_down = true;
    out = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "◆ babylon restarting · last board") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "◆ orch off") == null);
    // down is not off: the column's "⏎ start it" hint and the o that starts it are not offered
    try std.testing.expect(app.orchestratorState() != .off);
    try std.testing.expect(std.mem.indexOf(u8, draw_mod.sideHead(&app, &buf, 80), "◌ orchestrator · babylon restarting · last board") != null);
    // one column, and the head short of room: the mark stays while the orchestrator's piece would not
    for ([_]u16{ 100, 70 }) |width| {
        app.term_w = width;
        app.view_w = width;
        app.babylon_down = false;
        out = .fixed(&buf);
        try planView(&app, &out, app.home.?);
        try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "babylon restarting") == null);
        app.babylon_down = true;
        out = .fixed(&buf);
        try planView(&app, &out, app.home.?);
        try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "babylon restarting") != null);
        // a click on the mark never lands on an auto switch the head did not draw
        if (planAutoSwitch(&app)) |at| {
            const mark = try bench.probe(out.buffered(), at.x, 0);
            try std.testing.expectEqual(@as(u21, '◐'), mark.cp);
        }
    }
}

test "paused, Plan's head says the pause in auto's place: what it waits on, then safe to stop" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"needs_you":[],"auto":{"on":false,"cap":6,"working":0},
        \\"pause":{"on":true,"safe":false,"left":["1 gate(s) running","#34 uncommitted"],"tickets":[34]},
        \\"plan":{"now":[],"next":[]}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 160;
    app.view_w = 40;
    app.home = .{ .alone = false, .focus = .plan };
    app.side_folded = true;
    var buf: [1 << 17]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "⏸ pausing: waits on 1 gate(s) running +1") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "◐ auto") == null);
    app.board.?.parsed.value.pause = .{ .on = true, .safe = true };
    out = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "⏸ paused: safe to stop") != null);
    const at = planAutoSwitch(&app).?;
    const mark = try bench.probe(out.buffered(), at.x, 0);
    try std.testing.expectEqual(@as(u21, '⏸'), mark.cp);
}

test "a card to try wears ▲ try it in the you colour, filled" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.term_w = 80;
    app.view_w = 80;
    app.view_h = 24;
    app.roles = bench.roles();
    const r = app.roles.?;
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":2,"repo":"menard","title":"old","status":"done","stage":"landed","closed_at":"2026-11-24T00:00:00Z"},
        \\{"id":7,"repo":"tlon","title":"Lights","status":"try","stage":"landed","checks":[{"n":1,"text":"it is told","result":null}]},
        \\{"id":8,"repo":"tlon","title":"Ask","status":"review","ask":{"id":1,"question":"q?"}}
        \\]}
    );
    defer app.board.?.deinit();
    const eq = std.testing.expectEqual;
    var buf: [64]u8 = undefined;
    const state = benchState(&app, &app.board.?.cards()[1], r, &buf).?;
    try std.testing.expectEqualStrings("▲ try it", state.label);
    try eq(r.you, state.lead);
    try eq(r.on_accent, state.words);
    try std.testing.expect(state.filled);
    const asks = benchState(&app, &app.board.?.cards()[2], r, &buf).?;
    try std.testing.expectEqualStrings("▲ asks you", asks.label);
    try std.testing.expect(!std.mem.eql(u8, state.label, asks.label));
}

test "a Your move row too long for its width ends at a whole word with …" {
    var b = try tickets.Board.parse(std.testing.allocator, feed.try_sample);
    defer b.deinit();
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.roles = @import("parts.zig").roles();
    var f: feed.Feed = undefined;
    feed.buildPicked(&f, &b, &.{}, &.{}, &.{}, true, 20, 80, 1795262400, 2);
    var buf: [2048]u8 = undefined;
    var out: Writer = .fixed(&buf);
    var pen: Pen = .{};
    try win_feed.feedRow(&app, &out, &pen, &f, 4, 20);
    const drawn = out.buffered();
    try std.testing.expect(std.mem.indexOf(u8, drawn, "gate…") != null);
    try std.testing.expect(std.mem.indexOf(u8, drawn, "review") == null);
}

test "a to-try tile is drawn: its chip, its age in the you colour at a week, the machine's line, a check's rows and the picked check's buttons, with no close untried" {
    var b = try tickets.Board.parse(std.testing.allocator, feed.try_sample);
    defer b.deinit();
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.roles = @import("parts.zig").roles();
    const r = app.roles.?;
    var f: feed.Feed = undefined;
    feed.buildPicked(&f, &b, &.{}, &.{}, &.{}, true, 56, 80, 1795262400, 2);
    var buf: [2048]u8 = undefined;
    var want: [64]u8 = undefined;
    const Rows = struct {
        fn at(app_: *const App, f_: *const feed.Feed, out_: []u8, row: usize) ![]const u8 {
            var out: Writer = .fixed(out_);
            var pen: Pen = .{};
            try win_feed.feedRow(app_, &out, &pen, f_, row, 56);
            return out.buffered();
        }
        fn has(drawn: []const u8, text: []const u8) bool {
            return std.mem.indexOf(u8, drawn, text) != null;
        }
    };

    const head = try Rows.at(&app, &f, &buf, 2);
    try std.testing.expect(Rows.has(head, "── to try 2 ─"));

    const title = try Rows.at(&app, &f, &buf, 3);
    try std.testing.expect(Rows.has(title, "try"));
    try std.testing.expect(Rows.has(title, "#825 tlon  house soak day"));
    try std.testing.expect(Rows.has(title, try sgr(&want, paintStyle(r.dim, r.tile, false))));
    try std.testing.expect(!Rows.has(title, try sgr(&want, paintStyle(r.you, r.tile, true))));

    const machine = try Rows.at(&app, &f, &buf, 4);
    try std.testing.expect(Rows.has(machine, "soak day ✓  gate ✓  review ✓"));
    try std.testing.expect(!Rows.has(machine, "close untried"));

    const first = try Rows.at(&app, &f, &buf, 5);
    try std.testing.expect(Rows.has(first, "1 remind me in two minutes"));
    const settled = try Rows.at(&app, &f, &buf, 7);
    try std.testing.expect(Rows.has(settled, "2 how much have I spent this week"));
    try std.testing.expect(Rows.has(settled, "✓"));
    try std.testing.expect(!Rows.has(first, "✓"));

    var at: usize = 0;
    while (f.line(at).kind != .try_buttons) at += 1;
    const buttons = try Rows.at(&app, &f, &buf, at);
    try std.testing.expect(Rows.has(buttons, "y"));
    try std.testing.expect(Rows.has(buttons, "✓"));
    try std.testing.expect(Rows.has(buttons, "✗"));

    var week: usize = 0;
    while (!(f.line(week).kind == .try_title and f.line(week).old)) week += 1;
    const old = try Rows.at(&app, &f, &buf, week);
    try std.testing.expect(Rows.has(old, try sgr(&want, paintStyle(r.you, r.tile, true))));
    try std.testing.expect(Rows.has(old, "11d"));
    const other = try Rows.at(&app, &f, &buf, week + 1);
    try std.testing.expect(!Rows.has(other, "close untried"));
}

/// The `y`th row of `frame` drawn on a terminal `cols` wide, without its trailing spaces.
fn screenRow(frame_bytes: []const u8, cols: u16, y: usize, buf: []u8) ![]const u8 {
    const gpa = std.testing.allocator;
    var term: vt.Terminal = try .init(std.testing.io, gpa, .{ .cols = cols, .rows = 30, .max_scrollback_bytes = 0 });
    defer term.deinit(gpa);
    var stream = term.vtStream();
    defer stream.deinit();
    stream.nextSlice(frame_bytes);
    const text = try term.plainString(gpa);
    defer gpa.free(text);
    var lines = std.mem.splitScalar(u8, text, '\n');
    var at: usize = 0;
    while (lines.next()) |line| : (at += 1) {
        if (at != y) continue;
        const trimmed = std.mem.trimEnd(u8, line, " ");
        @memcpy(buf[0..trimmed.len], trimmed);
        return buf[0..trimmed.len];
    }
    return buf[0..0];
}

fn footApp(board: *tickets.Board, term_w: u16, s: *Session) App {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.board = board.*;
    app.term_w = term_w;
    app.view_w = term_w;
    app.view_h = 24;
    app.current = s.id;
    return app;
}

test "the foot row has home, the session with a dot and number per window, go to and the menu at 220 cells, and the dots alone at 110" {
    var board = try tickets.Board.parse(std.testing.allocator, "{\"tickets\":[]}");
    defer board.deinit();
    var s: Session = .{ .id = 2, .name = @constCast("arena") };
    var a: Window = .{ .id = 1, .name = @constCast("a") };
    var b: Window = .{ .id = 2, .name = @constCast("b"), .claude = .done, .since = 1 };
    var c: Window = .{ .id = 3, .name = @constCast("c") };
    var wins = [_]*Window{ &a, &b, &c };
    s.wins = .fromOwnedSlice(&wins);
    var sessions = [_]*Session{&s};
    var buf: [65536]u8 = undefined;
    var row: [512]u8 = undefined;

    var wide = footApp(&board, 220, &s);
    wide.sessions = .fromOwnedSlice(&sessions);
    var out: Writer = .fixed(&buf);
    try dots(&wide, &out, &s);
    const long = try screenRow(out.buffered(), 220, 24, &row);
    try std.testing.expect(std.mem.startsWith(u8, long, " ◆ plan b"));
    try std.testing.expect(std.mem.indexOf(u8, long, "arena         ● 1 ◉ 2 ○ 3") != null);
    try std.testing.expect(std.mem.indexOf(u8, long, "│  s go to  ≡") != null);
    try std.testing.expect(std.mem.endsWith(u8, long, "⌃space menu"));

    var half = footApp(&board, 110, &s);
    half.sessions = .fromOwnedSlice(&sessions);
    out = .fixed(&buf);
    try dots(&half, &out, &s);
    const short = try screenRow(out.buffered(), 110, 24, &row);
    try std.testing.expect(std.mem.startsWith(u8, short, " ◆ plan b"));
    try std.testing.expect(std.mem.indexOf(u8, short, "arena    ●◉○ │ s go to  ≡") != null);
    try std.testing.expect(std.mem.indexOf(u8, short, "INSERT") == null);
}

test "Plan and a pane view start at column 0 at 220 and 110 cells" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"now":[],"next":[],"goals":[],
        \\"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var s: Session = .{ .id = 2, .name = @constCast("arena") };
    var a: Window = .{ .id = 1, .name = @constCast("a") };
    var wins = [_]*Window{&a};
    s.wins = .fromOwnedSlice(&wins);
    var sessions = [_]*Session{&s};
    var buf: [262144]u8 = undefined;
    var row: [4096]u8 = undefined;
    for ([_]u16{ 220, 110 }) |cols| {
        var app = homeApp(&board);
        defer app.grab.deinit(std.testing.allocator);
        app.term_w = cols;
        app.view_w = cols;
        app.sessions = .fromOwnedSlice(&sessions);
        app.roles = bench.roles();
        app.current = s.id;
        app.home = .{ .alone = false, .focus = .plan };
        app.side_folded = true;
        var out: Writer = .fixed(&buf);
        try planView(&app, &out, app.home.?);
        const head = try screenRow(out.buffered(), cols, 0, &row);
        try std.testing.expect(std.mem.startsWith(u8, head, " ◆ babylon"));
        const underline = try screenRow(out.buffered(), cols, 1, &row);
        try std.testing.expect(std.mem.startsWith(u8, underline, "──"));

        app.home = null;
        out = .fixed(&buf);
        _ = try strip(&app, &out, &s, 0, .all);
        const pane = try screenRow(out.buffered(), cols, 0, &row);
        try std.testing.expect(std.mem.startsWith(u8, pane, "╭─"));
    }
}

test "the empty switcher lists Claudes by urgency, then sessions in tmux's order, then + new session" {
    var board = try tickets.Board.parse(std.testing.allocator, "{\"tickets\":[]}");
    defer board.deinit();
    var first: Session = .{ .id = 2, .name = @constCast("alpha") };
    var second: Session = .{ .id = 3, .name = @constCast("beta") };
    var work: Window = .{ .id = 1, .name = @constCast("work-w"), .claude = .working, .since = 1 };
    var wait: Window = .{ .id = 2, .name = @constCast("wait-w"), .claude = .waiting, .since = 1 };
    var done: Window = .{ .id = 3, .name = @constCast("done-w"), .claude = .done, .since = 1 };
    var wa = [_]*Window{ &work, &wait };
    var wb = [_]*Window{&done};
    first.wins = .fromOwnedSlice(&wa);
    second.wins = .fromOwnedSlice(&wb);
    var sessions = [_]*Session{ &first, &second };
    var app = footApp(&board, 80, &first);
    app.sessions = .fromOwnedSlice(&sessions);
    app.prompt = .{ .what = .jump };
    var buf: [65536]u8 = undefined;
    var out: Writer = .fixed(&buf);
    _ = try promptBox(&app, &out, &app.prompt.?);
    const drawn = out.buffered();
    var row: [512]u8 = undefined;
    const expected = [_][]const u8{ "wait-w", "done-w", "work-w", "alpha", "beta", "+ new session" };
    var from: usize = 0;
    for (expected) |want| {
        var found = false;
        for (from..24) |y| {
            const text = try screenRow(drawn, 80, y, &row);
            if (std.mem.indexOf(u8, text, want) == null) continue;
            from = y + 1;
            found = true;
            break;
        }
        try std.testing.expect(found);
    }
}

test "a Claude's hover card lists each subagent and its shell under its state line" {
    var win: Window = .{ .id = 1, .name = @constCast("w"), .claude = .working, .info = @constCast("\t\t\t\t\tmix ecto.migrate\tlint run\x1fcheck deps") };
    var s: Session = .{ .id = 1, .name = @constCast("s") };
    var wins = [_]*Window{&win};
    s.wins = .fromOwnedSlice(&wins);
    var sessions = [_]*Session{&s};
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.term_w = 100;
    app.view_w = 100;
    app.view_h = 30;
    app.sessions = .fromOwnedSlice(&sessions);
    var buf: [65536]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try lookBox(&app, &out, .{ .window = 1 });
    const drawn = out.buffered();
    const state = std.mem.indexOf(u8, drawn, "working") orelse return error.NoState;
    const first = std.mem.indexOf(u8, drawn, "◔ lint run") orelse return error.NoSub;
    const second = std.mem.indexOf(u8, drawn, "◔ check deps") orelse return error.NoSub;
    const shell = std.mem.indexOf(u8, drawn, "◔ mix ecto.migrate") orelse return error.NoShell;
    try std.testing.expect(state < first and first < second and second < shell);
    try std.testing.expect(std.mem.indexOf(u8, drawn, "2 agents") == null);
}

test "Making's needs-you list with more items than it has rows scrolls to the picked one" {
    var buf: [8192]u8 = undefined;
    var json: Writer = .fixed(&buf);
    try json.writeAll("{\"tickets\":[],\"needs_you\":[");
    for (0..40) |i| try json.print("{s}{{\"id\":\"ask:{d}\",\"kind\":\"ask\",\"ticket\":{d},\"repo\":\"arena\",\"text\":\"item {d}\",\"actions\":[]}}", .{ if (i > 0) "," else "", i, 100 + i, i });
    try json.writeAll("],\"plan\":{\"now\":[],\"next\":[],\"goals\":[],\"landed_today\":{\"count\":0,\"newest\":[]},\"not_planned\":{\"count\":0,\"follow_ups\":0,\"by_repo\":{}}}}");
    var board = try tickets.Board.parse(std.testing.allocator, json.buffered());
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 80;
    app.view_w = 80;
    app.view_h = 38;
    app.roles = bench.roles();
    app.home = inNeeds();
    app.home.?.plan_pick = 39;
    var screen: [262144]u8 = undefined;
    var out: Writer = .fixed(&screen);
    try planView(&app, &out, app.home.?);
    const drawn = out.buffered();
    try std.testing.expect(std.mem.indexOf(u8, drawn, "item 39") != null);
    try std.testing.expect(std.mem.indexOf(u8, drawn, "item 30") != null);
    try std.testing.expect(std.mem.indexOf(u8, drawn, "item 0") == null);
}

test "a Your move item ends its row in its first action's key, ticket or none, picked or not, and an open one does not and wears ▸" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"needs_you":[
        \\{"id":"push:arena:abc:0","kind":"push","ticket":null,"repo":"arena","text":"▲ arena: 3 unpushed",
        \\ "actions":[{"key":"⏎","label":"push","argv":["babylon","push","arena"]},{"key":"l","label":"look"}]},
        \\{"id":"push:1","kind":"push","ticket":7,"repo":"arena","text":"3 commits to push","since":"2026-11-21T10:00:00Z",
        \\ "actions":[{"key":"⏎","label":"push","argv":["babylon","push","arena"]},{"key":"l","label":"look"}]}],
        \\"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 80;
    app.view_w = 80;
    app.view_h = 40;
    app.roles = bench.roles();
    app.home = inNeeds();
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    const first = sheet.span(.rail).start;
    var buf: [65536]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try win_move.paint(&app, &out, bench.roles(), &sheet, first, 0, 0, 60, false);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "⏎ push") != null);
    var picked_out: Writer = .fixed(&buf);
    try win_move.paint(&app, &picked_out, bench.roles(), &sheet, first + 1, 0, 0, 60, true);
    try std.testing.expect(std.mem.indexOf(u8, picked_out.buffered(), "⏎ push") != null);

    app.home.?.detail = 7;
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    var open_out: Writer = .fixed(&buf);
    try win_move.paint(&app, &open_out, bench.roles(), &sheet, first + 1, 0, 0, 60, true);
    try std.testing.expect(std.mem.indexOf(u8, open_out.buffered(), "⏎") == null);
    try std.testing.expect(std.mem.indexOf(u8, open_out.buffered(), "▸") != null);
}

test "with a Needs you item's card open, its line shows that item marked ▸ and counts the rest, and the card has its check's y and no close untried" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1105,"repo":"arena","title":"Your move says its key","status":"try","stage":"landed",
        \\"checks":[{"n":1,"text":"it folds back","result":null},{"n":2,"text":"the pick stays","result":null}]}],
        \\"needs_you":[
        \\{"id":"try:1105","kind":"try","ticket":1105,"repo":"arena","text":"#1105 arena  to try","machine":"gate ✓",
        \\ "steps":[{"n":1,"text":"it folds back","result":null,"actions":[{"key":"y","label":"✓"},{"key":"n","label":"✗"}]},
        \\  {"n":2,"text":"the pick stays","result":null,"actions":[{"key":"y","label":"✓"},{"key":"n","label":"✗"}]}],
        \\ "actions":[{"key":"x","label":"close untried","argv":["babylon","tried","1105","skip"]}]},
        \\{"id":"push:arena:abc:0","kind":"push","ticket":null,"repo":"arena","text":"▲ arena: 2 unpushed",
        \\ "actions":[{"key":"⏎","label":"push","argv":["babylon","push","arena"]}]}],
        \\"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.view_w = 48;
    app.view_h = 30;
    app.roles = bench.roles();
    app.home = inNeeds();
    app.home.?.detail = 1105;
    var buf: [1 << 18]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    var line: [1024]u8 = undefined;

    var marked = false;
    for (0..app.view_h) |y| {
        const row = try screenRow(out.buffered(), app.term_w, y, &line);
        marked = marked or std.mem.indexOf(u8, row, "▸▲ #1105") != null;
    }
    try std.testing.expect(marked);
    var y_seen = false;
    for (0..app.view_h) |y| {
        const row = try screenRow(out.buffered(), app.term_w, y, &line);
        try std.testing.expect(std.mem.indexOf(u8, row, "close untried") == null);
        y_seen = y_seen or std.mem.indexOf(u8, row, "y ✓ it works") != null;
    }
    try std.testing.expect(y_seen);
}

test "an open card is drawn over Making: every cell outside it is as it was" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":3000,"repo":"arena","title":"Lights","kind":"ticket","status":"todo","priority":"med","blocked_by":[2995,2996]},
        \\{"id":2995,"repo":"arena","title":"First","kind":"ticket","status":"todo","priority":"med","blocked_by":[]},
        \\{"id":2996,"repo":"arena","title":"Second","kind":"ticket","status":"todo","priority":"med","blocked_by":[]}],
        \\"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":3,"follow_ups":0,"by_repo":{"arena":3}}}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 220;
    app.view_w = 120;
    app.view_h = 30;
    app.roles = bench.roles();
    app.home = .{ .focus = .plan };
    var shut_buf: [1 << 18]u8 = undefined;
    var shut: Writer = .fixed(&shut_buf);
    try planView(&app, &shut, app.home.?);
    const room = app.boardW();

    app.home = .{ .focus = .plan, .detail = 3000 };
    try std.testing.expectEqual(room, app.boardW());
    const rect = app.columnRect().?;
    var open_buf: [1 << 18]u8 = undefined;
    var open: Writer = .fixed(&open_buf);
    try planView(&app, &open, app.home.?);

    var a_line: [1024]u8 = undefined;
    var b_line: [1024]u8 = undefined;
    for (0..app.view_h) |y| {
        const a = try screenRow(shut.buffered(), app.term_w, y, &a_line);
        const b = try screenRow(open.buffered(), app.term_w, y, &b_line);
        // the card's shadow is the row under it
        if (y < rect.y or y > rect.y + rect.h) {
            try std.testing.expectEqualStrings(a, b);
            continue;
        }
        try std.testing.expectEqualStrings(a[0..cellOffset(a, rect.x)], b[0..cellOffset(b, rect.x)]);
        // past the card and its shadow's column to the row's end
        const edge = rect.x + rect.w + 1;
        try std.testing.expectEqualStrings(a[cellOffset(a, edge)..], b[cellOffset(b, edge)..]);
    }
}

/// The byte offset in `row` of its `cell`th character, or its end.
fn cellOffset(row: []const u8, cell: usize) usize {
    var at: usize = 0;
    var n: usize = 0;
    while (at < row.len and n < cell) : (n += 1) at += std.unicode.utf8ByteSequenceLength(row[at]) catch 1;
    return @min(at, row.len);
}

/// What `babylon detail` prints of #3000, one blocker landed (#2999) and two open.
const blocked_detail = "#3000 Lights\narena · todo · med\nblocked by #2999, blocked by #2995, blocked by #2996, in epic #2991\nwaits on #2995, #2996\n\nIts words.\n";

test "a card names what blocks it once, the open blockers only, in the card and in the pane" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":3000,"repo":"arena","title":"Lights","kind":"ticket","status":"todo","priority":"med","blocked_by":[2995,2996]}],
        \\"plan":{"now":[],"next":[{"ticket":3000,"repo":"arena","title":"Lights","why":"","waits_on":[{"ticket":2995},{"ticket":2996}]}],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    defer app.side.deinit(std.testing.allocator);
    defer app.detail.deinit(std.testing.allocator);
    app.term_w = 120;
    app.view_w = 120;
    app.view_h = 30;
    app.roles = bench.roles();
    const text = @import("text.zig");
    try text.appendClean(&app.side, std.testing.allocator, blocked_detail);
    try text.dropBlockers(std.testing.allocator, &app.side);
    app.side_of = 3000;
    var clean: std.ArrayList(u8) = .empty;
    defer clean.deinit(std.testing.allocator);
    try text.appendClean(&clean, std.testing.allocator, blocked_detail);
    try text.dropBlockers(std.testing.allocator, &clean);
    try text.appendTicket(&app.detail, std.testing.allocator, clean.items, false);

    var buf: [1 << 18]u8 = undefined;
    var out: Writer = .fixed(&buf);
    app.home = .{ .focus = .plan };
    try planView(&app, &out, app.home.?);
    var grid = try bench.Grid.init(out.buffered());
    const whole: sheets.Rect = .{ .x = 0, .y = 0, .w = app.term_w, .h = app.view_h };
    try std.testing.expect(rowWith(&grid, whole, "#2995 #2996") != null);
    try std.testing.expect(rowWith(&grid, whole, "#2999") == null);
    try std.testing.expect(rowWith(&grid, whole, "blocked by") == null);
    try std.testing.expect(rowWith(&grid, whole, "#2995, #2996") == null);

    out = .fixed(&buf);
    app.home = .{ .focus = .plan, .detail = 3000 };
    try planView(&app, &out, app.home.?);
    grid = try bench.Grid.init(out.buffered());
    const rect = app.columnRect().?;
    const card: sheets.Rect = .{ .x = rect.x, .y = rect.y, .w = rect.w, .h = rect.h };
    const first = rowWith(&grid, card, "#2995 #2996").?;
    var again: usize = 0;
    for (first + 1..card.y + card.h) |y| {
        if (grid.find(y, card.x, card.x + card.w, "#2995") != null) again += 1;
    }
    try std.testing.expectEqual(@as(usize, 0), again);
    try std.testing.expect(rowWith(&grid, card, "#2999") == null);
    try std.testing.expect(rowWith(&grid, card, "blocked by") == null);
    try std.testing.expect(rowWith(&grid, card, "waits on #2995, #2996") == null);
}

test "an open card of an install held on a gate names the gate and its log path" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":7,"repo":"babylon","title":"Lights","kind":"ticket","status":"done","priority":"med","blocked_by":[],"phase":"install_queue",
        \\"phase_detail":{"gates":1,"waits_on":[{"repo":"menard","kind":"main","started_at":"2026-12-05T18:02:00Z","cap_s":1200,"log":"/runs/menard-main.log"}]}}],
        \\"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 140;
    app.view_w = 140;
    app.view_h = 30;
    app.roles = bench.roles();
    var buf: [1 << 18]u8 = undefined;
    var out: Writer = .fixed(&buf);
    app.home = .{ .focus = .plan, .detail = 7 };
    try planView(&app, &out, app.home.?);
    const grid = try bench.Grid.init(out.buffered());
    const rect = app.columnRect().?;
    const card: sheets.Rect = .{ .x = rect.x, .y = rect.y, .w = rect.w, .h = rect.h };
    try std.testing.expect(rowWith(&grid, card, "waits on menard's main gate") != null);
    try std.testing.expect(rowWith(&grid, card, "/runs/menard-main.log") != null);
}

test "beside an open card the frame keeps the width it has with none: the card is drawn over it" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":7,"repo":"arena","title":"Lights","kind":"ticket","status":"todo","priority":"med","blocked_by":[]}],
        \\"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":1,"follow_ups":0,"by_repo":{"arena":1}}}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.view_w = 48;
    app.view_h = 30;
    app.roles = bench.roles();
    app.home = .{ .focus = .plan, .detail = 7 };
    var buf: [1 << 18]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    const slot = plan_ctl.planSlot(&app, .rail);
    try std.testing.expect(slot.w >= 60);
    var line: [1024]u8 = undefined;

    const top = try screenRow(out.buffered(), app.term_w, slot.y, &line);
    try std.testing.expect(std.mem.indexOf(u8, top, "Want") != null);
    try std.testing.expect(std.mem.indexOf(u8, top[0..@min(top.len, slot.x + slot.w)], "┬") == null);
    var named = false;
    for (slot.y + 1..slot.y + slot.h) |y| {
        const row = try screenRow(out.buffered(), app.term_w, y, &line);
        named = named or std.mem.indexOf(u8, row, "everything") != null;
    }
    try std.testing.expect(named);
}

pub const grid_board =
    \\{"tickets":[
    \\{"id":701,"repo":"arena","status":"doing","stage":"landed","title":"A step that is building right now and long, with more words to push it past the edge of any window"},
    \\{"id":702,"repo":"babylon","status":"doing","title":"B"},
    \\{"id":703,"repo":"menard","status":"todo","title":"C"},
    \\{"id":410,"repo":"arena","kind":"epic","status":"doing","title":"menard goal"}],
    \\"plan":{"driving":410,"now":[
    \\{"ticket":701,"repo":"arena","title":"A step that is building right now and long, with more words to push it past the edge of any window","state":"building","since":"2026-11-23T07:04:00Z"},
    \\{"ticket":702,"repo":"babylon","title":"B","state":"landing","stage":"verifying","since":"2026-11-22T04:04:00Z"}],
    \\"next":[{"ticket":703,"repo":"menard","title":"C","why":"","waits_on":[]}],
    \\"goals":[
    \\{"epic":410,"title":"menard goal","total":12,"landed":5,"steps":[{"ticket":701,"state":"building"},{"ticket":702,"state":"building"},{"ticket":703,"state":"building"}]},
    \\{"epic":9,"title":"A second goal with a very long title that must be cut","total":15,"landed":14,"steps":[{"ticket":703,"state":"next"},{"ticket":702,"state":"to_try"}]}],
    \\"landed_today":{"count":1,"newest":[701]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
;

/// Plan drawn on a `width` by 38 screen from `grid_board`, read back as a grid of cells.
fn planGrid(board: *tickets.Board, width: u16) !Shot {
    return planGridOn(board, width, .making);
}

pub const Shot = struct { app: App, grid: bench.Grid };

pub fn planGridOn(board: *tickets.Board, width: u16, tab: tabs.Tab) !Shot {
    return planGridPicked(board, width, tab, 0);
}

/// `planGridOn` with the plan narrowed to project `scope` from 1, or to all with 0.
pub fn planGridPicked(board: *tickets.Board, width: u16, tab: tabs.Tab, scope: usize) !Shot {
    return planGridHome(board, width, .{ .alone = false, .focus = .plan, .tab = tab, .plan_repo = scope });
}

/// Making's plan gone into `needs you`, the pick on its first item.
pub fn inNeeds() model.HomeView {
    return .{ .alone = false, .focus = .plan, .tab = .making, .deep = true, .deep_kind = .line, .deep_item = tabs.lineItem(.where, making_mod.where_needs) };
}

/// `planGridOn` with the plan gone into line `line` of `panel` of the tab.
fn planGridInto(board: *tickets.Board, width: u16, tab: tabs.Tab, panel: making_mod.Panel, line: usize) !Shot {
    return planGridHome(board, width, .{ .alone = false, .focus = .plan, .tab = tab, .deep = true, .deep_kind = .line, .deep_item = tabs.lineItem(panel, line) });
}

pub fn planGridHome(board: *tickets.Board, width: u16, home: model.HomeView) !Shot {
    var app = homeApp(board);
    app.term_w = 120;
    app.view_w = width;
    app.view_h = 38;
    app.epoch = tickets.epochOf("2026-11-23T07:10:00Z").?;
    app.roles = bench.roles();
    app.home = home;
    app.side_folded = true;
    var buf: [262144]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    return .{ .app = app, .grid = try bench.Grid.init(out.buffered()) };
}

test "babylon's refusal of a Needs-you item is said on its row and, with the pick on it, whole in the frame's foot" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"needs_you":[{"id":"push:arena","kind":"push","ticket":null,"repo":"arena","text":"arena: 2 unpushed",
        \\"actions":[{"key":"⏎","label":"push","argv":["babylon","push","arena"]}]}],
        \\"plan":{"now":[],"next":[],"goals":[],"ideas":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 120;
    app.view_w = 120;
    app.view_h = 38;
    app.roles = bench.roles();
    app.home = inNeeds();
    app.side_folded = true;
    try app.refuse("push:arena", "origin has commits main lacks");
    defer {
        for (app.refusals.items) |r| {
            app.gpa.free(r.id);
            app.gpa.free(r.text);
        }
        app.refusals.deinit(app.gpa);
    }
    var buf: [262144]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    const grid = try bench.Grid.init(out.buffered());
    try std.testing.expect(anyRow(&grid, "✗ refused") != null);
    try std.testing.expect(anyRow(&grid, "✗ origin has commits main lacks") != null);
}

test "the plan's foot says what was sent to babylon, for a while and no longer" {
    var board = try tickets.Board.parse(std.testing.allocator, working_board);
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 120;
    app.view_w = 120;
    app.view_h = 38;
    app.roles = bench.roles();
    app.home = .{ .alone = false, .focus = .plan, .tab = .making };
    app.side_folded = true;
    app.now = 1000;
    app.noteSent(&.{ "babylon", "update", "83", "--priority", "high" });
    var buf: [262144]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    const said = try bench.Grid.init(out.buffered());
    const foot = anyRow(&said, "⌃space menu").?;
    try std.testing.expect(said.find(foot, 0, 120, "→ babylon update 83 --priority high") != null);

    app.now += App.sent_ms;
    out = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    const after = try bench.Grid.init(out.buffered());
    try std.testing.expect(anyRow(&after, "→ babylon") == null);
}

test "babylon's refusal of what the plan sent takes the foot, whole over as many rows as it needs, until a key" {
    var board = try tickets.Board.parse(std.testing.allocator, working_board);
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    defer app.clearSentRefused();
    app.term_w = 120;
    app.view_w = 120;
    app.view_h = 38;
    app.roles = bench.roles();
    app.home = .{ .alone = false, .focus = .plan, .tab = .making };
    app.side_folded = true;
    app.now = 1000;
    app.noteSent(&.{ "babylon", "update", "83", "--priority", "high" });
    try app.sentRefused("babylon: #83 is held by its session:\nask the orchestrator to change its priority, or wait until the session has handed it in and the gate has run\n");
    var buf: [262144]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    const said = try bench.Grid.init(out.buffered());
    try std.testing.expect(anyRow(&said, "→ babylon") == null);
    const first = anyRow(&said, "✗ babylon: #83 is held by its session: ask the orchestrator").?;
    try std.testing.expect(said.find(first + 1, 0, 120, "the gate has run") != null);

    try plan_ctl.planKey(&app, "j");
    try std.testing.expect(app.sent_refused == null);
}

pub const project_board =
    \\{"tickets":[
    \\{"id":701,"repo":"arena","status":"doing","title":"Building in the shop"},
    \\{"id":702,"repo":"babylon","status":"doing","title":"Landing in the dungeon"},
    \\{"id":410,"repo":"arena","kind":"epic","status":"doing","title":"menard goal"}],
    \\"projects":[
    \\{"name":"Shop","repos":["arena","menard"],"driving":410,"goal":{"id":410,"title":"menard goal","total":12,"landed":5}},
    \\{"name":"A roguelike with a very long name","repos":["babylon"],"driving":9,"goal":{"id":9,"title":"a dungeon you walk","total":15,"landed":14}}],
    \\"needs_you":[{"id":"ask:1","kind":"ask","ticket":702,"repo":"babylon","text":"#702 babylon asks: B?","actions":[]}],
    \\"plan":{"driving":410,"now":[
    \\{"ticket":701,"repo":"arena","title":"Building in the shop","state":"building","since":"2026-11-23T07:04:00Z"},
    \\{"ticket":702,"repo":"babylon","title":"Landing in the dungeon","state":"landing","stage":"verifying","since":"2026-11-22T04:04:00Z"}],
    \\"next":[],
    \\"goals":[
    \\{"epic":410,"title":"menard goal","total":12,"landed":5,"steps":[{"ticket":701,"state":"building"}]},
    \\{"epic":9,"title":"a dungeon you walk","total":15,"landed":14,"steps":[{"ticket":702,"state":"building"}]}],
    \\"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
;

test "Needs you leaves the repo's name and the project's tag off its rows when every item is of one repo, and keeps both when two repos are" {
    const one =
        \\{"tickets":[],"projects":[{"name":"Shop","repos":["arena"],"driving":null,"goal":null}],
        \\"needs_you":[{"id":"ask:1","kind":"ask","ticket":701,"repo":"arena","text":"#701 arena  asks: A?","actions":[]}],
        \\"plan":{"driving":null,"now":[],"next":[],"goals":[]}}
    ;
    const two =
        \\{"tickets":[],"projects":[{"name":"Shop","repos":["arena"],"driving":null,"goal":null},{"name":"Dungeon","repos":["babylon"],"driving":null,"goal":null}],
        \\"needs_you":[{"id":"ask:1","kind":"ask","ticket":701,"repo":"arena","text":"#701 arena  asks: A?","actions":[]},
        \\{"id":"ask:2","kind":"ask","ticket":702,"repo":"babylon","text":"#702 babylon  asks: B?","actions":[]}],
        \\"plan":{"driving":null,"now":[],"next":[],"goals":[]}}
    ;
    var alone = try tickets.Board.parse(std.testing.allocator, one);
    defer alone.deinit();
    var shot = try planGridHome(&alone, 140, inNeeds());
    defer shot.app.grab.deinit(std.testing.allocator);
    var row = anyRow(&shot.grid, "#701").?;
    try std.testing.expect(shot.grid.find(row, 0, 120, "#701  asks: A?") != null);
    try std.testing.expect(shot.grid.find(row, 0, 120, "Shop") == null);

    var both = try tickets.Board.parse(std.testing.allocator, two);
    defer both.deinit();
    var shot2 = try planGridHome(&both, 140, inNeeds());
    defer shot2.app.grab.deinit(std.testing.allocator);
    row = anyRow(&shot2.grid, "#701").?;
    try std.testing.expect(shot2.grid.find(row, 0, 120, "#701 arena  asks: A?") != null);
    try std.testing.expect(shot2.grid.find(row, 0, 120, "Shop") != null);
}

test "the head holds one scope chip, and what follows it keeps its place when the pick moves" {
    const eq = std.testing.expectEqual;
    var board = try tickets.Board.parse(std.testing.allocator, project_board);
    defer board.deinit();
    var shot = try planGrid(&board, 140);
    defer shot.app.grab.deinit(std.testing.allocator);

    try std.testing.expect(shot.grid.find(0, 0, 120, "◆ all ▾") != null);
    try std.testing.expect(shot.grid.find(0, 0, 120, "Shop") == null);
    const first = win_scope.chipAt(&shot.app);
    var picked = try planGridPicked(&board, 140, .making, 2);
    defer picked.app.grab.deinit(std.testing.allocator);

    try std.testing.expect(picked.grid.find(0, 0, 120, "◆ A roguelike… ▾") != null);
    const second = win_scope.chipAt(&picked.app);
    try eq(first.x, second.x);
    try eq(first.room, second.room);
}

test "the scope dropdown lists all and every project, each with its goal and what is in flight, under the chip" {
    var board = try tickets.Board.parse(std.testing.allocator, project_board);
    defer board.deinit();
    var app = homeApp(&board);
    app.term_w = 140;
    app.view_w = 140;
    app.view_h = 38;
    app.roles = bench.roles();
    app.home = .{ .alone = false, .focus = .plan, .tab = .making };
    app.side_folded = true;
    defer app.grab.deinit(std.testing.allocator);
    win_scope.open(&app);
    var buf: [262144]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    const g = try bench.Grid.init(out.buffered());
    const box = win_scope.rect(&app).?;
    const all = rowWith(&g, box, "all").?;
    try std.testing.expect(g.find(all, box.x, box.x + box.w, "2 in flight") != null);
    const shop = rowWith(&g, box, "Shop").?;
    try std.testing.expect(g.find(shop, box.x, box.x + box.w, "menard goal") != null);
    try std.testing.expect(g.find(shop, box.x, box.x + box.w, "1 in flight") != null);
    const dungeon = rowWith(&g, box, "A roguelike…").?;
    try std.testing.expect(g.find(dungeon, box.x, box.x + box.w, "a dungeon you walk") != null);
    try std.testing.expect(dungeon > shop and shop > all);
}

/// The first row of `slot` whose cells within it hold `needle`.
pub fn rowWith(g: *const bench.Grid, slot: sheets.Rect, needle: []const u8) ?usize {
    for (slot.y..slot.y + slot.h) |y| {
        if (g.find(y, slot.x, slot.x + slot.w, needle) != null) return y;
    }
    return null;
}

const band_board =
    \\{"tickets":[
    \\{"id":701,"repo":"arena","status":"doing","title":"building step"},
    \\{"id":703,"repo":"menard","status":"todo","title":"C"},
    \\{"id":410,"repo":"arena","kind":"epic","status":"doing","title":"menard goal"}],
    \\"plan":{"driving":410,"driven":[410,9],"now":[
    \\{"ticket":701,"repo":"arena","title":"building step","state":"building","since":"2026-11-23T07:04:00Z"},
    \\{"ticket":702,"repo":"arena","title":"stack step","state":"building","since":"2026-11-23T07:04:00Z"}],
    \\"next":[{"ticket":703,"repo":"menard","title":"C","why":"","waits_on":[]}],
    \\"goals":[
    \\{"epic":410,"title":"menard goal","total":12,"landed":5,"steps":[{"ticket":701,"state":"building"},{"ticket":703,"state":"todo"}]},
    \\{"epic":9,"title":"second driven goal","total":4,"landed":1,"steps":[{"ticket":801,"state":"todo"}]},
    \\{"epic":7,"title":"a stack moving","total":2,"landed":0,"stack":"one_session","steps":[{"ticket":702,"state":"building"}]},
    \\{"epic":8,"title":"neither driven nor moving","total":2,"landed":0,"steps":[{"ticket":802,"state":"todo"}]}],
    \\"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
;

const landed_title = "Landed ticket title of forty cells wide.";

test "home with no plan draws why, and the way back" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.view_w = 80;
    app.view_h = 24;
    app.roles = bench.roles();
    app.board_error = error.UnexpectedToken;
    app.home = .{};
    var buf: [8192]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    const drawn = out.buffered();
    try std.testing.expect(std.mem.indexOf(u8, drawn, "babylon's board didn't parse: UnexpectedToken") != null);
    try std.testing.expect(std.mem.indexOf(u8, drawn, "q to go back") != null);
}

const empty_plan =
    \\"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}
;

/// The labels of the buttons in the foot of ticket `id`'s open card, `key label` each.
fn cardFoot(app: *App, id: u32, out: [][]const u8, store: *[8][32]u8) ![][]const u8 {
    app.home = .{ .focus = .plan, .detail = id };
    const rect = modal_ctl.modalRect(app).?;
    var buttons: [48]App.ModalButton = undefined;
    var n: usize = 0;
    for (modal_ctl.modalButtons(app, &buttons)) |b| {
        if (b.y != rect.y + rect.h - 1) continue;
        out[n] = try std.fmt.bufPrint(&store[n], "{s} {s}", .{ b.key, b.label });
        n += 1;
    }
    return out[0..n];
}

test "a card's foot has only the buttons its ticket's state can use" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"try","status":"try","stage":"landed","checks":[{"n":1,"text":"it folds back","result":null}]},
        \\{"id":2,"repo":"arena","title":"done","status":"done","checks":[{"n":1,"text":"it folds back","result":"ok"}]},
        \\{"id":3,"repo":"arena","title":"todo","status":"todo"},
        \\{"id":4,"repo":"arena","title":"later","status":"backlog"}],
    ++ empty_plan ++ "}");
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 200;
    app.view_w = 60;
    app.view_h = 30;
    app.roles = bench.roles();
    var out: [8][]const u8 = undefined;
    var store: [8][32]u8 = undefined;
    const eq = std.testing.expectEqualStrings;

    const tried = try cardFoot(&app, 1, &out, &store);
    try std.testing.expectEqual(@as(usize, 4), tried.len);
    try eq("y ✓ it works", tried[0]);
    try eq("n ✗ it failed", tried[1]);
    try eq("Y copy", tried[2]);
    try eq("q close", tried[3]);

    const done = try cardFoot(&app, 2, &out, &store);
    try std.testing.expectEqual(@as(usize, 3), done.len);
    try eq("Y copy", done[0]);
    try eq("q close", done[1]);
    try eq("r reopen", done[2]);

    const todo = try cardFoot(&app, 3, &out, &store);
    var edit = false;
    for (todo) |label| edit = edit or std.mem.startsWith(u8, label, "e edit");
    try std.testing.expect(edit);

    const later = try cardFoot(&app, 4, &out, &store);
    for (later) |label| try std.testing.expect(!std.mem.startsWith(u8, label, "p "));
    try std.testing.expect(later.len >= 3);
}

test "with a card open, the middle column's top border is on the row of Plan's first window's" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"repo":"arena","title":"try","status":"todo"}],
        \\"needs_you":[{"id":"push:1","kind":"push","ticket":1,"repo":"arena","text":"3 commits to push","actions":[{"key":"⏎","label":"push"}]}],
    ++ empty_plan ++ "}");
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 200;
    app.view_w = 60;
    app.view_h = 30;
    app.roles = bench.roles();
    app.home = .{ .focus = .plan, .detail = 1 };
    try std.testing.expectEqual(plan_ctl.planSlot(&app, .rail).y, app.columnRect().?.y);
}

test "Your move marks the item the orchestrator points at ◆ orch once and draws no text suggestion; the drawer's foot draws the pointer only" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"needs_you":[
        \\{"id":"push:1","kind":"push","ticket":7,"repo":"arena","text":"3 commits to push","actions":[{"key":"⏎","label":"push"}]},
        \\{"id":"prop:2","kind":"proposal","ticket":8,"repo":"arena","text":"go eight","actions":[{"key":"⏎","label":"go"}]}],
        \\"suggestions":[{"id":"suggestion:1","kind":"item","text":"go eight","ticket":8},
        \\{"id":"suggestion:2","kind":"text","text":"rebase #7 onto main","ticket":null}],
        \\"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 100;
    app.view_w = 100;
    app.view_h = 40;
    app.roles = bench.roles();
    app.home = inNeeds();
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    const first = sheet.span(.rail).start;
    try std.testing.expectEqual(@as(usize, 2), board.needsYou().len);
    var seen: [2][]const u8 = undefined;
    var bufs: [2][8192]u8 = undefined;
    var outs: [2]Writer = undefined;
    for (0..2) |i| {
        outs[i] = .fixed(&bufs[i]);
        try win_move.paint(&app, &outs[i], bench.roles(), &sheet, first + i, 0, 0, 60, false);
        seen[i] = outs[i].buffered();
    }
    try std.testing.expect(std.mem.indexOf(u8, seen[0], "◆ orch") != null and std.mem.indexOf(u8, seen[0], "go eight") != null);
    try std.testing.expect(std.mem.indexOf(u8, seen[1], "3 commits") != null);
    for (seen) |row| try std.testing.expect(std.mem.indexOf(u8, row, "rebase #7") == null);

    try std.testing.expectEqual(@as(usize, 1), win_foot.count(&app));
    var foot: [4096]u8 = undefined;
    var pen: Pen = .{};
    var out: Writer = .fixed(&foot);
    try win_foot.paint(&app, &out, &pen, 0, 40);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "go eight") != null and std.mem.indexOf(u8, out.buffered(), "orch") != null);
    try std.testing.expect(win_foot.row(&app, 1) == null);

    var empty = try tickets.Board.parse(std.testing.allocator, "{\"tickets\":[],\"needs_you\":[]}");
    defer empty.deinit();
    const was = app.board;
    app.board = empty;
    try std.testing.expectEqual(@as(usize, 0), win_foot.count(&app));
    app.board = was;
}

test "a card opened on a backlog epic with a three-paragraph body draws the first paragraph's words" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"backlog":[{"id":1193,"repo":"arena","kind":"epic","title":"Lead with goals","status":"backlog","priority":"med","blocked_by":[]}],
        \\"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    defer app.detail.deinit(std.testing.allocator);
    app.view_w = 60;
    app.view_h = 30;
    app.roles = bench.roles();
    app.home = .{ .focus = .plan, .detail = 1193 };
    try app.detail.appendSlice(std.testing.allocator, "#1193 Lead with goals\nno repo \u{b7} backlog \u{b7} med\n\nStep back: put the meta first.\n\nSecond paragraph words.\n\nThird paragraph words.\n");
    var buf: [1 << 18]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    var line: [1024]u8 = undefined;
    var seen = false;
    for (0..app.view_h) |y| seen = seen or std.mem.indexOf(u8, try screenRow(out.buffered(), app.term_w, y, &line), "Step back: put the meta first.") != null;
    try std.testing.expect(seen);
}

test "a card's modal lists its decisions under a heading, newest first, each a bullet with who said what" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":3270,"repo":"arena","title":"Decisions show","status":"doing",
        \\"decisions":[{"by":"andrew","kind":"lead_answer","said":"approved","at":"2026-12-05T07:51:28Z"},{"by":"babylon","kind":"session_ended","said":"pane closed","at":"2026-12-04T10:00:00Z"}]}],
        \\"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.view_w = 60;
    app.view_h = 40;
    app.roles = bench.roles();
    app.home = .{ .focus = .plan, .detail = 3270 };
    var buf: [1 << 18]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    var line: [1024]u8 = undefined;
    const rect = modal_ctl.modalRect(&app).?;
    var rows: [40][]const u8 = undefined;
    var copy: [40][160]u8 = undefined;
    for (0..40) |i| {
        const row = try screenRow(out.buffered(), app.term_w, rect.y + i, &line);
        const n = @min(row.len, 160);
        @memcpy(copy[i][0..n], row[0..n]);
        rows[i] = copy[i][0..n];
    }
    const find = struct {
        fn at(all: [][]const u8, text: []const u8) ?usize {
            for (all, 0..) |row, i| if (std.mem.indexOf(u8, row, text) != null) return i;
            return null;
        }
    }.at;
    const head = find(&rows, "DECISIONS").?;
    const first = find(&rows, "lead answer").?;
    const second = find(&rows, "session ended").?;
    try std.testing.expect(head < first and first < second);
    try std.testing.expect(std.mem.indexOf(u8, rows[first], "- lead answer \u{b7} andrew") != null);
    try std.testing.expect(find(&rows, "approved") != null and find(&rows, "2026-12-05") != null);
    try std.testing.expect(std.mem.indexOf(u8, rows[second], "- session ended \u{b7} babylon") != null);
    // the scroll reaches them: a card with no stage note counts its decisions' rows too
    const with = app.detailRows();
    board.parsed.value.tickets[0].decisions = &.{};
    try std.testing.expect(with >= app.detailRows() + 4);
}

test "a done card's modal has a blank row between its sections, its fixes and follow-ups each a bullet row, and the hash seven long" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1148,"repo":"arena","title":"Cards read well","status":"done","stage":"landed",
        \\"stage_note":"landed on main as f06e86a1234567890abcdef1234567890abcdef12, with the review's fixes: first fix; second fix; follow-ups filed: #1300 a follow up; #1301 another · installed",
        \\"checks":[{"n":1,"text":"it reads","result":"ok"}]}],
        \\"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.view_w = 60;
    app.view_h = 40;
    app.roles = bench.roles();
    app.home = .{ .focus = .plan, .detail = 1148, .body_open = true };
    var buf: [1 << 18]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    var line: [1024]u8 = undefined;
    const rect = modal_ctl.modalRect(&app).?;
    var rows: [40][]const u8 = undefined;
    var copy: [40][160]u8 = undefined;
    for (0..40) |i| {
        const row = try screenRow(out.buffered(), app.term_w, rect.y + i, &line);
        const n = @min(row.len, 160);
        @memcpy(copy[i][0..n], row[0..n]);
        rows[i] = copy[i][0..n];
    }
    const find = struct {
        fn at(all: [][]const u8, text: []const u8) ?usize {
            for (all, 0..) |row, i| if (std.mem.indexOf(u8, row, text) != null) return i;
            return null;
        }
    }.at;
    const landed_at = find(&rows, "LANDED").?;
    try std.testing.expect(std.mem.indexOf(u8, rows[landed_at], "on main") == null);
    try std.testing.expectEqual(@as(usize, 0), std.mem.trim(u8, rows[landed_at - 1], " │").len);
    try std.testing.expect(std.mem.indexOf(u8, rows[find(&rows, "on main").?], "f06e86a \u{b7} installed") != null);
    try std.testing.expect(std.mem.indexOf(u8, rows[find(&rows, "commit ").?], "commit f06e86a1234567890abcdef1234567890abcdef12") != null);
    const changed_at = find(&rows, "WHAT CHANGED FOR YOU").?;
    try std.testing.expect(std.mem.indexOf(u8, rows[changed_at + 1], "Cards read well") != null);
    const checks_at = find(&rows, "CHECKS").?;
    try std.testing.expect(changed_at < checks_at and checks_at < landed_at);
    try std.testing.expectEqual(@as(usize, 0), std.mem.trim(u8, rows[changed_at - 1], " │").len);
    try std.testing.expectEqual(@as(usize, 0), std.mem.trim(u8, rows[checks_at - 1], " │").len);
    try std.testing.expect(std.mem.trim(u8, rows[checks_at - 2], " │").len > 0);
    try std.testing.expect(std.mem.indexOf(u8, rows[checks_at + 1], "\u{2713} 1 it reads") != null);
    const chips = rows[find(&rows, "med").?];
    try std.testing.expect(std.mem.indexOf(u8, chips, "arena") != null);
    try std.testing.expect(std.mem.indexOf(u8, rows[find(&rows, "first fix").?], "- first fix") != null);
    try std.testing.expect(std.mem.indexOf(u8, rows[find(&rows, "second fix").?], "- second fix") != null);
    try std.testing.expect(std.mem.indexOf(u8, rows[find(&rows, "#1300").?], "- #1300 a follow up") != null);
    try std.testing.expect(std.mem.indexOf(u8, rows[find(&rows, "#1301").?], "- #1301 another") != null);
}

const odd_board =
    \\{"tickets":[
    \\{"id":701,"repo":"arena","status":"doing","title":"A title long enough that no window of the plan can hold it on one row, however wide the terminal"},
    \\{"id":702,"repo":"babylon","status":"review","title":"B"},
    \\{"id":703,"repo":"menard","status":"todo","title":"C"},
    \\{"id":704,"repo":"arena","status":"backlog","title":"D"},
    \\{"id":410,"repo":"arena","kind":"epic","status":"doing","title":"A goal whose name is as long as a title and goes on past any bar it sits beside"}],
    \\"needs_you":[{"id":"ask:1","kind":"ask","ticket":702,"repo":"babylon","text":"#702 babylon asks: a question long enough to wrap at any width it is shown in?","actions":[]}],
    \\"plan":{"driving":410,"now":[
    \\{"ticket":701,"repo":"arena","title":"A title long enough that no window of the plan can hold it on one row, however wide the terminal","state":"building","since":"2026-11-23T07:04:00Z"},
    \\{"ticket":702,"repo":"babylon","title":"B","state":"landing","stage":"verifying","since":"2026-11-22T04:04:00Z"}],
    \\"next":[],
    \\"goals":[
    \\{"epic":410,"title":"A goal whose name is as long as a title and goes on past any bar it sits beside","total":2,"landed":5,"steps":[{"ticket":701,"state":"building"},{"ticket":703,"state":"todo"}]},
    \\{"epic":9,"title":"no steps","total":0,"landed":0,"steps":[]}],
    \\"landed_today":{"count":123456,"newest":[]},"not_planned":{"count":7,"follow_ups":2,"by_repo":{"arena":4,"menard":3}}}}
;

test "the frame draws at every size: the board with the orchestrator's column folded, beside it and alone, a ticket's column open, normal mode, and no board" {
    const gpa = std.testing.allocator;
    const buf = try gpa.alloc(u8, 1 << 20);
    defer gpa.free(buf);
    var board = try tickets.Board.parse(gpa, project_board);
    defer board.deinit();
    const Case = struct { folded: bool = true, alone: bool = false, detail: ?u32 = null, normal: bool = false, board: bool = true };
    const cases = [_]Case{ .{}, .{ .folded = false }, .{ .folded = false, .alone = true }, .{ .detail = 701 }, .{ .folded = false, .detail = 701 }, .{ .normal = true }, .{ .board = false }, .{ .board = false, .folded = false } };
    for (cases) |case| for ([_]u16{ 1, 2, 3, 4, 5, 8, 12, 24, 38 }) |h| {
        var width: u16 = 1;
        while (width <= 130) : (width += 1) {
            var app = homeApp(&board);
            defer app.grab.deinit(gpa);
            if (!case.board) app.board = null;
            app.epoch = tickets.epochOf("2026-11-23T07:10:00Z").?;
            app.term_w = width;
            app.view_h = h;
            app.side_folded = case.folded;
            app.normal = case.normal;
            app.home = .{ .alone = case.alone, .focus = .plan, .detail = case.detail };
            app.fit();
            var out: Writer = .fixed(buf);

            try frame(&app, &out, .all);
        }
    };
}

test "the tabs draw at every size, with every row picked, every thing gone into, on boards with long names, a goal of no steps and nothing next" {
    const buf = try std.testing.allocator.alloc(u8, 1 << 20);
    defer std.testing.allocator.free(buf);
    for ([_][]const u8{ odd_board, project_board }) |text| {
        var board = try tickets.Board.parse(std.testing.allocator, text);
        defer board.deinit();
        for (std.enums.values(tabs.Tab)) |tab| for ([_]u16{ 1, 2, 3, 4, 5, 8, 12, 24, 38 }) |h| {
            var width: u16 = 1;
            while (width <= 130) : (width += 1) {
                var app = homeApp(&board);
                app.term_w = width;
                app.view_w = width;
                app.view_h = h;
                app.epoch = tickets.epochOf("2026-11-23T07:10:00Z").?;
                app.roles = bench.roles();
                app.side_folded = true;
                app.home = .{ .alone = false, .focus = .plan, .tab = tab };
                var sheet: sheets.Sheet = undefined;
                try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
                for (0..sheet.picks + 1) |i| {
                    app.home.?.deep = false;
                    app.home.?.plan_pick = i;
                    var out: Writer = .fixed(buf);
                    try planView(&app, &out, app.home.?);
                    if (plan_ctl.goDeeper(&app)) {
                        var deep: Writer = .fixed(buf);
                        try planView(&app, &deep, app.home.?);
                    }
                    app.grab.deinit(std.testing.allocator);
                    app.grab = .{};
                }
            }
        };
    }
}

const eight_events =
    \\{"tickets":[],"orchestrator":{"on":true,"running":true},"pulse":[
    \\{"at":"2026-11-29T19:08:00Z","ticket":8,"why":"why 8","project":null,"what":"did 8"},
    \\{"at":"2026-11-29T19:07:00Z","ticket":7,"why":"why 7","project":null,"what":"did 7"},
    \\{"at":"2026-11-29T19:06:00Z","ticket":6,"why":"why 6","project":null,"what":"did 6"},
    \\{"at":"2026-11-29T19:05:00Z","ticket":5,"why":"why 5","project":null,"what":"did 5"},
    \\{"at":"2026-11-29T19:04:00Z","ticket":4,"why":"why 4","project":null,"what":"did 4"},
    \\{"at":"2026-11-29T19:03:00Z","ticket":3,"why":"why 3","project":null,"what":"did 3"},
    \\{"at":"2026-11-29T19:02:00Z","ticket":2,"why":"why 2","project":null,"what":"did 2"},
    \\{"at":"2026-11-29T19:01:00Z","ticket":1,"why":"why 1","project":null,"what":"did 1"}]}
;

fn pulseFrame(json: []const u8, out: *Writer) !void {
    var board = try tickets.Board.parse(std.testing.allocator, json);
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 140;
    try frame(&app, out, .all);
}

test "the top pane draws the strip and the slot's six rows newest first" {
    var buf: [65536]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try pulseFrame(eight_events, &out);
    const got = out.buffered();
    try std.testing.expect(std.mem.indexOf(u8, got, "pulse") != null and std.mem.indexOf(u8, got, "move") != null);
    var last: usize = 0;
    for ([_][]const u8{ "19:08", "19:07", "19:06", "19:05", "19:04", "19:03" }) |time| {
        const at = std.mem.indexOf(u8, got, time) orelse return error.RowMissing;
        try std.testing.expect(at > last);
        last = at;
    }
    try std.testing.expect(std.mem.indexOf(u8, got, "did 8") != null);
    try std.testing.expect(std.mem.indexOf(u8, got, "19:02") == null);
}

test "two events with one why in a minute draw one joined row" {
    var buf: [65536]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try pulseFrame(
        \\{"tickets":[],"pulse":[
        \\{"at":"2026-11-29T19:22:50Z","ticket":1230,"why":"#1224 landed","project":null,"what":"3rd in next"},
        \\{"at":"2026-11-29T19:22:10Z","ticket":1224,"why":"#1224 landed","project":null,"what":"check passed"}]}
    , &out);
    const got = out.buffered();
    try std.testing.expect(std.mem.indexOf(u8, got, "check passed, 3rd in next") != null);
    const first = std.mem.indexOf(u8, got, "19:22").?;
    try std.testing.expect(std.mem.indexOfPos(u8, got, first + 1, "19:22") == null);
}

test "another project's events are not drawn, and no events draws nothing done yet" {
    var buf: [65536]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try pulseFrame(
        \\{"tickets":[],"pulse":[
        \\{"at":"2026-11-29T19:22:50Z","ticket":1,"why":"","project":"tlon","what":"tlon's own"}]}
    , &out);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "tlon's own") == null);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "nothing done yet") != null);
}

test "the chat keeps six rows on a short window, and the slot is three rows at half a screen" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"orchestrator":{"on":true,"running":true},"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var orch: Session = .{ .id = 2, .name = @constCast("orchestrator") };
    var win: Window = .{ .id = 1, .name = @constCast("orch"), .claude = .working };
    var wins = [_]*Window{&win};
    orch.wins = .fromOwnedSlice(&wins);
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 140;
    try std.testing.expectEqual(@as(u16, 6), win_top.slot(&app));
    for (10..40) |h| {
        app.view_h = @intCast(h);
        const top = app.winTop(&orch, 0);
        try std.testing.expect(app.view_h - 1 - top >= 6);
    }
    app.view_h = 24;
    app.term_w = 100;
    app.home.?.alone = true;
    try std.testing.expect(app.halfHome());
    try std.testing.expectEqual(@as(u16, 3), win_top.slot(&app));
}

test "a project driving an epic that is an idea, in no goal, draws on every tab" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":40,"repo":"arena","title":"The bar","kind":"epic","status":"backlog","body":""}],
        \\"projects":[{"name":"Shop","repos":["arena"],"driving":40,"driven":[40]}],
        \\"plan":{"now":[],"next":[],"goals":[],"ideas":[{"epic":40,"title":"The bar","state":"idea"}],
        \\"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    for ([_]tabs.Tab{ .want, .making, .made }) |tab| {
        var shot = try planGridOn(&board, 140, tab);
        defer shot.app.grab.deinit(std.testing.allocator);
        var found = false;
        for (0..38) |y| found = found or shot.grid.find(y, 0, 120, "Want") != null;
        try std.testing.expect(found);
    }
    var want = try planGridOn(&board, 140, .want);
    defer want.app.grab.deinit(std.testing.allocator);
    var idea = false;
    for (0..38) |y| idea = idea or want.grid.find(y, 0, 120, "The bar") != null;
    try std.testing.expect(idea);
}

/// Matches `needle` anywhere on the screen, so a word drawn elsewhere passes too: `rowWith` the pane.
fn anyRow(grid: *const bench.Grid, needle: []const u8) ?usize {
    for (2..38) |y| if (grid.find(y, 0, 120, needle) != null) return y;
    return null;
}

const quiet_board =
    \\{"tickets":[{"id":51,"repo":"arena","title":"ready step","kind":"ticket","status":"todo","body":""},
    \\{"id":52,"repo":"arena","title":"held next","kind":"ticket","status":"todo","body":""}],
    \\"plan":{"now":[],"next":[{"ticket":52,"repo":"arena","title":"held next","short":"held next","held":{"why":"off"},"waits_on":[]}],
    \\"goals":[{"epic":50,"title":"a goal whose name runs to thirty-eight","total":2,"landed":0,
    \\"steps":[{"ticket":51,"state":"todo"},{"ticket":52,"state":"next"}]}],
    \\"ideas":[{"epic":60,"title":"alpha plan","state":"idea"},{"epic":61,"title":"beta plan","state":"idea"},{"epic":62,"title":"gamma plan","state":"draft"}],
    \\"made":[{"ticket":70,"short":"delta landed","at":"2026-11-23T06:00:00Z","verdict":"untried"},
    \\{"ticket":71,"short":"omega landed","at":"2026-11-23T06:00:00Z","verdict":"works"}],
    \\"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
;

test "the rail's width goes by the frame's, the same on every tab whatever its rows hold" {
    var board = try tickets.Board.parse(std.testing.allocator, quiet_board);
    defer board.deinit();
    var widths: [std.enums.values(tabs.Tab).len]u16 = undefined;
    for (std.enums.values(tabs.Tab), 0..) |tab, i| {
        var shot = try planGridOn(&board, 120, tab);
        defer shot.app.grab.deinit(std.testing.allocator);
        var sheet: sheets.Sheet = undefined;
        try std.testing.expect(plan_ctl.planSheet(&shot.app, &sheet));
        widths[i] = draw_tabs.frame(&shot.app, &sheet).rail;
    }
    try std.testing.expectEqual(@as(u16, 50), widths[0]);
    for (widths[1..]) |w| try std.testing.expectEqual(widths[0], w);
}

test "an age of a day or more reads in days, and a row's age keeps one width as it grows" {
    const since = "2026-11-24T10:00:00Z";
    const at = tickets.epochOf(since).?;
    var buf: [16]u8 = undefined;
    try std.testing.expectEqualStrings("23h59", sheets.ago(&buf, since, at + 86399));
    try std.testing.expectEqualStrings("9d", sheets.ago(&buf, since, at + 9 * 86400 + 3600));
    var widths: [4]usize = undefined;
    for ([_][]const u8{ "6m", "1h05", "23h59", "9d" }, 0..) |time, i| {
        var right: [64]u8 = undefined;
        widths[i] = draw_tabs.rightOf(.{ .state = "queued", .time = time }, &right).len;
    }
    try std.testing.expectEqualSlices(usize, &.{ widths[0], widths[0], widths[0], widths[0] }, &widths);
}

test "a card opened beside Plan leaves the rail alone, never wider, and where the rail fits its edge stays put" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.view_h = 50;
    app.side_folded = false;
    var sheet: sheets.Sheet = undefined;
    var w: u16 = 120;
    while (w <= 260) : (w += 1) {
        app.term_w = w;
        app.fit();
        app.home = .{};
        const bare = draw_tabs.frame(&app, &sheet);
        app.home = .{ .detail = 7 };
        const open = draw_tabs.frame(&app, &sheet);
        try std.testing.expect(open.rail <= bare.rail);
        if (app.boardW() < app.columnRoom()) {
            try std.testing.expectEqual(open.rail + 3, open.w);
            // a rail-only frame's ╮ is at x + w - 2, a whole one's rule at x + rail + 1
            try std.testing.expect(open.x + open.w - 2 <= bare.x + bare.rail + 1);
            if (open.rail == bare.rail) try std.testing.expectEqual(bare.x + bare.rail + 1, open.x + open.w - 2);
        }
    }
    app.term_w = 220;
    app.fit();
    app.home = .{ .detail = 7 };
    try std.testing.expectEqual(@as(u16, 54), draw_tabs.frame(&app, &sheet).rail);
}

test "a word every row would say is left out: a plain idea's, an untried thing's, a ready step's, auto off" {
    var board = try tickets.Board.parse(std.testing.allocator, quiet_board);
    defer board.deinit();
    var want = try planGridInto(&board, 120, .want, .ideas, 0);
    defer want.app.grab.deinit(std.testing.allocator);
    const alpha = anyRow(&want.grid, "◇ #60 alpha plan").?;
    try std.testing.expect(want.grid.find(alpha, 0, 60, "idea") == null);
    var drafts = try planGridInto(&board, 120, .want, .ideas, 2);
    defer drafts.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(anyRow(&drafts.grid, "✎ #62 gamma plan") != null);
    try std.testing.expect(anyRow(&drafts.grid, "draft · 1") != null);

    var made = try planGridOn(&board, 120, .made);
    defer made.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(anyRow(&made.grid, "not tried yet") != null);
    try std.testing.expect(anyRow(&made.grid, "try it") == null);
    var works = try planGridInto(&board, 120, .made, .verdicts, 1);
    defer works.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(works.grid.find(anyRow(&works.grid, "\u{2714} omega landed").?, 0, 90, "works") != null);

    var making = try planGridOn(&board, 120, .making);
    defer making.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(anyRow(&making.grid, "auto off") == null);
    try std.testing.expect(anyRow(&making.grid, "idle") == null);
}

const working_board =
    \\{"tickets":[{"id":81,"repo":"arena","title":"first in flight","kind":"ticket","status":"doing"},
    \\{"id":82,"repo":"menard","title":"second in flight","kind":"ticket","status":"doing"},
    \\{"id":83,"repo":"arena","title":"the blocker","kind":"ticket","status":"todo"},
    \\{"id":84,"repo":"arena","title":"waits for the blocker","kind":"ticket","status":"todo"},
    \\{"id":85,"repo":"arena","title":"waits for that one","kind":"ticket","status":"todo"}],
    \\"plan":{"now":[{"ticket":81,"repo":"arena","title":"first in flight","state":"building","since":"2026-11-23T07:05:00Z"},
    \\{"ticket":82,"repo":"menard","title":"second in flight","state":"building","stalled":"idle 9m","since":"2026-11-23T06:10:00Z"}],
    \\"next":[],
    \\"goals":[{"epic":80,"title":"a goal with a chain","total":4,"landed":0,
    \\"steps":[{"ticket":81,"state":"building"},{"ticket":83,"state":"todo"},
    \\{"ticket":84,"state":"todo","waits_on":[{"ticket":83}]},{"ticket":85,"state":"todo","waits_on":[{"ticket":84}]}]},
    \\{"epic":90,"title":"a goal with nothing moving","total":2,"landed":2,"steps":[]}],
    \\"ideas":[],"made":[{"ticket":70,"short":"delta landed","at":"2026-11-23T06:00:00Z","verdict":"untried"}],
    \\"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
;

test "a landed thing's pane lists its evidence: a picture and a note, each by its line, or its file's name with none" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"made":[{"ticket":6,"repo":"arena","short":"The clipboard holds",
        \\"evidence":[{"kind":"png","line":"The copy outliving its app","path":"/e/6/copy.png"},
        \\{"kind":"txt","line":"","path":"/e/6/how-it-was-tried.txt"}]}]}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    var lines: sheets.Lines = .{};
    @import("side.zig").fill(&app, .{ .kind = .made, .ticket = 6 }, 60, &lines);
    var seen: [2]bool = .{ false, false };
    for (lines.items[0..lines.n]) |line| {
        if (std.mem.eql(u8, line.text, "picture  The copy outliving its app")) seen[0] = true;
        if (std.mem.eql(u8, line.text, "note     how-it-was-tried.txt")) seen[1] = true;
    }
    try std.testing.expect(seen[0] and seen[1]);
}

test "a landed thing's pane has a place for each of its pictures the terminal can draw, and none for a gif" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"made":[{"ticket":6,"repo":"arena","short":"The clipboard holds",
        \\"evidence":[{"kind":"png","line":"before","path":"/e/6/before.png"},
        \\{"kind":"gif","line":"it moving","path":"/e/6/moving.gif"},
        \\{"kind":"png","line":"after","path":"/e/6/after.png"},
        \\{"kind":"png","line":"later","path":"/e/6/later.png"}]}]}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.sized_text = true;
    app.cell_w = 10;
    app.cell_h = 20;
    for ([_][]const u8{ "/e/6/before.png", "/e/6/after.png", "/e/6/later.png" }, 0..) |path, i| {
        app.pics[i] = .{ .len = path.len, .w = 400, .h = 200 };
        @memcpy(app.pics[i].path[0..path.len], path);
    }
    app.pics_n = 3;
    var lines: sheets.Lines = .{};
    @import("side.zig").fill(&app, .{ .kind = .made, .ticket = 6 }, 60, &lines);
    var places: [4]u8 = undefined;
    var n: usize = 0;
    for (lines.items[0..lines.n]) |line| if (line.size == .picture) {
        try std.testing.expectEqual(@as(u16, 10), line.rows);
        places[n] = line.pic;
        n += 1;
    };
    try std.testing.expectEqualSlices(u8, &.{ 0, 1, 2 }, places[0..n]);
    // every row a picture lies over is a line of the pane, so what follows starts under the last
    try std.testing.expect(lines.n > 3 * 11);
}

test "a decision's pane says the option recommended and the risks above its options, and marks that option" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{},"needs_you":[{"id":"ask:4","kind":"ask","ticket":9,"text":"#9 arena  asks: which way?",
        \\"recommend":2,"risks":"Undoing it means a second migration.",
        \\"actions":[{"key":"1","label":"keep the table","argv":["babylon","answer","4","1"]},
        \\{"key":"2","label":"split it","argv":["babylon","answer","4","2"]},
        \\{"key":"w","label":"in words","needs":"words"}]}]}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    var lines: sheets.Lines = .{};
    @import("side.zig").fill(&app, .{ .kind = .need, .item = 0 }, 60, &lines);
    var at: [4]?usize = .{ null, null, null, null };
    for (lines.items[0..lines.n], 0..) |line, i| {
        if (std.mem.eql(u8, line.text, "Recommended: 2 split it")) at[0] = i;
        if (std.mem.eql(u8, line.text, "risks    Undoing it means a second migration.")) at[1] = i;
        if (std.mem.endsWith(u8, line.text, "keep the table")) at[2] = i;
        if (std.mem.endsWith(u8, line.text, "split it · recommended")) at[3] = i;
    }
    try std.testing.expect(at[0].? < at[1].? and at[1].? < at[2].? and at[2].? < at[3].?);
}

test "a ticket's open comments are counted on its row in Making's pane, and a to-try item says the reviewer's advice" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":81,"repo":"arena","title":"first in flight","kind":"ticket","status":"doing","phase":"building",
        \\"open_comments":{"note":1,"must_answer":0,"must_change":2}}],
        \\"plan":{"now":[{"ticket":81,"repo":"arena","title":"first in flight","state":"building","since":"2026-11-23T07:05:00Z"}]},
        \\"needs_you":[{"id":"try:81","kind":"try","ticket":81,"text":"try it","about":"It landed and waits on your try.",
        \\"advice":"Small and safe; I would try it once."}]}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    defer app.side.deinit(std.testing.allocator);
    app.term_w = 120;
    app.view_w = 120;
    app.view_h = 38;
    app.roles = bench.roles();
    app.home = inNeeds();
    app.side_folded = true;
    var buf: [262144]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    var grid = try bench.Grid.init(out.buffered());
    try std.testing.expect(anyRow(&grid, "reviewer Small and safe; I would try it") != null);

    // out of the needs-you line, onto Making's building line, and into it
    app.home = .{ .alone = false, .focus = .plan, .tab = .making };
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    app.home.?.plan_pick = for (sheet.rows[0..sheet.n]) |row| {
        if (row.kind != .line) continue;
        const at = tabs.lineRow(row);
        if (at.panel == .where and at.line == 2) break row.pick.?;
    } else return error.NoBuildingLine;
    try plan_ctl.planKey(&app, "\r");
    app.home.?.detail = null;
    out = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    grid = try bench.Grid.init(out.buffered());
    try std.testing.expect(anyRow(&grid, "#81 !2 first in flight") != null);
}

test "a ticket's comments are moved from after its words to before them" {
    var text: std.ArrayList(u8) = .empty;
    defer text.deinit(std.testing.allocator);
    try text.appendSlice(std.testing.allocator, "#81 name\narena · doing\n\nstage: gate\n\nIts words.\nMore words.\n\ncomments:\n  [note, open, r] a.zig:1\n    Said.\n\nstages (newest first):\n  1 gate ok\n");
    try draw_tabs.commentsFirst(std.testing.allocator, &text);
    try std.testing.expectEqualStrings("#81 name\narena · doing\n\nstage: gate\n\ncomments:\n  [note, open, r] a.zig:1\n    Said.\n\nIts words.\nMore words.\n\nstages (newest first):\n  1 gate ok\n", text.items);
    const moved = try std.testing.allocator.dupe(u8, text.items);
    defer std.testing.allocator.free(moved);
    try draw_tabs.commentsFirst(std.testing.allocator, &text);
    try std.testing.expectEqualStrings(moved, text.items);
}

test "the right pane's text pages on while there is more of it, and back" {
    var board = try tickets.Board.parse(std.testing.allocator, working_board);
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    defer app.side.deinit(std.testing.allocator);
    app.term_w = 120;
    app.view_w = 120;
    app.view_h = 24;
    app.roles = bench.roles();
    app.home = .{ .alone = false, .focus = .plan, .tab = .made };
    app.side_folded = true;
    app.side_of = 70;
    try app.side.appendSlice(std.testing.allocator, "#70 delta landed in full\n\n");
    for (0..40) |n| try app.side.print(std.testing.allocator, "line {d} of its words\n\n", .{n});
    var buf: [262144]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    var grid = try bench.Grid.init(out.buffered());
    try std.testing.expect(anyRow(&grid, "line 0 of its words") != null);
    try std.testing.expect(anyRow(&grid, "line 39 of its words") == null);
    try std.testing.expect(app.side_more);

    var pages: usize = 0;
    while (app.side_more and pages < 40) : (pages += 1) {
        try plan_ctl.planKey(&app, plan_ctl.page_down);
        out = .fixed(&buf);
        try planView(&app, &out, app.home.?);
    }
    grid = try bench.Grid.init(out.buffered());
    try std.testing.expect(pages > 1 and pages < 40);
    try std.testing.expect(anyRow(&grid, "line 39 of its words") != null);
    try std.testing.expect(anyRow(&grid, "line 0 of its words") == null);
    const at_end = app.side_scroll;
    try plan_ctl.planKey(&app, plan_ctl.page_down);
    try std.testing.expectEqual(at_end, app.side_scroll);

    for (0..pages) |_| try plan_ctl.planKey(&app, plan_ctl.page_up);
    try std.testing.expectEqual(@as(usize, 0), app.side_scroll);

    // the wheel over the pane moves its text, and over the list the pick, as before
    out = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    // Made draws panels, whose card takes the wheel only with a line gone into
    app.home.?.deep = true;
    app.home.?.deep_kind = .line;
    app.home.?.deep_item = tabs.lineItem(.verdicts, 0);
    app.home.?.plan_pick = 0;
    out = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    const f = draw_tabs.frame(&app, &sheet);
    const card = draw_tabs.makingLayout(&app, &sheet).?.card.?;
    const pick = app.home.?.plan_pick;
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 65, .x = card.x + 4, .y = card.y + 3, .release = false }));
    try std.testing.expectEqual(@as(usize, 3), app.side_scroll);
    try std.testing.expectEqual(pick, app.home.?.plan_pick);
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 64, .x = card.x + 4, .y = card.y + 3, .release = false }));
    try std.testing.expectEqual(@as(usize, 0), app.side_scroll);
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 65, .x = f.x + 3, .y = f.y + 3, .release = false }));
    try std.testing.expectEqual(@as(usize, 0), app.side_scroll);
}

test "a ticket's words from babylon are under its fields on the right, the gate's last lines cut to its result" {
    var board = try tickets.Board.parse(std.testing.allocator, working_board);
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    defer app.side.deinit(std.testing.allocator);
    app.term_w = 120;
    app.view_w = 120;
    app.view_h = 38;
    app.roles = bench.roles();
    app.home = .{ .alone = false, .focus = .plan, .tab = .made };
    app.side_folded = true;
    app.side_of = 70;
    try app.side.appendSlice(std.testing.allocator,
        \\#70 delta landed in full
        \\arena · done · med · claude-sonnet-5-5
        \\labels: bug
        \\
        \\stage: landed
        \\landed on main as 3d3034d · installed
        \\
        \\What it was for, in the ticket's own words.
        \\
        \\the gate's last lines (/tmp/x.log):
        \\[test] ..........
        \\[test] Result: 1193 passed
        \\Finished in 357.70s
    );
    var buf: [262144]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    const grid = try bench.Grid.init(out.buffered());
    try std.testing.expect(anyRow(&grid, "arena · done · med") != null);
    try std.testing.expect(anyRow(&grid, "landed on main as 3d3034d") != null);
    try std.testing.expect(anyRow(&grid, "What it was for") != null);
    const words = anyRow(&grid, "ITS WORDS").?;
    try std.testing.expect(anyRow(&grid, "ITS WORDS ─") == null);
    try std.testing.expect(words < anyRow(&grid, "What it was for").?);
    try std.testing.expect(anyRow(&grid, "stage: landed") == null);
    const gate = anyRow(&grid, "gate     Result: 1193 passed").?;
    try std.testing.expect(anyRow(&grid, "..........") == null);
    try std.testing.expect(anyRow(&grid, "Finished in") == null);
    try std.testing.expect(gate > anyRow(&grid, "What it was for").?);
}

test "a card's modal lists its ticket's history under a heading, newest first, eight at most, cut before the verb, then how many are older" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":9,"repo":"arena","title":"The clipboard outlives its app","short":"clipboard","kind":"ticket","status":"doing"}],
        \\"needs_you":[],"events":[{"at":"2026-11-23T07:12:00Z","ticket":9,"kind":"told","text":"#9 to done"},
        \\{"at":"2026-11-23T07:11:00Z","ticket":40,"kind":"landed","text":"#40 another landed"},
        \\{"at":"2026-11-23T07:10:00Z","ticket":9,"kind":"landed","text":"#9 clipboard landed"},
        \\{"at":"2026-11-23T07:09:00Z","ticket":9,"kind":"passed","text":"#9 clipboard passed the gate"},
        \\{"at":"2026-11-23T07:08:00Z","ticket":9,"kind":"passed","text":"#9 clipboard passed review"},
        \\{"at":"2026-11-23T07:07:00Z","ticket":9,"kind":"failed","text":"#9 clipboard failed at gate"},
        \\{"at":"2026-11-23T07:06:00Z","ticket":9,"kind":"passed","text":"#9 clipboard passed review"},
        \\{"at":"2026-11-23T07:05:00Z","ticket":9,"kind":"failed","text":"#9 clipboard failed at review"},
        \\{"at":"2026-11-23T07:04:00Z","ticket":9,"kind":"passed","text":"#9 clipboard passed review"},
        \\{"at":"2026-11-23T07:03:00Z","ticket":9,"kind":"failed","text":"#9 clipboard failed at gate"},
        \\{"at":"2026-11-23T07:02:00Z","ticket":9,"kind":"claimed","text":"#9 clipboard claimed"}],
        \\"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.view_w = 60;
    app.view_h = 60;
    app.roles = bench.roles();
    app.home = .{ .focus = .plan, .detail = 9 };
    var buf: [1 << 18]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    var line: [1024]u8 = undefined;
    const rect = modal_ctl.modalRect(&app).?;
    var rows: [60][]const u8 = undefined;
    var copy: [60][160]u8 = undefined;
    for (0..60) |i| {
        const row = try screenRow(out.buffered(), app.term_w, rect.y + i, &line);
        const n = @min(row.len, 160);
        @memcpy(copy[i][0..n], row[0..n]);
        rows[i] = copy[i][0..n];
    }
    const find = struct {
        fn at(all: [][]const u8, text: []const u8) ?usize {
            for (all, 0..) |row, i| if (std.mem.indexOf(u8, row, text) != null) return i;
            return null;
        }
    }.at;
    const head = find(&rows, "HISTORY").?;
    const landed = find(&rows, "- landed").?;
    const gate = find(&rows, "- passed the gate").?;
    try std.testing.expect(head < landed and landed < gate);
    try std.testing.expect(std.mem.indexOf(u8, rows[landed], "2026-11-23 07:10") != null);
    try std.testing.expect(find(&rows, "another landed") == null and find(&rows, "to done") == null);
    var bullets: usize = 0;
    for (rows) |row| bullets += @intFromBool(std.mem.indexOf(u8, row, "  - ") != null and std.mem.indexOf(u8, row, "2026-11-23") != null);
    try std.testing.expectEqual(@as(usize, 8), bullets);
    try std.testing.expect(find(&rows, "\u{2193} 1 older \u{b7} babylon history 9") != null);
    try std.testing.expect(find(&rows, "claimed") == null);
}

test "a made ticket's card lists its checks, a passed one ✓, one not right ✗ and one not tried ○" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":5,"repo":"arena","title":"shipped","status":"done","checks":[
        \\{"n":1,"text":"it opens","result":"ok"},{"n":2,"text":"it closes","result":"no"},{"n":3,"text":"it keeps","result":null}]}],
        \\"plan":{"now":[],"next":[],"goals":[],"made":[{"ticket":5,"repo":"arena","short":"shipped"}],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    var lines: sheets.Lines = .{};
    // the made card's own pane, so the test fails when Made's card does not list the checks
    @import("side.zig").fill(&app, .{ .kind = .made, .ticket = 5 }, 60, &lines);
    var said: [3]bool = .{ false, false, false };
    for (lines.items[0..lines.n]) |line| {
        said[0] = said[0] or std.mem.indexOf(u8, line.text, "✓ it opens") != null;
        said[1] = said[1] or std.mem.indexOf(u8, line.text, "✗ it closes") != null;
        said[2] = said[2] or std.mem.indexOf(u8, line.text, "○ it keeps") != null;
    }
    try std.testing.expectEqualSlices(bool, &.{ true, true, true }, &said);
}

test "the head reads ▲ N and ✓ N today, no N in flight (Making's where it is holds it), and says unpushed commits only while a release is built" {
    const need = "{\"id\":\"push:arena:abc:0\",\"kind\":\"push\",\"ticket\":null,\"repo\":\"arena\",\"status\":true,\"text\":\"▲ arena: 3 unpushed\",\"actions\":[]}";
    const plan = "\"plan\":{\"now\":[{\"ticket\":1,\"repo\":\"arena\",\"state\":\"building\"},{\"ticket\":2,\"repo\":\"arena\",\"state\":\"building\"}],\"next\":[],\"goals\":[],\"landed_today\":{\"count\":4,\"newest\":[]},\"not_planned\":{\"count\":0,\"follow_ups\":0,\"by_repo\":{}}}}";
    var plain = try tickets.Board.parse(std.testing.allocator, "{\"tickets\":[],\"needs_you\":[" ++ need ++ "]," ++ plan);
    defer plain.deinit();
    var shot = try planGridOn(&plain, 120, .making);
    defer shot.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(shot.grid.find(0, 0, 120, "unpushed") == null);
    try std.testing.expect(shot.grid.find(0, 0, 120, "in flight") == null);
    const at_needs = shot.grid.find(0, 0, 120, "▲ ").?;
    const at_today = shot.grid.find(0, 0, 120, "✓ 4 today").?;
    try std.testing.expect(at_needs < at_today);

    var built = try tickets.Board.parse(std.testing.allocator, "{\"tickets\":[],\"release\":{\"name\":\"r1\"},\"needs_you\":[" ++ need ++ "]," ++ plan);
    defer built.deinit();
    var with_release = try planGridOn(&built, 120, .making);
    defer with_release.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(with_release.grid.find(0, 0, 120, "↑ 3 unpushed") != null);
}

test "the plan's head says why the orchestrator's start failed, a reason of some length whole" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"needs_you":[],"orchestrator":{"on":true,"running":false,"failed":"no claude on PATH at all, none"},
        \\"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var shot = try planGridOn(&board, 120, .making);
    defer shot.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(shot.grid.find(0, 0, 120, "◆ orch failed: no claude on PATH at all, none") != null or shot.grid.find(1, 0, 120, "◆ orch failed: no claude on PATH at all, none") != null);
}

test "a drain is said in the head and on what is being made, and a ticket's pane says how many wait behind it" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":81,"repo":"arena","title":"first in flight","kind":"ticket","status":"doing","unblocks":4}],
        \\"needs_you":[],"auto":{"on":true,"cap":4,"working":1,"drain":{"on":true,"why":"replan","in_flight":3,"drained":false}},
        \\"plan":{"now":[{"ticket":81,"repo":"arena","title":"first in flight","state":"building","since":"2026-11-23T07:05:00Z"}],
        \\"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var shot = try planGridOn(&board, 120, .making);
    defer shot.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(shot.grid.find(0, 0, 120, "◐ draining: replan · 3 in flight") != null or shot.grid.find(1, 0, 120, "◐ draining: replan · 3 in flight") != null);
    try std.testing.expect(anyRow(&shot.grid, "finishing") != null);
    var lines: sheets.Lines = .{};
    @import("win_detail.zig").fill(&shot.app, &lines, .{ .ticket = 81, .title = "first in flight" }, 60, 0);
    var said = false;
    for (lines.items[0..lines.n]) |line| said = said or std.mem.eql(u8, line.text, "unblocks 4 waiting behind it");
    try std.testing.expect(said);
}

test "the pane menu's list goes back to the tab's things, and Needs you with nothing needing the human stays put" {
    var board = try tickets.Board.parse(std.testing.allocator, working_board);
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 120;
    app.view_w = 120;
    app.view_h = 38;
    app.roles = bench.roles();
    app.home = .{ .alone = false, .focus = .plan, .tab = .making };
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    const rail = sheet.pickRange(.rail).?.first;

    try plan_ctl.planDo(&app, "N");
    try std.testing.expectEqual(rail, app.home.?.plan_pick);
    try plan_ctl.planDo(&app, "T");
    try std.testing.expectEqual(rail, app.home.?.plan_pick);
}

test "a doing ticket shows what menard last said of its holder's work, in the colour of what it was" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"repo":"arena","title":"Held","kind":"ticket","status":"doing","claimed_by":"%7"},
        \\{"id":2,"repo":"arena","title":"Quiet","kind":"ticket","status":"doing","claimed_by":"%8"}],
        \\"plan":{"now":[],"next":[]}}
    );
    defer board.deinit();
    var app = wrapApp(&board, 40);
    defer app.menard.deinit(std.testing.allocator);
    app.epoch = 1000;
    const say = "tests red, 3 of 210: hooks_test.exs:40";
    var entry: menard_feed.Entry = .{ .pane = 7, .at = 880, .kind = .red, .len = say.len, .text = undefined };
    @memcpy(entry.text[0..say.len], say);
    try app.menard.append(std.testing.allocator, entry);
    var buf: [160]u8 = undefined;
    const state = benchState(&app, &board.cards()[0], app.roles.?, &buf).?;
    try std.testing.expectEqualStrings("\u{f013} " ++ say ++ "    2m", state.label);
    const wide = draw_mod.cellCount(state.label);
    app.menard.items[0].len = 5;
    app.menard.items[0].at = 999;
    try std.testing.expectEqual(wide, draw_mod.cellCount(benchState(&app, &board.cards()[0], app.roles.?, &buf).?.label));
    try std.testing.expectEqual(app.roles.?.failed, state.lead);
    try std.testing.expectEqualStrings("\u{f013} building", benchState(&app, &board.cards()[1], app.roles.?, &buf).?.label);
}

test "a doing ticket held by a session with no pane shows its name, not 'no Claude'" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"Held","kind":"ticket","status":"doing","claimed_by":null,"held_outside_by":"projects 56be4d61"},
        \\{"id":2,"repo":"arena","title":"Nobody","kind":"ticket","status":"doing","claimed_by":null,"held_outside_by":null}],
        \\"plan":{"now":[],"next":[]}}
    );
    defer board.deinit();
    var app = wrapApp(&board, 40);
    app.roles = bench.roles();
    var buf: [64]u8 = undefined;
    try std.testing.expectEqualStrings("\u{f013} building", benchState(&app, &board.cards()[0], app.roles.?, &buf).?.label);
    try std.testing.expectEqualStrings("\u{f10c} no Claude", benchState(&app, &board.cards()[1], app.roles.?, &buf).?.label);
    var out: [8192]u8 = undefined;
    var w: Writer = .fixed(&out);
    try lookBox(&app, &w, .{ .ticket = 1 });
    try std.testing.expect(std.mem.indexOf(u8, w.buffered(), "held by projects 56be4d61") != null);
    try std.testing.expect(std.mem.indexOf(u8, w.buffered(), "no Claude holds it") == null);
}

test "Plan's head counts what was decided for the human only when there is some, and its list shows each line with its ticket" {
    const plan = "\"plan\":{\"now\":[],\"next\":[]}}";
    var none = try tickets.Board.parse(std.testing.allocator, "{\"tickets\":[],\"needs_you\":[]," ++ plan);
    defer none.deinit();
    var app = homeApp(&none);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 160;
    app.view_w = 160;
    app.home = .{ .alone = false, .focus = .plan };
    app.side_folded = true;
    var buf: [1 << 17]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "decided") == null);

    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"needs_you":[],"decided_for":[{"ask":3,"ticket":2256,"text":"Ship it?: yes"},{"ask":4,"ticket":2300,"text":"Which repo?: arena"}],
    ++ plan);
    defer board.deinit();
    app.board = board;
    out = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "◇ 2 decided") != null);
    var x: u16 = 0;
    while (x < 160 and planHeadHit(&app, x) != .decided) x += 1;
    try std.testing.expect(x < 160);

    app.home.?.decided = true;
    var open: [1 << 17]u8 = undefined;
    out = .fixed(&open);
    try planView(&app, &out, app.home.?);
    for ([_][]const u8{ "decided for you", "#2256", "Ship it?: yes", "#2300", "Which repo?: arena" }) |want| {
        try std.testing.expect(std.mem.indexOf(u8, out.buffered(), want) != null);
    }
}

test "the decided list picks a row on a click, and a click on its foot's esc closes it" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"needs_you":[],"decided_for":[{"ask":3,"ticket":256,"text":"A: yes"},{"ask":4,"ticket":2300,"text":"B: no"}],
        \\"plan":{"now":[],"next":[]}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 160;
    app.view_w = 160;
    app.home = .{ .alone = false, .focus = .plan, .decided = true };
    app.side_folded = true;
    const rect = app.columnRect().?;
    try win_decided.click(&app, .{ .code = 0, .x = rect.x + 4, .y = rect.y + 2, .release = false });
    try std.testing.expectEqual(@as(usize, 1), app.home.?.decided_pick);
    try std.testing.expect(app.home.?.decided);
    try win_decided.click(&app, .{ .code = 0, .x = rect.x + 2 + 27, .y = rect.y + rect.h - 1, .release = false });
    try std.testing.expect(!app.home.?.decided);
}

test "R on a decided row asks first, a refused row says why in the foot until the next key, and the list paints after its board loses every row" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"needs_you":[],"decided_for":[{"ask":3,"ticket":256,"text":"A: yes","reopen":"the plan is adopted"},{"ask":4,"ticket":256,"text":"B: no"}],
        \\"plan":{"now":[],"next":[]}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    defer app.refusals.deinit(std.testing.allocator);
    app.term_w = 160;
    app.view_w = 160;
    app.home = .{ .alone = false, .focus = .plan, .decided = true };
    app.side_folded = true;
    var out: std.Io.Writer = .fixed(try std.testing.allocator.alloc(u8, 1 << 17));
    defer std.testing.allocator.free(out.buffer);

    try win_decided.key(&app, "R");
    try std.testing.expect(app.home.?.reopening_ask == null);
    var id: [24]u8 = undefined;
    try std.testing.expectEqualStrings("the plan is adopted", app.refusalOf(win_decided.refusalId(&id, 3)).?);
    try planView(&app, &out, app.home.?);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "the plan is adopted") != null);

    try win_decided.key(&app, "j");
    try std.testing.expect(app.refusalOf(win_decided.refusalId(&id, 3)) == null);
    try win_decided.key(&app, "R");
    try std.testing.expectEqual(@as(?u32, 4), app.home.?.reopening_ask);
    out = .fixed(out.buffer);
    try planView(&app, &out, app.home.?);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "reopen ask #4? R again") != null);
    try win_decided.key(&app, "k");
    try std.testing.expect(app.home.?.reopening_ask == null);

    var empty = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"needs_you":[],"plan":{"now":[],"next":[]}}
    );
    defer empty.deinit();
    app.board = empty;
    out = .fixed(out.buffer);
    try planView(&app, &out, app.home.?);
}

test "the landing queue lists each repo's line in its order, a fixing ticket's why under its row and a held one in words, and picks on a click" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":2390,"repo":"arena","title":"Queue view","status":"review","stage":"verifying","land_place":1},
        \\{"id":2382,"repo":"babylon","title":"One queue","status":"review","stage":"verifying","land_place":1},
        \\{"id":2397,"repo":"babylon","title":"Rebase notes","status":"review","stage":"fixing","stage_note":"review: 2 must_change\nmore","land_place":2},
        \\{"id":2401,"repo":"babylon","title":"Hold counts once","status":"review","stage":"queued","stage_note":"held for you: 400 lines","land_place":3},
        \\{"id":2402,"repo":"babylon","title":"Paused one","status":"review","stage":"queued","land_place":4,"line":"held","line_at":"2026-11-21T23:20:05Z"},
        \\{"id":2500,"repo":"babylon","title":"Not in line","status":"doing"}],
        \\"release":{"name":"R7","tried":27,"to_try":4,"total":44},"needs_you":[],"plan":{"now":[],"next":[]}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 160;
    app.view_w = 160;
    app.home = .{ .alone = false, .focus = .plan, .landing = true };
    app.side_folded = true;
    var buf: [1 << 17]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    const text = out.buffered();
    var at: usize = 0;
    for ([_][]const u8{ "landing · R7 31/44 70%", "arena", "#2390", "babylon", "#2382", "gating", "#2397", "fixing", "review: 2 must_change", "#2401", "held ⚑", "#2402", "on hold" }) |want| {
        const found = std.mem.indexOfPos(u8, text, at, want) orelse return error.TestExpectedEqual;
        at = found + want.len;
    }
    try std.testing.expect(std.mem.indexOf(u8, text, "#2500") == null);
    try std.testing.expect(std.mem.indexOf(u8, text, "more") == null);

    const rect = app.columnRect().?;
    var narrow: [64]u8 = undefined;
    try std.testing.expectEqualStrings("landing 31/44 70%", win_landing.releaseTitle(&narrow, .{ .name = "R7", .tried = 27, .to_try = 4, .total = 44 }, 20));
    try win_landing.click(&app, .{ .code = 0, .x = rect.x + 4, .y = rect.y + 4, .release = false });
    try std.testing.expectEqual(@as(usize, 1), app.home.?.landing_pick);
    try win_landing.key(&app, "j");
    try std.testing.expectEqual(@as(usize, 2), app.home.?.landing_pick);
    try win_landing.key(&app, "\x1b");
    try std.testing.expect(!app.home.?.landing);
}

test "the landing queue's foot is cut to the window's width" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":2390,"repo":"arena","title":"Queue view","status":"review","stage":"verifying","land_place":1}],
        \\"needs_you":[],"plan":{"now":[],"next":[]}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 50;
    app.view_w = 50;
    app.home = .{ .alone = false, .focus = .plan, .landing = true };
    app.side_folded = true;
    var buf: [1 << 17]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    const text = out.buffered();
    try std.testing.expect(std.mem.indexOf(u8, text, "J lower") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "esc back") == null);
}

test "the Machine tab's actions panel is drawn with a key, a name and where its run is, a run's pane with its title and last lines, and is left off where there is no room" {
    const actions = @import("actions.zig");
    const draw_machine = @import("draw_machine.zig");
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.roles = @import("parts.zig").roles();
    actions.parse(&app.actions, std.testing.allocator,
        \\{"id":"switch","label":"home:switch","does":"a"}
        \\{"id":"shell","label":"restart shell","does":"b"}
        \\{"id":"hypr","label":"hypr:check","does":"c"}
        \\
    );
    app.actions.items[0].state = .ok;
    app.actions.items[1].state = .running;
    app.actions.items[2].state = .failed;
    const r = app.roles.?;

    var buf: [4096]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try draw_machine.actionsBox(&app, &out, r, .{ .x = 0, .y = 0, .w = 28, .h = 5 });
    const panel = out.buffered();
    for ([_][]const u8{ " actions ", "S", "home:switch", "✓", "R", "restart shell", "…", "·", "hypr:check", "✗" }) |want|
        try std.testing.expect(std.mem.indexOf(u8, panel, want) != null);

    var pane_buf: [4096]u8 = undefined;
    var pane: Writer = .fixed(&pane_buf);
    @memcpy(app.actions.items[0].tail_buf[0..21], "one\ntwo\nbar: it broke");
    app.actions.items[0].tail_len = 21;
    app.actions.items[0].state = .failed;
    try draw_machine.runPane(&pane, r, .{ .x = 0, .y = 0, .w = 60, .h = 5 }, &app.actions.items[0]);
    const run = pane.buffered();
    for ([_][]const u8{ " home:switch · failed ", "one", "two", "bar: it broke" }) |want|
        try std.testing.expect(std.mem.indexOf(u8, run, want) != null);

    const wide: draw_machine.Rect = .{ .x = 0, .y = 0, .w = 120, .h = 30 };
    try std.testing.expect(draw_machine.layout(wide, 3, 3).?.actions != null);
    try std.testing.expect(draw_machine.layout(wide, 3, 0).?.actions == null);
    const narrow: draw_machine.Rect = .{ .x = 0, .y = 0, .w = 80, .h = 30 };
    try std.testing.expect(draw_machine.layout(narrow, 3, 3).?.actions == null);
}

test "with the statusline on, Plan's head draws auto's slots, the gates, the CPU and the heat as chips, and narrows them in steps" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"needs_you":[],"auto":{"on":true,"cap":6,"working":2,"tools":{"working":3,"cap":12}},
        \\"machine":{"load":20,"target":24,"temp":99},
        \\"plan":{"now":[{"ticket":1,"repo":"arena","state":"building"},{"ticket":2,"repo":"babylon","state":"building"},{"ticket":3,"repo":"babylon","state":"landing","stage":"verifying"}],"next":[]}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.roles = bench.roles();
    app.statusline = true;
    app.load_seen.take(0, 20);
    app.heat_seen.take(0, 99);
    app.term_w = 180;
    app.view_w = 180;
    app.home = .{ .alone = false, .focus = .plan };
    app.side_folded = true;
    var buf: [1 << 17]u8 = undefined;
    var out: Writer = .fixed(&buf);
    bench.spun = false;
    try planView(&app, &out, app.home.?);
    const wide = out.buffered();
    for ([_][]const u8{ "auto ", "▰", "▱▱▱▱", " 2/6", " · tools  3/12", " 1 gates", "CPU ", " 20/24", "99°" }) |want| {
        try std.testing.expect(std.mem.indexOf(u8, wide, want) != null);
    }
    try std.testing.expect(bench.spun);
    const at = planAutoSwitch(&app).?;
    try std.testing.expectEqual(@as(u21, '▐'), (try bench.probe(wide, at.x, 0)).cp);
    try std.testing.expectEqual(@as(u21, '▌'), (try bench.probe(wide, at.x + at.w - 1, 0)).cp);

    app.term_w = 100;
    app.view_w = 100;
    var narrow_buf: [1 << 17]u8 = undefined;
    out = .fixed(&narrow_buf);
    try planView(&app, &out, app.home.?);
    const narrow = out.buffered();
    try std.testing.expect(std.mem.indexOf(u8, narrow, "tools") == null);
    try std.testing.expect(std.mem.indexOf(u8, narrow, "99°") == null);
    try std.testing.expect(std.mem.indexOf(u8, narrow, " 2/6") != null);
}

test "with the statusline off, Plan's head draws no chips" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"needs_you":[],"auto":{"on":true,"cap":6,"working":2},"machine":{"load":20,"target":24},"plan":{"now":[],"next":[]}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.roles = bench.roles();
    app.statusline = false;
    app.term_w = 160;
    app.view_w = 160;
    app.home = .{ .alone = false, .focus = .plan };
    app.side_folded = true;
    var buf: [1 << 17]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "▐") == null);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "auto 2/6") != null);
}

test "Plan's head loses auto's tools before the heat chip and the CPU's sparkline, and those before anything else" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"needs_you":[],"auto":{"on":true,"cap":6,"working":2,"tools":{"working":3,"cap":12}},
        \\"machine":{"load":20,"target":24,"temp":99},
        \\"plan":{"now":[{"ticket":1,"repo":"arena","state":"building"}],"next":[]}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.roles = bench.roles();
    app.statusline = true;
    app.home = .{ .alone = false, .focus = .plan };
    app.side_folded = true;
    var tools_only_gone = false;
    var heat_before_tools = false;
    var width: u16 = 160;
    while (width >= 60) : (width -= 1) {
        app.term_w = width;
        app.view_w = width;
        var buf: [1 << 17]u8 = undefined;
        var out: Writer = .fixed(&buf);
        try planView(&app, &out, app.home.?);
        const drawn = out.buffered();
        const tools = std.mem.indexOf(u8, drawn, "tools") != null;
        const heat = std.mem.indexOf(u8, drawn, "99°") != null;
        if (!tools and heat) tools_only_gone = true;
        if (tools and !heat) heat_before_tools = true;
    }
    try std.testing.expect(tools_only_gone);
    try std.testing.expect(!heat_before_tools);
}

test "a Making row nothing works on is drawn dim, one a Claude works on in the text colour" {
    var b = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"Aaa","short":"Aaa","status":"doing","phase":"building"},
        \\{"id":4,"repo":"arena","title":"Ddd","short":"Ddd","status":"review","phase":"gate_queue","phase_detail":{"place":2}}
        \\],"plan":{"now":[],"next":[],"goals":[],"ideas":[]}}
    );
    defer b.deinit();
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.roles = @import("parts.zig").roles();
    app.board = b;
    const r = app.roles.?;
    var want_text: [64]u8 = undefined;
    var want_dim: [64]u8 = undefined;
    const text = try sgr(&want_text, paintStyle(r.text, r.panel, false));
    const dim = try sgr(&want_dim, paintStyle(r.dim, r.panel, false));
    var buf: [4096]u8 = undefined;
    for ([_]struct { id: u32, name: []const u8, lit: bool }{ .{ .id = 1, .name = "Aaa", .lit = true }, .{ .id = 4, .name = "Ddd", .lit = false } }) |case| {
        var out: Writer = .fixed(&buf);
        const row = tabs.entryRow(b.plan().?, case.id, null);
        try draw_tabs.rowLineWith(&app, &out, r, row, 0, 0, 60, false, 0);
        const drawn = out.buffered();
        const at = std.mem.indexOf(u8, drawn, case.name).?;
        const before = drawn[0..at];
        const last_text = std.mem.lastIndexOf(u8, before, text);
        const last_dim = std.mem.lastIndexOf(u8, before, dim);
        try std.testing.expect(last_text != null or last_dim != null);
        try std.testing.expectEqual(case.lit, (last_text orelse 0) > (last_dim orelse 0));
    }
}

test "a goal ref is drawn bold and a ref under the pointer underlined, the rest as before" {
    var buf: [65536]u8 = undefined;
    var out: Writer = .fixed(&buf);
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"orchestrator":{"on":true,"running":true},"pulse":[
        \\{"at":"2026-11-29T19:08:00Z","ticket":9,"why":"","project":null,"what":"#9 to done"},
        \\{"at":"2026-11-29T19:07:00Z","ticket":8,"why":"","project":null,"what":"#8 to done, ◆ #12"}]}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 140;
    app.top_tab = .pulse;
    try frame(&app, &out, .all);
    const left = app.term_w - app.view_w;
    app.pointer = .{ .x = left + 2 + 6, .y = win_top.feed_y };
    out = .fixed(&buf);
    try frame(&app, &out, .all);
    const drawn = out.buffered();
    const hover = std.mem.indexOf(u8, drawn, "#9\x1b[0m") orelse return error.NoCue;
    const hover_sgr = drawn[std.mem.lastIndexOf(u8, drawn[0..hover], "\x1b[").?..hover];
    try std.testing.expect(std.mem.indexOf(u8, hover_sgr, ";4") != null);
    const goal = std.mem.indexOf(u8, drawn, "◆ #12\x1b[0m") orelse return error.NoCue;
    const goal_sgr = drawn[std.mem.lastIndexOf(u8, drawn[0..goal], "\x1b[").?..goal];
    try std.testing.expect(std.mem.indexOf(u8, goal_sgr, ";1") != null);
    try std.testing.expect(std.mem.indexOf(u8, goal_sgr, ";4") == null);
    try std.testing.expect(std.mem.indexOf(u8, drawn, "#8\x1b[0m") == null);

    app.look = .machine;
    out = .fixed(&buf);
    try frame(&app, &out, .all);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "#9\x1b[0m") == null);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "◆ #12\x1b[0m") == null);
}

test "a #N in the pulse's lines and in the feed's items is recorded where it is drawn, a target on the column" {
    var buf: [65536]u8 = undefined;
    var out: Writer = .fixed(&buf);
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"orchestrator":{"on":true,"running":true},"pulse":[
        \\{"at":"2026-11-29T19:08:00Z","ticket":9,"why":"","project":null,"what":"#9 to done"}]}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 140;
    app.top_tab = .pulse;
    try frame(&app, &out, .all);
    const left = app.term_w - app.view_w;
    const at = app.grab.refAt(.{ .x = left + 2 + 6, .y = win_top.feed_y }) orelse return error.NoRef;
    try std.testing.expectEqual(@as(u32, 9), at.id);
    try std.testing.expect(app.grab.refAt(.{ .x = left + 2, .y = win_top.feed_y }) == null);

    var asks = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"needs_you":[
        \\{"id":"ask:3","kind":"ask","ticket":16,"repo":"arena","text":"#16 arena  asks: after #17?",
        \\ "actions":[{"key":"1","label":"Blue","argv":["babylon","answer","3","1"]}]}]}
    );
    defer asks.deinit();
    var other = homeApp(&asks);
    defer other.grab.deinit(std.testing.allocator);
    other.top_tab = .move;
    out = .fixed(&buf);
    try frame(&other, &out, .all);
    var all: [8]@import("grab.zig").Ref = undefined;
    const n = other.grab.refs(&all);
    try std.testing.expectEqual(@as(usize, 1), n);
    try std.testing.expectEqual(@as(u32, 17), all[0].id);
    // the span textStart works out is where feedRow drew the #17
    const drawn = try bench.Grid.init(out.buffered());
    try std.testing.expectEqual(@as(?usize, all[0].x), drawn.find(all[0].y, 0, 120, "#17"));
}

test "Making's reviewed list draws each repo's own next gate, with only that repo's tickets under it" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":11,"repo":"arena","title":"arena one","status":"review","phase":"gate_queue","gate_batch":1,"phase_detail":{"place":1,"batch":1}},
        \\{"id":12,"repo":"babylon","title":"babylon one","status":"review","phase":"gate_queue","gate_batch":1,"phase_detail":{"place":1,"batch":1}},
        \\{"id":13,"repo":"babylon","title":"babylon two","status":"review","phase":"gate_queue","gate_batch":1,"phase_detail":{"place":2,"batch":1}}
        \\],"plan":{"now":[],"next":[],"goals":[],"ideas":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var shot = try planGridInto(&board, 140, .making, .where, making_mod.where_reviewed);
    defer shot.app.grab.deinit(std.testing.allocator);
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&shot.app, &sheet));
    const pane = draw_tabs.makingLayout(&shot.app, &sheet).?.list;
    const list: sheets.Rect = .{ .x = pane.x, .y = pane.y, .w = pane.w, .h = pane.h };
    const arena_head = rowWith(&shot.grid, list, "arena \u{b7} next gate \u{b7} 1 ticket") orelse return error.NoArenaHead;
    const babylon_head = rowWith(&shot.grid, list, "babylon \u{b7} next gate \u{b7} 2 tickets") orelse return error.NoBabylonHead;
    const arena_row = rowWith(&shot.grid, list, "arena one") orelse return error.NoRow;
    const first = rowWith(&shot.grid, list, "babylon one") orelse return error.NoRow;
    const second = rowWith(&shot.grid, list, "babylon two") orelse return error.NoRow;
    try std.testing.expect(arena_head < arena_row and arena_row < babylon_head);
    try std.testing.expect(babylon_head < first and first < second);
}

test "Made's list puts a stack's landed steps under its two rows, newest first, and a ticket in no goal under no goal" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":900,"repo":"arena","title":"stacks first-class","kind":"epic","status":"doing"},
        \\{"id":901,"repo":"arena","title":"stack row","status":"done","phase":"installed","epic_id":900},
        \\{"id":902,"repo":"arena","title":"stack card","status":"done","phase":"installed","epic_id":900},
        \\{"id":903,"repo":"arena","title":"stack foot","status":"todo","epic_id":900},
        \\{"id":950,"repo":"babylon","title":"loose fix","status":"done","phase":"installed"}
        \\],"plan":{"now":[],"next":[],"ideas":[],"made":[],
        \\"goals":[{"epic":900,"title":"stacks first-class","repo":"arena","stack":"team","land":"each","total":3,"landed":2,
        \\ "steps":[{"ticket":901,"state":"landed"},{"ticket":902,"state":"landed"},{"ticket":903,"state":"todo"}]}],
        \\"made_by_goal":[{"project":"ficciones",
        \\ "goals":[{"id":900,"title":"stacks first-class","done":2,"total":3,"to_try":1,"last_landed_at":"2026-11-23T06:50:00Z","steps":[
        \\  {"ticket":902,"repo":"arena","short":"stack card","landed_at":"2026-11-23T06:50:00Z","verdict":"not_tried","installed":true,"changed":""},
        \\  {"ticket":901,"repo":"arena","short":"stack row","landed_at":"2026-11-23T06:30:00Z","verdict":"works","installed":true,"changed":""}],"more":0}],
        \\ "alone":[{"ticket":950,"repo":"babylon","short":"loose fix","landed_at":"2026-11-23T06:00:00Z","verdict":"not_tried","installed":true,"changed":""}],"alone_more":0}]}}
    );
    defer board.deinit();
    var shot = try planGridInto(&board, 120, .made, .days, 0);
    defer shot.app.grab.deinit(std.testing.allocator);
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&shot.app, &sheet));
    const pane = draw_tabs.makingLayout(&shot.app, &sheet).?.list;
    const list: sheets.Rect = .{ .x = pane.x, .y = pane.y, .w = pane.w, .h = pane.h };
    const head = rowWith(&shot.grid, list, "\u{25a3} #900 stacks first-class") orelse return error.NoStackHead;
    try std.testing.expect(shot.grid.find(head, list.x, list.x + list.w, " 2 ") != null);
    try std.testing.expectEqual(head + 1, rowWith(&shot.grid, list, "2 landed \u{b7} 1 works \u{b7} 1 not tried") orelse return error.NoTally);
    const card = rowWith(&shot.grid, list, "stack card") orelse return error.NoCard;
    const row = rowWith(&shot.grid, list, "stack row") orelse return error.NoRow;
    try std.testing.expect(head + 1 < card and card < row);
    const loose = rowWith(&shot.grid, list, "\u{25c7} no goal") orelse return error.NoLooseHead;
    try std.testing.expectEqual(loose + 1, rowWith(&shot.grid, list, "1 landed \u{b7} 1 not tried") orelse return error.NoLooseTally);
    const fix = rowWith(&shot.grid, list, "loose fix") orelse return error.NoLoose;
    try std.testing.expect(row < loose and loose + 1 < fix);
    try std.testing.expect(rowWith(&shot.grid, list, "stack foot") == null);
}

test "Making's list, really drawn, records the #N of a row that waits on a ticket as a ref" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"repo":"arena","title":"first","kind":"ticket","status":"doing","priority":"med","labels":[],"claimed_by":null,"branch":"t1","blocked_by":[],"epic_id":null},
        \\{"id":2,"repo":"arena","title":"second","kind":"ticket","status":"todo","priority":"med","labels":[],"claimed_by":null,"branch":null,"blocked_by":[1],"epic_id":9},
        \\{"id":9,"repo":"arena","title":"a goal","kind":"epic","status":"todo","priority":"med","labels":[],"claimed_by":null,"branch":null,"blocked_by":[],"epic_id":null}],
        \\"plan":{"now":[],"next":[],"goals":[{"epic":9,"title":"a goal","total":1,"landed":0,"steps":[{"ticket":2,"state":"waiting","waits_on":[{"ticket":1}]}]}],
        \\"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var shot = try planGridOn(&board, 140, .making);
    defer shot.app.grab.deinit(std.testing.allocator);
    const y = anyRow(&shot.grid, "waits on #1") orelse return error.NoRow;
    const x = shot.grid.find(y, 0, 140, "waits on #1").? + 9;
    const ref = shot.app.grab.refAt(.{ .x = @intCast(x), .y = @intCast(y) }) orelse return error.NoRef;
    try std.testing.expectEqual(@as(u32, 1), ref.id);
    try std.testing.expect(!ref.goal);
}

test "Making's reviewed list names the deepest open blocker of a chain, not its first link" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":9,"repo":"arena","title":"root","status":"todo","phase":"up_next","blocked_by":[]},
        \\{"id":10,"repo":"arena","title":"middle","status":"todo","phase":"up_next","blocked_by":[9]},
        \\{"id":11,"repo":"arena","title":"chained","status":"review","phase":"gate_queue","gate_batch":1,"phase_detail":{"place":1,"batch":1},"blocked_by":[10]},
        \\{"id":12,"repo":"arena","title":"crowded","status":"review","phase":"gate_queue","gate_batch":1,"phase_detail":{"place":2,"batch":1},"blocked_by":[9,10,11]}
        \\],"plan":{"now":[],"next":[],"goals":[],"ideas":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var shot = try planGridInto(&board, 140, .making, .where, making_mod.where_reviewed);
    defer shot.app.grab.deinit(std.testing.allocator);
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&shot.app, &sheet));
    const pane = draw_tabs.makingLayout(&shot.app, &sheet).?.list;
    const list: sheets.Rect = .{ .x = pane.x, .y = pane.y, .w = pane.w, .h = pane.h };
    try std.testing.expect(rowWith(&shot.grid, list, "waits on #9") != null);
    try std.testing.expect(rowWith(&shot.grid, list, "waits on 3") != null);
    try std.testing.expect(rowWith(&shot.grid, list, "waits on #10") == null);
}

test "Making's goal steps name the deepest open blocker of a chain, and count when a step has several" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"repo":"arena","title":"root","kind":"ticket","status":"todo","priority":"med","labels":[],"claimed_by":null,"branch":null,"blocked_by":[],"epic_id":null},
        \\{"id":2,"repo":"arena","title":"middle","kind":"ticket","status":"todo","priority":"med","labels":[],"claimed_by":null,"branch":null,"blocked_by":[1],"epic_id":null},
        \\{"id":3,"repo":"arena","title":"chained","kind":"ticket","status":"todo","priority":"med","labels":[],"claimed_by":null,"branch":null,"blocked_by":[2],"epic_id":9},
        \\{"id":4,"repo":"arena","title":"crowded","kind":"ticket","status":"todo","priority":"med","labels":[],"claimed_by":null,"branch":null,"blocked_by":[1,2],"epic_id":9},
        \\{"id":9,"repo":"arena","title":"a goal","kind":"epic","status":"todo","priority":"med","labels":[],"claimed_by":null,"branch":null,"blocked_by":[],"epic_id":null}],
        \\"plan":{"now":[],"next":[],"goals":[{"epic":9,"title":"a goal","total":2,"landed":0,"steps":[{"ticket":3,"state":"waiting","waits_on":[{"ticket":2}]},{"ticket":4,"state":"waiting","waits_on":[{"ticket":1},{"ticket":2}]}]}],
        \\"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var shot = try planGridOn(&board, 140, .making);
    defer shot.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(anyRow(&shot.grid, "waits on #1") != null);
    try std.testing.expect(anyRow(&shot.grid, "waits on 2") != null);
    try std.testing.expect(anyRow(&shot.grid, "waits on #2") == null);
}

test "a ref's cue keeps the ground the frame drew it on, and the inverse of a picked row" {
    var buf: [65536]u8 = undefined;
    var out: Writer = .fixed(&buf);
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"orchestrator":{"on":true,"running":true},"pulse":[
        \\{"at":"2026-11-29T19:08:00Z","ticket":9,"why":"","project":null,"what":"#8 to done, ◆ #12"},
        \\{"at":"2026-11-29T19:07:00Z","ticket":7,"why":"","project":null,"what":"#7 to done, ◆ #13"}]}
    );
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 140;
    app.top_tab = .pulse;
    try frame(&app, &out, .all);
    const drawn = out.buffered();
    for ([_][]const u8{ "◆ #12", "◆ #13" }) |text| {
        const cue = std.mem.lastIndexOf(u8, drawn, text) orelse return error.NoCue;
        const cue_sgr = drawn[std.mem.lastIndexOf(u8, drawn[0..cue], "\x1b[").?..cue];
        var at: ?@import("grab.zig").Ref = null;
        var it = app.grab.refIter();
        while (it.next()) |ref| if (std.mem.eql(u8, ref.text, text)) {
            at = ref;
        };
        const ref = at orelse return error.NoRef;
        const paint = @import("ground.zig").at(drawn[0..cue], ref.x, ref.y) orelse return error.NoGround;
        var want: [40]u8 = undefined;
        switch (paint.bg) {
            .rgb => |c| try std.testing.expect(std.mem.indexOf(u8, cue_sgr, try std.fmt.bufPrint(&want, "48;2;{d};{d};{d}", .{ c[0], c[1], c[2] })) != null),
            .idx => |n| try std.testing.expect(std.mem.indexOf(u8, cue_sgr, try std.fmt.bufPrint(&want, "48;5;{d}", .{n})) != null),
            .none => try std.testing.expect(std.mem.indexOf(u8, cue_sgr, "48;") == null),
        }
        try std.testing.expectEqual(paint.inverse, std.mem.indexOf(u8, cue_sgr, ";7") != null);
    }
}

/// Making on `board` with the pick on the first line of "for what", the panel having the keys.
fn makingPicked(board: *tickets.Board) !Shot {
    var shot = try planGridOn(board, 120, .making);
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&shot.app, &sheet));
    const home = &shot.app.home.?;
    home.plan_pick = while (home.plan_pick < sheet.n) : (home.plan_pick += 1) {
        const at = @import("draw_making.zig").pickedLine(&shot.app, &sheet) orelse continue;
        if (at.panel == .goals and at.line == 0) break home.plan_pick;
    } else return error.NoGoalsLine;
    var buf: [262144]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&shot.app, &out, shot.app.home.?);
    shot.grid = try bench.Grid.init(out.buffered());
    return shot;
}

test "Making's picked line is the pick's bar across its panel with a ▌ while the panel has the keys, and a raised bar with no ▌ once the list under has them" {
    var board = try tickets.Board.parse(std.testing.allocator, grid_board);
    defer board.deinit();
    const r = bench.roles();
    for ([_]bool{ false, true }) |deep| {
        var shot = if (deep) try planGridInto(&board, 120, .making, .goals, 0) else try makingPicked(&board);
        defer shot.app.grab.deinit(std.testing.allocator);
        var sheet: sheets.Sheet = undefined;
        try std.testing.expect(plan_ctl.planSheet(&shot.app, &sheet));
        const box = draw_tabs.makingLayout(&shot.app, &sheet).?.boxes[0];
        const y = box.y + 1;
        for (box.x + 1..box.x + box.w - 1) |x| try std.testing.expectEqual(if (deep) r.raised else r.pick, shot.grid.bgs[y][x]);
        try std.testing.expectEqual(@as(u21, if (deep) ' ' else '▌'), shot.grid.cps[y][box.x + 1]);
        try std.testing.expectEqual(r.panel, shot.grid.bgs[y + 1][box.x + 3]);
    }
}

test "gone into a line of where it is, for what keeps the goal the list is narrowed to raised, and no other row" {
    var board = try tickets.Board.parse(std.testing.allocator, grid_board);
    defer board.deinit();
    const r = bench.roles();
    var shot = try planGridHome(&board, 120, .{ .alone = false, .focus = .plan, .tab = .making, .deep = true, .deep_kind = .line, .deep_item = tabs.lineItem(.where, 0), .making_goal = 9 });
    defer shot.app.grab.deinit(std.testing.allocator);
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&shot.app, &sheet));
    const lay = draw_tabs.makingLayout(&shot.app, &sheet).?;
    const goals_at = std.mem.indexOfScalar(making_mod.Panel, &making_mod.panels, .goals).?;
    const b = lay.boxes[goals_at];
    const box: sheets.Rect = .{ .x = b.x, .y = b.y, .w = b.w, .h = b.h };
    const kept = rowWith(&shot.grid, box, "A second goal").?;
    try std.testing.expectEqual(r.raised, shot.grid.bgs[kept][box.x + 3]);
    try std.testing.expectEqual(@as(u21, ' '), shot.grid.cps[kept][box.x + 1]);
    const other = rowWith(&shot.grid, box, "menard goal").?;
    try std.testing.expectEqual(r.panel, shot.grid.bgs[other][box.x + 3]);
}

test "gone into a line of Making, one row of the list under is the pick's bar across the list with a ▌" {
    var board = try tickets.Board.parse(std.testing.allocator, grid_board);
    defer board.deinit();
    const r = bench.roles();
    var shot = try planGridInto(&board, 120, .making, .goals, 0);
    defer shot.app.grab.deinit(std.testing.allocator);
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&shot.app, &sheet));
    const list = draw_tabs.makingLayout(&shot.app, &sheet).?.list;
    var marked: usize = 0;
    for (list.y + 1..list.y + list.h - 1) |y| {
        const at: usize = if (shot.grid.cps[y][list.x + 1] == '▌') list.x + 1 else if (shot.grid.cps[y][list.x + 3] == '▌') list.x + 3 else continue;
        marked += 1;
        for (at..list.x + list.w - 1) |x| try std.testing.expectEqual(r.pick, shot.grid.bgs[y][x]);
    }
    try std.testing.expectEqual(@as(usize, 1), marked);
}

test "Making's needs-you line lists the human's items in the list, each with its mark and key, and the picked one's card says what it does" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"repo":"arena","title":"Aaa","short":"Aaa","status":"doing","phase":"held_human"}],
        \\"needs_you":[{"id":"ask:1","kind":"hold","ticket":1,"repo":"arena","text":"▲ arena #1 held: wants a look","about":"Held at the gate for a look.",
        \\"actions":[{"key":"l","label":"land","argv":["babylon","land","1"]}]}],
        \\"plan":{"now":[],"next":[],"ideas":[],"goals":[]}}
    );
    defer board.deinit();
    var shot = try planGridInto(&board, 140, .making, .where, making_mod.where_needs);
    defer shot.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(anyRow(&shot.grid, "needs you") != null);
    try std.testing.expect(anyRow(&shot.grid, "wants a look") != null);
    try std.testing.expect(anyRow(&shot.grid, "l land") != null);
    try std.testing.expect(anyRow(&shot.grid, "Held at the gate for a look.") != null);
}

test "Making narrowed to a goal says in the list's own title how many of all, and the goal" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"Aaa","short":"Aaa","status":"doing","phase":"building"},
        \\{"id":2,"repo":"arena","title":"Bbb","short":"Bbb","status":"doing","phase":"building"},
        \\{"id":10,"repo":"arena","kind":"epic","status":"doing","title":"goal A"},
        \\{"id":20,"repo":"arena","kind":"epic","status":"doing","title":"goal B"}],
        \\"plan":{"now":[],"next":[],"ideas":[],"goals":[
        \\{"epic":10,"title":"goal A","total":1,"landed":0,"steps":[{"ticket":1,"state":"building"}]},
        \\{"epic":20,"title":"goal B","total":1,"landed":0,"steps":[{"ticket":2,"state":"building"}]}]}}
    );
    defer board.deinit();
    var narrowed = try planGridHome(&board, 120, .{ .alone = false, .focus = .plan, .tab = .making, .deep = true, .deep_kind = .line, .deep_item = tabs.lineItem(.where, 2), .making_goal = 10 });
    defer narrowed.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(anyRow(&narrowed.grid, "building · 1 of 2 · ◆ goal A ") != null);
    var all = try planGridInto(&board, 120, .making, .where, 2);
    defer all.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(anyRow(&all.grid, "building · 2 ") != null);
    try std.testing.expect(anyRow(&all.grid, " of 2") == null);
}

test "a rail row's pick is the pick ground with a ▌ while the plan has the keys, raised with none once the column has them, and the panel when not picked" {
    var board = try tickets.Board.parse(std.testing.allocator, grid_board);
    defer board.deinit();
    const r = bench.roles();
    const row: sheets.Row = .{ .kind = .head, .text = "x" };
    const Case = struct { focus: @FieldType(model.HomeView, "focus"), lit: bool, cp: u21, bg: theme.RGB };
    const cases = [_]Case{
        .{ .focus = .plan, .lit = true, .cp = '▌', .bg = r.pick },
        .{ .focus = .orchestrator, .lit = true, .cp = ' ', .bg = r.raised },
        .{ .focus = .plan, .lit = false, .cp = ' ', .bg = r.panel },
    };
    for (cases) |c| {
        var app = homeApp(&board);
        defer app.grab.deinit(std.testing.allocator);
        app.term_w = 200;
        app.home.?.focus = c.focus;
        var buf: [4096]u8 = undefined;
        var w: Writer = .fixed(&buf);
        try draw_tabs.rowLine(&app, &w, r, row, 2, 1, 20, c.lit);
        const cell = try bench.probe(w.buffered(), 2, 1);
        try std.testing.expectEqual(c.cp, cell.cp);
        try std.testing.expectEqual(c.bg, cell.bg);
        try std.testing.expectEqual(c.bg, (try bench.probe(w.buffered(), 21, 1)).bg);
    }
}

const two_goals =
    \\{"tickets":[
    \\{"id":11,"repo":"arena","title":"alpha one","short":"alpha one","status":"doing","phase":"building","epic_id":1},
    \\{"id":12,"repo":"arena","title":"alpha two","short":"alpha two","status":"todo","epic_id":1},
    \\{"id":21,"repo":"arena","title":"beta one","short":"beta one","status":"todo","epic_id":2}],
    \\"plan":{"now":[{"ticket":11,"repo":"arena","title":"alpha one","state":"building"}],
    \\"next":[{"ticket":12,"repo":"arena","title":"alpha two","why":"","waits_on":[]},{"ticket":21,"repo":"arena","title":"beta one","why":"","waits_on":[{"ticket":12}]}],
    \\"goals":[{"epic":1,"title":"Alpha goal","total":2,"landed":0,"steps":[{"ticket":11,"state":"building"},{"ticket":12,"state":"next"}]},
    \\{"epic":2,"title":"Beta goal","total":1,"landed":0,"steps":[{"ticket":21,"state":"waiting","waits_on":[{"ticket":12}]}]}],
    \\"ideas":[],"made":[]}}
;

test "with two goals in Making's list each head is folded to one with what the goal is doing; with one it is open" {
    var board = try tickets.Board.parse(std.testing.allocator, two_goals);
    defer board.deinit();
    var both = try planGridInto(&board, 120, .making, .goals, 0);
    defer both.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(anyRow(&both.grid, "▸ ◆ Alpha goal") != null);
    try std.testing.expect(anyRow(&both.grid, "▸ ◆ Beta goal") != null);
    try std.testing.expect(anyRow(&both.grid, "1 building") != null);
    try std.testing.expect(anyRow(&both.grid, "1 waiting on #12") != null);
    // the list's own columns: the rollup beside it lists the picked goal's steps
    for (2..38) |y| try std.testing.expect(both.grid.find(y, 0, 68, "alpha two") == null);

    var one = try planGridInto(&board, 120, .making, .goals, 1);
    defer one.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(anyRow(&one.grid, "▾ ◆ Alpha goal") != null);
    try std.testing.expect(anyRow(&one.grid, "alpha two") != null);
}

test "a folded goal's line names each blocker with the steps that wait on it" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":31,"repo":"arena","title":"a","short":"a","status":"todo","epic_id":1},
        \\{"id":32,"repo":"arena","title":"b","short":"b","status":"todo","epic_id":1},
        \\{"id":33,"repo":"arena","title":"c","short":"c","status":"todo","epic_id":1},
        \\{"id":34,"repo":"arena","title":"d","short":"d","status":"todo","epic_id":1},
        \\{"id":41,"repo":"arena","title":"e","short":"e","status":"todo","epic_id":2}],
        \\"plan":{"now":[],"next":[],
        \\"goals":[{"epic":1,"title":"Alpha goal","total":4,"landed":0,"steps":[
        \\{"ticket":31,"state":"waiting","waits_on":[{"ticket":7}]},
        \\{"ticket":32,"state":"waiting","waits_on":[{"ticket":7}]},
        \\{"ticket":33,"state":"waiting","waits_on":[{"ticket":8}]},
        \\{"ticket":34,"state":"waiting","waits_on":[{"ticket":7}]}]},
        \\{"epic":2,"title":"Beta goal","total":1,"landed":0,"steps":[{"ticket":41,"state":"waiting","waits_on":[{"ticket":9}]}]}],
        \\"ideas":[],"made":[]}}
    );
    defer board.deinit();
    var both = try planGridInto(&board, 120, .making, .goals, 0);
    defer both.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(anyRow(&both.grid, "3 waiting on #7 · 1 on #8") != null);
    try std.testing.expect(anyRow(&both.grid, "1 waiting on #9") != null);
}

test "Want's tab says how many planning asks wait" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"backlog":[{"id":8,"repo":"arena","title":"idea epic","kind":"epic","status":"backlog","priority":"med","blocked_by":[]}],
        \\"needs_you":[{"id":"b","kind":"ask","ticket":8,"repo":"arena","text":"interview","question_list":[{"question":"Which?","options":["x","y"],"recommend":1}]}],
        \\"plan":{"now":[],"next":[],"goals":[],"ideas":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var shot = try planGridInto(&board, 140, .making, .goals, 0);
    defer shot.app.grab.deinit(std.testing.allocator);
    var found = false;
    for (0..38) |y| found = found or shot.grid.find(y, 0, 120, "Want ◇ 1") != null;
    try std.testing.expect(found);
    var ls: making_mod.Lines = undefined;
    making_mod.lines(&board, .{}, .where, &ls);
    try std.testing.expectEqual(@as(usize, 0), ls.items[making_mod.where_needs].count);
    // the count's room is kept with none, and with ten, so no tab after Want moves
    const f = draw_tabs.frame(&shot.app, undefined);
    var quiet: draw_tabs.Frame = f;
    quiet.asks = 0;
    var many: draw_tabs.Frame = f;
    many.asks = 12;
    try std.testing.expectEqual(draw_tabs.tabAt(quiet, .making).x, draw_tabs.tabAt(f, .making).x);
    try std.testing.expectEqual(draw_tabs.tabAt(many, .making).x, draw_tabs.tabAt(f, .making).x);
}

const plans_board =
    \\{"tickets":[{"id":7,"repo":"arena","title":"build","kind":"ticket","status":"doing","priority":"med","blocked_by":[],"claimed_by":"%2","branch":"t7"},
    \\{"id":6,"repo":"arena","title":"plan garden","kind":"ticket","status":"doing","priority":"med","blocked_by":[],"labels":["plan"],"claimed_by":"%3","branch":"t6"}],
    \\"backlog":[{"id":8,"repo":"arena","title":"idea epic","kind":"epic","status":"backlog","priority":"med","blocked_by":[]}],
    \\"needs_you":[{"id":"a","kind":"interview","ticket":8,"repo":"arena","text":"interview","question_list":[{"question":"Which?","options":["x"],"recommend":1},{"question":"Why?","options":["y"],"recommend":1}]},
    \\{"id":"b","kind":"ask","ticket":7,"repo":"arena","text":"#7 asks: Blue?"},
    \\{"id":"c","kind":"ask","ticket":6,"repo":"arena","text":"#6 asks: Red?"}],
    \\"plan":{"now":[],"next":[],"goals":[],"ideas":[{"epic":4,"title":"garden","state":"planning","plan_ticket":6}],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
;

test "Want's window holds the planning asks, and the top bar's ▲ and Making's needs-you line hold the rest" {
    var board = try tickets.Board.parse(std.testing.allocator, plans_board);
    defer board.deinit();
    var want = try planGridHome(&board, 140, .{ .alone = false, .focus = .plan, .tab = .want });
    defer want.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(anyRow(&want.grid, "plans with you") != null);
    try std.testing.expect(anyRow(&want.grid, "#8 idea epic \u{b7} interview \u{b7} 2 questions") != null);
    try std.testing.expect(anyRow(&want.grid, "#6 plan garden \u{b7} ask") != null);
    try std.testing.expect(anyRow(&want.grid, "#7 build") == null);
    // Want opens on the window's first line, and its foot says what ⏎ does there (rule 1)
    try std.testing.expect(anyRow(&want.grid, "\u{23ce} its card") != null);
    try std.testing.expect(anyRow(&want.grid, "into the list") == null);
    try std.testing.expect(want.grid.find(0, 0, 120, "\u{25b2} 1") != null or want.grid.find(1, 0, 120, "\u{25b2} 1") != null);
    var making = try planGridHome(&board, 140, .{ .alone = false, .focus = .plan, .tab = .making });
    defer making.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(anyRow(&making.grid, "needs you \u{b7} 2 in Want") != null);
}

test "Want's window says it is empty in one dim line" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"now":[],"next":[],"goals":[],"ideas":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var want = try planGridHome(&board, 140, .{ .alone = false, .focus = .plan, .tab = .want });
    defer want.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(anyRow(&want.grid, "nothing to plan with you") != null);
}

test "a row whose ticket has an open ask carries ◆ asks" {
    var board = try tickets.Board.parse(std.testing.allocator, plans_board);
    defer board.deinit();
    var shot = try planGridInto(&board, 140, .want, .ideas, 1);
    defer shot.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(anyRow(&shot.grid, "garden") != null);
    try std.testing.expect(anyRow(&shot.grid, "\u{25c6} asks") != null);
}

test "a goal head picked in Making's list shows the goal's rollup, its steps by where they are" {
    var board = try tickets.Board.parse(std.testing.allocator, two_goals);
    defer board.deinit();
    var shot = try planGridInto(&board, 140, .making, .goals, 0);
    defer shot.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(anyRow(&shot.grid, "0 of 2 made") != null);
    // the card shares its column with the review pane, so it holds the groups that fit and says
    // how many lines it left out; the list's own rows say "building" with two spaces
    var grouped = false;
    for (2..38) |y| if (shot.grid.find(y, 70, 120, "building 1") != null) {
        grouped = true;
    };
    try std.testing.expect(grouped);
    try std.testing.expect(anyRow(&shot.grid, "… 2 more") != null);
}

test "a goal's rollup says why under its title: the first paragraph of the epic's body, on one line" {
    const json = try std.mem.replaceOwned(u8, std.testing.allocator, two_goals, "\"title\":\"Alpha goal\",", "\"title\":\"Alpha goal\",\"body\":\"So the human sees\\nwhy it exists.\\n\\nSecond paragraph stays out.\",");
    defer std.testing.allocator.free(json);
    var board = try tickets.Board.parse(std.testing.allocator, json);
    defer board.deinit();
    var shot = try planGridInto(&board, 140, .making, .goals, 0);
    defer shot.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(anyRow(&shot.grid, "So the human sees why it exists.") != null);
    try std.testing.expect(anyRow(&shot.grid, "Second paragraph") == null);
    try std.testing.expect(anyRow(&shot.grid, "0 of 2 made") != null);
}

test "a row's trailing facts are never sized text, and a Making panel's head is small text where the terminal sizes text and plain where it does not" {
    var board = try tickets.Board.parse(std.testing.allocator, two_goals);
    defer board.deinit();
    const small = "\x1b]66;n=7:d=10";
    for ([_]bool{ true, false }) |sized| {
        var app = homeApp(&board);
        defer app.grab.deinit(std.testing.allocator);
        app.term_w = 120;
        app.view_w = 120;
        app.view_h = 38;
        app.epoch = tickets.epochOf("2026-11-23T07:10:00Z").?;
        app.roles = bench.roles();
        app.sized_text = sized;
        const r = app.roles.?;
        var row_buf: [4096]u8 = undefined;
        var out: Writer = .fixed(&row_buf);
        try draw_tabs.rowLine(&app, &out, r, tabs.entryRow(board.plan().?, 11, null), 0, 0, 60, false);
        try std.testing.expect(std.mem.indexOf(u8, out.buffered(), small) == null);
        app.home = .{ .alone = false, .focus = .plan, .tab = .making, .deep = false };
        var frame_buf: [262144]u8 = undefined;
        var screen: Writer = .fixed(&frame_buf);
        try planView(&app, &screen, app.home.?);
        try std.testing.expectEqual(sized, std.mem.indexOf(u8, screen.buffered(), small ++ ":w=3:v=2;WHER\x07") != null);
    }
}

fn sizedFrame(board: *tickets.Board, sized: bool, line: usize, pick: usize, out: *Writer) !App {
    var app = homeApp(board);
    app.term_w = 120;
    app.view_w = 140;
    app.view_h = 38;
    app.epoch = tickets.epochOf("2026-11-23T07:10:00Z").?;
    app.roles = bench.roles();
    app.sized_text = sized;
    app.home = .{ .alone = false, .focus = .plan, .tab = .making, .deep = true, .deep_kind = .line, .deep_item = tabs.lineItem(.goals, line), .plan_pick = pick };
    try planView(&app, out, app.home.?);
    return app;
}

fn bigRun(bytes: []const u8, letters: []const u8) bool {
    var buf: [32]u8 = undefined;
    const run = std.fmt.bufPrint(&buf, ";{s}\x07", .{letters}) catch return false;
    const at = std.mem.indexOf(u8, bytes, run) orelse return false;
    const start = std.mem.lastIndexOf(u8, bytes[0..at], "\x1b]66;") orelse return false;
    return std.mem.startsWith(u8, bytes[start + 5 ..], "s=2");
}

test "where the terminal sizes text a picked ticket's card title is big and a folded goal's name is not, and none is big where it does not" {
    var board = try tickets.Board.parse(std.testing.allocator, two_goals);
    defer board.deinit();
    // each case is the first four letters of the one thing it shows big
    for ([_]struct { line: usize, pick: usize, letters: []const u8, big: bool }{
        .{ .line = 0, .pick = 0, .letters = "Beta", .big = false }, // two goals, folded: a list row, never sized
        .{ .line = 1, .pick = 1, .letters = "alph", .big = true }, // one goal open, a ticket picked: its card's title
        .{ .line = 1, .pick = 0, .letters = "alph", .big = false }, // the goal's head picked: no ticket's card
    }) |c| {
        for ([_]bool{ true, false }) |sized| {
            var buf: [262144]u8 = undefined;
            var out: Writer = .fixed(&buf);
            var app = try sizedFrame(&board, sized, c.line, c.pick, &out);
            defer app.grab.deinit(std.testing.allocator);
            try std.testing.expectEqual(sized and c.big, bigRun(out.buffered(), c.letters));
        }
    }
}

test "no sized text is drawn in Making's list, whichever row is picked, where the terminal sizes text" {
    const Diff = @import("diff.zig").Diff;
    const gpa = std.testing.allocator;
    var board = try tickets.Board.parse(gpa, two_goals);
    defer board.deinit();
    for ([_]struct { line: usize, pick: usize }{ .{ .line = 0, .pick = 0 }, .{ .line = 0, .pick = 1 }, .{ .line = 1, .pick = 0 }, .{ .line = 1, .pick = 1 } }) |c| {
        var d: Diff = .{ .gpa = gpa, .io = std.testing.io };
        defer d.deinit();
        defer bench.sized_tap = null;
        var cells: Writer.Allocating = .init(gpa);
        defer cells.deinit();
        d.begin();
        var app = try sizedFrame(&board, true, c.line, c.pick, &cells.writer);
        defer app.grab.deinit(gpa);
        // the panels' heads (row 5) are small capitals; under them the list's left columns have none,
        // and the card beside it still draws sized text. Some run is recorded, so the tap is live.
        try std.testing.expect(d.runs.items.len > 0);
        for (d.runs.items) |run| try std.testing.expect(run.y <= 5 or run.x >= 68);
    }
}

test "a panel's head is small capitals where the terminal sizes text, cut to its cells and whole for a title with a dot, and bold plain where it does not" {
    var board = try tickets.Board.parse(std.testing.allocator, two_goals);
    defer board.deinit();
    const r = bench.roles();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    var buf: [1024]u8 = undefined;
    for ([_]struct { title: []const u8, cells: usize, want: []const u8, tail: bool }{
        .{ .title = " Where it is ", .cells = 20, .want = "WHER\x07", .tail = true },
        .{ .title = " Where it is \u{b7} goal A ", .cells = 30, .want = "AL A\x07", .tail = true },
        .{ .title = " Where it is ", .cells = 7, .want = "WHER\x07", .tail = false },
    }) |c| {
        app.sized_text = true;
        var out: Writer = .fixed(&buf);
        try draw_tabs.panelHead(&app, &out, 2, 0, c.title, c.cells, r.text, r.panel);
        try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "\x1b]66;n=7:d=10:w=3:v=2;") != null);
        try std.testing.expect(std.mem.indexOf(u8, out.buffered(), c.want) != null);
        // the third run of "WHERE IT IS" is cut when the cells hold eight letters only
        try std.testing.expectEqual(c.tail, std.mem.indexOf(u8, out.buffered(), "; IS") != null);
    }
    app.sized_text = false;
    var plain: Writer = .fixed(&buf);
    try draw_tabs.panelHead(&app, &plain, 2, 0, " Where it is ", 20, r.text, r.panel);
    try std.testing.expect(std.mem.indexOf(u8, plain.buffered(), "\x1b]66;") == null);
    try std.testing.expect(std.mem.indexOf(u8, plain.buffered(), "Where it is") != null);
}

const split_goal =
    \\{"tickets":[
    \\{"id":11,"repo":"arena","title":"in arena","short":"in arena","status":"doing","phase":"building","epic_id":11},
    \\{"id":12,"repo":"babylon","title":"in babylon","short":"in babylon","status":"todo","epic_id":12},
    \\{"id":21,"repo":"arena","title":"beta one","short":"beta one","status":"todo","epic_id":2}],
    \\"plan":{"now":[{"ticket":11,"repo":"arena","title":"in arena","state":"building"}],
    \\"next":[{"ticket":12,"repo":"babylon","title":"in babylon","why":"","waits_on":[]},{"ticket":21,"repo":"arena","title":"beta one","why":"","waits_on":[]}],
    \\"goals":[{"epic":10,"title":"A goal split per repo","children":[11,12],"total":2,"landed":0,"steps":[{"ticket":11,"state":"building"},{"ticket":12,"state":"next"}]},
    \\{"epic":11,"title":"Arena part","goal":10,"children":[],"repo":"arena","total":1,"landed":0,"steps":[{"ticket":11,"state":"building"}]},
    \\{"epic":12,"title":"Babylon part","goal":10,"children":[],"repo":"babylon","total":1,"landed":0,"steps":[{"ticket":12,"state":"next"}]},
    \\{"epic":2,"title":"A rather long goal name that does not fit in the list at all, not even close","total":1,"landed":0,"steps":[{"ticket":21,"state":"next"}]}],
    \\"ideas":[],"made":[]}}
;

test "Making's up next list heads a goal once, with its child goal's ticket under it, and in next's order" {
    var board = try tickets.Board.parse(std.testing.allocator, making_mod.next_board);
    defer board.deinit();
    var shot = try planGridInto(&board, 120, .making, .where, making_mod.where_up_next);
    defer shot.app.grab.deinit(std.testing.allocator);
    var swim: usize = 0;
    var other: usize = 0;
    var heads: usize = 0;
    for (2..38) |y| {
        if (shot.grid.find(y, 0, 120, "\u{25c6} Swim") != null) {
            swim = y;
            heads += 1;
        }
        if (shot.grid.find(y, 0, 120, "\u{25c6} Other") != null) other = y;
    }
    try std.testing.expectEqual(@as(usize, 1), heads);
    try std.testing.expect(swim != 0 and other != 0 and swim < other);
}

test "Making's where-it-is has a waiting line for a ticket another holds, and the head says idle for the rest" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"Free","status":"todo","phase":"up_next","blocked_by":[]},
        \\{"id":2,"repo":"arena","title":"Held","status":"todo","phase":"up_next","blocked_by":[1]},
        \\{"id":3,"repo":"arena","title":"Built","status":"doing","phase":"building","claimed_by":"%1"}
        \\],"plan":{"now":[{"ticket":3,"repo":"arena","title":"Built","state":"building"}],"next":[],"goals":[],"ideas":[],"made":[]}}
    );
    defer board.deinit();
    var shot = try planGridInto(&board, 120, .making, .where, making_mod.where_waiting);
    defer shot.app.grab.deinit(std.testing.allocator);
    const line = anyRow(&shot.grid, "waiting").?;
    try std.testing.expect(shot.grid.find(line, 0, 120, "1") != null);
    try std.testing.expect(anyRow(&shot.grid, "idle 1") != null);
    try std.testing.expect(anyRow(&shot.grid, "waiting 1") == null);
    try std.testing.expect(anyRow(&shot.grid, "Held") != null);
}

test "Making's up next list draws each goal of a three-level tree once, the split under its parent" {
    var board = try tickets.Board.parse(std.testing.allocator, making_mod.deep_board);
    defer board.deinit();
    var shot = try planGridInto(&board, 120, .making, .where, making_mod.where_up_next);
    defer shot.app.grab.deinit(std.testing.allocator);
    var top: usize = 0;
    var cee: usize = 0;
    var split: usize = 0;
    var dee: usize = 0;
    var tops: usize = 0;
    var cees: usize = 0;
    for (2..38) |y| {
        if (shot.grid.find(y, 0, 120, "\u{25c6} Topg") != null) {
            top = y;
            tops += 1;
        }
        if (shot.grid.find(y, 0, 120, "\u{25c6} Ceeg") != null) {
            cee = y;
            cees += 1;
        }
        if (shot.grid.find(y, 0, 120, "\u{25c6} Splitg") != null) split = y;
        if (shot.grid.find(y, 0, 120, "\u{25c6} Deeg") != null) dee = y;
    }
    try std.testing.expectEqual(@as(usize, 1), tops);
    try std.testing.expectEqual(@as(usize, 1), cees);
    try std.testing.expect(top != 0 and cee != 0 and split != 0 and dee != 0);
    try std.testing.expect(top < cee and cee < split and split < dee);
}

test "Making's list heads every goal at one size and nests a goal split per repo under one parent line with its repo chips" {
    var board = try tickets.Board.parse(std.testing.allocator, split_goal);
    defer board.deinit();
    var shot = try planGridInto(&board, 120, .making, .goals, 0);
    defer shot.app.grab.deinit(std.testing.allocator);
    // the goals panel above names it too: the list's lines are the last of each name
    var parents: usize = 0;
    var parent: usize = 0;
    for (2..38) |y| if (shot.grid.find(y, 0, 120, "\u{25c6} A goal split per repo") != null) {
        parents += 1;
        parent = y;
    };
    try std.testing.expectEqual(@as(usize, 1), parents);
    var arena: usize = 0;
    var babylon: usize = 0;
    var long: usize = 0;
    for (2..38) |y| {
        if (shot.grid.find(y, 0, 120, "\u{25c6} Arena part") != null) arena = y;
        if (shot.grid.find(y, 0, 120, "\u{25c6} Babylon part") != null) babylon = y;
        if (shot.grid.find(y, 0, 120, "\u{25c6} A rather long goal name") != null) long = y;
    }
    try std.testing.expect(arena != 0 and babylon != 0 and long != 0);
    try std.testing.expect(parent < arena and arena < babylon);
    // a child is indented past its parent's mark and carries its repo
    try std.testing.expect(shot.grid.find(arena, 0, 120, "  ◆ Arena part") != null);
    try std.testing.expect(shot.grid.find(babylon, 0, 120, "babylon") != null);
    // a name too long for the row is cut with its mark, and its summary is on the row under it
    try std.testing.expect(shot.grid.find(long + 1, 0, 120, "next #21") != null);
    try std.testing.expect(shot.grid.find(long, 0, 120, "not even close") == null);
}

test "a parent goal draws a chip per repo under it with its landed and total, takes its first repo's hue, and a leaf draws none" {
    var board = try tickets.Board.parse(std.testing.allocator, split_goal);
    defer board.deinit();
    const r = bench.roles();
    const goals = board.plan().?.goals;
    var buf: [1024]u8 = undefined;
    var out: Writer = .fixed(&buf);
    const taken = try draw_mod.goalChips(&out, r, &board, goals[0], 80, 40, 3);
    // two chips of 9 cells and a gap before each
    try std.testing.expectEqual(@as(usize, 20), taken);
    const drawn = out.buffered();
    const arena = std.mem.indexOf(u8, drawn, draw_mod.repo_glyphs[0] ++ "  0/ 1") orelse return error.TestUnexpectedResult;
    const babylon = std.mem.indexOf(u8, drawn, draw_mod.repo_glyphs[1] ++ "  0/ 1") orelse return error.TestUnexpectedResult;
    try std.testing.expect(arena < babylon);
    var leaf_out: Writer = .fixed(&buf);
    try std.testing.expectEqual(@as(usize, 0), try draw_mod.goalChips(&leaf_out, r, &board, goals[1], 80, 40, 3));
    try std.testing.expectEqual(@as(usize, 0), leaf_out.buffered().len);
    // too little room for the second chip drops it, not the first
    var tight: Writer = .fixed(&buf);
    try std.testing.expectEqual(@as(usize, 10), try draw_mod.goalChips(&tight, r, &board, goals[0], 80, 12, 3));
    try std.testing.expectEqual(r.repo[0], draw_mod.goalHue(&board, r, goals[0]));
}

test "Making's parent line and the goals panel's draw the repo chips of the goal's leaves" {
    var board = try tickets.Board.parse(std.testing.allocator, split_goal);
    defer board.deinit();
    var shot = try planGridInto(&board, 120, .making, .goals, 0);
    defer shot.app.grab.deinit(std.testing.allocator);
    var lines: usize = 0;
    for (2..38) |y| if (shot.grid.find(y, 0, 120, "A goal split per repo") != null) {
        lines += 1;
        try std.testing.expect(shot.grid.find(y, 0, 120, draw_mod.repo_glyphs[0] ++ "  0/ 1") != null);
        try std.testing.expect(shot.grid.find(y, 0, 120, draw_mod.repo_glyphs[1] ++ "  0/ 1") != null);
    };
    // the panel's line and the list's parent line
    try std.testing.expectEqual(@as(usize, 2), lines);
}

test "Plan's head draws the landings chip with the hours as blocks once the board has landed_hourly, and the plain count without" {
    const with = try planHeadDrawn("\"landed_hourly\":{\"arena\":[0,0,1,2,3,4,5],\"babylon\":[0,0,0,0,0,1,1]},");
    defer std.testing.allocator.free(with);
    try std.testing.expect(std.mem.indexOf(u8, with, "✓   7 today ▁▃▄▅▇█") != null);
    const without = try planHeadDrawn("");
    defer std.testing.allocator.free(without);
    try std.testing.expect(std.mem.indexOf(u8, without, "✓ 7 today") != null);
    try std.testing.expect(std.mem.indexOf(u8, without, "▁") == null);
}

fn planHeadDrawn(field: []const u8) ![]u8 {
    const json = try std.fmt.allocPrint(std.testing.allocator,
        \\{{"tickets":[],"needs_you":[],{s}"plan":{{"now":[],"next":[],"landed_today":{{"count":7,"newest":[]}}}}}}
    , .{field});
    defer std.testing.allocator.free(json);
    var board = try tickets.Board.parse(std.testing.allocator, json);
    defer board.deinit();
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.roles = bench.roles();
    app.statusline = true;
    app.home = .{ .alone = false, .focus = .plan };
    app.side_folded = true;
    app.term_w = 160;
    app.view_w = 160;
    var buf: [1 << 17]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    return std.testing.allocator.dupe(u8, out.buffered());
}

test "the a picker draws landed/total for a goal and none for a repo's loose ends" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":9,"repo":"arena","kind":"epic","loose":true,"status":"doing","title":"arena loose ends"},
        \\{"id":8,"repo":"arena","kind":"epic","status":"doing","title":"Ship"},
        \\{"id":1,"repo":"arena","status":"todo","title":"stepped","epic_id":8},
        \\{"id":2,"repo":"arena","status":"todo","title":"one-off","epic_id":9},
        \\{"id":3,"repo":"arena","status":"todo","title":"unplaced"}],
        \\"plan":{"now":[],"next":[],
        \\"goals":[
        \\{"epic":9,"title":"arena loose ends","total":3,"landed":2,"steps":[{"ticket":2,"state":"next"}]},
        \\{"epic":8,"title":"Ship","total":5,"landed":4,"steps":[{"ticket":1,"state":"next"}]}],"ideas":[]}}
    );
    defer board.deinit();
    var shot = try planGridHome(&board, 140, .{ .alone = false, .focus = .plan, .tab = .making, .into = 3 });
    defer shot.app.grab.deinit(std.testing.allocator);
    const g = shot.grid;
    // the picker is drawn over Making, whose own rows keep their counts: look inside the picker only
    const box = @import("win_into.zig").rect(&shot.app).?;
    var ship = false;
    var loose = false;
    for (box.y..box.y + box.h) |y| {
        if (g.find(y, box.x, box.x + box.w, "#8 Ship") != null) {
            ship = true;
            try std.testing.expect(g.find(y, box.x, box.x + box.w, "4/5") != null);
        }
        if (g.find(y, box.x, box.x + box.w, "#9 arena loose ends") != null) {
            loose = true;
            try std.testing.expect(g.find(y, box.x, box.x + box.w, "2/3") == null);
        }
    }
    try std.testing.expect(ship and loose);
}

test "a repo's loose ends is drawn after the goals with no count and no bar, and no goal heading is drawn" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":9,"repo":"arena","kind":"epic","loose":true,"status":"doing","title":"arena loose ends"},
        \\{"id":8,"repo":"arena","kind":"epic","status":"doing","title":"Ship"},
        \\{"id":1,"repo":"arena","status":"todo","title":"stepped","epic_id":8},
        \\{"id":2,"repo":"arena","status":"todo","title":"one-off","epic_id":9}],
        \\"plan":{"now":[],"next":[
        \\{"ticket":1,"repo":"arena","title":"stepped","why":"","waits_on":[]},
        \\{"ticket":2,"repo":"arena","title":"one-off","why":"","waits_on":[]}],
        \\"goals":[
        \\{"epic":9,"title":"arena loose ends","total":1,"landed":0,"steps":[{"ticket":2,"state":"next"}]},
        \\{"epic":8,"title":"Ship","total":1,"landed":0,"steps":[{"ticket":1,"state":"next"}]}],"ideas":[]}}
    );
    defer board.deinit();
    var shot = try planGrid(&board, 140);
    defer shot.app.grab.deinit(std.testing.allocator);
    const g = shot.grid;
    var ship: ?usize = null;
    var loose: ?usize = null;
    // the list's heads are under its title row; the panel line of each goal is above it
    for (14..40) |y| {
        if (ship == null and g.find(y, 0, 79, "\u{25c6} Ship") != null) ship = y;
        if (loose == null and g.find(y, 0, 79, "\u{25c7} arena loose ends") != null) loose = y;
    }
    try std.testing.expect(ship != null and loose != null and loose.? > ship.?);
    try std.testing.expect(g.find(loose.?, 0, 79, "0/1") == null);
    try std.testing.expect(g.find(loose.?, 0, 79, "\u{2500}\u{2500}") == null);
    try std.testing.expect(g.find(ship.?, 0, 79, "0/1") != null);
    var panel_line: ?usize = null;
    for (0..14) |y| if (g.find(y, 0, 65, "arena loose ends") != null) {
        panel_line = y;
        break;
    };
    try std.testing.expect(panel_line != null);
    for (0..65) |x| try std.testing.expect(g.find(panel_line.?, x, x + 1, "0") == null and g.find(panel_line.?, x, x + 1, "1") == null);
    for (0..40) |y| try std.testing.expect(g.find(y, 0, 120, "no goal") == null);
}

test "a look with no doc draws its question and its reminder, not a bare \"look at:\", and names no asker" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":2888,"repo":"arena","title":"t","status":"doing","claimed_by":"%12","ask":{"id":374,"question":"Rule on its open comments"}}],
        \\"needs_you":[
        \\{"id":"ask:374","kind":"look","ticket":2888,"repo":"arena","text":"▲ #2888 arena  look at:  (reminded)","doc":null,
        \\ "about":"Its session asks you to read something before it goes on.",
        \\ "actions":[{"key":"c","label":"change","argv":null,"needs":"words"}]}],
        \\"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    const need = board.needsYou()[0];
    try std.testing.expect(std.mem.indexOf(u8, need.text, "look at:") == null);
    try std.testing.expect(std.mem.indexOf(u8, need.text, "Rule on its open comments") != null);
    try std.testing.expect(std.mem.indexOf(u8, need.text, "comments (reminded)") != null);
    try std.testing.expect(std.mem.indexOf(u8, need.about, "Its session") == null);
    try std.testing.expect(std.mem.indexOf(u8, need.about, "nothing is named to read") != null);
    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 80;
    app.view_w = 80;
    app.view_h = 40;
    app.roles = bench.roles();
    app.home = inNeeds();
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    var buf: [65536]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try win_move.paint(&app, &out, bench.roles(), &sheet, sheet.span(.rail).start, 0, 0, 70, false);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "Rule on its open") != null);
    try std.testing.expect(std.mem.indexOf(u8, out.buffered(), "look at:") == null);
}

const lanes_board =
    \\{"tickets":[],"projects":[{"name":"Ficciones","repos":["arena","babylon"],"flow":"lanes"},{"name":"aleph","repos":["menard"],"flow":"next"}],
    \\"plan":{"now":[],"goals":[{"epic":20,"title":"swimlanes","short":"swimlanes","landed":3,"total":22,"steps":[]},
    \\{"epic":1,"title":"Ficciones fixes","short":"fixes","landed":0,"total":0,"steps":[]}],
    \\"next":[{"ticket":1241,"repo":"menard","title":"the page reader","why":"","set_by":"orchestrator","waits_on":[]}],
    \\"lanes":[
    \\{"goal":1,"short":"fixes","title":"Fixes","fixes":true,"landed":0,"total":0,"items":[],"fix":[]},
    \\{"goal":20,"short":"swimlanes","title":"swimlanes","stop_after":2890,"landed":3,"total":22,
    \\ "fix":[{"ticket":2903,"kind":"ticket","repo":"babylon","short":"board key's name","role":"fix","stage":"fixing review of #2877"}],
    \\ "items":[
    \\ {"ticket":2873,"kind":"stack","repo":"babylon","short":"lanes model","role":"build","step":"2 of 5","stage":"building #2878"},
    \\ {"ticket":2875,"kind":"stack","repo":"arena","short":"lanes Planning","role":"prepare","try_first":true,"stage":"preparing"},
    \\ {"ticket":2890,"kind":"ticket","repo":"babylon","short":"the switch","role":"waiting"},
    \\ {"ticket":2895,"kind":"ticket","repo":"menard","short":"in the shell","role":"held","why":"stop line"}]}],
    \\"unplaced":{"arena":[{"ticket":2904,"short":"lane head click"}]}}}
;

/// The row of the grid that has `needle`, in the whole width.
fn lanesRow(g: *const bench.Grid, needle: []const u8) !usize {
    return rowWith(g, .{ .x = 0, .y = 0, .w = 120, .h = 40 }, needle) orelse error.NotDrawn;
}

test "Want on lanes lists the planning asks in a strip over the lanes, and a click on one opens its card" {
    const json = try std.mem.replaceOwned(u8, std.testing.allocator, lanes_board, "{\"tickets\":[],", "{\"tickets\":[],\"backlog\":[{\"id\":8,\"repo\":\"arena\",\"title\":\"idea epic\",\"kind\":\"epic\",\"status\":\"backlog\",\"priority\":\"med\",\"blocked_by\":[]}],\"needs_you\":[{\"id\":\"a\",\"kind\":\"interview\",\"ticket\":8,\"repo\":\"arena\",\"text\":\"interview\",\"question_list\":[{\"question\":\"Which?\",\"options\":[\"x\"],\"recommend\":1}]}],");
    defer std.testing.allocator.free(json);
    var board = try tickets.Board.parse(std.testing.allocator, json);
    defer board.deinit();
    var shot = try planGridOn(&board, 120, .want);
    defer shot.app.grab.deinit(std.testing.allocator);
    const ask_row = try lanesRow(&shot.grid, "#8 idea epic \u{b7} interview \u{b7} 1 question");
    try std.testing.expect(ask_row < try lanesRow(&shot.grid, "\u{25c6} swimlanes"));
}

test "a lane card whose ticket has an open ask carries ◆ asks, and one without does not" {
    const json = try std.mem.replaceOwned(u8, std.testing.allocator, lanes_board, "{\"tickets\":[],", "{\"tickets\":[],\"needs_you\":[{\"id\":\"a\",\"kind\":\"ask\",\"ticket\":2873,\"repo\":\"babylon\",\"text\":\"Which?\",\"actions\":[]}],");
    defer std.testing.allocator.free(json);
    var board = try tickets.Board.parse(std.testing.allocator, json);
    defer board.deinit();
    var shot = try planGridOn(&board, 120, .want);
    defer shot.app.grab.deinit(std.testing.allocator);
    const asked = try lanesRow(&shot.grid, "#2873");
    try std.testing.expect(shot.grid.find(asked, 0, 120, "\u{25c6} asks") != null);
    const plain = try lanesRow(&shot.grid, "#2875");
    try std.testing.expect(shot.grid.find(plain, 0, 120, "\u{25c6} asks") == null);
}

test "Want on lanes draws a lane's head in its frame with its count, and the fixes lane as one clean column" {
    var board = try tickets.Board.parse(std.testing.allocator, lanes_board);
    defer board.deinit();
    var shot = try planGridOn(&board, 120, .want);
    defer shot.app.grab.deinit(std.testing.allocator);
    const g = shot.grid;
    const head = try lanesRow(&g, "◆ swimlanes");
    const at = g.find(head, 0, 120, "◆ swimlanes").?;
    // the head sits in the box's top border, and its count is on the same row
    try std.testing.expectEqual(@as(u21, '╭'), g.cps[head][at - 3]);
    try std.testing.expect(g.find(head, at, 120, "3/22 13%") != null);
    try std.testing.expect(g.find(head, 0, at, "◆ fixes") != null);
    const clean = try lanesRow(&g, "clean");
    try std.testing.expect(clean > head);
    try std.testing.expect(g.find(try lanesRow(&g, "Ficciones"), 0, 120, "on lanes · 2 lanes") != null);
    for ([_][]const u8{ "will start", "backlog", "ideas" }) |old| try std.testing.expect(anyRow(&g, old) == null);
}

test "Want on lanes marks each card by its role, the stack's step and the try-first flag" {
    var board = try tickets.Board.parse(std.testing.allocator, lanes_board);
    defer board.deinit();
    var shot = try planGridOn(&board, 120, .want);
    defer shot.app.grab.deinit(std.testing.allocator);
    const g = shot.grid;
    const building = try lanesRow(&g, "#2873");
    const at = g.find(building, 0, 120, "#2873").?;
    try std.testing.expectEqual(@as(u21, '◐'), g.cps[building][at - 2]);
    try std.testing.expect(g.find(building, at, 120, "▣ 2 of 5") != null);
    const preparing = try lanesRow(&g, "#2875");
    try std.testing.expectEqual(@as(u21, '◔'), g.cps[preparing][g.find(preparing, 0, 120, "#2875").? - 2]);
    try std.testing.expect(g.find(preparing, 0, 120, "⚑") != null);
    const held = try lanesRow(&g, "#2895");
    try std.testing.expectEqual(@as(u21, '⊘'), g.cps[held][g.find(held, 0, 120, "#2895").? - 2]);
    try std.testing.expect(g.find(held + 1, 0, 120, "held: stop line") != null);
}

test "Want on lanes draws the fix slot above the plan, and the stop rule after the stop item" {
    var board = try tickets.Board.parse(std.testing.allocator, lanes_board);
    defer board.deinit();
    var shot = try planGridOn(&board, 120, .want);
    defer shot.app.grab.deinit(std.testing.allocator);
    const g = shot.grid;
    const stop_line = try lanesRow(&g, "stop after #2890");
    const fix_rule = try lanesRow(&g, "┄ fix ┄");
    const fix_card = try lanesRow(&g, "#2903");
    const plan_rule = try lanesRow(&g, "┄ plan ┄");
    try std.testing.expect(stop_line < fix_rule and fix_rule < fix_card and fix_card < plan_rule);
    try std.testing.expectEqual(@as(u21, '◬'), g.cps[fix_card][g.find(fix_card, 0, 120, "#2903").? - 2]);
    const stop_rule = try lanesRow(&g, "╌ stop ╌");
    try std.testing.expect(stop_rule > try lanesRow(&g, "#2890") and stop_rule < try lanesRow(&g, "#2895"));
}

test "Want on lanes draws a project on next as a column after the lanes, and the unplaced as the last" {
    var board = try tickets.Board.parse(std.testing.allocator, lanes_board);
    defer board.deinit();
    var shot = try planGridOn(&board, 120, .want);
    defer shot.app.grab.deinit(std.testing.allocator);
    const g = shot.grid;
    const next_row = try lanesRow(&g, "aleph · next");
    try std.testing.expectEqual(@as(u21, '╭'), g.cps[next_row][g.find(next_row, 0, 120, "aleph · next").? - 2]);
    try std.testing.expect(g.find(try lanesRow(&g, "Ficciones"), 0, 120, "▸ aleph · next") == null);

    var few = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"projects":[{"name":"Ficciones","repos":["arena"],"flow":"lanes"},{"name":"aleph","repos":["menard"],"flow":"next"}],
        \\"plan":{"now":[],"goals":[],"next":[
        \\{"ticket":1241,"repo":"menard","title":"the page reader","set_by":"orchestrator"},
        \\{"ticket":1244,"repo":"menard","title":"a contents page","set_by":"orchestrator"}],
        \\"lanes":[{"goal":1,"short":"fixes","title":"Fixes","fixes":true,"items":[],"fix":[]},
        \\{"goal":20,"short":"swimlanes","title":"swimlanes","items":[{"ticket":2873,"repo":"arena","short":"lanes model","role":"build"}],"fix":[]}]}}
    );
    defer few.deinit();
    var two = try planGridOn(&few, 120, .want);
    defer two.app.grab.deinit(std.testing.allocator);
    const row = try lanesRow(&two.grid, "aleph · next");
    try std.testing.expectEqual(@as(u21, '╭'), two.grid.cps[row][two.grid.find(row, 0, 120, "aleph · next").? - 2]);
    const first = try lanesRow(&two.grid, "#1241");
    try std.testing.expect(two.grid.find(first, 0, 120, "1 #1241 the page reader") != null);
    try std.testing.expect(two.grid.find(try lanesRow(&two.grid, "#1244"), 0, 120, "2 #1244") != null);
}

test "Making's for what says where a lane is, after its goal's name" {
    var board = try tickets.Board.parse(std.testing.allocator, lanes_board);
    defer board.deinit();
    var shot = try planGridOn(&board, 120, .making);
    defer shot.app.grab.deinit(std.testing.allocator);
    const g = shot.grid;
    const row = try lanesRow(&g, "swimlanes");
    try std.testing.expect(g.find(row, 0, 120, "◐ building #2873") != null);
    // the lanes' order, the fixes lane first though its goal is last among the plan's
    const fixes = try lanesRow(&g, "fixes");
    try std.testing.expect(fixes < row);
    try std.testing.expect(g.find(fixes, 0, 120, "clean") != null);
}

test "a board with a project on next and no lanes keeps Want as it was, with its ideas, and its keys do not move a lane pick" {
    const next_only =
        \\{"tickets":[],"projects":[{"name":"aleph","repos":["menard"],"flow":"next"}],
        \\"plan":{"now":[],"goals":[],"next":[{"ticket":1241,"repo":"menard","title":"the page reader","set_by":"orchestrator"}],"lanes":[]}}
    ;
    var board = try tickets.Board.parse(std.testing.allocator, next_only);
    defer board.deinit();
    var shot = try planGridOn(&board, 120, .want);
    defer shot.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(!draw_lanes.on(&shot.app));
    try std.testing.expect(anyRow(&shot.grid, "ideas") != null);
    try std.testing.expect(anyRow(&shot.grid, "to place") == null);
    for ([_][]const u8{ "j", "k", "h", "l" }) |key| try plan_ctl.planKey(&shot.app, key);
    try std.testing.expectEqual(sheets.LanePick{}, shot.app.home.?.lanePick());
}

test "on the lanes board h and l move the pick between lanes and j k down and up a lane, where no lanes keep h and l as they are" {
    var board = try tickets.Board.parse(std.testing.allocator, lanes_board);
    defer board.deinit();
    var shot = try planGridOn(&board, 120, .want);
    defer shot.app.grab.deinit(std.testing.allocator);
    const app = &shot.app;
    try plan_ctl.planKey(app, "l");
    try std.testing.expectEqual(sheets.LanePick{ .lane = 1, .index = 0 }, app.home.?.lanePick());
    try plan_ctl.planKey(app, "j");
    try plan_ctl.planKey(app, "j");
    try std.testing.expectEqual(sheets.LanePick{ .lane = 1, .index = 2 }, app.home.?.lanePick());
    try plan_ctl.planKey(app, "h");
    try std.testing.expectEqual(sheets.LanePick{ .lane = 0, .index = 0 }, app.home.?.lanePick());
    try plan_ctl.planKey(app, "k");
    try std.testing.expectEqual(sheets.LanePick{ .lane = 0, .index = 0 }, app.home.?.lanePick());

    var none = try tickets.Board.parse(std.testing.allocator, "{\"tickets\":[],\"plan\":{\"now\":[],\"goals\":[],\"next\":[],\"lanes\":[]}}");
    defer none.deinit();
    var plain = try planGridOn(&none, 120, .want);
    defer plain.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(!draw_lanes.on(&plain.app));
    try std.testing.expect(anyRow(&plain.grid, "ideas") != null);
    const was = plain.app.home.?.plan_pick;
    try plan_ctl.planKey(&plain.app, "l");
    try std.testing.expect(plain.app.home.?.plan_pick != was);
    try std.testing.expectEqual(sheets.LanePick{}, plain.app.home.?.lanePick());
}

const place_board =
    \\{"tickets":[],"backlog":[{"id":7,"repo":"arena","title":"someday card","status":"backlog"}],
    \\"projects":[{"name":"Ficciones","repos":["arena"],"flow":"lanes"}],
    \\"plan":{"now":[],"goals":[],"next":[],
    \\"ideas":[{"epic":300,"title":"a kept idea","state":"idea"}],
    \\"lanes":[{"goal":20,"short":"swimlanes","title":"swimlanes","landed":0,"total":1,"fix":[],"items":[{"ticket":2873,"kind":"ticket","repo":"arena","short":"lanes model","role":"build"}]}],
    \\"unplaced":{"arena":[{"ticket":2904,"short":"lane head click"}]}}}
;

test "the to-place column lists unplaced, ideas and backlog, each under its heading, and each row is picked by key and by click" {
    var board = try tickets.Board.parse(std.testing.allocator, place_board);
    defer board.deinit();
    var shot = try planGridOn(&board, 120, .want);
    defer shot.app.grab.deinit(std.testing.allocator);
    const app = &shot.app;
    const g = shot.grid;
    const unplaced = try lanesRow(&g, "#2904 lane head click");
    const ideas_head = try lanesRow(&g, "ideas");
    const idea = try lanesRow(&g, "◇ #300 a kept idea");
    const backlog_head = try lanesRow(&g, "backlog");
    const backlog = try lanesRow(&g, "#7 someday card");
    try std.testing.expect(unplaced < ideas_head and ideas_head + 1 == idea and idea < backlog_head and backlog_head + 1 == backlog);
    const col = g.find(unplaced, 0, 120, "#2904").?;
    try std.testing.expectEqual(col, g.find(idea, 0, 120, "◇").?);
    try std.testing.expectEqual(col, g.find(backlog, 0, 120, "#7").?);

    // columns: swimlanes (0), to place (1)
    try plan_ctl.planKey(app, "l");
    try std.testing.expectEqual(sheets.LanePick{ .lane = 1, .index = 0 }, app.home.?.lanePick());
    try std.testing.expectEqual(@as(?u32, null), draw_lanes.opens(app, app.home.?.lanePick()));
    const want = [_]u32{ 2904, 300, 7 };
    for (want, 1..) |id, index| {
        try plan_ctl.planKey(app, "j");
        try std.testing.expectEqual(sheets.LanePick{ .lane = 1, .index = index }, app.home.?.lanePick());
        try std.testing.expectEqual(@as(?u32, id), draw_lanes.opens(app, app.home.?.lanePick()));
    }
    try plan_ctl.planKey(app, "j");
    try std.testing.expectEqual(@as(usize, 3), app.home.?.lanePick().index);

    try std.testing.expect(try mouse.homeMouse(app, .{ .code = 0, .x = @intCast(col + 3), .y = @intCast(idea), .release = false }));
    try std.testing.expectEqual(sheets.LanePick{ .lane = 1, .index = 2 }, app.home.?.lanePick());
    try std.testing.expect(try mouse.homeMouse(app, .{ .code = 0, .x = @intCast(col + 3), .y = @intCast(backlog), .release = false }));
    try std.testing.expectEqual(sheets.LanePick{ .lane = 1, .index = 3 }, app.home.?.lanePick());

    // x on a backlog row asks why it closes; on an idea it withdraws it
    try plan_ctl.planKey(app, "x");
    try std.testing.expect(app.prompt != null);
    app.prompt = null;
    app.normal = true;
    app.home.?.setLanePick(.{ .lane = 1, .index = 2 });
    try plan_ctl.planKey(app, "x");
    try std.testing.expectEqual(@as(u32, 300), app.asking.?.id);
}

const next_board =
    \\{"tickets":[],"projects":[{"name":"Ficciones","repos":["arena"],"flow":"lanes"},{"name":"aleph","repos":["menard"],"flow":"next"}],
    \\"plan":{"now":[],"goals":[],"next":[
    \\{"ticket":1241,"repo":"menard","title":"the page reader","why":"","set_by":"orchestrator","waits_on":[]},
    \\{"ticket":1244,"repo":"menard","title":"contents page","why":"","set_by":"orchestrator","waits_on":[]}],
    \\"lanes":[{"goal":20,"short":"swimlanes","title":"swimlanes","landed":0,"total":1,"fix":[],"items":[{"ticket":2873,"kind":"ticket","repo":"arena","short":"lanes model","role":"build"}]}]}}
;

test "a next column's rows are picked by key and click, and x asks to drop the picked one" {
    var board = try tickets.Board.parse(std.testing.allocator, next_board);
    defer board.deinit();
    var shot = try planGridOn(&board, 120, .want);
    defer shot.app.grab.deinit(std.testing.allocator);
    const app = &shot.app;
    const g = shot.grid;
    const first = try lanesRow(&g, "1 #1241");
    const second = try lanesRow(&g, "2 #1244");
    try std.testing.expectEqual(first + 2, second);
    const col = g.find(first, 0, 120, "1 #1241").?;
    try plan_ctl.planKey(app, "l");
    try plan_ctl.planKey(app, "j");
    try plan_ctl.planKey(app, "j");
    try std.testing.expectEqual(sheets.LanePick{ .lane = 1, .index = 2 }, app.home.?.lanePick());
    try std.testing.expectEqual(@as(?u32, 1244), draw_lanes.opens(app, app.home.?.lanePick()));
    try std.testing.expect(try mouse.homeMouse(app, .{ .code = 0, .x = @intCast(col), .y = @intCast(first + 1), .release = false }));
    try std.testing.expectEqual(sheets.LanePick{ .lane = 1, .index = 1 }, app.home.?.lanePick());
    try plan_ctl.planKey(app, "x");
    try std.testing.expectEqual(@as(u32, 1241), app.asking.?.id);
}

const loose_board =
    \\{"tickets":[
    \\{"id":1241,"repo":"menard","title":"the page reader","kind":"ticket","status":"todo","priority":"med","blocked_by":[]},
    \\{"id":1250,"repo":"menard","title":"a todo in no next","kind":"ticket","status":"todo","priority":"med","blocked_by":[]},
    \\{"id":1251,"repo":"menard","title":"a waiting todo","kind":"ticket","status":"todo","priority":"med","blocked_by":[1250]},
    \\{"id":1252,"repo":"menard","title":"a parked one","kind":"ticket","status":"todo","priority":"med","blocked_by":[],"parked":{"why":"later"}},
    \\{"id":1253,"repo":"menard","title":"parked in next","kind":"ticket","status":"todo","priority":"med","blocked_by":[],"parked":{"why":"later"}},
    \\{"id":1260,"repo":"stray","title":"next in no project","kind":"ticket","status":"todo","priority":"med","blocked_by":[]},
    \\{"id":2873,"repo":"arena","title":"lanes model","kind":"ticket","status":"todo","priority":"med","blocked_by":[]}],
    \\"projects":[{"name":"Ficciones","repos":["arena"],"flow":"lanes"}],
    \\"plan":{"now":[],"goals":[],"next":[
    \\{"ticket":1241,"repo":"menard","title":"the page reader","why":"","set_by":"orchestrator","waits_on":[]},
    \\{"ticket":1253,"repo":"menard","title":"parked in next","why":"","set_by":"orchestrator","waits_on":[]},
    \\{"ticket":1260,"repo":"stray","title":"next in no project","why":"","set_by":"orchestrator","waits_on":[]}],
    \\"lanes":[{"goal":20,"short":"swimlanes","title":"swimlanes","landed":0,"total":1,"fix":[],"items":[{"ticket":2873,"kind":"ticket","repo":"arena","short":"lanes model","role":"build"}]}]}}
;

test "the to-place column also lists the todo, parked and next tickets no lane or column shows, each opened by its row" {
    var board = try tickets.Board.parse(std.testing.allocator, loose_board);
    defer board.deinit();
    var shot = try planGridOn(&board, 120, .want);
    defer shot.app.grab.deinit(std.testing.allocator);
    const app = &shot.app;
    const g = shot.grid;
    const todo_head = try lanesRow(&g, "todo, not in next");
    const todo = try lanesRow(&g, "#1250 a todo in no next");
    const waiting = try lanesRow(&g, "#1251 a waiting todo");
    const parked_head = try lanesRow(&g, "parked");
    const parked = try lanesRow(&g, "#1252 a parked one");
    const loose_head = try lanesRow(&g, "next, in no column");
    const loose = try lanesRow(&g, "#1241 the page reader");
    const mid = try lanesRow(&g, "#1253 parked in next");
    const last = try lanesRow(&g, "#1260 next in no project");
    try std.testing.expect(todo_head + 1 == todo and todo < waiting and waiting < parked_head and parked_head + 1 == parked and parked < loose_head and loose_head + 1 == loose and loose + 1 == mid and mid + 1 == last);

    // columns: swimlanes (0), to place (1)
    try plan_ctl.planKey(app, "l");
    const want = [_]u32{ 1250, 1251, 1252, 1241, 1253, 1260 };
    for (want, 1..) |id, index| {
        try plan_ctl.planKey(app, "j");
        try std.testing.expectEqual(sheets.LanePick{ .lane = 1, .index = index }, app.home.?.lanePick());
        try std.testing.expectEqual(@as(?u32, id), draw_lanes.opens(app, app.home.?.lanePick()));
    }
}

test "on the lanes board the keys that act on the plan's picked row do nothing, and the scope keys too" {
    var board = try tickets.Board.parse(std.testing.allocator, loose_board);
    defer board.deinit();
    var shot = try planGridOn(&board, 120, .want);
    defer shot.app.grab.deinit(std.testing.allocator);
    const app = &shot.app;
    app.home.?.plan_pick = 1;
    for ([_][]const u8{ ">", "<", "p", "w", "t", "b", "G", "H", "W", "d", "C", "Q", "F", "e", "a", "+", "y", "n", "z", "g", "[", "]" }) |key| {
        const before = app.home.?.plan_pick;
        try std.testing.expect(try plan_ctl.lanesKey(app, key));
        try std.testing.expect(app.asking == null and app.prompt == null);
        try std.testing.expectEqual(before, app.home.?.plan_pick);
    }
}

test "a parked ticket that is in next is one row in to place, under next, and not also under parked" {
    var board = try tickets.Board.parse(std.testing.allocator, loose_board);
    defer board.deinit();
    var shot = try planGridOn(&board, 120, .want);
    defer shot.app.grab.deinit(std.testing.allocator);
    var rows: usize = 0;
    for (0..38) |y| {
        if (shot.grid.find(y, 0, 120, "#1253 parked in next") != null) rows += 1;
    }
    try std.testing.expectEqual(@as(usize, 1), rows);
}

test "on the lanes board the right arrow moves the pick a column like l" {
    var board = try tickets.Board.parse(std.testing.allocator, loose_board);
    defer board.deinit();
    var shot = try planGridOn(&board, 120, .want);
    defer shot.app.grab.deinit(std.testing.allocator);
    const app = &shot.app;
    try std.testing.expect(try plan_ctl.lanesKey(app, "\x1b[C"));
    try std.testing.expectEqual(@as(usize, 1), app.home.?.lanePick().lane);
}

test "on the lanes board the leader menu's ticket items act on the lane-picked card" {
    var board = try tickets.Board.parse(std.testing.allocator, loose_board);
    defer board.deinit();
    var shot = try planGridOn(&board, 120, .want);
    defer shot.app.grab.deinit(std.testing.allocator);
    const app = &shot.app;
    app.home.?.setLanePick(.{ .lane = 0, .index = 1 });
    try std.testing.expectEqual(@as(?u32, 2873), draw_lanes.opens(app, app.home.?.lanePick()));

    var buf: [96]u8 = undefined;
    try std.testing.expectEqualStrings("#2873 lanes model", leader.title(app, .root, &buf));
    var out: [leader.max]menu.Item = undefined;
    for (leader.items(app, .ticket, &out)) |item| {
        if (std.mem.eql(u8, item.label, "Close") or std.mem.eql(u8, item.label, "Comment")) try std.testing.expect(!item.off);
        if (std.mem.eql(u8, item.label, "Move down")) try std.testing.expect(item.off);
    }
    try plan_ctl.planDo(app, plan_ctl.menu_press ++ "close");
    try std.testing.expectEqual(@as(u32, 2873), app.asking.?.id);
}

test "on the lanes board the leader menu runs nothing on the plan's hidden pick, and says why its items are off" {
    var board = try tickets.Board.parse(std.testing.allocator, loose_board);
    defer board.deinit();
    var shot = try planGridOn(&board, 120, .want);
    defer shot.app.grab.deinit(std.testing.allocator);
    const app = &shot.app;
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(app, &sheet));
    app.home.?.plan_pick = for (0..sheet.picks) |i| {
        if (std.mem.eql(u8, sheet.picked(i).?.text, "todo, not next")) break i;
    } else return error.NoTodoLine;

    var out: [leader.max]menu.Item = undefined;
    var downs: usize = 0;
    for (leader.items(app, .ticket, &out)) |item| {
        if (!std.mem.eql(u8, item.label, "Move down")) continue;
        downs += 1;
        try std.testing.expect(item.off);
    }
    try std.testing.expectEqual(@as(usize, 1), downs);
    for (leader.items(app, .session, &out)) |item| {
        if (!std.mem.eql(u8, item.label, "Go to its pane")) continue;
        try std.testing.expect(item.off);
    }

    for ([_][]const u8{ plan_ctl.menu_press ++ "enter", plan_ctl.menu_press ++ "card", plan_ctl.menu_press ++ "down", plan_ctl.menu_press ++ "into_goal" }) |press| {
        try plan_ctl.planDo(app, press);
        try std.testing.expect(draw_lanes.on(app));
        try std.testing.expect(app.asking == null and app.sentSaid() == null);
    }
}

test "Want on lanes, a card held over another draws a gap row where it will land, and none when nothing is held" {
    var board = try tickets.Board.parse(std.testing.allocator, lanes_board);
    defer board.deinit();
    var plain = try planGridOn(&board, 120, .want);
    defer plain.app.grab.deinit(std.testing.allocator);
    const row = try lanesRow(&plain.grid, "#2873");
    const col = plain.grid.find(row, 0, 120, "#2873").?;
    try std.testing.expect(plain.grid.find(row, 0, 120, "╌╌╌╌╌╌╌╌") == null);

    var app = homeApp(&board);
    defer app.grab.deinit(std.testing.allocator);
    app.term_w = 120;
    app.view_w = 120;
    app.view_h = 38;
    app.epoch = tickets.epochOf("2026-11-23T07:10:00Z").?;
    app.roles = bench.roles();
    app.home = .{ .alone = false, .focus = .plan, .tab = .want };
    app.side_folded = true;
    app.drag = .{ .card = .{ .lane = 0, .index = 1 } };
    app.pointer = .{ .x = @intCast(col), .y = @intCast(row) };
    var buf: [262144]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    const held = try bench.Grid.init(out.buffered());
    var hit: ?usize = null;
    for (row -| 1..row + 2) |y| if (held.find(y, 0, 120, "╌╌╌╌╌╌╌╌") != null) {
        hit = y;
    };
    try std.testing.expect(hit != null);
}

const linked_board =
    \\{"tickets":[{"id":2873,"repo":"babylon","title":"lanes model","status":"doing","body":"Part of the lanes stack.\n\nThe model first.\nThen the keys.\nNot shown fourth line.",
    \\"checks":[{"n":1,"text":"open Planning and see the lanes","result":"ok","said":""},{"n":2,"text":"second step","result":null,"said":""}],
    \\"ask":{"id":5,"question":"Which lane first?","options":["a","b"],"asked_at":"2026-11-23T07:00:00Z"},
    \\"comments":[
    \\{"run":"2026-11-23T06:00:00Z","kind":"must_change","state":"closed","author":"oldest","words":"the oldest words"},
    \\{"run":"2026-11-23T06:30:00Z","kind":"note","state":"open","author":"reviewer","words":"second words"},
    \\{"run":"2026-11-23T06:45:00Z","kind":"must_answer","state":"open","author":"reviewer","words":"third words\nand a second line"},
    \\{"run":"2026-11-23T07:00:00Z","kind":"note","state":"open","author":"human","words":"newest words"}]}],
    \\"projects":[{"name":"Ficciones","repos":["arena","babylon"],"flow":"lanes"}],
    \\"plan":{"now":[],"goals":[],"next":[],
    \\"lanes":[
    \\{"goal":20,"short":"alpha","title":"alpha","landed":0,"total":2,"items":[
    \\ {"ticket":2873,"kind":"ticket","repo":"babylon","short":"lanes model","role":"build","waits_on":[{"ticket":2900,"goal":30}],
    \\  "seams":[{"ticket":2910,"goal":30,"files":["lib/a.ex","lib/b.ex"]}]},
    \\ {"ticket":2874,"kind":"ticket","repo":"babylon","short":"alpha two","role":"waiting"}],"fix":[]},
    \\{"goal":30,"short":"beta","title":"beta","landed":0,"total":2,"items":[
    \\ {"ticket":2900,"kind":"ticket","repo":"arena","short":"beta one","role":"waiting"},
    \\ {"ticket":2910,"kind":"ticket","repo":"arena","short":"beta two","role":"waiting","waits_on":[{"ticket":2874,"goal":20}],"seams":[{"ticket":2873,"goal":20,"files":["lib/a.ex","lib/b.ex"]}]}],"fix":[]}],
    \\"unplaced":{}}}
;

test "Want on lanes draws a wait between neighbouring lanes as a triangle in the gutter, toward the lane it waits on" {
    var board = try tickets.Board.parse(std.testing.allocator, linked_board);
    defer board.deinit();
    var shot = try planGridHome(&board, 120, .{ .alone = false, .focus = .plan, .tab = .want, .lane_at = 0, .lane_place = 1 });
    defer shot.app.grab.deinit(std.testing.allocator);
    const g = shot.grid;
    const waits = try lanesRow(&g, "▸ waits #2900 ◆ beta");
    const x = g.find(waits, 0, 120, "▸ waits #2900").?;
    const beta = try lanesRow(&g, "◆ beta");
    const beta_x = g.find(beta, 0, 120, "◆ beta").? - 3;
    // the lane's right edge, then the gutter, then beta's box: the triangle sits in the gutter
    try std.testing.expectEqual(@as(u21, '▸'), g.cps[waits][beta_x - 1]);
    try std.testing.expect(beta_x - 1 > x);
    const back = try lanesRow(&g, "◂ waits #2874 ◆ alpha");
    try std.testing.expectEqual(@as(u21, '◂'), g.cps[back][beta_x - 1]);
    // no other row of the gutter has one
    var seen: usize = 0;
    for (0..38) |y| {
        if (g.cps[y][beta_x - 1] == '▸' or g.cps[y][beta_x - 1] == '◂') seen += 1;
    }
    try std.testing.expectEqual(@as(usize, 2), seen);
}

test "Want on lanes names a seam on both items, and the band lists every shared file" {
    var board = try tickets.Board.parse(std.testing.allocator, linked_board);
    defer board.deinit();
    var shot = try planGridHome(&board, 120, .{ .alone = false, .focus = .plan, .tab = .want, .lane_at = 0, .lane_place = 1 });
    defer shot.app.grab.deinit(std.testing.allocator);
    const g = shot.grid;
    var marks: usize = 0;
    for (0..38) |y| if (g.find(y, 0, 120, "⚠ seam #2873 lib/a.ex +1") != null or g.find(y, 0, 120, "⚠ seam #2910 lib/a.ex +1") != null) {
        marks += 1;
    };
    try std.testing.expectEqual(@as(usize, 2), marks);
    try std.testing.expect(anyRow(&g, "seams     #2910 lib/a.ex, lib/b.ex") != null);
}

test "Want on lanes: with an item picked, the item at the other end of its wait has the hover ground, and no card moves" {
    var board = try tickets.Board.parse(std.testing.allocator, linked_board);
    defer board.deinit();
    var picked = try planGridHome(&board, 120, .{ .alone = false, .focus = .plan, .tab = .want, .lane_at = 0, .lane_place = 1 });
    defer picked.app.grab.deinit(std.testing.allocator);
    var other = try planGridHome(&board, 120, .{ .alone = false, .focus = .plan, .tab = .want, .lane_at = 0, .lane_place = 2 });
    defer other.app.grab.deinit(std.testing.allocator);
    const row = try lanesRow(&picked.grid, "#2900");
    const at = picked.grid.find(row, 0, 120, "#2900").?;
    try std.testing.expect(!std.meta.eql(picked.grid.bgs[row][at], other.grid.bgs[row][at]));
    try std.testing.expectEqual(row, try lanesRow(&other.grid, "#2900"));
}

test "Want on lanes: the detail band shows the picked item's body head, checks, ask and its newest three comments" {
    var board = try tickets.Board.parse(std.testing.allocator, linked_board);
    defer board.deinit();
    var shot = try planGridHome(&board, 120, .{ .alone = false, .focus = .plan, .tab = .want, .lane_at = 0, .lane_place = 1 });
    defer shot.app.grab.deinit(std.testing.allocator);
    const g = shot.grid;
    try std.testing.expect(anyRow(&g, "Part of the lanes stack.") != null);
    try std.testing.expect(anyRow(&g, "Then the keys.") != null);
    try std.testing.expect(anyRow(&g, "Not shown fourth line.") == null);
    try std.testing.expect(anyRow(&g, "checks    1/2 tried · open Planning and see the lanes") != null);
    try std.testing.expect(anyRow(&g, "asks      ? Which lane first?") != null);
    try std.testing.expect(anyRow(&g, "comments  ❝ 3 open") != null);
    try std.testing.expect(anyRow(&g, "human note 10m  newest words") != null);
    try std.testing.expect(anyRow(&g, "third words") != null);
    try std.testing.expect(anyRow(&g, "second words") != null);
    try std.testing.expect(anyRow(&g, "the oldest words") == null);
    try std.testing.expect(anyRow(&g, "and a second line") == null);
    try std.testing.expect(anyRow(&g, "↓ 1 older, on the card") != null);
}

test "Want on lanes: a seam whose files run past 145 bytes keeps its line, and a band taller than its rows scrolls with PgDn" {
    const xs: [170]u8 = @splat('x');
    const long = "lib/" ++ xs ++ ".ex";
    const board_json =
        \\{"tickets":[],"projects":[{"name":"Ficciones","repos":["arena"],"flow":"lanes"}],
        \\"plan":{"now":[],"goals":[],"next":[],"lanes":[
        \\{"goal":20,"short":"alpha","title":"alpha","landed":0,"total":1,"fix":[],"items":[
        \\ {"ticket":2873,"kind":"ticket","repo":"arena","short":"one","role":"build","seams":[
        \\ {"ticket":2910,"goal":30,"files":["
    ++ long ++
        \\"]},
        \\ {"ticket":3001,"goal":30,"files":["a.ex"]},{"ticket":3002,"goal":30,"files":["a.ex"]},{"ticket":3003,"goal":30,"files":["a.ex"]},
        \\ {"ticket":3004,"goal":30,"files":["a.ex"]},{"ticket":3005,"goal":30,"files":["a.ex"]},{"ticket":3006,"goal":30,"files":["a.ex"]},
        \\ {"ticket":3007,"goal":30,"files":["a.ex"]},{"ticket":3008,"goal":30,"files":["a.ex"]},{"ticket":3009,"goal":30,"files":["a.ex"]}]}]}],
        \\"unplaced":{}}}
    ;
    var board = try tickets.Board.parse(std.testing.allocator, board_json);
    defer board.deinit();
    var shot = try planGridHome(&board, 120, .{ .alone = false, .focus = .plan, .tab = .want, .lane_at = 0, .lane_place = 1 });
    defer shot.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(anyRow(&shot.grid, "seams     #2910 lib/xxxxxxxx") != null);
    try std.testing.expect(anyRow(&shot.grid, "seams     #3009") == null);
    try std.testing.expect(anyRow(&shot.grid, "↓ PgDn") != null);

    try plan_ctl.planKey(&shot.app, "\x1b[6~");
    var buf: [262144]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&shot.app, &out, shot.app.home.?);
    const scrolled = try bench.Grid.init(out.buffered());
    try std.testing.expect(anyRow(&scrolled, "seams     #3009") != null);
    try std.testing.expect(anyRow(&scrolled, "↑ PgUp") != null);
    try std.testing.expect(anyRow(&scrolled, "repo      arena") == null);
    try std.testing.expect(anyRow(&shot.grid, "repo      arena") != null);
}

test "Want on lanes draws the board with the pick on a to-place row, which is no lane, and its band says what the row is" {
    var board = try tickets.Board.parse(std.testing.allocator, place_board);
    defer board.deinit();
    var shot = try planGridHome(&board, 120, .{ .alone = false, .focus = .plan, .tab = .want, .lane_at = 1, .lane_place = 1 });
    defer shot.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(anyRow(&shot.grid, "#2904 lane head click ─ to place") != null);
    try std.testing.expect(anyRow(&shot.grid, "in no lane yet") != null);
}

test "the rollup draws a reviewing ticket's workers in order, its live line and time, and the keys at its foot" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":7,"repo":"arena","title":"Title","short":"Seven","status":"review","phase":"reviewing","claimed_at":"2026-12-05T09:00:00Z","submitted_at":"2026-12-05T10:12:00Z",
        \\ "runs":[{"run":1,"stages":[
        \\ {"name":"rebase","started_at":"2026-12-05T10:12:00Z","ended_at":"2026-12-05T10:12:02Z","result":"ok"},
        \\ {"name":"review","started_at":"2026-12-05T10:12:05Z","result":"running"}]}]}],
        \\"plan":{"now":[{"ticket":7,"repo":"arena","state":"landing","stage":"reviewing","since":"2026-12-05T10:12:00Z"}],"next":[],"goals":[],"ideas":[]}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    app.epoch = tickets.epochOf("2026-12-05T10:12:53Z").?;
    app.roles = bench.roles();
    var buf: [16384]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try @import("rollup.zig").paint(&app, &out, app.roles.?, &board.cards()[0], 0, 0, 56, 14);
    const g = try bench.Grid.init(out.buffered());
    var rows: [14][64]u8 = undefined;
    var seen: [14][]const u8 = undefined;
    for (0..14) |y| seen[y] = g.line(&rows[y], y, 0, 56);
    const has = struct {
        fn at(lines: []const []const u8, y: usize, needle: []const u8) bool {
            return std.mem.indexOf(u8, lines[y], needle) != null;
        }
    }.at;
    try std.testing.expect(has(&seen, 0, "#7 Seven"));
    try std.testing.expect(has(&seen, 3, "✓ builder"));
    try std.testing.expect(has(&seen, 4, "✓ rebase") and std.mem.endsWith(u8, std.mem.trimEnd(u8, seen[4], " "), "2s"));
    try std.testing.expect(has(&seen, 5, "review") and std.mem.endsWith(u8, std.mem.trimEnd(u8, seen[5], " "), "48s"));
    try std.testing.expect(has(&seen, 6, "○ gate"));
    try std.testing.expect(has(&seen, 8, "○ install"));
    try std.testing.expect(has(&seen, 11, "space the ticket") and !has(&seen, 11, "⏎"));
}

const started_board =
    \\{"tickets":[
    \\{"id":71,"repo":"arena","title":"in review","short":"in review","status":"review","phase":"reviewing","stage_at":"2026-11-23T07:03:00Z","started_at":"2026-11-23T05:00:00Z"},
    \\{"id":72,"repo":"arena","title":"not started","short":"not started","status":"todo","phase":"building","stage_at":"2026-11-23T07:00:00Z"}],
    \\"plan":{"now":[{"ticket":71,"repo":"arena","title":"in review","state":"reviewing","since":"2026-11-23T07:03:00Z"},{"ticket":72,"repo":"arena","title":"not started","state":"building"}],
    \\"next":[],"goals":[],"ideas":[],
    \\"landed_today":{"count":1,"newest":[],"all":[{"ticket":73,"short":"already landed","repo":"arena","epic":null,"started_at":"2026-11-23T06:00:00Z","at":"2026-11-23T06:50:00Z","live":true}]}}}
;

test "Making's list draws a row's time in its stage then its time since it began, and a landed row dim with its whole time" {
    var board = try tickets.Board.parse(std.testing.allocator, started_board);
    defer board.deinit();
    var shot = try planGridInto(&board, 120, .making, .goals, 0);
    defer shot.app.grab.deinit(std.testing.allocator);
    const review = anyRow(&shot.grid, "in review").?;
    try std.testing.expect(shot.grid.find(review, 0, 120, "7m \u{b7} 2h10") != null);
    const fresh = anyRow(&shot.grid, "not started").?;
    try std.testing.expect(shot.grid.find(fresh, 0, 120, "\u{b7} ") == null);
    const done = anyRow(&shot.grid, "already landed").?;
    try std.testing.expect(shot.grid.find(done, 0, 120, "landed \u{b7} 50m") != null);
    try std.testing.expect(review < done);
}

test "a goal's row in Making's for-what panel reads landed of total in words, and says building only above 0" {
    var board = try tickets.Board.parse(std.testing.allocator, two_goals);
    defer board.deinit();
    var shot = try planGridInto(&board, 120, .making, .goals, 0);
    defer shot.app.grab.deinit(std.testing.allocator);
    const alpha = anyRow(&shot.grid, "Alpha goal").?;
    try std.testing.expect(shot.grid.find(alpha, 0, 62, "1 building 0/2 landed") != null);
    const beta = anyRow(&shot.grid, "Beta goal").?;
    try std.testing.expect(shot.grid.find(beta, 0, 62, "0/1 landed") != null);
    try std.testing.expect(shot.grid.find(beta, 0, 62, "building") == null);
}

const stack_goals =
    \\{"tickets":[
    \\{"id":31,"repo":"arena","title":"step one","short":"step one","status":"done","phase":"installed","epic_id":20},
    \\{"id":32,"repo":"arena","title":"step two","short":"step two","status":"doing","phase":"building","epic_id":20},
    \\{"id":33,"repo":"arena","title":"step three","short":"step three","status":"review","phase":"gate_queue","epic_id":20,"phase_detail":{"place":1,"batch":1}},
    \\{"id":34,"repo":"arena","title":"step four","short":"step four","status":"review","phase":"gate_queue","epic_id":20,"phase_detail":{"place":2,"batch":1}}],
    \\"plan":{"now":[{"ticket":32,"repo":"arena","title":"step two","state":"building"},{"ticket":33,"repo":"arena","title":"step three","state":"landing","stage":"queued"},{"ticket":34,"repo":"arena","title":"step four","state":"landing","stage":"queued"}],
    \\"next":[],"goals":[{"epic":20,"title":"The stack","short":"the stack","stack":"one_session","land":"together","total":4,"landed":1,
    \\"steps":[{"ticket":31,"state":"landed"},{"ticket":32,"state":"building"},{"ticket":33,"state":"landing"},{"ticket":34,"state":"landing"}]}],
    \\"ideas":[],"made":[]}}
;

/// `planGridHome` with the head of goal `epic` left open in the list of `panel` line `line`.
fn planGridOpened(board: *tickets.Board, home: model.HomeView, epic: u32, panel: making_mod.Panel, line: usize) !Shot {
    return planGridOpenedAll(board, home, &.{epic}, panel, line);
}

fn planGridOpenedAll(board: *tickets.Board, home: model.HomeView, epics: []const u32, panel: making_mod.Panel, line: usize) !Shot {
    var app = homeApp(board);
    app.term_w = 120;
    app.view_w = 120;
    app.view_h = 38;
    app.epoch = tickets.epochOf("2026-11-23T07:10:00Z").?;
    app.roles = bench.roles();
    app.home = home;
    app.side_folded = true;
    for (epics) |epic| app.folds.set(making_mod.foldKey(&.{}, null, panel, line), epic, true);
    var buf: [262144]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    return .{ .app = app, .grid = try bench.Grid.init(out.buffered()) };
}

test "a stack is one row in everything: ▣, its number and name, a pip a step, landed of steps; its steps fold out under the metadata row, which stays put" {
    var board = try tickets.Board.parse(std.testing.allocator, stack_goals);
    defer board.deinit();
    var shut = try planGridInto(&board, 120, .making, .goals, 0);
    defer shut.app.grab.deinit(std.testing.allocator);
    const head = anyRow(&shut.grid, "\u{25a3} #20 the stack").?;
    try std.testing.expect(shut.grid.find(head, 0, 120, "\u{25cf}\u{25d0}\u{25d2}\u{25d2}") != null);
    try std.testing.expect(shut.grid.find(head, 0, 120, "1/4") != null);
    try std.testing.expect(shut.grid.find(head, 0, 120, "\u{25b8}") != null);
    const meta = head + 1;
    try std.testing.expect(shut.grid.find(meta, 0, 120, "1 building") != null);
    for ([_][]const u8{ "step one", "step two", "step three", "step four" }) |name| {
        // the list's rows; the card pane beside may name a step, so look in the list's left half
        try std.testing.expect(shut.grid.find(head + 2, 0, 60, name) == null);
    }
    var open = try planGridOpened(&board, .{ .alone = false, .focus = .plan, .tab = .making, .deep = true, .deep_kind = .line, .deep_item = tabs.lineItem(.goals, 0) }, 20, .goals, 0);
    defer open.app.grab.deinit(std.testing.allocator);
    const head_open = anyRow(&open.grid, "\u{25a3} #20 the stack").?;
    try std.testing.expectEqual(head, head_open);
    try std.testing.expect(open.grid.find(head_open, 0, 120, "\u{25be}") != null);
    try std.testing.expect(open.grid.find(meta, 0, 120, "1 building") != null);
    var at = meta + 1;
    for ([_][]const u8{ "step two", "step three", "step four" }) |name| {
        try std.testing.expect(open.grid.find(at, 0, 80, name) != null);
        at += 1;
    }
}

test "a stack in the building list is two rows and its steps in flight under them, always open, ⏎ changing no row" {
    var board = try tickets.Board.parse(std.testing.allocator, stack_goals);
    defer board.deinit();
    const home: model.HomeView = .{ .alone = false, .focus = .plan, .tab = .making, .deep = true, .deep_kind = .line, .deep_item = tabs.lineItem(.where, making_mod.where_up_next + 1) };
    var shot = try planGridInto(&board, 120, .making, .where, making_mod.where_up_next + 1);
    defer shot.app.grab.deinit(std.testing.allocator);
    const head = anyRow(&shot.grid, "\u{25a3} #20 the stack").?;
    try std.testing.expect(shot.grid.find(head, 0, 120, "\u{25b8}") == null and shot.grid.find(head, 0, 120, "\u{25be}") == null);
    try std.testing.expect(shot.grid.find(head + 1, 0, 120, "1 building \u{b7} 2 reviewed") != null);
    try std.testing.expect(shot.grid.find(head + 2, 0, 80, "step two") != null);
    try std.testing.expect(shot.grid.find(head + 3, 0, 80, "step three") != null);
    try std.testing.expect(shot.grid.find(head + 4, 0, 80, "step four") != null);
    var shut = try planGridHome(&board, 120, home);
    defer shut.app.grab.deinit(std.testing.allocator);
    shut.app.folds.set(making_mod.foldKey(&.{}, null, .where, making_mod.where_up_next + 1), 20, false);
    var buf: [262144]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&shut.app, &out, shut.app.home.?);
    const again = try bench.Grid.init(out.buffered());
    try std.testing.expectEqual(head, anyRow(&again, "\u{25a3} #20 the stack").?);
    try std.testing.expect(again.find(head + 4, 0, 80, "step four") != null);
}

test "a goal's metadata row stays on the row under its head, folded or open" {
    var board = try tickets.Board.parse(std.testing.allocator, two_goals);
    defer board.deinit();
    var shut = try planGridInto(&board, 120, .making, .goals, 0);
    defer shut.app.grab.deinit(std.testing.allocator);
    const head = anyRow(&shut.grid, "\u{25c6} Alpha goal").?;
    try std.testing.expect(shut.grid.find(head + 1, 0, 68, "1 building") != null);
    var open = try planGridOpened(&board, .{ .alone = false, .focus = .plan, .tab = .making, .deep = true, .deep_kind = .line, .deep_item = tabs.lineItem(.goals, 0) }, 1, .goals, 0);
    defer open.app.grab.deinit(std.testing.allocator);
    try std.testing.expectEqual(head, anyRow(&open.grid, "\u{25c6} Alpha goal").?);
    try std.testing.expect(open.grid.find(head + 1, 0, 68, "1 building") != null);
    try std.testing.expect(open.grid.find(head + 2, 0, 68, "alpha one") != null);
}

const verifying_stack =
    \\{"tickets":[
    \\{"id":41,"repo":"arena","title":"s one","short":"s one","status":"review","phase":"verifying","epic_id":40,"gate_run":{"stage":"check","elapsed_s":{"stage":60,"run":300},"train":[42,43]}},
    \\{"id":42,"repo":"arena","title":"s two","short":"s two","status":"review","phase":"verifying","epic_id":40,"gate_run":{"stage":"check","elapsed_s":{"stage":60,"run":300},"train":[41,43]}},
    \\{"id":43,"repo":"arena","title":"s three","short":"s three","status":"review","phase":"verifying","epic_id":40,"gate_run":{"stage":"check","elapsed_s":{"stage":60,"run":300},"train":[41,42]}}],
    \\"plan":{"now":[],"next":[],"goals":[{"epic":40,"title":"The lanes","short":"the lanes","stack":"one_session","land":"together","total":3,"landed":0,
    \\"steps":[{"ticket":41,"state":"landing"},{"ticket":42,"state":"landing"},{"ticket":43,"state":"landing"}]}],
    \\"ideas":[],"made":[]}}
;

test "the verifying list heads a together stack with one gate run, its steps under it" {
    var board = try tickets.Board.parse(std.testing.allocator, verifying_stack);
    defer board.deinit();
    var shot = try planGridInto(&board, 120, .making, .where, 5);
    defer shot.app.grab.deinit(std.testing.allocator);
    const head = anyRow(&shot.grid, "gate run \u{b7} stack #40 \u{b7} 3 steps").?;
    var heads: usize = 0;
    for (2..38) |y| heads += @intFromBool(shot.grid.find(y, 0, 68, "gate run") != null);
    try std.testing.expectEqual(@as(usize, 1), heads);
    for ([_][]const u8{ "s one", "s two", "s three" }, 1..) |name, i| try std.testing.expect(shot.grid.find(head + i, 0, 68, name) != null);
}

test "where it is counts gate runs, not the tickets in them, and the heads count the rows under them" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":51,"repo":"arena","title":"r one","short":"r one","status":"review","phase":"verifying","gate_run":{"stage":"check","elapsed_s":{"stage":60,"run":300},"train":[52]}},
        \\{"id":52,"repo":"arena","title":"r two","short":"r two","status":"review","phase":"verifying","gate_run":{"stage":"check","elapsed_s":{"stage":60,"run":300},"train":[51]}},
        \\{"id":53,"repo":"arena","title":"r three","short":"r three","status":"review","phase":"verifying","gate_run":{"stage":"check","elapsed_s":{"stage":60,"run":200},"train":[54]}},
        \\{"id":54,"repo":"arena","title":"r four","short":"r four","status":"review","phase":"verifying","gate_run":{"stage":"check","elapsed_s":{"stage":60,"run":200},"train":[53]}}],
        \\"plan":{"now":[],"next":[],"goals":[],"ideas":[],"made":[]}}
    );
    defer board.deinit();
    var shot = try planGridInto(&board, 120, .making, .where, 5);
    defer shot.app.grab.deinit(std.testing.allocator);
    var at: usize = 0;
    for (2..14) |y| if (shot.grid.find(y, 64, 120, "verifying") != null) {
        at = y;
    };
    try std.testing.expect(at != 0);
    var said: [1024]u8 = undefined;
    const text = std.mem.trimEnd(u8, shot.grid.line(&said, at, 64, 120), " \xe2\x94\x82");
    try std.testing.expectEqualStrings("2", text[text.len - 1 ..]);
    var heads: usize = 0;
    for (2..38) |y| heads += @intFromBool(shot.grid.find(y, 0, 68, "gate run \u{b7} 2 tickets") != null);
    try std.testing.expectEqual(@as(usize, 2), heads);
}

test "a stack's card draws its head, a row per step with its stage, the ride's workers and what it waits on, and a click on a step row finds its ticket" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":21,"repo":"arena","title":"A","short":"first","status":"doing","phase":"building","claimed_at":"2026-12-05T10:00:00Z","epic_id":9},
        \\{"id":22,"repo":"arena","title":"B","short":"second","status":"todo","phase":"up_next","blocked_by":[21],"epic_id":9}],
        \\"plan":{"now":[{"ticket":21,"repo":"arena","state":"building","since":"2026-12-05T10:00:00Z"}],"next":[],"ideas":[],
        \\"goals":[{"epic":9,"title":"Stack","short":"the stack","stack":"one_session","land":"together","total":2,"landed":0,
        \\"steps":[{"state":"building","ticket":21,"short":"first"},{"state":"waiting","ticket":22,"short":"second","waits_on":[{"ticket":21}]}]}]}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    app.epoch = tickets.epochOf("2026-12-05T10:05:00Z").?;
    app.roles = bench.roles();
    var buf: [16384]u8 = undefined;
    var out: Writer = .fixed(&buf);
    const rollup = @import("rollup.zig");
    // the click targets are global: a later test's press must not find this card's step rows
    defer rollup.step_at.n = 0;
    try rollup.paintStack(&app, &out, app.roles.?, board.plan().?.goals[0], 0, 0, 56, 20);
    const g = try bench.Grid.init(out.buffered());
    var rows: [20][64]u8 = undefined;
    var seen: [20][]const u8 = undefined;
    for (0..20) |y| seen[y] = g.line(&rows[y], y, 0, 56);
    const has = struct {
        fn at(lines: []const []const u8, y: usize, needle: []const u8) bool {
            return std.mem.indexOf(u8, lines[y], needle) != null;
        }
    }.at;
    try std.testing.expect(has(&seen, 0, "▣ #9 the stack") and has(&seen, 0, "0/2 landed"));
    try std.testing.expect(has(&seen, 4, "#21 first") and has(&seen, 4, "building"));
    try std.testing.expect(has(&seen, 5, "#22 second") and has(&seen, 5, "waits #21"));
    try std.testing.expectEqual(@as(?u32, 22), rollup.stepUnder(5, 5));
    try std.testing.expectEqual(@as(?u32, null), rollup.stepUnder(5, 0));
    var ride = false;
    for (0..20) |y| if (has(&seen, y, "the ride")) {
        ride = true;
    };
    try std.testing.expect(ride);
}

test "a click on a step the list does not hold leaves the stack folded as it was, and one it holds opens it and picks it" {
    var board = try tickets.Board.parse(std.testing.allocator, stack_goals);
    defer board.deinit();
    var shot = try planGridInto(&board, 120, .making, .goals, 0);
    defer shot.app.grab.deinit(std.testing.allocator);
    const folds = shot.app.folds;
    try std.testing.expect(!try plan_ctl.pickStep(&shot.app, 999));
    try std.testing.expectEqualSlices(u8, std.mem.asBytes(&folds), std.mem.asBytes(&shot.app.folds));
    try std.testing.expect(try plan_ctl.pickStep(&shot.app, 32));
    try std.testing.expect(!std.mem.eql(u8, std.mem.asBytes(&folds), std.mem.asBytes(&shot.app.folds)));
}

const order_board =
    \\{"tickets":[
    \\{"id":3,"repo":"arena","title":"Own","status":"todo","phase":"up_next"},
    \\{"id":4,"repo":"arena","title":"Between","status":"todo","phase":"up_next"},
    \\{"id":2,"repo":"arena","title":"Sub","status":"todo","phase":"up_next"}],
    \\"plan":{"now":[],"next":[
    \\{"ticket":3,"repo":"arena","title":"Own","why":"","set_by":"human","waits_on":[],"held":{"why":"overlap","by":15}},
    \\{"ticket":4,"repo":"arena","title":"Between","why":"","waits_on":[]},
    \\{"ticket":2,"repo":"arena","title":"Sub","why":"","waits_on":[]}],"ideas":[],"goals":[
    \\{"epic":20,"title":"Other","total":1,"landed":0,"steps":[{"ticket":4,"state":"next"}]},
    \\{"epic":10,"title":"Swim","children":[11],"total":2,"landed":0,"steps":[{"ticket":3,"state":"next"},{"ticket":2,"state":"next"}]},
    \\{"epic":11,"title":"Lanes","goal":10,"children":[],"repo":"arena","total":1,"landed":0,"steps":[{"ticket":2,"state":"next"}]}]}}
;

test "Making's up next opens with what starts next, numbers each row by its place in next, and keeps a held, human-placed row's mark" {
    var board = try tickets.Board.parse(std.testing.allocator, order_board);
    defer board.deinit();
    var shot = try planGridOpenedAll(&board, .{ .alone = false, .focus = .plan, .tab = .making, .deep = true, .deep_kind = .line, .deep_item = tabs.lineItem(.where, making_mod.where_up_next) }, &.{ 10, 11, 20 }, .where, making_mod.where_up_next);
    defer shot.app.grab.deinit(std.testing.allocator);
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&shot.app, &sheet));
    const pane = draw_tabs.makingLayout(&shot.app, &sheet).?.list;
    const list: sheets.Rect = .{ .x = pane.x, .y = pane.y, .w = pane.w, .h = pane.h };
    const starts = rowWith(&shot.grid, list, "starts next \u{b7} #4 Between \u{b7} Other") orelse return error.NoStartsLine;
    const own = rowWith(&shot.grid, list, "#3 Own") orelse return error.NoOwn;
    const sub = rowWith(&shot.grid, list, "#2 Sub") orelse return error.NoSub;
    const between = rowWith(&shot.grid, list, "\u{25cb} #4 Between") orelse return error.NoBetween;
    try std.testing.expect(starts < own);
    try std.testing.expect(shot.grid.find(own, list.x, list.x + 6, "1") != null);
    try std.testing.expect(shot.grid.find(between, list.x, list.x + 6, "2") != null);
    try std.testing.expect(shot.grid.find(sub, list.x, list.x + 6, "3") != null);
    try std.testing.expect(shot.grid.find(own, list.x, list.x + list.w, "pinned \u{b7} same files") != null);
}

const show_3002 = @embedFile("fixtures/show-3002.json");
const review_board =
    \\{"tickets":[{"id":3002,"repo":"arena","title":"a stack is one row","kind":"ticket","status":"doing"}],
    \\"plan":{"now":[{"ticket":3002,"repo":"arena","title":"a stack is one row","state":"reviewing","since":"2026-11-23T07:05:00Z"}],
    \\"next":[],"goals":[],"ideas":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
;

fn reviewShot(board: *tickets.Board, show: ?[]const u8, scroll: usize) !struct { app: App, grid: bench.Grid, pane: sheets.Rect } {
    var app = homeApp(board);
    app.view_w = 120;
    app.view_h = 38;
    app.epoch = tickets.epochOf("2026-12-05T18:00:00Z").?;
    app.roles = bench.roles();
    app.home = .{ .alone = false, .focus = .plan, .tab = .making };
    app.side_folded = true;
    if (show) |text| app.review.loaded = review_mod.parse(std.testing.allocator, text, false).?;
    app.review.scroll = scroll;
    var buf: [262144]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try planView(&app, &out, app.home.?);
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    const rev = draw_tabs.makingLayout(&app, &sheet).?.review.?;
    return .{ .app = app, .grid = try bench.Grid.init(out.buffered()), .pane = .{ .x = rev.x, .y = rev.y, .w = rev.w, .h = rev.h } };
}

test "Making's review pane lists a ticket's open must-change first, its closed comments dim with the ruling, and a note with no file under general" {
    var board = try tickets.Board.parse(std.testing.allocator, review_board);
    defer board.deinit();
    var top = try reviewShot(&board, show_3002, 0);
    defer top.app.grab.deinit(std.testing.allocator);
    defer top.app.review.deinit();
    try std.testing.expect(rowWith(&top.grid, top.pane, "review  fixed") != null);
    try std.testing.expect(rowWith(&top.grid, top.pane, "run 1  request changes") != null);
    const open = rowWith(&top.grid, top.pane, "13-plan-board.zsh:465").?;
    try std.testing.expect(rowWith(&top.grid, top.pane, "must chan") == open);
    // the pane is a few rows tall here: scrolled down it shows the closed comment, then general
    var down = try reviewShot(&board, show_3002, 8);
    defer down.app.grab.deinit(std.testing.allocator);
    defer down.app.review.deinit();
    const closed = rowWith(&down.grid, down.pane, "making.zig:369").?;
    const general = rowWith(&down.grid, down.pane, "general").?;
    try std.testing.expect(closed < general);
    try std.testing.expect(rowWith(&down.grid, down.pane, "ruling: the answer holds") != null);
}

test "on a 200-cell screen Making's review pane is a third column, and on 199 it is stacked under the card" {
    var board = try tickets.Board.parse(std.testing.allocator, review_board);
    defer board.deinit();
    for ([_]u16{ 200, 199 }) |cells| {
        var app = homeApp(&board);
        defer app.grab.deinit(std.testing.allocator);
        app.term_w = cells;
        app.view_w = cells;
        app.view_h = 38;
        app.home = .{ .alone = false, .focus = .plan, .tab = .making };
        app.side_folded = true;
        var sheet: sheets.Sheet = undefined;
        try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
        const lay = draw_tabs.makingLayout(&app, &sheet).?;
        if (cells == 200) {
            try std.testing.expect(lay.review.?.x >= lay.card.?.x + lay.card.?.w);
        } else {
            try std.testing.expectEqual(lay.card.?.x, lay.review.?.x);
            try std.testing.expect(lay.review.?.y > lay.card.?.y);
        }
    }
}

test "Making's review pane says a ticket has not been reviewed when babylon shows it with no runs and no comments" {
    var board = try tickets.Board.parse(std.testing.allocator, review_board);
    defer board.deinit();
    var shot = try reviewShot(&board, "[{\"id\":3002,\"short\":\"s\",\"title\":\"t\",\"comments\":[],\"runs\":[]}]", 0);
    defer shot.app.grab.deinit(std.testing.allocator);
    defer shot.app.review.deinit();
    try std.testing.expect(rowWith(&shot.grid, shot.pane, "not reviewed yet") != null);
    try std.testing.expect(rowWith(&shot.grid, shot.pane, "13-plan-board") == null);
}

test "a doing ticket whose Claude has a menard run going says it running, then cancelling, then cancelled" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"repo":"arena","title":"Held","kind":"ticket","status":"doing","claimed_by":"%7"}],
        \\"plan":{"now":[],"next":[]}}
    );
    defer board.deinit();
    var app = wrapApp(&board, 40);
    defer app.menard.deinit(std.testing.allocator);
    app.epoch = 1000;
    const say = "tests green, 2";
    var entry: menard_feed.Entry = .{ .pane = 7, .at = 990, .kind = .green, .len = say.len, .text = undefined };
    @memcpy(entry.text[0..say.len], say);
    entry.run = .{ .id = 41, .started = 880, .state = .running, .target_len = 3, .target = undefined };
    @memcpy(entry.run.?.target[0..3], "e2e");
    try app.menard.append(std.testing.allocator, entry);
    var buf: [160]u8 = undefined;
    const card = &board.cards()[0];
    const running = benchState(&app, card, app.roles.?, &buf).?.label;
    try std.testing.expect(std.mem.startsWith(u8, running, "\u{f013} running e2e #41 "));
    try std.testing.expect(std.mem.endsWith(u8, running, " 2m"));
    app.cancelling = 41;
    try std.testing.expect(std.mem.indexOf(u8, benchState(&app, card, app.roles.?, &buf).?.label, "cancelling\u{2026} #41 e2e") != null);
    app.menard.items[0].run.?.state = .cancelled;
    app.menard.items[0].run.?.ended = 995;
    const cancelled = benchState(&app, card, app.roles.?, &buf).?;
    try std.testing.expect(std.mem.indexOf(u8, cancelled.label, "cancelled #41 e2e") != null);
    try std.testing.expectEqual(app.roles.?.dim, cancelled.lead);
    app.epoch = 1100;
    try std.testing.expect(std.mem.indexOf(u8, benchState(&app, card, app.roles.?, &buf).?.label, "tests green, 2") != null);
}

fn upNextGoalBoard(comptime goals: []const u8, comptime cards: []const u8, comptime next: []const u8) []const u8 {
    return "{\"tickets\":[" ++ cards ++ "],\"plan\":{\"now\":[],\"next\":[" ++ next ++ "],\"goals\":[" ++ goals ++ "],\"ideas\":[],\"made\":[]}}";
}

test "Making's up next says what a goal's row leaves out: 3 up next · 6 more waiting, listing the 3, and its line says 6 waiting" {
    var board = try tickets.Board.parse(std.testing.allocator, upNextGoalBoard(
        \\{"epic":50,"title":"Ship","total":9,"landed":0,"steps":[
        \\{"ticket":1,"state":"todo","waits_on":[]},{"ticket":2,"state":"todo","waits_on":[]},{"ticket":3,"state":"todo","waits_on":[]},
        \\{"ticket":4,"state":"waiting","waits_on":[{"ticket":1}]},{"ticket":5,"state":"waiting","waits_on":[{"ticket":1}]},
        \\{"ticket":6,"state":"waiting","waits_on":[{"ticket":1}]},{"ticket":7,"state":"waiting","waits_on":[{"ticket":2}]},
        \\{"ticket":8,"state":"waiting","waits_on":[{"ticket":2}]},{"ticket":9,"state":"waiting","waits_on":[{"ticket":3}]}]}
    ,
        \\{"id":1,"repo":"arena","title":"Free A","status":"todo","phase":"up_next","blocked_by":[]},
        \\{"id":2,"repo":"arena","title":"Free B","status":"todo","phase":"up_next","blocked_by":[]},
        \\{"id":3,"repo":"arena","title":"Free C","status":"todo","phase":"up_next","blocked_by":[]},
        \\{"id":4,"repo":"arena","title":"Held A","status":"todo","phase":"up_next","blocked_by":[1]},
        \\{"id":5,"repo":"arena","title":"Held B","status":"todo","phase":"up_next","blocked_by":[1]},
        \\{"id":6,"repo":"arena","title":"Held C","status":"todo","phase":"up_next","blocked_by":[1]},
        \\{"id":7,"repo":"arena","title":"Held D","status":"todo","phase":"up_next","blocked_by":[2]},
        \\{"id":8,"repo":"arena","title":"Held E","status":"todo","phase":"up_next","blocked_by":[2]},
        \\{"id":9,"repo":"arena","title":"Held F","status":"todo","phase":"up_next","blocked_by":[3]}
    ,
        \\{"ticket":1,"repo":"arena","title":"Free A","why":"","waits_on":[]},
        \\{"ticket":2,"repo":"arena","title":"Free B","why":"","waits_on":[]},
        \\{"ticket":3,"repo":"arena","title":"Free C","why":"","waits_on":[]}
    ));
    defer board.deinit();
    var shot = try planGridInto(&board, 120, .making, .where, making_mod.where_up_next);
    defer shot.app.grab.deinit(std.testing.allocator);
    const sub = anyRow(&shot.grid, "3 up next \u{b7} 6 more waiting").?;
    var free: usize = 0;
    var held: usize = 0;
    for (2..38) |y| {
        if (y == sub or shot.grid.find(y, 0, 120, "starts next") != null) continue;
        free += @intFromBool(shot.grid.find(y, 0, 120, "Free ") != null);
        held += @intFromBool(shot.grid.find(y, 0, 120, "Held ") != null);
    }
    try std.testing.expectEqual(@as(usize, 3), free);
    try std.testing.expectEqual(@as(usize, 0), held);
    try std.testing.expect(anyRow(&shot.grid, "up next \u{b7} 6 waiting") != null);
}

test "Making's up next counts a child goal's waiting step in the child's row only, not again in its parent's" {
    var board = try tickets.Board.parse(std.testing.allocator, upNextGoalBoard(
        \\{"epic":50,"title":"Parent","total":3,"landed":0,"steps":[
        \\{"ticket":1,"state":"todo","waits_on":[]},{"ticket":2,"state":"todo","waits_on":[]},{"ticket":3,"state":"waiting","waits_on":[{"ticket":2}]}]},
        \\{"epic":51,"goal":50,"title":"Child","total":2,"landed":0,"steps":[
        \\{"ticket":2,"state":"todo","waits_on":[]},{"ticket":3,"state":"waiting","waits_on":[{"ticket":2}]}]}
    ,
        \\{"id":1,"repo":"arena","title":"Own","status":"todo","phase":"up_next","blocked_by":[]},
        \\{"id":2,"repo":"arena","title":"Split free","status":"todo","phase":"up_next","blocked_by":[]},
        \\{"id":3,"repo":"arena","title":"Split held","status":"todo","phase":"up_next","blocked_by":[2]}
    ,
        \\{"ticket":1,"repo":"arena","title":"Own","why":"","waits_on":[]},
        \\{"ticket":2,"repo":"arena","title":"Split free","why":"","waits_on":[]}
    ));
    defer board.deinit();
    var shot = try planGridInto(&board, 120, .making, .where, making_mod.where_up_next);
    defer shot.app.grab.deinit(std.testing.allocator);
    var more: usize = 0;
    for (2..38) |y| more += @intFromBool(shot.grid.find(y, 0, 120, "more waiting") != null);
    try std.testing.expectEqual(@as(usize, 1), more);
    try std.testing.expect(anyRow(&shot.grid, "1 up next \u{b7} 1 more waiting") != null);
}

test "Making's up next counts a child goal's waiting step in its parent's row when the child has no row there" {
    var board = try tickets.Board.parse(std.testing.allocator, upNextGoalBoard(
        \\{"epic":50,"title":"Parent","total":2,"landed":0,"steps":[
        \\{"ticket":1,"state":"todo","waits_on":[]},{"ticket":2,"state":"waiting","waits_on":[{"ticket":1}]}]},
        \\{"epic":51,"goal":50,"title":"Child","total":1,"landed":0,"steps":[
        \\{"ticket":2,"state":"waiting","waits_on":[{"ticket":1}]}]}
    ,
        \\{"id":1,"repo":"arena","title":"Own","status":"todo","phase":"up_next","blocked_by":[]},
        \\{"id":2,"repo":"arena","title":"Child held","status":"todo","phase":"up_next","blocked_by":[1]}
    ,
        \\{"ticket":1,"repo":"arena","title":"Own","why":"","waits_on":[]}
    ));
    defer board.deinit();
    var shot = try planGridInto(&board, 120, .making, .where, making_mod.where_up_next);
    defer shot.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(anyRow(&shot.grid, "1 up next \u{b7} 1 more waiting") != null);
}

test "Making's for what, with more goals than rows, says how many are below its edge; with room it says none" {
    const gpa = std.testing.allocator;
    var json: std.ArrayList(u8) = .empty;
    defer json.deinit(gpa);
    try json.appendSlice(gpa, "{\"tickets\":[],\"plan\":{\"now\":[],\"next\":[],\"goals\":[");
    for (0..30) |i| try json.print(gpa, "{s}{{\"epic\":{d},\"title\":\"goal {d}\",\"short\":\"goal {d}\",\"landed\":0,\"total\":1,\"steps\":[]}}", .{ if (i > 0) "," else "", 100 + i, i, i });
    try json.appendSlice(gpa, "]}}");
    var board = try tickets.Board.parse(gpa, json.items);
    defer board.deinit();
    var shot = try planGridOn(&board, 120, .making);
    defer shot.app.grab.deinit(gpa);
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&shot.app, &sheet));
    const lay = draw_tabs.makingLayout(&shot.app, &sheet).?;
    const goals_at = std.mem.indexOfScalar(making_mod.Panel, &making_mod.panels, .goals).?;
    const b = lay.boxes[goals_at];
    const box: sheets.Rect = .{ .x = b.x, .y = b.y, .w = b.w, .h = b.h };
    var ls: making_mod.Lines = undefined;
    making_mod.lines(&board, .{}, .goals, &ls);
    const rows: usize = b.h - 2;
    try std.testing.expect(ls.n > rows);
    var want: [24]u8 = undefined;
    const said = try std.fmt.bufPrint(&want, "\u{2193} {d} more", .{ls.n - rows});
    try std.testing.expect(shot.grid.find(b.y + b.h - 1, box.x, box.x + box.w, said) != null);

    var few = try tickets.Board.parse(gpa, lanes_board);
    defer few.deinit();
    var calm = try planGridOn(&few, 120, .making);
    defer calm.app.grab.deinit(gpa);
    try std.testing.expect(calm.grid.find(b.y + b.h - 1, box.x, box.x + box.w, "more") == null);
}

test "Making's head says how many are in flight and never auto started, which the top bar says" {
    const plan = "\"plan\":{\"now\":[{\"ticket\":1,\"repo\":\"arena\",\"state\":\"building\"},{\"ticket\":2,\"repo\":\"arena\",\"state\":\"building\"}],\"next\":[],\"goals\":[]}}";
    var board = try tickets.Board.parse(std.testing.allocator, "{\"tickets\":[],\"auto\":{\"on\":true,\"working\":2,\"cap\":4}," ++ plan);
    defer board.deinit();
    try std.testing.expect(board.autoState().?.on);
    var shot = try planGridOn(&board, 120, .making);
    defer shot.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(anyRow(&shot.grid, "2 in flight") != null);
    try std.testing.expect(anyRow(&shot.grid, "auto started") == null);
}

test "a goal or stack head shows the time since its earliest start, fixed in width, and none for a goal not started" {
    const json = try std.mem.replaceOwned(u8, std.testing.allocator, stack_goals, "\"short\":\"the stack\",", "\"short\":\"the stack\",\"started_at\":\"2026-11-23T04:10:00Z\",");
    defer std.testing.allocator.free(json);
    var started = try tickets.Board.parse(std.testing.allocator, json);
    defer started.deinit();
    var s = try planGridInto(&started, 120, .making, .goals, 0);
    defer s.app.grab.deinit(std.testing.allocator);
    const head = anyRow(&s.grid, "\u{25a3} #20 the stack").?;
    const total = s.grid.find(head, 0, 120, "3h00").?;
    const count = s.grid.find(head, 0, 120, "1/4").?;
    try std.testing.expect(total < count);
    // its box ends one cell before the bar, right of the name's room, so a long name never covers it
    try std.testing.expectEqual(total, s.grid.find(head, 0, 120, "3h00 \u{25cf}").?);

    var plain = try tickets.Board.parse(std.testing.allocator, stack_goals);
    defer plain.deinit();
    var p = try planGridInto(&plain, 120, .making, .goals, 0);
    defer p.app.grab.deinit(std.testing.allocator);
    const bare = anyRow(&p.grid, "\u{25a3} #20 the stack").?;
    try std.testing.expect(p.grid.find(bare, 0, 120, "h00") == null);
    try std.testing.expectEqual(count, p.grid.find(bare, 0, 120, "1/4").?);
}

test "a Making row under its goal's head does not name that goal again, and its title keeps the room" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":3,"repo":"arena","title":"git rebase onto main and report conflicts","short":"git rebase onto main and report conflicts","status":"todo","phase":"up_next"},
        \\{"id":4,"repo":"arena","title":"git continue after a conflict is resolved","short":"git continue after a conflict is resolved","status":"todo","phase":"up_next"}],
        \\"plan":{"now":[],"next":[
        \\{"ticket":3,"repo":"arena","title":"git rebase onto main and report conflicts","short":"git rebase onto main and report conflicts","why":"","waits_on":[]},
        \\{"ticket":4,"repo":"arena","title":"git continue after a conflict is resolved","short":"git continue after a conflict is resolved","why":"","waits_on":[]}],"ideas":[],"goals":[
        \\{"epic":20,"title":"menard rebase and conflict verbs","total":2,"landed":0,"steps":[{"ticket":3,"state":"next"},{"ticket":4,"state":"next"}]}]}}
    );
    defer board.deinit();
    var shot = try planGridInto(&board, 120, .making, .where, making_mod.where_up_next);
    defer shot.app.grab.deinit(std.testing.allocator);
    // the list is the left of the frame; the card on the right names the goal and its steps too
    const list_w = 70;
    var rows: usize = 0;
    for (2..38) |y| {
        if (shot.grid.find(y, 0, list_w, "starts next") != null) continue;
        if (shot.grid.find(y, 0, list_w, "git rebase onto main and report conflicts") != null or shot.grid.find(y, 0, list_w, "git continue after a conflict is resolved") != null) {
            rows += 1;
            try std.testing.expect(shot.grid.find(y, 0, list_w, "menard rebase") == null);
        }
    }
    try std.testing.expectEqual(@as(usize, 2), rows);
}

test "Made's list of one goal's untried tickets is not headed by the goal's name again, no goal included" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":900,"repo":"arena","title":"stacks first-class","kind":"epic","status":"doing"},
        \\{"id":902,"repo":"arena","title":"stack card","status":"done","phase":"installed","epic_id":900},
        \\{"id":950,"repo":"babylon","title":"loose fix","status":"done","phase":"installed"}
        \\],"plan":{"now":[],"next":[],"ideas":[],"made":[],
        \\"goals":[{"epic":900,"title":"stacks first-class","repo":"arena","stack":"team","land":"each","total":1,"landed":1,
        \\ "steps":[{"ticket":902,"state":"landed"}]}],
        \\"made_by_goal":[{"project":"ficciones",
        \\ "goals":[{"id":900,"title":"stacks first-class","done":1,"total":1,"to_try":1,"last_landed_at":"2026-11-23T06:50:00Z","steps":[
        \\  {"ticket":902,"repo":"arena","short":"stack card","landed_at":"2026-11-23T06:50:00Z","verdict":"not_tried","installed":true,"changed":""}],"more":0}],
        \\ "alone":[{"ticket":950,"repo":"babylon","short":"loose fix","landed_at":"2026-11-23T06:00:00Z","verdict":"not_tried","installed":true,"changed":""}],"alone_more":0}]}}
    );
    defer board.deinit();
    for ([_]usize{ 0, 1 }) |line| {
        var shot = try planGridInto(&board, 120, .made, .untried, line);
        defer shot.app.grab.deinit(std.testing.allocator);
        var sheet: sheets.Sheet = undefined;
        try std.testing.expect(plan_ctl.planSheet(&shot.app, &sheet));
        const pane = draw_tabs.makingLayout(&shot.app, &sheet).?.list;
        const list: sheets.Rect = .{ .x = pane.x, .y = pane.y, .w = pane.w, .h = pane.h };
        const title = rowWith(&shot.grid, list, if (line == 0) "stacks first-class \u{b7} 1" else "no goal \u{b7} 1") orelse return error.NoTitle;
        const row = rowWith(&shot.grid, list, if (line == 0) "stack card" else "loose fix") orelse return error.NoRow;
        try std.testing.expectEqual(title + 1, row);
    }
}

test "Making's installing list leads a goal's line with its own stage: 2 installing · 1 building · 1 waiting on #4, not the goal's waiting alone" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"Inst A","status":"review","phase":"installing","epic_id":50,"blocked_by":[]},
        \\{"id":2,"repo":"arena","title":"Inst B","status":"review","phase":"installing","epic_id":50,"blocked_by":[]},
        \\{"id":3,"repo":"arena","title":"Build C","status":"doing","phase":"building","epic_id":50,"blocked_by":[]},
        \\{"id":5,"repo":"arena","title":"Held D","status":"todo","phase":"up_next","epic_id":50,"blocked_by":[4]}],
        \\"plan":{"now":[{"ticket":1,"repo":"arena","title":"Inst A","state":"installing"},{"ticket":2,"repo":"arena","title":"Inst B","state":"installing"},
        \\{"ticket":3,"repo":"arena","title":"Build C","state":"building"}],"next":[],
        \\"goals":[{"epic":50,"title":"Ship","total":4,"landed":0,"steps":[
        \\{"ticket":1,"state":"installing"},{"ticket":2,"state":"installing"},{"ticket":3,"state":"building"},
        \\{"ticket":5,"state":"waiting","waits_on":[{"ticket":4}]}]}],"ideas":[],"made":[]}}
    );
    defer board.deinit();
    var shot = try planGridInto(&board, 120, .making, .where, making_mod.where_up_next + 5);
    defer shot.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(anyRow(&shot.grid, "2 installing \u{b7} 1 building \u{b7} 1 waiting on #4") != null);
    try std.testing.expect(anyRow(&shot.grid, "2 installing \u{b7} 2 installing") == null);

    var building = try planGridInto(&board, 120, .making, .where, making_mod.where_up_next + 1);
    defer building.app.grab.deinit(std.testing.allocator);
    try std.testing.expect(anyRow(&building.grid, "1 building \u{b7} 2 installing \u{b7} 1 waiting on #4") != null);
}

test "Making's installing list draws a goal once when its child goal sorts before it and it has a step of its own" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"in kid","status":"doing","phase":"installing"},
        \\{"id":2,"repo":"arena","title":"in top","status":"doing","phase":"installing"}],
        \\"plan":{"now":[{"ticket":1,"repo":"arena","title":"in kid","state":"installing"},{"ticket":2,"repo":"arena","title":"in top","state":"installing"}],"next":[],"ideas":[],"goals":[
        \\{"epic":31,"title":"Kidg","goal":30,"children":[],"total":1,"landed":0,"steps":[{"ticket":1,"state":"installing"}]},
        \\{"epic":30,"title":"Topg","children":[31],"total":2,"landed":0,"steps":[{"ticket":1,"state":"installing"},{"ticket":2,"state":"installing"}]}]}}
    );
    defer board.deinit();
    var shot = try planGridInto(&board, 120, .making, .where, 6);
    defer shot.app.grab.deinit(std.testing.allocator);
    var tops: usize = 0;
    for (2..38) |y| if (shot.grid.find(y, 0, 120, "\u{25c6} Topg") != null) {
        tops += 1;
    };
    try std.testing.expectEqual(@as(usize, 1), tops);
}

test "one session that built #3043 and now holds #3044 has its tag bright on #3044 and dim on #3043, and the card reads its path; a handoff reads C2 → C7" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":3043,"repo":"arena","title":"A","short":"first","status":"done","stage":"landed","epic_id":9,
        \\ "workers":[{"pane":"%4","from":"2026-12-05T10:00:00Z","to":"2026-12-05T10:30:00Z","why_ended":"landed"}]},
        \\{"id":3044,"repo":"arena","title":"B","short":"second","status":"doing","phase":"building","claimed_by":"%4","claimed_at":"2026-12-05T10:30:00Z","epic_id":9,
        \\ "workers":[{"pane":"%4","from":"2026-12-05T10:30:00Z"}]},
        \\{"id":3046,"repo":"arena","title":"C","short":"third","status":"todo","phase":"up_next","epic_id":9},
        \\{"id":3047,"repo":"arena","title":"D","short":"fourth","status":"doing","phase":"building","claimed_by":"%7","claimed_at":"2026-12-05T10:40:00Z",
        \\ "workers":[{"pane":"%2","from":"2026-12-05T10:00:00Z","to":"2026-12-05T10:40:00Z","why_ended":"handoff"},{"pane":"%7","from":"2026-12-05T10:40:00Z"}]}],
        \\"plan":{"now":[{"ticket":3044,"repo":"arena","state":"building","since":"2026-12-05T10:30:00Z"},{"ticket":3047,"repo":"arena","state":"building","since":"2026-12-05T10:40:00Z"}],"next":[],"ideas":[],
        \\"goals":[{"epic":9,"title":"Stack","short":"the stack","stack":"one_session","land":"together","total":3,"landed":1,
        \\"steps":[{"state":"landed","ticket":3043,"short":"first"},{"state":"building","ticket":3044,"short":"second"},{"state":"waiting","ticket":3046,"short":"third"}]}]}}
    );
    defer board.deinit();
    var app = homeApp(&board);
    app.epoch = tickets.epochOf("2026-12-05T10:45:00Z").?;
    app.roles = bench.roles();
    const r = app.roles.?;
    const making_draw = @import("draw_making.zig");
    const given = board.plan().?;
    var buf: [16384]u8 = undefined;
    var out: Writer = .fixed(&buf);
    try making_draw.ticketRow(&app, &out, r, tabs.listRow(given, .goals, 3043, null), 0, 0, 60, false, 0, true);
    try making_draw.ticketRow(&app, &out, r, tabs.listRow(given, .goals, 3044, null), 0, 1, 60, false, 0, true);
    const cells = out.buffered();
    const g = try bench.Grid.init(cells);
    try std.testing.expectEqual(@as(?usize, 55), g.find(0, 0, 60, "C4"));
    try std.testing.expectEqual(@as(?usize, 55), g.find(1, 0, 60, "C4"));
    const color = @import("color.zig");
    const hue = r.repo[4];
    try std.testing.expect(!std.meta.eql(hue, color.dimFg(hue, r.panel)));
    try bench.expectCell(cells, 55, 1, 'C', hue, r.panel);
    try bench.expectCell(cells, 55, 0, 'C', color.dimFg(hue, r.panel), r.panel);

    var card_buf: [16384]u8 = undefined;
    var card_out: Writer = .fixed(&card_buf);
    const rollup = @import("rollup.zig");
    try rollup.paint(&app, &card_out, r, app.cardById(3044).?, 0, 0, 80, 14);
    try rollup.paint(&app, &card_out, r, app.cardById(3047).?, 0, 20, 80, 14);
    const cg = try bench.Grid.init(card_out.buffered());
    var line: [128]u8 = undefined;
    try std.testing.expectEqualStrings("C4 · built #3043 → now #3044 · next #3046", std.mem.trimEnd(u8, cg.line(&line, 2, 1, 80), " "));
    try std.testing.expectEqualStrings("C2 → C7, handoff · now #3047", std.mem.trimEnd(u8, cg.line(&line, 22, 1, 80), " "));
}
