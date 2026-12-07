# An interview on a ticket's card shows one question at a time: a digit picks for it, h l and Tab move between questions, ⏎ goes on and on the last sends every pick, a question left alone goes as recommended; y sends every recommended. An answer babylon does not take is said on the card, the picks kept for ⏎ to send again.
plain
outer resize-window -t o -x 121 -y 40
interview() {
  local ticket=$1 ask=$2 title=$3
  print -r -- '{"id":"ask:'$ask'","kind":"ask","ticket":'$ticket',"repo":"arena","text":"#'$ticket' arena  asks: '$title'\n1. Which store?: sqlite (recommended) · files\n2. Who sees it?: me · all (recommended) · none\n3. When?: now · later (recommended)",
"question_list":[{"question":"Which store?","options":["sqlite","files"],"recommend":1},{"question":"Who sees it?","options":["me","all","none"],"recommend":2},{"question":"When?","options":["now","later"],"recommend":2}],
"actions":[{"key":"y","label":"take every recommended","argv":["babylon","call","answer_ask","{\"id\":'$ask',\"choices\":[1,2,2]}"]},{"key":"c","label":"in words","argv":["babylon","answer","'$ask'","--words"],"needs":"words"}]}'
}
board_json <<BOARD
{"tickets":[
{"id":934,"repo":"arena","title":"First","kind":"ticket","status":"doing","priority":"med","blocked_by":[],"checks":[],"ask":{"id":9,"question":"Three things","options":[]}},
{"id":935,"repo":"arena","title":"Second","kind":"ticket","status":"doing","priority":"med","blocked_by":[],"checks":[],"ask":{"id":10,"question":"Other things","options":[]}}],
"backlog":[],
"needs_you":[$(interview 934 9 'Three things'),$(interview 935 10 'Other things')],
"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
BOARD
board_drawn
plan_home
menu p n
key Enter
click ${(z)$(spot '#934  asks')}
check "a card shows one question, whole, with its options numbered" await shows 'question 1 of 3'
check "and its recommended option is marked" see '1 ★ sqlite'
key l
check "l shows the next question" await shows 'question 2 of 3'
check "and its recommended option is marked" see '2 ★ all'
key h
key 2
check "a pick that is not the recommended is counted as changed" await shows '1 changed from recommended'
key Tab Tab
key 1
touch $tmp/down
key Enter
check "an answer babylon does not take is said on the card" see '✗ not sent: babylon: no server'
check "and the card keeps its picks" see '2 changed from recommended'
rm $tmp/down
key Enter
check "⏎ sends every pick, the question left alone as recommended" await last 'call answer_ask {"id":9,"choices":[2,2,1]}'
click ${(z)$(spot '#935  asks')}
await shows '╭─ #935 ─'
key y
check "y sends every recommended at once" await last 'call answer_ask {"id":10,"choices":[1,2,2]}'
