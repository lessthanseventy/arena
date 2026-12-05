//! arena's card actions and the card modal: what a card's buttons do, how its head and rows are laid out, and its keys.
const std = @import("std");
const keys = @import("keys.zig");
const menu = @import("menu.zig");
const tickets = @import("board.zig");
const feed = @import("feed.zig");
const model = @import("model.zig");
const Window = model.Window;
const draw = @import("draw.zig");
const bench = @import("parts.zig");
const text_mod = @import("text.zig");
const plan_ctl = @import("plan_ctl.zig");
const grab_mod = @import("grab.zig");
const app_mod = @import("app.zig");
const App = app_mod.App;
const CardHead = App.CardHead;
const ModalButton = App.ModalButton;
const ModalAction = App.ModalAction;
const max_ask_options = app_mod.max_ask_options;
const max_sub_rows = App.max_sub_rows;
const give_rows = app_mod.give_rows;
const givable = app_mod.givable;
const waited = app_mod.waited;
const detailWidth = app_mod.detailWidth;
const DetailLines = app_mod.DetailLines;
const Agent = App.Agent;
const win_move = @import("win_move.zig");
const win_into = @import("win_into.zig");
const win_detail = @import("win_detail.zig");
const runcheck = @import("runcheck.zig");
const CardAction = App.CardAction;
const ModalRect = App.ModalRect;
const anyKey = app_mod.anyKey;
const isOpen = app_mod.isOpen;
const isBack = app_mod.isBack;
const isDown = app_mod.isDown;
const isUp = app_mod.isUp;
const captured = app_mod.captured;

const Writer = std.Io.Writer;
/// Whether babylon holds `card` in its pipeline for the human to land or send back.
fn heldCard(card: *const tickets.Card) bool {
    return if (card.stage) |stage| std.mem.eql(u8, stage, "held") else false;
}

/// A ticket handed in and not yet landed or failed: withdrawing takes it back out.
fn inPipeline(card: *const tickets.Card) bool {
    const stage = card.stage orelse return false;
    return card.status == .review and !std.mem.eql(u8, stage, "landed") and !std.mem.eql(u8, stage, "failed");
}

fn queued(card: *const tickets.Card) bool {
    return card.status == .review and std.mem.eql(u8, card.stage orelse "", "queued");
}

/// The actions `card` has: go while a proposal is open on it, a Claude holds it or it can be
/// started, no beside a proposal, give while it is free to claim, close while still to do or
/// in the backlog and reopen once done, to todo while in the backlog, and edit and priority
/// until it is tried or done (a backlog ticket has no priority). A ticket to try or done keeps
/// only what its state can use. While in the pipeline it has withdraw, and bump while queued.
pub fn cardActions(card: *const tickets.Card, out: *[12]CardAction) []CardAction {
    var n: usize = 0;
    const open = card.status != .@"try" and card.status != .done;
    const held = heldCard(card);
    const all = [_]struct { CardAction, bool }{
        .{ .land, held },                                                                     .{ .send_back, held },
        .{ .go, open and (card.proposal != null or card.holder() != null or givable(card)) }, .{ .no, card.proposal != null },
        .{ .handoff, card.status == .doing and card.holder() != null },                       .{ .give, givable(card) },
        .{ .edit, open },                                                                     .{ .priority, open and card.status != .backlog },
        .{ .close, card.status == .todo or card.status == .backlog },                         .{ .reopen, card.status == .done },
        .{ .to_todo, card.status == .backlog },                                               .{ .to_next, card.status == .todo or card.status == .backlog },
        .{ .goal, open and !card.isEpic() },                                                  .{ .drive, open and card.isEpic() and card.status != .backlog },
        .{ .new_ticket, open and card.isEpic() and card.status != .backlog },                 .{ .gate, card.status == .review },
        .{ .pull, inPipeline(card) },                                                         .{ .bump, queued(card) },
    };
    for (all) |pair| if (pair[1]) {
        out[n] = pair[0];
        n += 1;
    };
    return out[0..n];
}

/// `cardActions`, and cancel run while the Claude holding `card` has a menard run going.
pub fn actionsOf(app: *const App, card: *const tickets.Card, out: *[12]CardAction) []CardAction {
    const have = cardActions(card, out);
    if (app.cancellableOf(card) == null or have.len == out.len) return have;
    out[have.len] = .cancel_run;
    return out[0 .. have.len + 1];
}

/// Edit opens $EDITOR in a window of its own; priority is asked for, low, med or high;
/// close and reopen move a ticket between to do and done, the columns between being a claim's
/// and the pipeline's. Each through babylon's command line. An action the picked card has not
/// does nothing.
pub fn act(app: *App, action: CardAction) !void {
    const view = if (app.home) |*open| open else return;
    const card = modalCard(app) orelse plan_ctl.pickedCard(app) orelse return;
    if (action == .open) {
        _ = try app.openDetail(card.id);
        return;
    }
    var have: [12]CardAction = undefined;
    if (std.mem.indexOfScalar(CardAction, actionsOf(app, card, &have), action) == null) {
        var why: [96]u8 = undefined;
        if (action == .handoff) try app.sentRefused(std.fmt.bufPrint(&why, "no Claude holds #{d}: there is nobody to hand it off", .{card.id}) catch return);
        if (action == .give) try app.sentRefused(std.fmt.bufPrint(&why, "#{d} cannot be given: {s}", .{ card.id, if (card.holder() != null) "a Claude holds it already" else if (card.isEpic()) "it is a goal, give one of its steps" else if (card.blocked_by.len > 0) "it waits on another ticket" else "only a ticket to do can be" }) catch return);
        return;
    }
    switch (action) {
        .go => if (card.proposal) |proposal| try settleProposal(app, "go", proposal.id, card.id) else try goCard(app, card),
        .no => if (card.proposal) |proposal| try settleProposal(app, "no", proposal.id, card.id),
        .give => try app.openGive(card.id),
        .edit => try ticketWindow(app, "babylon edit {d}", .{card.id}),
        .priority => plan_ctl.ask(app, .priority, card.id),
        .close => if (card.status == .backlog) plan_ctl.openClose(app, card.id) else plan_ctl.ask(app, .close, card.id),
        .to_next => {
            if (card.status == .backlog) try app.tellBabylon("babylon update {d} --status todo", .{card.id});
            try plan_ctl.toNext(app, card.id, false);
        },
        .goal => {
            view.detail = null;
            win_into.open(app, card.id);
        },
        .drive => try plan_ctl.drive(app, card.id),
        .new_ticket => try plan_ctl.newTicketIn(app, card.id),
        .handoff => try askHandoff(app, card),
        .gate => try app.openGate(card.id),
        .pull => plan_ctl.ask(app, .pull, card.id),
        .bump => try app.tellBabylon("babylon bump {d}", .{card.id}),
        .cancel_run => {
            plan_ctl.ask(app, .cancel_run, (app.runningOf(card) orelse return).id);
            app.asking.?.ticket = card.id;
        },
        // landed, sent back or reopened, the card has nothing more to ask: it closes on the next thing
        .land => {
            try settleProposal(app, "land", card.id, card.id);
            view.detail = null;
        },
        .send_back => {
            try settleProposal(app, "back", card.id, card.id);
            view.detail = null;
        },
        // a card open over the plan has asked already, in its own foot
        .reopen => if (view.detail != null) {
            try app.tellBabylon("babylon update {d} --status todo", .{card.id});
            view.detail = null;
        } else plan_ctl.ask(app, .reopen, card.id),
        .to_todo => try app.tellBabylon("babylon update {d} --status todo", .{card.id}),
        .open => unreachable,
    }
}

/// Goes to the Claude holding the card picked, closing home; with none, starts one on a free
/// card, babylon refusing what it will not start and saying why.
pub fn goCard(app: *App, card: *const tickets.Card) !void {
    const pane = card.holder() orelse {
        if (!givable(card)) return;
        var id_buf: [12]u8 = undefined;
        var key_buf: [24]u8 = undefined;
        const key = std.fmt.bufPrint(&key_buf, "card:{d}", .{card.id}) catch unreachable;
        if (!app.takeOff(key, card.id, "start")) return;
        _ = try app.runMarked("start", &.{ "babylon", "start", std.fmt.bufPrint(&id_buf, "{d}", .{card.id}) catch return }, true, key);
        return;
    };
    try app.openClaude(pane);
}

/// The session holding `card` is asked to hand it off through babylon's inbox (`babylon say`),
/// marked as the human's word: it commits what is uncommitted, then calls handoff.
pub fn askHandoff(app: *App, card: *const tickets.Card) !void {
    const pane = card.holder() orelse return;
    var pane_buf: [16]u8 = undefined;
    var text_buf: [128]u8 = undefined;
    _ = try app.runMarked("sent", &.{
        "babylon",
        "say",
        try std.fmt.bufPrint(&pane_buf, "%{d}", .{pane}),
        try std.fmt.bufPrint(&text_buf, "Your human asks you to hand #{d} off: commit what is uncommitted as a WIP commit, then call handoff.", .{card.id}),
    }, false, null);
}

