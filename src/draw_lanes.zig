//! Want's body for a project on lanes: every lane a column side by side, each a box with its head,
//! stop line, fix slot and dense cards; the fixes lane pinned at the left, the unplaced work and
//! a project on next as columns after the lanes, and the picked item's detail under them.
const std = @import("std");
const theme = @import("theme.zig");
const color = @import("color.zig");
const bench = @import("parts.zig");
const app_mod = @import("app.zig");
const tickets = @import("board.zig");
const tabs = @import("tabs.zig");
const sheets = @import("plan.zig");
const draw = @import("draw.zig");
const lane_ctl = @import("lane_ctl.zig");
const text_mod = @import("text.zig");
const App = app_mod.App;
const Writer = std.Io.Writer;
const Lane = tickets.Lane;
const LaneItem = tickets.LaneItem;

/// A lane's width, and a narrower screen's wider one: fewer lanes fit, so each reads better.
const lane_w = 39;
const lane_w_narrow = 44;
const narrow_below = 150;
/// The fixes lane's width while it holds nothing.
const clean_w = 14;
const gap = 1;
pub const max_cols = 32;

pub const ColKind = enum { lane, next, place };
/// `at` is the lane or project it draws; `idx` is its place among the columns, the pick's `lane`.
pub const Col = struct { kind: ColKind, at: usize, idx: usize, x: usize, w: usize };

pub const Geo = struct {
    cols: [max_cols]Col = undefined,
    n: usize = 0,
    /// The row the lanes' boxes start on, and their height.
    top: usize = 0,
    h: usize = 0,
    /// The detail band: its first row and height; none when the frame is too short.
    band_y: usize = 0,
    band_h: usize = 0,
    x: usize = 0,
    w: usize = 0,
    y: usize = 0,
    /// How many columns the frame holds in all, and the first and last shown of them.
    all: usize = 0,
    first: usize = 0,
    after: usize = 0,

    fn add(g: *Geo, col: Col) void {
        if (g.n < g.cols.len) {
            g.cols[g.n] = col;
            g.n += 1;
        }
    }
};

/// Whether the plan shows the lanes board: Want's tab, not gone into a thing, with lanes sent. A
/// project moves to lanes by the human's switch, so a board with none keeps Want as it was.
pub fn on(app: *const App) bool {
    const view = app.home orelse return false;
    const b = if (app.board) |*b| b else return false;
    if (view.tab != .want or view.deep) return false;
    return b.planLanes().len > 0;
}

fn laneW(width: usize) usize {
    return if (width < narrow_below) lane_w_narrow else lane_w;
}

fn colWidth(lanes: []const Lane, kind: ColKind, at: usize, width: usize) usize {
    if (kind == .lane and lanes[at].fixes and lanes[at].items.len + lanes[at].fix.len == 0) return clean_w;
    return laneW(width);
}

/// The projects not on lanes that have a next list: each is a column after the lanes.
fn nextProjects(b: *const tickets.Board, out: []usize) usize {
    var n: usize = 0;
    const given = b.plan() orelse return 0;
    for (b.projects(), 0..) |pr, i| {
        if (pr.inLanes() or pr.kept() or pr.repos.len == 0) continue;
        if (nextOf(given, pr, null) == 0) continue;
        if (n < out.len) {
            out[n] = i;
            n += 1;
        }
    }
    return n;
}

fn nextOf(given: *const tickets.Plan, pr: tickets.Project, nth: ?usize) usize {
    var seen: usize = 0;
    for (given.next) |item| {
        const repo = item.repo orelse continue;
        const mine = for (pr.repos) |r| {
            if (std.mem.eql(u8, r, repo)) break true;
        } else false;
        if (!mine) continue;
        if (nth) |want| if (seen == want) return item.ticket;
        seen += 1;
    }
    return if (nth == null) seen else 0;
}

/// A row of the to-place column: what no lane or next column holds, so that every item babylon
/// sends is in one place. `id` is what opening it opens.
pub const PlaceKind = enum { unplaced, idea, backlog, todo, parked, loose_next };
pub const PlaceRow = struct { kind: PlaceKind, id: u32, text: []const u8, repo: []const u8 };

const place_kinds = std.enums.values(PlaceKind);
const place_heads = [place_kinds.len][]const u8{ "unplaced · in no lane", "ideas", "backlog", "todo, not in next", "parked", "next, in no column" };

const PlaceCounts = struct {
    n: [place_kinds.len]usize,

    fn total(c: PlaceCounts) usize {
        var t: usize = 0;
        for (c.n) |k| t += k;
        return t;
    }

    fn start(c: PlaceCounts, group: usize) usize {
        var t: usize = 0;
        for (c.n[0..group]) |k| t += k;
        return t;
    }

    /// The body line row `r` is on: line 0 heads the unplaced, and every later group that holds
    /// anything has its own heading line.
    fn lineOf(c: PlaceCounts, r: usize) usize {
        var line = r + 1;
        for (1..place_kinds.len) |g| line += @intFromBool(c.n[g] > 0 and r >= c.start(g));
        return line;
    }

    /// The body line the heading of `group` is on.
    fn headLine(c: PlaceCounts, group: usize) usize {
        return c.lineOf(c.start(group)) -| 1;
    }

    fn rowAtLine(c: PlaceCounts, line: usize) ?usize {
        for (0..c.total()) |r| if (c.lineOf(r) == line) return r;
        return null;
    }
};

fn placeCounts(b: *const tickets.Board) PlaceCounts {
    var c: PlaceCounts = .{ .n = @splat(0) };
    const given = b.plan() orelse return c;
    for (given.unplaced.map.values()) |list| c.n[0] += list.len;
    c.n[1] = given.ideas.len;
    c.n[2] = b.backlog().len;
    for (3..place_kinds.len) |g| c.n[g] = scan(b, g, std.math.maxInt(usize)).n;
    return c;
}

fn inUnplaced(given: *const tickets.Plan, id: u32) bool {
    for (given.unplaced.map.values()) |list| for (list) |u| if (u.ticket == id) return true;
    return false;
}

fn shownOnBoard(b: *const tickets.Board, given: *const tickets.Plan, id: u32) bool {
    return b.laneOf(id) != null or inUnplaced(given, id);
}

fn inNowOrNext(given: *const tickets.Plan, id: u32) bool {
    for (given.next) |item| if (item.ticket == id) return true;
    for (given.now) |item| if (item.ticket == id) return true;
    return false;
}

/// Whether next's `item` is in a column of a project on next.
fn inNextColumn(b: *const tickets.Board, item: tickets.Next) bool {
    const repo = item.repo orelse return false;
    var cols: [8]usize = undefined;
    const n = nextProjects(b, &cols);
    for (cols[0..n]) |i| for (b.projects()[i].repos) |r| if (std.mem.eql(u8, r, repo)) return true;
    return false;
}

