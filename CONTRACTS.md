# Names arena shares with another repo

Each name below is typed in arena and in at least one other repo, and nothing but this list ties
the two together. `test/contracts.zsh` checks that arena's source still has every name on the
file this list says it is in. A name changed on one side and not the other breaks silently:
change the list, and the other repo, with it.

| name | written by | read by | in arena as | in arena's file |
| --- | --- | --- | --- | --- |
| pane option `@arena_claude` | arena's hook | arena, babylon (`panes.ex`) | `@arena_claude` | `hooks/claude-state.sh` |
| pane option `@arena_claude_title` | arena's hook | arena, babylon (`panes.ex`) | `@arena_claude_title` | `hooks/claude-state.sh` |
| pane option `@arena_claude_ctx` | ficciones (`statusline-box.sh`) | arena | `@arena_claude_ctx` | `src/tmux_sync.zig` |
| pane option `@arena_review` | babylon (`panes.ex`, `review_mark.ex`) | arena | `@arena_review` | `src/tmux_sync.zig` |
| pane option `@arena_insert` | arena | babylon (`panes.ex`) | `@arena_insert` | `src/app.zig` |
| file `$XDG_RUNTIME_DIR/arena/installed` | babylon (`pipeline.ex`) | arena | `"installed"` | `src/update.zig` |
| file `$XDG_RUNTIME_DIR/babylon/board.json` | babylon | arena | `babylon/board.json` | `src/main.zig` |
| files `refused-<id>` beside the board | arena (the command it runs for babylon) | arena | `refused-` | `src/app.zig` |
| directory `$XDG_RUNTIME_DIR/sessions` | arena's hook (`<id>.json`), ficciones (`<id>.meter`) | ficciones' shell, babylon | `/sessions` | `hooks/claude-state.sh` |
| a session's `.checkpoint` marker | babylon's hooks (`compact.sh`, `handoff-nudge.sh`) | arena's hook removes it | `.checkpoint` | `hooks/claude-state.sh` |
| palette file `~/.config/ficciones/theme/palette.sh` | ficciones | arena | `ficciones/theme/palette.sh` | `src/main.zig` |
| palette names `PALETTE_<NAME>` | ficciones | arena | `PALETTE_` | `src/theme.zig` |
| command `babylon goal order G --at K` | arena | babylon | `order` | `src/board.zig` |
| command `babylon goal put N --in G [--at K] [--fix]` | arena | babylon | `--fix` | `src/board.zig` |
| command `babylon goal move N --at K` | arena | babylon | `move` | `src/board.zig` |
| command `babylon goal try-first N on or off` | arena | babylon | `try-first` | `src/board.zig` |
| command `babylon goal stop G --after N or --off` | arena | babylon | `--after` | `src/board.zig` |
| command `babylon project flow NAME next or lanes` | arena | babylon | `flow` | `src/board.zig` |

The sessions directory is `$XDG_RUNTIME_DIR/sessions`, and `/tmp/sessions` when `XDG_RUNTIME_DIR` is unset, for every reader and writer.

Not here: `@babylon_named` is babylon's alone (arena does not read it), and the record's keys
and the `.meter` shape are in ficciones' session-state contract.