const blank: [200]u8 = @splat(' ');
const row_ok_label = "✓";
const row_no_label = "✗";

/// The cells of an untried check's `y` and `n` buttons and the gap between them.
fn pairWidth() usize {
    const ok: ModalButton = .{ .action = .{ .row_ok = 0 }, .key = "y", .label = row_ok_label, .x = 0, .y = 0 };
    const no: ModalButton = .{ .action = .{ .row_no = 0 }, .key = "n", .label = row_no_label, .x = 0, .y = 0 };
    return ok.width() + 1 + no.width();
}

/// The cells of a check's first row the pick button leaves for its text, in a modal `rect_w` wide.
fn pickRoom(rect_w: usize) usize {
    return rect_w -| 4 -| pairWidth() -| 4;
}

/// The cells a check's rows are drawn in, the `▸` of the lit one counted: the pick button's text
/// room while it has `y`/`n` after it, else the whole `inner`.
pub fn checkRoom(rect_w: usize, inner: usize, untried: bool) usize {
    return (if (untried) pickRoom(rect_w) else inner) -| 1;
}

/// A card's `its Claude:` line, unwrapped: its state, how long ago and its last words.
pub fn claudeSaid(app: *const App, buf: []u8, win: *const Window) []const u8 {
    var ago_buf: [8]u8 = undefined;
    const state = if (win.claude == .none) "" else @tagName(win.claude);
    return std.fmt.bufPrint(buf, "its Claude: {s} {s} \u{b7} {s}", .{ state, draw.ago(&ago_buf, app.epoch, win.since), win.detail() }) catch "its Claude";
}

/// The rows of the card's foot an `its Claude:` line may take: what the head and the note leave
/// of `total`, bar one for the body.
pub fn claudeLeft(total: usize, note_rows: usize, head_n: usize) usize {
    return @min(3, total -| note_rows -| head_n -| 1);
}

/// The frame of the modal open over the board, centred over it, when there is room for one.
pub fn modalRect(app: *const App) ?ModalRect {
    if ((app.home orelse return null).detail == null) return null;
    return app.columnRect();
}

/// The card the open modal shows: the one its buttons act on.
pub fn modalCard(app: *const App) ?*const tickets.Card {
    const view = app.home orelse return null;
    return app.cardById(view.detail orelse return null);
}

/// Fills `head` with the card's title whole, its repo, priority, stage, holder and age, what blocks
/// it, the question it asks with its options, and what it was sent back for.
pub fn cardHead(card: *const tickets.Card, inner: usize, epoch: i64, words: bool, head: *CardHead) void {
    cardHeadOpen(card, inner, epoch, words, null, true, false, null, false, null, head);
}

/// Where babylon serves ticket `id`'s page to try it, on its own port.
pub fn tryUrl(buf: []u8, id: u32) []const u8 {
    return std.fmt.bufPrint(buf, "http://localhost:4050/try/{d}", .{id}) catch "";
}

/// Whether `card` shows its try sheet and checks: it is to try, and its ask was not the item
/// picked.
pub fn sheetShown(card: *const tickets.Card, ask_first: bool) bool {
    return card.status == .@"try" and card.checks.len > 0 and !(ask_first and card.ask != null);
}

/// `sheetShown` for the open modal.
pub fn sheeted(app: *const App, card: *const tickets.Card) bool {
    const view = app.home orelse return false;
    return sheetShown(card, view.ask_first);
}

/// Whether the open modal shows the ask of ticket `id`'s card.
pub fn showsAsk(app: *const App, id: u32) bool {
    const view = app.home orelse return false;
    const card = app.cardById(id) orelse return false;
    return card.ask != null and !sheetShown(card, view.ask_first);
}

/// `cardHead`; a to-try card with a try sheet leads with it and its checks, and `details` says
/// whether the facts it folds under its `details` row are in.
pub fn cardHeadOpen(card: *const tickets.Card, inner: usize, epoch: i64, words: bool, interview: ?Interview, details: bool, ask_first: bool, squeeze: ?CardHead.Fit, big: bool, moved: ?*const tickets.Card, head: *CardHead) void {
    head.* = .{};
    if (sheetShown(card, ask_first)) if (card.@"try") |sheet| {
        if (moved) |other| movedLine(head, other);
        sheetHead(card, sheet, inner, head);
        checkHead(card, ask_first, inner, squeeze, head);
        head.fold = head.n;
        head.add(.fold, "", .{});
        if (details) factsHead(card, inner, epoch, words, interview, squeeze, big, null, head);
        return;
    };
    factsHead(card, inner, epoch, words, interview, squeeze, big, moved, head);
    checkHead(card, ask_first, inner, squeeze, head);
}

/// What leads a card's line saying its session works another ticket.
pub const moved_lead = "its session is now on ";

fn movedLine(head: *CardHead, other: *const tickets.Card) void {
    head.add(.moved, moved_lead ++ "#{d} {s} \u{b7} f follows it", .{ other.id, other.name() });
}

fn sheetHead(card: *const tickets.Card, sheet: tickets.TrySheet, inner: usize, head: *CardHead) void {
    head.wrapped(.sheet, inner, 2, "TRY IT \u{b7} #{d} {s}", .{ card.id, card.title });
    if (sheet.changed.len > 0) {
        head.add(.sheet, "What changed for you:", .{});
        head.wrapped(.sheet, inner, 4, "{s}", .{sheet.changed});
    }
    for (sheet.steps, 1..) |step, n| head.wrapped(.sheet, inner, 3, "{d}. {s}", .{ n, step });
    if (sheet.right.len > 0) head.wrapped(.sheet, inner, 3, "\u{2713} right: {s}", .{sheet.right});
    if (sheet.wrong.len > 0) head.wrapped(.sheet, inner, 3, "\u{2717} wrong: {s}", .{sheet.wrong});
    head.page = head.n;
    head.add(.page, "", .{});
}

fn factsHead(card: *const tickets.Card, inner: usize, epoch: i64, words: bool, interview: ?Interview, squeeze: ?CardHead.Fit, big: bool, moved: ?*const tickets.Card, head: *CardHead) void {
    const letters = bench.bigRoom(inner);
    // kitty cannot even out the middle lines of a block of three or more big lines
    if (big and text_mod.fitsTwoLines(card.title, letters)) head.wrapBig(card.title, letters) else head.wrap(.plain, card.title, inner, head.lines.len);
    var meta: [256]u8 = undefined;
    var wr: Writer = .fixed(&meta);
    wr.print("{s} · {s} · {s}", .{ card.repo orelse "no repo", card.priority, @tagName(card.status) }) catch {};
    if (card.stage) |stage| wr.print(" · {s}", .{stage}) catch {};
    if (card.heldBy()) |pane| wr.print(" · held by {s}", .{pane}) catch {};
    if (tickets.epochOf(card.inserted_at)) |at| {
        var age: [8]u8 = undefined;
        wr.print(" · filed {s}", .{waited(&age, epoch - at)}) catch {};
    }
    head.add(.dim, "{s}", .{wr.buffered()});
    if (card.handed_off_from) |pane| head.add(.dim, "handed off from {s}", .{pane});
    if (moved) |other| movedLine(head, other);
    if (card.blocked_by.len > 0) {
        wr = .fixed(&meta);
        wr.writeAll("waits on") catch {};
        for (card.blocked_by) |id| wr.print(" #{d}", .{id}) catch {};
        head.add(.dim, "{s}", .{wr.buffered()});
    }
    if (card.phase_detail) |detail| for (detail.waits_on) |gate| {
        wr = .fixed(&meta);
        wr.writeAll("waits on ") catch {};
        gate.say(&wr);
        if (gate.log) |log| wr.print(" \u{b7} log {s}", .{log}) catch {};
        head.wrapped(.dim, inner, 2, "{s}", .{wr.buffered()});
    };
    if (card.clash) |said| head.add(.warn, "◷ {s}", .{said});
    for (card.overlaps) |overlap| {
        wr = .fixed(&meta);
        for (overlap.files, 0..) |file, i| wr.print("{s}{s}", .{ if (i > 0) ", " else "", file }) catch {};
        if (overlap.worse())
            head.add(.warn, "⚠ overlaps #{d}: {s} · lines, a conflict is likely", .{ overlap.ticket, wr.buffered() })
        else
            head.add(.dim, "overlaps #{d}: {s} · file", .{ overlap.ticket, wr.buffered() });
    }
    if (card.proposal) |proposal| head.add(.warn, "▲ proposed: {s}", .{proposal.why});
    if (card.ask) |ask| {
        head.add(.warn, "▲ asks: {s}", .{ask.question});
        if (tickets.epochOf(ask.asked_at)) |at| {
            var age: [8]u8 = undefined;
            head.add(.dim, "waiting {s}", .{waited(&age, epoch - at)});
        }
        if (interview) |iv| {
            if (iv.list.len > 0) {
                interviewHead(iv, inner, head);
            } else {
                var rest = std.mem.splitScalar(u8, iv.text, '\n');
                while (rest.next()) |question| head.wrap(.dim, question, inner, 3);
            }
        }
        head.options = head.n;
        const interview_rows: usize = if (interview) |iv| (if (iv.list.len > 0) 2 else 1) else 0;
        for (0..@min(ask.options.len, max_ask_options) + interview_rows + @intFromBool(words)) |_| head.add(.options, "", .{});
    }
    var found: [3]tickets.Answered = undefined;
    for (card.reopenables(&found), 0..) |a, i| head.wrapped(.dim, inner, 2, "{c} ✓ asked #{d} {s}: {s}", .{ reopen_keys[i], a.id, a.heading, a.answer });
    if (card.status == .done) {
        head.add(.dim, "", .{});
        head.add(.heading, "What changed for you", .{});
        const changed = if (card.@"try") |sheet| sheet.changed else "";
        head.wrap(.sheet, if (changed.len > 0) changed else card.name(), inner, 4);
        if (card.checks.len > 0) {
            head.add(.dim, "", .{});
            head.add(.heading, "Checks", .{});
        }
        head.checkLines(.mark, card.checks, inner, if (squeeze) |f| .{ .rows = f.rows, .pick = null, .rect_w = f.rect_w } else null);
    }
}

