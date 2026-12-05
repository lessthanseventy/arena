# The plan's four tabs: Want, Making, Made and Lately, their things and rows, the scope, the auto switch and a new ticket.
next_board
plan_home
look
board_json <<'BOARD'
{"tickets":[
{"id":600,"repo":"arena","title":"Ship the lanes","kind":"epic","status":"doing","priority":"med","blocked_by":[]},
{"id":651,"repo":"tlon","title":"tlon loose ends","kind":"epic","loose":true,"status":"doing","priority":"med","blocked_by":[]},
{"id":650,"repo":"arena","title":"arena loose ends","kind":"epic","loose":true,"status":"doing","priority":"med","blocked_by":[]},

{"id":701,"repo":"arena","title":"First building","kind":"ticket","status":"doing","priority":"med","blocked_by":[],"phase":"building","epic_id":600},
{"id":704,"repo":"arena","title":"Wire the lanes","kind":"ticket","status":"todo","priority":"med","blocked_by":[701],"epic_id":600},
{"id":705,"repo":"arena","title":"Name the lanes","kind":"ticket","status":"done","priority":"med","blocked_by":[],"epic_id":600},
{"id":702,"repo":"arena","title":"Second landing","kind":"ticket","status":"review","priority":"med","blocked_by":[],"phase":"verifying","stage":"verifying","epic_id":650},
{"id":703,"repo":"arena","title":"Reading now","kind":"ticket","status":"review","priority":"med","blocked_by":[],"phase":"reviewing","stage":"reviewing","epic_id":650},
{"id":706,"repo":"arena","title":"Queued one","kind":"ticket","status":"review","priority":"med","blocked_by":[],"phase":"gate_queue","phase_detail":{"place":2},"stage":"queued","epic_id":650},
{"id":707,"repo":"arena","title":"Parked one","kind":"ticket","status":"doing","priority":"med","blocked_by":[],"phase":"held_ticket","phase_detail":{"ticket":701},"waiting_on":{"ticket":701,"since":"2026-11-24T10:00:00Z"},"epic_id":650},
{"id":7,"repo":"tlon","title":"Lights","kind":"ticket","status":"todo","priority":"med","blocked_by":[],"epic_id":651},
{"id":9,"repo":"arena","title":"Doors","kind":"ticket","status":"todo","priority":"med","blocked_by":[],"epic_id":650},
{"id":801,"repo":"q","title":"Alp","kind":"ticket","status":"todo","priority":"high","blocked_by":[]},
{"id":802,"repo":"z","title":"Bet","kind":"ticket","status":"todo","priority":"med","blocked_by":[]}],
"backlog":[{"id":12,"repo":"arena","title":"Someday","kind":"ticket","status":"backlog","priority":"med","blocked_by":[]}],
"pulse":[{"at":"2026-11-24T10:05:00Z","ticket":9,"what":"#9 2nd in next","why":"doors after lights"}],
"events":[{"at":"2026-11-24T10:06:00Z","ticket":702,"kind":"passed","text":"#702 Second landing passed the gate"}],
"plan":{"now":[{"ticket":701,"repo":"arena","title":"First building","state":"building","since":"2026-11-24T10:00:00Z"},
{"ticket":702,"repo":"arena","title":"Second landing","state":"landing","stage":"verifying","since":"2026-11-24T10:00:00Z"},
{"ticket":703,"repo":"arena","title":"Reading now","state":"landing","stage":"reviewing","since":"2026-11-24T10:00:00Z"},
{"ticket":706,"repo":"arena","title":"Queued one","state":"landing","stage":"queued","since":"2026-11-24T10:00:00Z"},
{"ticket":707,"repo":"arena","title":"Parked one","state":"building","since":"2026-11-24T10:00:00Z","waiting_on":{"ticket":701,"since":"2026-11-24T10:00:00Z"}}],
"next":[{"ticket":7,"repo":"tlon","title":"Lights","why":"the light switch","set_by":"orchestrator","waits_on":[]},
{"ticket":9,"repo":"arena","title":"Doors","why":"","set_by":"orchestrator","waits_on":[]}],
"goals":[{"epic":650,"title":"arena loose ends","total":5,"landed":0,"steps":[{"ticket":707,"state":"building"},{"ticket":702,"state":"landing"},{"ticket":703,"state":"landing"},{"ticket":706,"state":"landing"},{"ticket":9,"state":"next"}]},
{"epic":600,"title":"Ship the lanes","total":3,"landed":1,"steps":[{"ticket":701,"state":"building"},{"ticket":704,"state":"waiting","waits_on":[{"ticket":701}]},{"ticket":705,"state":"landed"}]},
{"epic":651,"title":"tlon loose ends","total":1,"landed":0,"steps":[{"ticket":7,"state":"next"}]}],
"ideas":[{"epic":900,"title":"A dark mode","state":"idea"}],
"made":[{"ticket":3,"repo":"arena","short":"Fresh lights","at":"2026-11-24T09:00:00Z","changed":"The lights are told.","live":true,"verdict":"untried"},
{"ticket":4,"repo":"tlon","short":"Door chime","at":"2026-11-23T09:00:00Z","live":true,"verdict":"works"},
{"ticket":5,"repo":"arena","short":"Slow redraw","at":"2026-11-22T09:00:00Z","live":false,"verdict":"not_right"},
{"ticket":6,"repo":"arena","short":"Quiet fix","at":"2026-11-21T09:00:00Z","live":true,"verdict":"no check"}],
"landed_today":{"count":0,"newest":[]},"not_planned":{"count":2,"follow_ups":0,"by_repo":{"q":1,"z":1}}}}
BOARD
cp $tmp/run/babylon/board.json $tmp/board.tabs
outer resize-window -t o -x 200 -y 40
check "the plan opens on Making: the tabs in the border of one frame, under it panels of counts" await shows '╭─ Want    ─ Making ─ Made '
check "the first panel says for what, each open goal and each repo's loose ends" see 'for what'
check "the second says where the tickets are" see 'where it is'
check "the strip is four tabs, Want Making Made Lately, and nothing after Lately" see '╭─ Want    ─ Making ─ Made ─ Lately ─+╮'
check "the list under the panels is of what is being made, a goal's head over its folded rows when there is more than one goal" see '▸ ◆ Ship the lanes'
check "a goal's head carries its landed of total" see 'Ship the lanes .*1/3'
check "a repo's loose ends is a head of its own, after the goals, with no landed of total and no bar" see '▸ ◇ arena loose ends +│'
check "its line in the first panel carries no count and no landed of total" see 'arena loose ends +││'
gone 'no goal'
check "the head counts what is working now by kind, apart from what waits" see 'running 1 gate · 1 review · 1 Claude · waiting 2'
check "the bottom border has the menu's key and the pick's own" see '╰ ⌃space menu +⏎ into the list'
key j j
check "j j picks the loose ends line, its tickets open under it: a ticket queued for the gate says its slot, a parked one what it waits on, an active one its work" see '#706 +Queued one.*gate slot, 2nd'
see '#707 +Parked one.*waiting on #701'
see '#703 +Reading now.*review'
key k k
key j
check "j picks the goal's line, the list narrowing to its tickets, each row's repo a column" see '#701 +First building +arena +[◐●○]+ Claude'
see '#704 +Wire the lanes'
outer resize-window -t o -x 270 -y 40
key Enter
check "Making's review pane, a third column once the plan itself is 200 cells (270 with the orchestrator beside it), reads the picked ticket's comments by file" see 'review.ex:42'
key l
check "l lights the pane and its foot says c closes" see 'c close'
: >$tmp/babylon
key c
check "c closes the picked must-change comment, through babylon" await last 'comment-close 5301'
key h h
outer resize-window -t o -x 200 -y 40
key C-Space
check "the menu opens on the picked goal, its card first" see '◆ #600 Ship the lanes'
see 'Its card +␣'
key g
check "g holds what is done to a goal" see 'Drive +d'
key Escape
check "Escape in a group goes back to the menu's root" see '▸ +Ticket +t'
key Escape
check "and Escape there closes the menu" gone '▸ +Ticket +t'
menu p
check "the pane menu jumps by letter: needs you n, the list l" see 'Needs you +n'
key Escape Escape
gone 'Needs you +n'
menu t p
check "priority from the menu asks which, on the plan's foot" see '\? priority of #600 .*, now med:  l low · m med · h high · n keep'
key h
check "and the one chosen is asked of babylon" await last 'update 600 --priority high'
key j
check "j picks the next line down the panel: the arena loose ends" see 'arena loose ends · 5'
check "its rows in the list" see '#9 +Doors'
key k
check "k picks the one above" see 'Ship the lanes'
key Enter
check "⏎ on a line goes into the list on the same tab, the strip still four tabs" see '╭─ Want    ─ Making ─ Made ─ Lately'
check "and the list's own keys are said" see '← back   ⏎ fold   space card'
check "the picked goal head's rollup is beside the list" see '1 of 3 made'
key h
key l
check "l moves to the next panel, where it is: the list narrows to what is being built" gone '#704 +Wire the lanes'
key h
key k k k
check "everything lists every repo's loose ends before a repo is picked" see '▸ ◇ tlon loose ends'
key ']'
check "] picks a repo in the repo row: the list narrows to its goals" gone '◇ tlon loose ends'
see '▸ ◇ arena loose ends'
key Enter
check "⏎ with a repo picked goes into the list on the same tab, the strip still four tabs" see '╭─ Want    ─ Making ─ Made ─ Lately'
key j
key Enter
check "and the list is that repo's rows, each with the repo as a column" see '#9 +Doors +arena'
key h
key '['

