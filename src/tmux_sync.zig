//! arena's side of the tmux control-mode conversation: each line tmux sends, the replies to
//! what arena asked, and the lists of sessions and panes they rebuild the model from.
const std = @import("std");
const control = @import("control.zig");
const model = @import("model.zig");
const app_mod = @import("app.zig");
const App = app_mod.App;
const Pending = app_mod.Pending;
const Pane = model.Pane;
const Window = model.Window;
const Session = model.Session;
const Mark = model.Mark;
const Alert = model.Alert;
const Review = model.Review;
const mode_flags = model.mode_flags;
const mode_sets = model.mode_sets;
const max_reply = App.max_reply;
const max_share = app_mod.max_share;
const history_lines = app_mod.history_lines;
const stir_s = app_mod.stir_s;
const win_now = @import("win_now.zig");
const win_landing = @import("win_landing.zig");
const plan_ctl = @import("plan_ctl.zig");

/// tmux has no order of sessions to change, so arena keeps each one's place in an option on it.
const session_format = "#{{session_id}} #{{?@arena_order,#{{@arena_order}},-}} #{{?@arena_column,1,0}} #{{session_name}}";
/// A pane's @arena_claude, set by Claude Code's hooks, comes as its `Mark`'s number.
const claude_state = "#{{?#{{==:#{{@arena_claude}},background}},1,#{{?#{{==:#{{@arena_claude}},working}},2," ++
    "#{{?#{{==:#{{@arena_claude}},done}},3,#{{?#{{==:#{{@arena_claude}},waiting}},4," ++
    "#{{?#{{==:#{{@arena_claude}},stalled}},5,0}}}}}}}}}}";
/// A pane's @arena_review, set from its branch's code review, comes as its `Review`'s number.
const review_state = "#{{?#{{==:#{{@arena_review}},landed}},1,#{{?#{{==:#{{@arena_review}},reviewed}},2," ++
    "#{{?#{{==:#{{@arena_review}},queued}},3,#{{?#{{==:#{{@arena_review}},changes}},4,0}}}}}}}}";
const pane_format = "#{{session_id}} #{{window_id}} #{{pane_id}} #{{window_width}} #{{window_height}} " ++
    "#{{pane_left}} #{{pane_top}} #{{pane_width}} #{{pane_height}} #{{pane_active}} #{{window_active}} " ++
    claude_state ++ " #{{window_cell_width}} #{{window_cell_height}} #{{?@arena_width,#{{@arena_width}},0}} " ++
    review_state ++ " #{{?@arena_claude_since,#{{@arena_claude_since}},0}} " ++
    "#{{?@arena_claude_tokens,#{{@arena_claude_tokens}},0}} #{{?@arena_claude_at,#{{@arena_claude_at}},0}} " ++
    "#{{?@arena_claude_took,#{{@arena_claude_took}},0}} #{{?@arena_claude_ctx,#{{@arena_claude_ctx}},0}} " ++
    "#{{?@arena_claude_stirred,#{{@arena_claude_stirred}},0}} #{{?window_bell_flag,2,#{{?window_activity_flag,1,0}}}} " ++
    "#{{window_index}} " ++
    "#{{@arena_claude_doing}}\t#{{@arena_claude_prompt}}\t#{{@arena_claude_title}}\t#{{@arena_claude_said}}\t" ++
    "#{{@arena_claude_branch}}\t#{{@arena_claude_background}}\t#{{@arena_claude_agents}}\t#{{pane_current_path}}\t#{{window_name}}";

pub fn requestList(app: *App) !void {
    app.want_list = false;
    app.listing = true;
    try app.send(.sessions, "list-sessions -F '" ++ session_format ++ "'", .{});
    try app.send(.panes, "list-panes -a -F '" ++ pane_format ++ "'", .{});
}

