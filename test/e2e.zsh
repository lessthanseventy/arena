#!/usr/bin/env zsh
# arena end to end: it runs in one private tmux server, standing in for the terminal, against
# sessions in another. Nothing here touches the tmux server or the configuration of whoever runs it.
zmodload zsh/zselect zsh/datetime

root=${0:A:h:h}

# A run tests what the checkout held when it began: the binary, these scripts and the hooks are
# copied aside and run from the copy, so a build or an edit beside a run changes nothing in it.
# The copy is named for the run's pid, which the exec keeps: the run that made it removes it, and
# one left by a run killed outright goes when the next run finds its pid gone. It, the tmux
# servers and the tmp are named for the checkout too, so that of two runs side by side each
# can be told from the other in a list of processes.
if [[ -z $E2E_FROZEN ]]; then
  for stale in ${TMPDIR:-/tmp}/arena-e2e-*-frozen-<->(N/); do
    kill -0 ${stale##*-} 2>/dev/null || rm -rf $stale
  done
  export E2E_FROZEN=${TMPDIR:-/tmp}/arena-e2e-${root:t}-frozen-$$ E2E_SOURCE=$root
  mkdir -p $E2E_FROZEN/zig-out/bin
  cp $root/zig-out/bin/arena $E2E_FROZEN/zig-out/bin/ && cp -r $root/test $root/hooks $E2E_FROZEN/ || exit 2
  exec zsh $E2E_FROZEN/test/e2e.zsh "$@"
fi
# the checkout itself, for what is asked of git
src=$E2E_SOURCE
thaw() { [[ $E2E_FROZEN == *-$$ ]] && rm -rf $E2E_FROZEN }

# A whole run is one child per section, each a run of its own with E2E_ONLY set to that section, so
# each has its own tmp and its own pair of tmux servers. At most half the cores run at once: a
# section polls for ten seconds, and a busy machine would fail it for being slow. Each child's
# output goes to a log, printed whole and in order as its turn comes.
if [[ -z $E2E_ONLY ]]; then
  names=()
  for line in ${(f)"$(<$0)"}; do
    [[ $line =~ '^if section ("([^"]+)"|[a-z]+)' ]] && names+=("${match[2]:-$match[1]}")
  done
  logs=$(mktemp -d)
  pids=()
  stop() {
    trap '' HUP INT TERM
    local p
    for p in $pids; do pkill -TERM -P $p 2>/dev/null; kill $p 2>/dev/null; done
    rm -rf $logs
    thaw
  }
  trap stop EXIT
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM
  width=${E2E_JOBS:-$(( $(nproc) / 2 ))}
  ((width > 0)) || width=1
  launched=0 shown=0 fails=0
  while ((shown < $#names)); do
    done_rc=($logs/*.rc(N))
    while ((launched < $#names && launched - $#done_rc < width)); do
      launched=$((launched + 1))
      # --foreground keeps the section in the run's process group, so menard's group kill still reaches it.
      # A late-launched section must still fail by name before babylon's 20m kill: keep the limit well under it.
      { E2E_ONLY="^${names[launched]}\$" timeout --foreground -k 10 ${E2E_SECTION_LIMIT:-600} zsh $0 >$logs/$launched.log 2>&1
        rc=$?
        ((rc == 124)) && print "FAIL  section ${names[launched]} ran past ${E2E_SECTION_LIMIT:-600}s" >>$logs/$launched.log
        print $rc >$logs/$launched.rc } &
      pids+=($!)
    done
    if [[ -e $logs/$((shown + 1)).rc ]]; then
      shown=$((shown + 1))
      cat $logs/$shown.log
      [[ $(<$logs/$shown.rc) == 0 ]] || fails=$((fails + 1))
    else
      zselect -t 20
    fi
  done
  exit $((fails > 0))
fi

bin=$root/zig-out/bin/arena
in=arena-e2e-${src:t}-in-$$
out=arena-e2e-${src:t}-out-$$
tmp=$(mktemp -d ${TMPDIR:-/tmp}/arena-e2e-${src:t}.XXXXXX)
fails=0
# stands in for the browser the menu opens: it says it ran, and stays until a line is typed
mkdir $tmp/bin
print -r -- $'#!/bin/sh\necho browser-stub $TERMINAL_BROWSER_START_PAGE "$@"\nread _' >$tmp/bin/terminal-browser
chmod +x $tmp/bin/terminal-browser
# stands in for the primary selection
print -r -- $'#!/bin/sh\nprintf primary-paste-text' >$tmp/bin/wl-paste
chmod +x $tmp/bin/wl-paste
# stands in for the Claude the hook asks for a topic: it names the requests it was handed
print -r -- $'#!/bin/sh\necho "$TMUX_PANE" >'$tmp$'/asked-pane\ncat >'$tmp$'/asked\necho \'"Topic From* Haiku"\'' >$tmp/bin/claude
chmod +x $tmp/bin/claude
print -r -- $'#!/bin/sh\nprintf "%s|" "$@" >>'$tmp$'/notified\necho >>'$tmp$'/notified' >$tmp/bin/notify-send
chmod +x $tmp/bin/notify-send
# stands in for meatcheck: it records what it was asked, stays up until the test lets it go, as the
# human's review does, and prints the comments it was given. One that ended at once would race
# arena's opening of its column pane against the next keys.
print -r -- $'#!/bin/sh\necho "$@" >>'$tmp$'/meatcheck\necho meatcheck-stub open >&2\nwhile [ -d '$tmp$' ] && [ ! -e '$tmp$'/meatcheck-go ]; do sleep 0.05; done\nrm -f '$tmp$'/meatcheck-go\n[ -e '$tmp$'/comments ] && cat '$tmp$'/comments\nexit 0' >$tmp/bin/meatcheck
chmod +x $tmp/bin/meatcheck
print -r -- $'#!/bin/sh\n[ "$1" = diff ] || exec '${commands[git]}$' "$@"\necho "$@" >>'$tmp$'/git' >$tmp/bin/git
chmod +x $tmp/bin/git
mkdir -p $tmp/projects/arena
export E2E_TMP=$tmp E2E_IN=$in
# arena probes babylon's port: a listener of the world's own stands in for the server, and a section ends it to see arena say babylon is down
export BABYLON_PORT=$((20000 + RANDOM % 12000))
babylon_up() {
  [[ -n $babylon_pid ]] && return
  socat TCP-LISTEN:$BABYLON_PORT,bind=127.0.0.1,fork,reuseaddr /dev/null {loud}>&- &!
  babylon_pid=$!
  await ncat -z 127.0.0.1 $BABYLON_PORT
}
babylon_down() {
  [[ -n $babylon_pid ]] && kill $babylon_pid 2>/dev/null
  babylon_pid=
}
babylon_pid=
# test/stubs/babylon is babylon's command line: it records what it was asked, then hands the verb to its script in babylon.d
export PATH=$root/test/stubs:$tmp/bin:$PATH

# A tmux call that does not answer in 30 seconds ends the run, saying which: a server wedged under
# load would otherwise hold the run silent until babylon's 30-minute kill. An attach lives as long
# as its client does, so it is not bounded. A server keeps every fd it was started with: loud is
# closed for tmux, or a server outliving the run would hold the gate's output open.
exec {loud}>&1
bounded() {
  local sock=$1 rc
  shift
  if [[ $1 == -C || " $* " == *" attach "* ]]; then
    tmux -L $sock -f /dev/null "$@" {loud}>&-
    return
  fi
  timeout 30 tmux -L $sock -f /dev/null "$@" {loud}>&-
  rc=$?
  ((rc == 124)) && { print -u $loud -r -- "FAIL  tmux -L $sock $* did not answer in 30s"; kill -TERM $$ }
  return $rc
}
inner() { bounded $in "$@" }
outer() { bounded $out "$@" }
# kill-server leaves the socket file behind
cleanup() {
  # a group kill that repeats its TERM would end this, or its kill-server client, half done
  trap '' HUP INT TERM
  [[ -n $server ]] && kill -CONT $server 2>/dev/null
  babylon_down
  # the outer server first: an arena still starting in its pane would otherwise run its
  # `new-session -A` against the killed inner server and start a fresh one that outlives the run
  [[ -n $outer_pid ]] && kill $outer_pid 2>/dev/null
  outer kill-server 2>/dev/null
  [[ -n $inner_pid ]] && kill $inner_pid 2>/dev/null
  inner kill-server 2>/dev/null
  # and a section's own server beside them, should it have stopped before ending it
  tmux -L ${out}q kill-server 2>/dev/null
  rm -f ${TMUX_TMPDIR:-/tmp}/tmux-$UID/{$in,$out,${out}q}
  rm -rf $tmp
  thaw
}
trap cleanup EXIT
# zsh runs the EXIT trap on an exit, not on a signal that kills it
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
# a run killed outright cleaned nothing up: its servers go once its pid has
for stale in ${TMUX_TMPDIR:-/tmp}/tmux-$UID/arena-e2e-(*-|)(in|out)-<->(|q)(N); do
  kill -0 ${${stale##*-}%q} 2>/dev/null && continue
  tmux -L ${stale:t} kill-server 2>/dev/null
  rm -f $stale
done

# arena draws a frame inside synchronized output, and tmux's grid holds the part drawn so far:
# the flag and the capture are read in one tmux call, so no pty read falls between them
screen() {
  local s i
  for i in {1..200}; do
    s=$(outer display -p -t o '#{synchronized_output_flag}' \; capture-pane -p -t o)
    [[ $s == 1* ]] || break
    zselect -t 1
  done
  print -r -- "${s#*$'\n'}"
}
# what the hook names this checkout's branch: babylon's gate runs on a detached one
worked_on() {
  local b=$(git -C $src branch --show-current)
  print -r -- ${b:-detached $(git -C $src rev-parse --short HEAD)}
}
key() { outer send-keys -t o "$@" }
# the menu, then the keys that walk it: `menu t p` is Ctrl+Space, the ticket group, priority
menu() { key C-Space "$@" }
# button, column and row from 1, then M to press or move and m to let go. A spot not found on the
# screen is no cell: arena would take the broken report for typing and pass it to the pane.
mouse() {
  [[ $2 == <1-> && $3 == <1-> ]] || { fail "a mouse report at no cell: $*"; return 1 }
  outer send-keys -t o -l $'\e'"[<$1;$2;$3$4"
}
# a press and its let go on one cell, read once: read again after the press, it can land on the
# press's redraw
click() { mouse 0 $1 $2 M && mouse 0 $1 $2 m }

# Up to ten seconds for a command to succeed: babylon runs the gate on a busy machine.
poll() {
  local i
  for i in {1..200}; do
    "$@" && return 0
    zselect -t 5
  done
  return 1
}
shows() { screen | grep -qE -- "$1" }
# A whole frame can still be the one before the last key's: what is gone is judged once two
# captures a tenth of a second apart agree.
settled() {
  local was now=$(screen) i
  for i in {1..30}; do
    was=$now
    zselect -t 10
    now=$(screen)
    [[ $now == "$was" ]] && break
  done
  print -r -- "$now"
}
hides() { ! settled | grep -qE -- "$1" }
# What must not happen is shown by its not having happened in the longest time arena takes to do
# it: an update fires at the first once-a-second check after its one-second settle, and runs a
# moment later, so three and a half seconds cover it.
holds() {
  local i
  for i in {1..35}; do
    "$@" || return 1
    zselect -t 10
  done
  return 0
}
# input waiting unread on a pane's terminal: never read from, so what arena has not read stays there
queued() {
  local fd
  zmodload zsh/system
  sysopen -r -o nonblock -u fd $(outer display -p -t o '#{pane_tty}') || return 1
  zselect -t 0 -r $fd
  local rc=$?
  exec {fd}<&-
  return $rc
}
# Arena has read what was sent it: tmux has written it to the pane (a later call to its server
# answers after the write) and none of it is left unread there.
drained() { outer display -p -t o x >/dev/null; ! queued }
# arena steps between windows no oftener than its nav_gap_ms (150): events nearer than that are one
# gesture, so a test of gestures leaves this long between them
nav_gap() { zselect -t 30 }
# arena rereads the board once a second (theme_check_ms), and misses one rewritten within that
# second of the last: a test that rewrites it lets that check pass first
board_read() { zselect -t 200 }
# What arena forwarded to a pane before this is in it by the time a marker typed after it shows:
# the pane is read in the order tmux wrote it
marked() {
  local m=mark$RANDOM
  inner send-keys -t $1 -l $m
  inner send-keys -t $1 Enter
  await eval "inner capture-pane -pJ -t $1 | grep -qF $m"
}
see() { await shows "$1" }
lists() { shows '^(SESSIONS|KEYS)' || menu p s; see '^(SESSIONS|KEYS)' }
gone() { await hides "$1" }

source $root/test/e2e-gate.zsh

# the checks read sh's own prompt, not one handed down
unset PS1
start_world() {
  inner new-session -d -s alpha -n one -x 100 -y 30 sh
  inner_pid=$(inner display -p '#{pid}')
  inner set -g default-command sh
  inner new-window -t alpha -n two sh
  inner new-window -t alpha -n three sh
  inner new-session -d -s beta -n solo sh
  inner select-window -t alpha:one

  # An empty HOME: no machine palette, so colours are the fallback ones. No motion: no slides to wait out.
  # No BABYLON_PROJECTS: the repos are the world's $tmp/projects, never the caller's.
  outer new-session -d -s o -x 121 -y 24 \
    "env -u TMUX -u BABYLON_PROJECTS HOME=$tmp XDG_RUNTIME_DIR=$tmp/run ARENA_REDUCED_MOTION=1 ARENA_LOOK_MS=2000 ARENA_UNDO_MS=600000 $bin -L $in alpha 2>$tmp/err; echo EXIT \$?; cat"
  outer set -s set-clipboard on
  outer set -s extended-keys on
  # o is restarted below: with o its only session, the server would exit, and a new-session close
  # behind can land on it as it goes and be lost with it
  outer set -s exit-empty off
  outer_pid=$(outer display -p '#{pid}')
  # what arena writes, for what a picture of the screen does not show
  outer pipe-pane -t o "cat >$tmp/raw"
}
start_world

# what sections share
dots() { local s=$(screen); [[ $(sed -n 23p <<<$s) == *[╰╯]* && $(sed -n 24p <<<$s) =~ "[^ ]+ +$1 │ s go to  ≡" ]] }
typed() { [[ $(screen | grep -c -- "$1") -ge $2 ]] }
mousing() { [[ $(inner display -p -t $1 '#{mouse_standard_flag}') == 1 ]] }
current() { [[ $(inner display -p -t alpha '#{window_name}') == $1 ]] }
windows() { [[ $(inner list-windows -t $1 -F '#{window_name}' | tr '\n' ' ') == "$2 " ]] }
order() { [[ $(inner list-sessions -F '#{@arena_order}#{session_name}' | sort | tr -d '\n') == $1 ]] }
sessions() { [[ $(inner list-sessions | wc -l) -eq $1 ]] }
panes() { [[ $(inner list-panes -t alpha:two | wc -l) -eq $1 ]] }
claude() { print -r -- ${3:-'{}'} | TMUX="$(inner display -p '#{socket_path}'),0,0" TMUX_PANE=$1 sh $root/hooks/claude-state.sh $2 }
at() { [[ $(inner list-clients -F '#{session_name}:#{window_name}') == $1 ]] }

# the column, from 1, where $1 starts on the screen's last row
col() { local l=$(settled | sed -n 24p); local pre=${l%%$1*}; print $(( ${#pre} + 1 )) }

# what the plan sections share
# The last thing babylon was asked to do. The plan's right side reads a picked ticket's detail on
# its own, whenever the pick comes to one, so a read is no one's last act: a detail is looked for
# among all that was asked, and anything else among what was not a read.
last() {
  [[ -f $tmp/babylon ]] || return 1
  if [[ $1 == detail\ * ]]; then grep -qxF -- "$1" $tmp/babylon; return; fi
  [[ $(grep -v '^detail \|^show ' $tmp/babylon | tail -1) == $1 ]]
}
first_is() { [[ $(screen | grep -oE "$1|$2" | head -1) =~ ^$1 ]] }
plan_up='╭─ Want      ─'
plan_home() { lists; key b; see "$plan_up" }
plan_at() { $bin -L $in plan $1; see "$plan_up" }
in_session() { [[ $(inner list-clients -F '#{session_name}') == $1 ]] }
orch_lit() { [[ $(outer capture-pane -ep -t o) =~ $'((\e\\[[0-9;]*m)+) ○ orchestrator ' && $match[1] =~ '[[;]7[;m]' ]] }
shown_cursor() { [[ $(outer display -p -t o '#{cursor_flag}') == $1 ]] }
pane_said() { inner capture-pane -p -t $1 | grep -qx $2 }
rowof() { settled | grep -n -m1 -F -- "$1" | cut -d: -f1 }
colof() { local l=$(settled | sed -n $1p); [[ $l == *"$2"* ]] || return 1; local p=${l%%"$2"*}; print $(( ${#p} + 1 )) }
# the column of the first │ at or after column $2 of row $1
barof() { local l=$(settled | sed -n $1p); local rest=${l[$2,-1]}; local p=${rest%%│*}; print $(( $2 + ${#p} )) }
park() { mouse 35 80 18 M }
# column and row from one picture, taken again while it shows nothing (mid-frame): from two, a click goes out with no row
spot() { local at l p i; for i in {1..30}; do at=$(settled | grep -n -m1 -- "$1") && break; zselect -t 100; done; [[ -n $at ]] || return 1; l=${at#*:} p=${l%%"$1"*}; print $(( ${#p} + 2 )) ${at%%:*} }
# Workbench's look: a palette gives the plan its windows; the plain look keeps the column's lit state
look() {
  mkdir -p $tmp/.config/ficciones/theme
  for name in AMBER VIOLET AMBERDIM EMBERDIM INK DIM GREY SURFACE0 SURFACE2 SURFACE3 SURFACE4 BG CYAN MOSS PINK RED; do print -r -- "PALETTE_$name=#808080"; done >$tmp/.config/ficciones/theme/palette.sh
}
plain() { mkdir -p $tmp/.config/ficciones/theme; print -r -- '' >$tmp/.config/ficciones/theme/palette.sh }
# the board babylon answers: its JSON on stdin, given a rev of its own as babylon gives each write
board_rev=0
board_json() {
  board_rev=$((board_rev + 1))
  mkdir -p $tmp/run/babylon
  sed -E 's/,"rev":[0-9]+//g; $s/\}[[:space:]]*$/,"rev":'$board_rev'}/' >$tmp/run/babylon/board.json
}
# arena has drawn the board last written: it writes the rev of each board it draws to drawn
board_drawn() { await eval '[[ $(cat $tmp/run/babylon/drawn 2>/dev/null) == $board_rev ]]' }
base_board() {
  one=$(inner display -p -t alpha:one '#{pane_id}')
  board_json <<BOARD
{"tickets":[
{"id":7,"repo":"tlon","title":"Lights","kind":"ticket","status":"todo","priority":"med","blocked_by":[],"stage":"failed",
"stage_note":"the review sent it back: the first reason runs long enough to need a second row in the box, and\nthe last words of it are never cut off",
"ask":{"id":5,"question":"Which colour?","options":["red","blue"]}},
{"id":8,"repo":"arena","title":"Board of the lanes","kind":"ticket","status":"doing","priority":"high","claimed_by":"$one",
"claimed_at":"$(date -u +%Y-%m-%dT%H:%M:%SZ)","blocked_by":[7]},
{"id":11,"repo":"arena","title":"Handed in","kind":"ticket","status":"review","priority":"med","claimed_by":"$one",
"claimed_at":"$(date -u +%Y-%m-%dT%H:%M:%SZ)","blocked_by":[],"stage":"queued"}],
"backlog":[{"id":12,"repo":"arena","title":"Someday","kind":"ticket","status":"backlog","priority":"med","blocked_by":[]}],
"plan":{"now":[{"ticket":8,"repo":"arena","title":"Board of the lanes","state":"building","since":"2026-11-24T10:00:00Z","pane":"$one"},
{"ticket":11,"repo":"arena","title":"Handed in","state":"landing","stage":"queued","place":1,"since":"2026-11-24T10:00:00Z"}],
"next":[],"goals":[],"made":[{"ticket":3,"repo":"arena","short":"Fresh lights","at":"2026-11-24T09:00:00Z","changed":"The lights are told.","live":true,"verdict":"untried"},
{"ticket":4,"repo":"tlon","short":"Door chime","at":"2026-11-23T09:00:00Z","live":true,"verdict":"works"},
{"ticket":5,"repo":"arena","short":"Slow redraw","at":"2026-11-22T09:00:00Z","live":false,"verdict":"not_right"}],
"landed_today":{"count":0,"newest":[]},"not_planned":{"count":1,"follow_ups":0,"by_repo":{"tlon":1}}}}
BOARD
  cp $tmp/run/babylon/board.json $tmp/board.kept
}
# one next row with its why, and an open ask on its ticket
next_board() {
  board_json <<BOARD
{"tickets":[{"id":7,"repo":"tlon","title":"Lights","kind":"ticket","status":"todo","priority":"med","blocked_by":[],
"ask":{"id":5,"question":"Which colour?","options":["red","blue"]}}],
"plan":{"now":[],"next":[{"ticket":7,"repo":"tlon","title":"Lights","why":"the light switch","set_by":"orchestrator","waits_on":[]}],
"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
BOARD
}
# a section ends on arena's own exit
leave() {
  local i
  for i in 1 2 3; do
    key M-q
    zselect -t 300
    shows 'EXIT 0' && break
  done
  check "$1 ends on Alt+q" see 'EXIT 0'
}
# E2E_ONLY=<regex> runs the sections whose name matches, in one run. A section runs on the world
# the one before it in that run leaves it, so one that follows a section left out starts on a fresh
# one. A whole run (no E2E_ONLY) is a run per section, above, so each starts on a fresh world.
sections_run=0
prev_ran=0
fresh() {
  [[ -n $outer_pid ]] && kill $outer_pid 2>/dev/null
  outer kill-server 2>/dev/null
  [[ -n $inner_pid ]] && kill $inner_pid 2>/dev/null
  inner kill-server 2>/dev/null
  # a server still dying answers the new world's first call on its socket with "server exited
  # unexpectedly": wait for both to be gone and take their sockets away before starting
  local p i
  for p in $outer_pid $inner_pid; do
    for i in {1..100}; do kill -0 $p 2>/dev/null || break; zselect -t 50; done
  done
  rm -f ${TMUX_TMPDIR:-/tmp}/tmux-$UID/{$in,$out}
  [[ -n $sizer ]] && exec {sizer}>&-
  # the world is all of $tmp but the stubs and the projects dir
  setopt local_options extended_glob
  rm -rf $tmp/^(bin|projects)(ND)
  start_world
}
section() {
  section_close
  if [[ -n $E2E_ONLY && ! $1 =~ $E2E_ONLY ]]; then
    prev_ran=0
    return 1
  fi
  # `section NAME fresh` always starts on a new world: a section that sets up its own state
  if ((sections_run > 0)) && { ((! prev_ran)) || [[ $2 == fresh ]] }; then
    fresh
    prev_ran=0
  fi
  # arena's start asks the terminal a few things; a key sent while they are answered is lost
  ((prev_ran)) || { poll shows '╭─'; zselect -t 300 }
  sections_run=$((sections_run + 1))
  prev_ran=1
}

babylon_up
if section strip; then source $root/test/e2e.d/01-strip.zsh; fi
if section pictures; then source $root/test/e2e.d/02-pictures.zsh; fi
if section "mouse clicks and paste"; then source $root/test/e2e.d/03-mouse-clicks-and-paste.zsh; fi
if section windows; then source $root/test/e2e.d/04-windows.zsh; fi
if section hook; then source $root/test/e2e.d/05-hook.zsh; fi
if section popup; then source $root/test/e2e.d/06-popup.zsh; fi
if section question; then source $root/test/e2e.d/07-question.zsh; fi
if section "plan modal" fresh; then source $root/test/e2e.d/08-plan-modal.zsh; fi
if section "plan keys" fresh; then source $root/test/e2e.d/09-plan-keys.zsh; fi
if section "plan rows" fresh; then source $root/test/e2e.d/10-plan-rows.zsh; fi
if section "plan column" fresh; then source $root/test/e2e.d/11-plan-column.zsh; fi
if section "plan doors" fresh; then source $root/test/e2e.d/12-plan-doors.zsh; fi
if section "plan board" fresh; then source $root/test/e2e.d/13-plan-board.zsh; fi
if section "plan needs you" fresh; then source $root/test/e2e.d/14-plan-needs-you.zsh; fi
if section "plan in flight" fresh; then source $root/test/e2e.d/15-plan-in-flight.zsh; fi
if section update; then source $root/test/e2e.d/16-update.zsh; fi
if section crash; then source $root/test/e2e.d/17-crash.zsh; fi
if section inflight; then source $root/test/e2e.d/18-inflight.zsh; fi
if section "plan landing" fresh; then source $root/test/e2e.d/19-plan-landing.zsh; fi
if section "plan release" fresh; then source $root/test/e2e.d/20-plan-release.zsh; fi
if section swarm fresh; then source $root/test/e2e.d/21-swarm.zsh; fi
if section machine fresh; then source $root/test/e2e.d/21-machine.zsh; fi
if section "pick holds" fresh; then source $root/test/e2e.d/22-pick-holds.zsh; fi
if section "settle next" fresh; then source $root/test/e2e.d/23-settle-next.zsh; fi
if section "babylon down" fresh; then source $root/test/e2e.d/24-babylon-down.zsh; fi
if section "reopen ask" fresh; then source $root/test/e2e.d/25-reopen-ask.zsh; fi
if section "interview ask" fresh; then source $root/test/e2e.d/26-interview-ask.zsh; fi
if section "goals tree" fresh; then source $root/test/e2e.d/27-goals-tree.zsh; fi
if section "plan lanes" fresh; then source $root/test/e2e.d/28-plan-lanes.zsh; fi
if section stacks fresh; then source $root/test/e2e.d/29-stacks.zsh; fi

section_close
if ((sections_run == 0)); then
  print "FAIL  E2E_ONLY=$E2E_ONLY matched no section"
  fails=$((fails + 1))
fi
exit $((fails > 0))