const choice_lead = 4;

/// The question in focus of `iv`, whole: its head and the dots of which questions differ from the recommended, its words, each option numbered and wrapped under its number, and the picked option's risks.
fn interviewHead(iv: Interview, inner: usize, head: *CardHead) void {
    const at = @min(iv.focus, iv.list.len - 1);
    const q = iv.list[at];
    head.add(.warn, "question {d} of {d}", .{ at + 1, iv.list.len });
    var dots: [max_questions * 6 + 40]u8 = undefined;
    var wr: Writer = .fixed(&dots);
    var changed: usize = 0;
    for (iv.list, 0..) |other, i| {
        const differs = iv.picked[i] != picks.recommended(other);
        changed += @intFromBool(differs);
        const dot = if (differs) "\u{25c9}" else "\u{25cb}";
        if (i == at) wr.print("[{s}]", .{dot}) catch {} else wr.print(" {s} ", .{dot}) catch {};
    }
    wr.print("  {d} changed from recommended", .{changed}) catch {};
    head.add(.dim, "{s}", .{wr.buffered()});
    head.wrap(.plain, q.question, inner, head.lines.len);
    const recommended = picks.recommended(q);
    const picked = iv.picked[at];
    for (q.options[0..@min(q.options.len, max_ask_options)], 1..) |option, number| {
        var lines = DetailLines.init(option, inner -| choice_lead);
        var first = true;
        while (lines.next()) |line| : (first = false) {
            const line_at = head.n;
            if (first)
                head.add(.choice, "{d} {s} {s}", .{ number, if (number == recommended) "\u{2605}" else " ", line })
            else
                head.add(.choice, "    {s}", .{line});
            if (head.n > line_at) {
                head.of[line_at] = @intCast(number);
                head.more[line_at] = !first;
            }
        }
        if (number == picked) if (q.risks) |risks| if (risks.len > 0) {
            var said = DetailLines.init(risks, inner -| choice_lead -| 7);
            var lead = true;
            while (said.next()) |line| : (lead = false) head.add(.dim, "    {s}{s}", .{ if (lead) "risks: " else "       ", line });
        };
    }
    head.add(.dim, "\u{2605} recommended, and picked until you pick another", .{});
}

fn checkHead(card: *const tickets.Card, ask_first: bool, inner: usize, squeeze: ?CardHead.Fit, head: *CardHead) void {
    if (sheetShown(card, ask_first)) {
        var tried: usize = 0;
        for (card.checks) |check| tried += @intFromBool(check.tried());
        if (card.installing())
            head.add(.warn, "▲ installs first: try it once #{d} is installed", .{card.id})
        else
            head.add(.warn, "▲ try it: {d} of {d} tried", .{ tried, card.checks.len });
        head.checks = head.n;
        head.checkLines(.check, card.checks, inner, squeeze);
    }
}

/// `cardHead` for the open modal: a to-try card's rows end with what arena says of the check
/// it ran, or asks to run.
pub fn modalHead(app: *const App, card: *const tickets.Card, inner: usize, words: bool, head: *CardHead) void {
    var squeeze: ?CardHead.Fit = null;
    if (modalRect(app)) |rect| {
        const pick: ?usize = if (app.home) |view| (if (card.checks.len > 0) @min(@max(view.check_pick, 1), card.checks.len) - 1 else null) else null;
        var note_rows: usize = 0;
        if (card.status == .done) {
            var lines = DetailLines.init(card.session_note, inner);
            while (lines.next()) |_| note_rows += 1;
        }
        const ask_first = if (app.home) |view| view.ask_first else false;
        var after: usize = @intFromBool(sheetShown(card, ask_first) and card.@"try" != null);
        if (sheetShown(card, ask_first)) {
            var id: [24]u8 = undefined;
            const refusal = app.refusalOf(std.fmt.bufPrint(&id, "try:{d}", .{card.id}) catch "") orelse "";
            if (refusal.len > 0) after += std.mem.count(u8, refusal, "\n") + 1;
        }
        var claude: usize = 0;
        if (claudeOf(app, card)) |win| {
            var said: [320]u8 = undefined;
            var lines = DetailLines.init(claudeSaid(app, &said, win), inner);
            while (lines.next()) |_| claude += 1;
            claude = @min(claude, 3);
            after += @min(win.subs(), max_sub_rows) + @intFromBool(win.text(.background).len > 0);
        }
        squeeze = .{ .rows = rect.h -| 4 -| claude -| note_rows -| after -| 1, .pick = pick, .rect_w = rect.w };
    }
    var interview: ?Interview = null;
    if (askAll(app, card)) |a| {
        interview = .{ .text = a.need.questions, .list = a.need.question_list[0..@min(a.need.question_list.len, max_questions)] };
        for (interview.?.list, 0..) |q, i| interview.?.picked[i] = if (app.home) |view| picks.of(picks.get(view.picks, i), q) else picks.recommended(q);
        if (app.home) |view| interview.?.focus = view.q_pick;
    }
    cardHeadOpen(card, inner, app.epoch, words, interview, if (app.home) |view| view.details else false, if (app.home) |view| view.ask_first else false, squeeze, app.sized_text and app.roles != null, if (app.board) |*b| b.movedOn(card) else null, head);
    win_detail.stackHead(app, card, head);
    if (card.isEpic()) win_detail.epicHead(app, card, head);
    var close_id: [24]u8 = undefined;
    if (app.refusalOf(std.fmt.bufPrint(&close_id, "close:{d}", .{card.id}) catch "")) |said| {
        if (!std.mem.eql(u8, said, "ok")) head.add(.warn, "✗ not closed: {s}", .{said}) else if (card.status == .done) head.add(.plain, "✓ closed", .{});
    }
    if (app.home) |view| if (view.reopening_ask) |ask| {
        // the key that asked, so E or V says to press itself again
        var found: [3]tickets.Answered = undefined;
        var again: u8 = 'R';
        for (card.reopenables(&found), 0..) |a, i| {
            if (a.id == ask) again = reopen_keys[i];
        }
        head.add(.warn, "reopen ask #{d}? {c} again", .{ ask, again });
    };
    var reopen_id: [24]u8 = undefined;
    if (app.refusalOf(std.fmt.bufPrint(&reopen_id, "reopen:{d}", .{card.id}) catch "")) |said| head.add(.warn, "✗ not reopened: {s}", .{said});
    if (card.ask != null) if (app.board) |*b| if (b.askNeed(card.id)) |need| {
        if (app.flying(need.id, null) != null) {
            head.add(.plain, "sending…", .{});
        } else if (app.refusalOf(need.id)) |said| head.add(.warn, "✗ not sent: {s}", .{said});
    };
    var flight_id: [24]u8 = undefined;
    if (card.holder() == null) if (app.refusalOf(std.fmt.bufPrint(&flight_id, "card:{d}", .{card.id}) catch "")) |said| head.add(.warn, "✗ {s}", .{said});
    if (!sheeted(app, card)) return;
    var id: [24]u8 = undefined;
    const note = app.refusalOf(std.fmt.bufPrint(&id, "try:{d}", .{card.id}) catch return) orelse return;
    var rows = std.mem.splitScalar(u8, note, '\n');
    // under a sheet the first dim row is not the facts' chips, so these say themselves as a shell's do
    const kind: CardHead.Kind = if (head.fold != null) .shell else .dim;
    while (rows.next()) |row| head.add(kind, "{s}", .{row});
}