outer resize-window -t o -x 200 -y 20
check "on a short screen the panels fold to the head line and the list keeps its rows" gone '╭─ where it is'
see '▸ ◇ tlon loose ends'
outer resize-window -t o -x 121 -y 21

key Tab
check "Tab shows Made as panels: verdicts, not tried by goal, landed by day" see '╭─ verdicts ─'
check "each verdict line counts its things, the untried one first" see 'not tried yet +1 '
check "and the day panel" see '─ landed ─'
check "under the panels, the picked line's things: an untried one with no verdict word, only how long ago it landed" see 'Fresh lights +arena +[0-9]+[a-z][0-9]* +│'
check "the first one's lines on the right, its verdict among them" see 'verdict +● not tried yet'
key j
check "j picks the next verdict line: one that works" see '✔ Door chime +tlon +works'
key j
check "and the next: one that is not right" see '✗ Slow redraw +arena +not right'
key Enter
check "⏎ goes into its list, with the keys of a made thing" see '╰ ⌃space menu   ← back   y works   n not right   space card'
key Escape
click ${(z)$(spot 'earlier  ')}
check "a click on a day line picks it" see '▌ earlier'
key Enter
key j
key j
key j
check "a landed thing with no check is marked landed and is no count of not tried" see 'verdict +✔ landed, nothing to try'
key Escape
key Tab
check "Tab on Made shows Lately: what the machine did, newest first" see '▌ +Second landing passed the gate'
check "among the orchestrator's moves, each by its why" see 'doors after lights'
key Enter
check "⏎ on a row opens its ticket's card" await shows 'q close'
key Escape
gone 'q close'
key Tab
check "Tab on Lately goes round to Want, its ideas first" see '╭─ ideas ─'
check "an idea, kept" see '◇ A dark mode'
check "what will start, in the order auto starts it" see '─ will start ─'
check "and the backlog" see '─ backlog ─'
cp $tmp/run/babylon/board.json $tmp/board.want
print -r -- "${$(sed '0,/"set_by":"orchestrator"/s//"set_by":"human"/' $tmp/board.want)%\}}"',"auto":{"on":true,"cap":4,"working":0,"stop_after":{"ticket":7,"to_go":1}}}' | board_json
click ${(z)$(spot 'next, in order')}
key Enter
check "in will start, a row put there by hand is marked pinned" see "#7 Lights .*pinned"
check "the row auto stops after says so" see "stops after"
check "and the row under the line is past it" see "#9 Doors .*past the line"
key Escape
jq -c '.tickets += [{"id":901,"repo":"arena","title":"Chain head","status":"todo","blocked_by":[999]},{"id":902,"repo":"arena","title":"Chain tail","status":"todo","blocked_by":[901]}]' $tmp/board.want | board_json
click ${(z)$(spot 'todo, waiting')}
key Enter
check "in a waits-on line a chain is a tree: the head first, its dependent indented under it" see '└ waits on #901'
key Escape
click ${(z)$(spot 'idea  ')}
cp $tmp/board.want $tmp/run/babylon/board.json
key Tab
check "Tab on Want goes round to Making" see 'for what › '
key BTab
check "shift-Tab goes back to Want" see '╭─ ideas ─'
key BTab
check "and again to Lately" see 'doors after lights'
key BTab
check "and to Made" see '╭─ verdicts ─'
key BTab
check "and to Making" see 'for what › '
mouse_tab() { local at=$(spot "$1"); click ${(z)at} }
mouse_tab ' Made '
check "a click on the Made label shows Made" await shows '╭─ verdicts ─'
mouse_tab ' Want '
check "a click on the Want label shows Want" await shows '╭─ ideas ─'
mouse_tab ' Making '
check "and on the Making label shows Making" await shows 'for what › '

