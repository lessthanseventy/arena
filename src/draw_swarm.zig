//! A Swarm or Solo project's view in place of the plan's tabs: its head, the panels made, running
//! and needs you, the sessions under them, and a pane that follows the pick. Its keys and clicks
//! are here too, as the foot lists them; the rows are `swarm.zig`'s.
const std = @import("std");
const theme = @import("theme.zig");
const bench = @import("parts.zig");
const app_mod = @import("app.zig");
const model = @import("model.zig");
const tickets = @import("board.zig");
const swarm = @import("swarm.zig");
const draw = @import("draw.zig");
const draw_making = @import("draw_making.zig");
const keybar = @import("keybar.zig");
const keys = @import("keys.zig");
const plan_ctl = @import("plan_ctl.zig");
const text_mod = @import("text.zig");
const App = app_mod.App;
const Writer = std.Io.Writer;
const anyKey = app_mod.anyKey;
const isDown = app_mod.isDown;
const isUp = app_mod.isUp;
const isOpen = app_mod.isOpen;
const cellCount = draw.cellCount;
const Rect = draw_making.Rect;

const bottom_h = 7;
const sessions_h = 3;
const top_h_least = 4;

/// The project the plan is narrowed to when it is a Swarm or a Solo one, by its place in the board's.
pub fn project(app: *const App) ?usize {
    const i = plan_ctl.planProject(app) orelse return null;
    const b = if (app.board) |*b| b else return null;
    return if (b.projects()[i].kept()) i else null;
}

/// Whether the screen is big enough for the view; a smaller one keeps the plan's tabs.
pub fn fits(app: *const App) bool {
    return geo(app) != null;
}

pub fn on(app: *const App) bool {
    return project(app) != null;
}

const Geo = struct {
    head: u16,
    top: [3]Rect,
    sessions: Rect,
    bottom: Rect,
    foot: u16,
    area: Rect,

    fn panel(g: Geo, p: swarm.Panel) Rect {
        return switch (p) {
            .made => g.top[0],
            .running => g.top[1],
            .needs => g.top[2],
            .sessions => g.sessions,
        };
    }
};

fn geo(app: *const App) ?Geo {
    const a = plan_ctl.planArea(app);
    if (a.w < 40 or a.h < 2 + sessions_h + top_h_least + 4) return null;
    const avail = a.h - 2;
    const low: u16 = @max(4, @min(bottom_h, avail / 3));
    const top_h = avail - low - sessions_h;
    const w1 = a.w * 4 / 10;
    const w2 = a.w * 3 / 10;
    const y = a.y + 1;
    return .{
        .area = .{ .x = a.x, .y = a.y, .w = a.w, .h = a.h },
        .head = a.y,
        .top = .{
            .{ .x = a.x, .y = y, .w = w1, .h = top_h },
            .{ .x = a.x + w1, .y = y, .w = w2, .h = top_h },
            .{ .x = a.x + w1 + w2, .y = y, .w = a.w - w1 - w2, .h = top_h },
        },
        .sessions = .{ .x = a.x, .y = y + top_h, .w = a.w, .h = sessions_h },
        .bottom = .{ .x = a.x, .y = y + top_h + sessions_h, .w = a.w, .h = low },
        .foot = a.y + a.h - 1,
    };
}

/// The subagents of every Claude window, by its pane.
const LiveBuf = struct {
    live: [32]swarm.Live = undefined,
    subs: [32][16][]const u8 = undefined,
    n: usize = 0,

    fn fill(l: *LiveBuf, app: *const App) []const swarm.Live {
        l.n = 0;
        for (app.sessions.items) |s| for (s.wins.items) |win| {
            if (l.n == l.live.len or win.agent_pane == 0) continue;
            const n = @min(win.subs(), l.subs[l.n].len);
            for (0..n) |i| l.subs[l.n][i] = win.sub(i);
            l.live[l.n] = .{ .pane = win.agent_pane, .subs = l.subs[l.n][0..n] };
            l.n += 1;
        };
        return l.live[0..l.n];
    }
};

fn projectOf(app: *const App) tickets.Project {
    return app.board.?.projects()[project(app).?];
}

