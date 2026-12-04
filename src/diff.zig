//! Writes a frame as what changed since the last one. The frame's cells are fed to a shadow
//! screen; only the cells that differ from the shadow's last state are written, in runs.
//! Sized text (kitty's OSC 66) is not a cell to the shadow, so each line of it is recorded as the
//! frame draws it and is written again with any row it covers that changes, unless something
//! drawn later in the frame wrote over its cells.
const std = @import("std");
const vt = @import("ghostty-vt");
const draw = @import("draw.zig");
const parts = @import("parts.zig");
const Writer = std.Io.Writer;

/// Unchanged cells between two changed ones that are written again rather than skipped with a
/// cursor move.
const gap = 4;

pub const Diff = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    term: ?vt.Terminal = null,
    stream: vt.TerminalStream = undefined,
    render: vt.RenderState = .empty,
    cols: u16 = 0,
    rows: u16 = 0,
    /// Each cell's signature as last written; empty while the screen is unknown to the diff.
    sigs: []u64 = &.{},
    /// What each row's sized text was as last written.
    run_sigs: []u64 = &.{},
    /// What each row's sized text is in the frame being written.
    run_now: []u64 = &.{},
    /// The sized text of the frame being drawn.
    runs: std.ArrayList(parts.SizedRun) = .empty,
    dirty: []bool = &.{},

    pub fn deinit(d: *Diff) void {
        d.drop();
        d.clearRuns();
        d.runs.deinit(d.gpa);
        d.render.deinit(d.gpa);
        d.gpa.free(d.sigs);
        d.gpa.free(d.run_sigs);
        d.gpa.free(d.run_now);
        d.gpa.free(d.dirty);
    }

    fn drop(d: *Diff) void {
        if (d.term) |*t| {
            d.stream.deinit();
            t.deinit(d.gpa);
        }
        d.term = null;
    }

    /// Starts recording the frame's sized text.
    pub fn begin(d: *Diff) void {
        d.clearRuns();
        parts.sized_tap = &d.runs;
        parts.sized_gpa = d.gpa;
    }

    fn clearRuns(d: *Diff) void {
        for (d.runs.items) |run| d.gpa.free(run.bytes);
        d.runs.clearRetainingCapacity();
    }

    /// The next write repaints the whole screen: what the terminal shows is no longer known.
    pub fn forget(d: *Diff) void {
        d.drop();
    }

    /// Writes `cells`, the bytes of a frame's cells, to `out` as the cells that changed. The
    /// whole screen, from a cleared one, when `cols` by `rows` is not the size the last write
    /// knew, or after `forget`.
    pub fn write(d: *Diff, out: *Writer, cells: []const u8, cols: u16, rows: u16) !void {
        parts.sized_tap = null;
        const fresh = d.term == null or cols != d.cols or rows != d.rows;
        if (fresh) try d.reset(cols, rows);
        if (fresh) try out.writeAll("\x1b[H\x1b[J");
        d.stream.nextSlice(cells);
        try d.render.update(d.gpa, &d.term.?);
        const grid = d.render.row_data.items(.cells)[d.render.viewportStart()..];
        d.dropCovered(grid);

        const n_cols: usize = cols;
        @memset(d.dirty, false);
        var any = false;
        for (0..rows) |y| {
            const row = if (y < grid.len) grid[y] else continue;
            for (0..cols) |x| {
                const sig = if (x < row.len) cellSig(row, x) else 0;
                if (sig != d.sigs[y * n_cols + x]) {
                    d.dirty[y * n_cols + x] = true;
                    any = true;
                }
                d.sigs[y * n_cols + x] = sig;
            }
        }

        // a row whose sized text changed is written whole: the old text's cells are not known
        const now = d.run_now;
        @memset(now, 0);
        for (d.runs.items) |run| {
            const h = std.hash.Wyhash.hash(0, run.bytes);
            for (@min(run.y, rows)..@min(run.y + run.rows, rows)) |y| now[y] +%= h;
        }
        for (0..rows) |y| if (now[y] != d.run_sigs[y]) {
            @memset(d.dirty[y * n_cols ..][0..n_cols], true);
            any = true;
        };
        @memcpy(d.run_sigs, now);

        if (!any) return;
        var pen: draw.Pen = .{};
        for (0..rows) |y| {
            const row = if (y < grid.len) grid[y] else continue;
            const dirty = d.dirty[y * n_cols ..][0..n_cols];
            // a wide character is written with its second half, never either alone
            for (0..cols) |x| if (x < row.len and dirty[x]) switch (row.items(.raw)[x].wide) {
                .wide => if (x + 1 < cols) {
                    dirty[x + 1] = true;
                },
                .spacer_tail => if (x > 0) {
                    dirty[x - 1] = true;
                },
                else => {},
            };
            var x: usize = 0;
            while (x < cols) : (x += 1) {
                if (!dirty[x]) continue;
                var end = x + 1;
                var look = end;
                while (look < cols and look <= end + gap) : (look += 1) if (dirty[look]) {
                    end = look + 1;
                };
                try out.print("\x1b[{d};{d}H", .{ y + 1, x + 1 });
                for (x..end) |at| try emit(out, &pen, row, at);
                x = end;
            }
        }
        // sized text over a changed row is drawn again after the cells that were written over it
        for (d.runs.items) |run| {
            const covered = d.dirtyRows(run, n_cols, rows);
            if (covered) try out.writeAll(run.bytes);
        }
        try out.writeAll("\x1b[0m");
    }

    // A sized line is still shown only while every cell it covers holds its mark.
    fn dropCovered(d: *Diff, grid: []const Row) void {
        var kept: usize = 0;
        for (d.runs.items) |run| {
            if (marked(grid, run)) {
                d.runs.items[kept] = run;
                kept += 1;
            } else d.gpa.free(run.bytes);
        }
        d.runs.items.len = kept;
    }

    fn dirtyRows(d: *Diff, run: parts.SizedRun, n_cols: usize, rows: u16) bool {
        for (@min(run.y, rows)..@min(run.y + run.rows, rows)) |y| {
            for (d.dirty[y * n_cols ..][0..n_cols]) |on| if (on) return true;
        }
        return false;
    }

    fn reset(d: *Diff, cols: u16, rows: u16) !void {
        d.drop();
        const n = @as(usize, cols) * rows;
        d.gpa.free(d.sigs);
        d.gpa.free(d.dirty);
        d.gpa.free(d.run_sigs);
        d.gpa.free(d.run_now);
        d.sigs = &.{};
        d.dirty = &.{};
        d.run_sigs = &.{};
        d.run_now = &.{};
        d.sigs = try d.gpa.alloc(u64, n);
        d.dirty = try d.gpa.alloc(bool, n);
        d.run_sigs = try d.gpa.alloc(u64, rows);
        d.run_now = try d.gpa.alloc(u64, rows);
        @memset(d.sigs, 0);
        @memset(d.run_sigs, 0);
        // the shadow comes last: a failed allocation leaves it unknown, so the next write starts again
        d.term = try .init(d.io, d.gpa, .{ .cols = @max(1, cols), .rows = @max(1, rows), .max_scrollback_bytes = 0 });
        d.stream = d.term.?.vtStream();
        d.cols = cols;
        d.rows = rows;
    }
};

