# An answered ask on a ticket's card: one line, and R then R has babylon reopen it; babylon's refusal is said on the card.
plain
outer resize-window -t o -x 121 -y 40
reopen_board() {
  board_json <<BOARD
{"tickets":[
{"id":934,"repo":"arena","title":"First","kind":"ticket","status":"try","stage":"landed","priority":"med","blocked_by":[],"checks":[{"n":1,"text":"first check","result":null}],"answered_asks":[{"id":7,"heading":"Ship it?","answer":"yes","answered_at":"2026-12-03T10:00:00Z","reopen":true}]},
{"id":935,"repo":"arena","title":"Second","kind":"ticket","status":"try","stage":"landed","priority":"med","blocked_by":[],"checks":[{"n":1,"text":"second check","result":null}],"answered_asks":[{"id":88,"heading":"Which way?","answer":"left","answered_at":"2026-12-03T10:00:00Z","reopen":true},{"id":9,"heading":"Which colour?","answer":"red","answered_at":"2026-12-03T09:30:00Z","reopen":true},{"id":5,"heading":"Old one","answer":"no","answered_at":"2026-12-03T09:00:00Z","reopen":"the plan is adopted"}]}],
"backlog":[],
"needs_you":[
{"id":"try:934","kind":"try","ticket":934,"repo":"arena","text":"#934 arena  First","since":"2026-11-24T10:00:00Z","steps":[{"n":1,"text":"first check","result":null,"actions":[{"key":"y","label":"✓","argv":["babylon","tried","934","1","ok"]}]}],"actions":[]},
{"id":"try:935","kind":"try","ticket":935,"repo":"arena","text":"#935 arena  Second","since":"2026-11-24T10:00:00Z","steps":[{"n":1,"text":"second check","result":null,"actions":[{"key":"y","label":"✓","argv":["babylon","tried","935","1","ok"]}]}],"actions":[]}],
"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
BOARD
}
reopen_board
board_drawn
plan_home
menu p n
key Enter
click ${(z)$(spot '#934  First')}
check "a card shows its reopenable answered ask" await shows 'R ✓ asked #7 Ship it.: yes'
check "and its R reopen ask button" see 'R reopen ask'
key R
check "R asks first" await shows 'reopen ask #7. R again'
check "and sends nothing" holds eval '! last "reopen-ask 7"'
key R
check "R again has babylon reopen that ask" await last 'reopen-ask 7'
key Escape
click ${(z)$(spot '#935  Second')}
await shows '▌ ▲ #935'
click ${(z)$(spot '#935  Second')}
check "an ask babylon would refuse is not offered" gone 'Old one'
key R R
check "babylon's refusal is said on the card" await shows 'not reopened: babylon: ask 88 cannot be reopened'
check "an older answered ask is listed with its own key" see 'E ✓ asked #9 Which colour'
key E E
check "its key reaches it: E E reopens that ask" await last 'reopen-ask 9'