fn ageOf(buf: []u8, app: *const App, since: ?[]const u8) []const u8 {
    const then = tickets.epochOf(since) orelse return "";
    return draw.ago(buf, app.epoch, @intCast(@max(then, 1)));
}

fn leadOf(p: tickets.Project) ?usize {
    return swarm.lead(p);
}

fn stateInk(r: theme.Roles, state: []const u8) @TypeOf(r.dim) {
    if (std.mem.eql(u8, state, "working")) return r.building;
    if (std.mem.eql(u8, state, "asking") or std.mem.eql(u8, state, "waiting")) return r.you;
    return r.dim;
}

/// Home's plan in the tabs' place: the head and the panels, with what is read over them.
pub fn paint(app: *App, w: *Writer, r: theme.Roles) !void {
    const g = geo(app) orelse return;
    const view = app.home.?;
    const b = &app.board.?;
    const p = projectOf(app);
    var live_buf: LiveBuf = .{};
    const live = live_buf.fill(app);
    for (g.area.y..g.area.y + g.area.h) |yy| try bench.fill(w, g.area.x, yy, g.area.w, r.panel);

    // the head: its name and type in words, then what is working, how many agents and what needs you
    const c = swarm.counts(b, p, live);
    try draw.sayCut(w, g.area.x + 1, g.head, p.name, g.area.w / 2, r.text, r.panel, true);
    try bench.say(w, g.area.x + 2 + cellCount(p.name), g.head, p.type, r.dim, r.panel, false);
    var segs: [3][32]u8 = undefined;
    const words = [3][]const u8{
        std.fmt.bufPrint(&segs[0], "● {d} working", .{c.working}) catch "",
        std.fmt.bufPrint(&segs[1], "{d} agents", .{c.agents}) catch "",
        std.fmt.bufPrint(&segs[2], "▲ {d} needs you", .{c.needs}) catch "",
    };
    const nums = [3]usize{ c.working, c.agents, c.needs };
    const inks = [3]@TypeOf(r.dim){ r.building, r.text, r.you };
    var x: usize = g.area.x + g.area.w -| 1;
    var i: usize = 3;
    while (i > 0) {
        i -= 1;
        x -|= cellCount(words[i]);
        try bench.say(w, x, g.head, words[i], if (nums[i] == 0) r.dim else inks[i], r.panel, false);
        if (i > 0) {
            x -|= 3;
            try bench.say(w, x + 1, g.head, "·", r.dim, r.panel, false);
        }
    }

    var rows: swarm.Rows = undefined;
    for (swarm.panels) |panel| {
        swarm.rows(b, p, live, panel, &rows);
        try box(app, w, r, g.panel(panel), panel, &rows, p, view);
    }
    try bottom(app, w, r, g, p, live, view);

    var key_list: [10]keybar.Key = undefined;
    var buf: [256]u8 = undefined;
    const said = keybar.write(&buf, "", keysOf(app, &key_list));
    try draw.sayCut(w, g.area.x + 1, g.foot, said, g.area.w -| 2, r.dim, r.panel, false);
    if (view.swarm_read != 0) try readModal(app, w, r, g, p);
}

fn box(app: *App, w: *Writer, r: theme.Roles, rect: Rect, panel: swarm.Panel, rows: *const swarm.Rows, p: tickets.Project, view: model.HomeView) !void {
    const focused = view.swarm_panel == panel;
    try draw_making.frameBox(w, r, rect, if (focused and !view.swarm_deep) r.text else r.dim);
    var title: [48]u8 = undefined;
    try draw.sayCut(w, rect.x + 2, rect.y, std.fmt.bufPrint(&title, " {s} ", .{panel.title()}) catch "", rect.w -| 4, if (focused) r.accent else r.dim, r.panel, true);
    var count: [32]u8 = undefined;
    const said = if (panel == .sessions)
        std.fmt.bufPrint(&count, " {d} archived ", .{p.sessions_archived}) catch ""
    else
        std.fmt.bufPrint(&count, " {d} ", .{rows.n}) catch "";
    const zero = if (panel == .sessions) p.sessions_archived == 0 else rows.n == 0;
    try bench.say(w, rect.x + rect.w -| (cellCount(said) + 2), rect.y, said, if (zero) r.dim else r.text, r.panel, false);
    const room: usize = rect.h - 2;
    const pick = @constCast(&view).swarmPick(panel).*;
    const top = std.math.sub(usize, pick + 1, room) catch 0;
    const lead_at = leadOf(p);
    for (0..room) |k| {
        const i = top + k;
        if (i >= rows.n) break;
        try row(app, w, r, rect, rect.y + 1 + @as(u16, @intCast(k)), rows, i, focused and pick == i, lead_at);
    }
}