/// The `want`th row of group `group` (todo, parked or loose next) and how many the group holds:
/// the todo and parked tickets and next items that no lane, unplaced list or next column shows.
fn scan(b: *const tickets.Board, group: usize, want: usize) struct { n: usize, row: ?PlaceRow } {
    const given = b.plan() orelse return .{ .n = 0, .row = null };
    var n: usize = 0;
    var found: ?PlaceRow = null;
    const kind = place_kinds[group];
    if (kind == .loose_next) {
        for (given.next) |item| {
            if (inNextColumn(b, item) or shownOnBoard(b, given, item.ticket)) continue;
            if (n == want) found = .{ .kind = kind, .id = item.ticket, .text = item.name(), .repo = item.repo orelse "" };
            n += 1;
        }
    } else for (b.cards()) |*card| {
        if (card.isEpic() or shownOnBoard(b, given, card.id)) continue;
        const mine = if (kind == .parked) card.parked != null and !inNowOrNext(given, card.id) else card.status == .todo and card.parked == null and !inNowOrNext(given, card.id);
        if (!mine) continue;
        if (n == want) found = .{ .kind = kind, .id = card.id, .text = card.name(), .repo = card.repo orelse "" };
        n += 1;
    }
    return .{ .n = n, .row = found };
}

fn placeRow(b: *const tickets.Board, r: usize) ?PlaceRow {
    const given = b.plan() orelse return null;
    var left = r;
    for (given.unplaced.map.keys(), given.unplaced.map.values()) |repo, list| {
        if (left < list.len) return .{ .kind = .unplaced, .id = list[left].ticket, .text = list[left].short orelse list[left].title, .repo = repo };
        left -= list.len;
    }
    if (left < given.ideas.len) return .{ .kind = .idea, .id = given.ideas[left].epic, .text = given.ideas[left].name(), .repo = "" };
    left -= given.ideas.len;
    const backlog = b.backlog();
    if (left < backlog.len) return .{ .kind = .backlog, .id = backlog[left].id, .text = backlog[left].name(), .repo = backlog[left].repo orelse "" };
    left -= backlog.len;
    for (3..place_kinds.len) |g| {
        const found = scan(b, g, left);
        if (found.row) |row| return row;
        left -= found.n;
    }
    return null;
}

/// The `nth` ticket of project `pr`'s next list, as its place in the board's whole next.
fn nextIndex(given: *const tickets.Plan, pr: tickets.Project, nth: usize) ?usize {
    var seen: usize = 0;
    for (given.next, 0..) |item, at| {
        const repo = item.repo orelse continue;
        const mine = for (pr.repos) |r| {
            if (std.mem.eql(u8, r, repo)) break true;
        } else false;
        if (!mine) continue;
        if (seen == nth) return at;
        seen += 1;
    }
    return null;
}

/// The column the pick is in, if it is a real one.
fn pickedCol(b: *const tickets.Board, pick: sheets.LanePick) ?Col {
    var cols: [max_cols]Col = undefined;
    const n = columns(b, 0, &cols);
    return if (pick.lane < n) cols[pick.lane] else null;
}

/// The place in the board's whole next that the pick is on, when it is a row of a next column.
pub fn nextAtPick(app: *const App, pick: sheets.LanePick) ?usize {
    const b = &app.board.?;
    const col = pickedCol(b, pick) orelse return null;
    if (col.kind != .next or pick.index == 0) return null;
    return nextIndex(b.plan().?, b.projects()[col.at], pick.index - 1);
}

/// The to-place row the pick is on.
pub fn placeAtPick(app: *const App, pick: sheets.LanePick) ?PlaceRow {
    const b = &app.board.?;
    const col = pickedCol(b, pick) orelse return null;
    if (col.kind != .place or pick.index == 0) return null;
    return placeRow(b, pick.index - 1);
}

/// What opening the pick opens: a lane's goal at its head, a card, a next row or a to-place row;
/// null on the head of a next or to-place column.
pub fn opens(app: *const App, pick: sheets.LanePick) ?u32 {
    const b = &app.board.?;
    const col = pickedCol(b, pick) orelse return null;
    return switch (col.kind) {
        .lane => sheets.laneOpens(b.planLanes()[col.at], pick.index),
        .next => if (nextAtPick(app, pick)) |at| b.plan().?.next[at].ticket else null,
        .place => if (placeAtPick(app, pick)) |row| row.id else null,
    };
}

/// Every column of the board in pick order (the lanes, the next lists, then to place), each with
/// the width it has at `width`; none past `max_cols`.
fn columns(b: *const tickets.Board, width: usize, cols: *[max_cols]Col) usize {
    const lanes = b.planLanes();
    var n: usize = 0;
    for (0..lanes.len) |i| {
        if (n == cols.len) return n;
        cols[n] = .{ .kind = .lane, .at = i, .idx = n, .x = 0, .w = colWidth(lanes, .lane, i, width) };
        n += 1;
    }
    var projects: [8]usize = undefined;
    for (projects[0..nextProjects(b, &projects)]) |p| {
        if (n == cols.len) return n;
        cols[n] = .{ .kind = .next, .at = p, .idx = n, .x = 0, .w = laneW(width) };
        n += 1;
    }
    if (n < cols.len) {
        cols[n] = .{ .kind = .place, .at = 0, .idx = n, .x = 0, .w = laneW(width) };
        n += 1;
    }
    return n;
}

/// How many places each column has to pick, its head and then its rows: the shape the pick is
/// kept to in `plan.zig`.
pub fn spans(b: *const tickets.Board, out: *[max_cols]usize) []usize {
    var cols: [max_cols]Col = undefined;
    const n = columns(b, 0, &cols);
    for (cols[0..n], 0..) |col, i| out[i] = switch (col.kind) {
        .lane => sheets.laneSpan(b.planLanes()[col.at]),
        .next => 1 + nextOf(b.plan().?, b.projects()[col.at], null),
        .place => 1 + placeCounts(b).total(),
    };
    return out[0..n];
}

/// Where the columns go in the frame's interior `area`, the pick's column kept in view by
/// scrolling whole columns. Nothing but moving the pick to a column past the edge scrolls them.
pub fn geo(app: *const App, area: sheets.Rect, pick: sheets.LanePick) Geo {
    const b = &app.board.?;
    const lanes = b.planLanes();
    var g: Geo = .{ .x = area.x, .y = area.y, .w = area.w };
    const width: usize = area.w;
    const band: usize = if (width < narrow_below) 13 else 14;
    g.band_h = if (area.h >= band + 12) band else 0;
    g.top = area.y + 1;
    g.band_y = area.y + area.h - g.band_h;
    g.h = (if (g.band_h > 0) g.band_y -| 1 else area.y + area.h) -| g.top;

    var cols: [max_cols]Col = undefined;
    const n = columns(b, width, &cols);
    g.all = n;

    const pinned: usize = if (lanes.len > 0 and lanes[0].fixes) 1 else 0;
    var first: usize = pinned;
    while (true) {
        var x: usize = area.x + 1;
        var seen_pick = false;
        for (cols[0..n], 0..) |col, i| {
            if (i >= pinned and i < first) continue;
            if (x + col.w > area.x + width) break;
            x += col.w + gap;
            if (col.idx == pick.lane) seen_pick = true;
        }
        if (seen_pick or first + 1 >= n) break;
        first += 1;
    }
    g.first = first;
    var x: usize = area.x + 1;
    for (cols[0..n], 0..) |col, i| {
        if (i >= pinned and i < first) continue;
        if (x + col.w > area.x + width) break;
        var c = col;
        c.x = x;
        g.add(c);
        x += col.w + gap;
        g.after = i + 1;
    }
    return g;
}

