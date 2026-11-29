# Enter on a Plan row, its proposals and closing keys, the gate, a stack, babylon's rows and the orchestrator's door.
base_board
look
outer resize-window -t o -x 200 -y 40
zselect -t 200
plan_up='◆ (board|no goal)'
inner new-session -d -s drill -n d -x 150 -y 30 sh
cp $tmp/run/babylon/board.json $tmp/board.noauto
: >$tmp/babylon
plan_home
touch $tmp/refuse-start
plan_at 7
key Enter
check "⏎ on a no goal row babylon refuses to start says why on the foot, Plan still open" see 'babylon: ticke'
rm $tmp/refuse-start
inner new-session -d -s drill -n d -x 150 -y 30 sh
cp $tmp/run/babylon/board.json $tmp/board.noauto
: >$tmp/babylon
key Enter
check "⏎ on a free todo row runs babylon start on it" await last 'start 7'
await eval '[[ -e $tmp/run/babylon/refused-start ]]'
await eval '[[ ! -e $tmp/run/babylon/refused-start ]]'
check "and leaves Doing on screen once babylon has started it" see "$plan_up"
plan_at 8
key Enter
check "⏎ on a building row opens the Claude's pane in the middle column" await shows 'NORMAL  esc back   i type   d changes   PgUp PgDn scroll'
check "and the strip is not visited" gone '╭─ 1 one '
key d
check "d turns the column to its ticket's changes" await shows 'NORMAL  esc back   d pane   j k scroll'
key d
key i
check "i types into it" await shows 'INSERT  ctrl\+space normal'
key C-Space
await shows 'NORMAL  esc back   i type   d changes   PgUp PgDn scroll'
shut=(${=$(spot ' × ')})
click 10 $(( shut[2] + 3 ))
check "a click inside the Claude's pane in the middle column types into it, as i does" await shows 'INSERT  ctrl\+space normal'
key -l zxqclick
check "and what is typed after it shows in the Claude's prompt" await shows 'zxqclick'
key C-u
await eval '! shows zxqclick'
key C-Space
await shows 'NORMAL  esc back   i type   d changes   PgUp PgDn scroll'
key Escape
check "esc in normal mode closes it, Doing on screen" await eval '! [[ $(screen) == *"esc back"* ]]'
see "$plan_up"
solo=$(inner display -p -t drill:d '#{pane_id}')
solo_w() { inner display -p -t drill:d '#{window_width}' }
was=$(solo_w)
sed "s/\"\(claimed_by\|pane\)\":\"$one\"/\"\1\":\"$solo\"/g" $tmp/board.noauto >$tmp/run/babylon/board.json
zselect -t 1500
plan_at 8
key Enter
await shows 'NORMAL  esc back   i type   d changes   PgUp PgDn scroll'
check "a Claude of another session opened in the column has its window sized to the column" await eval '(( $(solo_w) != was ))'
key Escape
check "and its window is let go when the column closes" await eval '(( $(solo_w) == was ))'
plan_at 8
key Enter
await shows 'NORMAL  esc back   i type   d changes   PgUp PgDn scroll'
check "opened a second time, its window is sized to the column again" await eval '(( $(solo_w) != was ))'
key Escape
await eval '(( $(solo_w) == was ))'
inner kill-session -t drill
cp $tmp/board.noauto $tmp/run/babylon/board.json
print -r -- "${$(<$tmp/board.kept)%\}}"',"proposals":[{"id":4,"action":"start","ticket_id":7,"what":"Start #7","why":"Next in line"}],"needs_you":[{"id":"proposal:4","kind":"proposal","ticket":7,"repo":"tlon","text":"P4 Start #7: Next in line","actions":[{"key":"⏎","label":"go","argv":["babylon","go","4"]},{"key":"x","label":"no","argv":["babylon","no","4"]}]}]}' >$tmp/run/babylon/board.json
check "Plan's head counts what needs you" see ' ▲ 1'
plan_at 7
inner new-session -d -s drill -n d -x 150 -y 30 sh
cp $tmp/run/babylon/board.json $tmp/board.noauto
: >$tmp/babylon
key Enter
check "⏎ on a row with an open proposal answers it through babylon, not a Claude started" await last 'go 4'
plan_at 7
key x
check "and x on it says no to it" await last 'no 4'
cp $tmp/board.kept $tmp/run/babylon/board.json
gone ' ▲ 1'
plan_at 7
inner new-session -d -s drill -n d -x 150 -y 30 sh
cp $tmp/run/babylon/board.json $tmp/board.noauto
: >$tmp/babylon
key '>'
check "> on a no goal row closes a ticket still to do" await last 'update 7 --status done'
key e
check "e on a no goal row edits it in the middle column" see 'editing: edit 7'
key Escape
gone 'editing: edit 7'
plan_at 8
key ' '
check "a modal opened from a building row shows its body" see 'the whole of it'
check "and its holder's state" see 'its Claude: '
key Enter
check "and ⏎ in it opens the Claude holding it in the middle column" await shows 'NORMAL  esc back   i type   d changes   PgUp PgDn scroll'
key Escape
inner new-session -d -s babylon-gate -n gate sh
plan_at 7
key g
check "g on Plan shows the gate" see '╭─ 1 gate '
plan_home
print -r -- '{"tickets":[{"id":21,"repo":"arena","title":"Running","kind":"ticket","status":"review","priority":"med","blocked_by":[],"stage":"reviewing"},{"id":22,"repo":"arena","title":"Waiting","kind":"ticket","status":"review","priority":"med","blocked_by":[],"stage":"queued"}],"plan":{"now":[{"ticket":21,"repo":"arena","title":"Running","state":"landing","stage":"reviewing","since":"2026-11-24T10:00:00Z"},{"ticket":22,"repo":"arena","title":"Waiting","state":"landing","stage":"queued","place":1,"since":"2026-11-24T10:00:00Z"}],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}' >$tmp/run/babylon/board.json
see '#21 +Running'
plan_at 21
key g
check "g on Plan with a run in progress opens the gate's modal on it" see '╭─ gate · #21 '
check "its stages with their marks and times" see '✓ rebase +ok +4s'
check "the failed one's result" see '✗ gate +failed +1m 58s'
check "and its failing output under them" see '│ expected 1, found 0 +│'
check "and what is queued behind it" see 'queued behind it: #22 arena'
check "with its keys in the foot" see '╰─ L whole log ─ t ticket ─ u bump ─ W withdraw ─ q close'
key u
check "u bumps it through babylon" await last 'bump 21'
key q
key q
print -r -- '{"tickets":[{"id":50,"repo":"arena","title":"A stack","kind":"epic","status":"doing","priority":"med","blocked_by":[]},{"id":51,"repo":"arena","title":"First step","kind":"ticket","status":"doing","priority":"med","blocked_by":[],"epic_id":50},{"id":52,"repo":"arena","title":"Second step","kind":"ticket","status":"review","priority":"med","blocked_by":[],"epic_id":50,"stage":"queued"},{"id":53,"repo":"arena","title":"Fixing step","kind":"ticket","status":"todo","priority":"med","blocked_by":[52],"epic_id":50,"labels":["stack-fix"],"body":"the gate went red\nsecond line"}],"plan":{"now":[{"ticket":51,"repo":"arena","title":"First step","state":"building","since":"2026-11-24T10:00:00Z"},{"ticket":52,"repo":"arena","title":"Second step","state":"landing","stage":"queued","place":1,"since":"2026-11-24T10:00:00Z"}],"next":[{"ticket":53,"repo":"arena","title":"Fixing step","waits_on":[{"ticket":52}]}],"goals":[{"epic":50,"title":"A stack","total":3,"landed":0,"stack":"one_session","steps":[{"ticket":51,"state":"building"},{"ticket":52,"state":"landing"},{"ticket":53,"state":"waiting"}]}],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}' >$tmp/run/babylon/board.json
plan_home
check "Doing shows a stack as one row, its state word counting its steps" see 'building 1/3'
check "its steps under it, a fix step marked" see '#53 .*fix'
plan_at 51
key k
key z
check "z on the stack row folds its steps away" gone '#51'
key z
check "and z again lists them" see '#51'
key Tab
check "Planning shows the stack as one block: its mark, id and builder" see '▣ #50 +one session'
check "its steps numbered, a fix step marked" see '3/3 fix'
plan_at 50
key Enter
check "the stack's card says its builder in words" see 'built in one session'
check "its steps in order, numbered with their state" see '1/2 building #51 First step'
check "its fix step apart under fixes, with the first line of its body" see '#53 Fixing step · the gate went red'
key q
key Tab
print -r -- '{"tickets":[{"id":13,"repo":"babylon","title":"Gatekeeping","kind":"ticket","status":"todo","priority":"med","blocked_by":[]}],"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":1,"follow_ups":0,"by_repo":{"babylon":1}}}}' >$tmp/run/babylon/board.json
key Tab
see 'Gatekeeping'
plan_at 13
key Enter
check "⏎ on a babylon row starts it through babylon" await last 'start 13'
check "and leaves Plan on screen" see "$plan_up"
cp $tmp/board.kept $tmp/run/babylon/board.json
see '#7 Lights'
plan_at 7
key o
key Enter
starting() { [[ -f $tmp/babylon && $(tail -1 $tmp/babylon) == orchestrator ]] }
check "o on Plan opens the drawer, and ⏎ in it starts the orchestrator when it is not running" await starting
key M-h
inner kill-session -t '=orchestrator'
inner kill-session -t '=babylon-gate'
await in_session alpha
leave "plan rows"
