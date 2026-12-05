//! Home's plan: its head, its columns and the boxes over them.
const std = @import("std");
const vt = @import("ghostty-vt");
const menu = @import("menu.zig");
const theme = @import("theme.zig");
const bench = @import("parts.zig");
const tickets = @import("board.zig");
const sheets = @import("plan.zig");
const goal_mod = @import("goal.zig");
const app_mod = @import("app.zig");
const model = @import("model.zig");
const draw = @import("draw.zig");
const win_session = @import("win_session.zig");
const keybar = @import("keybar.zig");
const App = app_mod.App;
const Window = model.Window;
const Writer = std.Io.Writer;
const Pen = draw.Pen;
const Cursor = draw.Cursor;
const What = draw.What;
const ink = draw.ink;
const cellCount = draw.cellCount;
const clip = draw.clip;
const clipMark = draw.clipMark;
const ago = draw.ago;
const heading = draw.heading;
const yours = draw.yours;
const fitted = draw.fitted;
const boxLine = draw.boxLine;
const chip = draw.chip;
const sayCut = draw.sayCut;
const rowHasText = draw.rowHasText;
const helpBox = draw.helpBox;
const autoOn = draw.autoOn;
const win_scope = @import("win_scope.zig");
const win_modal = @import("win_modal.zig");
const win_settings = @import("win_settings.zig");
const draw_tabs = @import("draw_tabs.zig");
const draw_swarm = @import("draw_swarm.zig");
const win_repos = @import("win_repos.zig");
const win_now = @import("win_now.zig");
const win_decided = @import("win_decided.zig");
const win_landing = @import("win_landing.zig");
const draw_strip = @import("draw_strip.zig");
const draw_prompt = @import("draw_prompt.zig");
const win_into = @import("win_into.zig");
const plan_ctl = @import("plan_ctl.zig");
const statusline = @import("statusline.zig");
const making = @import("making.zig");

const PlanHeadBufs = struct { auto: [96]u8, auto_pad: [112]u8, today: [64]u8, gauge: [32]u8, release: [48]u8, needs: [16]u8, decided: [24]u8, orch: [96]u8, restart: [64]u8, unpushed: [48]u8, claudes: [24]u8, auto_chips: statusline.Chips, machine_chips: statusline.Chips, today_chips: statusline.Chips };

/// The head's pieces, in order: the restart chip, the unpushed chip (only while a release is
/// built), auto, the machine, Your move, what is in flight, today, what was decided for the
/// human, the orchestrator and the menu.
const head_chip_restart = 0;
const head_chip_unpushed = 1;
const head_auto = 2;
const head_machine = 3;
const head_claudes = 5;
const head_decided = 7;
const head_orch = 8;
const head_menu = 9;

/// The machine in words, both of one width so nothing beside it moves as its load crosses its
/// cores; empty until the load is read. The numbers and what drives it are its peek's.
fn machinePiece(app: *const App) []const u8 {
    const load = app.load orelse return "";
    return if (load.over()) "◔ machine busy" else "◔ machine ok  ";
}

pub const auto_ask = "◐ turn off?";

/// Auto's switch as asking "turn off?" or as `plain`, both padded to the same width so the
/// pieces after it stay under the pointer between the two clicks.
pub fn autoPiece(buf: []u8, plain: []const u8, armed: bool) []const u8 {
    const text = if (armed) auto_ask else plain;
    const width = @max(cellCount(plain), cellCount(auto_ask));
    const pad = width - cellCount(text);
    if (text.len + pad > buf.len) return text;
    @memcpy(buf[0..text.len], text);
    @memset(buf[text.len..][0..pad], ' ');
    return buf[0 .. text.len + pad];
}

/// babylon's pause in auto's place in the head: safe to stop, or the first thing it waits on and
/// how many more; auto's settings say them all.
fn pausePiece(buf: []u8, pause: tickets.Pause) []const u8 {
    if (pause.safe) return "⏸ paused: safe to stop";
    if (pause.left.len == 0) return "⏸ pausing";
    if (pause.left.len == 1) return std.fmt.bufPrint(buf, "⏸ pausing: waits on {s}", .{pause.left[0]}) catch "⏸ pausing";
    return std.fmt.bufPrint(buf, "⏸ pausing: waits on {s} +{d}", .{ pause.left[0], pause.left.len - 1 }) catch "⏸ pausing";
}