fn row(app: *const App, w: *Writer, r: theme.Roles, rect: Rect, y: u16, rows: *const swarm.Rows, i: usize, lit: bool, lead_at: ?usize) !void {
    const it = rows.items[i];
    const bg = if (lit) r.raised else r.panel;
    const inner_x = rect.x + 1;
    const inner_w = rect.w -| 2;
    try bench.fill(w, inner_x, y, inner_w, bg);
    if (lit) try bench.say(w, inner_x, y, "▌", r.accent, bg, true);
    var age_buf: [8]u8 = undefined;
    const age = ageOf(&age_buf, app, it.since);
    var right: usize = 0;
    if (age.len > 0) {
        try bench.say(w, inner_x + inner_w -| (cellCount(age) + 1), y, age, r.dim, bg, false);
        right = cellCount(age) + 1;
    }
    var x = inner_x + 1;
    switch (it.kind) {
        .file, .folder => {
            if (it.kind == .folder) {
                var n_buf: [12]u8 = undefined;
                const n = std.fmt.bufPrint(&n_buf, "{d}", .{it.count}) catch "";
                try bench.say(w, inner_x + inner_w -| (right + cellCount(n) + 1), y, n, r.text, bg, false);
                right += cellCount(n) + 2;
            }
            try draw.sayCut(w, x, y, it.label, inner_w -| (right + 2), r.text, bg, false);
        },
        .session => {
            const mark: []const u8 = if (lead_at != null and lead_at.? == it.at) "★ " else "  ";
            try bench.say(w, x, y, mark, r.accent, bg, false);
            x += 2;
            const state_w = cellCount(it.state);
            try bench.say(w, inner_x + inner_w -| (right + state_w + 1), y, it.state, stateInk(r, it.state), bg, false);
            right += state_w + 2;
            try draw.sayCut(w, x, y, it.label, inner_w -| (right + 3), r.text, bg, false);
        },
        .agent => {
            const last = i + 1 >= rows.n or rows.items[i + 1].kind != .agent;
            try bench.say(w, x + 2, y, if (last) "└ " else "├ ", r.dim, bg, false);
            try draw.sayCut(w, x + 4, y, it.label, inner_w -| (right + 6), r.dim, bg, false);
        },
        .need => {
            try bench.say(w, x, y, "▲ ", r.you, bg, false);
            try draw.sayCut(w, x + 2, y, it.label, inner_w -| (right + 4), r.text, bg, false);
        },
    }
}

/// What the pick is, with the rows of its panel.
const Picked = struct { panel: swarm.Panel, row: swarm.Row };

fn picked(app: *const App, p: tickets.Project, live: []const swarm.Live) ?Picked {
    const view = app.home.?;
    const b = &app.board.?;
    var rows: swarm.Rows = undefined;
    swarm.rows(b, p, live, view.swarm_panel, &rows);
    const at = @constCast(&view).swarmPick(view.swarm_panel).*;
    if (at >= rows.n) return null;
    return .{ .panel = view.swarm_panel, .row = rows.items[at] };
}

/// The files the pane lists when the pick is a folder, as places in the project's made files.
fn folderFiles(p: tickets.Project, pk: Picked, out: []usize) usize {
    if (pk.row.kind != .folder) return 0;
    return swarm.filesIn(p, pk.row.label, out);
}

