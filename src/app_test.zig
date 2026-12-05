const std = @import("std");
const keys = @import("keys.zig");
const menu = @import("menu.zig");
const tickets = @import("board.zig");
const feed = @import("feed.zig");
const menard_feed = @import("menard_feed.zig");
const sheets = @import("plan.zig");
const capture = @import("report.zig");
const draw = @import("draw.zig");
const draw_plan = @import("draw_plan.zig");
const win_feed = @import("win_feed.zig");
const win_top = @import("win_top.zig");
const win_repos = @import("win_repos.zig");
const win_move = @import("win_move.zig");
const win_scope = @import("win_scope.zig");
const tabs = @import("tabs.zig");
const draw_test = @import("draw_test.zig");
const making_mod = @import("making.zig");
const side = @import("side.zig");
const draw_tabs = @import("draw_tabs.zig");
const draw_lanes = @import("draw_lanes.zig");
const draw_making = @import("draw_making.zig");
const app_mod = @import("app.zig");
const model = @import("model.zig");
const tmux_sync = @import("tmux_sync.zig");
const win_session = @import("win_session.zig");
const mouse = @import("mouse.zig");
const plan_ctl = @import("plan_ctl.zig");
const lane_ctl = @import("lane_ctl.zig");
const leader = @import("leader.zig");
const modal_ctl = @import("modal_ctl.zig");
const keybar = @import("keybar.zig");
const Writer = std.Io.Writer;
const App = app_mod.App;
const Session = model.Session;
const Window = model.Window;
const Pane = model.Pane;
const Mark = model.Mark;
const Review = model.Review;
const HomeView = model.HomeView;
const CommitFiles = app_mod.CommitFiles;
const DetailLines = app_mod.DetailLines;
const max_repos = app_mod.max_repos;
const rowNames = app_mod.rowNames;
const gateLastRun = app_mod.gateLastRun;
const gateStage = app_mod.gateStage;
const gateOutput = app_mod.gateOutput;
const gateOutputRows = app_mod.gateOutputRows;
const detailWidth = app_mod.detailWidth;
const titleLines = app_mod.titleLines;
const cellCount = app_mod.cellCount;
const lastLines = app_mod.lastLines;
const tmuxQuote = app_mod.tmuxQuote;
const shellQuote = app_mod.shellQuote;
const givable = app_mod.givable;

test "a row of Claude Code's list of agents is a subagent's by its description" {
    try std.testing.expect(rowNames("general-purpose  Sleep ninety        8s · ↓ 54.0k tokens", "Sleep ninety"));
    try std.testing.expect(rowNames("Explore  Sleep ninety", "Sleep ninety"));
    try std.testing.expect(rowNames("general-purpose  Sleep… 43s · ↓ 58.1k tokens", "Sleep ninety"));
    try std.testing.expect(!rowNames("general-purpose  Sleep ninety one  8s", "Sleep ninety"));
    try std.testing.expect(!rowNames("general-purpose  Sleep eighty  8s · ↓ 5…", "Sleep ninety"));
    try std.testing.expect(!rowNames("main", "main"));
}

test lastLines {
    var buf: [256]u8 = undefined;
    try std.testing.expectEqualStrings("b\nc", lastLines("a\nb\nc\n\n", 2, &buf));
    try std.testing.expectEqualStrings("hi", lastLines("hi\n", 5, &buf));
    try std.testing.expectEqualStrings("", lastLines("", 5, &buf));
}

test tmuxQuote {
    var out: Writer.Allocating = .init(std.testing.allocator);
    defer out.deinit();
    try tmuxQuote(&out.writer, "a \"b\" $c #d\\");
    try std.testing.expectEqualStrings("\"a \\\"b\\\" \\$c ##d\\\\\"", out.written());
}

test shellQuote {
    var out: Writer.Allocating = .init(std.testing.allocator);
    defer out.deinit();
    try shellQuote(&out.writer, "{\"id\":27} it's");
    try std.testing.expectEqualStrings("'{\"id\":27} it'\\''s'", out.written());
}

test "hand off is a doing card's action while a Claude holds it, and no other card's" {
    var have: [12]App.CardAction = undefined;
    var c: tickets.Card = .{ .id = 1, .title = "a", .status = .doing, .claimed_by = "%3" };
    try std.testing.expect(std.mem.indexOfScalar(App.CardAction, modal_ctl.cardActions(&c, &have), .handoff) != null);
    c.claimed_by = null;
    try std.testing.expect(std.mem.indexOfScalar(App.CardAction, modal_ctl.cardActions(&c, &have), .handoff) == null);
    c.claimed_by = "%3";
    c.status = .todo;
    try std.testing.expect(std.mem.indexOfScalar(App.CardAction, modal_ctl.cardActions(&c, &have), .handoff) == null);
}

test "hand off asks the holding Claude through babylon say and types nothing into its pane" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try sendbackApp(sent, false);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    const c: tickets.Card = .{ .id = 920, .title = "a", .status = .doing, .claimed_by = "%3" };
    try modal_ctl.askHandoff(&app, &c);
    var got: [1024]u8 = undefined;
    const text = try sentText(sent, &got);
    try std.testing.expect(std.mem.indexOf(u8, text, "'babylon' 'say' '%3' 'Your human asks you to hand ##920 off: commit what is uncommitted as a WIP commit, then call handoff.'") != null);
    std.debug.print("GOT[{s}]\n", .{text});
    try std.testing.expect(std.mem.indexOf(u8, text, "send-keys") == null);
}

test "land and send back are the actions of a card whose stage is held, and no other card's" {
    var have: [12]App.CardAction = undefined;
    var c: tickets.Card = .{ .id = 1, .title = "a", .status = .review, .stage = "held" };
    const held = modal_ctl.cardActions(&c, &have);
    try std.testing.expect(std.mem.indexOfScalar(App.CardAction, held, .land) != null);
    try std.testing.expect(std.mem.indexOfScalar(App.CardAction, held, .send_back) != null);
    c.stage = "queued";
    try std.testing.expect(std.mem.indexOfScalar(App.CardAction, modal_ctl.cardActions(&c, &have), .land) == null);
}

test "withdraw is a pipeline card's action until it lands, and bump only while it is queued" {
    var have: [12]App.CardAction = undefined;
    var c: tickets.Card = .{ .id = 1, .title = "a", .status = .review, .stage = "queued" };
    const has = struct {
        fn in(list: []App.CardAction, a: App.CardAction) bool {
            return std.mem.indexOfScalar(App.CardAction, list, a) != null;
        }
    }.in;
    try std.testing.expect(has(modal_ctl.cardActions(&c, &have), .pull) and has(modal_ctl.cardActions(&c, &have), .bump));
    c.stage = "verifying";
    try std.testing.expect(has(modal_ctl.cardActions(&c, &have), .pull) and !has(modal_ctl.cardActions(&c, &have), .bump));
    c.stage = "landed";
    try std.testing.expect(!has(modal_ctl.cardActions(&c, &have), .pull));
    c.status = .doing;
    c.stage = null;
    try std.testing.expect(!has(modal_ctl.cardActions(&c, &have), .pull));
}

test "a card is given only while it is free to claim, whatever its repo" {
    const free: tickets.Card = .{ .id = 1, .title = "a", .status = .todo };
    try std.testing.expect(givable(&free));
    var c = free;
    c.blocked_by = &.{2};
    try std.testing.expect(!givable(&c));
    c = free;
    c.claimed_by = "%3";
    try std.testing.expect(!givable(&c));
    c = free;
    c.handed_to = "%3";
    try std.testing.expect(!givable(&c));
    c = free;
    c.status = .backlog;
    try std.testing.expect(!givable(&c));
    c = free;
    c.kind = "epic";
    try std.testing.expect(!givable(&c));
}

test "the session to go back to is forgotten once it, or the orchestrator's, is gone, the column keeping the keys" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    defer app.deinit();
    app.current = 2;
    const eq = std.testing.expectEqual;

    app.home = .{ .back = 1, .focus = .orchestrator };
    try tmux_sync.onSessions(&app, "$1 0 0 work\n$2 1 0 orchestrator\n");
    try eq(@as(?u32, 1), app.home.?.back);
    try eq(.orchestrator, app.home.?.focus);

    try tmux_sync.onSessions(&app, "$2 1 0 orchestrator\n");
    try eq(@as(?u32, null), app.home.?.back);

    app.home.?.back = 1;
    try tmux_sync.onSessions(&app, "$1 0 0 work\n");
    try eq(@as(?u32, null), app.home.?.back);
    try eq(.orchestrator, app.home.?.focus);
}

test "the session made for the column stays out of the switcher's list, wanted or taken" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.deinit();
    const eq = std.testing.expectEqual;
    try tmux_sync.onSessions(&app, "$1 0 0 work\n");
    app.columnStarted(true, "%7 $5\n");
    try tmux_sync.onSessions(&app, "$1 0 0 work\n$5 1 0 3\n");
    try eq(@as(usize, 1), app.listedSessions());
    try eq(@as(usize, 2), app.sessions.items.len);
    app.column_want = null;
    try tmux_sync.onSessions(&app, "$1 0 0 work\n$5 1 0 3\n");
    try eq(@as(usize, 1), app.listedSessions());
}

test "a session marked @arena_column that this arena did not make, as after a restart, stays out of the list" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    defer app.deinit();
    try tmux_sync.onSessions(&app, "$1 0 0 work\n$5 1 1 3 with spaces\n");
    try std.testing.expectEqual(@as(usize, 1), app.listedSessions());
    try std.testing.expectEqual(@as(usize, 2), app.sessions.items.len);
    try std.testing.expectEqualStrings("3 with spaces", app.sessions.items[1].name);
}

test "home: the board with the orchestrator's column focused, its own keys while no window is in it" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    defer app.deinit();
    const expect = std.testing.expect;
    try app.goHome();
    try expect(app.home != null and !plan_ctl.planShown(&app));
    app.home = null;

    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"repo":"arena","title":"a","status":"todo"}],"plan":{"next":[]}}
    );
    app.normal = true;
    try app.goHome();
    try expect(app.home.?.focus == .plan);
    // at half a screen the plan has it all, the column one key away
    try expect(app.halfHome() and !app.sided() and !app.columnFocused());
    try expect(app.orchestratorState() == .off);

    try app.openDrawer();
    try expect(app.drawerOpen() and app.sided() and app.columnFocused() and !app.normal);
    try expect(!app.typing());
    try app.closeDrawer();
    try expect(app.drawerOpen() and app.home.?.focus == .plan and !app.columnFocused());

    try app.openDrawer();
    app.home.?.focus = .orchestrator;
    app.home.?.help = true;
    const was = app.kept().?;
    try expect(!was.view.help and was.view.focus == .orchestrator);
    app.home.?.help = false;
    _ = try app.onInput("q");
    try expect(app.home != null and app.home.?.focus == .plan);
    try app.closeBoard();
    try app.restore(was);
    try expect(app.home != null and app.columnFocused());
}

test "the column is beside the plan from 160 columns, and under that once Alt+l or the fold key asks for it" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    defer app.deinit();
    const expect = std.testing.expect;
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"repo":"arena","title":"a","status":"todo"}],"plan":{"next":[]}}
    );
    app.term_w = App.beside_from;
    try app.goHome();
    try expect(app.sided() and app.home.?.focus == .plan);

    app.term_w = App.beside_from - 1;
    try expect(!app.sided());
    try app.onChord('l');
    try expect(app.home != null and app.sided() and app.columnFocused());
    try app.closeDrawer();
    try expect(app.home != null and !app.sided());

    try app.foldSide();
    try expect(app.sided() and app.home.?.focus == .plan);
    try app.foldSide();
    try expect(!app.sided());
}

test "the column that has the keys stays beside the plan when the screen narrows under 160" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.deinit();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1,"repo":"arena","title":"a","status":"todo"}],"plan":{"next":[]}}
    );
    app.term_w = App.beside_from;
    try app.goHome();
    app.home.?.focus = .orchestrator;
    try app.resized(App.beside_from - 1, 40, 0, 0);
    try std.testing.expect(app.sided() and app.columnFocused());
}

test "a stalled Claude outranks one waiting, says its error, and draws its own glyph" {
    var stalled: Window = .{ .id = 1, .name = @constCast("a"), .claude = .stalled, .info = @constCast("\t\t\tYou are out of usage credits.") };
    var waiting: Window = .{ .id = 2, .name = @constCast("b"), .claude = .waiting };
    var wins = [_]*Window{ &waiting, &stalled };
    var s: Session = .{ .id = 1, .name = @constCast("s") };
    s.wins = .fromOwnedSlice(&wins);
    try std.testing.expectEqual(Mark.stalled, App.sessionMark(&s));
    try std.testing.expectEqual(@as(usize, 1), App.sessionCount(&s));
    try std.testing.expectEqualStrings("You are out of usage credits.", stalled.detail());
}

test "the column's head says the orchestrator's state: its Claude's, else restarting while babylon keeps it on, else off" {
    var orch: Session = .{ .id = 2, .name = @constCast("orchestrator") };
    var win: Window = .{ .id = 1, .name = @constCast("orch") };
    var wins = [_]*Window{&win};
    orch.wins = .fromOwnedSlice(&wins);
    var sessions = [_]*Session{&orch};
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    const eq = std.testing.expectEqual;
    try eq(.off, app.orchestratorState());
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"orchestrator":{"on":true,"running":false}}
    );
    defer app.board.?.deinit();
    try eq(.restarting, app.orchestratorState());
    app.babylon_down = true;
    try eq(.down, app.orchestratorState());
    app.babylon_down = false;
    app.sessions = .fromOwnedSlice(&sessions);
    try eq(.idle, app.orchestratorState());
    app.babylon_down = true;
    try eq(.down, app.orchestratorState());
    app.babylon_down = false;
    win.claude = .working;
    try eq(.working, app.orchestratorState());
    win.claude = .waiting;
    try eq(.waiting, app.orchestratorState());
    win.claude = .stalled;
    try eq(.stalled, app.orchestratorState());
    app.sessions = .empty;
    app.board.?.deinit();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"orchestrator":{"on":false,"running":false}}
    );
    try eq(.off, app.orchestratorState());
}

test "a refused report says babylon's reason, a filed one its number, and both go with the next key" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    defer app.deinit();
    try app.reportAnswered("no babylon: repo arena is held\nmore\n");
    try std.testing.expectEqualStrings("babylon: repo arena is held", app.report_said.?);
    try std.testing.expect(app.report_failed);
    try app.reportAnswered("ok #741 the thing\n");
    try std.testing.expectEqualStrings("filed #741", app.report_said.?);
    try std.testing.expect(!app.report_failed);
    try app.reportAnswered("ok \n");
    try std.testing.expectEqualStrings("filed", app.report_said.?);
    try std.testing.expect(!app.report_failed);
}

test "a window babylon starts leaves home open on Plan and the strip where it was" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent, "{\"tickets\":[]}");
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    app.home.?.focus = .plan;
    app.current = 1;
    var line = "%window-add @9".*;
    try tmux_sync.onLine(&app, &line);
    var selected = "%session-window-changed $1 @9".*;
    try tmux_sync.onLine(&app, &selected);
    try std.testing.expect(app.home != null);
    try std.testing.expect(app.home.?.focus == .plan);
    try std.testing.expect(!app.follow_active);
    try std.testing.expect(app.want_list);
}

test "a card longer than the column scrolls with j and the wheel, and a page at a time with space and b" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent, "{\"tickets\":[{\"id\":7,\"repo\":\"arena\",\"title\":\"Long\",\"status\":\"doing\",\"checks\":[]}]," ++ plan_tail);
    defer app.pending.deinit(std.testing.allocator);
    defer app.detail_asked.deinit(std.testing.allocator);
    defer app.detail.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    app.roles = @import("parts.zig").roles();
    app.now = 10_000;
    app.home.?.focus = .plan;
    app.home.?.detail = 7;
    for (0..200) |n| try app.detail.print(std.testing.allocator, "line {d}\n", .{n});
    const view = &app.home.?;

    try app.homeKey("j");
    try std.testing.expectEqual(@as(usize, 1), view.detail_scroll);
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 65, .x = 80, .y = 10, .release = false }));
    try std.testing.expectEqual(@as(usize, 2), view.detail_scroll);
    try app.homeKey(" ");
    try std.testing.expectEqual(2 + app.pageRows(), view.detail_scroll);
    try app.homeKey("b");
    try std.testing.expectEqual(@as(usize, 2), view.detail_scroll);
    try std.testing.expect(view.detail != null);
}

test "two reports in one second keep two captures" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var dir_buf: [std.fs.max_path_bytes]u8 = undefined;
    const dir_len = try tmp.dir.realPath(std.testing.io, &dir_buf);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = undefined, .epoch = 1000 };
    app.reports_dir = dir_buf[0..dir_len];
    var a: [std.fs.max_path_bytes]u8 = undefined;
    var b: [std.fs.max_path_bytes]u8 = undefined;
    const first = (try app.saveCapture("one", &a)).?;
    const second = (try app.saveCapture("two", &b)).?;
    try std.testing.expect(!std.mem.eql(u8, first, second));
    try std.testing.expect(std.mem.endsWith(u8, first, "/1000-0.txt"));
    try std.testing.expect(std.mem.endsWith(u8, second, "/1000-1.txt"));
}

test "`,` opens the settings card in the middle column, esc closes it, and a click on the head's pause opens it too" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.term_w = 140;
    app.view_w = 56;
    app.view_h = 24;
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"auto":{"on":true,"cap":4,"working":1}}
    );
    defer app.board.?.deinit();
    app.home = .{ .focus = .orchestrator };
    try app.homeKey(",");
    try std.testing.expectEqual(@as(?usize, 0), app.home.?.settings_pick);
    try std.testing.expect(app.home.?.focus == .plan);
    try app.homeKey("j");
    try std.testing.expectEqual(@as(?usize, 1), app.home.?.settings_pick);
    try app.homeKey("\x1b");
    try std.testing.expectEqual(@as(?usize, null), app.home.?.settings_pick);
    try std.testing.expect(app.home.?.focus == .orchestrator);

    app.board.?.parsed.value.pause = .{ .on = true, .safe = true };
    try plan_ctl.planAutoClick(&app);
    try std.testing.expect(app.home.?.settings_pick != null);
}

test "⏎ on a card's peek is left to home, not sent to a Claude's pane" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.term_w = 100;
    app.view_w = 100;
    app.view_h = 30;
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":4,"repo":"tlon","title":"d","status":"todo"},
        \\{"id":6,"repo":"tlon","title":"f","status":"todo"}
        \\]}
    );
    defer app.board.?.deinit();
    app.home = .{ .focus = .orchestrator };
    app.look = .{ .ticket = 6 };
    try std.testing.expect(!try app.lookKey("\r"));
    try std.testing.expect(app.look == null);
    try std.testing.expect(app.home.?.focus == .plan);
}

test "a gate run's last run is read into its stages, their results, times and output" {
    const text =
        \\#5 T
        \\
        \\run submitted 2026-11-24T04:00:00Z
        \\  rebase: ok (2026-11-24T04:00:01Z to 2026-11-24T04:00:02Z)
        \\run submitted 2026-11-24T05:00:00Z
        \\  rebase: ok (2026-11-24T05:00:01Z to 2026-11-24T05:00:05Z)
        \\  gate: failed (2026-11-24T05:00:05Z to 2026-11-24T05:02:03Z)
        \\    test "a" failed
        \\    expected 1
        \\
        \\  review: running (2026-11-24T05:02:03Z)
        \\
    ;
    const run = gateLastRun(text);
    try std.testing.expect(std.mem.startsWith(u8, run, "run submitted 2026-11-24T05:00:00Z"));
    const rebase = gateStage(run, "rebase").?;
    try std.testing.expectEqualStrings("ok", rebase.result);
    try std.testing.expectEqualStrings("2026-11-24T05:00:05Z", rebase.end.?);
    const gate = gateStage(run, "gate").?;
    try std.testing.expectEqualStrings("failed", gate.result);
    try std.testing.expectEqualStrings("    test \"a\" failed\n    expected 1\n", gate.body);
    const review = gateStage(run, "review").?;
    try std.testing.expectEqualStrings("running", review.result);
    try std.testing.expect(review.end == null);
    try std.testing.expect(gateStage(run, "land") == null);
}

test "the strip's normal keys: q does nothing, Q leaves, ? shows the keys, / opens the jump prompt" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.normal = true;
    try app.stripKey("q");
    try std.testing.expect(!app.quit and !app.strip_help and app.prompt == null and app.menu == null);
    try app.stripKey("?");
    try std.testing.expect(app.strip_help);
    try app.stripKey("/");
    try std.testing.expectEqual(menu.Prompt.What.jump, app.prompt.?.what);
    app.prompt = null;
    try app.stripKey("Q");
    try std.testing.expect(app.quit);
}

test "a key after the one that opened the menu, in the same read, is the menu's" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.normal = true;
    try app.menuKeys("mj");
    try std.testing.expect(!app.normal);
    try std.testing.expectEqual(@as(usize, 1), app.menu.?.selected);
}

test "a double Escape that closes the board forwards nothing to the pane under it" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    app.term_w = 80;
    app.view_w = 80;
    app.view_h = 24;
    const pane = try Pane.create(app.gpa, app.io, 12, 80, 24);
    defer pane.destroy(std.testing.allocator);
    var win: Window = .{ .id = 7, .name = @constCast("w") };
    defer win.panes.deinit(std.testing.allocator);
    try win.panes.append(std.testing.allocator, pane);
    var s: Session = .{ .id = 1, .name = @constCast("s") };
    var wins = [_]*Window{&win};
    s.wins = .fromOwnedSlice(&wins);
    var sessions = [_]*Session{&s};
    app.sessions = .fromOwnedSlice(&sessions);
    app.current = 1;
    app.home = .{};
    try app.menuKeys("\x1b\x1b");
    try std.testing.expect(app.home == null);
    var got: [64]u8 = undefined;
    try std.testing.expectEqual(@as(usize, 0), try sent.readPositionalAll(std.testing.io, &got, 0));
}

test "the jump prompt finds a ticket by its number or its title as well as a window" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":317,"repo":"arena","title":"Rail sorting","status":"todo"},{"id":8,"repo":"tlon","title":"Lights","status":"todo"}]}
    );
    defer app.board.?.deinit();
    var hits: [8]App.Hit = undefined;
    try std.testing.expectEqual(@as(usize, 1), app.jumpHits("#317", &hits));
    try std.testing.expectEqual(@as(u32, 317), hits[0].ticket.id);
    try std.testing.expectEqual(@as(usize, 1), app.jumpHits("lights", &hits));
    try std.testing.expectEqual(@as(u32, 8), hits[0].ticket.id);
}

test "the switcher: s opens it, j k move, J K move a session, x asks, a typed key filters" {
    var one: Session = .{ .id = 2, .name = @constCast("alpha") };
    var two: Session = .{ .id = 3, .name = @constCast("beta") };
    var sessions = [_]*Session{ &one, &two };
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.sessions = .fromOwnedSlice(&sessions);
    app.normal = true;
    try app.menuKeys("s");
    try std.testing.expectEqual(menu.Prompt.What.jump, app.prompt.?.what);
    var rows: [App.max_rows]App.Row = undefined;
    try std.testing.expectEqual(@as(usize, 3), app.switcherRows("", &rows));
    try std.testing.expectEqual(@as(usize, 0), rows[0].session);
    try std.testing.expect(rows[2] == .new);
    try app.menuKeys("j");
    try std.testing.expectEqual(@as(usize, 1), app.prompt.?.selected);
    try app.menuKeys("k");
    try std.testing.expectEqual(@as(usize, 0), app.prompt.?.selected);
    try app.menuKeys("b");
    try std.testing.expectEqualStrings("b", app.prompt.?.text());
    try std.testing.expectEqual(@as(usize, 1), app.switcherRows("b", &rows));
    app.prompt = .{ .what = .jump };
    try app.menuKeys("jx");
    try std.testing.expect(app.prompt == null);
    try std.testing.expectEqual(@as(u32, 3), app.doomed);
    try std.testing.expect(app.menu != null);
}

test "the switcher lists a waiting Claude whose ticket is gone or done after a working one, and says it landed" {
    const gpa = std.testing.allocator;
    var app: App = .{ .gpa = gpa, .io = undefined, .tmux_in = undefined };
    app.board = try tickets.Board.parse(gpa,
        \\{"tickets":[{"id":5,"repo":"arena","title":"Open one","status":"doing"},{"id":6,"repo":"arena","title":"Shut one","status":"done"}]}
    );
    defer app.board.?.deinit();
    var landed: Window = .{ .id = 1, .claude = .waiting, .name = @constCast("t3010-gone-ticket") };
    var shut: Window = .{ .id = 2, .claude = .waiting };
    var open: Window = .{ .id = 3, .claude = .working };
    var idle: Window = .{ .id = 4, .claude = .done };
    try landed.know(gpa, 1, 0, 0, 0, 0, "\t\t\t\tt3010-gone-ticket");
    try shut.know(gpa, 1, 0, 0, 0, 0, "\t\t\t\tt6-shut-one");
    try open.know(gpa, 1, 0, 0, 0, 0, "\t\t\t\tt5-open-one");
    try idle.know(gpa, 1, 0, 0, 0, 0, "\t\t\t\tmain");
    defer for ([_]*Window{ &landed, &shut, &open, &idle }) |w| gpa.free(w.info);
    var wins = [_]*Window{ &landed, &shut, &open, &idle };
    var s: Session = .{ .id = 1, .name = @constCast("babylon") };
    s.wins = .fromOwnedSlice(&wins);
    var sessions = [_]*Session{&s};
    app.sessions = .fromOwnedSlice(&sessions);
    var rows: [App.max_rows]App.Row = undefined;
    const n = app.switcherRows("", &rows);
    try std.testing.expectEqual(@as(usize, 6), n);
    try std.testing.expectEqual(@as(u32, 4), rows[0].claude.win.id);
    try std.testing.expectEqual(@as(u32, 3), rows[1].claude.win.id);
    try std.testing.expectEqual(@as(u32, 1), rows[2].claude.win.id);
    try std.testing.expectEqual(@as(u32, 2), rows[3].claude.win.id);
    var buf: [200]u8 = undefined;
    try std.testing.expectEqualStrings("#3010 landed · t3010-gone-ticket", app.claudeLabel(&buf, rows[2].claude));
    try std.testing.expectEqualStrings("#5 Open one", app.claudeLabel(&buf, rows[1].claude));
}

test "with no board yet, a Claude on a ticket's branch is not called landed" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    var win: Window = .{ .id = 1, .claude = .waiting, .name = @constCast("t3010-gone-ticket") };
    try win.know(std.testing.allocator, 1, 0, 0, 0, 0, "\t\t\t\tt3010-gone-ticket");
    defer std.testing.allocator.free(win.info);
    try std.testing.expectEqual(@as(?u32, null), app.landedTicket(&win));
}

test "a gate modal's scroll stops at the last line of the output it scrolls" {
    const run =
        \\run submitted 2026-11-24T05:00:00Z
        \\  rebase: ok (2026-11-24T05:00:01Z to 2026-11-24T05:00:05Z)
        \\  gate: failed (2026-11-24T05:00:05Z to 2026-11-24T05:02:03Z)
        \\    one
        \\    two
        \\
    ;
    try std.testing.expectEqual(@as(usize, 2), gateOutputRows(gateOutput(run), 40));
    try std.testing.expectEqualStrings("", gateOutput("run submitted x\n  rebase: ok (2026-11-24T05:00:01Z to 2026-11-24T05:00:05Z)\n"));
}

test "a capture tmux refuses, its pane gone, takes the cursor asked with it off what is awaited" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    defer app.deinit();
    try app.pending.appendSlice(app.gpa, &.{ .{ .modes = 9 }, .{ .capture = 9 }, .{ .cursor = 9 }, .sessions });
    const lines = [_][]const u8{
        "%begin 1 1 1", "0 0 0 0 0 0",         "%end 1 1 1",
        "%begin 1 2 1", "can't find pane: %9", "%error 1 2 1",
    };
    var buf: [32]u8 = undefined;
    for (lines) |line| {
        @memcpy(buf[0..line.len], line);
        try tmux_sync.onLine(&app, buf[0..line.len]);
    }
    try std.testing.expectEqual(@as(usize, 1), app.pending.items.len);
    try std.testing.expect(app.pending.items[0] == .sessions);
}

test "a list tmux refuses leaves every session, window and pane as it was, and the next list can be asked" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    defer app.pending.deinit(app.gpa);
    var win: Window = .{ .id = 3, .name = @constCast("w"), .info = @constCast("") };
    const pane = try Pane.create(app.gpa, app.io, 5, 10, 5);
    defer pane.destroy(app.gpa);
    try win.panes.append(app.gpa, pane);
    defer win.panes.deinit(app.gpa);
    var slots = [_]*Window{&win};
    var s: Session = .{ .id = 1, .name = @constCast("work"), .wins = .fromOwnedSlice(&slots) };
    var list = [_]*Session{&s};
    app.sessions = .fromOwnedSlice(&list);
    defer app.block.deinit(app.gpa);
    defer app.guard.deinit(app.gpa);
    app.listing = true;
    try app.pending.appendSlice(app.gpa, &.{ .sessions, .panes, .{ .capture = 5 } });
    const lines = [_][]const u8{
        "%begin 1 1 1", "server exited unexpectedly", "%error 1 1 1",
        "%begin 1 2 1", "server exited unexpectedly", "%error 1 2 1",
        "%begin 1 3 1", "no space for new pane",      "%error 1 3 1",
    };
    var buf: [32]u8 = undefined;
    for (lines) |line| {
        @memcpy(buf[0..line.len], line);
        try tmux_sync.onLine(&app, buf[0..line.len]);
    }
    try std.testing.expectEqual(@as(usize, 1), app.sessions.items.len);
    try std.testing.expectEqual(@as(usize, 1), s.wins.items.len);
    try std.testing.expectEqual(pane, win.panes.items[0]);
    try std.testing.expect(pane.seed != .done);
    try std.testing.expect(!app.listing);
}

test "the modes tmux refuses, its pane gone, take the capture and cursor asked with them off what is awaited" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    defer app.deinit();
    try app.pending.appendSlice(app.gpa, &.{ .{ .modes = 9 }, .{ .capture = 9 }, .{ .cursor = 9 }, .{ .modes = 10 } });
    const lines = [_][]const u8{ "%begin 1 1 1", "can't find pane: %9", "%error 1 1 1" };
    var buf: [32]u8 = undefined;
    for (lines) |line| {
        @memcpy(buf[0..line.len], line);
        try tmux_sync.onLine(&app, buf[0..line.len]);
    }
    try std.testing.expectEqual(@as(usize, 1), app.pending.items.len);
    try std.testing.expectEqual(@as(u32, 10), app.pending.items[0].modes);
}

test "a reply of another client's takes nothing off what is awaited, and each of arena's takes the oldest" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    defer app.deinit();
    app.switches = 1;
    try app.pending.appendSlice(app.gpa, &.{ .switched, .ignore, .sessions });
    const lines = [_][]const u8{
        "%begin 1 1 0", "other", "%end 1 1 0",
        "%begin 1 2 1", "",      "%end 1 2 1",
    };
    var buf: [32]u8 = undefined;
    for (lines) |line| {
        @memcpy(buf[0..line.len], line);
        try tmux_sync.onLine(&app, buf[0..line.len]);
    }
    try std.testing.expectEqual(@as(usize, 2), app.pending.items.len);
    try std.testing.expect(app.pending.items[0] == .ignore);
    try std.testing.expectEqual(@as(u32, 0), app.switches);
}

test "the session arena is headed for is kept only while tmux has a switch to it unanswered" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    const eq = std.testing.expectEqual;

    // two switches asked: the report of the first is on the way to the second
    app.heading = 2;
    app.switches = 2;
    tmux_sync.onSwitched(&app, false);
    tmux_sync.onSessionChanged(&app, 3);
    try eq(@as(?u32, 2), app.heading);
    tmux_sync.onSwitched(&app, false);
    tmux_sync.onSessionChanged(&app, 2);
    try eq(@as(?u32, null), app.heading);

    // refused: no report will come
    app.heading = 4;
    app.switches = 1;
    tmux_sync.onSwitched(&app, true);
    try eq(@as(?u32, null), app.heading);

    // answered, then the client moved elsewhere before the report of it came
    app.heading = 5;
    app.switches = 1;
    tmux_sync.onSwitched(&app, false);
    tmux_sync.onSessionChanged(&app, 6);
    try eq(@as(?u32, null), app.heading);
    try eq(@as(?u32, 6), app.current);
}

test "beside the board, the keys go by the session tmux was last asked for" {
    var work: Session = .{ .id = 1, .name = @constCast("work") };
    var orch: Session = .{ .id = 2, .name = @constCast("orchestrator") };
    var sessions = [_]*Session{ &work, &orch };
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.sessions = .fromOwnedSlice(&sessions);
    const expect = std.testing.expect;

    // the board opened from the human's session: the switch to the orchestrator's is unanswered
    app.home = .{ .back = 1 };
    app.current = 1;
    app.heading = 2;
    app.switches = 1;
    try expect(!app.typing());
    try app.onChord('l');
    try expect(app.home.?.focus == .orchestrator);
    try expect(app.typing());
    try app.onChord('l');
    try expect(app.home != null);

    // on the way back out of it, they are the board's
    app.current = 2;
    app.heading = 1;
    try expect(!app.typing());
}

test "a left click on the dots row is chrome, not the pane's" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.term_w = 80;
    app.view_w = 80;
    app.view_h = 24;
    const expect = std.testing.expect;
    try expect(app.paneClick(.{ .code = 0, .x = 10, .y = 23, .release = false }));
    try expect(!app.paneClick(.{ .code = 0, .x = 10, .y = 24, .release = false }));
}

test "a card's title wraps at a space onto its second row" {
    const eql = std.testing.expectEqualStrings;
    const short = titleLines("#3 Lights", 12);
    try eql("#3 Lights", short[0]);
    try eql("", short[1]);
    const long = titleLines("#3 Board cards look like cards", 12);
    try eql("#3 Board", long[0]);
    try eql("cards look like cards", long[1]);
    const at_space = titleLines("#3 Board cards", 8);
    try eql("#3 Board", at_space[0]);
    try eql("cards", at_space[1]);
    const one_word = titleLines("#3Boardcards", 8);
    try eql("#3Boardc", one_word[0]);
    try eql("ards", one_word[1]);
}

test "a card's modal runs a long title on over as many lines as it takes, none of it cut" {
    const card: tickets.Card = .{
        .id = 1,
        .title = "alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron pi rho sigma tau upsilon phi chi psi omega alpha beta gamma delta epsilon zeta eta theta iota kappa lambda",
        .status = .doing,
    };
    var head: App.CardHead = undefined;
    modal_ctl.cardHead(&card, 40, 0, false, &head);
    var rows: usize = 0;
    var last: []const u8 = "";
    for (head.lines[0..head.n], head.kinds[0..head.n]) |line, kind| if (kind == .plain) {
        try std.testing.expect(cellCount(line) <= 40);
        rows += 1;
        last = line;
    };
    try std.testing.expect(rows >= 5);
    try std.testing.expect(std.mem.endsWith(u8, last, "kappa lambda"));
}

test "a card's facts line is its repo, priority, state, holder and age, and a done card adds What changed and Checks" {
    var checks = [_]tickets.Check{.{ .n = 1, .text = "it glows", .result = "ok" }};
    const card: tickets.Card = .{
        .id = 1,
        .title = "Lights",
        .short = "lights on",
        .repo = "arena",
        .priority = "high",
        .status = .done,
        .stage = "landed",
        .claimed_by = "%3",
        .inserted_at = "1970-01-01T00:00:00Z",
        .checks = &checks,
    };
    var head: App.CardHead = undefined;
    modal_ctl.cardHead(&card, 80, 7200, false, &head);
    try std.testing.expectEqualStrings("arena · high · done · landed · held by %3 · filed 2h", head.lines[1]);
    var seen: usize = 0;
    for (head.lines[0..head.n], head.kinds[0..head.n]) |line, kind| {
        if (kind == .heading and (std.mem.eql(u8, line, "What changed for you") or std.mem.eql(u8, line, "Checks"))) seen += 1;
        if (kind == .sheet) try std.testing.expectEqualStrings("lights on", line);
        if (kind == .mark) try std.testing.expectEqualStrings("✓ 1 it glows", line);
    }
    try std.testing.expectEqual(@as(usize, 2), seen);
}

test "a card's detail runs its long lines on, broken at words within the box's width" {
    var lines = DetailLines.init("#3 Title\n\none two three four\n", 8);
    const want = [_][]const u8{ "#3 Title", "", "one two", "three", "four" };
    for (want) |line| try std.testing.expectEqualStrings(line, lines.next().?);
    try std.testing.expectEqual(null, lines.next());
}

test "a numbered step's second line sits under its text, and a long word is split" {
    var lines = DetailLines.init("1. right and wrong, then y/n\nabcdefghijkl", 16);
    try std.testing.expectEqualStrings("1. right and", lines.next().?);
    try std.testing.expectEqual(@as(?usize, null), lines.dropped);
    try std.testing.expectEqualStrings("   wrong, then", lines.next().?);
    try std.testing.expectEqual(@as(?usize, 1), lines.dropped);
    try std.testing.expectEqualStrings("   y/n", lines.next().?);
    try std.testing.expectEqualStrings("abcdefghijkl", lines.next().?);
    var narrow = DetailLines.init("abcdefghijkl", 5);
    try std.testing.expectEqualStrings("abcde", narrow.next().?);
    try std.testing.expectEqualStrings("fghij", narrow.next().?);
}

test "an Esc read with keys after it is a key of its own, and an arrow is three bytes" {
    try std.testing.expectEqual(@as(usize, 1), App.keyLen("\x1bi"));
    try std.testing.expectEqual(@as(usize, 1), App.keyLen("\x1bij"));
    try std.testing.expectEqual(@as(usize, 3), App.keyLen("\x1b[Aj"));
    try std.testing.expectEqual(@as(usize, 3), App.keyLen("\x1bOB"));
    try std.testing.expectEqual(@as(usize, 1), App.keyLen("\x1b["));
}

test "a review state is read from its number, and what is not one is none" {
    try std.testing.expectEqual(Review.none, Review.of(0));
    try std.testing.expectEqual(Review.landed, Review.of(1));
    try std.testing.expectEqual(Review.reviewed, Review.of(2));
    try std.testing.expectEqual(Review.queued, Review.of(3));
    try std.testing.expectEqual(Review.changes, Review.of(4));
    try std.testing.expectEqual(Review.none, Review.of(5));
}

test "an orchestrator's session, sorted last, is off the list and lists no agents" {
    var held: Window = .{ .id = 1, .claude = .working };
    var mine: Window = .{ .id = 2, .claude = .working };
    var helds = [_]*Window{&held};
    var mines = [_]*Window{&mine};
    var work: Session = .{ .id = 2, .name = @constCast("work") };
    work.wins = .fromOwnedSlice(&mines);
    var orch: Session = .{ .id = 3, .name = @constCast("orchestrator") };
    orch.wins = .fromOwnedSlice(&helds);
    var two = [_]*Session{ &work, &orch };
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    var one = [_]*Session{&work};
    app.sessions = .fromOwnedSlice(&one);
    try std.testing.expectEqual(@as(?usize, null), app.orchestratorSession());
    app.sessions = .fromOwnedSlice(&two);
    try std.testing.expectEqual(@as(usize, 1), app.listedSessions());
    var found: [4]App.Agent = undefined;
    try std.testing.expectEqual(@as(usize, 1), app.agents(&found));
    try std.testing.expectEqual(@as(u32, 2), found[0].win.id);
    try std.testing.expectEqual(@as(?usize, 1), app.orchestratorSession());

    var tlon: Session = .{ .id = 4, .name = @constCast("orchestrator-tlon") };
    var three = [_]*Session{ &work, &orch, &tlon };
    app.sessions = .fromOwnedSlice(&three);
    try std.testing.expectEqual(@as(usize, 1), app.listedSessions());
    try std.testing.expectEqual(@as(?usize, 1), app.orchestratorSession());
    try std.testing.expect(tlon.orchestratorOf("Tlon"));
    try std.testing.expect(!tlon.orchestratorOf("tl"));
    var dashed: Session = .{ .id = 5, .name = @constCast("orchestrator-my-proj") };
    try std.testing.expect(dashed.orchestratorOf("My Proj"));
    try std.testing.expect(dashed.orchestratorOf("My & Proj"));
    try std.testing.expect(!dashed.orchestratorOf("My Proj!"));
}

test "w on the gate card opens a read-only attach to babylon's own tmux server in a window, and g with no run says so" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent, "{\"tickets\":[]}");
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    defer app.clearReportSaid();
    var got: [2048]u8 = undefined;

    try app.gateModal();
    try std.testing.expectEqualStrings("no gate running", app.report_said.?);
    try std.testing.expectEqual(@as(?u32, null), app.home.?.detail);
    try std.testing.expectEqual(@as(usize, 0), (try sentText(sent, &got)).len);

    app.home.?.gate = true;
    app.home.?.detail = 7;
    try modal_ctl.modalKey(&app, "w");
    try expectSent(sent, &got, "env -u TMUX tmux -L babylon attach -r -t babylon-gate");
}

test "a session shows the review state that most wants looking at" {
    var a: Window = .{ .id = 1 };
    var b: Window = .{ .id = 2 };
    var c: Window = .{ .id = 3 };
    var wins = [_]*Window{ &a, &b, &c };
    var s: Session = .{ .id = 1 };
    s.wins = .fromOwnedSlice(&wins);
    try std.testing.expectEqual(Review.none, App.sessionReview(&s));
    a.review = .landed;
    try std.testing.expectEqual(Review.landed, App.sessionReview(&s));
    b.review = .reviewed;
    try std.testing.expectEqual(Review.reviewed, App.sessionReview(&s));
    c.review = .queued;
    try std.testing.expectEqual(Review.queued, App.sessionReview(&s));
    a.review = .changes;
    try std.testing.expectEqual(Review.changes, App.sessionReview(&s));
}

test "a card's modal says its session is now on another ticket and a ticket whose pane works one alone has no such line" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent,
        \\{"tickets":[{"id":7,"repo":"arena","title":"Old","status":"try","stage":"installing","claimed_by":"%9",
        \\"checks":[{"n":1,"text":"it is told","result":null}],"try":{"changed":"x","steps":["a"],"right":"r","wrong":"w"}},
        \\{"id":8,"repo":"arena","title":"New one","status":"doing","claimed_by":"%9"},
        \\{"id":9,"repo":"arena","title":"Lone","status":"doing","claimed_by":"%4"},
        \\{"id":10,"repo":"arena","title":"Old plain","status":"try","claimed_by":"%5"},
        \\{"id":11,"repo":"arena","title":"Next plain","status":"doing","claimed_by":"%5"}]}
    );
    defer app.pending.deinit(std.testing.allocator);
    defer app.detail_asked.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    app.home = .{ .detail = 7 };
    var head: App.CardHead = undefined;
    modal_ctl.modalHead(&app, modal_ctl.modalCard(&app).?, 60, false, &head);
    try std.testing.expectEqualStrings("its session is now on #8 New one \u{b7} f follows it", head.lines[0]);
    try std.testing.expectEqual(App.CardHead.Kind.moved, head.kinds[0]);
    app.home = .{ .detail = 9 };
    modal_ctl.modalHead(&app, modal_ctl.modalCard(&app).?, 60, false, &head);
    for (head.kinds[0..head.n]) |kind| try std.testing.expect(kind != .moved);
    app.home = .{ .detail = 10 };
    modal_ctl.modalHead(&app, modal_ctl.modalCard(&app).?, 60, false, &head);
    try std.testing.expect(std.mem.indexOfScalar(App.CardHead.Kind, head.kinds[0..head.n], .moved) != null);
    try modal_ctl.modalKey(&app, "f");
    try std.testing.expectEqual(@as(?u32, 11), app.home.?.detail);
}

test "a menu's centre is 15% of the view's height above dead centre, its top kept inside the view" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.term_w = 100;
    app.view_w = 100;
    app.view_h = 40;
    try std.testing.expectEqual(@as(u16, 8), app.menuBox(12).y);
    try std.testing.expectEqual(@as(u16, 0), app.menuBox(32).y);
    try std.testing.expectEqual(@as(u16, 0), app.menuBox(60).y);
}

test "a menu is centred left to right on the whole window, though the orchestrator's column is the view" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.term_w = 170;
    app.view_w = 60;
    app.view_h = 40;
    app.menu = .{ .items = &.{} };
    const width = app.menuFit(app.menu.?).boxWidth();
    try std.testing.expectEqual((170 - width) / 2, app.menuBox(12).x);
}

test "a card's modal says its overlaps, lines marked worse than file, and a todo card's clash" {
    var overlaps = [_]tickets.Overlap{
        .{ .ticket = 7, .kind = "lines", .files = &.{"src/draw.zig"} },
        .{ .ticket = 8, .kind = "file", .files = &.{"src/app.zig"} },
    };
    const doing: tickets.Card = .{ .id = 1, .title = "A", .status = .doing, .overlaps = &overlaps };
    var head: App.CardHead = undefined;
    modal_ctl.cardHead(&doing, 80, 0, false, &head);
    var seen: usize = 0;
    for (head.lines[0..head.n], head.kinds[0..head.n]) |line, kind| {
        if (std.mem.indexOf(u8, line, "overlaps #7: src/draw.zig") != null) {
            try std.testing.expect(kind == .warn);
            seen += 1;
        }
        if (std.mem.indexOf(u8, line, "overlaps #8: src/app.zig") != null) {
            try std.testing.expect(kind == .dim);
            seen += 1;
        }
    }
    try std.testing.expectEqual(@as(usize, 2), seen);
    const todo: tickets.Card = .{ .id = 2, .title = "B", .status = .todo, .clash = "waiting for #7: src/a.zig" };
    modal_ctl.cardHead(&todo, 80, 0, false, &head);
    var clash = false;
    for (head.lines[0..head.n]) |line| clash = clash or std.mem.indexOf(u8, line, "waiting for #7: src/a.zig") != null;
    try std.testing.expect(clash);
}

test "a card's modal lists every option of its ask and its words, and ⏎ answers the lit one" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    app.term_w = 80;
    app.view_w = 80;
    app.view_h = 24;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":4,"repo":"tlon","title":"d","status":"doing","ask":{"id":9,"question":"Which?","options":["a long first option that takes the whole row of the modal and more besides it","y","z"]}}
        \\],"needs_you":[{"id":"ask:9","kind":"ask","ticket":4,"repo":"tlon","text":"t",
        \\"actions":[{"key":"1","label":"a"},{"key":"c","label":"in words","argv":["babylon","answer","9","--words"],"needs":"words"}]}]}
    );
    defer app.board.?.deinit();
    app.home = .{ .detail = 4 };
    var buttons: [16]App.ModalButton = undefined;
    var rows: [4]u16 = undefined;
    var seen: usize = 0;
    var answer: []const u8 = "";
    for (modal_ctl.modalButtons(&app, &buttons)) |b| switch (b.action) {
        .option => {
            if (std.mem.eql(u8, b.key, "⏎")) {
                answer = b.label;
            } else {
                rows[seen] = b.y;
                seen += 1;
            }
        },
        .words => {
            rows[3] = b.y;
            try std.testing.expectEqualStrings("c", b.key);
        },
        else => {},
    };
    try std.testing.expectEqualStrings("answer 1", answer);
    try std.testing.expectEqual(@as(usize, 3), seen);
    try std.testing.expect(rows[0] < rows[1] and rows[1] < rows[2] and rows[2] < rows[3]);

    try modal_ctl.modalKey(&app, "\t");
    try modal_ctl.modalKey(&app, "\r");
    try std.testing.expectEqual(@as(?u32, null), app.home.?.detail);
    var got: [512]u8 = undefined;
    const len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(std.mem.indexOf(u8, got[0..len], "babylon answer 9 2") != null);
}

test "a card opened over the repos view has clickable buttons, and its ✕ closes the card and not the view" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    app.term_w = 80;
    app.view_w = 80;
    app.view_h = 24;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":4,"repo":"tlon","title":"d","status":"doing","ask":{"id":9,"question":"Which?","options":["x","y"]}}],
        \\"needs_you":[{"id":"ask:9","kind":"ask","ticket":4,"repo":"tlon","text":"t","actions":[{"key":"1","label":"x"}]}]}
    );
    defer app.board.?.deinit();
    app.home = .{ .detail = 4, .repos = true };
    var buttons: [16]App.ModalButton = undefined;
    const second = for (modal_ctl.modalButtons(&app, &buttons)) |b| {
        if (b.action == .option and std.mem.eql(u8, b.key, "2")) break b;
    } else return error.NoButton;
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 0, .x = second.x, .y = second.y, .release = false }));
    try std.testing.expectEqual(@as(?u32, null), app.home.?.detail);
    var got: [512]u8 = undefined;
    const len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(std.mem.indexOf(u8, got[0..len], "babylon answer 9 2") != null);
    try std.testing.expect(app.home.?.repos);

    app.home.?.detail = 4;
    const card = modal_ctl.modalRect(&app).?;
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 0, .x = card.x + card.w - 3, .y = card.y, .release = false }));
    try std.testing.expectEqual(@as(?u32, null), app.home.?.detail);
    try std.testing.expect(app.home.?.repos);
}

test "an idea's card: q closes the card, x close idea… asks why and closes the idea through babylon, and the card says closed or babylon's refusal" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    defer {
        for (app.refusals.items) |r| {
            std.testing.allocator.free(r.id);
            std.testing.allocator.free(r.text);
        }
        app.refusals.deinit(std.testing.allocator);
    }
    app.term_w = 100;
    app.view_w = 100;
    app.view_h = 24;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"backlog":[{"id":1201,"kind":"epic","title":"list","status":"backlog"}]}
    );
    app.home = .{ .detail = 1201 };

    var buttons: [16]App.ModalButton = undefined;
    var labels: [16][]const u8 = undefined;
    var n: usize = 0;
    for (modal_ctl.modalButtons(&app, &buttons)) |b| if (b.action == .close or (b.action == .card and b.action.card == .close)) {
        labels[n] = b.label;
        n += 1;
        try std.testing.expectEqualStrings(if (b.action == .close) "q" else "x", b.key);
    };
    try std.testing.expectEqual(@as(usize, 2), n);
    try std.testing.expectEqualStrings("close idea…", labels[0]);
    try std.testing.expectEqualStrings("close", labels[1]);

    try modal_ctl.modalKey(&app, "x");
    try std.testing.expectEqual(@as(?u32, 1201), app.home.?.detail);
    try std.testing.expect(app.prompt.?.what == .why);
    try std.testing.expectEqualStrings("close:1201", app.prompt.?.item());
    var typed = app.prompt.?;
    @memcpy(typed.buf[0..9], "a test, n");
    typed.len = 9;
    try app.sendWhy(typed);
    try std.testing.expect(app.prompt == null);
    try std.testing.expectEqual(@as(?u32, 1201), app.home.?.detail);
    var got: [1024]u8 = undefined;
    const len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(std.mem.indexOf(u8, got[0..len], "'babylon' 'close' '1201' '--why' 'a test, n'") != null);

    var head: App.CardHead = undefined;
    try app.refuse("close:1201", "babylon: #1201 has open steps: #5\n");
    modal_ctl.modalHead(&app, modal_ctl.modalCard(&app).?, 60, false, &head);
    try std.testing.expect(for (head.lines[0..head.n]) |line| {
        if (std.mem.eql(u8, line, "✗ not closed: babylon: #1201 has open steps: #5")) break true;
    } else false);

    app.board.?.deinit();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":1201,"kind":"epic","title":"list","status":"done"}],"backlog":[]}
    );
    defer app.board.?.deinit();
    try app.refuse("close:1201", "ok");
    modal_ctl.modalHead(&app, modal_ctl.modalCard(&app).?, 60, false, &head);
    try std.testing.expect(for (head.lines[0..head.n]) |line| {
        if (std.mem.eql(u8, line, "✓ closed")) break true;
    } else false);
}

test "a backlog ticket's card with an open ask lists its options, and 1 answers it" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    app.term_w = 80;
    app.view_w = 80;
    app.view_h = 24;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"backlog":[
        \\{"id":4,"repo":"tlon","title":"d","status":"backlog","ask":{"id":9,"question":"Which?","options":["x","y","z"]}}
        \\],"needs_you":[{"id":"ask:9","kind":"ask","ticket":4,"repo":"tlon","text":"#4 tlon  asks: Which? (reminded)",
        \\"actions":[{"key":"1","label":"x","argv":["babylon","answer","9","1"]},{"key":"2","label":"y","argv":["babylon","answer","9","2"]},
        \\{"key":"3","label":"z","argv":["babylon","answer","9","3"]},{"key":"c","label":"in words","argv":["babylon","answer","9","--words"],"needs":"words"}]}]}
    );
    defer app.board.?.deinit();
    try std.testing.expectEqualStrings("Which?", app.board.?.backlog()[0].ask.?.question);
    app.home = .{ .detail = 4 };

    var buttons: [16]App.ModalButton = undefined;
    var seen: usize = 0;
    for (modal_ctl.modalButtons(&app, &buttons)) |b| seen += @intFromBool(b.action == .option and !std.mem.eql(u8, b.key, "⏎"));
    try std.testing.expectEqual(@as(usize, 3), seen);

    try modal_ctl.modalKey(&app, "1");
    try std.testing.expectEqual(@as(?u32, 4), app.home.?.detail);
    var got: [512]u8 = undefined;
    const len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(std.mem.indexOf(u8, got[0..len], "'babylon' 'answer' '9' '1'") != null);
    try std.testing.expectEqualStrings("x…", app.flying("ask:9", 4).?.said());
    try std.testing.expect(app.sentSaid() != null);
}

test "a ticket with an open ask and a try sheet: the ask's row shows the ask and 1 answers it, the try row shows the sheet" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    app.term_w = 140;
    app.view_w = 140;
    app.view_h = 30;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":7,"repo":"arena","title":"Lights","status":"try","stage":"landed",
        \\"ask":{"id":9,"question":"When?","options":["now","later"]},
        \\"checks":[{"n":1,"text":"it is told","result":null}],"try":{"changed":"The lights come on."}}],
        \\"needs_you":[{"id":"ask:9","kind":"ask","ticket":7,"repo":"arena","text":"#7 arena  asks: When?",
        \\"actions":[{"key":"1","label":"now","argv":["babylon","answer","9","1"]},{"key":"2","label":"later","argv":["babylon","answer","9","2"]}]},
        \\{"id":"try:7","kind":"try","ticket":7,"repo":"arena","text":"#7 arena  try it","actions":[]}]}
    );
    defer app.board.?.deinit();
    const eq = std.testing.expectEqual;
    const ask_row: sheets.Row = .{ .kind = .need, .item = 0, .ticket = 7 };
    const try_row: sheets.Row = .{ .kind = .need, .item = 1, .ticket = 7 };

    var buttons: [16]App.ModalButton = undefined;
    app.home = .{ .detail = 7 };
    try std.testing.expect(!win_move.isOpen(&app, ask_row));
    try std.testing.expect(win_move.isOpen(&app, try_row));
    var tried: usize = 0;
    var options: usize = 0;
    for (modal_ctl.modalButtons(&app, &buttons)) |b| {
        tried += @intFromBool(b.action == .tried_ok);
        options += @intFromBool(b.action == .option);
    }
    try eq(@as(usize, 1), tried);
    try eq(@as(usize, 0), options);

    try modal_ctl.modalKey(&app, "1");
    var unsent: [64]u8 = undefined;
    try eq(@as(usize, 0), try sent.readPositionalAll(std.testing.io, &unsent, 0));
    try modal_ctl.modalKey(&app, "\r");
    try eq(@as(usize, 0), try sent.readPositionalAll(std.testing.io, &unsent, 0));

    app.home = .{ .detail = 7, .ask_first = true };
    try std.testing.expect(win_move.isOpen(&app, ask_row));
    try std.testing.expect(!win_move.isOpen(&app, try_row));
    tried = 0;
    options = 0;
    for (modal_ctl.modalButtons(&app, &buttons)) |b| {
        tried += @intFromBool(b.action == .tried_ok);
        options += @intFromBool(b.action == .option and !std.mem.eql(u8, b.key, "⏎"));
    }
    try eq(@as(usize, 0), tried);
    try eq(@as(usize, 2), options);

    try modal_ctl.modalKey(&app, "1");
    var got: [512]u8 = undefined;
    const len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(std.mem.indexOf(u8, got[0..len], "'babylon' 'answer' '9' '1'") != null);
}

test "a send-back with an open ask on one ticket: the card opened from the send-back row marks that row open, and from the ask row the ask's" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    app.term_w = 140;
    app.view_w = 140;
    app.view_h = 30;
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":7,"repo":"arena","title":"Lights","status":"doing",
        \\"ask":{"id":9,"question":"When?","options":["now","later"]}}],
        \\"needs_you":[{"id":"ask:9","kind":"ask","ticket":7,"repo":"arena","text":"#7 asks","actions":[]},
        \\{"id":"back-7","kind":"sent_back","ticket":7,"repo":"arena","text":"#7 sent back","actions":[]}]}
    );
    defer app.board.?.deinit();
    const ask_row: sheets.Row = .{ .kind = .need, .item = 0, .ticket = 7 };
    const back_row: sheets.Row = .{ .kind = .need, .item = 1, .ticket = 7 };

    app.home = .{ .detail = 7 };
    try std.testing.expect(win_move.isOpen(&app, back_row));
    app.home = .{ .detail = 7, .ask_first = true };
    try std.testing.expect(win_move.isOpen(&app, ask_row));
    try std.testing.expect(!win_move.isOpen(&app, back_row));

    app.board.?.deinit();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"needs_you":[{"id":"ask:9","kind":"ask","ticket":7,"repo":"arena","text":"#7 asks","actions":[]}]}
    );
    try std.testing.expect(win_move.isOpen(&app, ask_row));
}

test "in Workbench's look a click on a popup's option answers the ask and one on its ✕ closes it" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    app.term_w = 80;
    app.view_w = 80;
    app.view_h = 24;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":4,"repo":"tlon","title":"d","status":"doing","ask":{"id":9,"question":"Which?","options":["x","y"]}}
        \\]}
    );
    defer app.board.?.deinit();
    app.home = .{ .detail = 4 };
    const eq = std.testing.expectEqual;
    const rect = modal_ctl.modalRect(&app).?;

    var buttons: [16]App.ModalButton = undefined;
    const second = for (modal_ctl.modalButtons(&app, &buttons)) |b| {
        if (b.action == .option and b.action.option == 2) break b;
    } else return error.NoOption;
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 0, .x = second.x + 1, .y = second.y, .release = false }));
    try eq(@as(?u32, null), app.home.?.detail);
    var got: [512]u8 = undefined;
    const len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(std.mem.indexOf(u8, got[0..len], "babylon answer 9 2") != null);

    app.home.?.detail = 4;
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 0, .x = rect.x + rect.w - 4, .y = rect.y, .release = false }));
    try eq(@as(?u32, null), app.home.?.detail);
}

test "home with a board that did not parse says why, closes on q, and draws the plan once one parses" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    defer if (app.board) |*b| b.deinit();
    const expect = std.testing.expect;
    var buf: [128]u8 = undefined;

    try app.goHome();
    try std.testing.expectEqualStrings("waiting for babylon's board", app.boardWhy(&buf));
    try plan_ctl.setBoard(&app,
        \\{"tickets":[],"plan":{"now":[{"ticket":1,"repo":7}]}}
    );
    try expect(app.home != null and !plan_ctl.planShown(&app));
    try std.testing.expectEqualStrings("babylon's board didn't parse: UnexpectedToken", app.boardWhy(&buf));
    try app.homeKey("j");
    try expect(app.home != null);
    try app.homeKey("q");
    try expect(app.home == null);

    try plan_ctl.setBoard(&app,
        \\{"tickets":[]}
    );
    try app.goHome();
    try std.testing.expectEqualStrings("babylon's board has no plan yet", app.boardWhy(&buf));
    try app.homeKey("q");
    try expect(app.home == null);
    try plan_ctl.showPlan(&app, 1);
    try expect(app.home != null and !plan_ctl.planShown(&app));

    try plan_ctl.setBoard(&app,
        \\{"tickets":[],"plan":{"now":[{"ticket":1,"repo":null}]}}
    );
    try expect(plan_ctl.planShown(&app));
}

test "a board whose v is above the one arena knows keeps the last good board and view, and says it is newer" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    defer app.deinit();
    var buf: [128]u8 = undefined;
    try plan_ctl.setBoard(&app,
        \\{"v":5,"tickets":[]}
    );
    try std.testing.expectEqualStrings("babylon's board is newer than this arena", app.boardWhy(&buf));
    try plan_ctl.setBoard(&app,
        \\{"v":1,"tickets":[],"plan":{"now":[{"ticket":1,"repo":null}]}}
    );
    app.home = .{ .plan_pick = 1 };
    try plan_ctl.setBoard(&app,
        \\{"v":5,"tickets":[],"plan":{"now":[{"ticket":2,"repo":null}]}}
    );
    try std.testing.expectEqual(@as(u32, 1), app.board.?.plan().?.now[0].ticket);
    try std.testing.expectEqual(@as(usize, 1), app.home.?.plan_pick);
    try std.testing.expectEqualStrings("babylon's board is newer than this arena · showing the last good one", app.report_said.?);
}

test "a board that does not parse once there is one leaves it and the view as they were, says so in the foot, and the next good one takes the say back" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    defer app.deinit();
    const expect = std.testing.expect;
    const good =
        \\{"tickets":[],"plan":{"now":[{"ticket":1,"repo":null}]}}
    ;
    try plan_ctl.setBoard(&app, good);
    app.home = .{ .plan_pick = 1 };
    try expect(plan_ctl.planShown(&app));

    try plan_ctl.setBoard(&app,
        \\{"tickets":[],"plan":{"now":[{"ticket":1,"repo":7}]}}
    );
    try expect(plan_ctl.planShown(&app));
    try expect(app.board_error == null);
    try std.testing.expectEqual(@as(usize, 1), app.home.?.plan_pick);
    try std.testing.expectEqualStrings("babylon's board didn't parse: UnexpectedToken · showing the last good one", app.report_said.?);
    try expect(app.report_failed);

    try plan_ctl.setBoard(&app, "not json");
    try std.testing.expectEqualStrings("babylon's board didn't parse: UnexpectedToken · showing the last good one", app.report_said.?);
    try expect(plan_ctl.planShown(&app));

    try plan_ctl.setBoard(&app, good);
    try expect(app.report_said == null);
    try expect(!app.board_kept);
    try expect(plan_ctl.planShown(&app));

    try plan_ctl.setBoard(&app, "not json");
    try app.updated(7, 0);
    try plan_ctl.setBoard(&app, good);
    try expect(!app.board_kept);
    try std.testing.expectEqualStrings("arena updated · #7", app.report_said.?);
}

test "the plan's pick lights its ticket's Your move item dim in the feed, and the feed's pick moves the plan's" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.term_w = 200;
    app.view_w = 60;
    app.view_h = 40;
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],
        \\"needs_you":[
        \\{"id":"a","kind":"ask","ticket":760,"repo":"arena","text":"Which?","actions":[]},
        \\{"id":"b","kind":"sent_back","ticket":338,"repo":"arena","text":"sent back","actions":[]},
        \\{"id":"c","kind":"ask","ticket":55,"repo":"arena","text":"Not in the plan","actions":[]}],
        \\"plan":{"now":[
        \\{"ticket":760,"repo":"arena","title":"One","state":"building"},
        \\{"ticket":338,"repo":"arena","title":"Two","state":"building"},
        \\{"ticket":99,"repo":"arena","title":"Three","state":"building"}]}}
    );
    defer app.board.?.deinit();
    app.home = .{ .focus = .plan, .deep = true, .deep_kind = .alone };
    app.top_tab = .move;
    const eq = std.testing.expectEqual;
    const view = &app.home.?;

    var f: feed.Feed = undefined;
    try std.testing.expect(app.feedOf(&f));
    const item_of = struct {
        fn at(ff: *const feed.Feed, ticket: u32) usize {
            for (0..ff.itemCount()) |i| if (ff.item(i).?.ticket == ticket) return ff.item(i).?.line;
            unreachable;
        }
    }.at;

    // the plan on a ticket the feed has an item for: that item is lit dim
    try plan_ctl.planKey(&app, "j");
    app.settleLit();
    try eq(App.FeedLit.dim, app.feedLit());
    try eq(item_of(&f, 338), app.feedLitItem(&f).?.line);

    // the feed's own pick on a ticket the plan is not on does not move what the plan lights
    view.pick = 2;
    app.settleLit();
    try eq(item_of(&f, 338), app.feedLitItem(&f).?.line);

    // a plan row the feed has no item for lights none
    view.plan_pick = 5;
    app.settleLit();
    try std.testing.expect(app.feedLitItem(&f) == null);

    // the plan pick moved by anything but a plan key (J and K reorder next so) is followed
    view.plan_pick = 0;
    app.settleLit();
    try eq(item_of(&f, 760), app.feedLitItem(&f).?.line);

    // the feed has the keys: its pick lights its ticket's row dim, and a ticket not in the plan none
    view.focus = .orchestrator;
    app.normal = true;
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    view.pick = 1;
    app.settleLit();
    try eq(App.FeedLit.focused, app.feedLit());
    for (sheet.rows[0..sheet.n]) |row| {
        if (row.kind == .now) try eq(row.ticket.? == 338, app.planRowLit(row));
    }
    view.pick = 2;
    app.settleLit();
    for (sheet.rows[0..sheet.n]) |row| if (row.win == .rail) try std.testing.expect(!app.planRowLit(row));

    // moving in the feed moves the plan's pick to the ticket's row, when it has one
    view.pick = 0;
    try std.testing.expect(try win_feed.press(&app, "j"));
    try eq(@as(usize, 1), view.plan_pick);
}

test "a click on an idea in Want's list picks it" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent,
        \\{"tickets":[],"plan":{"ideas":[{"epic":828,"title":"first","state":"idea"},{"epic":829,"title":"garden","state":"idea"}]}}
    );
    defer app.pending.deinit(std.testing.allocator);
    defer app.detail.deinit(std.testing.allocator);
    defer app.detail_asked.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    app.home = .{ .focus = .plan, .tab = .want };
    try plan_ctl.planKey(&app, "\r");
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try std.testing.expect(app.home.?.deep);
    const list = draw_tabs.makingLayout(&app, &sheet).?.list;
    try plan_ctl.planClick(&app, .{ .code = 0, .x = list.x + 4, .y = list.y + 2, .release = false });
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try std.testing.expectEqual(@as(?u32, 829), sheet.picked(app.home.?.plan_pick).?.ticket);
}

test "a planning session's interview is out of Making's needs-you line, and Want's planning idea row opens its plan ticket's card, where y answers it" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent,
        \\{"tickets":[{"id":6,"repo":"arena","kind":"ticket","title":"plan garden","status":"doing","priority":"med","blocked_by":[],"labels":["plan"],"claimed_by":"%2","branch":"t6","ask":{"id":9,"question":"Two things","options":[]}}],"backlog":[
        \\{"id":4,"repo":"arena","kind":"epic","title":"garden","status":"backlog"}
        \\],"needs_you":[{"id":"ask:9","kind":"ask","ticket":6,"repo":"arena","question_list":[{"question":"Which?","options":["A","B"],"recommend":1}],"text":"#4 arena  asks: Two things\n1. Which?: A (recommended) · B. Risks: none",
        \\"actions":[{"key":"y","label":"take every recommended","argv":["babylon","call","answer_ask","{}"]},{"key":"c","label":"in words","argv":["babylon","answer","9","--words"],"needs":"words"}]}],
        \\"plan":{"now":[],"next":[],"goals":[],"ideas":[{"epic":4,"title":"garden","state":"planning","plan_ticket":6,"pane":"%2","asks":1}]}}
    );
    defer app.pending.deinit(std.testing.allocator);
    defer app.detail.deinit(std.testing.allocator);
    defer app.detail_asked.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    var ls: making_mod.Lines = undefined;
    making_mod.lines(&app.board.?, .{}, .where, &ls);
    try std.testing.expectEqual(@as(usize, 0), ls.items[making_mod.where_needs].count);

    app.home = .{ .focus = .plan, .tab = .want };
    try plan_ctl.planKey(&app, "j");
    try plan_ctl.planKey(&app, "j");
    try plan_ctl.planKey(&app, "\r");
    try plan_ctl.planKey(&app, " ");
    try std.testing.expectEqual(@as(?u32, 6), app.home.?.detail);
    try modal_ctl.modalKey(&app, "y");
    var got: [512]u8 = undefined;
    const len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(std.mem.indexOf(u8, got[0..len], "'answer_ask'") != null);
}

test "Want opens on its window of planning asks, ⏎ on a line opens its card, and ⏎ on Making's empty needs-you line comes to the window" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent,
        \\{"tickets":[{"id":6,"repo":"arena","kind":"ticket","title":"plan garden","status":"doing","priority":"med","blocked_by":[],"labels":["plan"],"claimed_by":"%2","branch":"t6","ask":{"id":9,"question":"Two things","options":[]}}],"backlog":[
        \\{"id":4,"repo":"arena","kind":"epic","title":"garden","status":"backlog"}
        \\],"needs_you":[{"id":"ask:9","kind":"ask","ticket":6,"repo":"arena","text":"#4 arena  asks: Two things","actions":[]}],
        \\"plan":{"now":[],"next":[],"goals":[],"ideas":[{"epic":4,"title":"garden","state":"planning","plan_ticket":6,"pane":"%2","asks":1}]}}
    );
    defer app.pending.deinit(std.testing.allocator);
    defer app.detail.deinit(std.testing.allocator);
    defer app.detail_asked.deinit(std.testing.allocator);
    defer app.board.?.deinit();

    app.home = .{ .focus = .plan, .tab = .making };
    try plan_ctl.planAct(&app, &.{ .kind = .line, .item = tabs.lineItem(.where, making_mod.where_needs), .count = 0 }, "\r");
    try std.testing.expectEqual(tabs.Tab.want, app.home.?.tab);
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try std.testing.expectEqual(making_mod.Panel.plans, tabs.lineRow(sheet.picked(app.home.?.plan_pick).?.*).panel);
    try plan_ctl.planKey(&app, "\r");
    try std.testing.expectEqual(@as(?u32, 6), app.home.?.detail);
}

test "on a lanes board a click on a planning ask in the strip over the lanes opens its card, and the notice's landing does too" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent,
        \\{"tickets":[],"backlog":[{"id":8,"repo":"arena","title":"idea epic","kind":"epic","status":"backlog","priority":"med","blocked_by":[]}],
        \\"needs_you":[{"id":"a","kind":"interview","ticket":8,"repo":"arena","text":"interview","question_list":[{"question":"Which?","options":["x"],"recommend":1}]}],
        \\"projects":[{"name":"Ficciones","repos":["arena"],"flow":"lanes"}],
        \\"plan":{"now":[],"next":[],"goals":[{"epic":1,"title":"Fixes","short":"fixes","landed":0,"total":0,"steps":[]}],
        \\"lanes":[{"goal":1,"short":"fixes","title":"Fixes","fixes":true,"landed":0,"total":0,"items":[],"fix":[]}],"unplaced":{}}}
    );
    defer app.pending.deinit(std.testing.allocator);
    defer app.detail.deinit(std.testing.allocator);
    defer app.detail_asked.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    app.home = .{ .focus = .plan, .tab = .want };
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try std.testing.expect(draw_lanes.on(&app));
    const f = draw_tabs.frame(&app, &sheet);
    try plan_ctl.planClick(&app, .{ .code = 0, .x = f.x + 4, .y = f.y + 1, .release = false });
    try std.testing.expectEqual(@as(?u32, 8), app.home.?.detail);
    app.home.?.detail = null;
    try plan_ctl.showPlanning(&app, 8);
    try std.testing.expectEqual(@as(?u32, 8), app.home.?.detail);
}

test "on Want ⏎ on an idea plans it, and e and x edit and withdraw it" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    app.term_w = 200;
    app.view_w = 60;
    app.view_h = 40;
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"ideas":[
        \\{"epic":829,"title":"garden","state":"idea"},
        \\{"epic":831,"title":"retro","state":"draft","steps":7}]}}
    );
    defer app.board.?.deinit();
    app.home = .{ .focus = .plan, .tab = .want };
    const eq = std.testing.expectEqual;
    var got: [1024]u8 = undefined;

    try plan_ctl.planKey(&app, "\r");
    try plan_ctl.planKey(&app, "\r");
    var len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try expectSent(sent, &got, "babylon idea 829 --plan");

    const before = len;
    try plan_ctl.planDo(&app, "x");
    try std.testing.expectEqual(before, try sent.readPositionalAll(std.testing.io, &got, 0));
    try app.homeKey("y");
    len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(len > before);
    try expectSent(sent, &got, "babylon withdraw 829");

    // a draft has no e or x of its own yet
    _ = plan_ctl.comeBack(&app);
    try plan_ctl.planKey(&app, "j");
    try plan_ctl.planKey(&app, "j");
    try plan_ctl.planKey(&app, "\r");
    try plan_ctl.planDo(&app, "x");
    try plan_ctl.planDo(&app, "e");
    try eq(len, try sent.readPositionalAll(std.testing.io, &got, 0));

    // e on a kept idea opens its window, and closes the board
    const then = len;
    _ = plan_ctl.comeBack(&app);
    try plan_ctl.planKey(&app, "k");
    try plan_ctl.planKey(&app, "k");
    try plan_ctl.planKey(&app, "\r");
    try plan_ctl.planDo(&app, "e");
    len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(std.mem.indexOf(u8, got[then..len], "babylon edit 829") != null);
}

const moves_board =
    \\{"tickets":[
    \\{"id":326,"repo":"arena","kind":"epic","title":"board","status":"doing"},
    \\{"id":500,"repo":"arena","kind":"epic","title":"orchestrator","status":"doing"},
    \\{"id":760,"repo":"arena","title":"in a goal","status":"todo","epic_id":326},
    \\{"id":9,"repo":"arena","title":"in another","status":"todo","epic_id":500},
    \\{"id":2,"repo":"arena","title":"free","status":"todo"},
    \\{"id":4,"repo":"arena","title":"loose","status":"todo"}],
    \\"plan":{"driving":326,"next":[{"ticket":2,"repo":"arena","title":"free","why":"x"}],"goals":[
    \\{"epic":326,"title":"board","landed":1,"total":2,"steps":[{"ticket":760,"state":"todo"}]},
    \\{"epic":500,"title":"orchestrator","landed":0,"total":1,"steps":[{"ticket":9,"state":"todo"}]}],
    \\"made":[{"ticket":77,"repo":"arena","short":"landed thing","verdict":"untried",
    \\"evidence":[{"kind":"txt","path":"/e/77/how.txt"},{"kind":"gif","path":"/e/77/it moves.gif"}]}],
    \\"landed_today":{"count":0,"newest":[]},
    \\"not_planned":{"count":1,"follow_ups":0,"by_repo":{"arena":1}}}}
;

/// An app on `moves_board` showing `tab`, and the file babylon's commands are sent to.
fn movesApp(app: *App, sent: std.Io.File, tab: tabs.Tab) !void {
    app.* = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    app.term_w = 200;
    app.view_w = 60;
    app.view_h = 40;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator, moves_board);
    app.home = .{ .focus = .plan, .tab = tab };
}

/// What was sent to tmux has `want`; when it has not, says what it has.
fn expectSent(sent: std.Io.File, got: []u8, want: []const u8) !void {
    const text = try sentText(sent, got);
    if (std.mem.indexOf(u8, text, want) != null) return;
    // a command told to babylon goes with each of its words quoted
    var bare: [4096]u8 = undefined;
    var n: usize = 0;
    for (text) |c| if (c != '\'' and n < bare.len) {
        bare[n] = c;
        n += 1;
    };
    if (std.mem.indexOf(u8, bare[0..n], want) != null) return;
    std.debug.print("sent no `{s}`, but:\n{s}\n", .{ want, text });
    return error.TestExpectedEqual;
}

/// The pick put on the row of `kind` for ticket `id`: a thing of a tab's rail, or a row of one,
/// gone into.
fn pickTicket(app: *App, kind: sheets.Kind, id: u32) !void {
    for (std.enums.values(tabs.Tab)) |tab| {
        // Want draws a ticket of next as a row of next, Making as an entry of a line
        if (tab == .want and (kind == .next or kind == .now or kind == .step or kind == .goal)) continue;
        plan_ctl.showTab(app, tab);
        _ = plan_ctl.comeBack(app);
        if (pickOn(app, kind, id)) return;
        var sheet: sheets.Sheet = undefined;
        try std.testing.expect(plan_ctl.planSheet(app, &sheet));
        for (sheet.rows[0..sheet.n]) |thing| if (thing.win == .rail and tabs.opens(thing.kind)) {
            app.home.?.plan_pick = thing.pick.?;
            _ = plan_ctl.goDeeper(app);
            if (pickOn(app, kind, id)) return;
            _ = plan_ctl.comeBack(app);
        };
    }
    return error.NoRow;
}

fn pickOn(app: *App, kind: sheets.Kind, id: u32) bool {
    var sheet: sheets.Sheet = undefined;
    if (!plan_ctl.planSheet(app, &sheet)) return false;
    for (sheet.rows[0..sheet.n]) |row| {
        // Making's rows: a goal is its line in the panel of goals, a ticket an entry of a line
        const same = switch (kind) {
            .goal => row.kind == .line and row.under == id,
            .now, .next, .step, .todo => (row.kind == .entry or row.kind == kind) and row.ticket == id,
            else => row.kind == kind and row.ticket == id,
        };
        if (!same) continue;
        app.home.?.plan_pick = row.pick orelse continue;
        return true;
    }
    return false;
}

test "on Making ⏎ on a ticket of a line opens its card, whether it is in next or reviewing; g on a reviewing one opens its gate" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try movesApp(&app, sent, .making);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    app.board.?.deinit();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":21,"repo":"arena","title":"Running","status":"review"},{"id":2,"repo":"arena","title":"free","status":"todo"}],
        \\"plan":{"now":[{"ticket":21,"repo":"arena","title":"Running","state":"landing","stage":"reviewing"}],
        \\"next":[{"ticket":2,"repo":"arena","title":"free","why":"x"}],"goals":[],
        \\"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    app.board_dir = "arena-test-board";
    defer app.detail_asked.deinit(std.testing.allocator);
    var got: [2048]u8 = undefined;
    try pickTicket(&app, .next, 2);
    try plan_ctl.planKey(&app, "\r");
    try std.testing.expectEqual(@as(?u32, 2), app.home.?.detail);
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "babylon start") == null);
    app.home.?.detail = null;

    try pickTicket(&app, .now, 21);
    try plan_ctl.planKey(&app, "\r");
    try std.testing.expectEqual(@as(?u32, 21), app.home.?.detail);
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "gate 21") == null);
    app.home.?.detail = null;
    try plan_ctl.planDo(&app, "g");
    try expectSent(sent, &got, "gate 21");
}

test "on the plan a letter the menu holds does nothing typed; Ctrl+Space, its group and its key do it" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try movesApp(&app, sent, .making);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    var got: [2048]u8 = undefined;
    try pickTicket(&app, .goal, 500);
    try plan_ctl.planKey(&app, "d");
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "babylon drive") == null);

    try app.toggleMode();
    try std.testing.expectEqual(menu.Group.root, app.menu.?.group.?);
    try app.menuKeys("gd");
    try expectSent(sent, &got, "babylon drive 500");
    try std.testing.expect(app.menu == null);

    try app.toggleMode();
    try app.toggleMode();
    try std.testing.expect(app.menu == null);
    try std.testing.expect(app.home != null);
}

test "d on a goal of Making runs babylon drive, and on one of its steps does nothing" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try movesApp(&app, sent, .making);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    var got: [2048]u8 = undefined;
    try pickTicket(&app, .step, 760);
    try plan_ctl.planDo(&app, "d");
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "babylon drive") == null);

    try pickTicket(&app, .goal, 500);
    try plan_ctl.planDo(&app, "d");
    try expectSent(sent, &got, "babylon drive 500");
}

test "a page down the pane stops at a picture it would cut or pass" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.side_more = true;
    app.side_stop = 33;
    plan_ctl.paneScroll(&app, 44, true);
    try std.testing.expectEqual(@as(usize, 33), app.side_scroll);
    app.side_stop = null;
    plan_ctl.paneScroll(&app, 44, true);
    try std.testing.expectEqual(@as(usize, 77), app.side_scroll);
}

test "on a made thing y sends that it works and can be taken back; n asks for the sentence and sends it whole" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try movesApp(&app, sent, .made);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    var got: [4096]u8 = undefined;
    try pickTicket(&app, .made, 77);

    try app.homeKey("v");
    try expectSent(sent, &got, "'xdg-open' '/e/77/it moves.gif'");

    try app.homeKey("y");
    try expectSent(sent, &got, "babylon verdict 77 works");
    try std.testing.expectEqualStrings("#77 back to not tried", app.undo.?.said());
    try plan_ctl.planDo(&app, "u");
    try expectSent(sent, &got, "babylon verdict 77 untried");

    try app.homeKey("n");
    var prompt = app.prompt.?;
    try std.testing.expectEqualStrings("77:wrong", prompt.item());
    @memcpy(prompt.buf[0..8], "too slow");
    prompt.len = 8;
    try modal_ctl.sendTried(&app, prompt);
    try expectSent(sent, &got, "'babylon' 'verdict' '77' 'wrong' 'too slow'");
}

test "a close is asked before it is sent and can be taken back by name; a priority is chosen, not stepped" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try movesApp(&app, sent, .making);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    var got: [4096]u8 = undefined;
    try pickTicket(&app, .step, 760);

    try plan_ctl.planDo(&app, ">");
    var said: [240]u8 = undefined;
    try std.testing.expectEqualStrings("close #760 in a goal?  y close · n keep", plan_ctl.askingText(&app, &said).?);
    try app.homeKey("n");
    try std.testing.expect(app.asking == null);
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "update") == null);

    try plan_ctl.planDo(&app, ">");
    try app.homeKey("y");
    try expectSent(sent, &got, "babylon update 760 --status done");
    try std.testing.expectEqualStrings("reopen #760", app.undo.?.said());
    try plan_ctl.planDo(&app, "u");
    try expectSent(sent, &got, "babylon update 760 --status todo");
    try std.testing.expect(app.undo == null);

    try plan_ctl.planDo(&app, "p");
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "--priority") == null);
    try app.homeKey("h");
    try expectSent(sent, &got, "babylon update 760 --priority high");
    try std.testing.expectEqualStrings("#760 back to med", app.undo.?.said());
}

test "+ on a goal or one of its steps asks babylon for a ticket in it, on a ticket to do for one in none, elsewhere for a goal" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try movesApp(&app, sent, .making);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    var got: [4096]u8 = undefined;
    try pickTicket(&app, .goal, 500);
    try plan_ctl.planDo(&app, "+");
    try expectSent(sent, &got, "babylon new --epic 500");
    app.home = .{ .focus = .plan, .tab = .making };
    try pickTicket(&app, .step, 760);
    try plan_ctl.planDo(&app, "+");
    try expectSent(sent, &got, "babylon new --epic 326");
    app.home = .{ .focus = .plan, .tab = .making };

    try pickTicket(&app, .todo, 4);
    try plan_ctl.planDo(&app, "+");
    try expectSent(sent, &got, "babylon new || read _");
    app.home = .{ .focus = .plan, .tab = .making };

    try pickTicket(&app, .next, 2);
    try plan_ctl.planDo(&app, "+");
    try std.testing.expect(app.home.?.goal_open);
}

test "a asks into which goal, its ⏎ moves the ticket with babylon update --epic, and no goal says none" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try movesApp(&app, sent, .making);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    defer app.clearReportSaid();
    var got: [4096]u8 = undefined;
    const view = &app.home.?;

    try pickTicket(&app, .step, 760);
    try plan_ctl.planDo(&app, "a");
    try std.testing.expectEqual(@as(?u32, 760), view.into);
    try std.testing.expectEqual(@as(usize, 0), view.into_pick);
    try app.homeKey("j");
    try app.homeKey("\r");
    try std.testing.expectEqual(@as(?u32, null), view.into);
    try expectSent(sent, &got, "'babylon' 'update' '760' '--epic' '500'");

    try plan_ctl.planDo(&app, "a");
    try app.homeKey("j");
    try app.homeKey("j");
    try app.homeKey("j");
    try std.testing.expectEqual(@as(usize, 2), view.into_pick);
    try app.homeKey("\r");
    try expectSent(sent, &got, "'babylon' 'update' '760' '--epic' 'none'");

    try pickTicket(&app, .todo, 2);
    try plan_ctl.planDo(&app, "a");
    try std.testing.expectEqual(@as(usize, 2), view.into_pick);
    try app.homeKey("\x1b");
    try std.testing.expectEqual(@as(?u32, null), view.into);
}

test "⏎ on the landed goal's item in Needs you opens Making with the pick on its first goal, and its number runs the action the card lists" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try movesApp(&app, sent, .want);
    defer app.pending.deinit(std.testing.allocator);
    app.board.?.deinit();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":326,"repo":"arena","kind":"epic","title":"board","status":"doing"},{"id":760,"repo":"arena","title":"in a goal","status":"todo","epic_id":326}],
        \\"needs_you":[{"id":"drive:14","kind":"drive","ticket":14,"repo":"","text":"landed",
        \\"actions":[{"key":"1","label":"a","argv":["babylon","drive","326"]}]}],
        \\"plan":{"driving":14,"goals":[{"epic":326,"title":"board","landed":1,"total":2,"steps":[{"ticket":760,"state":"todo"}]}]}}
    );
    defer app.board.?.deinit();
    app.home = draw_test.inNeeds();
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try std.testing.expectEqual(sheets.Kind.need, sheet.picked(app.home.?.plan_pick).?.kind);
    var got: [2048]u8 = undefined;
    try plan_ctl.planKey(&app, "1");
    try expectSent(sent, &got, "babylon drive 326");
    try std.testing.expectEqual(tabs.Tab.making, app.home.?.tab);

    try plan_ctl.planKey(&app, "\r");
    try std.testing.expectEqual(tabs.Tab.making, app.home.?.tab);
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    const picked = sheet.picked(app.home.?.plan_pick).?;
    try std.testing.expectEqual(sheets.Kind.line, picked.kind);
    try std.testing.expectEqual(@as(?u32, 326), picked.under);
}

test "a goal's card has drive and a new ticket, a ticket's card has goal…, each by its key" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try movesApp(&app, sent, .making);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    defer app.clearReportSaid();
    var got: [4096]u8 = undefined;
    var have: [12]App.CardAction = undefined;
    const has = std.mem.indexOfScalar;
    const epic = app.cardById(326).?;
    try std.testing.expect(has(App.CardAction, modal_ctl.cardActions(epic, &have), .drive) != null);
    try std.testing.expect(has(App.CardAction, modal_ctl.cardActions(epic, &have), .new_ticket) != null);
    try std.testing.expect(has(App.CardAction, modal_ctl.cardActions(epic, &have), .goal) == null);
    try std.testing.expect(has(App.CardAction, modal_ctl.cardActions(app.cardById(760).?, &have), .goal) != null);
    try std.testing.expect(has(App.CardAction, modal_ctl.cardActions(app.cardById(760).?, &have), .drive) == null);

    app.home.?.detail = 326;
    var buttons: [48]App.ModalButton = undefined;
    var labels: usize = 0;
    for (modal_ctl.modalButtons(&app, &buttons)) |button| labels += @intFromBool(std.mem.eql(u8, button.label, "drive") or std.mem.eql(u8, button.label, "ticket"));
    try std.testing.expectEqual(@as(usize, 2), labels);
    try app.homeKey("d");
    try expectSent(sent, &got, "babylon drive 326");
    app.home.?.detail = 326;
    try app.homeKey("+");
    try expectSent(sent, &got, "babylon new --epic 326");
    app.home = .{ .focus = .plan, .tab = .making, .plan_pick = 2 };

    app.home.?.detail = 760;
    try app.homeKey("a");
    try std.testing.expectEqual(@as(?u32, 760), app.home.?.into);
    try std.testing.expectEqual(@as(?u32, null), app.home.?.detail);
}

const push_board =
    \\{"tickets":[],"needs_you":[{"id":"push:1","kind":"push","ticket":7,"repo":"arena","text":"3 commits to push",
    \\"actions":[{"key":"⏎","label":"push","argv":["babylon","push","arena"]},{"key":"l","label":"look","argv":["true"]}]}],
    \\"plan":{"goals":[]}}
;

test "⏎ on the picked Your move item runs its first action without opening it" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    app.term_w = 200;
    app.view_w = 60;
    app.view_h = 40;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator, push_board);
    defer app.board.?.deinit();
    app.home = draw_test.inNeeds();
    try plan_ctl.planKey(&app, "\r");
    try std.testing.expectEqual(@as(?u32, null), app.home.?.detail);
    var got: [1024]u8 = undefined;
    const len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(std.mem.indexOf(u8, got[0..len], "'babylon' 'push' 'arena'") != null);
}

const draft_board =
    \\{"tickets":[],"backlog":[
    \\{"id":830,"repo":"tlon","kind":"epic","title":"The bar shows what is safe to spend","status":"backlog"},
    \\{"id":832,"repo":"tlon","model":"claude-sonnet-5-5","title":"safe-to-spend as a file","status":"backlog","epic_id":830},
    \\{"id":833,"repo":"ficciones","model":"claude-haiku-5-5","title":"the bar reads it","status":"backlog","epic_id":830,"blocked_by":[832]}],
    \\"needs_you":[
    \\{"id":"ask:61","kind":"draft","ticket":830,"repo":"","text":"#830 The bar\n2 steps in 2 repos: tlon 1, ficciones 1","doc":null,
    \\ "actions":[{"key":"y","label":"go","argv":["babylon","adopt","830"]},{"key":"r","label":"reply","argv":["babylon","answer","61","--words"],"needs":"words"}]}],
    \\"plan":{"ideas":[{"epic":830,"title":"The bar","state":"draft","steps":2}]}}
;

test "space on a draft's tile opens its modal, j picks a step, y runs adopt and closes it, r opens the reply line" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    defer app.clearReportSaid();
    app.term_w = 200;
    app.view_w = 60;
    app.view_h = 40;
    app.board = try tickets.Board.parse(std.testing.allocator, draft_board);
    defer app.board.?.deinit();
    app.home = .{ .focus = .orchestrator };
    app.top_tab = .move;
    app.normal = true;
    const eq = std.testing.expectEqual;
    const view = &app.home.?;

    try std.testing.expect(try win_feed.press(&app, " "));
    try eq(@as(?u32, 830), view.draft);
    try eq(@as(@TypeOf(view.focus), .plan), view.focus);
    try app.homeKey("j");
    try eq(@as(usize, 1), view.draft_pick);
    try app.homeKey("j");
    try eq(@as(usize, 1), view.draft_pick);

    try app.homeKey("y");
    try eq(@as(?u32, null), view.draft);
    var got: [1024]u8 = undefined;
    const len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(std.mem.indexOf(u8, got[0..len], "'babylon' 'adopt' '830'") != null);

    plan_ctl.openDraft(&app, 830);
    try app.homeKey("r");
    try eq(@as(?u32, null), view.draft);
    try std.testing.expect(app.prompt.?.what == .words);
    try std.testing.expectEqualStrings("ask:61", app.prompt.?.item());
}

test "a click on a draft's modal: a step picks it, y go runs adopt once, off it closes it" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    defer app.clearReportSaid();
    app.term_w = 200;
    app.view_w = 60;
    app.view_h = 40;
    app.board = try tickets.Board.parse(std.testing.allocator, draft_board);
    defer app.board.?.deinit();
    app.home = draw_test.inNeeds();
    const eq = std.testing.expectEqual;
    const view = &app.home.?;

    plan_ctl.openDraft(&app, 830);
    const rect = plan_ctl.draftRect(&app).?;
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 0, .x = rect.x + 4, .y = rect.y + 4, .release = false }));
    try eq(@as(?u32, 830), view.draft);
    try eq(@as(usize, 1), view.draft_pick);
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 0, .x = rect.x + 4, .y = rect.y + 1, .release = false }));
    try eq(@as(?u32, 830), view.draft);

    // a click on the frame past the foot's words presses nothing
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 0, .x = rect.x + rect.w - 2, .y = rect.y + rect.h - 2, .release = false }));
    try eq(@as(?u32, 830), view.draft);

    // babylon's refusal is written where the draft's Needs you item reads it
    app.board_dir = "/tmp/arena-board";
    defer app.board_dir = null;
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 0, .x = rect.x + 3, .y = rect.y + rect.h - 2, .release = false }));
    try eq(@as(?u32, null), view.draft);
    var got: [2048]u8 = undefined;
    const len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try eq(@as(usize, 1), std.mem.count(u8, got[0..len], "'babylon' 'adopt' '830'"));
    try std.testing.expect(std.mem.indexOf(u8, got[0..len], "/refused-ask:61") != null);

    plan_ctl.openDraft(&app, 830);
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 0, .x = rect.x + 4, .y = rect.y + rect.h + 2, .release = false }));
    try eq(@as(?u32, null), view.draft);
}

test "⏎ on a draft's row on Plan opens the draft modal, and e edits the step picked" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    app.term_w = 200;
    app.view_w = 60;
    app.view_h = 40;
    app.board = try tickets.Board.parse(std.testing.allocator, draft_board);
    defer app.board.?.deinit();
    app.home = draw_test.inNeeds();
    const view = &app.home.?;
    try plan_ctl.planKey(&app, "\r");
    try std.testing.expectEqual(@as(?u32, 830), view.draft);
    try app.homeKey("j");
    try app.homeKey("e");
    var got: [1024]u8 = undefined;
    const len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(std.mem.indexOf(u8, got[0..len], "babylon edit 833") != null);
}

const sendback_board =
    \\{"tickets":[{"id":12,"repo":"arena","title":"Free after a send-back","status":"todo","stage":"failed"}],
    \\"needs_you":[{"id":"sendback:12","kind":"sendback","ticket":12,"repo":"arena","text":"✗ #12 arena  sent back, free: red",
    \\ "actions":[{"key":"G","label":"give","argv":null,"needs":"pick"},{"key":"⏎","label":"start","argv":null,"needs":"surface"}]}]
;

/// `sendback_board` once babylon has taken its start: the card is held.
const sendback_board_taken =
    \\{"tickets":[{"id":12,"repo":"arena","title":"Free after a send-back","status":"doing","claimed_by":"%3"}],
++ sendback_board[std.mem.indexOf(u8, sendback_board, "\"needs_you\"").?..] ++ "}";

/// An app on `sendback_board`, its Your move in the feed, or with `plan`, as rows of the plan.
fn sendbackApp(sent: std.Io.File, plan: bool) !App {
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    app.term_w = 200;
    app.view_w = 60;
    app.view_h = 40;
    app.board = try tickets.Board.parse(std.testing.allocator, if (plan) sendback_board ++ ",\"plan\":{}}" else sendback_board ++ "}");
    app.top_tab = .move;
    if (!plan) {
        app.home = .{ .focus = .orchestrator };
        return app;
    }
    app.roles = @import("parts.zig").roles();
    app.home = draw_test.inNeeds();
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    app.home.?.plan_pick = for (0..sheet.picks) |i| {
        if (sheet.picked(i).?.kind == .need) break i;
    } else return error.NoNeedRow;
    return app;
}

var idle_win: Window = .{ .id = 1, .name = @constCast("idle"), .claude = .done };
var idle_wins = [_]*Window{&idle_win};
var idle_session: Session = .{ .id = 1, .name = @constCast("s") };
var idle_sessions = [_]*Session{&idle_session};

/// Gives `app` one running Claude that is idle, so a ticket has someone to be given to.
fn oneIdleClaude(app: *App) void {
    idle_session.wins = .fromOwnedSlice(&idle_wins);
    app.sessions = .fromOwnedSlice(&idle_sessions);
}

test "a sent-back item's ⏎ start runs babylon start, from the feed and from its Your move row" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try sendbackApp(sent, false);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    try std.testing.expect(try win_feed.press(&app, "\r"));
    var got: [1024]u8 = undefined;
    var len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(std.mem.indexOf(u8, got[0..len], "'babylon' 'start' '12'") != null);

    const before = len;
    var planned = try sendbackApp(sent, true);
    defer planned.pending.deinit(std.testing.allocator);
    defer planned.board.?.deinit();
    try plan_ctl.planKey(&planned, "\r");
    len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(std.mem.indexOf(u8, got[before..len], "'babylon' 'start' '12'") != null);
}

test "give with no idle Claude says so and is left off the item; with one it opens the list" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try sendbackApp(sent, false);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    defer app.clearReportSaid();
    var busy: Window = .{ .id = 1, .name = @constCast("busy"), .claude = .working };
    var wins = [_]*Window{&busy};
    var s: Session = .{ .id = 1, .name = @constCast("s") };
    s.wins = .fromOwnedSlice(&wins);
    var sessions = [_]*Session{&s};
    app.sessions = .fromOwnedSlice(&sessions);
    defer app.sessions = .empty;

    var f: feed.Feed = undefined;
    try std.testing.expect(app.feedOf(&f));
    try std.testing.expectEqualStrings("⏎ start", f.line(2).text);
    try std.testing.expect(try win_feed.press(&app, "G"));
    try std.testing.expectEqual(@as(?usize, null), app.home.?.giving);
    try std.testing.expectEqualStrings("no idle Claude to give #12 to: ⏎ starts one", app.report_said.?);
    try std.testing.expect(app.report_failed);

    busy.claude = .done;
    try std.testing.expect(app.feedOf(&f));
    try std.testing.expectEqualStrings("G give   ⏎ start", f.line(2).text);
    try std.testing.expect(try win_feed.press(&app, "G"));
    try std.testing.expectEqual(@as(?usize, 0), app.home.?.giving);
    try std.testing.expectEqual(@as(u32, 12), app.home.?.giving_ticket);
}

test "an action pressed twice runs once: its place says it until babylon refuses it, the board shows it taken, or ten seconds pass" {
    const io = std.testing.io;
    const dir = "arena-test-flight";
    const cwd = std.Io.Dir.cwd();
    try cwd.createDirPath(io, dir);
    defer cwd.deleteTree(io, dir) catch {};
    const sent = try cwd.createFile(io, dir ++ "/tmux", .{ .read = true });
    defer sent.close(io);
    var app = try sendbackApp(sent, false);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    defer app.refusals.deinit(app.gpa);
    defer app.dropRefusal("sendback:12");
    app.board_dir = dir;
    const start = "'babylon' 'start' '12'";
    var got: [4096]u8 = undefined;

    try std.testing.expect(try win_feed.press(&app, "\r"));
    try std.testing.expect(try win_feed.press(&app, "\r"));
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, try sentText(sent, &got), start));
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "; echo \\$s >'" ++ dir ++ "/done-sendback:12'") != null);
    var f: feed.Feed = undefined;
    try std.testing.expect(app.feedOf(&f));
    try std.testing.expectEqual(feed.Kind.flying, f.line(2).kind);
    try std.testing.expectEqualStrings("starting…", f.line(2).text);
    try std.testing.expectEqualStrings("starting…", app.buttonLabel("sendback:12", 12, "start"));
    try std.testing.expectEqualStrings("give", app.buttonLabel("sendback:12", 12, "give"));

    app.landFlights();
    try std.testing.expectEqual(@as(usize, 1), app.flights_n);
    try cwd.writeFile(io, .{ .sub_path = dir ++ "/done-sendback:12", .data = "0\n" });
    app.landFlights();
    try std.testing.expectEqualStrings("starting…", app.buttonLabel("sendback:12", 12, "start"));
    _ = try win_feed.press(&app, "\r");
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, try sentText(sent, &got), start));
    // a board built before babylon took it: the item and its card as at the press
    try plan_ctl.setBoard(&app, sendback_board ++ ",\"hold\":true}");
    try std.testing.expect(app.board.?.parsed.value.hold);
    try std.testing.expectEqual(@as(usize, 1), app.flights_n);
    try plan_ctl.setBoard(&app, sendback_board_taken);
    try std.testing.expectEqual(@as(usize, 0), app.flights_n);

    // the board that shows it taken is read before the done file is seen
    try plan_ctl.setBoard(&app, sendback_board ++ "}");
    _ = try win_feed.press(&app, "\r");
    try std.testing.expectEqual(@as(usize, 1), app.flights_n);
    try plan_ctl.setBoard(&app, sendback_board_taken);
    try std.testing.expectEqual(@as(usize, 1), app.flights_n);
    try cwd.writeFile(io, .{ .sub_path = dir ++ "/done-sendback:12", .data = "0\n" });
    app.landFlights();
    try std.testing.expectEqual(@as(usize, 0), app.flights_n);
    try plan_ctl.setBoard(&app, sendback_board ++ "}");

    // a press on the card holds its ticket's rows too, and ends when the board drops one
    try std.testing.expect(app.takeOff("card:12", 12, "start"));
    try cwd.writeFile(io, .{ .sub_path = dir ++ "/done-card:12", .data = "0\n" });
    app.landFlights();
    try std.testing.expectEqual(@as(usize, 1), app.flights_n);
    try plan_ctl.setBoard(&app,
        \\{"tickets":[{"id":12,"repo":"arena","title":"Free after a send-back","status":"todo","stage":"failed"}],"needs_you":[]}
    );
    try std.testing.expectEqual(@as(usize, 0), app.flights_n);
    try plan_ctl.setBoard(&app, sendback_board ++ "}");

    try std.testing.expect(try win_feed.press(&app, "\r"));
    try std.testing.expectEqual(@as(usize, 3), std.mem.count(u8, try sentText(sent, &got), start));
    try cwd.writeFile(io, .{ .sub_path = dir ++ "/done-sendback:12", .data = "1\n" });
    app.landFlights();
    try std.testing.expectEqual(@as(usize, 0), app.flights_n);
    try std.testing.expect(app.refusalOf("sendback:12") == null);
    try std.testing.expect(try win_feed.press(&app, "\r"));
    try std.testing.expectEqual(@as(usize, 4), std.mem.count(u8, try sentText(sent, &got), start));
    try cwd.writeFile(io, .{ .sub_path = dir ++ "/done-sendback:12", .data = "0\n" });
    app.landFlights();
    app.now += App.flight_ms;
    app.landFlights();
    try std.testing.expectEqual(@as(usize, 0), app.flights_n);
    try std.testing.expect(app.refusalOf("sendback:12") == null);

    try std.testing.expect(try win_feed.press(&app, "\r"));
    app.now += App.flight_ms;
    app.landFlights();
    try std.testing.expectEqualStrings("no answer from babylon", app.refusalOf("sendback:12").?);
    try std.testing.expect(try win_feed.press(&app, "\r"));
    try std.testing.expectEqual(@as(usize, 6), std.mem.count(u8, try sentText(sent, &got), start));
    try std.testing.expect(app.refusalOf("sendback:12") == null);
}

test "a card's start that babylon never answers says so on the card, past a board read, until it is pressed again" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    defer app.refusals.deinit(app.gpa);
    defer app.dropRefusal("card:12");
    app.term_w = 200;
    app.view_w = 60;
    app.view_h = 40;
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":12,"repo":"arena","title":"Lights","status":"todo"}],"needs_you":[]}
    );
    defer app.board.?.deinit();
    app.home = .{ .detail = 12 };
    app.top_tab = .move;

    try modal_ctl.goCard(&app, modal_ctl.modalCard(&app).?);
    try std.testing.expectEqualStrings("starting…", app.buttonLabel("", 12, "start"));
    app.now += App.flight_ms;
    app.landFlights();
    var head: App.CardHead = undefined;
    modal_ctl.modalHead(&app, modal_ctl.modalCard(&app).?, 60, false, &head);
    try std.testing.expectEqualStrings("✗ no answer from babylon", head.lines[head.n - 1]);

    try plan_ctl.setBoard(&app,
        \\{"tickets":[{"id":12,"repo":"arena","title":"Lights","status":"todo"}],"needs_you":[]}
    );
    modal_ctl.modalHead(&app, modal_ctl.modalCard(&app).?, 60, false, &head);
    try std.testing.expectEqualStrings("✗ no answer from babylon", head.lines[head.n - 1]);

    // babylon answers late: a Claude holds the card and lets go of it, and the note does not come back
    try plan_ctl.setBoard(&app,
        \\{"tickets":[{"id":12,"repo":"arena","title":"Lights","status":"doing","claimed_by":"%3"}],"needs_you":[]}
    );
    try plan_ctl.setBoard(&app,
        \\{"tickets":[{"id":12,"repo":"arena","title":"Lights","status":"review"}],"needs_you":[]}
    );
    try std.testing.expect(app.refusalOf("card:12") == null);

    try plan_ctl.setBoard(&app,
        \\{"tickets":[{"id":12,"repo":"arena","title":"Lights","status":"todo"}],"needs_you":[]}
    );
    try modal_ctl.goCard(&app, modal_ctl.modalCard(&app).?);
    app.now += App.flight_ms * 2;
    app.landFlights();
    try std.testing.expect(app.refusalOf("card:12") != null);

    try modal_ctl.goCard(&app, modal_ctl.modalCard(&app).?);
    try std.testing.expect(app.refusalOf("card:12") == null);
}

test "a held card's land closes the card and, pressed again on it reopened, runs babylon land once; its Your move row is in flight with it" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent,
        \\{"tickets":[{"id":5,"repo":"arena","title":"Held","status":"review","stage":"held"}],
        \\"needs_you":[{"id":"held:5","kind":"held","ticket":5,"repo":"arena","text":"#5 arena  held","actions":[]}]}
    );
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    app.home.?.detail = 5;
    try modal_ctl.act(&app, .land);
    try std.testing.expectEqual(@as(?u32, null), app.home.?.detail);
    app.home.?.detail = 5;
    try modal_ctl.act(&app, .land);
    app.home.?.detail = 5;
    try modal_ctl.act(&app, .send_back);
    var got: [4096]u8 = undefined;
    const text = try sentText(sent, &got);
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, text, "'babylon' 'land' '5'"));
    try std.testing.expectEqual(@as(usize, 0), std.mem.count(u8, text, "'babylon' 'back' '5'"));
    try std.testing.expectEqualStrings("landing…", app.flying("held:5", 5).?.said());
}

test "a card closes once its ticket is closed or reopened from it, and its keys are the open card's, not the picked row's" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent,
        \\{"tickets":[{"id":5,"repo":"arena","title":"To do","status":"todo"},{"id":6,"repo":"arena","title":"Done","status":"done"},
        \\{"id":7,"repo":"arena","title":"Held","status":"review","stage":"held"}],
        \\"needs_you":[{"id":"held:7","kind":"held","ticket":7,"repo":"arena","text":"#7 arena  held","actions":[]}]}
    );
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    app.home.?.focus = .plan;
    app.home.?.plan_pick = 0;

    app.home.?.detail = 5;
    plan_ctl.ask(&app, .close, 5);
    try plan_ctl.answer(&app, "y");
    try std.testing.expectEqual(@as(?u32, null), app.home.?.detail);

    app.home.?.detail = 6;
    try modal_ctl.act(&app, .reopen);
    try std.testing.expectEqual(@as(?u32, null), app.home.?.detail);
    var got: [4096]u8 = undefined;
    const text = try sentText(sent, &got);
    try std.testing.expect(std.mem.indexOf(u8, text, "'babylon' 'update' '5' '--status' 'done'") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "'babylon' 'update' '6' '--status' 'todo'") != null);
}

test "a sent-back item's G give opens the picker of running Claudes, from the feed and from its row" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try sendbackApp(sent, false);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    oneIdleClaude(&app);
    try std.testing.expect(try win_feed.press(&app, "G"));
    try std.testing.expectEqual(@as(?usize, 0), app.home.?.giving);
    try std.testing.expectEqual(@as(u32, 12), app.home.?.giving_ticket);

    var planned = try sendbackApp(sent, true);
    defer planned.pending.deinit(std.testing.allocator);
    defer planned.board.?.deinit();
    oneIdleClaude(&planned);
    try plan_ctl.planKey(&planned, "G");
    try std.testing.expectEqual(@as(?usize, 0), planned.home.?.giving);
    try std.testing.expectEqual(@as(u32, 12), planned.home.?.giving_ticket);
}

test "the card a sent-back item opens starts its ticket on ⏎ and gives it on G, the plan's pick on the item's row" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try sendbackApp(sent, true);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    app.home.?.detail = 12;
    try app.homeKey("\r");
    var got: [1024]u8 = undefined;
    const len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(std.mem.indexOf(u8, got[0..len], "'babylon' 'start' '12'") != null);

    app.home.?.detail = 12;
    try app.homeKey("G");
    try std.testing.expectEqual(@as(?usize, null), app.home.?.giving);
    try std.testing.expectEqualStrings("no idle Claude to give #12 to: ⏎ starts one", app.report_said.?);
    app.clearReportSaid();
    var buttons: [16]App.ModalButton = undefined;
    for (modal_ctl.modalButtons(&app, &buttons)) |button| try std.testing.expect(!std.mem.eql(u8, button.key, "G"));

    oneIdleClaude(&app);
    var given = false;
    for (modal_ctl.modalButtons(&app, &buttons)) |button| given = given or std.mem.eql(u8, button.key, "G");
    try std.testing.expect(given);
    try app.homeKey("G");
    try std.testing.expectEqual(@as(?usize, 0), app.home.?.giving);
    try std.testing.expectEqual(@as(u32, 12), app.home.?.giving_ticket);
}

test "an item of any kind runs its action's argv: ⏎ on a digest with no ticket and no repo" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    app.term_w = 200;
    app.view_w = 60;
    app.view_h = 40;
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"needs_you":[
        \\{"id":"digest:1795536000","kind":"digest","ticket":null,"repo":"","text":"digest","doc":"/home/a/.cache/babylon/digests/2026-11-24.md","actions":[{"label":"seen","key":"⏎","argv":["babylon","digest","ok"]}]}]}
    );
    defer app.board.?.deinit();
    defer app.refusals.deinit(app.gpa);
    app.home = .{ .focus = .orchestrator };
    app.top_tab = .move;
    try std.testing.expect(try win_feed.press(&app, "\r"));
    var got: [512]u8 = undefined;
    var len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(std.mem.indexOf(u8, got[0..len], "'babylon' 'digest' 'ok'") != null);

    // a click on its seen button runs it too, once the key's has been answered
    app.now += App.flight_ms;
    app.landFlights();
    app.dropRefusal("digest:1795536000");
    const before = len;
    var f: feed.Feed = undefined;
    try std.testing.expect(app.feedOf(&f));
    var row: u16 = 0;
    while (f.line(row).kind != .buttons) row += 1;
    // `o open   ⏎ seen`, after the lead of six: seen starts nine cells in
    const x: u16 = app.term_w - app.view_w + 2 + 6 + 10;
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 0, .x = x, .y = row + win_top.feed_y, .release = false }));
    len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(len > before);
    try std.testing.expect(std.mem.indexOf(u8, got[before..len], "'babylon' 'digest' 'ok'") != null);
}

test "J moves a row of next and says so, and a click on the foot's word puts it back" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    defer app.clearReportSaid();
    app.term_w = 200;
    app.view_w = 60;
    app.view_h = 30;
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"next":[
        \\{"ticket":11,"repo":"arena","title":"a","why":"x"},
        \\{"ticket":12,"repo":"arena","title":"b","why":"y"},
        \\{"ticket":13,"repo":"arena","title":"c","why":"z"}]}}
    );
    defer app.board.?.deinit();
    app.home = .{ .focus = .plan, .tab = .making };
    try pickTicket(&app, .next, 11);
    var got: [1024]u8 = undefined;

    try plan_ctl.planDo(&app, "J");
    try std.testing.expectEqualStrings("#11 → 2 · u undo", app.report_said.?);
    const before = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 0, .x = app.term_w - app.view_w + 2, .y = app.view_h - 1, .release = false }));
    const len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(std.mem.indexOf(u8, got[before..len], "'babylon' 'next' '11' '--at' '1'") != null);
}

test "a to-try card's modal lists its checks, j and k pick one, y says it works and n asks what went wrong" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    app.term_w = 140;
    app.view_w = 140;
    app.view_h = 30;
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":7,"repo":"arena","title":"Lights","status":"try","stage":"landed",
        \\"checks":[{"n":1,"text":"it is told","result":"ok"},{"n":2,"text":"it has buttons","result":null},{"n":3,"text":"from the phone","result":null}]}]}
    );
    defer app.board.?.deinit();
    const eq = std.testing.expectEqual;
    const eql = std.testing.expectEqualStrings;

    app.home = .{ .detail = 7 };
    const card = modal_ctl.modalCard(&app).?;
    var head: App.CardHead = undefined;
    modal_ctl.cardHead(card, 60, 0, false, &head);
    var first: ?usize = null;
    for (head.kinds[0..head.n], 0..) |kind, at| if (kind == .check and first == null) {
        first = at;
    };
    try eq(head.checks, first);
    try eql("✓ 1 it is told", head.lines[first.?]);
    try eql("○ 2 it has buttons", head.lines[first.? + 1]);
    try eql("▲ try it: 1 of 3 tried", head.lines[first.? - 1]);

    var buttons: [16]App.ModalButton = undefined;
    var pressed: [3][]const u8 = undefined;
    var found: usize = 0;
    for (modal_ctl.modalButtons(&app, &buttons)) |button| if (button.action == .tried_ok or button.action == .tried_no) {
        pressed[found] = button.key;
        found += 1;
    };
    try eq(@as(usize, 2), found);
    try eql("y", pressed[0]);

    try modal_ctl.modalKey(&app, "j");
    try eq(@as(u8, 2), app.home.?.check_pick);
    try modal_ctl.modalKey(&app, "j");
    try modal_ctl.modalKey(&app, "j");
    try eq(@as(u8, 3), app.home.?.check_pick);
    try modal_ctl.modalKey(&app, "k");
    try modal_ctl.modalKey(&app, "y");
    var got: [1024]u8 = undefined;
    var len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(std.mem.indexOf(u8, got[0..len], "'babylon' 'tried' '7' '2' 'ok'") != null);

    try modal_ctl.modalKey(&app, "n");
    try eq(menu.Prompt.What.tried, app.prompt.?.what);
    try eql("7:3", app.prompt.?.item());
    for ("late") |byte| _ = app.prompt.?.press(&.{byte});
    try app.commit();
    try std.testing.expect(app.prompt == null);
    len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(std.mem.indexOf(u8, got[0..len], "'babylon' 'tried' '7' '3' 'no' 'late'") != null);
}

test "a landed card whose install has not finished says it installs first, offers no y or n, and ignores the keys" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    app.term_w = 140;
    app.view_w = 140;
    app.view_h = 30;
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":7,"repo":"arena","title":"Lights","status":"try","stage":"installing","stage_note":"landed on main as abc · installing",
        \\"checks":[{"n":1,"text":"it has buttons","result":null}]}],
        \\"plan":{"now":[{"ticket":7,"repo":"arena","title":"Lights","state":"installing","stage":"installing"}],
        \\"made":[{"ticket":7,"repo":"arena","short":"Lights","verdict":"untried"}]}}
    );
    defer app.board.?.deinit();
    try std.testing.expectEqual(@as(usize, 0), tabs.untriedCount(&app.board.?));

    app.home = .{ .detail = 7 };
    const card = modal_ctl.modalCard(&app).?;
    var head: App.CardHead = undefined;
    modal_ctl.cardHead(card, 60, 0, false, &head);
    try std.testing.expectEqualStrings("▲ installs first: try it once #7 is installed", head.lines[head.checks.? - 1]);

    var buttons: [16]App.ModalButton = undefined;
    for (modal_ctl.modalButtons(&app, &buttons)) |button| {
        try std.testing.expect(button.action != .tried_ok and button.action != .tried_no and button.action != .row_ok and button.action != .row_no);
    }
    try modal_ctl.modalKey(&app, "y");
    var got: [64]u8 = undefined;
    try std.testing.expectEqual(@as(usize, 0), try sent.readPositionalAll(std.testing.io, &got, 0));
}

test "after y on a check, the pick goes on to the next untried one, and round to an earlier one when none is after it" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    app.term_w = 140;
    app.view_w = 140;
    app.view_h = 30;
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":7,"repo":"arena","title":"Lights","status":"try","stage":"landed",
        \\"checks":[{"n":1,"text":"a","result":null},{"n":2,"text":"b","result":null},{"n":3,"text":"c","result":null}]}]}
    );
    defer app.board.?.deinit();

    app.home = .{ .detail = 7, .check_pick = 2 };
    try modal_ctl.modalKey(&app, "y");
    try std.testing.expectEqual(@as(u8, 3), app.home.?.check_pick);
    try modal_ctl.modalKey(&app, "y");
    try std.testing.expectEqual(@as(u8, 1), app.home.?.check_pick);
}

test "a to-try card's y answers the first untried check when the pick is on a tried one, and with all tried draws no y or n; a refusal is said in the card" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    defer app.refusals.deinit(std.testing.allocator);
    app.term_w = 140;
    app.view_w = 140;
    app.view_h = 30;
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":7,"repo":"arena","title":"Lights","status":"try","stage":"landed",
        \\"checks":[{"n":1,"text":"it is told","result":"ok"},{"n":2,"text":"it has buttons","result":null}]}]}
    );
    defer app.board.?.deinit();
    const eq = std.testing.expectEqual;
    const eql = std.testing.expectEqualStrings;

    app.home = .{ .detail = 7 };
    try modal_ctl.modalKey(&app, "y");
    var got: [1024]u8 = undefined;
    const len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(std.mem.indexOf(u8, got[0..len], "'babylon' 'tried' '7' '2' 'ok'") != null);
    try eq(@as(?u32, null), app.home.?.detail);
    app.home.?.detail = 7;

    var buttons: [48]App.ModalButton = undefined;
    var rows: usize = 0;
    for (modal_ctl.modalButtons(&app, &buttons)) |button| rows += @intFromBool(button.action == .row_ok or button.action == .pick);
    try eq(@as(usize, 2), rows);

    app.board.?.deinit();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":7,"repo":"arena","title":"Lights","status":"try","stage":"landed",
        \\"checks":[{"n":1,"text":"it is told","result":"ok"},{"n":2,"text":"it has buttons","result":"ok"}]}]}
    );
    var drawn: usize = 0;
    for (modal_ctl.modalButtons(&app, &buttons)) |button| drawn += @intFromBool(button.action == .tried_ok or button.action == .tried_no or button.action == .row_ok);
    try eq(@as(usize, 0), drawn);

    try app.refusals.append(app.gpa, .{ .id = try app.gpa.dupe(u8, "try:7"), .text = try app.gpa.dupe(u8, "babylon: step 1 is settled already") });
    defer {
        app.gpa.free(app.refusals.items[0].id);
        app.gpa.free(app.refusals.items[0].text);
    }
    var head: App.CardHead = undefined;
    modal_ctl.modalHead(&app, modal_ctl.modalCard(&app).?, 60, false, &head);
    try eql("babylon: step 1 is settled already", head.lines[head.n - 1]);
}

test "a drag over a wrapped line of the modal copies it as one line, inside the window, and Y copies a whole check" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    defer app.out.deinit(std.testing.allocator);
    defer app.grab.deinit(std.testing.allocator);
    defer app.detail.deinit(std.testing.allocator);
    app.term_w = 140;
    app.view_w = 140;
    app.view_h = 30;
    const long_check = "run systemctl --user show babylon -p Environment and read the path of the offer.conf it names, then say what is in it";
    const json = try std.fmt.allocPrint(std.testing.allocator,
        \\{{"tickets":[{{"id":7,"repo":"arena","title":"Lights","status":"try","stage":"landed",
        \\"checks":[{{"n":1,"text":"it is told","result":null}},{{"n":2,"text":"{s}","result":null}}]}}],
        \\"plan":{{"now":[],"next":[],"goals":[],"landed_today":{{"count":0,"newest":[]}},"not_planned":{{"count":0,"follow_ups":0,"by_repo":{{}}}}}}}}
    , .{long_check});
    defer std.testing.allocator.free(json);
    app.board = try tickets.Board.parse(std.testing.allocator, json);
    defer app.board.?.deinit();
    const eql = std.testing.expectEqualStrings;
    app.home = .{ .detail = 7 };
    const inner = detailWidth(app.columnRoom()).inner;
    var body: std.ArrayList(u8) = .empty;
    defer body.deinit(std.testing.allocator);
    for (0..60) |n| try body.print(std.testing.allocator, "word{d} ", .{n});
    try app.detail.appendSlice(std.testing.allocator, body.items);

    var shot: Writer.Allocating = .init(std.testing.allocator);
    defer shot.deinit();
    try draw.frame(&app, &shot.writer, .all);
    const area = app.grab.areas[0];
    var wrapped: ?usize = null;
    for (app.grab.rows.items, 0..) |r, at| if (r.dropped != null and wrapped == null) {
        wrapped = at;
    };
    const second = app.grab.rows.items[wrapped.?];
    const first = app.grab.rows.items[wrapped.? - 1];

    // from the first cell of the row before the wrap to a cell of the one after, and then far
    // past the window's edge
    try std.testing.expect(try mouse.grabMouse(&app, .{ .code = 0, .x = first.x, .y = first.y, .release = false }) == false);
    try std.testing.expect(try mouse.grabMouse(&app, .{ .code = 32, .x = second.x + 3, .y = second.y, .release = false }));
    try std.testing.expect(app.grab.dragging);
    try std.testing.expect(try mouse.grabMouse(&app, .{ .code = 32, .x = 900, .y = second.y, .release = false }));
    try std.testing.expectEqual(area.x + area.w - 1, app.grab.sel.?.to.x);
    _ = try mouse.grabMouse(&app, .{ .code = 0, .x = 900, .y = second.y, .release = true });
    try std.testing.expect(!app.grab.dragging);
    try std.testing.expect(std.mem.indexOf(u8, app.out.items, "\x1b]52;c;") != null);
    const text = try app.grab.read(std.testing.allocator, app.grab.sel.?);
    defer std.testing.allocator.free(text);
    try std.testing.expect(std.mem.indexOfScalar(u8, text, '\n') == null);
    try std.testing.expect(std.mem.startsWith(u8, text, "word"));
    try std.testing.expect(std.mem.indexOf(u8, body.items, text) != null);
    try std.testing.expect(text.len > inner);
    var said: [32]u8 = undefined;
    try eql(try std.fmt.bufPrint(&said, "copied {d} chars", .{text.len}), app.report_said.?);

    // Y: the picked check, whole, though the modal cut it
    app.out.clearRetainingCapacity();
    app.home.?.check_pick = 2;
    try modal_ctl.modalKey(&app, "Y");
    var want: [256]u8 = undefined;
    const encoded = std.base64.standard.Encoder.encode(&want, long_check);
    try std.testing.expect(std.mem.indexOf(u8, app.out.items, encoded) != null);
    app.clearReportSaid();
}

/// Draws the open modal and drags a selection across two of its wrapped body rows.
fn pickModalText(app: *App) !void {
    var shot: Writer.Allocating = .init(std.testing.allocator);
    defer shot.deinit();
    try draw.frame(app, &shot.writer, .all);
    var wrapped: ?usize = null;
    for (app.grab.rows.items, 0..) |r, at| if (r.dropped != null and wrapped == null) {
        wrapped = at;
    };
    const second = app.grab.rows.items[wrapped.?];
    const first = app.grab.rows.items[wrapped.? - 1];
    _ = try mouse.grabMouse(app, .{ .code = 0, .x = first.x, .y = first.y, .release = false });
    _ = try mouse.grabMouse(app, .{ .code = 32, .x = second.x + 3, .y = second.y, .release = false });
    _ = try mouse.grabMouse(app, .{ .code = 0, .x = second.x + 3, .y = second.y, .release = true });
    try std.testing.expect(app.grab.sel != null);
}

test "a selection in the modal drops on the j key, and when j scrolls the text under it" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    defer app.out.deinit(std.testing.allocator);
    defer app.grab.deinit(std.testing.allocator);
    defer app.detail.deinit(std.testing.allocator);
    defer app.clearReportSaid();
    app.term_w = 140;
    app.view_w = 140;
    app.view_h = 30;
    const json =
        \\{"tickets":[{"id":7,"repo":"arena","title":"Lights","status":"doing","stage":"landed","checks":[]}],
        \\"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    ;
    app.board = try tickets.Board.parse(std.testing.allocator, json);
    defer app.board.?.deinit();
    app.home = .{ .detail = 7 };
    var body: std.ArrayList(u8) = .empty;
    defer body.deinit(std.testing.allocator);
    for (0..200) |n| try body.print(std.testing.allocator, "{d}word ", .{n});
    try app.detail.appendSlice(std.testing.allocator, body.items);

    // the key itself drops it, with no frame drawn in between
    try pickModalText(&app);
    _ = try app.onInput("j");
    try std.testing.expect(app.grab.sel == null);

    // the scroll alone: the next frame finds other text under the pick and drops it
    app.now += 1000;
    try pickModalText(&app);
    var shot: Writer.Allocating = .init(std.testing.allocator);
    defer shot.deinit();
    try draw.frame(&app, &shot.writer, .all);
    try std.testing.expect(app.grab.sel != null);
    const scrolled = app.home.?.detail_scroll;
    try modal_ctl.modalKey(&app, "j");
    try std.testing.expectEqual(scrolled + 1, app.home.?.detail_scroll);
    try std.testing.expect(app.grab.sel != null);
    try draw.frame(&app, &shot.writer, .all);
    try std.testing.expect(app.grab.sel == null);
}

fn tryApp(sent: std.Io.File, tmp_board: []const u8) !App {
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    app.term_w = 200;
    app.view_w = 60;
    app.view_h = 40;
    app.epoch = 1795262400;
    app.board_dir = "arena-test-board";
    app.board = try tickets.Board.parse(std.testing.allocator, tmp_board);
    app.home = .{ .focus = .orchestrator };
    app.top_tab = .move;
    app.normal = true;
    return app;
}

fn sentText(sent: std.Io.File, buf: []u8) ![]const u8 {
    const len = try sent.readPositionalAll(std.testing.io, buf, 0);
    return buf[0..len];
}

/// The cell of the feed `col` cells in, at feed row `row`, as a click.
fn feedPoint(app: *const App, row: usize, col: u16) keys.Mouse {
    return .{ .code = 0, .x = app.term_w - app.view_w + 2 + col, .y = @intCast(row + win_top.feed_y), .release = false };
}

fn rowOf(f: *const feed.Feed, kind: feed.Kind, step: ?usize) usize {
    var row: usize = 0;
    while (!(f.line(row).kind == kind and f.line(row).step == step)) row += 1;
    return row;
}

test "in a to-try tile y settles the picked check, ] and [ go from tile to tile, and x does not close it untried" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent, feed.try_sample);
    defer app.pending.deinit(std.testing.allocator);
    defer app.detail_asked.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    const view = &app.home.?;
    const eq = std.testing.expectEqual;
    var got: [2048]u8 = undefined;
    var f: feed.Feed = undefined;

    // the pick goes check to check with j, tile to tile with ] and [, round at either end
    view.pick = 1;
    try std.testing.expect(try win_feed.press(&app, "j"));
    try eq(@as(usize, 2), view.pick);
    try std.testing.expect(try win_feed.press(&app, "]"));
    try eq(@as(usize, 3), view.pick);
    try std.testing.expect(try win_feed.press(&app, "]"));
    try eq(@as(usize, 4), view.pick);
    try std.testing.expect(try win_feed.press(&app, "]"));
    try eq(@as(usize, 0), view.pick);
    try std.testing.expect(try win_feed.press(&app, "]"));
    try eq(@as(usize, 1), view.pick);
    try std.testing.expect(try win_feed.press(&app, "["));
    try eq(@as(usize, 0), view.pick);
    try std.testing.expect(try win_feed.press(&app, "["));
    try eq(@as(usize, 4), view.pick);
    try std.testing.expect(try win_feed.press(&app, "["));
    try eq(@as(usize, 3), view.pick);
    try std.testing.expect(try win_feed.press(&app, "["));
    try eq(@as(usize, 1), view.pick);

    // y runs the check's ok argv; once babylon says it settled, the pick is on the next open one
    try std.testing.expect(try win_feed.press(&app, "y"));
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "'babylon' 'tried' '825' '1' 'ok'") != null);
    app.board.?.deinit();
    const after = try std.mem.replaceOwned(u8, std.testing.allocator, feed.try_sample, "with buttons\",\"result\":null", "with buttons\",\"result\":\"ok\"");
    defer std.testing.allocator.free(after);
    app.board = try tickets.Board.parse(std.testing.allocator, after);
    try std.testing.expect(app.feedOf(&f));
    try eq(@as(?usize, 2), app.feedPick(&f).?.step);

    _ = try win_feed.press(&app, "x");
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "'skip'") == null);

    // space opens the ticket's modal
    try std.testing.expect(try win_feed.press(&app, " "));
    try eq(@as(?u32, 825), view.detail);
}

test "n on a check asks what went wrong, ⏎ sends the no argv with the words, esc takes the ✗ back" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent, feed.try_sample);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    app.home.?.pick = 2;
    var got: [2048]u8 = undefined;

    try std.testing.expect(try win_feed.press(&app, "n"));
    try std.testing.expectEqual(menu.Prompt.What.words, app.prompt.?.what);
    try std.testing.expect(App.stepWords(app.prompt.?));
    for ("two minutes late") |byte| _ = app.prompt.?.press(&.{byte});
    try app.commit();
    try std.testing.expect(app.prompt == null);
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "'babylon' 'tried' '825' '3' 'no' 'two minutes late'") != null);

    // esc closes the line and runs nothing
    const before = (try sentText(sent, &got)).len;
    try std.testing.expect(try win_feed.press(&app, "n"));
    for ("x") |byte| _ = app.prompt.?.press(&.{byte});
    app.endWords();
    try std.testing.expect(app.prompt == null);
    try std.testing.expectEqual(before, (try sentText(sent, &got)).len);
}

test "a click on a to-try tile picks a check, settles it with ✓, fails it with ✗ and the words, and opens its modal; its machine line has no close untried" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent, feed.try_sample);
    defer app.pending.deinit(std.testing.allocator);
    defer app.detail_asked.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    const view = &app.home.?;
    const eq = std.testing.expectEqual;
    var got: [4096]u8 = undefined;
    var f: feed.Feed = undefined;

    // a click on a check's row picks it
    view.pick = 0;
    try std.testing.expect(app.feedOf(&f));
    try std.testing.expect(try mouse.homeMouse(&app, feedPoint(&app, rowOf(&f, .try_step, 2), 8)));
    try std.testing.expect(app.feedOf(&f));
    try eq(@as(?usize, 2), app.feedPick(&f).?.step);

    // its buttons show under it; a click on ✓ is y
    const buttons = rowOf(&f, .try_buttons, 2);
    try std.testing.expect(try mouse.homeMouse(&app, feedPoint(&app, buttons, 3)));
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "'babylon' 'tried' '825' '3' 'ok'") != null);

    // a click on ✗ is n: the modal for the words opens, a click outside its buttons does nothing to it
    try std.testing.expect(try mouse.homeMouse(&app, feedPoint(&app, buttons, 10)));
    try std.testing.expect(App.stepWords(app.prompt.?));
    for ("late") |byte| _ = app.prompt.?.press(&.{byte});
    try mouse.onMouse(&app, feedPoint(&app, 3, 10));
    try std.testing.expect(app.prompt != null);

    // and one on `send it back` sends it with the words
    var modal_buttons: [2]App.ModalButton = undefined;
    const send = app.wordsButtons(app.prompt.?, &modal_buttons)[0];
    try mouse.onMouse(&app, .{ .code = 0, .x = send.x + 2, .y = send.y, .release = false });
    try std.testing.expect(app.prompt == null);
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "'babylon' 'tried' '825' '3' 'no' 'late'") != null);

    // the number and the title open the ticket's modal
    try std.testing.expect(app.feedOf(&f));
    try std.testing.expect(try mouse.homeMouse(&app, feedPoint(&app, rowOf(&f, .try_title, null), 12)));
    try eq(@as(?u32, 825), view.detail);
    view.detail = null;

    try std.testing.expect(app.feedOf(&f));
    const machine = rowOf(&f, .try_machine, null);
    try std.testing.expect(try mouse.homeMouse(&app, feedPoint(&app, machine, 50)));
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "'skip'") == null);
}

test "o on a check to look at the diff opens meatcheck on the landed range in a window of its own, with the check's words as its prompt" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent,
        \\{"tickets":[],"needs_you":[{"id":"try:932","kind":"try","ticket":932,"repo":"arena","text":"#932 arena  Lights","since":"2026-11-21T10:00:00Z","machine":"gate ✓",
        \\"steps":[{"n":2,"text":"look at the change: is the retry bounded?","kind":"look","range":"abc123^..abc123","result":null,"actions":[
        \\{"key":"y","label":"✓","argv":["babylon","tried","932","2","ok"]},{"key":"n","label":"✗","argv":["babylon","tried","932","2","no"],"needs":"words"}]}],"actions":[]}]}
    );
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    app.home.?.pick = 0;
    app.projects_dir = "/srv/code";
    var f: feed.Feed = undefined;
    try std.testing.expect(app.feedOf(&f));
    try std.testing.expectEqualStrings("o open   y ✓   n ✗", f.line(rowOf(&f, .try_buttons, 0)).text);

    try std.testing.expect(try win_feed.press(&app, "o"));
    var got: [4096]u8 = undefined;
    const said = try sentText(sent, &got);
    try std.testing.expect(std.mem.indexOf(u8, said, "/srv/code") != null);
    try std.testing.expect(std.mem.indexOf(u8, said, "new-session -d -P") != null);
    try std.testing.expect(std.mem.indexOf(u8, said, "new-window") == null);
    try std.testing.expect(std.mem.indexOf(u8, said, "meatcheck --diff") != null);
    try std.testing.expect(std.mem.indexOf(u8, said, "abc123^..abc123") != null);
    try std.testing.expect(std.mem.indexOf(u8, said, "is the retry bounded?") != null);
}
test "a check with a doc draws o open and o opens the doc; a check with neither draws none" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent,
        \\{"tickets":[],"needs_you":[{"id":"try:933","kind":"try","ticket":933,"repo":"arena","text":"#933 arena  Docs","since":"2026-11-21T10:00:00Z","machine":"gate ✓",
        \\"steps":[{"n":1,"text":"read the plan","doc":"docs/doing-planning.md","result":null,"actions":[{"key":"y","label":"✓","argv":["babylon","tried","933","1","ok"]}]},
        \\{"n":2,"text":"press it","result":null,"actions":[{"key":"y","label":"✓","argv":["babylon","tried","933","2","ok"]}]}],"actions":[]}]}
    );
    defer app.pending.deinit(std.testing.allocator);
    defer app.detail.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    var projects: [std.fs.max_path_bytes]u8 = undefined;
    app.projects_dir = try docProjects(tmp, &projects);
    app.home.?.pick = 0;
    var f: feed.Feed = undefined;
    try std.testing.expect(app.feedOf(&f));
    try std.testing.expectEqualStrings("o open   y ✓", f.line(rowOf(&f, .try_buttons, 0)).text);

    try std.testing.expect(try win_feed.press(&app, "o"));
    try std.testing.expect(app.home.?.item_open);
    var got: [4096]u8 = undefined;
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "new-window") == null);
    try std.testing.expectEqualStrings("Doing and Planning\n\u{2022} first thing\n\u{2022} second thing\n", app.detail.items);
}

/// A checkout `arena` under `tmp` with `docs/doing-planning.md` in it: what `projects_dir` names.
fn docProjects(tmp: anytype, buf: []u8) ![]const u8 {
    try tmp.dir.createDirPath(std.testing.io, "arena/docs");
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "arena/docs/doing-planning.md", .data = "# Doing and Planning\n- first thing\n- second thing\n" });
    return buf[0..try tmp.dir.realPath(std.testing.io, buf)];
}

test "a check with no doc and no range draws no o open, and o does nothing" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent,
        \\{"tickets":[],"needs_you":[{"id":"try:934","kind":"try","ticket":934,"repo":"arena","text":"#934 arena  Plain","since":"2026-11-21T10:00:00Z","machine":"gate ✓",
        \\"steps":[{"n":1,"text":"press it","result":null,"actions":[{"key":"y","label":"✓","argv":["babylon","tried","934","1","ok"]}]}],"actions":[]}]}
    );
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    app.home.?.pick = 0;
    var f: feed.Feed = undefined;
    try std.testing.expect(app.feedOf(&f));
    try std.testing.expectEqualStrings("y ✓", f.line(rowOf(&f, .try_buttons, 0)).text);
    _ = try win_feed.press(&app, "o");
    var got: [4096]u8 = undefined;
    try std.testing.expectEqualStrings("", try sentText(sent, &got));
}

test "a to-try card with a sheet draws it first and the facts only under details; one without is as before" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent,
        \\{"tickets":[{"id":7,"repo":"arena","title":"Lights","status":"try","stage":"landed","stage_note":"gate ok abc123",
        \\"checks":[{"n":1,"text":"it is told","result":null},{"n":2,"text":"it has buttons","result":null}],
        \\"try":{"changed":"The lights come on.","steps":["Press it","Look at it"],"right":"they glow","wrong":"dark","extra":1}},
        \\{"id":8,"repo":"arena","title":"Plain","status":"try","checks":[{"n":1,"text":"press","result":null}]}]}
    );
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    const eql = std.testing.expectEqualStrings;
    const eq = std.testing.expectEqual;

    app.home = .{ .detail = 7 };
    var head: App.CardHead = undefined;
    modal_ctl.modalHead(&app, modal_ctl.modalCard(&app).?, 60, false, &head);
    try eql("TRY IT \u{b7} #7 Lights", head.lines[0]);
    try eql("What changed for you:", head.lines[1]);
    try eql("The lights come on.", head.lines[2]);
    try eql("1. Press it", head.lines[3]);
    try eql("\u{2713} right: they glow", head.lines[5]);
    try eql("\u{2717} wrong: dark", head.lines[6]);
    try eq(@as(usize, 7), head.page.?);
    try eq(@as(usize, 8), head.checks.? - 1);
    try eq(head.n - 1, head.fold.?);
    try eq(@as(usize, 0), App.detailRows(&app) -| 0);
    var url: [64]u8 = undefined;
    try eql("http://localhost:4050/try/7", modal_ctl.tryUrl(&url, 7));
    var buttons: [48]App.ModalButton = undefined;
    var link: ?App.ModalButton = null;
    for (modal_ctl.modalButtons(&app, &buttons)) |button| {
        if (button.action == .try_page) link = button;
    }
    try eql("w", link.?.key);

    // ⏎ on the details row opens it: the facts come in under it and the body is shown
    try modal_ctl.modalKey(&app, "j");
    try modal_ctl.modalKey(&app, "j");
    try eq(@as(u8, 3), app.home.?.check_pick);
    try modal_ctl.modalKey(&app, "\r");
    try std.testing.expect(app.home.?.details);
    modal_ctl.modalHead(&app, modal_ctl.modalCard(&app).?, 60, false, &head);
    try eql("Lights", head.lines[head.fold.? + 1]);
    try std.testing.expect(app.detailRows() > 0);

    app.home = .{ .detail = 8 };
    modal_ctl.modalHead(&app, modal_ctl.modalCard(&app).?, 60, false, &head);
    try eql("Plain", head.lines[0]);
    try eq(@as(?usize, null), head.fold);
}

test "a to-try ticket's Your move row shows what changed, not its title" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent,
        \\{"tickets":[{"id":7,"repo":"arena","title":"Lights","status":"try","checks":[{"n":1,"text":"press","result":null}],"try":{"changed":"The lights come on."}}],
        \\"needs_you":[{"id":"try:7","kind":"try","ticket":7,"repo":"arena","text":"#7 arena  Lights","since":"2026-11-21T10:00:00Z","machine":"gate ✓",
        \\"steps":[{"n":1,"text":"press","result":null,"actions":[]}],"actions":[]}]}
    );
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    var f: feed.Feed = undefined;
    try std.testing.expect(app.feedOf(&f));
    try std.testing.expectEqualStrings("The lights come on.", f.line(rowOf(&f, .try_title, null)).text);
}

test "a check with a doc and a range shows o open and d diff; o opens the doc and d the diff, in Your move and in the card" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent,
        \\{"tickets":[{"id":935,"repo":"arena","title":"Both","status":"try","checks":[{"n":1,"text":"read it","result":null}]}],
        \\"needs_you":[{"id":"try:935","kind":"try","ticket":935,"repo":"arena","text":"#935 arena  Both","since":"2026-11-21T10:00:00Z","machine":"gate ✓",
        \\"steps":[{"n":1,"text":"read it","kind":"look","range":"abc123^..abc123","doc":"docs/doing-planning.md","result":null,"actions":[{"key":"y","label":"✓","argv":["babylon","tried","935","1","ok"]}]}],"actions":[]}]}
    );
    defer app.pending.deinit(std.testing.allocator);
    defer app.detail.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    var projects: [std.fs.max_path_bytes]u8 = undefined;
    app.projects_dir = try docProjects(tmp, &projects);
    app.home.?.pick = 0;
    var f: feed.Feed = undefined;
    try std.testing.expect(app.feedOf(&f));
    try std.testing.expectEqualStrings("o open   d diff   y ✓", f.line(rowOf(&f, .try_buttons, 0)).text);

    var got: [8192]u8 = undefined;
    try std.testing.expect(try win_feed.press(&app, "d"));
    var said = try sentText(sent, &got);
    try std.testing.expect(std.mem.indexOf(u8, said, "abc123^..abc123") != null);
    try std.testing.expect(std.mem.indexOf(u8, said, "docs/doing-planning.md") == null);
    try std.testing.expect(try win_feed.press(&app, "o"));
    said = try sentText(sent, &got);
    try std.testing.expect(std.mem.indexOf(u8, said, "doc-") == null);
    try std.testing.expect(app.home.?.item_open);
    try std.testing.expect(std.mem.indexOf(u8, app.detail.items, "first thing") != null);

    app.home = .{ .detail = 935 };
    var buttons: [16]App.ModalButton = undefined;
    var keys_seen: [2]bool = .{ false, false };
    for (modal_ctl.modalButtons(&app, &buttons)) |button| {
        if (button.action == .open_check) keys_seen[0] = true;
        if (button.action == .diff_check) keys_seen[1] = true;
    }
    try std.testing.expect(keys_seen[0] and keys_seen[1]);

    try modal_ctl.pressModal(&app, .open_check);
    try std.testing.expect(app.home.?.item_open);
    try std.testing.expectEqual(@as(?u32, null), app.home.?.detail);
    try std.testing.expect(std.mem.indexOf(u8, app.detail.items, "second thing") != null);
}

test "the orchestrator is the picked card's project's own when it runs, else the machine-wide one" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.term_w = 200;
    app.view_w = 60;
    app.view_h = 30;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"tlon-app","title":"a","status":"doing"},
        \\{"id":2,"repo":"arena","title":"b","status":"doing"}],
        \\"projects":[{"name":"Tlon","repos":["tlon-app"]},{"name":"Ficciones","repos":["arena"]}],
        \\"plan":{"now":[
        \\{"ticket":1,"repo":"tlon-app","title":"a","state":"building"},
        \\{"ticket":2,"repo":"arena","title":"b","state":"building"}],
        \\"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer app.board.?.deinit();
    app.home = .{ .focus = .plan, .deep = true, .deep_kind = .alone };
    var orch: Session = .{ .id = 1, .name = @constCast("orchestrator") };
    var tlon: Session = .{ .id = 2, .name = @constCast("orchestrator-tlon") };
    var both = [_]*Session{ &orch, &tlon };
    app.sessions = .fromOwnedSlice(&both);
    const eq = std.testing.expectEqual;
    app.home.?.plan_pick = 0;
    try eq(@as(u32, 1), plan_ctl.pickedCard(&app).?.id);
    try eq(@as(?usize, 1), app.orchestratorSession());
    app.home.?.plan_pick = 1;
    try eq(@as(u32, 2), plan_ctl.pickedCard(&app).?.id);
    try eq(@as(?usize, 0), app.orchestratorSession());
}

test "a session's repo is where its Claudes' panes are, a worktree's included, never its name" {
    const eq = std.testing.expectEqualStrings;
    try eq("babylon", App.pathRepo("/srv/code", "/srv/code/babylon/.worktrees/t1-x"));
    try eq("arena", App.pathRepo("/srv/code", "/srv/code/arena"));
    try eq("", App.pathRepo("/srv/code", "/home/a/projects/arena"));
    try eq("", App.pathRepo("/srv/code", "/srv/codex/arena"));
    try eq("", App.pathRepo(null, "/srv/code/arena"));

    var one: Window = .{ .id = 1, .claude = .working, .info = @constCast("\t\t\t\t\t\t\t/h/work/babylon/.worktrees/x") };
    var two: Window = .{ .id = 2, .claude = .working, .info = @constCast("\t\t\t\t\t\t\t/h/work/arena") };
    var three: Window = .{ .id = 3, .claude = .working, .info = @constCast("\t\t\t\t\t\t\t/h/work/arena/.worktrees/y") };
    var shell: Window = .{ .id = 4, .info = @constCast("\t\t\t\t\t\t\t/h/work/tlon") };
    var mixed: Session = .{ .id = 2, .name = @constCast("babylon-work") };
    var wins = [_]*Window{ &one, &two, &three, &shell };
    mixed.wins = .fromOwnedSlice(&wins);
    var plain: Session = .{ .id = 3, .name = @constCast("arena") };
    var only = [_]*Window{&one};
    plain.wins = .fromOwnedSlice(&only);
    var sessions = [_]*Session{ &mixed, &plain };
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined, .projects_dir = "/h/work" };
    app.sessions = .fromOwnedSlice(&sessions);
    try eq("arena", app.workspaceRepo(0));
    try eq("babylon", app.workspaceRepo(1));
}

const not_planned_plan =
    \\{"tickets":[
    \\{"id":1,"repo":"arena","title":"blocked","status":"todo","blocked_by":[9]},
    \\{"id":2,"repo":"arena","title":"free","status":"todo"},
    \\{"id":3,"repo":"tlon","title":"other","status":"todo"}],
    \\"backlog":[{"id":6,"repo":"arena","title":"later","status":"backlog"}],
    \\"plan":{"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},
    \\"not_planned":{"count":3,"follow_ups":0,"by_repo":{"arena":2,"tlon":1}}}}
;

test "on Want J K on a ticket to do move it in its repo, W adds it to next, + opens the new ticket window, and x on a backlog row asks why" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    app.term_w = 200;
    app.view_w = 60;
    app.view_h = 40;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator, not_planned_plan);
    defer app.board.?.deinit();
    app.home = .{ .focus = .plan, .tab = .want };
    const view = &app.home.?;
    var got: [2048]u8 = undefined;
    var sheet: sheets.Sheet = undefined;

    try pickTicket(&app, .todo, 2);
    try plan_ctl.planDo(&app, "J");
    try expectSent(sent, &got, "babylon move 2 down --repo arena");
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try std.testing.expectEqual(@as(?u32, 3), sheet.picked(view.plan_pick).?.ticket);

    try pickTicket(&app, .todo, 2);
    try plan_ctl.planDo(&app, "W");
    try expectSent(sent, &got, "babylon next 2 --at 1");

    try plan_ctl.planDo(&app, "+");
    try expectSent(sent, &got, "babylon new");

    app.home = .{ .focus = .plan, .tab = .want };
    try pickTicket(&app, .backlog, 6);
    try plan_ctl.planDo(&app, "x");
    try std.testing.expect(app.prompt.?.what == .why);
    try std.testing.expectEqualStrings("close:6", app.prompt.?.item());
    var typed = app.prompt.?;
    @memcpy(typed.buf[0..8], "not need");
    typed.len = 8;
    try app.sendWhy(typed);
    try expectSent(sent, &got, "'babylon' 'close' '6' '--why' 'not need'");
}

test "on Plan r opens the scope and ⏎ on a repo narrows the rail to it and back, / keeps to what holds the find, and arena plan N picks N, gone into the thing that holds it" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.term_w = 200;
    app.view_w = 60;
    app.view_h = 30;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"alpha","status":"doing"},
        \\{"id":2,"repo":"babylon","title":"beta","status":"doing"},
        \\{"id":11,"repo":"arena","title":"gamma","status":"todo"}],"plan":{"now":[
        \\{"ticket":1,"repo":"arena","title":"alpha","state":"building"},
        \\{"ticket":2,"repo":"babylon","title":"beta","state":"building"}],
        \\"next":[{"ticket":11,"repo":"arena","title":"gamma","why":"","waits_on":[]}],
        \\"goals":[{"epic":9,"title":"A goal","total":1,"landed":0,"steps":[{"ticket":1,"state":"building"}]}],
        \\"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer app.board.?.deinit();
    app.home = .{ .focus = .plan };
    const eq = std.testing.expectEqual;
    const view = &app.home.?;
    var sheet: sheets.Sheet = undefined;

    try plan_ctl.planDo(&app, "r");
    try std.testing.expect(view.scope_open);
    try app.homeKey("j");
    try eq(@as(usize, 0), view.plan_repo);
    try app.homeKey("\r");
    try std.testing.expect(!view.scope_open);
    try eq(@as(usize, 1), view.plan_repo);
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    view.plan_pick = sheet.pickRange(.rail).?.first;
    try plan_ctl.planKey(&app, "\r");
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try eq(@as(usize, 3), sheet.span(.rail).len);
    try eq(sheets.Kind.group, sheet.rows[sheet.span(.rail).start].kind);
    try eq(@as(?u32, 1), sheet.rows[sheet.span(.rail).start + 1].ticket);
    try plan_ctl.planKey(&app, "h");
    try plan_ctl.planDo(&app, "r");
    try app.homeKey("k");
    try app.homeKey("\r");
    try eq(@as(usize, 0), view.plan_repo);
    try plan_ctl.planDo(&app, "r");
    try app.homeKey("\x1b");
    try std.testing.expect(!view.scope_open);

    @memcpy(app.find[0..4], "beta");
    app.find_len = 4;
    app.refind();
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try eq(sheets.Kind.line, sheet.rows[sheet.span(.rail).start].kind);
    view.plan_pick = sheet.pickRange(.rail).?.first;
    try plan_ctl.planKey(&app, "\r");
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try eq(@as(usize, 1), sheet.span(.rail).len);
    try eq(@as(?u32, 2), sheet.rows[sheet.span(.rail).start].ticket);
    try plan_ctl.planKey(&app, "\x1b");
    try eq(@as(usize, 0), app.find_len);
    try plan_ctl.planKey(&app, "h");

    try std.testing.expect(plan_ctl.pickPlanTicket(&app, 11));
    try std.testing.expect(view.deep);
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try eq(@as(u32, 11), sheet.picked(view.plan_pick).?.ticket.?);
}

const tabs_board =
    \\{"tickets":[
    \\{"id":1,"repo":"arena","title":"alpha","status":"doing","phase":"building"},
    \\{"id":2,"repo":"arena","title":"beta","status":"doing","phase":"building"},
    \\{"id":3,"repo":"arena","title":"loose","status":"todo","phase":"up_next"},
    \\{"id":4,"repo":"arena","title":"a step","status":"todo","epic_id":9},
    \\{"id":5,"repo":"arena","title":"shipped","status":"done"}],"plan":{"now":[
    \\{"ticket":1,"repo":"arena","title":"alpha","state":"building"},
    \\{"ticket":2,"repo":"arena","title":"beta","state":"building"}],"next":[],
    \\"goals":[{"epic":9,"title":"A goal","total":2,"landed":0,"steps":[{"ticket":4,"state":"todo"}]}],
    \\"made":[{"ticket":5,"repo":"arena","short":"shipped","verdict":"works"}],
    \\"landed_today":{"count":0,"newest":[]},"not_planned":{"count":1,"follow_ups":0,"by_repo":{"arena":1}}}}
;

fn tabsApp() !App {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.term_w = 200;
    app.view_w = 200;
    app.view_h = 40;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator, tabs_board);
    app.home = .{ .focus = .plan };
    return app;
}

test "tab and shift-tab go round Want, Making and Made, each keeping its pick, and the frame's top border holds all three" {
    var app = try tabsApp();
    defer app.board.?.deinit();
    const eq = std.testing.expectEqual;
    const view = &app.home.?;
    var sheet: sheets.Sheet = undefined;

    try eq(tabs.Tab.making, view.tab);
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try eq(sheets.Kind.line, sheet.picked(0).?.kind);
    try eq(sheets.Kind.line, sheet.picked(1).?.kind);
    try plan_ctl.planKey(&app, "j");
    try eq(@as(usize, 1), view.plan_pick);

    try plan_ctl.planKey(&app, "\t");
    try eq(tabs.Tab.made, view.tab);
    try eq(@as(usize, 0), view.plan_pick);
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try eq(sheets.Kind.line, sheet.picked(0).?.kind);
    try eq(making_mod.Panel.verdicts, tabs.lineRow(sheet.picked(0).?.*).panel);

    try plan_ctl.planKey(&app, "\t");
    try eq(tabs.Tab.want, view.tab);
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try eq(sheets.Kind.line, sheet.picked(0).?.kind);
    try eq(making_mod.Panel.ideas, tabs.lineRow(sheet.picked(0).?.*).panel);
    try plan_ctl.planKey(&app, "j");

    try plan_ctl.planKey(&app, "\x1b[Z");
    try eq(tabs.Tab.made, view.tab);
    try plan_ctl.planKey(&app, "\x1b[Z");
    try eq(tabs.Tab.making, view.tab);
    try eq(@as(usize, 1), view.plan_pick);
    try plan_ctl.planKey(&app, "\x1b[Z");
    try eq(@as(usize, 1), view.plan_pick);

    var fs: sheets.Sheet = undefined;
    _ = plan_ctl.planSheet(&app, &fs);
    const f = draw_tabs.frame(&app, &fs);
    const want = draw_tabs.tabAt(f, .want);
    const making = draw_tabs.tabAt(f, .making);
    const made = draw_tabs.tabAt(f, .made);
    try std.testing.expect(want.x > f.x and making.x >= want.x + want.w and made.x >= making.x + making.w);
    try std.testing.expect(made.x + made.w < f.x + f.rail);
}

test "the goal picked in Making stays that goal when the repo row is stepped, the pick staying on its line" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.term_w = 200;
    app.view_w = 200;
    app.view_h = 40;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":4,"repo":"arena","title":"a","status":"todo","epic_id":8},{"id":5,"repo":"babylon","title":"b","status":"todo","epic_id":9}],"plan":{"now":[],"next":[],
        \\"goals":[{"epic":8,"title":"A","total":1,"landed":0,"steps":[{"ticket":4,"state":"todo"}]},{"epic":9,"title":"B","total":1,"landed":0,"steps":[{"ticket":5,"state":"todo"}]}],
        \\"made":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer app.board.?.deinit();
    app.home = .{ .focus = .plan };
    const view = &app.home.?;
    try plan_ctl.planKey(&app, "j");
    try plan_ctl.planKey(&app, "j");
    try std.testing.expectEqual(@as(u32, 9), view.making_goal);
    try plan_ctl.planKey(&app, "]");
    try std.testing.expectEqual(@as(usize, 1), view.making_repo);
    try std.testing.expectEqual(@as(u32, 9), view.making_goal);
}

test "on Making j and k move between lines, h and l between panels, ⏎ goes into a line whose tickets are the rail, and h comes back to it" {
    var app = try tabsApp();
    defer app.board.?.deinit();
    const eq = std.testing.expectEqual;
    const view = &app.home.?;
    var sheet: sheets.Sheet = undefined;

    try plan_ctl.planKey(&app, "\r");
    try std.testing.expect(view.deep);
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    // the first panel is the goals' and its first line is everything: a goal's steps, then what has none
    try eq(@as(usize, 4), sheet.span(.rail).len);
    try eq(sheets.Kind.group, sheet.picked(view.plan_pick).?.kind);
    try eq(@as(?u32, 9), sheet.picked(view.plan_pick).?.ticket);
    try eq(sheets.Kind.entry, sheet.picked(view.plan_pick + 1).?.kind);
    try eq(@as(?u32, 4), sheet.picked(view.plan_pick + 1).?.ticket);
    try plan_ctl.planKey(&app, "l");
    try std.testing.expect(view.deep);
    try std.testing.expect(view.review_focus);
    try plan_ctl.planKey(&app, "h");
    try std.testing.expect(!view.review_focus);
    try std.testing.expect(view.deep);
    try plan_ctl.planKey(&app, "j");
    try plan_ctl.planKey(&app, "j");
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try eq(sheets.Kind.now, sheet.picked(view.plan_pick).?.kind);
    try eq(@as(?u32, 1), sheet.picked(view.plan_pick).?.ticket);
    try plan_ctl.planKey(&app, "h");
    try std.testing.expect(!view.deep);
    try eq(@as(usize, 0), view.plan_pick);

    // right from the first panel's line: the same place in the next panel, where it is, its first line needs you, and under it up next
    try plan_ctl.planKey(&app, "\x1b[C");
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try eq(@import("making.zig").Panel.where, tabs.lineRow(sheet.picked(view.plan_pick).?.*).panel);
    try plan_ctl.planKey(&app, "j");
    try plan_ctl.planKey(&app, "\r");
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try eq(@as(?u32, 3), sheet.picked(view.plan_pick).?.ticket);
    try plan_ctl.planKey(&app, "\x1b[D");
    try std.testing.expect(!view.deep);
    try plan_ctl.planKey(&app, "k");
    try plan_ctl.planKey(&app, "h");
    try eq(@as(usize, 0), view.plan_pick);
    try plan_ctl.planKey(&app, "\r");
    try plan_ctl.planKey(&app, "q");
    try std.testing.expect(app.home != null and !view.deep);

    plan_ctl.showTab(&app, .made);
    try plan_ctl.planKey(&app, "l");
    try std.testing.expect(!view.deep);
}

test "a click on a tab in the frame's top border shows it, on a line of a panel picks it, and on the picked one goes into it" {
    var app = try tabsApp();
    defer app.board.?.deinit();
    const view = &app.home.?;
    var fs: sheets.Sheet = undefined;
    _ = plan_ctl.planSheet(&app, &fs);
    const f = draw_tabs.frame(&app, &fs);
    const made = draw_tabs.tabAt(f, .made);
    try plan_ctl.planClick(&app, .{ .code = 0, .x = made.x + 1, .y = f.y, .release = false });
    try std.testing.expectEqual(tabs.Tab.made, view.tab);
    const making = draw_tabs.tabAt(f, .making);
    try plan_ctl.planClick(&app, .{ .code = 0, .x = making.x + 1, .y = f.y, .release = false });
    const box = draw_tabs.makingLayout(&app, &fs).?.boxes[0];
    try plan_ctl.planClick(&app, .{ .code = 0, .x = box.x + 4, .y = box.y + 2, .release = false });
    try std.testing.expectEqual(@as(usize, 1), view.plan_pick);
    try std.testing.expect(!view.deep);
    try plan_ctl.planClick(&app, .{ .code = 0, .x = box.x + 4, .y = box.y + 2, .release = false });
    try std.testing.expect(view.deep);
}

test "the wheel over a box of Making that has all its lines in view moves nothing, not the pick" {
    var app = try tabsApp();
    defer app.board.?.deinit();
    app.side_folded = true;
    app.now = 1000;
    const view = &app.home.?;
    var fs: sheets.Sheet = undefined;
    _ = plan_ctl.planSheet(&app, &fs);
    const f = draw_tabs.frame(&app, &fs);
    const y = draw_tabs.makingLayout(&app, &fs).?.boxes[0].y + 2;
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 65, .x = f.x + f.rail + 6, .y = y, .release = false }));
    try std.testing.expectEqual(@as(usize, 0), view.plan_pick);
    try std.testing.expectEqual(@as(?usize, null), app.wheel_top[0]);
}

test "the wheel over Making's list scrolls the list while the pick is on a panel, and leaves the pick and the focus" {
    var app = try tabsApp();
    app.board.?.deinit();
    var big: std.ArrayList(u8) = .empty;
    defer big.deinit(std.testing.allocator);
    try big.appendSlice(std.testing.allocator, "{\"tickets\":[");
    for (1..13) |id| try big.print(std.testing.allocator, "{s}{{\"id\":{d},\"repo\":\"arena\",\"title\":\"t{d}\",\"status\":\"doing\",\"phase\":\"building\"}}", .{ if (id > 1) "," else "", id, id });
    try big.appendSlice(std.testing.allocator, "],\"plan\":{\"now\":[");
    for (1..13) |id| try big.print(std.testing.allocator, "{s}{{\"ticket\":{d},\"repo\":\"arena\",\"title\":\"t{d}\",\"state\":\"building\"}}", .{ if (id > 1) "," else "", id, id });
    try big.appendSlice(std.testing.allocator, "],\"next\":[],\"goals\":[],\"made\":[],\"landed_today\":{\"count\":0,\"newest\":[]},\"not_planned\":{\"count\":0,\"follow_ups\":0,\"by_repo\":{}}}}");
    app.board = try tickets.Board.parse(std.testing.allocator, big.items);
    defer app.board.?.deinit();
    app.side_folded = true;
    app.now = 1000;
    app.view_h = 25;
    const view = &app.home.?;
    var fs: sheets.Sheet = undefined;
    _ = plan_ctl.planSheet(&app, &fs);
    const lay = draw_tabs.makingLayout(&app, &fs).?;
    // the list is shorter than its tickets, which a pick on the panel does not scroll to
    try std.testing.expect(lay.list.h - 2 < 12);
    const at: keys.Mouse = .{ .code = 65, .x = lay.list.x + 4, .y = lay.list.y + 1, .release = false };
    try std.testing.expect(try mouse.homeMouse(&app, at));
    try std.testing.expectEqual(@as(?usize, 3), app.wheel_top[draw_making.list_slot]);
    try std.testing.expectEqual(@as(usize, 0), view.plan_pick);
    try std.testing.expect(!view.deep);
    try std.testing.expect(view.focus == .plan);
    // the pick is on the first panel's first line, "for what"
    try std.testing.expectEqual(making_mod.Panel.goals, draw_making.pickedLine(&app, &fs).?.panel);
    // the pick moves off and back: the view follows it again, not where the wheel left it
    try plan_ctl.planKey(&app, "j");
    try std.testing.expect(view.plan_pick != 0);
    try plan_ctl.planKey(&app, "k");
    try std.testing.expectEqual(@as(usize, 0), view.plan_pick);
    try std.testing.expectEqual(@as(?usize, null), app.wheel_top[draw_making.list_slot]);
    // a click on a row the wheel left on screen picks that row (display row 3: the fourth ticket, nothing heads them), then the view is dropped
    try std.testing.expect(try mouse.homeMouse(&app, at));
    try std.testing.expectEqual(@as(?usize, 3), app.wheel_top[draw_making.list_slot]);
    const press: keys.Mouse = .{ .code = 0, .x = lay.list.x + 4, .y = lay.list.y + 1, .release = false };
    try std.testing.expect(try mouse.homeMouse(&app, press));
    try std.testing.expect(view.deep);
    var after: sheets.Sheet = undefined;
    _ = plan_ctl.planSheet(&app, &after);
    try std.testing.expectEqual((after.pickRange(.rail) orelse unreachable).first + 3, view.plan_pick);
    try std.testing.expectEqual(@as(?usize, null), app.wheel_top[draw_making.list_slot]);
}

test "the wheel over Making's card scrolls the card with the pick on a panel, not gone into the ticket" {
    var app = try tabsApp();
    defer app.board.?.deinit();
    app.side_folded = true;
    app.now = 1000;
    const view = &app.home.?;
    var fs: sheets.Sheet = undefined;
    _ = plan_ctl.planSheet(&app, &fs);
    try std.testing.expect(!view.deep);
    app.side_more = true;
    const card = draw_tabs.makingLayout(&app, &fs).?.card.?;
    const pick = view.plan_pick;
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 65, .x = card.x + 4, .y = card.y + 2, .release = false }));
    try std.testing.expectEqual(@as(usize, 3), app.side_scroll);
    try std.testing.expectEqual(pick, view.plan_pick);
}

test "only a needs_you item new since the last board is a notice, and none at the first board" {
    const a: tickets.Need = .{ .id = "ask:1" };
    const b: tickets.Need = .{ .id = "restart:2", .kind = "human" };
    const s: tickets.Need = .{ .id = "pause", .status = true };
    try std.testing.expect(!App.isNewNeed(null, a));
    try std.testing.expect(!App.isNewNeed(&.{ a, b }, a));
    try std.testing.expect(App.isNewNeed(&.{a}, b));
    try std.testing.expect(!App.isNewNeed(&.{a}, s));
}

test "⏎ on a subagent row in a card's modal shows that subagent, as a click on its row did" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    app.term_w = 80;
    app.view_w = 80;
    app.view_h = 24;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":4,"repo":"tlon","title":"d","status":"doing","claimed_by":"%12"}]}
    );
    defer app.board.?.deinit();
    const pane = try Pane.create(app.gpa, app.io, 12, 80, 24);
    defer pane.destroy(std.testing.allocator);
    var win: Window = .{ .id = 7, .name = @constCast("w"), .claude = .working, .agent_pane = 12, .info = @constCast("\t\t\t\t\t\tlint run\x1fcheck deps") };
    defer win.panes.deinit(std.testing.allocator);
    try win.panes.append(std.testing.allocator, pane);
    var s: Session = .{ .id = 1, .name = @constCast("s") };
    var wins = [_]*Window{&win};
    s.wins = .fromOwnedSlice(&wins);
    var sessions = [_]*Session{&s};
    app.sessions = .fromOwnedSlice(&sessions);
    app.current = 1;
    app.home = .{ .detail = 4 };

    var buttons: [16]App.ModalButton = undefined;
    var rows: [2]u16 = undefined;
    var seen: usize = 0;
    for (modal_ctl.modalButtons(&app, &buttons)) |b| if (b.action == .sub) {
        rows[seen] = b.y;
        seen += 1;
    };
    try std.testing.expectEqual(@as(usize, 2), seen);
    try std.testing.expectEqual(rows[0] + 1, rows[1]);

    try modal_ctl.modalKey(&app, "\t");
    try modal_ctl.modalKey(&app, "\t");
    try modal_ctl.modalKey(&app, "\r");
    try std.testing.expectEqual(@as(?u32, 12), app.home.?.claude);
    var log: [256]u8 = undefined;
    const n = try sent.readPositionalAll(std.testing.io, &log, 0);
    try std.testing.expect(std.mem.indexOf(u8, log[0..n], "select-window") == null);
    try std.testing.expectEqual(@as(u32, 12), app.pick.?.pane);
    try std.testing.expectEqualStrings("check deps", app.pick.?.name[0..app.pick.?.len]);

    app.home.?.claude = null;
    try app.showHolder(4);
    try std.testing.expectEqual(@as(?u32, 12), app.home.?.claude);
    const m = try sent.readPositionalAll(std.testing.io, &log, 0);
    try std.testing.expect(std.mem.indexOf(u8, log[0..m], "select-window") == null);
}

test "a try card's foot has no its Claude, though its Claude is still there, and c does nothing" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    app.term_w = 140;
    app.view_w = 140;
    app.view_h = 24;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":4,"repo":"tlon","title":"d","status":"try","claimed_by":"%12","checks":[{"n":1,"text":"press","result":null}]},
        \\{"id":5,"repo":"tlon","title":"e","status":"doing","claimed_by":"%12"}]}
    );
    defer app.board.?.deinit();
    const pane = try Pane.create(app.gpa, app.io, 12, 80, 24);
    defer pane.destroy(std.testing.allocator);
    var win: Window = .{ .id = 7, .name = @constCast("w"), .claude = .working, .agent_pane = 12 };
    defer win.panes.deinit(std.testing.allocator);
    try win.panes.append(std.testing.allocator, pane);
    var s: Session = .{ .id = 1, .name = @constCast("s") };
    var wins = [_]*Window{&win};
    s.wins = .fromOwnedSlice(&wins);
    var sessions = [_]*Session{&s};
    app.sessions = .fromOwnedSlice(&sessions);
    app.current = 1;

    var buttons: [16]App.ModalButton = undefined;
    app.home = .{ .detail = 5 };
    try std.testing.expect(modal_ctl.claudeOf(&app, modal_ctl.modalCard(&app).?) != null);
    var claude = false;
    for (modal_ctl.modalButtons(&app, &buttons)) |b| claude = claude or b.action == .claude;
    try std.testing.expect(claude);

    app.home = .{ .detail = 4 };
    try std.testing.expect(modal_ctl.claudeOf(&app, modal_ctl.modalCard(&app).?) != null);
    claude = false;
    for (modal_ctl.modalButtons(&app, &buttons)) |b| claude = claude or b.action == .claude;
    try std.testing.expect(!claude);
    try modal_ctl.modalKey(&app, "c");
    try std.testing.expect(app.home != null);
}

test "a command started for the column is opened in it once listed, and its session is killed when it closes, unless kept" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    const eq = std.testing.expectEqual;
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    const pane = try Pane.create(app.gpa, app.io, 7, 80, 24);
    defer pane.destroy(std.testing.allocator);
    var win: Window = .{ .id = 7, .name = @constCast("w") };
    defer win.panes.deinit(std.testing.allocator);
    try win.panes.append(std.testing.allocator, pane);
    var s: Session = .{ .id = 3, .name = @constCast("s") };
    var wins = [_]*Window{&win};
    s.wins = .fromOwnedSlice(&wins);
    var sessions = [_]*Session{&s};
    app.sessions = .fromOwnedSlice(&sessions);
    app.current = 3;
    app.home = .{ .focus = .orchestrator };

    app.columnStarted(false, "%7 $3\n");
    try std.testing.expect(app.column_want != null);
    try app.takeColumn();
    try eq(@as(?u32, 7), app.home.?.claude);
    try eq(@as(?u32, 3), app.column_own);
    app.dropOwned();
    var got: [256]u8 = undefined;
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "kill-session -t '$3'") != null);

    app.columnStarted(true, "%7 $3\n");
    try app.takeColumn();
    try eq(@as(?u32, null), app.column_own);
}

test "columnStarted tags the session tmux answered with @arena_column at once, before the column takes it" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    app.columnStarted(true, "%7 $3\n");
    var got: [256]u8 = undefined;
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "set-option -t '$3' @arena_column 1") != null);
    try std.testing.expectEqual(@as(usize, 1), app.pending.items.len);
    try std.testing.expectEqual(.ignore, app.pending.items[0]);
}

test "the orchestrator's window, handed back to tmux while arena is away, is sized to the column again when arena comes back" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent, "{\"tickets\":[]," ++ plan_tail);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    var win: Window = .{ .id = 5, .name = @constCast("orch"), .w = 200, .h = 40 };
    var orch: Session = .{ .id = 1, .name = @constCast("orchestrator") };
    var wins = [_]*Window{&win};
    orch.wins = .fromOwnedSlice(&wins);
    var other: Session = .{ .id = 2, .name = @constCast("s") };
    var sessions = [_]*Session{ &orch, &other };
    app.sessions = .fromOwnedSlice(&sessions);
    app.current = 1;
    try std.testing.expect(app.sideShown());

    var got: [2048]u8 = undefined;
    try tmux_sync.settle(&app);
    const rows = app.view_h - 1 - app.winTop(&orch, 0) - app.winFoot(&orch, 0);
    var want: [64]u8 = undefined;
    const ask = try std.fmt.bufPrint(&want, "resize-window -t @5 -x {d} -y {d}\n", .{ app.colW(&orch, &win) - 2, rows });
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, try sentText(sent, &got), ask));
    win.w = app.colW(&orch, &win) - 2;
    win.h = rows;

    app.current = 2;
    try tmux_sync.settle(&app);
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "set-option -wu -t @5 window-size\n") != null);
    // tmux sizes it itself, to the whole client
    win.w = 200;
    win.h = 40;

    app.current = 1;
    try tmux_sync.settle(&app);
    try std.testing.expectEqual(@as(usize, 2), std.mem.count(u8, try sentText(sent, &got), ask));
}

test "a Claude opened in the column has its window sized to the column, and the wheel scrolls its history" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent, "{\"tickets\":[]," ++ plan_tail);
    defer app.pending.deinit(std.testing.allocator);
    defer app.block.deinit(std.testing.allocator);
    defer app.guard.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    const pane = try Pane.create(app.gpa, app.io, 7, 200, 24);
    defer pane.destroy(std.testing.allocator);
    var win: Window = .{ .id = 9, .name = @constCast("w"), .w = 200, .h = 24 };
    defer win.panes.deinit(std.testing.allocator);
    try win.panes.append(std.testing.allocator, pane);
    var s: Session = .{ .id = 2, .name = @constCast("s") };
    var wins = [_]*Window{&win};
    s.wins = .fromOwnedSlice(&wins);
    var sessions = [_]*Session{&s};
    app.sessions = .fromOwnedSlice(&sessions);
    app.current = 1;
    try app.openClaude(7);
    try tmux_sync.settle(&app);
    var got: [512]u8 = undefined;
    const inner = detailWidth(app.columnRoom()).inner;
    var want: [64]u8 = undefined;
    const text = try std.fmt.bufPrint(&want, "resize-window -t @9 -x {d} -y ", .{inner});
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), text) != null);
    try std.testing.expectEqual(@as(u32, 9), app.column_sized.?.id);

    var line: [16]u8 = undefined;
    for (0..100) |n| pane.stream.nextSlice(try std.fmt.bufPrint(&line, "line {d}\r\n", .{n}));
    pane.term.scrollViewport(.bottom);
    try std.testing.expect(App.following(pane));
    const rect = app.columnRect().?;
    _ = try mouse.homeMouse(&app, .{ .code = 64, .x = rect.x + 3, .y = rect.y + 3, .release = false });
    try std.testing.expect(!App.following(pane));

    pane.term.scrollViewport(.bottom);
    try app.paneColumnKey("\x1b[5~");
    try std.testing.expect(!App.following(pane));
    try app.paneColumnKey("\x1b[6~");
    try std.testing.expect(App.following(pane));

    app.closeClaude();
    pane.seed = .done;
    app.pending.clearRetainingCapacity();
    try tmux_sync.settle(&app);
    // the resize and the set-option each get a reply: one entry for each
    try std.testing.expectEqual(@as(usize, 2), app.pending.items.len);
    try std.testing.expect(app.column_sized == null);
    try std.testing.expectEqual(@as(u16, 0), win.asked_w);
    const sent_text = try sentText(sent, &got);
    try std.testing.expect(std.mem.indexOf(u8, sent_text, "resize-window -t @9 -x 200 -y 24\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, sent_text, "set-option -wu -t @9 window-size\n") != null);

    // the window gone, tmux refuses the resize and still answers the set-option: the next awaited stays
    try app.pending.append(app.gpa, .sessions);
    const lines = [_][]const u8{
        "%begin 1 1 1", "can't find window: @9", "%error 1 1 1",
        "%begin 1 2 1", "",                      "%end 1 2 1",
    };
    var buf: [32]u8 = undefined;
    for (lines) |reply| {
        @memcpy(buf[0..reply.len], reply);
        try tmux_sync.onLine(&app, buf[0..reply.len]);
    }
    try std.testing.expectEqual(@as(usize, 1), app.pending.items.len);
    try std.testing.expect(app.pending.items[0] == .sessions);
}
test "a drag over the Claude in the middle column copies what the pane shows there" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent, "{\"tickets\":[]," ++ plan_tail);
    defer app.pending.deinit(std.testing.allocator);
    defer app.block.deinit(std.testing.allocator);
    defer app.guard.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    defer app.grab.deinit(std.testing.allocator);
    defer app.out.deinit(std.testing.allocator);
    defer app.clearReportSaid();
    const pane = try Pane.create(app.gpa, app.io, 7, 200, 24);
    defer pane.destroy(std.testing.allocator);
    var win: Window = .{ .id = 9, .name = @constCast("w"), .w = 200, .h = 24 };
    defer win.panes.deinit(std.testing.allocator);
    try win.panes.append(std.testing.allocator, pane);
    var s: Session = .{ .id = 2, .name = @constCast("s") };
    var wins = [_]*Window{&win};
    s.wins = .fromOwnedSlice(&wins);
    var sessions = [_]*Session{&s};
    app.sessions = .fromOwnedSlice(&sessions);
    app.current = 1;
    try app.openClaude(7);
    pane.stream.nextSlice("run this: claude setup-token\r\nthen paste it\r\n");
    var filler: [16]u8 = undefined;
    for (0..60) |n| pane.stream.nextSlice(try std.fmt.bufPrint(&filler, "filler {d}\r\n", .{n}));
    pane.term.scrollViewport(.top);

    var shot: Writer.Allocating = .init(std.testing.allocator);
    defer shot.deinit();
    try draw.frame(&app, &shot.writer, .all);
    var first: ?@TypeOf(app.grab.rows.items[0]) = null;
    for (app.grab.rows.items) |r| if (first == null and std.mem.indexOf(u8, app.grab.bytes.items[r.at..][0..r.len], "claude setup-token") != null) {
        first = r;
    };
    const at = first.?;
    try mouse.onMouse(&app, .{ .code = 0, .x = at.x, .y = at.y, .release = false });
    try mouse.onMouse(&app, .{ .code = 32, .x = at.x + 4, .y = at.y, .release = false });
    try mouse.onMouse(&app, .{ .code = 0, .x = at.x + 4, .y = at.y, .release = true });
    try std.testing.expect(app.report_said != null);
    try std.testing.expectEqualStrings("copied 5 chars", app.report_said.?);
    // scrolled back to a row the bottom does not show: the press must not jump away from it
    try std.testing.expect(!App.following(pane));
    var want: [32]u8 = undefined;
    const clip = std.base64.standard.Encoder.encode(&want, "run t");
    try std.testing.expect(std.mem.indexOf(u8, app.out.items, clip) != null);
}

test "over a Claude on the alternate screen the column hands the wheel and PgUp to it, which scrolls itself" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent, "{\"tickets\":[]," ++ plan_tail);
    defer app.pending.deinit(std.testing.allocator);
    defer app.block.deinit(std.testing.allocator);
    defer app.guard.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    const pane = try Pane.create(app.gpa, app.io, 7, 200, 24);
    defer pane.destroy(std.testing.allocator);
    var win: Window = .{ .id = 9, .name = @constCast("w"), .w = 200, .h = 24 };
    defer win.panes.deinit(std.testing.allocator);
    try win.panes.append(std.testing.allocator, pane);
    var s: Session = .{ .id = 2, .name = @constCast("s") };
    var wins = [_]*Window{&win};
    s.wins = .fromOwnedSlice(&wins);
    var sessions = [_]*Session{&s};
    app.sessions = .fromOwnedSlice(&sessions);
    app.current = 1;
    try app.openClaude(7);
    // as Claude Code runs: the alternate screen, the mouse reported in SGR
    pane.stream.nextSlice("\x1b[?1049h\x1b[?1000h\x1b[?1006h");
    const rect = app.columnRect().?;
    var got: [4096]u8 = undefined;
    const before = (try sentText(sent, &got)).len;

    try mouse.onMouse(&app, .{ .code = 64, .x = rect.x + 5, .y = rect.y + 5, .release = false });
    const wheel = (try sentText(sent, &got))[before..];
    try std.testing.expect(std.mem.indexOf(u8, wheel, "send-keys -H -t %7 1b 5b 3c 36 34 3b 34 3b 33 4d") != null);

    const mid = (try sentText(sent, &got)).len;
    try app.paneColumnKey("\x1b[5~");
    try std.testing.expect(std.mem.indexOf(u8, (try sentText(sent, &got))[mid..], "send-keys -H -t %7 1b 5b 35 7e") != null);
}

fn needsBoard(buf: []u8, n: usize) ![]const u8 {
    var w: Writer = .fixed(buf);
    try w.writeAll("{\"tickets\":[],\"needs_you\":[");
    for (0..n) |i| try w.print("{s}{{\"id\":\"ask:{d}\",\"kind\":\"ask\",\"ticket\":{d},\"repo\":\"arena\",\"text\":\"item {d}\",\"actions\":[{{\"key\":\"y\",\"label\":\"yes\",\"argv\":[\"true\"]}}]}}", .{ if (i > 0) "," else "", i, 100 + i, i });
    try w.writeAll("],\"plan\":{\"now\":[],\"next\":[],\"goals\":[],\"landed_today\":{\"count\":0,\"newest\":[]},\"not_planned\":{\"count\":0,\"follow_ups\":0,\"by_repo\":{}}}}");
    return w.buffered();
}

test "N goes to Making's needs you line, and its list has a row to each item" {
    const eq = std.testing.expectEqual;
    for ([_]usize{ 0, 3, 8 }) |n| {
        var buf: [4096]u8 = undefined;
        var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
        app.term_w = 200;
        app.view_w = 60;
        app.view_h = 40;
        app.roles = @import("parts.zig").roles();
        app.board = try tickets.Board.parse(std.testing.allocator, try needsBoard(&buf, n));
        defer app.board.?.deinit();
        app.home = .{ .focus = .plan, .tab = .want };
        try plan_ctl.planDo(&app, "N");
        if (n == 0) {
            try eq(tabs.Tab.want, app.home.?.tab);
            continue;
        }
        try eq(tabs.Tab.making, app.home.?.tab);
        var sheet: sheets.Sheet = undefined;
        try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
        const at = tabs.lineRow(sheet.picked(app.home.?.plan_pick).?.*);
        try eq(making_mod.Panel.where, at.panel);
        try eq(making_mod.where_needs, at.line);
        try plan_ctl.planKey(&app, "\r");
        try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
        var needs: usize = 0;
        for (sheet.rows[0..sheet.n]) |row| needs += @intFromBool(row.kind == .need);
        try eq(n, needs);
    }
}

test "] and [ go to Making's needs you line too, from wherever the pick is, and not to an item" {
    for ([_][]const u8{ "]", "[" }) |key| {
        var buf: [4096]u8 = undefined;
        var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
        app.term_w = 200;
        app.view_w = 60;
        app.view_h = 40;
        app.roles = @import("parts.zig").roles();
        app.board = try tickets.Board.parse(std.testing.allocator, try needsBoard(&buf, 3));
        defer app.board.?.deinit();
        app.home = .{ .focus = .plan, .tab = .made };
        try app.toFeed(key, null);
        try std.testing.expectEqual(tabs.Tab.making, app.home.?.tab);
        var sheet: sheets.Sheet = undefined;
        try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
        const row = sheet.picked(app.home.?.plan_pick).?.*;
        try std.testing.expectEqual(sheets.Kind.line, row.kind);
        try std.testing.expectEqual(making_mod.where_needs, tabs.lineRow(row).line);
    }
}

test "a plan opened on Making picks the needs-you line when something waits on the human, and not when nothing does" {
    for ([_]usize{ 0, 3 }) |n| {
        var buf: [4096]u8 = undefined;
        var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
        app.term_w = 200;
        app.view_w = 60;
        app.view_h = 40;
        app.roles = @import("parts.zig").roles();
        app.board = try tickets.Board.parse(std.testing.allocator, try needsBoard(&buf, n));
        defer app.board.?.deinit();
        try app.goHome();
        try std.testing.expectEqual(tabs.Tab.making, app.home.?.tab);
        var sheet: sheets.Sheet = undefined;
        try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
        const row = sheet.picked(app.home.?.plan_pick).?.*;
        const on_needs = row.kind == .line and tabs.lineRow(row).panel == .where and tabs.lineRow(row).line == making_mod.where_needs;
        try std.testing.expectEqual(n > 0, on_needs);
    }
}

const try_move_board =
    \\{"tickets":[{"id":1105,"repo":"arena","title":"Your move: a picked item says its first key","status":"try","stage":"landed",
    \\"checks":[{"n":1,"text":"it folds back","result":null},{"n":2,"text":"the pick stays","result":null}]}],
    \\"needs_you":[
    \\{"id":"try:1105","kind":"try","ticket":1105,"repo":"arena","text":"#1105 arena  to try","since":"2026-11-26T10:00:00Z","machine":"gate ✓",
    \\ "steps":[{"n":1,"text":"it folds back","result":null,"actions":[{"key":"y","label":"✓","argv":["babylon","tried","1105","1","ok"]},
    \\  {"key":"n","label":"✗","argv":["babylon","tried","1105","1","no"],"needs":"words"}]},
    \\  {"n":2,"text":"the pick stays","result":null,"actions":[{"key":"y","label":"✓","argv":["babylon","tried","1105","2","ok"]},
    \\  {"key":"n","label":"✗","argv":["babylon","tried","1105","2","no"],"needs":"words"}]}],
    \\ "actions":[{"key":"x","label":"close untried","argv":["babylon","tried","1105","skip"]}]},
    \\{"id":"push:arena:abc:0","kind":"push","ticket":null,"repo":"arena","text":"▲ arena: 2 unpushed",
    \\ "actions":[{"key":"⏎","label":"push","argv":["babylon","push","arena"]}]}],
    \\"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
;

test "a to-try item in Your move opens in the middle column by click and by space, and closes and opens again, every row kept; y there answers check 1, and nothing closes it untried" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent, try_move_board);
    defer app.pending.deinit(std.testing.allocator);
    defer app.detail_asked.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    app.roles = @import("parts.zig").roles();
    app.home = draw_test.inNeeds();
    const view = &app.home.?;
    const eq = std.testing.expectEqual;
    var got: [4096]u8 = undefined;
    var sheet: sheets.Sheet = undefined;
    const item = try movePoint(&app, 0);

    // space on the item opens its card; the item's row and the one under it stay, the item marked open
    try plan_ctl.planKey(&app, " ");
    try eq(@as(?u32, 1105), view.detail);
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try eq(@as(usize, 2), sheet.span(.rail).len);
    try std.testing.expect(win_move.isOpen(&app, sheet.rows[sheet.span(.rail).start]));
    try std.testing.expect(!win_move.isOpen(&app, sheet.rows[sheet.span(.rail).start + 1]));

    // the card has the checks and their y and n, and no close untried
    var buttons: [16]App.ModalButton = undefined;
    var keyed: usize = 0;
    for (modal_ctl.modalButtons(&app, &buttons)) |button| {
        try std.testing.expect(!std.mem.eql(u8, button.label, "close untried"));
        keyed += @intFromBool(button.action == .tried_ok or button.action == .tried_no);
    }
    try eq(@as(usize, 2), keyed);
    try modal_ctl.modalKey(&app, "x");
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "'skip'") == null);

    // y in the card answers check 1
    try modal_ctl.modalKey(&app, "y");
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "'babylon' 'tried' '1105' '1' 'ok'") != null);

    // space again closes it, the pick still on the item's row; space opens it again
    try modal_ctl.modalKey(&app, " ");
    try eq(@as(?u32, null), view.detail);
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try eq(@as(?u32, 1105), sheet.picked(view.plan_pick).?.ticket);
    try plan_ctl.planKey(&app, " ");
    try eq(@as(?u32, 1105), view.detail);
    try modal_ctl.modalKey(&app, "\x1b");
    try eq(@as(?u32, null), view.detail);

    // a click opens it, Esc closes it, and another click opens it again
    try std.testing.expect(try mouse.homeMouse(&app, item));
    try eq(@as(?u32, 1105), view.detail);
    try modal_ctl.modalKey(&app, "\x1b");
    try eq(@as(?u32, null), view.detail);
    try std.testing.expect(try mouse.homeMouse(&app, item));
    try eq(@as(?u32, 1105), view.detail);
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try eq(@as(usize, 2), sheet.span(.rail).len);
    try eq(@as(?u32, 1105), sheet.picked(view.plan_pick).?.ticket);

    // x on the item's own row closes nothing untried
    try modal_ctl.modalKey(&app, "\x1b");
    try plan_ctl.planDo(&app, "x");
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "'skip'") == null);
}

/// The click on the row of item `item` in Making's `needs you` list.
fn movePoint(app: *App, item: usize) !keys.Mouse {
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(app, &sheet));
    const lay = draw_tabs.makingLayout(app, &sheet) orelse return error.TestUnexpectedResult;
    const mine = sheet.span(.rail);
    for (sheet.rows[mine.start..][0..mine.len]) |row| if (row.kind == .need and row.item == item) {
        const y = draw_making.listY(app, &sheet, lay, row.pick.?) orelse return error.TestUnexpectedResult;
        return .{ .code = 0, .x = lay.list.x + 10, .y = y, .release = false };
    };
    return error.TestUnexpectedResult;
}

test "a click on a Your move row opens that row's item, with nothing open, a card open or an item open in the middle column" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent,
        \\{"tickets":[{"id":1201,"repo":"arena","title":"first to try","status":"try","stage":"landed","checks":[]},
        \\{"id":1202,"repo":"arena","title":"second to try","status":"try","stage":"landed","checks":[]},
        \\{"id":1203,"repo":"arena","title":"third to try","status":"try","stage":"landed","checks":[]},
        \\{"id":1204,"repo":"arena","title":"fourth to try","status":"try","stage":"landed","checks":[]},
        \\{"id":1205,"repo":"arena","title":"fifth to try","status":"try","stage":"landed","checks":[]}],
        \\"needs_you":[
        \\{"id":"try:1201","kind":"try","ticket":1201,"repo":"arena","text":"#1201 arena  to try","actions":[]},
        \\{"id":"try:1202","kind":"try","ticket":1202,"repo":"arena","text":"#1202 arena  to try","actions":[]},
        \\{"id":"push:arena:abc:0","kind":"push","ticket":null,"repo":"arena","text":"▲ arena: 2 unpushed",
        \\ "actions":[{"key":"⏎","label":"push","argv":["babylon","push","arena"]}]},
        \\{"id":"try:1203","kind":"try","ticket":1203,"repo":"arena","text":"#1203 arena  to try","actions":[]},
        \\{"id":"try:1204","kind":"try","ticket":1204,"repo":"arena","text":"#1204 arena  to try","actions":[]},
        \\{"id":"push:ficciones:abc:0","kind":"push","ticket":null,"repo":"ficciones","text":"▲ ficciones: 1 unpushed",
        \\ "actions":[{"key":"⏎","label":"push","argv":["babylon","push","ficciones"]}]},
        \\{"id":"try:1205","kind":"try","ticket":1205,"repo":"arena","text":"#1205 arena  to try","actions":[]}],
        \\"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer app.pending.deinit(std.testing.allocator);
    defer app.detail_asked.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    app.roles = @import("parts.zig").roles();
    app.home = draw_test.inNeeds();
    const view = &app.home.?;
    const eq = std.testing.expectEqual;

    // with nothing open a click picks the row, and a click on the picked row opens it
    try std.testing.expect(try mouse.homeMouse(&app, try movePoint(&app, 3)));
    try eq(@as(?u32, null), view.detail);
    try std.testing.expect(try mouse.homeMouse(&app, try movePoint(&app, 3)));
    try eq(@as(?u32, 1203), view.detail);
    try std.testing.expect(try mouse.homeMouse(&app, try movePoint(&app, 6)));
    try eq(@as(?u32, 1205), view.detail);
    try std.testing.expect(try mouse.homeMouse(&app, try movePoint(&app, 1)));
    try eq(@as(?u32, 1202), view.detail);
    try std.testing.expect(try mouse.homeMouse(&app, try movePoint(&app, 3)));
    try eq(@as(?u32, 1203), view.detail);

    try std.testing.expect(try mouse.homeMouse(&app, try movePoint(&app, 1)));
    try eq(@as(?u32, 1202), view.detail);

    try std.testing.expect(try mouse.homeMouse(&app, try movePoint(&app, 0)));
    try eq(@as(?u32, 1201), view.detail);

    try std.testing.expect(try mouse.homeMouse(&app, try movePoint(&app, 2)));
    try eq(@as(?u32, null), view.detail);
    try eq(@as(?usize, 2), app.itemNeed());

    try std.testing.expect(try mouse.homeMouse(&app, try movePoint(&app, 1)));
    try eq(@as(?u32, 1202), view.detail);
    try eq(@as(?usize, null), app.itemNeed());
}

test "with a draft, an ask, two tries and arena's own stuck row, each Your move row opens its own item, by click, space and ⏎" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent,
        \\{"tickets":[{"id":1428,"repo":"arena","title":"stalled","status":"doing","claimed_by":"%9"},
        \\{"id":1407,"repo":"arena","title":"to try a","status":"try","stage":"landed","checks":[]},
        \\{"id":1400,"repo":"arena","title":"to try b","status":"try","stage":"landed","checks":[]},
        \\{"id":1437,"repo":"babylon","title":"Auto paces building","status":"doing","claimed_by":"%8"}],
        \\"backlog":[{"id":1427,"repo":"babylon","kind":"epic","title":"Stacks","status":"backlog"},
        \\{"id":1429,"repo":"babylon","title":"a step","status":"backlog","epic_id":1427}],
        \\"needs_you":[
        \\{"id":"ask:88","kind":"draft","ticket":1427,"repo":"","text":"#1427 Stacks\n1 step in 1 repo: babylon 1","doc":null,
        \\ "actions":[{"key":"y","label":"go","argv":["babylon","adopt","1427"]},{"key":"r","label":"reply","argv":["babylon","answer","88","--words"],"needs":"words"}]},
        \\{"id":"ask:89","kind":"ask","ticket":1437,"repo":"babylon","text":"#1437 babylon  asks: Which?","doc":null,
        \\ "actions":[{"key":"1","label":"One","argv":["babylon","answer","89","1"]},{"key":"c","label":"in words","argv":["babylon","answer","89","--words"],"needs":"words"}]},
        \\{"id":"try:1407","kind":"try","ticket":1407,"repo":"arena","text":"#1407 arena  to try","actions":[]},
        \\{"id":"try:1400","kind":"try","ticket":1400,"repo":"arena","text":"#1400 arena  to try","actions":[]}],
        \\"plan":{"now":[{"ticket":1428,"repo":"arena","title":"stalled","state":"building","pane":"%9","stalled":"idle 9m"}],
        \\"next":[],"goals":[],"ideas":[{"epic":1427,"title":"Stacks","state":"draft","steps":1}],
        \\"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer app.pending.deinit(std.testing.allocator);
    defer app.detail_asked.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    app.roles = @import("parts.zig").roles();
    app.home = draw_test.inNeeds();
    app.normal = false;
    try plan_ctl.syncWaiting(&app);
    const view = &app.home.?;
    const eq = std.testing.expectEqual;
    try eq(@as(usize, 5), app.board.?.needsYou().len);
    try std.testing.expectEqualStrings("stuck", app.board.?.needsYou()[4].kind);

    // by click: the draft, then the ask, each in the other's place
    try std.testing.expect(try mouse.homeMouse(&app, try movePoint(&app, 0)));
    try eq(@as(?u32, 1427), view.draft);
    try std.testing.expect(try mouse.homeMouse(&app, try movePoint(&app, 1)));
    try std.testing.expect(try mouse.homeMouse(&app, try movePoint(&app, 1)));
    try std.testing.expect(try mouse.homeMouse(&app, try movePoint(&app, 1)));
    try eq(@as(?u32, null), view.draft);
    try eq(@as(?u32, 1437), view.detail);
    try std.testing.expect(try mouse.homeMouse(&app, try movePoint(&app, 0)));
    try eq(@as(?u32, 1427), view.draft);
    try eq(@as(?u32, null), view.detail);
    try app.homeKey("\x1b");

    // by key: space and ⏎ on each row, the pick moved by j
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    const first = sheet.pickRange(.rail).?.first;
    for ([_][]const u8{ " ", "\r" }) |key| {
        view.plan_pick = first;
        try app.homeKey(key);
        try eq(@as(?u32, 1427), view.draft);
        try app.homeKey("\x1b");
        try app.homeKey("j");
        try app.homeKey(key);
        try eq(@as(?u32, null), view.draft);
        try eq(@as(?u32, 1437), view.detail);
        try app.homeKey("\x1b");
        try eq(@as(?u32, null), view.detail);
    }
}

test "the plan's pick stays on its Your move item when one above it leaves, so the row lit is the open draft's, and on its place when its own leaves" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    const head =
        \\{"tickets":[],"backlog":[{"id":1427,"repo":"babylon","kind":"epic","title":"Stacks","status":"backlog"},
        \\{"id":1429,"repo":"babylon","title":"a step","status":"backlog","epic_id":1427}],"needs_you":[
    ;
    const gone = "{\"id\":\"try:1452\",\"kind\":\"try\",\"ticket\":1452,\"repo\":\"arena\",\"text\":\"#1452 arena  to try\",\"actions\":[]},";
    const draft = "{\"id\":\"ask:88\",\"kind\":\"draft\",\"ticket\":1427,\"repo\":\"\",\"text\":\"#1427 Stacks\",\"actions\":[{\"key\":\"y\",\"label\":\"go\",\"argv\":[\"babylon\",\"adopt\",\"1427\"]}]},";
    const ask = "{\"id\":\"ask:89\",\"kind\":\"ask\",\"ticket\":1437,\"repo\":\"babylon\",\"text\":\"#1437 babylon  asks: Which?\",\"actions\":[{\"key\":\"1\",\"label\":\"One\",\"argv\":[\"babylon\",\"answer\",\"89\",\"1\"]}]}";
    const tail =
        \\],"plan":{"now":[],"next":[],"goals":[],"ideas":[{"epic":1427,"title":"Stacks","state":"draft","steps":1}],
        \\"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    ;
    var app = try tryApp(sent, head ++ gone ++ draft ++ ask ++ tail);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    app.roles = @import("parts.zig").roles();
    app.home = draw_test.inNeeds();
    app.normal = false;
    const view = &app.home.?;
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    view.plan_pick = sheet.pickRange(.rail).?.first + 1;
    try app.homeKey(" ");
    try std.testing.expectEqual(@as(?u32, 1427), view.draft);

    try plan_ctl.setBoard(&app, head ++ draft ++ ask ++ tail);
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    const row = sheet.picked(view.plan_pick).?;
    try std.testing.expect(row.kind == .need);
    try std.testing.expectEqualStrings("ask:88", app.board.?.needsYou()[row.item].id);
    try std.testing.expectEqual(@as(?u32, 1427), view.draft);

    try app.homeKey("\x1b");
    try plan_ctl.setBoard(&app, head ++ ask ++ tail);
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try std.testing.expectEqualStrings("ask:89", app.board.?.needsYou()[sheet.picked(view.plan_pick).?.item].id);
}

test "the pick stays on its item when Making's needs-you list grows above it, takes the list's last when its own leaves, and the list holds no row when it empties" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    const head =
        \\{"tickets":[],"backlog":[{"id":1427,"repo":"babylon","kind":"epic","title":"Stacks","status":"backlog"},
        \\{"id":1428,"repo":"babylon","kind":"epic","title":"Rails","status":"backlog"}],"needs_you":[
    ;
    const tried = "{\"id\":\"try:1452\",\"kind\":\"try\",\"ticket\":1452,\"repo\":\"arena\",\"text\":\"#1452 arena  to try\",\"actions\":[]}";
    const ask = "{\"id\":\"ask:89\",\"kind\":\"ask\",\"ticket\":1437,\"repo\":\"babylon\",\"text\":\"#1437 babylon  asks: Which?\",\"actions\":[{\"key\":\"1\",\"label\":\"One\",\"argv\":[\"babylon\",\"answer\",\"89\",\"1\"]}]}";
    const tail =
        \\],"plan":{"now":[],"next":[],"goals":[],"ideas":[{"epic":1427,"title":"Stacks","state":"idea","steps":0},
        \\{"epic":1428,"title":"Rails","state":"idea","steps":0}],
        \\"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    ;
    var app = try tryApp(sent, head ++ ask ++ tail);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    app.roles = @import("parts.zig").roles();
    app.home = draw_test.inNeeds();
    const view = &app.home.?;
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    view.plan_pick = sheet.pickRange(.rail).?.first;
    try std.testing.expectEqualStrings("ask:89", app.board.?.needsYou()[sheet.picked(view.plan_pick).?.item].id);

    try plan_ctl.setBoard(&app, head ++ tried ++ "," ++ ask ++ tail);
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try std.testing.expectEqualStrings("ask:89", app.board.?.needsYou()[sheet.picked(view.plan_pick).?.item].id);

    view.plan_pick = sheet.pickRange(.rail).?.first + 1;
    try plan_ctl.setBoard(&app, head ++ tried ++ tail);
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try std.testing.expectEqualStrings("try:1452", app.board.?.needsYou()[sheet.picked(view.plan_pick).?.item].id);

    try plan_ctl.setBoard(&app, head ++ tail);
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try std.testing.expect(sheet.pickRange(.rail) == null);
}

test "the plan's pick stays on its thing gone into when a need comes and when it goes" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    const head =
        \\{"tickets":[],"backlog":[{"id":1427,"repo":"babylon","kind":"epic","title":"Stacks","status":"backlog"},
        \\{"id":1428,"repo":"babylon","kind":"epic","title":"Rails","status":"backlog"}],"needs_you":[
    ;
    const ask = "{\"id\":\"ask:89\",\"kind\":\"ask\",\"ticket\":1437,\"repo\":\"babylon\",\"text\":\"#1437 babylon  asks: Which?\",\"actions\":[{\"key\":\"1\",\"label\":\"One\",\"argv\":[\"babylon\",\"answer\",\"89\",\"1\"]}]}";
    const tail =
        \\],"plan":{"now":[],"next":[],"goals":[],"ideas":[{"epic":1427,"title":"Stacks","state":"idea","steps":0},
        \\{"epic":1428,"title":"Rails","state":"idea","steps":0}],
        \\"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    ;
    var app = try tryApp(sent, head ++ tail);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    app.roles = @import("parts.zig").roles();
    app.home.?.focus = .plan;
    const view = &app.home.?;
    view.tab = .want;
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    view.plan_pick = sheet.pickRange(.rail).?.first;
    try std.testing.expect(plan_ctl.goDeeper(&app));
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    view.plan_pick = sheet.pickRange(.rail).?.first + 1;
    try std.testing.expectEqual(@as(?u32, 1428), sheet.picked(view.plan_pick).?.ticket);

    for ([_][]const u8{ head ++ ask ++ tail, head ++ tail }) |text| {
        try plan_ctl.setBoard(&app, text);
        try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
        try std.testing.expectEqual(sheets.Window.rail, sheet.picked(view.plan_pick).?.win);
        try std.testing.expectEqual(@as(?u32, 1428), sheet.picked(view.plan_pick).?.ticket);
        try std.testing.expect(view.deep);
    }
}

test "what is open on a thing the board no longer has closes: a draft, an item's card, a goal gone into" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    const head =
        \\{"tickets":[],"backlog":[{"id":1427,"repo":"babylon","kind":"epic","title":"Stacks","status":"backlog"},
        \\{"id":1429,"repo":"babylon","title":"a step","status":"backlog","epic_id":1427}],"needs_you":[
    ;
    const draft = "{\"id\":\"ask:88\",\"kind\":\"draft\",\"ticket\":1427,\"repo\":\"\",\"text\":\"#1427 Stacks\",\"actions\":[{\"key\":\"y\",\"label\":\"go\",\"argv\":[\"babylon\",\"adopt\",\"1427\"]}]},";
    const push = "{\"id\":\"push:arena\",\"kind\":\"push\",\"ticket\":null,\"repo\":\"arena\",\"text\":\"arena: 2 unpushed\",\"actions\":[]}";
    const ideas = "],\"plan\":{\"now\":[],\"next\":[],\"goals\":[],\"ideas\":[{\"epic\":1427,\"title\":\"Stacks\",\"state\":\"draft\",\"steps\":1}],";
    const no_ideas = "],\"plan\":{\"now\":[],\"next\":[],\"goals\":[],\"ideas\":[],";
    const tail =
        \\"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    ;
    var app = try tryApp(sent, head ++ draft ++ push ++ ideas ++ tail);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    app.roles = @import("parts.zig").roles();
    app.home = draw_test.inNeeds();
    app.normal = false;
    const view = &app.home.?;
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    view.plan_pick = sheet.pickRange(.rail).?.first;
    try app.homeKey(" ");
    try std.testing.expectEqual(@as(?u32, 1427), view.draft);
    try plan_ctl.setBoard(&app, head ++ push ++ no_ideas ++ tail);
    try std.testing.expectEqual(@as(?u32, null), view.draft);

    defer app.detail_asked.deinit(std.testing.allocator);
    try app.openItem(0);
    try std.testing.expect(view.item_open);
    view.deep = true;
    view.deep_kind = .goal;
    view.deep_ticket = 999;
    try plan_ctl.setBoard(&app, head[0 .. head.len - 1] ++ "[" ++ no_ideas ++ tail);
    try std.testing.expect(!view.item_open);
    try std.testing.expect(!view.deep);
}

test "⏎ on a Claude with no ticket in the Claudes list shows its window, space opens its popup, and its peek is its window" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"now":[],"next":[],"goals":[],
        \\"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var calm: Window = .{ .id = 1, .index = 1, .name = @constCast("a"), .claude = .working, .since = 1, .info = @constCast("\t\tindexing\t\t\t\t\t/h/projects/arena") };
    var asks: Window = .{ .id = 2, .index = 2, .name = @constCast("b"), .claude = .waiting, .since = 1, .info = @constCast("\t\tasks\t\t\t\t\t/h/projects/babylon") };
    var wins = [_]*Window{ &calm, &asks };
    var session: Session = .{ .id = 3, .name = @constCast("menard") };
    session.wins = .fromOwnedSlice(&wins);
    var sessions = [_]*Session{&session};
    var devnull = try std.Io.Dir.openFileAbsolute(std.testing.io, "/dev/null", .{ .mode = .write_only });
    defer devnull.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = devnull, .board = board, .current = 3 };
    defer app.pending.deinit(app.gpa);
    const pane = try Pane.create(app.gpa, app.io, 7, 20, 5);
    defer pane.destroy(app.gpa);
    var panes = [_]*Pane{pane};
    asks.panes = .fromOwnedSlice(&panes);
    asks.agent_pane = 7;
    app.sessions = .fromOwnedSlice(&sessions);
    app.term_w = 200;
    app.view_w = 60;
    app.view_h = 30;
    app.roles = @import("parts.zig").roles();
    app.home = .{ .focus = .plan };
    const eq = std.testing.expectEqual;

    try plan_ctl.planDo(&app, "c");
    try std.testing.expect(app.home.?.claudes);
    try std.testing.expect(app.otherAt(0).?.win == &asks);
    try std.testing.expect(app.peekOf(.{ .window = 2 }).?.win == &asks);

    // the Claudes with no ticket are one line; space on it opens nothing, ⏎ opens them under it
    // and esc folds them again before it leaves the list
    try app.homeKey(" ");
    try std.testing.expect(app.home.?.claudes and app.popup == null);
    try app.homeKey("\r");
    try std.testing.expect(app.home.?.claudes_others);
    try app.homeKey("\x1b");
    try std.testing.expect(app.home.?.claudes and !app.home.?.claudes_others);
    try app.homeKey("\r");
    try app.homeKey("j");
    try eq(@as(usize, 1), app.home.?.claudes_pick);

    try app.homeKey(" ");
    try eq(@as(?HomeView, null), app.home);
    try std.testing.expect(app.popup != null and app.popup.?.entry == 2);
    // a click is the popup's: inside its box it stays and stays in normal, on its foot's ⏎ go it
    // opens the pane it shows, and outside it closes
    app.normal = true;
    const box = @import("draw_popup.zig").popupRect(&app).?;
    try mouse.onMouse(&app, .{ .code = 0, .x = box.x + 5, .y = box.y + 5, .release = false });
    try std.testing.expect(app.popup != null and app.normal);
    var go: u16 = box.x + 2;
    while (go < box.x + box.w) : (go += 1) {
        const key = @import("draw_popup.zig").footKey(box, go) orelse continue;
        if (std.mem.eql(u8, key, "\r")) break;
    }
    try mouse.onMouse(&app, .{ .code = 0, .x = go, .y = box.y + box.h - 1, .release = false });
    try std.testing.expect(app.popup == null);
    try eq(@as(?u32, 7), app.home.?.claude);
    app.home = null;
    app.normal = true;
    app.openPopup(2);
    try mouse.onMouse(&app, .{ .code = 0, .x = 0, .y = 0, .release = false });
    try std.testing.expect(app.popup == null);

    app.home = .{ .focus = .plan, .claudes = true, .claudes_others = true, .claudes_pick = 1 };
    try app.homeKey("\r");
    try std.testing.expect(!app.home.?.claudes);
    try std.testing.expect(app.home != null);
    try eq(@as(?u32, 7), app.home.?.claude);
    try std.testing.expect(app.popup == null);
    try eq(@as(usize, 0), session.focus);
    try std.testing.expect(app.normal);
    try std.testing.expect(app.claudeColumn().?.win == &asks);

    try app.paneColumnKey("d");
    try std.testing.expect(!app.home.?.claude_diff);

    try app.paneColumnKey("i");
    try std.testing.expect(!app.normal and app.typing());
    try app.forward("\x1b");
    try eq(@as(?u32, 7), app.home.?.claude);
    try app.toggleMode();
    try app.menuKeys("ps");
    try std.testing.expect(app.normal and !app.typing());
    app.settleMode();
    try std.testing.expect(app.normal);

    const rect = app.columnRect().?;
    try mouse.onMouse(&app, .{ .code = 0, .x = rect.x + rect.w / 2, .y = rect.y, .release = false });
    try std.testing.expect(app.normal and app.home.?.claude != null);
    try mouse.onMouse(&app, .{ .code = 0, .x = rect.x + rect.w - 2, .y = rect.y + 4, .release = false });
    try std.testing.expect(app.normal and app.home.?.claude != null);
    try mouse.onMouse(&app, .{ .code = 0, .x = rect.x + rect.w / 2, .y = rect.y + 4, .release = false });
    try std.testing.expect(!app.normal and app.typing());
    try app.toggleMode();

    try app.paneColumnKey("\x1b");
    try eq(@as(?u32, null), app.home.?.claude);
    try std.testing.expect(!app.normal);
}

test "a key in the in-flight list, its fold of Claudes with no ticket open and the last of them gone, does nothing" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"now":[],"next":[],"goals":[],
        \\"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = undefined, .board = board };
    defer app.pending.deinit(app.gpa);
    app.term_w = 200;
    app.view_w = 60;
    app.view_h = 30;
    app.home = .{ .focus = .plan, .claudes = true, .claudes_others = true };
    try app.homeKey("\r");
    try app.homeKey(" ");
    try app.homeKey("H");
    try std.testing.expect(app.home.?.claudes);
}

test "go on a ticket leaves home open" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.home = .{ .focus = .plan };
    try app.startAnswered("ok");
    try std.testing.expect(app.home != null);
}

test "a Claude whose pane holds an in-flight ticket is not listed under other Claudes" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"now":[{"ticket":5,"repo":"arena","pane":"%7"}],"next":[],"goals":[],
        \\"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var held: Window = .{ .id = 1, .index = 1, .name = @constCast("a"), .claude = .working, .since = 1, .info = @constCast("\t\tbuilding\t\t\t\t\t/h/projects/arena") };
    var free: Window = .{ .id = 2, .index = 2, .name = @constCast("b"), .claude = .waiting, .since = 1, .info = @constCast("\t\tasks\t\t\t\t\t/h/projects/babylon") };
    var wins = [_]*Window{ &held, &free };
    var session: Session = .{ .id = 3, .name = @constCast("babylon") };
    session.wins = .fromOwnedSlice(&wins);
    var sessions = [_]*Session{&session};
    var devnull = try std.Io.Dir.openFileAbsolute(std.testing.io, "/dev/null", .{ .mode = .write_only });
    defer devnull.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = devnull, .board = board, .current = 3 };
    defer app.pending.deinit(app.gpa);
    const pane = try Pane.create(app.gpa, app.io, 7, 20, 5);
    defer pane.destroy(app.gpa);
    var panes = [_]*Pane{pane};
    held.panes = .fromOwnedSlice(&panes);
    held.agent_pane = 7;
    app.sessions = .fromOwnedSlice(&sessions);
    var others: [App.max_others]App.Agent = undefined;
    const found = app.otherClaudes(&others);
    try std.testing.expectEqual(@as(usize, 1), found.len);
    try std.testing.expect(found[0].win == &free);
}

test "a Claude waiting in its pane is a Your move item after babylon's, ⏎ shows its pane, and it goes when the pane stops waiting" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    const gpa = std.testing.allocator;
    var app: App = .{ .gpa = gpa, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(gpa);
    app.board = try tickets.Board.parse(gpa,
        \\{"tickets":[{"id":7,"repo":"arena","title":"a","status":"doing"}],"plan":{},"needs_you":[{"id":"ask:9","kind":"ask","ticket":4,"repo":"tlon","text":"t","actions":[]}]}
    );
    defer app.board.?.deinit();
    var info = "wants to run: ls\t\t\t\tt7-x".*;
    var win: Window = .{ .id = 3, .name = @constCast("w"), .claude = .waiting, .agent_pane = 5, .info = &info };
    var bare: Window = .{ .id = 4, .name = @constCast("v"), .index = 2, .claude = .waiting, .info = @constCast("") };
    const pane = try Pane.create(app.gpa, app.io, 5, 10, 5);
    defer pane.destroy(gpa);
    try win.panes.append(gpa, pane);
    defer win.panes.deinit(gpa);
    var slots = [_]*Window{ &win, &bare };
    var s: Session = .{ .id = 1, .name = @constCast("arena"), .wins = .fromOwnedSlice(&slots) };
    var list = [_]*Session{&s};
    app.sessions = .fromOwnedSlice(&list);
    app.current = 1;

    try plan_ctl.syncWaiting(&app);
    const needs = app.board.?.needsYou();
    try std.testing.expectEqual(@as(usize, 3), needs.len);
    try std.testing.expectEqualStrings("ask:9", needs[0].id);
    try std.testing.expectEqualStrings("waits in its pane: wants to run: ls", needs[1].text);
    try std.testing.expectEqual(@as(?u32, 7), needs[1].ticket);
    try std.testing.expectEqualStrings("arena", needs[1].repo);
    try std.testing.expectEqualStrings("arena:2 waits in its pane", needs[2].text);

    app.home = .{ .focus = .plan };
    try std.testing.expect(try win_feed.act(&app, .{ .line = 0, .ticket = 7, .need = 1 }, "\r"));
    try std.testing.expectEqual(@as(?u32, 5), app.home.?.claude);
    // Making's needs-you list opens it the same way
    app.home = draw_test.inNeeds();
    app.term_w = 120;
    app.view_w = 120;
    app.view_h = 30;
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    app.home.?.plan_pick = sheet.pickRange(.rail).?.first + 1;
    try plan_ctl.planKey(&app, "\r");
    try std.testing.expectEqual(@as(?u32, 5), app.home.?.claude);
    // and so does a click on the row already picked
    app.home = draw_test.inNeeds();
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    app.home.?.plan_pick = sheet.pickRange(.rail).?.first + 1;
    try plan_ctl.planClick(&app, try movePoint(&app, 1));
    try std.testing.expectEqual(@as(?u32, 5), app.home.?.claude);
    var got: [128]u8 = undefined;
    const len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(std.mem.indexOf(u8, got[0..len], "select-pane") == null);

    win.claude = .working;
    try plan_ctl.syncWaiting(&app);
    try std.testing.expectEqual(@as(usize, 2), app.board.?.needsYou().len);
    bare.claude = .done;
    try plan_ctl.syncWaiting(&app);
    try std.testing.expectEqual(@as(usize, 1), app.board.?.needsYou().len);
}

test "a command tmux leaves unanswered for three seconds is said, and an answer unsays it" {
    var devnull = try std.Io.Dir.openFileAbsolute(std.testing.io, "/dev/null", .{ .mode = .write_only });
    defer devnull.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = devnull };
    defer app.pending.deinit(app.gpa);
    app.now = 1000;
    try std.testing.expectEqual(@as(?i64, null), app.tmuxSilent());
    try app.send(.ignore, "refresh-client", .{});
    app.now = 3999;
    try std.testing.expectEqual(@as(?i64, null), app.tmuxSilent());
    app.now = 6500;
    try std.testing.expectEqual(@as(?i64, 5), app.tmuxSilent());
    try app.send(.ignore, "refresh-client", .{});
    try std.testing.expectEqual(@as(?i64, 5), app.tmuxSilent());
    defer app.guard.deinit(app.gpa);
    var begin = "%begin 1 1 1".*;
    var end = "%end 1 1 1".*;
    try @import("tmux_sync.zig").onLine(&app, &begin);
    try @import("tmux_sync.zig").onLine(&app, &end);
    try std.testing.expectEqual(@as(usize, 1), app.pending.items.len);
    try std.testing.expectEqual(@as(?i64, null), app.tmuxSilent());
    app.now = 9400;
    try std.testing.expectEqual(@as(?i64, null), app.tmuxSilent());
    app.now = 9500;
    try std.testing.expectEqual(@as(?i64, 3), app.tmuxSilent());
}

test "a ticket babylon's pause holds has no item for its Claude waiting in its pane" {
    const gpa = std.testing.allocator;
    var app: App = .{ .gpa = gpa, .io = std.testing.io, .tmux_in = undefined };
    app.board = try tickets.Board.parse(gpa,
        \\{"tickets":[{"id":7,"repo":"arena","title":"a","status":"doing"},{"id":8,"repo":"arena","title":"b","status":"doing"}],
        \\"plan":{},"pause":{"on":true,"tickets":[7]},"needs_you":[]}
    );
    defer app.board.?.deinit();
    var held_info = "wants to run: ls\t\t\t\tt7-x".*;
    var free_info = "wants to run: ls\t\t\t\tt8-y".*;
    var held: Window = .{ .id = 3, .name = @constCast("w"), .claude = .waiting, .info = &held_info };
    var free: Window = .{ .id = 4, .name = @constCast("v"), .index = 2, .claude = .waiting, .info = &free_info };
    var slots = [_]*Window{ &held, &free };
    var s: Session = .{ .id = 1, .name = @constCast("arena"), .wins = .fromOwnedSlice(&slots) };
    var list = [_]*Session{&s};
    app.sessions = .fromOwnedSlice(&list);
    try plan_ctl.syncWaiting(&app);
    const needs = app.board.?.needsYou();
    try std.testing.expectEqual(@as(usize, 1), needs.len);
    try std.testing.expectEqual(@as(?u32, 8), needs[0].ticket);
}

test "a stalled ticket is a stuck item in Needs you with ⏎ open pane, and it goes when the ticket is not stalled" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    const gpa = std.testing.allocator;
    var app: App = .{ .gpa = gpa, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(gpa);
    const head =
        \\{"tickets":[],"plan":{"now":[{"ticket":510,"repo":"tlon","title":"Money","state":"building","pane":"%575"
    ;
    const tail =
        \\}],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    ;
    app.board = try tickets.Board.parse(gpa, head ++ ",\"stalled\":\"idle 9m\"" ++ tail);
    defer app.board.?.deinit();
    try plan_ctl.syncWaiting(&app);
    const needs = app.board.?.needsYou();
    try std.testing.expectEqual(@as(usize, 1), needs.len);
    try std.testing.expectEqualStrings("stuck", needs[0].kind);
    try std.testing.expectEqual(@as(?u32, 510), needs[0].ticket);
    try std.testing.expectEqualStrings("stuck: its Claude has stopped", needs[0].text);
    try std.testing.expectEqualStrings("open pane", needs[0].actions[0].label);

    app.board.?.deinit();
    app.board = try tickets.Board.parse(gpa, head ++ tail);
    try plan_ctl.syncWaiting(&app);
    try std.testing.expectEqual(@as(usize, 0), app.board.?.needsYou().len);
}

test "a stalled ticket whose Claude ended its turn with a task still running is not stuck, and is once the task has ended" {
    const gpa = std.testing.allocator;
    var app: App = .{ .gpa = gpa, .io = std.testing.io, .tmux_in = undefined };
    const json =
        \\{"tickets":[],"plan":{"now":[{"ticket":510,"repo":"tlon","title":"Money","state":"building","pane":"%575","stalled":"idle 6m"}],
        \\"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    ;
    app.board = try tickets.Board.parse(gpa, json);
    defer app.board.?.deinit();
    var win: Window = .{ .id = 1, .index = 1, .name = @constCast("w"), .claude = .background };
    var wins = [_]*Window{&win};
    var session: Session = .{ .id = 3, .name = @constCast("tlon") };
    session.wins = .fromOwnedSlice(&wins);
    var sessions = [_]*Session{&session};
    const pane = try Pane.create(gpa, std.testing.io, 575, 20, 5);
    defer pane.destroy(gpa);
    var panes = [_]*Pane{pane};
    win.panes = .fromOwnedSlice(&panes);
    app.sessions = .fromOwnedSlice(&sessions);
    try plan_ctl.syncWaiting(&app);
    try std.testing.expectEqual(@as(usize, 0), app.board.?.needsYou().len);
    app.epoch = win.since + side.run_bound_s;
    try plan_ctl.syncWaiting(&app);
    try std.testing.expectEqual(@as(usize, 1), app.board.?.needsYou().len);
    try std.testing.expectEqualStrings("stuck", app.board.?.needsYou()[0].kind);
    app.epoch = win.since;
    win.claude = .done;
    try plan_ctl.syncWaiting(&app);
    try std.testing.expectEqual(@as(usize, 1), app.board.?.needsYou().len);
}

test "a stalled ticket babylon lists as stopped is one Needs you item, and none while babylon's pause holds it" {
    const gpa = std.testing.allocator;
    var app: App = .{ .gpa = gpa, .io = undefined, .tmux_in = undefined };
    const head =
        \\{"tickets":[{"id":1336,"repo":"arena","title":"a","status":"doing"}],
        \\"needs_you":[{"id":"stopped:1336","kind":"stopped","ticket":1336,"repo":"arena","text":"#1336 arena  stopped 13m in %2719: saved","actions":[]}],
        \\"plan":{"now":[{"ticket":1336,"repo":"arena","title":"a","state":"building","pane":"%2719","stalled":"idle 13m"}],
        \\"next":[],"goals":[],"landed_today":{"count":0,"newest":[]}}
    ;
    app.board = try tickets.Board.parse(gpa, head ++ "}");
    try plan_ctl.syncWaiting(&app);
    try std.testing.expectEqual(@as(usize, 1), app.board.?.needsYou().len);
    try std.testing.expectEqualStrings("stopped", app.board.?.needsYou()[0].kind);
    app.board.?.deinit();
    app.board = try tickets.Board.parse(gpa, head ++ ",\"pause\":{\"on\":true,\"tickets\":[1336]}}");
    defer app.board.?.deinit();
    try plan_ctl.syncWaiting(&app);
    try std.testing.expectEqual(@as(usize, 0), app.board.?.needsYou().len);
}

test "a sent-back ticket with an idle Claude is in Needs you, unless it waits on another ticket or is paused" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    const gpa = std.testing.allocator;
    var app: App = .{ .gpa = gpa, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(gpa);
    const pane = try Pane.create(app.gpa, app.io, 12, 80, 24);
    defer pane.destroy(gpa);
    var win: Window = .{ .id = 2, .name = @constCast("i"), .claude = .none };
    defer win.panes.deinit(gpa);
    try win.panes.append(gpa, pane);
    var slots = [_]*Window{&win};
    var s: Session = .{ .id = 1, .name = @constCast("s"), .wins = .fromOwnedSlice(&slots) };
    var list = [_]*Session{&s};
    app.sessions = .fromOwnedSlice(&list);
    const head =
        \\{"tickets":[{"id":1356,"repo":"arena","title":"b","status":"doing","stage":"failed","stage_note":"the gate is red (exit 1)"
    ;
    const mid =
        \\}],"plan":{"now":[{"ticket":1356,"repo":"arena","title":"b","state":"building","stage":"failed","pane":"%12"
    ;
    const tail =
        \\}],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]}}}
    ;
    const plain = head ++ mid ++ tail;
    const waiting = head ++ mid ++ ",\"waiting_on\":{\"ticket\":1370}" ++ tail;
    const blocked = head ++ ",\"blocked_by\":[1370]" ++ mid ++ tail;
    const paused = plain[0 .. plain.len - 1] ++ ",\"pause\":{\"on\":true,\"tickets\":[1356]}}";
    inline for (.{ waiting, blocked, paused }) |json| {
        app.board = try tickets.Board.parse(gpa, json);
        try plan_ctl.syncWaiting(&app);
        try std.testing.expectEqual(@as(usize, 0), app.board.?.needsYou().len);
        app.board.?.deinit();
    }
    app.board = try tickets.Board.parse(gpa, plain);
    defer app.board.?.deinit();
    try plan_ctl.syncWaiting(&app);
    const needs = app.board.?.needsYou();
    try std.testing.expectEqual(@as(usize, 1), needs.len);
    try std.testing.expectEqualStrings("sent back: its Claude is idle", needs[0].text);
}

test "a send-back its Claude has not read shows nothing for a minute, then never woke; one it read and left says stopped" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    const gpa = std.testing.allocator;
    var app: App = .{ .gpa = gpa, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(gpa);
    const pane = try Pane.create(app.gpa, app.io, 12, 80, 24);
    defer pane.destroy(gpa);
    var win: Window = .{ .id = 2, .name = @constCast("i"), .claude = .none };
    defer win.panes.deinit(gpa);
    try win.panes.append(gpa, pane);
    var slots = [_]*Window{&win};
    var s: Session = .{ .id = 1, .name = @constCast("s"), .wins = .fromOwnedSlice(&slots) };
    var list = [_]*Session{&s};
    app.sessions = .fromOwnedSlice(&list);
    const unread =
        \\{"tickets":[{"id":1356,"repo":"arena","title":"b","status":"doing","stage":"failed","stage_note":"the gate is red (exit 1)","back_unread":true,"back_unread_since":"2026-12-05T10:00:00.250000Z"}],"plan":{"now":[{"ticket":1356,"repo":"arena","title":"b","state":"building","stage":"failed","pane":"%12"}],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]}}}
    ;
    const read =
        \\{"tickets":[{"id":1356,"repo":"arena","title":"b","status":"doing","stage":"failed","stage_note":"the gate is red (exit 1)","back_unread":false,"back_unread_since":null}],"plan":{"now":[{"ticket":1356,"repo":"arena","title":"b","state":"building","stage":"failed","pane":"%12"}],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]}}}
    ;
    const since = tickets.epochOf("2026-12-05T10:00:00Z").?;
    const cases = [_]struct { json: []const u8, after: i64, said: ?[]const u8 }{
        .{ .json = unread, .after = 10, .said = null },
        .{ .json = unread, .after = 59, .said = null },
        .{ .json = unread, .after = 120, .said = "sent back: its Claude never woke" },
        .{ .json = read, .after = 10, .said = "sent back: read, its Claude stopped" },
    };
    for (cases) |case| {
        app.epoch = since + case.after;
        app.board = try tickets.Board.parse(gpa, case.json);
        defer app.board.?.deinit();
        try plan_ctl.syncWaiting(&app);
        const needs = app.board.?.needsYou();
        if (case.said) |words| {
            try std.testing.expectEqual(@as(usize, 1), needs.len);
            try std.testing.expectEqualStrings(words, needs[0].text);
        } else try std.testing.expectEqual(@as(usize, 0), needs.len);
    }
}

test "a picked project narrows new tickets to its home repo" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try movesApp(&app, sent, .making);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    app.board.?.deinit();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"projects":[{"name":"Tlon","repos":["tlon"]},{"name":"Ficciones","home":"/home/a/menard","repos":["arena","menard"]},{"name":"Pair","repos":["x","y"]},{"name":"Empty","repos":[]}]}
    );
    const eq = std.testing.expectEqual;
    var got: [4096]u8 = undefined;
    try eq(@as(?[]const u8, null), plan_ctl.planRepo(&app));
    try eq(@as(usize, 3), plan_ctl.scopeCount(&app));
    app.home.?.plan_repo = 1;
    try std.testing.expectEqualStrings("tlon", plan_ctl.planRepo(&app).?);
    try plan_ctl.newTicket(&app);
    try expectSent(sent, &got, "babylon new --repo tlon ||");
    app.home.?.plan_repo = 2;
    try std.testing.expectEqualStrings("menard", plan_ctl.planRepo(&app).?);
    try eq(@as(usize, 2), plan_ctl.planScope(&app).len);
    try plan_ctl.newTicket(&app);
    try expectSent(sent, &got, "babylon new --repo menard ||");
    app.home.?.plan_repo = 3;
    try std.testing.expectEqualStrings("x", plan_ctl.planRepo(&app).?);
}

test "a pick that is no longer in the picker goes back to all, one that moved is followed, and a board with no projects keeps a project's" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    defer app.deinit();
    try plan_ctl.setBoard(&app,
        \\{"tickets":[],"projects":[{"name":"Tlon","repos":["tlon"]},{"name":"Ficciones","repos":["arena"]}]}
    );
    app.home = .{ .focus = .plan, .plan_repo = 2 };
    try plan_ctl.setBoard(&app,
        \\{"tickets":[],"projects":[{"name":"Shop","repos":["shop"]},{"name":"Tlon","repos":["tlon"]},{"name":"Ficciones","repos":["arena"]}]}
    );
    try std.testing.expectEqual(@as(usize, 3), app.home.?.plan_repo);
    try plan_ctl.setBoard(&app,
        \\{"tickets":[],"projects":[{"name":"Shop","repos":["shop"]}]}
    );
    try std.testing.expectEqual(@as(usize, 0), app.home.?.plan_repo);
    app.home.?.plan_repo = 1;
    try plan_ctl.setBoard(&app,
        \\{"tickets":[{"id":1,"title":"x","repo":"shop","status":"todo","priority":"med","blocked_by":[]}]}
    );
    try std.testing.expectEqual(@as(usize, 1), app.home.?.plan_repo);
    try std.testing.expect(app.board_kept);
    try std.testing.expectEqual(@as(usize, 1), app.board.?.projects().len);
    try plan_ctl.setBoard(&app,
        \\{"tickets":[],"projects":[{"name":"Tlon","repos":["tlon"]},{"name":"Shop","repos":["shop"]}]}
    );
    try std.testing.expectEqual(@as(usize, 2), app.home.?.plan_repo);
    try std.testing.expect(app.board_error == null and !app.board_kept);
}

test "a click on the scope chip opens its dropdown, a click on a row narrows to it, and one outside shuts it" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.term_w = 140;
    app.view_w = 140;
    app.view_h = 38;
    app.side_folded = true;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"projects":[{"name":"Ficciones","repos":["arena"]},{"name":"asterion","repos":["asterion"]}],
        \\"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer app.board.?.deinit();
    app.home = .{ .alone = false, .focus = .plan };
    const view = &app.home.?;
    const chip = win_scope.chipAt(&app);
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 0, .x = chip.x + 1, .y = 0, .release = false }));
    try std.testing.expect(view.scope_open);
    const box = win_scope.rect(&app).?;
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 0, .x = box.x + 4, .y = box.y + 3, .release = false }));
    try std.testing.expect(!view.scope_open);
    try std.testing.expectEqualStrings("asterion", plan_ctl.scopeLabel(&app, view.plan_repo));
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 0, .x = chip.x + 1, .y = 0, .release = false }));
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 0, .x = box.x + box.w + 2, .y = 20, .release = false }));
    try std.testing.expect(!view.scope_open);
    try std.testing.expectEqual(@as(usize, 2), view.plan_repo);
}

test "a board that fails to read keeps the pick for the next one that does" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    defer app.deinit();
    const good =
        \\{"tickets":[],"projects":[{"name":"Ficciones","repos":["arena"]},{"name":"asterion","repos":["asterion"]}]}
    ;
    try plan_ctl.setBoard(&app, good);
    app.home = .{ .focus = .plan, .plan_repo = 2 };
    try plan_ctl.setBoard(&app, "{\"tickets\":[");
    try std.testing.expectEqual(@as(usize, 2), app.home.?.plan_repo);
    try plan_ctl.setBoard(&app, null);
    try std.testing.expect(app.board == null);
    try plan_ctl.setBoard(&app, good);
    try std.testing.expectEqual(@as(usize, 2), app.home.?.plan_repo);
    try std.testing.expectEqualStrings("asterion", plan_ctl.scopeLabel(&app, app.home.?.plan_repo));
}

test "arena planning [N] opens Want, with the pick on N when given, gone into the thing that holds it" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    app.term_w = 300;
    app.view_w = 200;
    app.view_h = 40;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":5,"repo":"tlon","title":"Lights","status":"todo","priority":"med","blocked_by":[]}],
        \\"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},
        \\"not_planned":{"count":1,"follow_ups":0,"by_repo":{"tlon":1}}}}
    );
    defer app.board.?.deinit();
    app.home = .{ .focus = .plan };
    var sheet: sheets.Sheet = undefined;
    try std.testing.expectEqual(tabs.Tab.making, app.home.?.tab);
    try plan_ctl.showPlanning(&app, null);
    try std.testing.expectEqual(tabs.Tab.want, app.home.?.tab);
    plan_ctl.showTab(&app, .making);
    try plan_ctl.showPlanning(&app, 5);
    try std.testing.expectEqual(tabs.Tab.want, app.home.?.tab);
    try std.testing.expect(app.home.?.deep);
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try std.testing.expectEqual(@as(u32, 5), sheet.picked(app.home.?.plan_pick).?.ticket.?);
}

test "arena planning <id> finds an idea, which Want holds inside its ideas line" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    defer app.pending.deinit(std.testing.allocator);
    app.term_w = 300;
    app.view_w = 200;
    app.view_h = 40;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},
        \\"ideas":[{"epic":30,"title":"An idea","state":"planning"}],
        \\"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer app.board.?.deinit();
    app.home = .{ .focus = .plan };
    var sheet: sheets.Sheet = undefined;
    try plan_ctl.showPlanning(&app, 30);
    try std.testing.expectEqual(tabs.Tab.want, app.home.?.tab);
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try std.testing.expectEqual(@as(u32, 30), sheet.picked(app.home.?.plan_pick).?.ticket.?);
}

test "every box opened from Plan is the one column left of the orchestrator, and a ticket's gate takes its place" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.term_w = 140;
    app.view_w = 56;
    app.view_h = 30;
    app.home = .{ .detail = 7 };
    const card = modal_ctl.modalRect(&app).?;
    try std.testing.expect(card.x + card.w <= app.term_w - app.view_w);
    try std.testing.expectEqual(card, app.wordsRect());
    const words = app.wordsRect();
    try std.testing.expect(words.x + words.w <= app.term_w - app.view_w);
    app.home.?.gate = true;
    try std.testing.expectEqual(card, modal_ctl.modalRect(&app).?);
    app.home = .{ .goal_open = true };
    try std.testing.expect(plan_ctl.goalRect(&app).?.x + plan_ctl.goalRect(&app).?.w <= app.term_w - app.view_w);
    try std.testing.expectEqual(card.x, plan_ctl.goalRect(&app).?.x);
}

test "with the drawer and a card open, Plan keeps the width it has and the card is drawn over it" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.term_w = 220;
    app.view_w = 60;
    app.view_h = 30;
    app.home = .{ .detail = 7 };
    app.side_folded = false;
    const card = app.columnRect().?;
    try std.testing.expectEqual(app.term_w - app.view_w, app.boardW());
    try std.testing.expect(card.x + card.w <= app.boardW());
    app.home = .{};
    try std.testing.expectEqual(app.term_w - app.view_w, app.boardW());
    app.side_folded = true;
    try std.testing.expectEqual(app.term_w, app.boardW());
}

const plan_tail =
    \\"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
;

test "a digest in Your move opens in the middle column with its doc, scrolls, and ⏎ there marks it seen and leaves" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    try std.Io.Dir.cwd().writeFile(std.testing.io, .{ .sub_path = "arena-test-digest.md", .data = "# the day's digest\n49 landed\nnothing waits\n" });
    defer std.Io.Dir.cwd().deleteFile(std.testing.io, "arena-test-digest.md") catch {};
    var app = try tryApp(sent, "{\"tickets\":[],\"needs_you\":[{\"id\":\"digest:1\",\"kind\":\"digest\",\"ticket\":null,\"repo\":\"\",\"text\":\"digest 2026-11-26: 49 landed\"," ++
        "\"doc\":\"arena-test-digest.md\",\"actions\":[{\"label\":\"seen\",\"key\":\"⏎\",\"argv\":[\"babylon\",\"digest\",\"ok\"]}]}]," ++ plan_tail);
    defer app.pending.deinit(std.testing.allocator);
    defer app.detail_asked.deinit(std.testing.allocator);
    defer app.detail.deinit(std.testing.allocator);
    defer app.grab.deinit(std.testing.allocator);
    defer app.out.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    app.roles = @import("parts.zig").roles();
    app.home = draw_test.inNeeds();
    const view = &app.home.?;
    var sheet: sheets.Sheet = undefined;

    try plan_ctl.planKey(&app, " ");
    try std.testing.expect(view.item_open);
    try std.testing.expectEqual(@as(?u32, null), view.detail);
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try std.testing.expect(win_move.isOpen(&app, sheet.rows[sheet.span(.rail).start]));

    var shot: Writer.Allocating = .init(std.testing.allocator);
    defer shot.deinit();
    try draw.frame(&app, &shot.writer, .all);
    try std.testing.expect(std.mem.indexOf(u8, shot.written(), "the day's digest") != null);
    try std.testing.expect(std.mem.indexOf(u8, shot.written(), "49 landed") != null);

    var buttons: [16]App.ModalButton = undefined;
    const shown = app.itemButtons(&buttons);
    try std.testing.expectEqual(@as(usize, 2), shown.len);
    try std.testing.expectEqualStrings("seen", shown[0].label);
    try std.testing.expectEqualStrings("close", shown[1].label);

    try app.homeKey("j");
    try std.testing.expectEqual(@as(usize, 1), view.detail_scroll);

    try app.homeKey("\r");
    try std.testing.expect(!view.item_open);
    var got: [2048]u8 = undefined;
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "'babylon' 'digest' 'ok'") != null);
}

test "a push item in Your move opens in the middle column asking for its repo's unpushed commits, and ⏎ there runs babylon push" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent, "{\"tickets\":[],\"needs_you\":[{\"id\":\"push:arena:abc:0\",\"kind\":\"push\",\"ticket\":null,\"repo\":\"arena\",\"text\":\"▲ arena: 2 unpushed\"," ++
        "\"actions\":[{\"key\":\"⏎\",\"label\":\"push\",\"argv\":[\"babylon\",\"push\",\"arena\"]},{\"key\":\"l\",\"label\":\"look\",\"argv\":[\"true\"]}]}]," ++ plan_tail);
    defer app.pending.deinit(std.testing.allocator);
    defer app.detail_asked.deinit(std.testing.allocator);
    defer app.detail.deinit(std.testing.allocator);
    defer app.grab.deinit(std.testing.allocator);
    defer app.out.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    app.roles = @import("parts.zig").roles();
    app.home = draw_test.inNeeds();
    app.projects_dir = "/srv/code";
    const view = &app.home.?;
    var got: [4096]u8 = undefined;

    try plan_ctl.planKey(&app, " ");
    try std.testing.expect(view.item_open);
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "/srv/code/arena\\\" log --oneline origin/main..main") != null);

    try app.detail.appendSlice(std.testing.allocator, "a1b2c3d one commit\ne4f5a6b another commit\n");
    var shot: Writer.Allocating = .init(std.testing.allocator);
    defer shot.deinit();
    try draw.frame(&app, &shot.writer, .all);
    try std.testing.expect(std.mem.indexOf(u8, shot.written(), "a1b2c3d one commit") != null);
    try std.testing.expect(std.mem.indexOf(u8, shot.written(), "another commit") != null);

    try app.homeKey("\r");
    try std.testing.expect(!view.item_open);
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "'babylon' 'push' 'arena'") != null);
}

test "restart-pending and a repo's unpushed are chips on the head, not Your move; u opens the repos view, P pushes the picked repo and A asks first" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent, "{\"tickets\":[{\"id\":90,\"repo\":\"zeta\",\"title\":\"Third\",\"status\":\"doing\",\"checks\":[]},{\"id\":91,\"repo\":\"arena\",\"title\":\"First\",\"status\":\"done\",\"checks\":[]},{\"id\":92,\"repo\":\"tlon\",\"title\":\"Second\",\"status\":\"done\",\"checks\":[]}],\"release\":{\"name\":\"r1\"},\"needs_you\":[" ++
        "{\"id\":\"restart-pending\",\"kind\":\"human\",\"ticket\":null,\"repo\":\"babylon\",\"status\":true,\"text\":\"↻ restart pending: holding new gates until #12, #13 finish\",\"actions\":[]}," ++
        "{\"id\":\"push:arena:abc:0\",\"kind\":\"push\",\"ticket\":null,\"repo\":\"arena\",\"status\":true,\"text\":\"▲ arena: 2 unpushed\",\"actions\":[]}," ++
        "{\"id\":\"push:tlon:def:0\",\"kind\":\"push\",\"ticket\":null,\"repo\":\"tlon\",\"status\":true,\"text\":\"▲ tlon: 1 unpushed\",\"actions\":[]}," ++
        "{\"id\":\"push:ficciones:ghi:2\",\"kind\":\"push\",\"ticket\":null,\"repo\":\"ficciones\",\"text\":\"▲ ficciones: 1 unpushed, origin moved, 2 behind · rebase\",\"actions\":[]}]," ++ plan_tail);
    defer app.pending.deinit(std.testing.allocator);
    defer app.detail_asked.deinit(std.testing.allocator);
    defer app.repos_asked.deinit(std.testing.allocator);
    defer app.detail.deinit(std.testing.allocator);
    defer app.grab.deinit(std.testing.allocator);
    defer app.out.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    defer {
        for (app.repos_pushing.items) |id| std.testing.allocator.free(id);
        app.repos_pushing.deinit(std.testing.allocator);
    }
    app.roles = @import("parts.zig").roles();
    app.home = draw_test.inNeeds();
    app.projects_dir = "/srv/code";
    const view = &app.home.?;
    var got: [16384]u8 = undefined;
    const has = std.mem.indexOf;

    try std.testing.expectEqual(@as(usize, 1), app.board.?.needsYou().len);
    var shot: Writer.Allocating = .init(std.testing.allocator);
    defer shot.deinit();
    try draw.frame(&app, &shot.writer, .all);
    try std.testing.expect(has(u8, shot.written(), "↻ restarting after #12, #13") != null);
    try std.testing.expect(has(u8, shot.written(), "↑ 3 unpushed") != null);
    try std.testing.expect(has(u8, shot.written(), "dirty") == null);
    try std.testing.expect(has(u8, shot.written(), "arena: 2 unpushed") == null);
    defer for (app.repo_git[0..app.repo_git_n]) |g| std.testing.allocator.free(g.text);
    try giveGit(&app, "arena", arena_git);
    try giveGit(&app, "tlon", "--wt\n/p/tlon\n# branch.head main\n# branch.ab +1 -3\n--stash\n2\n--today\n1000\n--unpushed\n--log\n");
    shot.clearRetainingCapacity();
    try draw.frame(&app, &shot.writer, .all);

    try std.testing.expect(has(u8, shot.written(), "↑ 3 unpushed · ● dirty") != null);

    var x: u16 = 0;
    while (x < 200 and draw_plan.planHeadHit(&app, x) != .unpushed) x += 1;
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 0, .x = x, .y = 0, .release = false }));
    try std.testing.expect(view.repos);
    try std.testing.expect(has(u8, try sentText(sent, &got), "git worktree list --porcelain") != null);
    try std.testing.expect(has(u8, try sentText(sent, &got), "git log -n 200") != null);
    shot.clearRetainingCapacity();
    try draw.frame(&app, &shot.writer, .all);

    for ([_][]const u8{ "arena", "tlon", "↑2", "↓3", "⎇1", "≡2", "a1b2c3d", "one commit", "another ", "── today ──", "── earlier ──", "src/x.zig", "worktrees", "#42" }) |want| {
        try std.testing.expect(has(u8, shot.written(), want) != null);
    }

    const list_at = win_repos.listAt(&app).?;
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 0, .x = @intCast(list_at.x), .y = @intCast(list_at.y + 2), .release = false }));
    try std.testing.expectEqual(@as(usize, 2), view.repos_pick);
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 0, .x = @intCast(list_at.x), .y = @intCast(list_at.y), .release = false }));
    try std.testing.expectEqual(@as(usize, 0), view.repos_pick);

    const commits = win_repos.boxAt(&app, 2).?;
    try std.testing.expect(!view.repos_in);
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 0, .x = @intCast(commits.x + 4), .y = @intCast(commits.y), .release = false }));
    try std.testing.expect(view.repos_in and view.repos_section == 2);
    try std.testing.expect(!view.repos_diff);
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 0, .x = @intCast(commits.x + 4), .y = @intCast(commits.y + 2), .release = false }));
    try std.testing.expect(view.repos_diff);
    try std.testing.expect(has(u8, try sentText(sent, &got), "show --stat --patch a1b2c3d") != null);
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 0, .x = @intCast(win_repos.footColumn(&app, "\x1b").?), .y = @intCast(app.columnRect().?.y + app.columnRect().?.h - 1), .release = false }));
    try std.testing.expect(!view.repos_diff);
    try std.testing.expect(view.repos_in);
    view.repos_in = false;
    app.status_out_n = 0;
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 0, .x = @intCast(win_repos.footColumn(&app, "f").?), .y = @intCast(app.columnRect().?.y + app.columnRect().?.h - 1), .release = false }));
    try std.testing.expect(has(u8, try sentText(sent, &got), "git fetch -q origin \\$b") != null);
    try std.testing.expect(has(u8, try sentText(sent, &got), "deep=1;") != null);
    try std.testing.expect(has(u8, try sentText(sent, &got), "deep=0;") != null);
    defer {
        for (app.commit_files.items) |c| if (c.text) |text| std.testing.allocator.free(text);
        app.commit_files.deinit(std.testing.allocator);
    }

    app.dirty = false;
    const over: keys.Mouse = .{ .code = 35, .x = @intCast(list_at.x), .y = @intCast(list_at.y + 1), .release = false };
    try mouse.onMouse(&app, over);
    try std.testing.expect(app.dirty);
    shot.clearRetainingCapacity();
    try draw.frame(&app, &shot.writer, .all);
    const lit = try std.testing.allocator.dupe(u8, shot.written());
    defer std.testing.allocator.free(lit);
    app.dirty = false;
    try mouse.onMouse(&app, over);
    try std.testing.expect(!app.dirty);
    try mouse.onMouse(&app, .{ .code = 35, .x = 0, .y = 0, .release = false });
    try std.testing.expect(app.dirty);
    shot.clearRetainingCapacity();
    try draw.frame(&app, &shot.writer, .all);
    try std.testing.expect(!std.mem.eql(u8, lit, shot.written()));

    const cell_y: u16 = @intCast(commits.y + 4);
    try mouse.onMouse(&app, .{ .code = 0, .x = @intCast(commits.x + 6), .y = @intCast(commits.y), .release = false });
    try mouse.onMouse(&app, .{ .code = 0, .x = @intCast(commits.x + 6), .y = cell_y, .release = false });
    try std.testing.expectEqual(@as(usize, 1), view.repos_commit);
    try std.testing.expect(!view.repos_diff);
    try mouse.onMouse(&app, .{ .code = 0, .x = @intCast(commits.x + 6), .y = cell_y, .release = false });
    try std.testing.expect(view.repos_diff);
    try std.testing.expect(has(u8, try sentText(sent, &got), "show --stat --patch e4f5a6b") != null);
    try app.homeKey("\x1b");
    view.repos_in = false;
    view.repos_commit = 0;

    try win_repos.askFiles(&app, 0, 0);
    try std.testing.expect(has(u8, try sentText(sent, &got), "show --stat --format= a1b2c3d") != null);
    try std.testing.expect(win_repos.filesOf(&app, 0, 0) == null);
    var path_buf: [256]u8 = undefined;
    try std.Io.Dir.cwd().createDirPath(std.testing.io, app.board_dir.?);
    defer std.Io.Dir.cwd().deleteTree(std.testing.io, app.board_dir.?) catch {};
    const files = try std.fmt.bufPrint(&path_buf, "{s}/files-arena-a1b2c3d", .{app.board_dir.?});
    try std.Io.Dir.cwd().writeFile(std.testing.io, .{ .sub_path = files, .data = " src/x.zig | 2 +-\n 1 file changed, 1 insertion(+), 1 deletion(-)\n" });
    win_repos.polled(&app);
    try std.testing.expect(has(u8, win_repos.filesOf(&app, 0, 0).?, "src/x.zig") != null);

    var waiting: CommitFiles = .{ .repo = undefined, .repo_len = 5, .sha = undefined, .sha_len = 7 };
    @memcpy(waiting.repo[0..5], "arena");
    @memcpy(waiting.sha[0..7], "0ddba11");
    try app.commit_files.insert(std.testing.allocator, 0, waiting);
    while (app.commit_files.items.len < 32) {
        waiting.sha[6] +%= 1;
        try app.commit_files.append(std.testing.allocator, waiting);
    }
    var late_buf: [256]u8 = undefined;
    const late = try std.fmt.bufPrint(&late_buf, "{s}/files-arena-0ddba11", .{app.board_dir.?});
    try std.Io.Dir.cwd().writeFile(std.testing.io, .{ .sub_path = late, .data = "late" });
    try win_repos.askFiles(&app, 0, 1);
    try std.testing.expectEqual(@as(usize, 32), app.commit_files.items.len);
    try std.testing.expectError(error.FileNotFound, std.Io.Dir.cwd().access(std.testing.io, late, .{}));
    view.repos_section = 0;

    try app.homeKey("\t");
    try std.testing.expect(view.repos_in);
    try app.homeKey("\t");
    try app.homeKey("\t");
    try std.testing.expectEqual(@as(u8, 2), view.repos_section);
    try app.homeKey("\t");
    try std.testing.expectEqual(@as(u8, 0), view.repos_section);
    try app.homeKey("\t");
    try std.testing.expectEqual(@as(u8, 1), view.repos_section);
    try app.homeKey("\r");
    try std.testing.expectEqual(@as(?u32, 42), view.detail);
    try std.testing.expect(view.repos);
    const card = modal_ctl.modalRect(&app).?;
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 0, .x = card.x + card.w - 3, .y = card.y, .release = false }));
    try std.testing.expectEqual(@as(?u32, null), view.detail);
    try std.testing.expect(view.repos);
    try app.homeKey("\r");
    try std.testing.expectEqual(@as(?u32, 42), view.detail);
    try app.homeKey("\x1b");
    try std.testing.expectEqual(@as(?u32, null), view.detail);
    try std.testing.expect(view.repos and view.repos_in);
    try std.testing.expectEqual(@as(u8, 1), view.repos_section);
    try std.testing.expectEqual(@as(usize, 0), view.repos_pick);
    try app.homeKey("h");
    try app.homeKey("j");
    try app.homeKey("P");
    const after_p = try sentText(sent, &got);
    try std.testing.expect(has(u8, after_p, "'babylon' 'push' 'tlon'") != null);
    try std.testing.expect(has(u8, after_p, "'babylon' 'push' 'arena'") == null);

    try app.homeKey("A");
    try std.testing.expect(view.repos_confirm);
    try app.homeKey("y");
    try std.testing.expect(has(u8, try sentText(sent, &got), "'babylon' 'push' 'arena'") != null);

    try app.homeKey("\x1b");
    try std.testing.expect(!view.repos);
}

const arena_git = "--wt\n/p/arena\n# branch.head main\n# branch.ab +2 -0\n1 .M N... 100644 100644 100644 a b src/x.zig\n--ahead\n0\n" ++
    "--wt\n/p/arena/.worktrees/t42-x\n# branch.head t42-x\n--ahead\n1\n--stash\n0\n--today\n1000\n--unpushed\na1b2c3d\n" ++
    "--log\na1b2c3d 2000 one commit ‖ Ticket: #7\ne4f5a6b 500 another #9 commit ‖ \n";

fn giveGit(app: *App, name: []const u8, text: []const u8) !void {
    const g = &app.repo_git[app.repo_git_n];
    @memcpy(g.name[0..name.len], name);
    g.len = @intCast(name.len);
    g.text = try std.testing.allocator.dupe(u8, text);
    g.bad = false;
    g.stray = @import("win_repos.zig").strayOf(text);
    app.repo_git_n += 1;
}

test "a push that answers ok has its repo counted again, and the row reads what git says" {
    const dir = "arena-test-recount-1287";
    const cwd = std.Io.Dir.cwd();
    try cwd.createDirPath(std.testing.io, dir);
    defer cwd.deleteTree(std.testing.io, dir) catch {};
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent, "{\"tickets\":[],\"needs_you\":[" ++
        "{\"id\":\"push:arena:abc:0\",\"kind\":\"push\",\"ticket\":null,\"repo\":\"arena\",\"status\":true,\"text\":\"▲ arena: 7 unpushed\",\"actions\":[]}]," ++ plan_tail);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    defer {
        for (app.repos_pushing.items) |id| std.testing.allocator.free(id);
        app.repos_pushing.deinit(std.testing.allocator);
    }
    app.board_dir = dir;
    app.projects_dir = "/srv/code";
    app.repos_next = std.math.maxInt(i64);
    app.home.?.repos = true;
    defer for (app.repo_git[0..app.repo_git_n]) |g| std.testing.allocator.free(g.text);
    try giveGit(&app, "arena", "--wt\n/p/arena\n# branch.head main\n# branch.ab +7 -0\n");
    try app.repos_pushing.append(std.testing.allocator, try std.testing.allocator.dupe(u8, "repos:arena:7"));
    try cwd.writeFile(std.testing.io, .{ .sub_path = dir ++ "/refused-repos:arena:7", .data = "ok\n" });

    win_repos.polled(&app);
    var got: [4096]u8 = undefined;
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "git worktree list --porcelain") != null);
    try cwd.writeFile(std.testing.io, .{ .sub_path = dir ++ "/repos-arena.status", .data = "--wt\n/p/arena\n# branch.head main\n# branch.ab +0 -0\n" });
    win_repos.polled(&app);
    var rows: [max_repos]tickets.RepoState = undefined;
    try std.testing.expectEqual(@as(u32, 0), win_repos.list(&app, &rows)[0].ahead);
}

test "one status ask per repo is out at a time, and an answer that cannot be read is dropped and shown as ●?" {
    const dir = "arena-test-status-asks";
    const cwd = std.Io.Dir.cwd();
    try cwd.createDirPath(std.testing.io, dir);
    defer cwd.deleteTree(std.testing.io, dir) catch {};
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent, "{\"tickets\":[],\"needs_you\":[" ++
        "{\"id\":\"push:arena:abc:0\",\"kind\":\"push\",\"ticket\":null,\"repo\":\"arena\",\"status\":true,\"text\":\"▲ arena: 7 unpushed\",\"actions\":[]}]," ++ plan_tail);
    defer app.pending.deinit(std.testing.allocator);
    defer app.detail.deinit(std.testing.allocator);
    defer app.grab.deinit(std.testing.allocator);
    defer app.out.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    defer for (app.repo_git[0..app.repo_git_n]) |g| std.testing.allocator.free(g.text);
    app.roles = @import("parts.zig").roles();
    app.home = draw_test.inNeeds();
    app.board_dir = dir;
    app.projects_dir = "/srv/code";
    app.repos_next = std.math.maxInt(i64);

    try win_repos.open(&app);
    try win_repos.open(&app);
    var got: [8192]u8 = undefined;
    const asked = try sentText(sent, &got);
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, asked, "git worktree list --porcelain"));

    const big = try std.testing.allocator.alloc(u8, (1 << 20) + 1);
    defer std.testing.allocator.free(big);
    @memset(big, 'x');
    try cwd.writeFile(std.testing.io, .{ .sub_path = dir ++ "/repos-arena.status", .data = big });
    win_repos.polled(&app);
    try std.testing.expectError(error.FileNotFound, cwd.access(std.testing.io, dir ++ "/repos-arena.status", .{}));
    var shot: Writer.Allocating = .init(std.testing.allocator);
    defer shot.deinit();
    try draw.frame(&app, &shot.writer, .all);
    try std.testing.expect(std.mem.indexOf(u8, shot.written(), "●?") != null);

    try win_repos.open(&app);
    try std.testing.expectEqual(@as(usize, 2), std.mem.count(u8, try sentText(sent, &got), "git worktree list --porcelain"));
}

test "< on a done card's modal asks before reopening, n keeps it done and y reopens; reopen is the last button" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    app.term_w = 140;
    app.view_w = 140;
    app.view_h = 30;
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":7,"repo":"arena","title":"Lights","status":"done","checks":[]}]}
    );
    defer app.board.?.deinit();
    const eq = std.testing.expectEqual;
    app.home = .{ .detail = 7 };

    var buttons: [16]App.ModalButton = undefined;
    const shown = modal_ctl.modalButtons(&app, &buttons);
    try eq(App.ModalAction{ .card = .reopen }, shown[shown.len - 1].action);
    try std.testing.expect(!std.meta.eql(shown[0].action, App.ModalAction{ .card = .reopen }));

    try modal_ctl.modalKey(&app, "r");
    try std.testing.expect(app.home.?.reopening);
    var got: [512]u8 = undefined;
    try eq(@as(usize, 0), try sent.readPositionalAll(std.testing.io, &got, 0));

    try modal_ctl.modalKey(&app, "n");
    try std.testing.expect(!app.home.?.reopening);
    try std.testing.expect(app.home.?.detail != null);
    try eq(@as(usize, 0), try sent.readPositionalAll(std.testing.io, &got, 0));

    try modal_ctl.modalKey(&app, "r");
    try modal_ctl.modalKey(&app, "y");
    try expectSent(sent, &got, "babylon update 7 --status todo");
}

test "y on a to-try card's last open check closes the card and Your move's pick stays on the item that takes its place, unopened" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    app.term_w = 140;
    app.view_w = 140;
    app.view_h = 30;
    const with_try =
        \\{"tickets":[{"id":7,"repo":"arena","title":"Lights","status":"try","stage":"landed",
        \\"checks":[{"n":1,"text":"it is told","result":"ok"},{"n":2,"text":"it has buttons","result":null}]}],
        \\"needs_you":[
        \\{"id":"try:7","kind":"try","ticket":7,"repo":"arena","text":"try it","actions":[]},
        \\{"id":"push:ficciones","kind":"push","ticket":null,"repo":"ficciones","text":"ficciones: 2 unpushed","actions":[]}]}
    ;
    app.board = try tickets.Board.parse(std.testing.allocator, with_try);
    defer app.board.?.deinit();
    const eq = std.testing.expectEqual;
    app.home = .{ .detail = 7, .check_pick = 2, .pick = 0 };
    app.top_tab = .move;

    try modal_ctl.modalKey(&app, "y");
    try eq(@as(?u32, null), app.home.?.detail);
    try std.testing.expect(!app.home.?.item_open);
    try eq(@as(usize, 0), app.home.?.pick);

    try plan_ctl.setBoard(&app,
        \\{"tickets":[{"id":7,"repo":"arena","title":"Lights","status":"done","checks":[]}],
        \\"needs_you":[
        \\{"id":"push:ficciones","kind":"push","ticket":null,"repo":"ficciones","text":"ficciones: 2 unpushed","actions":[]}]}
    );
    var f: feed.Feed = undefined;
    try std.testing.expect(app.feedOf(&f));
    try eq(@as(usize, 0), app.home.?.pick);
    try std.testing.expectEqualStrings("push:ficciones", app.board.?.needsYou()[f.item(0).?.need.?].id);
    try std.testing.expect(app.home.?.detail == null and !app.home.?.item_open);
}

test "a check longer than the card is wide wraps to its whole text, its continuation lines indented under the text" {
    const checks = [_]tickets.Check{
        .{ .n = 1, .text = "On Telegram, ask what is my money situation like this check, then how much did I spend on food", .result = null },
        .{ .n = 2, .text = "short", .result = null },
    };
    var head: App.CardHead = .{};
    head.checkLines(.check, &checks, 40, .{ .rows = 20, .pick = 0, .rect_w = 44 });
    try std.testing.expect(head.n > 2);
    try std.testing.expect(std.mem.startsWith(u8, head.lines[0], "\u{25cb} 1 On Telegram"));
    try std.testing.expect(!head.more[0] and head.more[1]);
    try std.testing.expect(std.mem.startsWith(u8, head.lines[1], "    "));
    try std.testing.expectEqual(@as(u8, 2), head.of[head.n - 1]);
    var words: usize = 0;
    for (head.lines[0..head.n], head.of[0..head.n]) |line, of| if (of == 1) {
        var split = std.mem.tokenizeScalar(u8, line, ' ');
        while (split.next()) |_| words += 1;
    };
    // "○" and "1" lead the first line, then the 19 words of the text
    try std.testing.expectEqual(@as(usize, 21), words);
    // each row fits the room it is drawn in, the pick's `▸` counted
    for (head.lines[0..head.n], head.of[0..head.n]) |line, of| if (of == 1) {
        try std.testing.expect(cellCount(line) <= modal_ctl.checkRoom(44, 40, true));
    };
}

test "a card with no room for every wrapped check keeps the picked one whole and the farthest on one line" {
    const long = "one two three four five six seven eight nine ten eleven twelve thirteen fourteen";
    const checks = [_]tickets.Check{
        .{ .n = 1, .text = long, .result = null },
        .{ .n = 2, .text = long, .result = null },
        .{ .n = 3, .text = long, .result = null },
    };
    var head: App.CardHead = .{};
    head.checkLines(.check, &checks, 30, .{ .rows = 8, .pick = 1, .rect_w = 34 });
    var per = [3]usize{ 0, 0, 0 };
    for (head.of[0..head.n]) |of| per[of - 1] += 1;
    try std.testing.expect(per[1] > 2);
    try std.testing.expectEqual(@as(usize, 1), per[0]);
    try std.testing.expectEqual(@as(usize, 1), per[2]);
    var whole = false;
    for (head.lines[0..head.n], head.of[0..head.n]) |line, of| if (of == 2 and std.mem.endsWith(u8, line, "fourteen")) {
        whole = true;
    };
    try std.testing.expect(whole);
}

test "an its Claude line leaves the head's rows and one of the body" {
    try std.testing.expectEqual(@as(usize, 3), modal_ctl.claudeLeft(20, 0, 10));
    try std.testing.expectEqual(@as(usize, 1), modal_ctl.claudeLeft(12, 0, 10));
    try std.testing.expectEqual(@as(usize, 0), modal_ctl.claudeLeft(11, 0, 10));
    try std.testing.expectEqual(@as(usize, 0), modal_ctl.claudeLeft(12, 2, 10));
}

test "on a full to-try card the squeezed checks leave its Claude's long line its three rows, the details row and a body row" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    app.term_w = 140;
    app.view_w = 140;
    app.view_h = 31;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":4,"repo":"tlon","title":"d","status":"try","claimed_by":"%12","try":{"changed":"The lights come on."},
        \\"checks":[{"n":1,"text":"On Telegram ask what is my money situation like this check then how much did I spend on food and on rent and on the car last month, then what the rent will be next year, whether the gas bill went up since spring, how much is left for the holidays and what to cut first","result":null},
        \\{"n":2,"text":"On Telegram ask what is my money situation like this check then how much did I spend on food and on rent and on the car last month, then what the rent will be next year, whether the gas bill went up since spring, how much is left for the holidays and what to cut first","result":null},
        \\{"n":3,"text":"On Telegram ask what is my money situation like this check then how much did I spend on food and on rent and on the car last month, then what the rent will be next year, whether the gas bill went up since spring, how much is left for the holidays and what to cut first","result":null},
        \\{"n":4,"text":"On Telegram ask what is my money situation like this check then how much did I spend on food and on rent and on the car last month, then what the rent will be next year, whether the gas bill went up since spring, how much is left for the holidays and what to cut first","result":null},
        \\{"n":5,"text":"On Telegram ask what is my money situation like this check then how much did I spend on food and on rent and on the car last month, then what the rent will be next year, whether the gas bill went up since spring, how much is left for the holidays and what to cut first","result":null}]}]}
    );
    defer app.board.?.deinit();
    const pane = try Pane.create(app.gpa, app.io, 12, 80, 24);
    defer pane.destroy(std.testing.allocator);
    var win: Window = .{ .id = 7, .name = @constCast("w"), .claude = .done, .agent_pane = 12, .info = @constCast("\t\t\t1340 is installed. Restart Asterion and then ask it what the money situation is like this check, and how much was spent on food in the last month, and so on and on and on\t\t\tlint run\x1fcheck deps") };
    defer win.panes.deinit(std.testing.allocator);
    try win.panes.append(std.testing.allocator, pane);
    var s: Session = .{ .id = 1, .name = @constCast("s") };
    var wins = [_]*Window{&win};
    s.wins = .fromOwnedSlice(&wins);
    var sessions = [_]*Session{&s};
    app.sessions = .fromOwnedSlice(&sessions);
    app.current = 1;
    app.home = .{ .detail = 4, .check_pick = 3 };

    const card = modal_ctl.modalCard(&app).?;
    const inner = detailWidth(app.columnRoom()).inner;
    var head: App.CardHead = undefined;
    modal_ctl.modalHead(&app, card, inner, false, &head);
    modal_ctl.claudeHead(modal_ctl.claudeOf(&app, card).?, &head);
    var per = [5]usize{ 0, 0, 0, 0, 0 };
    for (head.kinds[0..head.n], head.of[0..head.n]) |kind, of| if (kind == .check) {
        per[of - 1] += 1;
    };
    try std.testing.expect(per[2] > 2);
    try std.testing.expectEqual(@as(usize, 1), per[0]);
    try std.testing.expect(head.fold != null);
    const rect = modal_ctl.modalRect(&app).?;
    try std.testing.expectEqual(@as(usize, 3), modal_ctl.claudeLeft(rect.h - 4, 0, head.n));
}

test "a wrapped untried check's pick, y and n buttons sit on its first row and none on the rows it runs on to" {
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = undefined };
    app.term_w = 140;
    app.view_w = 140;
    app.view_h = 30;
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":4,"repo":"tlon","title":"d","status":"try","try":{"changed":"The lights come on."},
        \\"checks":[{"n":1,"text":"short","result":null},
        \\{"n":2,"text":"On Telegram ask what is my money situation like this check then how much did I spend on food and on rent and on the car last month","result":null}]}]}
    );
    defer app.board.?.deinit();
    app.home = .{ .detail = 4, .check_pick = 2 };

    const card = modal_ctl.modalCard(&app).?;
    var head: App.CardHead = undefined;
    modal_ctl.modalHead(&app, card, detailWidth(app.columnRoom()).inner, false, &head);
    var first: ?usize = null;
    var rows: usize = 0;
    for (head.of[0..head.n], head.more[0..head.n], 0..) |of, more, line| if (of == 2) {
        rows += 1;
        if (!more and first == null) first = line;
    };
    try std.testing.expect(rows > 1);
    const y = modal_ctl.modalRect(&app).?.y + 1 + @as(u16, @intCast(first.?));
    var buttons: [48]App.ModalButton = undefined;
    var seen: usize = 0;
    for (modal_ctl.modalButtons(&app, &buttons)) |b| switch (b.action) {
        .pick, .row_ok, .row_no => |pos| if (pos == 2) {
            try std.testing.expectEqual(y, b.y);
            if (b.action == .row_ok) try std.testing.expectEqualStrings("✓", b.label);
            if (b.action == .row_no) try std.testing.expectEqualStrings("✗", b.label);
            seen += 1;
        },
        else => {},
    };
    try std.testing.expectEqual(@as(usize, 3), seen);
}

const landed_board =
    \\{"tickets":[{"id":1,"repo":"arena","title":"One","status":"done","stage":"landed","checks":[]},
    \\{"id":2,"repo":"arena","title":"Two","status":"done","stage":"landed","checks":[]},
    \\{"id":3,"repo":"arena","title":"Three","status":"done","stage":"landed","checks":[{"n":1,"text":"look","result":null}]},
    \\{"id":4,"repo":"arena","title":"Four","status":"done","stage":"landed","checks":[],"landing":{"sha":"abc","fixes":[],"follow_ups":[],"install":"install failed"}}],
    \\"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":4,"newest":[1,2,3,4]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
;

fn landedIds(app: *const App, out: []u32) !usize {
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(app, &sheet));
    var n: usize = 0;
    for (sheet.rows[0..sheet.n]) |row| if (row.kind == .landed) {
        out[n] = row.ticket.?;
        n += 1;
    };
    return n;
}

test "a landed row whose install failed wears the mark, and a clean one does not" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent, landed_board);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    try std.testing.expect(side.installFailed(app.ticketCard(4).?));
    try std.testing.expect(!side.installFailed(app.ticketCard(1).?));
}

test "a Claude opened from an in-flight row has its ticket: its line, its ask, its path, and esc keeps the pick" {
    var board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":1195,"repo":"arena","title":"the doc","short":"the doc","kind":"ticket","status":"doing","labels":[],"epic_id":1193,
        \\"ask":{"id":59,"question":"look at the epic"}}],
        \\"projects":[{"name":"the shop","repos":["arena"]}],
        \\"plan":{"now":[{"ticket":1195,"repo":"arena","title":"the doc","state":"building","pane":"%7"}],"next":[],"goals":[],
        \\"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer board.deinit();
    var asks: Window = .{ .id = 2, .index = 2, .name = @constCast("b"), .claude = .working, .since = 1, .info = @constCast("\t\tasks\t\t\t\t\t/h/projects/arena") };
    var wins = [_]*Window{&asks};
    var session: Session = .{ .id = 3, .name = @constCast("menard") };
    session.wins = .fromOwnedSlice(&wins);
    var sessions = [_]*Session{&session};
    var devnull = try std.Io.Dir.openFileAbsolute(std.testing.io, "/dev/null", .{ .mode = .write_only });
    defer devnull.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = devnull, .board = board, .current = 3 };
    defer app.pending.deinit(app.gpa);
    const pane = try Pane.create(app.gpa, app.io, 7, 20, 5);
    defer pane.destroy(app.gpa);
    var panes = [_]*Pane{pane};
    asks.panes = .fromOwnedSlice(&panes);
    asks.agent_pane = 7;
    app.sessions = .fromOwnedSlice(&sessions);
    app.term_w = 260;
    app.view_w = 60;
    app.view_h = 40;
    app.roles = @import("parts.zig").roles();
    app.home = .{ .focus = .plan, .plan_pick = 3 };
    const eq = std.testing.expectEqual;

    try app.openClaude(7);
    const card = app.sessionCard().?;
    try eq(@as(u32, 1195), card.id);
    try eq(win_session.Panel.diff, win_session.panelOf(card));
    try std.testing.expect(app.sessionLayout().panel > 0 and app.sessionLayout().pane > 0);
    var lb: [128]u8 = undefined;
    try std.testing.expectEqualStrings("#1195 the doc \u{b7} doing \u{b7} \u{25c6} #1193", win_session.ticketLine(&app, card, &lb));
    var nb: [128]u8 = undefined;
    try std.testing.expectEqualStrings("\u{25b2} ask #59: look at the epic", win_session.needs(card, &nb).text);

    var pb: [192]u8 = undefined;
    const found = win_session.pathOf(&app, card, "x", &pb);
    try std.testing.expectEqualStrings("making \u{203a} the shop \u{203a} \u{25c6} #1193 \u{203a} #1195 the doc", found.text);
    try eq(win_session.Rung.board, found.rungAt(1).?);
    try eq(win_session.Rung.board, found.rungAt(10).?);
    try eq(@as(u32, 1193), found.rungAt(20).?.ticket);
    try eq(@as(u32, 1195), found.rungAt(draw.cellCount(found.text) - 1).?.ticket);
    try std.testing.expect(found.rungAt(6) == null);

    try app.paneColumnKey("\x1b");
    try eq(@as(?u32, null), app.home.?.claude);
    try eq(@as(usize, 3), app.home.?.plan_pick);

    try app.openClaude(7);
    const rect = app.columnRect().?;
    try mouse.onMouse(&app, .{ .code = 0, .x = rect.x + 10, .y = rect.y + 1, .release = false });
    try std.testing.expect(app.normal and app.home.?.claude != null);
    try mouse.onMouse(&app, .{ .code = 0, .x = rect.x + rect.w - 6, .y = rect.y + 4, .release = false });
    try std.testing.expect(app.normal);
    try mouse.onMouse(&app, .{ .code = 0, .x = rect.x + 10, .y = rect.y + 4, .release = false });
    try std.testing.expect(!app.normal);
    try app.toggleMode();
    try app.menuKeys("ps");
    try std.testing.expect(app.normal);
    try mouse.onMouse(&app, .{ .code = 0, .x = rect.x + 10, .y = rect.y + 2, .release = false });
    try eq(@as(?u32, null), app.home.?.claude);

    try app.openClaude(7);
    const foot: u16 = rect.y + rect.h - 1;
    try mouse.onMouse(&app, .{ .code = 0, .x = rect.x + rect.w - 6, .y = rect.y + 4, .release = false });
    try std.testing.expect(app.normal and app.home.?.claude != null);
    // `esc back` leads the foot's text, which starts at rect.x + 3
    try mouse.onMouse(&app, .{ .code = 0, .x = rect.x + 3, .y = foot, .release = false });
    try eq(@as(?u32, null), app.home.?.claude);

    // a press on the board's head, outside the session, leaves it
    try app.openClaude(7);
    try mouse.onMouse(&app, .{ .code = 0, .x = 1, .y = 0, .release = false });
    try eq(@as(?u32, null), app.home.?.claude);
}

test "⏎ on an item whose action has no command goes to its ticket's pane, and with none says so" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    const gpa = std.testing.allocator;
    var app: App = .{ .gpa = gpa, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(gpa);
    defer app.clearSentRefused();
    app.board = try tickets.Board.parse(gpa,
        \\{"tickets":[{"id":7,"repo":"arena","title":"a","status":"doing","claimed_by":"%5"},{"id":8,"repo":"arena","title":"b","status":"doing"}],"plan":{},"needs_you":[
        \\{"id":"left:7","kind":"left","ticket":7,"repo":"arena","text":"left","actions":[{"label":"go to pane","argv":null}]},
        \\{"id":"left:8","kind":"left","ticket":8,"repo":"arena","text":"left","actions":[{"key":"⏎","label":"go to pane","argv":null}]}]}
    );
    defer app.board.?.deinit();
    var win: Window = .{ .id = 3, .name = @constCast("w"), .claude = .working, .agent_pane = 5, .info = @constCast("") };
    const pane = try Pane.create(gpa, std.testing.io, 5, 10, 5);
    defer pane.destroy(gpa);
    try win.panes.append(gpa, pane);
    defer win.panes.deinit(gpa);
    var slots = [_]*Window{&win};
    var s: Session = .{ .id = 1, .name = @constCast("arena"), .wins = .fromOwnedSlice(&slots) };
    var list = [_]*Session{&s};
    app.sessions = .fromOwnedSlice(&list);
    app.current = 1;
    app.home = .{ .focus = .orchestrator };

    try std.testing.expect(try win_feed.act(&app, .{ .line = 0, .ticket = 8, .need = 1 }, "\r"));
    try std.testing.expectEqual(@as(?u32, null), app.home.?.claude);
    try std.testing.expect(app.sent_refused != null);
    try std.testing.expect(try win_feed.act(&app, .{ .line = 0, .ticket = 7, .need = 0 }, "\r"));
    try std.testing.expectEqual(@as(?u32, 5), app.home.?.claude);
    try std.testing.expect(app.home.?.focus == .plan);
}

test "a list's pick moves one row with j, k and the arrows and stops at both ends" {
    try std.testing.expectEqual(@as(usize, 1), app_mod.movedPick(@as(usize, 0), 3, "j"));
    try std.testing.expectEqual(@as(usize, 2), app_mod.movedPick(@as(usize, 2), 3, "\x1b[B"));
    try std.testing.expectEqual(@as(usize, 0), app_mod.movedPick(@as(usize, 0), 3, "\x1bOA"));
    try std.testing.expectEqual(@as(u8, 1), app_mod.movedPick(@as(u8, 2), 3, "k"));
    try std.testing.expectEqual(@as(usize, 0), app_mod.movedPick(@as(usize, 0), 0, "j"));
    try std.testing.expectEqual(@as(usize, 1), app_mod.movedPick(@as(usize, 1), 3, "x"));
}

test "every button the feed draws for an item is a key its act handles, and a click on it presses that key" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try sendbackApp(sent, false);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    defer app.clearReportSaid();
    var f: feed.Feed = undefined;
    try std.testing.expect(app.feedOf(&f));
    var seen: usize = 0;
    for (0..f.shown) |row| {
        if (f.line(row).kind != .buttons) continue;
        var chips = feed.chipsOf(f.line(row).text, true);
        while (chips.next()) |chip| {
            seen += 1;
            try std.testing.expectEqualStrings(chip.press(), feed.pressAt(f.line(row).text, chip.at, true).?);
            try std.testing.expect(try win_feed.act(&app, f.item(0).?, chip.press()));
        }
    }
    try std.testing.expect(seen > 0);
}

const pulse_board =
    \\{"tickets":[],"needs_you":[],"pulse":[
    \\{"at":"2026-11-29T19:22:50Z","ticket":1230,"why":"#1224 landed","project":null,"what":"3rd in next"},
    \\{"at":"2026-11-29T19:22:10Z","ticket":1230,"why":"#1224 landed","project":null,"what":"#1230 freed"},
    \\{"at":"2026-11-29T19:20:10Z","ticket":null,"why":"","project":null,"what":"answered ask #3"}]}
;

test "a click on a pulse row opens its ticket's card, one on a row with no ticket does nothing, a click on a tab switches it" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent, pulse_board);
    defer app.pending.deinit(std.testing.allocator);
    defer app.detail_asked.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    app.top_tab = .pulse;
    const view = &app.home.?;
    const left = app.term_w - app.view_w;
    const eq = std.testing.expectEqual;

    // row 1 has no ticket
    try std.testing.expect(try win_top.mouse(&app, .{ .code = 0, .x = left + 4, .y = win_top.feed_y + 1, .release = false }));
    try eq(@as(?u32, null), view.detail);
    try eq(@as(usize, 1), app.pulse_pick);

    try std.testing.expect(try win_top.mouse(&app, .{ .code = 0, .x = left + 4, .y = win_top.feed_y, .release = false }));
    try eq(@as(?u32, 1230), view.detail);
    view.detail = null;

    // the strip: "pulse" is cells 1..7, "move" 8..13 from the first inside cell
    try std.testing.expect(try win_top.mouse(&app, .{ .code = 0, .x = left + 1 + 9, .y = 1, .release = false }));
    try eq(win_top.Tab.move, app.top_tab);
    try std.testing.expect(try win_top.mouse(&app, .{ .code = 0, .x = left + 1 + 3, .y = 1, .release = false }));
    try eq(win_top.Tab.pulse, app.top_tab);
}

test "tab changes the tab, and on the pulse j k move the pick and ⏎ opens its ticket" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try tryApp(sent, pulse_board);
    defer app.pending.deinit(std.testing.allocator);
    defer app.detail_asked.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    app.top_tab = .pulse;
    const view = &app.home.?;
    const eq = std.testing.expectEqual;

    try std.testing.expect(try win_top.press(&app, "j"));
    try eq(@as(usize, 1), app.pulse_pick);
    try std.testing.expect(try win_top.press(&app, "\r"));
    try eq(@as(?u32, null), view.detail);
    try std.testing.expect(try win_top.press(&app, "k"));
    try std.testing.expect(try win_top.press(&app, "\r"));
    try eq(@as(?u32, 1230), view.detail);

    try std.testing.expect(try win_top.press(&app, "\t"));
    try eq(win_top.Tab.move, app.top_tab);
    try std.testing.expect(!try win_top.press(&app, "j"));
    try std.testing.expect(try win_top.press(&app, "\x1b[Z"));
    try eq(win_top.Tab.pulse, app.top_tab);
}

test "a key typed in insert sets @arena_insert on its pane once a second, and normal mode or lost focus unsets it" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var win: Window = .{ .id = 1 };
    var wins = [_]*Window{&win};
    var session: Session = .{ .id = 3, .name = @constCast("work") };
    session.wins = .fromOwnedSlice(&wins);
    var sessions = [_]*Session{&session};
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent, .current = 3, .epoch = 100 };
    defer app.pending.deinit(app.gpa);
    const pane = try Pane.create(app.gpa, app.io, 7, 20, 5);
    defer pane.destroy(app.gpa);
    var panes = [_]*Pane{pane};
    win.panes = .fromOwnedSlice(&panes);
    app.sessions = .fromOwnedSlice(&sessions);
    var buf: [4096]u8 = undefined;
    const set = "set-option -p -t %7 @arena_insert 100\n";
    const unset = "set-option -pu -t %7 @arena_insert\n";

    try app.forward("a");
    try app.forward("b");
    try app.insertSync();
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, try sentText(sent, &buf), set));
    try std.testing.expectEqual(@as(?u32, 7), app.insert_pane);

    app.normal = true;
    try app.insertSync();
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, try sentText(sent, &buf), unset));
    try std.testing.expectEqual(@as(?u32, null), app.insert_pane);

    app.normal = false;
    try app.forward("c");
    try std.testing.expectEqual(@as(usize, 2), std.mem.count(u8, try sentText(sent, &buf), set));
    app.term_focus = false;
    try app.insertSync();
    try std.testing.expectEqual(@as(usize, 2), std.mem.count(u8, try sentText(sent, &buf), unset));
    try app.forward("d");
    try std.testing.expectEqual(@as(usize, 2), std.mem.count(u8, try sentText(sent, &buf), set));
}

test "a key typed into a pane draws no frame of its own, unless it brings a scrolled view back to the bottom" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var win: Window = .{ .id = 1 };
    var wins = [_]*Window{&win};
    var session: Session = .{ .id = 3, .name = @constCast("work") };
    session.wins = .fromOwnedSlice(&wins);
    var sessions = [_]*Session{&session};
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent, .current = 3, .epoch = 100 };
    defer app.pending.deinit(app.gpa);
    const pane = try Pane.create(app.gpa, app.io, 7, 20, 5);
    defer pane.destroy(app.gpa);
    var panes = [_]*Pane{pane};
    win.panes = .fromOwnedSlice(&panes);
    app.sessions = .fromOwnedSlice(&sessions);
    pane.feed("1\r\n2\r\n3\r\n4\r\n5\r\n6\r\n7\r\n8\r\n9");
    app.dirty = false;

    try app.forward("a");
    try std.testing.expect(!app.dirty);

    pane.term.scrollViewport(.{ .delta = -3 });
    try app.forward("b");
    try std.testing.expect(app.dirty);
    try std.testing.expect(App.following(pane));
}

test "the Goal menu moves a goal, or a kept idea, whole: N to next, t to to-do, b to backlog" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try movesApp(&app, sent, .making);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    var got: [4096]u8 = undefined;

    try pickTicket(&app, .step, 760);
    try app.toggleMode();
    try app.menuKeys("gb");
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "move-goal") == null);
    try app.toggleMode();

    try pickTicket(&app, .goal, 500);
    for ([_][2][]const u8{ .{ "gN", "next" }, .{ "gt", "todo" }, .{ "gb", "backlog" } }) |pair| {
        try app.toggleMode();
        try app.menuKeys(pair[0]);
        var want: [64]u8 = undefined;
        try expectSent(sent, &got, try std.fmt.bufPrint(&want, "babylon move-goal 500 --to {s}", .{pair[1]}));
        try std.testing.expect(app.menu == null);
    }
    try std.testing.expect(app.home.?.focus == .plan);

    app.board.?.deinit();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"plan":{"ideas":[{"epic":829,"title":"garden","state":"idea"}]}}
    );
    app.home = .{ .focus = .plan, .tab = .want };
    try pickTicket(&app, .idea, 829);
    try app.toggleMode();
    try app.menuKeys("gN");
    try expectSent(sent, &got, "babylon move-goal 829 --to next");
}

test "an answered comment in Needs you closes on y, and r takes words and replies with them" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try movesApp(&app, sent, .want);
    defer app.pending.deinit(std.testing.allocator);
    app.board.?.deinit();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":4,"repo":"babylon","title":"t","status":"review"}],
        \\"needs_you":[{"id":"answered:2","kind":"answered","ticket":4,"repo":"babylon","text":"#4 babylon  answered: yes",
        \\"actions":[{"key":"y","label":"close","argv":["babylon","comment-close","2"]},
        \\{"key":"r","label":"reply","argv":["babylon","comment-reply","2"],"needs":"words"}]}],
        \\"plan":{"now":[],"next":[]}}
    );
    defer app.board.?.deinit();
    app.home = draw_test.inNeeds();
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    app.home.?.plan_pick = sheet.pickRange(.rail).?.first;
    try std.testing.expectEqual(sheets.Kind.need, sheet.picked(app.home.?.plan_pick).?.kind);
    var got: [2048]u8 = undefined;
    try plan_ctl.planKey(&app, "r");
    try std.testing.expect(app.prompt.?.what == .words);
    const words = "it is fixed in 3 places";
    @memcpy(app.prompt.?.buf[0..words.len], words);
    app.prompt.?.len = words.len;
    try app.commit();
    try expectSent(sent, &got, "babylon comment-reply 2 it is fixed in 3 places");
    app.pending.clearRetainingCapacity();
    try plan_ctl.planKey(&app, "y");
    try expectSent(sent, &got, "babylon comment-close 2");
}

test "words typed on an ask, a look and a draft whose words action has no argv send `babylon answer N --words TEXT`" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try movesApp(&app, sent, .want);
    defer app.pending.deinit(std.testing.allocator);
    app.board.?.deinit();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":4,"repo":"babylon","title":"t","status":"doing"}],
        \\"needs_you":[
        \\{"id":"ask:7","kind":"ask","ticket":4,"repo":"babylon","text":"#4 asks: Which?","actions":[{"key":"c","label":"in words","argv":null,"needs":"words"}]},
        \\{"id":"ask:8:2","kind":"look","ticket":4,"repo":"babylon","text":"#4 look at: a.md","actions":[{"key":"c","label":"change","argv":null,"needs":"words"}]},
        \\{"id":"ask:9","kind":"draft","ticket":4,"repo":"","text":"#4 draft","actions":[{"key":"r","label":"reply","argv":null,"needs":"words"}]}],
        \\"plan":{"now":[],"next":[]}}
    );
    defer app.board.?.deinit();
    var got: [2048]u8 = undefined;
    const cases = [_][2][]const u8{
        .{ "ask:7", "babylon answer 7 --words use blue" },
        .{ "ask:8:2", "babylon answer 8 --words use blue" },
        .{ "ask:9", "babylon answer 9 --words use blue" },
    };
    for (cases) |case| {
        app.pending.clearRetainingCapacity();
        try std.testing.expect(app.openWords(case[0]));
        const words = "use blue";
        @memcpy(app.prompt.?.buf[0..words.len], words);
        app.prompt.?.len = words.len;
        try app.commit();
        try expectSent(sent, &got, case[1]);
    }
}

test "the Ticket menu comments on the picked ticket: c plain, q must answer, f must change" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try movesApp(&app, sent, .making);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    var got: [4096]u8 = undefined;

    try pickTicket(&app, .goal, 500);
    try app.toggleMode();
    try app.menuKeys("tc");
    try std.testing.expect(app.prompt == null);
    try app.toggleMode();

    try pickTicket(&app, .step, 760);
    for ([_][3][]const u8{
        .{ "tc", "babylon comment 760 why the lock", "why the lock" },
        .{ "tq", "babylon comment 760 --must-answer why a lock", "why a lock" },
        .{ "tf", "babylon comment 760 --must-change drop the lock", "drop the lock" },
    }) |case| {
        try app.toggleMode();
        try app.menuKeys(case[0]);
        try std.testing.expect(app.prompt.?.what == .words);
        @memcpy(app.prompt.?.buf[0..case[2].len], case[2]);
        app.prompt.?.len = case[2].len;
        try app.commit();
        try expectSent(sent, &got, case[1]);
        try std.testing.expect(app.prompt == null);
    }
}

test "the gate modal shows the running stage's lines: a running gate's live tail, else a picked stage's own" {
    const text =
        \\#5 T
        \\
        \\run submitted 2026-11-24T05:00:00Z
        \\  rebase: ok (2026-11-24T05:00:01Z to 2026-11-24T05:00:05Z)
        \\  gate: running (2026-11-24T05:00:05Z)
        \\
        \\--live
        \\#5 T
        \\
        \\the gate's last lines (/x.log):
        \\[hooks] ok    one
        \\{"progress":true,"unit":"compile","result":"ok","done":3,"elapsed_s":12}
        \\
    ;
    const lines = "[hooks] ok    one\n{\"progress\":true,\"unit\":\"compile\",\"result\":\"ok\",\"done\":3,\"elapsed_s\":12}";
    try std.testing.expect(app_mod.gateRunning(text));
    try std.testing.expectEqualStrings(lines, app_mod.gateShown(text, null));
    try std.testing.expectEqualStrings("", app_mod.gateShown(text, 0));
    try std.testing.expectEqualStrings(lines, app_mod.gateShown(text, 1));
    var plain: [64]u8 = undefined;
    try std.testing.expectEqualStrings("compile ok 12s", app_mod.gatePlain("{\"progress\":true,\"unit\":\"compile\",\"result\":\"ok\",\"done\":3,\"elapsed_s\":12}", &plain));
    try std.testing.expectEqualStrings("[hooks] ok    one", app_mod.gatePlain("[hooks] ok    one", &plain));
    // the newest log is printed whether or not a gate runs: a rebase that failed has no live gate
    const stale =
        \\run submitted x
        \\  rebase: failed (2026-11-24T05:00:01Z to 2026-11-24T05:00:05Z)
        \\    conflict in a.zig
        \\
        \\--live
        \\#5 T
        \\
        \\the gate's last lines (/x.log):
        \\[hooks] ok    old
        \\
    ;
    try std.testing.expect(!app_mod.gateRunning(stale));
    try std.testing.expectEqualStrings("    conflict in a.zig", app_mod.gateShown(stale, null));
    const done =
        \\run submitted x
        \\  gate: failed (2026-11-24T05:00:05Z to 2026-11-24T05:02:03Z)
        \\    one
        \\  review: request_changes (2026-11-24T05:02:03Z to 2026-11-24T05:03:00Z)
        \\    two
        \\
    ;
    try std.testing.expect(!app_mod.gateRunning(done));
    try std.testing.expectEqualStrings("    one", app_mod.gateShown(done, null));
    try std.testing.expectEqualStrings("    two", app_mod.gateShown(done, 2));
}

test "on the Machine tab an action's key runs it, a restarting one after y, a busy one says so, and its output and exit code reach the pane" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var dir_buf: [std.fs.max_path_bytes]u8 = undefined;
    const dir = dir_buf[0..try tmp.dir.realPath(std.testing.io, &dir_buf)];
    var app: App = undefined;
    try movesApp(&app, sent, .machine);
    defer app.pending.deinit(std.testing.allocator);
    app.board.?.deinit();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"projects":[{"name":"Ficciones","computer":true,"repos":["arena"]}],"needs_you":[],
        \\"machine":{"temp":60,"slots":{"allowed":4,"of":4,"cut_for":null},"units":[
        \\{"repo":"arena","unit":null,"active":null,"since":null,"failed":null,"build":"6f2f6c1","main":"6f2f6c1"}]},
        \\"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer app.board.?.deinit();
    app.board_dir = dir;
    var got: [4096]u8 = undefined;

    // the list is asked for once the tab is up, and taken in from the file the job writes
    @import("actions.zig").polled(&app);
    try expectSent(sent, &got, "machine-action list");
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "machine-actions", .data = "{\"id\":\"shell\",\"label\":\"restart shell\",\"does\":\"x\"}\n{\"id\":\"failed\",\"label\":\"failed unit's journal\",\"does\":\"y\"}\n{\"id\":\"switch\",\"label\":\"home:switch\",\"does\":\"z\"}\n" });
    @import("actions.zig").polled(&app);
    try std.testing.expectEqual(@as(usize, 3), app.actions.n);

    var said: [240]u8 = undefined;
    // the plan keeps its small letters: r is the scope window, u undo, s the switcher; the actions are capitals
    try app.homeKey("r");
    try std.testing.expect(app.asking == null);
    try app.homeKey("\x1b");
    try app.homeKey("u");
    try std.testing.expect(app.asking == null);
    try app.homeKey("S");
    try std.testing.expectEqualStrings("run home:switch?  y run · n keep", plan_ctl.askingText(&app, &said).?);
    try app.homeKey("n");

    // R restarts the shell: it asks, and n runs nothing
    try app.homeKey("R");
    try std.testing.expectEqualStrings("run restart shell?  y run · n keep", plan_ctl.askingText(&app, &said).?);
    try app.homeKey("n");
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "machine-action run") == null);
    try app.homeKey("R");
    try app.homeKey("y");
    try expectSent(sent, &got, "machine-action run shell");
    try std.testing.expectEqual(@import("actions.zig").State.running, app.actions.items[0].state);

    // pressed again while it runs, it says so and sends nothing more
    try app.homeKey("R");
    try std.testing.expect(app.asking == null);
    try std.testing.expectEqualStrings("restart shell is running", app.sent_refused.?);
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, try sentText(sent, &got), "machine-action run shell"));

    // F is the plan's must-change comment key: no action takes it
    try app.homeKey("F");
    try std.testing.expect(app.asking == null);
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "machine-action run failed") == null);

    // a log runs at once, with no question
    try app.homeKey("E");
    try std.testing.expect(app.asking == null);
    try expectSent(sent, &got, "machine-action run failed");

    // what the run prints is the pane's, and its code ends it
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "machine-out-shell", .data = "stopping bar\nstarting bar\n" });
    @import("actions.zig").polled(&app);
    try std.testing.expectEqualStrings("stopping bar\nstarting bar", app.actions.items[0].tail());
    try std.testing.expectEqual(@import("actions.zig").State.running, app.actions.items[0].state);
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "machine-rc-shell", .data = "3\n" });
    @import("actions.zig").polled(&app);
    try std.testing.expectEqual(@import("actions.zig").State.failed, app.actions.items[0].state);
    try std.testing.expectEqual(@import("actions.zig").State.running, app.actions.items[1].state);
}

test "the right pane of a picked ticket is the same frame after each board refresh with no key" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    defer app.deinit();
    const board =
        \\{"tickets":[{"id":701,"repo":"arena","status":"doing","stage":"landed","title":"A step that is building"},
        \\{"id":702,"repo":"babylon","status":"review","stage":"queued","title":"B"}],
        \\"plan":{"now":[{"ticket":701,"repo":"arena","title":"A step that is building","state":"building","since":"2026-11-23T07:04:00Z"},
        \\{"ticket":702,"repo":"babylon","title":"B","state":"landing","stage":"queued","since":"2026-11-22T04:04:00Z"}],
        \\"next":[],"goals":[],"landed_today":{"count":0,"newest":[]}}}
    ;
    try plan_ctl.setBoard(&app, board);
    app.term_w = 120;
    app.view_w = 120;
    app.view_h = 38;
    app.home = .{ .alone = false, .focus = .plan, .tab = .making, .deep = true, .deep_kind = .line, .deep_item = tabs.lineItem(.goals, 0) };
    app.side_folded = true;
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    for (sheet.rows[0..sheet.n]) |row| if (row.win == .rail and row.ticket == 701) if (row.pick) |p| {
        app.home.?.plan_pick = p;
        break;
    };
    try std.testing.expect(sheet.picked(app.home.?.plan_pick) != null and sheet.picked(app.home.?.plan_pick).?.ticket == 701);
    var first: [262144]u8 = undefined;
    var out: Writer = .fixed(&first);
    app.grab.begin();
    try draw_plan.planView(&app, &out, app.home.?);
    const want = out.buffered().len;
    for (0..3) |_| {
        try plan_ctl.setBoard(&app, board);
        var again: [262144]u8 = undefined;
        var out2: Writer = .fixed(&again);
        app.grab.begin();
        try draw_plan.planView(&app, &out2, app.home.?);
        try std.testing.expectEqualStrings(first[0..want], out2.buffered());
    }
}

test "a ticket in flight has one right pane whether the pick is its in-flight row or its row in a goal's steps" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    defer app.deinit();
    try plan_ctl.setBoard(&app,
        \\{"tickets":[{"id":701,"repo":"arena","status":"doing","title":"Building now"},{"id":410,"repo":"arena","kind":"epic","status":"doing","title":"A goal"}],
        \\"plan":{"now":[{"ticket":701,"repo":"arena","title":"Building now","state":"building","since":"2026-11-23T07:04:00Z"}],
        \\"next":[],"goals":[{"epic":410,"title":"A goal","total":2,"landed":0,"steps":[{"ticket":701,"state":"next"}]}],
        \\"landed_today":{"count":0,"newest":[]}}}
    );
    const now: sheets.Row = .{ .kind = .now, .ticket = 701, .item = 0 };
    const step: sheets.Row = .{ .kind = .step, .ticket = 701, .item = 0, .part = 0 };
    var a: sheets.Lines = .{};
    var b: sheets.Lines = .{};
    side.fill(&app, now, 60, &a);
    side.fill(&app, step, 60, &b);
    try std.testing.expect(a.n > 0 and a.n == b.n);
    for (0..a.n) |i| try std.testing.expectEqualStrings(a.items[i].text, b.items[i].text);
}

test "a landed ticket's card reads all four stages done and an install for its now line, a building one's drops tag text" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    defer app.deinit();
    try plan_ctl.setBoard(&app,
        \\{"tickets":[{"id":701,"repo":"arena","status":"try","stage":"installing","title":"Landed"},{"id":702,"repo":"arena","status":"doing","title":"Building"}],
        \\"plan":{"now":[{"ticket":701,"repo":"arena","title":"Landed","state":"installing","stage":"installing","session":{"said":"<task-notification> <summary>Stop hook feedback</summary>"}},
        \\{"ticket":702,"repo":"arena","title":"Building","state":"building","session":{"said":"<task-notification> <summary>Stop hook feedback</summary>"}}],
        \\"next":[],"goals":[],"landed_today":{"count":0,"newest":[]}}}
    );
    var landed: sheets.Lines = .{};
    side.fill(&app, .{ .kind = .now, .ticket = 701, .item = 0 }, 60, &landed);
    var building: sheets.Lines = .{};
    side.fill(&app, .{ .kind = .now, .ticket = 702, .item = 1 }, 60, &building);
    var saw_strip = false;
    var saw_install = false;
    for (landed.items[0..landed.n]) |line| {
        if (std.mem.indexOf(u8, line.text, "● build  ● review  ● gate  ● land") != null) saw_strip = true;
        if (std.mem.indexOf(u8, line.text, "installing the landed build") != null) saw_install = true;
        try std.testing.expect(std.mem.indexOf(u8, line.text, "task-notification") == null);
    }
    try std.testing.expect(saw_strip and saw_install);
    var saw_words = false;
    for (building.items[0..building.n]) |line| {
        try std.testing.expect(std.mem.indexOfScalar(u8, line.text, '<') == null);
        if (std.mem.indexOf(u8, line.text, "Stop hook feedback") != null) saw_words = true;
    }
    try std.testing.expect(saw_words);
}

test "the ticket menu's group lines fall before the same items on a made row as on a to-do" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try movesApp(&app, sent, .made);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    const labels = [_][]const u8{ "Move down", "Close", "Put it back", "Comment" };
    for ([_]struct { sheets.Kind, u32 }{ .{ .made, 77 }, .{ .todo, 2 } }) |pick| {
        try pickTicket(&app, pick[0], pick[1]);
        var out: [leader.max]menu.Item = undefined;
        var found: usize = 0;
        for (leader.items(&app, .ticket, &out)) |item| {
            if (!item.group) continue;
            try std.testing.expect(found < labels.len);
            try std.testing.expectEqualStrings(labels[found], item.label);
            found += 1;
        }
        try std.testing.expectEqual(labels.len, found);
    }
}

/// What a plan menu press left behind that tells its handler: what went to babylon, the prompt, the open box.
fn observe(app: *const App, buf: []u8, sent: []const u8) []const u8 {
    var w: std.Io.Writer = .fixed(buf);
    const view = app.home.?;
    if (sent.len > 0) {
        // a command told to babylon goes with each of its words quoted
        w.writeAll("sent:") catch {};
        for (sent) |c| if (c != '\'') w.writeByte(c) catch {};
        w.writeByte(' ') catch {};
    }
    if (app.prompt) |p| w.print("prompt:{s}:{s} ", .{ @tagName(p.what), p.item() }) catch {};
    if (app.asking) |a| w.print("asking:{s} ", .{@tagName(a.what)}) catch {};
    if (app.sent_refused != null) w.writeAll("refused ") catch {};
    if (app.report_said != null) w.writeAll("report ") catch {};
    if (view.help) w.writeAll("help ") catch {};
    if (view.legend) w.writeAll("legend ") catch {};
    if (view.scope_open) w.writeAll("scope ") catch {};
    if (view.repos) w.writeAll("repos ") catch {};
    if (view.claudes) w.writeAll("claudes ") catch {};
    if (view.decided) w.writeAll("decided ") catch {};
    if (view.landing) w.writeAll("landing ") catch {};
    if (view.gate) w.writeAll("gate ") catch {};
    if (view.giving != null) w.writeAll("giving ") catch {};
    if (view.into != null) w.writeAll("into ") catch {};
    if (view.settings_pick != null) w.writeAll("settings ") catch {};
    if (view.goal_open) w.writeAll("goal_open ") catch {};
    if (view.detail) |id| w.print("detail:{d} ", .{id}) catch {};
    if (view.focus == .orchestrator) w.writeAll("orch ") catch {};
    if (app.top_tab == .move) w.writeAll("feed ") catch {};
    if (app.side_folded) w.writeAll("folded ") catch {};
    if (view.deep) w.writeAll("deep ") catch {};

    return w.buffered();
}

/// What each plan menu item's name must leave behind: one of these in `observe`'s text.
const menu_effects = [_]struct { []const u8, []const []const u8 }{
    .{ "enter", &.{ "detail:", "deep", "sent:", "orch", "prompt:", "refused", "report" } },
    // a goal's card is gone into, a ticket's is asked for
    .{ "card", &.{ "detail:", "deep" } },
    .{ "orchestrator", &.{"orch"} },
    .{ "priority", &.{"asking:priority"} },
    .{ "edit", &.{ "sent:", "prompt:" } },
    .{ "into_goal", &.{"into"} },
    .{ "to_todo", &.{"todo"} },
    .{ "works", &.{"sent:"} },
    .{ "not_right", &.{"prompt:"} },
    .{ "to_next", &.{ "next", "prompt:why" } },
    .{ "top_of_next", &.{ "next", "prompt:why" } },
    .{ "out_of_next", &.{ "asking:drop", "sent:" } },
    .{ "down", &.{} },
    .{ "up", &.{} },
    .{ "close", &.{"asking:close"} },
    .{ "reopen", &.{"asking:reopen"} },
    .{ "withdraw", &.{ "asking:withdraw", "sent:" } },
    .{ "pull", &.{"asking:pull"} },
    .{ "bump", &.{"sent:"} },
    .{ "undo", &.{"sent:"} },
    .{ "new", &.{ "sent:", "prompt:", "goal_open" } },
    .{ "comment", &.{"prompt:words:comment:"} },
    .{ "comment_answer", &.{"--must-answer"} },
    .{ "comment_change", &.{"--must-change"} },
    // the walk's board has no idle Claude to give to and none holding a ticket to hand off
    .{ "give", &.{} },
    .{ "handoff", &.{} },
    .{ "drive", &.{"babylon drive"} },
    .{ "to_backlog", &.{"backlog"} },
    // the walk's board has nothing that needs the human: the item's own test is below
    .{ "needs", &.{} },
    .{ "list", &.{} },
    .{ "feed", &.{"feed"} },
    .{ "scope", &.{"scope"} },
    .{ "find", &.{"prompt:find"} },
    .{ "help", &.{"help"} },
    .{ "marks", &.{"legend"} },
    .{ "repos", &.{"repos"} },
    .{ "claudes", &.{"claudes"} },
    // nothing was decided on the walk's board, which the item says by opening nothing
    .{ "decided", &.{} },
    .{ "landing", &.{"landing"} },
    .{ "settings", &.{"settings"} },
    .{ "fold_side", &.{"folded"} },
    // no gate runs on the walk's board, so g only says "no gate running"
    .{ "gate", &.{} },
};

/// The key each of those items was pressed by.
const menu_keys = [_][2][]const u8{
    .{ "down", "J" },
    .{ "up", "K" },
    .{ "give", "G" },
    .{ "handoff", "H" },
    .{ "needs", "N" },
    .{ "list", "T" },
    .{ "decided", "D" },
    .{ "gate", "g" },
};

const MenuCase = struct { tab: tabs.Tab, pick: ?struct { sheets.Kind, u32 } = null };

/// A fresh app for `case`, so no press leaves a box open under the next.
fn menuCaseApp(app: *App, sent: std.Io.File, case: MenuCase) !void {
    try movesApp(app, sent, case.tab);
    app.roles = null;
    app.board_dir = "/nonexistent/arena-test";
    if (case.pick) |pick| try pickTicket(app, pick[0], pick[1]) else plan_ctl.showTab(app, case.tab);
}

fn menuCaseFree(app: *App) void {
    app.clearSentRefused();
    app.detail_asked.deinit(std.testing.allocator);
    if (app.report_said) |said| std.testing.allocator.free(said);
    app.pending.deinit(std.testing.allocator);
    app.board.?.deinit();
}

/// Presses item `at` of `group` in a fresh app for `case`, when it is a plan item to be had, and
/// checks what it left behind is what its name does. Returns the group's item count and whether
/// it pressed.
fn walkMenuItem(tmp: *std.testing.TmpDir, case: MenuCase, group: menu.Group, at: usize) !struct { usize, bool } {
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true, .truncate = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try menuCaseApp(&app, sent, case);
    defer menuCaseFree(&app);
    var out: [leader.max]menu.Item = undefined;
    const list = leader.items(&app, group, &out);
    if (at >= list.len) return .{ list.len, false };
    const item = list[at];
    if (item.action != .plan or item.off) return .{ list.len, false };
    try std.testing.expect(std.mem.startsWith(u8, item.press, plan_ctl.menu_press));
    const name = item.press[plan_ctl.menu_press.len..];
    const want = for (menu_effects) |pair| {
        if (std.mem.eql(u8, pair[0], name)) break pair[1];
    } else {
        std.debug.print("menu item `{s}` presses `{s}`, which the test has no effect for\n", .{ item.label, name });
        return error.UnnamedMenuItem;
    };
    try plan_ctl.planDo(&app, item.press);
    var got: [4096]u8 = undefined;
    var obs: [1024]u8 = undefined;
    const seen = observe(&app, &obs, try sentText(sent, &got));
    if (want.len == 0) {
        // nothing the walk's board shows tells these apart: each leaves what its own key leaves
        const key = for (menu_keys) |pair| {
            if (std.mem.eql(u8, pair[0], name)) break pair[1];
        } else return error.UnnamedMenuItem;
        const sent2 = try tmp.dir.createFile(std.testing.io, "tmux-key", .{ .read = true, .truncate = true });
        defer sent2.close(std.testing.io);
        var app2: App = undefined;
        try menuCaseApp(&app2, sent2, case);
        defer menuCaseFree(&app2);
        try plan_ctl.planDo(&app2, key);
        var got2: [4096]u8 = undefined;
        var obs2: [1024]u8 = undefined;
        try std.testing.expectEqualStrings(observe(&app2, &obs2, try sentText(sent2, &got2)), seen);
        return .{ list.len, true };
    }
    for (want) |token| if (std.mem.indexOf(u8, seen, token) != null) return .{ list.len, true };
    std.debug.print("menu item `{s}` ({s}) on {s}/{?} left `{s}`, none of {any}\n", .{ item.label, name, @tagName(case.tab), case.pick, seen, want });
    return error.MenuItemWrongHandler;
}

test "every enabled plan menu item does what its name says, on every tab and pick" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var cases: [9]MenuCase = undefined;
    var n: usize = 0;
    for (std.enums.values(tabs.Tab)) |tab| {
        cases[n] = .{ .tab = tab };
        n += 1;
    }
    for ([_]struct { sheets.Kind, u32 }{ .{ .made, 77 }, .{ .todo, 2 }, .{ .goal, 500 }, .{ .step, 760 } }) |pick| {
        cases[n] = .{ .tab = .making, .pick = pick };
        n += 1;
    }
    var pressed: usize = 0;
    for (cases[0..n]) |case| for (std.enums.values(menu.Group)) |group| {
        var at: usize = 0;
        while (true) : (at += 1) {
            const count, const did = try walkMenuItem(&tmp, case, group, at);
            if (did) pressed += 1;
            if (at + 1 >= count) break;
        }
    };
    try std.testing.expect(pressed > 40);
}

test "Making's [ and ] step the repo row, and the menu's feed still opens the feed" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try movesApp(&app, sent, .making);
    app.roles = null;
    defer menuCaseFree(&app);
    const repo = app.home.?.making_repo;
    try plan_ctl.planDo(&app, plan_ctl.menu_press ++ "feed");
    try std.testing.expectEqual(repo, app.home.?.making_repo);
    try std.testing.expect(app.top_tab == .move);
    try std.testing.expect(app.home.?.focus == .orchestrator);
}

test "the menu's Needs you goes to Making's needs-you line as N does" {
    var buf: [4096]u8 = undefined;
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.term_w = 200;
    app.view_w = 60;
    app.view_h = 40;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator, try needsBoard(&buf, 3));
    defer app.board.?.deinit();
    app.home = .{ .focus = .plan, .tab = .want };
    try plan_ctl.planDo(&app, plan_ctl.menu_press ++ "needs");
    try std.testing.expectEqual(tabs.Tab.making, app.home.?.tab);
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    const at = tabs.lineRow(sheet.picked(app.home.?.plan_pick).?.*);
    try std.testing.expectEqual(making_mod.where_needs, at.line);
}

test "the menu's Move down and Move up move a to-do in its repo, as J and K do" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    app.term_w = 200;
    app.view_w = 60;
    app.view_h = 40;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator, not_planned_plan);
    defer app.board.?.deinit();
    app.home = .{ .focus = .plan, .tab = .want };
    var got: [2048]u8 = undefined;
    try pickTicket(&app, .todo, 2);
    try plan_ctl.planDo(&app, plan_ctl.menu_press ++ "down");
    try expectSent(sent, &got, "babylon move 2 down --repo arena");
    try plan_ctl.planDo(&app, plan_ctl.menu_press ++ "up");
    try expectSent(sent, &got, "babylon move 3 up --repo tlon");
}

test "the menu's The list puts the pick on the rail's first row and leaves what was gone into" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try movesApp(&app, sent, .making);
    defer menuCaseFree(&app);
    try pickTicket(&app, .step, 760);
    try std.testing.expect(app.home.?.deep);
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    const first = sheet.pickRange(.rail).?.first;
    app.home.?.plan_pick = first + 1;
    try plan_ctl.planDo(&app, plan_ctl.menu_press ++ "list");
    try std.testing.expect(!app.home.?.deep);
    try std.testing.expectEqual(first, app.home.?.plan_pick);
}

test "a plan menu press no handler holds is an error, not a key typed" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try movesApp(&app, sent, .making);
    defer menuCaseFree(&app);
    try std.testing.expectError(error.UnknownMenuPress, plan_ctl.planDo(&app, plan_ctl.menu_press ++ "no_such_item"));
}

fn leftApp(tmp: *std.testing.TmpDir, sent: *std.Io.File, extra: []const u8) !App {
    sent.* = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent.* };
    app.term_w = 140;
    app.view_w = 140;
    app.view_h = 30;
    const json = try std.fmt.allocPrint(std.testing.allocator,
        \\{{"tickets":[{{"id":7,"repo":"arena","title":"Lights","status":"done","checks":[]}}],
        \\"needs_you":[{{"id":"left:7","kind":"left","ticket":7,"repo":"arena","text":"#7 is done, its session is left running",
        \\"actions":[{{"key":"r","label":"check again","argv":["babylon","recheck","7"]{s}}}]}}]}}
    , .{extra});
    defer std.testing.allocator.free(json);
    app.board = try tickets.Board.parse(std.testing.allocator, json);
    app.home = .{ .detail = 7 };
    return app;
}

test "r on a done card whose item offers r runs the item's action, and reopen is not drawn" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var sent: std.Io.File = undefined;
    var app = try leftApp(&tmp, &sent, "");
    defer sent.close(std.testing.io);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    defer app.refusals.deinit(app.gpa);

    var buttons: [16]App.ModalButton = undefined;
    for (modal_ctl.modalButtons(&app, &buttons)) |button| {
        try std.testing.expect(!std.meta.eql(button.action, App.ModalAction{ .card = .reopen }));
    }
    try modal_ctl.modalKey(&app, "r");
    try std.testing.expect(!app.home.?.reopening);
    var got: [512]u8 = undefined;
    try expectSent(sent, &got, "babylon recheck 7");
}

test "an r the item's action does not draw, as one nobody can take, is reopen's" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var sent: std.Io.File = undefined;
    var app = try leftApp(&tmp, &sent, ",\"needs\":\"pick\"");
    defer sent.close(std.testing.io);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    defer app.refusals.deinit(app.gpa);

    var buttons: [16]App.ModalButton = undefined;
    const shown = modal_ctl.modalButtons(&app, &buttons);
    try std.testing.expectEqual(App.ModalAction{ .card = .reopen }, shown[shown.len - 1].action);
    try modal_ctl.modalKey(&app, "r");
    try std.testing.expect(app.home.?.reopening);
}

test "esc typed into a working Claude is held for a second esc within a second, an idle one passes" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var win: Window = .{ .id = 1 };
    var wins = [_]*Window{&win};
    var session: Session = .{ .id = 3, .name = @constCast("work") };
    session.wins = .fromOwnedSlice(&wins);
    var sessions = [_]*Session{&session};
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent, .current = 3, .epoch = 100 };
    defer app.pending.deinit(app.gpa);
    defer app.clearReportSaid();
    const pane = try Pane.create(app.gpa, app.io, 7, 20, 5);
    defer pane.destroy(app.gpa);
    var panes = [_]*Pane{pane};
    win.panes = .fromOwnedSlice(&panes);
    app.sessions = .fromOwnedSlice(&sessions);
    var buf: [4096]u8 = undefined;
    const esc = "send-keys -H -t %7 1b\n";

    try app.forward("\x1b");
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, try sentText(sent, &buf), esc));

    win.claude = .working;
    app.now = 5000;
    try app.forward("\x1b");
    try std.testing.expectEqual(@as(usize, 1), std.mem.count(u8, try sentText(sent, &buf), esc));
    try std.testing.expectEqualStrings("esc again to interrupt", app.report_said.?);

    app.now = 5600;
    try app.forward("\x1b");
    try std.testing.expectEqual(@as(usize, 2), std.mem.count(u8, try sentText(sent, &buf), esc));

    app.now = 6000;
    try app.forward("\x1b");
    try app.forward("a");
    app.now = 6100;
    try app.forward("\x1b");
    try std.testing.expectEqual(@as(usize, 2), std.mem.count(u8, try sentText(sent, &buf), esc));

    app.now = 9000;
    try app.forward("\x1b");
    try std.testing.expectEqual(@as(usize, 2), std.mem.count(u8, try sentText(sent, &buf), esc));

    // a working Claude in another pane of the window: this pane is no Claude's, its esc goes at once
    win.agent_pane = 99;
    app.clearReportSaid();
    try app.forward("\x1b");
    try std.testing.expectEqual(@as(usize, 3), std.mem.count(u8, try sentText(sent, &buf), esc));
    try std.testing.expect(app.report_said == null);
}

test "settling the need whose card is open opens the next need's card, and the last one closes it with the pick still in Making's needs-you list" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    const head =
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"alpha","status":"doing","phase":"building"},
        \\{"id":5,"repo":"arena","title":"shipped","status":"done"}],"needs_you":[
    ;
    const tried = "{\"id\":\"try:5\",\"kind\":\"try\",\"ticket\":5,\"repo\":\"arena\",\"text\":\"#5 arena  to try\",\"actions\":[]}";
    const ask = "{\"id\":\"ask:9\",\"kind\":\"ask\",\"ticket\":9,\"repo\":\"arena\",\"text\":\"#9 arena  asks: Which?\",\"actions\":[]}";
    const tail =
        \\],"plan":{"now":[{"ticket":1,"repo":"arena","title":"alpha","state":"building"}],"next":[],"goals":[],
        \\"made":[{"ticket":5,"repo":"arena","short":"shipped","verdict":"works"}],
        \\"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    ;
    var app = try tryApp(sent, head ++ tried ++ "," ++ ask ++ tail);
    defer app.pending.deinit(std.testing.allocator);
    defer app.detail_asked.deinit(std.testing.allocator);
    defer app.detail.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    app.roles = @import("parts.zig").roles();
    app.home = draw_test.inNeeds();
    const view = &app.home.?;
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    view.plan_pick = sheet.pickRange(.rail).?.first;
    try app.homeKey(" ");
    try std.testing.expectEqual(@as(?u32, 5), view.detail);

    try plan_ctl.setBoard(&app, head ++ ask ++ tail);
    try std.testing.expectEqual(@as(?u32, 9), view.detail);
    try std.testing.expectEqual(tabs.Tab.making, view.tab);

    try plan_ctl.setBoard(&app, head ++ tail);
    try std.testing.expectEqual(@as(?u32, null), view.detail);
    try std.testing.expectEqual(tabs.Tab.making, view.tab);
    try std.testing.expect(view.deep);
}

test "settling the last need puts the plan back on the needs-you line it went into from, every other tab's place kept" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    const head =
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"alpha","status":"doing","phase":"building"},
        \\{"id":5,"repo":"arena","title":"shipped","status":"done"}],"needs_you":[
    ;
    const tried = "{\"id\":\"try:5\",\"kind\":\"try\",\"ticket\":5,\"repo\":\"arena\",\"text\":\"#5 arena  to try\",\"actions\":[]}";
    const tail =
        \\],"plan":{"now":[{"ticket":1,"repo":"arena","title":"alpha","state":"building"}],"next":[],"goals":[],
        \\"made":[{"ticket":5,"repo":"arena","short":"shipped","verdict":"works"}],
        \\"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    ;
    var app = try tryApp(sent, head ++ tried ++ tail);
    defer app.pending.deinit(std.testing.allocator);
    defer app.detail_asked.deinit(std.testing.allocator);
    defer app.detail.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    app.roles = @import("parts.zig").roles();
    const view = &app.home.?;
    view.focus = .plan;
    view.tab = .making;
    view.want_pick = 2;
    view.made_pick = 3;
    plan_ctl.pickNeedsOnOpen(&app);
    const on_line = view.plan_pick;
    try app.homeKey("\r");
    try std.testing.expect(view.deep);
    try app.homeKey(" ");
    try std.testing.expectEqual(@as(?u32, 5), view.detail);

    try plan_ctl.setBoard(&app, head ++ tail);
    try std.testing.expectEqual(@as(?u32, null), view.detail);
    try std.testing.expect(!view.deep);
    try std.testing.expectEqual(on_line, view.plan_pick);
    try std.testing.expectEqual(tabs.Tab.making, view.tab);
    try std.testing.expectEqual(@as(usize, 2), view.want_pick);
    try std.testing.expectEqual(@as(usize, 3), view.made_pick);
}

test "settling the need whose card is open with a drive need next closes the card and does not jump to Making's first goal" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    const head =
        \\{"tickets":[
        \\{"id":1,"repo":"arena","title":"alpha","status":"doing","phase":"building"},
        \\{"id":5,"repo":"arena","title":"shipped","status":"done"}],"needs_you":[
    ;
    const tried = "{\"id\":\"try:5\",\"kind\":\"try\",\"ticket\":5,\"repo\":\"arena\",\"text\":\"#5 arena  to try\",\"actions\":[]}";
    const drive = "{\"id\":\"drive:14\",\"kind\":\"drive\",\"ticket\":14,\"repo\":\"\",\"text\":\"landed\",\"actions\":[]}";
    const tail =
        \\],"plan":{"now":[{"ticket":1,"repo":"arena","title":"alpha","state":"building"}],"next":[],"goals":[],
        \\"made":[{"ticket":5,"repo":"arena","short":"shipped","verdict":"works"}],
        \\"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    ;
    var app = try tryApp(sent, head ++ tried ++ "," ++ drive ++ tail);
    defer app.pending.deinit(std.testing.allocator);
    defer app.detail_asked.deinit(std.testing.allocator);
    defer app.detail.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    app.roles = @import("parts.zig").roles();
    app.home = draw_test.inNeeds();
    const view = &app.home.?;
    var sheet: sheets.Sheet = undefined;
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    view.plan_pick = sheet.pickRange(.rail).?.first;
    try app.homeKey(" ");
    try std.testing.expectEqual(@as(?u32, 5), view.detail);

    try plan_ctl.setBoard(&app, head ++ drive ++ tail);
    try std.testing.expectEqual(tabs.Tab.making, view.tab);
    try std.testing.expectEqual(@as(?u32, null), view.detail);
    try std.testing.expectEqual(@as(?u32, null), view.claude);
}

test "a card's open interview lists its questions and y answers it as the Your move row's y does" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    app.term_w = 80;
    app.view_w = 80;
    app.view_h = 24;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"backlog":[
        \\{"id":4,"repo":"tlon","title":"d","status":"backlog","ask":{"id":9,"question":"Two things","options":[]}}
        \\],"needs_you":[{"id":"ask:9","kind":"ask","ticket":4,"repo":"tlon","text":"#4 tlon  asks: Two things\n1. Which?: A (recommended) · B. Risks: none\n2. When?: now · later (recommended). Risks: none",
        \\"actions":[{"key":"y","label":"take every recommended","argv":["babylon","call","answer_ask","{}"]},{"key":"c","label":"in words","argv":["babylon","answer","9","--words"],"needs":"words"}]}]}
    );
    defer app.board.?.deinit();
    app.home = .{ .detail = 4 };

    var head: App.CardHead = undefined;
    modal_ctl.modalHead(&app, app.cardById(4).?, 70, true, &head);
    var questions: usize = 0;
    for (head.lines[0..head.n]) |line| questions += @intFromBool(std.mem.indexOf(u8, line, "(recommended)") != null);
    try std.testing.expectEqual(@as(usize, 2), questions);

    var buttons: [16]App.ModalButton = undefined;
    var all: usize = 0;
    for (modal_ctl.modalButtons(&app, &buttons)) |b| all += @intFromBool(b.action == .take_all);
    try std.testing.expectEqual(@as(usize, 1), all);

    try modal_ctl.modalKey(&app, "y");
    var got: [512]u8 = undefined;
    const len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(std.mem.indexOf(u8, got[0..len], "'answer_ask'") != null);
    try std.testing.expect(app.flying("ask:9", 4) != null);

    // the card stays, saying it is sending, until babylon takes the answer
    try std.testing.expectEqual(@as(?u32, 4), app.home.?.detail);
    modal_ctl.modalHead(&app, app.cardById(4).?, 70, true, &head);
    var sending = false;
    for (head.lines[0..head.n]) |line| sending = sending or std.mem.indexOf(u8, line, "sending…") != null;
    try std.testing.expect(sending);

    try plan_ctl.setBoard(&app,
        \\{"tickets":[],"backlog":[{"id":4,"repo":"tlon","title":"d","status":"backlog"}],"needs_you":[]}
    );
    try std.testing.expectEqual(@as(?u32, null), app.home.?.detail);
}

test "an interview's answer babylon does not take is said on the card, the picks kept, and ⏎ sends them again" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.deinit();
    app.term_w = 80;
    app.view_w = 80;
    app.view_h = 24;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"backlog":[
        \\{"id":4,"repo":"tlon","title":"d","status":"backlog","ask":{"id":9,"question":"Two things","options":[]}}
        \\],"needs_you":[{"id":"ask:9","kind":"ask","ticket":4,"repo":"tlon","text":"#4 tlon  asks: Two things\n1. Which?: A (recommended) · B. Risks: none",
        \\"question_list":[{"question":"Which?","options":["A","B"],"recommend":1}],
        \\"actions":[{"key":"y","label":"take every recommended","argv":["babylon","call","answer_ask","{}"]}]}]}
    );
    app.home = .{ .detail = 4 };
    try modal_ctl.modalKey(&app, "2");
    try modal_ctl.modalKey(&app, "\r");
    app.now += App.flight_ms;
    app.landFlights();

    try std.testing.expectEqual(@as(?u32, 4), app.home.?.detail);
    var head: App.CardHead = undefined;
    modal_ctl.modalHead(&app, app.cardById(4).?, 70, true, &head);
    var said = false;
    for (head.lines[0..head.n]) |line| said = said or std.mem.indexOf(u8, line, "✗ not sent: no answer from babylon") != null;
    try std.testing.expect(said);

    try modal_ctl.modalKey(&app, "\r");
    var got: [2048]u8 = undefined;
    const len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expectEqual(@as(usize, 2), std.mem.count(u8, got[0..len], "[2]"));
}

test "an option digit's answer babylon does not take is said on the card, and the same digit sends it again" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.deinit();
    app.term_w = 80;
    app.view_w = 80;
    app.view_h = 24;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":4,"repo":"tlon","title":"d","status":"doing","ask":{"id":9,"question":"Which?","options":["x","y"]}}],
        \\"needs_you":[{"id":"ask:9","kind":"ask","ticket":4,"repo":"tlon","text":"t",
        \\"actions":[{"key":"1","label":"x","argv":["babylon","answer","9","1"]},{"key":"2","label":"y","argv":["babylon","answer","9","2"]}]}]}
    );
    app.home = .{ .detail = 4 };
    try modal_ctl.modalKey(&app, "2");

    try std.testing.expectEqual(@as(?u32, 4), app.home.?.detail);
    var head: App.CardHead = undefined;
    modal_ctl.modalHead(&app, app.cardById(4).?, 70, true, &head);
    var sending = false;
    for (head.lines[0..head.n]) |line| sending = sending or std.mem.indexOf(u8, line, "sending…") != null;
    try std.testing.expect(sending);

    app.now += App.flight_ms;
    app.landFlights();
    try std.testing.expectEqual(@as(?u32, 4), app.home.?.detail);
    modal_ctl.modalHead(&app, app.cardById(4).?, 70, true, &head);
    var said = false;
    for (head.lines[0..head.n]) |line| said = said or std.mem.indexOf(u8, line, "✗ not sent: no answer from babylon") != null;
    try std.testing.expect(said);

    try modal_ctl.modalKey(&app, "2");
    var got: [2048]u8 = undefined;
    const len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expectEqual(@as(usize, 2), std.mem.count(u8, got[0..len], "'answer' '9' '2'"));
}

test "an interview on a card is answered question by question: picks by digit, focus by Tab, the rest as recommended" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    app.term_w = 80;
    app.view_w = 80;
    app.view_h = 30;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"backlog":[
        \\{"id":4,"repo":"tlon","title":"d","status":"backlog","ask":{"id":9,"question":"Three things","options":[]}}
        \\],"needs_you":[{"id":"ask:9","kind":"ask","ticket":4,"repo":"tlon","text":"#4 tlon  asks: Three things\n1. A?\n2. B?\n3. C?",
        \\"question_list":[{"question":"A?","options":["x","y","z"],"recommend":1},{"question":"B?","options":["x","y","z"],"recommend":3},{"question":"C?","options":["x","y","z"],"recommend":1}],
        \\"actions":[{"key":"y","label":"take every recommended","argv":["babylon","call","answer_ask","{}"]},{"key":"c","label":"in words","argv":["babylon","answer","9","--words"],"needs":"words"}]}]}
    );
    defer app.board.?.deinit();
    app.home = .{ .detail = 4 };

    try modal_ctl.modalKey(&app, "2");
    try modal_ctl.modalKey(&app, "\t");
    try modal_ctl.modalKey(&app, "\t");
    try modal_ctl.modalKey(&app, "3");
    var head: App.CardHead = undefined;
    modal_ctl.modalHead(&app, app.cardById(4).?, 70, true, &head);
    var changed = false;
    for (head.lines[0..head.n]) |line| changed = changed or std.mem.indexOf(u8, line, "2 changed from recommended") != null;
    try std.testing.expect(changed);

    // a click on a line of the focused question's option picks it as its digit does
    var buttons: [48]App.ModalButton = undefined;
    const click = for (modal_ctl.modalButtons(&app, &buttons)) |b| {
        if (b.action == .answer and b.action.answer[0] == 2 and b.action.answer[1] == 1) break b;
    } else return error.TestUnexpectedResult;
    try modal_ctl.pressModal(&app, click.action);
    try modal_ctl.pressModal(&app, .{ .answer = .{ 0, 2 } });
    try modal_ctl.pressModal(&app, .{ .answer = .{ 2, 3 } });

    try modal_ctl.modalKey(&app, "\r");
    var got: [1024]u8 = undefined;
    const len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(std.mem.indexOf(u8, got[0..len], "choices") != null);
    try std.testing.expect(std.mem.indexOf(u8, got[0..len], "[2,3,3]") != null);
}

test "R on an open interview takes every recommended and sends, ahead of reopening an answered ask, and ⏎ before the last question only steps on" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    defer app.pending.deinit(std.testing.allocator);
    app.term_w = 110;
    app.view_w = 110;
    app.view_h = 40;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"backlog":[
        \\{"id":4,"repo":"tlon","title":"d","status":"backlog","ask":{"id":9,"question":"Two things","options":[]},"answered_asks":[{"id":3,"heading":"Earlier","answer":"yes"}]}
        \\],"needs_you":[{"id":"ask:9","kind":"ask","ticket":4,"repo":"tlon","text":"#4 tlon  asks: Two things\n1. A?\n2. B?",
        \\"question_list":[{"question":"A?","options":["x","y"],"recommend":1},{"question":"B?","options":["x","y"],"recommend":2}],
        \\"actions":[{"key":"y","label":"take every recommended","argv":["babylon","call","answer_ask","{\"id\":9,\"choices\":[1,2]}"]},{"key":"c","label":"in words","argv":["babylon","answer","9","--words"],"needs":"words"}]}]}
    );
    defer app.board.?.deinit();
    app.home = .{ .detail = 4 };

    // ⏎ on the first question goes to the second and sends nothing
    try modal_ctl.modalKey(&app, "\r");
    try std.testing.expectEqual(@as(u8, 1), app.home.?.q_pick);
    try std.testing.expect(app.flying("ask:9", 4) == null);

    try modal_ctl.modalKey(&app, "R");
    try std.testing.expect(app.flying("ask:9", 4) != null);
    var got: [1024]u8 = undefined;
    const len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(std.mem.indexOf(u8, got[0..len], "'answer_ask'") != null);
    try std.testing.expect(std.mem.indexOf(u8, got[0..len], "choices") != null);
    // R took every recommended and did not ask to reopen the earlier ask
    try std.testing.expectEqual(@as(?u32, null), app.home.?.reopening_ask);
}

test "each board read takes the machine's load and heat for the sparklines, one a bucket" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    defer app.deinit();
    app.epoch = 1000;
    try plan_ctl.setBoard(&app,
        \\{"tickets":[],"machine":{"load":20,"target":24,"temp":90}}
    );
    app.epoch = 1060;
    try plan_ctl.setBoard(&app,
        \\{"tickets":[],"machine":{"load":22,"target":24,"temp":95}}
    );
    try plan_ctl.setBoard(&app,
        \\{"tickets":[],"machine":{"target":24}}
    );
    try std.testing.expectEqualSlices(u32, &.{ 20, 20, 22 }, app.load_seen.items());
    try std.testing.expectEqualSlices(u32, &.{ 90, 90, 95 }, app.heat_seen.items());
}

fn refsApp() !App {
    var app = try tabsApp();
    app.board.?.deinit();
    app.board = try tickets.Board.parse(std.testing.allocator, tabs_board_with_goal);
    return app;
}

const tabs_board_with_goal =
    \\{"tickets":[
    \\{"id":1,"repo":"arena","title":"alpha","status":"doing","phase":"building"},
    \\{"id":2,"repo":"arena","title":"beta","status":"doing","phase":"building"},
    \\{"id":3,"repo":"arena","title":"loose","status":"todo","phase":"up_next"},
    \\{"id":4,"repo":"arena","title":"a step","status":"todo","epic_id":9},
    \\{"id":9,"repo":"arena","title":"A goal","status":"todo"},
    \\{"id":5,"repo":"arena","title":"shipped","status":"done"}],"plan":{"now":[
    \\{"ticket":1,"repo":"arena","title":"alpha","state":"building"},
    \\{"ticket":2,"repo":"arena","title":"beta","state":"building"}],"next":[],
    \\"goals":[{"epic":9,"title":"A goal","total":2,"landed":0,"steps":[{"ticket":4,"state":"todo"}]}],
    \\"made":[{"ticket":5,"repo":"arena","short":"shipped","verdict":"works"}],
    \\"landed_today":{"count":0,"newest":[]},"not_planned":{"count":1,"follow_ups":0,"by_repo":{"arena":1}}}}
;

/// Draws `text` as a window's row at (`x`, `y`) in the grab, as a frame would.
fn drawnRow(app: *App, x: u16, y: u16, text: []const u8) !void {
    app.grab.begin();
    app.grab.pane(.{ .x = 0, .y = 0, .w = 190, .h = 38 });
    try app.grab.row(std.testing.allocator, x, y, text, null);
}

test "a ref inside a row is what the pointer rests on and a click goes to, ahead of the row" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try refsApp();
    app.io = std.testing.io;
    app.tmux_in = sent;
    defer app.pending.deinit(std.testing.allocator);
    defer app.detail_asked.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    defer app.grab.deinit(std.testing.allocator);
    app.side_folded = true;
    app.now = 1000;
    app.board_dir = "arena-test-board";
    defer app.board_dir = null;
    const view = &app.home.?;
    var fs: sheets.Sheet = undefined;
    _ = plan_ctl.planSheet(&app, &fs);
    const lay = draw_tabs.makingLayout(&app, &fs).?;
    const y = lay.list.y + 1;
    try drawnRow(&app, lay.list.x + 2, y, "waits on #2 · goal ◆ #9");

    app.hoverLook(.{ .code = 35, .x = lay.list.x + 2 + 10, .y = y, .release = false });
    try std.testing.expectEqual(@as(?App.Look, .{ .ticket = 2 }), app.look_rest);
    app.hoverLook(.{ .code = 35, .x = lay.list.x + 2 + 2, .y = y, .release = false });
    try std.testing.expect(!std.meta.eql(app.look_rest, @as(?App.Look, .{ .ticket = 2 })));

    app.hoverLook(.{ .code = 35, .x = lay.list.x + 2 + 19, .y = y, .release = false });
    try std.testing.expectEqual(@as(?App.Look, .{ .goal = 9 }), app.look_rest);

    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 0, .x = lay.list.x + 2 + 10, .y = y, .release = false }));
    try std.testing.expectEqual(@as(?u32, 2), view.detail);
    view.detail = null;

    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 0, .x = lay.list.x + 2 + 19, .y = y, .release = false }));
    try std.testing.expectEqual(tabs.Tab.making, view.tab);
    try std.testing.expectEqual(@as(u32, 9), view.making_goal);
}

test "# puts the keys on a ref, # again on the next, ⏎ goes to it, and esc lets go" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try refsApp();
    app.io = std.testing.io;
    app.tmux_in = sent;
    defer app.pending.deinit(std.testing.allocator);
    defer app.detail_asked.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    defer app.grab.deinit(std.testing.allocator);
    app.side_folded = true;
    app.board_dir = "arena-test-board";
    defer app.board_dir = null;
    const view = &app.home.?;
    try drawnRow(&app, 4, 5, "waits on #2 · goal ◆ #9");
    try plan_ctl.planKey(&app, "#");
    try std.testing.expectEqual(@as(?usize, 0), app.ref_on);
    try plan_ctl.planKey(&app, "#");
    try std.testing.expectEqual(@as(?usize, 1), app.ref_on);
    try plan_ctl.planKey(&app, "\x1b");
    try std.testing.expectEqual(@as(?usize, null), app.ref_on);
    try plan_ctl.planKey(&app, "#");
    try plan_ctl.planKey(&app, " ");
    try std.testing.expectEqual(@as(?App.Look, .{ .ticket = 2 }), app.look);
    try plan_ctl.planKey(&app, "\r");
    try std.testing.expectEqual(@as(?usize, null), app.ref_on);
    try std.testing.expectEqual(@as(?u32, 2), view.detail);
    view.detail = null;
    try plan_ctl.planKey(&app, "#");
    try plan_ctl.planKey(&app, "#");
    try plan_ctl.planKey(&app, " ");
    try std.testing.expectEqual(@as(?App.Look, .{ .goal = 9 }), app.look);
    try plan_ctl.planKey(&app, "\r");
    try std.testing.expectEqual(tabs.Tab.making, view.tab);
    try std.testing.expectEqual(@as(u32, 9), view.making_goal);
}

test "a ref drawn in an open card is hovered, clicked and reached by # and ⏎ as on the plan, the card changing to it" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app = try refsApp();
    app.io = std.testing.io;
    app.tmux_in = sent;
    defer app.pending.deinit(std.testing.allocator);
    defer app.detail_asked.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    defer app.grab.deinit(std.testing.allocator);
    app.board_dir = "arena-test-board";
    defer app.board_dir = null;
    const view = &app.home.?;
    view.detail = 1;
    try drawnRow(&app, 4, 5, "waits #2 · goal ◆ #9");

    app.hoverLook(.{ .code = 35, .x = 4 + 7, .y = 5, .release = false });
    try std.testing.expectEqual(@as(?App.Look, .{ .ticket = 2 }), app.look_rest);

    try modal_ctl.modalKey(&app, "#");
    try modal_ctl.modalKey(&app, "\r");
    try std.testing.expectEqual(@as(?u32, 2), view.detail);

    view.detail = 1;
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 0, .x = 4 + 7, .y = 5, .release = false }));
    try std.testing.expectEqual(@as(?u32, 2), view.detail);

    view.detail = 1;
    try std.testing.expect(try mouse.homeMouse(&app, .{ .code = 0, .x = 4 + 18, .y = 5, .release = false }));
    try std.testing.expectEqual(@as(?u32, null), view.detail);
    try std.testing.expectEqual(@as(u32, 9), view.making_goal);
}

test "# is a ref key on every tab, the Machine tab's R staying its shell action, and the foot names it" {
    var app = try refsApp();
    defer app.board.?.deinit();
    defer app.grab.deinit(std.testing.allocator);
    app.side_folded = true;
    try drawnRow(&app, 4, 5, "waits on #2");
    var keys_buf: [16]keybar.Key = undefined;
    for ([_]tabs.Tab{ .making, .machine }) |tab| {
        plan_ctl.showTab(&app, tab);
        app.ref_on = null;
        try std.testing.expect(hasFootKey(draw_tabs.keysOf(&app, null, app.home.?, &keys_buf), "#", "refs"));
        try plan_ctl.planKey(&app, "#");
        try std.testing.expectEqual(@as(?usize, 0), app.ref_on);
        try std.testing.expect(hasFootKey(draw_tabs.keysOf(&app, null, app.home.?, &keys_buf), "⏎", "go to it"));
    }
    app.grab.begin();
    app.ref_on = null;
    try plan_ctl.planKey(&app, "#");
    try std.testing.expectEqual(@as(?usize, null), app.ref_on);
}

fn hasFootKey(foot: []const keybar.Key, key: []const u8, label: []const u8) bool {
    for (foot) |k| if (std.mem.eql(u8, k.key, key) and std.mem.eql(u8, k.label, label)) return true;
    return false;
}

test "a ref in a Claude pane's own text is not hovered" {
    var app = try refsApp();
    defer app.board.?.deinit();
    defer app.grab.deinit(std.testing.allocator);
    app.side_folded = true;
    app.now = 1000;
    app.grab.begin();
    app.grab.pane(.{ .x = 0, .y = 0, .w = 190, .h = 38 });
    app.grab.programText();
    try app.grab.row(std.testing.allocator, 4, 5, "fixes #2", null);
    app.hoverLook(.{ .code = 35, .x = 4 + 7, .y = 5, .release = false });
    try std.testing.expectEqual(@as(?App.Look, null), app.look_rest);
}

test "esc in a card's withdraw prompt cancels it while a ref is picked" {
    var app = try refsApp();
    defer app.board.?.deinit();
    defer app.grab.deinit(std.testing.allocator);
    app.side_folded = true;
    app.now = 1000;
    app.home.?.detail = 1;
    app.home.?.withdrawing = true;
    app.ref_on = 0;
    try modal_ctl.modalKey(&app, "\x1b");
    try std.testing.expect(!app.home.?.withdrawing);
}

test "a pick by ticket number on a ticket of a folded goal opens that goal and lands on the ticket" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.term_w = 200;
    app.view_w = 200;
    app.view_h = 40;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":4,"repo":"arena","title":"a","status":"todo","epic_id":8},{"id":5,"repo":"arena","title":"b","status":"todo","epic_id":9}],"plan":{"now":[],"next":[],
        \\"goals":[{"epic":8,"title":"A","total":1,"landed":0,"steps":[{"ticket":4,"state":"todo"}]},{"epic":9,"title":"B","total":1,"landed":0,"steps":[{"ticket":5,"state":"todo"}]}],
        \\"made":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer app.board.?.deinit();
    app.home = .{ .focus = .plan };
    const view = &app.home.?;
    var sheet: sheets.Sheet = undefined;
    try plan_ctl.planKey(&app, "\r");
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try std.testing.expectEqual(@as(usize, 2), sheet.span(.rail).len);
    try std.testing.expect(plan_ctl.pickPlanTicket(&app, 5));
    try std.testing.expect(view.deep);
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try std.testing.expectEqual(@as(?u32, 5), sheet.picked(view.plan_pick).?.ticket);
    try std.testing.expectEqual(sheets.Kind.entry, sheet.picked(view.plan_pick).?.kind);
}

fn twoGoalsApp() !App {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.term_w = 200;
    app.view_w = 200;
    app.view_h = 40;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":4,"repo":"arena","title":"a","status":"todo","epic_id":8},{"id":5,"repo":"arena","title":"b","status":"todo","epic_id":9}],"plan":{"now":[],"next":[],
        \\"goals":[{"epic":8,"title":"A","total":1,"landed":0,"steps":[{"ticket":4,"state":"todo"}]},{"epic":9,"title":"B","total":1,"landed":0,"steps":[{"ticket":5,"state":"todo"}]}],
        \\"made":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    app.home = .{ .focus = .plan };
    return app;
}

test "⏎ on a goal's head opens it when it is folded and folds it when it is open, the pick staying on the head" {
    var app = try twoGoalsApp();
    defer app.board.?.deinit();
    const eq = std.testing.expectEqual;
    const view = &app.home.?;
    var sheet: sheets.Sheet = undefined;
    try plan_ctl.planKey(&app, "\r");
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try eq(@as(usize, 2), sheet.span(.rail).len);
    try eq(@as(usize, 1), sheet.picked(view.plan_pick).?.part);
    try plan_ctl.planKey(&app, "\r");
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try eq(@as(usize, 3), sheet.span(.rail).len);
    try eq(sheets.Kind.group, sheet.picked(view.plan_pick).?.kind);
    try eq(@as(?u32, 8), sheet.picked(view.plan_pick).?.ticket);
    try plan_ctl.planKey(&app, "\r");
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try eq(@as(usize, 2), sheet.span(.rail).len);
    try eq(@as(?u32, 8), sheet.picked(view.plan_pick).?.ticket);
}

test "a click on a head's fold mark toggles it and picks it, one on its name only picks it, and one on the picked head's name toggles it" {
    var app = try twoGoalsApp();
    defer app.board.?.deinit();
    const eq = std.testing.expectEqual;
    const view = &app.home.?;
    var sheet: sheets.Sheet = undefined;
    try plan_ctl.planKey(&app, "\r");
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    const list = draw_tabs.makingLayout(&app, &sheet).?.list;
    // the heads are folded, each over its summary line and a gap: the second head is the fourth row
    try plan_ctl.planClick(&app, .{ .code = 0, .x = list.x + 2, .y = list.y + 4, .release = false });
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try eq(@as(usize, 3), sheet.span(.rail).len);
    try eq(@as(?u32, 9), sheet.picked(view.plan_pick).?.ticket);
    try eq(sheets.Kind.group, sheet.picked(view.plan_pick).?.kind);
    // the first head's name: picks it, folds nothing
    try plan_ctl.planClick(&app, .{ .code = 0, .x = list.x + 10, .y = list.y + 1, .release = false });
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try eq(@as(usize, 3), sheet.span(.rail).len);
    try eq(@as(?u32, 8), sheet.picked(view.plan_pick).?.ticket);
    // and again on the picked one's name: opens it
    try plan_ctl.planClick(&app, .{ .code = 0, .x = list.x + 10, .y = list.y + 1, .release = false });
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try eq(@as(usize, 4), sheet.span(.rail).len);
}

test "a jump to a ticket of a folded goal from Made, which has no folds of its own, lands on the ticket in Making's list" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.term_w = 200;
    app.view_w = 200;
    app.view_h = 40;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":4,"repo":"arena","title":"a","status":"doing","epic_id":8},{"id":5,"repo":"arena","title":"b","status":"doing","epic_id":9}],"plan":{"now":[{"ticket":4,"repo":"arena","title":"a","state":"building"},{"ticket":5,"repo":"arena","title":"b","state":"building"}],"next":[],
        \\"goals":[{"epic":8,"title":"A","total":1,"landed":0,"steps":[{"ticket":4,"state":"building"}]},{"epic":9,"title":"B","total":1,"landed":0,"steps":[{"ticket":5,"state":"building"}]}],
        \\"made":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer app.board.?.deinit();
    app.home = .{ .focus = .plan };
    const eq = std.testing.expectEqual;
    const view = &app.home.?;
    var sheet: sheets.Sheet = undefined;
    plan_ctl.showTab(&app, .made);
    try std.testing.expect(plan_ctl.pickPlanTicket(&app, 5));
    try eq(tabs.Tab.making, view.tab);
    try std.testing.expect(view.deep);
    try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
    try eq(@as(?u32, 5), sheet.picked(view.plan_pick).?.ticket);
    try eq(sheets.Kind.now, sheet.picked(view.plan_pick).?.kind);
}

test "a jump from Made to a landed step of a folded goal never reports success with the pick off the ticket" {
    var app: App = .{ .gpa = std.testing.allocator, .io = undefined, .tmux_in = undefined };
    app.term_w = 200;
    app.view_w = 200;
    app.view_h = 40;
    app.roles = @import("parts.zig").roles();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[{"id":4,"repo":"arena","title":"a","status":"todo","epic_id":8},{"id":5,"repo":"arena","title":"b","status":"todo","epic_id":9},{"id":6,"repo":"arena","title":"c","status":"done","epic_id":8}],"plan":{"now":[],"next":[],
        \\"goals":[{"epic":8,"title":"A","total":2,"landed":1,"steps":[{"ticket":4,"state":"todo"},{"ticket":6,"state":"landed"}]},{"epic":9,"title":"B","total":1,"landed":0,"steps":[{"ticket":5,"state":"todo"}]}],
        \\"made":[{"ticket":6,"short":"c","at":"2026-11-23T06:00:00Z","verdict":"untried"}],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
    );
    defer app.board.?.deinit();
    app.home = .{ .focus = .plan };
    const view = &app.home.?;
    var sheet: sheets.Sheet = undefined;
    plan_ctl.showTab(&app, .made);
    if (plan_ctl.pickPlanTicket(&app, 6)) {
        try std.testing.expect(plan_ctl.planSheet(&app, &sheet));
        try std.testing.expectEqual(@as(?u32, 6), sheet.picked(view.plan_pick).?.ticket);
    }
}

const lane_board =
    \\{"tickets":[{"id":2890,"repo":"arena","title":"the switch","status":"todo"}],"projects":[{"name":"Ficciones","repos":["arena"],"flow":"lanes"}],"plan":{"now":[],"goals":[],"lanes":[
    \\{"goal":1,"short":"fixes","title":"Fixes","fixes":true,"items":[],"fix":[]},
    \\{"goal":20,"short":"swimlanes","title":"swimlanes","place":1,"stop_after":2890,"landed":0,"total":4,
    \\ "fix":[{"ticket":2903,"repo":"arena","short":"a fix","role":"fix"}],
    \\ "items":[{"ticket":2873,"repo":"arena","short":"model","role":"build"},
    \\ {"ticket":2875,"repo":"arena","short":"planning","role":"prepare","try_first":true},
    \\ {"ticket":2890,"repo":"arena","short":"the switch","role":"waiting"}]},
    \\{"goal":10,"short":"nested","title":"nested","place":2,"landed":0,"total":1,"fix":[],
    \\ "items":[{"ticket":2840,"repo":"arena","short":"tree","role":"build"}]}]}}
;

/// An app on Want's lanes board with the pick at lane `lane`, place `index`; `sent` takes what
/// the keys send.
fn lanesApp(app: *App, sent: std.Io.File, lane: usize, index: usize) !void {
    try lanesAppOn(app, sent, lane_board, lane, index);
}

fn lanesAppOn(app: *App, sent: std.Io.File, board: []const u8, lane: usize, index: usize) !void {
    app.* = .{ .gpa = std.testing.allocator, .io = std.testing.io, .tmux_in = sent };
    app.term_w = 140;
    app.view_w = 140;
    app.view_h = 40;
    app.board = try tickets.Board.parse(std.testing.allocator, board);
    app.home = .{ .focus = .plan, .tab = .want };
    app.home.?.setLanePick(.{ .lane = lane, .index = index });
}

fn sentLane(key: []const u8, lane: usize, index: usize, want: []const u8) !void {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try lanesApp(&app, sent, lane, index);
    defer app.pending.deinit(std.testing.allocator);
    defer app.clearReportSaid();
    defer app.board.?.deinit();
    var got: [2048]u8 = undefined;
    try plan_ctl.planKey(&app, key);
    try expectSent(sent, &got, want);
}

test "J and K on a lane's card move it down and up its plan items through goal move" {
    try sentLane("J", 1, 3, "babylon goal move 2875 --at 3");
    try sentLane("K", 1, 3, "babylon goal move 2875 --at 1");
}

test "H and L on a card put it in the lane beside at the same place, and a fix item stays a fix" {
    try sentLane("L", 1, 2, "babylon goal put 2873 --in 10 --at 1");
    try sentLane("H", 2, 1, "babylon goal put 2840 --in 20 --at 1");
    try sentLane("L", 1, 1, "babylon goal put 2903 --in 10 --fix --at 1");
}

test "H and L on a lane's head move the lane through goal order, and the fixes lane stays first" {
    try sentLane("L", 1, 0, "babylon goal order 20 --at 2");
    try sentLane("H", 2, 0, "babylon goal order 10 --at 1");
}

test "t toggles try first through goal try-first" {
    try sentLane("t", 1, 3, "babylon goal try-first 2875 off");
    try sentLane("t", 1, 2, "babylon goal try-first 2873 on");
}

test "S puts the stop line after the picked item, and off on the item that is already the stop" {
    try sentLane("S", 1, 2, "babylon goal stop 20 --after 2873");
    try sentLane("S", 1, 4, "babylon goal stop 20 --off");
}

test "u after a lane move sends the move that puts it back, and says so in the foot" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try lanesApp(&app, sent, 1, 3);
    defer app.pending.deinit(std.testing.allocator);
    defer app.clearReportSaid();
    defer app.board.?.deinit();
    var got: [2048]u8 = undefined;
    try plan_ctl.planKey(&app, "J");
    try std.testing.expectEqualStrings("#2875 → 3 · u undo", app.report_said.?);
    app.home.?.setLanePick(.{ .lane = 1, .index = 3 });
    try plan_ctl.planKey(&app, "K");
    try plan_ctl.planKey(&app, "u");
    // two moves of one item in a row are put back to where the first began
    try expectSent(sent, &got, "babylon goal move 2875 --at 2");
    try std.testing.expect(app.lane_undo == null);
    try plan_ctl.planKey(&app, "u");
    try std.testing.expect(app.lane_undo == null);
}

fn droppedLane(from: sheets.LanePick, to: lane_ctl.Drop, want: []const u8) !void {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try lanesApp(&app, sent, from.lane, from.index);
    defer app.pending.deinit(std.testing.allocator);
    defer app.clearReportSaid();
    defer app.board.?.deinit();
    var got: [2048]u8 = undefined;
    try lane_ctl.drop(&app, from, to);
    try expectSent(sent, &got, want);
}

test "a card dropped on another place of its lane, on another lane or on a fix slot sends one command" {
    try droppedLane(.{ .lane = 1, .index = 2 }, .{ .card = .{ .lane = 1, .at = 3, .fix = false } }, "babylon goal move 2873 --at 3");
    try droppedLane(.{ .lane = 1, .index = 2 }, .{ .card = .{ .lane = 2, .at = 2, .fix = false } }, "babylon goal put 2873 --in 10 --at 2");
    try droppedLane(.{ .lane = 1, .index = 2 }, .{ .card = .{ .lane = 2, .at = 1, .fix = true } }, "babylon goal put 2873 --in 10 --fix --at 1");
}

test "a head dropped over another lane sends goal order, and a card dropped where it was sends nothing" {
    try droppedLane(.{ .lane = 1, .index = 0 }, .{ .head = 2 }, "babylon goal order 20 --at 2");
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try lanesApp(&app, sent, 1, 2);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    try lane_ctl.drop(&app, .{ .lane = 1, .index = 2 }, .{ .card = .{ .lane = 1, .at = 1, .fix = false } });
    try lane_ctl.drop(&app, .{ .lane = 1, .index = 0 }, .{ .head = 0 });
    try std.testing.expect(app.lane_undo == null);
}

test "a card dropped on its own lane's other slot sends goal put, so it changes slot" {
    try droppedLane(.{ .lane = 1, .index = 2 }, .{ .card = .{ .lane = 1, .at = 1, .fix = true } }, "babylon goal put 2873 --in 20 --fix --at 1");
    try droppedLane(.{ .lane = 1, .index = 1 }, .{ .card = .{ .lane = 1, .at = 2, .fix = false } }, "babylon goal put 2903 --in 20 --at 2");
}

const two_fixes_board =
    \\{"tickets":[],"projects":[{"name":"Ficciones","repos":["arena"],"flow":"lanes"}],"plan":{"now":[],"goals":[],"lanes":[
    \\{"goal":1,"short":"fixes","title":"Fixes","fixes":true,"items":[],"fix":[]},
    \\{"goal":20,"short":"swimlanes","title":"swimlanes","place":1,"landed":0,"total":4,
    \\ "fix":[{"ticket":2903,"repo":"arena","short":"a fix","role":"fix"}],
    \\ "items":[{"ticket":2873,"repo":"arena","short":"model","role":"build"},
    \\ {"ticket":2875,"repo":"arena","short":"planning","role":"prepare"}]},
    \\{"goal":10,"short":"nested","title":"nested","place":2,"landed":0,"total":3,
    \\ "fix":[{"ticket":2841,"repo":"arena","short":"one","role":"fix"},{"ticket":2842,"repo":"arena","short":"two","role":"fix"}],
    \\ "items":[{"ticket":2840,"repo":"arena","short":"tree","role":"build"}]}]}}
;

test "a card dropped on a fix slot lands at the place it was held over, and u puts it back where it was" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try lanesAppOn(&app, sent, two_fixes_board, 1, 2);
    defer app.pending.deinit(std.testing.allocator);
    defer app.clearReportSaid();
    defer app.board.?.deinit();
    var got: [4096]u8 = undefined;
    try lane_ctl.drop(&app, .{ .lane = 1, .index = 2 }, .{ .card = .{ .lane = 2, .at = 1, .fix = true } });
    try expectSent(sent, &got, "babylon goal put 2873 --in 10 --fix --at 1");
    try std.testing.expectEqual(@as(usize, 1), app.home.?.lanePick().index);
    try plan_ctl.planKey(&app, "u");
    try expectSent(sent, &got, "babylon goal put 2873 --in 20 --at 1");
}

test "a fix card moved to a lane that has two fixes goes to its place there, and u puts it back at its own" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try lanesAppOn(&app, sent, two_fixes_board, 1, 1);
    defer app.pending.deinit(std.testing.allocator);
    defer app.clearReportSaid();
    defer app.board.?.deinit();
    var got: [4096]u8 = undefined;
    try lane_ctl.drop(&app, .{ .lane = 1, .index = 1 }, .{ .card = .{ .lane = 2, .at = 2, .fix = true } });
    try expectSent(sent, &got, "babylon goal put 2903 --in 10 --fix --at 2");
    try std.testing.expectEqual(@as(usize, 2), app.home.?.lanePick().index);
    try plan_ctl.planKey(&app, "u");
    try expectSent(sent, &got, "babylon goal put 2903 --in 20 --fix --at 1");
}

test "a card held and let go over another lane's cell goes through dragTo and lanesDrop to goal put" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try lanesApp(&app, sent, 1, 2);
    defer app.pending.deinit(std.testing.allocator);
    defer app.clearReportSaid();
    defer app.board.?.deinit();
    const made = try std.testing.allocator.create(@import("model.zig").Session);
    made.* = .{ .id = 1, .order = 0 };
    try app.sessions.append(std.testing.allocator, made);
    defer {
        for (app.sessions.items) |s| app.destroySession(s);
        app.sessions.deinit(std.testing.allocator);
    }
    app.current = 1;
    const from: sheets.LanePick = .{ .lane = 1, .index = 2 };
    var cell: ?keys.Mouse = null;
    for (0..app.view_h) |y| for (0..app.term_w) |x| {
        const m: keys.Mouse = .{ .code = 0, .x = @intCast(x), .y = @intCast(y), .release = true };
        const to = draw_tabs.lanesDrop(&app, m, from) orelse continue;
        if (to == .card and to.card.lane == 2 and cell == null) cell = m;
    };
    app.drag = .{ .card = from };
    try mouse.dragTo(&app, cell orelse return error.NoCellOverLane);
    try std.testing.expect(app.drag == .none);
    var got: [2048]u8 = undefined;
    try expectSent(sent, &got, "babylon goal put 2873 --in 10 --at");
}

test "on the lanes board ⏎ goes to the picked item as it does on every list, and space opens its card" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try lanesApp(&app, sent, 1, 4);
    defer app.pending.deinit(std.testing.allocator);
    defer app.clearReportSaid();
    defer app.board.?.deinit();
    var got: [2048]u8 = undefined;
    try plan_ctl.planKey(&app, " ");
    var len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(std.mem.indexOf(u8, got[0..len], "'babylon' 'start' '2890'") == null);
    try plan_ctl.planKey(&app, "\r");
    len = try sent.readPositionalAll(std.testing.io, &got, 0);
    try std.testing.expect(std.mem.indexOf(u8, got[0..len], "'babylon' 'start' '2890'") != null);
}

test "x on a ticket whose Claude has a menard run going asks, and y cancels that run" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const sent = try tmp.dir.createFile(std.testing.io, "tmux", .{ .read = true });
    defer sent.close(std.testing.io);
    var app: App = undefined;
    try movesApp(&app, sent, .making);
    defer app.pending.deinit(std.testing.allocator);
    defer app.board.?.deinit();
    defer app.menard.deinit(std.testing.allocator);
    defer app.clearSentRefused();
    app.board.?.deinit();
    app.board = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[
        \\{"id":326,"repo":"arena","kind":"epic","title":"board","status":"doing"},
        \\{"id":760,"repo":"arena","title":"in a goal","status":"doing","epic_id":326,"claimed_by":"%7"}],
        \\"plan":{"goals":[{"epic":326,"title":"board","landed":0,"total":1,"steps":[{"ticket":760,"state":"doing"}]}]}}
    );
    app.epoch = 1000;
    var got: [4096]u8 = undefined;
    try tmp.dir.createDirPath(std.testing.io, "proj/arena/.worktrees/t760-in-a-goal");
    var root_buf: [std.fs.max_path_bytes]u8 = undefined;
    const root_len = try tmp.dir.realPath(std.testing.io, &root_buf);
    var proj_buf: [std.fs.max_path_bytes + 8]u8 = undefined;
    app.projects_dir = try std.fmt.bufPrint(&proj_buf, "{s}/proj", .{root_buf[0..root_len]});
    try pickTicket(&app, .step, 760);

    try plan_ctl.planDo(&app, "x");
    try std.testing.expect(app.asking == null);

    var run = menard_feed.Run{ .id = 41, .started = 880, .state = .running, .target_len = 3, .target = undefined };
    @memcpy(run.target[0..3], "e2e");
    try app.menard.append(std.testing.allocator, .{ .pane = 7, .at = 880, .kind = .quiet, .len = 0, .text = undefined, .run = run });

    try plan_ctl.planDo(&app, "x");
    var said: [240]u8 = undefined;
    try std.testing.expectEqualStrings("cancel run #41 (e2e, 2m)?  y cancel · n keep", plan_ctl.askingText(&app, &said).?);
    try app.homeKey("n");
    try std.testing.expect(std.mem.indexOf(u8, try sentText(sent, &got), "cancel") == null);

    try plan_ctl.planDo(&app, "x");
    try app.homeKey("y");
    var want_buf: [std.fs.max_path_bytes + 64]u8 = undefined;
    try expectSent(sent, &got, try std.fmt.bufPrint(&want_buf, "menard run --in {s}/arena/.worktrees/t760-in-a-goal cancel 41", .{app.projects_dir.?}));
    try std.testing.expectEqual(@as(u32, 41), app.cancelling);
    try app.sentRefused("no run");
    try std.testing.expectEqual(@as(u32, 0), app.cancelling);
}
