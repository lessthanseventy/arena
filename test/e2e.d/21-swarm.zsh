# A Swarm project opens on S-A, not the tabs: panels made, running, needs you and sessions, a pane
# that follows the pick, a file read with space, and L to the lead.
next_board
plan_home
look
rm -f $tmp/babylon
mkdir -p $tmp/bounty/findings/matomo
print -r -- $'# Next steps\nrun the map on the 50k band' >$tmp/bounty/NEXT.md
print -r -- $'# Alpha finding\nthe API skips two-factor' >$tmp/bounty/findings/matomo/a.md
print -r -- $'# Beta finding\nan oracle in the search' >$tmp/bounty/findings/matomo/b.md
planless='"plan":{"now":[],"next":[],"goals":[],"made":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}'
swarm_board() {
  print -r -- '{"tickets":[],"projects":[{"name":"bounty","type":"swarm","home":"'$tmp'/bounty","repos":["bounty_research"],'\
'"made":[{"path":"NEXT.md","title":"Next steps","folder":"","changed_at":"2026-12-02T00:00:00Z"},'\
'{"path":"findings/matomo/a.md","title":"Alpha finding","folder":"findings/matomo","changed_at":"2026-12-01T00:00:00Z"},'\
'{"path":"findings/matomo/b.md","title":"Beta finding","folder":"findings/matomo","changed_at":"2026-11-30T00:00:00Z"}],'\
'"sessions":[{"id":"lead0001","name":"lead wp sweep","group":"","pinned":'$1',"state":"working","pane":"","cwd":"/x","last_at":"2026-12-03T00:00:00Z"},'\
'{"id":"old00002","name":"matomo pilot","group":"","pinned":false,"state":"stopped","pane":"","cwd":"/x","last_at":"2026-11-30T00:00:00Z"}],'\
'"sessions_archived":2}],'$planless'}' >$tmp/run/babylon/board.json
}
swarm_board true
outer resize-window -t o -x 121 -y 40
menu v r
check "the dropdown lists the project" await shows "bounty"
key j
key Enter
check "the scope chip names the project" await shows '◆ bounty ▾'
check "its head says its type in words and what works" see 'bounty +swarm.*● 1 working'
check "the panels are made, running, needs you and sessions" see 'made'
check "a file at the top is its own row" see 'Next steps'
check "a folder is a row with its count" see 'findings/matomo +2'
check "running holds the working session" see '★ lead wp sweep +working'
check "sessions says how many are archived" see 'sessions.*2 archived'
check "the tabs are not shown" gone 'Want ─ Making'
key j
check "the pane follows the pick: the folder's files" see 'findings/matomo · 2'
check "with their titles" see 'Alpha finding'
key Enter
key j
key space
check "space reads the file picked, read-only" await shows 'an oracle in the search'
key Escape
check "esc closes the text" gone 'an oracle in the search'
key Escape
sleep 0.3
: >$tmp/babylon
key L
check "L goes to the lead through babylon" await last 'session open lead0001'
: >$tmp/babylon
click ${(z)$(spot 'L lead')}
check "and the foot's L is a click" await last 'session open lead0001'
swarm_board false
check "with none pinned the newest working one is the lead" await shows '★ lead wp sweep'
sed -i 's/"state":"working"/"state":"stopped"/' $tmp/run/babylon/board.json
check "with no session working there is no lead" await shows 'L no lead yet'
key Escape
check "esc goes back to all of it" await shows '◆ all ▾'