pub fn onLine(app: *App, line: []u8) !void {
    const event = control.parse(line, if (app.in_block) app.guard.items else null);
    switch (event) {
        .begin => |open| {
            app.in_block = true;
            app.block_mine = open.mine;
            app.guard.clearRetainingCapacity();
            try app.guard.appendSlice(app.gpa, open.guard);
            app.block.clearRetainingCapacity();
        },
        .body => |body| if (app.block.items.len < max_reply) {
            try app.block.appendSlice(app.gpa, body);
            try app.block.append(app.gpa, '\n');
        },
        .end, .failed => {
            app.in_block = false;
            if (!app.block_mine) return;
            const kind: Pending = if (app.pending.items.len > 0) app.pending.orderedRemove(0) else .ignore;
            // tmux runs no more of a list once a command of it fails, as one on a pane
            // just gone does: what was asked of that pane after it gets no reply
            if (event == .failed) switch (kind) {
                .modes, .capture => |id| while (app.pending.items.len > 0) {
                    const rest = switch (app.pending.items[0]) {
                        .capture, .cursor => |next| next == id,
                        else => false,
                    };
                    if (!rest) break;
                    _ = app.pending.orderedRemove(0);
                },
                else => {},
            };
            app.unanswered_since = if (app.pending.items.len > 0) app.now else null;
            if (kind == .switched) return onSwitched(app, event == .failed);
            // what a failed command answers is tmux's error, not what was asked for
            if (event == .failed) {
                if (kind == .panes) app.listing = false;
                return;
            }
            try onReply(app, kind, app.block.items);
        },
        .output => |out| {
            const pane = app.paneById(out.pane) orelse return;
            app.plain.clearRetainingCapacity();
            const before = app.out.items.len;
            try pane.pass.feed(app.gpa, control.unescape(@constCast(out.data)), &app.out, &app.plain);
            if (app.out.items.len > max_reply) app.out.clearRetainingCapacity();
            if (app.out.items.len > before) app.asker = pane.id;
            if (pane.seed != .done) return;
            pane.feed(app.plain.items);
            app.dirty = true;
        },
        .changed => app.want_list = true,
        .window_selected => app.want_list = true,
        .session_changed => |id| onSessionChanged(app, id),
        .card => |id| try plan_ctl.showPlan(app, id),
        .planning => |id| try plan_ctl.showPlanning(app, id),
        .pane => |id| try app.openClaude(id),
        .holder => |id| try app.showHolder(id),
        .inbox => try app.showInbox(),
        .claudes => try win_now.open(app),
        .landing => try win_landing.open(app),
        .project => |name| try plan_ctl.showProject(app, name),
        .exit => {
            app.ended = true;
            app.quit = true;
        },
        .other => {},
    }
}

/// The strip of the session left slides out as the new one slides in. The new session's
/// panes are captured afresh: tmux sent arena none of their output while it was elsewhere.
pub fn onSessionChanged(app: *App, id: u32) void {
    const from = app.current;
    app.current = id;
    // a report with switches still unanswered may be one on the way to the last asked for
    if (app.heading == id or app.switches == 0) app.heading = null;
    if (from != null and from != id and app.motion) {
        const way: i32 = if (app.slide != 0) app.slide else blk: {
            const a = app.sessionIndex(from) orelse 0;
            const b = app.sessionIndex(id) orelse 0;
            break :blk if (b >= a) 1 else -1;
        };
        app.prev = from;
        app.yoff = way * @as(i32, app.view_h);
    }
    app.slide = 0;
    if (app.sessionById(id)) |s| for (s.wins.items) |win| for (win.panes.items) |pane| {
        pane.seed = .wanted;
    };
    app.want_list = true;
    app.dirty = true;
}

fn onReply(app: *App, kind: Pending, body: []const u8) !void {
    switch (kind) {
        .ignore, .switched => {},
        .column_kill => app.columnStarted(false, body),
        .column_keep => app.columnStarted(true, body),
        .sessions => try onSessions(app, body),
        .panes => try onPanes(app, body),
        // What the program set before arena was watching, which no capture shows: without
        // these a running editor would get no mouse and draw outside the alternate screen.
        .modes => |id| {
            const pane = app.paneById(id) orelse return;
            var flags = std.mem.tokenizeAny(u8, body, " \n");
            for (&pane.modes) |*set| set.* = std.mem.eql(u8, flags.next() orelse "0", "1");
        },
        .capture => |id| {
            const pane = app.paneById(id) orelse return;
            pane.stream.nextSlice("\x1bc");
            for (pane.modes, mode_sets) |set, sequence| if (set) pane.stream.nextSlice(sequence);
            // Every row is kept, blank ones too: the last screenful has to land as the screen.
            var lines = std.mem.splitScalar(u8, body[0..body.len -| 1], '\n');
            var first = true;
            while (lines.next()) |line| {
                if (!first) pane.stream.nextSlice("\r\n");
                first = false;
                pane.stream.nextSlice(line);
            }
            pane.stream.nextSlice("\x1b[0m");
            pane.seed = .done;
            app.dirty = true;
        },
        .cursor => |id| {
            const pane = app.paneById(id) orelse return;
            var it = std.mem.tokenizeAny(u8, body, " \n");
            const x = std.fmt.parseInt(u16, it.next() orelse return, 10) catch return;
            const y = std.fmt.parseInt(u16, it.next() orelse return, 10) catch return;
            var buf: [32]u8 = undefined;
            pane.stream.nextSlice(try std.fmt.bufPrint(&buf, "\x1b[{d};{d}H", .{ y + 1, x + 1 }));
            app.dirty = true;
        },
    }
}