mouse 35 118 1 M
key Tab
check "each tab keeps its own pick: Made has the line it was left on" see '▌ earlier'
key Tab
key Tab
key j
check "j goes down Want's first panel, line by line" see '▌ planning'
key Tab
key Tab
key Tab
key Tab
check "and back on Want it is where it was left" see '▌ planning'
key Tab

: >$tmp/babylon
outer resize-window -t o -x 200 -y 40
click ${(z)$(spot 'Ship the lanes  ')}
check "a click on a goal's line picks it, the pane below holding its tickets" see 'Ship the lanes · 2'
outer resize-window -t o -x 121 -y 21
key Enter
check "⏎ steps into the pane: the goal's head is picked, its tickets under it" see '▌▾ ◆ Ship the lanes'
key j
check "j picks its first ticket" see '▌◆ #701 +First building'
key j
check "j picks the next ticket, waiting on the first" see '▌○ #704 +Wire the lanes +arena +waits on #701'
key h
check "h comes back out to the panels, the pick on the goal" see 'for what › '
key Right
check "→ moves to the next panel" see 'where it is › '
key Left
check "and ← comes back" see 'for what › '
menu g d
check "d on a goal drives towards it, through babylon" await last 'drive 600'
menu g N
check "the menu moves a goal whole to next" await last 'move-goal 600 --to next'
menu g t
check "to to-do" await last 'move-goal 600 --to todo'
menu g b
check "and to the backlog" await last 'move-goal 600 --to backlog'
check "the pick stays on the goal" see 'for what › '
menu g s
check "+ on a goal opens a new step for it in the middle column" see 'editing: new'
key Escape
gone 'editing: new'
key Enter
key j
menu t p
key h
check "p on a step in flight, then h, raises its priority through babylon" await last 'update 701 --priority high'
menu t e
check "e on it edits its ticket" see 'editing: edit 701'
key Escape
gone 'editing: edit 701'
key j
: >$tmp/babylon
menu t a
key j j j
key Enter
check "a on a step asks which goal it goes into: j to no goal and ⏎ takes it out of its goal, through babylon" await last 'update 704 --epic none'
key h
key j
check "j to the loose ends line, the pane listing what is in it" see 'arena loose ends · 5'
key Enter
check "⏎ steps into it, the pick on its head" see '▌▾ ◇ arena loose ends'
key j
check "and j goes to its first ticket" see '▌. #707 +Parked one'
key j j j
check "and j goes down the rows, to the gate one" see '▌. #702 +Second landing'
menu b g
check "g on a pipeline row opens the gate's modal for its run" await shows '✗ gate +failed'
key q
gone '✗ gate +failed'
key h
key j
key Enter
check "into the tlon loose ends, the pick on its head" see '▌▾ ◇ tlon loose ends'
key j
check "and j goes to its next ticket" see '▌. #7 +Lights'
: >$tmp/babylon
menu t j
check "the menu's move down moves it down next, through babylon" await last 'next 7 --at 2'
check "and the menu stays, for the next place" see 'Move down +j'
key Escape Escape
sed -i '/^"next":\[{"ticket":7,/{N;s/^\("next":\[\)\({[^\n]*}\),\n\({.*}\)\],$/\1\3,\n\2],/}' $tmp/run/babylon/board.json
check "babylon's reordered next puts the ticket second, its pane says next 2" await shows 'next 2'
check "the pick going with the ticket" see '▌. #7 +Lights'
: >$tmp/babylon
menu t k
check "move up on that row moves it back up" await last 'next 7 --at 1'
key Escape Escape
check "the pick still on the ticket" see '▌. #7 +Lights'
: >$tmp/babylon
menu t u
# both moves were of #7 in a row, so put back sends it to where the first began: first in next
check "put it back undoes #7's moves, back where the first began" await last 'next 7 --at 1'
: >$tmp/babylon
menu t o
check "out of next asks first, at the foot" see 'drop #7 .* from next\?  x again'
check "and sent nothing" test ! -s $tmp/babylon
key x
check "x again takes it out, through babylon" await last 'next 7 --drop'
check "and the foot says what it did, with u to undo" see 'dropped #7 from next — u to undo'
: >$tmp/babylon
menu t u
check "u puts it back at the place it had, second under #9" await last 'next 7 --at 2'
key h

