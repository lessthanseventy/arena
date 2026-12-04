# Live glyphs: the design

The human, 2026-12-03: "we need some of the like spinners and sparklines and braille things in here.
a bit of the kitty statusline kinda thing. some fun". The epic is #2855 and this design is #2856.
The mocks are made by `zsh docs/live-glyphs/mock.zsh`. The browser draws braille from a fallback
font, so the dots look heavier and blockier in the PNGs than kitty draws them.

## Each glyph, and its one place

| Glyph | Where | Reads | Idle |
|---|---|---|---|
| Braille spinner `⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏` | A working window's mark in the strip, a moving ticket's stage pip, the auto chip, the gates chip | what each already reads | it stands still: no spinner, a dim `◦` |
| Load sparkline (braille, 2 samples a cell, 6 cells) | The statusline's CPU chip, beside `20/24` | `machine.load`, `machine.target` | dim, flat |
| Heat sparkline (3 cells) | The statusline, beside `99°` | `machine.temp` | dim |
| Gate bar (partial blocks, 8 cells) | The gating ticket's row in Making, before `4m of ~6m` | `gate_run.elapsed_s.stage` against `usual_s` (`progress.total` is mostly null) | no gate, no bar |
| Landings an hour (blocks `▁…█`, last 6 h) | Making's repo row, after each repo, and the `✓ 268` chip for all repos | **not on the board yet**: a babylon ticket | dim `▁` |
| Statusline | **A (his pick, 2026-12-04):** the top line becomes chips (`▐ … ▌` on the raised ground), no new row. **B** (not taken): a new row under the plan's key bar | — | every chip keeps its width |

The auto chip shows its slots as `▰▰▰▱▱▱`, each used slot in its repo's hue, then `3/6 tools 3/12`.

## Rules it keeps

- **No new timer.** The spinner steps on the existing 100 ms spin frame. Sparkline samples are
  taken when arena reads the board, one per 30 s bucket (a quiet board repeats its last value).
- **Calm when idle.** The spin frame runs only while something is moving. Zero is dim, and nothing
  turns that isn't working. Reduced motion holds the spinner on its first frame.
- **Nothing moves by itself (rule 10).** Each chip and sparkline has a fixed width, and an idle chip
  keeps its cells.
- **Colour (rule 14).** A gate past its usual time stays cyan with its words (`7m of ~6m`); red is
  only for failed. Amber stays the human's (`▲ 2`).

## Two things the build must fix on the way

1. A spin frame redraws only the strip's working marks (`draw.What.focused_border`). So today the
   plan's turning pips move only when something else redraws. The shared spinner records the cells
   it drew, and a spin frame rewrites just those cells: no whole-screen frame every 100 ms.
2. The spin frame runs only while a Claude in arena's own tmux works (`app.working()`). It must also
   run while the board shows a gate or a build moving, or the plan's spinners stand still while
   babylon works.

## The build stack (filed on his yes)

1. arena: the shared helpers in `parts.zig`: the braille spinner (with turn frames that rewrite
   its cells) and the braille and block sparklines, plus the sample ring filled on board reads. The
   spinner replaces `◐◓◑◒` in the strip and the pips.
2. arena: the statusline in the top line (A, his pick): the auto chip with repo-hued slots, gates,
   CPU and heat. Braille everywhere, the pips too: one spinner.
3. arena: the gate bar on Making's gating rows.
4. babylon: send landings an hour per repo for the last 6 h on the board.
5. arena: the landings sparklines on Making's repo row and the `✓` chip (waits on 4).
