#!/usr/bin/env zsh
# The live-glyphs design's mocks (#2856): each screen region is written as truecolour text in the
# machine palette's roles, turned into a page of cells as look.zsh does, and shot headless.
# usage: zsh docs/live-glyphs/mock.zsh   (writes the PNGs beside this script)
emulate -R zsh
set -eu
here=${0:A:h}
tmp=$(mktemp -d)
trap 'rm -rf $tmp' EXIT

W=160
ground=#0D0D0D panel=#141414 raised=#2A2A2A well=#000000
text=#C7C7C7 dim=#9A9A9A amber=#FFB000 ink=#0A0A0A
blue=#5F8FFF cyan=#33C7FF violet=#B98AFF moss=#62A562 red=#FF7575
c_arena=#B4A5D6 c_babylon=#3DE8A0 c_ficciones=#33C7FF c_menard=#62A562

line= plain=
rgb() { print -n "$((16#${1:1:2}));$((16#${1:3:2}));$((16#${1:5:2}))" }
# seg FG BG TEXT [bold]
seg() {
  local b=22
  [[ ${4:-} == bold ]] && b=1
  line+=$'\e['"$b;38;2;$(rgb $1);48;2;$(rgb $2)m$3"
  plain+=$3
}
pad() { local n=$(($2 - ${#plain})); ((n > 0)) && seg $1 $1 "${(l:$n:: :)${:-}}" || true }
emit() { print -r -- "$line"$'\e[0m'; line= plain= }
blank() { seg $1 $1 "${(l:$W:: :)${:-}}"; emit }
caption() { seg $dim $well "  $1"; pad $well $W; emit }

spin=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
# a spinner's frame at tick T, offset by nothing: one shared phase for every spinner
sp() { print -n ${spin[$(($1 % 10 + 1))]} }

# braille sparkline: two samples a cell, four dots tall, values scaled to MAX
spark() {
  local max=$1; shift
  local out= l r bits h
  while (($#)); do
    l=$1 r=${2:-0}; shift; (($#)) && shift
    bits=0
    h=$(((l * 4 + max / 2) / max)); ((h > 4)) && h=4
    ((h >= 1)) && ((bits |= 0x40)); ((h >= 2)) && ((bits |= 0x04)); ((h >= 3)) && ((bits |= 0x02)); ((h >= 4)) && ((bits |= 0x01))
    h=$(((r * 4 + max / 2) / max)); ((h > 4)) && h=4
    ((h >= 1)) && ((bits |= 0x80)); ((h >= 2)) && ((bits |= 0x20)); ((h >= 3)) && ((bits |= 0x10)); ((h >= 4)) && ((bits |= 0x08))
    out+=${(#)$((0x2800 + bits))}
  done
  print -n $out
}
# block sparkline: one sample a cell, ▁ to █ scaled to MAX
blocks() {
  local max=$1; shift
  local g=(▁ ▂ ▃ ▄ ▅ ▆ ▇ █) out= v i
  for v in $@; do
    i=$(((v * 7 + max / 2) / max + 1)); ((i > 8)) && i=8
    out+=${g[$i]}
  done
  print -n $out
}
# partial-block bar WIDTH cells, DONE of TOTAL
bar() {
  local w=$1 done=$2 total=$3
  local p=(' ' ▏ ▎ ▍ ▌ ▋ ▊ ▉ █) e=$((done * w * 8 / total)) out= i k
  for ((i = 0; i < w; i++)); do
    k=$((e - i * 8)); ((k < 0)) && k=0; ((k > 8)) && k=8
    out+=${p[$((k + 1))]}
  done
  print -n "$out"
}

# --- the top line today ---
today() {
  seg $text $ground " ◆ " ; seg $text $ground "babylon   " bold; seg $dim $ground "◆ all ▾"
  seg $dim $ground "                                       ↑ 312 unpushed   "
  seg $violet $ground "◐ auto 3/6 · tools 3/12   "
  seg $moss $ground "✓ 268 today   "; seg $amber $ground "▲ 2   "; seg $dim $ground "◇ 3 decided   ◆ orch restarting   ≡"
  pad $ground $W; emit
}

# a statusline chip: powerline caps on the line's ground, the chip on the raised ground
chip() { seg $raised $ground "▐"; seg $1 $raised " $2 "; seg $raised $ground "▌" }
cpu_busy=(14 16 18 21 23 24 26 25 22 20 21 23 24 22 20 20)
cpu_idle=(6 5 4 4 3 3 3 2 2 2 2 2 2 2 2 2)
heat_busy=(82 86 90 94 97 99 99 98)
heat_idle=(70 66 62 58 55 52 50 49)
land_busy=(4 7 12 9 15 18)
land_idle=(3 0 1 0 0 0)

# --- option A: the top line is the statusline ---
headLine() {
  local t=$1 how=$2
  line= plain=
  seg $text $ground " ◆ "; seg $text $ground "babylon  " bold; seg $dim $ground "◆ all ▾  "
  seg $dim $ground "↑ 312 unpushed  "; seg $amber $ground "▲ 2  "; seg $dim $ground "◇ 3 decided  ◆ orch restarting"
  local ll=$line lp=$plain
  line= plain=
  if [[ $how == busy ]]; then
    seg $raised $ground "▐"; seg $violet $raised " $(sp $t) auto "
    seg $c_arena $raised "▰"; seg $c_babylon $raised "▰▰"; seg $dim $raised "▱▱▱"
    seg $violet $raised " 3/6 · tools 3/12 "; seg $raised $ground "▌"
    seg $ground $ground " "; chip $cyan "$(sp $t) 2 gates"
    seg $ground $ground " "; chip $blue "CPU $(spark 24 $cpu_busy[5,16]) 20/24"
    seg $ground $ground " "; chip $text "$(spark 100 $heat_busy[3,8]) 99°"
    seg $ground $ground " "; chip $moss "✓ 268 $(blocks 18 $land_busy)"
  else
    seg $raised $ground "▐"; seg $dim $raised " ◦ auto ▱▱▱▱▱▱ 0/6 · tools 0/12 "; seg $raised $ground "▌"
    seg $ground $ground " "; chip $dim "◦ 0 gates"
    seg $ground $ground " "; chip $dim "CPU $(spark 24 $cpu_idle[5,16])  2/24"
    seg $ground $ground " "; chip $dim "$(spark 100 $heat_idle[3,8]) 49°"
    seg $ground $ground " "; chip $moss "✓ 268 $(blocks 18 $land_idle)"
  fi
  seg $dim $ground " ≡"
  local rl=$line rp=$plain
  line=$ll plain=$lp
  pad $ground $((W - ${#rp}))
  line+=$rl plain+=$rp
  emit
}
rule() { seg $dim $ground "${(l:$W::─:)${:-}}"; emit }
strip() { # T busy|idle
  local t=$1
  if [[ $2 == busy ]]; then
    seg $amber $ground "  2 need you · "; seg $amber $ground "▌ ▲ "; seg $text $ground "◆ orch #2859   asks: Swimlanes: how should lanes work?…   "; seg $amber $ground "y "; seg $text $ground "take every recommended  "; seg $dim $ground "1m  · +1"; pad $ground $W; emit
    seg $blue $ground "  25 working · "; seg $blue $ground "$(sp $t) "; seg $text $ground "Want as W-A panels "; seg $dim $ground "◷ waiting on…   50m · "
    seg $blue $ground "$(sp $t) "; seg $text $ground "fun glyphs: design and mocks "; seg $blue $ground "being made "; seg $dim $ground "  7m · "
    seg $cyan $ground "$(sp $t) "; seg $text $ground "red check… "; seg $cyan $ground "check 4m of ~6m "; seg $dim $ground "  17m · +22"
    pad $ground $W; emit
  else
    seg $dim $ground "  0 need you"; pad $ground $W; emit
    seg $dim $ground "  0 working"; pad $ground $W; emit
  fi
}

# --- option B: a statusline foot under the plan's key bar; the top line as today ---
foot() { # T
  local t=$1
  seg $dim $panel " ╰ "; seg $amber $panel "⌃space"; seg $text $panel " menu   "; seg $amber $panel "⏎"; seg $text $panel " open "
  seg $dim $panel "${(l:$((W - 26))::─:)${:-}}╯"; pad $panel $W; emit
  line= plain=
  seg $ink $violet " $(sp $t) auto 3/6 · tools 3/12 "; seg $violet $c_arena "▌"
  seg $ink $c_arena " arena 1/2 "; seg $c_arena $c_babylon "▌"
  seg $ink $c_babylon " babylon 2/5 "; seg $c_babylon $raised "▌"
  seg $cyan $raised " $(sp $t) gate $(bar 5 4 6) 2 trains "; seg $raised $ground "▌"
  local ll=$line lp=$plain; line= plain=
  seg $raised $ground "▐"; seg $blue $raised " CPU $(spark 24 $cpu_busy) 20/24 "
  seg $text $raised " $(spark 100 $heat_busy) 99° "; seg $moss $raised " ✓ 268 $(blocks 18 $land_busy) "
  seg $text $raised "  18:52 "
  local rl=$line rp=$plain
  line=$ll plain=$lp; pad $ground $((W - ${#rp})); line+=$rl plain+=$rp; emit
}

# --- Making: braille pips, the gate bar, landings per repo ---
making() { # T
  local t=$1
  seg $dim $panel " │ "; seg $text $panel "CPU: 20/24 · 1 gate · arena 1/2 · babylon 2/5"; pad $panel $((W - 36)); seg $dim $panel "auto started 3 of 6 · 7 in flight │"; emit
  seg $dim $panel " │  "; seg $text $panel "all · "
  seg $c_arena $panel " arena "; seg $moss $panel "$(blocks 6 1 0 2 3 1 2)"; seg $dim $panel "  9 · "
  seg $c_babylon $panel " babylon "; seg $moss $panel "$(blocks 6 3 4 6 5 6 4)"; seg $text $panel " 28 · "
  seg $c_ficciones $panel " ficciones "; seg $moss $panel "$(blocks 6 0 0 1 0 0 0)"; seg $dim $panel "  1 · "
  seg $c_menard $panel " menard "; seg $dim $panel "$(blocks 6 0 0 0 0 0 0)"; seg $dim $panel "  0"
  seg $dim $panel "     landed a ticket an hour, last 6h"; pad $panel $((W - 12)); seg $dim $panel "[ ] repo  │"; emit
  seg $dim $panel " │ ╭─ "; seg $text $panel "stacks first-class · 4" bold; seg $dim $panel " ${(l:$((W - 34))::─:)${:-}}╮ │"; emit
  row() { # pips…  ticket title repo status-color status after
    seg $dim $panel " │ │ "
    seg ${(P)${:-c_$4}} $panel "◆ "; seg ${(P)${:-c_$4}} $panel "#$2 "; seg $text $panel "${(r:30:: :)3}"; seg ${(P)${:-c_$4}} $panel "${(r:11:: :)4}"

    eval "$1"
    seg $5 $panel " $6"; pad $panel $((W - 10)); seg $dim $panel "$7"; pad $panel $((W - 4)); seg $dim $panel "│ │"; emit
  }
  row "seg '$moss' '$panel' '●●'; seg '$blue' '$panel' '$(sp $t)' bold; seg '$dim' '$panel' '○'" 2843 "swimlanes view" arena $blue "being made" "4m"
  row "seg '$moss' '$panel' '●'; seg '$cyan' '$panel' '$(sp $t)' bold; seg '$dim' '$panel' '○○'" 2849 "reopen an answered ask" babylon $cyan "reviewing" "1m"
  row "seg '$moss' '$panel' '●●'; seg '$cyan' '$panel' '$(sp $t)' bold; seg '$dim' '$panel' '○'" 2801 "gate wait words" babylon $cyan "check ▕$(bar 8 4 6)▏ 4m of ~6m · with #2803" "12m"
  row "seg '$moss' '$panel' '●●'; seg '$cyan' '$panel' '$(sp $t)' bold; seg '$dim' '$panel' '○'" 2803 "fold the plan's rows" babylon $cyan "check ▕$(bar 8 6 6)▏ 7m of ~6m · over" "15m"
  row "seg '$moss' '$panel' '●'; seg '$dim' '$panel' '◌○○'" 2840 "tickets page" babylon $dim "queued · waits on #2818" "now"
  seg $dim $panel " │ ╰${(l:$((W - 9))::─:)${:-}}╯ │"; emit
}

shoot() { # NAME ROWS FILE.ansi
  local name=$1 rows=$2 src=$3
  {
    print '<!doctype html><meta charset="utf-8"><style>html,body{margin:0;background:#000}'
    print 'pre{margin:22px;font:11pt/19px "ComicShannsMono Nerd Font","Comic Shanns Mono",monospace;color:#ddd;white-space:pre}'
    print 'b{display:inline-block;width:1ch;height:19px;vertical-align:top;font-weight:inherit}</style>'
    nix shell nixpkgs#aha -c aha --no-header --black <$src |
      sed -E 's/(<[^>]*>)|(&[a-z#0-9]+;|[^<&])/\1<b>\2<\/b>/g; s/<b><\/b>//g' | { print -n '<pre>'; cat; print '</pre>' }
  } >$tmp/$name.html
  agent-browser --session arena-glyphs-$$ set viewport $((W * 9 + 60)) $((rows * 19 + 50)) >/dev/null
  agent-browser --session arena-glyphs-$$ open file://$tmp/$name.html >/dev/null
  agent-browser --session arena-glyphs-$$ screenshot $here/$name.png >/dev/null
  print $here/$name.png
}

{
  caption "today"
  today; rule
  blank $ground
  caption "A · the top line is the statusline: busy (spinners turn at the one 100 ms spin frame)"
  headLine 2 busy; rule; strip 2 busy
  blank $ground
  caption "A · idle: nothing turns, zero is dim, every chip keeps its width"
  headLine 0 idle; rule; strip 0 idle
} >$tmp/a.ansi
shoot statusline 15 $tmp/a.ansi

{
  caption "B · a statusline foot under the plan's key bar (one more row; the top line stays as today)"
  foot 3
} >$tmp/b.ansi
shoot foot 3 $tmp/b.ansi

{
  caption "Making: braille stage pips, the gate's bar of its usual time, landings an hour per repo"
  making 4
} >$tmp/m.ansi
shoot making 11 $tmp/m.ansi

{
  for t in 0 1 2 3 4; do
    caption "tick $t (+$((t * 100)) ms)"
    strip $t busy | sed -n 2p
  done
  caption "reduced motion, or the session quiet: the spinner stands still on its first frame"
  strip 0 busy | sed -n 2p
} >$tmp/s.ansi
shoot spin 12 $tmp/s.ansi
agent-browser --session arena-glyphs-$$ close >/dev/null
