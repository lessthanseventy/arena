# The orchestrator's column beside Plan: its focus, what is typed and clicked into it, and what closes it.
base_board
plain
inner new-session -d -s orchestrator -n orch sh
# arena misses a board rewritten within the second of the one before it
zselect -t 1100
cp $tmp/board.kept $tmp/board.two
print -r -- "${$(<$tmp/board.two)%\}}"',"orchestrator":{"on":true,"running":true}}' | board_json
: >$tmp/babylon
outer resize-window -t o -x 170
$bin -L $in plan 8
see "$plan_up"
check "with the room, Plan has the orchestrator's window beside it" see '╭─ ○ orchestrator · idle '
check "arena in its session to have it live" await in_session orchestrator
check "Plan keeps the keys: its column is unlit, the cursor in no pane" eval '! orch_lit && shown_cursor 0'
key M-l
check "Alt+l from Plan focuses it, lit as the focused column" await orch_lit
key 'echo side' Enter
check "what is typed then reaches its pane" see '│side +│'
menu
menu_centre() { local l=$(settled | sed -n "$(( $(rowof "◆ orchestrator: orch") - 2 ))p"); [[ $l =~ "╭─+╮" ]] || return 1; local mid=$(( MBEGIN + MEND )); (( mid / 2 >= 84 && mid / 2 <= 87 )) }
check "the menu opened with the column focused is centred on the whole window, not on the column" await menu_centre
key Escape
orch_rows() { inner display -p -t orchestrator:orch '#{pane_height}' }
tall=$(orch_rows)
# a real client, as a second terminal is: tmux's window-size latest follows the client last typed in
tmux -L ${out}q -f /dev/null new-session -d -x 60 -y 12 "env -u TMUX tmux -L $in -f /dev/null attach -t orchestrator"
smaller_there() { inner list-clients -t orchestrator -F '#{client_control_mode} #{client_height}' | grep -qx '0 12' }
check "a smaller terminal attached to the orchestrator's session is there" await smaller_there
tmux -L ${out}q send-keys x C-u
zselect -t 60
check "and typed in, it leaves the column's pane its height ($tall rows)" eval '(( tall > 12 && $(orch_rows) == tall ))'
tmux -L ${out}q kill-server
# kill-server leaves the socket file behind
rm -f ${TMUX_TMPDIR:-/tmp}/tmux-$UID/${out}q
check "and its server gone, its socket file is too" eval '[[ ! -e ${TMUX_TMPDIR:-/tmp}/tmux-$UID/${out}q ]]'
key M-h
check "Alt+h gives Plan the keys, and the column stays beside it" await eval '! orch_lit && shown_cursor 0 && shows "╭─ ○ orchestrator · idle "'
outer resize-window -t o -x 121
check "under 160 columns Plan has the screen, the orchestrator a mark in its head" await eval 'hides "╭─ ○ orchestrator" && shows "◆ orch idle · o opens"'
key M-l
check "and Alt+l brings its column beside Plan with the keys" await orch_lit
in_mode() { [[ -n $(inner display -p -t orchestrator:orch '#{pane_mode}') ]] }
cp $tmp/run/babylon/board.json $tmp/board.chatty
print -r -- "${$(<$tmp/board.chatty)%\}}"',"auto":{"on":true,"cap":2,"working":1}}' | board_json
touch $tmp/chatty
offs=$(grep -cx 'auto off' $tmp/babylon)
click 10 20
menu v '`'
see '◐ (auto )?1/2'
switch=$(spot '◐ auto')
mouse 0 ${(z)switch} M
mouse 0 ${(z)switch} M
await eval '(( $(grep -cx "auto off" $tmp/babylon) > offs ))'
menu v '`'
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
check "beside the column the border is short: the name of the thing gone into takes the later tabs' place" shows 'Making ─ › for what'
print -rn -- $'\e[?1000h\e[?1006h' >$tmp/clicks
# keys sent to a pane left in a mode by a failed step above are the mode's, and tmux never returns
in_mode && inner send-keys -X -t orchestrator:orch cancel
inner send-keys -t orchestrator:orch "stty -echo -icanon; cat $tmp/clicks; timeout 2 cat -v; printf '\\033[?1006l\\033[?1000l'; stty sane" Enter
await mousing orchestrator:orch
mouse 64 100 10 M
wheeled() { inner capture-pane -pJ -t orchestrator:orch | grep -qF '[<64;' }
check "a wheel over it reaches its program" await wheeled
await eval '! mousing orchestrator:orch'
key M-h
check "Alt+h goes back to Plan" await eval '! orch_lit && shown_cursor 0'
menu v '?'
check "whose keys are its own again" see "the plan.s keys"
key Escape
menu p o
check "o opens the drawer again, with the keys" await orch_lit
key M-h
key h
key M-b
check "closing Plan goes back to the session the human was in" await in_session alpha
plan_at 8
menu v '`'
see '╭─ ○ orchestrator · idle '
key h
key M-b
check "Alt+b closes a Plan with the column beside it, going back to the session the human was in" await in_session alpha
outer resize-window -t o -x 170
plan_at 8
see '╭─ ○ orchestrator · idle '
key Enter
card='Which colour|built in|Board of the lanes'
check "a card opens beside the column" see "$card"
in_orch() { inner capture-pane -p -t orchestrator:orch | grep -q $1 }
in_peek() { inner capture-pane -p -t $one | grep -q $1 }
click ${(z)$(spot 'after-mode-jkdufltb')}
key -l 'typed-one-click'
check "one click on the column's input with a card open gives it the keys" await in_orch typed-one-click
check "and the card stays open" shows "$card"
click 20 20
key -l 'typed-in-peek'
check "a click on the peeked session's input then has the keys go to that session" await in_peek typed-in-peek
check "and the card stays open" shows "$card"
click ${(z)$(spot 'after-mode-jkdufltb')}
key -l 'typed-again'
check "a click on the column again gives it the keys again" await in_orch typed-again
click ${(z)$(spot ' × ')}
check "the peek's × closes it, the column having had the keys" gone 'Which colour|built in'
plan_at 8
r=$(rowof '#8 Board of the lanes'); click $(colof $r 'Board of the lanes') $r
check "a click on the session's row opens its view" see 'back to arena'
key -l 'typed-by-click-open'
check "and the first key typed reaches the session, no second click" await in_peek typed-by-click-open
key C-Space
key Escape
plan_at 8
key Enter
check "Enter on the session's row opens its view, in normal mode" see 'esc back +i type'
key i
key -l 'typed-before-back'
check "typing in the peeked session" await in_peek typed-before-back
check "and the foot offers the way back" see 'back to arena'
key C-Space
check "one Ctrl+Space while typing takes the keys back to arena, the view still open" see 'esc back +i type'
key Escape
check "then Esc closes the session's view" gone 'Which colour|built in'
plan_at 8
key Enter
see 'esc back +i type'
key i
see 'back to arena'
key C-Space
see 'esc back +i type'
key q
check "one Ctrl+Space then q closes it too" gone 'Which colour|built in'
plan_at 8
key Enter
see 'esc back +i type'
key i
see 'back to arena'
click ${(z)$(spot ' × ')}
check "and a click on its × while typing closes it" gone 'Which colour|built in'
key M-b
await in_session alpha
plan_at 7
key ' '
check "a ticket's card opens beside the column" see 'the whole of it'
click ${(z)$(spot 'after-mode-jkdufltb')}
key -l 'typed-with-ticket-card'
check "one click on the column's input with a ticket's card open gives it the keys" await in_orch typed-with-ticket-card
check "and the ticket's card stays open" see 'the whole of it'
click 3 1
check "a click on the tabs leaves the ticket's card open" eval 'settled | grep -qE "the whole of it"'
click 3 20
check "and one on bare board does too" eval 'settled | grep -qE "the whole of it"'
key M-b
await in_session alpha
# arena away, tmux sizes the window itself, as it does for the next client there
inner resize-window -t orchestrator:orch -x 50 -y 60
inner set-option -wu -t orchestrator:orch window-size
plan_at 7
await in_session orchestrator
inner send-keys -t orchestrator:orch C-u "printf '\\033[999;1Hpane-foot-%s' mark" Enter
check "back in its session, the orchestrator's pane is sized to the column again: its last row, where Claude's input is, is drawn" see 'pane-foot-mark'
key M-b
await in_session alpha
server=$(inner display -p '#{pid}')
inner kill-session -t '=orchestrator'
await in_session alpha
leave "plan column"