/// Whether the pick of a to-try card with a sheet is on its `details` row, past its checks.
pub fn onFold(app: *const App, card: *const tickets.Card) bool {
    const view = app.home orelse return false;
    return sheeted(app, card) and card.@"try" != null and view.check_pick > card.checks.len;
}

/// Whether the card's body is folded away under its `details` row.
pub fn bodyHidden(app: *const App, card: *const tickets.Card) bool {
    const view = app.home orelse return false;
    return sheeted(app, card) and card.@"try" != null and !view.details;
}

/// Check `n` of ticket `id` as its Your move item gives it, with the doc or range it opens.
fn stepOf(app: *const App, id: u32, n: u32) ?struct { need: tickets.Need, step: tickets.TryStep } {
    const b = if (app.board) |*b| b else return null;
    for (b.needsYou()) |need| if (need.ticket == id and std.mem.eql(u8, need.kind, "try")) {
        for (need.steps) |step| if (step.n == n) return .{ .need = need, .step = step };
    };
    return null;
}

/// Adds to `head` a line for each of `win`'s subagents, then one for its shell.
pub fn claudeHead(win: *const Window, head: *CardHead) void {
    head.subs = head.n;
    head.subs_n = @min(win.subs(), max_sub_rows);
    for (0..head.subs_n) |i| head.add(.sub, "◔ {s}", .{win.sub(i)});
    if (win.text(.background).len > 0) head.add(.shell, "◔ {s}", .{win.text(.background)});
}