/// Plan's head against its right edge: auto's switch, today's landings and what
/// needs the human, three cells apart, from cell `start` of the board's width, the head's own
/// words taking `left_w`; with less room it keeps auto and what needs the human, then auto alone.
/// While babylon cannot be reached the orchestrator's piece says so in every one of those, and
/// alone, cut at the edge, when none fits.
/// Auto says its tools slots when babylon gives them and the room is there.
const PlanHead = struct {
    pieces: [10]struct { text: []const u8, style: vt.Style, chips: ?*const statusline.Chips = null },
    keep: u16,
    start: usize,
    left_w: usize,
    /// The cells the head's own words take, before the scope chip.
    lead_w: usize,

    fn shows(head: PlanHead, i: usize) bool {
        return head.keep >> @intCast(i) & 1 == 1 and head.pieces[i].text.len > 0;
    }

    /// The first cell of piece `i`, from the board's left edge.
    fn xOf(head: PlanHead, i: usize) usize {
        var at = head.start;
        for (head.pieces[0..i], 0..) |piece, j| if (head.shows(j)) {
            at += cellCount(piece.text) + 3;
        };
        return at;
    }
};

fn planHead(app: *const App, bufs: *PlanHeadBufs) PlanHead {
    const b = &app.board.?;
    const given = b.plan().?;
    const needs_n = making.blockingNeeds(b);
    const dim = ink(app, "dim", 8);
    const lead_w = cellCount(App.plan_title) + if (app.oneColumn()) cellCount(App.orch_link) + 2 else 0;
    const left_w = if (app.roles != null and app.home != null) win_scope.chipAt(app).x + win_scope.chipAt(app).room + 1 else lead_w;
    var head: PlanHead = .{ .pieces = undefined, .keep = 0b11_1111_1111, .start = 0, .left_w = left_w, .lead_w = lead_w };
    // what goes first: auto's tools, then the heat chip and the CPU sparkline, then pieces
    const tries = [_]struct { tools: bool, compact: bool, keep: u16 }{
        .{ .tools = true, .compact = false, .keep = if (app.oneColumn()) 0b10_0011_1111 else 0b11_1111_1111 },
        .{ .tools = false, .compact = false, .keep = if (app.oneColumn()) 0b10_0011_1111 else 0b11_1111_1111 },
        .{ .tools = false, .compact = true, .keep = if (app.oneColumn()) 0b10_0011_1111 else 0b11_1111_1111 },
        .{ .tools = false, .compact = true, .keep = if (app.oneColumn()) 0b10_0011_1111 else 0b11_1001_1111 },
        .{ .tools = false, .compact = true, .keep = 0b10_0001_0111 },
        .{ .tools = false, .compact = true, .keep = 0b10_0001_0100 },
        .{ .tools = false, .compact = true, .keep = 0b10_0000_0100 },
    };
    const flying = given.now.len;
    const claudes_text: []const u8 = std.fmt.bufPrint(&bufs.claudes, "{d} in flight", .{flying}) catch "";
    const restart_after = b.restartAfter();
    const chips = plan_ctl.machineChips(app);
    const restart_text: []const u8 = if (b.restart == null or !chips) "" else (if (restart_after.len > 0)
        std.fmt.bufPrint(&bufs.restart, "↻ restarting after {s}", .{restart_after}) catch "↻ restarting"
    else
        "↻ restarting");
    const stray = win_repos.anyStray(app);
    // pushes are not nagged about until a release is being built; the repos view always says them
    const unpushed_text: []const u8 = if (b.release() == null)
        ""
    else if (b.unpushed() > 0)
        std.fmt.bufPrint(&bufs.unpushed, "↑ {d} unpushed{s}", .{ b.unpushed(), if (stray) " · ● dirty" else "" }) catch "↑"
    else if (stray)
        "● dirty"
    else
        "";
    const decided_text: []const u8 = if (b.decidedFor().len > 0)
        std.fmt.bufPrint(&bufs.decided, "◇ {d} decided", .{b.decidedFor().len}) catch "◇"
    else
        "";
    for (tries) |try_| {
        const tools = try_.tools;
        // a board of an unreachable babylon is never drawn without saying so: piece 8 stays
        head.keep = if (app.babylon_down) try_.keep | 0b01_0000_0000 else try_.keep;
        const plain: []const u8 = if (app.auto()) |state| (if (state.drain.on and state.drain.drained)
            std.fmt.bufPrint(&bufs.auto, "◐ drained: {s}", .{@import("text.zig").clip(state.drain.why orelse "", 24)})
        else if (state.drain.on)
            std.fmt.bufPrint(&bufs.auto, "◐ draining: {s} · {d} in flight", .{ @import("text.zig").clip(state.drain.why orelse "", 24), state.drain.in_flight })
        else if (tools and state.tools != null)
            std.fmt.bufPrint(&bufs.auto, "◐ auto {d}/{d} · tools {d}/{d}", .{ state.working, state.cap, state.tools.?.working, state.tools.?.cap })
        else
            std.fmt.bufPrint(&bufs.auto, "◐ auto {d}/{d}", .{ state.working, state.cap })) catch "◐" else "◐ auto";
        const pause = app.pausing();
        const armed = pause == null and app.auto() != null and app.now < app.auto_armed_until;
        var auto = if (pause) |state| pausePiece(&bufs.auto, state) else autoPiece(&bufs.auto_pad, plain, armed);
        var auto_chips: ?*const statusline.Chips = null;
        var machine_text: []const u8 = if (chips) machinePiece(app) else "";
        var machine_chips: ?*const statusline.Chips = null;
        var today_text = todayPiece(b, given.landed_today.count, bufs);
        var today_chips: ?*const statusline.Chips = null;
        if (app.statusline and app.roles != null) {
            if (pause == null) if (app.auto()) |state| if (!state.drain.on) {
                const glyph = bench.spinner(app.now, app.motion);
                statusline.auto(&bufs.auto_chips, autoIn(b, state), glyph, tools and state.tools != null);
                if (armed) statusline.autoAsk(&bufs.auto_chips, bufs.auto_chips.cells);
                auto = bufs.auto_chips.plain();
                auto_chips = &bufs.auto_chips;
            };
            if (b.landedHours(null)) |hours| {
                const release = if (b.release()) |rel| rel.progress(&bufs.gauge) else "";
                const named = if (b.release()) |rel| std.fmt.bufPrint(&bufs.release, "{s} {s}", .{ rel.name, release }) catch "" else "";
                statusline.landed(&bufs.today_chips, given.landed_today.count, hours, named);
                today_text = bufs.today_chips.plain();
                today_chips = &bufs.today_chips;
            }
            if (chips) {
                statusline.machine(&bufs.machine_chips, machineIn(app, b, given), bench.spinner(app.now, app.motion), try_.compact);
                machine_text = bufs.machine_chips.plain();
                machine_chips = &bufs.machine_chips;
            }
        }
        head.pieces = .{
            .{ .text = restart_text, .style = dim },
            .{ .text = unpushed_text, .style = dim },
            .{ .text = auto, .style = if (pause != null) yours(app) else if (app.auto() != null) autoOn(app) else dim, .chips = auto_chips },
            .{ .text = machine_text, .style = if (app.load) |load| (if (load.over()) yours(app) else dim) else dim, .chips = machine_chips },
            .{ .text = std.fmt.bufPrint(&bufs.needs, "▲ {d}", .{needs_n}) catch "", .style = if (needs_n > 0) yours(app) else dim },
            .{ .text = claudes_text, .style = if (flying > 0) .{} else dim },
            .{ .text = today_text, .style = dim, .chips = today_chips },
            .{ .text = decided_text, .style = dim },
            .{ .text = orchPiece(app, &bufs.orch), .style = dim },
            .{ .text = "≡", .style = dim },
        };
        var right_w: usize = 0;
        for (head.pieces, 0..) |piece, i| {
            if (head.shows(i)) right_w += cellCount(piece.text) + 3;
        }
        head.start = app.boardW() -| right_w;
        if (head.start > left_w) break;
    }
    // too narrow for even that: the mark alone, right after what leads the head, cut at the board's edge
    if (app.babylon_down and head.start <= left_w) {
        head.keep = 0b01_0000_0000;
        head.start = left_w + 1;
        head.pieces[head_orch].text = @import("text.zig").clip(head.pieces[head_orch].text, app.boardW() -| head.start -| 3);
    }
    return head;
}

