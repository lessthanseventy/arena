//! The lanes board's moves: each key and each drop is one `babylon goal …` command, and `u` sends
//! the one that puts it back while the foot offers it (docs/planning-lanes.md, "Commands").

const std = @import("std");
const app_mod = @import("app.zig");
const tickets = @import("board.zig");
const sheets = @import("plan.zig");
const App = app_mod.App;
const draw_lanes = @import("draw_lanes.zig");

/// How long a lane move can be put back, and the foot says so.
const undo_ms = 5000;

/// Where a drop lands.
pub const Drop = union(enum) {
    /// A card let go in lane `lane`: at place `at` (from 1) of its plan items, or in its fix slot.
    card: struct { lane: usize, at: usize, fix: bool },
    /// A lane head let go over lane `lane`.
    head: usize,
};

/// A place in a lane's two lists: from 1 in the fix slot or in the plan items.
const Spot = struct { fix: bool, at: usize };

pub fn spotOf(lane: tickets.Lane, index: usize) ?Spot {
    if (index == 0) return null;
    if (index <= lane.fix.len) return .{ .fix = true, .at = index };
    return .{ .fix = false, .at = index - lane.fix.len };
}

/// Runs `babylon <cmd>` and, when babylon takes it, says `said` in the foot with `u` to send
/// `undo`. Moves of one item in a row are put back to where the first began.
fn send(app: *App, ticket: u32, move: bool, cmd: []const u8, said: []const u8, put_back: []const u8) !bool {
    var argv: [10][]const u8 = undefined;
    argv[0] = "babylon";
    var n: usize = 1;
    var words = std.mem.tokenizeScalar(u8, cmd, ' ');
    while (words.next()) |word| : (n += 1) argv[n] = word;
    var refusal: [24]u8 = undefined;
    const id = std.fmt.bufPrint(&refusal, "lane:{d}", .{ticket}) catch return false;
    if (!try app.runNeed(id, argv[0..n])) return false;
    var keep = app.lane_undo;
    if (keep) |k| if (!(move and k.move and k.ticket == ticket and app.now < k.until)) {
        keep = null;
    };
    var line: [80]u8 = undefined;
    const foot = std.fmt.bufPrint(&line, "{s} · u undo", .{said}) catch said;
    app.clearReportSaid();
    app.report_said = try app.gpa.dupe(u8, foot);
    app.report_failed = false;
    app.report_until = app.now + undo_ms;
    app.next_undo = null;
    var next: App.LaneUndo = keep orelse .{ .ticket = ticket, .move = move, .len = put_back.len, .until = 0 };
    if (keep == null) @memcpy(next.cmd[0..put_back.len], put_back);
    next.until = app.report_until;
    app.lane_undo = next;
    app.dirty = true;
    return true;
}

/// Sends the command that puts the last lane move back while the foot offers it; false when
/// there is none.
pub fn undo(app: *App) !bool {
    const u = app.lane_undo orelse return false;
    app.lane_undo = null;
    if (app.now >= u.until) return false;
    try app.tellBabylon("babylon {s}", .{u.cmd[0..u.len]});
    app.clearReportSaid();
    app.report_said = try app.gpa.dupe(u8, "put back");
    app.report_failed = false;
    app.report_until = app.now + 1500;
    app.dirty = true;
    return true;
}

fn isKey(pressed: []const u8, names: []const []const u8) bool {
    return app_mod.anyKey(pressed, names);
}

