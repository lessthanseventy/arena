const std = @import("std");
const text_mod = @import("text.zig");
const vt = @import("ghostty-vt");
const menu = @import("menu.zig");
const color = @import("color.zig");
const theme = @import("theme.zig");
const bench = @import("parts.zig");
const ground_mod = @import("ground.zig");
const app_mod = @import("app.zig");
const model = @import("model.zig");
const tickets = @import("board.zig");
const feed = @import("feed.zig");
const menard_feed = @import("menard_feed.zig");

const win_top = @import("win_top.zig");
const draw_strip = @import("draw_strip.zig");
const draw_prompt = @import("draw_prompt.zig");
const draw_popup = @import("draw_popup.zig");
const draw_plan = @import("draw_plan.zig");
const plan_ctl = @import("plan_ctl.zig");
const App = app_mod.App;
const Session = model.Session;
const Window = model.Window;
const Writer = std.Io.Writer;

pub const Cursor = struct { x: i32, y: i32 };

pub const What = enum { all, focused_border };

pub const Pen = struct {
    style: vt.Style = .{},
    dimmed: bool = false,
    fresh: bool = true,
    /// A style every cell is drawn in while set: the selected agent's rows.
    over: ?vt.Style = null,

    /// `dim` is the palette to dim against, for an unfocused window's cells. The terminal's own
    /// faint is not used for that: one keeping a minimum contrast repaints faint colours white.
    pub fn set(pen: *Pen, w: *Writer, drawn: vt.Style, dim: ?*const color.Palette) !void {
        const given = pen.over orelse drawn;
        if (!pen.fresh and pen.dimmed == (dim != null) and @as(u128, @bitCast(pen.style)) == @as(u128, @bitCast(given))) return;
        pen.* = .{ .style = given, .dimmed = dim != null, .fresh = false, .over = pen.over };
        var style = given;
        if (dim) |palette| {
            var fg = resolve(palette, style.fg_color) orelse palette.fg;
            var bg = resolve(palette, style.bg_color);
            if (style.flags.inverse) {
                const was = fg;
                fg = bg orelse palette.bg;
                bg = was;
                style.flags.inverse = false;
            }
            if (bg) |c| bg = color.dimBg(c, palette.bg);
            fg = color.dimFg(fg, bg orelse palette.bg);
            style.fg_color = .rgb(.{ .r = fg.r, .g = fg.g, .b = fg.b });
            style.bg_color = if (bg) |c| .rgb(.{ .r = c.r, .g = c.g, .b = c.b }) else .none;
        }
        try w.writeAll("\x1b[0");
        if (style.flags.bold) try w.writeAll(";1");
        if (style.flags.faint) try w.writeAll(";2");
        if (style.flags.italic) try w.writeAll(";3");
        if (style.flags.underline != .none) try w.writeAll(";4");
        if (style.flags.inverse) try w.writeAll(";7");
        if (style.flags.strikethrough) try w.writeAll(";9");
        try sgrColor(w, 38, style.fg_color);
        try sgrColor(w, 48, style.bg_color);
        try w.writeAll("m");
    }

    fn resolve(palette: *const color.Palette, c: vt.Style.Color) ?color.RGB {
        return switch (c.value()) {
            .none => null,
            .palette => |idx| palette.colors[idx],
            .rgb => |rgb| .{ .r = rgb.r, .g = rgb.g, .b = rgb.b },
        };
    }

    /// Palette colours stay palette indices, so the outer terminal's theme shows through.
    fn sgrColor(w: *Writer, base: u8, c: vt.Style.Color) !void {
        switch (c.value()) {
            .none => {},
            .palette => |idx| try w.print(";{d};5;{d}", .{ base, idx }),
            .rgb => |rgb| try w.print(";{d};2;{d};{d};{d}", .{ base, rgb.r, rgb.g, rgb.b }),
        }
    }
};

pub fn put(w: *Writer, cp: u21) !void {
    var buf: [4]u8 = undefined;
    const n = std.unicode.utf8Encode(cp, &buf) catch return w.writeAll(" ");
    try w.writeAll(buf[0..n]);
}

pub fn rgbStyle(c: color.RGB) vt.Style {
    return .{ .fg_color = .rgb(.{ .r = c.r, .g = c.g, .b = c.b }) };
}

/// A foreground from the machine palette, or an ANSI colour when there is none to read. Dim is
/// the roles' grey where there are roles: the palette's own is a dark amber.
pub fn ink(app: *const App, comptime name: []const u8, fallback: u8) vt.Style {
    if (comptime std.mem.eql(u8, name, "dim")) if (app.roles) |r| return rgbStyle(r.dim);
    return if (app.theme) |t| rgbStyle(@field(t, name)) else .{ .fg_color = .palette(fallback) };
}

/// Bold ink on amber: the focused title, the current session, the selected menu item.
pub fn chip(app: *const App) vt.Style {
    var style: vt.Style = .{};
    style.flags.bold = true;
    if (app.theme) |t| {
        style.fg_color = .rgb(.{ .r = t.ink.r, .g = t.ink.g, .b = t.ink.b });
        style.bg_color = .rgb(.{ .r = t.amber.r, .g = t.amber.g, .b = t.amber.b });
    } else {
        style.fg_color = .palette(4);
        style.flags.inverse = true;
    }
    return style;
}

/// How long ago `since` was, in its largest whole unit: 45s, 4m, 2h, 3d.
pub fn ago(buf: []u8, epoch: i64, since: u32) []const u8 {
    if (since == 0) return "";
    const s = @max(0, epoch - since);
    return (if (s < 60)
        std.fmt.bufPrint(buf, "{d}s", .{s})
    else if (s < 3600)
        std.fmt.bufPrint(buf, "{d}m", .{@divFloor(s, 60)})
    else if (s < 86400)
        std.fmt.bufPrint(buf, "{d}h", .{@divFloor(s, 3600)})
    else
        std.fmt.bufPrint(buf, "{d}d", .{@min(99, @divFloor(s, 86400))})) catch "";
}

/// The share of its context budget past which a Claude's is drawn to be seen: compaction is near.
const ctx_warn = 80;