/// Today's landings, then the release being built and how far it is, where the plan has no line
/// of its own for the gauge.
fn todayPiece(b: *const tickets.Board, landed: usize, bufs: *PlanHeadBufs) []const u8 {
    const rel = b.release() orelse return std.fmt.bufPrint(&bufs.today, "✓ {d} today", .{landed}) catch "";
    return std.fmt.bufPrint(&bufs.today, "✓ {d} today · {s} {s}", .{ landed, rel.name, rel.progress(&bufs.gauge) }) catch "";
}

test "the top bar's today piece says the release and its progress after the landings, and the landings alone without a release" {
    var bufs: PlanHeadBufs = undefined;
    var none = try tickets.Board.parse(std.testing.allocator, "{\"tickets\":[]}");
    defer none.deinit();
    try std.testing.expectEqualStrings("✓ 4 today", todayPiece(&none, 4, &bufs));
    var rel = try tickets.Board.parse(std.testing.allocator,
        \\{"tickets":[],"release":{"name":"R1","tried":300,"to_try":63,"total":446}}
    );
    defer rel.deinit();
    try std.testing.expectEqualStrings("✓ 4 today · R1 363/446  81%", todayPiece(&rel, 4, &bufs));
}

/// What the statusline's auto chip says: the slots in use and the repos holding them.
fn autoIn(b: *const tickets.Board, state: tickets.Auto) statusline.Auto {
    var in: statusline.Auto = .{
        .working = state.working,
        .cap = state.cap,
        .tools = if (state.tools) |t| .{ .working = t.working, .cap = t.cap } else null,
    };
    if (b.plan()) |given| for (given.now) |item| {
        if (!std.mem.eql(u8, item.state, "building")) continue;
        for (theme.Roles.repo_names, 0..) |name, i| if (std.mem.eql(u8, name, item.repo orelse "")) {
            in.by_repo[i] += 1;
        };
    };
    return in;
}