/// `J` `K` `H` `L` `t` `S` and `u` on the lanes board; false for any other key.
pub fn key(app: *App, k: []const u8) !bool {
    const is = isKey;
    const view = &app.home.?;
    const lanes = app.board.?.planLanes();
    const pick = kept(app, view.lanePick());
    const lane = lanes[pick.lane];
    const item = sheets.laneItemAt(lane, pick.index);
    if (is(k, &.{"u"})) return undo(app);
    if (is(k, &.{ "J", "K" })) {
        const it = item orelse return true;
        const spot = spotOf(lane, pick.index).?;
        if (spot.fix) return true;
        const down = is(k, &.{"J"});
        if (if (down) spot.at >= lane.items.len else spot.at == 1) return true;
        const to = if (down) spot.at + 1 else spot.at - 1;
        var cmd: [64]u8 = undefined;
        var back: [64]u8 = undefined;
        var said: [48]u8 = undefined;
        const sent = try send(
            app,
            it.ticket,
            true,
            std.fmt.bufPrint(&cmd, "goal move {d} --at {d}", .{ it.ticket, to }) catch return true,
            std.fmt.bufPrint(&said, "#{d} → {d}", .{ it.ticket, to }) catch return true,
            std.fmt.bufPrint(&back, "goal move {d} --at {d}", .{ it.ticket, spot.at }) catch return true,
        );
        if (sent) view.setLanePick(.{ .lane = pick.lane, .index = if (down) pick.index + 1 else pick.index - 1 });
    } else if (is(k, &.{ "H", "L" })) {
        const right = is(k, &.{"L"});
        if (if (right) pick.lane + 1 >= lanes.len else pick.lane == 0) return true;
        const to = if (right) pick.lane + 1 else pick.lane - 1;
        if (item) |it| {
            const spot = spotOf(lane, pick.index).?;
            const there = lanes[to];
            var cmd: [80]u8 = undefined;
            var back: [80]u8 = undefined;
            var said: [48]u8 = undefined;
            const at = @min(spot.at, (if (spot.fix) there.fix.len else there.items.len) + 1);
            const mark = if (spot.fix) " --fix" else "";
            var tail: [32]u8 = undefined;
            const put = std.fmt.bufPrint(&tail, "{s} --at {d}", .{ mark, at }) catch return true;
            var tail_back: [32]u8 = undefined;
            const put_back = std.fmt.bufPrint(&tail_back, "{s} --at {d}", .{ mark, spot.at }) catch return true;
            const sent = try send(
                app,
                it.ticket,
                false,
                std.fmt.bufPrint(&cmd, "goal put {d} --in {d}{s}", .{ it.ticket, there.goal, put }) catch return true,
                std.fmt.bufPrint(&said, "#{d} → {s}", .{ it.ticket, there.name() }) catch return true,
                std.fmt.bufPrint(&back, "goal put {d} --in {d}{s}", .{ it.ticket, lane.goal, put_back }) catch return true,
            );
            if (sent) view.setLanePick(.{ .lane = to, .index = if (spot.fix) at else there.fix.len + at });
        } else {
            if (lane.fixes or lanes[to].fixes) return true;
            const want = lanes[to].place orelse return true;
            const was = lane.place orelse return true;
            var cmd: [64]u8 = undefined;
            var back: [64]u8 = undefined;
            var said: [48]u8 = undefined;
            const sent = try send(
                app,
                lane.goal,
                false,
                std.fmt.bufPrint(&cmd, "goal order {d} --at {d}", .{ lane.goal, want }) catch return true,
                std.fmt.bufPrint(&said, "{s} → lane {d}", .{ lane.name(), want }) catch return true,
                std.fmt.bufPrint(&back, "goal order {d} --at {d}", .{ lane.goal, was }) catch return true,
            );
            if (sent) view.setLanePick(.{ .lane = to, .index = 0 });
        }
    } else if (is(k, &.{"t"})) {
        const it = item orelse return true;
        const word = if (it.try_first) "off" else "on";
        const other = if (it.try_first) "on" else "off";
        var cmd: [64]u8 = undefined;
        var back: [64]u8 = undefined;
        var said: [48]u8 = undefined;
        _ = try send(
            app,
            it.ticket,
            false,
            std.fmt.bufPrint(&cmd, "goal try-first {d} {s}", .{ it.ticket, word }) catch return true,
            std.fmt.bufPrint(&said, "#{d} try first {s}", .{ it.ticket, word }) catch return true,
            std.fmt.bufPrint(&back, "goal try-first {d} {s}", .{ it.ticket, other }) catch return true,
        );
    } else if (is(k, &.{"S"})) {
        if (lane.fixes) return true;
        const off = if (item) |it| lane.stop_after == it.ticket else true;
        if (off and lane.stop_after == null) return true;
        var cmd: [64]u8 = undefined;
        var back: [64]u8 = undefined;
        var was: [24]u8 = undefined;
        var said: [48]u8 = undefined;
        const stop = if (off) "--off" else std.fmt.bufPrint(&was, "--after {d}", .{item.?.ticket}) catch return true;
        var prior: [24]u8 = undefined;
        const before = if (lane.stop_after) |m| std.fmt.bufPrint(&prior, "--after {d}", .{m}) catch return true else "--off";
        _ = try send(
            app,
            lane.goal,
            false,
            std.fmt.bufPrint(&cmd, "goal stop {d} {s}", .{ lane.goal, stop }) catch return true,
            std.fmt.bufPrint(&said, "{s} stop {s}", .{ lane.name(), if (off) "off" else "set" }) catch return true,
            std.fmt.bufPrint(&back, "goal stop {d} {s}", .{ lane.goal, before }) catch return true,
        );
    } else return false;
    app.dirty = true;
    return true;
}