pub fn onSessions(app: *App, body: []const u8) !void {
    var old = app.sessions;
    defer old.deinit(app.gpa);
    app.sessions = .empty;
    var lines = std.mem.tokenizeScalar(u8, body, '\n');
    while (lines.next()) |line| {
        const space = std.mem.indexOfScalar(u8, line, ' ') orelse continue;
        const id = std.fmt.parseInt(u32, line[1..space], 10) catch continue;
        const rest = line[space + 1 ..];
        const order_end = std.mem.indexOfScalar(u8, rest, ' ') orelse continue;
        const after = rest[order_end + 1 ..];
        const flag_end = std.mem.indexOfScalar(u8, after, ' ') orelse continue;
        const name = order_end + 1 + flag_end + 1;
        // A place is read once: after that arena's own is the newer, and a list asked for
        // before a move would put the old one back.
        const s = for (old.items, 0..) |known, i| {
            if (known.id == id) break old.swapRemove(i);
        } else blk: {
            const made = try app.gpa.create(Session);
            made.* = .{ .id = id, .order = std.fmt.parseInt(u32, rest[0..order_end], 10) catch std.math.maxInt(u32) };
            break :blk made;
        };
        app.gpa.free(s.name);
        s.name = try app.gpa.dupe(u8, rest[name..]);
        if (std.mem.eql(u8, after[0..flag_end], "1")) s.column = true;
        if (app.column_want) |want| if (want.session == id) {
            s.column = true;
        };
        try app.sessions.append(app.gpa, s);
    }
    for (old.items) |s| app.destroySession(s);
    std.sort.insertion(*Session, app.sessions.items, {}, struct {
        fn before(_: void, a: *Session, b: *Session) bool {
            if (a.unlisted() != b.unlisted()) return b.unlisted();
            // tmux lists sessions by name: with no place of their own, the oldest first
            return a.order < b.order or (a.order == b.order and a.id < b.id);
        }
    }.before);
    if (app.home) |*view| {
        const alone = app.orchestratorSession() == null;
        if (alone or app.sessionIndex(view.back) == null) view.back = null;
    }
    try app.toSide();
    if (app.orchestrating) if (app.orchestratorSession()) |at| {
        app.orchestrating = false;
        try app.sessionTo(at);
    };
}