/// A length of time in its two largest units: 45s, 9m, 1h9m, 2d3h.
fn span(buf: []u8, s: u32) []const u8 {
    return (if (s < 60)
        std.fmt.bufPrint(buf, "{d}s", .{s})
    else if (s < 3600)
        std.fmt.bufPrint(buf, "{d}m", .{s / 60})
    else if (s < 86400)
        std.fmt.bufPrint(buf, "{d}h{d}m", .{ s / 3600, s / 60 % 60 })
    else
        std.fmt.bufPrint(buf, "{d}d{d}h", .{ s / 86400, s / 3600 % 24 })) catch "";
}

/// A count of tokens in four cells at most: 840, 84k, 1.2M.
pub fn tokenCount(buf: []u8, n: u32) []const u8 {
    if (n == 0) return "";
    return (if (n < 1000)
        std.fmt.bufPrint(buf, "{d}", .{n})
    else if (n < 1_000_000)
        std.fmt.bufPrint(buf, "{d}k", .{n / 1000})
    else
        std.fmt.bufPrint(buf, "{d}.{d}M", .{ n / 1_000_000, n / 100_000 % 10 })) catch "";
}

/// `repo`'s colour in Workbench's look, for the `▌` that starts its rows; none for a repo it has
/// no colour for, or without a palette.
pub fn repoEdge(app: *const App, repo: []const u8) ?vt.Style {
    const r = app.roles orelse return null;
    for (theme.Roles.repo_names, 0..) |name, i| if (std.mem.eql(u8, name, repo)) return rgbStyle(r.repo[i]);
    return null;
}
/// `repo`'s icon, none where `repoEdge` has no colour for it.
pub fn repoIcon(app: *const App, repo: []const u8) ?[]const u8 {
    if (repoEdge(app, repo) == null) return null;
    for (theme.Roles.repo_names, 0..) |name, i| if (std.mem.eql(u8, name, repo)) return repo_glyphs[i];
    return null;
}

/// A repo's colour, one of the terminal's own, the same for the same name.
fn repoStyle(repo: []const u8) vt.Style {
    return .{ .fg_color = .palette(@intCast(2 + std.hash.Wyhash.hash(0, repo) % 5)) };
}

/// A Claude's mark in a list of them, where one done and looked at is still listed.
pub fn agentGlyph(app: *const App, win: *const Window) u21 {
    return if (win.claude == .none) '○' else glyph(app, win.claude);
}

/// `text` in exactly `width` cells: cut with an ellipsis, or padded.
pub fn fitted(w: *Writer, text: []const u8, width: usize) !void {
    if (width == 0) return;
    var buf: [512]u8 = undefined;
    const shown = text_mod.cut(&buf, text, width);
    try w.writeAll(shown);
    for (cellCount(shown)..width) |_| try w.writeAll(" ");
}

pub fn glyph(app: *const App, mark: model.Mark) u21 {
    return switch (mark) {
        .none => ' ',
        .background => '◔',
        .working => bench.spinner(app.now, app.motion),
        .done => '◉',
        .waiting => '▲',
        .stalled => '✖',
    };
}

/// A session's mark: its Claudes' most pressing, else what tmux saw in its windows.
pub fn sessionGlyph(app: *const App, s: *const model.Session) u21 {
    const mark = App.sessionMark(s);
    return if (mark != .none) glyph(app, mark) else alertGlyph(App.sessionAlert(s));
}

/// tmux's own marks for them in a window list.
pub fn alertGlyph(alert: model.Alert) u21 {
    return switch (alert) {
        .none => ' ',
        .activity => '#',
        .bell => '!',
    };
}

fn reviewGlyph(review: model.Review) u21 {
    return switch (review) {
        .none => ' ',
        .landed => '◆',
        .reviewed => '✓',
        .queued => '»',
        .changes => '✗',
    };
}

fn reviewWord(review: model.Review) []const u8 {
    return switch (review) {
        .none => "",
        .landed => "landed",
        .reviewed => "approved",
        .queued => "queued",
        .changes => "changes",
    };
}

fn reviewInk(app: *const App, review: model.Review) vt.Style {
    return switch (review) {
        .none, .landed => ink(app, "dim", 8),
        .reviewed => ink(app, "amber", 4),
        .queued => ink(app, "violet", 5),
        .changes => ink(app, "emberdim", 1),
    };
}

pub fn cellCount(text: []const u8) usize {
    return std.unicode.utf8CountCodepoints(text) catch text.len;
}

/// A session's name in five cells or fewer: a fixed short name for the repos that have one, else
/// the name cut.
fn shortName(name: []const u8) []const u8 {
    const short = [_][2][]const u8{
        .{ "ficciones", "ficc" },
        .{ "silliest_of_gooses", "goose" },
        .{ "menard", "menrd" },
    };
    for (short) |pair| if (std.mem.eql(u8, name, pair[0])) return pair[1];
    return clip(name, 5);
}

/// The first `max` characters of `text`.
pub fn clip(text: []const u8, max: usize) []const u8 {
    var it = std.unicode.Utf8View.initUnchecked(text).iterator();
    var n: usize = 0;
    while (n < max) : (n += 1) _ = it.nextCodepointSlice() orelse break;
    return text[0..it.i];
}

/// `text` in `max` cells, as `text_mod.cut` cuts it.
pub fn clipMark(buf: []u8, text: []const u8, max: usize) []const u8 {
    return text_mod.cut(buf, text, max);
}

/// `clipMark` of `text` said at (`x`, `y`) in `max` cells.
pub fn sayCut(w: *Writer, x: usize, y: usize, text: []const u8, max: usize, fg: color.RGB, bg: color.RGB, bold: bool) !void {
    var buf: [256]u8 = undefined;
    try bench.say(w, x, y, clipMark(&buf, text, max), fg, bg, bold);
}

/// A goal's bar from `x` across `room` cells: the bar, then `N/M  P%` ending at the room's right
/// edge, then `tail` (what to try) after it when there is one. One shape in every window.
pub fn goalBar(w: *Writer, r: theme.Roles, x: usize, y: usize, room: usize, goal: tickets.Goal, hue: color.RGB, face: color.RGB, count_ink: color.RGB, tail: []const u8, tail_ink: color.RGB) !void {
    var buf: [32]u8 = undefined;
    const pct: u32 = if (goal.total == 0) 0 else goal.landed * 100 / goal.total;
    const label = std.fmt.bufPrint(&buf, "{d}/{d}  {d}%", .{ goal.landed, goal.total, pct }) catch "";
    const bar_w = room -| 1 -| cellCount(label) -| (if (tail.len > 0) cellCount(tail) + 2 else 0);
    try bench.bar(w, r, x, y, bar_w, goal.landed, goal.total, hue);
    try bench.say(w, x + 1 + bar_w, y, label, count_ink, face, false);
    if (tail.len > 0) try bench.say(w, x + 1 + bar_w + cellCount(label) + 2, y, tail, tail_ink, face, false);
}

