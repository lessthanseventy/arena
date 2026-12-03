# The release card at the head of Made: the open release's counts, `c` cuts it and `p` pushes it once it is done, both through babylon.
next_board
plan_home
look
rm -f $tmp/babylon
board_json <<'BOARD'
{"tickets":[],
"release":{"name":"R7","tried":27,"to_try":4,"in_line":7,"building":6,"to_do":0,"total":44,"done":false},
"plan":{"now":[],"next":[],"goals":[],"made":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
BOARD
key Tab
check "Made opens with the release's card: its progress as N/M and P%" await shows 'R7 · open +31/44 +70%'
check "a row per count" see 'landed, to try .*4'
check "what waits on the human is marked in words" see '⚑ you'
check "and the push is not yet, with what is left" see 'ready to push: not yet \(13 left\)'
check "the foot offers c to cut, not p" see 'c cut release'
key p
check "p says nothing to babylon before the release is done" eval "! grep -q 'release push' $tmp/babylon"
key c
check "c cuts the release, through babylon" await last 'release cut'
board_json <<'BOARD'
{"tickets":[],
"release":{"name":"R7","tried":44,"to_try":0,"in_line":0,"building":0,"to_do":0,"total":44,"done":true},
"plan":{"now":[],"next":[],"goals":[],"made":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
BOARD
check "a done release says it is ready, and offers p" await shows 'p push'
key p
check "p pushes it, through babylon" await last 'release push'
leave "plan release"
