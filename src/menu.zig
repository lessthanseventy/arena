const std = @import("std");
const nav = @import("app.zig");

pub const Action = enum {
    /// The keys leave the terminal typed into for the list or the keys beside it, and go back.
    lists,
    typing,
    new_window,
    rename_window,
    move_left,
    move_right,
    full_width,
    wider,
    narrower,
    close_window,
    split_right,
    split_below,
    browser,
    close_pane,
    search,
    new_session,
    rename_session,
    session_up,
    session_down,
    jump,
    overview,
    home,
    report,
    detach,
    confirm_close,
    confirm_close_session,
    cancel,
    /// Of the leader menu: into the item's `sub`.
    group,
    /// Of the leader menu: the item's `press`, as a key of the plan's.
    plan,
    new_goal,
    auto,
};

/// The leader menu's levels: its root, and a group of actions under each of the root's keys.
pub const Group = enum { root, ticket, session, goal, pane, window, view, babylon };

pub const Item = struct {
    /// One cell wide.
    icon: []const u8,
    label: []const u8,
    /// The key that picks this item while the menu is open.
    key: u8,
    action: Action,
    /// The first of a group: a rule is drawn above it.
    group: bool = false,
    /// The first of the second column; the items after it are in that column too.
    column: bool = false,
    /// Of a `.group` item: the group it goes into.
    sub: Group = .root,
    /// Of a `.plan` item: the key of the plan's it presses.
    press: []const u8 = "",
    /// Not to be had on what is picked now: drawn dim, and picking it says `why`.
    off: bool = false,
    why: []const u8 = "",

    /// The item's key as the menu writes it, three cells wide.
    pub fn keyCell(item: Item, buf: *[5]u8) []const u8 {
        const name: []const u8 = switch (item.key) {
            '\r' => "⏎",
            ' ' => "␣",
            else => &.{item.key},
        };
        return std.fmt.bufPrint(buf, "{s}  ", .{name}) catch unreachable;
    }
};

pub const main = [_]Item{
    .{ .icon = "+", .label = "New window", .key = 'n', .action = .new_window },
    .{ .icon = "✎", .label = "Rename window", .key = 'r', .action = .rename_window },
    .{ .icon = "←", .label = "Move window left", .key = 'H', .action = .move_left },
    .{ .icon = "→", .label = "Move window right", .key = 'L', .action = .move_right },
    .{ .icon = "↔", .label = "Full width", .key = 'z', .action = .full_width },
    .{ .icon = "+", .label = "Wider", .key = '\'', .action = .wider },
    .{ .icon = "-", .label = "Narrower", .key = ';', .action = .narrower },
    .{ .icon = "×", .label = "Close window", .key = 'x', .action = .close_window },
    .{ .icon = "◫", .label = "Split pane right", .key = 'v', .action = .split_right, .group = true },
    .{ .icon = "⊟", .label = "Split pane below", .key = 's', .action = .split_below },
    .{ .icon = "◎", .label = "Browser window", .key = 'b', .action = .browser },
    .{ .icon = "×", .label = "Close pane", .key = 'c', .action = .close_pane },
    .{ .icon = "/", .label = "Search history", .key = '/', .action = .search },
    .{ .icon = "◇", .label = "New session", .key = 'S', .action = .new_session, .column = true },
    .{ .icon = "✎", .label = "Rename session", .key = 'R', .action = .rename_session },
    .{ .icon = "↑", .label = "Move session up", .key = 'K', .action = .session_up },
    .{ .icon = "↓", .label = "Move session down", .key = 'J', .action = .session_down },
    .{ .icon = "→", .label = "Go to", .key = 'p', .action = .jump },
    .{ .icon = "▦", .label = "Overview", .key = 'o', .action = .overview },
    .{ .icon = "◆", .label = "The plan", .key = 't', .action = .home },
    .{ .icon = "!", .label = "Report this", .key = '!', .action = .report },
    .{ .icon = "⎋", .label = "Detach", .key = 'q', .action = .detach },
};

pub const confirm = [_]Item{
    .{ .icon = "×", .label = "Close it", .key = 'y', .action = .confirm_close },
    .{ .icon = "↩", .label = "Keep it", .key = 'n', .action = .cancel },
};

pub const confirm_session = [_]Item{
    .{ .icon = "×", .label = "Close it", .key = 'y', .action = .confirm_close_session },
    .{ .icon = "↩", .label = "Keep it", .key = 'n', .action = .cancel },
};