const Row = std.MultiArrayList(vt.RenderState.Cell);

fn isMark(row: Row, x: usize) bool {
    if (x >= row.len) return false;
    const raw = row.items(.raw)[x];
    return raw.hasText() and raw.content.codepoint.data == parts.sized_mark;
}

fn marked(grid: []const Row, run: parts.SizedRun) bool {
    for (run.y..@as(usize, run.y) + run.rows) |y| {
        if (y >= grid.len) return false;
        for (run.x..@as(usize, run.x) + run.cells) |x| if (!isMark(grid[y], x)) return false;
    }
    return true;
}

fn styleOf(row: Row, x: usize) vt.Style {
    const raw = row.items(.raw)[x];
    var style: vt.Style = if (raw.style_id != 0) row.items(.style)[x] else .{};
    switch (raw.content_tag) {
        .bg_color_palette => style.bg_color = .palette(raw.content.color_palette.data),
        .bg_color_rgb => style.bg_color = .rgb(.{ .r = raw.content.color_rgb.r, .g = raw.content.color_rgb.g, .b = raw.content.color_rgb.b }),
        else => {},
    }
    return style;
}

fn cellSig(row: Row, x: usize) u64 {
    const raw = row.items(.raw)[x];
    const style: u128 = @bitCast(styleOf(row, x));
    // 0 is a blank cell of the plain style: what a cleared screen holds
    if (style == 0 and !raw.hasText()) return 0;
    var h = std.hash.Wyhash.init(0);
    h.update(std.mem.asBytes(&style));
    h.update(&.{@backingInt(raw.wide)});
    if (raw.hasText()) {
        const cp: u32 = raw.content.codepoint.data;
        h.update(std.mem.asBytes(&cp));
        if (raw.content_tag == .codepoint_grapheme) h.update(std.mem.sliceAsBytes(row.items(.grapheme)[x]));
    }
    return h.final();
}

fn emit(w: *Writer, pen: *draw.Pen, row: Row, x: usize) !void {
    const raw = row.items(.raw)[x];
    try pen.set(w, styleOf(row, x), null);
    if (raw.wide == .spacer_tail) return;
    if (!raw.hasText() or isMark(row, x)) return w.writeAll(" ");
    try draw.put(w, raw.content.codepoint.data);
    if (raw.content_tag == .codepoint_grapheme) for (row.items(.grapheme)[x]) |cp| try draw.put(w, cp);
}

