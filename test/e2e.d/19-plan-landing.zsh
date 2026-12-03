# The landing queue: `arena landing` opens it, each repo's line in order, a fixing ticket's why under its row, J K and L go through babylon, and every key of its foot clicks.
plain
rm -f $tmp/babylon
board_json <<BOARD
{"tickets":[
{"id":21,"repo":"arena","title":"Queue view","kind":"ticket","status":"review","priority":"med","blocked_by":[],"stage":"verifying","land_place":1},
{"id":22,"repo":"arena","title":"Rebase notes","kind":"ticket","status":"review","priority":"med","blocked_by":[],"stage":"fixing","stage_note":"review: 2 must_change","land_place":2},
{"id":23,"repo":"arena","title":"Hold counts once","kind":"ticket","status":"review","priority":"med","blocked_by":[],"stage":"queued","stage_note":"held for you: 400 lines","land_place":3}],
"release":{"name":"R7","tried":27,"to_try":4,"total":44},
"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
BOARD
zselect -t 1500
$bin -L $in landing
check "arena landing opens the queue, named for the release with its progress" see 'landing · R7 31/44 70%'
check "each ticket is in its place with its stage" see '#22 .*fixing'
check "a fixing ticket's why is under its row" see 'review: 2 must_change'
check "a held one says so in words" see 'held ⚑'
key J
check "J moves the picked ticket below the next one, through babylon" await last 'queue move 21 after 22'
key K
check "K moves it above the one before it, through babylon" await last 'queue move 22 before 21'
key j
key L
key j
key L
check "L on a held ticket lands it, through babylon" await last 'land 23'
check "L on a ticket that is not held said nothing to babylon before it" eval "! grep -qx 'land 22' $tmp/babylon"
click $(spot 'esc back')
check "a click on the foot's esc closes it" gone 'landing · R7'
leave "plan landing"