/// The last `max` characters of `text`.
pub fn lastCells(text: []const u8, max: usize) []const u8 {
    var n = cellCount(text);
    var it = std.unicode.Utf8View.initUnchecked(text).iterator();
    while (n > max) : (n -= 1) _ = it.nextCodepointSlice();
    return text[it.i..];
}

/// Bold violet: auto mode while it is on.
pub fn autoOn(app: *const App) vt.Style {
    var style = ink(app, "violet", 5);
    style.flags.bold = true;
    return style;
}

pub fn heading(app: *const App) vt.Style {
    var style = if (app.roles) |r| rgbStyle(r.text) else ink(app, "amber", 4);
    style.flags.bold = true;
    return style;
}

/// Bold amber: what waits on the human, the current one of a row of things, the key to press.
pub fn yours(app: *const App) vt.Style {
    var style = ink(app, "amber", 4);
    style.flags.bold = true;
    return style;
}

const here_hint = " o type here ";
const plan_hint = " o the plan ";

/// What `o` does from where the keyboard is, in the column's head.
pub fn sideHint(app: *const App) []const u8 {
    // by where the keys were, not by a box over the plan: the column's cells do not change under one
    const view = app.home orelse return here_hint;
    return if (view.focus == .orchestrator and app.sided()) plan_hint else here_hint;
}

/// The feed's pick while the plan has the keys: dim ink, inverted.
pub fn dimLit(app: *const App) vt.Style {
    var style = ink(app, "dim", 8);
    style.flags.inverse = true;
    return style;
}

/// A style on Workbench's panel when it sets no background of its own.
pub fn onPanel(app: *const App, style: vt.Style) vt.Style {
    const r = app.roles orelse return style;
    var s = style;
    switch (s.bg_color.value()) {
        .none => s.bg_color = .rgb(.{ .r = r.panel.r, .g = r.panel.g, .b = r.panel.b }),
        else => {},
    }
    return s;
}

pub fn paintStyle(fg: color.RGB, bg: color.RGB, bold: bool) vt.Style {
    var s: vt.Style = .{ .fg_color = .rgb(.{ .r = fg.r, .g = fg.g, .b = fg.b }), .bg_color = .rgb(.{ .r = bg.r, .g = bg.g, .b = bg.b }) };
    s.flags.bold = bold;
    return s;
}

/// The orchestrator's column with no window of its in it: its head, and while it is off, how to
/// start it.
pub fn sideEmpty(app: *const App, w: *Writer) !void {
    const ox = app.term_w - app.view_w;
    var title_buf: [96]u8 = undefined;
    var title_cps: [64]u21 = undefined;
    var right_cps: [24]u21 = undefined;
    var title_len = codepoints(sideHead(app, &title_buf, app.view_w), &title_cps);
    if (title_len + 4 > app.view_w) title_len = 0;
    const right = right_cps[0..codepoints(sideHint(app), &right_cps)];
    const col: draw_strip.Column = .{
        .app = app,
        .w = app.view_w,
        .focused = app.columnFocused(),
        .title = title_cps[0..title_len],
        .mark_at = if (title_len > 0) 1 else null,
        .right = if (title_len + right.len + 6 <= app.view_w) right else right[0..0],
        .roles = app.roles,
    };
    var pen: Pen = .{};
    var the_feed: feed.Feed = undefined;
    var the_pulse: win_top.Pulse = undefined;
    const top: usize = win_top.height(app);
    const body: win_top.Body = if (top > 1) win_top.bodyOf(app, &the_feed, &the_pulse) else .{};
    const drawn: usize = top;
    for (0..app.view_h) |y| {
        try w.print("\x1b[{d};{d}H", .{ y + 1, ox + 1 });
        for (0..app.view_w) |x| {
            if (y == 0 or y + 1 == app.view_h or x == 0 or x + 1 == app.view_w) {
                try col.border(&pen, w, x, @intCast(y));
            } else if (y < drawn) {
                if (x == 1) try win_top.paint(app, w, &pen, body, y - 1, app.view_w - 2);
            } else {
                try pen.set(w, onPanel(app, .{}), null);
                try w.writeAll(" ");
            }
        }
    }
    if (app.orchestratorState() != .off) return;
    const off = "orchestrator off · ⏎ start it";
    if (cellCount(off) + 4 > app.view_w) return;
    try pen.set(w, ink(app, "dim", 8), null);
    if (top + 2 >= app.view_h) return;
    try w.print("\x1b[{d};{d}H{s}", .{ top + 2, ox + 3, off });
}

pub fn codepoints(text: []const u8, out: []u21) usize {
    var n: usize = 0;
    var it = std.unicode.Utf8View.initUnchecked(text).iterator();
    while (it.nextCodepoint()) |cp| : (n += 1) {
        if (n == out.len) break;
        out[n] = cp;
    }
    return n;
}

/// The orchestrator's column's head, on its top edge: its mark, its state in words and the
/// share of its context used.
pub fn sideHead(app: *const App, buf: []u8, col_w: usize) []const u8 {
    var out: Writer = .fixed(buf);
    const room = col_w -| 4;
    // what is said gives way to the room: first when it last acted, then all but its mark
    var said: u2 = 2;
    while (true) : (said -= 1) {
        out.end = 0;
        sideHeadInto(app, &out, said > 0, said > 1);
        if (said == 0 or cellCount(out.buffered()) <= room) return out.buffered();
    }
}

