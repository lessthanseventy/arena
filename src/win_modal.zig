const std = @import("std");
const vt = @import("ghostty-vt");
const theme = @import("theme.zig");
const bench = @import("parts.zig");
const app_mod = @import("app.zig");
const tickets = @import("board.zig");
const sheets = @import("plan.zig");
const draw = @import("draw.zig");
const win_detail = @import("win_detail.zig");
const modelName = draw.modelName;
const ago = draw.ago;
const feed = @import("feed.zig");
const color = @import("color.zig");
const text_mod = @import("text.zig");
const boxLine = draw.boxLine;
const benchState = draw.benchState;
const fitted = draw.fitted;
const App = app_mod.App;
const Writer = std.Io.Writer;
const Pen = draw.Pen;

var cut_scratch: [512]u8 = undefined;

/// `text` in `room` cells, ended at a word with `…`; the result is good until the next call.
fn cut(text: []const u8, room: usize) []const u8 {
    return draw.clipMark(&cut_scratch, text, room);
}
const cellCount = draw.cellCount;
const repoHue = draw.repoHue;
const ink = draw.ink;
const chip = draw.chip;
const heading = draw.heading;
const onPanel = draw.onPanel;
const paintStyle = draw.paintStyle;

const DraftTone = enum { plain, dim, pick };

/// A draft's modal: the epic's outcome, its steps one a row with repo, model and what each waits
/// on, the pick marked, and the foot's keys.
pub fn draftBox(app: *const App, w: *Writer) !void {
    const rect = app.draftRect() orelse return;
    const view = app.home.?;
    const epic = view.draft.?;
    var list: [App.draft_max]*const tickets.Card = undefined;
    const steps = app.draftSteps(epic, &list);
    var head: [32]u8 = undefined;
    const title = std.fmt.bufPrint(&head, "☐ draft #{d}", .{epic}) catch "draft";
    if (app.roles) |r| {
        try bench.window(w, r, rect.x, rect.y, rect.w - 1, rect.h + 1, title, null, true);
        try bench.say(w, rect.x + rect.w - 5, rect.y, " × ", r.text, r.panel, true);
    } else {
        const edge = ink(app, "amber", 4);
        var pen: Pen = .{};
        try pen.set(w, edge, null);
        try w.print("\x1b[{d};{d}H╭─ ", .{ rect.y + 1, rect.x + 1 });
        try pen.set(w, heading(app), null);
        try w.writeAll(title);
        try pen.set(w, edge, null);
        try w.writeAll(" ");
        for (cellCount(title) + 4..rect.w -| 1) |_| try w.writeAll("─");
        try w.writeAll("╮");
        try w.print("\x1b[{d};{d}H╰", .{ rect.y + rect.h, rect.x + 1 });
        for (2..rect.w) |_| try w.writeAll("─");
        try w.writeAll("╯");
    }
    try draftLine(app, w, rect, 1, app.draftTitle(epic), .plain);
    var count: [200]u8 = undefined;
    var cb: [300]u8 = undefined;
    const body = if (app.draftIdea(epic)) |idea| idea.body else "";
    const quote = if (body.len == 0)
        std.fmt.bufPrint(&count, "{d} steps", .{steps.len}) catch ""
    else
        std.fmt.bufPrint(&count, "from your idea: \"{s}\"", .{draw.clipMark(&cb, body, 150)}) catch "";
    try draftLine(app, w, rect, 2, quote, .dim);
    const asks = app.draftAsks(epic);
    const shown = @min(steps.len, rect.h -| 6 -| asks.len);
    for (asks, 0..) |ask, i| {
        var line: [300]u8 = undefined;
        var qb: [200]u8 = undefined;
        var ab: [200]u8 = undefined;
        const text = if (ask.answer) |answer|
            std.fmt.bufPrint(&line, "asked you: \"{s}\" you: \"{s}\"", .{ draw.clipMark(&qb, ask.question, 100), draw.clipMark(&ab, answer, 60) }) catch ""
        else
            std.fmt.bufPrint(&line, "asked you: \"{s}\" (open)", .{draw.clipMark(&qb, ask.question, 100)}) catch "";
        try draftLine(app, w, rect, @intCast(4 + shown + i), text, .dim);
    }
    for (steps[0..shown], 0..) |step, i| {
        var row: [200]u8 = undefined;
        var waits: [48]u8 = undefined;
        const wait: []const u8 = if (step.blocked_by.len == 0) "free" else std.fmt.bufPrint(&waits, "← #{d}{s}", .{ step.blocked_by[0], if (step.blocked_by.len > 1) " …" else "" }) catch "";
        const model = step.model orelse "";
        const short = if (std.mem.startsWith(u8, model, "claude-")) model["claude-".len..] else model;
        const word = short[0 .. std.mem.indexOfScalar(u8, short, '-') orelse short.len];
        var lead: [64]u8 = undefined;
        var rb: [64]u8 = undefined;
        const front = std.fmt.bufPrint(&lead, "{d} #{d} {s: <10} {s: <7} ", .{ i + 1, step.id, draw.clipMark(&rb, step.repo orelse "", 10), word }) catch "";
        const room = (rect.w -| 5) -| cellCount(front) -| cellCount(wait) -| 2;
        const named = cut(step.title, room);
        const text = std.fmt.bufPrint(&row, "{s}{s}  {s}", .{ front, named, wait }) catch "";
        try draftLine(app, w, rect, @intCast(3 + i), text, if (i == view.draft_pick) .pick else .plain);
    }
    try draftLine(app, w, rect, rect.h - 2, "y go   r reply with changes   e edit a step   space its ticket   q close", .dim);
}