const Mark = struct { glyph: []const u8, ink: color.RGB };

fn roleMark(r: theme.Roles, role: []const u8) Mark {
    const is = std.mem.eql;
    if (is(u8, role, "build")) return .{ .glyph = "◐", .ink = r.building };
    if (is(u8, role, "prepare")) return .{ .glyph = "◔", .ink = r.building };
    if (is(u8, role, "fix")) return .{ .glyph = "◬", .ink = r.failed };
    if (is(u8, role, "held")) return .{ .glyph = "⊘", .ink = r.dim };
    if (is(u8, role, "landed")) return .{ .glyph = "●", .ink = r.landed };
    if (is(u8, role, "waiting")) return .{ .glyph = "○", .ink = r.queued };
    return .{ .glyph = "◒", .ink = r.checking };
}

fn doingWords(item: LaneItem, buf: []u8) []const u8 {
    const is = std.mem.eql;
    if (is(u8, item.role, "held")) return std.fmt.bufPrint(buf, "held: {s}", .{item.why}) catch "held";
    if (item.stage) |stage| if (stage.len > 0) return stage;
    if (is(u8, item.role, "build")) return "building";
    if (is(u8, item.role, "prepare")) return "preparing";
    if (is(u8, item.role, "fix")) return "fixing";
    if (is(u8, item.role, "waiting")) return "waiting";
    if (is(u8, item.role, "landed")) return "landed";
    return "in review";
}

fn laneName(lanes: []const Lane, goal: u32) []const u8 {
    for (lanes) |lane| if (lane.goal == goal) return lane.name();
    return "";
}

const Extra = struct { text: []const u8, ink: enum { wait, seam, dim }, other: ?usize = null };

fn laneIndex(lanes: []const Lane, goal: u32) ?usize {
    for (lanes, 0..) |lane, i| if (lane.goal == goal) return i;
    return null;
}

/// The triangle of a link line: it points toward the lane at the other end.
fn toward(lane_i: usize, other: ?usize) []const u8 {
    return if ((other orelse lane_i) < lane_i) "◂" else "▸";
}

/// The `k`th line under a card's two: a wait on another lane, one waiting on it, a seam, or the
/// note that its files are unknown; null past the last.
fn extraLine(lanes: []const Lane, lane_i: usize, item: LaneItem, k: usize, buf: []u8) ?Extra {
    var at: usize = 0;
    for (item.waits_on) |wait| {
        const other = laneIndex(lanes, wait.goal);
        if (at == k) return .{ .text = std.fmt.bufPrint(buf, "{s} waits #{d} ◆ {s}", .{ toward(lane_i, other), wait.ticket, laneName(lanes, wait.goal) }) catch "", .ink = .wait, .other = other };
        at += 1;
    }
    for (lanes, 0..) |lane, li| {
        if (li == lane_i) continue;
        for ([2][]LaneItem{ lane.fix, lane.items }) |part| for (part) |other| for (other.waits_on) |wait| {
            if (wait.ticket != item.ticket) continue;
            if (at == k) return .{ .text = std.fmt.bufPrint(buf, "{s} #{d} waits on it ◆ {s}", .{ toward(lane_i, li), other.ticket, lane.name() }) catch "", .ink = .dim, .other = li };
            at += 1;
        };
    }
    for (item.seams) |seam| {
        if (at == k) {
            const file: []const u8 = if (seam.files.len > 0) seam.files[0] else "";
            if (seam.files.len > 1) return .{ .text = std.fmt.bufPrint(buf, "⚠ seam #{d} {s} +{d}", .{ seam.ticket, file, seam.files.len - 1 }) catch "", .ink = .seam };
            return .{ .text = std.fmt.bufPrint(buf, "⚠ seam #{d} {s}", .{ seam.ticket, file }) catch "", .ink = .seam };
        }
        at += 1;
    }
    if (item.files_unknown and at == k) return .{ .text = "? files unknown", .ink = .dim };
    return null;
}

fn cardHeight(lanes: []const Lane, lane_i: usize, item: LaneItem) usize {
    var buf: [160]u8 = undefined;
    var k: usize = 0;
    while (extraLine(lanes, lane_i, item, k, &buf) != null) k += 1;
    return 2 + k;
}

fn flat(lane: Lane) bool {
    return lane.fixes;
}

/// Where place `index` (1 and up) of lane `lane_i` is in its box's body, counted from the body's
/// first row, and how many rows it takes.
fn place(lanes: []const Lane, lane_i: usize, index: usize) struct { off: usize, h: usize } {
    const lane = lanes[lane_i];
    var off: usize = if (flat(lane)) 0 else 2;
    var at: usize = 1;
    for (lane.fix) |item| {
        const h = cardHeight(lanes, lane_i, item);
        if (at == index) return .{ .off = off, .h = h };
        off += h;
        at += 1;
    }
    if (!flat(lane)) off += 1;
    for (lane.items) |item| {
        const h = cardHeight(lanes, lane_i, item);
        if (at == index) return .{ .off = off, .h = h };
        off += h;
        at += 1;
        if (lane.stop_after == item.ticket) off += 1;
    }
    return .{ .off = off, .h = 0 };
}

/// How far a lane's body is scrolled so its pick shows: none unless the pick is lower than the body.
fn bodyTop(lanes: []const Lane, pick: sheets.LanePick, lane_i: usize, body: usize) usize {
    if (pick.lane != lane_i or pick.index == 0) return 0;
    const at = place(lanes, lane_i, pick.index);
    return (at.off + at.h) -| body;
}

fn laneProject(app: *const App) []const u8 {
    const b = &app.board.?;
    for (b.projects()) |pr| if (pr.inLanes() and !pr.computer) return pr.name;
    return "";
}

fn percent(landed: u32, total: u32) u32 {
    return if (total == 0) 0 else landed * 100 / total;
}

