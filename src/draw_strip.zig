//! The strip's drawing: a session's windows as columns, the foot row of dots and tabs, and the
//! overview's pictures of every window.
const std = @import("std");
const vt = @import("ghostty-vt");
const layout = @import("layout.zig");
const menu = @import("menu.zig");
const color = @import("color.zig");
const theme = @import("theme.zig");
const feed = @import("feed.zig");
const app_mod = @import("app.zig");
const model = @import("model.zig");
const draw = @import("draw.zig");
const App = app_mod.App;
const Session = model.Session;
const Window = model.Window;
const Pane = model.Pane;
const Writer = std.Io.Writer;
const Pen = draw.Pen;
const Cursor = draw.Cursor;
const What = draw.What;
const ink = draw.ink;
const cellCount = draw.cellCount;
const clipMark = draw.clipMark;
const heading = draw.heading;
const yours = draw.yours;
const fitted = draw.fitted;
const chip = draw.chip;
const put = draw.put;
const paintStyle = draw.paintStyle;
const repoEdge = draw.repoEdge;
const sideHead = draw.sideHead;
const alertGlyph = draw.alertGlyph;
const sideHint = draw.sideHint;
const glyph = draw.glyph;
const rgbStyle = draw.rgbStyle;
const repoIcon = draw.repoIcon;
const codepoints = draw.codepoints;
const sessionGlyph = draw.sessionGlyph;
const win_feed = @import("win_feed.zig");
const win_foot = @import("win_foot.zig");
const mouse = @import("mouse.zig");
const win_top = @import("win_top.zig");

pub const Column = struct {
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
    pub fn border(col: Column, pen: *Pen, w: *Writer, cx: usize, y: u16) !void {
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

/// Under the strip, the foot row: `◆ plan b ▲ N`, the session with a dot per window (the filled one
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
        try w.writeAll("◆ plan b");
        if (app.needsCount() > 0) {
            try footAt(app, w, layout.Foot.needs);
            try pen.set(w, yours(app), null);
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
        try w.writeAll("  ⌃space menu");
    }
}

/// Moves the cursor to cell `x` of the foot row.
fn footAt(app: *const App, w: *Writer, x: usize) !void {
    try w.print("\x1b[{d};{d}H", .{ app.view_h + 1, app.term_w - app.view_w + x + 1 });
}

const sessions_label = "SESSIONS";
const keys_label = "KEYS";
const normal_keys = "j k session  ] [ next waiting  space peek  ⏎ type in it  ⌃space menu";

/// What has the keys when no terminal does, in the accent at the bottom-left corner of the
/// screen: the session list over the strip, a column's own keys beside the plan. Blank while a
/// terminal is typed into.
fn modeCorner(app: *const App, w: *Writer, pen: *Pen) !void {
    const ox = app.term_w - app.view_w;
    try w.print("\x1b[{d};1H", .{app.view_h + 1});
    if (app.normal) {
        try pen.set(w, ink(app, "amber", 4), null);
        try w.writeAll(if (app.home == null) sessions_label else keys_label);
    } else {
        try pen.set(w, .{}, null);
        for (0..@min(sessions_label.len, ox)) |_| try w.writeAll(" ");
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

const type_hint = "i to type · ⌃space menu";

/// The row under the overview and the board: no dots there, but the mode is shown all the same.
pub fn modeRow(app: *const App, w: *Writer) !void {
    const ox = app.term_w - app.view_w;
    var pen: Pen = .{};
    try w.print("\x1b[{d};{d}H", .{ app.view_h + 1, ox + 1 });
    try pen.set(w, .{}, null);
    for (0..app.view_w) |_| try w.writeAll(" ");
    try modeCorner(app, w, &pen);
    if (app.overview == null and app.columnFocused()) return keysLine(app, w, &pen, if (app.normal) drawer_hint else "⌃space menu");
    if (app.normal) try keysLine(app, w, &pen, type_hint);
}

const drawer_hint = "o the plan · i type · ⌃space menu";

pub const HintKey = enum { plan, type, menu };

/// The key of the focused column's foot that holds cell `x` of the screen's last row.
pub fn hintAt(app: *const App, x: u16) ?HintKey {
    if (app.overview != null or !app.columnFocused()) return null;
    const text: []const u8 = if (app.normal) drawer_hint else "⌃space menu";
    var at = app.term_w - app.view_w + (app.view_w -| cellCount(text)) / 2;
    var parts = std.mem.splitSequence(u8, text, " · ");
    const all = [_]HintKey{ .plan, .type, .menu };
    var i: usize = if (app.normal) 0 else 2;
    while (parts.next()) |part| : (i += 1) {
        const cells = cellCount(part);
        if (x >= at and x < at + cells) return all[i];
        at += cells + 3;
    }
    return null;
}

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
pub fn paneCell(app: *const App, pen: *Pen, w: *Writer, pane: *const Pane, px: usize, py: usize, dim: ?*const color.Palette, clip_lo: bool, clip_hi: bool) !void {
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
    const drop = mouse.dropAt(app);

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
        var the_pulse: win_top.Pulse = undefined;
        const body: win_top.Body = if (top > 1) win_top.bodyOf(app, &the_feed, &the_pulse) else .{};
        const drawn: usize = top;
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
                } else try win_top.paint(app, w, &pen, body, y - 1, col_w - 2);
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
/// Every session a row: its name, then a picture of each of its windows.
pub fn overview(app: *App, w: *Writer, spot: App.Spot) !void {
    const ox = app.term_w - app.view_w;
    // While a picture is held, what is lit is where it would go, not the one picked.
    const drop = mouse.overviewDrop(app);
    var pen: Pen = .{};
    for (app.sessions.items, 0..) |s, si| {
        const row = app.overviewRow(si) orelse continue;
        if (row >= app.view_h) continue;
        try w.print("\x1b[{d};{d}H", .{ row + 1, ox + 1 });
        const lit = if (drop) |to| to.session == si and to.win == null else si == spot.session;
        try pen.set(w, if (lit) chip(app) else if (s.id == app.current) yours(app) else .{}, null);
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