fn bottom(app: *App, w: *Writer, r: theme.Roles, g: Geo, p: tickets.Project, live: []const swarm.Live, view: model.HomeView) !void {
    const pane = g.bottom;
    const deep = view.swarm_deep;
    try draw_making.frameBox(w, r, pane, if (deep) r.text else r.dim);
    const rows: usize = pane.h - 2;
    const pk = picked(app, p, live) orelse {
        try bench.say(w, pane.x + 2, pane.y + 1, "nothing here", r.dim, r.panel, false);
        return;
    };
    var title: [160]u8 = undefined;
    var age_buf: [8]u8 = undefined;
    switch (pk.row.kind) {
        .folder => {
            var ids: [64]usize = undefined;
            const n = folderFiles(p, pk, &ids);
            try draw.sayCut(w, pane.x + 2, pane.y, std.fmt.bufPrint(&title, " {s} · {d} ", .{ pk.row.label, n }) catch "", pane.w -| 4, if (deep) r.accent else r.text, r.panel, true);
            const top = if (deep) std.math.sub(usize, view.swarm_item + 1, rows) catch 0 else 0;
            for (0..rows) |k| {
                const i = top + k;
                if (i >= n) break;
                const file = p.made[ids[i]];
                const y = pane.y + 1 + @as(u16, @intCast(k));
                const lit = deep and view.swarm_item == i;
                const bg = if (lit) r.raised else r.panel;
                try bench.fill(w, pane.x + 1, y, pane.w -| 2, bg);
                if (lit) try bench.say(w, pane.x + 1, y, "▌", r.accent, bg, true);
                const age = ageOf(&age_buf, app, file.changed_at);
                try bench.say(w, pane.x + pane.w -| (cellCount(age) + 3), y, age, r.dim, bg, false);
                try draw.sayCut(w, pane.x + 3, y, if (file.title.len > 0) file.title else file.path, pane.w -| (cellCount(age) + 8), r.text, bg, false);
            }
        },
        .file => {
            const file = p.made[pk.row.at];
            try draw.sayCut(w, pane.x + 2, pane.y, std.fmt.bufPrint(&title, " {s} ", .{file.path}) catch "", pane.w -| 4, r.text, r.panel, true);
            try draw.sayCut(w, pane.x + 2, pane.y + 1, if (file.title.len > 0) file.title else file.path, pane.w -| 4, r.text, r.panel, false);
            try bench.say(w, pane.x + 2, pane.y + 2, "space reads it   ⏎ opens it", r.dim, r.panel, false);
        },
        .session, .agent => {
            const s = p.sessions[pk.row.at];
            try draw.sayCut(w, pane.x + 2, pane.y, std.fmt.bufPrint(&title, " {s} · {s} ", .{ swarm.sessionName(s), if (s.state.len > 0) s.state else "stopped" }) catch "", pane.w -| 4, r.text, r.panel, true);
            const pane_id = swarm.paneNumber(s.pane);
            if (pane_id != 0) if (app.paneById(pane_id)) |term| {
                var buf: [bottom_h * 200]u8 = undefined;
                var tail: [bottom_h][]const u8 = undefined;
                const got = App.paneTail(term, &buf, 200, tail[0..rows]);
                for (tail[0..got], 0..) |line, k| try draw.sayCut(w, pane.x + 2, pane.y + 1 + @as(u16, @intCast(k)), line, pane.w -| 4, r.dim, r.panel, false);
                return;
            };
            try bench.say(w, pane.x + 2, pane.y + 1, if (pane_id == 0) "not running  ⏎ resumes it" else "running in a pane arena does not show  ⏎ goes to it", r.dim, r.panel, false);
        },
        .need => {
            const need = b_need(app, pk.row.at);
            try draw.sayCut(w, pane.x + 2, pane.y, " the question ", pane.w -| 4, r.text, r.panel, true);
            var rest = if (need.text.len > 0) need.text else need.about;
            var k: usize = 0;
            while (rest.len > 0 and k < rows) : (k += 1) {
                const broken = text_mod.breakLine(rest, pane.w -| 4);
                try draw.sayCut(w, pane.x + 2, pane.y + 1 + @as(u16, @intCast(k)), broken.line, pane.w -| 4, r.text, r.panel, false);
                rest = broken.rest;
            }
        },
    }
}

fn b_need(app: *const App, at: usize) tickets.Need {
    return app.board.?.needsYou()[at];
}