/// The lanes board in the frame's interior `area`.
pub fn paint(app: *App, w: *Writer, r: theme.Roles, area: sheets.Rect) !void {
    const view = app.home.?;
    const b = &app.board.?;
    const lanes = b.planLanes();
    var span_buf: [max_cols]usize = undefined;
    const pick = sheets.laneKept(spans(b, &span_buf), view.lanePick());
    const g = geo(app, area, pick);
    const focused = !app.columnFocused();
    for (area.y..area.y + area.h) |yy| try bench.fill(w, area.x, yy, area.w, r.panel);

    var head: [160]u8 = undefined;
    const said = if (lanes.len == 0)
        "on next"
    else
        std.fmt.bufPrint(&head, "{s} · on lanes · {d} lanes", .{ laneProject(app), lanes.len }) catch "";
    try draw.sayCut(w, area.x + 1, area.y, said, area.w -| 2, r.text, r.panel, false);
    var range: [64]u8 = undefined;
    var lo: usize = lanes.len;
    var hi: usize = 0;
    for (g.cols[0..g.n]) |col| if (col.kind == .lane) {
        lo = @min(lo, col.at);
        hi = @max(hi, col.at);
    };
    var more_buf: [96]u8 = undefined;
    var range_said: []const u8 = "";
    if (lanes.len > 0) {
        const ranged = std.fmt.bufPrint(&range, "lanes {d}–{d} of {d}{s}", .{ lo + 1, hi + 1, lanes.len, if (g.after < g.all) moreWords(app, g, &more_buf) else "" }) catch "";
        range_said = ranged;
        try bench.say(w, area.x + area.w -| 1 -| text_mod.cells(ranged), area.y, ranged, r.dim, r.panel, false);
    }

    for (g.cols[0..g.n]) |col| switch (col.kind) {
        .lane => try paintLane(app, w, r, g, col, lanes, pick, focused),
        .next => try paintNext(app, w, r, g, col, pick, focused),
        .place => try paintPlace(app, w, r, g, col, pick, focused),
    };
    if (g.band_h > 0) {
        if (pick.lane < lanes.len) try paintBand(app, w, r, g, lanes, pick) else try paintSideBand(app, w, r, g, pick);
    }
    if (lanes.len > 0) {
        try paintGutters(w, r, g, lanes, pick);
        var link: [96]u8 = undefined;
        if (offscreenLink(lanes, g, pick, &link)) |named| {
            const from = area.x + 4 + text_mod.cells(said);
            const to = area.x + area.w -| 2 -| text_mod.cells(range_said);
            if (to > from) try draw.sayCut(w, from, area.y, named, to - from, r.dim, r.panel, false);
        }
    }
    if (app.drag == .card) try paintDrop(app, w, r, g, lanes, pick, area);
}

/// While a card or head is held: a `╌╌` row where the card will land, or a `┃` gutter down the
/// lane a head will take the place of.
fn paintDrop(app: *App, w: *Writer, r: theme.Roles, g: Geo, lanes: []const Lane, pick: sheets.LanePick, area: sheets.Rect) !void {
    const to = dropAt(app, area, app.pointer.x, app.pointer.y, app.drag.card) orelse return;
    switch (to) {
        .head => |over| for (g.cols[0..g.n]) |col| if (col.kind == .lane and col.at == over) {
            for (g.top..g.top + g.h) |yy| try bench.say(w, col.x, yy, "┃", r.accent, r.panel, true);
        },
        .card => |c| for (g.cols[0..g.n]) |col| if (col.kind == .lane and col.at == c.lane) {
            const lane = lanes[c.lane];
            const index = if (c.fix) c.at else lane.fix.len + c.at;
            const body_h = g.h -| 2;
            const top = bodyTop(lanes, pick, c.lane, body_h);
            const off = if (index < sheets.laneSpan(lane)) place(lanes, c.lane, index).off else if (sheets.laneSpan(lane) == 1) @as(usize, if (flat(lane)) 0 else 2) else blk: {
                const last = place(lanes, c.lane, sheets.laneSpan(lane) - 1);
                break :blk last.off + last.h;
            };
            if (off < top or off - top >= body_h) return;
            try draw.repeat(w, col.x + 1, g.top + 1 + off - top, "╌", col.w -| 2, r.accent, r.panel);
        },
    }
}

/// What is past the right edge, named: the next lane, a project's next list, or the unplaced.
fn moreWords(app: *const App, g: Geo, buf: []u8) []const u8 {
    const b = &app.board.?;
    const lanes = b.planLanes();
    var shown: usize = 0;
    for (g.cols[0..g.n]) |col| shown = @max(shown, @intFromBool(col.kind == .lane) * (col.at + 1));
    if (shown < lanes.len) return std.fmt.bufPrint(buf, "   ▸ {s}", .{lanes[shown].name()}) catch "";
    var nexts: [8]usize = undefined;
    const n = nextProjects(b, &nexts);
    for (nexts[0..n]) |p| {
        const hidden = for (g.cols[0..g.n]) |col| {
            if (col.kind == .next and col.at == p) break false;
        } else true;
        if (hidden) return std.fmt.bufPrint(buf, "   ▸ {s} · next", .{b.projects()[p].name}) catch "";
    }
    return "   ▸ to place";
}

fn box(w: *Writer, x: usize, y: usize, width: usize, h: usize, edge: color.RGB, bg: color.RGB) !void {
    try bench.say(w, x, y, "╭", edge, bg, false);
    try draw.repeat(w, x + 1, y, "─", width -| 2, edge, bg);
    try bench.say(w, x + width - 1, y, "╮", edge, bg, false);
    for (y + 1..y + h - 1) |yy| {
        try bench.say(w, x, yy, "│", edge, bg, false);
        try bench.say(w, x + width - 1, yy, "│", edge, bg, false);
    }
    try bench.say(w, x, y + h - 1, "╰", edge, bg, false);
    try draw.repeat(w, x + 1, y + h - 1, "─", width -| 2, edge, bg);
    try bench.say(w, x + width - 1, y + h - 1, "╯", edge, bg, false);
}

fn rule(w: *Writer, x: usize, y: usize, width: usize, glyph: []const u8, label: []const u8, ink: color.RGB, bg: color.RGB) !void {
    var buf: [96]u8 = undefined;
    const line = std.fmt.bufPrint(&buf, "{s} {s} ", .{ glyph, label }) catch return;
    try bench.say(w, x, y, line, ink, bg, false);
    try draw.repeat(w, x + text_mod.cells(line), y, glyph, width -| text_mod.cells(line), ink, bg);
}