fn sideHeadInto(app: *const App, out: *Writer, full: bool, acted: bool) void {
    const win = app.orchestratorWindow();
    const state = app.orchestratorState();
    const mark: u21 = switch (state) {
        .working => glyph(app, .working),
        .waiting => '▲',
        .stalled => glyph(app, .stalled),
        .idle, .off => '○',
        .restarting, .down => '◌',
    };
    var when: [16]u8 = undefined;
    out.writeAll(" ") catch {};
    put(out, mark) catch {};
    if (!full) {
        out.writeAll(" ") catch {};
        return;
    }
    out.writeAll(" orchestrator · ") catch {};
    switch (state) {
        .working => out.print("working {s}", .{ago(&when, app.epoch, win.?.since)}) catch {},
        .waiting => out.writeAll("waits on you") catch {},
        .stalled => out.writeAll("stalled") catch {},
        .idle => out.writeAll("idle") catch {},
        .restarting => if (app.orchestrator().?.failed) |why| out.print("failed: {s}", .{why}) catch {} else out.writeAll("restarting") catch {},
        .off => out.writeAll("off") catch {},
        .down => out.writeAll("babylon restarting · last board") catch {},
    }
    if (acted) if (app.orchestrator()) |o| if (o.actedAt()) |at| {
        var acted_buf: [16]u8 = undefined;
        const since = ago(&acted_buf, app.epoch, @intCast(@max(1, at)));
        if (since.len > 0) out.print(" · acted {s} ago", .{since}) catch {};
    };
    if (win) |it| if (it.ctx > 0) out.print(" · ctx {d}%", .{@min(it.ctx, 999)}) catch {};
    out.writeAll(" ") catch {};
}

pub fn rowHasText(row: anytype) bool {
    for (row.items(.raw)) |raw| if (raw.hasText() and raw.content.codepoint.data != ' ') return true;
    return false;
}

const plan_keys = [_][2][]const u8{
    .{ "tab shift-tab", "the next tab, or the one before: Want, what is asked for; Making, what is being built; Made, what landed; Lately, what just happened" },
    .{ "j k, arrows", "pick a row: needs you's items, then the rail's things" },
    .{ "l h, → ←", "into the picked thing, its rows the rail and the right its ticket; and back out to the tab's things" },
    .{ "⏎, click it", "go: building or stuck, its Claude; next, start it; in the pipeline, its card; an idea, plan it; a group, into it" },
    .{ "space", "the picked ticket's whole card" },
    .{ "menu, t, d  b", "a picked ticket in the pipeline: withdraw it (asks first); bump it to the front while queued" },
    .{ "its own keys", "with the pick on a needs-you item, the keys written on it answer it" },
    .{ "/", "find" },
    .{ "esc, q", "out of a thing; the plan itself stays" },
    .{ "? .", "these keys, and ? again for what the marks mean; go to anything" },
    .{ "ctrl+space", "the menu, for everything else: t what is done to a ticket, s its session, g goals, p the panes, w windows, v the view, b babylon, . go to anything" },
    .{ "◆ ○ ⏸ ✔ ●  ✗", "being made, next or waiting, held, landed or works, to try, not right" },
};

const plan_marks = [_][2][]const u8{
    .{ "◆ all ▾", "which projects are shown: all of them, or one. Change it: menu, v, r" },
    .{ "↑ 30 unpushed", "commits landed on this computer and not pushed yet. See them and push: menu, b, p" },
    .{ "◐ auto 1/4", "auto is on: babylon starts Claudes on what is next; 1 is building of the 4 allowed at once. Settings: menu, v, comma" },
    .{ "tools 1/6", "the same count for work on the tools themselves (babylon, arena, menard), which have slots of their own" },
    .{ "✓ 17 today", "tickets that landed today" },
    .{ "▲ 2", "what is your move: questions, proposals, things sent back or held, and notices. The line under the head lists them, and menu, p, n goes to it" },
    .{ "◆ orch idle", "the orchestrator, the Claude that runs the others, and what it is doing. Open it: o" },
    .{ "≡", "the menu: ctrl+space" },
    .{ "working · +1", "what is being made now, and how many more did not fit on the line. See them all on Making's list" },
    .{ "200 not tried", "a thing that landed is on Made until you say it works (y) or is not right (n)" },
    .{ "●●◐○ ●✗○○", "a ticket's four stages: build, review, gate, land. Filled is done, turning is now, ✗ was sent back" },
    .{ "waits: load", "nothing new starts while the machine is busier than its limit" },
    .{ "waits: memory", "no new Claude starts while the machine's free memory is under its limit" },
    .{ "held %868", "the Claude working it, by its pane's number" },
    .{ "next 19", "its place in the line of what auto starts next" },
    .{ "ready · next", "ready: nothing blocks it. next: it is in the line auto starts from" },
    .{ "follow-ups", "tickets a review filed for later that are in to-do and in no goal" },
};

/// What the head's marks and the plan's odd words mean, boxed as the keys are.
pub fn legendBox(app: *App, w: *Writer) !void {
    return keysBox(app, w, &plan_marks, " what the marks mean ", 0, app.boardW());
}

/// The plan's keys, boxed over its middle until the next key.
pub fn helpBox(app: *App, w: *Writer) !void {
    return keysBox(app, w, &plan_keys, " the plan's keys ", 0, app.boardW());
}

const strip_keys = [_][2][]const u8{
    .{ "j k", "the session below or above; ⏎ types in it, space opens the Claude" },
    .{ "] [", "the next or previous Claude that waits or is done" },
    .{ "pgdn pgup", "the right pane's text a page on or back, as the wheel over it does" },
    .{ "h l  1…9", "the window left or right; that window" },
    .{ "H L  J K", "move the window; move the session" },
    .{ "; '", "the window narrower, wider" },
    .{ "c  x  z", "a new window; close it; the whole width" },
    .{ "/", "jump: windows, Claudes and tickets" },
    .{ "b n g", "the board; the inbox; the gate's modal" },
    .{ "O m", "the overview; the menu" },
    .{ "i Esc", "type in the pane again" },
    .{ "ctrl+space", "the menu" },
    .{ "Q", "leave; the sessions keep running" },
};

/// The session list's keys, boxed over the strip.
fn stripHelp(app: *App, w: *Writer) !void {
    return keysBox(app, w, &strip_keys, " the keys ", app.term_w - app.view_w, app.view_w);
}

