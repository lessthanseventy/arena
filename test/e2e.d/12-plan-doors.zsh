# Plan's doors and the home it opens bare: the pointer over a divider, arena's exit, plan, show and inbox, the orchestrator's drawer and a next row's why.
plain
rm -f $tmp/babylon $tmp/notified
one=$(inner display -p -t alpha:one '#{pane_id}')
board_json <<BOARD
{"tickets":[{"id":7,"repo":"tlon","title":"Lights","kind":"ticket","status":"todo","priority":"med","blocked_by":[]}],
"plan":{"now":[],"next":[{"ticket":7,"repo":"tlon","title":"Lights","why":"the light switch","set_by":"orchestrator","waits_on":[]}],
"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
BOARD
shows '^(SESSIONS|KEYS)' && key -l i
see '⌃space menu|◆ plan'
x=$(col '◆ plan')
mouse 0 $x 24 M
mouse 0 $x 24 m
check "a click on ◆ plan in the foot row goes home" see "$plan_up"
key M-b
check "and Alt+b closes it again" gone "$plan_up"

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

next_board
# a control-mode client that is no arena, as iTerm is
mkfifo $tmp/other
inner -C attach <$tmp/other >$tmp/other-out 2>&1 &
exec {other}>$tmp/other
other_there() { [[ $(inner list-clients -F '#{client_control_mode}') == 1 ]] }
check "a control-mode client that is no arena is on the server" await other_there
outer new-window -t o \
  "env -u TMUX HOME=$tmp XDG_RUNTIME_DIR=$tmp/run ARENA_REDUCED_MOTION=1 $bin -L $in plan 7; echo EXIT \$?; cat"
check "with no arena running, arena plan and an id starts one with the plan's pick on that ticket, gone into the standing alone holding it" see '│▌○ #7 Lights'
untold() { ! grep -q 'arena plan' $tmp/other-out }
check "and a control-mode client that is no arena is told nothing" untold
key h
key M-b M-q
check "which leaves as any other" see 'EXIT 0'
none() { $bin -L $in "$@" 2>/dev/null; [[ $? == 3 ]] }
check "with no arena running, arena show exits 3" none show %0
check "and arena inbox does too" none inbox
check "arena --help lists the doors" test -n "$($bin --help | grep -F 'arena [-L socket] show')"
outer new-window -t o \
  "env -u TMUX HOME=$tmp XDG_RUNTIME_DIR=$tmp/run ARENA_REDUCED_MOTION=1 $bin -L $in; echo EXIT \$?; cat"
check "arena with no session named opens home: the plan alone, its head saying the orchestrator's state" see '◆ +babylon'
check "and no column beside it" gone '╭─ ○ orchestrator'
check "the orchestrator in the plan's head" see '◆ orch idle'
check "on Making, with its things down the rail" see '▌▪ standing alone +1'
check "and what stands alone on the right, next as babylon gives it" see '○ #7 +Lights +│'
key l
check "l goes into it: its rows are the rail, the pick on the first" see '▌○ #7 Lights'
check "and the right says the ticket's why" see 'why +the light switch'
key h
check "h comes back out to the things" see '▌▪ standing alone'
menu p o
check "o opens the orchestrator's drawer over the plan" see '╭─ ○ orchestrator · idle '
check "with the keys, in insert" await orch_lit
check "and its foot is the menu's key alone" see '^ *⌃space menu *$'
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
check "and the drawer stays open, typed into" see '^ *⌃space menu *$'
inner send-keys -t orchestrator:orch C-c
await eval '[[ $(inner display -p -t orchestrator:orch "#{pane_current_command}") == sh ]]'

menu p s
check "Ctrl+Space leaves insert, the foot saying how to go back to the plan" see 'o the plan · i type · ⌃space menu'
key o
check "o among its keys closes it" gone '╭─ ○ orchestrator'
menu p o
check "o opens it again" await orch_lit
menu p s
click ${(z)$(spot 'i type · ⌃space menu')}
check "a click on the foot's i type puts the keys in its input" see '^ *⌃space menu *$'
# the plan's own foot has a ⌃space menu too: the column's is the one alone on its row
at=(${(z)$(spot '     ⌃space menu')})
click $((at[1] + 6)) $at[2]
key p s
check "a click on its ⌃space menu opens the menu, whose keys then lead back" see 'o the plan · i type · ⌃space menu'
click ${(z)$(spot 'o the plan · i type')}
check "and a click on its o the plan closes it" gone '╭─ ○ orchestrator'
menu p o
await orch_lit
key M-h
check "Alt+h closes it from insert" gone '╭─ ○ orchestrator'
menu v o
check "O opens the overview" see '╭─ 1 one '
key Escape
outer resize-window -t o -x 105
check "at half the screen the plan keeps the screen, with a link to the orchestrator in its head" see '◆ +babylon.*◈ orchestrator'
menu p o
check "o opens the drawer over the whole width" see '╭─ ○ orchestrator .* o the plan'
key M-h
check "and Alt+h closes it" gone '╭─ ○ orchestrator'
outer resize-window -t o -x 121
check "at more width the plan is as it was" see '◆ +babylon'
key l
menu t e
check "e on a next row opens its why, to edit" see '❯ the light switch'
key -l ' now'
key Enter
check "and Enter keeps it there with the new why, through babylon" await last 'next 7 --why the light switch now'
menu t o
check "x on a next row takes it out of next, through babylon" await last 'next 7 --drop'
: >$tmp/babylon
leave "plan doors"
