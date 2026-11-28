const std = @import("std");
const text_mod = @import("text.zig");
const vt = @import("ghostty-vt");
const layout = @import("layout.zig");
const menu = @import("menu.zig");
const color = @import("color.zig");
const theme = @import("theme.zig");
const bench = @import("parts.zig");
const grab_mod = @import("grab.zig");
const app_mod = @import("app.zig");
const tickets = @import("board.zig");
const feed = @import("feed.zig");
const sheets = @import("plan.zig");
const goal_mod = @import("goal.zig");
const win_plan = @import("win_plan.zig");

const win_driving = @import("win_driving.zig");
const win_now = @import("win_now.zig");
const win_move = @import("win_move.zig");
const win_foot = @import("win_foot.zig");
const win_modal = @import("win_modal.zig");
const win_repos = @import("win_repos.zig");
const win_scope = @import("win_scope.zig");
const win_feed = @import("win_feed.zig");
const win_next = @import("win_next.zig");
const win_goals = @import("win_goals.zig");
const win_into = @import("win_into.zig");
const win_unplanned = @import("win_unplanned.zig");
const App = app_mod.App;
const Session = app_mod.Session;
const Window = app_mod.Window;
const Pane = app_mod.Pane;
const Writer = std.Io.Writer;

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

fn put(w: *Writer, cp: u21) !void {
    var buf: [4]u8 = undefined;
    const n = std.unicode.utf8Encode(cp, &buf) catch return w.writeAll(" ");
    try w.writeAll(buf[0..n]);
}

fn rgbStyle(c: color.RGB) vt.Style {
    return .{ .fg_color = .rgb(.{ .r = c.r, .g = c.g, .b = c.b }) };
}