/// `list`'s keys boxed over the middle of the `width` columns from `left`, with `title`.
fn keysBox(app: *App, w: *Writer, list: []const [2][]const u8, title: []const u8, left: u16, width: u16) !void {
    const bw: u16 = @min(width -| 4, 60);
    const inner = bw -| 4;
    const x = left + (width -| bw) / 2;
    const edge = ink(app, "dim", 8);
    var pen: Pen = .{};
    if (bw < 32) return;
    var rows: usize = 0;
    for (list) |pair| {
        var rest = pair[1];
        rows += @intFromBool(rest.len == 0);
        while (rest.len > 0) : (rows += 1) rest = text_mod.breakLine(rest, inner - 14).rest;
    }
    // on a screen too short for every line whole, a line each, cut
    const whole = rows + 3 < app.view_h;
    if (!whole) rows = list.len;
    var y: u16 = @min(3, app.view_h -| (rows + 3));
    if (y == 0) return;
    try pen.set(w, edge, null);
    try w.print("\x1b[{d};{d}H╭─", .{ y, x + 1 });
    try pen.set(w, heading(app), null);
    try w.writeAll(title);
    try pen.set(w, edge, null);
    for (cellCount(title) + 1..bw - 2) |_| try w.writeAll("─");
    try w.writeAll("╮");
    for (list) |pair| {
        var rest = pair[1];
        var key = pair[0];
        while (rest.len > 0 or key.len > 0) {
            const broken: text_mod.Line = if (whole) text_mod.breakLine(rest, inner - 14) else .{ .line = rest, .rest = "", .gap = 0 };
            rest = broken.rest;
            y += 1;
            try pen.set(w, edge, null);
            try w.print("\x1b[{d};{d}H│ ", .{ y, x + 1 });
            try pen.set(w, heading(app), null);
            try fitted(w, key, 14);
            try pen.set(w, .{}, null);
            try fitted(w, broken.line, inner - 14);
            try pen.set(w, edge, null);
            try w.writeAll(" │");
            key = "";
        }
    }
    y += 1;
    try boxLine(w, &pen, edge, ink(app, "dim", 8), x, y, "any key puts this away", inner);
    y += 1;
    try pen.set(w, edge, null);
    try w.print("\x1b[{d};{d}H╰", .{ y, x + 1 });
    for (0..bw - 2) |_| try w.writeAll("─");
    try w.writeAll("╯");
}

pub fn boxLine(w: *Writer, pen: *Pen, edge: vt.Style, style: vt.Style, x: u16, y: u16, text: []const u8, inner: u16) !void {
    try pen.set(w, edge, null);
    try w.print("\x1b[{d};{d}H│ ", .{ y, x + 1 });
    try pen.set(w, style, null);
    try fitted(w, text, inner);
    try pen.set(w, edge, null);
    try w.writeAll(" │");
}

/// Where the pipeline has a card, said: its glyph and word, then for one queued its place in its
/// repo's line, and for one being gated how long it has been there.
pub fn cardStage(app: *const App, card: *const tickets.Card, mark: u21, word: []const u8, buf: []u8) []const u8 {
    var out: Writer = .fixed(buf);
    if (mark != 0) out.print("{u} ", .{mark}) catch {};
    out.writeAll(word) catch {};
    const s = card.stage.?;
    const eql = std.mem.eql;
    if (eql(u8, s, "queued") and card.ask == null) {
        const place = queuePlace(app, card);
        const suffix = if (place % 100 / 10 == 1) "th" else switch (place % 10) {
            1 => "st",
            2 => "nd",
            3 => "rd",
            else => "th",
        };
        out.print(" · {d}{s}", .{ place, suffix }) catch {};
    } else if (eql(u8, s, "verifying") or eql(u8, s, "reviewing") or eql(u8, s, "landing")) {
        var age: [8]u8 = undefined;
        if (tickets.epochOf(card.stage_at)) |at| out.print(" · {s}", .{ago(&age, app.epoch, @intCast(@max(1, at)))}) catch {};
    }
    return out.buffered();
}

/// A queued card's place in its repo's line, from 1: babylon runs a repo's queued tickets in the
/// order they were submitted, then by number.
fn queuePlace(app: *const App, card: *const tickets.Card) usize {
    const b = if (app.board) |*b| b else return 1;
    const eql = std.mem.eql;
    const mine = card.submitted_at orelse "";
    var place: usize = 1;
    for (b.cards()) |*other| {
        if (other.id == card.id or other.stage == null or !eql(u8, other.stage.?, "queued")) continue;
        if (!eql(u8, other.repo orelse "", card.repo orelse "")) continue;
        const at = other.submitted_at orelse "";
        if (std.mem.order(u8, at, mine) == .lt or (eql(u8, at, mine) and other.id < card.id)) place += 1;
    }
    return place;
}

/// A model id as a card says it: `claude-opus-5-5` is `opus`.
pub fn modelName(id: []const u8) []const u8 {
    const rest = if (std.mem.startsWith(u8, id, "claude-")) id["claude-".len..] else return id;
    return rest[0 .. std.mem.indexOfScalar(u8, rest, '-') orelse rest.len];
}

fn reportInk(app: *const App) vt.Style {
    return if (app.report_failed) ink(app, "emberdim", 1) else ink(app, "amber", 4);
}

/// babylon's answer to the report key, where the key was pressed: directly under the picked feed
/// line while the feed has the keys; else the last row of the view.
fn reportSaid(app: *App, w: *Writer, text: []const u8) !void {
    const ox = app.term_w - app.view_w;
    var pen: Pen = .{};
    var cb: [256]u8 = undefined;
    try pen.set(w, reportInk(app), null);
    var f: feed.Feed = undefined;
    if (app.feedOf(&f)) if (app.feedPick(&f)) |on| if (app.feedFocused() and on.line + win_top.feed_y + 2 < app.view_h) {
        const room = app.view_w -| 4;
        const shown = clipMark(&cb, text, room);
        try w.print("\x1b[{d};{d}H{s}", .{ on.line + win_top.feed_y + 2, ox + 3, shown });
        for (cellCount(shown)..room) |_| try w.writeAll(" ");
        return;
    };
    try w.print("\x1b[{d};{d}H{s}", .{ app.view_h, ox + 1, clipMark(&cb, text, app.view_w) });
}

fn styleColor(c: ground_mod.Color) vt.Style.Color {
    return switch (c) {
        .none => .none,
        .rgb => |v| rgbStyle(.{ .r = v[0], .g = v[1], .b = v[2] }).fg_color,
        .idx => |n| .palette(n),
    };
}

