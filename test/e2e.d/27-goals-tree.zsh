# Making's goals panel is a tree: a parent goal over its child goals as indented rows, a leaf in its repo's colour, each ticket counted once.
plain
outer resize-window -t o -x 200 -y 40
board_json <<'BOARD'
{"tickets":[
{"id":810,"repo":"arena","title":"Lanes","kind":"epic","status":"doing","priority":"med","blocked_by":[]},
{"id":811,"repo":"arena","title":"Lanes in arena","kind":"epic","status":"doing","priority":"med","blocked_by":[],"epic_id":810},
{"id":812,"repo":"babylon","title":"Lanes in babylon","kind":"epic","status":"doing","priority":"med","blocked_by":[],"epic_id":810},
{"id":821,"repo":"arena","title":"Draw the lanes","kind":"ticket","status":"doing","priority":"med","blocked_by":[],"phase":"building","epic_id":811},
{"id":822,"repo":"babylon","title":"Send the lanes","kind":"ticket","status":"todo","priority":"med","blocked_by":[],"epic_id":812}],
"backlog":[],
"plan":{"now":[{"ticket":821,"repo":"arena","title":"Draw the lanes","state":"building","since":"2026-11-24T10:00:00Z"}],
"next":[{"ticket":822,"repo":"babylon","title":"Send the lanes","why":"","set_by":"orchestrator","waits_on":[]}],
"goals":[{"epic":810,"title":"Lanes","goal":null,"children":[811,812],"repo":null,"total":2,"landed":0,"steps":[{"ticket":821,"state":"building"},{"ticket":822,"state":"next"}]},
{"epic":811,"title":"Lanes in arena","goal":810,"children":[],"repo":"arena","total":1,"landed":0,"steps":[{"ticket":821,"state":"building"}]},
{"epic":812,"title":"Lanes in babylon","goal":810,"children":[],"repo":"babylon","total":1,"landed":0,"steps":[{"ticket":822,"state":"next"}]}],
"ideas":[],"made":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
BOARD
board_drawn
plan_home
see 'for what'
check "a parent goal's line has its child goals under it, indented" see '▾ Lanes .*0/2 (tickets )?landed'
see '│    Lanes in arena .*0/1 '
see '│    Lanes in babylon +0/1'
check "the head over the panels names top-level goals only" gone 'Lanes 0/2 · Lanes in arena'
check "everything counts each ticket once" see 'everything · 2 open · 0 landed today'
key j
check "the foot says z folds a parent line" see 'z fold'
key z
check "z folds a parent over its children" see '▸ Lanes .*0/2 (tickets )?landed'
gone '│    Lanes in arena .*0/1 '
key z
check "and z opens it again" see '▾ Lanes .*0/2 (tickets )?landed'
see '│    Lanes in arena .*0/1 '
check "a parent line carries a chip per repo under it with its landed and total" see '▎.+0/ 1.+▎.+0/ 1.+0/2 (tickets )?landed'
