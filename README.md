# arena

tmux sessions as a scrolling strip of columns, in your terminal.

Each tmux window is a column. The focused one sits in the middle and its neighbours peek in from
the sides, the way a scrolling window manager lays out a desktop. Sessions are stacked: left and
right move between windows, up and down between sessions.

![The strip: one window focused, its neighbours peeking](docs/screenshots/strip.png)

arena is a tmux client, not a replacement for it. Your sessions live in the tmux server as they
always did; arena draws them and leaves them running when it quits.

## What it does

- **A strip per session.** Windows are columns with rounded borders; the focused one has a slowly
  turning gradient. The first and last columns sit flush against the edges.
- **Report this.** `Alt+!` (or Report this in the menu) asks one line, "what's wrong?", and files a
  babylon ticket in arena with it: what the pointer is over, what is picked, the view, the
  window's size and arena's commit. The screen as text (with the styles around
  the pointer) and the last input are saved beside it in `$XDG_STATE_HOME/arena/reports/`, so a
  bug arrives reproducible. What is typed into a pane is counted there, never kept.
- **Marks on windows running Claude Code**: `◐` turning while it works, or while a subagent it
  started works, `◔` between turns while only a shell it started runs, `◉` once it is done and
  until you look, `▲` while it waits on an answer; a session's mark has a count when several of
  its Claudes share it, `▲2`, and with no Claude to mark it has tmux's own `!` for a window that
  rang its bell or `#` for one with output where `monitor-activity` is on. One out of view that comes to wait on an answer
  is a desktop notification too, through `notify-send` where there is one. arena's Claude Code plugin sets the pane option `@arena_claude` to
  `working`, `background`, `done`, `waiting` or `stalled` (its turn ended on an API error) ([Install](#install)).
- **Its Claudes listed** on the plan, in flight, and in the go-to list. A Claude has its mark, what its conversation is about
  and how long it has been in its state; under that what it is doing, waits for or last said,
  with how long its last turn took, or `quiet` and how long when it has worked ten minutes with
  nothing heard from it; under that its branch (or `no repo`, `detached` and the commit), its
  review and its context: the share of its budget, drawn to be seen past 80%, where your status
  line sets the pane option `@arena_claude_ctx` to it (hooks are not told the window's size),
  else its tokens; and under that a row for each subagent it has in the background, then its
  shells there. A subagent's row is lit while its Claude shows that subagent, where the Claude
  is in the session in view. What a conversation is about is the name you gave it with `/rename`, else a topic Haiku
  is asked for every fifth prompt (one small `claude -p` call, in the background), else the title
  Claude Code gave it at its start. The hook needs `jq` for all of that text.
- **A mark for code review** beside it: `✗` when changes are asked for, `»` while queued to merge,
  `✓` once approved, `◆` once landed. Set the pane option `@arena_review` to `changes`, `queued`,
  `reviewed` or `landed`; a session shows the one that most wants looking at.
- **Panes**, drawn where tmux has them. Click one to select it, drag the line between two to resize.
- **An overview** of every session's windows at once.
- **Home is the plan**, from [babylon](https://github.com/lessthanseventy/babylon)'s tickets, which every
  Claude on the machine shares: what is running, what comes next and why, how far each goal has
  got, and what landed. `arena` with no session named opens it, and `b` in the session list, a click on
  `◆ plan` in the foot row and `arena inbox` go there. Plan has the whole width: there is no side
  rail, and the orchestrator is a drawer on `o`, not a column. At half a screen it is one column
  of fixed slots.

  ![Home: the plan over the whole width](docs/screenshots/plan.png)

  - **Your move** is the top window, a fixed slot of five rows (three at half a screen) that
    scrolls: what needs you as babylon's `needs_you` words it, one line each, and a Claude that
    waits in its pane. The picked item opens to its card, with its actions. It is read from babylon's
    file, so it stays while the orchestrator is off or restarting; `1` goes to it from anywhere
    on the plan, `2` to what is being made and `3` to the tab's list.
  - **in flight** is each Claude at work, how long, and `stalled` when it has gone quiet, with the
    pipeline (verifying, reviewing, landing) in the same rows; Claudes with no ticket are listed at
    its foot as **other Claudes**. **next** is a short numbered list, each ticket with
    a why in a line and what it waits on (`free now`, `needs #589`); auto starts from its top. **goals**
    are the epics, a bar and a count each, the focal one atop. **landed** is today's, and
    **not planned** the todo cards that are in no next.
  - The plan's own keys are the few that move: `j` `k` pick through the rows, `h` `l` go into a
    thing and back, `⏎` goes (to a Claude, or starts a ticket of next now), `space` opens the
    ticket's card, `tab` changes tab, `/` finds and `esc` backs out. With the pick on a Needs-you
    item, the keys written on it answer it. Everything else is in the menu, on `ctrl+space`: the
    picked thing and its keys first, then a group under each letter. `t` is what is done to a
    ticket (priority, edit, into a goal, to to-do, to next or its top, move down or up, close,
    reopen, withdraw; a move keeps the menu open for the next), `s` its session (go to its pane,
    give, hand off), `g` goals (drive, a new step, plan an idea, a new goal), `p` the panes,
    `w` windows, `v` the view (scope, find, the keys, the overview, the repos, the Claudes,
    settings) and `b` babylon (auto, the gate, push). Dragging a row of next onto another takes
    that place.
  - Plan's head says the orchestrator's state (`◆ orch working 12s`, `waits on you`, `stalled`,
    `restarting`, `off`), and a click on it opens the drawer, as the menu's `p` `o` does,
    started first when it is not running; it is the orchestrator's chat over the
    right 60 cells of Plan, or two fifths of it where that is narrower (the whole width at half a
    screen), drawn over it so Plan does not move.
    What is typed, the wheel and the mouse are the chat's while it is open. `o` or `Esc`
    closes it. When the orchestrator's session ends, as babylon restarts it, the drawer
    comes back on the new one.
  - On a ticket's row: give lists the running Claudes and gives a free ticket to one, hand off
    asks its Claude to hand it off, edit opens it in `$EDITOR`, priority raises it, to next puts
    it at the bottom of next and asks its why. `/` finds by number or title and the scope narrows
    every window to one repo. `space` shows the whole ticket: its body, links, stage and the note
    on it, and the last of its gate's log.
  - While babylon's auto mode
    is on, babylon starts a Claude on each free ticket, from the top of next, up to its cap of
    Claudes working, and the head says `auto 1/2`. Settings, in the menu's view group, opens the settings card in the middle
    column: every setting of the scope picked in the head with where its value comes from, and a
    project's repos with their cap (`j` `k` pick, `⏎` turns a switch or opens a field, `x` sets it
    back to inherit, `esc` closes). Each change goes through `babylon set` and shows with the next
    board read; a click on the head's switch itself still turns auto on or off.
- **A switcher**: `s` from any view lists every Claude, those that wait first, then every session
  with its window count and `+ new session`, before anything is typed; typing filters them, and
  windows and tickets too, as `/` finds. `j` `k` move, `⏎` goes, `space` opens a Claude's card,
  `J` `K` order the sessions and `x` closes one, after asking.
- **Jump** to any window in any session by typing part of its name.
- **A menu** for everything, for when you would rather click.
- **Mouse throughout**: click, wheel, drag to select and copy (shift-drag over a program that takes
  the mouse), middle click to paste what was last selected, drag a title to reorder.
- **Search** in a pane's history.

![A window with three panes](docs/screenshots/panes.png)

![The overview: every session a row of its windows](docs/screenshots/overview.png)

| | |
|---|---|
| ![The menu](docs/screenshots/menu.png) | ![Jumping to a window by name](docs/screenshots/jump.png) |

## Install

From a release: download the tarball for your machine (Linux or macOS, x86_64 or aarch64) from the
[releases](https://github.com/lessthanseventy/arena/releases), check it against its `.sha256`, and put
`arena` on your path. It needs tmux.

```sh
sha256sum -c arena-<version>-<target>.tar.gz.sha256   # shasum -a 256 -c on macOS
tar xzf arena-<version>-<target>.tar.gz
arena-<version>-<target>/arena --version
```

`mise run dist` builds the four tarballs into `dist/`.

From a checkout, arena needs tmux and [Zig](https://ziglang.org) 0.17.1. With [mise](https://mise.jdx.dev):

```sh
git clone https://github.com/lessthanseventy/arena
cd arena
mise install
mise run build
```

The binary is `zig-out/bin/arena`. Put it on your path however you like. `mise run install` builds
it and copies it to `~/.local/share/arena/bin/arena` (under `XDG_DATA_HOME` when set), replaced by
rename, so a running arena sees one change and runs the new one.

The marks on windows running Claude Code come from its hooks, which the checkout is a plugin of:
`claude --plugin-dir /path/to/arena`, or the path in `CLAUDE_CODE_PLUGIN_DIRS` (a `:` list) for
every session. babylon's own plugin gives each session its tickets, shared
by every Claude on the machine, over MCP, and its hooks; arena's plugin keeps only the marks and the tmux guard.

## Use

```sh
arena             # home: the plan; with no board, the most recent session
arena work        # the session called work, made if it is not there
arena -L socket   # a tmux server other than the default one
arena plan 240    # the plan with its pick on ticket 240, in the arena that is running (`arena board 240` is the same)
arena show %290   # pane 290 in front: its session and window
arena show '#324' # the pane of the Claude holding ticket 324
arena inbox       # home, where Your move is atop
```

`plan`, `show` and `inbox` are the only supported way in from outside arena: the shell's popups,
babylon's notices and other Claudes all call them, so each place sends the human somewhere
through arena, which follows, not behind its back through tmux's `select-window`, which it
does not. With no arena running, `show` and `inbox` exit 3 and leave opening one to the caller.

`arena plan <id>` has the running arena open the plan with that
ticket picked and comes back at once. A ticket the plan shows in no window has its whole
detail over the plan in the pick's place. `arena board <id>` is the same, kept one more release.
With no arena running it starts one, so opened. It reaches arena through tmux, and only arena: each
arena names its client in the server's `@arena_clients`, so another control-mode client there,
as iTerm's, is told nothing. `-L` names the server there too.

There is no mode. A key goes to what has the keyboard: typed into the shown pane, apart from a
few Alt chords, or pressed in a list (the plan, the session list). `Ctrl+Space` opens the menu
from anywhere and `Esc` closes it; the menu's pane group moves the keyboard: `p` then `s` gives
it to the session list, where `SESSIONS` shows at the bottom-left and the row under the strip
says the keys, and `i`, `Esc`, `⏎` or a click on a pane types in the pane again.

Alt+j, Alt+m, Alt+o, Alt+p and Alt+w are not arena's, so they reach Claude Code: Alt+o toggles
its fast mode and Alt+p opens its model picker. Their arena uses are the session list's keys below.

In the session list:

| Key | Does |
|---|---|
| `j` `k` | the session below, above |
| `]` `[` | the next or previous Claude that waits or is done |
| `h` `l` | the window to the left, to the right |
| `1` … `9` | that window |
| `H` `L` | move the window left, right |
| `J` `K` | move the session down, up |
| `;` `'` | make the window narrower, wider; tmux keeps the width |
| `c` | a new window |
| `x` | close the window, after asking |
| `z` | give the session's columns the whole width, and back |
| `s` | the switcher: every Claude and session; `/` in a pane view opens it too |
| `/` | find: a window by name, a Claude by its branch, a ticket by its number or title; `⏎` goes |
| `o` | the orchestrator's drawer, in every view |
| `O` | the overview |
| `b` | home, the plan |
| `n` | the needs-you inbox |
| `g` | the gate's modal, for the run in progress |
| `m` | the menu: what is picked and its keys, then a group of actions under each letter (`t` ticket, `s` session, `g` goal, `p` pane, `w` window, `v` view, `b` babylon); on the plan it is `ctrl+space` |
| `?` | these keys |
| `Q` | leave; the sessions keep running |

The chords that stay on Alt, in every mode: `Alt+h` `Alt+l`, `Alt+k`, `Alt+1` … `Alt+9`,
`Alt+H` `Alt+L` `Alt+J` `Alt+K`, `Alt+;` `Alt+'`, `Alt+Enter`, `Alt+x`, `Alt+z`, `Alt+b`,
`Alt+n` `Alt+N` (the next Claude waiting or done, the one before), `Alt+/` (search the pane's
history), `Alt+q` and `Alt+!`.

With the mouse:

- Click a column or a dot under the strip to go there. With the pointer
  on the row of dots it has each window's number and name instead, to click, and the wheel there
  steps through the windows.
- In the overview, drag a window's picture onto another to take its place, in its own session or
  any other, or onto the rest of a session's row to put it at that session's end.
- Click a pane to select it; drag the line between panes to resize them: over it, the pointer
  shows which way it goes.
- Drag a column's title onto another column and its window takes that place. Click a title twice
  to rename; middle-click it to close.
- Drag in a pane to select text, which is copied when you let go. Two clicks copy a word.
  Where the program in the pane uses the mouse itself, it gets the mouse instead.
- The wheel scrolls the pane under it; sideways it steps through windows.
- Right-click, or `≡` in the foot row, opens the menu. In it a letter goes into a group or does
  what its row says, Backspace is back to the root, and Escape closes it from anywhere.

## Notes

- Colours come from `~/.config/ficciones/theme/palette.sh` when that file exists, and are read
  again when it changes. Without it arena uses your terminal's own colours.
- Set `ARENA_REDUCED_MOTION` to stop the border turning and the strips sliding.
- A session's topic is asked of a small model every fifth prompt. `ARENA_TITLE_MODEL` names it
  (`haiku` by default); set empty, no model is called and the title stays Claude Code's own.
- Copying goes through the terminal's clipboard escape (OSC 52), so the terminal has to allow it.
- Marks are up to two seconds behind: arena asks tmux for them on a timer.
- A program that draws kitty graphics the way it must under tmux, wrapped for passthrough and
  placed with Unicode placeholders, has its pictures in its column, when the terminal draws them.
  Nothing else wrapped for passthrough reaches the terminal.
- The menu's "Browser window" runs [terminal-browser](https://terminal-browser.sh), which draws
  that way, in a window of its own beside the one in view, on its start page; it has to be on the
  tmux server's path.
- It builds for macOS, and has not been run there.

## Working on it

```sh
mise run check   # the unit tests and the build, then test/e2e.zsh; beside them the hooks' tests and the plugin's
```

The tests build arena's own code in debug and the terminal engine optimized, so a change and its
test are seconds apart; `-Dtest-optimize=safe` tests it as it is installed.

`test/e2e.zsh` runs arena inside one private tmux server, standing in for the terminal, against
sessions in another, and reads the screen. It touches neither your tmux server nor your
configuration. A whole run is one such pair per section, half as many sections at once as there are
cores (`E2E_JOBS` sets it).

arena keeps a copy of each pane's screen with
[libghostty-vt](https://github.com/ghostty-org/ghostty), the terminal engine from Ghostty, and
talks to tmux in control mode.
