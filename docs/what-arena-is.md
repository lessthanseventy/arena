# What arena is

This page says what arena is for, and every design and build here is held to it and to
[the principles](~/projects/ficciones/docs/principles.md). Where an older doc disagrees with it,
this page wins.

## What arena is

Ficciones is a personal software shop: the human sets direction, Claudes build, and babylon gates,
reviews and lands their work, and then the human checks it
([what Ficciones is](~/projects/ficciones/docs/what-it-is.md)). arena is how the human sees and
steers all of that, from one terminal. It reads babylon's board and the sessions' state, shows where
every piece of work stands, and lets the human answer what waits on them. The tmux sessions are where
the Claudes run; arena shows one only when the human asks for it.

## Who it is for

One person: the human who runs the shop, watching and steering Claudes. There are no other users, no
accounts and no team view. Claudes read and drive arena through its commands, but they are not who
it is drawn for.

## What good looks like

- **Everything that matters is on one screen,** and a glance tells where things stand.
- **Each fact has one home.** A thing is drawn in one place; anywhere else that mentions it points
  there.
- **Nothing moves by itself.** Rows keep their place and panels their size; only what the human must
  act on may grow (principle 10).
- **Only decisions interrupt.** A notice is for what only the human can decide. Progress and
  landings wait in their places until the human looks (principle 8).
- **Every key is written on screen, and every click is also a key** (principles 1 and 15).

## The tabs, and what each answers

| tab | answers |
| --- | --- |
| **Want** | what to make next: ideas, goals and the backlog, and planning them with the human (interviews, looks at a plan, design asks) |
| **Making** | what is moving and what blocks it: work in flight from up next to installing, and only what blocks that work in its "needs you" |
| **Made** | what landed, and its checks for the human to try |
| **Machine** | this computer: its units, and what of it waits on the human. Shown on this computer's own project only |

Lately, the list of every event, goes (#3005, from the human's answer on ask 301). Landings and the
checks the human passed move to Made, the orchestrator's moves to its pulse in the drawer, and a
ticket's own events to its card. `babylon history` keeps the rest.

## What is out of scope

- **Being a multiplexer.** The strip of tmux windows stays as the human's own terminal, reached from
  the switcher (`s`). arena never lands the human on it, and a Claude is never reached through it.
- **Holding tickets or running the pipeline.** Tickets, the gate, review, landing, asks and auto are
  babylon's. arena draws what babylon sends and passes the human's answers back to it.
- **Editing code.** Claudes write code in their own worktrees; arena shows their panes and their
  changes, and edits nothing.

## How a change is checked

- **By the gate.** `mise run check` runs the unit tests (with the golden snapshots of whole screens
  in `src/fixtures/snapshot-*.txt`), the e2e (arena driven in a private tmux, one section per file in
  `test/e2e.d/`), the hooks and the plugin. babylon runs it once on every ticket before it lands.
- **By the human.** A ticket with checks lands to try. Each check is one line that says what to look
  at and what right looks like, and the try sheet says, in plain words, the human's steps, what right
  looks like and what wrong looks like. A check that asks the human to read or see something names it
  (a repo path, a URL, or the landed diff), so it can be opened from its row. The human answers on
  screen (`y` passes, `n` takes their words in a modal) or tells the orchestrator in chat, which
  records their words. A check to see something that names nothing to open is a bad check, and the
  session that wrote it fixes it.

## How it got here

The human, 2026-11-26: "I started out wanting one thing and we drove somewhere else and got lost I
think. What should this all look like? What even is this?"

arena began as a strip of tmux windows. A board, a plan, a drawer and a middle column were laid over
it, and nothing was taken out, so the multiplexer still caught the human: a doc opened as a window
on the strip, a new session took the screen, and "what needs you" was drawn in five places. This
page's first version (#1144) named four surfaces (Your move, Doing, Planning and the orchestrator)
and one way to open anything, and deleted the rest. From it these still stand, decided by the human
that day:

- Go on a ticket starts its Claude and leaves the human where they are.
- The strip stays only as the human's own terminal, and is never a place arena lands them.

[The meta first](meta-first.md) (2026-11-27) replaced its screens, and the tabs above replaced Doing
and Planning since. Its table of what was deleted and the fate of each ticket held for it are in
this file's git history.

## Open questions, for the human's read

1. **The one way anything opens.** The first version said everything opens in the middle column
   and `esc` leads back. The tabs draw a list and the picked thing's card beside it. Does "one way to
   open, `esc` back" still hold as a rule, and should this page say where things open now?
2. **The orchestrator's drawer.** It is not a tab. Is it part of what arena is (the place to talk the
   work over), so it belongs in the tab table as a fifth row, or is it the orchestrator's own, shown
   by arena?
3. **Out of scope, Claudes' panes.** arena shows a Claude's live pane and lets the human type into
   it. Is that in scope as watching and steering, with the line drawn only at editing code?
