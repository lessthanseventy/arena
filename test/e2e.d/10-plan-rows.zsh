# Enter on a Plan row, its proposals and closing keys, the gate, a stack, babylon's rows and the orchestrator's door.
base_board
look
outer resize-window -t o -x 200 -y 40
zselect -t 200
inner new-session -d -s drill -n d -x 150 -y 30 sh
cp $tmp/run/babylon/board.json $tmp/board.noauto
: >$tmp/babylon
plan_home
touch $tmp/refuse-start
plan_at 7
key Enter
check "⏎ on a repo's ticket babylon refuses to start says why on the foot, Plan still open" see 'babylon: ticke'
rm $tmp/refuse-start
: >$tmp/babylon
key Enter
check "⏎ on a todo row runs babylon start on it" await last 'start 7'
check "and leaves Plan on screen once babylon has started it" holds shows "$plan_up"
plan_at 8
key Enter
check "⏎ on a building row opens the Claude's pane in the middle column" await shows 'esc back   i type   d changes   PgUp PgDn scroll'
check "and the strip is not visited" gone '╭─ 1 one '
inner send-keys -t $one 'seq 1 300 | sed s/^/histline-/' Enter
await shows 'histline-300'
repeat 12 mouse 64 30 12 M
check "the wheel over the Claude's pane in the middle column scrolls its history back" await eval '! shows histline-300'
repeat 12 mouse 65 30 12 M
check "and the wheel down brings the end back" await shows 'histline-300'
key d
check "d turns the column to its ticket's changes" await shows 'esc back   d pane   j k scroll'
key d
key i
check "i types into it" gone 'esc back'
menu p s
await shows 'esc back   i type   d changes   PgUp PgDn scroll'
shut=(${=$(spot ' × ')})
click 10 $(( shut[2] + 3 ))
check "a click inside the Claude's pane in the middle column types into it, as i does" gone 'esc back'
key -l zxqclick
check "and what is typed after it shows in the Claude's prompt" await shows 'zxqclick'
key C-u
await eval '! shows zxqclick'
menu p s
await shows 'esc back   i type   d changes   PgUp PgDn scroll'
key Escape
check "esc among its keys closes it, Plan on screen" await eval '! [[ $(screen) == *"esc back"* ]]'
see "$plan_up"
solo=$(inner display -p -t drill:d '#{pane_id}')
solo_w() { inner display -p -t drill:d '#{window_width}' }
was=$(solo_w)
sed "s/\"\(claimed_by\|pane\)\":\"$one\"/\"\1\":\"$solo\"/g" $tmp/board.noauto >$tmp/run/babylon/board.json
zselect -t 1500
plan_at 8
key Enter
await shows 'esc back   i type   d changes   PgUp PgDn scroll'
check "a Claude of another session opened in the column has its window sized to the column" await eval '(( $(solo_w) != was ))'
key Escape
check "and its window is let go when the column closes" await eval '(( $(solo_w) == was ))'
plan_at 8
key Enter
await shows 'esc back   i type   d changes   PgUp PgDn scroll'
check "opened a second time, its window is sized to the column again" await eval '(( $(solo_w) != was ))'
key Escape
await eval '(( $(solo_w) == was ))'
inner kill-session -t drill
cp $tmp/board.noauto $tmp/run/babylon/board.json
proposal_board() { print -r -- "${$(<$tmp/board.kept)%\}}"',"proposals":[{"id":4,"action":"start","ticket_id":7,"what":"Start #7","why":"Next in line"}],"needs_you":[{"id":"proposal:4","kind":"proposal","ticket":7,"repo":"tlon","text":"P4 Start #7: Next in line","actions":[{"key":"⏎","label":"go","argv":["babylon","go","4"]},{"key":"x","label":"no","argv":["babylon","no","4"]}]}]}' | board_json }
proposal_board
check "Plan's head counts what needs you" see ' ▲ 1'
plan_at 7
: >$tmp/babylon
key Enter
check "⏎ on a row with an open proposal answers it through babylon, not a Claude started" await last 'go 4'
check "and its row says so until babylon's board drops it" see 'going…'
cp $tmp/board.kept $tmp/run/babylon/board.json
gone ' ▲ 1'
proposal_board
await shows ' ▲ 1'
plan_at 7
key k
key x
check "and x on its row in needs you says no to it" await last 'no 4'
cp $tmp/board.kept $tmp/run/babylon/board.json
gone ' ▲ 1'
plan_at 7
: >$tmp/babylon
menu t x
check "> on a todo ticket asks before it closes" see '\? close #7 .*\?  y close · n keep'
key n
check "n keeps it: nothing is asked of babylon" holds eval '[[ -z $(grep -v "^detail " $tmp/babylon) ]]'
menu t x
key y
check "and y closes a ticket still to do" await last 'update 7 --status done'
menu t
check "the menu names the way back" see 'reopen #7 +u'
key u
check "which reopens it, through babylon" await last 'update 7 --status todo'
menu t e
check "e on a todo ticket edits it in the middle column" see 'editing: edit 7'
key Escape
gone 'editing: edit 7'
plan_at 8
key ' '
check "a modal opened from a building row shows its body" see 'the whole of it'
check "and its holder's state" see 'its Claude: '
key Enter
check "and ⏎ in it opens the Claude holding it in the middle column" await shows 'esc back   i type   d changes   PgUp PgDn scroll'
key Escape
plan_at 7
menu b g
check "g on Plan with no gate running says so, and opens nothing" see 'no gate running'
board_json <<'BOARD'
{"tickets":[{"id":21,"repo":"arena","title":"Running","kind":"ticket","status":"review","priority":"med","blocked_by":[],"phase":"reviewing","stage":"reviewing"},{"id":22,"repo":"arena","title":"Waiting","kind":"ticket","status":"review","priority":"med","blocked_by":[],"phase":"gate_queue","stage":"queued"}],"plan":{"now":[{"ticket":21,"repo":"arena","title":"Running","state":"landing","stage":"reviewing","since":"2026-11-24T10:00:00Z"},{"ticket":22,"repo":"arena","title":"Waiting","state":"landing","stage":"queued","place":1,"since":"2026-11-24T10:00:00Z"}],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
BOARD
plan_at 21
see '◆ #21 · arena'
menu b g
check "g on Plan with a run in progress opens the gate's modal on it" see '╭─ gate · #21 '
check "its stages with their marks and times" see '✓ rebase +ok +4s'
check "the failed one's result" see '✗ gate +failed +1m 58s'
check "and its failing output under them" see '│ expected 1, found 0 +│'
check "and what is queued behind it" see 'queued behind it: #22 arena'
check "with its keys in the foot" see '╰─ Tab step ─ L whole log ─ w watch ─ t ticket ─ u bump ─ W withdraw ─ q close'
key Tab
key Tab
key Tab
check "Tab picks the next step, the review's verdict is what scrolls" see '│ needs a test for the empty case +│'
r=$(rowof '✓ rebase'); click $(colof $r rebase) $r
check "a click on a step's row picks it" await shows '▸✓ rebase'
r=$(rowof '✓ review'); click $(colof $r review) $r
check "and on the review's row picks the review" await shows '▸✓ review'
key q
: >$tmp/gate-running
menu b g
check "a gate running shows its live lines, menard's progress as a plain line" await shows '│ compile ok 12s +│'
print '{"progress":true,"unit":"test","result":"ok","done":4,"elapsed_s":40}' >$tmp/gate-live
check "and asks again while it runs, so a later line shows" await shows '│ test ok 40s +│'
rm -f $tmp/gate-running $tmp/gate-live
key u
check "u bumps it through babylon" await last 'bump 21'
key q
key q
key M-b
plan_home
check "the head says what holds the gate slot, and for how long" see 'gate #21 reviewing'
plan_at 22
: >$tmp/babylon
menu t b
check "the Ticket menu's bump on the plan's pick of a queued ticket bumps it, without opening its card" await last 'bump 22'
menu t d
check "its withdraw asks before it withdraws" see 'withdraw #22 Waiting from the'
key n
plan_at 22
key space
check "a queued ticket's card has bump and withdraw in its foot" see 'w withdraw .* u bump'
: >$tmp/babylon
key u
check "u on a queued ticket's card bumps it, through babylon" await last 'bump 22'
key w
check "w asks before it withdraws, and says what is lost" see 'withdraw #22 Waiting from the'
key n
key w
key y
check "and y withdraws it, through babylon" await last 'withdraw 22 --force'
key Escape
key M-b
board_json <<'BOARD'
{"tickets":[{"id":50,"repo":"arena","title":"A stack","kind":"epic","status":"doing","priority":"med","blocked_by":[]},{"id":51,"repo":"arena","title":"First step","kind":"ticket","status":"doing","priority":"med","blocked_by":[],"epic_id":50},{"id":52,"repo":"arena","title":"Second step","kind":"ticket","status":"review","priority":"med","blocked_by":[],"epic_id":50,"stage":"queued"},{"id":53,"repo":"arena","title":"Fixing step","kind":"ticket","status":"todo","priority":"med","blocked_by":[52],"epic_id":50,"labels":["stack-fix"],"body":"the gate went red\nsecond line"}],"plan":{"now":[{"ticket":51,"repo":"arena","title":"First step","state":"building","since":"2026-11-24T10:00:00Z"},{"ticket":52,"repo":"arena","title":"Second step","state":"landing","stage":"queued","place":1,"since":"2026-11-24T10:00:00Z"}],"next":[{"ticket":53,"repo":"arena","title":"Fixing step","waits_on":[{"ticket":52}]}],"goals":[{"epic":50,"title":"A stack","total":3,"landed":0,"stack":"one_session","steps":[{"ticket":51,"state":"building"},{"ticket":52,"state":"landing"},{"ticket":53,"state":"waiting"}]}],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
BOARD
plan_home
board_drawn
key k
key k
key k
key j
check "Making shows a stack as one line of its panel, its steps landed of total" see '▌ A stack .*[0-9]/[0-9] (tickets )?landed'
key Enter
key Enter
check "its steps in the pane below once ⏎ opens the folded stack, one waiting on another" see '#53 +Fixing step +arena +waits on #52'
plan_at 50
key ' '
check "the stack's card says its builder in words" see 'built in one session'
check "its steps in order, numbered with their state" see '1/2 building #51 First step'
check "its fix step apart under fixes, with the first line of its body" see '#53 Fixing step · the gate went red'
key q
board_json <<'BOARD'
{"tickets":[{"id":13,"repo":"babylon","title":"Gatekeeping","kind":"ticket","status":"todo","priority":"med","blocked_by":[]}],"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":1,"follow_ups":0,"by_repo":{"babylon":1}}}}
BOARD
key Tab
key Tab
see 'todo, not next +1'
plan_at 13
key Enter
check "⏎ on a babylon row starts it through babylon" await last 'start 13'
check "and leaves Plan on screen" see "$plan_up"
cp $tmp/board.kept $tmp/run/babylon/board.json
see '#7 +Lights'
plan_at 7
menu p o
key Enter
starting() { [[ -f $tmp/babylon && $(tail -1 $tmp/babylon) == orchestrator ]] }
check "o on Plan opens the drawer, and ⏎ in it starts the orchestrator when it is not running" await starting
key M-h
await in_session alpha
leave "plan rows"