fn draftLine(app: *const App, w: *Writer, rect: App.ModalRect, row: u16, text: []const u8, tone: DraftTone) !void {
    const inner: u16 = rect.w - 5;
    if (app.roles) |r| {
        const y = rect.y + row;
        const ink_of = switch (tone) {
            .plain, .pick => r.text,
            .dim => r.dim,
        };
        if (tone == .pick) try bench.say(w, rect.x + 1, y, "▌", r.accent, r.panel, true);
        try bench.say(w, rect.x + 2, y, cut(text, inner), ink_of, r.panel, tone == .pick);
        return;
    }
    var pen: Pen = .{};
    const style: vt.Style = switch (tone) {
        .plain => .{},
        .dim => ink(app, "dim", 8),
        .pick => heading(app),
    };
    try boxLine(w, &pen, ink(app, "amber", 4), style, rect.x, rect.y + 1 + row, text, inner);
}

/// A ticket's whole detail over the board, as babylon gave it, its lines cut to the box's width
/// and run on under one another, scrolled `scroll` rows down.
pub fn detailBox(app: *App, w: *Writer, id: u32, scroll: usize) !void {
    if (app.home.?.gate) return gateBox(app, w, id, scroll);
    const rect = app.modalRect() orelse return;
    if (app.roles) |r| return benchDetail(app, w, r, id, rect, scroll);
    const inner = app_mod.detailWidth(app.columnRoom()).inner;
    app.grab.window(.{ .x = rect.x + 2, .y = rect.y + 1, .w = inner, .h = rect.h -| 2 });
    const x = rect.x;
    const top = rect.y + 1;
    const bottom = rect.y + rect.h;
    var buf: [24]u8 = undefined;
    const title = std.fmt.bufPrint(&buf, " #{d} ", .{id}) catch " detail ";
    if (rect.w < cellCount(title) + 3) return;
    const edge = ink(app, "amber", 4);
    var pen: Pen = .{};

    const dim = ink(app, "dim", 8);
    const note = doneNote(app, id);
    var note_rows: u16 = 0;
    var counted = app_mod.DetailLines.init(note, inner);
    if (note.len > 0) while (counted.next()) |_| {
        if (note_rows < bottom - top - 2) note_rows += 1;
    };
    const card = app.modalCard();
    var head: App.CardHead = .{};
    if (card) |it| app.modalHead(it, inner, app.askWords(it) != null, &head);
    const win = if (card) |it| app.claudeOf(it) else null;
    if (win) |it| App.claudeHead(it, &head);
    var told: [320]u8 = undefined;
    var told_rows: ClaudeRows = .{};
    if (win) |it| claudeRows(&told_rows, app.claudeSaid(&told, it), inner, App.claudeLeft(bottom - top - 2, note_rows, head.n));
    const claude_rows: u16 = @intCast(told_rows.n);
    const text_end = bottom - note_rows - claude_rows;

    var y = top + 1;
    for (head.lines[0..head.n], head.kinds[0..head.n], 0..) |line, kind, at| {
        if (y >= text_end) break;
        const style: vt.Style = switch (kind) {
            .plain, .options => .{},
            .sheet, .fold => .{},
            .heading => heading(app),
            .mark => if (card.?.checks[head.of[at] - 1].result) |result| (if (std.mem.eql(u8, result, "ok")) .{} else ink(app, "emberdim", 1)) else dim,
            .dim, .check, .shell => dim,
            .warn => ink(app, "amber", 4),
            .sub => if (at - head.subs.? + 1 == app.home.?.sub_pick) ink(app, "amber", 4) else .{},
            .step => if (win_detail.stepLit(app, win_detail.stepTicket(app, card.?, head.of[at]))) ink(app, "amber", 4) else .{},
        };
        try boxLine(w, &pen, edge, style, x, y, line, inner);
        if (kind != .options and kind != .fold) try app.grab.row(app.gpa, x + 2, y - 1, cut(line, inner), head.joins[at]);
        y += 1;
    }
    const hidden = if (card) |it| app.bodyHidden(it) else false;
    const text = if (app.detail.items.len > 0) app.detail.items else "…";
    var row: usize = 0;
    var note_buf: [4096]u8 = undefined;
    const stage_note = if (card != null and !hidden) text_mod.landed(&note_buf, card.?.stage_note, card.?.landing) else "";
    var hash_buf: [96]u8 = undefined;
    const commit = if (card != null and !hidden) commitLine(&hash_buf, card.?) else "";
    const parts = [4]struct { text: []const u8, style: vt.Style }{
        .{ .text = stage_note, .style = dim },
        .{ .text = if (stage_note.len > 0 and !hidden) "\n" else "", .style = dim },
        .{ .text = commit, .style = dim },
        .{ .text = if (hidden) "" else text, .style = .{} },
    };
    for (parts, 0..) |part, at| {
        if (part.text.len == 0) continue;
        var lines = app_mod.DetailLines.init(part.text, inner);
        while (lines.next()) |shown| : (row += 1) {
            if (row < scroll or y >= text_end) continue;
            const mark = at == 0 and shown.len > 0 and shown[0] == text_mod.heading_mark;
            const line = if (mark) shown[1..] else shown;
            const bullet = at == 0 and std.mem.startsWith(u8, line, "  - ");
            try boxLine(w, &pen, edge, if (mark) heading(app) else if (bullet) .{} else part.style, x, y, line, inner);
            try app.grab.row(app.gpa, x + 2, y - 1, line, lines.dropped);
            y += 1;
        }
    }
    while (y < text_end) : (y += 1) try boxLine(w, &pen, edge, .{}, x, y, "", inner);
    for (told_rows.lines[0..claude_rows]) |line| {
        try boxLine(w, &pen, edge, dim, x, y, line, inner);
        y += 1;
    }
    var noted = app_mod.DetailLines.init(note, inner);
    while (y < bottom) : (y += 1) {
        const line = noted.next() orelse "";
        try boxLine(w, &pen, edge, dim, x, y, line, inner);
        try app.grab.row(app.gpa, x + 2, y - 1, line, noted.dropped);
    }
    try modalFrame(app, w, rect, title, " j k scroll ");
}