/// The buttons of the open modal, in the order they are drawn: the open ask's options, then
/// in its foot the card's actions that apply, its Claude's popup and close. Only close for
/// a ticket the board's pick is not on.
pub fn modalButtons(app: *const App, out: []ModalButton) []ModalButton {
    const rect = modalRect(app) orelse return out[0..0];
    const foot = rect.y + rect.h - 1;
    const right = rect.x + rect.w -| 2;
    var n: usize = 0;
    var x = rect.x + 2;
    var subs: ?struct { win: *const Window, line: usize, n: usize } = null;
    if (app.home.?.gate) {
        const all = [_]ModalButton{
            .{ .action = .{ .gate_step = null }, .key = "Tab", .label = "step", .x = 0, .y = foot },
            .{ .action = .whole_log, .key = "L", .label = "whole log", .x = 0, .y = foot },
            .{ .action = .watch, .key = "w", .label = "watch", .x = 0, .y = foot },
            .{ .action = .ticket, .key = "t", .label = "ticket", .x = 0, .y = foot },
            .{ .action = .bump, .key = "u", .label = "bump", .x = 0, .y = foot },
            .{ .action = .withdraw, .key = "W", .label = "withdraw", .x = 0, .y = foot },
            .{ .action = .close, .key = "q", .label = "close", .x = 0, .y = foot },
        };
        for (all) |item| {
            var button = item;
            button.x = x;
            if (x + button.width() > right or n == out.len) break;
            out[n] = button;
            n += 1;
            x += button.width() + 1;
        }
        return out[0..n];
    }
    if (modalCard(app)) |card| {
        if (app.home.?.reopening) {
            const yes: ModalButton = .{ .action = .{ .card = .reopen }, .key = "y", .label = "reopen", .x = x, .y = foot };
            out[0] = yes;
            out[1] = .{ .action = .reopen_no, .key = "n", .label = "keep done", .x = x + yes.width() + 1, .y = foot };
            return out[0..2];
        }
        var head: App.CardHead = undefined;
        const words = askWords(app, card);
        modalHead(app, card, detailWidth(app.columnRoom()).inner, words != null, &head);
        if (claudeOf(app, card)) |win| {
            claudeHead(win, &head);
            if (head.subs_n > 0) subs = .{ .win = win, .line = head.subs.?, .n = head.subs_n };
        }
        const focus: u8 = if (questionsOf(app, card)) |qs| @intCast(@min(app.home.?.q_pick, qs.len - 1)) else 0;
        // each line of an option is a click on it, as wide as the card's text
        if (questionsOf(app, card) != null) {
            const inner = detailWidth(app.columnRoom()).inner;
            for (head.lines[0..head.n], head.kinds[0..head.n], 0..) |_, kind, at| {
                const y = rect.y + 1 + @as(u16, @intCast(at));
                if (kind != .choice or y >= foot or n == out.len) continue;
                out[n] = .{ .action = .{ .answer = .{ focus, head.of[at] } }, .key = "", .label = click_row[0..@min(inner -| 3, click_row.len)], .x = x, .y = y };
                n += 1;
            }
        }
        var shown: usize = 0;
        if (head.options) |line| if (card.ask) |ask| {
            shown = @min(ask.options.len, max_ask_options);
            for (ask.options[0..shown], 1..) |option, number| {
                const y = rect.y + 1 + @as(u16, @intCast(line + number - 1));
                if (y >= foot or n == out.len) break;
                out[n] = .{ .action = .{ .option = @intCast(number) }, .key = "123456789"[number - 1 ..][0..1], .label = option, .x = x, .y = y };
                n += 1;
            }
            if (questionsOf(app, card)) |qs| {
                const y = rect.y + 1 + @as(u16, @intCast(line + shown));
                const last = focus + 1 == qs.len;
                const row = [_]ModalButton{
                    .{ .action = .{ .focus = if (focus > 0) focus - 1 else @intCast(qs.len - 1) }, .key = "h", .label = "\u{2039} question", .x = 0, .y = y },
                    .{ .action = .{ .focus = if (last) 0 else focus + 1 }, .key = "l", .label = "question \u{203a}", .x = 0, .y = y },
                    .{ .action = .next_question, .key = "\u{23ce}", .label = if (last) "send every pick" else "next question", .x = 0, .y = y },
                };
                var ox = x;
                for (row) |item| {
                    var button = item;
                    button.x = ox;
                    if (y >= foot or ox + button.width() > right or n == out.len) break;
                    out[n] = button;
                    n += 1;
                    ox += button.width() + 1;
                }
                shown += 1;
            }
            if (askAll(app, card)) |a| {
                const y = rect.y + 1 + @as(u16, @intCast(line + shown));
                if (y < foot and n < out.len) {
                    out[n] = .{ .action = .take_all, .key = if (questionsOf(app, card) != null) "R" else a.action.key, .label = if (questionsOf(app, card) != null) "take every recommended and send" else a.action.label, .x = x, .y = y };
                    n += 1;
                }
                shown += 1;
            }
            if (words) |w| {
                const y = rect.y + 1 + @as(u16, @intCast(line + shown));
                if (y < foot and n < out.len) {
                    out[n] = .{ .action = .words, .key = if (questionsOf(app, card) != null) "w" else w.action.key, .label = if (questionsOf(app, card) != null) "my own words for this question" else w.action.label, .x = x, .y = y };
                    n += 1;
                }
            }
        };
        if (head.page) |line| if (n < out.len) {
            const y = rect.y + 1 + @as(u16, @intCast(line));
            if (y < foot) {
                out[n] = .{ .action = .try_page, .key = "w", .label = "try page", .x = rect.x + 2, .y = y };
                n += 1;
            }
        };
        if (head.fold) |line| if (n < out.len) {
            const y = rect.y + 1 + @as(u16, @intCast(line));
            if (y < foot) {
                out[n] = .{ .action = .details, .key = "\u{23ce}", .label = if (app.home.?.details) "details \u{25be}" else "details \u{25b8}", .x = rect.x + 2, .y = y };
                n += 1;
            }
        };
        x = rect.x + 2;
        if (shown > 0 and n < out.len) {
            const pick = @min(@max(app.home.?.ask_pick, 1), shown);
            const button: ModalButton = if (questionsOf(app, card) != null)
                .{ .action = .send_answers, .key = "\u{23ce}", .label = "send", .x = x, .y = foot }
            else
                .{ .action = .{ .option = pick }, .key = "⏎", .label = answers[pick - 1], .x = x, .y = foot };
            out[n] = button;
            n += 1;
            x += button.width() + 1;
        }
        if (sheeted(app, card) and !onFold(app, card)) {
            if (pickedCheck(card, app.home.?.check_pick)) |check| if (stepOf(app, card.id, check.n)) |found| {
                // a look with no doc opens its diff on `o`; with both, the diff is on `d`
                const both = found.step.doc != null and feed.isLook(found.step);
                const opens = [_]ModalButton{
                    .{ .action = .open_check, .key = "o", .label = "open", .x = x, .y = foot },
                    .{ .action = .diff_check, .key = "d", .label = "diff", .x = x, .y = foot },
                };
                for (opens, 0..) |item, i| {
                    if (!feed.opens(found.step) or (i == 1 and !both)) continue;
                    var button = item;
                    button.x = x;
                    if (x + button.width() > right or n == out.len) break;
                    out[n] = button;
                    n += 1;
                    x += button.width() + 1;
                }
            };
            const tries = [_]ModalButton{
                .{ .action = .tried_ok, .key = "y", .label = "✓ it works", .x = x, .y = foot },
                .{ .action = .tried_no, .key = "n", .label = "✗ it failed", .x = x, .y = foot },
                .{ .action = .run_check, .key = "r", .label = "run", .x = x, .y = foot },
                .{ .action = .copy_check, .key = "Y", .label = "copy", .x = x, .y = foot },
            };
            var found: [512]u8 = undefined;
            const runs = if (pickedCheck(card, app.home.?.check_pick)) |check| runcheck.find(check.text, &found).len > 0 else false;
            const can_answer = triedCheck(card, app.home.?.check_pick) != null;
            for (tries) |item| {
                if (item.action == .run_check and !runs) continue;
                if ((item.action == .tried_ok or item.action == .tried_no) and !can_answer) continue;
                var button = item;
                button.x = x;
                if (x + button.width() > right or n == out.len) break;
                out[n] = button;
                n += 1;
                x += button.width() + 1;
            }
        }
        var have: [12]CardAction = undefined;
        for (actionsOf(app, card, &have)) |action| {
            if ((action == .go and shown > 0) or action == .reopen or (action == .give and app.takers() == 0)) continue;
            const key: []const u8 = switch (action) {
                .go => "⏎",
                .no => "x",
                .give => "G",
                .handoff => "H",
                .edit => "e",
                .priority => "p",
                .close => "x",
                .reopen => "r",
                .to_todo => "t",
                .goal => "a",
                .drive => "d",
                .new_ticket => "+",
                .land => "y",
                .send_back => "s",
                .pull => "w",
                .bump => "u",
                .cancel_run => "x",
                else => continue,
            };
            const label = if (action == .close and card.status == .backlog) (if (card.isEpic()) "close idea…" else "close ticket…") else if (action == .close) "close ticket" else app.buttonLabel("", card.id, action.label());
            const button: ModalButton = .{ .action = .{ .card = action }, .key = key, .label = label, .x = x, .y = foot };
            if (x + button.width() > right or n == out.len) break;
            out[n] = button;
            n += 1;
            x += button.width() + 1;
        }
        if (card.status == .done and n < out.len) {
            const button: ModalButton = .{ .action = .copy_check, .key = "Y", .label = "copy", .x = x, .y = foot };
            if (x + button.width() <= right) {
                out[n] = button;
                n += 1;
                x += button.width() + 1;
            }
        }
        if (card.status != .@"try" and claudeOf(app, card) != null and n < out.len) {
            const button: ModalButton = .{ .action = .claude, .key = claudeKey(app, card), .label = "its Claude", .x = x, .y = foot };
            if (x + button.width() <= right) {
                out[n] = button;
                n += 1;
                x += button.width() + 1;
            }
        }
        if (win_move.needOf(app, card.id)) |at| for (app.board.?.needsYou()[at].actions, 0..) |action, i| {
            const taken = for (out[0..n]) |had| {
                if (std.mem.eql(u8, had.key, action.key)) break true;
            } else false;
            if (taken or !app.offered(action)) continue;
            const button: ModalButton = .{ .action = .{ .need = @intCast(i) }, .key = action.key, .label = app.buttonLabel(app.board.?.needsYou()[at].id, card.id, action.label), .x = x, .y = foot };
            if (x + button.width() > right or n == out.len) break;
            out[n] = button;
            n += 1;
            x += button.width() + 1;
        };
    }
    const close: ModalButton = .{ .action = .close, .key = "q", .label = "close", .x = x, .y = foot };
    if (n < out.len and x + close.width() <= right) {
        out[n] = close;
        n += 1;
        x += close.width() + 1;
    }
    if (modalCard(app)) |card| {
        var found: [3]tickets.Answered = undefined;
        for (card.reopenables(&found), 0..) |_, i| {
            const key = reopen_keys[i .. i + 1];
            if (n == out.len or keyTaken(out[0..n], key)) continue;
            const button: ModalButton = .{ .action = .{ .reopen_ask = @intCast(i) }, .key = key, .label = reopen_labels[i], .x = x, .y = foot };
            if (x + button.width() > right) break;
            out[n] = button;
            n += 1;
            x += button.width() + 1;
        }
    }
    var drawn: [1]grab_mod.Ref = undefined;
    if (n < out.len and app.grab.refs(&drawn) > 0) {
        const button: ModalButton = if (app.ref_on != null)
            .{ .action = .refs, .key = "⏎", .label = "go to it", .x = x, .y = foot }
        else
            .{ .action = .refs, .key = "#", .label = "refs", .x = x, .y = foot };
        if (x + button.width() <= right) {
            out[n] = button;
            n += 1;
            x += button.width() + 1;
        }
    }
    if (modalCard(app)) |card| if (card.status == .done and n < out.len and !keyTaken(out[0..n], "r")) {
        const button: ModalButton = .{ .action = .{ .card = .reopen }, .key = "r", .label = "reopen", .x = x, .y = foot };
        if (x + button.width() <= right) {
            out[n] = button;
            n += 1;
        }
    };
    if (modalCard(app)) |card| if (sheeted(app, card)) {
        const room = rect.w -| 4;
        var shape: CardHead = undefined;
        modalHead(app, card, detailWidth(app.columnRoom()).inner, askWords(app, card) != null, &shape);
        for (shape.kinds[0..shape.n], 0..) |kind, line| {
            if (kind != .check or shape.more[line]) continue;
            const pos = shape.of[line];
            if (card.checks[pos - 1].tried() or card.installing()) continue;
            const y = rect.y + 1 + @as(u16, @intCast(line));
            if (y >= foot or n + 3 > out.len) break;
            const pos8: u8 = pos;
            const ok: ModalButton = .{ .action = .{ .row_ok = pos8 }, .key = "y", .label = row_ok_label, .x = 0, .y = y };
            const no: ModalButton = .{ .action = .{ .row_no = pos8 }, .key = "n", .label = row_no_label, .x = 0, .y = y };
            const pair = ok.width() + 1 + no.width();
            if (room < pair + 8) break;
            const left = rect.x + 2 + @as(u16, @intCast(room)) - pair;
            out[n] = .{ .action = .{ .pick = pos8 }, .key = "", .label = blank[0..pickRoom(rect.w)], .x = rect.x + 2, .y = y };
            out[n + 1] = ok;
            out[n + 1].x = left;
            out[n + 2] = no;
            out[n + 2].x = left + ok.width() + 1;
            n += 3;
        }
    };
    if (modalCard(app)) |card| if (app.board != null and ((app.board.?.plan() != null and win_detail.stackGoal(app.board.?.plan().?, card) != null) or app.board.?.movedOn(card) != null)) {
        var shape: CardHead = undefined;
        modalHead(app, card, detailWidth(app.columnRoom()).inner, askWords(app, card) != null, &shape);
        for (shape.kinds[0..shape.n], 0..) |kind, line| {
            if (kind != .step and kind != .moved) continue;
            const y = rect.y + 1 + @as(u16, @intCast(line));
            if (y >= foot or n == out.len) break;
            out[n] = .{ .action = if (kind == .moved) .moved else .{ .step = shape.of[line] }, .key = "", .label = blank[0..detailWidth(app.columnRoom()).inner], .x = rect.x + 2, .y = y };
            n += 1;
        }
    };
    if (subs) |s| for (0..s.n) |i| {
        const y = rect.y + 1 + @as(u16, @intCast(s.line + i));
        if (y >= foot or n == out.len) break;
        out[n] = .{ .action = .{ .sub = @intCast(i) }, .key = "◔", .label = @import("text.zig").clip(s.win.sub(i), 60), .x = rect.x + 2, .y = y };
        n += 1;
    };
    return out[0..n];
}

/// Check number `pick` (from 1) of a to-try card, held to the ones it has.
pub fn pickedCheck(card: *const tickets.Card, pick: u8) ?*const tickets.Check {
    if (card.checks.len == 0) return null;
    return &card.checks[@min(@max(pick, 1), card.checks.len) - 1];
}

/// The position (from 1) of the first untried check of `card` from `from` on, going forward or back.
pub fn openFrom(card: *const tickets.Card, from: usize, ahead: bool) ?u8 {
    var i = from;
    while (i >= 1 and i <= card.checks.len) : (i = if (ahead) i + 1 else i - 1) {
        if (!card.checks[i - 1].tried()) return @intCast(i);
    }
    return null;
}

