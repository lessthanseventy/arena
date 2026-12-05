# Plan's Your move: a ticket to try, a decision and its doc, a digest, a send-back, a check's look and run.
look
next_board
cp $tmp/run/babylon/board.json $tmp/board.slots
inner new-session -d -s orchestrator -n orch sh
mkdir -p $tmp/run/babylon
board_json <<'BOARD'
{"tickets":[{"id":801,"repo":"q","title":"Alp","kind":"ticket","status":"todo","priority":"high","blocked_by":[]},{"id":802,"repo":"z","title":"Bet","kind":"ticket","status":"todo","priority":"med","blocked_by":[]}],"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":2,"follow_ups":0,"by_repo":{"q":1,"z":1}}}}
BOARD
lists
key b
see 'needs you +0'
cp $tmp/run/babylon/board.json $tmp/board.foot
foot_json=$(<$tmp/board.foot)
foot_json=${foot_json/'{"tickets":['/'{"tickets":[{"id":934,"repo":"arena","title":"Foot","kind":"ticket","status":"try","stage":"landed","priority":"med","blocked_by":[],"checks":[{"n":1,"text":"the row says which of the two is which","result":null}]},'}
print -r -- "${foot_json%\}}"',"needs_you":[{"id":"try:934","kind":"try","ticket":934,"repo":"arena","text":"#934 arena  Foot","since":"2026-11-24T10:00:00Z","machine":"gate ✓","steps":['\
'{"n":1,"text":"the row says which of the two is which","result":null,"actions":[{"key":"y","label":"✓","argv":["babylon","tried","934","1","ok"]},{"key":"n","label":"✗","argv":["babylon","tried","934","1","no"],"needs":"words"}]}],'\
'"actions":[{"key":"x","label":"close untried","argv":["babylon","tried","934","skip"]}]},'\
'{"id":"push:arena:abc:0","kind":"push","ticket":null,"repo":"arena","text":"▲ arena: 2 unpushed","actions":[{"key":"⏎","label":"push","argv":["babylon","push","arena"]}]}]}' >$tmp/run/babylon/board.json
outer resize-window -t o -x 121 -y 40
await shows 'needs you +2'
menu p n
key Enter
click ${(z)$(spot '#934  Foot')}
check "a click on a Your move item opens its card in the middle column" await shows 'q close'
check "with its check and its y" shows 'y ✓ it works'
cp $tmp/run/babylon/board.json $tmp/board.installed
installed_json=$(<$tmp/board.installed)
installing_json=${installed_json/'"now":[]'/'"now":[{"ticket":934,"repo":"arena","title":"Foot","state":"installing","stage":"installing"}]'}
print -r -- ${installing_json/'"stage":"landed"'/'"stage":"installing","stage_note":"landed on main as abc123 · installing"'} >$tmp/board.installing
cp $tmp/board.installing $tmp/run/babylon/board.json
check "while its install runs the card says it installs first" await shows 'installs first: try it once #934 is installed'
check "and offers no it works" gone 'y ✓ it works'
cp $tmp/board.installed $tmp/run/babylon/board.json
check "once installed the card offers it works again" await shows 'y ✓ it works'
check "and the card is drawn over Making, which keeps its width and its repo chip" shows '\[ \] repo'
check "while the Needs you line stays, the open one marked" shows '▸▲ #934'
see 'needs you · 2'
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
key j
check "j moves the pick off the first Needs you item" gone '│▌ ▲ #934'
menu p n
check "menu p n lands the pick back on the needs-you line" see '▌ needs you +2'
click ${(z)$(spot '#934  Foot')}
check "a click on its row picks it" await shows '▌ ▲ #934'
click ${(z)$(spot '#934  Foot')}
check "and a click on the picked row opens it again" await shows 'q close'
key Escape
check "and Esc closes it" gone 'q close'
cp $tmp/board.foot $tmp/run/babylon/board.json
gone '#934'
left_json=${foot_json/'"status":"try","stage":"landed"'/'"status":"done"'}
print -r -- "${left_json%\}}"',"needs_you":[{"id":"left:934","kind":"left","ticket":934,"repo":"arena","text":"▲ #934 is done, its session is left running","actions":[{"key":"r","label":"check again","argv":["babylon","recheck","934"]}]}]}' >$tmp/run/babylon/board.json
click ${(z)$(spot '#934 is done')}
await shows 'q close'
check "a done card whose item offers check again has one r, not reopen's" shows 'r check again'
check "and no reopen" gone 'r reopen'
: >$tmp/babylon
key r
check "r runs babylon recheck, through babylon" await last 'recheck 934'
check "and asks no reopen" gone 'reopen #934'
key q
cp $tmp/board.foot $tmp/run/babylon/board.json
gone '#934'
key h
key h
outer resize-window -t o -x 121 -y 24
print -r -- '' >$tmp/.config/ficciones/theme/palette.sh
cp $tmp/board.slots $tmp/run/babylon/board.json
check "without a palette the plan is the plain one again" see '○ #7 +Lights'
menu g n
check "+ on the plan opens the goal modal under its prompt" see "what should be true when it's done"
key -l 'money on the bar'
check "what is typed, k among it, shows in its field" see 'money on the bar'
key Escape
check "esc ends typing, and the keys written are its buttons" see '⏎ plan  k keep  i type  q cancel'
key k
check "k keeps it: babylon idea is run with the text" await last 'idea money on the bar'
check "and the modal closes on babylon's answer" gone "what should be true when it's done"
menu p o
await orch_lit
key -l 'echo drawer-jkdufltb'
key Enter
check "o on Plan then, and what is typed straight after reaches the chat whole" await pane_said orchestrator:orch drawer-jkdufltb
key M-h
gone '╭─ ○ orchestrator'
key M-b
gone "$plan_up"
key -l 'echo worker-jkdufltb'
key Enter
check "and the board closed, a worker's pane gets it whole too" await pane_said alpha: worker-jkdufltb
key M-b
see "$plan_up"
cp $tmp/run/babylon/board.json $tmp/board.nolook
planless='"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}'
addplan() { local j=$(cat); print -r -- "${j%\}},$planless}" | board_json }
print -r -- '{"tickets":[],"needs_you":[{"id":"ask:6","kind":"ask","ticket":307,"repo":"tlon","text":"#307 tlon  asks: Which?","doc":null,"actions":[{"key":"1","label":"One","argv":["babylon","answer","6","1"]}]}]}' | addplan
menu p f
see '▌ #307  asks: Which\?'
key o
# the drawer's frame goes at once; its switch back to alpha is answered by tmux later
gone '╭─ ○ orchestrator'
await in_session alpha
doc_window() { [[ $(inner list-windows -a -F '#{window_name}') == *doc* ]] }
check "o on a row that names no doc opens nothing" await eval '! doc_window'
menu p f
print -r -- '{"tickets":[],"needs_you":[{"id":"ask:6","kind":"ask","ticket":307,"repo":"tlon","text":"#307 tlon  asks: Which?","doc":"docs/none-jkdufltb.md","actions":[{"key":"1","label":"One","argv":["babylon","answer","6","1"]}]}]}' | addplan
check "a decision that names a doc keeps its place and wears a doc mark, with o to open it" see '#307  asks: Which\? ¶'
print -r -- '{"tickets":[],"needs_you":[{"id":"ask:6","kind":"look","ticket":307,"repo":"tlon","text":"#307 tlon  look at: docs/none-jkdufltb.md","doc":"docs/none-jkdufltb.md","actions":[{"key":"y","label":"looks good","argv":["babylon","call","answer_ask","{\"id\":6}"]},{"key":"c","label":"change","argv":null,"needs":"words"}]}]}' | addplan
check "a look at is an item with its doc named and o to open it" see 'o open   y looks good'
menu p f
see '▌ #307  look at'
key o
check "o opens its doc in the middle column, with no window of its own" await eval '! doc_window'
check "which says so when the file is not in the ticket's repo" see 'no such file:'
check "and the path under it, whole" see 'docs/none-jkdufltb.md'
key Escape
gone 'no such file'
mkdir -p $tmp/projects/tlon/.worktrees/t307-design/docs
print -r -- 'only-on-the-branch' >$tmp/projects/tlon/.worktrees/t307-design/docs/none-jkdufltb.md
menu p f
see '▌ #307  look at'
key o
check "a doc only in the ticket's worktree opens from there" see 'only-on-the-branch'
key Escape
gone 'only-on-the-branch'
# an item of any kind runs its action: a digest has no ticket and no repo, and ⏎ is its seen
print -r -- '{"tickets":[],"needs_you":[{"id":"digest:1795536000","kind":"digest","ticket":null,"repo":"","text":"digest: 3 landed","doc":"/tmp/none-jkdufltb.md","actions":[{"key":"⏎","label":"seen","argv":["babylon","digest","ok"]}]}]}' | addplan
menu p f
see 'o open   ⏎ seen'
: >$tmp/babylon
key Enter
check "⏎ on a digest runs its seen through babylon, though it names a doc" await last 'digest ok'
: >$tmp/babylon
see 'o open   ⏎ seen'
digest_row=$(screen | grep -n 'o open   ⏎ seen' | head -1 | cut -d: -f1)
digest_line=$(screen | grep 'o open   ⏎ seen' | head -1)
digest_prefix=${digest_line%%⏎ seen*}
mouse 0 $((${#digest_prefix} + 2)) $digest_row M
mouse 0 $((${#digest_prefix} + 2)) $digest_row m
check "and a click on its seen in the drawer's feed does the same" await last 'digest ok'
# a sent-back item's start and give carry no argv: arena builds them
print -r -- '{"tickets":[{"id":12,"repo":"arena","title":"Free after a send-back","kind":"ticket","status":"todo","stage":"failed","priority":"med","blocked_by":[]}],"needs_you":[{"id":"sendback:12","kind":"sendback","ticket":12,"repo":"arena","text":"✗ #12 arena  sent back, free: red","actions":[{"key":"G","label":"give","argv":null,"needs":"pick"},{"key":"⏎","label":"start","argv":null,"needs":"surface"}]}]}' | addplan
menu p f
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
menu p f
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
menu p f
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
menu p f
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
menu p f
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
menu p f
key r
check "r shows the command first, with ⏎ run · esc cancel" see 'run check 1\?'
check "and nothing has run before ⏎" eval '[[ ! -e $tmp/run/babylon/check-933-1 ]]'
key Escape
check "esc puts it away" gone 'run check 1\?'
menu p f
key r
see 'run check 1\?'
key Tab
key Escape
menu p f
check "esc with the drawer open puts it away too, as it closes the drawer" gone 'run check 1\?'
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
nopane=$(inner display -p -t alpha:one '#{pane_id}')
board_json <<BOARD
{"tickets":[{"id":2608,"repo":"arena","title":"Left behind","kind":"ticket","status":"doing","priority":"med","claimed_by":"$nopane","blocked_by":[]}],
"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}},
"needs_you":[{"id":"left:2608","kind":"left","ticket":2608,"repo":"arena","text":"#2608 arena  left","actions":[{"label":"go to pane","argv":null}]}]}
BOARD
outer resize-window -t o -x 200 -y 40
key M-b
see 'go to pane'
orch_before=$(inner capture-pane -p -t orchestrator:orch)
menu p n
key Enter
key z
key Enter
check "⏎ on an item whose action has no command opens its ticket's pane" await shows 'esc back'
check "and the orchestrator's input got no key of it, nor of an unbound z" eval '[[ $(inner capture-pane -p -t orchestrator:orch) == "$orch_before" ]]'
key Escape
# planning is Want's, not Making's: an interview on an epic is in Want's window, a builder's ask in ▲
print -r -- '{"tickets":[{"id":7,"repo":"arena","title":"Builder","kind":"ticket","status":"doing","priority":"med","blocked_by":[]}],"backlog":[{"id":4,"repo":"arena","title":"Garden idea","kind":"epic","status":"backlog","priority":"med","blocked_by":[]}],"needs_you":[{"id":"ask:4","kind":"ask","ticket":4,"repo":"arena","text":"#4 arena  asks: Which?","actions":[]},{"id":"ask:7","kind":"ask","ticket":7,"repo":"arena","text":"#7 arena  asks: Blue?","actions":[]}]}' | addplan
check "the top bar's ▲ counts the builder's ask and not the planning one" await shows '▲ 1 '
check "Want's tab carries the planning count" see 'Want ◇ 1'
check "Making's needs-you line says what Want holds" see 'needs you · 1 in Want'
click ${(z)"$(spot ' Want ')"}
check "Want opens on its window of plans with you" await shows '╭─ plans with you'
check "which holds the planning ask" see '#4 Garden idea · ask'
check "and not the builder's" gone '#7 Builder'
key Enter
check "⏎ on its line opens the ask's card" await shows 'q close'
key Escape
check "and Esc closes it" gone 'q close'
cp $tmp/board.nolook $tmp/run/babylon/board.json
leave "plan needs you"
