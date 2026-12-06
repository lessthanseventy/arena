# arena

Every design and UI change here is held to [the principles](~/projects/ficciones/docs/principles.md): read it
before designing a screen, a key or a click.

Zig builds and tests go through `menard run test` (or `menard run check` when done), never
`zig build` or `zig build test` in the shell: menard kills the run's process group, reaps orphaned
compilers and ends a wait on a stuck cache lock with the holder named. The e2e is `menard run e2e`,
never a bare `mise run e2e` in the shell: it runs the same task with the same process-group handling.

A change to what arena draws, or to its keys, updates the e2e steps that assert the old behaviour,
and says so in the commit. While working, run the e2e steps of what you changed if you need them
(`menard run e2e --only <regex>`): only the sections of `test/e2e.d/` whose name matches run
(`test/e2e.zsh` holds the helpers and sources one file per `section NAME`; `--only click` is the mouse one), each on a fresh world when the one
before it was left out. A pattern matching no section fails. A step that needs state another section leaves sets it up at its section's head.
Do not run the whole e2e before `submit_ticket`:
babylon's gate (`mise run check`) runs it once.

## Tests you change

babylon's review lists, by script, every assertion line and test name your branch removes or
rewords (unit `expect*`, the e2e's `see`/`gone`/`check`), and sends the ticket back for each one
whose commit message does not say what it meant and why that no longer holds. A new expected value
alone is not a why. The same goes for a fixture: the boards in `src/fixtures/snapshot-board.json`,
`src/app_test.zig` and `test/e2e.d/` are shaped as babylon sends them (its
`~/projects/babylon/lib/babylon/board.ex`, `phase_of` for `phase` and `waiting_on`). Never change a
fixture's field to make a test pass: a test that wants data babylon cannot send hides the bug.

Before changing a rule (a hit-test, a row's bucket, a key), list what it does on main and find the
test that holds each part. A part your change touches that no test holds gets a test first, on
main's behaviour, so the change cannot take it away unseen.

## What review keeps sending back

Four findings send most arena tickets back. Check each one before `submit_ticket`.

**Design: the principles, as arena breaks them.** Before you submit a change to what arena draws, a
key or a click, check it against these four rules:
- **Rule 1:** a new key, or a key that now does something else, is written in that screen's foot.
- **Rule 10:** a count never changes a width. A tab, a label or a column that shows a number keeps
  room for it whether the number is there or not, so nothing after it moves.
- **Rule 12:** a pick or a state is said in words or a glyph too. A lit button alone is not enough.
- **Rule 15:** in every new list, a click on a row that is not picked picks it, and a click on the
  picked row opens it. A key and a click reach the same places.

**making.zig: every item babylon sends lands once, where the human can reach it.** Each line of
Making counts what it lists and lists what it counts. A change to how items are grouped, sorted or
filtered keeps every item in exactly one place, in the board's order where the ticket says so. Read
the shape in babylon's sender, not in arena's parser:
- a goal's `steps` are its whole subtree, the parent's own tickets included (`ideas.ex` `all_steps`);
- a planning session's asks sit on the idea's `plan_ticket`, not on the epic (`plan_view.ex`);
- `needs_you` comes in the order the human should take it (`needs_you.ex`).
Test the odd case in that shape: a parent with its own step, an ask on a plan ticket.

**draw_test.zig: an assertion that holds without the change tests nothing.** A new draw assertion
fails when the change is taken out. Take it out once, run the test, see it red. Look for text only
the new drawing shows, and look inside its pane with `rowWith`. `anyRow` and a search of the whole
frame also match the same word drawn somewhere else, such as a folded summary or another big run.

**draw_making.zig: a size is read from what draws it, never worked out by hand.** Making's widths,
thresholds and trees went wrong where the builder supplied a number or a shape instead of taking it
from the real path, and the test agreed because it was given the same made-up thing:
- a column's width is the cells its drawing takes, not the letters of its text;
- a width threshold is tested from a whole screen through `draw_tabs.makingLayout` at the width the
  ticket names and one cell under it, not only by handing `layout()` an inner width you subtracted;
- goals are tested three levels deep (a top goal, a child with its own step, the child's split).