/// Rebuilds every session's windows and panes from tmux's list, keeping the terminals of the
/// panes that are still there.
fn onPanes(app: *App, body: []const u8) !void {
    app.listing = false;
    var old_wins: std.ArrayList(*Window) = .empty;
    defer old_wins.deinit(app.gpa);
    var old_panes: std.ArrayList(*Pane) = .empty;
    defer old_panes.deinit(app.gpa);
    var focus_ids: std.ArrayList(?u32) = .empty;
    defer focus_ids.deinit(app.gpa);
    for (app.sessions.items) |s| {
        try focus_ids.append(app.gpa, if (s.focused()) |win| win.id else null);
        for (s.wins.items) |win| {
            try old_wins.append(app.gpa, win);
            try old_panes.appendSlice(app.gpa, win.panes.items);
            win.panes.clearRetainingCapacity();
        }
        s.wins.clearRetainingCapacity();
        s.focus = 0;
    }

    var lines = std.mem.tokenizeScalar(u8, body, '\n');
    while (lines.next()) |line| {
        var it = std.mem.tokenizeScalar(u8, line, ' ');
        var n: [24]u32 = undefined;
        for (&n, 0..) |*field, i| {
            const token = it.next() orelse break;
            field.* = std.fmt.parseInt(u32, token[@intFromBool(i < 3)..], 10) catch break;
        } else {
            const rest = it.rest();
            var tabs: usize = 0;
            const cut = for (rest, 0..) |c, i| {
                tabs += @intFromBool(c == '\t');
                if (tabs == std.enums.values(Window.Info).len) break i;
            } else rest.len;
            const info = rest[0..cut];
            const name = if (cut < rest.len) rest[cut + 1 ..] else "";
            const s = app.sessionById(n[0]) orelse continue;
            const last = s.wins.getLastOrNull();
            const win = if (last != null and last.?.id == n[1]) last.? else blk: {
                const win = for (old_wins.items, 0..) |known, i| {
                    if (known.id == n[1]) {
                        known.was = known.claude;
                        break old_wins.swapRemove(i);
                    }
                } else made: {
                    const made = try app.gpa.create(Window);
                    made.* = .{ .id = n[1] };
                    break :made made;
                };
                app.gpa.free(win.name);
                win.name = try app.gpa.dupe(u8, name);
                win.w = @intCast(n[3]);
                win.h = @intCast(n[4]);
                win.cell_w = @intCast(n[12]);
                win.cell_h = @intCast(n[13]);
                win.index = n[23];
                win.claude = .none;
                win.review = .none;
                win.stirring = false;
                win.alert = @fromBackingInt(@intCast(@min(n[22], @backingInt(Alert.bell))));
                try win.know(app.gpa, 0, 0, 0, 0, 0, "");
                // Read once: after that arena's own is the newer, and a list asked for
                // before a change would put the old one back.
                if (!win.listed) win.share = @intCast(@min(n[14], max_share));
                win.listed = true;
                if (n[10] == 1) s.focus = s.wins.items.len;
                try s.wins.append(app.gpa, win);
                break :blk win;
            };
            const pane = for (old_panes.items, 0..) |known, i| {
                if (known.id == n[2]) break old_panes.swapRemove(i);
            } else try Pane.create(app.gpa, app.io, n[2], @intCast(n[7]), @intCast(n[8]));
            pane.x = @intCast(n[5]);
            pane.y = @intCast(n[6]);
            const said: Mark = @fromBackingInt(@intCast(@min(n[11], @backingInt(Mark.stalled))));
            // between turns with a subagent of its at work is working: only a shell left running is not
            const stirring = n[21] != 0 and app.epoch - n[21] < stir_s;
            if (stirring) win.stirring = true;
            const claude: Mark = if (said == .background and stirring) .working else said;
            const agent = n[16] != 0 or claude != .none;
            if (agent and (!win.agent() or @backingInt(claude) > @backingInt(win.claude))) {
                try win.know(app.gpa, n[16], n[17], n[18], n[19], n[20], info);
                win.agent_pane = n[2];
            }
            if (@backingInt(claude) > @backingInt(win.claude)) win.claude = claude;
            const review = Review.of(n[15]);
            if (@backingInt(review) > @backingInt(win.review)) win.review = review;
            // tmux wraps a pane's history again at its new width; the copy here, fed in as
            // rows, cannot, so it is taken afresh.
            if (pane.term.cols != n[7] or pane.term.rows != n[8]) {
                try pane.term.resize(app.gpa, .{ .cols = @intCast(@max(1, n[7])), .rows = @intCast(@max(1, n[8])) });
                pane.seed = .wanted;
            }
            if (n[9] == 1) win.active = win.panes.items.len;
            try win.panes.append(app.gpa, pane);
        }
    }
    for (old_panes.items) |pane| pane.destroy(app.gpa);
    try app.tellColors();
    try app.frameSync();
    for (old_wins.items) |win| win.destroy(app.gpa);

    for (app.sessions.items, 0..) |s, i| {
        const follow = app.follow_active and s.id == app.current;
        if (!follow and i < focus_ids.items.len) if (focus_ids.items[i]) |id| for (s.wins.items, 0..) |win, at| {
            if (win.id == id) s.focus = at;
        };
        if (!s.placed) s.scroll = app.target(s);
        s.placed = true;
    }
    const held = plan_ctl.hold(app);
    try plan_ctl.syncWaiting(app);
    plan_ctl.putBack(app, held);
    try notify(app);
    app.follow_active = false;
    if (app.cur()) |s| try app.see(s);
    try settle(app);
    try app.takeColumn();
    if (app.cur()) |s| app.listed = app.listed or s.wins.items.len > 0;
    app.dirty = true;
}

/// Whether a Claude's change of state is a notice: it came to wait on the human's answer. A
/// finished turn is not, nor is a worker on its own background shell, nor a stalled one, which
/// babylon settles.
pub fn notifies(was: Mark, now: Mark) bool {
    return now != was and now == .waiting;
}

/// A desktop notification for each Claude come to wait on an answer since the list
/// before, other than the one in view: notify-send, where there is one, run by tmux, which
/// quotes the hook's text for the shell itself. One notice a pane: a later one replaces it.
fn notify(app: *App) !void {
    for (app.sessions.items) |s| for (s.wins.items) |win| {
        const was = win.was orelse continue;
        if (!notifies(was, win.claude)) continue;
        if (s.id == app.current and s.focused() == win) continue;
        // silent() by hand: the -t is for its formats
        try app.send(.ignore, "run-shell -b -t %{d} \"(command -v notify-send && notify-send -a arena " ++
            "--hint=string:x-canonical-private-synchronous:arena-%{d} -- " ++
            "#{{?@arena_claude_title,#{{q:@arena_claude_title}},#{{q:window_name}}}} #{{q:@arena_claude_doing}}) >/dev/null 2>&1; :\"", .{
            win.agent_pane,
            win.agent_pane,
        });
    };
}