/// The open Your move item with no ticket, in the middle column: its text (a digest's doc, a
/// push's commits) scrolled `scroll` rows down, its actions as buttons and `q close` at the foot.
pub fn itemBox(app: *App, w: *Writer, scroll: usize) !void {
    const r = app.roles orelse bench.roles();
    const at = app.itemNeed() orelse return;
    const rect = app.columnRect() orelse return;
    const need = app.board.?.needsYou()[at];
    const inner = app_mod.detailWidth(app.columnRoom()).inner;
    const x0 = rect.x + 2;
    const foot = rect.y + rect.h - 1;
    app.grab.window(.{ .x = x0, .y = rect.y + 1, .w = inner, .h = rect.h -| 2 });
    var tbuf: [96]u8 = undefined;
    const title = std.fmt.bufPrint(&tbuf, "{s}{s}{s}", .{ need.kind, if (need.repo.len > 0) " \u{b7} " else "", need.repo }) catch need.kind;
    try bench.window(w, r, rect.x, rect.y, rect.w - 1, rect.h + 1, title, null, true);
    var y = rect.y + 1;
    var row: usize = 0;
    var lines = app_mod.DetailLines.init(if (app.detail.items.len > 0) app.detail.items else "…", inner);
    while (lines.next()) |line| : (row += 1) {
        if (row < scroll) continue;
        if (y >= foot - 1) break;
        try bench.say(w, x0, y, cut(line, inner), r.text, r.panel, false);
        try app.grab.row(app.gpa, x0, y, cut(line, inner), lines.dropped);
        y += 1;
    }
    var buttons: [16]App.ModalButton = undefined;
    var end = x0;
    var primary = true;
    for (app.itemButtons(&buttons)) |button| {
        _ = try bench.button(w, r, button.x, button.y, button.key, button.label, primary and button.action != .close, r.ground);
        if (button.action != .close) primary = false;
        end = button.x + button.width() + 1;
    }
    const hint = " j k scroll ";
    if (end + cellCount(hint) < rect.x + rect.w - 2) try bench.say(w, end, foot, hint, r.dim, r.panel, false);
}

/// A switch as text: the knob right when on.
fn knobText(on: bool) []const u8 {
    return if (on) "▐ ●▌" else "▐● ▌";
}

/// What babylon's pause says beside its switch: what it waits on, or that it is safe to stop.
fn pauseNote(buf: []u8, pause: ?tickets.Pause) []const u8 {
    const state = pause orelse return "";
    if (state.safe) return "paused: safe to stop";
    var w: Writer = .fixed(buf);
    w.writeAll("pausing") catch return "pausing";
    for (state.left, 0..) |left, i| w.print("{s}{s}", .{ if (i == 0) ": waits on " else ", ", left }) catch break;
    return w.buffered();
}