/// A foreground from the machine palette, or an ANSI colour when there is none to read.
pub fn ink(app: *const App, comptime name: []const u8, fallback: u8) vt.Style {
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

const Column = struct {
    app: *const App,
    w: u16,
    focused: bool,
    /// A window held by its title would take this one's place.
    drop: bool = false,
    title: []const u21,
    /// The cell of the title that is the window's mark, drawn in amber.
    mark_at: ?usize = null,
    /// Dim at the right end of its top edge.
    right: []const u21 = &.{},

    /// Drawn as Workbench's window: a title bar, a panel for sides and a well along the foot.
    roles: ?theme.Roles = null,

    fn benchBorder(col: Column, r: theme.Roles, pen: *Pen, w: *Writer, cx: usize, y: u16) !void {
        const app = col.app;
        const quiet = !col.focused;
        if (y == 0) {
            const face = if (quiet) r.tile else r.raised;
            const right_at = col.w -| 2 -| col.right.len;
            var style = paintStyle(r.text, face, false);
            var cp: u21 = ' ';
            if (cx >= 2 and cx - 2 < col.title.len) {
                cp = col.title[cx - 2];
                style = paintStyle(if (col.mark_at == cx - 2) r.accent else if (quiet) r.dim else r.text, face, true);
            } else if (cx >= right_at and cx < col.w -| 2) {
                cp = col.right[cx - right_at];
                style = paintStyle(r.dim, face, false);
            } else if (!quiet and cx > 2 + col.title.len and cx + 1 < right_at) {
                cp = '═';
                style = paintStyle(r.accent.mix(r.raised, 0.5), face, false);
            }
            try pen.set(w, style, null);
            return put(w, cp);
        }
        if (y == app.view_h - 1) {
            const hint = if (app.normal) "i insert" else "esc normal";
            const said = "❯ tell the orchestrator…";
            const right_at = col.w -| 2 -| cellCount(hint);
            var style = paintStyle(r.dim, r.well, false);
            var cp: u21 = ' ';
            if (cx >= 2 and cx - 2 < cellCount(said) and cx + 1 < right_at) {
                var it = std.unicode.Utf8View.initUnchecked(said).iterator();
                for (0..cx - 2) |_| _ = it.nextCodepoint();
                cp = it.nextCodepoint() orelse ' ';
                if (cx == 2) style = paintStyle(r.accent, r.well, true);
            } else if (cx >= right_at and cx < col.w -| 2) {
                var it = std.unicode.Utf8View.initUnchecked(hint).iterator();
                for (0..cx - right_at) |_| _ = it.nextCodepoint();
                cp = it.nextCodepoint() orelse ' ';
            }
            try pen.set(w, style, null);
            return put(w, cp);
        }
        try pen.set(w, paintStyle(r.text, r.panel, false), null);
        try put(w, ' ');
    }

    /// The border cell at (`cx`, `y`) of the column: the frame and the title in its top edge.
    fn border(col: Column, pen: *Pen, w: *Writer, cx: usize, y: u16) !void {
        const app = col.app;
        if (col.roles) |r| return col.benchBorder(r, pen, w, cx, y);
        const h = app.view_h;
        const top = y == 0;
        const bottom = y == h - 1;

        if (top and cx >= 2 and cx - 2 < col.title.len) {
            const marked = col.mark_at == cx - 2;
            try pen.set(w, if (col.focused or col.drop) chip(app) else if (marked) ink(app, "amber", 4) else ink(app, "dim", 8), null);
            return put(w, col.title[cx - 2]);
        }
        const right_at = col.w -| 2 -| col.right.len;
        if (top and cx >= right_at and cx < col.w -| 2) {
            try pen.set(w, ink(app, "dim", 8), null);
            return put(w, col.right[cx - right_at]);
        }

        // normal mode stops the focused column's gradient and dims it
        const turning = col.focused and !app.normal;
        const style: vt.Style = if (app.theme) |t| rgbStyle(theme.gradient(
            if (turning) t.amber else t.amberdim,
            if (turning) t.violet else t.emberdim,
            theme.around(col.w, h, cx, y),
            if (turning) app.phase else 0,
        )) else .{ .fg_color = .palette(if (turning) 4 else 8) };
        try pen.set(w, style, null);
        const left = cx == 0;
        const right = cx == col.w - 1;
        try put(w, if (top) (if (left) '╭' else if (right) '╮' else '─') else if (bottom) (if (left) '╰' else if (right) '╯' else '─') else '│');
    }
};

/// Under the strip, the foot row: `◆ home b ▲ N`, the session with a dot per window (the filled one
/// is the window in view, any other with something to say shows its mark), `s go to` and `≡`,
/// the mode at its right end. Every part keeps its cells.
pub fn dots(app: *const App, w: *Writer, s: *const Session) !void {
    const ox = app.term_w - app.view_w;
    var pen: Pen = .{};
    try w.print("\x1b[{d};{d}H", .{ app.view_h + 1, ox + 1 });
    try pen.set(w, .{}, null);
    for (0..app.view_w) |_| try w.writeAll(" ");
    try modeCorner(app, w, &pen);
    if (app.normal) return normalKeys(app, w, &pen);
    if (app.over_dots) if (try tabs(app, w, &pen, s)) return;
    const f = layout.foot(app.view_w, s.wins.items.len) orelse return;
    const dim = ink(app, "dim", 8);
    if (app.board != null) {
        try footAt(app, w, layout.Foot.home);
        try pen.set(w, ink(app, "amber", 4), null);
        try w.writeAll("◆ home b");
        if (app.needsCount() > 0) {
            try footAt(app, w, layout.Foot.needs);
            try pen.set(w, heading(app), null);
            try w.print("▲ {d}", .{@min(app.needsCount(), 99)});
        }
    }
    try pen.set(w, dim, null);
    try footAt(app, w, f.session - (if (f.wide) @as(usize, 3) else 2));
    try w.writeAll("│");
    try footAt(app, w, f.session);
    const repo = app.sessionRepo(app.sessionIndex(s.id) orelse 0);
    if (repoEdge(app, repo)) |edge| {
        try pen.set(w, edge, null);
        try w.writeAll("▌");
        try w.writeAll(repoIcon(app, repo) orelse "  ");
    }
    try footAt(app, w, f.session + 4);
    try pen.set(w, .{}, null);
    try fitted(w, s.name, f.name_w);
    for (s.wins.items, 0..) |win, i| {
        const here = i == s.focus;
        const mark = app.mark(s, win);
        try footAt(app, w, f.dots + f.step * i);
        try pen.set(w, if (here or mark != .none) ink(app, "amber", 4) else dim, null);
        try put(w, if (here) '●' else if (mark != .none) glyph(app, mark) else if (win.alert != .none) alertGlyph(win.alert) else '○');
        if (f.wide) {
            try pen.set(w, dim, null);
            try w.print(" {d}", .{i + 1});
        }
    }
    try pen.set(w, dim, null);
    try footAt(app, w, f.go - (if (f.wide) @as(usize, 3) else 2));
    try w.writeAll("│");
    try footAt(app, w, f.go);
    try w.writeAll("s go to");
    try footAt(app, w, f.menu);
    try w.writeAll("≡");
    if (f.wide and f.end + layout.Foot.mode_w + 1 <= app.view_w) {
        try footAt(app, w, app.view_w - layout.Foot.mode_w - 1);
        try w.writeAll("INSERT ^space");
    }
}

/// Moves the cursor to cell `x` of the foot row.
fn footAt(app: *const App, w: *Writer, x: usize) !void {
    try w.print("\x1b[{d};{d}H", .{ app.view_h + 1, app.term_w - app.view_w + x + 1 });
}

const normal_label = "NORMAL";
const normal_keys = "j k session  ] [ next waiting  ⏎ go  s go to  b home  i insert";

/// `NORMAL` in the accent at the bottom-left corner of the screen while in normal mode, and the
/// cells it takes blank otherwise.
fn modeCorner(app: *const App, w: *Writer, pen: *Pen) !void {
    const ox = app.term_w - app.view_w;
    try w.print("\x1b[{d};1H", .{app.view_h + 1});
    if (app.normal) {
        try pen.set(w, ink(app, "amber", 4), null);
        try w.writeAll(normal_label);
    } else {
        try pen.set(w, .{}, null);
        for (0..@min(normal_label.len, ox)) |_| try w.writeAll(" ");
    }
}

/// In normal mode the row of dots is the keys that can be pressed, written out.
fn normalKeys(app: *const App, w: *Writer, pen: *Pen) !void {
    var buf: [48]u8 = undefined;
    const typed = if (app.hash_len) |len| std.fmt.bufPrint(&buf, "open #{s}▏  ⏎ open  esc cancel", .{app.hash[0..len]}) catch normal_keys else normal_keys;
    try keysLine(app, w, pen, typed);
}

fn keysLine(app: *const App, w: *Writer, pen: *Pen, text: []const u8) !void {
    const ox = app.term_w - app.view_w;
    const start = (app.view_w -| cellCount(text)) / 2;
    try w.print("\x1b[{d};{d}H", .{ app.view_h + 1, ox + start + 1 });
    try pen.set(w, ink(app, "dim", 8), null);
    var cb: [256]u8 = undefined;
    try w.writeAll(clipMark(&cb, text, app.view_w));
}

const type_hint = "Ctrl+Space / i to type";

/// The row under the overview and the board: no dots there, but the mode is shown all the same.
fn modeRow(app: *const App, w: *Writer) !void {
    const ox = app.term_w - app.view_w;
    var pen: Pen = .{};
    try w.print("\x1b[{d};{d}H", .{ app.view_h + 1, ox + 1 });
    try pen.set(w, .{}, null);
    for (0..app.view_w) |_| try w.writeAll(" ");
    try modeCorner(app, w, &pen);
    if (app.overview == null and app.drawerOpen()) return keysLine(app, w, &pen, if (app.columnFocused() and !app.normal) "INSERT" else drawer_hint);
    if (app.normal) try keysLine(app, w, &pen, type_hint);
}

const drawer_hint = "NORMAL · o close · i type";

/// With the pointer on the row of dots, each window's number and name in their place, the one in
/// view a chip and any other with something to say its mark. False when they do not fit.
fn tabs(app: *const App, w: *Writer, pen: *Pen, s: *const Session) !bool {
    var widths: [app_mod.max_tabs]usize = undefined;
    const all = App.tabWidths(s, &widths);
    var x = layout.tabsStart(app.view_w, all) orelse return false;
    const ox = app.term_w - app.view_w;
    for (s.wins.items, all, 0..) |win, width, i| {
        const here = i == s.focus;
        const mark = app.mark(s, win);
        try w.print("\x1b[{d};{d}H", .{ app.view_h + 1, ox + x + 1 });
        try pen.set(w, if (here) chip(app) else ink(app, "dim", 8), null);
        try w.print("{d} ", .{i + 1});
        try pen.set(w, if (here) chip(app) else .{}, null);
        var cb: [64]u8 = undefined;
        try w.writeAll(clipMark(&cb, win.name, app_mod.tab_name));
        try w.writeAll(" ");
        try pen.set(w, if (here) chip(app) else ink(app, "amber", 4), null);
        try put(w, if (mark != .none) glyph(app, mark) else alertGlyph(win.alert));
        x += width + 2;
    }
    return true;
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
fn tokenCount(buf: []u8, n: u32) []const u8 {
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
fn repoEdge(app: *const App, repo: []const u8) ?vt.Style {
    const r = app.roles orelse return null;
    for (theme.Roles.repo_names, 0..) |name, i| if (std.mem.eql(u8, name, repo)) return rgbStyle(r.repo[i]);
    return null;
}
/// `repo`'s icon, none where `repoEdge` has no colour for it.
fn repoIcon(app: *const App, repo: []const u8) ?[]const u8 {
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

const spinner = [_]u21{ '◐', '◓', '◑', '◒' };
const spinner_step_ms = 200;

fn glyph(app: *const App, mark: app_mod.Mark) u21 {
    return switch (mark) {
        .none => ' ',
        .background => '◔',
        .working => if (app.motion) spinner[@intCast(@mod(@divFloor(app.now, spinner_step_ms), spinner.len))] else spinner[0],
        .done => '◉',
        .waiting => '▲',
        .stalled => '✖',
    };
}

/// A session's mark: its Claudes' most pressing, else what tmux saw in its windows.
fn sessionGlyph(app: *const App, s: *const app_mod.Session) u21 {
    const mark = App.sessionMark(s);
    return if (mark != .none) glyph(app, mark) else alertGlyph(App.sessionAlert(s));
}

/// tmux's own marks for them in a window list.
fn alertGlyph(alert: app_mod.Alert) u21 {
    return switch (alert) {
        .none => ' ',
        .activity => '#',
        .bell => '!',
    };
}

fn reviewGlyph(review: app_mod.Review) u21 {
    return switch (review) {
        .none => ' ',
        .landed => '◆',
        .reviewed => '✓',
        .queued => '»',
        .changes => '✗',
    };
}

fn reviewWord(review: app_mod.Review) []const u8 {
    return switch (review) {
        .none => "",
        .landed => "landed",
        .reviewed => "approved",
        .queued => "queued",
        .changes => "changes",
    };
}

fn reviewInk(app: *const App, review: app_mod.Review) vt.Style {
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

/// `text` in `max` cells: whole when it fits, else cut at a word boundary within six cells of the
/// end when there is one, and ended with `…`. `buf` holds the result.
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
fn lastCells(text: []const u8, max: usize) []const u8 {
    var n = cellCount(text);
    var it = std.unicode.Utf8View.initUnchecked(text).iterator();
    while (n > max) : (n -= 1) _ = it.nextCodepointSlice();
    return text[it.i..];
}

/// A bordered box over the strip, drawn a row at a time from the top.
const Box = struct {
    app: *const App,
    w: *Writer,
    x: u16,
    y: u16,
    pen: Pen = .{},
    row: u16 = 0,
    width: u16 = menu.width,

    /// False for a row the terminal is too short to show.
    fn begin(b: *Box) !bool {
        defer b.row += 1;
        if (b.y + b.row >= b.app.view_h) return false;
        try b.w.print("\x1b[{d};{d}H", .{ b.y + b.row + 1, b.x + 1 });
        try b.pen.set(b.w, ink(b.app, "amber", 4), null);
        return true;
    }

    fn edge(b: *Box, left: []const u8, right: []const u8) !void {
        if (!try b.begin()) return;
        try b.w.writeAll(left);
        for (0..b.width - 2) |_| try b.w.writeAll("─");
        try b.w.writeAll(right);
    }

    /// A row of the inside, a cell clear of the border: `left` from its left end and `right`
    /// at its right end, each in its style, `left`'s filling the space between.
    fn line(b: *Box, left_style: vt.Style, left: []const u8, right_style: vt.Style, right: []const u8) !void {
        if (!try b.begin()) return;
        try b.w.writeAll("│");
        try b.pen.set(b.w, .{}, null);
        try b.w.writeAll(" ");
        try b.pen.set(b.w, left_style, null);
        try b.w.writeAll(left);
        for (0..(b.width - 4) -| (cellCount(left) + cellCount(right))) |_| try b.w.writeAll(" ");
        try b.pen.set(b.w, right_style, null);
        try b.w.writeAll(right);
        try b.pen.set(b.w, .{}, null);
        try b.w.writeAll(" ");
        try b.pen.set(b.w, ink(b.app, "amber", 4), null);
        try b.w.writeAll("│");
    }

    fn blank(b: *Box) !void {
        try b.line(.{}, "", .{}, "");
    }

    /// A row of two menu columns, each a cell clear of the border and of the other.
    fn pair(b: *Box, cells: [2]MenuCell) !void {
        if (!try b.begin()) return;
        try b.w.writeAll("│");
        for (cells) |c| {
            try b.pen.set(b.w, .{}, null);
            try b.w.writeAll(" ");
            try b.pen.set(b.w, c.left_style, null);
            try b.w.writeAll(c.left);
            for (0..(menu.cell - 2) -| (cellCount(c.left) + cellCount(c.right))) |_| try b.w.writeAll(" ");
            try b.pen.set(b.w, c.right_style, null);
            try b.w.writeAll(c.right);
            try b.pen.set(b.w, .{}, null);
            try b.w.writeAll(" ");
        }
        try b.pen.set(b.w, ink(b.app, "amber", 4), null);
        try b.w.writeAll("│");
    }
};

const MenuCell = struct {
    left_style: vt.Style = .{},
    left: []const u8 = "",
    right_style: vt.Style = .{},
    right: []const u8 = "",
};

/// The line between a menu's groups.
fn ruleOf(comptime n: usize) []const u8 {
    comptime var text: []const u8 = "  ";
    inline for (0..n) |_| text = text ++ "─";
    return text;
}

const rule = ruleOf(menu.width - 8);
const rule_two = ruleOf(menu.cell - 6);

/// Bold violet: auto mode while it is on.
fn autoOn(app: *const App) vt.Style {
    var style = ink(app, "violet", 5);
    style.flags.bold = true;
    return style;
}

pub fn heading(app: *const App) vt.Style {
    var style = ink(app, "amber", 4);
    style.flags.bold = true;
    return style;
}

/// The open menu: a heading, then an item a row with its icon and, at the right, its key, the
/// selected one a chip, and the keys that work the menu along the bottom.
pub fn menuBox(app: *const App, w: *Writer, shown: menu.Menu) !void {
    const open = app.menuFit(shown);
    const at = app.box(open.height());
    var b: Box = .{ .app = app, .w = w, .x = at.x, .y = at.y, .width = open.boxWidth() };
    const dim = ink(app, "dim", 8);
    const session = app.cur();
    const win = if (session) |s| s.focused() else null;
    var buf: [96]u8 = undefined;
    var cb: [96]u8 = undefined;

    try b.edge("╭", "╮");
    try b.blank();
    if (open.items.ptr == &menu.confirm) {
        const name = clipMark(&cb, if (win) |found| found.name else "window", 20);
        try b.line(heading(app), std.fmt.bufPrint(&buf, "  Close {s}?", .{name}) catch "  Close?", dim, "");
    } else if (open.items.ptr == &menu.confirm_session) {
        const name = clipMark(&cb, if (app.sessionById(app.doomed)) |s| s.name else "", 12);
        try b.line(heading(app), std.fmt.bufPrint(&buf, "  Close session {s}?", .{name}) catch "  Close?", dim, "");
    } else {
        const name = clipMark(&cb, if (session) |s| s.name else "", 16);
        try b.line(heading(app), "  ◆ arena", dim, std.fmt.bufPrint(&buf, "{s}  ", .{name}) catch "");
    }
    try b.blank();
    if (open.columns() == 2) {
        var bufs: [2][96]u8 = undefined;
        var keys: [2][3]u8 = undefined;
        const rows = open.height() - 3;
        for (b.row..rows) |r| {
            var cells: [2]MenuCell = .{ .{}, .{} };
            for (open.items, 0..) |item, i| {
                const col = open.columnOf(i);
                const picked = i == open.selected;
                if (open.row(i) == r) {
                    keys[col] = .{ item.key, ' ', ' ' };
                    cells[col] = .{
                        .left_style = if (picked) chip(app) else .{},
                        .left = std.fmt.bufPrint(&bufs[col], "  {s}  {s}", .{ item.icon, item.label }) catch item.label,
                        .right_style = if (picked) chip(app) else dim,
                        .right = &keys[col],
                    };
                } else if (open.ruled(i) and open.row(i) == r + 1) {
                    cells[col] = .{ .left_style = dim, .left = rule_two };
                }
            }
            try b.pair(cells);
        }
    } else for (open.items, 0..) |item, i| {
        if (open.ruled(i)) try b.line(dim, rule, dim, "");
        const picked = i == open.selected;
        const left = std.fmt.bufPrint(&buf, "  {s}  {s}", .{ item.icon, item.label }) catch item.label;
        try b.line(if (picked) chip(app) else .{}, left, if (picked) chip(app) else dim, &.{ item.key, ' ', ' ' });
    }
    try b.blank();
    try b.line(dim, "  ↑↓ move   ⏎ pick   esc close", dim, "");
    try b.edge("╰", "╯");
}

/// The box a line is typed into: a new name, or part of a window's to jump to, with the windows
/// it matches listed under it. Returns where its cursor goes.
pub fn promptBox(app: *const App, w: *Writer, prompt: *const menu.Prompt) !Cursor {
    const at = app.box(prompt.height());
    var b: Box = .{ .app = app, .w = w, .x = at.x, .y = at.y, .width = if (prompt.what == .jump) app.switcherW() else menu.width };
    const dim = ink(app, "dim", 8);
    var buf: [96]u8 = undefined;
    var cb: [96]u8 = undefined;
    const session = app.cur();
    const was: []const u8 = switch (prompt.what) {
        .window => if (session) |s| (if (s.focused()) |win| win.name else "") else "",
        .session => if (session) |s| s.name else "",
        .jump, .search, .report, .words, .why, .find, .tried => "",
    };

    try b.edge("╭", "╮");
    try b.blank();
    try b.line(
        heading(app),
        switch (prompt.what) {
            .window => "  ✎ Rename window",
            .session => "  ✎ Rename session",
            .jump => "  → Go to",
            .search => "  / Search history",
            .report => "  ! What's wrong?",
            .words, .why, .find, .tried => "",
        },
        dim,
        std.fmt.bufPrint(&buf, "{s}  ", .{clipMark(&cb, was, 12)}) catch "",
    );
    try b.blank();
    const shown = lastCells(prompt.text(), b.width - 10);
    try b.line(.{}, std.fmt.bufPrint(&buf, "  › {s}", .{shown}) catch "", .{}, "");
    try b.blank();
    if (prompt.what == .jump) {
        var rows: [App.max_rows]App.Row = undefined;
        const n = app.switcherRows(prompt.text(), &rows);
        for (0..menu.jump_rows) |i| {
            const at_row = prompt.top() + i;
            if (at_row >= n) {
                try b.blank();
                continue;
            }
            try switcherRow(&b, rows[at_row], at_row == prompt.selected);
        }
        try b.blank();
        const asking = prompt.len == 0 and !prompt.filtering;
        try b.line(dim, if (asking) "  j k move  ⏎ go  space card  J K order  x close  / find  esc" else "  ↑↓ move   ⏎ go   esc close", dim, "");
    } else if (prompt.what == .search) {
        try b.line(dim, if (prompt.missed) "  no match" else "  ⏎ older match   esc close", dim, "");
    } else if (prompt.what == .report) {
        try b.line(dim, "  ⏎ file it   esc cancel", dim, "");
    } else try b.line(dim, "  ⏎ rename   esc cancel", dim, "");
    try b.edge("╰", "╯");
    return .{ .x = at.x + 6 + @as(i32, @intCast(cellCount(shown))), .y = at.y + 4 };
}

/// One row of the switcher: a Claude's mark, repo and ticket with its place and age at the right,
/// a session with its windows, the row that makes one, or a window or ticket the query found.
fn switcherRow(b: *Box, row: App.Row, picked: bool) !void {
    const app = b.app;
    var label_buf: [200]u8 = undefined;
    var right_buf: [48]u8 = undefined;
    var age: [8]u8 = undefined;
    var mark: u21 = ' ';
    var repo: ?[]const u8 = null;
    var label: []const u8 = "";
    var right: []const u8 = "";
    var cb: [96]u8 = undefined;
    switch (row) {
        .claude => |a| {
            mark = agentGlyph(app, a.win);
            repo = app.sessionRepo(a.session);
            label = app.claudeLabel(&label_buf, a);
            right = std.fmt.bufPrint(&right_buf, "{s}:{d} {s:>4}", .{ clipMark(&cb, app.sessions.items[a.session].name, 12), a.win.index, ago(&age, app.epoch, a.win.since) }) catch "";
        },
        .session => |si| {
            const s = app.sessions.items[si];
            repo = app.sessionRepo(si);
            label = s.name;
            right = std.fmt.bufPrint(&right_buf, "{d} window{s}", .{ s.wins.items.len, if (s.wins.items.len == 1) "" else "s" }) catch "";
        },
        .new => label = "+ new session",
        .hit => |hit| switch (hit) {
            .window => |found| {
                const win = found.session.wins.items[found.index];
                mark = glyph(app, app.mark(found.session, win));
                label = std.fmt.bufPrint(&label_buf, "{s} › {s}", .{ found.session.name, win.name }) catch "";
            },
            .ticket => |card| label = std.fmt.bufPrint(&label_buf, "#{d} › {s}", .{ card.id, card.title }) catch "",
        },
    }
    if (!try b.begin()) return;
    const base: vt.Style = if (picked) chip(app) else .{};
    const inner: usize = b.width - 4;
    try b.w.writeAll("│");
    try b.pen.set(b.w, .{}, null);
    try b.w.writeAll(" ");
    try b.pen.set(b.w, base, null);
    if (mark != ' ') try b.pen.set(b.w, if (picked) base else ink(app, "amber", 4), null);
    try put(b.w, mark);
    try b.pen.set(b.w, base, null);
    try b.w.writeAll(" ");
    var lead: usize = 2;
    if (repo) |name| {
        lead += 4;
        if (repoEdge(app, name)) |edge| {
            var e = edge;
            e.bg_color = base.bg_color;
            try b.pen.set(b.w, e, null);
            try b.w.writeAll("▌");
            try b.w.writeAll(repoIcon(app, name) orelse "  ");
            try b.pen.set(b.w, base, null);
            try b.w.writeAll(" ");
        } else try b.w.writeAll("    ");
    }
    const tail = clipMark(&cb, right, inner -| lead -| 2);
    const room = inner -| lead -| cellCount(tail) -| 1;
    try fitted(b.w, label, room);
    try b.w.writeAll(" ");
    try b.pen.set(b.w, if (picked) base else ink(app, "dim", 8), null);
    try b.w.writeAll(tail);
    try b.w.splatByteAll(' ', inner -| (lead + room + 1 + cellCount(tail)));
    try b.pen.set(b.w, .{}, null);
    try b.w.writeAll(" ");
    try b.pen.set(b.w, ink(app, "amber", 4), null);
    try b.w.writeAll("│");
}

/// The line a ticket's why is typed into, at the board's foot. Returns where its cursor goes.
fn wordsLine(app: *const App, w: *Writer, prompt: *const menu.Prompt) !Cursor {
    const x: u16 = 0;
    const y = app.view_h -| 2;
    const inner = app.boardW() -| 4;
    var buf: [256]u8 = undefined;
    const hint = "  ⏎ save  esc drop";
    const room = inner -| 2 -| cellCount(hint);
    const text = prompt.text();
    var shown = text;
    while (cellCount(shown) > room and shown.len > 0) shown = shown[1..];
    while (shown.len > 0 and shown[0] & 0xC0 == 0x80) shown = shown[1..];
    var pen: Pen = .{};
    try pen.set(w, ink(app, "amber", 4), null);
    try w.print("\x1b[{d};{d}H", .{ y + 1, x + 2 });
    try pen.set(w, heading(app), null);
    try w.writeAll("❯ ");
    try pen.set(w, .{}, null);
    try w.writeAll(std.fmt.bufPrint(&buf, "{s}", .{shown}) catch "");
    const used = 2 + cellCount(shown);
    for (used..inner -| cellCount(hint)) |_| try w.writeAll(" ");
    try pen.set(w, ink(app, "dim", 8), null);
    if (inner >= used + cellCount(hint)) try w.writeAll(hint);
    return .{ .x = @as(i32, x) + 1 + @as(i32, @intCast(used)), .y = y };
}

const Cursor = struct { x: i32, y: i32 };

/// `text` run on over lines of `inner` cells: a newline ends a line, and one at the end leaves an
/// empty line to type on. The lines from `from` are put in `out`; the count of all is returned.
fn wrapLines(text: []const u8, inner: usize, from: usize, out: [][]const u8) usize {
    var n: usize = 0;
    var segments = std.mem.splitScalar(u8, text, '\n');
    while (segments.next()) |segment| {
        var rest = segment;
        while (true) {
            var cut = std.unicode.Utf8View.initUnchecked(rest).iterator();
            var cells: usize = 0;
            while (cells < inner) : (cells += 1) _ = cut.nextCodepointSlice() orelse break;
            if (n >= from and n - from < out.len) out[n - from] = rest[0..cut.i];
            n += 1;
            rest = rest[cut.i..];
            if (rest.len == 0) break;
        }
    }
    return n;
}

/// The modal the human's words are written in: over the orchestrator's column, with what it
/// answers quoted above a box that grows to a fixed height and then scrolls, and send and cancel
/// in its foot. Returns where its cursor goes.
fn wordsModal(app: *const App, w: *Writer, prompt: *const menu.Prompt) !Cursor {
    const rect = app.wordsRect();
    const inner: u16 = rect.w -| 4;
    const edge = ink(app, "amber", 4);
    const dim: vt.Style = ink(app, "dim", 8);
    var pen: Pen = .{};
    var scratch: [1024]u8 = undefined;
    const about = app.wordsAbout(prompt.*, &scratch);

    try pen.set(w, edge, null);
    try w.print("\x1b[{d};{d}H╭─", .{ rect.y + 1, rect.x + 1 });
    try pen.set(w, heading(app), null);
    var title_buf: [256]u8 = undefined;
    const title = clipMark(&title_buf, about.title, inner -| 2);
    try w.print(" {s} ", .{title});
    try pen.set(w, edge, null);
    for (cellCount(title) + 4..rect.w -| 1) |_| try w.writeAll("─");
    try w.writeAll("╮");

    var row: u16 = 1;
    var quoted = app_mod.DetailLines.init(about.quote, inner);
    while (quoted.next()) |line| : (row += 1) {
        if (row > App.words_quote_rows) break;
        try boxLine(w, &pen, edge, dim, rect.x, rect.y + row + 1, line, inner);
    }
    if (row > 1) {
        try boxLine(w, &pen, edge, .{}, rect.x, rect.y + row + 1, "", inner);
        row += 1;
    }

    // the last row of the box says its keys: the foot's edge has no room for them in a narrow column
    const room = rect.h -| 2 -| row;
    const text_w = inner -| 2;
    const total = wrapLines(prompt.text(), text_w, 0, &.{});
    const start = total -| room;
    var lines: [32][]const u8 = undefined;
    const shown = lines[0..@min(room, lines.len)];
    _ = wrapLines(prompt.text(), text_w, start, shown);
    var last: []const u8 = "";
    for (0..room) |i| {
        var buf: [512]u8 = undefined;
        const at = start + i;
        const line: []const u8 = if (at < total and i < shown.len) shown[i] else "";
        if (at + 1 == total) last = line;
        const lead: []const u8 = if (at == 0) "❯ " else "  ";
        try boxLine(w, &pen, edge, .{}, rect.x, rect.y + row + 1 + @as(u16, @intCast(i)), std.fmt.bufPrint(&buf, "{s}{s}", .{ lead, line }) catch "", inner);
    }
    const cursor_row: u16 = @intCast(@min(total -| 1 -| start, room -| 1));
    try boxLine(w, &pen, edge, dim, rect.x, rect.y + row + 1 + room, "  shift+⏎ new line", inner);

    const foot = rect.y + rect.h;
    try pen.set(w, edge, null);
    try w.print("\x1b[{d};{d}H╰─", .{ foot, rect.x + 1 });
    for (3..rect.w) |_| try w.writeAll("─");
    try w.writeAll("╯");
    var buttons: [2]App.ModalButton = undefined;
    for (app.wordsButtons(prompt.*, &buttons)) |button| {
        var style = edge;
        style.flags.inverse = true;
        try pen.set(w, style, null);
        try w.print("\x1b[{d};{d}H {s} {s} ", .{ button.y + 1, button.x + 1, button.key, button.label });
    }
    try pen.set(w, .{}, null);
    return .{ .x = @as(i32, rect.x) + 2 + 2 + @as(i32, @intCast(@min(cellCount(last), text_w))), .y = @as(i32, rect.y) + row + @as(i32, cursor_row) };
}

/// What the board is narrowed to, after its title in the header: while it is typed, with its
/// cursor and what Enter and Escape do; once kept, with Escape's. Returns where the cursor goes.
fn findLine(app: *const App, w: *Writer) !?Cursor {
    const typing = if (app.prompt) |p| p.what == .find else false;
    const text = app.findText();
    if (!typing and text.len == 0) return null;
    var pen: Pen = .{};
    const scope = win_scope.chipAt(app);
    const x: usize = scope.x + scope.room + 2;
    const hint = if (typing) "  ⏎ keep  esc clear" else "  esc clear";
    if (app.roles) |r| return benchFind(app, w, r, x, text, hint, typing);
    const room = @as(usize, app.boardW()) -| cellCount(App.plan_title) -| 3;
    var shown = text;
    while (cellCount(shown) + 2 + cellCount(hint) > room and shown.len > 0) shown = shown[1..];
    while (shown.len > 0 and shown[0] & 0xC0 == 0x80) shown = shown[1..];
    try w.print("\x1b[1;{d}H", .{x + 1});
    try pen.set(w, ink(app, "amber", 4), null);
    try w.writeAll("/ ");
    try pen.set(w, .{}, null);
    try w.writeAll(shown);
    const used = 2 + cellCount(shown);
    try pen.set(w, ink(app, "dim", 8), null);
    try w.writeAll(hint);
    try pen.set(w, .{}, null);
    for (used + cellCount(hint)..room) |_| try w.writeAll(" ");
    return if (typing) .{ .x = @intCast(x + used), .y = 0 } else null;
}

/// The find line on the title bar's raised face, in the room the right group leaves: the hint goes
/// first when it does not fit, then the text, cut with `…`.
fn benchFind(app: *const App, w: *Writer, r: theme.Roles, x: usize, text: []const u8, hint: []const u8, typing: bool) !?Cursor {
    const right = planHeadStart(app);
    const room = right -| x -| 1;
    const lead = 2;
    const hinted = lead + cellCount(text) + cellCount(hint) <= room;
    const left = room -| lead -| (if (hinted) cellCount(hint) else 0);
    var cut: [204]u8 = undefined;
    const shown = text_mod.cut(&cut, text, left);
    try bench.fill(w, x, 0, room, r.raised);
    if (room < lead) return null;
    try bench.say(w, x, 0, "/ ", r.accent, r.raised, true);
    try bench.say(w, x + lead, 0, shown, r.text, r.raised, false);
    if (hinted) try bench.say(w, x + lead + cellCount(shown), 0, hint, r.dim, r.raised, false);
    return if (typing) .{ .x = @intCast(x + lead + cellCount(shown)), .y = 0 } else null;
}

/// One cell of a window's inside, at (`tx`, `ty`) from its top left: a pane's cell, the line
/// between panes, or nothing where tmux has the window smaller than its column. `clip_lo` and
/// `clip_hi` say whether a neighbouring cell on that side is drawn, for a wide character's halves.
fn cell(app: *const App, pen: *Pen, w: *Writer, win: *const Window, tx: usize, ty: usize, focused: bool, clip_lo: bool, clip_hi: bool) !void {
    const dim: ?*const color.Palette = if (focused) null else &app.palette;
    const pane = win.paneAt(tx, ty) orelse {
        if (tx >= win.w or ty >= win.h) {
            try pen.set(w, .{}, null);
            return w.writeAll(" ");
        }
        const active = if (win.activePane()) |a|
            tx + 1 >= a.x and tx <= a.x + a.term.cols and ty + 1 >= a.y and ty <= a.y + a.term.rows
        else
            false;
        try pen.set(w, if (active and focused) ink(app, "amber", 4) else ink(app, "amberdim", 8), dim);
        const upright = (ty > 0 and win.paneAt(tx, ty - 1) == null) or (ty + 1 < win.h and win.paneAt(tx, ty + 1) == null);
        return put(w, if (upright) '│' else '─');
    };
    return paneCell(app, pen, w, pane, tx - pane.x, ty - pane.y, dim, clip_lo, clip_hi);
}

/// One cell of `pane`'s screen at (`px`, `py`), as it was last rendered.
fn paneCell(app: *const App, pen: *Pen, w: *Writer, pane: *const Pane, px: usize, py: usize, dim: ?*const color.Palette, clip_lo: bool, clip_hi: bool) !void {
    _ = app;
    const rows = pane.render.row_data.items(.cells)[pane.render.viewportStart()..];
    if (py >= rows.len or px >= rows[py].len) {
        try pen.set(w, .{}, null);
        return w.writeAll(" ");
    }
    const row = rows[py];
    const raw = row.items(.raw)[px];
    var style: vt.Style = if (raw.style_id != 0) row.items(.style)[px] else .{};
    switch (raw.content_tag) {
        .bg_color_palette => style.bg_color = .palette(raw.content.color_palette.data),
        .bg_color_rgb => style.bg_color = .rgb(.{ .r = raw.content.color_rgb.r, .g = raw.content.color_rgb.g, .b = raw.content.color_rgb.b }),
        else => {},
    }
    if (pane.render.row_data.items(.selection)[pane.render.viewportStart() + py]) |range| {
        if (px >= range[0] and px <= range[1]) style.flags.inverse = !style.flags.inverse;
    }
    // A kitty picture's cell names the picture by its colour, which dimming would change.
    const picture = raw.hasText() and raw.content.codepoint.data == 0x10EEEE;
    try pen.set(w, style, if (picture) null else dim);
    // Half of a wide character at a clipped edge is drawn as a space.
    const whole = switch (raw.wide) {
        .wide => !clip_hi,
        .spacer_tail => !clip_lo,
        else => true,
    };
    if (raw.wide == .spacer_tail and whole) return;
    if (!whole or !raw.hasText()) return w.writeAll(" ");
    try put(w, raw.content.codepoint.data);
    if (raw.content_tag == .codepoint_grapheme) {
        for (row.items(.grapheme)[px]) |cp| try put(w, cp);
    }
}

/// A session's windows as columns, the whole strip moved down by `yoff` rows. Returns where the
/// focused pane's cursor is, when it shows.
pub fn strip(app: *App, w: *Writer, s: *const Session, yoff: i32, what: What) !?Cursor {
    const ox = app.term_w - app.view_w;
    var cursor: ?Cursor = null;
    const drop = app.dropAt();

    for (s.wins.items, 0..) |win, i| {
        const focused = i == s.focus and (app.home == null or app.sideFocused()) and app.popup == null;
        if (what == .focused_border and !focused and app.mark(s, win) != .working) continue;
        const col_w = app.colW(s, win);
        const x0 = app.colX(s, i) - s.scroll;
        const x1 = x0 + col_w - 1;
        const lo: i32 = @max(x0, 0);
        const hi: i32 = @min(x1 + 1, app.view_w);
        if (lo >= hi) continue;
        for (win.panes.items) |pane| try pane.render.update(app.gpa, &pane.term);

        var title_buf: [96]u8 = undefined;
        var title_cps: [64]u21 = undefined;
        var right_cps: [24]u21 = undefined;
        const headed = i == 0 and s.orchestrator() and app.sided();
        const title = if (headed) sideHead(app, &title_buf, col_w) else std.fmt.bufPrint(&title_buf, " {d} {s} ", .{ i + 1, win.name }) catch title_buf[0..0];
        var title_len = codepoints(title, &title_cps);
        const mark = if (headed) .none else app.mark(s, win);
        if (mark != .none and title_len + 2 <= title_cps.len) {
            title_cps[title_len] = glyph(app, mark);
            title_cps[title_len + 1] = ' ';
            title_len += 2;
        }
        if (title_len + 4 > col_w) title_len = 0;
        const right = if (headed) right_cps[0..codepoints(sideHint(app), &right_cps)] else right_cps[0..0];
        const col: Column = .{
            .app = app,
            .w = col_w,
            .focused = focused,
            .drop = drop == .column and drop.column == i,
            .title = title_cps[0..title_len],
            .mark_at = if (headed and title_len > 0) 1 else if (mark != .none and title_len > 0) title_len - 2 else null,
            .right = if (title_len + right.len + 6 <= col_w) right else right[0..0],
            .roles = if (headed) app.roles else null,
        };

        var pen: Pen = .{};
        const top = app.winTop(s, i);
        const foot_at: u16 = app.view_h -| 1 -| app.winFoot(s, i);
        var the_feed: feed.Feed = undefined;
        const drawn: usize = if (top > 1 and app.feedOf(&the_feed)) the_feed.count() + 2 else top;
        var y: u16 = 0;
        while (y < app.view_h) : (y += 1) {
            const sy = y + yoff;
            if (sy < 0 or sy >= app.view_h) continue;
            if (y > 0 and y < drawn and y + 1 < app.view_h) {
                if (x0 < 0 or x1 >= app.view_w) continue;
                try w.print("\x1b[{d};{d}H", .{ sy + 1, ox + x0 + 1 });
                try col.border(&pen, w, 0, y);
                if (what == .focused_border) {
                    try w.print("\x1b[{d};{d}H", .{ sy + 1, ox + x1 + 1 });
                } else try win_feed.feedRow(app, w, &pen, &the_feed, y - 1, col_w - 2);
                try col.border(&pen, w, col_w - 1, y);
                continue;
            }
            if (y == 0 or y == app.view_h - 1) {
                try w.print("\x1b[{d};{d}H", .{ sy + 1, ox + lo + 1 });
                var sx = lo;
                while (sx < hi) : (sx += 1) try col.border(&pen, w, @intCast(sx - x0), y);
                continue;
            }
            if (x0 >= 0) {
                try w.print("\x1b[{d};{d}H", .{ sy + 1, ox + x0 + 1 });
                try col.border(&pen, w, 0, y);
            }
            if (x1 < app.view_w) {
                try w.print("\x1b[{d};{d}H", .{ sy + 1, ox + x1 + 1 });
                try col.border(&pen, w, col_w - 1, y);
            }
            if (what == .focused_border) continue;
            if (y >= foot_at and x0 >= 0 and x1 < app.view_w) {
                try w.print("\x1b[{d};{d}H", .{ sy + 1, ox + x0 + 2 });
                try win_foot.paint(app, w, &pen, y - foot_at, col_w - 2);
                continue;
            }

            const in_lo: i32 = @max(lo, x0 + 1);
            const in_hi: i32 = @min(hi, x1);
            if (in_lo >= in_hi) continue;
            try w.print("\x1b[{d};{d}H", .{ sy + 1, ox + in_lo + 1 });
            var sx = in_lo;
            while (sx < in_hi) : (sx += 1) {
                try cell(app, &pen, w, win, @intCast(sx - x0 - 1), y - top, focused, sx == in_lo, sx + 1 == in_hi);
            }
        }

        if (!focused or yoff != 0) continue;
        const pane = win.activePane() orelse continue;
        if (!pane.render.cursor.visible) continue;
        const at = pane.render.cursor.viewport orelse continue;
        const sx = x0 + 1 + pane.x + at.x;
        if (sx >= lo and sx < hi) cursor = .{ .x = ox + sx, .y = top + pane.y + at.y };
    }
    return cursor;
}

const fold_hint = " ` fold ";
const close_hint = " o close ";

fn sideHint(app: *const App) []const u8 {
    return if (app.drawerOpen()) close_hint else fold_hint;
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
    const col: Column = .{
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
    const top: usize = if (app.feedOf(&the_feed)) the_feed.height() + 2 else 1;
    const drawn: usize = if (top > 1) the_feed.count() + 2 else 1;
    for (0..app.view_h) |y| {
        try w.print("\x1b[{d};{d}H", .{ y + 1, ox + 1 });
        for (0..app.view_w) |x| {
            if (y == 0 or y + 1 == app.view_h or x == 0 or x + 1 == app.view_w) {
                try col.border(&pen, w, x, @intCast(y));
            } else if (y < drawn) {
                if (x == 1) try win_feed.feedRow(app, w, &pen, &the_feed, y - 1, app.view_w - 2);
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

fn codepoints(text: []const u8, out: []u21) usize {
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
fn sideHead(app: *const App, buf: []u8, col_w: usize) []const u8 {
    var out: Writer = .fixed(buf);
    const room = col_w -| 4;
    var full = true;
    while (true) {
        out.end = 0;
        sideHeadInto(app, &out, full);
        if (!full or cellCount(out.buffered()) <= room) return out.buffered();
        full = false;
    }
}

fn sideHeadInto(app: *const App, out: *Writer, full: bool) void {
    const win = app.orchestratorWindow();
    const state = app.orchestratorState();
    const mark: u21 = switch (state) {
        .working => glyph(app, .working),
        .waiting => '▲',
        .stalled => glyph(app, .stalled),
        .idle, .off => '○',
        .restarting => '◌',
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
        .restarting => out.writeAll("restarting") catch {},
        .off => out.writeAll("off") catch {},
    }
    if (win) |it| if (it.ctx > 0) out.print(" · ctx {d}%", .{@min(it.ctx, 999)}) catch {};
    out.writeAll(" ") catch {};
}

/// A window's picture in the overview, its top left corner at (`x`, `y`): a small frame with its
/// number and name, and inside it the top left of the window, from far enough down to show the
/// row its cursor is on.
fn thumb(app: *App, w: *Writer, s: *const Session, win: *const Window, number: usize, x: u16, y: u16, picked: bool) !void {
    for (win.panes.items) |pane| try pane.render.update(app.gpa, &pane.term);
    const tw = App.thumb_w;
    const th = App.thumb_h;
    const edge = if (picked) ink(app, "amber", 4) else ink(app, "amberdim", 8);
    const mark = app.mark(s, win);
    var buf: [64]u8 = undefined;
    var cb: [64]u8 = undefined;
    const title = std.fmt.bufPrint(&buf, " {d} {s} ", .{ number + 1, clipMark(&cb, win.name, tw - 10) }) catch "";

    var off: usize = win.h -| (th - 2);
    if (win.activePane()) |pane| {
        if (pane.term.screens.active_key == .alternate) {
            off = 0;
        } else if (pane.render.cursor.viewport) |at| {
            off = @min(off, (pane.y + at.y + 1) -| (th - 2));
        }
    }

    var pen: Pen = .{};
    for (0..th) |row| {
        if (y + row >= app.view_h) break;
        try w.print("\x1b[{d};{d}H", .{ y + row + 1, x + 1 });
        try pen.set(w, edge, null);
        if (row == 0 or row == th - 1) {
            try w.writeAll(if (row == 0) "╭─" else "╰─");
            var used: usize = 2;
            if (row == 0) {
                try pen.set(w, if (picked) chip(app) else ink(app, "dim", 8), null);
                try w.writeAll(title);
                used += cellCount(title);
                if (mark != .none) {
                    try pen.set(w, ink(app, "amber", 4), null);
                    try put(w, glyph(app, mark));
                    used += 1;
                }
                try pen.set(w, edge, null);
            }
            for (used..tw - 1) |_| try w.writeAll("─");
            try w.writeAll(if (row == 0) "╮" else "╯");
            continue;
        }
        try w.writeAll("│");
        for (0..tw - 2) |tx| try cell(app, &pen, w, win, tx, row - 1 + off, picked, false, tx + 3 == tw);
        try pen.set(w, edge, null);
        try w.writeAll("│");
    }
}

fn rowHasText(row: anytype) bool {
    for (row.items(.raw)) |raw| if (raw.hasText() and raw.content.codepoint.data != ' ') return true;
    return false;
}

const popup_keys = " j k scroll  / find  a ask  r reply  ⏎ go  q ";
const popup_reply_keys = " ⏎ send  esc back ";

/// The popup, about three quarters of the strip each way and centred on it: its head, what the
/// Claude is doing and its context, then the pane's own screen from its bottom, `live` while it
/// follows the pane, and its keys in the foot.
fn popupBox(app: *App, w: *Writer, pop: App.Popup) !void {
    const pane = app.popupPane() orelse return;
    try pane.render.update(app.gpa, &pane.term);
    const pw: u16 = @max(24, app.view_w / 4 * 3);
    const ph: u16 = @max(9, app.view_h / 4 * 3);
    if (pw > app.view_w or ph > app.view_h) return;
    const x0 = app.term_w - app.view_w + (app.view_w - pw) / 2;
    const y0 = (app.view_h - ph) / 2;
    const inner = pw - 2;
    const edge = ink(app, "amber", 4);
    const dim = ink(app, "dim", 8);
    var pen: Pen = .{};
    var buf: [192]u8 = undefined;

    const win: ?*const Window, const session: ?*const Session = if (app.agentById(pop.entry)) |a|
        .{ a.win, app.sessions.items[a.session] }
    else
        .{ null, null };
    var title: Writer = .fixed(&buf);
    title.writeAll(" ") catch {};
    if (win) |it| if (it.agent()) {
        put(&title, agentGlyph(app, it)) catch {};
        title.writeAll(" ") catch {};
        if (app_mod.branchTicket(it.text(.branch))) |n| title.print("#{s} ", .{n}) catch {};
    };
    var cb: [128]u8 = undefined;
    if (win) |it| title.print("{s}", .{clipMark(&cb, it.label(), 40)}) catch {};
    if (session) |s| title.print(" · {s}", .{clipMark(&cb, s.name, 24)}) catch {};
    if (win) |it| if (it.agent() and it.claude != .none) {
        var ago_buf: [8]u8 = undefined;
        title.print(" · {s} {s}", .{ @tagName(it.claude), ago(&ago_buf, app.epoch, it.since) }) catch {};
    };
    title.writeAll(" ") catch {};

    var info: [192]u8 = undefined;
    var meta: Writer = .fixed(&info);
    if (win) |it| {
        if (it.ctx > 0) meta.print("ctx {d}%", .{@min(it.ctx, 999)}) catch {};
        const branch = it.text(.branch);
        if (branch.len > 0) meta.print("{s}{s}", .{ if (meta.end > 0) " · " else "", clipMark(&cb, branch, 60) }) catch {};
        if (it.subs() > 0) meta.print("{s}{d} subagents", .{ if (meta.end > 0) " · " else "", it.subs() }) catch {};
    }

    const live = App.following(pane);
    // the open question or reply takes three rows off the pane's foot: a rule and two lines
    const lower: u16 = if (pop.mode == .view) 0 else 3;
    var asked: App.Asked = .{};
    const has_ask = pop.mode == .answer and app.popupAsk(pane, &asked);
    var keys_buf: [48]u8 = undefined;
    const foot: []const u8 = switch (pop.mode) {
        .view => popup_keys,
        .answer => std.fmt.bufPrint(&keys_buf, " 1…{d} answer  r reply instead  esc back ", .{asked.n}) catch "",
        .reply => popup_reply_keys,
    };
    const prows = ph - 5 - lower;
    const rows = pane.render.row_data.items(.cells)[pane.render.viewportStart()..];
    if (live) {
        var used = rows.len;
        while (used > 0 and !rowHasText(rows[used - 1])) used -= 1;
        app.popup.?.anchor = used -| prows;
    }
    const first = app.popup.?.anchor;
    for (0..ph) |r| {
        try w.print("\x1b[{d};{d}H", .{ y0 + r + 1, x0 + 1 });
        const top = r == 0;
        const bottom = r == ph - 1;
        const ruled = r == 3 or (lower > 0 and r == ph - 4);
        try pen.set(w, edge, null);
        if (top or bottom or ruled) {
            try w.writeAll(if (top) "╭─" else if (bottom) "╰─" else "├─");
            var used: usize = 2;
            if (top or bottom) {
                try pen.set(w, if (top) heading(app) else dim, null);
                var cut_buf: [256]u8 = undefined;
                const text = clipMark(&cut_buf, if (top) title.buffered() else foot, inner - 3);
                try w.writeAll(text);
                used += cellCount(text);
                try pen.set(w, edge, null);
            }
            for (used..inner + 1) |_| try w.writeAll("─");
            try w.writeAll(if (top) "╮" else if (bottom) "╯" else "┤");
            continue;
        }
        try w.writeAll("│");
        if (r < 3) {
            try pen.set(w, if (r == 1) .{} else dim, null);
            const text = if (r == 1) (if (win) |it| it.detail() else "") else meta.buffered();
            try w.writeAll(" ");
            try fitted(w, text, inner - 1);
        } else if (lower > 0 and r > ph - 4) {
            try pen.set(w, .{}, null);
            if (r == ph - 3) {
                var line: [320]u8 = undefined;
                var out: Writer = .fixed(&line);
                if (pop.mode == .reply) {
                    out.print(" reply: {s}▏", .{pop.reply[0..pop.reply_len]}) catch {};
                } else out.print(" answer: {s}", .{if (has_ask) asked.question else "no question open"}) catch {};
                try fitted(w, out.buffered(), inner);
            } else if (has_ask) {
                var used: usize = 1;
                try w.writeAll(" ");
                for (asked.options[0..asked.n], 1..) |option, n| {
                    const room = inner -| used;
                    if (room < 6) break;
                    try pen.set(w, heading(app), null);
                    try w.print(" {d} ", .{n});
                    try pen.set(w, .{}, null);
                    var ob: [128]u8 = undefined;
                    const text = clipMark(&ob, option, @min(room - 4, 26));
                    try w.writeAll(text);
                    try w.writeAll("  ");
                    used += 3 + cellCount(text) + 2;
                }
                try fitted(w, "", inner -| used);
            } else try fitted(w, "", inner);
        } else {
            const py = first + (r - 4);
            const tail: usize = if (live and r == ph - 2 - lower) 5 else 0;
            for (0..inner - tail) |tx| try paneCell(app, &pen, w, pane, tx, py, null, false, tx + 1 == inner - tail);
            if (tail > 0) {
                try pen.set(w, dim, null);
                try w.writeAll(" live");
            }
        }
        try pen.set(w, edge, null);
        try w.writeAll("│");
    }
}

/// Every session a row: its name, then a picture of each of its windows.
fn overview(app: *App, w: *Writer, spot: App.Spot) !void {
    const ox = app.term_w - app.view_w;
    // While a picture is held, what is lit is where it would go, not the one picked.
    const drop = app.overviewDrop();
    var pen: Pen = .{};
    for (app.sessions.items, 0..) |s, si| {
        const row = app.overviewRow(si) orelse continue;
        if (row >= app.view_h) continue;
        try w.print("\x1b[{d};{d}H", .{ row + 1, ox + 1 });
        const lit = if (drop) |to| to.session == si and to.win == null else si == spot.session;
        try pen.set(w, if (lit) chip(app) else if (s.id == app.current) heading(app) else .{}, null);
        var cb: [96]u8 = undefined;
        try w.print(" {s} ", .{clipMark(&cb, s.name, 24)});
        try pen.set(w, ink(app, "amber", 4), null);
        try w.writeAll(" ");
        try put(w, sessionGlyph(app, s));
        for (s.wins.items, 0..) |win, wi| {
            const at = app.thumbAt(.{ .session = si, .win = wi }) orelse continue;
            const picked = if (drop) |to| to.session == si and to.win == wi else si == spot.session and wi == spot.win;
            try thumb(app, w, s, win, wi, at.x, at.y, picked);
        }
    }
}

fn planStyle(app: *const App, style: sheets.Style) vt.Style {
    return switch (style) {
        .normal => .{},
        .dim => ink(app, "dim", 8),
        .heading => heading(app),
        .attention => ink(app, "emberdim", 1),
    };
}

/// At half a screen the plan cuts its titles and drops next's whys: the picked row's whole title
/// and why are on the plan's last row.
fn planFoot(app: *App, w: *Writer, sheet: *const sheets.Sheet, pick: usize) !void {
    const given = app.board.?.plan().?;
    const row = sheet.picked(pick);
    var buf: [320]u8 = undefined;
    var text: []const u8 = "";
    if (row) |r| if (r.kind == .project) {
        const narrowed = app.home.?.plan_repo == r.item + 1;
        text = std.fmt.bufPrint(&buf, " {s}  ⏎ {s}   space its goal", .{ app.board.?.projects()[r.item].name, if (narrowed) "back to all" else "narrow to it" }) catch "";
    };
    if (row) |r| if (r.kind == .now_line) {
        text = " ⏎ today's commits";
    };
    if (row) |r| if (r.ticket) |id| if (r.kind != .project) {
        for (given.now) |item| if (item.ticket == id) {
            text = std.fmt.bufPrint(&buf, " #{d} {s}  {s}", .{ id, item.repo orelse "", item.title }) catch "";
        };
        for (given.next) |item| if (item.ticket == id) {
            text = std.fmt.bufPrint(&buf, " #{d} {s}  {s}{s}{s}", .{ id, item.repo orelse "", item.title, if (item.why.len > 0) " — " else "", item.why }) catch "";
        };
        if (text.len == 0) for (given.goals) |goal| if (goal.epic == id) {
            text = std.fmt.bufPrint(&buf, " #{d}  {s}", .{ id, goal.title }) catch "";
        };
    };
    var pen: Pen = .{};
    try w.print("\x1b[{d};{d}H", .{ app.view_h, 1 });
    try pen.set(w, ink(app, "dim", 8), null);
    const keys = "c Claudes   ? keys ";
    const room = @as(usize, app.boardW()) -| cellCount(keys) -| 1;
    try fitted(w, text, if (app.workbench() and cellCount(text) <= room) room else app.boardW());
    if (app.workbench() and cellCount(text) <= room) try w.writeAll(keys);
}

const PlanHeadBufs = struct { auto: [96]u8, auto_pad: [112]u8, today: [32]u8, needs: [16]u8, orch: [40]u8, restart: [64]u8, unpushed: [48]u8, claudes: [24]u8 };

/// The head's pieces, in order: the restart and unpushed chips, which come and go, then auto,
/// the Claudes, today, Your move, the orchestrator and the menu.
const head_chip_restart = 0;
const head_chip_unpushed = 1;
const head_auto = 2;
const head_claudes = 3;
const head_orch = 6;
const head_menu = 7;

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
/// Auto says its tools slots when babylon gives them and the room is there.
const PlanHead = struct {
    pieces: [8]struct { text: []const u8, style: vt.Style },
    keep: u8,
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
    const needs_n = b.needsYou().len;
    const dim = ink(app, "dim", 8);
    const lead_w = cellCount(App.plan_title) + if (app.oneColumn()) cellCount(App.orch_link) + 2 else 0;
    const left_w = if (app.roles != null and app.home != null) win_scope.chipAt(app).x + win_scope.chipAt(app).room + 1 else lead_w;
    var head: PlanHead = .{ .pieces = undefined, .keep = 0b11111111, .start = 0, .left_w = left_w, .lead_w = lead_w };
    const tries = [_]struct { tools: bool, keep: u8 }{
        .{ .tools = true, .keep = if (app.oneColumn()) 0b10101111 else 0b11111111 },
        .{ .tools = false, .keep = if (app.oneColumn()) 0b10101111 else 0b11111111 },
        .{ .tools = false, .keep = 0b10100111 },
        .{ .tools = false, .keep = 0b10100100 },
        .{ .tools = false, .keep = 0b10000100 },
    };
    var agents: [64]App.Agent = undefined;
    const claudes_text: []const u8 = if (app.agents(&agents) > 0)
        std.fmt.bufPrint(&bufs.claudes, "⌸ {d} Claudes", .{app.agents(&agents)}) catch "⌸"
    else
        "";
    const restart_after = b.restartAfter();
    const restart_text: []const u8 = if (b.restart == null) "" else (if (restart_after.len > 0)
        std.fmt.bufPrint(&bufs.restart, "↻ restarting after {s}", .{restart_after}) catch "↻ restarting"
    else
        "↻ restarting");
    const stray = win_repos.anyStray(app);
    const unpushed_text: []const u8 = if (b.unpushed() > 0)
        std.fmt.bufPrint(&bufs.unpushed, "↑ {d} unpushed{s}", .{ b.unpushed(), if (stray) " · ● dirty" else "" }) catch "↑"
    else if (stray)
        "● dirty"
    else
        "";
    for (tries) |try_| {
        const tools = try_.tools;
        head.keep = try_.keep;
        const plain: []const u8 = if (app.auto()) |state| (if (tools and state.tools != null)
            std.fmt.bufPrint(&bufs.auto, "◐ auto {d}/{d} · tools {d}/{d}", .{ state.working, state.cap, state.tools.?.working, state.tools.?.cap })
        else
            std.fmt.bufPrint(&bufs.auto, "◐ auto {d}/{d}", .{ state.working, state.cap })) catch "◐" else "◐ auto";
        const pause = app.pausing();
        const armed = pause == null and app.auto() != null and app.now < app.auto_armed_until;
        const auto = if (pause) |state| pausePiece(&bufs.auto, state) else autoPiece(&bufs.auto_pad, plain, armed);
        head.pieces = .{
            .{ .text = restart_text, .style = dim },
            .{ .text = unpushed_text, .style = dim },
            .{ .text = auto, .style = if (pause != null) heading(app) else if (app.auto() != null) autoOn(app) else dim },
            .{ .text = claudes_text, .style = dim },
            .{ .text = std.fmt.bufPrint(&bufs.today, "✓ {d} today", .{given.landed_today.count}) catch "", .style = dim },
            .{ .text = std.fmt.bufPrint(&bufs.needs, "▲ {d}", .{needs_n}) catch "", .style = if (needs_n > 0) heading(app) else dim },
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
    return head;
}

/// The orchestrator's state in Plan's head, a click on it opening the drawer.
fn orchPiece(app: *const App, buf: []u8) []const u8 {
    const win = app.orchestratorWindow();
    var when: [16]u8 = undefined;
    return (switch (app.orchestratorState()) {
        .working => std.fmt.bufPrint(buf, "◆ orch working {s}", .{ago(&when, app.epoch, win.?.since)}),
        .waiting => std.fmt.bufPrint(buf, "◆ orch waits on you", .{}),
        .stalled => std.fmt.bufPrint(buf, "◆ orch stalled", .{}),
        .idle => std.fmt.bufPrint(buf, "◆ orch idle", .{}),
        .restarting => std.fmt.bufPrint(buf, "◆ orch restarting", .{}),
        .off => std.fmt.bufPrint(buf, "◆ orch off", .{}),
    }) catch "◆ orch";
}

/// What Plan's head holds at column `x`: its orchestrator state or its `≡`.
pub fn planHeadHit(app: *const App, x: u16) ?enum { orch, menu, unpushed, claudes } {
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
    if (head.start <= head.left_w) return null;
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

/// Home's plan in the board's place: its head, a rule, then its rows from the one the pick keeps
/// in view, the pick a bar at the left edge. What lies over the board lies over it.
pub fn planView(app: *App, w: *Writer, view: app_mod.HomeView) !void {
    var sheet: sheets.Sheet = undefined;
    app.landed_shown_n = 0;
    if (!app.planSheet(&sheet)) {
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

    // the head: the title and the way to the board, then babylon's state against the right edge
    try w.print("\x1b[1;{d}H", .{ox + 1});
    try pen.set(w, .{}, null);
    try w.writeAll(" ");
    try pen.set(w, heading(app), null);
    try w.writeAll("◆ ");
    for ([_]sheets.Screen{ .doing, .planning }, [_][]const u8{ App.doing_tab, App.planning_tab }) |screen, name| {
        try pen.set(w, if (view.screen == screen) chip(app) else dim, null);
        try w.writeAll(name);
        try pen.set(w, .{}, null);
        if (screen == .doing) try w.writeAll(" ");
    }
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
            try pen.set(w, piece.style, null);
            try w.writeAll(piece.text);
            try pen.set(w, .{}, null);
            try w.writeAll("   ");
        }
    } else for (0..width -| head.lead_w) |_| try w.writeAll(" ");
    if (app.roles) |r| {
        try win_scope.paintChip(app, w, r);
        _ = try findLine(app, w);
    }

    try w.print("\x1b[2;{d}H", .{ox + 1});
    try pen.set(w, dim, null);
    for (0..width) |_| try w.writeAll("─");

    const top = app.planTop(&sheet);
    var y: u16 = 2;
    const rows_end = app.view_h - @intFromBool(app.oneColumn());
    if (app.oneColumn()) try planFoot(app, w, &sheet, view.plan_pick);
    if (app.roles) |r| try benchPlan(app, w, r, &sheet, view, rows_end) else while (y < rows_end) : (y += 1) {
        try w.print("\x1b[{d};{d}H", .{ y + 1, ox + 1 });
        const at = top + (y - 2);
        try pen.set(w, .{}, null);
        if (at >= sheet.n) {
            try fitted(w, "", width);
            continue;
        }
        const row = sheet.rows[at];
        if (app.planRowLit(row)) {
            var bar = if (app.columnFocused()) dim else ink(app, "amber", 4);
            bar.flags.bold = true;
            try pen.set(w, bar, null);
            try w.writeAll("▌");
        } else try w.writeAll(" ");
        const split = @min(row.tail_at, row.text.len);
        try pen.set(w, planStyle(app, row.style), null);
        try w.writeAll(row.text[0..split]);
        try pen.set(w, planStyle(app, if (split < row.text.len) row.tail_style else row.style), null);
        try w.writeAll(row.text[split..]);
        try pen.set(w, .{}, null);
        try w.splatByteAll(' ', @as(usize, width) -| (cellCount(row.text) + 1));
    }
    if (app.roles) |r| try win_scope.paint(app, w, r);
    try planBoxes(app, w, view);
}

/// Whether a box is open that is drawn in the middle column.
fn columnOpen(app: *const App, view: app_mod.HomeView) bool {
    const words = if (app.prompt) |prompt| prompt.multiline() else false;
    return words or view.claudes or view.claude != null or view.detail != null or view.item_open or view.repos or view.giving != null or view.into != null or view.goal_open or
        app.autoRect() != null or app.draftRect() != null;
}

/// The boxes opened from Plan, over it or, where it has no room beside them, in its place.
fn planBoxes(app: *App, w: *Writer, view: app_mod.HomeView) !void {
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
    if (view.claude != null) try claudeBox(app, w, view);
    if (app.autoRect() != null) app.grab.cover();
    try win_modal.autoBox(app, w);
    if (view.goal_open) {
        app.grab.cover();
        try goalBox(app, w);
    }
    if (app.draftRect() != null) app.grab.cover();
    try win_modal.draftBox(app, w);
    if (view.help) {
        app.grab.cover();
        try helpBox(app, w);
    }
    if (columnOpen(app, view) or view.help) app.landed_shown_n = 0;
}

/// Where the typed-into Claude's cursor is in the middle column, set by `claudeBox` each frame.
var column_cursor: ?Cursor = null;

/// A Claude's pane live in the middle column, sized to it, alone: its screen from its bottom, or
/// its ticket's changes as text, and the mode and keys in the foot.
fn claudeBox(app: *App, w: *Writer, view: app_mod.HomeView) !void {
    column_cursor = null;
    const r = app.roles orelse bench.roles();
    const rect = app.columnRect() orelse return;
    const a = app.claudeColumn() orelse return;
    const pane = app.paneById(view.claude.?) orelse return;
    const win = a.win;
    const inner = app_mod.detailWidth(app.columnRoom()).inner;
    const x0 = rect.x + 2;
    const foot = rect.y + rect.h - 1;
    const rows_n: usize = foot -| (rect.y + 1);
    app.grab.window(.{ .x = x0, .y = rect.y + 1, .w = inner, .h = rect.h -| 2 });

    var tbuf: [128]u8 = undefined;
    var title: Writer = .fixed(&tbuf);
    title.writeAll("\u{25c6} ") catch {};
    if (app_mod.branchTicket(win.text(.branch))) |n| title.print("#{s} \u{b7} ", .{n}) catch {};
    var cb: [128]u8 = undefined;
    title.print("{s}", .{clipMark(&cb, win.label(), 40)}) catch {};
    if (win.claude != .none) {
        var ago_buf: [8]u8 = undefined;
        title.print(" \u{b7} {s} {s}", .{ @tagName(win.claude), ago(&ago_buf, app.epoch, win.since) }) catch {};
    }
    try bench.window(w, r, rect.x, rect.y, rect.w - 1, rect.h + 1, title.buffered(), null, true);
    try bench.say(w, rect.x + rect.w - 5, rect.y, " \u{d7} ", r.text, r.panel, true);

    if (view.claude_diff) {
        var lines = app_mod.DetailLines.init(if (app.detail.items.len > 0) app.detail.items else "\u{2026}", inner);
        var row: usize = 0;
        var y = rect.y + 1;
        while (lines.next()) |line| : (row += 1) {
            if (row < view.detail_scroll) continue;
            if (y >= foot) break;
            const fg = if (line.len > 0 and line[0] == '+') r.accent else if (line.len > 0 and line[0] == '-') r.dim else r.text;
            try bench.say(w, x0, y, clip(line, inner), fg, r.panel, false);
            try app.grab.row(app.gpa, x0, y, clip(line, inner), lines.dropped);
            y += 1;
        }
    } else {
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
            try w.print("\x1b[{d};{d}H", .{ rect.y + 1 + ry + 1, x0 + 1 });
            for (0..inner) |tx| try paneCell(app, &pen, w, pane, tx, anchor + ry, null, false, tx + 1 == inner);
        }
        try pen.set(w, .{}, null);
        if (live and !app.normal and pane.render.cursor.visible) if (pane.render.cursor.viewport) |at| {
            if (at.y >= anchor and at.y - anchor < rows_n and at.x < inner)
                column_cursor = .{ .x = x0 + at.x, .y = @intCast(rect.y + 1 + at.y - anchor) };
        };
    }
    const hint = if (view.claude_diff)
        " NORMAL  d pane   j k scroll   esc back "
    else if (app.normal)
        " NORMAL  i type   d changes   PgUp PgDn scroll   esc back "
    else
        " INSERT  ctrl+space normal ";
    try bench.say(w, x0, foot, hint, r.dim, r.panel, false);
}

const goal_prompt = "what should be true when it's done? as rough as you like";
const goal_field_rows = 4;

/// The `+ goal` modal: its prompt, the field with the idea wrapped in it, the buttons, a dim line
/// of what the first does, babylon's refusal, and the foot with the mode and its keys.
fn goalBox(app: *const App, w: *Writer) !void {
    const rect = app.goalRect() orelse return;
    const modal = &app.goal;
    const inner: u16 = rect.w - 5;
    const x0 = rect.x + 2;
    var lines: [64][]const u8 = undefined;
    const n = goal_mod.wrap(modal.text(), inner -| 1, &lines);
    const first = n -| goal_field_rows;
    var asked: [2][]const u8 = .{ "", "" };
    _ = goal_mod.wrap(goal_prompt, inner, &asked);
    const buttons = App.goalButtons(rect);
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
    const edge = ink(app, "amber", 4);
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

pub fn repeat(w: *Writer, x: usize, y: usize, cell_glyph: []const u8, n: usize, fg: color.RGB, bg: color.RGB) !void {
    var buf: [1024]u8 = undefined;
    var out: Writer = .fixed(&buf);
    for (0..n) |_| out.writeAll(cell_glyph) catch break;
    try bench.say(w, x, y, out.buffered(), fg, bg, false);
}

/// The plan's rows in Workbench's look, from `rows_end` up: seven windows, each in the slot
/// the screen's size gives it, a goal a card with its bar. A window shown whole is a modal over
/// them, and what is behind it is drawn as it was.
fn benchPlan(app: *App, w: *Writer, r: theme.Roles, sheet: *const sheets.Sheet, view: app_mod.HomeView, rows_end: u16) !void {
    var y: u16 = 2;
    while (y < rows_end) : (y += 1) try bench.fill(w, 0, y, app.boardW(), r.ground);
    if (view.whole == null) {
        for (std.enums.values(sheets.Window)) |win| try win_plan.benchWindow(app, w, r, sheet, view, win, true);
        return;
    }
    var behind: sheets.Sheet = undefined;
    var repos: [app_mod.max_repos][]const u8 = undefined;
    const b = &app.board.?;
    behind.build(b.plan().?, b, app.boardW() -| 1, app.epoch, view.unfolded, app.oneColumn(), true, app.planSee(&repos));
    app.narrowPlan(&behind);
    for (std.enums.values(sheets.Window)) |win| try win_plan.benchWindow(app, w, r, &behind, view, win, false);
    try win_plan.benchWindow(app, w, r, sheet, view, view.whole.?, true);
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

/// A goal whose steps are in more than one repo: a chip for each, right-aligned to `right`, with
/// its landed and total steps there. The cells they take, with a gap; none for a goal of one
/// repo, whose edge says it.
pub fn goalChips(w: *Writer, r: theme.Roles, b: *const tickets.Board, goal: tickets.Goal, right: usize, y: u16) !usize {
    var landed: [theme.Roles.repo_names.len]usize = @splat(0);
    var total: [theme.Roles.repo_names.len]usize = @splat(0);
    var repos: usize = 0;
    for (goal.steps) |step| {
        const card = for (b.cards()) |card| {
            if (card.id == step.ticket) break card;
        } else continue;
        const at = for (theme.Roles.repo_names, 0..) |name, i| {
            if (std.mem.eql(u8, name, card.repo orelse "")) break i;
        } else continue;
        repos += @intFromBool(total[at] == 0);
        total[at] += 1;
        landed[at] += @intFromBool(std.mem.eql(u8, step.state, "landed"));
    }
    if (repos < 2) return 0;
    var x = right;
    var taken: usize = 0;
    for (theme.Roles.repo_names, 0..) |_, i| {
        if (total[i] == 0) continue;
        var buf: [24]u8 = undefined;
        const label = std.fmt.bufPrint(&buf, "{s} {d}/{d}", .{ repo_glyphs[i], landed[i], total[i] }) catch "";
        const width = cellCount(label) + 2;
        if (taken + width + 1 > right / 2) break;
        x -= width + 1;
        taken += width + 1;
        _ = try bench.chipInk(w, r, x, y, label, r.repo[i], r.text, false);
    }
    return taken;
}

/// Nerd Font glyphs, one a repo, in `Roles.repo_names`' order.
const repo_glyphs = [_][]const u8{ "\u{f120}", "\u{f1b3}", "\u{f013}", "\u{f0ad}", "\u{f015}" };

pub fn repoHue(r: theme.Roles, repo: ?[]const u8) struct { glyph: []const u8, hue: color.RGB } {
    for (theme.Roles.repo_names, 0..) |name, i| if (std.mem.eql(u8, name, repo orelse "")) return .{ .glyph = repo_glyphs[i], .hue = r.repo[i] };
    return .{ .glyph = "\u{f10c}", .hue = r.dim };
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
    if (card.status == .doing) return if (card.holder() != null)
        .{ .label = "\u{f013} building", .lead = r.building, .words = r.text, .filled = false }
    else
        .{ .label = "\u{f10c} no Claude", .lead = r.failed, .words = r.text, .filled = false };
    return null;
}

const plan_keys = [_][2][]const u8{
    .{ "tab", "the other screen: Doing, or Planning" },
    .{ "j k, arrows", "pick a row: on Doing needs you, then the board, landed above its now line; on Planning goals, no goal, next, backlog" },
    .{ "⏎, click it", "go: building or stuck, its Claude; up next, start it; landed or in the pipeline, its card; plan an idea, unfold a row, the board on it" },
    .{ "space", "open the row in place; on an open row, its whole ticket; on a project, its goal" },
    .{ "f", "the picked window whole, over the plan; q closes it" },
    .{ "+", "on Planning: a new ticket in the picked goal or in no goal; elsewhere a new goal, planned now or just kept" },
    .{ "a", "on Planning: move the picked ticket into a goal, or out of its goal; or drag its row onto one" },
    .{ "d", "on Planning: drive towards the picked goal" },
    .{ "J K x e", "on Planning's next: move it down or up, take it out, edit its why" },
    .{ "z", "on Planning: fold a goal's tickets away, or list them" },
    .{ "x e", "on a kept idea: withdraw it, edit it" },
    .{ "B, b", "the board, and back to the plan" },
    .{ "] [  r", "needs you, first or last; r opens the scope: all or one project" },
    .{ "l, h", "the orchestrator's column, and back" },
    .{ "c g o A u", "the Claudes list, the gate, the orchestrator, babylon's auto mode, the repos and what they have to push" },
    .{ "`", "fold the orchestrator's column, or unfold" },
    .{ "esc, q", "close home" },
    .{ "◐ ◒ » ◇ ↺ –", "building, in the pipeline, queued, stalled, sent back (fixing while its Claude works), closed" },
    .{ "◷ ⏸", "waiting on a ticket or on words, paused by babylon's pause" },
};

/// The plan's keys, boxed over its middle until the next key.
fn helpBox(app: *App, w: *Writer) !void {
    return keysBox(app, w, &plan_keys, " the plan's keys ", 0, app.boardW());
}

const strip_keys = [_][2][]const u8{
    .{ "j k", "the session below or above; ⏎ is insert, space opens the Claude" },
    .{ "] [", "the next or previous Claude that waits or is done" },
    .{ "h l  1…9", "the window left or right; that window" },
    .{ "H L  J K", "move the window; move the session" },
    .{ "; '", "the window narrower, wider" },
    .{ "c  x  z", "a new window; close it; the whole width" },
    .{ "/", "jump: windows, Claudes and tickets" },
    .{ "b n g", "the board; the inbox; the gate's modal" },
    .{ "O m", "the overview; the menu" },
    .{ "i Esc", "insert again" },
    .{ "Q", "leave; the sessions keep running" },
};

/// The strip's normal-mode keys, boxed over the strip.
fn stripHelp(app: *App, w: *Writer) !void {
    return keysBox(app, w, &strip_keys, " the keys ", app.term_w - app.view_w, app.view_w);
}

/// `list`'s keys boxed over the middle of the `width` columns from `left`, with `title`.
fn keysBox(app: *App, w: *Writer, list: []const [2][]const u8, title: []const u8, left: u16, width: u16) !void {
    const bw: u16 = @min(width -| 4, 60);
    const inner = bw -| 4;
    const x = left + (width -| bw) / 2;
    const edge = ink(app, "amber", 4);
    var pen: Pen = .{};
    var y: u16 = @min(3, app.view_h -| (list.len + 3));
    if (y == 0 or bw < 32) return;
    try pen.set(w, edge, null);
    try w.print("\x1b[{d};{d}H╭─", .{ y, x + 1 });
    try pen.set(w, heading(app), null);
    try w.writeAll(title);
    try pen.set(w, edge, null);
    for (cellCount(title) + 1..bw - 2) |_| try w.writeAll("─");
    try w.writeAll("╮");
    for (list) |pair| {
        y += 1;
        try pen.set(w, edge, null);
        try w.print("\x1b[{d};{d}H│ ", .{ y, x + 1 });
        try pen.set(w, heading(app), null);
        try fitted(w, pair[0], 14);
        try pen.set(w, .{}, null);
        try fitted(w, pair[1], inner -| 14);
        try pen.set(w, edge, null);
        try w.writeAll(" │");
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
fn cardStage(app: *const App, card: *const tickets.Card, mark: u21, word: []const u8, buf: []u8) []const u8 {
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
pub fn modelName(model: []const u8) []const u8 {
    const rest = if (std.mem.startsWith(u8, model, "claude-")) model["claude-".len..] else return model;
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
    if (app.feedOf(&f)) if (app.feedPick(&f)) |on| if (app.feedFocused() and on.line + 3 < app.view_h) {
        const room = app.view_w -| 4;
        const shown = clipMark(&cb, text, room);
        try w.print("\x1b[{d};{d}H{s}", .{ on.line + 3, ox + 3, shown });
        for (cellCount(shown)..room) |_| try w.writeAll(" ");
        return;
    };
    try w.print("\x1b[{d};{d}H{s}", .{ app.view_h, ox + 1, clipMark(&cb, text, app.view_w) });
}

/// The cells the mouse has picked, drawn inverted over what the frame drew.
fn grabOverlay(app: *App, w: *Writer) !void {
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
    app.settleLit();
    app.grab.begin();
    try w.writeAll("\x1b[?2026h\x1b[?25l\x1b[0m");
    if (what == .all) {
        // Not 2J: erasing the whole display takes the terminal's kitty pictures with it.
        try w.writeAll("\x1b[H\x1b[J");
    }
    var cursor: ?Cursor = null;
    if (app.overview) |spot| {
        try overview(app, w, spot);
        try modeRow(app, w);
    } else if (app.home) |view| {
        column_cursor = null;
        if (!app.columnAlone()) try planView(app, w, view);
        try modeRow(app, w);
        // the orchestrator's window beside it, once arena is in its session
        if (app.sideShown()) {
            cursor = try strip(app, w, app.cur().?, 0, what);
        } else if (app.sided()) try sideEmpty(app, w);
        if (column_cursor) |at| cursor = at;
    } else {
        if (app.yoff != 0) if (app.sessionById(app.prev)) |leaving| {
            const way: i32 = if (app.yoff > 0) 1 else -1;
            _ = try strip(app, w, leaving, app.yoff - way * @as(i32, app.view_h), .all);
        };
        if (app.cur()) |s| {
            cursor = try strip(app, w, s, app.yoff, what);
            try dots(app, w, s);
        }
    }

    if (app.look) |look| try lookBox(app, w, look);
    if (app.strip_help and app.overlay() == false) try stripHelp(app, w);
    if (app.popup) |pop| {
        try popupBox(app, w, pop);
        cursor = null;
    }
    if (app.prompt) |*prompt| {
        cursor = if (prompt.multiline()) try wordsModal(app, w, prompt) else if (prompt.what == .why) try wordsLine(app, w, prompt) else if (prompt.what == .find) try findLine(app, w) else try promptBox(app, w, prompt);
    } else if (app.menu) |open| {
        try menuBox(app, w, open);
        cursor = null;
    }
    try grabOverlay(app, w);
    if (app.report_said) |text| try reportSaid(app, w, text);
    if (app.start_refused) |text| if (app.planShown()) try reportSaid(app, w, text);
    const asking = if (app.prompt) |prompt| prompt.multiline() else false;
    if (asking != app.words_keys) {
        // modifyOtherKeys 1: a terminal sends Shift+Enter as its own key, not as Enter
        try w.writeAll(if (asking) "\x1b[>4;1m" else "\x1b[>4;0m");
        app.words_keys = asking;
    }
    try w.writeAll("\x1b[0m");
    if (cursor) |at| try w.print("\x1b[{d};{d}H\x1b[?25h", .{ at.y + 1, at.x + 1 });
    if (app.shape_due) try w.print("\x1b]22;{s}\x1b\\", .{app.shape});
    app.shape_due = false;
    try w.writeAll(app.out.items);
    app.out.clearRetainingCapacity();
    try w.writeAll("\x1b[?2026l");
}

const peek_w = 60;
const peek_rows = 7;
const PeekInk = enum { head, plain, dim };
const PeekRow = struct { text: []const u8, ink: PeekInk };
pub const PeekRows = struct {
    store: [20][200]u8 = undefined,
    rows: [20]PeekRow = undefined,
    n: usize = 0,

    pub fn add(p: *PeekRows, ink_: PeekInk, comptime fmt: []const u8, args: anytype) void {
        if (p.n >= p.rows.len) return;
        const slot = &p.store[p.n];
        var wr: Writer = .fixed(slot);
        const text = if (wr.print(fmt, args)) |_| wr.buffered() else |_| cut: {
            var end = @min(wr.end, slot.len - "…".len);
            while (end > 0 and slot[end] & 0xC0 == 0x80) end -= 1;
            @memcpy(slot[end..][0.."…".len], "…");
            break :cut slot[0 .. end + "…".len];
        };
        p.rows[p.n] = .{ .text = text, .ink = ink_ };
        p.n += 1;
    }
};

/// The peek of a ticket or a Claude, boxed over what is under it: the ticket, where it stands,
/// what its Claude is doing, and the last lines of its pane, with the keys at its foot.
pub fn lookBox(app: *App, w: *Writer, look: App.Look) !void {
    var p: PeekRows = .{};
    if (look == .commit) return commitPeek(app, w, look.commit.repo, look.commit.row);
    const peek = app.peekOf(look) orelse return;
    var age_buf: [8]u8 = undefined;
    if (peek.card) |card| {
        if (card.holder()) |pane| if (app.workspace(pane)) |at| p.add(.head, "%{d} · {s}:{d}", .{ pane, at.session, at.window });
        p.add(.head, "#{d} {s}", .{ card.id, card.title });
        p.add(.dim, "{s} · {s} · {s}", .{ card.repo orelse "no repo", card.priority, card.model orelse "default model" });
        if (card.branch) |branch| p.add(.dim, "⎇ {s}", .{branch});
        var rel: [120]u8 = undefined;
        var rw: Writer = .fixed(&rel);
        if (card.blocked_by.len > 0) {
            rw.writeAll("blocked by") catch {};
            for (card.blocked_by) |id| rw.print(" #{d}", .{id}) catch {};
        }
        var blocks = false;
        if (app.board) |*b| for (b.cards()) |*other| {
            if (std.mem.indexOfScalar(u32, other.blocked_by, card.id) == null) continue;
            if (!blocks) rw.writeAll(if (rw.end > 0) " · blocks" else "blocks") catch {};
            rw.print(" #{d}", .{other.id}) catch {};
            blocks = true;
        };
        if (rw.end > 0) p.add(.dim, "{s}", .{rw.buffered()});
        if (card.clash) |said| p.add(.dim, "◷ {s}", .{said});
        for (card.overlaps) |overlap| {
            const first: []const u8 = if (overlap.files.len > 0) overlap.files[0] else "";
            if (overlap.worse()) p.add(.plain, "⚠ overlaps #{d}: {s} · lines", .{ overlap.ticket, first }) else p.add(.dim, "overlaps #{d}: {s} · file", .{ overlap.ticket, first });
        }
        const since: u32 = if (tickets.epochOf(card.stage_at orelse card.claimed_at)) |e| @intCast(@max(0, e)) else 0;
        const age = ago(&age_buf, app.epoch, since);
        const gap: []const u8 = if (age.len > 0) " · " else "";
        if (card.status == .doing and card.stage_note.len > 0) {
            p.add(.plain, "sent back · {s}{s}{s}", .{ std.mem.sliceTo(card.stage_note, '\n'), gap, age });
        } else {
            const stage = card.stage orelse "";
            p.add(.plain, "{s}{s}{s}{s}{s}", .{ @tagName(card.status), if (stage.len > 0) " · " else "", stage, gap, age });
        }
    } else if (peek.win) |win| p.add(.head, "{s}", .{win.label()});
    if (peek.win) |win| {
        var extra: [80]u8 = undefined;
        var ew: Writer = .fixed(&extra);
        if (win.ctx > 0) ew.print(" · {d}% context", .{@min(win.ctx, 999)}) catch {};
        p.add(.plain, "{u} {s}{s}", .{ agentGlyph(app, win), @tagName(win.claude), ew.buffered() });
        const shown = @min(win.subs(), App.max_sub_rows);
        for (0..shown) |i| p.add(.dim, "◔ {s}", .{win.sub(i)});
        if (win.subs() > shown) p.add(.dim, "◔ {d} more agents", .{win.subs() - shown});
        if (win.text(.background).len > 0) p.add(.dim, "◔ {s}", .{win.text(.background)});
        const doing = win.text(.doing);
        const said = std.mem.sliceTo(win.text(.said), '\n');
        if (doing.len > 0) p.add(.plain, "doing: {s}", .{doing});
        if (said.len > 0) p.add(.dim, "said: {s}", .{said});
        if (app.paneById(win.agent_pane)) |pane| {
            var buf: [peek_rows * 200]u8 = undefined;
            var tail: [peek_rows][]const u8 = undefined;
            const got = App.paneTail(pane, &buf, 200, &tail);
            for (tail[0..got]) |line| p.add(.dim, "{s}", .{line});
        }
    } else p.add(.dim, "no Claude holds it", .{});
    if (peek.card) |card| if (card.ask != null) {
        p.add(.head, "⏎ answer   space open card   esc away", .{});
        return peekBox(app, w, &p);
    };
    p.add(.head, "⏎ go   space open card   esc away", .{});
    return peekBox(app, w, &p);
}

/// The peek of a commit in the repos view: its hash and age, its subject whole, and the ticket it names.
fn commitPeek(app: *App, w: *Writer, repo: usize, row: usize) !void {
    const c = win_repos.commitOf(app, repo, row) orelse return;
    var p: PeekRows = .{};
    var age_buf: [8]u8 = undefined;
    const when = ago(&age_buf, app.epoch, @intCast(@max(0, c.ct)));
    p.add(.head, "{s}{s}{s}", .{ c.sha, if (when.len > 0) " · " else "", when });
    const lines = app_mod.titleLines(win_repos.subjectOf(c), peek_w - 4);
    p.add(.plain, "{s}", .{lines[0]});
    if (lines[1].len > 0) p.add(.plain, "{s}", .{lines[1]});
    if (win_repos.ticketNamed(c)) |id| if (app.ticketCard(id)) |card| p.add(.dim, "#{d} {s}", .{ id, card.title });
    if (win_repos.filesOf(app, repo, row)) |text| {
        var files: [6][]const u8 = undefined;
        const stat = win_repos.statOf(text, &files);
        if (stat.n == 0) p.add(.dim, "no files", .{});
        for (files[0..stat.n]) |line| p.add(.dim, "{s}", .{line});
        if (stat.more > 0) p.add(.dim, "+{d} more", .{stat.more});
        if (stat.summary.len > 0) p.add(.plain, "{s}", .{stat.summary});
    } else p.add(.dim, "files…", .{});
    p.add(.head, "esc away", .{});
    return peekBox(app, w, &p);
}

fn peekBox(app: *App, w: *Writer, p: *const PeekRows) !void {
    const n = p.n;
    const bw: u16 = @min(peek_w, app.term_w -| 2);
    if (bw < 20 or app.view_h < n + 2) return;
    const inner: u16 = bw - 4;
    const h: u16 = @intCast(n + 2);
    var x: u16 = (app.term_w - bw) / 2;
    var y: u16 = @min(3, app.view_h + 1 - h);
    if (app.look_here) |at| {
        x = @min(at.x + 2, app.term_w - bw);
        y = @min(at.y + 2, app.view_h + 1 - h);
    }
    const edge = ink(app, "amber", 4);
    var pen: Pen = .{};
    try pen.set(w, edge, null);
    try w.print("\x1b[{d};{d}H╭", .{ y + 1, x + 1 });
    for (0..bw - 2) |_| try w.writeAll("─");
    try w.writeAll("╮");
    for (p.rows[0..n], 0..) |row, i| {
        const style: vt.Style = switch (row.ink) {
            .head => heading(app),
            .plain => .{},
            .dim => ink(app, "dim", 8),
        };
        try boxLine(w, &pen, edge, style, x, y + 2 + @as(u16, @intCast(i)), row.text, inner);
    }
    try pen.set(w, edge, null);
    try w.print("\x1b[{d};{d}H╰", .{ y + 2 + n, x + 1 });
    for (0..bw - 2) |_| try w.writeAll("─");
    try w.writeAll("╯");
}