/// A goal ref in bold and the ref under the pointer underlined, drawn over what the frame drew;
/// both take the goal's hue on the ground the frame drew the ref on, read back from its bytes. A
/// ref on an inverse row keeps the row's own colours, inverse, with the bold and underline.
/// Nothing is drawn while a peek, popup, prompt or menu is over the plan.
fn refCues(app: *App, w: *Writer) !void {
    if (app.look != null or app.popup != null or app.prompt != null or app.menu != null) return;
    const hover = app.grab.refAt(.{ .x = app.pointer.x, .y = app.pointer.y });
    var it = app.grab.refIter();
    while (it.next()) |ref| {
        const under = if (hover) |h| h.x == ref.x and h.y == ref.y else false;
        if (!ref.goal and !under) continue;
        const ground = ground_mod.at(w.buffered(), ref.x, ref.y) orelse continue;
        var style = ink(app, "violet", 5);
        style.bg_color = styleColor(ground.bg);
        if (ground.inverse) {
            style.fg_color = styleColor(ground.fg);
            style.flags.inverse = true;
        }
        style.flags.bold = ref.goal;
        if (under) style.flags.underline = .single;
        var pen: Pen = .{};
        try w.print("\x1b[{d};{d}H", .{ ref.y + 1, ref.x + 1 });
        try pen.set(w, style, null);
        try w.print("{s}\x1b[0m", .{ref.text});
    }
}

/// The cells the mouse has picked, drawn inverted over what the frame drew.
fn grabOverlay(app: *App, w: *Writer) !void {
    try refCues(app, w);
    if (app.ref_on) |at| if (app.look == null and app.popup == null and app.prompt == null and app.menu == null) {
        if (app.grab.refNth(at)) |ref| {
            var pen: Pen = .{};
            try w.print("\x1b[{d};{d}H", .{ ref.y + 1, ref.x + 1 });
            try pen.set(w, chip(app), null);
            try w.print("{s}\x1b[0m", .{ref.text});
        }
    };
    if (!try app.grab.settle(app.gpa)) return;
    const sel = app.grab.sel.?;
    var i: usize = 0;
    while (app.grab.spans(sel, i)) |picked| : (i += 1) {
        try w.print("\x1b[{d};{d}H\x1b[0;7m{s}\x1b[0m", .{ picked.y + 1, picked.x + 1, picked.text });
    }
}

/// One frame: the current session's strip (and, mid-slide, the one being left) or the
/// overview in its place, the menu or prompt when open, and the cursor.
pub fn frame(app: *App, w: *Writer, what: What) !void {
    try w.writeAll("\x1b[?2026h\x1b[?25l\x1b[0m");
    const cursor = try screen(app, w, what);
    try trailer(app, w, cursor);
    try w.writeAll("\x1b[?2026l");
}

/// The cells of a frame: all that the screen shows, as bytes a terminal draws, and where the
/// cursor goes. What is not a cell (modes, shape, passthrough) is `trailer`.
pub fn screen(app: *App, w: *Writer, what: What) !?Cursor {
    app.settleLit();
    app.grab.begin();
    // the builder row a click goes to is the one this frame draws, or none
    @import("rollup.zig").builder_at = null;
    // and the step rows a click picks, so a card no longer drawn takes no click
    @import("rollup.zig").step_at.n = 0;
    bench.spun = false;
    if (what == .all) {
        // Not 2J: erasing the whole display takes the terminal's kitty pictures with it.
        try w.writeAll("\x1b[H\x1b[J");
    }
    var cursor: ?Cursor = null;
    if (app.overview) |spot| {
        try draw_strip.overview(app, w, spot);
        try draw_strip.modeRow(app, w);
    } else if (app.home) |view| {
        draw_plan.column_cursor = null;
        // recorded first: a window the plan draws over it takes its cells
        if (app.sideShown() or app.sided()) try win_top.record(app, app.term_w - app.view_w);
        if (!app.columnAlone()) try draw_plan.planView(app, w, view);
        try draw_strip.modeRow(app, w);
        // the orchestrator's window beside it, once arena is in its session
        if (app.sideShown()) {
            cursor = try draw_strip.strip(app, w, app.cur().?, 0, what);
        } else if (app.sided()) try sideEmpty(app, w);
        if (draw_plan.column_cursor) |at| cursor = at;
    } else {
        if (app.yoff != 0) if (app.sessionById(app.prev)) |leaving| {
            const way: i32 = if (app.yoff > 0) 1 else -1;
            _ = try draw_strip.strip(app, w, leaving, app.yoff - way * @as(i32, app.view_h), .all);
        };
        if (app.cur()) |s| {
            cursor = try draw_strip.strip(app, w, s, app.yoff, what);
            try draw_strip.dots(app, w, s);
        }
    }

    if (app.look) |look| try draw_popup.lookBox(app, w, look);
    if (app.strip_help and app.overlay() == false) try stripHelp(app, w);
    if (app.popup) |pop| {
        try draw_popup.popupBox(app, w, pop);
        cursor = null;
    }
    if (app.prompt) |*prompt| {
        cursor = if (prompt.multiline()) try draw_prompt.wordsModal(app, w, prompt) else if (prompt.what == .why or prompt.what == .setting) try draw_prompt.wordsLine(app, w, prompt) else if (prompt.what == .find) try draw_prompt.findLine(app, w) else try draw_prompt.promptBox(app, w, prompt);
    } else if (app.menu) |open| {
        try draw_prompt.menuBox(app, w, open);
        cursor = null;
    }
    try grabOverlay(app, w);
    if (app.report_said) |text| try reportSaid(app, w, text);
    if (app.tmuxSilent()) |secs| {
        var said: [48]u8 = undefined;
        // the spaces clear the hint this is written over, which a short count would leave the end of
        try reportSaid(app, w, std.fmt.bufPrint(&said, "tmux not answering · {d}s            ", .{secs}) catch "tmux not answering");
    }
    if (app.start_refused) |text| if (plan_ctl.planShown(app)) try reportSaid(app, w, text);
    return cursor;
}