fn machineIn(app: *const App, b: *const tickets.Board, given: *const tickets.Plan) statusline.Machine {
    var gates: u32 = 0;
    for (given.now) |item| gates += @intFromBool(making.isGate(item.stage orelse ""));
    const working = if (app.auto()) |state| state.working else 0;
    const m = b.machine();
    return .{
        .gates = gates,
        .busy = gates > 0 or working > 0,
        .over = if (m) |machine| (machine.load orelse 0) > (machine.target orelse std.math.maxInt(u32)) else false,
        .load = if (m) |machine| machine.load else null,
        .target = if (m) |machine| machine.target else null,
        .load_seen = app.load_seen.items(),
        .temp = if (m) |machine| machine.temp else null,
        .heat_seen = app.heat_seen.items(),
    };
}

/// The colours of a chip's segment: its ink on the raised ground, the caps on the line's.
fn chipInk(app: *const App, r: theme.Roles, tone: statusline.Tone) struct { fg: theme.RGB, bg: theme.RGB } {
    return switch (tone) {
        .cap => .{ .fg = r.raised, .bg = r.ground },
        .gap => .{ .fg = r.ground, .bg = r.ground },
        .dim => .{ .fg = r.dim, .bg = r.raised },
        .text => .{ .fg = r.text, .bg = r.raised },
        .auto => .{ .fg = if (app.theme) |t| t.violet else r.repo[0], .bg = r.raised },
        .gate => .{ .fg = r.checking, .bg = r.raised },
        .cpu => .{ .fg = r.building, .bg = r.raised },
        .over => .{ .fg = r.you, .bg = r.raised },
        .landed => .{ .fg = r.landed, .bg = r.raised },
        .repo => |i| .{ .fg = r.repo[i], .bg = r.raised },
    };
}

fn paintChips(app: *const App, w: *Writer, r: theme.Roles, chips: *const statusline.Chips, x0: usize) !void {
    if (chips.spins) bench.spun = true;
    var x = x0;
    for (chips.items()) |seg| {
        const text = chips.text(seg);
        const ground = chipInk(app, r, seg.tone);
        try bench.say(w, x, 0, text, ground.fg, ground.bg, false);
        x += cellCount(text);
    }
}

/// The orchestrator's state in Plan's head, a click on it opening its column; with the column
/// not on screen, the key that brings it.
fn orchPiece(app: *const App, buf: []u8) []const u8 {
    const win = app.orchestratorWindow();
    var when: [16]u8 = undefined;
    const key: []const u8 = if (app.sided()) "" else " · o opens";
    return (switch (app.orchestratorState()) {
        .working => std.fmt.bufPrint(buf, "◆ orch working {s}{s}", .{ ago(&when, app.epoch, win.?.since), key }),
        .waiting => std.fmt.bufPrint(buf, "◆ orch waits on you{s}", .{key}),
        .stalled => std.fmt.bufPrint(buf, "◆ orch stalled{s}", .{key}),
        .idle => std.fmt.bufPrint(buf, "◆ orch idle{s}", .{key}),
        .restarting => if (app.orchestrator().?.failed) |why| std.fmt.bufPrint(buf, "◆ orch failed: {s}{s}", .{ @import("text.zig").clip(why, 40), key }) else std.fmt.bufPrint(buf, "◆ orch restarting{s}", .{key}),
        .off => std.fmt.bufPrint(buf, "◆ orch off{s}", .{key}),
        .down => std.fmt.bufPrint(buf, "◆ babylon restarting · last board{s}", .{key}),
    }) catch "◆ orch";
}