fn paintLane(app: *App, w: *Writer, r: theme.Roles, g: Geo, col: Col, lanes: []const Lane, pick: sheets.LanePick, focused: bool) !void {
    const lane = lanes[col.at];
    const picked_lane = pick.lane == col.at;
    const edge = if (picked_lane and focused) r.text else r.dim;
    const x = col.x;
    const inner = col.w -| 2;
    try box(w, x, g.top, col.w, g.h, edge, r.panel);

    // the head in the frame: ◆ and the short name, then landed/total and the percent
    const head_bg = if (picked_lane and pick.index == 0) (if (focused) r.pick else r.raised) else r.panel;
    var count: [32]u8 = undefined;
    const counts = if (clean(lane)) std.fmt.bufPrint(&count, "{d}/{d}", .{ lane.landed, lane.total }) catch "" else std.fmt.bufPrint(&count, " {d}/{d} {d}% ", .{ lane.landed, lane.total, percent(lane.landed, lane.total) }) catch "";
    if (clean(lane)) {
        try bench.say(w, x + 1, g.top, "─", edge, r.panel, false);
        try draw.sayCut(w, x + 2, g.top, " ◆ fixes ", inner -| 2, r.text, head_bg, true);
        try bench.say(w, x + 1, g.top + 1, " ", r.dim, r.panel, false);
        try draw.sayCut(w, x + 2, g.top + 1, counts, inner -| 1, r.dim, r.panel, false);
        try draw.sayCut(w, x + 2, g.top + 2, "clean", inner -| 1, r.dim, r.panel, false);
        return;
    }
    const counts_w = text_mod.cells(counts);
    if (picked_lane and pick.index == 0 and focused) try bench.say(w, x + 1, g.top, "▌", r.accent, head_bg, true);
    var title_buf: [96]u8 = undefined;
    const title = std.fmt.bufPrint(&title_buf, " ◆ {s} ", .{lane.name()}) catch "";
    try draw.sayCut(w, x + 2, g.top, title, inner -| counts_w -| 5, r.text, head_bg, true);
    try bench.say(w, x + col.w - 3 - counts_w, g.top, counts, r.text, r.panel, false);

    const body_y = g.top + 1;
    const body_h = g.h -| 2;
    const top = bodyTop(lanes, pick, col.at, body_h);
    const cx = x + 1;
    const cw = inner;
    // a row of the body at `off` is drawn when it is in the scrolled window
    const row_at = struct {
        fn y(off: usize, scrolled: usize, by: usize, bh: usize) ?usize {
            if (off < scrolled or off - scrolled >= bh) return null;
            return by + off - scrolled;
        }
    }.y;
    if (!flat(lane)) {
        if (row_at(0, top, body_y, body_h)) |yy| {
            var stop: [48]u8 = undefined;
            const said_stop = if (lane.stop_after) |n| std.fmt.bufPrint(&stop, " stop after #{d}", .{n}) catch "" else " no stop line";
            try draw.sayCut(w, cx, yy, said_stop, cw, if (lane.stop_after != null) r.text else r.dim, r.panel, false);
        }
        if (row_at(1, top, body_y, body_h)) |yy| try rule(w, cx + 1, yy, cw - 2, "┄", if (lane.fix.len == 0) "fix · none" else "fix", r.dim, r.panel);
    }
    var index: usize = 1;
    for (lane.fix) |item| {
        const at = place(lanes, col.at, index);
        try paintCard(w, r, lanes, col.at, item, cx, cw, body_y, body_h, at.off, top, picked_lane and pick.index == index, linkedToPick(lanes, pick, item), focused, tabs.ticketAsks(&app.board.?, item.ticket));
        index += 1;
    }
    if (!flat(lane)) {
        const off = if (lane.fix.len > 0) place(lanes, col.at, lane.fix.len).off + place(lanes, col.at, lane.fix.len).h else 2;
        if (row_at(off, top, body_y, body_h)) |yy| try rule(w, cx + 1, yy, cw - 2, "┄", "plan", r.dim, r.panel);
    }
    for (lane.items) |item| {
        const at = place(lanes, col.at, index);
        try paintCard(w, r, lanes, col.at, item, cx, cw, body_y, body_h, at.off, top, picked_lane and pick.index == index, linkedToPick(lanes, pick, item), focused, tabs.ticketAsks(&app.board.?, item.ticket));
        if (lane.stop_after == item.ticket) if (row_at(at.off + at.h, top, body_y, body_h)) |yy| try rule(w, cx + 1, yy, cw - 2, "╌", "stop", r.dim, r.panel);
        index += 1;
    }
}

/// Whether `item` is at the other end of a wait of the picked item.
fn linkedToPick(lanes: []const Lane, pick: sheets.LanePick, item: LaneItem) bool {
    // a pick on a next or to-place column is no lane
    if (pick.lane >= lanes.len) return false;
    const picked = sheets.laneItemAt(lanes[pick.lane], pick.index) orelse return false;
    if (picked.ticket == item.ticket) return false;
    for (picked.waits_on) |wait| if (wait.ticket == item.ticket) return true;
    for (item.waits_on) |wait| if (wait.ticket == picked.ticket) return true;
    return false;
}

/// The link lines of cards whose other end is the lane beside theirs, drawn again as a triangle
/// in the gutter between the two, on the row of the line. Never moves a column.
fn paintGutters(w: *Writer, r: theme.Roles, g: Geo, lanes: []const Lane, pick: sheets.LanePick) !void {
    const body_h = g.h -| 2;
    for (g.cols[0..g.n], 0..) |col, i| {
        if (col.kind != .lane) continue;
        const lane = lanes[col.at];
        const top = bodyTop(lanes, pick, col.at, body_h);
        const right_of = if (i + 1 < g.n and g.cols[i + 1].kind == .lane) g.cols[i + 1].at else null;
        const left_of = if (i > 0 and g.cols[i - 1].kind == .lane) g.cols[i - 1].at else null;
        var index: usize = 1;
        for ([2][]LaneItem{ lane.fix, lane.items }) |part| for (part) |item| {
            const at = place(lanes, col.at, index);
            index += 1;
            var buf: [160]u8 = undefined;
            var k: usize = 0;
            while (extraLine(lanes, col.at, item, k, &buf)) |extra| : (k += 1) {
                if (extra.ink != .wait) continue;
                const other = extra.other orelse continue;
                const row = at.off + 2 + k;
                if (row < top or row - top >= body_h) continue;
                const gx = if (other == right_of) col.x + col.w else if (other == left_of) col.x -| 1 else continue;
                try bench.say(w, gx, g.top + 1 + row - top, toward(col.at, other), if (extra.ink == .wait) r.queued else r.dim, r.panel, false);
            }
        };
    }
}

/// The picked item's link to a lane that is not on screen, as `▸ #2844 in nested goals`.
fn offscreenLink(lanes: []const Lane, g: Geo, pick: sheets.LanePick, buf: []u8) ?[]const u8 {
    if (pick.lane >= lanes.len) return null;
    const picked = sheets.laneItemAt(lanes[pick.lane], pick.index) orelse return null;
    const shown = struct {
        fn f(geo_: Geo, li: usize) bool {
            for (geo_.cols[0..geo_.n]) |col| if (col.kind == .lane and col.at == li) return true;
            return false;
        }
    }.f;
    for (picked.waits_on) |wait| {
        const li = laneIndex(lanes, wait.goal) orelse continue;
        if (!shown(g, li)) return std.fmt.bufPrint(buf, "{s} #{d} in {s}", .{ toward(pick.lane, li), wait.ticket, laneName(lanes, wait.goal) }) catch null;
    }
    for (lanes, 0..) |lane, li| {
        if (shown(g, li)) continue;
        for ([2][]LaneItem{ lane.fix, lane.items }) |part| for (part) |other| for (other.waits_on) |wait| {
            if (wait.ticket == picked.ticket) return std.fmt.bufPrint(buf, "{s} #{d} in {s}", .{ toward(pick.lane, li), other.ticket, lane.name() }) catch null;
        };
    }
    return null;
}

