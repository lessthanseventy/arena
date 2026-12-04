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
const menu = @import("menu.zig");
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
const sessions_h = 6;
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
        if (panel == .sessions and view.swarm_archived) {
            try archivedBox(app, w, r, g.sessions, app.home.?);
        } else {
            if (panel == .sessions) {
                const at = &app.home.?.swarm_sessions;
                if (at.* < rows.n and rows.items[at.*].kind == .heading) at.* += 1;
            }
            try box(app, w, r, g.panel(panel), panel, &rows, p, app.home.?);
        }
    }
    try bottom(app, w, r, g, p, live, view);

    var key_list: [14]keybar.Key = undefined;
    var buf: [256]u8 = undefined;
    const said = keybar.write(&buf, "", keysOf(app, &key_list));
    try draw.sayCut(w, g.area.x + 1, g.foot, said, g.area.w -| 2, r.dim, r.panel, false);
    if (view.swarm_read != 0) try readModal(app, w, r, g, p);
    switch (app.home.?.swarm_box) {
        .none => {},
        .session => try sessionCard(app, w, r, g, p),
        .confirm => try confirmBox(app, w, r, g),
    }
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
    const lead_at = if (panel == .sessions) null else leadOf(p);
    if (panel == .sessions and rows.n == 0 and room > 0) {
        try draw.sayCut(w, rect.x + 3, rect.y + 1, "n starts one", rect.w -| 6, r.dim, r.panel, false);
    }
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
    if (lit and it.kind != .heading) try bench.say(w, inner_x, y, "▌", r.accent, bg, true);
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
            const mark: []const u8 = if (it.pinned or (lead_at != null and lead_at.? == it.at)) "★ " else "  ";
            try bench.say(w, x, y, mark, r.accent, bg, false);
            x += 2;
            const state_w = cellCount(it.state);
            try bench.say(w, inner_x + inner_w -| (right + state_w + 1), y, it.state, stateInk(r, it.state), bg, false);
            right += state_w + 2;
            try draw.sayCut(w, x, y, it.label, inner_w -| (right + 3), r.text, bg, false);
        },
        .heading => try draw.sayCut(w, x, y, it.label, inner_w -| 2, r.accent, bg, true),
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
    if (at >= rows.n or rows.items[at].kind == .heading) return null;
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
        .heading => {},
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
    var key_list: [14]keybar.Key = undefined;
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

/// Where a made file is. babylon's `home` is a repo's name, which lives in the projects folder; a path
/// stands as it is. A made path that climbs out of the home is none.
fn filePath(buf: []u8, projects: ?[]const u8, p: tickets.Project, file: tickets.MadeFile) ?[]const u8 {
    const home = p.home orelse return null;
    if (std.mem.indexOf(u8, file.path, "..") != null) return null;
    if (home.len > 0 and home[0] == '/') return std.fmt.bufPrint(buf, "{s}/{s}", .{ home, file.path }) catch null;
    const base = projects orelse return null;
    return std.fmt.bufPrint(buf, "{s}/{s}/{s}", .{ base, home, file.path }) catch null;
}

fn readText(app: *App, p: tickets.Project, file: tickets.MadeFile) ?[]u8 {
    var path_buf: [std.fs.max_path_bytes]u8 = undefined;
    const path = filePath(&path_buf, app.projects_dir, p, file) orelse return null;
    return std.Io.Dir.cwd().readFileAlloc(app.io, path, app.gpa, .limited(256 * 1024)) catch null;
}

fn modalKeys(out: *[14]keybar.Key) []keybar.Key {
    out[0] = .{ .key = "esc", .label = "close", .press = "\x1b" };
    out[1] = .{ .key = "j k", .label = "scroll", .press = "j" };
    out[2] = .{ .key = "⏎", .label = "open", .press = "\r" };
    return out[0..3];
}

