# The release on the head line of Made: the open release's counts; `c` cuts it and `p` pushes it once it is done, each after asking, through babylon; an ask picked in Making's needs-you list keeps its own `c`.
next_board
plan_home
look
rm -f $tmp/babylon
planless='"plan":{"now":[],"next":[],"goals":[],"made":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}'
board_json <<BOARD
{"tickets":[],
"release":{"name":"R7","tried":27,"to_try":4,"in_line":7,"building":0,"to_do":0,"total":44,"done":false},
$planless}
BOARD
key Tab
check "Made opens with the release on its head line: its progress as N/M and P%" await shows 'R7 · open +31/44 +70%'
check "what is in line, and no count of what is left to try (Made's not tried yet holds it)" see '7 in line'
gone '4 to try'
check "and the push is not yet, with what is left" see 'not ready to push \(13 left\)'
check "the foot offers c to cut" see 'c cut release'
check "and not p to push" gone 'p push'
key p
key c
check "c asks before it cuts" await shows 'cut the release, what has not landed moves to the next\?'
key n
key c
key y
check "y cuts the release, through babylon" await last 'release cut'
check "and p, before the release is done, sent nothing" eval "! grep -q 'release push' $tmp/babylon"
board_json <<BOARD
{"tickets":[],
"release":{"name":"R7","tried":44,"to_try":0,"in_line":0,"building":0,"to_do":0,"total":44,"done":true},
$planless}
BOARD
check "a done release says it is ready, and offers p" await shows 'p push'
key p
check "p asks before it pushes" await shows 'push every repo of the release\?'
key y
check "y pushes it, through babylon" await last 'release push'
rm -f $tmp/babylon
board_json <<BOARD
{"tickets":[],"needs_you":[{"id":"ask:6","kind":"ask","ticket":307,"repo":"tlon","text":"#307 tlon  asks: Which?","doc":null,"actions":[{"key":"c","label":"in words","argv":["babylon","answer","6","c"]}]}],
"release":{"name":"R7","tried":27,"to_try":4,"in_line":7,"building":0,"to_do":0,"total":44,"done":false},
$planless}
BOARD
board_drawn
menu p n
check "the ask is counted on Making's needs-you line" await shows 'needs you +1'
key Enter
check "⏎ into the needs-you list picks the ask" await shows "▌ ▲ #307"
check "with the ask picked, the foot does not offer to cut" gone 'c cut release'
key c
check "c answers the ask, as it did" await last 'answer 6 c'
check "and cuts nothing" eval "! grep -q 'release cut' $tmp/babylon"
leave "plan release"
