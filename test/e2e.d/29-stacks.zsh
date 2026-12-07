# A stack is first class: one row in Making that folds out its steps, its rollup in the card beside it, its review pane with a comment, no Lately tab, and Want opening an interview one question at a time.
plain
outer resize-window -t o -x 270 -y 40
# $1 is needs_you's items, $2 more tickets (each led by a comma), $3 the plan's ideas
stacks_board() {
  board_json <<BOARD
{"tickets":[
{"id":600,"repo":"arena","title":"Ship the lanes","kind":"epic","status":"doing","priority":"med","blocked_by":[]},
{"id":701,"repo":"arena","title":"First building","kind":"ticket","status":"doing","priority":"med","blocked_by":[],"phase":"building","epic_id":600},
{"id":704,"repo":"arena","title":"Wire the lanes","kind":"ticket","status":"todo","priority":"med","blocked_by":[701],"epic_id":600},
{"id":705,"repo":"arena","title":"Name the lanes","kind":"ticket","status":"done","priority":"med","blocked_by":[],"epic_id":600}$2],
"backlog":[{"id":4,"repo":"arena","title":"Garden idea","kind":"epic","status":"backlog","priority":"med","blocked_by":[]}],
"needs_you":[$1],
"plan":{"now":[{"ticket":701,"repo":"arena","title":"First building","state":"building","since":"2026-11-24T10:00:00Z"}],"next":[],
"goals":[{"epic":600,"title":"Ship the lanes","stack":"one_session","land":"together","total":3,"landed":1,"steps":[{"ticket":701,"state":"building"},{"ticket":704,"state":"waiting","waits_on":[{"ticket":701}]},{"ticket":705,"state":"landed"}]}],
"ideas":[$3],"made":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
BOARD
}
plan_ticket=',{"id":6,"repo":"arena","kind":"ticket","title":"plan garden","status":"doing","priority":"med","blocked_by":[],"labels":["plan"],"claimed_by":"%2","branch":"t6","ask":{"id":9,"question":"Which way?","options":[]}}'
interview_ask='{"id":"ask:9","kind":"ask","ticket":6,"repo":"arena","text":"#4 arena  asks: Which way?\n1. Which store?: sqlite (recommended) · files\n2. Who sees it?: me · all (recommended)\n3. When?: now · later (recommended)",
"question_list":[{"question":"Which store?","options":["sqlite","files"],"recommend":1},{"question":"Who sees it?","options":["me","all"],"recommend":2},{"question":"When?","options":["now","later"],"recommend":2}],
"actions":[{"key":"y","label":"take every recommended","argv":["babylon","call","answer_ask","{\"id\":9,\"choices\":[1,2,2]}"]}]}'
planning_idea='{"epic":4,"title":"Garden idea","state":"planning","plan_ticket":6,"pane":"%2","asks":1}'
stacks_board '' '' ''
board_drawn
plan_home
check "the tabs are Want, Making and Made: Lately is gone" await shows '─ Making ─ Made ─'
gone 'Lately'
key h j
check "a stack is one row: ▣ its number, a pip a step, landed of steps" await shows '▣ #600 Ship the lanes +.*[●◐◒○]+ +1/3'
check "and its steps are not rows of their own" gone '#704 Wire'
key Enter
check "a stack's rollup, beside its row, has a row for each step" await shows '○ #704 Wire the lanes +waits on #701'
key Enter
check "⏎ on the stack's row folds its steps out under it" await shows '▾ ▣ #600'
key l
check "l goes to the review pane, which reads the stack's comment by file" await shows 'review.ex:42'
see 'guard the empty run'
key h Escape
stacks_board "$interview_ask" "$plan_ticket" "$planning_idea"
click ${(z)"$(spot ' Want ')"}
check "Want lists the planning ask in its plans with you" await shows '╭─ plans with you'
click ${(z)"$(spot '#6 plan garden')"}
await shows '⏎ its card'
key Enter
check "⏎ opens the plan ticket's interview one question at a time" await shows 'question 1 of 3'
key Space
check "space closes it" gone 'question 1 of 3'
key Space
check "and space opens it again" await shows 'question 1 of 3'