/// The made file read over the view: its text, read-only and scrolled.
fn readModal(app: *App, w: *Writer, r: theme.Roles, g: Geo, p: tickets.Project) !void {
    const view = &app.home.?;
    const file = readFile(view.*, p) orelse {
        view.swarm_read = 0;
        return;
    };
    const rect: Rect = .{ .x = g.area.x + 2, .y = g.area.y + 1, .w = g.area.w -| 4, .h = g.area.h -| 2 };
    app.grab.cover();
    try bench.window(w, r, rect.x, rect.y, rect.w, rect.h, if (file.title.len > 0) file.title else file.path, null, true);
    const text = readText(app, p, file) orelse unreadable;
    defer if (text.ptr != unreadable.ptr) app.gpa.free(text);
    const rows: usize = rect.h -| 3;
    const room = rect.w -| 4;
    // the wrapped lines of the text, as many as the scroll and the rows reach
    var seen: usize = 0;
    var lines = std.mem.splitScalar(u8, text, '\n');
    var total: usize = 0;
    var drawn: usize = 0;
    while (lines.next()) |raw| {
        var rest = std.mem.trimEnd(u8, raw, "\r");
        while (true) {
            const broken = text_mod.breakLine(rest, room);
            if (seen >= view.swarm_scroll and drawn < rows) {
                try draw.sayCut(w, rect.x + 2, rect.y + 1 + @as(u16, @intCast(drawn)), broken.line, room, r.text, r.panel, false);
                drawn += 1;
            }
            seen += 1;
            total += 1;
            rest = broken.rest;
            if (rest.len == 0) break;
        }
    }
    view.swarm_scroll = @min(view.swarm_scroll, total -| rows);
    var key_list: [10]keybar.Key = undefined;
    var buf: [200]u8 = undefined;
    try draw.sayCut(w, rect.x + 2, rect.y + rect.h - 2, keybar.write(&buf, "", modalKeys(&key_list)), room, r.dim, r.panel, false);
}

const unreadable = "(cannot read this file)";

fn pathKey(path: []const u8) u64 {
    return std.hash.Wyhash.hash(0, path) | 1;
}

/// The file being read, found by its path: none once the board no longer lists it.
fn readFile(view: model.HomeView, p: tickets.Project) ?tickets.MadeFile {
    for (p.made) |f| if (pathKey(f.path) == view.swarm_read) return f;
    return null;
}

/// Where a made file is. babylon's `home` is a repo's name, which lives in `~/projects`; a path
/// stands as it is. A made path that climbs out of the home is none.
fn filePath(buf: []u8, p: tickets.Project, file: tickets.MadeFile) ?[]const u8 {
    const home = p.home orelse return null;
    if (std.mem.indexOf(u8, file.path, "..") != null) return null;
    if (home.len > 0 and home[0] == '/') return std.fmt.bufPrint(buf, "{s}/{s}", .{ home, file.path }) catch null;
    const base = std.c.getenv("HOME") orelse return null;
    return std.fmt.bufPrint(buf, "{s}/projects/{s}/{s}", .{ std.mem.span(base), home, file.path }) catch null;
}

fn readText(app: *App, p: tickets.Project, file: tickets.MadeFile) ?[]u8 {
    var path_buf: [std.fs.max_path_bytes]u8 = undefined;
    const path = filePath(&path_buf, p, file) orelse return null;
    return std.Io.Dir.cwd().readFileAlloc(app.io, path, app.gpa, .limited(256 * 1024)) catch null;
}

fn modalKeys(out: *[10]keybar.Key) []keybar.Key {
    out[0] = .{ .key = "esc", .label = "close", .press = "\x1b" };
    out[1] = .{ .key = "j k", .label = "scroll", .press = "j" };
    out[2] = .{ .key = "⏎", .label = "open", .press = "\r" };
    return out[0..3];
}