/// What a frame says that is no cell: the keys mode, the cursor, the pointer shape and what is
/// passed through to the terminal.
pub fn trailer(app: *App, w: *Writer, cursor: ?Cursor) !void {
    const asking = if (app.prompt) |prompt| prompt.multiline() else app.typing();
    if (asking != app.words_keys) {
        // modifyOtherKeys 1: a terminal sends Shift+Enter and Ctrl+Enter as their own keys, not as
        // Enter: a words modal reads the first, and Claude Code in a pane both
        try w.writeAll(if (asking) "\x1b[>4;1m" else "\x1b[>4;0m");
        app.words_keys = asking;
    }
    try w.writeAll("\x1b[0m");
    if (cursor) |at| try w.print("\x1b[{d};{d}H\x1b[?25h", .{ at.y + 1, at.x + 1 });
    if (app.shape_due) try w.print("\x1b]22;{s}\x1b\\", .{app.shape});
    app.shape_due = false;
    try w.writeAll(app.out.items);
    app.out.clearRetainingCapacity();
}

pub fn repeat(w: *Writer, x: usize, y: usize, cell_glyph: []const u8, n: usize, fg: color.RGB, bg: color.RGB) !void {
    var buf: [1024]u8 = undefined;
    var out: Writer = .fixed(&buf);
    for (0..n) |_| out.writeAll(cell_glyph) catch break;
    try bench.say(w, x, y, out.buffered(), fg, bg, false);
}

pub fn stepHue(r: theme.Roles, state: []const u8) struct { word: []const u8, lead: color.RGB, filled: bool } {
    const eql = std.mem.eql;
    if (eql(u8, state, "building")) return .{ .word = "building", .lead = r.building, .filled = false };
    if (eql(u8, state, "landing")) return .{ .word = "landing", .lead = r.checking, .filled = false };
    if (eql(u8, state, "reviewing") or eql(u8, state, "verifying")) return .{ .word = state, .lead = r.checking, .filled = false };
    if (eql(u8, state, "failed") or eql(u8, state, "sent_back")) return .{ .word = "sent back", .lead = r.failed, .filled = true };
    if (eql(u8, state, "next")) return .{ .word = "next", .lead = r.dim, .filled = false };
    if (eql(u8, state, "to_try")) return .{ .word = "▲ to try", .lead = r.you, .filled = true };
    return .{ .word = "todo", .lead = r.dim, .filled = false };
}

pub fn goalHue(b: *const tickets.Board, r: theme.Roles, goal: tickets.Goal) color.RGB {
    if (goal.repo) |repo| return repoHue(r, repo).hue;
    if (goal.children.len > 0) {
        const totals = repoTotals(b, goal);
        for (totals.total, 0..) |n, i| if (n > 0) return r.repo[i];
        return r.dim;
    }
    for (b.cards()) |card| if (card.id == goal.epic) return repoHue(r, card.repo).hue;
    for (goal.steps) |step| for (b.cards()) |card| if (card.id == step.ticket) return repoHue(r, card.repo).hue;
    return r.dim;
}

/// A step as a chip at (`x`, `y`): its number and where it is.
pub fn stepChip(w: *Writer, r: theme.Roles, x: usize, y: usize, step: tickets.Step) !usize {
    const look = stepHue(r, step.state);
    var buf: [48]u8 = undefined;
    const label = std.fmt.bufPrint(&buf, "#{d} {s}", .{ step.ticket, look.word }) catch "";
    return bench.chipInk(w, r, x, y, label, look.lead, if (look.filled) r.on_accent else r.text, look.filled);
}

const RepoTotals = struct {
    landed: [theme.Roles.repo_names.len]u32 = @splat(0),
    total: [theme.Roles.repo_names.len]u32 = @splat(0),
};

/// Landed and total steps per repo (in `Roles.repo_names` order) over the leaf goals under a
/// parent goal, each leaf's own `repo` and counts; zeros for a leaf.
pub fn repoTotals(b: *const tickets.Board, goal: tickets.Goal) RepoTotals {
    var out: RepoTotals = .{};
    if (b.plan()) |given| addLeaves(given, goal, &out, 0);
    return out;
}

fn addLeaves(given: *const tickets.Plan, goal: tickets.Goal, out: *RepoTotals, depth: u8) void {
    if (depth > 8) return;
    for (goal.children) |child| {
        const kid = for (given.goals) |g| {
            if (g.epic == child) break g;
        } else continue;
        if (kid.children.len > 0) {
            addLeaves(given, kid, out, depth + 1);
            continue;
        }
        const at = for (theme.Roles.repo_names, 0..) |name, i| {
            if (std.mem.eql(u8, name, kid.repo orelse "")) break i;
        } else continue;
        out.landed[at] += kid.landed;
        out.total[at] += kid.total;
    }
}

/// A parent goal's repo chips, each with its landed and total steps, right-aligned so the last
/// ends at `right`; a leaf goal has none, its colour says its repo. Chips that do not fit in
/// `room` cells are left out. The cells they take, with a gap before each.
pub fn goalChips(w: *Writer, r: theme.Roles, b: *const tickets.Board, goal: tickets.Goal, right: usize, room: usize, y: u16) !usize {
    if (goal.children.len == 0) return 0;
    const totals = repoTotals(b, goal);
    var taken: usize = 0;
    var shown: usize = 0;
    for (0..theme.Roles.repo_names.len) |i| {
        if (totals.total[i] == 0) continue;
        const width = chipCells(totals, i) + 1;
        if (taken + width > room) break;
        taken += width;
        shown = i + 1;
    }
    var x = right -| taken;
    for (0..shown) |i| {
        if (totals.total[i] == 0) continue;
        var buf: [24]u8 = undefined;
        const label = chipLabel(&buf, totals, i);
        x += 1;
        x += try bench.chipInk(w, r, x, y, label, r.repo[i], r.text, false);
    }
    return taken;
}

/// A chip's words: the repo's glyph and its counts, each in two cells so a count that grows a
/// digit does not move the chips or the name beside them.
fn chipLabel(buf: []u8, totals: RepoTotals, i: usize) []const u8 {
    return std.fmt.bufPrint(buf, "{s} {d:>2}/{d:>2}", .{ repo_glyphs[i], totals.landed[i], totals.total[i] }) catch "";
}

fn chipCells(totals: RepoTotals, i: usize) usize {
    var buf: [24]u8 = undefined;
    return cellCount(chipLabel(&buf, totals, i)) + 2;
}

