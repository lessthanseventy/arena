# Want's lanes board: J K, H L, t and S send one babylon goal command each, and u sends the one that puts it back.
plain
outer resize-window -t o -x 200 -y 40
board_json <<'BOARD'
{"tickets":[{"id":901,"repo":"arena","title":"first card","kind":"ticket","status":"doing","body":"The first card.","comments":[{"run":"2026-12-04T06:00:00Z","kind":"note","state":"open","author":"reviewer","words":"older words"},{"run":"2026-12-04T07:00:00Z","kind":"must_change","state":"open","author":"human","words":"newest words here"}]}],"backlog":[],"projects":[{"name":"Ficciones","repos":["arena"],"flow":"lanes"}],
"plan":{"now":[],"next":[],"goals":[],"ideas":[],"made":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}},
"lanes":[{"goal":1,"short":"fixes","title":"Fixes","fixes":true,"landed":0,"total":0,"items":[],"fix":[]},
{"goal":20,"short":"alpha","title":"alpha","place":1,"landed":0,"total":3,"fix":[],"items":[
{"ticket":901,"repo":"arena","short":"first card","role":"build"},
{"ticket":902,"repo":"arena","short":"second card","role":"waiting","waits_on":[{"ticket":911,"goal":30}]},
{"ticket":903,"repo":"arena","short":"third card","role":"waiting"}]},
{"goal":30,"short":"beta","title":"beta","place":2,"landed":0,"total":1,"fix":[],"items":[
{"ticket":911,"repo":"arena","short":"other card","role":"build"}]}]}}
BOARD
board_drawn
plan_home
key BTab
see 'first card'
see 'other card'
: >$tmp/babylon
key l j
check "a wait on the next lane is a triangle in the gutter between the two lanes" see "│▸│"
check "the picked card's detail shows its newest comment with who and what" see "human must_change .*newest words here"
check "and the count of open comments" see "comments  ❝ 2 open"
key J
check "J on the first card of a lane moves it down one place through babylon" await last 'goal move 901 --at 2'
key u
check "u puts it back where it was" await last 'goal move 901 --at 1'
key t
check "t on a card sends try first on" await last 'goal try-first 902 on'
key u
check "u sends the other word" await last 'goal try-first 902 off'
key S
check "S sets the lane's stop line after the card" await last 'goal stop 20 --after 902'
key u
check "u takes the stop line off again" await last 'goal stop 20 --off'
key L
check "L puts the card in the lane to the right, at the same place" await last 'goal put 902 --in 30 --at 2'
key u
check "u puts it back in its lane at its place" await last 'goal put 902 --in 20 --at 2'
key k
key H
check "H on a lane's head moves the lane left through goal order" await last 'goal order 30 --at 1'
key u
check "u puts the lane back" await last 'goal order 30 --at 2'
# planning asks have no window on lanes: they are a strip of rows over the board
board_json <<'BOARD'
{"tickets":[],"backlog":[{"id":4,"repo":"arena","title":"Garden idea","kind":"epic","status":"backlog","priority":"med","blocked_by":[]}],
"needs_you":[{"id":"ask:4","kind":"ask","ticket":4,"repo":"arena","text":"#4 arena  asks: Which?","actions":[]}],
"projects":[{"name":"Ficciones","repos":["arena"],"flow":"lanes"}],
"plan":{"now":[],"next":[],"goals":[],"ideas":[],"made":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}},
"lanes":[{"goal":1,"short":"fixes","title":"Fixes","fixes":true,"landed":0,"total":0,"items":[],"fix":[]}]}}
BOARD
board_drawn
check "Want on lanes lists the planning ask over the board" await shows '◇ #4 Garden idea · ask'
check "and the lanes board is still drawn" see 'on lanes'