fn keysOf(app: *const App, out: *[10]keybar.Key) []keybar.Key {
    const view = app.home.?;
    var n: usize = 0;
    const p = projectOf(app);
    var live_buf: LiveBuf = .{};
    const live = live_buf.fill(app);
    const kind: ?swarm.Kind = if (picked(app, p, live)) |pk| pk.row.kind else null;
    const into = kind != null and kind.? == .folder and !view.swarm_deep;
    const label: []const u8 = switch (kind orelse .need) {
        .file => "open",
        .folder => if (view.swarm_deep) "open" else "step in",
        .session, .agent => "go",
        .need => "ticket",
    };
    if (kind != null) {
        out[n] = .{ .key = "⏎", .label = label, .press = "\r" };
        n += 1;
    }
    if (kind != null and !into and (kind.? == .file or kind.? == .folder)) {
        out[n] = .{ .key = "space", .label = "read", .press = " " };
        n += 1;
    }
    out[n] = .{ .key = "L", .label = if (leadOf(p) != null) "lead" else "no lead yet", .press = "L" };
    n += 1;
    out[n] = .{ .key = "j k", .label = "move", .press = "j" };
    n += 1;
    out[n] = .{ .key = "h l", .label = "panel", .press = "l" };
    n += 1;
    out[n] = .{ .key = "esc", .label = "back", .press = "\x1b" };
    n += 1;
    return out[0..n];
}

fn say(app: *App, words: []const u8) void {
    app.clearReportSaid();
    app.report_said = app.gpa.dupe(u8, words) catch return;
    app.report_failed = false;
    app.report_until = app.now + 2500;
    app.dirty = true;
}

/// A path is opened only when its characters are plain: it goes into a shell line.
fn plainPath(path: []const u8) bool {
    for (path) |c| if (!(std.ascii.isAlphanumeric(c) or std.mem.indexOfScalar(u8, "._/-+@,:", c) != null)) return false;
    return path.len > 0;
}

fn openFile(app: *App, p: tickets.Project, file: tickets.MadeFile) !void {
    var path_buf: [std.fs.max_path_bytes]u8 = undefined;
    const path = filePath(&path_buf, p, file) orelse return say(app, "this project has no home to open it from");
    if (!plainPath(path)) return say(app, "that file's name is not one arena opens");
    if (std.mem.endsWith(u8, path, ".html")) {
        _ = try app.runMarked("sent", &.{ "xdg-open", path }, false, null);
        return;
    }
    var line: [std.fs.max_path_bytes + 64]u8 = undefined;
    const tail = std.fmt.bufPrint(&line, "-n read '${{EDITOR:-vi}} {s}'", .{path}) catch return;
    try app.columnRun(false, tail);
}

fn goSession(app: *App, p: tickets.Project, at: usize) !void {
    const s = p.sessions[at];
    _ = try app.runMarked("sent", &.{ "babylon", "session", "open", s.id }, false, null);
}

fn lead(app: *App) !void {
    const p = projectOf(app);
    const at = leadOf(p) orelse return say(app, "no lead yet");
    try goSession(app, p, at);
}

/// `⏎` on the pick: a file opens, a folder is stepped into, a session is gone to, a need's ticket opens.
fn enter(app: *App) !void {
    const view = &app.home.?;
    const p = projectOf(app);
    var live_buf: LiveBuf = .{};
    const live = live_buf.fill(app);
    const pk = picked(app, p, live) orelse return;
    switch (pk.row.kind) {
        .file => try openFile(app, p, p.made[pk.row.at]),
        .folder => {
            if (view.swarm_deep) {
                var ids: [64]usize = undefined;
                const n = folderFiles(p, pk, &ids);
                if (view.swarm_item < n) try openFile(app, p, p.made[ids[view.swarm_item]]);
                return;
            }
            view.swarm_deep = true;
            view.swarm_item = 0;
            app.dirty = true;
        },
        .session, .agent => try goSession(app, p, pk.row.at),
        .need => if (b_need(app, pk.row.at).ticket) |id| {
            _ = try app.openDetail(id);
        },
    }
}

/// `space` on a file: its text over the view, read-only.
fn read(app: *App) void {
    const view = &app.home.?;
    const p = projectOf(app);
    var live_buf: LiveBuf = .{};
    const live = live_buf.fill(app);
    const pk = picked(app, p, live) orelse return;
    const at: ?usize = switch (pk.row.kind) {
        .file => pk.row.at,
        .folder => blk: {
            if (!view.swarm_deep) break :blk null;
            var ids: [64]usize = undefined;
            const n = folderFiles(p, pk, &ids);
            break :blk if (view.swarm_item < n) ids[view.swarm_item] else null;
        },
        else => null,
    };
    view.swarm_read = pathKey(p.made[at orelse return].path);
    view.swarm_scroll = 0;
    app.dirty = true;
}

