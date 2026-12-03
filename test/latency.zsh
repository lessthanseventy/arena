#!/usr/bin/env zsh
# How long a wheel step or a PgUp/PgDn takes to reach the screen in arena's session view, beside the
# same step in a plain tmux client of the same pane. Private tmux servers; nothing of the caller's is touched.
#   alt   a pane on the alternate screen with mouse reporting, as a fullscreen Claude is: a wheel step
#         is sent to it (src/mouse.zig wheelToColumnPane) and its redraw is what is waited for
#   hist  a pane on the main screen with history: arena scrolls it itself (mouse.zig, app.zig PgUp)
# usage: zsh test/latency.zsh [-n STEPS] [-s COLSxROWS]    prints the median and worst of each, in ms
set -u
zmodload zsh/zselect zsh/datetime
root=${0:A:h:h}
bin=${ARENA_BIN:-$root/zig-out/bin/arena}
steps=15 size=220x51
while [[ ${1:-} == -[ns] ]]; do
  [[ $1 == -n ]] && steps=$2 || size=$2
  shift 2
done
cols=${size%x*} rows=${size#*x}
[[ -x $bin ]] || { print -u2 "latency: no arena at $bin (mise run build)"; exit 2 }

tmp=$(mktemp -d /tmp/arena-latency.XXXXXX)
in=arena-lat-in-$$ out=arena-lat-out-$$ plainn=arena-lat-plain-$$
inner() { tmux -L $in -f /dev/null "$@" }
outer() { tmux -L $out -f /dev/null "$@" }
plain() { tmux -L $plainn -f /dev/null "$@" }
cleanup() {
  local s
  for s in $out $in $plainn; do tmux -L $s kill-server 2>/dev/null; rm -f ${TMUX_TMPDIR:-/tmp}/tmux-$UID/$s; done
  rm -rf $tmp
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP

mkdir -p $tmp/run/babylon $tmp/bin $tmp/.config/ficciones/theme
print -r -- '{"tickets":[],"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}' >$tmp/run/babylon/board.json
print -r -- $'#!/bin/sh\nexit 0' >$tmp/bin/babylon
chmod +x $tmp/bin/babylon

# the alternate-screen program: every escape it reads (a mouse report is one) counts, and the count is drawn
cat >$tmp/alt.zsh <<'STUB'
#!/bin/zsh
print -n '\e[?1049h\e[?1000h\e[?1006h\e[2J\e[1;1HCOUNT=0 '
stty raw -echo
n=0
while read -rsk1 c; do
  [[ $c == $'\e' ]] && { ((n++)); print -n "\e[1;1HCOUNT=$n "; }
done
STUB
cat >$tmp/hist.sh <<'STUB'
#!/bin/sh
stty -echo
i=0
while [ $i -lt 400 ]; do i=$((i + 1)); echo "history line $i"; done
exec sleep 3600
STUB

PATH=$tmp/bin:$PATH BABYLON_URL=http://127.0.0.1:9/ tmux -L $in -f /dev/null new-session -d -s alpha -n alt -x $cols -y $rows "zsh $tmp/alt.zsh"
inner set -g mouse on
inner set -g history-limit 5000
inner new-window -t alpha -n hist "sh $tmp/hist.sh"
alt_pane=$(inner display -p -t alpha:alt '#{pane_id}')
hist_pane=$(inner display -p -t alpha:hist '#{pane_id}')
zselect -t 100

median() { print -l -- $@ | sort -n | sed -n "$(( ($# + 1) / 2 ))p" }
worst() { print -l -- $@ | sort -n | tail -1 }
ms() { printf '%.1f' $(( ($EPOCHREALTIME - $1) * 1000 )) }

# the number of the first history line on the screen: what moves when the pane scrolls, and
# nothing else does (the pane has no echo)
top() { print -r -- $1 | grep -o -m1 'history line [0-9]*' | head -1 }
# send the tmux send-keys args after $3 to the client $1 and time how long until the screen holds $2
# (when $3 is `want`) or its first history line is not $2 any more (when it is `top`): the poll is
# tmux's own capture, the same for arena and for a plain client
step() {
  local client=$1 before=$2 how=$3; shift 3
  local t=$EPOCHREALTIME s
  tmux -L $client -f /dev/null send-keys -t o "$@" 2>/dev/null
  while :; do
    (( EPOCHREALTIME - t > 5 )) && { print -u2 "latency: no change in 5s after $*"; REPLY=-1; return 1 }
    s=$(tmux -L $client -f /dev/null display -p -t o '#{synchronized_output_flag}' \; capture-pane -p -t o)
    [[ $s == 1* ]] && continue
    s=${s#*$'\n'}
    if [[ $how == want ]]; then [[ $s == *${~before}* ]] && break; else [[ $(top $s) != $before ]] && break; fi
  done
  REPLY=$(ms $t)
}
shot() { tmux -L $1 -f /dev/null capture-pane -p -t o }

report() { print -f '%-34s median %6s ms   worst %6s ms   (%d steps)\n' "$1" "$(median $@[2,-1])" "$(worst $@[2,-1])" $(( $# - 1 )) }

measure_alt() {
  local client=$1 label=$2 i n=0 v out=()
  zselect -t 50
  for i in {1..$steps}; do
    n=$((n + 1))
    step $client "COUNT=$n" want -l $'\e[<64;110;25M' && out+=$REPLY
    zselect -t 30
  done
  report "$label: wheel step, alt screen" $out
}

measure_hist() {
  local client=$1 label=$2 pgup=$3 pgdn=$4 i before up=() down=() wheel=() v
  for i in {1..$steps}; do
    before=$(top "$(shot $client)")
    step $client "$before" top ${=pgup} && up+=$REPLY
    zselect -t 40
    before=$(top "$(shot $client)")
    step $client "$before" top ${=pgdn} && down+=$REPLY
    zselect -t 40
  done
  report "$label: PgUp, main screen" $up
  report "$label: PgDn, main screen" $down
  for i in {1..$steps}; do
    before=$(top "$(shot $client)")
    step $client "$before" top -l $'\e[<64;110;25M' && wheel+=$REPLY
    zselect -t 40
    before=$(top "$(shot $client)")
    step $client "$before" top -l $'\e[<65;110;25M' && wheel+=$REPLY
    zselect -t 40
  done
  report "$label: wheel step, main screen" $wheel
}

# arena
outer new-session -d -s o -x $cols -y $rows \
  "env -u TMUX PATH=$tmp/bin:$PATH BABYLON_URL=http://127.0.0.1:9/ HOME=$tmp XDG_RUNTIME_DIR=$tmp/run ARENA_REDUCED_MOTION=1 $bin -L $in alpha 2>$tmp/err; cat"
zselect -t 300
PATH=$tmp/bin:$PATH $bin -L $in show $alt_pane
zselect -t 500
shot $out | grep -q 'COUNT=0' || { print -u2 "latency: arena's session view does not show the alt pane"; shot $out >&2; exit 1 }
measure_alt $out arena

PATH=$tmp/bin:$PATH $bin -L $in show $hist_pane
zselect -t 500
shot $out | grep -q 'history line' || { print -u2 "latency: arena's session view does not show the history pane"; shot $out >&2; exit 1 }
measure_hist $out arena PageUp PageDown
outer kill-server

# a plain tmux client of the same windows, the alt program started again so its count is from 0
inner respawn-pane -k -t alpha:alt "zsh $tmp/alt.zsh"
tmux -L $plainn -f /dev/null new-session -d -s o -x $cols -y $rows "env -u TMUX tmux -L $in -f /dev/null attach -t alpha:alt"
zselect -t 300
measure_alt $plainn plain
plain respawn-window -k -t o "env -u TMUX tmux -L $in -f /dev/null attach -t alpha:hist"
zselect -t 300
measure_hist $plainn plain "C-b PageUp" PageDown