/// Auto's settings over the board: auto as a switch, how many of its cap work, hold and pause as
/// switches, pause's with what it waits on, and each repo's cap as a stepper, `paused` at 0, with
/// the Claudes working it. The foot says babylon's refusal, else the keys. Its rows are where
/// `App.autoClick` looks.
pub fn autoBox(app: *const App, w: *Writer) !void {
    const rect = app.autoRect() orelse return;
    const view = app.home.?;
    const pick = view.auto_pick.?;
    const state = app.board.?.autoState() orelse tickets.Auto{};
    const on = app.auto() != null;
    const hold = app.holding();
    const pause = app.pausing();
    const switch_rows = [_]u16{ 1, 3, 4 };
    const switch_names = [_][]const u8{ "auto", "hold", "pause" };
    const switch_on = [_]bool{ on, hold, pause != null };
    var note_buf: [160]u8 = undefined;
    const note_x = rect.x + 2 + 16;
    const pause_note = cut(pauseNote(&note_buf, pause), rect.w -| (note_x - rect.x) -| 3);
    const rows = @min(app.autoRepos(), App.autoRoom(rect));
    const repo_row = App.auto_repo_row;
    const stepper = app.autoStepper(rect);
    const x0 = rect.x + 2;
    const foot = rect.y + rect.h - 1;
    var line: [96]u8 = undefined;
    const said = app.auto_wants.refused;
    const hint = " j k pick   + - step   a auto   H hold   p pause   esc close ";
    const working = std.fmt.bufPrint(&line, "working {d} of {d}", .{ state.working, state.cap }) catch "";
    if (app.roles) |r| {
        try bench.window(w, r, rect.x, rect.y, rect.w - 1, rect.h + 1, "auto", null, true);
        try bench.say(w, rect.x + rect.w - 5, rect.y, " × ", r.text, r.panel, true);
        for (switch_rows, switch_names, switch_on, 0..) |row, name, set, i| {
            var label: [8]u8 = undefined;
            _ = try bench.toggle(w, r, x0, rect.y + row, std.fmt.bufPrint(&label, "{s:<5}", .{name}) catch name, set, r.panel);
            try bench.say(w, x0 + 11, rect.y + row, if (set) "on" else "off", if (set) r.accent else r.dim, r.panel, pick == i);
        }
        try bench.say(w, x0, rect.y + 2, working, r.dim, r.panel, false);
        if (pause) |paused| try bench.say(w, note_x, rect.y + 4, pause_note, if (paused.safe) r.landed else r.checking, r.panel, false);
        if (pick < switch_rows.len) try bench.say(w, rect.x + 1, rect.y + switch_rows[pick], "▌", r.accent, r.panel, true);
        for (0..rows) |i| {
            const repo = app.autoRepo(i) orelse continue;
            const y = rect.y + repo_row + @as(u16, @intCast(i));
            const picked = pick == switch_rows.len + i;
            if (picked) try bench.say(w, rect.x + 1, y, "▌", r.accent, r.panel, true);
            try bench.say(w, x0, y, repo.name, if (picked) r.text else r.dim, r.panel, picked);
            try bench.say(w, stepper.minus, y, "[-]", r.accent, r.tile, true);
            const value = std.fmt.bufPrint(&line, "{d:^3}", .{repo.cap}) catch "";
            try bench.say(w, stepper.minus + 3, y, value, r.text, r.panel, true);
            try bench.say(w, stepper.plus, y, "[+]", r.accent, r.tile, true);
            const n = feed.working(&app.board.?, repo.name);
            const note = if (repo.cap == 0) "paused" else std.fmt.bufPrint(&line, "{d} working", .{n}) catch "";
            try bench.say(w, stepper.plus + 4, y, note, if (repo.cap == 0) r.failed else r.dim, r.panel, false);
        }
        if (said) |text| {
            try bench.say(w, x0, foot, cut(text, rect.w -| 5), r.failed, r.panel, true);
        } else if (cellCount(hint) < rect.w -| 4) try bench.say(w, x0, foot, hint, r.dim, r.panel, false);
        return;
    }
    const edge = ink(app, "amber", 4);
    const dim = ink(app, "dim", 8);
    const name_w = stepper.minus - 2 - x0;
    const inner = rect.w -| 4;
    var pen: Pen = .{};
    try pen.set(w, edge, null);
    try w.print("\x1b[{d};{d}H╭─", .{ rect.y + 1, rect.x + 1 });
    try pen.set(w, heading(app), null);
    try w.writeAll(" auto ");
    try pen.set(w, edge, null);
    for (9..rect.w) |_| try w.writeAll("─");
    try w.writeAll("╮");
    var y: u16 = 1;
    while (y < rect.h - 1) : (y += 1) {
        var buf: [160]u8 = undefined;
        var style: vt.Style = .{};
        var text: []const u8 = "";
        if (std.mem.indexOfScalar(u16, &switch_rows, y)) |row| {
            const set = switch_on[row];
            style.flags.bold = pick == row;
            text = std.fmt.bufPrint(&buf, "{s:<5}  {s} {s:<3}{s}{s}", .{
                switch_names[row],
                knobText(set),
                if (set) "on" else "off",
                if (row == 2 and pause != null) "  " else "",
                if (row == 2) pause_note else "",
            }) catch "";
        } else if (y == 2) {
            style = dim;
            text = working;
        } else if (y >= repo_row and y - repo_row < rows) {
            const i = y - repo_row;
            const repo = app.autoRepo(i) orelse continue;
            var tail: [32]u8 = undefined;
            const note = if (repo.cap == 0) "paused" else std.fmt.bufPrint(&tail, "{d} working", .{feed.working(&app.board.?, repo.name)}) catch "";
            style.flags.bold = pick == switch_rows.len + i;
            text = std.fmt.bufPrint(&buf, "{s}{s}  [-]{d:^3}[+]  {s}", .{ repo.name, spaces[0..name_w -| cellCount(repo.name)], repo.cap, note }) catch "";
        }
        try boxLine(w, &pen, edge, style, rect.x, rect.y + y + 1, text, inner);
    }
    try pen.set(w, edge, null);
    try w.print("\x1b[{d};{d}H╰─", .{ rect.y + rect.h, rect.x + 1 });
    for (3..rect.w) |_| try w.writeAll("─");
    try w.writeAll("╯");
    const foot_text = if (said) |text| cut(text, rect.w -| 5) else hint;
    if (cellCount(foot_text) + 3 < rect.w) {
        try pen.set(w, if (said != null) ink(app, "emberdim", 1) else dim, null);
        try w.print("\x1b[{d};{d}H{s}", .{ rect.y + rect.h, rect.x + 3, foot_text });
    }
    try pen.set(w, .{}, null);
}

const spaces: [64]u8 = @splat(' ');

/// A card's `its Claude:` line, wrapped to at most three rows, the last ending in `…` when there
/// was more.
const ClaudeRows = struct {
    lines: [3][]const u8 = undefined,
    n: usize = 0,
    last: [512]u8 = undefined,
    ended: [512]u8 = undefined,
};

fn claudeRows(out: *ClaudeRows, said: []const u8, inner: usize, max: usize) void {
    if (max == 0) return;
    var it = app_mod.DetailLines.init(said, inner);
    while (it.next()) |line| {
        if (out.n < max) {
            out.lines[out.n] = line;
            out.n += 1;
            continue;
        }
        const tail = std.fmt.bufPrint(&out.last, "{s}\u{2026}", .{out.lines[max - 1]}) catch return;
        out.lines[max - 1] = draw.clipMark(&out.ended, tail, inner);
        return;
    }
}

