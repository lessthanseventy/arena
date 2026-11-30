# an in-flight row on the plan has one state word and no workspace line, and Enter on it goes to its Claude
mkdir -p $tmp/run/babylon $tmp/.config/ficciones/theme
for name in AMBER VIOLET AMBERDIM EMBERDIM INK DIM GREY SURFACE0 SURFACE2 SURFACE3 SURFACE4 BG CYAN MOSS PINK RED; do print -r -- "PALETTE_$name=#808080"; done >$tmp/.config/ficciones/theme/palette.sh
held_pane=$(inner list-panes -s -t alpha -F '#{pane_id}' | sed -n 2p)
held_index=$(inner display -p -t $held_pane '#{window_index}')
board_json <<BOARD
{"tickets":[{"id":701,"repo":"arena","title":"Held building","kind":"ticket","status":"doing","priority":"med","blocked_by":[]}],
"plan":{"now":[{"ticket":701,"repo":"arena","title":"Held building","state":"building","since":"2026-11-24T10:00:00Z","pane":"$held_pane"}],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
BOARD
outer kill-session -t o
outer new-session -d -s o -x 121 -y 24 \
  "env -u TMUX HOME=$tmp XDG_RUNTIME_DIR=$tmp/run ARENA_REDUCED_MOTION=1 $bin -L $in 2>$tmp/err; echo EXIT \$?; cat"
check "what is in flight shows its ticket, on Making's standing alone" see "Held building"
check "and no session, window and pane line under it" eval '! settled | grep -q "alpha:$held_index · $held_pane"'
inner select-window -t alpha:one
key Enter
check "Enter on the standing alone goes into it, its ticket the rail" see 'Made ─ ›'
key Enter
check "and Enter on the ticket opens that pane in the middle column" await shows 'NORMAL  esc back   i type   d changes   PgUp PgDn scroll'