fn leave(app: *App) void {
    const view = &app.home.?;
    view.plan_repo = 0;
    view.plan_pick = 0;
    view.swarmReset();
    app.dirty = true;
}

/// A key on the view; false when it is not one of its keys and the plan's own may take it.
pub fn key(app: *App, pressed: []const u8) !bool {
    const view = &app.home.?;
    if (geo(app) == null) return false;
    app.dirty = true;
    if (view.swarm_read != 0) {
        const p = projectOf(app);
        const file = readFile(view.*, p) orelse {
            view.swarm_read = 0;
            return true;
        };
        if (isDown(pressed)) view.swarm_scroll += 1;
        if (isUp(pressed)) view.swarm_scroll -|= 1;
        if (anyKey(pressed, &.{ "\x1b[6~", " " })) view.swarm_scroll += 10;
        if (anyKey(pressed, &.{"\x1b[5~"})) view.swarm_scroll -|= 10;
        if (anyKey(pressed, &.{ "\x1b", "q" })) view.swarm_read = 0;
        if (isOpen(pressed)) try openFile(app, p, file);
        return true;
    }
    var live_buf: LiveBuf = .{};
    const live = live_buf.fill(app);
    const p = projectOf(app);
    var rows: swarm.Rows = undefined;
    swarm.rows(&app.board.?, p, live, view.swarm_panel, &rows);
    const pick = view.swarmPick(view.swarm_panel);
    if (isDown(pressed) or isUp(pressed)) {
        if (view.swarm_deep) {
            var ids: [64]usize = undefined;
            const n = if (picked(app, p, live)) |pk| folderFiles(p, pk, &ids) else 0;
            view.swarm_item = if (isDown(pressed)) @min(view.swarm_item + 1, n -| 1) else view.swarm_item -| 1;
        } else {
            pick.* = if (isDown(pressed)) @min(pick.* + 1, rows.n -| 1) else pick.* -| 1;
        }
        return true;
    }
    if (anyKey(pressed, &.{ "h", "\x1b[D", "\x1bOD" })) {
        if (view.swarm_deep) view.swarm_deep = false else view.swarm_panel = view.swarm_panel.moved(false);
        return true;
    }
    if (anyKey(pressed, &.{ "l", "\x1b[C", "\x1bOC", "\t" })) {
        if (!view.swarm_deep) view.swarm_panel = view.swarm_panel.moved(true);
        return true;
    }
    if (anyKey(pressed, &.{"\x1b[Z"})) {
        if (!view.swarm_deep) view.swarm_panel = view.swarm_panel.moved(false);
        return true;
    }
    if (anyKey(pressed, &.{ "\x1b", "q" })) {
        if (view.swarm_deep) view.swarm_deep = false else leave(app);
        return true;
    }
    if (anyKey(pressed, &.{"?"})) {
        say(app, "j k move · h l panel · ⏎ go or open · space read a file · L lead · esc back");
        return true;
    }
    if (anyKey(pressed, &.{"L"})) {
        try lead(app);
        return true;
    }
    if (isOpen(pressed)) {
        try enter(app);
        return true;
    }
    if (anyKey(pressed, &.{" "})) {
        read(app);
        return true;
    }
    return false;
}

fn inside(rect: Rect, x: u16, y: u16) bool {
    return x >= rect.x and x < rect.x + rect.w and y >= rect.y and y < rect.y + rect.h;
}