pub const width = 38;
/// What a column of the box holds across, the border not counted.
pub const cell = 28;
/// Cells across a two-column box, border included; a view narrower than this gets one column.
pub const two_width = 2 * cell + 2;
/// Above the items: the border, a blank row, the heading and another blank row.
const first_row = 4;

pub const Menu = struct {
    items: []const Item,
    selected: usize = 0,
    /// Whether the view is wide enough for the items to stand in two columns.
    two: bool = false,
    /// What the box is headed with; the session's name when empty.
    title: []const u8 = "",
    /// Of the leader menu: the level open. None for a menu that is not the leader's.
    group: ?Group = null,
    /// Why the item last picked is off, in the foot until the next key.
    said: []const u8 = "",

    pub const Result = union(enum) { none, close, back, act: Item };

    fn picks(m: *Menu, item: Item) Result {
        if (!item.off) return .{ .act = item };
        m.said = if (item.why.len > 0) item.why else "not for what is picked";
        return .none;
    }

    /// Rows the box takes: under the last item a blank row, the key hints and the border.
    pub fn height(m: Menu) u16 {
        var last: u16 = 0;
        for (0..m.items.len) |i| last = @max(last, m.row(i));
        return last + 4;
    }

    /// One column, or two when the view is wide enough and an item starts the second.
    pub fn columns(m: Menu) u16 {
        if (m.two) for (m.items) |item| if (item.column) return 2;
        return 1;
    }

    /// Cells across the box, border included.
    pub fn boxWidth(m: Menu) u16 {
        return if (m.columns() == 2) two_width else width;
    }

    /// The column an item is in, from 0.
    pub fn columnOf(m: Menu, index: usize) usize {
        if (m.columns() == 2) for (m.items[0 .. index + 1]) |item| if (item.column) return 1;
        return 0;
    }

    /// Whether a rule is drawn above an item: in one column the second column's first item
    /// starts a group.
    pub fn ruled(m: Menu, index: usize) bool {
        const item = m.items[index];
        return item.group or (item.column and m.columns() == 1);
    }

    /// The row of the box an item is on.
    pub fn row(m: Menu, index: usize) u16 {
        const col = m.columnOf(index);
        var at: usize = first_row;
        for (m.items[0 .. index + 1], 0..) |_, i| {
            if (m.columnOf(i) != col) continue;
            if (i < index) at += 1;
            at += @intFromBool(m.ruled(i));
        }
        return @intCast(at);
    }

    /// One key press, as the terminal sent it: an item's own key picks it, Enter the selected
    /// one, the arrows move (j and k too, where no item has them), Escape closes, and Backspace
    /// in a group of the leader menu is back to its root.
    pub fn press(m: *Menu, key: []const u8) Result {
        m.said = "";
        if (key.len == 1) for (m.items) |item| {
            if (item.key == key[0]) return m.picks(item);
        };
        if (nav.isDown(key) or nav.isUp(key)) {
            m.selected = nav.movedPick(m.selected, m.items.len, key);
            return .none;
        }
        if (nav.isOpen(key)) return m.picks(m.items[m.selected]);
        const deep = m.group != null and m.group.? != .root;
        if (std.mem.eql(u8, key, "\x1b")) return if (deep) .back else .close;
        if (deep and nav.anyKey(key, &.{ "\x7f", "\x08" })) return .back;
        return .none;
    }

    /// A click at (`x`, `y`) of the box, from its top left corner: an item's row picks it.
    pub fn click(m: Menu, x: usize, y: usize) Result {
        if (x == 0 or x >= m.boxWidth() - 1) return .none;
        const col = if (m.columns() == 2) (x - 1) / cell else 0;
        for (m.items, 0..) |item, i| if (m.columnOf(i) == col and m.row(i) == y) return if (item.off) .none else .{ .act = item };
        return .none;
    }
};

/// The rows a jump prompt (the switcher) lists under its text, and its box's width.
pub const jump_rows = 10;
pub const switcher_w = 72;

