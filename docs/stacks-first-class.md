# Stacks first class

**Built.** Epic #2991 landed this design; the e2e section `stacks` walks it.

The design for epic #2991, written in #2999. It is held to
[the principles](~/projects/ficciones/docs/principles.md) and [what arena is](what-arena-is.md), and
uses [the lanes doc](planning-lanes.md)'s marks: `◆` a goal, `▣ landed/steps` a stack, and the role
marks (`◐` building, `◒` past build: in review or the gate, `○` waiting, `✓` landed). Every later
step of #2991 builds what this page draws.

His words, 2026-12-04, on Making: "stacks should be kinda first class everywhere … we would want a
row for the stack that would show a rollup card, then maybe like a github PR style UI on the right
for the comments", and "installed hasn't gone up, and everything goes down … stuff moves around a
lot". On Lately: "we have information overload/stuff spread out and in multiple places". On the
interview card: "planning and getting work into the system is infecting "needs you" and Making".
His answers on ask 301 decide the rest; they are quoted in #2991's body.

**His layout, 2026-12-04 ~17:10,** on a sketch over today's Making screen: "i think the top left
box should be the birds eye view, then a queue/couple boxes that will sort things, and the two
contextual panes at the bottom." The sketch keeps ask 301's three columns at the bottom (the list,
a narrow pane, a wide pane), so the rollup is the narrow pane and the review the wide one.

**#3013, landing as a pull request,** is being planned (#3014). This page uses today's words
(review, gate, land, install); a stack's rollup and review pane are already one PR's page in all but
name, and #3014 renames what it renames.

Every mock below is exact: a line at 200 is 200 cells, a line at 110 is 110 cells, with trailing
blanks, and a full screen is 55 or 51 lines. Crops say their own width. They were made by a script
and checked with `awk '{print length}'`.

## Making

