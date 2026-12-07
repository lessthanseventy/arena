# Babylon's port refusing a connection: the head says babylon is restarting, with the last board
# still under it, and says the orchestrator's own state again once it answers.
plain
rm -f $tmp/babylon $tmp/notified
inner new-session -d -s orchestrator -n orch sh
board_json <<BOARD
{"tickets":[],"plan":{"now":[],"next":[],"goals":[],"landed_today":{"count":0,"newest":[]},"not_planned":{"count":0,"follow_ups":0,"by_repo":{}}}}
BOARD
board_drawn
plan_home
check "babylon answering: the head says the orchestrator's state" await shows '◆ orch idle'
check "and not that babylon restarts" gone 'babylon restarting'
babylon_down
check "babylon refusing connections: the head says so" await shows '◆ babylon restarting'
check "in place of the orchestrator's state, with the board marked as the last read" shows '◆ babylon restarting · last board'
check "and not the orchestrator's state" gone '◆ orch idle'
babylon_up
check "babylon answering again: the head is the orchestrator's" await shows '◆ orch idle'