/// A line of text being typed: a new name, or part of the name of a window to jump to.
pub const Prompt = struct {
    what: What,
    buf: [600]u8 = undefined,
    len: usize = 0,
    /// Of a words prompt: the id of the Your move item it answers; of a why prompt: the ticket's
    /// number; of a tried prompt: the ticket's number, a colon and the check's.
    target: [32]u8 = undefined,
    target_len: usize = 0,
    /// Which of the windows listed under a jump prompt Enter goes to.
    selected: usize = 0,
    /// The last search found nothing.
    missed: bool = false,
    /// Of the switcher: the keys type into the filter even while it is empty.
    filtering: bool = false,

    pub const What = enum { window, session, jump, search, report, words, why, find, tried, setting };
    pub const Result = enum { none, cancel, commit, up, down };

    /// Rows the box takes; the first of a jump prompt's windows is on row `list_row`.
    pub fn height(p: *const Prompt) u16 {
        return if (p.what == .jump) 9 + jump_rows else 8;
    }

    pub const list_row = 6;

    /// The first of a jump prompt's rows shown: the box scrolls to keep the picked one in it.
    pub fn top(p: *const Prompt) usize {
        return p.selected +| 1 -| jump_rows;
    }

    pub fn text(p: *const Prompt) []const u8 {
        return p.buf[0..p.len];
    }

    pub fn item(p: *const Prompt) []const u8 {
        return p.target[0..p.target_len];
    }

    /// Whether the text runs over several lines: what answers something is written in a modal.
    pub fn multiline(p: *const Prompt) bool {
        return p.what == .words or p.what == .tried;
    }

    /// Shift+Enter, as a terminal with the kitty keyboard protocol or modifyOtherKeys sends it,
    /// and Ctrl+J, which every terminal can.
    fn isNewline(key: []const u8) bool {
        for ([_][]const u8{ "\n", "\x1b[13;2u", "\x1b[27;2;13~" }) |new| if (std.mem.eql(u8, key, new)) return true;
        return false;
    }

    /// One key press: Enter commits, Escape cancels, Backspace takes a character back, and the
    /// arrows, Tab, Ctrl+N and Ctrl+P are `up` and `down`, for a list under the text. Of a
    /// multiline prompt, Shift+Enter and Ctrl+J add a line.
    pub fn press(p: *Prompt, key: []const u8) Result {
        if (p.multiline() and isNewline(key)) {
            if (p.len < p.buf.len - 4) {
                p.buf[p.len] = '\n';
                p.len += 1;
            }
            return .none;
        }
        if (std.mem.eql(u8, key, "\r")) return .commit;
        if (std.mem.eql(u8, key, "\x1b")) return .cancel;
        for ([_][]const u8{ "\x1b[A", "\x1bOA", "\x10" }) |up| if (std.mem.eql(u8, key, up)) return .up;
        for ([_][]const u8{ "\x1b[B", "\x1bOB", "\x0e", "\t" }) |down| if (std.mem.eql(u8, key, down)) return .down;
        if (key.len != 1) return .none;
        const byte = key[0];
        if (byte == 0x7f or byte == 0x08) {
            p.selected = 0;
            while (p.len > 0) {
                p.len -= 1;
                if (p.buf[p.len] & 0xC0 != 0x80) break;
            }
        } else if (byte >= 0x20) {
            p.selected = 0;
            // room is kept for the rest of a character begun before the end
            const continues = byte & 0xC0 == 0x80;
            if (p.len < if (continues) p.buf.len else p.buf.len - 4) {
                p.buf[p.len] = byte;
                p.len += 1;
            }
        }
        return .none;
    }
};

/// How well `text` answers `query`, letter case aside: 0 when it holds it whole, 1 when it holds
/// its letters in order, null when it does neither.
pub fn fuzzy(query: []const u8, text: []const u8) ?u1 {
    if (std.ascii.findIgnoreCase(text, query) != null) return 0;
    var matched: usize = 0;
    for (text) |c| {
        if (matched < query.len and std.ascii.toLower(c) == std.ascii.toLower(query[matched])) matched += 1;
    }
    return if (matched == query.len) 1 else null;
}

test "a query matches whole, then as letters in order, whatever the case" {
    try std.testing.expectEqual(@as(?u1, 0), fuzzy("", "work claude"));
    try std.testing.expectEqual(@as(?u1, 0), fuzzy("CLAU", "work claude"));
    try std.testing.expectEqual(@as(?u1, 1), fuzzy("wkcl", "work claude"));
    try std.testing.expectEqual(@as(?u1, null), fuzzy("clw", "work claude"));
}

test "keys move and stop at the ends, pick, and close" {
    var m: Menu = .{ .items = &main };
    try std.testing.expectEqual(Menu.Result.none, m.press("k"));
    try std.testing.expectEqual(@as(usize, 0), m.selected);
    _ = m.press("\x1b[B");
    try std.testing.expectEqual(@as(usize, 1), m.selected);
    _ = m.press("k");
    try std.testing.expectEqual(@as(usize, 0), m.selected);
    _ = m.press("j");
    try std.testing.expectEqual(Action.rename_window, m.press("\r").act.action);
    try std.testing.expectEqual(Action.new_session, m.press("S").act.action);
    try std.testing.expectEqual(Menu.Result.close, m.press("\x1b"));
    try std.testing.expectEqual(Menu.Result.none, m.press("?"));
    try std.testing.expectEqual(Menu.Result.none, m.press("\x7f"));
}