fn plain(gpa: std.mem.Allocator, term: *vt.Terminal) ![]const u8 {
    return term.plainString(gpa);
}

fn feedAndWrite(d: *Diff, screen: *vt.Terminal, stream: *vt.TerminalStream, frame: []const u8, cols: u16, rows: u16) ![]u8 {
    var out: Writer.Allocating = .init(std.testing.allocator);
    errdefer out.deinit();
    try d.write(&out.writer, frame, cols, rows);
    stream.nextSlice(out.written());
    _ = screen;
    return out.toOwnedSlice();
}

test "the first frame is the whole screen, an unchanged one writes nothing, and one changed cell is a few bytes" {
    const gpa = std.testing.allocator;
    var d: Diff = .{ .gpa = gpa, .io = std.testing.io };
    defer d.deinit();
    var screen: vt.Terminal = try .init(std.testing.io, gpa, .{ .cols = 40, .rows = 5, .max_scrollback_bytes = 0 });
    defer screen.deinit(gpa);
    var stream = screen.vtStream();
    defer stream.deinit();

    const first = try feedAndWrite(&d, &screen, &stream, "\x1b[H\x1b[J\x1b[1;1H\x1b[31mhello\x1b[0m\x1b[3;5Hworld", 40, 5);
    defer gpa.free(first);
    try std.testing.expect(std.mem.startsWith(u8, first, "\x1b[H\x1b[J"));

    const same = try feedAndWrite(&d, &screen, &stream, "\x1b[H\x1b[J\x1b[1;1H\x1b[31mhello\x1b[0m\x1b[3;5Hworld", 40, 5);
    defer gpa.free(same);
    try std.testing.expectEqualStrings("", same);

    const one = try feedAndWrite(&d, &screen, &stream, "\x1b[3;5Hwxrld", 40, 5);
    defer gpa.free(one);
    try std.testing.expect(one.len < 40);
    try std.testing.expect(std.mem.indexOf(u8, one, "x") != null);

    const want = try plain(gpa, &d.term.?);
    defer gpa.free(want);
    const got = try plain(gpa, &screen);
    defer gpa.free(got);
    try std.testing.expectEqualStrings(want, got);
    try std.testing.expect(std.mem.indexOf(u8, got, "wxrld") != null);
}

test "a wide character is written whole when either half changes" {
    const gpa = std.testing.allocator;
    var d: Diff = .{ .gpa = gpa, .io = std.testing.io };
    defer d.deinit();
    var screen: vt.Terminal = try .init(std.testing.io, gpa, .{ .cols = 10, .rows = 2, .max_scrollback_bytes = 0 });
    defer screen.deinit(gpa);
    var stream = screen.vtStream();
    defer stream.deinit();
    const a = try feedAndWrite(&d, &screen, &stream, "\x1b[H\x1b[Jab世cd", 10, 2);
    defer gpa.free(a);
    const b = try feedAndWrite(&d, &screen, &stream, "\x1b[1;3H界", 10, 2);
    defer gpa.free(b);
    try std.testing.expect(std.mem.indexOf(u8, b, "界") != null);
    const want = try plain(gpa, &d.term.?);
    defer gpa.free(want);
    const got = try plain(gpa, &screen);
    defer gpa.free(got);
    try std.testing.expectEqualStrings(want, got);
}

// A frame drawn as the app draws one: `before`, a big "abc" at the top left when `big`, then `after`.
fn sizedFrame(d: *Diff, screen: *vt.Terminal, stream: *vt.TerminalStream, before: []const u8, big: bool, after: []const u8) ![]u8 {
    var cells: Writer.Allocating = .init(std.testing.allocator);
    defer cells.deinit();
    d.begin();
    try cells.writer.writeAll(before);
    if (big) try parts.sayBig(&cells.writer, 0, 0, "abc", .{ .r = 9, .g = 9, .b = 9 }, .{ .r = 0, .g = 0, .b = 0 }, .alone);
    try cells.writer.writeAll(after);
    return feedAndWrite(d, screen, stream, cells.written(), 20, 4);
}

