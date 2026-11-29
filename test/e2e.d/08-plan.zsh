# Plan drives what the board drove: the tickets, their modals, the keys on a row, the orchestrator's column beside it.
# Workbench's look (a palette) gives Plan its windows and rows for no goal; the plain look keeps what the typing
# races need, the column's lit state.
one=$(inner display -p -t alpha:one '#{pane_id}')
inner new-session -d -s drill -n d -x 150 -y 30 sh
mkdir -p $tmp/run/babylon $tmp/.config/ficciones/theme
print -r -- '{"tickets":[{"id":7,"repo":"tlon","title":"Lights","kind":"ticket","status":"todo","priority":"med","blocked_by":[],"stage":"failed",'\
'"stage_note":"the review sent it back: the first reason runs long enough to need a second row in the box, and\nthe last words of it are never cut off",'\
'"ask":{"id":5,"question":"Which colour?","options":["red","blue"]}},'\
'{"id":8,"repo":"arena","title":"Board of the lanes","kind":"ticket","status":"doing","priority":"high","claimed_by":"'$one'",'\
'"claimed_at":"'$(date -u +%Y-%m-%dT%H:%M:%SZ)'","blocked_by":[7]},'\
'{"id":11,"repo":"arena","title":"Handed in","kind":"ticket","status":"review","priority":"med","claimed_by":"'$one'",'\
'"claimed_at":"'$(date -u +%Y-%m-%dT%H:%M:%SZ)'","blocked_by":[],"stage":"queued"}],'\
'"backlog":[{"id":12,"repo":"arena","title":"Someday","kind":"ticket","status":"backlog","priority":"med","blocked_by":[]}],'\
'"plan":{"now":[{"ticket":8,"repo":"arena","title":"Board of the lanes","state":"building","since":"2026-11-24T10:00:00Z","pane":"'$one'"},'\
'{"ticket":11,"repo":"arena","title":"Handed in","state":"landing","stage":"queued","place":1,"since":"2026-11-24T10:00:00Z"}],'\
'"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":1,"follow_ups":0,"by_repo":{"tlon":1}}}}' \
  >$tmp/run/babylon/board.json