/// The check `y` and `n` answer: the picked one while it is untried, else the first untried
/// one; none once every check is tried.
pub fn triedCheck(card: *const tickets.Card, pick: u8) ?*const tickets.Check {
    if (card.installing()) return null;
    const picked = pickedCheck(card, pick) orelse return null;
    if (!picked.tried()) return picked;
    const at = openFrom(card, 1, true) orelse return null;
    return &card.checks[at - 1];
}

/// Enter on a tried prompt: `babylon tried N n no WORDS`, the check failed and the ticket sent
/// back. Nothing typed runs nothing.
pub fn sendTried(app: *App, prompt: menu.Prompt) !void {
    app.endWords();
    if (prompt.len == 0) return;
    const item = prompt.item();
    const colon = std.mem.indexOfScalar(u8, item, ':') orelse return;
    var refusal: [24]u8 = undefined;
    if (std.mem.eql(u8, item[colon + 1 ..], "wrong")) {
        app.undo = null;
        _ = try app.runMarked("sent", &.{ "babylon", "verdict", item[0..colon], "wrong", prompt.text() }, false, null);
        return;
    }
    const key = std.fmt.bufPrint(&refusal, "try:{s}", .{item[0..colon]}) catch return;
    _ = try app.runNeed(key, &.{ "babylon", "tried", item[0..colon], item[colon + 1 ..], "no", prompt.text() });
}

/// The words action of `card`'s open ask, as babylon's Your move item gives it.
pub fn askWords(app: *const App, card: *const tickets.Card) ?struct { need: []const u8, action: tickets.Action } {
    if (card.ask == null) return null;
    const b = if (app.board) |*b| b else return null;
    const need = b.askNeed(card.id) orelse return null;
    for (need.actions) |action| {
        const needs = action.needs orelse continue;
        if (std.mem.eql(u8, needs, "words")) return .{ .need = need.id, .action = action };
    }
    return null;
}

const max_questions = 16;

/// What a card's head draws of an open interview: babylon's text of its questions, or the questions as data with the option picked for each (from 1) and the question the digits pick for.
pub const Interview = struct {
    text: []const u8 = "",
    list: []const tickets.Question = &.{},
    picked: [max_questions]u8 = @splat(1),
    focus: usize = 0,
};

const picks = struct {
    /// A view keeps each question's pick in four bits of one number.
    fn get(all: u64, i: usize) u8 {
        return @intCast((all >> @intCast(4 * i)) & 0xf);
    }

    fn set(all: u64, i: usize, n: u8) u64 {
        const shift: u6 = @intCast(4 * i);
        return (all & ~(@as(u64, 0xf) << shift)) | (@as(u64, n) << shift);
    }

    fn recommended(q: tickets.Question) u8 {
        return @intCast(@min(q.recommend orelse 1, max_ask_options));
    }

    /// The option of `q` that `picked` (0: none yet) stands for.
    fn of(picked: u8, q: tickets.Question) u8 {
        return if (picked != 0) picked else recommended(q);
    }
};

/// The questions of `card`'s open interview, as its Your move item gives them as data.
pub fn questionsOf(app: *const App, card: *const tickets.Card) ?[]const tickets.Question {
    const a = askAll(app, card) orelse return null;
    if (a.need.question_list.len == 0) return null;
    return a.need.question_list[0..@min(a.need.question_list.len, max_questions)];
}

/// The option of question `i` of `card`'s open interview that is picked now, from 1.
pub fn pickedOf(app: *const App, card: *const tickets.Card, at: usize) u8 {
    const qs = questionsOf(app, card) orelse return 0;
    const i = @min(at, qs.len - 1);
    return picks.of(if (app.home) |view| picks.get(view.picks, i) else 0, qs[i]);
}

const click_row: [240]u8 = @splat(' ');

/// The Your move item of `card`'s open interview and its take-every-recommended action, as babylon gives them.
pub fn askAll(app: *const App, card: *const tickets.Card) ?struct { need: *const tickets.Need, action: tickets.Action } {
    const ask = card.ask orelse return null;
    if (ask.options.len > 0) return null;
    const b = if (app.board) |*b| b else return null;
    const need = b.askNeed(card.id) orelse return null;
    for (need.actions) |action| if (action.argv != null and action.needs == null and std.mem.eql(u8, action.key, "y")) return .{ .need = need, .action = action };
    return null;
}

const answers = [max_ask_options][]const u8{ "answer 1", "answer 2", "answer 3", "answer 4", "answer 5", "answer 6", "answer 7", "answer 8", "answer 9" };

/// The window of the Claude holding `card`, when there is one.
pub fn claudeOf(app: *const App, card: *const tickets.Card) ?*const Window {
    const at = app.paneWindow(card.holder() orelse return null) orelse return null;
    return at.session.wins.items[at.index];
}

/// The key of the modal's its Claude: `c`, unless the open ask's words action has it.
fn claudeKey(app: *const App, card: *const tickets.Card) []const u8 {
    const w = askWords(app, card) orelse return "c";
    return if (std.mem.eql(u8, w.action.key, "c")) "C" else "c";
}