key Tab
key Tab
key Tab
key k k
key Enter
check "Want's pick is on its idea" see '▌◇ A dark mode'
: >$tmp/babylon
key Enter
check "⏎ on an idea plans it into steps, through babylon" await last 'idea 900 --plan'
: >$tmp/babylon
menu t w
check "x on a kept idea asks before it withdraws" see '\? withdraw #900 .*\?  y withdraw · n keep'
key y
check "and y withdraws it, through babylon" await last 'withdraw 900'
menu t e
check "e edits it in the middle column" see 'editing: edit 900'
key Escape
gone 'editing: edit 900'
key h
key l
key j
key Enter
check "into the todo not next line, its tickets are rows" see '▌○ #801 Alp'
: >$tmp/babylon
menu t N
check "W on a ticket to do puts it at the top of next, through babylon" await last 'next 801 --at 1'
menu t n
check "w asks why it goes to next, naming the ticket" see 'why #801 is next\?'
key -l 'it is next'
key Enter
check "and Enter adds it to next, through babylon" await last 'next 801 --why it is next'
: >$tmp/babylon
menu t q
check "q asks for a comment that must be answered" see 'Comment, it must be answered'
key -l 'why a lock'
key Enter
check "and Enter files it on the ticket, through babylon" await last 'comment 801 --must-answer why a lock'
: >$tmp/babylon
menu t '+'
check "+ on a ticket to do opens a new ticket in the middle column" see 'editing: new'
key Escape
gone 'editing: new'
key h
key l l
key Enter
check "the backlog panel's first line holds its tickets as rows" see '▌◇ #12 Someday'
key l
menu t x
check "x on a backlog ticket asks why it is closed, naming it and that a reason is needed" see 'why close #12\? +⏎ close, a reason is needed  esc keeps it open'
: >$tmp/babylon
key Escape
gone 'why close #12\?'
check "and esc leaves it open: nothing is sent to babylon" eval '! grep -q close $tmp/babylon'
menu t x
key -l 'no longer wanted'
key Enter
check "and Enter closes it with that why, through babylon" await eval 'grep -q "no longer wanted" $tmp/babylon'
key h