/// What Plan's head holds at column `x`: its orchestrator state or its `≡`.
pub fn planHeadHit(app: *const App, x: u16) ?enum { orch, menu, unpushed, claudes, machine, decided } {
    var bufs: PlanHeadBufs = undefined;
    const head = planHead(app, &bufs);
    if (head.start <= head.left_w) return null;
    var at: usize = head.start;
    for (head.pieces, 0..) |piece, i| {
        if (!head.shows(i)) continue;
        const end = at + cellCount(piece.text);
        if (x >= at and x < end) return switch (i) {
            head_chip_unpushed => .unpushed,
            head_claudes => .claudes,
            head_machine => .machine,
            head_decided => .decided,
            head_orch => .orch,
            head_menu => .menu,
            else => null,
        };
        at = end + 3;
    }
    return null;
}

/// The first cell of Plan's right group in the head, from the board's left edge: what lies
/// left of it is the repo filter's and the find line's.
pub fn planHeadStart(app: *const App) usize {
    var bufs: PlanHeadBufs = undefined;
    return planHead(app, &bufs).start;
}

/// Where Plan's auto switch is on the top row: its first cell and its width; none where the head
/// has no room for it.
pub fn planAutoSwitch(app: *const App) ?struct { x: u16, w: u16 } {
    var bufs: PlanHeadBufs = undefined;
    const head = planHead(app, &bufs);
    // with babylon down and no room, the head holds its mark alone and no switch lies under it
    if (head.start <= head.left_w or !head.shows(head_auto)) return null;
    return .{ .x = @as(u16, @intCast(head.xOf(head_auto))), .w = @intCast(cellCount(head.pieces[head_auto].text)) };
}

/// Home with no plan: why there is none, and the way back.
fn planWhy(app: *App, w: *Writer) !void {
    var pen: Pen = .{};
    var buf: [128]u8 = undefined;
    try w.print("\x1b[2;3H", .{});
    try pen.set(w, heading(app), null);
    try fitted(w, app.boardWhy(&buf), app.view_w -| 4);
    try w.print("\x1b[4;3H", .{});
    try pen.set(w, ink(app, "dim", 8), null);
    try fitted(w, "q to go back", app.view_w -| 4);
    try pen.set(w, .{}, null);
}

/// Home's plan in the board's place: its head, the line under it, then Needs you and the tabs'
/// frame. What lies over the board lies over it.
pub fn planView(app: *App, w: *Writer, view: model.HomeView) !void {
    var sheet: sheets.Sheet = undefined;
    if (!plan_ctl.planSheet(app, &sheet)) {
        try planWhy(app, w);
        if (view.claude != null) try claudeBox(app, w, view);
        return;
    }
    const ox: u16 = 0;
    const width = app.boardW();
    const dim = ink(app, "dim", 8);
    var pen: Pen = .{};

    if (app.columnTakesPlan() and columnOpen(app, view)) {
        const room = app.columnRoom();
        for (0..app.view_h) |y| {
            try w.print("\x1b[{d};1H", .{y + 1});
            try pen.set(w, .{}, null);
            try fitted(w, "", room);
        }
        return planBoxes(app, w, view);
    }

    // the head: its name, then babylon's state against the right edge
    try w.print("\x1b[1;{d}H", .{ox + 1});
    var brand: vt.Style = .{};
    brand.flags.bold = true;
    try pen.set(w, brand, null);
    try w.writeAll(App.plan_title);
    if (app.oneColumn()) {
        try pen.set(w, .{}, null);
        try w.writeAll("  ");
        try pen.set(w, dim, null);
        try w.writeAll(App.orch_link);
    }
    var head_bufs: PlanHeadBufs = undefined;
    const head = planHead(app, &head_bufs);
    try pen.set(w, .{}, null);
    if (head.start > head.left_w) {
        for (head.lead_w..head.start) |_| try w.writeAll(" ");
        for (head.pieces, 0..) |piece, i| {
            if (!head.shows(i)) continue;
            if (piece.chips) |chips| {
                try paintChips(app, w, app.roles.?, chips, ox + head.xOf(i));
                pen.fresh = true;
            } else {
                try pen.set(w, piece.style, null);
                try w.writeAll(piece.text);
            }
            try pen.set(w, .{}, null);
            try w.writeAll("   ");
        }
    } else for (0..width -| head.lead_w) |_| try w.writeAll(" ");
    if (app.roles) |r| {
        try win_scope.paintChip(app, w, r);
        _ = try draw_prompt.findLine(app, w);
    }

    // the line under the head, kept for what needs the human at a glance
    try w.print("\x1b[2;{d}H", .{ox + 1});
    try pen.set(w, dim, null);
    for (0..width) |_| try w.writeAll("─");

    const r = app.roles orelse bench.roles();
    if (draw_swarm.on(app) and draw_swarm.fits(app)) try draw_swarm.paint(app, w, r) else try draw_tabs.paint(app, w, r, &sheet, view);
    if (app.roles) |roles| try win_scope.paint(app, w, roles);
    try planBoxes(app, w, view);
}