/// A card or head `from` let go at `drop`: one command, none when it lands where it was.
pub fn drop(app: *App, from: sheets.LanePick, to: Drop) !void {
    const view = &app.home.?;
    const lanes = app.board.?.planLanes();
    const pick = kept(app, from);
    // a board that came in while the card was held may have fewer lanes: the pick is then no lane
    if (pick.lane >= lanes.len) return;
    const lane = lanes[pick.lane];
    switch (to) {
        .head => |over| {
            if (pick.index != 0 or lane.fixes or over >= lanes.len or over == pick.lane or lanes[over].fixes) return;
            const want = lanes[over].place orelse return;
            const was = lane.place orelse return;
            var cmd: [64]u8 = undefined;
            var back: [64]u8 = undefined;
            var said: [48]u8 = undefined;
            const sent = try send(
                app,
                lane.goal,
                false,
                std.fmt.bufPrint(&cmd, "goal order {d} --at {d}", .{ lane.goal, want }) catch return,
                std.fmt.bufPrint(&said, "{s} → lane {d}", .{ lane.name(), want }) catch return,
                std.fmt.bufPrint(&back, "goal order {d} --at {d}", .{ lane.goal, was }) catch return,
            );
            if (sent) view.setLanePick(.{ .lane = over, .index = 0 });
        },
        .card => |at| {
            const it = sheets.laneItemAt(lane, pick.index) orelse return;
            const spot = spotOf(lane, pick.index).?;
            if (at.lane >= lanes.len) return;
            const there = lanes[at.lane];
            const same = at.lane == pick.lane;
            const same_slot = same and at.fix == spot.fix;
            const slot_len = if (at.fix) there.fix.len else there.items.len;
            const place = @max(1, if (same_slot) @min(at.at, slot_len) else @min(at.at, slot_len + 1));
            if (same_slot and place == spot.at) return;
            var cmd: [80]u8 = undefined;
            var back: [80]u8 = undefined;
            var said: [48]u8 = undefined;
            var tail: [32]u8 = undefined;
            var tail_back: [32]u8 = undefined;
            const back_tail = std.fmt.bufPrint(&tail_back, "{s} --at {d}", .{ if (spot.fix) " --fix" else "", spot.at }) catch return;
            const sent = if (same_slot)
                try send(
                    app,
                    it.ticket,
                    true,
                    std.fmt.bufPrint(&cmd, "goal move {d} --at {d}", .{ it.ticket, place }) catch return,
                    std.fmt.bufPrint(&said, "#{d} → {d}", .{ it.ticket, place }) catch return,
                    std.fmt.bufPrint(&back, "goal move {d} --at {d}", .{ it.ticket, spot.at }) catch return,
                )
            else blk: {
                const put = std.fmt.bufPrint(&tail, "{s} --at {d}", .{ if (at.fix) " --fix" else "", place }) catch return;
                const words = if (same) (if (at.fix) "fix" else "plan") else there.name();
                break :blk try send(
                    app,
                    it.ticket,
                    false,
                    std.fmt.bufPrint(&cmd, "goal put {d} --in {d}{s}", .{ it.ticket, there.goal, put }) catch return,
                    std.fmt.bufPrint(&said, "#{d} → {s}", .{ it.ticket, words }) catch return,
                    std.fmt.bufPrint(&back, "goal put {d} --in {d}{s}", .{ it.ticket, lane.goal, back_tail }) catch return,
                );
            };
            if (!sent) return;
            const fix_after = if (same and !at.fix and spot.fix) there.fix.len - 1 else there.fix.len;
            const index = if (at.fix) place else fix_after + place;
            view.setLanePick(.{ .lane = at.lane, .index = index });
        },
    }
}

fn kept(app: *const App, pick: sheets.LanePick) sheets.LanePick {
    var span_buf: [draw_lanes.max_cols]usize = undefined;
    return sheets.laneKept(draw_lanes.spans(&app.board.?, &span_buf), pick);
}
