# A row handed off, a held ticket's card, a ticket's ask and its checks in Plan's modals.
plain
next_board
inner new-session -d -s gamma -n g1 sh
for n in 2 3 4 5 6 7; inner new-window -t gamma -n g$n sh
claude gamma:g6 prompt
$bin -L $in show $(inner display -p -t gamma:g6 '#{pane_id}')
await shows 'making › g6'
key Escape
key Escape
g6=$(inner display -p -t gamma:g6 '#{pane_id}')
print -r -- '' >$tmp/.config/ficciones/theme/palette.sh
outer resize-window -t o -x 121 -y 24
nowplan() {
  board_json <<BOARD
{"tickets":[{"id":920,"repo":"arena","title":"Peek me","kind":"ticket","status":"doing","priority":"med","claimed_by":"$g6","claimed_at":"$1","blocked_by":[]$2}],
"plan":{"now":[{"ticket":920,"repo":"arena","title":"Peek me","state":"building","since":"$1","pane":"$g6"}],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
BOARD
}
nowplan $(date -u -d '2 days ago' +%Y-%m-%dT%H:%M:%SZ)
zselect -t 200
$bin -L $in plan 920
now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
nowplan $now ',"handed_off_from":"%407","handed_off_at":"'$now'"'
zselect -t 150
plan_at 920
key -l jkj
zselect -t 300
check "moving the pick by key opens no peek, however long it rests" eval '! screen | grep -q "space open card"'
mouse 35 ${(z)$(spot '#920 Peek')} M
check "the pointer resting on the row opens its peek" await shows 'space open card'
key -l j
check "and a key move closes it" gone 'space open card'
key ' '
check "a row handed off from a pane says so in its modal" await shows 'handed off from %407'
check "whose foot has H for asking its Claude to hand off" see 'H hand off'
key H
sent() { [[ $(inner capture-pane -J -p -t gamma:g6) == *'hand #920 off: commit what is uncommitted as a WIP commit, then call handoff.'* ]] }
check "H in it types the ask into the Claude holding it, as babylon's own does" await sent
key Escape
board_json <<BOARD
{"tickets":[{"id":930,"repo":"arena","title":"Held for a migration","kind":"ticket","status":"review","priority":"med","blocked_by":[],"stage":"held","stage_note":"held for you: a migration"}],
"plan":{"now":[{"ticket":930,"repo":"arena","title":"Held for a migration","state":"landing","stage":"held","since":"2026-11-24T10:00:00Z"}],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
BOARD
zselect -t 150
plan_at 930
: >$tmp/babylon
key ' '
check "a held ticket's card, opened from in flight, offers y land and s send back in its foot" await shows 'y land.*s send back'
: >$tmp/slow
key y
check "and y runs babylon land on it" await last 'land 930'
check "and closes the card" await hides 's send back'
key ' '
check "whose button, the card opened again, says landing… until babylon answers" await shows 'y landing…'
key y
gone 'landing…'
landed_once() { [[ $(grep -c '^land 930$' $tmp/babylon) == 1 ]] }
check "and a second y before the answer ran no second land" landed_once
rm $tmp/slow
key Escape
mkdir -p $tmp/.config/ficciones/theme
for name in AMBER VIOLET AMBERDIM EMBERDIM INK DIM GREY SURFACE0 SURFACE2 SURFACE3 SURFACE4 BG CYAN MOSS PINK RED; do print -r -- "PALETTE_$name=#808080"; done >$tmp/.config/ficciones/theme/palette.sh
outer resize-window -t o -x 200 -y 40
asking() { print -r -- '{"id":'$1',"repo":"arena","title":"'$2'","kind":"ticket","status":"todo","priority":"med","blocked_by":[],"ask":{"id":'$3',"question":"Which one?","options":["alpha","beta","gamma"]}}' }
board_json <<BOARD
{"tickets":[$(asking 920 'Peek me' 6),$(asking 921 'Second' 7),$(asking 922 'Third' 8)],
"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":3,"follow_ups":0,"by_repo":{"arena":3}}}}
BOARD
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
board_json <<BOARD
{"tickets":[{"id":930,"repo":"arena","title":"Lights","kind":"ticket","status":"try","stage":"landed","priority":"med","blocked_by":[],
"checks":[{"n":1,"text":"it is told","result":null},{"n":2,"text":"it has buttons","result":null}]}],
"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
BOARD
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
gone "$plan_up"
key M-q
check "and leaves as any other" see 'EXIT 0'