fn keysOf(app: *const App, out: *[14]keybar.Key) []keybar.Key {
    const view = app.home.?;
    var n: usize = 0;
    const p = projectOf(app);
    switch (view.swarm_box) {
        .session => return sessionBoxKeys(out),
        .confirm => return confirmKeys(out),
        .none => {},
    }
    if (view.swarm_archived) return archivedKeys(out);
    var live_buf: LiveBuf = .{};
    const live = live_buf.fill(app);
    const kind: ?swarm.Kind = if (picked(app, p, live)) |pk| pk.row.kind else null;
    const into = kind != null and kind.? == .folder and !view.swarm_deep;
    const label: []const u8 = switch (kind orelse .need) {
        .file => "open",
        .folder => if (view.swarm_deep) "open" else "step in",
        .session, .agent => "go",
        .need => "ticket",
        .heading => "",
    };
    if (kind != null) {
        out[n] = .{ .key = "⏎", .label = label, .press = "\r" };
        n += 1;
    }
    if (kind != null and !into and (kind.? == .file or kind.? == .folder)) {
        out[n] = .{ .key = "space", .label = "read", .press = " " };
        n += 1;
    }
    if (kind != null and kind.? == .session) {
        const pinned = p.sessions[picked(app, p, live_buf.fill(app)).?.row.at].pinned;
        out[n] = .{ .key = "space", .label = "open", .press = " " };
        out[n + 1] = .{ .key = "r", .label = "name", .press = "r" };
        out[n + 2] = .{ .key = "g", .label = "group", .press = "g" };
        out[n + 3] = .{ .key = "p", .label = if (pinned) "unpin" else "pin", .press = "p" };
        out[n + 4] = .{ .key = "a", .label = "archive", .press = "a" };
        n += 5;
    }
    out[n] = .{ .key = "n", .label = "new session", .press = "n" };
    n += 1;
    out[n] = .{ .key = "A", .label = "archived", .press = "A" };
    n += 1;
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
    const path = filePath(&path_buf, app.projects_dir, p, file) orelse return say(app, "this project has no home to open it from");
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
        .heading => {},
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
    const p = projectOf(app);
    switch (view.swarm_box) {
        .session => return sessionBoxKey(app, p, pressed),
        .confirm => return confirmKey(app, p, pressed),
        .none => {},
    }
    if (view.swarm_archived) return archivedKey(app, p, pressed);
    var live_buf: LiveBuf = .{};
    const live = live_buf.fill(app);
    var rows: swarm.Rows = undefined;
    swarm.rows(&app.board.?, p, live, view.swarm_panel, &rows);
    const pick = view.swarmPick(view.swarm_panel);
    if (isDown(pressed) or isUp(pressed)) {
        if (view.swarm_deep) {
            var ids: [64]usize = undefined;
            const n = if (picked(app, p, live)) |pk| folderFiles(p, pk, &ids) else 0;
            view.swarm_item = if (isDown(pressed)) @min(view.swarm_item + 1, n -| 1) else view.swarm_item -| 1;
        } else {
            const was = pick.*;
            pick.* = if (isDown(pressed)) @min(pick.* + 1, rows.n -| 1) else pick.* -| 1;
            while (pick.* < rows.n and rows.items[pick.*].kind == .heading and pick.* != was) {
                const next = if (isDown(pressed)) pick.* + 1 else pick.* -% 1;
                if (next >= rows.n) {
                    pick.* = was;
                    break;
                }
                pick.* = next;
            }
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
        say(app, "j k move · h l panel · ⏎ go or open · space read a file · n new session · L lead · esc back");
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
    if (anyKey(pressed, &.{"A"})) {
        openArchived(app, p);
        return true;
    }
    if (anyKey(pressed, &.{"n"})) {
        var prompt: menu.Prompt = .{ .what = .why };
        const target = "new:";
        @memcpy(prompt.target[0..target.len], target);
        prompt.target_len = target.len;
        app.prompt = prompt;
        app.normal = false;
        return true;
    }
    if (anyKey(pressed, &.{" "})) {
        if (sessionPick(app, p) != null) view.swarm_box = .session else read(app);
        return true;
    }
    return try sessionKey(app, p, pressed);
}

/// The place in `p.sessions` of the session the pick is on.
fn sessionPick(app: *const App, p: tickets.Project) ?usize {
    var live_buf: LiveBuf = .{};
    const pk = picked(app, p, live_buf.fill(app)) orelse return null;
    return if (pk.row.kind == .session) pk.row.at else null;
}

/// What `babylon session` ids go by: its first characters.
fn shortId(s: tickets.KeptSession) []const u8 {
    return s.id[0..@min(s.id.len, 8)];
}

/// `babylon session ARGS…` run to its end, its words kept in the foot when it fails.
fn sessionDo(app: *App, args: []const []const u8) ?[]u8 {
    var argv: [6][]const u8 = undefined;
    argv[0] = "babylon";
    argv[1] = "session";
    for (args, 0..) |a, i| argv[2 + i] = a;
    const used = argv[0 .. 2 + args.len];
    app.noteSent(used);
    const ran = std.process.run(app.gpa, app.io, .{ .argv = used }) catch {
        say(app, "babylon would not run");
        return null;
    };
    defer app.gpa.free(ran.stderr);
    if (ran.term.success()) return ran.stdout;
    app.gpa.free(ran.stdout);
    say(app, text_mod.clip(std.mem.trim(u8, ran.stderr, " \n"), 120));
    return null;
}

fn sessionDone(app: *App, args: []const []const u8) void {
    if (sessionDo(app, args)) |out| app.gpa.free(out);
}

/// `r` and `g`: a line at the foot for the picked session's name or group, what it has in it.
fn openField(app: *App, s: tickets.KeptSession, what: []const u8, was: []const u8) void {
    var prompt: menu.Prompt = .{ .what = .why };
    const target = std.fmt.bufPrint(&prompt.target, "{s}:{s}", .{ what, shortId(s) }) catch return;
    prompt.target_len = target.len;
    var keep = @min(was.len, 200);
    while (keep < was.len and keep > 0 and was[keep] & 0xC0 == 0x80) keep -= 1;
    @memcpy(prompt.buf[0..keep], was[0..keep]);
    prompt.len = keep;
    app.prompt = prompt;
    app.normal = false;
}

/// Enter on that line: `babylon session name|group ID TEXT`, no TEXT clearing it. False when the
/// line was not one of these.
pub fn sendField(app: *App, prompt: menu.Prompt) bool {
    const item = prompt.item();
    const colon = std.mem.indexOfScalar(u8, item, ':') orelse return false;
    const verb = item[0..colon];
    if (std.mem.eql(u8, verb, "new")) {
        app.endWords();
        const name = std.mem.trim(u8, prompt.text(), " ");
        const project_name = projectOf(app).name;
        const out = (if (name.len == 0)
            sessionDo(app, &.{ "new", project_name })
        else
            sessionDo(app, &.{ "new", project_name, "--name", name })) orelse return true;
        defer app.gpa.free(out);
        // babylon opens the window detached and says its pane: `a Claude started in ID in pane %N`
        const said = " in pane %";
        const at = std.mem.indexOf(u8, out, said) orelse return true;
        const digits = std.mem.sliceTo(out[at + said.len ..], '\n');
        const n = std.fmt.parseInt(u32, std.mem.trim(u8, digits, " "), 10) catch return true;
        app.send(.ignore, "switch-client -t '%{d}'", .{n}) catch {};
        return true;
    }
    if (!std.mem.eql(u8, verb, "name") and !std.mem.eql(u8, verb, "group")) return false;
    app.endWords();
    if (prompt.len == 0) sessionDone(app, &.{ verb, item[colon + 1 ..] }) else sessionDone(app, &.{ verb, item[colon + 1 ..], prompt.text() });
    return true;
}

/// `r` `g` `p` `a` on the picked session.
fn sessionKey(app: *App, p: tickets.Project, pressed: []const u8) !bool {
    const s = p.sessions[sessionPick(app, p) orelse return false];
    if (anyKey(pressed, &.{"r"})) {
        openField(app, s, "name", s.name);
    } else if (anyKey(pressed, &.{"g"})) {
        openField(app, s, "group", s.group);
    } else if (anyKey(pressed, &.{"p"})) {
        sessionDone(app, &.{ if (s.pinned) "unpin" else "pin", shortId(s) });
    } else if (anyKey(pressed, &.{"a"})) {
        sessionDone(app, &.{ "archive", shortId(s) });
    } else return false;
    return true;
}

fn sessionBoxKeys(out: *[14]keybar.Key) []keybar.Key {
    out[0] = .{ .key = "⏎", .label = "go", .press = "\r" };
    out[1] = .{ .key = "r", .label = "name", .press = "r" };
    out[2] = .{ .key = "g", .label = "group", .press = "g" };
    out[3] = .{ .key = "p", .label = "pin", .press = "p" };
    out[4] = .{ .key = "a", .label = "archive", .press = "a" };
    out[5] = .{ .key = "esc", .label = "close", .press = "\x1b" };
    return out[0..6];
}

fn sessionBoxKey(app: *App, p: tickets.Project, pressed: []const u8) !bool {
    const view = &app.home.?;
    const at = sessionPick(app, p) orelse {
        view.swarm_box = .none;
        return true;
    };
    if (anyKey(pressed, &.{ "\x1b", "q", " " })) {
        view.swarm_box = .none;
    } else if (isOpen(pressed)) {
        view.swarm_box = .none;
        try goSession(app, p, at);
    } else {
        view.swarm_box = .none;
        if (!try sessionKey(app, p, pressed)) view.swarm_box = .session;
    }
    return true;
}

fn confirmKeys(out: *[14]keybar.Key) []keybar.Key {
    out[0] = .{ .key = "⏎", .label = "delete it", .press = "\r" };
    out[1] = .{ .key = "esc", .label = "keep it", .press = "\x1b" };
    return out[0..2];
}

fn archivedKeys(out: *[14]keybar.Key) []keybar.Key {
    out[0] = .{ .key = "u", .label = "unarchive", .press = "u" };
    out[1] = .{ .key = "D", .label = "delete", .press = "D" };
    out[2] = .{ .key = "j k", .label = "move", .press = "j" };
    out[3] = .{ .key = "esc", .label = "back", .press = "\x1b" };
    return out[0..4];
}

const Archived = struct { id: []const u8, text: []const u8 };

/// The archived session on line `at` of what `babylon session list --archived` printed.
fn archivedAt(app: *const App, at: usize) ?Archived {
    var lines = std.mem.splitScalar(u8, app.kept_arch[0..app.kept_arch_len], '\n');
    var i: usize = 0;
    while (lines.next()) |line| {
        if (line.len == 0) continue;
        if (i == at) {
            const gap = std.mem.indexOfScalar(u8, line, ' ') orelse line.len;
            return .{ .id = line[0..gap], .text = std.mem.trim(u8, line[gap..], " ") };
        }
        i += 1;
    }
    return null;
}

fn archivedCount(app: *const App) usize {
    var n: usize = 0;
    while (archivedAt(app, n) != null) n += 1;
    return n;
}

fn fetchArchived(app: *App, p: tickets.Project) void {
    const out = sessionDo(app, &.{ "list", p.name, "--archived" }) orelse return;
    defer app.gpa.free(out);
    var n = @min(out.len, app.kept_arch.len);
    while (n < out.len and n > 0 and out[n - 1] != '\n') n -= 1;
    @memcpy(app.kept_arch[0..n], out[0..n]);
    app.kept_arch_len = n;
}

/// `A`: the sessions panel lists the archived ones, or goes back to the kept.
fn openArchived(app: *App, p: tickets.Project) void {
    const view = &app.home.?;
    if (view.swarm_archived) {
        view.swarm_archived = false;
        return;
    }
    fetchArchived(app, p);
    view.swarm_archived = true;
    view.swarm_arch = 0;
    view.swarm_panel = .sessions;
}

fn archivedKey(app: *App, p: tickets.Project, pressed: []const u8) !bool {
    const view = &app.home.?;
    if (isDown(pressed)) view.swarm_arch = @min(view.swarm_arch + 1, archivedCount(app) -| 1);
    if (isUp(pressed)) view.swarm_arch -|= 1;
    if (anyKey(pressed, &.{ "\x1b", "q", "A", "h", "\x1b[D" })) view.swarm_archived = false;
    if (anyKey(pressed, &.{"u"})) if (archivedAt(app, view.swarm_arch)) |a| {
        var id: [8]u8 = undefined;
        const short = a.id[0..@min(a.id.len, id.len)];
        @memcpy(id[0..short.len], short);
        sessionDone(app, &.{ "unarchive", id[0..short.len] });
        fetchArchived(app, p);
        view.swarm_arch = @min(view.swarm_arch, archivedCount(app) -| 1);
    };
    if (anyKey(pressed, &.{"D"}) and archivedAt(app, view.swarm_arch) != null) view.swarm_box = .confirm;
    return true;
}

fn confirmKey(app: *App, p: tickets.Project, pressed: []const u8) !bool {
    const view = &app.home.?;
    if (isOpen(pressed)) {
        view.swarm_box = .none;
        if (archivedAt(app, view.swarm_arch)) |a| {
            var id: [8]u8 = undefined;
            const short = a.id[0..@min(a.id.len, id.len)];
            @memcpy(id[0..short.len], short);
            sessionDone(app, &.{ "delete", id[0..short.len] });
            fetchArchived(app, p);
            view.swarm_arch = @min(view.swarm_arch, archivedCount(app) -| 1);
        }
    } else if (anyKey(pressed, &.{ "\x1b", "q", "n" })) view.swarm_box = .none;
    return true;
}

fn archivedBox(app: *App, w: *Writer, r: theme.Roles, rect: Rect, view: model.HomeView) !void {
    const focused = view.swarm_panel == .sessions;
    try draw_making.frameBox(w, r, rect, if (focused) r.text else r.dim);
    try draw.sayCut(w, rect.x + 2, rect.y, " archived ", rect.w -| 4, r.accent, r.panel, true);
    const n = archivedCount(app);
    var count: [32]u8 = undefined;
    const said = std.fmt.bufPrint(&count, " {d} ", .{n}) catch "";
    try bench.say(w, rect.x + rect.w -| (cellCount(said) + 2), rect.y, said, if (n == 0) r.dim else r.text, r.panel, false);
    const room: usize = rect.h - 2;
    const top = std.math.sub(usize, view.swarm_arch + 1, room) catch 0;
    if (n == 0) try bench.say(w, rect.x + 2, rect.y + 1, "none archived", r.dim, r.panel, false);
    for (0..room) |k| {
        const a = archivedAt(app, top + k) orelse break;
        const y = rect.y + 1 + @as(u16, @intCast(k));
        const lit = focused and view.swarm_arch == top + k;
        const bg = if (lit) r.raised else r.panel;
        try bench.fill(w, rect.x + 1, y, rect.w -| 2, bg);
        if (lit) try bench.say(w, rect.x + 1, y, "▌", r.accent, bg, true);
        try draw.sayCut(w, rect.x + 3, y, a.text, rect.w -| 5, r.dim, bg, false);
    }
}

fn boxRect(g: Geo, h: u16) Rect {
    const w: u16 = @min(g.area.w -| 4, 64);
    return .{ .x = g.area.x + (g.area.w -| w) / 2, .y = g.area.y + (g.area.h -| h) / 2, .w = w, .h = h };
}

const session_box_h = 12;

fn sessionCard(app: *App, w: *Writer, r: theme.Roles, g: Geo, p: tickets.Project) !void {
    const view = &app.home.?;
    const at = sessionPick(app, p) orelse {
        view.swarm_box = .none;
        return;
    };
    const s = p.sessions[at];
    const rect = boxRect(g, session_box_h);
    app.grab.cover();
    try bench.window(w, r, rect.x, rect.y, rect.w, rect.h, swarm.sessionName(s), null, true);
    const room = rect.w -| 4;
    var line: [300]u8 = undefined;
    var age_buf: [8]u8 = undefined;
    const state = if (s.state.len > 0) s.state else "stopped";
    var goal: [300]u8 = undefined;
    var next: [300]u8 = undefined;
    var lines: [6][]const u8 = undefined;
    var n: usize = 0;
    for ([_][]const u8{
        std.fmt.bufPrint(&line, "{s}{s}", .{ if (s.pinned) "★ pinned  " else "", state }) catch "",
        std.fmt.bufPrint(line[100..], "group  {s}", .{if (s.group.len > 0) s.group else "none"}) catch "",
        std.fmt.bufPrint(line[150..], "cwd    {s}", .{s.cwd}) catch "",
        std.fmt.bufPrint(line[250..], "last   {s} ago", .{ageOf(&age_buf, app, s.last_at)}) catch "",
        // Clipped to fit the buffer so a long goal or next is cut at the card's edge, not dropped.
        if (s.goal.len > 0) std.fmt.bufPrint(&goal, "goal   {s}", .{s.goal[0..@min(s.goal.len, 280)]}) catch "" else "",
        if (s.next.len > 0) std.fmt.bufPrint(&next, "next   {s}", .{s.next[0..@min(s.next.len, 280)]}) catch "" else "",
    }, 0..) |text, k| {
        if (k < 4 or text.len > 0) {
            lines[n] = text;
            n += 1;
        }
    }
    for (lines[0..n], 0..) |text, k| try draw.sayCut(w, rect.x + 2, rect.y + 1 + @as(u16, @intCast(k)), text, room, if (k == 0) stateInk(r, state) else r.text, r.panel, false);
    try draw.sayCut(w, rect.x + 2, rect.y + rect.h - 4, if (swarm.paneNumber(s.pane) != 0) "⏎ goes to its pane" else "⏎ resumes it in a new window", room, r.dim, r.panel, false);
    var key_list: [14]keybar.Key = undefined;
    var buf: [200]u8 = undefined;
    try draw.sayCut(w, rect.x + 2, rect.y + rect.h - 2, keybar.write(&buf, "", sessionBoxKeys(&key_list)), room, r.dim, r.panel, false);
}

fn confirmBox(app: *App, w: *Writer, r: theme.Roles, g: Geo) !void {
    const view = &app.home.?;
    const a = archivedAt(app, view.swarm_arch) orelse {
        view.swarm_box = .none;
        return;
    };
    const rect = boxRect(g, 7);
    app.grab.cover();
    try bench.window(w, r, rect.x, rect.y, rect.w, rect.h, "delete this session?", null, true);
    const room = rect.w -| 4;
    try draw.sayCut(w, rect.x + 2, rect.y + 1, a.text, room, r.text, r.panel, true);
    try draw.sayCut(w, rect.x + 2, rect.y + 2, "babylon forgets it: its name, group and pin.", room, r.text, r.panel, false);
    try draw.sayCut(w, rect.x + 2, rect.y + 3, "Claude Code keeps its transcript.", room, r.dim, r.panel, false);
    var key_list: [14]keybar.Key = undefined;
    var buf: [200]u8 = undefined;
    try draw.sayCut(w, rect.x + 2, rect.y + rect.h - 2, keybar.write(&buf, "", confirmKeys(&key_list)), room, r.dim, r.panel, false);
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
            var key_list: [14]keybar.Key = undefined;
            const press = keybar.pressAt("", modalKeys(&key_list), m.x - rect.x - 2) orelse return;
            _ = try key(app, press);
        }
        return;
    }
    if (view.swarm_box != .none) {
        const rect = boxRect(g, if (view.swarm_box == .session) session_box_h else 7);
        if (!inside(rect, m.x, m.y)) {
            view.swarm_box = .none;
            return;
        }
        if (m.y == rect.y + rect.h - 2 and m.x >= rect.x + 2) {
            var key_list: [14]keybar.Key = undefined;
            const press = keybar.pressAt("", if (view.swarm_box == .session) sessionBoxKeys(&key_list) else confirmKeys(&key_list), m.x - rect.x - 2) orelse return;
            _ = try key(app, press);
        }
        return;
    }
    if (m.y == g.foot) {
        if (m.x < g.area.x + 1) return;
        var key_list: [14]keybar.Key = undefined;
        const press = keybar.pressAt("", keysOf(app, &key_list), m.x - g.area.x - 1) orelse return;
        _ = try key(app, press);
        return;
    }
    const p = projectOf(app);
    var live_buf: LiveBuf = .{};
    const live = live_buf.fill(app);
    if (view.swarm_archived and inside(g.sessions, m.x, m.y)) {
        const rect = g.sessions;
        view.swarm_panel = .sessions;
        if (m.y == rect.y) {
            if (m.x + 18 >= rect.x + rect.w) _ = try key(app, "A");
        } else if (m.y + 1 < rect.y + rect.h) {
            const room: usize = rect.h - 2;
            const top = std.math.sub(usize, view.swarm_arch + 1, room) catch 0;
            const at = top + (m.y - rect.y - 1);
            if (at < archivedCount(app)) view.swarm_arch = at;
        }
        return;
    }
    for (swarm.panels) |panel| {
        const rect = g.panel(panel);
        if (!inside(rect, m.x, m.y)) continue;
        if (panel == .sessions and m.y == rect.y and m.x + 18 >= rect.x + rect.w) {
            _ = try key(app, "A");
            return;
        }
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
        if (rows.items[at].kind == .heading) return;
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
        .session, .agent, .need, .heading => {},
    }
}

test "a file's name with a quote or a dollar is not opened" {
    try std.testing.expect(plainPath("/home/a/proj/findings/matomo/a-b.md"));
    try std.testing.expect(!plainPath("/home/a/a b.md"));
    try std.testing.expect(!plainPath("/home/a/$(x).md"));
    try std.testing.expect(!plainPath("/home/a/it's.md"));
}

test "a made file is under the projects folder, a path home stands, and one climbing out is none" {
    var buf: [256]u8 = undefined;
    const repo: tickets.Project = .{ .name = "b", .home = "research" };
    const file: tickets.MadeFile = .{ .path = "findings/a.md" };
    try std.testing.expectEqualStrings("/srv/code/research/findings/a.md", filePath(&buf, "/srv/code", repo, file).?);
    const abs: tickets.Project = .{ .name = "b", .home = "/srv/b" };
    try std.testing.expectEqualStrings("/srv/b/findings/a.md", filePath(&buf, "/srv/code", abs, file).?);
    try std.testing.expect(filePath(&buf, "/srv/code", repo, .{ .path = "../x.md" }) == null);
}
