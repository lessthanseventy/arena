# A Swarm project opens on S-A, not the tabs: panels made, running, needs you and sessions, a pane
# that follows the pick, a file read with space, and L to the lead.
next_board
plan_home
look
rm -f $tmp/babylon
mkdir -p $tmp/projects/bounty/findings/matomo
print -r -- $'# Next steps\nrun the map on the 50k band' >$tmp/projects/bounty/NEXT.md
print -r -- $'# Alpha finding\nthe API skips two-factor' >$tmp/projects/bounty/findings/matomo/a.md
print -r -- $'# Beta finding\nan oracle in the search' >$tmp/projects/bounty/findings/matomo/b.md
planless='"plan":{"now":[],"next":[],"goals":[],"made":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}'
swarm_board() {
  print -r -- '{"tickets":[],"projects":[{"name":"bounty","type":"swarm","home":"bounty","repos":["bounty_research"],'\
'"made":[{"path":"NEXT.md","title":"Next steps","folder":"","changed_at":"2026-12-02T00:00:00Z"},'\
'{"path":"findings/matomo/a.md","title":"Alpha finding","folder":"findings/matomo","changed_at":"2026-12-01T00:00:00Z"},'\
'{"path":"findings/matomo/b.md","title":"Beta finding","folder":"findings/matomo","changed_at":"2026-11-30T00:00:00Z"}],'\
'"sessions":[{"id":"lead0001","name":"lead wp sweep","group":"","pinned":'$1',"state":"working","pane":"","cwd":"/x","last_at":"2026-12-03T00:00:00Z"},'\
'{"id":"old00002","name":"matomo pilot","group":"","pinned":false,"state":"stopped","pane":"","cwd":"/x","last_at":"2026-11-30T00:00:00Z"}'$2'],'\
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
check "the panels are made, running, needs you" see ' made .* running .* needs you '
check "and its head does not count what needs you a second time" gone '▲ [0-9]+ needs you'
check "and sessions under them" see ' sessions '
check "a file at the top is its own row" see 'Next steps'
check "a folder is a row with its count" see 'findings/matomo +2'
check "running holds the working session" see '★ lead wp sweep +working'
check "sessions says how many are archived" see 'sessions.*2 archived'
check "the tabs are not shown" gone 'Want      ─ Making'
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
: >$tmp/babylon
click ${(z)$(spot 'lead wp sweep')}
click ${(z)$(spot 'lead wp sweep')}
check "a click on a session, picked or not, sends no command" await shows '★ lead wp sweep'
check "(nothing was asked of babylon)" eval "! grep -q 'session open' $tmp/babylon"
: >$tmp/babylon
swarm_board true ',{"id":"grp00004","name":"scope notes","group":"bounties","pinned":false,"state":"stopped","pane":"","cwd":"/x","last_at":"2026-11-29T00:00:00Z","goal":"map the search oracle","next":"write up the 2FA skip"}'
check "a group stands under its heading, the pinned above it and the loose after" await shows 'bounties'
click ${(z)$(spot 'scope notes')}
check "a click on a session picks it and the foot gives the session's keys" await shows 'r name.*g group.*p pin.*a archive'
key p
check "p pins it through babylon" await last 'session pin grp00004'
key a
check "a archives it" await last 'session archive grp00004'
key r
check "r opens the name at the foot, the old name in it" await shows '❯ scope notes +⏎ save  esc drop'
key Escape
key space
check "space opens the session's card with its cwd" await shows 'cwd +/x'
check "the card shows its goal" see 'goal +map the search oracle'
check "and its next" see 'next +write up the 2FA skip'
key Escape
check "and esc closes it" gone 'cwd +/x'
key A
check "A lists the archived ones" await shows 'old probe · bounties'
key u
check "u unarchives the one picked" await eval "grep -qx 'session unarchive arch0001' $tmp/babylon"
key D
check "D asks before it deletes, and says what stays" await shows 'Claude Code keeps its transcript'
key Escape
check "esc keeps it: nothing deleted" eval "! grep -q 'session delete' $tmp/babylon"
key D
key Enter
check "⏎ deletes it" await eval "grep -qx 'session delete arch0001' $tmp/babylon"
key Escape
check "esc goes back to the kept sessions" gone 'dead end'
click ${(z)$(spot '2 archived')}
check "the 2 archived is a button" await shows 'dead end'
key Escape
check "back on the kept sessions" await gone 'dead end'
: >$tmp/babylon
key n
check "n asks for a name at the foot" await shows '❯ +⏎ save  esc drop'
key -l "my sweep"
key Enter
check "⏎ runs babylon session new with the name" await eval "grep -qx 'session new bounty --name my sweep' $tmp/babylon"
check "and goes to the window it started, by the pane babylon says" await in_session beta
# the very pane the stub opened, so an earlier section leaving the client in beta cannot pass it
check "on the pane babylon opened" await eval '[[ $(inner list-clients -F "#{pane_id}") == $(<$tmp/new_pane) ]]'
check "(not through session open, which would resume a second Claude)" eval "! grep -q 'session open' $tmp/babylon"
: >$tmp/babylon
key n
key Enter
check "an empty name skips --name" await eval "grep -qx 'session new bounty' $tmp/babylon"
check "and passes none" eval "! grep -q -- '--name' $tmp/babylon"
sed -i 's/"sessions":\[.*\],"sessions_archived"/"sessions":[],"sessions_archived"/' $tmp/run/babylon/board.json
check "an empty sessions panel says n starts one" await shows 'n starts one'
swarm_board false ',{"id":"new00003","name":"newest sweep","group":"","pinned":false,"state":"working","pane":"","cwd":"/x","last_at":"2026-12-03T05:00:00Z"}'
check "with none pinned the newest working one is the lead" await shows '★ newest sweep'
sed -i 's/"state":"working"/"state":"stopped"/g' $tmp/run/babylon/board.json
check "with no session working there is no lead" await shows 'L no lead yet'
key Escape
check "esc goes back to all of it" await shows '◆ all ▾'