Top, left to right: **for what** (the bird's eye, the goal tree, folding and sorting), **where it
is** (the stages, each with its count) and **needs you** (the second queue box: only what blocks
work in flight, each item with its key). Bottom: the picked line's **list**, the picked row's
**rollup** (narrow), and its **review** (wide).

The tab head row (goal strip, CPU words, `auto started 2 of 4 · 14 in flight`) is gone: each of its
facts has a home elsewhere (see "One home per fact"), and the panels rise into its row.

`needs you` moves out of "where it is" (where #2899 put it as the first line) into its own box, so
what waits on him shows without a pick. Its rows are the needs-you list #2899 draws, with the key
that acts on each; a click or `⏎` acts. Empty, it is one dim line, `nothing needs you`, in a box of
the same size (principle 10). It is the box his sketch left for him to fill, and he chose it (interview #306).

### At 200 × 55

Stack #2806 is picked in `building`, folded out. Its rollup and review fill the two panes.

```
 ◆ babylon   ◆ all ▾                                                     ↑ 12 unpushed   ◐ auto 2/4 · tools 2/12   ▲ 1   14 in flight   ✓ 22 today  R1 454/521   ◇ 1 decided   ◆ orch 12s · o opens   ≡ 
────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────
 ╭─ Want 2 ─ Making ─ Made ─ Machine ─────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────╮ 
 │  all ·  arena ·  babylon ·  ficciones ·  menard                                                                                                                                         [ ] repo   │ 
 │╭─ for what · by start ──────────────────────────────────────────────────────────────────────────────────────╮╭─ where it is ───────────────────────────╮╭─ needs you ───────────────────────── 1 ─╮│ 
 ││▌ everything                                                                                    22/102  22% ││  up next                             35 ││ ? #3011 sized text: clear on resize…    ││ 
 ││  ▾ ◆ see what runs, waits, and why                                                              56/73  77% ││▌ building                             3 ││   arena · its Claude asks            4m ││ 
 ││      ▣ #2982 Making card: worker rollup · arena                       ●32 ◒1 ○2                 32/35  91% ││  reviewing                            0 ││   1 resize  2 every redraw  ⏎ answer    ││ 
 ││      ✓ #3010 held stack is one card, one y                                                    landed 14:02 ││  reviewed                             0 ││                                         ││ 
 ││      ▣ #2991 stacks first class in arena                              ◒◐○○○○○○○○○                0/11   0% ││  verifying                            2 ││                                         ││ 
 ││  ▸ ◆ send-backs cost less                                                              paused   66/67  99% ││  installing                           0 ││                                         ││ 
 ││  ▸ ◆ nested goals                                                                                5/10  50% ││  installed today                     19 ││                                         ││ 
 ││  ▣ #2806 stacks are the unit of work                              ◒◒◒◒◒◒◒◒◒◐                     0/10   0% ││                                         ││                                         ││ 
 ││  ▾ no goal                                                                                                 ││                                         ││                                         ││ 
 ││      ◐ #3011 sized text leaks into other panes                                                             ││                                         ││                                         ││ 
 │╰────────────────────────────────────────────────────────────────────────────────────────────────────────────╯╰─────────────────────────────────────────╯╰─────────────────────────────────────────╯│ 
 │╭─ building · 3 ───────────────────────────────────────────────────────────────╮╭─ ▣ #2806 stacks are the unit of work ─────── 0/10 ─╮╭─ review · ▣ #2806 ───────────────────── 4 open · 9 closed ─╮│ 
 ││▌▾ ▣ #2806 stacks are the unit of work        babylon ▣ ◒◒◒◒◒◒◒◒◒◐  0/10  12m ││ 9 reviewed · 1 building · 0 landed                 ││ whole stack · read at the top, #2988                       ││ 
 ││     ◒ 1  #2811 stacks land together                             reviewed 15h ││                                                    ││ ✗ ride 2  changes asked · 1 must change, 3 notes        2m ││ 
 ││     ◒ 2  #2813 stack steps reviewed at submit                   reviewed 13h ││ steps                                              ││   test/babylon/try_page_test.exs                           ││ 
 ││     ◒ 3  #2812 red stack names its step                         reviewed 14h ││ ◒  1 #2811 stacks land together           reviewed ││   :196  must change · open · reviewer                      ││ 
 ││     ◒ 4  #2814 stacks-in-flight limit                           reviewed 14h ││ ◒  2 #2813 stack steps reviewed at submit reviewed ││         The ticket asks for this test "with an install     ││ 
 ││     ◒ 5  #2815 one try sheet per stack                          reviewed 13h ││ ◒  3 #2812 red stack names its step       reviewed ││         running". This test finishes both steps with       ││ 
 ││     ◒ 6  #2816 stack rules: lands together                      reviewed 11h ││ ◒  4 #2814 stacks-in-flight limit         reviewed ││         "nothing to install", so the notice goes out…      ││ 
 ││     ◒ 7  #2827 a stack is one row in next                       reviewed 12h ││ ◒  5 #2815 one try sheet per stack        reviewed ││   lib/babylon/pipeline.ex                                  ││ 
 ││     ◒ 8  #2963 Fix stack #2806: the review asked for changes    reviewed 6h  ││ ◒  6 #2816 stack rules: lands together    reviewed ││   :1848 note · open · reviewer                             ││ 
 ││     ◒ 9  #2987 Fix stack #2806: the review asked for changes    reviewed 33m ││ ◒  7 #2827 a stack is one row in next     reviewed ││         Checked against comments 3419/3422/3438. kept_step ││ 
 ││     ◐ 10 #2988 stack-fix: #2813/#2815 findings                  building 12m ││ ◒  8 #2963 Fix stack #2806: the review…   reviewed ││         stores early_review only when this submit's own…   ││ 
 ││  ▸ ▣ #2991 stacks first class in arena        arena ▣ ◒◐○○○○○○○○○  0/11   3m ││ ◒  9 #2987 Fix stack #2806: the review…   reviewed ││   :1870 note · open · reviewer                             ││ 
 ││    ◐ #3011 sized text leaks into other panes    arena ◐○○○                6m ││ ◐ 10 #2988 stack-fix: #2813/#2815…        building ││         Checked against comments 3427/3440 and 3428/3441:  ││ 
 ││                                                                              ││      ⠹ builder  Edit try_page_test.exs         12m ││         who announces, one notice for several steps,…      ││ 
 ││                                                                              ││                 "an install running for both…      ││   test/babylon/stack_test.exs                              ││ 
 ││                                                                              ││                                                    ││   :57   note · open · reviewer                             ││ 
 ││                                                                              ││ the ride                                           ││         The reworded or removed assertions in stack_test,  ││ 
 ││                                                                              ││ ✗ ride 2   review: 1 must change                2m ││         placement_test and settings_test are settled by…   ││ 
 ││                                                                              ││ ○ rebase                                           ││ ✓ ride 1  approve · 0 open                              4h ││ 
 ││                                                                              ││ ○ review   the whole stack                         ││                                                            ││ 
 ││                                                                              ││ ○ gate                                             ││ step 2 · #2813 stack steps reviewed at submit              ││ 
 ││                                                                              ││ ○ land     together, 10 steps                      ││ ✗ run 1   changes asked · 1 must change, 2 notes       13h ││ 
 ││                                                                              ││ ○ install                                          ││ ✓ run 2   approve                                      12h ││ 
 ││                                                                              ││                                                    ││   lib/babylon/pipeline/review.ex                           ││ 
 ││                                                                              ││ waits    #2988, its Claude · babylon:4             ││   :1818 must change · closed · reviewer                    ││ 
 ││                                                                              ││                                                    ││         kept_step calls Record.put(ticket, "review", …)    ││ 
 ││                                                                              ││                                                    ││         with the ticket as it is before the submit, so…    ││ 
 ││                                                                              ││                                                    ││         ↳ change 3f1c2aa · ruling: filed under the new run ││ 
 ││                                                                              ││                                                    ││   test/babylon/pipeline/stack_test.exs                     ││ 
 ││                                                                              ││                                                    ││   :328  note · closed · reviewer                           ││ 
 ││                                                                              ││                                                    ││         The check asks that a refused step is not queued   ││ 
 ││                                                                              ││                                                    ││         and carries its comments. This test calls…         ││ 
 ││                                                                              ││                                                    ││         ↳ reply: covered through submit_ticket, 7a01be2    ││ 
 ││                                                                              ││                                                    ││                                                            ││ 
 ││                                                                              ││                                                    ││ the reviewer's steps · ride 2                              ││ 
 ││                                                                              ││                                                    ││   reading try_page_test.exs                                ││ 
 │╰──────────────────────────────────────────────────────────────────────────────╯╰────────────────────────────────────────────────────╯╰───────────────────────────────────────────────── ↓ 9 more ─╯│ 
 ╰ ⌃space menu   h l panel   j k pick   h fold   V sort   space the ticket   ⏎ go to its Claude   PgUp PgDn review   [ ] repo   # refs ────────────────────────────────────────────────────── ? keys ─╯ 
```

### At 110 × 51

The three top boxes narrow. The bottom has two columns: the right one stacks the rollup over the
review, and the review scrolls (`↓ 41 more`).

```
 ◆ babylon   ◆ all ▾                                        ↑ 12 unpushed   ◐ auto 2/4   ▲ 1   ✓ 22 today   ≡ 
──────────────────────────────────────────────────────────────────────────────────────────────────────────────
 ╭─ Want 2 ─ Making ─ Made ─ Machine ───────────────────────────────────────────────────────────────────────╮ 
 │  all ·  arena ·  babylon ·  ficciones ·  menard                                               [ ] repo   │ 
 │╭─ for what · by start ──────────────────────────╮╭─ where it is ────────────╮╭─ needs you ────────── 1 ─╮│ 
 ││▌ everything                             22/102 ││  up next              35 ││ ? #3011 sized text…      ││ 
 ││  ▾ ◆ see what runs, waits, and why       56/73 ││▌ building              3 ││   its Claude asks     4m ││ 
 ││      ▣ #2982 Making card: worker rollup  32/35 ││  reviewing             0 ││   1 2  ⏎ answer          ││ 
 ││      ✓ #3010 held stack is one card      14:02 ││  reviewed              0 ││                          ││ 
 ││      ▣ #2991 stacks first class in arena  0/11 ││  verifying             2 ││                          ││ 
 ││  ▸ ◆ send-backs cost less                66/67 ││  installing            0 ││                          ││ 
 ││  ▸ ◆ nested goals                         5/10 ││  installed today      19 ││                          ││ 
 ││  ▣ #2806 stacks are the unit of work      0/10 ││                          ││                          ││ 
 ││  ▾ no goal                                     ││                          ││                          ││ 
 ││      ◐ #3011 sized text leaks into other…      ││                          ││                          ││ 
 │╰────────────────────────────────────────────────╯╰──────────────────────────╯╰──────────────────────────╯│ 
 │╭─ building · 3 ─────────────────────────────────────────────╮╭─ ▣ #2806 stacks are the unit… ──── 0/10 ─╮│ 
 ││▌▾ ▣ #2806 stacks are the unit of…   ▣ ◒◒◒◒◒◒◒◒◒◐  0/10 12m ││ 9 reviewed · 1 building · 0 landed       ││ 
 ││     ◒ 1  #2811 stacks land together           reviewed 15h ││                                          ││ 
 ││     ◒ 2  #2813 stack steps reviewed at submit reviewed 13h ││ steps                                    ││ 
 ││     ◒ 3  #2812 red stack names its step       reviewed 14h ││ ◒  1 #2811 stacks land together reviewed ││ 
 ││     ◒ 4  #2814 stacks-in-flight limit         reviewed 14h ││ ◒  2 #2813 stack steps…         reviewed ││ 
 ││     ◒ 5  #2815 one try sheet per stack        reviewed 13h ││ ◒  3 #2812 red stack names…     reviewed ││ 
 ││     ◒ 6  #2816 stack rules: lands together    reviewed 11h ││ ◒  4 #2814 stacks-in-flight…    reviewed ││ 
 ││     ◒ 7  #2827 a stack is one row in next     reviewed 12h ││ ◒  5 #2815 one try sheet per…   reviewed ││ 
 ││     ◒ 8  #2963 Fix stack #2806: the review…   reviewed 6h  ││ ◒  6 #2816 stack rules: lands…  reviewed ││ 
 ││     ◒ 9  #2987 Fix stack #2806: the review…   reviewed 33m ││ ◒  7 #2827 a stack is one row…  reviewed ││ 
 ││     ◐ 10 #2988 stack-fix: #2813/#2815…        building 12m ││ ◒  8 #2963 Fix stack #2806…     reviewed ││ 
 ││  ▸ ▣ #2991 stacks first class in…   ▣ ◒◐○○○○○○○○○ 0/11  3m ││ ◒  9 #2987 Fix stack #2806…     reviewed ││ 
 ││    ◐ #3011 sized text leaks into other panes      ◐○○○  6m ││ ◐ 10 #2988 stack-fix…           building ││ 
 ││                                                            ││      ⠹ builder  Edit…                12m ││ 
 ││                                                            ││                 "an install running…     ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││ the ride                                 ││ 
 ││                                                            ││ ✗ ride 2   review: 1 must change      2m ││ 
 ││                                                            ││ ○ rebase                                 ││ 
 ││                                                            ││ ○ review   the whole stack               ││ 
 ││                                                            ││ ○ gate                                   ││ 
 ││                                                            ││ ○ land     together, 10 steps            ││ 
 ││                                                            ││ ○ install                                ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││ waits    #2988, its Claude · babylon:4   ││ 
 ││                                                            ││                                          ││ 
 ││                                                            │╰──────────────────────────────────────────╯│ 
 ││                                                            │╭─ review · ▣ #2806 ────────────── 4 open ─╮│ 
 ││                                                            ││ whole stack · read at the top, #2988     ││ 
 ││                                                            ││ ✗ ride 2  changes asked · 1 must…     2m ││ 
 ││                                                            ││   test/babylon/try_page_test.exs         ││ 
 ││                                                            ││   :196  must change · open · reviewer    ││ 
 │╰────────────────────────────────────────────────────────────╯╰────────────────────────────── ↓ 41 more ─╯│ 
 ╰ ⌃space menu  h l  j k  h fold  V sort  space  ⏎ go  PgUp PgDn ────────────────────────────────── ? keys ─╯ 
```

## 1. A stack is one row

In "where it is", in the list under it and in "for what", a stack is one row. It sits on the line
of its least-advanced step that has started, so it moves only when the whole stack moves on. A stack
none of whose steps has started sits in `up next`. Once its steps land together (#2806), the stack's
line is its ride's own stage.

- **Its row:** the fold mark (`▸` folded, `▾` open), `▣`, the epic's `#N` in its repo's hue, its
  short name cut at a word, the repo, then `▣` and a pip per step in stack order, `landed/steps`
  right-aligned in the count column, and the age of what it is doing now.
- **The pips:** `●` landed, `◐` building, `◒` in review or the gate, `○` waiting. Past 12 steps they
  count instead: `●32 ◒1 ○2`. A lone ticket keeps its own four stage pips (`◐○○○`: build, review,
  gate, land); `▣` before a stack's pips tells the two apart.
- **Folding:** `l` on a folded stack opens it and `h` folds it (goal heads fold with `⏎` and `z`
  today, not `h`/`l`); a click on `▸`/`▾` does the same. Elsewhere `h`/`l` still move between panels. Open, its steps show
  beneath it, indented (principle 14): each its role mark, its place in the stack, `#N`, short
  name, its stage word and age. The fold is the human's: a board read never opens or closes it.
- **Counting:** a stack counts 1 on its line in "where it is". `building · 3` is #2806, #2991 and
  #3011.

The mock uses #2806 as it was asked: 9 steps reviewed and 1 building (#2988, the fix its ride's
review asked for), so it sits on `building`.

The list, 80 cells, as it sits at 200:

```
╭─ building · 3 ───────────────────────────────────────────────────────────────╮
│▌▾ ▣ #2806 stacks are the unit of work        babylon ▣ ◒◒◒◒◒◒◒◒◒◐  0/10  12m │
│     ◒ 1  #2811 stacks land together                             reviewed 15h │
│     ◒ 2  #2813 stack steps reviewed at submit                   reviewed 13h │
│     ◒ 3  #2812 red stack names its step                         reviewed 14h │
│     ◒ 4  #2814 stacks-in-flight limit                           reviewed 14h │
│     ◒ 5  #2815 one try sheet per stack                          reviewed 13h │
│     ◒ 6  #2816 stack rules: lands together                      reviewed 11h │
│     ◒ 7  #2827 a stack is one row in next                       reviewed 12h │
│     ◒ 8  #2963 Fix stack #2806: the review asked for changes    reviewed 6h  │
│     ◒ 9  #2987 Fix stack #2806: the review asked for changes    reviewed 33m │
│     ◐ 10 #2988 stack-fix: #2813/#2815 findings                  building 12m │
│  ▸ ▣ #2991 stacks first class in arena        arena ▣ ◒◐○○○○○○○○○  0/11   3m │
│    ◐ #3011 sized text leaks into other panes    arena ◐○○○                6m │
│                                                                              │
```

At 110, 62 cells:

```
╭─ building · 3 ─────────────────────────────────────────────╮
│▌▾ ▣ #2806 stacks are the unit of…   ▣ ◒◒◒◒◒◒◒◒◒◐  0/10 12m │
│     ◒ 1  #2811 stacks land together           reviewed 15h │
│     ◒ 2  #2813 stack steps reviewed at submit reviewed 13h │
│     ◒ 3  #2812 red stack names its step       reviewed 14h │
│     ◒ 4  #2814 stacks-in-flight limit         reviewed 14h │
│     ◒ 5  #2815 one try sheet per stack        reviewed 13h │
│     ◒ 6  #2816 stack rules: lands together    reviewed 11h │
│     ◒ 7  #2827 a stack is one row in next     reviewed 12h │
│     ◒ 8  #2963 Fix stack #2806: the review…   reviewed 6h  │
│     ◒ 9  #2987 Fix stack #2806: the review…   reviewed 33m │
│     ◐ 10 #2988 stack-fix: #2813/#2815…        building 12m │
│  ▸ ▣ #2991 stacks first class in…   ▣ ◒◐○○○○○○○○○ 0/11  3m │
│    ◐ #3011 sized text leaks into other panes      ◐○○○  6m │
│                                                            │
```

## 2. Steady order

Every Making list goes by `started_at`, oldest first: a ticket's from #2996, a stack's from its
goal's `started_at` (its first step's start). What has not started goes after, in next's order.
Nothing moves up because it became active; a row keeps its place until it lands.

- **For what** sorts the same way by default, and says so in its frame (`for what · by start`).
  `V` cycles the sort: by start, by landed share, by name. It is a view, not an order babylon keeps,
  so it moves nothing on the board. `V` is free on plan rows (the card modal's `V` reopens an ask,
  and stays there).
- **A landed row stays in place,** dim, with `✓` and its time, until the human's local midnight
  (from `plan.landed_today.all`). Then it goes. Below, #3010 landed at 14:02 and keeps its place
  under its goal.
- **Goals** in "for what" go by their own `started_at`: "see what runs" (November) before #2806
  (2026-12-04 01:26).

"For what", 110 cells at 200:

```
╭─ for what · by start ──────────────────────────────────────────────────────────────────────────────────────╮
│▌ everything                                                                                    22/102  22% │
│  ▾ ◆ see what runs, waits, and why                                                              56/73  77% │
│      ▣ #2982 Making card: worker rollup · arena                       ●32 ◒1 ○2                 32/35  91% │
│      ✓ #3010 held stack is one card, one y                                                    landed 14:02 │
│      ▣ #2991 stacks first class in arena                              ◒◐○○○○○○○○○                0/11   0% │
│  ▸ ◆ send-backs cost less                                                              paused   66/67  99% │
│  ▸ ◆ nested goals                                                                                5/10  50% │
│  ▣ #2806 stacks are the unit of work                              ◒◒◒◒◒◒◒◒◒◐                     0/10   0% │
│  ▾ no goal                                                                                                 │
│      ◐ #3011 sized text leaks into other panes                                                             │
╰────────────────────────────────────────────────────────────────────────────────────────────────────────────╯
```

At 110, 50 cells:

```
╭─ for what · by start ──────────────────────────╮
│▌ everything                             22/102 │
│  ▾ ◆ see what runs, waits, and why       56/73 │
│      ▣ #2982 Making card: worker rollup  32/35 │
│      ✓ #3010 held stack is one card      14:02 │
│      ▣ #2991 stacks first class in arena  0/11 │
│  ▸ ◆ send-backs cost less                66/67 │
│  ▸ ◆ nested goals                         5/10 │
│  ▣ #2806 stacks are the unit of work      0/10 │
│  ▾ no goal                                     │
│      ◐ #3011 sized text leaks into other…      │
╰────────────────────────────────────────────────╯
```

## 3. Counts

- **`everything`** is today's work, `landed/total`: the steps landed since local midnight over the
  open steps plus those, with `P%` (principle 12). It rises as work lands. `22/102 22%`.
- **`installed today`** is `plan.installed_today`: what finished installing since local midnight. It
  only goes up during the day. It replaces `installed`, which counted Made's capped 200.
- Each line of "where it is" counts rows as the list under it will show them, under the repo and
  goal picks: a stack is 1. The counts of a goal in "for what" stay `landed/total` of its tickets.

"Where it is" and "needs you", 43 cells each at 200:

```
╭─ where it is ───────────────────────────╮╭─ needs you ───────────────────────── 1 ─╮
│  up next                             35 ││ ? #3011 sized text: clear on resize…    │
│▌ building                             3 ││   arena · its Claude asks            4m │
│  reviewing                            0 ││   1 resize  2 every redraw  ⏎ answer    │
│  reviewed                             0 ││                                         │
│  verifying                            2 ││                                         │
│  installing                           0 ││                                         │
│  installed today                     19 ││                                         │
│                                         ││                                         │
│                                         ││                                         │
│                                         ││                                         │
╰─────────────────────────────────────────╯╰─────────────────────────────────────────╯
```

At 110, 28 cells each:

```
╭─ where it is ────────────╮╭─ needs you ────────── 1 ─╮
│  up next              35 ││ ? #3011 sized text…      │
│▌ building              3 ││   its Claude asks     4m │
│  reviewing             0 ││   1 2  ⏎ answer          │
│  reviewed              0 ││                          │
│  verifying             2 ││                          │
│  installing            0 ││                          │
│  installed today      19 ││                          │
│                          ││                          │
│                          ││                          │
│                          ││                          │
╰──────────────────────────╯╰──────────────────────────╯
```

## 4. The rollup card

The narrow pane. For a stack it is one row per step, in stack order, with its stage word, then the
ride's workers as [Making's card](making-rollup.md) draws them for one ticket: rebase, the review of
the whole stack, gate, land (together, N steps) and install.

- The step that is working shows its worker under it, indented: the builder's spinner, its last
  tool line and its time, and its last words, as making-rollup.md draws the builder.
- A ride that ended is one dim line, `✗ ride 2  review: 1 must change`, as making-rollup.md folds
  earlier runs. The ride's rows after it are `○` until the next ride starts.
- Its head is `N reviewed · N building · N landed`, and its foot `waits`, in #2630's words.
- A lone ticket's rollup is #2895's, unchanged except that its review row stays one row: its
  comments are the review pane's.
- `⏎` goes to the Claude of the step that is working, when it has a pane; `space` opens the ticket's
  card (the stack's, on the stack row). A click on a step row picks that step in the list.

54 cells at 200:

```
╭─ ▣ #2806 stacks are the unit of work ─────── 0/10 ─╮
│ 9 reviewed · 1 building · 0 landed                 │
│                                                    │
│ steps                                              │
│ ◒  1 #2811 stacks land together           reviewed │
│ ◒  2 #2813 stack steps reviewed at submit reviewed │
│ ◒  3 #2812 red stack names its step       reviewed │
│ ◒  4 #2814 stacks-in-flight limit         reviewed │
│ ◒  5 #2815 one try sheet per stack        reviewed │
│ ◒  6 #2816 stack rules: lands together    reviewed │
│ ◒  7 #2827 a stack is one row in next     reviewed │
│ ◒  8 #2963 Fix stack #2806: the review…   reviewed │
│ ◒  9 #2987 Fix stack #2806: the review…   reviewed │
│ ◐ 10 #2988 stack-fix: #2813/#2815…        building │
│      ⠹ builder  Edit try_page_test.exs         12m │
│                 "an install running for both…      │
│                                                    │
│ the ride                                           │
│ ✗ ride 2   review: 1 must change                2m │
│ ○ rebase                                           │
│ ○ review   the whole stack                         │
│ ○ gate                                             │
│ ○ land     together, 10 steps                      │
│ ○ install                                          │
│                                                    │
│ waits    #2988, its Claude · babylon:4             │
│                                                    │
│                                                    │
│                                                    │
│                                                    │
│                                                    │
│                                                    │
│                                                    │
│                                                    │
│                                                    │
│                                                    │
│                                                    │
╰────────────────────────────────────────────────────╯
```

44 cells at 110, as tall as it holds, over the review:

```
╭─ ▣ #2806 stacks are the unit… ──── 0/10 ─╮
│ 9 reviewed · 1 building · 0 landed       │
│                                          │
│ steps                                    │
│ ◒  1 #2811 stacks land together reviewed │
│ ◒  2 #2813 stack steps…         reviewed │
│ ◒  3 #2812 red stack names…     reviewed │
│ ◒  4 #2814 stacks-in-flight…    reviewed │
│ ◒  5 #2815 one try sheet per…   reviewed │
│ ◒  6 #2816 stack rules: lands…  reviewed │
│ ◒  7 #2827 a stack is one row…  reviewed │
│ ◒  8 #2963 Fix stack #2806…     reviewed │
│ ◒  9 #2987 Fix stack #2806…     reviewed │
│ ◐ 10 #2988 stack-fix…           building │
│      ⠹ builder  Edit…                12m │
│                 "an install running…     │
│                                          │
│ the ride                                 │
│ ✗ ride 2   review: 1 must change      2m │
│ ○ rebase                                 │
│ ○ review   the whole stack               │
│ ○ gate                                   │
│ ○ land     together, 10 steps            │
│ ○ install                                │
│                                          │
│ waits    #2988, its Claude · babylon:4   │
│                                          │
╰──────────────────────────────────────────╯
```

## 5. The review pane

The wide pane, PR-style. It reads `tickets[].comments` (#2995), `runs` and a review stage's `steps`
(#2894).

- **Verdicts:** one line per run, `✓`/`✗`, the verdict in words, the count of what it asked
  (`1 must change, 3 notes`), and when. The latest run is open beneath its line; earlier ones are one
  line.
- **Comments,** grouped by file (the path dim), each `:line`, its kind, `open` or `closed`, and its
  author. Open is bright, a must-change one in the warning colour; closed is dim. The words wrap to
  3 lines and end in `…`; `space` on the pane opens the comment whole. Under it, dim, `↳` its answer
  (the commit, or the reply's words) and the ruling. A comment with no file sits under `no file`.
- **The reviewer's steps:** the last run's tool lines (`reading try_page_test.exs`), dim, last.
- **For a stack:** the whole-stack review first (its top step reads it), then each step's own
  review at submit, in stack order, each grouped by file. A step with no comments is one line.
- Its frame says `4 open · 9 closed`. It scrolls with `PgUp`/`PgDn` and the wheel, and its fixed
  size never changes with what it holds (principle 10); `↓ N more` says what is past the edge.

62 cells at 200:

```
╭─ review · ▣ #2806 ───────────────────── 4 open · 9 closed ─╮
│ whole stack · read at the top, #2988                       │
│ ✗ ride 2  changes asked · 1 must change, 3 notes        2m │
│   test/babylon/try_page_test.exs                           │
│   :196  must change · open · reviewer                      │
│         The ticket asks for this test "with an install     │
│         running". This test finishes both steps with       │
│         "nothing to install", so the notice goes out…      │
│   lib/babylon/pipeline.ex                                  │
│   :1848 note · open · reviewer                             │
│         Checked against comments 3419/3422/3438. kept_step │
│         stores early_review only when this submit's own…   │
│   :1870 note · open · reviewer                             │
│         Checked against comments 3427/3440 and 3428/3441:  │
│         who announces, one notice for several steps,…      │
│   test/babylon/stack_test.exs                              │
│   :57   note · open · reviewer                             │
│         The reworded or removed assertions in stack_test,  │
│         placement_test and settings_test are settled by…   │
│ ✓ ride 1  approve · 0 open                              4h │
│                                                            │
│ step 2 · #2813 stack steps reviewed at submit              │
│ ✗ run 1   changes asked · 1 must change, 2 notes       13h │
│ ✓ run 2   approve                                      12h │
│   lib/babylon/pipeline/review.ex                           │
│   :1818 must change · closed · reviewer                    │
│         kept_step calls Record.put(ticket, "review", …)    │
│         with the ticket as it is before the submit, so…    │
│         ↳ change 3f1c2aa · ruling: filed under the new run │
│   test/babylon/pipeline/stack_test.exs                     │
│   :328  note · closed · reviewer                           │
│         The check asks that a refused step is not queued   │
│         and carries its comments. This test calls…         │
│         ↳ reply: covered through submit_ticket, 7a01be2    │
│                                                            │
│ the reviewer's steps · ride 2                              │
│   reading try_page_test.exs                                │
╰───────────────────────────────────────────────── ↓ 9 more ─╯
```

At 110 it is under the rollup and scrolls:

```
╭─ review · ▣ #2806 ────────────── 4 open ─╮
│ whole stack · read at the top, #2988     │
│ ✗ ride 2  changes asked · 1 must…     2m │
│   test/babylon/try_page_test.exs         │
│   :196  must change · open · reviewer    │
╰────────────────────────────── ↓ 41 more ─╯
```

## 6. One home per fact

Each fact is drawn in one place. The top bar keeps a few short pointers across the tabs (`▲ N`,
`✓ N today`, the release gauge): each is a click and a key to its home, never a second list.

| Fact | Where it shows today | Its one home |
|---|---|---|
| What blocks work in flight (a builder's ask, a held landing, a try that holds a landing, a restart) | top bar `▲ N`; the strip's foot `▲ N`; the swarm head; the drawer's "your move" feed; the needs line over the tabs (#2899 removes it); Making's `needs you` line (#2899) | Making's **needs you** box. `▲ N` in the top bar and the strip's foot point there |
| What waits on him to plan (an ask, look or interview on an epic, a backlog or `plan` ticket) | the same needs-you places as above | Want's **plans with you**; Want's tab label carries its count |
| The orchestrator's moves | Lately; the drawer's pulse (`win_top.zig`) | the drawer's **pulse** |
| A ticket's own events (passed review, sent back, told) | Lately | its card, as **history** |
| Landings, and the checks he passed | Lately; `✓ N today`; Made's `landed · today` | **Made** (its `landed` and `verdicts` boxes); `✓ N today` points there |
| What landed and waits for his try | the needs line; Made's head `N to try`; Made's `not tried yet` and `not tried, by goal`; the drawer feed's `to try N` | Made's **not tried yet**. A try that holds a landing is also a blocker, and shows in Making's needs you |
| Work in flight, and how much | top bar `N in flight`; Making's head `auto started · N in flight`; the `N working` ticker (#2899 removes it); Making's head `running 1 gate · 1 review · 5 Claudes` | Making's **where it is** |
| Goal progress | Making's head strip; "for what"; the card's `goal` line | **for what**. The card's line is a goal ref |
| Auto, its slots and each repo's | top bar chip; Making's head `auto started`, `repo w/cap` | the **top bar** chip |
| CPU, heat, and builds waiting on CPU | top bar machine chip; Making's head `CPU: …`; Machine's head | **Machine's** head; the top bar chip points there |
| The gate's slot and stage | Making's head `gate #N stage age`; the rollup's gate row | the **rollup** |
| The release (`R1 454/521`) | the needs line (#2899 moves it to the top bar); Made's head | Made's **head**; the top bar gauge points there |
| A ticket's stage | Making's rows; the card; the rollup | the **rollup**. A row keeps one word for it |
| Review comments | the card's `comments` line; the lanes' detail band (`❝ 2 open`) | Making's **review** pane. Elsewhere a count, `❝ N open`, as a ref to it |

Lately goes (ask 301, question 1). `babylon history` keeps every event.

**Duplicates for #3008 (step `try`) to take out by name:** the drawer's "your move" feed
(`feed.zig`), which repeats Making's needs you and Made's to-try; the swarm head's `▲ N needs you`
(`draw_swarm.zig`); Made's head `N to try`, which repeats `not tried yet`; the top bar's
`N in flight`. #3008 took out all but the feed; the feed goes with #3409.

## 7. Planning lives in Want

Planning is every ask, look or interview whose ticket is an epic, in the backlog, or labelled `plan`
(#2993's predicate). None of it shows or counts in Making or in the top bar's `▲ N`.

- **`plans with you`** is a window across the top of Want, above its panels, as tall as what it
  holds (principle 14): one row per item, its mark (`?` a decision or interview, `◇` a look), the
  ticket, what is asked, its age, and its keys on the row: `⏎` answers (opens the interview card,
  or the look's doc), `R` takes every recommended answer and sends, `y`/`n` answer a look, `space`
  opens the card. Empty, it is one dim line, `nothing to plan with you`.
- It is first in Want's panel order: `h`/`l` reach it as they reach the others, and arena opens Want
  with it picked when it has items. A click picks a row; a click on a key acts.
- **Want's tab label carries its count,** `Want 2`, amber when it is not zero. The label has a fixed
  width (principle 10).
- The card on the right shows the picked item: an interview's questions one line each, with the
  recommended answer under each (`★`).

### At 200 × 55

```
 ◆ babylon   ◆ all ▾                                                     ↑ 12 unpushed   ◐ auto 2/4 · tools 2/12   ▲ 1   14 in flight   ✓ 22 today  R1 454/521   ◇ 1 decided   ◆ orch 12s · o opens   ≡ 
────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────
 ╭─ Want 2 ─ Making ─ Made ─ Machine ─────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────╮ 
 │  all ·  arena ·  babylon ·  ficciones ·  menard                                                                                                                                         [ ] repo   │ 
 │╭─ plans with you ───────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────── 2 ─╮│ 
 ││▌? #2991 stacks first class in arena · interview, 7 questions · epic                                                                        4m   ⏎ answer   R take every recommended   space card ││ 
 ││ ◇ #3014 Plan #3013: Landing works like a pull request · look at docs/landing-pr.md · plan                                             12m   ⏎ open the doc   y looks good   n words   space card ││ 
 │╰──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────╯│ 
 │╭─ ideas ────────────────────────────╮╭─ will start ───────────────────────╮╭─ parked ───────────────────────────╮╭─ backlog ─────────────────────────────╮╭─ waits on ────────────────────────────╮│ 
 ││  idea                            3 ││  next, in order                 35 ││  parked                          3 ││▌ everything                        23 ││  next, waiting                     18 ││ 
 ││  planning                        1 ││  todo, not next                  0 ││                                    ││  babylon loose ends                12 ││  todo, waiting                     14 ││ 
 ││  draft                           0 ││                                    ││                                    ││  arena loose ends                   3 ││                                       ││ 
 ││                                    ││                                    ││                                    ││  no goal                            8 ││                                       ││ 
 ││                                    ││                                    ││                                    ││                                       ││                                       ││ 
 │╰────────────────────────────────────╯╰────────────────────────────────────╯╰────────────────────────────────────╯╰───────────────────────────────────────╯╰───────────────────────────────────────╯│ 
 │╭─ backlog · everything · 23 ───────────────────────────────────────────────────────────────────────────────────────╮╭─ ? #2991 interview ─────────────────────────────────────────────────────────╮│ 
 ││   ○ #2941 menard: edit refuses a file it has not parsed                                menard  babylon loose ends ││ stacks first class in arena                                                 ││ 
 ││   ○ #2950 gate log names the slot it waited for                                       babylon  babylon loose ends ││ interview · 7 questions · 0 answered · asked 4m ago                         ││ 
 ││   ○ #2957 the drawer remembers its width per project                                    arena  arena loose ends   ││                                                                             ││ 
 ││   ○ #2966 retro notes link the ticket they came from                                  babylon  babylon loose ends ││ 1 The Lately tab lists every event. Remove it?                              ││ 
 ││                                                                                                                   ││   ★ Remove Lately; its facts move to Made, the drawer and the card          ││ 
 ││                                                                                                                   ││ 2 arena has no docs/what-it-is.md, but it has docs/what-arena-is.md.…       ││ 
 ││                                                                                                                   ││   ★ Rewrite docs/what-arena-is.md under the five headings                   ││ 
 ││                                                                                                                   ││ 3 Making's 'where it is' lines: where does a stack sit?                     ││ 
 ││                                                                                                                   ││   ★ One row, on the line of its least-advanced step                         ││ 
 ││                                                                                                                   ││   ↓ 4 questions more                                                        ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││ ⏎ answer, one at a time   R take every recommended                          ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 │╰───────────────────────────────────────────────────────────────────────────────────────────────────────────────────╯╰─────────────────────────────────────────────────────────────────────────────╯│ 
 ╰ ⌃space menu   j k pick   h l panel   ⏎ answer   R take every recommended   space card   [ ] repo   # refs ──────────────────────────────────────────────────────────────────────────────── ? keys ─╯ 
```

### At 110 × 51

```
 ◆ babylon   ◆ all ▾                                        ↑ 12 unpushed   ◐ auto 2/4   ▲ 1   ✓ 22 today   ≡ 
──────────────────────────────────────────────────────────────────────────────────────────────────────────────
 ╭─ Want 2 ─ Making ─ Made ─ Machine ───────────────────────────────────────────────────────────────────────╮ 
 │  all ·  arena ·  babylon ·  ficciones ·  menard                                               [ ] repo   │ 
 │╭─ plans with you ─────────────────────────────────────────────────────────────────────────────────── 2 ─╮│ 
 ││▌? #2991 stacks first class in arena · interview, 7                          4m   ⏎ answer   R take all ││ 
 ││ ◇ #3014 Plan #3013: Landing works like a pull request · look                      12m   ⏎ doc   y good ││ 
 │╰────────────────────────────────────────────────────────────────────────────────────────────────────────╯│ 
 │╭─ ideas ───────────────╮╭─ will start ──────────╮╭─ parked ──────────────╮╭─ backlog ───────────────────╮│ 
 ││  idea               3 ││  next, in order    35 ││  parked             3 ││▌ everything              23 ││ 
 ││  planning           1 ││  todo, not next     0 ││                       ││  babylon loose ends      12 ││ 
 ││  draft              0 ││                       ││                       ││  arena loose ends         3 ││ 
 ││                       ││                       ││                       ││  no goal                  8 ││ 
 │╰───────────────────────╯╰───────────────────────╯╰───────────────────────╯╰─────────────────────────────╯│ 
 │╭─ waits on ─────────────────────────────────────────────────────────────────────────────────────────────╮│ 
 ││  next, waiting                                                                                      18 ││ 
 ││  todo, waiting                                                                                      14 ││ 
 │╰────────────────────────────────────────────────────────────────────────────────────────────────────────╯│ 
 │╭─ backlog · everything · 23 ────────────────────────────────╮╭─ ? #2991 interview ──────────────────────╮│ 
 ││   ○ #2941 menard: edit…         menard  babylon loose ends ││ stacks first class in arena              ││ 
 ││   ○ #2950 gate log names…      babylon  babylon loose ends ││ interview · 7 questions · 0 answered…    ││ 
 ││   ○ #2957 the drawer…            arena  arena loose ends   ││                                          ││ 
 ││   ○ #2966 retro notes link…    babylon  babylon loose ends ││ 1 The Lately tab lists every event.…     ││ 
 ││                                                            ││   ★ Remove Lately; its facts move to…    ││ 
 ││                                                            ││ 2 arena has no docs/what-it-is.md, but…  ││ 
 ││                                                            ││   ★ Rewrite docs/what-arena-is.md…       ││ 
 ││                                                            ││ 3 Making's 'where it is' lines: where…   ││ 
 ││                                                            ││   ★ One row, on the line of its…         ││ 
 ││                                                            ││   ↓ 4 questions more                     ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││ ⏎ answer, one at a time   R take every…  ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 │╰────────────────────────────────────────────────────────────╯╰──────────────────────────────────────────╯│ 
 ╰ ⌃space menu  j k  h l  ⏎ answer  R take all  space card ──────────────────────────────────────── ? keys ─╯ 
```

## 8. The interview card

It opens over the screen (a modal, principle 4) from `⏎` on an interview. It shows one question at
a time, whole.

- **Its frame** names the ticket and says `question 2 of 7`. Under it, a pip per question:
  `✓` answered, `◉` this one, `○` to go.
- **The question** wraps and is never cut. So does each option, under its number, with a hanging
  indent.
- **The recommended option** is marked `★` and picked until he picks another. The picked option has
  the amber `▌`, and the question's risks show dim under it. babylon keeps risks per question, not
  per option, so they are the risks of the recommendation; `question_list` does not send them yet
  (see "What babylon has to send").
- **Keys,** each also a button on the card (principle 15): `h`/`l` and `tab` the question before and
  after, `1`–`9` pick, `⏎` goes to the next question and sends on the last, `R` takes every
  recommended answer and sends, `w` writes his own words in the words modal (principle 11), `esc`
  closes and keeps what he picked.
- It is its own modal: the card modal's `R`/`E`/`V` (reopen an answered ask) do not reach it.
- The card is as tall as its question; one too tall for the screen scrolls inside its fixed frame.

### At 200 × 55

```
 ◆ babylon   ◆ all ▾                                                     ↑ 12 unpushed   ◐ auto 2/4 · tools 2/12   ▲ 1   14 in flight   ✓ 22 today  R1 454/521   ◇ 1 decided   ◆ orch 12s · o opens   ≡ 
────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────
 ╭─ Want 2 ─ Making ─ Made ─ Machine ─────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────╮ 
 │  all ·  arena ·  babylon ·  ficciones ·  menard                                                                                                                                         [ ] repo   │ 
 │╭─ plans with you ───────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────── 2 ─╮│ 
 ││▌? #2991 stacks first class in arena · interview, 7 questions · epic                                                                        4m   ⏎ answer   R take every recommended   space card ││ 
 ││ ◇ #3014 Plan #3013: Landing works like a ╭─ interview · ? #2991 stacks first class in arena ──────────────────────────────────────── question 2 of 7 ─╮doc   y looks good   n words   space card ││ 
 │╰──────────────────────────────────────────│                                                                                                            │──────────────────────────────────────────╯│ 
 │╭─ ideas ────────────────────────────╮╭─ wi│  ✓ ◉ ○ ○ ○ ○ ○   1 answered · 6 to go                                                                      │─╮╭─ waits on ────────────────────────────╮│ 
 ││  idea                            3 ││  ne│                                                                                                            │ ││  next, waiting                     18 ││ 
 ││  planning                        1 ││  to│  arena has no docs/what-it-is.md, but it has docs/what-arena-is.md (from 2026-11-26, partly superseded     │ ││  todo, waiting                     14 ││ 
 ││  draft                           0 ││    │  by meta-first.md). The plan's first step writes the 'what it is' page with you. Which way?                │ ││                                       ││ 
 ││                                    ││    │                                                                                                            │ ││                                       ││ 
 ││                                    ││    │▌ 1 ★ Rewrite docs/what-arena-is.md under the five headings (what it is, who it's for, what good looks      │ ││                                       ││ 
 │╰────────────────────────────────────╯╰────│       like, out of scope, how a change is checked), folding in what meta-first.md superseded and the tab   │─╯╰───────────────────────────────────────╯│ 
 │╭─ backlog · everything · 23 ──────────────│       list from this design; you read it as a check                                                        │──────────────────────────────────────────╮│ 
 ││   ○ #2941 menard: edit refuses a file it │       risks: ficciones' what-it-is.md links what-arena-is.md, so the name stays; the rewrite costs one     │                                          ││ 
 ││   ○ #2950 gate log names the slot it wait│       read of yours. On no, the old page stays half superseded and the tab list lives only in the design   │ed · asked 4m ago                         ││ 
 ││   ○ #2957 the drawer remembers its width │       doc                                                                                                  │                                          ││ 
 ││   ○ #2966 retro notes link the ticket the│                                                                                                            │. Remove it?                              ││ 
 ││                                          │  2   Write a new docs/what-it-is.md, as the other repos have, and point what-arena-is.md at it             │to Made, the drawer and the card          ││ 
 ││                                          │                                                                                                            │ but it has docs/what-arena-is.md.…       ││ 
 ││                                          │  3   Leave the page as it is; the design doc carries the tab list                                          │under the five headings                   ││ 
 ││                                          │                                                                                                            │ere does a stack sit?                     ││ 
 ││                                          │  ★ recommended, and picked until you pick another                                                          │ast-advanced step                         ││ 
 ││                                          │                                                                                                            │                                          ││ 
 ││                                          │  [ h ‹ question 1 ]  [ l question 3 › ]  [ 1–3 pick ]  [ ⏎ next ]  [ R take every recommended and send ]   │                                          ││ 
 ││                                          │  [ w my own words ]  [ esc close, keeping what you picked ]                                                │very recommended                          ││ 
 ││                                          │                                                                                                            │                                          ││ 
 ││                                          ╰────────────────────────────────────────────────────────────────────────────────────────────────────────────╯                                          ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 ││                                                                                                                   ││                                                                             ││ 
 │╰───────────────────────────────────────────────────────────────────────────────────────────────────────────────────╯╰─────────────────────────────────────────────────────────────────────────────╯│ 
 ╰ ⌃space menu   j k pick   h l panel   ⏎ answer   R take every recommended   space card   [ ] repo   # refs ──────────────────────────────────────────────────────────────────────────────── ? keys ─╯ 
```

### At 110 × 51

```
 ◆ babylon   ◆ all ▾                                        ↑ 12 unpushed   ◐ auto 2/4   ▲ 1   ✓ 22 today   ≡ 
──────────────────────────────────────────────────────────────────────────────────────────────────────────────
 ╭─ Want 2 ─ Making ─ Made ─ Machine ───────────────────────────────────────────────────────────────────────╮ 
 │  all ·  arena ·  babylon ·  ficciones ·  menard                                               [ ] repo   │ 
 │╭─ plans with you ─────────────────────────────────────────────────────────────────────────────────── 2 ─╮│ 
 ││▌? #╭─ interview · ? #2991 stacks first class in arena ────────────────────────── question 2 of 7 ─╮all ││ 
 ││ ◇ #│                                                                                              │ood ││ 
 │╰────│  ✓ ◉ ○ ○ ○ ○ ○   1 answered · 6 to go                                                        │────╯│ 
 │╭─ id│                                                                                              │────╮│ 
 ││  id│  arena has no docs/what-it-is.md, but it has docs/what-arena-is.md (from 2026-11-26,         │ 23 ││ 
 ││  pl│  partly superseded by meta-first.md). The plan's first step writes the 'what it is' page     │ 12 ││ 
 ││  dr│  with you. Which way?                                                                        │  3 ││ 
 ││    │                                                                                              │  8 ││ 
 │╰────│▌ 1 ★ Rewrite docs/what-arena-is.md under the five headings (what it is, who it's for,        │────╯│ 
 │╭─ wa│       what good looks like, out of scope, how a change is checked), folding in what          │────╮│ 
 ││  ne│       meta-first.md superseded and the tab list from this design; you read it as a check     │ 18 ││ 
 ││  to│       risks: ficciones' what-it-is.md links what-arena-is.md, so the name stays; the         │ 14 ││ 
 │╰────│       rewrite costs one read of yours. On no, the old page stays half superseded and the     │────╯│ 
 │╭─ ba│       tab list lives only in the design doc                                                  │────╮│ 
 ││   ○│                                                                                              │    ││ 
 ││   ○│  2   Write a new docs/what-it-is.md, as the other repos have, and point what-arena-is.md     │    ││ 
 ││   ○│       at it                                                                                  │    ││ 
 ││   ○│                                                                                              │    ││ 
 ││    │  3   Leave the page as it is; the design doc carries the tab list                            │    ││ 
 ││    │                                                                                              │t…  ││ 
 ││    │  ★ recommended, and picked until you pick another                                            │    ││ 
 ││    │                                                                                              │…   ││ 
 ││    │  [ h ‹ 1 ]  [ l 3 › ]  [ 1–3 pick ]  [ ⏎ next ]  [ R take every recommended and send ]       │    ││ 
 ││    │  [ w my own words ]  [ esc close, keeping what you picked ]                                  │    ││ 
 ││    │                                                                                              │    ││ 
 ││    ╰──────────────────────────────────────────────────────────────────────────────────────────────╯y…  ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 ││                                                            ││                                          ││ 
 │╰────────────────────────────────────────────────────────────╯╰──────────────────────────────────────────╯│ 
 ╰ ⌃space menu  j k  h l  ⏎ answer  R take all  space card ──────────────────────────────────────── ? keys ─╯ 
```

## 9. What it folds in

- **#2895** stays the lone ticket's rollup; its review block (comments, readers, the reviewer's
  steps) moves to the review pane, #3004.
- **#2986** (goal rows) stays, and goes before #3001.
- **#2887 and #2889** read their comments from babylon's #2995, not from #2881.
- **#2993** stays, as the filter #3006 builds on.
- **#2899** lands first. #3001 moves its `needs you` line out of "where it is" into the needs-you
  box.

## What babylon has to send

- **`tickets[].comments`**: #2995.
- **`started_at`** on cards and goals, **`plan.landed_today.all`**, **`plan.installed_today`**: #2996.
- **A review stage's `steps`**: #2894.
- **Each question's `risks` in `question_list`**: #3027, which #3007 waits on.

## The steps

| Step | Builds |
|---|---|
| #3000 | parses the fields above; draws nothing |
| #3001 `order` | steady order, the counts, the needs-you box, the head row gone |
| #3002 | a stack is one row, with pips and its fold |
| #3003 | a stack's rollup |
| #3004 `review` | the review pane, three columns at 200, stacked below |
| #3005 | Lately goes; the card gets `history` |
| #3006 `planning` | `plans with you`, Want's count, Making and `▲ N` without planning |
| #3007 | the interview card |
| #3008 `try` | one vocabulary, the duplicates above, an e2e section, his checks |

## His answers (interview #306, 2026-12-04)

1. **The second queue box** is `needs you`: only what blocks work in flight (a builder's ask, a
   held landing, a try that holds one, a restart), each row with its key, shown without a pick.
2. **Where a stack sits** while its first steps build and the rest wait: on its least-advanced
   step that has started (so #2991 is `building`, not `up next`).
