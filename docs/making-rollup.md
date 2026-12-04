# Making's card: what is going on

The plan for #2858. It follows [the principles](~/projects/ficciones/docs/principles.md).

The human, 2026-12-03: "i think it'd be nice if the reviewers and verifiers also logged to babylon
and these "cards" were more of a rollup "what's going on" type view when they get to this Making
section. The Planning/Wants can carry the ticket info itself. We can link there where appropriate,
but I think we're a level up when we get to actually implementing".

## Two levels

- **Want** holds the ticket: its title, body, checks, asks and links. Today's ticket card is that
  card, and `space` opens it from anywhere.
- **Making** is one level up. Its right pane shows a ticket in flight as a rollup: who has worked
  on it, who is working on it now, and what it waits on. It carries no body and no checks.
  `space` opens the ticket's card for those.

"Verifier" here means the gate. babylon has no separate verify stage: *verifying* is the gate
running.

## The card

The rollup has one row per worker, in time order: the builder (its Claude session), then rebase,
the reviewer (with its readers), the gate, land and install. Each row has the worker's word, its
live or last line, and a right-aligned time.

- **Running now:** bright, led by the spinner (`⠹`, from #2867; `◐` until that lands). The time is
  how long this worker has run, counted from the start of its own stage, not from the submit.
- **Done:** dim, led by `✓` or `✗`. The line is the verdict, and the time is how long it took.
- **Not reached yet:** dim, led by `○`, with no line.

The head is the ticket's short name and the stage pips that already exist. The foot says what it
waits on and gives the keys. A ticket that rides in a gate run shows the run's other tickets under
the gate row, as the list's box does (#2804).

At Making's usual width, the card pane is about 54 cells across.

### Building

```
 #2858 Making cards: rollup of what's going on
 ◐ build  ○ review  ○ gate  ○ land

 ⠹ builder   Edit draw_making.zig            12m
             "writing the rollup rows"
 ○ review
 ○ gate
 ○ land

 waits    its Claude, working · arena:3
 ⏎ go to its Claude   space the ticket
```

### In review: the reviewer's live line

```
 #2858 Making cards: rollup of what's going on
 ● build  ◐ review  ○ gate  ○ land

 ✓ builder   submitted                      1h12
 ✓ rebase    onto 6c59878                     2s
 ⠹ review    reading lib/babylon/board.ex    48s
             comment on board.ex:212 · must change
 ○ gate
 ○ land

 waits    the reviewer
 space the ticket
```

### In the gate, riding with others

```
 #2858 Making cards: rollup of what's going on
 ● build  ● review  ◐ gate  ○ land

 ✓ builder   submitted                      1h12
 ✓ rebase    onto 6c59878                     2s
 ✓ review    approve · 2 notes               3m
 ⠹ gate      check 7/12 · e2e plan board  4m/~6m
             one run with #2804 #2775
 ○ land
 ○ install

 waits    the gate
 space the ticket
```

### Sent back, and fixing

The runs before the last fold into one line per run, so the card stays as tall as what it holds.

```
 #2858 Making cards: rollup of what's going on
 ◐ build  ○ review  ○ gate  ○ land

 ✗ run 1     gate red: plan board step 4     11m
 ⠹ builder   fixing · Edit e2e.d/13-plan…     2m
             "the step reads the old head line"
 ○ review
 ○ gate
 ○ land

 waits    its Claude, working · arena:3
 ⏎ go to its Claude   space the ticket
```

A ticket in Making that is waiting (up next, held, or in the gate queue) gets the same card with
every row `○`. The foot names what it waits on, using the words #2630 gives the list: "gate slot,
2nd", "waiting on #2775", "you: held".

## What babylon has to send

The board already sends every card's last runs as `runs` (`Record.runs/1`, board.ex:179): each is
`{run, stages: [{id, name, started_at, ended_at, result, detail, failures}]}`, oldest first. The
card reads its current run as the last of `runs`, and the runs before it from the ones ahead. What
is missing is a stage while it runs. Its row is written only when it ends (install is the one
exception), and the reviewer is a `claude -p` whose output is read only after it exits. So:

1. **Stage rows from their start.** Rebase, readers, review, gate and land each insert their
   `run_stage` row at start with `result: "running"`, as install already does, and finish it at the
   end. Each row gets a new `line` field, the worker's last progress line, and `Record.runs/1`
   sends it in each stage. For the gate, `line` is `Gates.note`. `detail` cannot carry the line,
   because it holds the stage's end words (the review's whole output, the gate's summary), which
   history and the try page show as the result. Every reader of `run_stage` has to cope with a row
   that has not ended:
   - record.ex `lane_wait`, which board.ex and digest.ex call
   - events.ex, which skips `running` for gate and review already
   - history.ex
   - try_page.ex
   - digest.ex
   - send-back causes
   - `phase_of`
   - record.ex's own queries, such as the last gate's end
2. **The reviewer logs as it runs.** Review and readers run `claude -p` with
   `--output-format stream-json --verbose` through a Port in place of `System.cmd`. Each tool call
   becomes a short `line` on the stage's row: "reading board.ex", "grep phase_of",
   "babylon check …", "comment on board.ex:212 · must change". The row is written at most once
   every 2 s. The verdict is still read from the whole output at the end, as today.

The builder needs nothing new. plan.now already carries its session's `doing` and `said`.

## Keys

- `space` opens the ticket's card. That is the ticket's details, the same card Want opens.
- `⏎` goes to the worker doing it now, when that worker has a pane (the builder's Claude).
  Otherwise `⏎` keeps what it does today.
- Each row picks on a click (rule 15). A click on the builder row goes to its Claude, the same as
  `⏎`.

## The steps, as a stack under #1985

1. **babylon:** stage rows from their start, with a `line` in each stage of the `runs` the board
   already sends, and every reader of `run_stage` coping with a row that has not ended.
2. **babylon:** the reviewer and readers write their `line` live, from stream-json.
3. **arena:** Making's card pane, for a ticket in flight, is the rollup above, in place of
   `side.fill` and `babylon detail`'s text. It reads the card's `runs`, which arena does not parse
   today. The spinner comes from #2867 if it has landed;
   otherwise it uses `◐`, and #2867 swaps it in. The e2e and the golden Making screen change with
   it.

Step 3 needs only step 1 to build. It is placed after step 2 so the human sees the reviewer's
line the day the card lands.

## The open Making tickets

- **#2630, doing vs waiting at a glance:** kept, and re-scoped. It is the list's half of the same
  idea, with bright and dim rows. Step 1 gives it what its body says babylon lacks: each
  activity's own start (`started_at` of the running stage). It goes after step 1, and its row
  times count from that start.
- **#2803, the picked goal's pane:** kept as it is. A goal's pane is a goal overview, not a
  ticket's rollup, so the two do not touch. Its hold on #2858 is lifted.
- **#2421, the head and the in-flight list:** kept, not folded. It is about the head and the `c`
  list. Its rows may later borrow the running worker's line.
- **#2804, trains and stacks grouped:** landed. The rollup reuses its grouping: the gate row names
  the run's other tickets.
- **#2855, live glyphs:** supplies the spinner (#2867). The rollup does not wait on it.
