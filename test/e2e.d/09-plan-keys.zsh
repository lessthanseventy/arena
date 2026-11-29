# Plan's keys on a row: find, priority, next, fold, give, move, and auto's and the pause's settings in its head.
base_board
look
outer resize-window -t o -x 200 -y 40
zselect -t 300
outer resize-window -t o -x 200 -y 40
zselect -t 200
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
leave "plan keys"