test "an item's own key wins over moving, an item that is off picks nothing, and Backspace is back from a group" {
    const items = [_]Item{
        .{ .icon = "↓", .label = "Move down", .key = 'j', .action = .plan, .press = "J" },
        .{ .icon = "×", .label = "Close", .key = 'x', .action = .plan, .press = ">", .off = true },
    };
    var m: Menu = .{ .items = &items, .group = .ticket };
    try std.testing.expectEqualStrings("J", m.press("j").act.press);
    try std.testing.expectEqual(Menu.Result.none, m.press("x"));
    try std.testing.expectEqual(Menu.Result.none, m.click(5, 5));
    try std.testing.expectEqual(Menu.Result.back, m.press("\x7f"));
    m.group = .root;
    try std.testing.expectEqual(Menu.Result.none, m.press("\x7f"));
    var buf: [5]u8 = undefined;
    try std.testing.expectEqualStrings("⏎  ", (Item{ .icon = "", .label = "", .key = '\r', .action = .plan }).keyCell(&buf));
}

test "a click picks the item on its row; rules, padding and border pick nothing" {
    const c: Menu = .{ .items = &confirm };
    try std.testing.expectEqual(Action.confirm_close, c.click(5, 4).act.action);
    try std.testing.expectEqual(Action.cancel, c.click(5, 5).act.action);
    try std.testing.expectEqual(Menu.Result.none, c.click(5, 0));
    try std.testing.expectEqual(Menu.Result.none, c.click(5, 2));
    try std.testing.expectEqual(Menu.Result.none, c.click(5, 6));
    try std.testing.expectEqual(Menu.Result.none, c.click(0, 4));
    try std.testing.expectEqual(@as(u16, 9), c.height());

    const m: Menu = .{ .items = &main };
    try std.testing.expectEqual(Action.close_window, m.click(5, 11).act.action);
    try std.testing.expectEqual(Menu.Result.none, m.click(5, 12));
    try std.testing.expectEqual(Action.split_right, m.click(5, 13).act.action);

    const two: Menu = .{ .items = &main, .two = true };
    try std.testing.expectEqual(Action.close_window, two.click(5, 11).act.action);
    try std.testing.expectEqual(Action.new_session, two.click(35, 4).act.action);
    try std.testing.expectEqual(Action.detach, two.click(35, 12).act.action);
    try std.testing.expectEqual(Menu.Result.none, two.click(35, 13));
    try std.testing.expectEqual(Menu.Result.none, two.click(two.boxWidth() - 1, 4));
    try std.testing.expect(two.height() <= 23);
}

test "a prompt takes text, whole characters back, and no more than fits" {
    var p: Prompt = .{ .what = .window };
    for ("né") |byte| _ = p.press(&.{byte});
    try std.testing.expectEqualStrings("né", p.text());
    _ = p.press("\x7f");
    try std.testing.expectEqualStrings("n", p.text());
    try std.testing.expectEqual(Prompt.Result.up, p.press("\x1b[A"));
    try std.testing.expectEqual(Prompt.Result.down, p.press("\t"));
    try std.testing.expectEqual(Prompt.Result.none, p.press("\x1b[C"));
    for (0..700) |_| _ = p.press("a");
    try std.testing.expectEqual(@as(usize, 596), p.len);
    try std.testing.expectEqual(Prompt.Result.commit, p.press("\r"));
    try std.testing.expectEqual(Prompt.Result.cancel, p.press("\x1b"));
}

test "a words prompt takes Shift+Enter and Ctrl+J as a new line, and ⏎ sends; a name takes neither" {
    var p: Prompt = .{ .what = .words };
    for ("one") |byte| _ = p.press(&.{byte});
    try std.testing.expectEqual(Prompt.Result.none, p.press("\x1b[13;2u"));
    for ("two") |byte| _ = p.press(&.{byte});
    _ = p.press("\x1b[27;2;13~");
    _ = p.press("\n");
    try std.testing.expectEqualStrings("one\ntwo\n\n", p.text());
    try std.testing.expectEqual(Prompt.Result.commit, p.press("\r"));

    var name: Prompt = .{ .what = .window };
    _ = name.press("\n");
    try std.testing.expectEqualStrings("", name.text());
}