/// The card's modal in Workbench's look: a window over the board with its shadow and `✕`, the
/// title whole, the facts as chips, the open ask as a violet band with its options as buttons,
/// the body, and the card's actions as buttons along the foot. Its rows are `modalButtons`'.
fn benchDetail(app: *App, w: *Writer, r: theme.Roles, id: u32, rect: App.ModalRect, scroll: usize) !void {
    const inner = app_mod.detailWidth(app.columnRoom()).inner;
    const x0 = rect.x + 2;
    const foot = rect.y + rect.h - 1;
    app.grab.window(.{ .x = x0, .y = rect.y + 1, .w = inner, .h = rect.h -| 2 });
    var tbuf: [48]u8 = undefined;
    const card = app.modalCard();
    const title = std.fmt.bufPrint(&tbuf, "#{d} \u{b7} {s}", .{ id, if (card) |it| it.repo orelse "no repo" else "" }) catch "";
    try bench.window(w, r, rect.x, rect.y, rect.w - 1, rect.h + 1, title, null, true);
    try bench.say(w, rect.x + rect.w - 5, rect.y, " × ", r.text, r.panel, true);

    var head: App.CardHead = .{};
    if (card) |it| app.modalHead(it, inner, app.askWords(it) != null, &head);
    if (card) |it| if (app.claudeOf(it)) |claude| App.claudeHead(claude, &head);
    const note = doneNote(app, id);
    var note_rows: u16 = 0;
    var counted = app_mod.DetailLines.init(note, inner);
    while (counted.next()) |_| {
        if (note_rows < foot - rect.y - 3) note_rows += 1;
    }
    const win = if (card) |it| app.claudeOf(it) else null;
    var told: [320]u8 = undefined;
    var told_rows: ClaudeRows = .{};
    if (win) |it| claudeRows(&told_rows, app.claudeSaid(&told, it), inner, App.claudeLeft(foot - rect.y - 3, note_rows, head.n));
    const claude_rows: u16 = @intCast(told_rows.n);
    const text_end = foot - 1 - note_rows - claude_rows;

    var buttons: [48]App.ModalButton = undefined;
    const modal = app.modalButtons(&buttons);
    var y = rect.y + 1;
    var band = false;
    var facts = false;
    for (head.lines[0..head.n], head.kinds[0..head.n], 0..) |line, kind, at| {
        if (y >= text_end) break;
        if (kind == .warn) band = true;
        const bg = if (band) r.tile else r.panel;
        if (band) try bench.fill(w, rect.x + 1, y, rect.w - 3, bg);
        switch (kind) {
            .plain => {
                try bench.say(w, x0, y, cut(line, inner), r.text, bg, true);
                try app.grab.row(app.gpa, x0, y, cut(line, inner), head.joins[at]);
            },
            .dim => if (facts) {
                try bench.say(w, x0, y, cut(line, inner), r.dim, bg, false);
                try app.grab.row(app.gpa, x0, y, cut(line, inner), null);
            } else {
                facts = true;
                try benchFacts(app, w, r, card.?, x0, y, inner);
            },
            .warn => {
                try bench.say(w, x0, y, cut(line, inner), r.you, bg, true);
                try app.grab.row(app.gpa, x0, y, cut(line, inner), null);
            },
            .check => {
                try app.grab.row(app.gpa, x0, y, cut(line, inner), null);
                const settled = card.?.checks[head.of[at] - 1].result != null;
                const lit = !app.onFold(card.?) and head.of[at] == @min(@max(app.home.?.check_pick, 1), card.?.checks.len);
                var room = inner;
                for (modal) |button| if (button.action == .pick and button.y == y) {
                    room = button.width() -| 3;
                };
                const ground = if (lit) r.raised else bg;
                if (lit) try bench.fill(w, rect.x + 1, y, rect.w - 3, ground);
                var said: [512]u8 = undefined;
                const shown = if (lit) std.fmt.bufPrint(&said, "{s}{s}", .{ if (head.more[at]) " " else "\u{25b8}", line }) catch line else line;
                try bench.say(w, x0, y, cut(shown, room), if (lit) r.accent else if (settled) r.dim else r.text, ground, lit);
                for (modal) |button| if ((button.action == .row_ok or button.action == .row_no) and button.y == y) {
                    _ = try bench.button(w, r, button.x, y, button.key, button.label, false, null);
                };
            },
            .sub => {
                const lit = at - head.subs.? + 1 == app.home.?.sub_pick;
                try app.grab.row(app.gpa, x0, y, cut(line, inner), null);
                try bench.say(w, x0, y, cut(line, inner), if (lit) r.accent else r.text, bg, lit);
            },
            .shell => {
                try app.grab.row(app.gpa, x0, y, cut(line, inner), null);
                try bench.say(w, x0, y, cut(line, inner), r.dim, bg, false);
            },
            .step => {
                try app.grab.row(app.gpa, x0, y, cut(line, inner), null);
                const lit = win_detail.stepLit(app, win_detail.stepTicket(app, card.?, head.of[at]));
                if (lit) try bench.fill(w, rect.x + 1, y, rect.w - 3, r.raised);
                try bench.say(w, x0, y, cut(line, inner), if (lit) r.accent else r.text, if (lit) r.raised else bg, lit);
            },
            .sheet => {
                try app.grab.row(app.gpa, x0, y, cut(line, inner), head.joins[at]);
                try bench.say(w, x0, y, cut(line, inner), r.text, bg, false);
            },
            .heading => {
                try app.grab.row(app.gpa, x0, y, cut(line, inner), null);
                try bench.say(w, x0, y, cut(line, inner), r.accent, bg, true);
            },
            .mark => {
                try app.grab.row(app.gpa, x0, y, cut(line, inner), null);
                const ink_of = if (card.?.checks[head.of[at] - 1].result) |result| (if (std.mem.eql(u8, result, "ok")) r.landed else r.failed) else r.dim;
                try bench.say(w, x0, y, cut(line, inner), ink_of, bg, false);
            },
            .fold => for (modal) |button| if (button.action == .details) {
                _ = try bench.button(w, r, button.x, y, button.key, button.label, app.onFold(card.?), r.tile);
            },
            .options => for (modal) |button| if ((button.action == .option or button.action == .words) and button.y == y) {
                const lit = button.action == .option and button.action.option == app.home.?.ask_pick;
                _ = try bench.button(w, r, button.x, y, button.key, button.label, lit, r.tile);
            },
        }
        y += 1;
    }
    if (band and y < text_end) {
        try bench.fill(w, rect.x + 1, y, rect.w - 3, r.tile);
        y += 1;
    }

    const hidden = if (card) |it| app.bodyHidden(it) else false;
    const folded = if (card) |it| it.status == .done and !app.home.?.body_open else false;
    const text = if (hidden) "" else if (folded) "\n" ++ "details \u{25b8}" else if (app.detail.items.len > 0) app.detail.items else "…";
    var row: usize = 0;
    var note_buf: [4096]u8 = undefined;
    const stage_note = if (card != null and !hidden) text_mod.landed(&note_buf, card.?.stage_note, card.?.landing) else "";
    var hash_buf: [96]u8 = undefined;
    const commit = if (card != null and !hidden and !folded) commitLine(&hash_buf, card.?) else "";
    const parts = [4]struct { text: []const u8, fg: color.RGB }{
        .{ .text = stage_note, .fg = r.dim },
        .{ .text = if (stage_note.len > 0 and text.len > 0 and text[0] != '\n') "\n" else "", .fg = r.dim },
        .{ .text = commit, .fg = r.dim },
        .{ .text = text, .fg = if (folded) r.dim else r.text },
    };
    for (parts, 0..) |part, at| {
        if (part.text.len == 0) continue;
        var lines = app_mod.DetailLines.init(part.text, inner);
        while (lines.next()) |shown| : (row += 1) {
            if (row < scroll or y >= text_end) continue;
            const mark = at == 0 and shown.len > 0 and shown[0] == text_mod.heading_mark;
            const line = if (mark) shown[1..] else shown;
            const bullet = at == 0 and std.mem.startsWith(u8, line, "  - ");
            try bench.say(w, x0, y, cut(line, inner), if (mark) r.accent else if (bullet) r.text else part.fg, r.panel, mark);
            try app.grab.row(app.gpa, x0, y, cut(line, inner), lines.dropped);
            y += 1;
        }
    }
    y = text_end;
    for (told_rows.lines[0..claude_rows]) |line| {
        try bench.say(w, x0, y, line, r.dim, r.panel, false);
        y += 1;
    }
    var noted = app_mod.DetailLines.init(note, inner);
    while (noted.next()) |line| {
        if (y >= foot - 1) break;
        try bench.say(w, x0, y, cut(line, inner), r.dim, r.panel, false);
        try app.grab.row(app.gpa, x0, y, cut(line, inner), noted.dropped);
        y += 1;
    }

    var end = x0;
    var primary = true;
    for (modal) |button| {
        if ((button.action == .option or button.action == .words or button.action == .sub or button.action == .details) and button.y != foot) continue;
        if (button.action == .step or button.action == .pick or button.action == .row_ok or button.action == .row_no) continue;
        _ = try bench.button(w, r, button.x, button.y, button.key, button.label, primary and button.action != .close, r.ground);
        if (button.action != .close) primary = false;
        end = button.x + button.width() + 1;
    }
    var ask_buf: [32]u8 = undefined;
    const hint = if (card) |it| (if (app.home.?.reopening) (std.fmt.bufPrint(&ask_buf, " reopen #{d}? y/n ", .{it.id}) catch " reopen? y/n ") else if (it.status != .done) " j k scroll " else if (folded) " space more " else " space less ") else " j k scroll ";
    if (end + cellCount(hint) < rect.x + rect.w - 2) try bench.say(w, end, foot, hint, r.dim, r.panel, false);
}

