# Planning lanes

This is the design for stack #2875 of goal #2859 (swimlanes), written in #2885. It is held to
[the principles](~/projects/ficciones/docs/principles.md). Nothing in #2886–#2889 is built until
the human has looked at this page and said it looks good.

His words on ask #275: "more of a dense/jira/swimlane type view is more appropriate for planning
… the Planning view gets the tickets and info and comments and stuff, and Making gets the more
simplified/story of the work type view." On ask #278: a lane is a top goal. Want becomes the
Planning page with every lane side by side, in order, and Making's "for what" lists the lanes and
says where each one is. On 2026-12-03 he added: "the goal tickets are going to need to be
available/highlighted/different than a ticket ticket somehow?"

**What it supersedes.** [The meta first](meta-first.md#planning)'s whole Planning section (its
four sketches, "Which goal is open" and "Planning's moves") no longer describes Want's body for a
project on lanes. Its `d` (drive) has no meaning there, since lane order replaced driven goals
(ask #277). Want for a project on `flow: next` stays as main draws it today.

## Where this departs from the ticket

Each of these is forced by what main already does with the key, or by a rule. They are listed
first so the look can settle them.

- **`S` sets the stop line, not `s`.** `s` opens the switcher on every screen before the plan
  sees a key (`App.homeKey`).
- **A lane moves with `H`/`L` on its head, not `<`/`>`.** `<` and `>` reopen and close the picked
  card on main, and `>` on a lane head would close the goal. `H`/`L` already mean "to the next
  column" for a card, so a head moves the same way.
- **`H`/`L` move across lanes on the board only.** On main, `H` is hand off and `L` opens the
  landing modal on every plan row. On the Planning board they move the picked item to the next lane instead (`h`/`l` move the pick).
  Hand off stays on the card modal's `H`, and the landing modal stays on Making, Made and the menu.
- **`space` opens the card and `⏎` goes (rule 4).** The ticket asked for `⏎` to open the card.
  On main, `space` opens it and `⏎` goes to the Claude building it, or starts it. The board keeps
  that, so `⏎` means the same thing on every screen.
- **`◆` is a goal's mark only.** Main marks a ticket in flight `◆` on Making's list, the same
  mark as a goal. Those rows take their role mark instead (below).

## A goal never looks like a ticket

A goal (a lane, a goal under it, or a goal named on a card) is drawn the same way everywhere:

- **its mark `◆`**, which no ticket row uses;
- **bold**, in the text colour, not a repo's hue: a goal spans repos, and each colour keeps one
  meaning (rule 14);
- **its progress**, `landed/total`, right-aligned in the count column, with `P%` where there is
  room.

A ticket is `#N` in its repo's hue, after its role mark. A ticket never carries `landed/total`
except a stack, which shows `▣ 2/5` (steps landed of steps).

**A goal ref acts like a ticket ref.** Wherever a goal is named (a card's `goal` line, a
`waits`/`blocks` ref, a lane tag on Making's rows), it can be picked and clicked:

- in the card modal (`space`), the `goal`, `waits` and `blocks` lines are picks that `j`/`k`
  move between;
- `⏎` on a ticket ref opens that ticket's card, as main does;
- `⏎` on a goal ref goes to Planning with that lane's head picked and scrolled into view; for a
  goal below a lane, its lane is picked and the goal's first item is the pick;
- a click on a ref does what `⏎` does, and the hover lights it (rule 15).

The card's lines, mocked as Making's card pane draws them, with a goal ref picked:

```
goal     ◆ #2859 swimlanes                                 3/22
stage    building for 12m
waits    #2877 lanes: top goals as lanes          landed
blocks   #2879 lanes: what runs now                 todo
       ▌ ◆ #2875 lanes · arena Planning              0/5      ⏎ go to its lane
comments 2 open
```

## Planning

Planning is Want's body when the scope's project is on `flow: lanes`. On `all`, each project on
lanes shows its lanes in turn, with the project's name on the row above its first lane.

- **Lanes** are columns, left to right in lane order. The fixes lane is always first and pinned:
  it stays at the left while the others scroll. It is 14 cells wide when empty (one dim line,
  `clean`), and as wide as a lane when it has items.
- **A lane** is a box 39 cells wide (44 at 110), the full lanes height, scrolling inside itself.
  Its head is in its frame: `◆` and the goal's short name on the left, `landed/total P%` on the
  right. Its first line is the stop line, `stop after #N` or a dim `no stop line`. Then the **fix
  slot**: a ruled `┄ fix` line and the fix items, or one dim `┄ fix · none` line. Then a ruled
  `┄ plan` line and the plan items, top to bottom in lane order. The stop line is also drawn
  where it falls, as a `╌╌ stop` rule, with the held items under it.
- **The side column**, `to place`, is on the right, 39 cells wide and full height. It holds
  `plan.unplaced` (counted by repo, then its rows), the ideas and the backlog, each headed with a
  count and as tall as what it holds (rule 14).
- **A project on `flow: next`** shows its next list as one more column after its lanes, headed
  `aleph · next` (the project's name). Its rows are next's rows as main draws them, numbered.
- **The detail band** is under the lanes, 14 rows (13 at 110), across the lanes' width. It shows
  the picked item (see "The picked item's detail").
- **Scrolling.** The row over the lanes says which are shown, `lanes 1–5 of 5`, and what is past
  the edge, `▸ aleph · next`. When `h`/`l` move the pick to a lane past the edge, the lanes scroll
  by whole lanes until it is in view. Nothing else scrolls them: a lane gaining an item, a count
  changing or a card landing never moves a column (rule 10). A card that lands leaves its lane at
  the next board read, and the pick stays on the same place in the lane.

When no project in scope is on lanes, Want looks as it does on main.

### At 220 × 51

Four lanes and the pinned fixes lane fit beside the side column. The pick is on #2875 in
swimlanes (the `▌` edge, amber on the lighter ground). #2873 waits on #2844 in the next lane, and
#2630 waits on #2893, so their gutters carry `▸` and `◂`.

```
 ◆ babylon   ◆ Ficciones ▾                                                                                   ↑ 3 unpushed   ◐ auto 2/6 · tools 2/12   ✓ 274 today   ▲ 0   ◇ 3 decided   ◆ orch 12s · o opens   ≡
────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────
   ✓ nothing needs you · R1 356/444  80%
  6 working · ◐ lanes · babylon model building 12m · ◔ Planning lanes: design doc preparing 3m · ◒ Making cards: rollup in review 2m · +3
 ╭─ Want ─ Making ─ Made ─ Lately ─ Machine ─────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────╮
 │Ficciones · on lanes · 5 lanes                                                                                                         lanes 1–5 of 5   ▸ aleph · next                                                 │
 │╭─ ◆ fixes ──╮ ╭─ ◆ swimlanes ──────────── 3/22 14% ─╮ ╭─ ◆ nested goals ────────── 0/10 0% ─╮ ╭─ ◆ see what runs… ────── 49/59 83% ─╮ ╭─ ◆ ask him less ──────── 24/30 80% ─╮  ╭─ to place ───────────────────── 15 ─╮│
 ││ 0/0        │ │ stop after #2890                    │ │ no stop line                        │ │ stop after #2420                    │ │ no stop line                        │  │ unplaced · in no lane               ││
 ││ clean      │ │ ┄ fix ┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄ │ │ ┄ fix · none ┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄ │ │ ┄ fix ┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄ │ │ ┄ fix · none ┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄ │  │   babylon 3 · arena 1               ││
 │╰────────────╯ │ ◬ #2903 board key's name            │ │ ┄ plan ┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄ │ │ ◬ #2905 rollup off by one           │ │ ┄ plan ┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄ │  │ #2899 seams tell once      babylon  ││
 │               │   babylon fixing review of #2877 ❝1 │ │ ◒ #2840 goal tree              ▣1/4 │ │   arena fixing beside #2419         │ │ ◐ #2810 asks come in one card    ⚑  │  │ #2900 lanes tool help      babylon  ││
 │               │ ┄ plan ┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄ │ │   babylon in gate #2841 3m          │ │ ┄ plan ┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄ │ │   babylon building 40m          ?2  │  │ #2902 flow in profiles     babylon  ││
 │               │ ◐ #2873 lanes · babylon model  ▣2/5 │ │ ◐ #2872 file_plan refuses…          │ │ ◒ #2858 Making cards: rollup        │ │ ⊘ #2811 ask once per decision       │  │ #2904 lane head click        arena  ││
 │               │   babylon building #2878 12m    ❝2  │ │   babylon building 20m          ❝3  │ │   arena in review 2m        ☐1 ❝1   │ │   babylon held: try first, waits    │  │                                     ││
 │               │   ▸ waits #2844 ◆ nested goals      │▸│ ◔ #2843 file_plan sorts steps       │ │ ◐ #2419 Want as W-A panels          │ │   for your try of #2810             │  │ ideas                               ││
 │               │▌◔ #2875 lanes · arena Planning ▣0/5 │ │   babylon preparing                 │ │   arena building 8m                 │ │ ○ #2893 waiting has a why           │  │ ◇ Build the way you want to…        ││
 │               │▌  arena preparing #2885  ☐1 ?1 ❝2   │ │   ⚠ seam #2874 lib/babylon/plan.ex  │ │ ○ #2630 doing vs waiting            │ │   babylon waiting                   │  │ ◇ The right-hand panel (Super…      ││
 │               │ ○ #2874 lanes · auto           ▣0/3 │ │ ○ #2844 board shows the tree        │ │   arena waiting                     │◂│   ◂ #2630 waits on it ◆ see what…   │  │ ◇ Goal B: a profile per project…    ││
 │               │   babylon waiting                   │ │   babylon waiting                   │ │   ▸ waits #2893 ◆ ask him less      │▸│                                     │  │ ◇ menard loose ends                 ││
 │               │   ⚠ seam #2843 lib/babylon/plan.ex  │◂│   ◂ #2873 waits on it ◆ swimlanes   │ │ ○ #2420 Made as D-A panels          │ │                                     │  │                                     ││
 │               │ ○ #2890 lanes: the switch         ⚑ │ │ ○ #2845 goals tool shows depth      │ │   arena waiting                     │ │                                     │  │ backlog                             ││
 │               │   babylon waiting               ☐3  │ │   babylon waiting                   │ │ ╌╌ stop ╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌ │ │                                     │  │   arena 1 · babylon 2 · menard 4    ││
 │               │ ╌╌ stop ╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌ │ │                                     │ │ ⊘ #2421 head H-A, in flight         │ │                                     │  │                                     ││
 │               │ ⊘ #2895 lanes in the shell          │ │                                     │ │   arena held: stop line             │ │                                     │  │                                     ││
 │               │   ficciones held: stop line         │ │                                     │ │                                     │ │                                     │  │                                     ││
 │               │                                     │ │                                     │ │                                     │ │                                     │  │                                     ││
 │               │                                     │ │                                     │ │                                     │ │                                     │  │                                     ││
 │               │                                     │ │                                     │ │                                     │ │                                     │  │                                     ││
 │               │                                     │ │                                     │ │                                     │ │                                     │  │                                     ││
 │               │                                     │ │                                     │ │                                     │ │                                     │  │                                     ││
 │               │                                     │ │                                     │ │                                     │ │                                     │  │                                     ││
 │               │                                     │ │                                     │ │                                     │ │                                     │  │                                     ││
 │               │                                     │ │                                     │ │                                     │ │                                     │  │                                     ││
 │               ╰─────────────────────────────────────╯ ╰─────────────────────────────────────╯ ╰─────────────────────────────────────╯ ╰─────────────────────────────────────╯  │                                     ││
 │                                                                                                                                                                                │                                     ││
 │╭─ ▣ #2875 lanes · arena Planning ─ stack 0/5 ─ in ◆ #2859 swimlanes 3/22 ──────────────────────────────────────────────────────────────────────────────── space card · ⏎ go ─╮ │                                     ││
 ││ arena's Planning is a dense swimlane board: lanes side by side, dense cards with      checks    ☐ 0/1 tried     his look on the doc (on #2889)                              │ │                                     ││
 ││ the ticket's info, asks and comments, reordered by keys and drag, cross-lane links    asks      ? 1 open        Planning lanes: does the doc look right?           1m       │ │                                     ││
 ││ as arrows. Stack 3 of goal #2859 (swimlanes), arena's side.  …                        comments  ❝ 2 open                                                                    │ │                                     ││
 ││                                                                                         reviewer  must change  4m   the fix slot needs its own rule line                    │ │                                     ││
 ││ repo      arena                                                                         you       note         1h   keep the side column on the right                       │ │                                     ││
 ││ goal      ◆ #2859 swimlanes                     3/22 14%                                            ↓ 3 older, on the card                                                  │ │                                     ││
 ││ role      ◔ prepare · step 1 of 5 #2885 being made · %2632                                                                                                                  │ │                                     ││
 ││ steps     #2885 → #2886 → #2887 → #2888 → #2889                                                                                                                             │ │                                     ││
 ││ waits     none                                    blocks   none                                                                                                             │ │                                     ││
 ││ seams     none                                    try first off · stop line below it                                                                                        │ │                                     ││
 ││                                                                                                                                                                             │ │                                     ││
 ││                                                                                                                                                                             │ │                                     ││
 │╰─────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────╯ ╰─────────────────────────────────────╯│
 ╰ ⌃space menu   j k pick   h l lane   J K move   H L to lane   t try first   S stop here   space card   ⏎ go   u undo ───────────────────────────────────────────────────────────────────────────────────────── ? keys ─╯
```

### At 110 × 51

The pinned fixes lane and two lanes fit. The side column scrolls in as the last column, after
the next list, as `▸ … to place` says. The detail band takes one column of fields.

```
 ◆ babylon   ◆ Ficciones ▾                                           ↑ 3 unpushed   ◐ auto 2/6    ▲ 0   ≡
──────────────────────────────────────────────────────────────────────────────────────────────────────────────
   ✓ nothing needs you · R1 356/444  80%
  6 working · ◐ lanes · babylon model 12m · ◔ Planning lanes: design doc 3m · +4
 ╭─ Want ─ Making ─ Made ─ Lately ─ Machine ───────────────────────────────────────────────────────────────╮
 │Ficciones · on lanes                                     lanes 1–2 of 5   ▸ 3 more · to place            │
 │╭─ ◆ fixes ──╮ ╭─ ◆ swimlanes ───────────────── 3/22 14% ─╮ ╭─ ◆ nested goals ─────────────── 0/10 0% ─╮ │
 ││ 0/0        │ │ stop after #2890                         │ │ no stop line                             │ │
 ││ clean      │ │ ┄ fix ┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄ │ │ ┄ fix · none ┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄ │ │
 │╰────────────╯ │ ◬ #2903 board key's name                 │ │ ┄ plan ┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄ │ │
 │               │   babylon fixing review of #2877 ❝1      │ │ ◒ #2840 goal tree              ▣1/4      │ │
 │               │ ┄ plan ┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄ │ │   babylon in gate #2841 3m               │ │
 │               │ ◐ #2873 lanes · babylon model  ▣2/5      │ │ ◐ #2872 file_plan refuses…               │ │
 │               │   babylon building #2878 12m    ❝2       │ │   babylon building 20m          ❝3       │ │
 │               │   ▸ waits #2844 ◆ nested goals           │▸│ ◔ #2843 file_plan sorts steps            │ │
 │               │▌◔ #2875 lanes · arena Planning ▣0/5      │ │   babylon preparing                      │ │
 │               │▌  arena preparing #2885  ☐1 ?1 ❝2        │ │   ⚠ seam #2874 lib/babylon/plan.ex       │ │
 │               │ ○ #2874 lanes · auto           ▣0/3      │ │ ○ #2844 board shows the tree             │ │
 │               │   babylon waiting                        │ │   babylon waiting                        │ │
 │               │   ⚠ seam #2843 lib/babylon/plan.ex       │◂│   ◂ #2873 waits on it ◆ swimlanes        │ │
 │               │ ○ #2890 lanes: the switch         ⚑      │ │ ○ #2845 goals tool shows depth           │ │
 │               │   babylon waiting               ☐3       │ │   babylon waiting                        │ │
 │               │ ╌╌ stop ╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌╌ │ │                                          │ │
 │               │ ⊘ #2895 lanes in the shell               │ │                                          │ │
 │               │   ficciones held: stop line              │ │                                          │ │
 │               │                                          │ │                                          │ │
 │               │                                          │ │                                          │ │
 │               │                                          │ │                                          │ │
 │               │                                          │ │                                          │ │
 │               │                                          │ │                                          │ │
 │               │                                          │ │                                          │ │
 │               │                                          │ │                                          │ │
 │               │                                          │ │                                          │ │
 │               │                                          │ │                                          │ │
 │               ╰──────────────────────────────────────────╯ ╰──────────────────────────────────────────╯ │
 │                                                                                                         │
 │╭─ ▣ #2875 lanes · arena Planning ─ 0/5 ─ ◆ swimlanes 3/22 ─────────────────────────────── space card ─╮ │
 ││ arena's Planning is a dense swimlane board: lanes side by side, dense cards with the…                │ │
 ││ goal      ◆ #2859 swimlanes                3/22     repo   arena                                     │ │
 ││ role      ◔ prepare · step 1 of 5 #2885 being made · %2632                                           │ │
 ││ waits     none                                       seams  none                                     │ │
 ││ checks    ☐ 0/1 tried · his look on the doc (on #2889)                                               │ │
 ││ asks      ? 1 open · Planning lanes: does the doc look right?   1m                                   │ │
 ││ comments  ❝ 2 open                                                                                   │ │
 ││   reviewer  must change  4m   the fix slot needs its own rule line                                   │ │
 ││   you       note         1h   keep the side column on the right                                      │ │
 ││             ↓ 3 older, on the card                                                                   │ │
 ││                                                                                                      │ │
 │╰──────────────────────────────────────────────────────────────────────────────────────────────────────╯ │
 ╰ ⌃space menu  j k  h l lane  J K move  H L to lane  t try  S stop  space card ────────────────── ? keys ─╯
```

### A project on next, as its column

The column at the right end of the 220 sketch above, scrolled into view. `J`/`K`, `x` and `u`
act on it as they do on next today.

```
╭─ aleph · next ────────────────── 4 ─╮
│ 1 ◐ #1241 aleph: the page reader    │
│     aleph building 6m               │
│ 2 ○ #1244 a book's contents page    │
│     aleph after #1241               │
│ 3 ○ #1250 footnotes                 │
│     aleph after #1244               │
│ 4 ○ #1251 search in a book          │
│     aleph manual                    │
╰─────────────────────────────────────╯
```

## The dense card

Each item is two lines, plus one line for each of its waits, seams and held why. Its height
follows what it holds, never the pick or a hover (rule 10).

```
◐ #2873 lanes · babylon model  ▣2/5        role, #N in its repo's hue, short name, ▣ steps
  babylon building #2878 12m    ❝2         repo in its hue, what it is doing, age, counts
  ▸ waits #2844 ◆ nested goals             a cross-lane wait, toward the other lane
  ⚠ seam #2843 lib/babylon/plan.ex         a shared file with another lane's item
```

- **Line 1:** the role mark, `#N` in the repo's hue, the short name cut at a word with `…`, and
  for a stack `▣` with `landed/steps` right-aligned. The try-first mark `⚑` sits at the right end
  when it is on.
- **Line 2,** indented under it (rule 14): the repo name in its hue, what it is doing in words
  (`building #2878`, `preparing`, `in review`, `in gate #2841`, `waiting`, `held: stop line`,
  `fixing review of #2877`), its age, then the counts right-aligned: `☐` checks not yet tried,
  `?` open asks, `❝` open comments. A zero count is not drawn.
- **Held** shows its why on line 2 and the lines after it, in full: `held: stop line`, or
  `held: try first, waits for your try of #2810`.

Role marks, each with its word on line 2 (rule 12) and its role colour from `Roles`:

| Mark | Role (`plan.lanes` item `role`) | Colour |
|---|---|---|
| `◐` | build: the lane's item being built | working blue |
| `◔` | prepare: the next item, reading and planning | working blue, dim |
| `◒` | running: past build, in review, gate or verify | checking cyan |
| `◬` | fix: in the lane's fix slot | failed red |
| `○` | waiting: below build and prepare | queued dim |
| `⊘` | held: below the stop line, or held for a try | dim, why in text |
| `⚑` | try first is on | amber (the human's) |
| `⚠` | a seam, as main's overlap warning draws it | warn |

## The picked item's detail

The detail band under the lanes shows the picked card's info (the peek of rule 4), and
`space` opens the whole card as a modal over it. The band is read-only and fixed in size; its
text scrolls with PgUp/PgDn as the right pane's does today.

- **Its frame** names the item, `▣ #2875 lanes · arena Planning`, its kind and steps, and its
  lane as a goal ref, `◆ #2859 swimlanes 3/22`.
- **Left half:** the head of the body (three lines, cut with `…`), then `repo`, `goal`, `role`
  (with the step being built or prepared, and its Claude), `steps` for a stack, `waits` and
  `blocks`, `seams`, and the try-first and stop-line state.
- **Right half:** `checks` (tried of total, and the first one's words), `asks` (open ones, newest
  first, with their age), and `comments` from `tickets[].comments`: the open count, then the
  newest three as `by`, `kind`, age and the text's first line, then `↓ N older, on the card`.
- At 110 the two halves stack as one column.
- A lane head picked shows the goal: its title, `landed/total`, stop line, and its items' roles
  counted (`1 building · 1 preparing · 4 waiting · 1 held`).

## Cross-lane links and seams

- **A cross-lane wait** (an item's `waits_on` naming a ticket in another lane) is a line on both
  cards. The waiting card says `▸ waits #2844 ◆ nested goals`; the other says
  `◂ #2873 waits on it ◆ swimlanes`. The triangle always points toward the other end's lane.
- **When the two lanes are next to each other,** the one-cell gutter between them carries the same
  triangle on that line's row: the arrow between columns. When they are not, the cards' lines are
  the link, and the lane is named.
- **When either end is picked,** the other end's card gets the hover ground. If it is scrolled out,
  the row over the lanes names it: `▸ #2844 in nested goals`. Neither ever moves a column.
- **A seam** is a `⚠` line on both items, `⚠ seam #2843 lib/babylon/plan.ex`, naming the other
  item and the first shared file, with `+N` when there are more. The band lists every file.
  `files_unknown` is a dim `? files unknown` line.

## Making's "for what"

The list keeps its place and size. Its rows become the lanes, in lane order, after `everything`.
Each row is a goal (`◆`, bold) with where its lane is, from `plan.lanes` roles, and `landed/total`
right-aligned. A project on next is one dim row, its name and `· next`, saying what is building
and how many are in next. #2858's rollup stays the story of the work in the list under it.

Where a lane is, in this order: what builds or runs (`◐ building #N`, `◒ in review #N`, `◒ in
gate #N`), what prepares (`◔ preparing #N`), its fix (`◬ fixing #N`), then a hold (`⊘ #N waits
for your try of #M`, `waits on #N ◆ lane`) or its stop line. An empty lane is a dim `clean`.

In the list under it, goals are `◆` bold with their bar and `landed/total`, and tickets carry their
role mark, never `◆`. The goal tag at a row's end is a goal ref (`· ◆ swimlanes`).

### At 220 × 51

The Making tab's body, from its first row down; the head above it is as on main.

```
 ╭─ Want ─ Making ─ Made ─ Lately ─ Machine ─────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────╮
 │see what runs,…    49/59 · send-backs cost…   64/67 · faster, steadier…  21/26 · plans and goals 5/6 · nested goals 0/10 · stacks are the…    0/7 · swimlanes 3/22 · CPU: 23/24…   auto started 2 of 6 · 6 in flight   │
 │ all ·  arena ·  babylon ·  ficciones ·  menard                                                                                                                                                              [ ] repo  │
 │╭─ for what ───────────────────────────────────────────────────────────────────────────────────────────────────────────╮╭─ where it is ───────────────────────────────────────────────────────────────────────────────╮│
 ││▌ everything                                                                                                      105 ││ up next                                                                                  44 ││
 ││ ◆ fixes                          clean                                                                           0/0 ││ building                                                                                  3 ││
 ││ ◆ swimlanes                      ◐ building #2878 · ◔ preparing #2885 · ◬ fixing #2903 · stop after #2890       3/22 ││ reviewing                                                                                 2 ││
 ││ ◆ nested goals                   ◒ in gate #2840 · ◐ building #2872 · ◔ preparing #2843                         0/10 ││ reviewed                                                                                  8 ││
 ││ ◆ see what runs, waits, and why  ◒ in review #2858 · ◐ building #2419 · ◬ fixing #2905                         49/59 ││ verifying                                                                                 7 ││
 ││ ◆ ask him less                   ◐ building #2810 · ⊘ #2811 waits for your try of #2810                        24/30 ││ installing                                                                                0 ││
 ││   aleph · next                   ◐ building #1241 · 4 in next                                                        ││ installed                                                                               200 ││
 ││                                                                                                                      ││                                                                                             ││
 │╰──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────╯╰─────────────────────────────────────────────────────────────────────────────────────────────╯│
 │╭─ everything · 105 ───────────────────────────────────────────────────────────────────────────────────────────────────────────╮╭─────────────────────────────────────────────────────────────────────────────────────╮│
 ││ ◆ swimlanes                                                                                                ━─── 3/22         ││ goal     ◆ #2859 swimlanes                                 3/22                     ││
 ││   ◐ #2878 goal verbs                                                       babylon ●◌○○ building   12m · ◆ swimlanes         ││ stage    building for 12m                                                           ││
 ││   ◔ #2885 Planning lanes: design doc                                         arena ◌○○○ preparing   3m · ◆ swimlanes         ││ waits    #2877 lanes: top goals as lanes          landed                            ││
 ││   ◬ #2903 board key's name                                                 babylon ●◌○○ fixing      1m · ◆ swimlanes         ││ blocks   #2879 lanes: what runs now                 todo                            ││
 ││ ◆ see what runs, waits, and why                                                                            ━━━━─ 49/59       ││          ◆ #2875 lanes · arena Planning              0/5                            ││
 ││   ◒ #2858 Making cards: rollup of what's going on                            arena ●●◐○ in review   2m · ◆ see what…         ││ comments 2 open                                                                     ││
 ││   ○ #2630 doing vs waiting at a glance                          arena   waits on #2893 ◆ ask him less · ◆ see what…          ││                                                                                     ││
 │╰──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────╯╰─────────────────────────────────────────────────────────────────────────────────────╯│
 ╰ ⌃space menu   ⏎ into the list   h l panel   [ ] repo ─────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────╯
```

### At 110 × 51

```
 ╭─ Want ─ Making ─ Made ─ Lately ─ Machine ───────────────────────────────────────────────────────────────╮
 │see what runs,…    49/59 · send-backs cost…   64/67 · CPU: 23/24 ·…  auto started 2 of 6 · 6 in flight   │
 │ all ·  arena ·  babylon ·  ficciones ·  menard                                                [ ] repo  │
 │╭─ for what ────────────────────────────────────────────────────╮╭─ where it is ────────────────────────╮│
 ││▌ everything                                               105 ││ up next                           44 ││
 ││ ◆ fixes             clean                                 0/0 ││ building                           3 ││
 ││ ◆ swimlanes         ◐ #2878 · ◔ #2885 · ◬ #2903          3/22 ││ reviewing                          2 ││
 ││ ◆ nested goals      ◒ #2840 · ◐ #2872 · ◔ #2843          0/10 ││ reviewed                           8 ││
 ││ ◆ see what runs, w… ◒ #2858 · ◐ #2419 · ◬ #2905         49/59 ││ verifying                          7 ││
 ││ ◆ ask him less      ◐ #2810 · ⊘ #2811 your try of #2810 24/30 ││ installing                         0 ││
 ││   aleph · next      ◐ #1241 · 4 in next                       ││ installed                        200 ││
 ││                                                               ││                                      ││
 │╰───────────────────────────────────────────────────────────────╯╰──────────────────────────────────────╯│
 │ …                                                                                                       │
```

## Keys

The board is one sheet of columns: `j`/`k` move in a column, `h`/`l` between columns (rule 2).
The pick is (lane, index); index 0 is the lane's head.

| Key | On the board | On main today |
|---|---|---|
| `j` `k` | the pick down and up its lane, head first | the same in a list |
| `h` `l` | the pick to the lane left or right, at the same height or the last item | into a thing and back out, or between Making's panels |
| `J` `K` | the picked item down or up its lane | moves a ticket of next, or a todo in its repo's order |
| `H` `L` | the picked item to the lane left or right, at the same place; on a head, the lane itself | hand off, and the landing modal |
| `t` | try first on or off for the picked item | sends a goal or a backlog row to todo |
| `S` | the stop line after the picked item; on the item already the stop, off | free (`s` is the switcher) |
| `u` | puts the last move back while the foot offers it (5 s), as next's undo does | the same, for next |
| `space` | opens the picked card (modal) | the same |
| `⏎` | goes: to the Claude on it, or starts a free todo | the same |
| `a` | on a side-column row, a lane for it (`a goal…` lists the lanes) | `a goal…` on a row |
| `+` | a new ticket in the picked lane | a new ticket in the picked goal |
| `<` `>` | reopen and close the picked card, unchanged | the same |

Fixes lane: nothing moves above it. `H` on the first lane's head, or `K` past a lane's top, does
nothing. A move babylon refuses shows its refusal in the foot as main does (`refused-<id>`).

### The foot bar for each pick

```
a card     j k pick   h l lane   J K move   H L to lane   t try first   S stop here   space card   ⏎ go   u undo     ? keys
a head     j k pick   h l lane   H L move lane   S stop off   space goal   + ticket                                ? keys
to place   j k pick   h l lane   a lane…   space card   ⏎ go                                                       ? keys
next row   j k pick   h l lane   J K move   x drop   space card   ⏎ start   u undo                                 ? keys
```

At 110 each word after a key shortens (`t try`, `S stop`), never wraps. Every key in the foot is
a button (rule 15).

## Mouse

- **A click** picks a card or a head; a click on the picked one opens it (`space`).
- **Drag a card** within its lane, to another lane, onto a lane's fix slot, or from `to place`
  onto a lane. While dragging, a one-row `╌╌` gap shows where it will land, drawn over the
  column, and the lane under the pointer has the hover ground. Dropping sends one command.
  Dropping where it was sends nothing.
- **Drag a lane head** sideways; the gutter it would land in shows `┃`. The fixes lane's head does
  not drag, and nothing drops before it.
- **A click on a ref** (a `waits`/`seam` line, a goal ref) does what `⏎` does on it.
- The wheel scrolls the lane under the pointer; `shift`+wheel scrolls the lanes sideways.

## Commands

Every key and drag above is one `babylon` command, as #2878 gives them (rule 7). `N` is the
item's ticket, `G` a lane's goal, `P` a place counted from 1, `WAS`
the place it had and `G0` the lane it was in.

| Key or drag | Command | `u` sends |
|---|---|---|
| `J`/`K`, drag in its lane | `babylon goal move N --at P` | `babylon goal move N --at WAS` |
| `H`/`L` on a card, drag to a lane | `babylon goal put N --in G --at P` | `babylon goal put N --in G0 --at WAS` (with `--fix` if it was) |
| drag onto a fix slot | `babylon goal put N --in G --fix` | as above |
| `a` lane…, drag from `to place` | `babylon goal put N --in G --at P` | none: it goes back to `to place` by hand |
| `H`/`L` on a head, drag a head | `babylon goal order G --at P` | `babylon goal order G --at WAS` |
| `t` | `babylon goal try-first N on` or `off` | the other one |
| `S` | `babylon goal stop G --after N`, or `--off` | the stop it had: `--after M` or `--off` |
| `J`/`K`, `x` on next's column | `babylon next N --at P`, `babylon next N --drop` | as main |
| `+` | `babylon new --epic G`, as main's new ticket in a goal; it lands in `to place` until placed | none |

`babylon goal lanes` lists what the board draws. Moves in a row of one item are put back to
where the first began, as `movedNext` does.

## What it reads

From board.json, as #2881 gives it: `plan.lanes` (each lane's `goal`, `short`, `title`, `place`,
`stop_after`, `landed`, `total`, `items` and `fix`, each item's `ticket`, `kind`, `repo`, `short`,
`status`, `stage`, `step`, `role`, `why`, `try_first`, `set_by`, `waits_on`, `seams`,
`files_unknown`), `plan.unplaced`, `projects[].flow`, `plan.next` for projects on next, and
`tickets[].comments`, `checks` and `asks` for the detail.

## Not in this doc

- How auto picks what runs (#2879, #2882): the board only draws the roles babylon sends.
- The tab's name: it stays `Want`.
