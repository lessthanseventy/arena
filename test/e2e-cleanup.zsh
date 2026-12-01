#!/usr/bin/env zsh
# e2e.zsh's private tmux servers: a run that is killed takes its own down, and the next run takes
# down those of a run that could not. In a socket directory of its own, so no real run is touched.
zmodload zsh/zselect

root=${0:A:h:h}
export TMUX_TMPDIR=$(mktemp -d)
socks=$TMUX_TMPDIR/tmux-$UID
fails=0

cleanup() {
  local s
  for s in $socks/*(N); do tmux -L ${s:t} kill-server 2>/dev/null; done
  rm -rf $TMUX_TMPDIR
}
trap cleanup EXIT

answers() { tmux -L $1 list-sessions &>/dev/null }
silent() { ! answers $1 && [[ ! -e $socks/$1 ]] }
await() {
  local i
  for i in {1..100}; do
    "$@" && return 0
    zselect -t 5
  done
  return 1
}
check() {
  local name=$1; shift
  if "$@"; then print "ok    $name"; else print "FAIL  $name"; fails=$((fails + 1)); fi
}

# a run's servers carry its checkout's name
me=arena-e2e-${root:t}
servers_up() { local s=($socks/$me-out-*(N)); ((${#s} > 1)) }
none_answer() { local s; for s in $socks/*(N); do answers ${s:t} && return 1; done; return 0 }

dead=$(sh -c 'echo $$')
tmux -L $me-in-$dead -f /dev/null new-session -d sleep 600
tmux -L $me-out-$dead -f /dev/null new-session -d sleep 600
# another checkout's run, still going: this test's own pid stands in for its
tmux -L arena-e2e-other-in-$$ -f /dev/null new-session -d sleep 600

export E2E_ONLY=strip
zsh $root/test/e2e.zsh &>/dev/null &
run=$!
check "a run starts both of its servers" await answers $me-out-$run
check "and takes down the inner server of a run whose pid is gone" silent $me-in-$dead
check "and its outer one" silent $me-out-$dead

kill -TERM $run
wait $run
check "killed mid-run, its inner server no longer answers" silent $me-in-$run
check "nor its outer one" silent $me-out-$run
check "and the server of another checkout's run still does" answers arena-e2e-other-in-$$
tmux -L arena-e2e-other-in-$$ kill-server

# a process-group kill that repeats its TERM reaches the run's own kill-server too
setsid zsh $root/test/e2e.zsh &>/dev/null &
run=$!
await answers $me-out-$run
kill -TERM -- -$run
kill -TERM -- -$run
wait $run
check "killed twice in a row, its inner server no longer answers" silent $me-in-$run
check "nor its outer one" silent $me-out-$run

# a whole run is a driver over a run per section: killed, it takes their servers down with it
unset E2E_ONLY
# two at once whatever the cores: servers_up waits for two sections' servers
E2E_JOBS=2 zsh $root/test/e2e.zsh &>/dev/null &
run=$!
await servers_up
kill -TERM $run
wait $run
check "a whole run killed mid-run leaves no server answering" await none_answer

exit $((fails > 0))
