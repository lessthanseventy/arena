//! The peek of a ticket, a Claude or a commit, and the popup over a Claude's pane.
const std = @import("std");
const vt = @import("ghostty-vt");
const tickets = @import("board.zig");
const app_mod = @import("app.zig");
const model = @import("model.zig");
const draw = @import("draw.zig");
const App = app_mod.App;
const Session = model.Session;
const Window = model.Window;
const Writer = std.Io.Writer;
const Pen = draw.Pen;
const ink = draw.ink;
const cellCount = draw.cellCount;
const clipMark = draw.clipMark;
const ago = draw.ago;
const heading = draw.heading;
const yours = draw.yours;
const fitted = draw.fitted;
const boxLine = draw.boxLine;
const put = draw.put;
const agentGlyph = draw.agentGlyph;
const rowHasText = draw.rowHasText;
const win_repos = @import("win_repos.zig");
const queues = @import("queues.zig");
const draw_strip = @import("draw_strip.zig");

/// The popup's foot in pieces, each with the key a click on it presses.
const popup_foot = [_]struct { text: []const u8, key: ?[]const u8 = null }{
    .{ .text = " " },         .{ .text = "j", .key = "j" },
    .{ .text = " " },         .{ .text = "k", .key = "k" },
    .{ .text = " scroll  " }, .{ .text = "/ find", .key = "/" },
    .{ .text = "  " },        .{ .text = "a ask", .key = "a" },
    .{ .text = "  " },        .{ .text = "r reply", .key = "r" },
    .{ .text = "  " },
    .{ .text = "⏎ go", .key = "\r" },
    .{ .text = "  " },        .{ .text = "q", .key = "q" },
    .{ .text = " " },
};

const popup_keys = keys: {
    var all: []const u8 = "";
    for (popup_foot) |piece| all = all ++ piece.text;
    break :keys all;
};

pub const Rect = struct { x: u16, y: u16, w: u16, h: u16 };

/// The popup's box; none when the strip is too small to hold it.
pub fn popupRect(app: *const App) ?Rect {
    const pw: u16 = @max(24, app.view_w / 4 * 3);
    const ph: u16 = @max(9, app.view_h / 4 * 3);
    if (pw > app.view_w or ph > app.view_h) return null;
    return .{ .x = app.term_w - app.view_w + (app.view_w - pw) / 2, .y = (app.view_h - ph) / 2, .w = pw, .h = ph };
}

/// The key of the popup's foot at cell `x` of its last row.
pub fn footKey(rect: Rect, x: u16) ?[]const u8 {
    var at = rect.x + 2;
    for (popup_foot) |piece| {
        const cells: u16 = @intCast(cellCount(piece.text));
        // the box's right corner and the cell before it are never the foot's text
        if (at + cells + 2 > rect.x + rect.w) return null;
        if (x >= at and x < at + cells) return piece.key;
        at += cells;
    }
    return null;
}
const popup_reply_keys = " ⏎ send  esc back ";

/// The popup, about three quarters of the strip each way and centred on it: its head, what the
/// Claude is doing and its context, then the pane's own screen from its bottom, `live` while it
/// follows the pane, and its keys in the foot.
pub fn popupBox(app: *App, w: *Writer, pop: App.Popup) !void {
    const pane = app.popupPane() orelse return;
    try pane.render.update(app.gpa, &pane.term);
    const pw: u16 = @max(24, app.view_w / 4 * 3);
    const ph: u16 = @max(9, app.view_h / 4 * 3);
    if (pw > app.view_w or ph > app.view_h) return;
    const x0 = app.term_w - app.view_w + (app.view_w - pw) / 2;
    const y0 = (app.view_h - ph) / 2;
    const inner = pw - 2;
    const edge = ink(app, "dim", 8);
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
                    try pen.set(w, yours(app), null);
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
            for (0..inner - tail) |tx| try draw_strip.paneCell(app, &pen, w, pane, tx, py, null, false, tx + 1 == inner - tail);
            if (tail > 0) {
                try pen.set(w, dim, null);
                try w.writeAll(" live");
            }
        }
        try pen.set(w, edge, null);
        try w.writeAll("│");
    }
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
    if (look == .machine) return machinePeek(app, w);
    if (look == .goal) return goalPeek(app, w, look.goal);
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
    } else if (if (peek.card) |card| card.holder() else null) |pane| {
        p.add(.dim, "held by %{d}, a pane that is not open here", .{pane});
    } else if (if (peek.card) |card| card.held_outside_by else null) |name| {
        p.add(.dim, "held by {s}", .{name});
    } else p.add(.dim, "no Claude holds it", .{});
    if (peek.card) |card| if (card.ask != null) {
        p.add(.head, "⏎ answer   space open card   esc away", .{});
        return peekBox(app, w, &p);
    };
    p.add(.head, "⏎ go   space open card   esc away", .{});
    return peekBox(app, w, &p);
}

/// The peek of a goal: how many of its steps have landed, and the steps still to go.
fn goalPeek(app: *App, w: *Writer, id: u32) !void {
    const goal = app.goalOf(id) orelse return;
    var p: PeekRows = .{};
    p.add(.head, "◆ #{d} {s}", .{ goal.epic, goal.name() });
    p.add(.plain, "{d} of {d} landed", .{ goal.landed, goal.total });
    var shown: usize = 0;
    for (goal.steps) |step| {
        if (shown == 5) break;
        const card = app.cardById(step.ticket) orelse continue;
        p.add(.dim, "#{d} {s} · {s}", .{ step.ticket, card.title, step.state });
        shown += 1;
    }
    p.add(.head, "⏎ go into it   esc away", .{});
    return peekBox(app, w, &p);
}

/// The peek of the machine chip: its load against its cores, and the gates running that drive it.
fn machinePeek(app: *App, w: *Writer) !void {
    const load = app.load orelse return;
    const given = (app.board orelse return).plan() orelse return;
    var p: PeekRows = .{};
    var repos: [8][]const u8 = undefined;
    const gates = queues.gateRepos(given, &repos);
    var buf: [200]u8 = undefined;
    p.add(.head, "the machine · {s}", .{if (load.over()) "busy" else "ok"});
    p.add(.plain, "{s}", .{queues.sayLoad(&buf, load, gates)});
    if (gates.len == 0) p.add(.dim, "no gate is running", .{});
    p.add(.dim, "load is the last minute's average", .{});
    p.add(.dim, "a gate is a ticket landing, reviewing or verifying", .{});
    p.add(.head, "esc away", .{});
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
    const edge = ink(app, "dim", 8);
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