test "sized text is written again with a row it covers that changes, and its row is repainted when it goes" {
    const gpa = std.testing.allocator;
    var d: Diff = .{ .gpa = gpa, .io = std.testing.io };
    defer d.deinit();
    var screen: vt.Terminal = try .init(std.testing.io, gpa, .{ .cols = 20, .rows = 4, .max_scrollback_bytes = 0 });
    defer screen.deinit(gpa);
    var stream = screen.vtStream();
    defer stream.deinit();

    const big = "\x1b]66;s=2:n=3:d=4:w=3:v=2;abc\x07";
    const first = try sizedFrame(&d, &screen, &stream, "\x1b[H\x1b[J\x1b[3;1Hx", true, "");
    defer gpa.free(first);
    try std.testing.expect(std.mem.indexOf(u8, first, big) != null);

    const same = try sizedFrame(&d, &screen, &stream, "", true, "");
    defer gpa.free(same);
    try std.testing.expectEqualStrings("", same);

    const touched = try sizedFrame(&d, &screen, &stream, "\x1b[2;10Hy", true, "");
    defer gpa.free(touched);
    try std.testing.expect(std.mem.indexOf(u8, touched, big) != null);

    const gone = try sizedFrame(&d, &screen, &stream, "\x1b[1;1H      \x1b[2;1H      ", false, "");
    defer gpa.free(gone);
    try std.testing.expect(std.mem.indexOf(u8, gone, "\x1b[1;1H") != null);
    try std.testing.expect(std.mem.indexOf(u8, gone, "\x1b[2;1H") != null);
    try std.testing.expect(std.mem.indexOf(u8, gone, "\x1b]66") == null);
}

test "sized text a later draw writes over is not written again, and its rows show what covers it" {
    const gpa = std.testing.allocator;
    var d: Diff = .{ .gpa = gpa, .io = std.testing.io };
    defer d.deinit();
    var screen: vt.Terminal = try .init(std.testing.io, gpa, .{ .cols = 20, .rows = 4, .max_scrollback_bytes = 0 });
    defer screen.deinit(gpa);
    var stream = screen.vtStream();
    defer stream.deinit();

    const first = try sizedFrame(&d, &screen, &stream, "\x1b[H\x1b[J", true, "");
    defer gpa.free(first);
    try std.testing.expect(std.mem.indexOf(u8, first, "\x1b]66") != null);

    // a pane drawn over the plan: the label is still drawn under it, then written over
    const covered = try sizedFrame(&d, &screen, &stream, "", true, "\x1b[1;1Hpane text\x1b[2;1Hmore");
    defer gpa.free(covered);
    try std.testing.expect(std.mem.indexOf(u8, covered, "\x1b]66") == null);
    try std.testing.expect(std.mem.indexOf(u8, covered, "pane") != null);

    const ticks = try sizedFrame(&d, &screen, &stream, "", true, "\x1b[1;1Hpane text\x1b[2;1Hmore!");
    defer gpa.free(ticks);
    try std.testing.expect(std.mem.indexOf(u8, ticks, "\x1b]66") == null);

    const got = try plain(gpa, &screen);
    defer gpa.free(got);
    try std.testing.expect(std.mem.indexOf(u8, got, "pane text") != null);
    var mark: [4]u8 = undefined;
    const n = try std.unicode.utf8Encode(parts.sized_mark, &mark);
    try std.testing.expect(std.mem.indexOf(u8, got, mark[0..n]) == null);
}

test "small sized text is marked over all its runs: a draw over its last cell drops it" {
    const gpa = std.testing.allocator;
    var d: Diff = .{ .gpa = gpa, .io = std.testing.io };
    defer d.deinit();
    var screen: vt.Terminal = try .init(std.testing.io, gpa, .{ .cols = 20, .rows = 4, .max_scrollback_bytes = 0 });
    defer screen.deinit(gpa);
    var stream = screen.vtStream();
    defer stream.deinit();

    // "abcde" is two runs of small text, six cells; the second frame writes over the sixth
    const afters = [_][]const u8{ "", "\x1b[1;6Hz" };
    for (afters, 0..) |after, i| {
        var cells: Writer.Allocating = .init(gpa);
        defer cells.deinit();
        d.begin();
        if (i == 0) try cells.writer.writeAll("\x1b[H\x1b[J");
        try parts.saySmall(&cells.writer, 0, 0, "abcde", .{ .r = 9, .g = 9, .b = 9 }, .{ .r = 0, .g = 0, .b = 0 });
        try cells.writer.writeAll(after);
        const got = try feedAndWrite(&d, &screen, &stream, cells.written(), 20, 4);
        defer gpa.free(got);
        try std.testing.expectEqual(i == 0, std.mem.indexOf(u8, got, "\x1b]66") != null);
        if (i == 1) try std.testing.expect(std.mem.indexOf(u8, got, "z") != null);
    }
}

test "a new size is a whole repaint" {
    const gpa = std.testing.allocator;
    var d: Diff = .{ .gpa = gpa, .io = std.testing.io };
    defer d.deinit();
    var out: Writer.Allocating = .init(gpa);
    defer out.deinit();
    try d.write(&out.writer, "\x1b[Hab", 10, 2);
    out.clearRetainingCapacity();
    try d.write(&out.writer, "\x1b[Hab", 12, 2);
    try std.testing.expect(std.mem.startsWith(u8, out.written(), "\x1b[H\x1b[J"));
}
