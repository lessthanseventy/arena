# a new build installed under a running arena: it runs again in place, where it was
mkdir -p $tmp/run/babylon $tmp/run/arena
print -r -- '{"tickets":[{"id":7,"repo":"arena","title":"Lights","kind":"ticket","status":"todo","priority":"med","blocked_by":[]},'\
'{"id":9,"repo":"arena","title":"Doors","kind":"ticket","status":"todo","priority":"med","blocked_by":[]}],"backlog":[],"plan":{"now":[],"next":[{"ticket":9,"repo":"arena","title":"Doors","why":"","set_by":"orchestrator","waits_on":[]}],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}' \
  >$tmp/run/babylon/board.json
cp $bin $tmp/arena-copy
install_build() { cp $bin $tmp/arena-next && mv $tmp/arena-next $tmp/arena-copy }
outer kill-session -t o
outer new-session -d -s o -x 121 -y 24 \
  "env -u TMUX HOME=$tmp XDG_RUNTIME_DIR=$tmp/run ARENA_REDUCED_MOTION=1 $tmp/arena-copy -L $in alpha 2>$tmp/update-err; echo EXIT \$?; cat"
check "the terminal's server outlives the session restarted in it" eval '[[ $(outer display -p "#{pid}") == $outer_pid ]]'
see ' alpha  '
key M-b
see 'in flight [0-9]'
print 822 >$tmp/run/arena/installed
install_build
check "a build installed under arena is run again, and the foot says which ticket's" await shows 'arena updated · #822'
check "with no exit between" hides '^EXIT'
check "and Plan is still open where it was" see 'in flight [0-9]'
key M-!
see "What's wrong\?"
install_build
zselect -t 350
check "a build installed while a prompt is open waits for it" shows "What's wrong\?"
key Escape
check "and is run once it closes" await shows 'arena updated'
key M-b
key M-q
gone 'in flight [0-9]'
key M-q
check "and it leaves as any other" see 'EXIT 0'
check "with nothing said on its error stream" test ! -s $tmp/update-err