key BTab
key BTab
check "shift-Tab twice from Want goes to Made" see '✗ Slow redraw'
key Tab
key Tab
key Tab
check "and Tab three times is Making again, its pick where it was left" see 'for what › tlon loose ends'
outer resize-window -t o -x 200 -y 40
click ${(z)$(spot 'Ship the lanes  ')}
check "a click on a line picks it" see 'Ship the lanes · 2'
mouse 65 100 ${${(z)$(spot 'Ship the lanes  ')}[2]} M
check "the wheel over a box scrolls it and leaves the pick on its line" see 'Ship the lanes · 2'
mouse 65 ${(z)$(spot 'Wire the lanes')} M
check "and the wheel over the list leaves the pick and the focus where they were" see 'Ship the lanes · 2'
click ${(z)$(spot 'Ship the lanes  ')}
click ${(z)$(spot 'arena loose ends')}
check "and on another picks that" see 'arena loose ends · 5'
click ${(z)$(spot 'arena loose ends  ')}
check "a second click on the picked line is its Enter: it steps into the pane" see '▌▾ ◇ arena loose ends'
key h
key k
click ${(z)$(spot 'Wire the lanes')}
check "a click on a ticket of the pane steps into it with the pick on that ticket" see '▌. #704'
mouse 65 150 ${${(z)$(spot 'Wire the lanes')}[2]} M
check "the wheel over the card of the ticket gone into leaves the pick on it" see '▌. #704'
outer resize-window -t o -x 121 -y 21
key h
mouse 35 118 1 M
key Tab
key Tab
key Tab
key h h h
click ${(z)$(spot '◇ A dark mode')}
check "a click on a kept idea picks it, its card beside the list" see 'do +⏎ plans it into steps'
sed 's/"state":"idea"}\]/"state":"idea"},{"epic":901,"title":"A light mode","state":"idea"}]/' $tmp/board.tabs >$tmp/run/babylon/board.json
see '◇ A light mode'
: >$tmp/babylon
click ${(z)$(spot '◇ A light mode')}
check "a click on another idea picks that one, its card in its place" await shows '▌◇ A light mode'
cp $tmp/board.tabs $tmp/run/babylon/board.json
gone '◇ A light mode'
key Escape
gone 'q close'
key Tab
mouse 35 118 1 M