/// What a press on a modal button does.
pub fn pressModal(app: *App, action: ModalAction) !void {
    const view = &app.home.?;
    switch (action) {
        .refs => _ = try plan_ctl.refKey(app, if (app.ref_on != null) "\r" else "#"),
        .close => {
            view.detail = null;
            app.checkCancel();
        },
        .need => |i| try win_move.press(app, i),
        .run_check => {
            const card = modalCard(app) orelse return;
            const check = pickedCheck(card, view.check_pick) orelse return;
            _ = try app.checkOffer(card.id, check.n, check.text);
        },
        .card => |card| if (card == .reopen and !view.reopening) {
            view.reopening = true;
        } else {
            view.reopening = false;
            try act(app, card);
        },
        .reopen_no => view.reopening = false,
        .reopen_ask => |i| {
            const card = modalCard(app) orelse return;
            var found: [3]tickets.Answered = undefined;
            const asks = card.reopenables(&found);
            if (i >= asks.len) return;
            if (view.reopening_ask != asks[i].id) {
                view.reopening_ask = asks[i].id;
                return;
            }
            view.reopening_ask = null;
            var id: [24]u8 = undefined;
            try reopenAsk(app, std.fmt.bufPrint(&id, "reopen:{d}", .{card.id}) catch return, asks[i].id);
        },
        .option => |choice| {
            const asked = modalCard(app) orelse return;
            const ask = asked.ask orelse return;
            if (choice > ask.options.len) return;
            // through its Needs-you item where babylon lists one, so the row says it was sent
            // and a refusal is said, as an answer from the list is
            const key = [1]u8{'0' + choice};
            const need = app.board.?.askNeed(asked.id) orelse {
                view.detail = null;
                return app.answerAsk(ask.id, choice);
            };
            for (need.actions) |answer| {
                const argv = answer.argv orelse continue;
                if (!std.mem.eql(u8, answer.key, &key) or answer.needs != null) continue;
                if (app.takeOff(need.id, need.ticket, answer.label)) {
                    view.answering = ask.id;
                    view.answering_ticket = asked.id;
                    _ = try app.runNeed(need.id, argv);
                }
                return;
            }
            view.detail = null;
            try app.answerAsk(ask.id, choice);
        },
        .answer => |a| {
            const qs = questionsOf(app, modalCard(app) orelse return) orelse return;
            if (a[0] >= qs.len or a[1] > qs[a[0]].options.len) return;
            view.picks = picks.set(view.picks, a[0], a[1]);
            view.q_pick = a[0];
        },
        .focus => |i| {
            const qs = questionsOf(app, modalCard(app) orelse return) orelse return;
            if (i < qs.len) view.q_pick = i;
        },
        .next_question => {
            const qs = questionsOf(app, modalCard(app) orelse return) orelse return;
            if (view.q_pick + 1 < qs.len) view.q_pick += 1 else try pressModal(app, .send_answers);
        },
        .send_answers => {
            const card = modalCard(app) orelse return;
            const a = askAll(app, card) orelse return;
            const qs = questionsOf(app, card) orelse return;
            var json: [256]u8 = undefined;
            var w: Writer = .fixed(&json);
            w.print("{{\"id\":{d},\"choices\":[", .{(card.ask orelse return).id}) catch return;
            for (qs, 0..) |_, i| w.print("{s}{d}", .{ if (i > 0) "," else "", pickedOf(app, card, i) }) catch return;
            w.writeAll("]}") catch return;
            const argv = [_][]const u8{ "babylon", "call", "answer_ask", w.buffered() };
            if (app.takeOff(a.need.id, a.need.ticket, "send")) {
                view.answering = card.ask.?.id;
                view.answering_ticket = card.id;
                _ = try app.runNeed(a.need.id, &argv);
            }
        },
        .take_all => {
            const card = modalCard(app) orelse return;
            const a = askAll(app, card) orelse return;
            if (app.takeOff(a.need.id, a.need.ticket, a.action.label)) {
                view.answering = card.ask.?.id;
                view.answering_ticket = card.id;
                _ = try app.runNeed(a.need.id, a.action.argv.?);
            }
        },
        .words => {
            const w = askWords(app, modalCard(app) orelse return) orelse return;
            view.detail = null;
            _ = app.openWords(w.need);
        },
        .details => view.details = !view.details,
        .try_page => {
            const card = modalCard(app) orelse return;
            var url: [64]u8 = undefined;
            _ = try app.runMarked("sent", &.{ "xdg-open", tryUrl(&url, card.id) }, false, null);
        },
        .open_check => {
            const card = modalCard(app) orelse return;
            const check = pickedCheck(card, view.check_pick) orelse return;
            const found = stepOf(app, card.id, check.n) orelse return;
            if (found.step.doc) |doc| {
                var of_step = found.need;
                of_step.doc = doc;
                _ = try app.openDoc(of_step);
            } else if (feed.isLook(found.step)) _ = try app.lookAtDiff(found.need, found.step);
        },
        .diff_check => {
            const card = modalCard(app) orelse return;
            const check = pickedCheck(card, view.check_pick) orelse return;
            const found = stepOf(app, card.id, check.n) orelse return;
            if (feed.isLook(found.step)) _ = try app.lookAtDiff(found.need, found.step);
        },
        .tried_ok => {
            const card = modalCard(app) orelse return;
            const check = triedCheck(card, view.check_pick) orelse return;
            var ticket: [12]u8 = undefined;
            var step: [12]u8 = undefined;
            var refusal: [24]u8 = undefined;
            const id = std.fmt.bufPrint(&ticket, "{d}", .{card.id}) catch return;
            const n = std.fmt.bufPrint(&step, "{d}", .{check.n}) catch return;
            const key = std.fmt.bufPrint(&refusal, "try:{d}", .{card.id}) catch return;
            _ = try app.runNeed(key, &.{ "babylon", "tried", id, n, "ok" });
            const at = (@intFromPtr(check) - @intFromPtr(card.checks.ptr)) / @sizeOf(tickets.Check) + 1;
            if (openFrom(card, at + 1, true) orelse openFrom(card, 1, true)) |next| {
                view.check_pick = if (next == at) {
                    view.detail = null;
                    return;
                } else next;
            }
        },
        .pick => |at| view.check_pick = at,
        .row_ok => |at| {
            view.check_pick = at;
            try pressModal(app, .tried_ok);
        },
        .row_no => |at| {
            view.check_pick = at;
            try pressModal(app, .tried_no);
        },
        .copy_check => {
            const card = modalCard(app) orelse return;
            if (card.status == .done) return app.copyText(app.detail.items);
            try app.copyText((pickedCheck(card, view.check_pick) orelse return).text);
        },
        .tried_no => {
            const card = modalCard(app) orelse return;
            const check = triedCheck(card, view.check_pick) orelse return;
            var prompt: menu.Prompt = .{ .what = .tried };
            const item = std.fmt.bufPrint(&prompt.target, "{d}:{d}", .{ card.id, check.n }) catch return;
            prompt.target_len = item.len;
            app.prompt = prompt;
            app.normal = false;
            app.dirty = true;
        },
        .gate_step => |at| view.gate_pick = at orelse if (view.gate_pick) |now| (if (now + 1 < app_mod.gate_stages.len) now + 1 else 0) else 0,
        .whole_log => try ticketWindow(app, "babylon gate {d} | less", .{view.detail orelse return}),
        .watch => try ticketWindow(app, "env -u TMUX tmux -L babylon attach -r -t babylon-gate", .{}),
        .ticket => _ = try app.openDetail(view.detail orelse return),
        .bump => try app.tellBabylon("babylon bump {d}", .{view.detail orelse return}),
        .withdraw => if (view.withdrawing) {
            try app.tellBabylon("babylon withdraw {d}", .{view.detail orelse return});
            view.detail = null;
        } else {
            view.withdrawing = true;
        },
        .moved => {
            const other = if (app.board) |*b| b.movedOn(modalCard(app) orelse return) else return;
            _ = try app.openDetail((other orelse return).id);
        },
        .step => |of| {
            const ticket = win_detail.stepTicket(app, modalCard(app) orelse return, of) orelse return;
            _ = try app.openDetail(ticket);
        },
        .sub => |i| {
            const win = claudeOf(app, modalCard(app) orelse return) orelse return;
            const a = app.agentById(win.id) orelse return;
            try app.goSub(.{ .agent = a, .index = i });
        },
        .claude => {
            const win = claudeOf(app, modalCard(app) orelse return) orelse return;
            try app.closeBoard();
            app.normal = true;
            app.openPopup(win.id);
        },
    }
}

/// The keys of a card's answered asks that can be reopened, newest first, and their buttons' words.
const reopen_keys = "REV";
const reopen_labels = [3][]const u8{ "reopen ask", "reopen 2nd", "reopen 3rd" };

/// Has babylon reopen ask `ask`; its refusal, if any, is kept under `id`.
pub fn reopenAsk(app: *App, id: []const u8, ask: u32) !void {
    var ask_arg: [12]u8 = undefined;
    _ = try app.runNeed(id, &.{ "babylon", "reopen-ask", std.fmt.bufPrint(&ask_arg, "{d}", .{ask}) catch return });
}