/// A card's facts as a row of chips from `x`, as many as `room` cells have: its repo, priority,
/// where it is, model, who holds it, and how long it has been filed and held.
fn benchFacts(app: *const App, w: *Writer, r: theme.Roles, card: *const tickets.Card, x: u16, y: u16, room: u16) !void {
    var at = x;
    const end = x + room;
    var sbuf: [96]u8 = undefined;
    var lbuf: [96]u8 = undefined;
    const mark = repoHue(r, card.repo);
    const high = std.mem.eql(u8, card.priority, "high");
    const low = std.mem.eql(u8, card.priority, "low");
    const state = benchState(app, card, r, &sbuf);
    const held = if (card.heldBy()) |pane| std.fmt.bufPrint(&lbuf, "held {s}", .{pane}) catch "" else "";
    var filed: [8]u8 = undefined;
    var claimed: [8]u8 = undefined;
    var fbuf: [24]u8 = undefined;
    var cbuf: [24]u8 = undefined;
    const filed_text = if (tickets.epochOf(card.inserted_at)) |t| std.fmt.bufPrint(&fbuf, "filed {s}", .{ago(&filed, app.epoch, @intCast(@max(1, t)))}) catch "" else "";
    const claimed_text = if (card.claimedAt()) |t| std.fmt.bufPrint(&cbuf, "held {s}", .{ago(&claimed, app.epoch, @intCast(@max(1, t)))}) catch "" else "";
    const items = [_]struct { label: []const u8, lead: color.RGB, words: color.RGB, filled: bool }{
        .{ .label = if (card.repo) |repo| repo else "no repo", .lead = mark.hue, .words = mark.hue, .filled = false },
        .{ .label = if (high) "● high" else if (low) "○ low" else "◉ med", .lead = if (high) r.failed else r.dim, .words = r.text, .filled = false },
        if (state) |s| .{ .label = s.label, .lead = s.lead, .words = s.words, .filled = s.filled } else .{ .label = @tagName(card.status), .lead = r.dim, .words = r.text, .filled = false },
        .{ .label = if (card.model) |m| modelName(m) else "", .lead = r.dim, .words = r.text, .filled = false },
        .{ .label = held, .lead = r.dim, .words = r.text, .filled = false },
        .{ .label = filed_text, .lead = r.dim, .words = r.text, .filled = false },
        .{ .label = claimed_text, .lead = r.dim, .words = r.text, .filled = false },
    };
    for (items) |item| {
        if (item.label.len == 0 or at + cellCount(item.label) + 2 > end) continue;
        at += @as(u16, @intCast(try bench.chipInk(w, r, at, y, item.label, item.lead, item.words, item.filled))) + 1;
    }
}

