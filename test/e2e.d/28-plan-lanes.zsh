# Want's lanes board: J K, H L, t and S send one babylon goal command each, and u sends the one that puts it back.
plain
outer resize-window -t o -x 200 -y 40
board_json <<'BOARD'
{"tickets":[],"backlog":[],"projects":[{"name":"Ficciones","repos":["arena"],"flow":"lanes"}],
"plan":{"now":[],"next":[],"goals":[],"ideas":[],"made":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}},
"lanes":[{"goal":1,"short":"fixes","title":"Fixes","fixes":true,"landed":0,"total":0,"items":[],"fix":[]},
{"goal":20,"short":"alpha","title":"alpha","place":1,"landed":0,"total":3,"fix":[],"items":[
{"ticket":901,"repo":"arena","short":"first card","role":"build"},
{"ticket":902,"repo":"arena","short":"second card","role":"waiting"},
{"ticket":903,"repo":"arena","short":"third card","role":"waiting"}]},
{"goal":30,"short":"beta","title":"beta","place":2,"landed":0,"total":1,"fix":[],"items":[
{"ticket":911,"repo":"arena","short":"other card","role":"build"}]}]}}
BOARD
board_read
plan_home
key BTab
see 'first card'
see 'other card'
: >$tmp/babylon
key l j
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