/// A key in the open modal: the keys of its buttons, `j` `k` to scroll and `q` to close.
pub fn modalKey(app: *App, key: []const u8) !void {
    const view = &app.home.?;
    const is = anyKey;
    if (!is(key, &.{ "R", "E", "V" })) view.reopening_ask = null;
    // an open interview takes R to take every recommended, ahead of reopening an answered ask
    if (!view.gate and is(key, &.{"R"})) if (modalCard(app)) |card| if (questionsOf(app, card) != null) return pressModal(app, .take_all);
    // the gate's view names no reopen key, so none acts there
    if (!view.gate) for (reopen_keys, 0..) |_, i| if (is(key, &.{reopen_keys[i .. i + 1]}) and !needHasKey(app, reopen_keys[i .. i + 1])) return pressModal(app, .{ .reopen_ask = @intCast(i) });
    const was_withdrawing = view.withdrawing;
    view.withdrawing = false;
    if (view.reopening) return pressModal(app, if (is(key, &.{"y"})) .{ .card = .reopen } else .reopen_no);
    if (!was_withdrawing and try plan_ctl.refKey(app, key)) return;
    if (!view.gate and is(key, &.{" "})) if (modalCard(app)) |card| if (card.status == .done) {
        view.body_open = !view.body_open;
        view.detail_scroll = 0;
        return;
    };
    if (is(key, &.{"b"})) view.detail_scroll -|= app.pageRows();
    if (is(key, &.{" "}) and app.pageDown()) return;
    if (is(key, &.{ "\x1b", "q", " " })) return pressModal(app, .close);
    if (!view.gate and is(key, &.{"Y"})) if (modalCard(app)) |card| if (card.status == .done) return pressModal(app, .copy_check);
    if (!view.gate) if (modalCard(app)) |card| if (sheeted(app, card)) {
        const top = card.checks.len + @intFromBool(card.@"try" != null);
        const on_fold = onFold(app, card);
        if (isDown(key)) {
            if (on_fold and view.details) {
                if (view.detail_scroll + 1 < app.detailRows()) view.detail_scroll += 1;
            } else if (!on_fold) view.check_pick = openFrom(card, view.check_pick + 1, true) orelse if (card.@"try" != null) @intCast(top) else view.check_pick;
            return;
        }
        if (isUp(key)) {
            if (on_fold and view.detail_scroll > 0) view.detail_scroll -= 1 else if (on_fold) {
                view.check_pick = openFrom(card, card.checks.len, false) orelse view.check_pick;
            } else view.check_pick = openFrom(card, view.check_pick -| 1, false) orelse view.check_pick;
            return;
        }
        if (on_fold) {
            if (isOpen(key)) return pressModal(app, .details);
            if (is(key, &.{ "y", "n", "Y", "r", "o" })) return;
        } else {
            if (is(key, &.{"o"})) return pressModal(app, .open_check);
            if (is(key, &.{"d"})) if (pickedCheck(card, view.check_pick)) |check| if (stepOf(app, card.id, check.n)) |found| if (feed.isLook(found.step)) return pressModal(app, .diff_check);
        }
        // only where the sheet draws its `w try page` button
        if (card.@"try" != null and is(key, &.{"w"})) return pressModal(app, .try_page);
        if (is(key, &.{"y"})) return pressModal(app, .tried_ok);
        if (is(key, &.{"n"})) return pressModal(app, .tried_no);
        if (is(key, &.{"Y"})) return pressModal(app, .copy_check);
        if (is(key, &.{"r"})) return pressModal(app, .run_check);
        if (isOpen(key)) if (pickedCheck(card, view.check_pick)) |check| {
            if (app.check_ask) |ask| if (ask.ticket == card.id and ask.n == check.n) return app.checkStart();
            if (app.checkRunOf(card.id, check.n)) |run| if (run.pane) |pane| return app.openClaude(pane);
        };
        app.checkCancel();
        if (isOpen(key)) return;
    };
    if (!view.gate) if (modalCard(app)) |card| if (questionsOf(app, card)) |qs| {
        if (is(key, &.{ "\t", "l", "\x1b[B", "\x1bOB" })) {
            view.q_pick = if (view.q_pick + 1 < qs.len) view.q_pick + 1 else 0;
            return;
        }
        if (is(key, &.{ "\x1b[Z", "h", "\x1b[A", "\x1bOA" })) {
            view.q_pick = if (view.q_pick > 0 and view.q_pick < qs.len) view.q_pick - 1 else @intCast(qs.len - 1);
            return;
        }
        if (key.len == 1 and key[0] >= '1' and key[0] <= '9') return pressModal(app, .{ .answer = .{ view.q_pick, key[0] - '0' } });
        if (isOpen(key)) return pressModal(app, .next_question);
        if (is(key, &.{"w"}) and askWords(app, card) != null) return pressModal(app, .words);
    };
    if (isDown(key) and view.detail_scroll + 1 < app.detailRows()) view.detail_scroll += 1;
    if (isUp(key)) view.detail_scroll -|= 1;
    if (view.gate) {
        if (is(key, &.{"\t"})) return pressModal(app, .{ .gate_step = null });
        if (is(key, &.{"L"})) return pressModal(app, .whole_log);
        if (is(key, &.{"w"})) return pressModal(app, .watch);
        if (is(key, &.{"t"})) return pressModal(app, .ticket);
        if (is(key, &.{"u"})) return pressModal(app, .bump);
        if (is(key, &.{"W"})) {
            view.withdrawing = was_withdrawing;
            return pressModal(app, .withdraw);
        }
        return;
    }
    if (modalCard(app)) |open| {
        var have: [12]CardAction = undefined;
        const wanted: ?CardAction = if (is(key, &.{"a"})) .goal else if (is(key, &.{"d"})) .drive else if (is(key, &.{"+"})) .new_ticket else null;
        if (wanted) |action| if (std.mem.indexOfScalar(CardAction, cardActions(open, &have), action) != null) return pressModal(app, .{ .card = action });
    }
    if (is(key, &.{"g"})) return app.openGate(view.detail orelse return);
    if (is(key, &.{"d"})) return app.openAskDoc(view.detail orelse return);
    if (is(key, &.{"x"})) if (modalCard(app)) |open| {
        if (open.proposal != null) return pressModal(app, .{ .card = .no });
        if (app.runningOf(open) != null) return pressModal(app, .{ .card = .cancel_run });
        if (open.status == .backlog) return pressModal(app, .{ .card = .close });
    };
    const card = modalCard(app) orelse return;
    if (is(key, &.{"f"})) if (app.board) |*b| if (b.movedOn(card) != null) return pressModal(app, .moved);
    if (key.len == 1 and key[0] >= '1' and key[0] <= '9' and showsAsk(app, card.id)) return pressModal(app, .{ .option = key[0] - '0' });
    if (card.ask == null or card.ask.?.options.len == 0) if (claudeOf(app, card)) |win| if (win.subs() > 0) {
        const n: u8 = @intCast(@min(win.subs(), max_sub_rows));
        if (is(key, &.{"\t"})) view.sub_pick = if (view.sub_pick < n) view.sub_pick + 1 else 0;
        if (isOpen(key) and view.sub_pick > 0) return pressModal(app, .{ .sub = view.sub_pick - 1 });
    };
    if (card.ask) |ask| if (ask.options.len > 0) {
        if (is(key, &.{"\t"})) view.ask_pick = if (view.ask_pick < @min(ask.options.len, max_ask_options)) view.ask_pick + 1 else 1;
        if (isOpen(key)) return pressModal(app, .{ .option = @min(view.ask_pick, @as(u8, @intCast(@min(ask.options.len, max_ask_options)))) });
    };
    if (askAll(app, card) != null and is(key, &.{"y"})) return pressModal(app, .take_all);
    if (askWords(app, card)) |w| if (is(key, &.{w.action.key})) return pressModal(app, .words);
    const claude_key = claudeKey(app, card);
    const action: ?ModalAction = if (isOpen(key)) .{ .card = .go } else if (is(key, &.{"G"})) .{ .card = .give } else if (is(key, &.{"H"})) .{ .card = .handoff } else if (is(key, &.{"e"})) .{ .card = .edit } else if (is(key, &.{"p"})) .{ .card = .priority } else if (is(key, &.{"x"})) .{ .card = .close } else if (is(key, &.{"r"}) and !needHasKey(app, "r")) .{ .card = .reopen } else if (is(key, &.{"y"}) and heldCard(card)) .{ .card = .land } else if (is(key, &.{"s"}) and heldCard(card)) .{ .card = .send_back } else if (is(key, &.{"w"}) and inPipeline(card)) .{ .card = .pull } else if (is(key, &.{"u"}) and queued(card)) .{ .card = .bump } else if (is(key, &.{claude_key}) and card.status != .@"try" and claudeOf(app, card) != null) .claude else null;
    if (action) |pressed| return pressModal(app, pressed);
    var buttons: [48]ModalButton = undefined;
    for (modalButtons(app, &buttons)) |button| if (button.action == .need and is(key, &.{button.key})) return pressModal(app, button.action);
}

/// Whether the open card's footer draws an action of its Your move item on `key`.
fn needHasKey(app: *const App, key: []const u8) bool {
    var buttons: [48]ModalButton = undefined;
    for (modalButtons(app, &buttons)) |button| if (button.action == .need and std.mem.eql(u8, button.key, key)) return true;
    return false;
}

/// Whether one of `buttons` already has `key`: an action of the card's Your move item keeps
/// its key over reopen's `r`.
fn keyTaken(buttons: []const ModalButton, key: []const u8) bool {
    for (buttons) |button| if (std.mem.eql(u8, button.key, key)) return true;
    return false;
}

/// A command over a ticket that wants the terminal, as $EDITOR does: in a window by the
/// focused one, kept open on a refusal to be read.
pub fn ticketWindow(app: *App, comptime cmd: []const u8, args: anytype) !void {
    var line: Writer.Allocating = .init(app.gpa);
    defer line.deinit();
    // the window is named for what it runs, an editor's for what saving it does
    const editor = comptime std.mem.startsWith(u8, cmd, "babylon new") or std.mem.startsWith(u8, cmd, "babylon edit");
    try line.writer.print("-n '" ++ cmd ++ (if (editor) " · line one is the title · save and quit sends it · an empty title sends nothing" else "") ++ "' \"" ++ cmd ++ " || read _\"", args ++ args);
    try app.columnRun(false, line.written());
}

/// `babylon WORD ID` (go or no on a proposal, land or back on a held ticket), which only a
/// human's own command line may run; its refusal is said in the plan's foot. It is of ticket `ticket`'s card, and
/// dropped while babylon has not answered another of that card.
fn settleProposal(app: *App, comptime word: []const u8, id: u32, ticket: u32) !void {
    var key_buf: [24]u8 = undefined;
    const key = std.fmt.bufPrint(&key_buf, "card:{d}", .{ticket}) catch unreachable;
    const label = comptime if (std.mem.eql(u8, word, "back")) "send back" else word;
    if (!app.takeOff(key, ticket, label)) return;
    var id_buf: [12]u8 = undefined;
    _ = try app.runMarked("sent", &.{ "babylon", word, std.fmt.bufPrint(&id_buf, "{d}", .{id}) catch return }, false, key);
}

/// A key while the Claudes the picked card can be given to are shown: j and k pick one, and
/// Enter or its number gives it the card through babylon, which types the claim into its pane
/// as its human's word; Esc puts them away.
pub fn giveKey(app: *App, key: []const u8) !void {
    const view = &app.home.?;
    var found: [give_rows]Agent = undefined;
    const n = app.agents(&found);
    const picked = view.giving.?;
    // opened from the feed, it gives the feed back its keys
    defer if (view.giving == null and view.focus == .orchestrator and app.sideDue()) {
        app.normal = true;
    };
    if (isBack(key)) view.giving = null;
    if (isDown(key) and picked + 1 < n) view.giving = picked + 1;
    if (isUp(key)) view.giving = picked -| 1;
    const to = if (isOpen(key)) picked else if (key.len == 1 and key[0] >= '1' and key[0] <= '9') key[0] - '1' else return;
    if (to >= n) return;
    // babylon's refusal (that Claude is mid-turn, the card was claimed meanwhile) is said
    try app.send(.ignore, captured("babylon give {d} %{d}"), .{ view.giving_ticket, found[to].win.agent_pane });
    view.giving = null;
}