/// Whether a box is open that is drawn in the middle column.
fn columnOpen(app: *const App, view: model.HomeView) bool {
    const words = if (app.prompt) |prompt| prompt.multiline() else false;
    return words or view.claudes or view.decided or view.landing or view.claude != null or view.detail != null or view.item_open or view.repos or view.giving != null or view.into != null or view.goal_open or
        plan_ctl.settingsRect(app) != null or plan_ctl.draftRect(app) != null;
}

/// The boxes opened from Plan, over it or, where it has no room beside them, in its place.
fn planBoxes(app: *App, w: *Writer, view: model.HomeView) !void {
    if (view.giving) |picked| {
        app.grab.cover();
        try win_modal.giveBox(app, w, view.giving_ticket, picked);
    }
    if (view.into != null) {
        app.grab.cover();
        try win_into.paint(app, w);
    }
    if (view.repos) try win_repos.paint(app, w);
    if (view.detail) |id| try win_modal.detailBox(app, w, id, view.detail_scroll);
    if (view.item_open) try win_modal.itemBox(app, w, view.detail_scroll);
    if (view.claudes) try win_now.paint(app, w);
    if (view.decided) try win_decided.paint(app, w);
    if (view.landing) try win_landing.paint(app, w);
    if (view.claude != null) try claudeBox(app, w, view);
    if (plan_ctl.settingsRect(app) != null) {
        app.grab.cover();
        try win_settings.paint(app, w);
    }
    if (view.goal_open) {
        app.grab.cover();
        try goalBox(app, w);
    }
    if (plan_ctl.draftRect(app) != null) app.grab.cover();
    try win_modal.draftBox(app, w);
    if (view.help) {
        app.grab.cover();
        try helpBox(app, w);
    }
    if (view.legend) {
        app.grab.cover();
        try draw.legendBox(app, w);
    }
}

/// Where the typed-into Claude's cursor is in the middle column, set by `claudeBox` each frame.
pub var column_cursor: ?Cursor = null;

