# The Machine tab: on all or this computer's project only, its units and what waits on you.
look
next_board
plan_home
board_json <<'BOARD'
{"projects":[{"name":"Ficciones","computer":true,"repos":["arena","babylon"]},{"name":"Shop","repos":["tlon"]}],
"tickets":[{"id":7,"repo":"tlon","title":"Lights","kind":"ticket","status":"todo","priority":"med","blocked_by":[]}],
"needs_you":[{"id":"skew:babylon","kind":"skew","repo":"babylon","text":"◇ babylon: babylon.service runs the build from before its install 9m ago",
"actions":[{"key":"⏎","label":"restart","argv":["babylon","restart-unit","babylon"]}]},
{"id":"restart-pending","kind":"human","repo":"babylon","text":"↻ restart pending: holding new gates until #12 finishes","status":true,"actions":[]},
{"id":"restart:5","kind":"human","ticket":12,"repo":"arena","text":"↻ restart 1 thing\narena (arena, #12's change)",
"actions":[{"key":"⏎","label":"restart now","argv":["babylon","restart","5"]}]}],
"machine":{"temp":97,"slots":{"allowed":2,"of":4,"cut_for":"heat"},"units":[
{"repo":"arena","unit":null,"active":null,"since":null,"failed":null,"build":"6f2f6c116ffe501f","main":"6f2f6c116ffe501f"},
{"repo":"babylon","unit":"babylon.service","active":"active","since":null,"failed":false,"build":"2f1c0aa9e8f4de0c","main":"31a0ce9f9e8f4de0"},
{"repo":"ficciones","unit":"astal-shell.service","active":"failed","since":null,"failed":true,"build":"ee64c455267eec1a","main":"ee64c455267eec1a"}]},
"plan":{"now":[],"next":[{"ticket":7,"repo":"tlon","title":"Lights","why":"the light switch","set_by":"orchestrator","waits_on":[]}],
"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
BOARD
check "on all, the tabs end in Machine" await shows 'Lately ─ Machine ─'

key BTab BTab
check "shift-Tab from Want goes round to Machine: its heat and slots on the head line" see 'heat 97° · slots 2 of 4 \(cut for heat\)'
check "the units panel, a row a repo, one that restarts itself saying so" see '▌ arena +restarts itself'
check "a unit on an old build names its sha against main" see 'babylon.service +active +2f1c0aa ≠ main'
check "a failed unit says so in words" see 'astal-shell.service +✗ failed'
check "the waiting panel counts each kind" see 'old build +1'
check "a unit's line is under the panels, the bottom pane following the pick" see '╭─ arena ─'
key j
check "j picks the next unit, the pane showing it and what of its repo waits" see 'babylon: babylon.service runs the build'
key l
check "l moves to the waiting panel, on the same row" see '╭─ restart · 1 ─'
check "a restart waiting on you is counted, babylon's own pending restart not" see 'restart +1 │'
key k
check "an empty line's pane says nothing" see '│ nothing +│'
key j j
check "j to old build, its item below" see '╭─ old build · 1 ─'
key Enter
check "⏎ goes into the line, its row picked" see '▌.*babylon: babylon.service runs the build'
: >$tmp/babylon
key Enter
check "⏎ on an old-build row does its own action" await last 'restart-unit babylon'
key h k
check "the restart line holds the restart's item" see '↻ arena +restart 1 thing'
key Enter Enter
check "⏎ on a restart row does its own action" await last 'restart 5'
key h h
check "h comes back out, then to the units panel, on the same row" see '╭─ babylon ─'
click ${(z)$(spot 'ficciones  astal-shell')}
check "a click on a unit picks it" await shows '╭─ ficciones ─'
check "the actions panel lists the shared list, a key by each" await shows 'S +home:switch'
check "an action with no key is a row to click" see '· +hypr:check'
check "the foot offers the action keys" see 'S home:switch'
check "an action's key is taken from its id" see 'F +failed unit.s journal'
key R
check "r asks before it restarts the shell" see 'run restart shell\?'
key n
ran_nothing() { ! grep -q '^run' $tmp/machine-action }
check "n runs nothing" ran_nothing
key R y
check "y runs it, the pane named for it while it runs" see '╭─ restart shell · running ─'
check "its output streams into the pane" see 'restarting the shell'
key R
check "a busy action says so" see 'restart shell is running'
check "it ends with ok" await shows '╭─ restart shell · ok ─'
check "an ok run marks its row" see '✓'
key F
check "a log runs with no question" await shows '╭─ failed unit.s journal · ok ─'
check "and says what it printed" see 'no failed unit'
click ${(z)$(spot 'home:switch')}
check "a click on an action asks the same" see 'run home:switch\?'
key y
check "a failed run says so with its last lines" await shows '╭─ home:switch · failed ─'
check "its output is in the pane" see 'bar: build failed'
check "its row is marked failed" see '✗'
check "the machine-action it ran was the list's" grep -q '^run switch' $tmp/machine-action
key Tab
check "Tab from Machine goes round to Want" see 'ideas, not yet steps'
menu v r
see 'Ficciones'
key j
key Enter
check "on this computer's project the tab stays" await shows '◆ Ficciones ▾'
shows 'Lately ─ Machine ─' || fail "the Machine tab is on the computer's project"
menu v r
key j j
key Enter
check "on another project there are four tabs again" await shows '◆ Shop ▾'
gone 'Lately ─ Machine'