fn clean(lane: Lane) bool {
    return lane.fixes and lane.items.len + lane.fix.len == 0;
}

fn paintCard(w: *Writer, r: theme.Roles, lanes: []const Lane, lane_i: usize, item: LaneItem, x: usize, width: usize, body_y: usize, body_h: usize, off: usize, top: usize, picked: bool, linked_to_pick: bool, focused: bool, asks: bool) !void {
    const h = cardHeight(lanes, lane_i, item);
    var line: usize = 0;
    while (line < h) : (line += 1) {
        if (off + line < top or off + line - top >= body_h) continue;
        const yy = body_y + off + line - top;
        const bg = if (picked) (if (focused) r.pick else r.raised) else if (linked_to_pick) r.raised else r.panel;
        try bench.fill(w, x, yy, width, bg);
        if (picked and focused) try bench.say(w, x, yy, "▌", r.accent, bg, true);
        if (line == 0) {
            const mark = roleMark(r, item.role);
            try bench.say(w, x + 1, yy, mark.glyph, mark.ink, bg, false);
            var right_buf: [32]u8 = undefined;
            var right: []const u8 = "";
            if (std.mem.eql(u8, item.kind, "stack")) right = std.fmt.bufPrint(&right_buf, "▣ {s}", .{item.step orelse ""}) catch "";
            const flag: []const u8 = if (item.try_first) "⚑ " else "";
            const asks_said: []const u8 = if (asks) "\u{25c6} asks " else "";
            const right_w = text_mod.cells(right) + text_mod.cells(flag) + text_mod.cells(asks_said);
            const hue = draw.repoHue(r, item.repo).hue;
            var id: [16]u8 = undefined;
            const id_said = std.fmt.bufPrint(&id, "#{d}", .{item.ticket}) catch "";
            try bench.say(w, x + 3, yy, id_said, hue, bg, false);
            const name_x = x + 4 + text_mod.cells(id_said);
            try draw.sayCut(w, name_x, yy, item.name(), width -| (name_x - x) -| right_w -| 2, r.text, bg, false);
            if (asks) try bench.say(w, x + width -| right_w -| 1, yy, asks_said, r.you, bg, true);
            if (flag.len > 0) try bench.say(w, x + width -| right_w -| 1 + text_mod.cells(asks_said), yy, flag, r.you, bg, true);
            if (right.len > 0) try bench.say(w, x + width -| text_mod.cells(right) -| 1, yy, right, r.dim, bg, false);
        } else if (line == 1) {
            const hue = draw.repoHue(r, item.repo).hue;
            try draw.sayCut(w, x + 3, yy, item.repo, width -| 4, hue, bg, false);
            var words: [160]u8 = undefined;
            try draw.sayCut(w, x + 4 + text_mod.cells(item.repo), yy, doingWords(item, &words), width -| (5 + text_mod.cells(item.repo)), r.dim, bg, false);
        } else {
            var buf: [160]u8 = undefined;
            const extra = extraLine(lanes, lane_i, item, line - 2, &buf) orelse continue;
            const ink = switch (extra.ink) {
                .wait => r.queued,
                .seam => r.you,
                .dim => r.dim,
            };
            try draw.sayCut(w, x + 3, yy, extra.text, width -| 4, ink, bg, false);
        }
    }
}

/// A side column's frame and its head: `title` on the left, `count` on the right; the head takes
/// the pick's ground when the pick is on it.
fn sideBox(w: *Writer, r: theme.Roles, g: Geo, col: Col, title: []const u8, count: usize, pick: sheets.LanePick, focused: bool) !void {
    const mine = pick.lane == col.idx;
    try box(w, col.x, g.top, col.w, g.h, if (mine and focused) r.text else r.dim, r.panel);
    const head_bg = if (mine and pick.index == 0) (if (focused) r.pick else r.raised) else r.panel;
    if (mine and pick.index == 0 and focused) try bench.say(w, col.x + 1, g.top, "▌", r.accent, head_bg, true);
    try draw.sayCut(w, col.x + 2, g.top, title, col.w -| 8, r.text, head_bg, true);
    var counted: [16]u8 = undefined;
    const n = std.fmt.bufPrint(&counted, "{d}", .{count}) catch "";
    try bench.say(w, col.x + col.w - 2 - text_mod.cells(n), g.top, n, r.dim, r.panel, false);
}

/// The ground of a side column's row `index` (1 and up), and the pick's edge drawn on it.
fn sideRowBg(w: *Writer, r: theme.Roles, col: Col, pick: sheets.LanePick, focused: bool, index: usize, y: usize) !color.RGB {
    const picked = pick.lane == col.idx and pick.index == index;
    const bg = if (picked) (if (focused) r.pick else r.raised) else r.panel;
    try bench.fill(w, col.x + 1, y, col.w -| 2, bg);
    if (picked and focused) try bench.say(w, col.x + 1, y, "▌", r.accent, bg, true);
    return bg;
}

fn paintNext(app: *App, w: *Writer, r: theme.Roles, g: Geo, col: Col, pick: sheets.LanePick, focused: bool) !void {
    const b = &app.board.?;
    const given = b.plan().?;
    const p = b.projects()[col.at];
    const n = nextOf(given, p, null);
    var title: [96]u8 = undefined;
    try sideBox(w, r, g, col, std.fmt.bufPrint(&title, "{s} · next", .{p.name}) catch "", n, pick, focused);
    const body_h = g.h -| 2;
    // two lines a row; scrolled so the pick's row is the last shown when it is below the body
    const top = nextTop(col, pick, body_h);
    for (0..n) |i| {
        const off = i * 2;
        if (off < top or off + 2 - top > body_h) continue;
        const y = g.top + 1 + off - top;
        const item = given.next[nextIndex(given, p, i) orelse continue];
        const bg = try sideRowBg(w, r, col, pick, focused, i + 1, y);
        _ = try sideRowBg(w, r, col, pick, focused, i + 1, y + 1);
        var line: [160]u8 = undefined;
        const row = std.fmt.bufPrint(&line, "{d} #{d} {s}", .{ i + 1, item.ticket, item.name() }) catch "";
        try draw.sayCut(w, col.x + 2, y, row, col.w -| 4, r.text, bg, false);
        const hue = draw.repoHue(r, item.repo).hue;
        try draw.sayCut(w, col.x + 5, y + 1, item.repo orelse "", col.w -| 7, hue, bg, false);
    }
}

