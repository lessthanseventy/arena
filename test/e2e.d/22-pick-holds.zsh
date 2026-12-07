# A ticket picked on Plan keeps its layout, the card open over it or the summary beside it, through
# board refreshes with no key: the board changes under the pick and nothing it does shows.
plain
outer resize-window -t o -x 121 -y 24
pick_board() {
  board_json <<BOARD
{"tickets":[{"id":696,"repo":"babylon","title":"A review in the queue","kind":"ticket","status":"review","priority":"high","blocked_by":[],"stage":"$1"},
{"id":702,"repo":"arena","title":"Another one","kind":"ticket","status":"todo","priority":"med","blocked_by":[]}],
"plan":{"now":[{"ticket":696,"repo":"babylon","title":"A review in the queue","state":"landing","stage":"$1","place":$3,"since":"2026-11-24T10:00:00Z"}],"next":[{"ticket":702,"repo":"arena","title":"Another one","why":"later","set_by":"orchestrator-$2","waits_on":[]}],
"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
BOARD
}
# The row's age ticks (1h05 each minute, 9d each day, since the board's `since` is real time ago);
# only the layout is compared.
still() { settled | sed -E 's/\b[0-9]+(h[0-9]+|d)\b//g' }
# the board drawn is the same screen as the one held; what moved is said before the FAIL's screen
same() {
  local now=$(still)
  [[ $now == "$1" ]] && return 0
  diff <(print -r -- "$1") <(print -r -- "$now") | sed 's/^/      ~ /'
  return 1
}
pick_board queued 700 1
board_drawn
plan_at 696
key ' '
check "a picked ticket's card opens with its foot" await shows 'withdraw.*bump'
see 'the whole of it'
card=$(still)
refreshed() {
  local n
  for n in 2 3 4; do
    pick_board queued $((700 + n)) 1
    board_drawn || return 1
    same "$card" || return 1
  done
}
check "the open card holds still across three board refreshes with no key" refreshed
pick_board gate 700 1
board_drawn
check "and when the ticket's stage moves under it" await shows 'gate'
check "the card is still open" shows 'withdraw'
key Escape
gone 'withdraw.*bump'
pick_board queued 700 1
board_drawn
summary=$(still)
refreshed_summary() {
  local n
  for n in 2 3 4; do
    pick_board queued $((700 + n)) 1
    board_drawn || return 1
    same "$summary" || return 1
  done
}
check "a pick with no card open draws the same screen across three refreshes" refreshed_summary
check "and opens no card" eval '! screen | grep -q "withdraw.*bump"'
