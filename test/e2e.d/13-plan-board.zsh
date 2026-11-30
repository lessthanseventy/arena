# Workbench's plan: its windows, project scope, the auto switch, the repo chips and a new ticket.
next_board
plan_up='in flight [0-9]'
plan_home
# Workbench's plan is seven windows, each in a slot the screen's size gives it, and none folds:
# each keeps its rows and its place
look
board_json <<'BOARD'
{"tickets":[{"id":703,"repo":"arena","title":"Landed one","kind":"ticket","status":"done","stage":"landed","closed_at":"2026-11-24T10:00:00Z","priority":"med","blocked_by":[]},{"id":701,"repo":"arena","title":"First building","kind":"ticket","status":"doing","priority":"med","blocked_by":[]}],"plan":{"now":[{"ticket":701,"repo":"arena","title":"First building","state":"building","since":"2026-11-24T10:00:00Z"},{"ticket":702,"repo":"arena","title":"Second landing","state":"landing","stage":"verifying","since":"2026-11-24T10:00:00Z"}],"next":[{"ticket":7,"repo":"tlon","title":"Lights","why":"","set_by":"orchestrator","waits_on":[]}],"goals":[],"landed_today":{"count":1,"newest":[703]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
BOARD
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
check "and the board's head counts none next" see '0 next'
key r
key k
key Enter
check "and the dropdown's every shows every one again" await shows '1 next'
key j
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
board_json <<'BOARD'
{"tickets":[{"id":801,"repo":"q","title":"Alp","kind":"ticket","status":"todo","priority":"high","blocked_by":[]},{"id":802,"repo":"z","title":"Bet","kind":"ticket","status":"todo","priority":"med","blocked_by":[]}],"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":2,"follow_ups":0,"by_repo":{"q":1,"z":1}}}}
BOARD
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
leave "plan board"