fn paintPlace(app: *App, w: *Writer, r: theme.Roles, g: Geo, col: Col, pick: sheets.LanePick, focused: bool) !void {
    const b = &app.board.?;
    const counts = placeCounts(b);
    try sideBox(w, r, g, col, "to place", counts.total(), pick, focused);
    const body_h = g.h -| 2;
    const top = placeTop(counts, col, pick, body_h);
    const line_y = struct {
        fn at(gg: Geo, scrolled: usize, bh: usize, line: usize) ?usize {
            if (line < scrolled or line - scrolled >= bh) return null;
            return gg.top + 1 + line - scrolled;
        }
    }.at;
    if (line_y(g, top, body_h, 0)) |y| try draw.sayCut(w, col.x + 2, y, "unplaced · in no lane", col.w -| 4, r.dim, r.panel, false);
    for (1..place_kinds.len) |group| {
        if (counts.n[group] == 0) continue;
        if (line_y(g, top, body_h, counts.headLine(group))) |y| try draw.sayCut(w, col.x + 2, y, place_heads[group], col.w -| 4, r.dim, r.panel, false);
    }
    for (0..counts.total()) |i| {
        const y = line_y(g, top, body_h, counts.lineOf(i)) orelse continue;
        const row = placeRow(b, i) orelse continue;
        const bg = try sideRowBg(w, r, col, pick, focused, i + 1, y);
        var line: [160]u8 = undefined;
        const said = switch (row.kind) {
            .idea => std.fmt.bufPrint(&line, "◇ #{d} {s}", .{ row.id, row.text }) catch "",
            else => std.fmt.bufPrint(&line, "#{d} {s}", .{ row.id, row.text }) catch "",
        };
        try draw.sayCut(w, col.x + 2, y, said, col.w -| 4 -| text_mod.cells(row.repo) -| 1, r.text, bg, false);
        if (row.repo.len > 0) try bench.say(w, col.x + col.w - 2 - text_mod.cells(row.repo), y, row.repo, draw.repoHue(r, row.repo).hue, bg, false);
    }
}

/// The band under a column that is not a lane: its picked row in a line or two.
fn paintSideBand(app: *App, w: *Writer, r: theme.Roles, g: Geo, pick: sheets.LanePick) !void {
    const x = g.x + 1;
    const width = g.w -| 2;
    try box(w, x, g.band_y, width, g.band_h, r.dim, r.panel);
    var title: [160]u8 = undefined;
    var line: [160]u8 = undefined;
    var what: []const u8 = "";
    var more: []const u8 = "";
    if (placeAtPick(app, pick)) |row| {
        what = std.fmt.bufPrint(&title, " {s} #{d} {s} ─ to place ", .{ if (row.kind == .idea) "◇" else "▪", row.id, row.text }) catch "";
        more = std.fmt.bufPrint(&line, "{s}", .{switch (row.kind) {
            .unplaced => "in no lane yet",
            .idea => "an idea",
            .backlog => "in the backlog",
            .todo => "a todo ticket in no next list",
            .parked => "parked",
            .loose_next => "in next, in no column",
        }}) catch "";
    } else if (nextAtPick(app, pick)) |at| {
        const item = app.board.?.plan().?.next[at];
        what = std.fmt.bufPrint(&title, " #{d} {s} ─ next ", .{ item.ticket, item.name() }) catch "";
        more = std.fmt.bufPrint(&line, "repo      {s}", .{item.repo orelse ""}) catch "";
    } else return;
    try draw.sayCut(w, x + 2, g.band_y, what, width -| 4, r.text, r.panel, true);
    try draw.sayCut(w, x + 2, g.band_y + 1, more, width -| 4, r.text, r.panel, false);
}

/// `s` cut to its first line and to `n` bytes, not inside a character.
fn clip(s: []const u8, n: usize) []const u8 {
    var end = @min(std.mem.indexOfScalar(u8, s, '\n') orelse s.len, n);
    while (end > 0 and end < s.len and s[end] & 0xC0 == 0x80) end -= 1;
    return s[0..end];
}

const Lines = struct {
    store: [24][256]u8 = undefined,
    n: usize = 0,

    fn put(l: *Lines, comptime fmt: []const u8, args: anytype) void {
        if (l.n == l.store.len) return;
        _ = std.fmt.bufPrint(&l.store[l.n], fmt ++ "\x00", args) catch return;
        l.n += 1;
    }

    fn at(l: *Lines, i: usize) []const u8 {
        return std.mem.sliceTo(&l.store[i], 0);
    }
};

fn cardOf(b: *const tickets.Board, id: u32) ?*const tickets.Card {
    for (b.cards()) |*card| if (card.id == id) return card;
    return null;
}

/// The right half of the band for the picked ticket's card: its checks, asks and comments.
fn cardLines(out: *Lines, card: *const tickets.Card, epoch: i64) void {
    var tried: usize = 0;
    for (card.checks) |c| {
        if (c.tried()) tried += 1;
    }
    if (card.checks.len > 0) out.put("checks    {d}/{d} tried · {s}", .{ tried, card.checks.len, clip(card.checks[0].text, 100) });
    if (card.ask) |ask| {
        var age: [16]u8 = undefined;
        out.put("asks      ? {s}  {s}", .{ clip(ask.question, 100), sheets.ago(&age, ask.asked_at, epoch) });
    }
    var open: usize = 0;
    for (card.comments) |c| {
        if (c.open()) open += 1;
    }
    if (card.comments.len > 0) out.put("comments  ❝ {d} open", .{open});
    const shown = @min(card.comments.len, 3);
    for (0..shown) |i| {
        const c = card.comments[card.comments.len - 1 - i];
        var age: [16]u8 = undefined;
        out.put("  {s} {s} {s}  {s}", .{ clip(c.author, 40), clip(c.kind, 20), sheets.ago(&age, c.run, epoch), clip(c.words, 100) });
    }
    if (card.comments.len > shown) out.put("  ↓ {d} older, on the card", .{card.comments.len - shown});
}