: >$tmp/babylon
see '◐ auto'
r=$(rowof '◐ auto'); c=$(colof $r '◐ auto')
mouse 0 $((c + 1)) $r M
mouse 0 $((c + 1)) $r m
check "a click on the switch in Plan's head turns auto on" await last 'auto on'
cp $tmp/run/babylon/board.json $tmp/board.plan
print -r -- "${$(<$tmp/board.plan)%\}}"',"auto":{"on":true,"cap":4,"working":2,"tools":{"working":1,"cap":1}}}' | board_json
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
mouse 35 118 1 M

cp $tmp/board.tabs $tmp/run/babylon/board.json
sed 's/"title":"First building","state":"building"/&,"stalled":"idle 9m"/' $tmp/board.tabs >$tmp/run/babylon/board.json
await shows '▲ 1 '
menu p n
key Enter
check "a stalled ticket is a stuck item in Making's needs-you list" await shows '▲ #701 +stuck: its Claude has stopped'
cp $tmp/board.tabs $tmp/run/babylon/board.json
check "and it leaves when the ticket stops being stalled" gone 'stuck: its Claude'
key h

key /
key -l Light
key Enter
check "/ with part of a title keeps the things that hold it: the loose-ends line, with the one ticket" await shows '#7 +Lights'
gone '#9 +Doors'
key Escape
check "Escape clears it, every goal's head back" see '▸ ◇ tlon loose ends'
menu v r
check "r opens the scope dropdown, a row for each repo" see 'tlon'
key j
key Enter
check "j and ⏎ narrow the plan to one repo: the chip names it" await shows '◆ arena ▾'
check "its goal stays" see 'Ship the lanes'
check "and its loose ends are that repo's only: tlon's is gone" see '▸ ◇ arena loose ends'
gone '◇ tlon loose ends'
key Tab
key Tab
key Tab
check "Want keeps the repo's own row only" hides '▪ q'
key Tab
menu v r
key k
key Enter
check "and the dropdown's all shows every one again" await shows '◆ all ▾'
check "so that the repos are back" see '▸ ◇ tlon loose ends'

sed 's/^{"tickets"/{"projects":[{"name":"Shop","repos":["arena"],"driving":null},{"name":"Tlon","repos":["tlon"]}],"tickets"/' $tmp/board.tabs >$tmp/run/babylon/board.json
menu v r
check "with projects r opens the scope dropdown, a row to all and each project" await shows 'Shop +.*in flight'
key j
key Enter
check "j and ⏎ narrow to the project: the chip names it" await shows '◆ Shop ▾'
check "and what stands alone is its repos': the arena loose ends" see '▸ ◇ arena loose ends'
menu v r
key k
key Enter
check "the dropdown's all shows all again" await shows '◆ all ▾'
cp $tmp/board.tabs $tmp/run/babylon/board.json
menu v r
check "and without projects the dropdown has no project in it" gone 'Shop +.*in flight'
key Escape

sed 's/{"epic":600,"title":"Ship the lanes",/{"epic":600,"title":"Ship the lanes","stack":"one_session","land":"together",/' $tmp/board.tabs >$tmp/run/babylon/board.json
check "a stack is one row in Making's list: ▣ with its number, a pip a step and landed of steps, its steps not rows of their own" await shows '▣ #600 Ship the lanes +.*[●◐◒○]+ +1/3'
# the step's own row (its number, then its title) is what must be gone folded, and what ⏎ shows
gone '#704 Wire'
key Enter
key Enter
check "⏎ on the stack's row opens its steps under its two rows, the metadata row kept" await shows '▾ ▣ #600'
see '#704 Wire.*step 2 of 3'
see '1 building · 1 waiting on #701'
key Escape
cp $tmp/board.tabs $tmp/run/babylon/board.json

outer resize-window -t o -x 105 -y 40
check "at half the screen the tabs are still one frame, in the column" await shows "$plan_up"
outer resize-window -t o -x 121 -y 21
key M-b
see '^ ◆ plan'
lists
shows '╭─ 1 one' || key M-1
see '╭─ 1 one'
leave "plan board"