/// A Claude's pane live in the middle column, sized to it, alone: its screen from its bottom, or
/// its ticket's changes as text, and the mode and keys in the foot.
fn claudeBox(app: *App, w: *Writer, view: model.HomeView) !void {
    column_cursor = null;
    const r = app.roles orelse bench.roles();
    const rect = app.columnRect() orelse return;
    const a = app.claudeColumn() orelse return;
    const pane = app.paneById(view.claude.?) orelse return;
    const win = a.win;
    const card = app.sessionCard();
    const lay = app.sessionLayout();
    const inner = rect.w -| 4;
    const x0 = rect.x + 2;
    const foot = rect.y + rect.h - 1;
    const body_y = rect.y + 3;
    const rows_n: usize = foot -| body_y;
    if (lay.pane > 0) {
        app.grab.window(.{ .x = x0, .y = body_y, .w = lay.pane, .h = @intCast(rows_n) });
        app.grab.programText();
    }
    const panel_x = x0 + lay.pane + @as(u16, if (lay.pane > 0) 1 else 0);

    var pbuf: [192]u8 = undefined;
    try bench.window(w, r, rect.x, rect.y, rect.w - 1, rect.h + 1, clip(win_session.path(app, card, win.label(), &pbuf), inner -| 4), null, true);
    try bench.say(w, rect.x + rect.w - 5, rect.y, " \u{d7} ", r.text, r.panel, true);

    var lbuf: [160]u8 = undefined;
    var nbuf: [160]u8 = undefined;
    const line = if (card) |c| win_session.ticketLine(app, c, &lbuf) else line: {
        var ago_buf: [8]u8 = undefined;
        break :line std.fmt.bufPrint(&lbuf, "{s} \u{b7} {s} {s}", .{ win.label(), @tagName(win.claude), ago(&ago_buf, app.epoch, win.since) }) catch "";
    };
    try sayCut(w, x0, rect.y + 1, line, inner, r.text, r.panel, false);
    const need = win_session.needs(card, &nbuf);
    if (need.open) {
        try sayCut(w, x0, rect.y + 2, need.text, inner -| 10, r.accent, r.panel, true);
        try bench.say(w, x0 + inner -| 8, rect.y + 2, "\u{23ce} answer", r.dim, r.panel, false);
    } else try bench.say(w, x0, rect.y + 2, need.text, r.dim, r.panel, false);

    if (lay.pane > 0 and lay.panel > 0) for (0..rows_n) |ry| try bench.say(w, x0 + lay.pane, body_y + ry, "\u{2502}", r.dim, r.panel, false);
    if (lay.panel > 0) switch (win_session.panelOf(card)) {
        .steps => try win_session.paintSteps(app, w, r, card.?, panel_x, body_y, lay.panel, rows_n),
        .diff => {
            var lines = app_mod.DetailLines.init(if (app.detail.items.len > 0) app.detail.items else "\u{2026}", lay.panel);
            var row: usize = 0;
            var y = body_y;
            while (lines.next()) |text| : (row += 1) {
                if (row < view.detail_scroll) continue;
                if (y >= foot) break;
                const fg = if (text.len > 0 and text[0] == '+') r.accent else if (text.len > 0 and text[0] == '-') r.dim else r.text;
                try bench.say(w, panel_x, y, clip(text, lay.panel), fg, r.panel, false);
                try app.grab.row(app.gpa, panel_x, y, clip(text, lay.panel), lines.dropped);
                y += 1;
            }
        },
        .none => {},
    };
    if (lay.pane > 0) {
        try pane.render.update(app.gpa, &pane.term);
        const cells = pane.render.row_data.items(.cells)[pane.render.viewportStart()..];
        const live = App.following(pane);
        var anchor: usize = 0;
        if (live) {
            var used = cells.len;
            while (used > 0 and !rowHasText(cells[used - 1])) used -= 1;
            anchor = used -| rows_n;
        }
        var pen: Pen = .{};
        for (0..rows_n) |ry| {
            try w.print("\x1b[{d};{d}H", .{ body_y + ry + 1, x0 + 1 });
            for (0..lay.pane) |tx| try draw_strip.paneCell(app, &pen, w, pane, tx, anchor + ry, null, false, tx + 1 == lay.pane);
            if (anchor + ry < cells.len) {
                var text: [1024]u8 = undefined;
                try app.grab.row(app.gpa, x0, @intCast(body_y + ry), paneRowText(&text, cells[anchor + ry], lay.pane), null);
            }
        }
        try pen.set(w, .{}, null);
        if (live and !app.normal and pane.render.cursor.visible) if (pane.render.cursor.viewport) |at| {
            if (at.y >= anchor and at.y - anchor < rows_n and at.x < lay.pane)
                column_cursor = .{ .x = x0 + at.x, .y = @intCast(body_y + at.y - anchor) };
        };
    }
    var keys: [6]keybar.Key = undefined;
    var hbuf: [160]u8 = undefined;
    var line_buf: [164]u8 = undefined;
    const shown = std.fmt.bufPrint(&line_buf, " {s} ", .{win_session.foot(app, card, &keys).text(&hbuf)}) catch "";
    try bench.say(w, x0, foot, shown, r.dim, r.panel, false);
}

/// The text of the first `width` cells of a pane's row, without the blanks at its end.
fn paneRowText(buf: []u8, row: anytype, width: usize) []const u8 {
    var n: usize = 0;
    var kept: usize = 0;
    const raws = row.items(.raw);
    for (0..@min(width, raws.len)) |px| {
        const raw = raws[px];
        if (raw.wide == .spacer_tail) continue;
        const cp: u21 = if (raw.hasText()) raw.content.codepoint.data else ' ';
        n += std.unicode.utf8Encode(cp, buf[n..]) catch break;
        if (raw.content_tag == .codepoint_grapheme) for (row.items(.grapheme)[px]) |extra| {
            n += std.unicode.utf8Encode(extra, buf[n..]) catch break;
        };
        if (cp != ' ') kept = n;
    }
    return buf[0..kept];
}

const goal_prompt = "what should be true when it's done? as rough as you like";
const goal_field_rows = 4;