cp $tmp/run/babylon/board.json $tmp/board.kept
for name in AMBER VIOLET AMBERDIM EMBERDIM INK DIM GREY SURFACE0 SURFACE2 SURFACE3 SURFACE4 BG CYAN MOSS PINK RED; do print -r -- "PALETTE_$name=#808080"; done >$tmp/.config/ficciones/theme/palette.sh
outer resize-window -t o -x 200 -y 40
zselect -t 300
normal
key b
see '2 moving'
key M-b
gone '2 moving'
last() { [[ -f $tmp/babylon && $(tail -1 $tmp/babylon) == $1 ]] }
outer resize-window -t o -x 200 -y 40
zselect -t 100
$bin -L $in plan 7
see "no goal"
: >$tmp/babylon
key ' '
check "a ticket's modal opened from a no goal row shows the question and its options by number" see '2 blue'
key 2
checked() { [[ -f $tmp/babylon && $(tail -1 $tmp/babylon) == 'answer 5 2' ]] }
check "and a number answers it through babylon" await checked
check "and closes it" gone '2 blue'
touch $tmp/refuse
key ' '
key 1
refused() { [[ -f $tmp/notified && $(<$tmp/notified) == *'babylon: no session to answer'* ]] }
check "and an answer babylon refuses says why" await refused
rm $tmp/refuse
rowof() { screen | grep -n -m1 -- "$1" | cut -d: -f1 }
key ' '
check "space on a row and o show the picked ticket's whole ticket, as babylon tells it" see 'the whole of it'
check "with its close button in the foot" see 'q close'
check "and a send-back's reason whole in it, on as many rows as it takes" see 'last words of it are never cut off'
key j j j j j
check "and j scrolls it no further than its last line" see 'the whole of it'
key Escape
check "Escape puts it away" gone 'the whole of it'
key ' '
see 'the whole of it'
key q
check "q closes it too" gone 'the whole of it'
nofile() { [[ -z $(print -l $tmp/run/babylon/detail-*-7.txt(N)) ]] }
check "leaving no file of it behind" await nofile
close_at() { local l=$(settled | grep -m1 "q close"); print $(( ${#${l%%q close*}} + 1 )) $(settled | grep -n -m1 "q close" | cut -d: -f1) }
key ' '
see 'the whole of it'
mouse 0 ${(z)$(close_at)} M
check "a click on the modal's close button puts it away" gone 'the whole of it'
key ' '
see 'the whole of it'
foot_at=(${(z)$(close_at)})
mouse 0 $(( foot_at[1] - 20 )) $(( foot_at[2] - 3 )) M
check "a click inside the modal leaves it open" eval 'settled | grep -qE "the whole of it"'
mouse 0 70 39 M
check "and a click outside it closes it" gone 'the whole of it'
$bin -L $in plan 7
check "arena plan and a ticket's id, run elsewhere, opens Plan with the pick on it" see 'no goal'
check "so that its row is open in place" see '⏎ start'
key ' '
see 'the whole of it'
arena_pid=$(pgrep -x -P $(outer display -p -t o '#{pane_pid}') arena)
kill -STOP $arena_pid
key Escape
$bin -L $in plan 8
zselect -t 10
kill -CONT $arena_pid
zselect -t 10
check "an Escape typed before arena plan moved the pick put the modal away, not Plan after" gone 'the whole of it'
key ' '
check "and the pick is on the new ticket" see '⏎ go'
key ' '
outer resize-window -t o -x 121 -y 24
two=$(inner list-panes -s -t alpha -F '#{pane_id}' | sed -n 2p)
$bin -L $in show $two
check "arena show and a pane opens it in the middle column" await shows '(doing|planning) › (renamed|two)'
key Escape
$bin -L $in plan 7
see 'no goal'
$bin -L $in show $two
check "and a show with Plan open opens it in the column too" await shows '(doing|planning) › (renamed|two)'
key Escape
key Escape
gone 'no goal'
shows '^NORMAL' || key C-Space
see '^NORMAL'
key -l '#'
key -l 7
key Enter
check "# in normal mode and a ticket's number open that ticket's modal over Plan" see 'the whole of it'
key Escape
check "Esc puts the modal away" gone 'the whole of it'
zselect -t 10
key Escape
check "and Plan" gone 'no goal'
outer resize-window -t o -x 200 -y 40
zselect -t 200
last() { [[ -f $tmp/babylon && $(tail -1 $tmp/babylon) == $1 ]] }
$bin -L $in plan 7
see 'no goal'
key /
key -l zzz
check "/ opens a find line on Plan, the typing in it" see '/ zzz'
key BSpace BSpace BSpace
key -l TLON
key Enter
check "Enter keeps the find and gives Plan its keys" see '/ TLON'
key Escape
check "Escape clears it" gone '/ TLON'
key -l 'qecho dropped-after-q'
zselect -t 100
key -l 'echo kept-after-q'
kept_after_plan() { inner capture-pane -p -t alpha | grep -qF 'echo kept-after-q' }
check "what is typed in the read after the one closing Plan is the pane's" await kept_after_plan
dropped_after_plan() { ! inner capture-pane -p -t alpha | grep -qF 'dropped-after-q' }
check "and what is typed in the same read as the q closing Plan is dropped" dropped_after_plan
key C-u
$bin -L $in plan 7
zselect -t 100
key p
check "p raises the picked row's priority through babylon" await last 'update 7 --priority high'
key w
check "w on a no goal row asks its why at the foot" see '❯ +⏎ save  esc drop'
key Escape
check "and Escape drops it" gone '⏎ save  esc drop'
key w
key -l 'the lights'
key Enter
check "its why puts the ticket at the bottom of next, through babylon" await last 'next 7 --why the lights'
key W
check "and W at its top" await last 'next 7 --at 1'
folded_file=$tmp/.local/state/arena/folded
$bin -L $in plan 7
zselect -t 200
key k
key Enter
check "⏎ on a repo's chip folds its rows" gone '#7 Lights'
check "and the fold is kept with the repo folds" await eval 'grep -qx tlon $folded_file'
key Z
check "Z on the chip opens only that repo's rows" see '#7 Lights'
check "and the fold is gone from the repo folds" await eval '! grep -qx tlon $folded_file'
inner set -p -t alpha:one @arena_claude_since $(date +%s)
inner new-window -d -t alpha: -n spare sh
inner set -p -t alpha:spare @arena_claude_since $(date +%s)
key c
see 'no ticket 1'
key Escape
inner kill-window -t alpha:spare
$bin -L $in plan 7
zselect -t 200
key G
check "G on a no goal row shows the running Claudes it can be given to" see '│? *[1-9] +alpha · one'
key Escape
check "and Escape puts them away" gone 'give #7 to'
key G
see "give #7 to"
key "$(screen | sed -n 's/.*[│ ] *\([1-9]\)  *alpha · one .*/\1/p' | head -1)"
check "and a Claude's number gives it the ticket through babylon, by its pane" await last "give 7 $one"
touch $tmp/refuse
$bin -L $in plan 7
zselect -t 200
key G
see "give #7 to"
key "$(screen | sed -n 's/.*[│ ] *\([1-9]\)  *alpha · one .*/\1/p' | head -1)"
unfit() { [[ -f $tmp/notified && $(<$tmp/notified) == *"babylon: the Claude in $one is mid-turn"* ]] }
check "and refused by babylon, it says why, the pane whole" await unfit
rm $tmp/refuse
inner set -pu -t alpha:one @arena_claude_since
outer resize-window -t o -x 200 -y 40
$bin -L $in plan 7
see 'no goal'
: >$tmp/babylon
key J
check "J on a no goal row moves it down its repo's order through babylon" await last 'move 7 down --repo tlon'
key j
: >$tmp/babylon
key t
check "t on a backlog row moves it to todo through babylon" await last 'update 12 --status todo'
key Escape
cp $tmp/run/babylon/board.json $tmp/board.noauto
$bin -L $in plan 7
zselect -t 200
check "with no auto in babylon's file, Plan's head says nothing of it" hides 'auto [0-9]'
key ','
check "comma opens the settings card over Plan, in place of auto's modal" see 'settings · all'
key Enter
check "⏎ on the auto row turns babylon's auto mode on" await last 'set auto on'
key Escape
check "and esc closes the card" gone 'settings · all'
print -r -- "${$(<$tmp/board.noauto)%\}}"',"auto":{"on":true,"cap":2,"working":1}}' >$tmp/run/babylon/board.json
check "on, Plan's head says how many work of the cap" see ' ◐ auto 1/2( |$)'
key ','
key Enter
check "and ⏎ on the auto row turns it off" await last 'set auto off'
key Escape
cp $tmp/board.noauto $tmp/run/babylon/board.json
check "off, the state is gone" gone 'auto [0-9]'
key ','
key j
key j
key j
key Enter
check "⏎ on the pause row pauses babylon" await last 'pause'
key Escape
print -r -- "${$(<$tmp/board.noauto)%\}}"',"pause":{"on":true,"safe":false,"left":["1 gate(s) running"],"tickets":[]}}' >$tmp/run/babylon/board.json
check "pausing, Plan's head says what the pause waits on" see '⏸ pausing: waits on 1 gate\(s\) running'
print -r -- "${$(<$tmp/board.noauto)%\}}"',"pause":{"on":true,"safe":true,"left":[],"tickets":[]}}' >$tmp/run/babylon/board.json
check "and once nothing is left, that it is safe to stop" see '⏸ paused: safe to stop'
key ','
key j
key j
key j
check "the settings card shows the pause row on" see 'pause .* on'
key Enter
check "and ⏎ there resumes it" await last 'resume'
key Escape
cp $tmp/board.noauto $tmp/run/babylon/board.json
check "resumed, the head's pause is gone" gone '⏸'
check "with nothing of the orchestrator in babylon's file, Plan's head has no button for it" hides ' ● orch '
print -r -- "${$(<$tmp/board.noauto)%\}}"',"auto":{"on":true,"cap":4,"working":4,"tools":{"working":1,"cap":1}}}' >$tmp/run/babylon/board.json
check "with room, Plan's head says the tools slots when babylon's file gives them" see ' ◐ auto 4/4 · tools 1/1( |$)'
outer resize-window -t o -x 78
check "and with less room, without the tools slots" see ' ◐ auto 4/4 +▲ 0 +≡'
outer resize-window -t o -x 200
cp $tmp/board.noauto $tmp/run/babylon/board.json
outer resize-window -t o -x 200 -y 40
zselect -t 200
key Escape
plan_up='◆ (board|no goal)'
plan_home() { normal; key b; see "$plan_up" }
plan_at() { $bin -L $in plan $1; see "$plan_up" }
# column and row from one picture, taken again while it shows nothing (mid-frame): from two, a click goes out with no row
spot() { local at l p i; for i in {1..30}; do at=$(settled | grep -n -m1 -- "$1") && break; zselect -t 100; done; [[ -n $at ]] || return 1; l=${at#*:} p=${l%%"$1"*}; print $(( ${#p} + 2 )) ${at%%:*} }
plan_home
touch $tmp/refuse-start
plan_at 7
key Enter
check "⏎ on a no goal row babylon refuses to start says why on the foot, Plan still open" see 'babylon: ticke'
rm $tmp/refuse-start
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
click $(( shut[1] - 12 )) $(( shut[2] + 3 ))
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
: >$tmp/babylon
key Enter
check "⏎ on a row with an open proposal answers it through babylon, not a Claude started" await last 'go 4'
plan_at 7
key x
check "and x on it says no to it" await last 'no 4'
cp $tmp/board.kept $tmp/run/babylon/board.json
gone ' ▲ 1'
plan_at 7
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
plan_up='◆ (board|no goal)'
plan_home() { normal; key b; see "$plan_up" }
plan_at() { $bin -L $in plan $1; see "$plan_up" }
in_session() { [[ $(inner list-clients -F '#{session_name}') == $1 ]] }
orch_lit() { [[ $(outer capture-pane -ep -t o) =~ $'((\e\\[[0-9;]*m)+) ○ orchestrator ' && $match[1] =~ '[[;]7[;m]' ]] }
shown_cursor() { [[ $(outer display -p -t o '#{cursor_flag}') == $1 ]] }
said() { inner capture-pane -p -t $1 | grep -qx $2 }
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
plan_up='in flight [0-9]'
plan_home() { normal; key b; see "$plan_up" }
plan_at() { $bin -L $in plan $1; see "$plan_up" }
in_session() { [[ $(inner list-clients -F '#{session_name}') == $1 ]] }
orch_lit() { [[ $(outer capture-pane -ep -t o) =~ $'((\e\\[[0-9;]*m)+) ○ orchestrator ' && $match[1] =~ '[[;]7[;m]' ]] }
shown_cursor() { [[ $(outer display -p -t o '#{cursor_flag}') == $1 ]] }
said() { inner capture-pane -p -t $1 | grep -qx $2 }
print -r -- '' >$tmp/.config/ficciones/theme/palette.sh
outer resize-window -t o -x 121 -y 24
inner new-session -d -s orchestrator -n orch sh
cp $tmp/board.kept $tmp/board.two
print -r -- "${$(<$tmp/board.two)%\}}"',"orchestrator":{"on":true,"running":true}}' >$tmp/run/babylon/board.json
: >$tmp/babylon
$bin -L $in plan 8
see "$plan_up"
check "with the orchestrator running, Plan has its window beside it" see '╭─ ○ orchestrator · idle '
check "arena in its session to have it live" await in_session orchestrator
check "Plan keeps the keys: its column is unlit, the cursor in no pane" eval '! orch_lit && shown_cursor 0'
key M-l
check "Alt+l from Plan focuses it, lit as the focused column" await orch_lit
key 'echo side' Enter
check "what is typed then reaches its pane" see '│side +│'
in_mode() { [[ -n $(inner display -p -t orchestrator:orch '#{pane_mode}') ]] }
cp $tmp/run/babylon/board.json $tmp/board.chatty
print -r -- "${$(<$tmp/board.chatty)%\}}"',"auto":{"on":true,"cap":2,"working":1}}' >$tmp/run/babylon/board.json
touch $tmp/chatty
offs=$(grep -cx 'auto off' $tmp/babylon)
click 10 20
key '`'
see '◐ (auto )?1/2'
switch=$(spot '◐ auto')
mouse 0 ${(z)switch} M
mouse 0 ${(z)switch} M
await eval '(( $(grep -cx "auto off" $tmp/babylon) > offs ))'
key '`'
zselect -t 50
check "a babylon command that prints leaves the orchestrator's pane out of any mode" eval '! in_mode'
key M-l
key -l 'echo after-chatter-jkdufltb'
key Enter
check "and a sentence typed then reaches it whole" await eval 'inner capture-pane -p -t orchestrator:orch | grep -qx after-chatter-jkdufltb'
rm $tmp/chatty
cp $tmp/board.chatty $tmp/run/babylon/board.json
inner copy-mode -t orchestrator:orch
check "the pane put in a mode" eval 'in_mode'
key M-l
key -l 'echo after-mode-jkdufltb'
key Enter
check "a sentence typed to a pane in a mode takes it out and reaches the pane whole" await eval 'inner capture-pane -p -t orchestrator:orch | grep -qx after-mode-jkdufltb && ! in_mode'
: >$tmp/babylon
check "and none of it Plan, which stays open" eval '[[ ! -s $tmp/babylon ]] && shows "$plan_up"'
mousing() { [[ $(inner display -p -t $1 '#{mouse_standard_flag}') == 1 ]] }
print -rn -- $'\e[?1000h\e[?1006h' >$tmp/clicks
inner send-keys -t orchestrator:orch "stty -echo -icanon; cat $tmp/clicks; timeout 2 cat -v; printf '\\033[?1006l\\033[?1000l'; stty sane" Enter
await mousing orchestrator:orch
mouse 64 100 10 M
wheeled() { inner capture-pane -pJ -t orchestrator:orch | grep -qF '[<64;' }
check "a wheel over it reaches its program" await wheeled
await eval '! mousing orchestrator:orch'
key M-h
check "Alt+h goes back to Plan" await eval '! orch_lit && shown_cursor 0'
key '?'
check "whose keys are its own again" see "the plan.s keys"
key Escape
key o
check "o opens the drawer again, with the keys" await orch_lit
key M-h
key Escape
check "closing Plan goes back to the session the human was in" await in_session alpha
plan_at 8
key '`'
see '╭─ ○ orchestrator · idle '
key Escape
check "Escape closes a Plan with the column beside it, going back to the session the human was in" await in_session alpha
server=$(inner display -p '#{pid}')
inner kill-session -t '=orchestrator'
await in_session alpha
print -r -- '' >$tmp/.config/ficciones/theme/palette.sh
outer resize-window -t o -x 121 -y 24
rm -f $tmp/babylon $tmp/notified
one=$(inner display -p -t alpha:one '#{pane_id}')
mkdir -p $tmp/run/babylon
print -r -- '{"tickets":[{"id":7,"repo":"tlon","title":"Lights","kind":"ticket","status":"todo","priority":"med","blocked_by":[]}],'\
'"plan":{"now":[],"next":[{"ticket":7,"repo":"tlon","title":"Lights","why":"the light switch","set_by":"orchestrator","waits_on":[]}],'\
'"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}' >$tmp/run/babylon/board.json
shows '^NORMAL' && key -l i
see 'INSERT|◆ home'
x=$(col '◆ home')
mouse 0 $x 24 M
mouse 0 $x 24 m
check "a click on ◆ home in the foot row goes home" see 'in flight [0-9]'
key Escape
check "and Escape closes it again" gone 'in flight [0-9]'

rowof() { settled | grep -n -m1 -F -- "$1" | cut -d: -f1 }
colof() { local l=$(settled | sed -n $1p); [[ $l == *"$2"* ]] || return 1; local p=${l%%"$2"*}; print $(( ${#p} + 1 )) }
# the column of the first │ at or after column $2 of row $1
barof() { local l=$(settled | sed -n $1p); local rest=${l[$2,-1]}; local p=${rest%%│*}; print $(( $2 + ${#p} )) }
park() { mouse 35 80 18 M }
inner new-session -d -s orchestrator -n orch sh
inner select-window -t alpha:one
inner split-window -h -t alpha:one sh
await eval '[[ $(inner list-panes -t alpha:one | wc -l) == 2 ]]'
zselect -t 50
shows '^╭─ 1 one' || { key M-1; see '^╭─ 1 one' }
await eval '(( $(settled | sed -n 2p | grep -o "│sh-" | wc -l) >= 2 ))'
divide=$(barof 5 $(( $(colof 1 '╭─ 1 one') + 1 )))
park
zselect -t 50
mouse 35 $divide 5 M
shaped() { [[ $(<$tmp/raw) == *$'\e]22;ew-resize'* ]] }
await shaped
in_frame() { local raw=$(<$tmp/raw); local pre=${raw%$'\e]22;ew-resize'*}; [[ ${pre##*$'\e[?2026'} == h* ]] }
check "the pointer's shape goes out inside a frame" in_frame
park
inner kill-pane -t alpha:one.1
outer resize-window -t o -x 121

key M-q
check "Alt+q leaves cleanly" see 'EXIT 0'
check "and leaves the sessions running" inner has-session -t alpha
check "with nothing on stderr" test ! -s $tmp/err

print -r -- '{"tickets":[{"id":7,"repo":"tlon","title":"Lights","kind":"ticket","status":"todo","priority":"med","blocked_by":[],'\
'"ask":{"id":5,"question":"Which colour?","options":["red","blue"]}}],'\
'"plan":{"now":[],"next":[{"ticket":7,"repo":"tlon","title":"Lights","why":"the light switch","set_by":"orchestrator","waits_on":[]}],'\
'"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}' >$tmp/run/babylon/board.json
# a control-mode client that is no arena, as iTerm is
mkfifo $tmp/other
inner -C attach <$tmp/other >$tmp/other-out 2>&1 &
exec {other}>$tmp/other
other_there() { [[ $(inner list-clients -F '#{client_control_mode}') == 1 ]] }
check "a control-mode client that is no arena is on the server" await other_there
outer new-window -t o \
  "env -u TMUX HOME=$tmp XDG_RUNTIME_DIR=$tmp/run ARENA_REDUCED_MOTION=1 $bin -L $in plan 7; echo EXIT \$?; cat"
check "with no arena running, arena plan and an id starts one with the plan's pick on that ticket" see '▌ 1 #7 tlon'
untold() { ! grep -q 'arena plan' $tmp/other-out }
check "and a control-mode client that is no arena is told nothing" untold
key Escape M-q
check "which leaves as any other" see 'EXIT 0'
none() { $bin -L $in "$@" 2>/dev/null; [[ $? == 3 ]] }
check "with no arena running, arena show exits 3" none show %0
check "and arena inbox does too" none inbox
check "arena --help lists the doors" test -n "$($bin --help | grep -F 'arena [-L socket] show')"
outer new-window -t o \
  "env -u TMUX HOME=$tmp XDG_RUNTIME_DIR=$tmp/run ARENA_REDUCED_MOTION=1 ARENA_SEEN_MS=3600000 $bin -L $in; echo EXIT \$?; cat"
check "arena with no session named opens home: the plan alone, its head saying the orchestrator's state" see '◆ +doing'
check "and no column beside it" gone '╭─ ○ orchestrator'
check "the orchestrator in the plan's head" see '◆ orch idle'
check "next as babylon gives it" see '1 #7 +tlon +Lights +free now'
check "and its why under it" see 'the light switch'
key o
check "o opens the orchestrator's drawer over the plan" see '╭─ ○ orchestrator · idle '
check "with the keys, in insert" await orch_lit
check "and its foot says INSERT" see 'INSERT'
key -l 'echo '
key o
key -l -- '-typed'
key Enter
check "o typed in the drawer reaches its pane" await eval 'inner capture-pane -p -t orchestrator:orch | grep -qx o-typed'
# cat, not the shell: readline would hold the esc as a meta prefix and take the next key typed with it
inner send-keys -t orchestrator:orch 'stty -echo -icanon; cat -v; stty sane' Enter
await eval '[[ $(inner display -p -t orchestrator:orch "#{pane_current_command}") == cat ]]'
key Escape
check "esc typed in it reaches the chat" await eval 'inner capture-pane -p -t orchestrator:orch | grep -qxF "^["'
check "and the drawer stays open, in insert" see 'INSERT'
inner send-keys -t orchestrator:orch C-c
await eval '[[ $(inner display -p -t orchestrator:orch "#{pane_current_command}") == sh ]]'

key C-Space
check "Ctrl+Space leaves insert, the foot saying how to close it" see 'NORMAL · o close · i type'
key o
check "o closes it in normal mode" gone '╭─ ○ orchestrator'
key o
check "o opens it again" await orch_lit
key M-h
check "Alt+h closes it from insert" gone '╭─ ○ orchestrator'
key O
check "O opens the overview" see '╭─ 1 one '
key Escape
outer resize-window -t o -x 105
check "at half the screen the plan keeps the screen, with a link to the orchestrator in its head" see '◆ +doing.*o orchestrator'
check "its next without a row for its why, the picked row's whole title and why at the foot" see '#7 tlon +Lights — the light switch'
key o
check "o opens the drawer over the whole width" see '╭─ ○ orchestrator .* o close'
key M-h
check "and Alt+h closes it" gone '╭─ ○ orchestrator'
outer resize-window -t o -x 121
check "at more width the plan is as it was" see '◆ +doing'
key e
check "e on a next row opens its why, to edit" see '❯ the light switch'
key -l ' now'
key Enter
check "and Enter keeps it there with the new why, through babylon" await last 'next 7 --why the light switch now'
key x
zselect -t 300
check "x on Doing's next does nothing: next is reordered on Planning" eval '! last "next 7 --drop"'
key Tab
key l
key x
check "x takes it out of next on Planning, through babylon" await last 'next 7 --drop'
key Tab
: >$tmp/babylon

# Workbench's plan is seven windows, each in a slot the screen's size gives it, and none folds:
# each keeps its rows and its place
cp $tmp/run/babylon/board.json $tmp/board.slots
mkdir -p $tmp/.config/ficciones/theme
for name in AMBER VIOLET AMBERDIM EMBERDIM INK DIM GREY SURFACE0 SURFACE2 SURFACE3 SURFACE4 BG CYAN MOSS PINK RED; do print -r -- "PALETTE_$name=#808080"; done >$tmp/.config/ficciones/theme/palette.sh
print -r -- '{"tickets":[{"id":703,"repo":"arena","title":"Landed one","kind":"ticket","status":"done","stage":"landed","closed_at":"2026-11-24T10:00:00Z","priority":"med","blocked_by":[]},{"id":701,"repo":"arena","title":"First building","kind":"ticket","status":"doing","priority":"med","blocked_by":[]}],"plan":{"now":[{"ticket":701,"repo":"arena","title":"First building","state":"building","since":"2026-11-24T10:00:00Z"},{"ticket":702,"repo":"arena","title":"Second landing","state":"landing","stage":"verifying","since":"2026-11-24T10:00:00Z"}],"next":[{"ticket":7,"repo":"tlon","title":"Lights","why":"","set_by":"orchestrator","waits_on":[]}],"goals":[],"landed_today":{"count":1,"newest":[703]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}' >$tmp/run/babylon/board.json
check "in Workbench's look Doing's board has its title bar, with its tally" await shows '◆ board +│ 1 today · 1 new · 2 moving · 1 next'
check "the board holds the ticket being built" see 'First buil'
check "and the pipeline's, with its stage" see 'Second lan'
check "and today's landing, a row to a ticket, above the now line" see '✓ landed +#703'
check "Doing's first window is titled needs you" see '◆ needs you'
check "heading for says no goal is driven, and what to do" see 'heading for +nothing · pick a goal on planning'
cp $tmp/run/babylon/board.json $tmp/board.plain
sed 's/"title":"First building","state":"building"/&,"stalled":"idle 9m"/' $tmp/board.plain >$tmp/run/babylon/board.json
check "a stalled ticket is a stuck item in needs you" await shows '▲ #701 +stuck: its Claude has stopped'
cp $tmp/board.plain $tmp/run/babylon/board.json
check "and it leaves when the ticket stops being stalled" gone 'stuck: its Claude'
sed 's/^{"tickets"/{"projects":[{"name":"Shop","repos":["arena"],"driving":null},{"name":"Tlon","repos":["tlon"]}],"tickets"/' $tmp/board.plain >$tmp/run/babylon/board.json
check "with projects the head holds one scope chip, all" await shows '◆ all ▾'
check "and on all, Heading for is Projects, a row to each" see '◆ projects +│ 2'
key r
check "r opens the scope dropdown, a row to all and each project" see 'Shop +.*in flight'
key j
key Enter
check "j and ⏎ narrow to the project: the board keeps its repos' tickets only" await gone '#7 +Lights'
check "and the chip names it" see '◆ Shop ▾'
check "and the Projects rows stay, the narrowed one wearing ▸" see '▸Shop +nothing driven'
key r
key j
key Enter
key r
key k
key k
key Enter
check "the dropdown's all shows all again" await shows '◆ projects +│ 2'
check "and the chip reads all" see '◆ all ▾'
cp $tmp/board.plain $tmp/run/babylon/board.json
check "and without projects Heading for is its row again" await shows 'heading for +nothing'
title_row() { settled | grep -n "$1" | head -1 | cut -d: -f1 }
next_row=$(title_row '◆ board')
key z
check "z folds nothing: the board keeps its rows" see 'First buil'
same_row() { [[ $(title_row '◆ board') == $next_row ]] }
check "and the window below stays on the same screen row" await same_row
check "no window's title has a fold mark" gone '┌─.*▾'
key f
check "f opens the window whole, as a modal" see 'q close'
key q
check "and q closes it" gone 'q close'
check "with the window below still on its row" same_row
title_click() { local row=$(title_row "$1"); local line=$(settled | sed -n "${row}p"); mouse 0 $(( ${#${line%%$1*}} + 3 )) $row M; mouse 0 $(( ${#${line%%$1*}} + 3 )) $row m }
title_click '◆ board'
check "a click on a window's title bar leaves it open" see 'First buil'
check "with the window below still on its row" same_row
outer resize-window -t o -x 105 -y 40
check "at half the screen the board is still one window, in the column" await eval '[[ -n $(title_row "◆ board") ]]'
outer resize-window -t o -x 121 -y 24
key j
key j
key g
check "g on a pipeline row opens the gate's modal for its run" await shows '✗ gate +failed'
key q
key k
key k
: >$tmp/babylon
see '◐ auto'
r=$(rowof '◐ auto'); c=$(colof $r '◐ auto')
mouse 0 $((c + 1)) $r M
mouse 0 $((c + 1)) $r m
check "a click on the switch in Plan's head turns auto on" await last 'auto on'
cp $tmp/run/babylon/board.json $tmp/board.plan
print -r -- "${$(<$tmp/board.plan)%\}}"',"auto":{"on":true,"cap":4,"working":2,"tools":{"working":1,"cap":1}}}' >$tmp/run/babylon/board.json
check "on, Plan's head says how many work of the cap" see '◐ auto 2/4'
check "and the orchestrator's column says nothing of auto" eval '[[ $(screen | grep -c "auto 2/4") == 1 ]]'
auto_offs() { grep -cx 'auto off' $tmp/babylon }
offs=$(auto_offs)
r=$(rowof '◐ auto'); c=$(colof $r '◐ auto'); today_c=$(colof $r '✓')
mouse 0 $((c + 1)) $r M
mouse 0 $((c + 1)) $r m
check "one click on it only asks to turn it off" see '◐ turn off\?'
check "and the pieces after it stay where they were" eval '[[ $(colof '$r' "◐ turn") == '$c' && $(colof '$r' "✓") == '$today_c' ]]'
mouse 0 $((c + 1)) $r M
mouse 0 $((c + 1)) $r m
check "a second click does" await eval '(( $(auto_offs) > offs ))'
cp $tmp/board.plan $tmp/run/babylon/board.json
: >$tmp/babylon
check "the picked row is open in place, with the card's buttons under it" await shows 'space open +< reopen'
key -l ' '
check "and space on it opens its modal" see 'q close'
key Escape
check "which Escape puts away, the row staying open" gone 'q close'
key Tab
key Tab
check "Doing shown again, the pick is on the board's first row under the now line" see '▌ +◒ verifying +#702'
check "the board's rows sit in groups under headings with their counts" see 'landing · 1'
check "building" see 'building · 1'
check "and up next" see 'up next · 1'
key /
key -l Light
key Enter
check "/ with part of a title keeps the rows that hold it, and the pick skips the rest, a Claude with no ticket too" await shows '▌ +· +#7 +Lights +tlon +ready'
check "the rows that miss it stay, dimmed" see '#701 +First building'
key Escape
check "and Escape clears it" gone '/ Light'
key r
key j
key Enter
check "r then j and ⏎ narrow the plan to one repo" await gone 'Lights'
check "the repo's rows are the ones left" see 'First building'
key r
key k
key Enter
key j
check "and the dropdown's every shows every one again" await shows 'Lights'
repeat 12 key k
key '<'
check "< on a landed row opens its ticket again" await last 'update 703 --status todo'
repeat 3 key j
: >$tmp/babylon
key p
check "p on a now row raises its priority through babylon" await last 'update 701 --priority high'
key e
check "e on a now row edits its ticket" see 'editing: edit 701'
key Escape
gone 'editing: edit 701'
key Escape
see '^ ◆ home'
normal
key b
key Tab
print -r -- '{"tickets":[{"id":801,"repo":"q","title":"Alp","kind":"ticket","status":"todo","priority":"high","blocked_by":[]},{"id":802,"repo":"z","title":"Bet","kind":"ticket","status":"todo","priority":"med","blocked_by":[]}],"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":2,"follow_ups":0,"by_repo":{"q":1,"z":1}}}}' >$tmp/run/babylon/board.json
check "no goal lists the open repos' todo tickets under its chips" await shows 'Alp'
check "with a chip for every repo" see 'q 1.*z 1'
chip_click() { local row=$(settled | grep -n "$1" | head -1 | cut -d: -f1); local line=$(settled | sed -n "${row}p"); mouse 0 $(( ${#${line%%$1*}} + 2 )) $row M; mouse 0 $(( ${#${line%%$1*}} + 2 )) $row m }
chip_click 'q 1'
check "a click on a repo's chip folds its rows" await gone 'Alp'
check "and the other repo's rows are the ones left" see 'Bet'
check "the fold is kept with the repo folds" await eval 'grep -qx q $folded_file'
chip_click 'q 1'
check "a click on the chip again opens them" await shows 'Alp'
chip_click 'q 1'
await gone 'Alp'
plan_said=$($bin -L $in plan 801 2>&1; print exit $?)
check "arena plan N tells the running arena" test "$plan_said" = 'exit 0'
check "arena plan N on a ticket in a shut repo chip opens the chip" await shows 'Alp'
check "and the fold file no longer holds the repo" await eval '! grep -qx q $folded_file'
check "and its row is in view in the small window" see 'Alp'
: >$tmp/babylon
click ${(z)$(spot Alp)}
key w
check "w on a no goal row asks why it goes to next" see '❯'
key -l 'it is next'
key Enter
check "and Enter adds it to next, through babylon" await last 'next 801 --why it is next'
: >$tmp/babylon
key +
check "+ in no goal opens the new ticket in the middle column" see 'editing: new'
key Escape
gone 'editing: new'
key Escape
see '^ ◆ home'
normal
shows '╭─ 1 one' || key M-1
see '╭─ 1 one'
key b
see '◆ needs you'
cp $tmp/run/babylon/board.json $tmp/board.foot
foot_json=$(<$tmp/board.foot)
foot_json=${foot_json/'{"tickets":['/'{"tickets":[{"id":934,"repo":"arena","title":"Foot","kind":"ticket","status":"try","stage":"landed","priority":"med","blocked_by":[],"checks":[{"n":1,"text":"the row says which of the two is which","result":null}]},'}
print -r -- "${foot_json%\}}"',"needs_you":[{"id":"try:934","kind":"try","ticket":934,"repo":"arena","text":"#934 arena  Foot","since":"2026-11-24T10:00:00Z","machine":"gate ✓","steps":['\
'{"n":1,"text":"the row says which of the two is which","result":null,"actions":[{"key":"y","label":"✓","argv":["babylon","tried","934","1","ok"]},{"key":"n","label":"✗","argv":["babylon","tried","934","1","no"],"needs":"words"}]}],'\
'"actions":[{"key":"x","label":"close untried","argv":["babylon","tried","934","skip"]}]},'\
'{"id":"push:arena:abc:0","kind":"push","ticket":null,"repo":"arena","text":"▲ arena: 2 unpushed","actions":[{"key":"⏎","label":"push","argv":["babylon","push","arena"]}]}]}' >$tmp/run/babylon/board.json
outer resize-window -t o -x 121 -y 40
click ${(z)$(spot '#934  Foot')}
check "a click on a Your move item opens its card in the middle column" await shows 'q close'
check "with its check and its y" shows 'y ✓ it works'
check "while every Your move row stays, the open one marked" shows '▸▲ #934'
see '▲ arena: 2 unpushed'
check "and no close untried anywhere" gone 'close untried'
: >$tmp/babylon
key y
check "y in the card answers its check, through babylon" await last 'tried 934 1 ok'
check "and, it being the last, closes the card" gone 'q close'
key -l ' '
check "space opens it again" await shows 'q close'
key n
check "and n asks for the words" see 'What went wrong\?'
key Escape
check "and Escape puts the words away" gone 'What went wrong\?'
key -l ' '
check "space closes the card" gone 'q close'
check "the item's row still there" shows '#934  Foot'
click ${(z)$(spot '#934  Foot')}
check "and a click opens it again" await shows 'q close'
click ${(z)$(spot '#934  Foot')}
check "and the same click closes it" gone 'q close'
cp $tmp/board.foot $tmp/run/babylon/board.json
gone '#934'
outer resize-window -t o -x 121 -y 24
print -r -- '' >$tmp/.config/ficciones/theme/palette.sh
cp $tmp/board.slots $tmp/run/babylon/board.json
check "without a palette the plan is the plain one again" see '1 #7 +tlon +Lights +free now'
key Tab
key +
check "+ on the plan opens the goal modal under its prompt" see "what should be true when it's done"
key -l 'money on the bar'
check "what is typed, k among it, shows in its field" see 'money on the bar'
key Escape
check "esc ends typing, and the keys written are its buttons" see '⏎ plan  k keep  i type  q cancel'
key k
check "k keeps it: babylon idea is run with the text" await last 'idea money on the bar'
check "and the modal closes on babylon's answer" gone "what should be true when it's done"
key o
await orch_lit
key -l 'echo drawer-jkdufltb'
key Enter
check "o on Plan then, and what is typed straight after reaches the chat whole" await said orchestrator:orch drawer-jkdufltb
key M-h
gone '╭─ ○ orchestrator'
key M-b
gone 'in flight [0-9]'
key -l 'echo worker-jkdufltb'
key Enter
check "and the board closed, a worker's pane gets it whole too" await said alpha: worker-jkdufltb
key M-b
see 'in flight [0-9]'
cp $tmp/run/babylon/board.json $tmp/board.nolook
planless='"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}'
addplan() { local j=$(cat); print -r -- "${j%\}},$planless}" >$tmp/run/babylon/board.json }
print -r -- '{"tickets":[],"needs_you":[{"id":"ask:6","kind":"ask","ticket":307,"repo":"tlon","text":"#307 tlon  asks: Which?","doc":null,"actions":[{"key":"1","label":"One","argv":["babylon","answer","6","1"]}]}]}' | addplan
key ']'
see '#307  asks: Which\?'
key o
zselect -t 100
doc_window() { [[ $(inner list-windows -a -F '#{window_name}') == *doc* ]] }
check "o on a row that names no doc opens nothing" await eval '! doc_window'
key ']'
print -r -- '{"tickets":[],"needs_you":[{"id":"ask:6","kind":"ask","ticket":307,"repo":"tlon","text":"#307 tlon  asks: Which?","doc":"docs/none-jkdufltb.md","actions":[{"key":"1","label":"One","argv":["babylon","answer","6","1"]}]}]}' | addplan
check "a decision that names a doc keeps its place and wears a doc mark, with o to open it" see '#307  asks: Which\? ¶'
print -r -- '{"tickets":[],"needs_you":[{"id":"ask:6","kind":"look","ticket":307,"repo":"tlon","text":"#307 tlon  look at: docs/none-jkdufltb.md","doc":"docs/none-jkdufltb.md","actions":[{"key":"y","label":"looks good","argv":["babylon","call","answer_ask","{\"id\":6}"]},{"key":"c","label":"change","argv":null,"needs":"words"}]}]}' | addplan
check "a look at is an item with its doc named and o to open it" see 'o open   y looks good'
key ']'
see '▌ #307  look at'
key o
check "o opens its doc in the middle column, with no window of its own" await eval '! doc_window'
check "which says so when the file is not in the ticket's repo" see 'no such file:'
check "and the path under it, whole" see 'docs/none-jkdufltb.md'
key Escape
gone 'no such file'
mkdir -p $tmp/projects/tlon/.worktrees/t307-design/docs
print -r -- 'only-on-the-branch' >$tmp/projects/tlon/.worktrees/t307-design/docs/none-jkdufltb.md
key C-Space
key ']'
see '▌ #307  look at'
key o
check "a doc only in the ticket's worktree opens from there" see 'only-on-the-branch'
key Escape
gone 'only-on-the-branch'
# an item of any kind runs its action: a digest has no ticket and no repo, and ⏎ is its seen
print -r -- '{"tickets":[],"needs_you":[{"id":"digest:1795536000","kind":"digest","ticket":null,"repo":"","text":"digest: 3 landed","doc":"/tmp/none-jkdufltb.md","actions":[{"key":"⏎","label":"seen","argv":["babylon","digest","ok"]}]}]}' | addplan
key C-Space
key ']'
see 'o open   ⏎ seen'
: >$tmp/babylon
key Enter
check "⏎ on a digest runs its seen through babylon, though it names a doc" await last 'digest ok'
: >$tmp/babylon
see 'o open   ⏎ seen'
digest_row=$(screen | grep -n '⏎ seen' | head -1 | cut -d: -f1)
digest_line=$(screen | grep '⏎ seen' | head -1)
digest_prefix=${digest_line%%⏎ seen*}
mouse 0 $((${#digest_prefix} + 2)) $digest_row M
mouse 0 $((${#digest_prefix} + 2)) $digest_row m
check "and a click on its seen does the same" await last 'digest ok'
# a sent-back item's start and give carry no argv: arena builds them
print -r -- '{"tickets":[{"id":12,"repo":"arena","title":"Free after a send-back","kind":"ticket","status":"todo","stage":"failed","priority":"med","blocked_by":[]}],"needs_you":[{"id":"sendback:12","kind":"sendback","ticket":12,"repo":"arena","text":"✗ #12 arena  sent back, free: red","actions":[{"key":"G","label":"give","argv":null,"needs":"pick"},{"key":"⏎","label":"start","argv":null,"needs":"surface"}]}]}' | addplan
key ']'
check "with no idle Claude a sent-back item offers start alone" see '▌ +⏎ start +│'
key G
check "and G says nobody can take it, and what starts one" see 'no idle Claude to give #12 to: ⏎ starts one'
gone '╭─ give #12 to'
key k
gone 'no idle Claude'
inner set -p -t alpha:one @arena_claude_since $(date +%s)
check "with a Claude idle it offers give too" see 'G give   ⏎ start'
: >$tmp/babylon
key Enter
check "⏎ on a sent-back item runs babylon start on its ticket" await last 'start 12'
key G
check "and G opens the give box for its ticket" see 'give #12 to'
key Escape
gone 'give #12 to'
inner set -pu -t alpha:one @arena_claude_since
# a ticket to try is a tile with a row for each check, and y on each check settles it: the tile leaves
trying() {
  local one=${1:-null} two=${2:-null}
  print -r -- '{"tickets":[],"needs_you":[{"id":"try:931","kind":"try","ticket":931,"repo":"arena","text":"#931 arena  Lights","since":"2026-11-24T10:00:00Z","machine":"gate ✓  landed abc1234","steps":['\
'{"n":1,"text":"it is told","result":'$one',"actions":[{"key":"y","label":"✓","argv":["babylon","tried","931","1","ok"]},{"key":"n","label":"✗","argv":["babylon","tried","931","1","no"],"needs":"words"}]},'\
'{"n":2,"text":"it has buttons","result":'$two',"actions":[{"key":"y","label":"✓","argv":["babylon","tried","931","2","ok"]},{"key":"n","label":"✗","argv":["babylon","tried","931","2","no"],"needs":"words"}]}],'\
'"actions":[{"key":"x","label":"close untried","argv":["babylon","tried","931","skip"]}]}]}' | addplan
}
trying
check "a ticket to try is a tile in Your move, its checks a row each" see '── to try 1'
see '2 it has buttons'
key ']'
: >$tmp/babylon
key y
check "y on its first check settles it, through babylon" await last 'tried 931 1 ok'
trying '"ok"'
see '1 it is told +✓'
: >$tmp/babylon
key y
check "and then the next, the pick having moved on" await last 'tried 931 2 ok'
print -r -- '{"tickets":[],"needs_you":[]}' | addplan
check "a ticket tried on every check leaves Your move" gone '── to try'
# one ticket with an open ask and a try: each row opens its own item
both() {
  local ask=${1:+',"ask":{"id":11,"question":"When to reboot?","options":["alpha","beta"]}'}
  local items='{"id":"try:935","kind":"try","ticket":935,"repo":"arena","text":"#935 arena  Both","since":"2026-11-24T10:00:00Z","machine":"gate ✓","steps":[{"n":1,"text":"the flood is gone","result":null,"actions":[{"key":"y","label":"✓","argv":["babylon","tried","935","1","ok"]},{"key":"n","label":"✗","argv":["babylon","tried","935","1","no"],"needs":"words"}]}],"actions":[{"key":"x","label":"close untried","argv":["babylon","tried","935","skip"]}]}'
  [[ -n $1 ]] && items='{"id":"ask:11","kind":"ask","ticket":935,"repo":"arena","text":"#935 arena  asks: When to reboot?","since":"2026-11-24T10:00:00Z","actions":[{"key":"1","label":"alpha","argv":["babylon","answer","11","1"]},{"key":"2","label":"beta","argv":["babylon","answer","11","2"]}]},'$items
  print -r -- '{"tickets":[{"id":935,"repo":"arena","title":"Both","kind":"ticket","status":"try","stage":"landed","priority":"med","blocked_by":[],"checks":[{"n":1,"text":"the flood is gone","result":null}],"try":{"changed":"The flood stops.","steps":["Look"],"right":"quiet","wrong":"loud"}'$ask'}],"needs_you":['$items']}' | addplan
}
outer resize-window -t o -x 121 -y 40
key o
gone 'o close'
both ask
key ']'
see 'asks: When to reboot'
key Enter
check "a ticket's ask row opens its question and options, not its try sheet" await shows '2 beta'
check "with no try sheet beside them" gone 'TRY IT'
: >$tmp/babylon
key 1
check "1 answers the ask, through babylon" await last 'answer 11 1'
both
gone 'asks: When to reboot'
check "and the try row stays in Your move" await shows '── to try'
print -r -- '{"tickets":[],"needs_you":[]}' | addplan
gone '── to try'
# a check to look at the diff: o opens meatcheck on the landed range; its comments come back as the ✗, none as ✓
looking() {
  print -r -- '{"tickets":[],"needs_you":[{"id":"try:932","kind":"try","ticket":932,"repo":"arena","text":"#932 arena  Doors","since":"2026-11-24T10:00:00Z","machine":"gate ✓","steps":['\
'{"n":1,"text":"look at the change: is the retry bounded","kind":"look","range":"abc123^..abc123","result":null,"actions":[{"key":"y","label":"✓","argv":["babylon","tried","932","1","ok"]},{"key":"n","label":"✗","argv":["babylon","tried","932","1","no"],"needs":"words"}]}],'\
'"actions":[]}]}' | addplan
}
looking
see 'o open'
key ']'
: >$tmp/babylon
key o
see 'meatcheck-stub open'
check "o on a look check runs meatcheck on the landed range, with the check's words" await eval '[[ -f $tmp/meatcheck ]] && grep -q -- "--prompt look at the change: is the retry bounded" $tmp/meatcheck && grep -q -- "diff abc123^..abc123" $tmp/git'
touch $tmp/meatcheck-go
check "and no comments is a ✓, through babylon" await last 'tried 932 1 ok'
gone 'meatcheck-stub open'

print -r -- $'comments[2]{end_line,id,path,"side,omitempty",start_line,text}:\n  12,1,src/a.zig,"",12,loop never ends\n  5,2,src/b.zig,"",3,"why, \\"here\\"\\nsecond"' >$tmp/comments
: >$tmp/babylon
key b
key b
see 'o open'
key ']'
key o
see 'meatcheck-stub open'
touch $tmp/meatcheck-go
check "and its comments are the ✗'s words, an anchored line each" await eval '[[ $(<$tmp/babylon) == *"tried 932 1 no src/a.zig:12: loop never ends"* && $(<$tmp/babylon) == *"src/b.zig:3-5: why, \"here\" second"* ]]'
gone 'meatcheck-stub open'
rm -f $tmp/comments
# a check that holds a command gets r: it shows the command and runs nothing until ⏎, the command
# runs in a window of its own, and the tile says its exit and last lines
running() {
  print -r -- '{"tickets":[],"needs_you":[{"id":"try:933","kind":"try","ticket":933,"repo":"arena","text":"#933 arena  Echo","since":"2026-11-24T10:00:00Z","machine":"gate ✓","steps":['\
'{"n":1,"text":"say `echo hi` and read it","result":null,"actions":[{"key":"y","label":"✓","argv":["babylon","tried","933","1","ok"]},{"key":"n","label":"✗","argv":["babylon","tried","933","1","no"],"needs":"words"}]}],'\
'"actions":[]}]}' | addplan
}
running
key b
key b
see 'r run'
key ']'
key r
check "r shows the command first, with ⏎ run · esc cancel" see 'run check 1\?'
check "and nothing has run before ⏎" eval '[[ ! -e $tmp/run/babylon/check-933-1 ]]'
key Escape
check "esc puts it away" gone 'run check 1\?'
key ']'
key r
see 'run check 1\?'
sessions_before=$(inner list-sessions -F '#{session_id}')
key Enter
check "⏎ runs it in the middle column: the strip gets no window of its own" await shows 'check 1: exit 0'
check "and none named check #933 is made" eval '[[ $(inner list-windows -a -F "#{window_name}") != *"check #933"* ]]'
check "and the tile says its exit and its last lines" await shows 'check 1: exit 0'
check "with what the command printed" shows '^.*▌? *hi *│? *$'
check "and y is still the human's to press" shows 'y ✓'
for s in $(inner list-sessions -F '#{session_id}'); [[ $sessions_before == *$s* ]] || inner kill-session -t $s
key M-b
cp $tmp/board.nolook $tmp/run/babylon/board.json
# home takes the plan as it opens, so arena must have read it back before b
zselect -t 300

inner new-session -d -s gamma -n g1 sh
for n in 2 3 4 5 6 7; inner new-window -t gamma -n g$n sh
claude gamma:g6 prompt
$bin -L $in show $(inner display -p -t gamma:g6 '#{pane_id}')
await shows 'doing › g6'
key Escape
key Escape

g6=$(inner display -p -t gamma:g6 '#{pane_id}')
plan_up='in flight [0-9]'
plan_at() { $bin -L $in plan $1; see "$plan_up" }
last() { [[ -f $tmp/babylon && $(tail -1 $tmp/babylon) == $1 ]] }
print -r -- '' >$tmp/.config/ficciones/theme/palette.sh
outer resize-window -t o -x 121 -y 24
nowplan() { print -r -- '{"tickets":[{"id":920,"repo":"arena","title":"Peek me","kind":"ticket","status":"doing","priority":"med","claimed_by":"'$g6'","claimed_at":"'$1'","blocked_by":[]'"$2"'}],"plan":{"now":[{"ticket":920,"repo":"arena","title":"Peek me","state":"building","since":"'$1'","pane":"'$g6'"}],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}' >$tmp/run/babylon/board.json }
nowplan $(date -u -d '2 days ago' +%Y-%m-%dT%H:%M:%SZ)
zselect -t 200
$bin -L $in plan 920
now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
nowplan $now ',"handed_off_from":"%407","handed_off_at":"'$now'"'
zselect -t 150
plan_at 920
key ' '
check "a row handed off from a pane says so in its modal" await shows 'handed off from %407'
check "whose foot has H for asking its Claude to hand off" see 'H hand off'
key H
sent() { [[ $(inner capture-pane -J -p -t gamma:g6) == *'hand #920 off: commit what is uncommitted as a WIP commit, then call handoff.'* ]] }
check "H in it types the ask into the Claude holding it, as babylon's own does" await sent
key Escape
print -r -- '{"tickets":[{"id":930,"repo":"arena","title":"Held for a migration","kind":"ticket","status":"review","priority":"med","blocked_by":[],"stage":"held","stage_note":"held for you: a migration"}],"plan":{"now":[{"ticket":930,"repo":"arena","title":"Held for a migration","state":"landing","stage":"held","since":"2026-11-24T10:00:00Z"}],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}' >$tmp/run/babylon/board.json
zselect -t 150
plan_at 930
: >$tmp/babylon
key ' '
check "a held ticket's card, opened from in flight, offers y land and s send back in its foot" await shows 'y land.*s send back'
: >$tmp/slow
key y
key y
check "and y runs babylon land on it" await last 'land 930'
check "whose button says landing… until babylon answers" see 'y landing…'
gone 'landing…'
landed_once() { [[ $(grep -c '^land 930$' $tmp/babylon) == 1 ]] }
check "and a second y before the answer ran no second land" landed_once
rm $tmp/slow
key Escape
mkdir -p $tmp/.config/ficciones/theme
for name in AMBER VIOLET AMBERDIM EMBERDIM INK DIM GREY SURFACE0 SURFACE2 SURFACE3 SURFACE4 BG CYAN MOSS PINK RED; do print -r -- "PALETTE_$name=#808080"; done >$tmp/.config/ficciones/theme/palette.sh
outer resize-window -t o -x 200 -y 40
asking() { print -r -- '{"id":'$1',"repo":"arena","title":"'$2'","kind":"ticket","status":"todo","priority":"med","blocked_by":[],"ask":{"id":'$3',"question":"Which one?","options":["alpha","beta","gamma"]}}' }
print -r -- '{"tickets":['"$(asking 920 'Peek me' 6)"','"$(asking 921 'Second' 7)"','"$(asking 922 'Third' 8)"'],"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":3,"follow_ups":0,"by_repo":{"arena":3}}}}' >$tmp/run/babylon/board.json
zselect -t 300
$bin -L $in plan 920
see '#922 Third'
key ' '
check "a ticket with an open ask: its modal opened from a row lists every option, a row each" see '3 gamma'
check "and ⏎ in its foot is labelled for answering the lit option" see '⏎ answer 1'
: >$tmp/babylon
key 2
check "a number answers that option through babylon" await last 'answer 6 2'
check "and puts the modal away" gone '3 gamma'
$bin -L $in plan 921
see '#922 Third'
key ' '
await shows '3 gamma'
: >$tmp/babylon
gamma_row=$(screen | grep -n -m1 -E '3 gamma' | cut -d: -f1)
mouse 0 $(( $(colof $gamma_row '3 gamma') + 1 )) $gamma_row M
check "a click on an option answers it" await last 'answer 7 3'
$bin -L $in plan 922
see '#922 Third'
key ' '
await shows '3 gamma'
: >$tmp/babylon
key Enter
check "and ⏎ answers the lit one, which its label said" await last 'answer 8 1'
key Escape
print -r -- '{"tickets":[{"id":930,"repo":"arena","title":"Lights","kind":"ticket","status":"try","stage":"landed","priority":"med","blocked_by":[],'\
'"checks":[{"n":1,"text":"it is told","result":null},{"n":2,"text":"it has buttons","result":null}]}],"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}' >$tmp/run/babylon/board.json
zselect -t 300
$bin -L $in plan 930
check "a ticket to try, opened from Plan, has a modal listing its checks, a row each" await shows '○ 2 it has buttons'
clipped() { [[ $(outer show-buffer 2>/dev/null) == $1 ]] }
key Y
check "Y copies the picked check through OSC 52" await clipped 'it is told'
check "and the foot says how much" await shows 'copied 10 chars'
check_row=$(rowof '○ 2 it has buttons')
check_col=$(colof $check_row '○ 2 it has buttons')
mouse 0 $check_col $check_row M
mouse 32 $(( check_col + 17 )) $check_row M
mouse 0 $(( check_col + 17 )) $check_row m
check "a drag over a check in the modal copies what it covers" await clipped '○ 2 it has buttons'
check "and the foot says how much" await shows 'copied 18 chars'
mouse 0 $(( check_col + 8 )) $check_row M
mouse 0 $(( check_col + 8 )) $check_row m
mouse 0 $(( check_col + 8 )) $check_row M
mouse 0 $(( check_col + 8 )) $check_row m
check "and a second press on a word copies the word" await clipped 'has'
: >$tmp/babylon
key j
key y
check "j picks a check and y says it works, through babylon" await last 'tried 930 2 ok'
key j
key n
check "n opens a modal asking what went wrong, the check quoted in it" see 'What went wrong\?'
check "with send and cancel in its foot" see '⏎ send it back .*esc cancel'
check "and its new line key in the box" see 'shift\+⏎ new line'
see 'check 2: it has buttons'
key -l 'too late'
key -l $'\e[27;2;13~'
key -l 'by a day'
check "shift+⏎ starts a new line, both lines in the box" see '  by a day'
key Enter
check "and ⏎ sends it back with the words as written, the new line in them, through babylon" await eval 'grep -qx "tried 930 2 no too late" $tmp/babylon && [[ $(tail -1 $tmp/babylon) == "by a day" ]]'
check "and the modal is gone" gone 'What went wrong\?'
print -r -- '' >$tmp/.config/ficciones/theme/palette.sh
outer resize-window -t o -x 121 -y 24
key Escape
key M-b
key M-q
gone 'in flight [0-9]'
key M-q
check "and leaves as any other" see 'EXIT 0'