/// Seconds as a stage's time reads: `4s`, `1m 58s`.
fn took(buf: []u8, secs: i64) []const u8 {
    const s = @max(0, secs);
    return (if (s < 60) std.fmt.bufPrint(buf, "{d}s", .{s}) else std.fmt.bufPrint(buf, "{d}m {d}s", .{ @divFloor(s, 60), @mod(s, 60) })) catch "";
}

/// The gate's modal: ticket `id`'s last run as a row a stage with its mark, its result and its
/// time, then under a rule the output of the first stage that failed, else the review's verdict,
/// and last what is queued behind it. `scroll` rows down the output.
fn gateBox(app: *App, w: *Writer, id: u32, scroll: usize) !void {
    const rect = app.modalRect() orelse return;
    const inner = app_mod.detailWidth(app.columnRoom()).inner;
    app.grab.window(.{ .x = rect.x + 2, .y = rect.y + 1, .w = inner, .h = rect.h -| 2 });
    const bottom = rect.y + rect.h;
    var title_buf: [32]u8 = undefined;
    const title = std.fmt.bufPrint(&title_buf, " gate · #{d} ", .{id}) catch " gate ";
    if (rect.w < cellCount(title) + 3) return;
    const edge = ink(app, "amber", 4);
    const dim = ink(app, "dim", 8);
    var pen: Pen = .{};
    const run = app_mod.gateLastRun(if (app.detail.items.len > 0) app.detail.items else "");
    var y = rect.y + 2;
    var output = app_mod.gateOutput(run);
    for (app_mod.gate_stages) |name| {
        var line_buf: [256]u8 = undefined;
        var dur_buf: [16]u8 = undefined;
        const stage = app_mod.gateStage(run, name);
        const mark: []const u8, const style: vt.Style = if (stage) |s| blk: {
            if (std.mem.eql(u8, s.result, "failed") or std.mem.eql(u8, s.result, "error")) break :blk .{ "✗", ink(app, "emberdim", 1) };
            if (s.end == null) break :blk .{ "◒", ink(app, "amber", 4) };
            break :blk .{ "✓", .{} };
        } else .{ "·", dim };
        const dur = if (stage) |s| (if (tickets.epochOf(s.start)) |from| took(&dur_buf, (tickets.epochOf(s.end) orelse app.epoch) - from) else "") else "";
        const result = if (stage) |s| s.result else "";
        const head = std.fmt.bufPrint(&line_buf, "{s} {s: <8} {s}", .{ mark, name, result }) catch name;
        const room = inner -| (cellCount(dur) + 1);
        var row: [320]u8 = undefined;
        var out: Writer = .fixed(&row);
        const shown = cut(head, room);
        out.writeAll(shown) catch {};
        for (cellCount(shown)..inner -| cellCount(dur)) |_| out.writeAll(" ") catch {};
        out.writeAll(dur) catch {};
        try boxLine(w, &pen, edge, style, rect.x, y, out.buffered(), inner);
        y += 1;
    }
    var bar: [1024]u8 = undefined;
    var ruler: Writer = .fixed(&bar);
    for (0..inner) |_| ruler.writeAll("─") catch {};
    try boxLine(w, &pen, edge, dim, rect.x, y, ruler.buffered(), inner);
    y += 1;

    var queued: [256]u8 = undefined;
    var q: Writer = .fixed(&queued);
    var waiting: usize = 0;
    if (app.board) |*b| for (b.cards()) |card| {
        const stage = card.stage orelse continue;
        if (card.id == id or !std.mem.eql(u8, stage, "queued")) continue;
        q.print("{s}#{d} {s}", .{ if (waiting == 0) "queued behind it: " else ", ", card.id, card.repo orelse "" }) catch {};
        waiting += 1;
    };
    const last = if (waiting > 0 and y + 1 < bottom) bottom - 1 else bottom;
    if (run.len == 0) output = "…";
    var row_at: usize = 0;
    var lines = std.mem.splitScalar(u8, output, '\n');
    while (lines.next()) |raw| {
        const text = if (std.mem.startsWith(u8, raw, "    ")) raw[4..] else raw;
        var wrapped = app_mod.DetailLines.init(text, inner);
        var any = false;
        while (wrapped.next()) |line| : (row_at += 1) {
            any = true;
            if (row_at < scroll or y >= last) continue;
            try boxLine(w, &pen, edge, .{}, rect.x, y, line, inner);
            try app.grab.row(app.gpa, rect.x + 2, y - 1, line, wrapped.dropped);
            y += 1;
        }
        if (!any) {
            if (row_at >= scroll and y < last) {
                try boxLine(w, &pen, edge, .{}, rect.x, y, "", inner);
                y += 1;
            }
            row_at += 1;
        }
    }
    while (y < last) : (y += 1) try boxLine(w, &pen, edge, .{}, rect.x, y, "", inner);
    if (last < bottom) try boxLine(w, &pen, edge, dim, rect.x, last, q.buffered(), inner);
    try modalFrame(app, w, rect, title, if (app.home.?.withdrawing) " W again to withdraw " else " j k scroll ");
}

