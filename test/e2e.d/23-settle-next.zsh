# Settling the need whose card is open: the next need's card opens; with none left the plan is back
# on the tab, thing and row it was on before its pick went onto the needs, with no card open.
plain
outer resize-window -t o -x 121 -y 40
settle_board() {
  local tries needs=
  [[ $1 == *934* ]] && tries+='{"id":934,"repo":"arena","title":"First","kind":"ticket","status":"try","stage":"landed","priority":"med","blocked_by":[],"checks":[{"n":1,"text":"first check","result":null}]},' needs+='{"id":"try:934","kind":"try","ticket":934,"repo":"arena","text":"#934 arena  First","since":"2026-11-24T10:00:00Z","steps":[{"n":1,"text":"first check","result":null,"actions":[{"key":"y","label":"✓","argv":["babylon","tried","934","1","ok"]}]}],"actions":[]},'
  [[ $1 == *935* ]] && tries+='{"id":935,"repo":"arena","title":"Second","kind":"ticket","status":"try","stage":"landed","priority":"med","blocked_by":[],"checks":[{"n":1,"text":"second check","result":null}]},' needs+='{"id":"try:935","kind":"try","ticket":935,"repo":"arena","text":"#935 arena  Second","since":"2026-11-24T10:00:00Z","steps":[{"n":1,"text":"second check","result":null,"actions":[{"key":"y","label":"✓","argv":["babylon","tried","935","1","ok"]}]}],"actions":[]},'
  board_json <<BOARD
{"tickets":[${tries}{"id":700,"repo":"arena","title":"Another one","kind":"ticket","status":"todo","priority":"med","blocked_by":[]}],
"backlog":[{"id":12,"repo":"arena","title":"Someday","kind":"ticket","status":"backlog","priority":"med","blocked_by":[]}],
"needs_you":[${needs%,}],
"plan":{"now":[],"next":[{"ticket":700,"repo":"arena","title":"Another one","why":"later","set_by":"orchestrator","waits_on":[]}],
"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
BOARD
}
settle_board 934+935
board_drawn
plan_home
check "Making is shown, its needs-you line picked by default" await shows "▌ needs you"
key j
check "a row below it is picked" see "▌ up next"
menu p n
key Enter
key j
key Enter
check "⏎ on a need opens its card" await shows '╭─ #935 '
settle_board 934
board_drawn
check "settling it opens the next need's card" await shows '╭─ #934 '
check "and not the settled ticket's" gone '╭─ #935 '
settle_board none
board_drawn
check "settling the last closes the card" await gone '╭─ #934 '
check "and the plan stays on the needs-you line it went to, with no card open" await shows "▌ needs you"
settle_board 934+935
board_drawn
click ${(z)$(spot "Making")}
check "Tab shows Making" await shows 'where it is'
key l
key j j j j j j
check "Making's installing, the last line of where it is, is picked" await shows '▌ installing'
menu p n
key Enter
click ${(z)$(spot "#934  First")}
check "a second click on a need in Making's needs-you list opens its card" await shows '╭─ #934 '
settle_board 935
board_drawn
check "settling it opens the next need's card" await shows '╭─ #935 '
settle_board none
board_drawn
check "settling the last closes the card" await gone '╭─ #935 '
check "and Making stays on the needs-you line it went to" await shows "▌ needs you"