/// The `+ goal` modal: its prompt, the field with the idea wrapped in it, the buttons, a dim line
/// of what the first does, babylon's refusal, and the foot with the mode and its keys.
fn goalBox(app: *const App, w: *Writer) !void {
    const rect = plan_ctl.goalRect(app) orelse return;
    const modal = &app.goal;
    const inner: u16 = rect.w - 5;
    const x0 = rect.x + 2;
    var lines: [64][]const u8 = undefined;
    const n = goal_mod.wrap(modal.text(), inner -| 1, &lines);
    const first = n -| goal_field_rows;
    var asked: [2][]const u8 = .{ "", "" };
    _ = goal_mod.wrap(goal_prompt, inner, &asked);
    const buttons = plan_ctl.goalButtons(rect);
    const said = modal.refusal();
    const mode = if (modal.typing) "INSERT" else "NORMAL";
    const keys_text = if (modal.typing) "esc done typing" else "⏎ plan  k keep  i type  q cancel";
    const note = if (modal.busy) "asking babylon…" else "an Opus Claude breaks it out into steps";
    if (app.roles) |r| {
        try bench.window(w, r, rect.x, rect.y, rect.w - 1, rect.h + 1, "a new goal", null, true);
        try bench.say(w, rect.x + rect.w - 5, rect.y, " × ", r.text, r.panel, true);
        for (asked, 0..) |line, i| try bench.say(w, x0, rect.y + 1 + @as(u16, @intCast(i)), line, r.dim, r.panel, false);
        for (0..goal_field_rows) |row| {
            const y = rect.y + 3 + @as(u16, @intCast(row));
            try bench.fill(w, x0, y, inner, r.well);
            if (first + row >= n) {
                if (row == 0 and n == 0 and modal.typing) try bench.say(w, x0, y, "█", r.accent, r.well, false);
                continue;
            }
            const line = lines[first + row];
            try bench.say(w, x0, y, line, r.text, r.well, false);
            if (modal.typing and first + row == n - 1 and cellCount(line) < inner) try bench.say(w, x0 + cellCount(line), y, "█", r.accent, r.well, false);
        }
        for (buttons, 0..) |button, i| {
            const primary = i == 0 and !modal.typing;
            try bench.headButton(w, r, button.x, rect.y + 8, std.fmt.bufPrint(&goal_buf, " {s} ", .{button.label}) catch "", if (modal.typing) r.dim else r.accent, primary);
        }
        try sayCut(w, buttons[0].x, rect.y + 9, note, inner -| 1, r.dim, r.panel, false);
        if (said.len > 0) try sayCut(w, x0, rect.y + 10, said, inner, r.failed, r.panel, true);
        try bench.say(w, x0, rect.y + 11, mode, if (modal.typing) r.you else r.accent, r.panel, true);
        try sayCut(w, x0 + 8, rect.y + 11, keys_text, inner -| 8, r.dim, r.panel, false);
        return;
    }
    const edge = ink(app, "dim", 8);
    const dim = ink(app, "dim", 8);
    var pen: Pen = .{};
    try pen.set(w, edge, null);
    try w.print("\x1b[{d};{d}H╭─", .{ rect.y + 1, rect.x + 1 });
    try pen.set(w, heading(app), null);
    try w.writeAll(" a new goal ");
    try pen.set(w, edge, null);
    for (15..rect.w) |_| try w.writeAll("─");
    try w.writeAll("╮");
    for (1..rect.h - 1) |row| {
        var text: []const u8 = "";
        var style: vt.Style = .{};
        switch (row) {
            1, 2 => {
                text = asked[row - 1];
                style = dim;
            },
            3...6 => if (first + row - 3 < n) {
                text = lines[first + row - 3];
            },
            8 => text = std.fmt.bufPrint(&goal_buf, "{s}   {s}   {s}", .{ buttons[0].label, buttons[1].label, buttons[2].label }) catch "",
            9 => {
                text = note;
                style = dim;
            },
            10 => {
                text = if (said.len > 0) said else keys_text;
                style = if (said.len > 0) ink(app, "emberdim", 1) else dim;
            },
            else => {},
        }
        try boxLine(w, &pen, edge, style, rect.x, rect.y + @as(u16, @intCast(row)) + 1, text, inner);
    }
    try pen.set(w, edge, null);
    try w.print("\x1b[{d};{d}H╰", .{ rect.y + rect.h, rect.x + 1 });
    for (0..rect.w - 2) |_| try w.writeAll("─");
    try w.writeAll("╯");
    try pen.set(w, dim, null);
    try w.print("\x1b[{d};{d}H {s} ", .{ rect.y + rect.h, rect.x + 3, mode });
}

var goal_buf: [64]u8 = undefined;
