# Plan's keys on a row: find, priority, next, give, move, and auto's and the pause's settings in its head.
base_board
look
outer resize-window -t o -x 200 -y 40
zselect -t 300
outer resize-window -t o -x 200 -y 40
zselect -t 200
$bin -L $in plan 7
see 'Lately ─ › will start'
key /
key -l zzz
check "/ opens a find line on Plan, the typing in it" see '/ zzz'
key BSpace BSpace BSpace
key -l TLON
key Enter
check "Enter keeps the find and gives Plan its keys" see '/ TLON'
key Escape
check "Escape clears it" gone '/ TLON'
key h
check "h comes back out of the list to the tab's panels" see '╭─ ideas ─'
key q
check "q at the tab's own things leaves Plan open" holds shows "$plan_up"
key M-b
zselect -t 100
key -l 'echo kept-after-q'
kept_after_plan() { inner capture-pane -p -t alpha | grep -qF 'echo kept-after-q' }
check "what is typed after Alt+b closes Plan is the pane's" await kept_after_plan
key C-u
$bin -L $in plan 7
zselect -t 100
menu t p
key h
check "p, then h, raises the picked row's priority through babylon" await last 'update 7 --priority high'
menu t n
check "w on a repo's ticket asks its why at the foot" see 'why #7 is next\? +⏎ save  esc drop'
key Escape
check "and Escape drops it" gone '⏎ save  esc drop'
menu t n
key -l 'the lights'
key Enter
check "its why puts the ticket at the bottom of next, through babylon" await last 'next 7 --why the lights'
menu t N
check "and W at its top" await last 'next 7 --at 1'
inner set -p -t alpha:one @arena_claude_since $(date +%s)
inner new-window -d -t alpha: -n spare sh
inner set -p -t alpha:spare @arena_claude_since $(date +%s)
menu v c
see '1 Claude with no ticket'
key Escape
inner kill-window -t alpha:spare
$bin -L $in plan 7
zselect -t 200
menu s G
check "G on a repo's ticket shows the running Claudes it can be given to" see '│? *[1-9] +alpha · one'
key Escape
check "and Escape puts them away" gone 'give #7 to'
menu s G
see "give #7 to"
key "$(screen | sed -n 's/.*[│ ] *\([1-9]\)  *alpha · one .*/\1/p' | head -1)"
check "and a Claude's number gives it the ticket through babylon, by its pane" await last "give 7 $one"
touch $tmp/refuse
$bin -L $in plan 7
zselect -t 200
menu s G
see "give #7 to"
key "$(screen | sed -n 's/.*[│ ] *\([1-9]\)  *alpha · one .*/\1/p' | head -1)"
unfit() { [[ -f $tmp/notified && $(<$tmp/notified) == *"babylon: the Claude in $one is mid-turn"* ]] }
check "and refused by babylon, it says why, the pane whole" await unfit
rm $tmp/refuse
inner set -pu -t alpha:one @arena_claude_since
outer resize-window -t o -x 200 -y 40
$bin -L $in plan 7
see 'Lately ─ › will start'
: >$tmp/babylon
menu t j
check "move down on a repo's ticket moves it down its repo's order through babylon" await last 'move 7 down --repo tlon'
key Escape
$bin -L $in plan 12
see '▌◇ #12 '
: >$tmp/babylon
menu t t
check "t on a backlog row moves it to todo through babylon" await last 'update 12 --status todo'
check "the backlog row's foot says what t and w do" see 't to todo.*w to next'
plan_at 12
: >$tmp/babylon
key t
check "a bare t on a backlog row moves it to todo" await last 'update 12 --status todo'
: >$tmp/babylon
key w
check "w on a backlog row makes it todo, then asks why it goes to next" await last 'update 12 --status todo'
check "and the why line is open" see 'why #12 is next\? +⏎ save  esc drop'
key -l 'back from the shelf'
key Enter
check "and its why puts it at the bottom of next, through babylon" await last 'next 12 --why back from the shelf'
cp $tmp/run/babylon/board.json $tmp/board.noauto
$bin -L $in plan 7
zselect -t 200
check "with no auto in babylon's file, Plan's head says nothing of it" hides 'auto [0-9]'
menu v ','
check "comma opens the settings card over Plan, in place of auto's modal" see 'settings · all'
key Enter
check "⏎ on the auto row turns babylon's auto mode on" await last 'set auto on'
key Escape
check "and esc closes the card" gone 'settings · all'
print -r -- "${$(<$tmp/board.noauto)%\}}"',"auto":{"on":true,"cap":2,"working":1}}' | board_json
check "on, Plan's head says how many work of the cap" see ' ◐ auto 1/2( |$)'
menu v ','
key Enter
check "and ⏎ on the auto row turns it off" await last 'set auto off'
key Escape
cp $tmp/board.noauto $tmp/run/babylon/board.json
check "off, the state is gone" gone 'auto [0-9]'
menu v ','
key j
key j
key j
key Enter
check "⏎ on the pause row pauses babylon" await last 'pause'
key Escape
print -r -- "${$(<$tmp/board.noauto)%\}}"',"pause":{"on":true,"safe":false,"left":["1 gate(s) running"],"tickets":[]}}' | board_json
check "pausing, Plan's head says what the pause waits on" see '⏸ pausing: waits on 1 gate\(s\) running'
print -r -- "${$(<$tmp/board.noauto)%\}}"',"pause":{"on":true,"safe":true,"left":[],"tickets":[]}}' | board_json
check "and once nothing is left, that it is safe to stop" see '⏸ paused: safe to stop'
menu v ','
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
print -r -- "${$(<$tmp/board.noauto)%\}}"',"auto":{"on":true,"cap":4,"working":4,"tools":{"working":1,"cap":1}}}' | board_json
check "with room, Plan's head says the tools slots when babylon's file gives them" see ' ◐ auto 4/4 · tools 1/1( |$)'
outer resize-window -t o -x 70
check "and with less room, without the tools slots" see ' ◐ auto 4/4 +▲ 0 +≡'
outer resize-window -t o -x 200
cp $tmp/board.noauto $tmp/run/babylon/board.json
outer resize-window -t o -x 200 -y 40
zselect -t 200
leave "plan keys"