/// Gives the orchestrator's window back to tmux's own sizing once arena is off its session, or
/// `always` as arena leaves.
pub fn releaseOrch(app: *App, always: bool) !void {
    const id = app.orch_sized orelse return;
    if (!always) if (app.cur()) |s| if (s.orchestrator()) return;
    app.orch_sized = null;
    // tmux sizes it itself from here, so the size asked before is asked again on the way back
    for (app.sessions.items) |s| for (s.wins.items) |win| if (win.id == id) {
        win.asked_w = 0;
        win.asked_h = 0;
    };
    try app.send(.ignore, "set-option -wu -t @{d} window-size", .{id});
}

/// Asks tmux to size the current session's windows to their columns, and for the screen of
/// every pane not yet captured. A window just asked to change size is captured after tmux
/// reports the new layout, at the size it will be drawn.
pub fn settle(app: *App) !void {
    const column = app.claudeColumn();
    if (app.column_sized) |was| if (column == null or column.?.win.id != was.id) {
        app.column_sized = null;
        for (app.sessions.items) |s| for (s.wins.items) |win| if (win.id == was.id) {
            win.asked_w = 0;
            win.asked_h = 0;
        };
        // with no client to size it, -A would give default-size: the old size is put back
        // a list stops at its first failed command and answers only those run: one send each, so
        // a window tmux no longer has leaves the entry of the second command alone
        try app.send(.ignore, "resize-window -t @{d} -x {d} -y {d}", .{ was.id, was.w, was.h });
        try app.send(.ignore, "set-option -wu -t @{d} window-size", .{was.id});
    };
    try releaseOrch(app, false);
    for (app.sessions.items) |s| {
        for (s.wins.items, 0..) |win, i| {
            const shown = if (column) |a| a.win == win else false;
            var rows = @max(1, app.view_h -| 1 -| app.winTop(s, i) -| app.winFoot(s, i));
            var cols = @max(1, app.colW(s, win) -| 2);
            if (shown) if (app.columnRect()) |rect| {
                rows = @max(1, rect.h -| 2);
                cols = @max(1, app_mod.detailWidth(app.columnRoom()).inner);
            };
            const fits = win.w == cols and win.h == rows;
            const asked = win.asked_w == cols and win.asked_h == rows;
            if ((s.id == app.current or shown) and !fits and !asked) {
                win.asked_w = cols;
                win.asked_h = rows;
                // arena's client sizes only windows of the session it is attached to
                if (s.id == app.current and s.orchestrator()) {
                    // tmux gives a window to the client last typed in: resize-window takes the
                    // orchestrator's from that, so another terminal attached to it leaves the column whole
                    app.orch_sized = win.id;
                    try app.send(.ignore, "resize-window -t @{d} -x {d} -y {d}", .{ win.id, cols, rows });
                } else if (s.id == app.current) {
                    try app.send(.ignore, "refresh-client -C @{d}:{d}x{d}", .{ win.id, cols, rows });
                } else {
                    if (app.column_sized == null) app.column_sized = .{ .id = win.id, .w = win.w, .h = win.h };
                    try app.send(.ignore, "resize-window -t @{d} -x {d} -y {d}", .{ win.id, cols, rows });
                }
                continue;
            }
            for (win.panes.items) |pane| {
                if (pane.seed != .wanted) continue;
                pane.seed = .asked;
                // One list, which tmux runs without reading the pane between: output it read
                // between the capture and the cursor would be drawn here at the wrong place.
                try app.send(.{ .modes = pane.id }, "display-message -p -t %{d} '" ++ mode_flags ++ "' ; " ++
                    "capture-pane -p -e -S -{d} -t %{d} ; " ++
                    "display-message -p -t %{d} '#{{cursor_x}} #{{cursor_y}}'", .{ pane.id, history_lines, pane.id, pane.id });
                try app.pending.append(app.gpa, .{ .capture = pane.id });
                try app.pending.append(app.gpa, .{ .cursor = pane.id });
            }
        }
    }
}

/// tmux answered a switch. Answered in order, the last answers the session last asked for:
/// refused, arena is going nowhere.
pub fn onSwitched(app: *App, refused: bool) void {
    app.switches -|= 1;
    if (refused and app.switches == 0) app.heading = null;
}