/// The modal frame every thing opens in: the rounded box at `rect` with its head in the top edge
/// and, in the bottom edge, the open modal's buttons, then `hint`.
fn modalFrame(app: *const App, w: *Writer, rect: App.ModalRect, head: []const u8, hint: []const u8) !void {
    const edge = ink(app, "amber", 4);
    var pen: Pen = .{};
    const right = rect.x + rect.w;
    try pen.set(w, edge, null);
    try w.print("\x1b[{d};{d}H╭─", .{ rect.y + 1, rect.x + 1 });
    try pen.set(w, heading(app), null);
    try w.writeAll(head);
    try pen.set(w, edge, null);
    for (cellCount(head) + 3..rect.w) |_| try w.writeAll("─");
    try w.writeAll("╮");

    const foot = rect.y + rect.h;
    try w.print("\x1b[{d};{d}H╰─", .{ foot, rect.x + 1 });
    for (3..rect.w) |_| try w.writeAll("─");
    try w.writeAll("╯");

    var buttons: [48]App.ModalButton = undefined;
    var end = rect.x + 2;
    for (app.modalButtons(&buttons)) |button| {
        var style = ink(app, "amber", 4);
        style.flags.inverse = true;

        try pen.set(w, style, null);
        try w.print("\x1b[{d};{d}H {s} {s} ", .{ button.y + 1, button.x + 1, button.key, button.label });
        if (button.y == foot - 1) end = button.x + button.width();
    }
    if (end + cellCount(hint) < right) {
        try pen.set(w, ink(app, "dim", 8), null);
        try w.print("\x1b[{d};{d}H{s}", .{ foot, end + 1, hint });
    }
    try pen.set(w, .{}, null);
}

/// A done card's full commit hash as a line, empty for any other card or a note without one.
fn commitLine(buf: []u8, card: *const tickets.Card) []const u8 {
    if (card.status != .done) return "";
    const hash = text_mod.fullHash(card.stage_note, card.landing) orelse return "";
    return std.fmt.bufPrint(buf, "commit {s}", .{hash}) catch "";
}

/// Why babylon left done ticket `id`'s Claude running, empty when it says nothing of it.
fn doneNote(app: *const App, id: u32) []const u8 {
    const b = if (app.board) |*b| b else return "";
    for (b.cards()) |*card| if (card.id == id) return if (card.status == .done) card.session_note else "";
    return "";
}

/// The Claudes the picked card can be given to, boxed over the middle of the board, each by its
/// number: its session and what its window is called, dim with why where babylon would refuse it.
pub fn giveBox(app: *App, w: *Writer, id: u32, picked: usize) !void {
    const col = app.columnRect() orelse return;
    const bw = col.w;
    const inner = bw -| 4;
    const x = col.x;
    const edge = ink(app, "amber", 4);
    var pen: Pen = .{};
    var buf: [48]u8 = undefined;
    var y: u16 = col.y + 1;

    const title = std.fmt.bufPrint(&buf, " give #{d} to ", .{id}) catch " give to ";
    try pen.set(w, edge, null);
    try w.print("\x1b[{d};{d}H╭─", .{ y, x + 1 });
    try pen.set(w, heading(app), null);
    try w.writeAll(title);
    try pen.set(w, edge, null);
    for (cellCount(title) + 1..bw - 2) |_| try w.writeAll("─");
    try w.writeAll("╮");

    var found: [app_mod.give_rows]App.Agent = undefined;
    const n = app.agents(&found);
    for (found[0..n], 0..) |agent, i| {
        y += 1;
        const why = switch (agent.win.claude) {
            .working => " · mid-turn",
            .waiting => " · waits on you",
            .stalled => " · stalled",
            .none, .background, .done => "",
        };
        var line: [256]u8 = undefined;
        const text = std.fmt.bufPrint(&line, "{s} · {s}{s}", .{ app.sessions.items[agent.session].name, agent.win.label(), why }) catch agent.win.label();
        try pen.set(w, edge, null);
        try w.print("\x1b[{d};{d}H│ ", .{ y, x + 1 });
        try pen.set(w, heading(app), null);
        try w.print("{d}  ", .{i + 1});
        try pen.set(w, if (i == picked) chip(app) else if (why.len > 0) ink(app, "dim", 8) else .{}, null);
        try fitted(w, text, inner -| 3);
        try pen.set(w, edge, null);
        try w.writeAll(" │");
    }
    if (n == 0) {
        y += 1;
        try boxLine(w, &pen, edge, .{}, x, y, "no Claude is running", inner);
    }
    y += 1;
    try boxLine(w, &pen, edge, ink(app, "dim", 8), x, y, "its number gives, or jk and ⏎ · esc puts it away", inner);
    y += 1;
    try pen.set(w, edge, null);
    try w.print("\x1b[{d};{d}H╰", .{ y, x + 1 });
    for (0..bw - 2) |_| try w.writeAll("─");
    try w.writeAll("╯");
}

test "a long its Claude line takes three rows and then ends in an ellipsis" {
    var rows: ClaudeRows = .{};
    const said = "its Claude: done 23m \u{b7} 1340 is installed. Restart Asterion and then ask it what the money situation is like this check, and how much was spent on food in the last month, and so on and on";
    claudeRows(&rows, said, 30, 3);
    try std.testing.expectEqual(@as(usize, 3), rows.n);
    try std.testing.expect(std.mem.endsWith(u8, rows.lines[2], "\u{2026}"));
    try std.testing.expect(std.mem.startsWith(u8, rows.lines[0], "its Claude: done"));
    var short: ClaudeRows = .{};
    claudeRows(&short, "its Claude: done 1m \u{b7} ok", 30, 3);
    try std.testing.expectEqual(@as(usize, 1), short.n);
    var tight: ClaudeRows = .{};
    claudeRows(&tight, said, 30, 1);
    try std.testing.expectEqual(@as(usize, 1), tight.n);
    try std.testing.expect(std.mem.endsWith(u8, tight.lines[0], "\u{2026}"));
    var none: ClaudeRows = .{};
    claudeRows(&none, said, 30, 0);
    try std.testing.expectEqual(@as(usize, 0), none.n);
}