/// A left click under the head: a row picks it, the picked file again is read, the foot's keys
/// press themselves.
pub fn click(app: *App, m: keys.Mouse) !void {
    const g = geo(app) orelse return;
    const view = &app.home.?;
    app.dirty = true;
    if (view.swarm_read != 0) {
        const rect: Rect = .{ .x = g.area.x + 2, .y = g.area.y + 1, .w = g.area.w -| 4, .h = g.area.h -| 2 };
        if (!inside(rect, m.x, m.y)) {
            view.swarm_read = 0;
            return;
        }
        if (m.y == rect.y + rect.h - 2 and m.x >= rect.x + 2) {
            var key_list: [10]keybar.Key = undefined;
            const press = keybar.pressAt("", modalKeys(&key_list), m.x - rect.x - 2) orelse return;
            _ = try key(app, press);
        }
        return;
    }
    if (m.y == g.foot) {
        if (m.x < g.area.x + 1) return;
        var key_list: [10]keybar.Key = undefined;
        const press = keybar.pressAt("", keysOf(app, &key_list), m.x - g.area.x - 1) orelse return;
        _ = try key(app, press);
        return;
    }
    const p = projectOf(app);
    var live_buf: LiveBuf = .{};
    const live = live_buf.fill(app);
    for (swarm.panels) |panel| {
        const rect = g.panel(panel);
        if (!inside(rect, m.x, m.y)) continue;
        if (m.y == rect.y or m.y + 1 >= rect.y + rect.h) {
            view.swarm_panel = panel;
            view.swarm_deep = false;
            return;
        }
        var rows: swarm.Rows = undefined;
        swarm.rows(&app.board.?, p, live, panel, &rows);
        const pick = view.swarmPick(panel);
        const room: usize = rect.h - 2;
        const top = std.math.sub(usize, pick.* + 1, room) catch 0;
        const at = top + (m.y - rect.y - 1);
        if (at >= rows.n) {
            view.swarm_panel = panel;
            view.swarm_deep = false;
            return;
        }
        const again = view.swarm_panel == panel and pick.* == at and !view.swarm_deep;
        view.swarm_panel = panel;
        view.swarm_deep = false;
        pick.* = at;
        if (again) try clickAgain(app);
        return;
    }
    if (inside(g.bottom, m.x, m.y) and view.swarm_deep and m.y > g.bottom.y and m.y + 1 < g.bottom.y + g.bottom.h) {
        const room: usize = g.bottom.h - 2;
        const top = std.math.sub(usize, view.swarm_item + 1, room) catch 0;
        const at = top + (m.y - g.bottom.y - 1);
        var ids: [64]usize = undefined;
        const n = if (picked(app, p, live)) |pk| folderFiles(p, pk, &ids) else 0;
        if (at >= n) return;
        const again = view.swarm_item == at;
        view.swarm_item = at;
        if (again) read(app);
    }
}

/// A click on what is already picked: a file is read, a folder is stepped into. A session or a
/// need is gone to by `⏎` alone: a click never sends a command.
fn clickAgain(app: *App) !void {
    const p = projectOf(app);
    var live_buf: LiveBuf = .{};
    const live = live_buf.fill(app);
    const pk = picked(app, p, live) orelse return;
    switch (pk.row.kind) {
        .file => read(app),
        .folder => try enter(app),
        .session, .agent, .need => {},
    }
}

test "a file's name with a quote or a dollar is not opened" {
    try std.testing.expect(plainPath("/home/a/proj/findings/matomo/a-b.md"));
    try std.testing.expect(!plainPath("/home/a/a b.md"));
    try std.testing.expect(!plainPath("/home/a/$(x).md"));
    try std.testing.expect(!plainPath("/home/a/it's.md"));
}

test "a made file is under the repo babylon names, a path home stands, and one climbing out is none" {
    var buf: [256]u8 = undefined;
    const home = std.mem.span(std.c.getenv("HOME").?);
    var want: [256]u8 = undefined;
    const repo: tickets.Project = .{ .name = "b", .home = "research" };
    const file: tickets.MadeFile = .{ .path = "findings/a.md" };
    try std.testing.expectEqualStrings(try std.fmt.bufPrint(&want, "{s}/projects/research/findings/a.md", .{home}), filePath(&buf, repo, file).?);
    const abs: tickets.Project = .{ .name = "b", .home = "/srv/b" };
    try std.testing.expectEqualStrings("/srv/b/findings/a.md", filePath(&buf, abs, file).?);
    try std.testing.expect(filePath(&buf, repo, .{ .path = "../x.md" }) == null);
}