fn paintBand(app: *App, w: *Writer, r: theme.Roles, g: Geo, lanes: []const Lane, pick: sheets.LanePick) !void {
    const lane = lanes[pick.lane];
    const x = g.x + 1;
    const width = g.w -| 2;
    try box(w, x, g.band_y, width, g.band_h, r.dim, r.panel);
    var title_buf: [160]u8 = undefined;
    var t: []const u8 = "";
    var left: Lines = .{};
    var right: Lines = .{};
    if (sheets.laneItemAt(lane, pick.index)) |item| {
        t = std.fmt.bufPrint(&title_buf, "{s} #{d} {s} ─ in ◆ {s}", .{ if (std.mem.eql(u8, item.kind, "stack")) "▣" else "▪", item.ticket, item.name(), lane.name() }) catch "";
        const card = cardOf(&app.board.?, item.ticket);
        if (card) |c| {
            var lines = std.mem.tokenizeScalar(u8, c.body, '\n');
            var said: usize = 0;
            while (lines.next()) |line| {
                if (said == 3) break;
                const head = std.mem.trim(u8, line, " \t\r");
                if (head.len == 0) continue;
                left.put("{s}", .{clip(head, 150)});
                said += 1;
            }
        }
        left.put("repo      {s}", .{item.repo});
        left.put("goal      ◆ #{d} {s}   {d}/{d}", .{ lane.goal, lane.name(), lane.landed, lane.total });
        left.put("role      {s} · {s}{s}", .{ item.role, item.stage orelse "", if (item.step != null) " · step " else "" });
        if (item.step) |s| left.put("steps     {s}", .{s});
        for (item.waits_on) |wait| left.put("waits     #{d} ◆ {s}", .{ wait.ticket, laneName(lanes, wait.goal) });
        for (lanes) |other_lane| for ([2][]LaneItem{ other_lane.fix, other_lane.items }) |part| for (part) |other| for (other.waits_on) |wait| {
            if (wait.ticket == item.ticket) left.put("blocks    #{d} ◆ {s}", .{ other.ticket, other_lane.name() });
        };
        for (item.seams) |seam| {
            var files: [200]u8 = undefined;
            var len: usize = 0;
            for (seam.files) |file| {
                const part = std.fmt.bufPrint(files[len..], "{s}{s}", .{ if (len > 0) ", " else "", file }) catch break;
                len += part.len;
            }
            left.put("seams     #{d} {s}", .{ seam.ticket, files[0..len] });
        }
        if (item.files_unknown) left.put("seams     ? files unknown", .{});
        if (item.why.len > 0) left.put("why       {s}", .{clip(item.why, 140)});
        if (item.try_first) left.put("try first on", .{});
        if (lane.stop_after) |s| left.put("stop      after #{d}", .{s});
        if (card) |c| cardLines(&right, c, app.epoch);
    } else {
        t = std.fmt.bufPrint(&title_buf, "◆ {s} {d}/{d}", .{ lane.name(), lane.landed, lane.total }) catch "";
        left.put("{s}", .{clip(lane.title, 200)});
        if (lane.stop_after) |s| left.put("stop      after #{d}", .{s}) else left.put("stop      none", .{});
        var counts: [4]usize = @splat(0);
        for ([2][]LaneItem{ lane.fix, lane.items }) |part| for (part) |it| {
            const is = std.mem.eql;
            if (is(u8, it.role, "build")) counts[0] += 1 else if (is(u8, it.role, "prepare")) counts[1] += 1 else if (is(u8, it.role, "held")) counts[3] += 1 else counts[2] += 1;
        };
        left.put("items     {d} building · {d} preparing · {d} waiting · {d} held", .{ counts[0], counts[1], counts[2], counts[3] });
    }
    var tbuf: [160]u8 = undefined;
    const tt = std.fmt.bufPrint(&tbuf, " {s} ", .{t}) catch "";
    try draw.sayCut(w, x + 2, g.band_y, tt, width -| 4, r.text, r.panel, true);
    const rows = g.band_h -| 2;
    const two = g.w >= 110;
    const half = if (two) (width -| 4) / 2 else width -| 4;
    const total = if (two) @max(left.n, right.n) else left.n + right.n;
    const view = &app.home.?;
    view.band_top = @min(view.band_top, total -| rows);
    const top = view.band_top;
    for (0..left.n) |i| {
        if (i < top or i - top >= rows) continue;
        try draw.sayCut(w, x + 2, g.band_y + 1 + i - top, left.at(i), half -| 1, r.text, r.panel, false);
    }
    for (0..right.n) |i| {
        const row = if (two) i else left.n + i;
        if (row < top or row - top >= rows) continue;
        const at_x = if (two) x + 2 + half else x + 2;
        try draw.sayCut(w, at_x, g.band_y + 1 + row - top, right.at(i), half -| 1, r.text, r.panel, false);
    }
    // what is cut off, said on the border
    if (top > 0) try bench.say(w, x + width -| 12, g.band_y, " ↑ PgUp ", r.dim, r.panel, false);
    if (top + rows < total) try bench.say(w, x + width -| 12, g.band_y + g.band_h - 1, " ↓ PgDn ", r.dim, r.panel, false);
}

/// How far a next column's body is scrolled: two lines a row, the pick's row the last shown when
/// it is below the body.
fn nextTop(col: Col, pick: sheets.LanePick, body: usize) usize {
    return if (pick.lane == col.idx and pick.index > 0) (pick.index * 2) -| body else 0;
}

fn placeTop(counts: PlaceCounts, col: Col, pick: sheets.LanePick, body: usize) usize {
    return if (pick.lane == col.idx and pick.index > 0) (counts.lineOf(pick.index - 1) + 1) -| body else 0;
}

/// Where a card or head picked up at `from` lands when let go at cell (`x`, `y`): over a lane's
/// head a card goes first, below its last card at its end; a head goes to the lane under it.
pub fn dropAt(app: *const App, area: sheets.Rect, x: u16, y: u16, from: sheets.LanePick) ?lane_ctl.Drop {
    const lanes = app.board.?.planLanes();
    var span_buf: [max_cols]usize = undefined;
    const g = geo(app, area, sheets.laneKept(spans(&app.board.?, &span_buf), app.home.?.lanePick()));
    for (g.cols[0..g.n]) |col| {
        if (col.kind != .lane or x < col.x or x >= col.x + col.w) continue;
        if (from.index == 0) return .{ .head = col.at };
        if (y < g.top or y >= g.top + g.h) return null;
        const lane = lanes[col.at];
        const hit = pickAt(app, area, x, y) orelse return .{ .card = .{ .lane = col.at, .at = lane.items.len + 1, .fix = false } };
        const spot = lane_ctl.spotOf(lane, hit.index) orelse return .{ .card = .{ .lane = col.at, .at = 1, .fix = false } };
        return .{ .card = .{ .lane = col.at, .at = spot.at, .fix = spot.fix } };
    }
    return null;
}

/// The place under (`x`, `y`) on the board: a head, a card, or a row of a next or to-place
/// column, by the rows each was drawn on.
pub fn pickAt(app: *const App, area: sheets.Rect, x: u16, y: u16) ?sheets.LanePick {
    const b = &app.board.?;
    const lanes = b.planLanes();
    var span_buf: [max_cols]usize = undefined;
    const pick = sheets.laneKept(spans(b, &span_buf), app.home.?.lanePick());
    const g = geo(app, area, pick);
    for (g.cols[0..g.n]) |col| {
        if (x < col.x or x >= col.x + col.w) continue;
        if (y < g.top or y >= g.top + g.h) return null;
        if (y == g.top) return .{ .lane = col.idx, .index = 0 };
        const body_h = g.h -| 2;
        if (y - g.top > body_h) return null;
        switch (col.kind) {
            .lane => {
                const lane = lanes[col.at];
                const row = y - g.top - 1 + bodyTop(lanes, pick, col.at, body_h);
                for (1..sheets.laneSpan(lane)) |index| {
                    const at = place(lanes, col.at, index);
                    if (row >= at.off and row < at.off + at.h) return .{ .lane = col.idx, .index = index };
                }
            },
            .next => {
                const row = (y - g.top - 1 + nextTop(col, pick, body_h)) / 2;
                if (row < nextOf(b.plan().?, b.projects()[col.at], null)) return .{ .lane = col.idx, .index = row + 1 };
            },
            .place => {
                const counts = placeCounts(b);
                const line = y - g.top - 1 + placeTop(counts, col, pick, body_h);
                if (counts.rowAtLine(line)) |row| return .{ .lane = col.idx, .index = row + 1 };
            },
        }
        return null;
    }
    return null;
}