/// Nerd Font glyphs, one a repo, in `Roles.repo_names`' order.
pub const repo_glyphs = [_][]const u8{ "\u{f120}", "\u{f1b3}", "\u{f013}", "\u{f0ad}", "\u{f015}" };

pub fn repoHue(r: theme.Roles, repo: ?[]const u8) struct { glyph: []const u8, hue: color.RGB } {
    for (theme.Roles.repo_names, 0..) |name, i| if (std.mem.eql(u8, name, repo orelse "")) return .{ .glyph = repo_glyphs[i], .hue = r.repo[i] };
    return .{ .glyph = "\u{f10c}", .hue = r.dim };
}

/// The cells menard's words take on a card's state chip, and the 3 of its age after them: the chip
/// is as wide on every line, so what follows it does not move.
const menard_say_cells = 40;
/// How long a cancelled run stays said, in seconds, before the session's last word shows again.
const cancelled_shown_s = 60;
const spaces = "                                        ";

/// What menard last said of the work of the Claude holding `card` and how long ago, in the
/// colour of what it was; null when it has said nothing.
fn menardSay(app: *const App, card: *const tickets.Card, r: theme.Roles, buf: []u8) ?struct { label: []const u8, ink: color.RGB } {
    const last = menard_feed.of(app.menard.items, card.holder() orelse return null) orelse return null;
    var cut_buf: [128]u8 = undefined;
    var age_buf: [8]u8 = undefined;
    var run_buf: [64]u8 = undefined;
    var since = last.at;
    var words = last.say();
    var tinted: ?color.RGB = null;
    if (last.run) |run| {
        if (run.state == .running) {
            since = run.started;
            words = if (app.cancelling == run.id) (std.fmt.bufPrint(&run_buf, "cancelling\u{2026} #{d} {s}", .{ run.id, run.what() }) catch "cancelling\u{2026}") else (std.fmt.bufPrint(&run_buf, "running {s} #{d}", .{ run.what(), run.id }) catch "running");
            tinted = if (app.cancelling == run.id) r.dim else r.building;
        } else if (run.state == .cancelled and app.epoch - run.ended < cancelled_shown_s) {
            since = run.ended;
            words = std.fmt.bufPrint(&run_buf, "cancelled #{d} {s}", .{ run.id, run.what() }) catch "cancelled";
            tinted = r.dim;
        }
    }
    if (words.len == 0) return null;
    const age = ago(&age_buf, app.epoch, @intCast(@max(0, since)));
    const said = clipMark(&cut_buf, words, menard_say_cells);
    const label = std.fmt.bufPrint(buf, "\u{f013} {s}{s} {s}{s}", .{ said, spaces[0 .. menard_say_cells - cellCount(said)], spaces[0..3 -| age.len], age }) catch return null;
    const tint = tinted orelse switch (last.kind) {
        .red => r.failed,
        .green => r.landed,
        .edit, .quiet => r.text,
        .refused => r.you,
    };
    return .{ .label = label, .ink = tint };
}

/// What a card says of where it is, as a chip: a question open, sent back, proposed, where the
/// pipeline has it, what it waits on, who holds it.
pub fn benchState(app: *const App, card: *const tickets.Card, r: theme.Roles, buf: []u8) ?struct { label: []const u8, lead: color.RGB, words: color.RGB, filled: bool } {
    const eql = std.mem.eql;
    const stage = card.stage orelse "";
    if (card.proposal != null) return .{ .label = "▲ proposed", .lead = r.you, .words = r.on_accent, .filled = true };
    if (card.status == .@"try") return .{ .label = "▲ try it", .lead = r.you, .words = r.on_accent, .filled = true };
    if (card.isEpic()) {
        const got = if (app.board) |*b| b.epicProgress(card.id) else null;
        const label = if (got) |g| std.fmt.bufPrint(buf, "◆ epic {d}/{d}", .{ g.landed, g.total }) catch "◆ epic" else "◆ epic";
        return .{ .label = label, .lead = r.dim, .words = r.text, .filled = false };
    }
    if (card.ask != null and !eql(u8, stage, "queued")) return .{ .label = "▲ asks you", .lead = r.you, .words = r.on_accent, .filled = true };
    if (app.board) |*b| if (b.paused(card.id)) return .{ .label = "⏸ paused", .lead = r.queued, .words = r.text, .filled = false };
    if (eql(u8, stage, "failed")) return .{ .label = "\u{f0e2} sent back", .lead = r.failed, .words = r.on_accent, .filled = true };
    if (stage.len > 0 and !(eql(u8, stage, "queued") and card.ask != null)) {
        const mark: []const u8, const lead = if (eql(u8, stage, "queued")) .{ "\u{f017}", r.queued } else if (eql(u8, stage, "verifying")) .{ "\u{f00c}", r.checking } else if (eql(u8, stage, "reviewing")) .{ "\u{f06e}", r.checking } else if (eql(u8, stage, "landed")) .{ "\u{f135}", r.landed } else .{ "\u{f017}", r.dim };
        var inner: [64]u8 = undefined;
        const said = cardStage(app, card, 0, stage, &inner);
        return .{ .label = std.fmt.bufPrint(buf, "{s} {s}", .{ mark, said }) catch said, .lead = lead, .words = r.text, .filled = false };
    }
    if (card.clash) |words| return .{ .label = std.fmt.bufPrint(buf, "◷ {s}", .{words}) catch "◷ clash", .lead = r.dim, .words = r.dim, .filled = false };
    if (card.blocked_by.len > 0) return .{ .label = std.fmt.bufPrint(buf, "\u{f0c1} waits #{d}", .{card.blocked_by[0]}) catch "waits", .lead = r.dim, .words = r.dim, .filled = false };
    if (card.waiting_on) |on| return .{ .label = on.say(buf), .lead = r.dim, .words = r.dim, .filled = false };
    if (card.status == .doing) return if (card.holder() != null or card.held_outside_by != null)
        if (menardSay(app, card, r, buf)) |m| .{ .label = m.label, .lead = m.ink, .words = m.ink, .filled = false } else .{ .label = "\u{f013} building", .lead = r.building, .words = r.text, .filled = false }
    else
        .{ .label = "\u{f10c} no Claude", .lead = r.failed, .words = r.text, .filled = false };
    return null;
}
