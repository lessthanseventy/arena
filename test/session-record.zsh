#!/usr/bin/env zsh
emulate -R zsh
# claude-state.sh's session record, $XDG_RUNTIME_DIR/sessions/<id>.json, against a fake tmux
root=${0:A:h:h}
work=$(mktemp -d)
trap 'rm -rf $work' EXIT
mkdir -p $work/bin $work/run $work/repo/lib
git -C $work/repo init -q
mkdir -p $work/opt
# keeps each pane option set in a file, and shows it again
print -r -- '#!/bin/sh
case "$*" in *%dead*) exit 1 ;; esac
case "$1 $2" in
"set -p") printf "%s" "$6" > "'$work'/opt/$5" ;;
"show -pqv") cat "'$work'/opt/$5" 2>/dev/null ;;
esac
exit 0' > $work/bin/tmux
chmod +x $work/bin/tmux
export PATH=$work/bin:$PATH XDG_RUNTIME_DIR=$work/run TMUX=/tmp/tmux-1000/default,1,0 TMUX_PANE=%7
rec=$work/run/sessions/s1.json
bad=0
send() { jq -nc --arg cwd $work/repo/lib "{session_id: \"s1\", cwd: \$cwd} + $2" | sh $root/hooks/claude-state.sh $1 }
is() {
  local got v=ok
  got=$(jq -r "$1" $rec 2>/dev/null)
  [[ $got == $2 ]] || { v=FAIL; bad=1 }
  printf '%-5s %-12s = %-28s %s\n' $v "$1" "$got" "$3"
}
claim() {
  local what=$1; shift
  if "$@"; then print "ok    $what"; else print "FAIL  $what"; bad=1; fi
}

send start '{source: "startup"}'
is .state idle "a new session sits idle"
is .v 1 "the record says its version"
is .said null "having been asked nothing"
is .prompts 0 "and typed nothing"

send prompt '{prompt: "make   the bar\nknow about my sessions"}'
is .state working "a prompt starts work"
is .repo repo "the repo is the git top, not the cwd"
is .socket /tmp/tmux-1000/default "the tmux socket"
is .pane %7 "and the pane"
is .said "make the bar know about my sessions" "what was asked, on one line"
since=$(jq .since $rec)

send tool '{tool_name: "Edit", tool_input: {file_path: "/r/lib/deck.ex", old_string: "a"}}'
is .doing "Edit deck.ex" "a file call names the file"
is .since $since "staying at work keeps since"
send tool '{tool_name: "Bash", tool_input: {command: "ls", description: "List files"}}'
is .doing "List files" "a description wins"
send tool '{tool_name: "TodoWrite", tool_input: {todos: []}}'
is .doing TodoWrite "else the tool"

jq '.goal = "a bar that knows" | .next = "wire the inotify"' $rec > $rec.new && mv $rec.new $rec
send waiting '{notification_type: "permission_prompt", message: "Claude needs your permission to use Bash"}'
is .state waiting "a permission prompt waits on you"
is .doing TodoWrite "and keeps what it was doing"
send tool '{agent_id: "a1", tool_name: "Read", tool_input: {file_path: "/r/x"}}'
is .state waiting "a subagent's tool leaves the state alone"
send stop '{background_tasks: [{status: "running"}]}'
is .state working "a stop with work in the background is still at work"
send stop '{background_tasks: [{status: "completed"}]}'
is .state done "a stop with nothing running is done"
is .said "make the bar know about my sessions" "the ask outlives the turn"
is .goal "a bar that knows" "so does the goal"
is .next "wire the inotify" "and the next step"
send prompt '{prompt: "again"}'
send stopfailure '{error: "rate_limit", error_details: "You are out of usage credits.\nRun /usage-credits", last_assistant_message: "API Error: x"}'
is .state stalled "a turn that ends on an API error is stalled"

send start '{source: "resume"}'
is .state stalled "a resumed session keeps its record"

send prompt '{prompt: "<cross-session-message from=\"uds:/run/x.sock\" from-name=\"orchestrator\" from-mode=\"auto\">Orchestrator here,\nfor #427</cross-session-message>"}'
is .said "orchestrator: Orchestrator here, for #427" "a message from another session says who, not the tag"
send prompt '{prompt: "<cross-session-message from=\"uds:/run/x.sock\">hi</cross-session-message>"}'
is .said "another session: hi" "an unnamed sender"
send prompt '{prompt: "<cross-session-message from=\"u\" from-name=\"\">hi</cross-session-message>"}'
is .said "another session: hi" "an empty sender name"
send prompt '{prompt: "<cross-session-message from=\"u\" from-name=\"a\">one</cross-session-message>\n<cross-session-message from=\"u\" from-name=\"b\">two</cross-session-message>"}'
is .said "a: one" "back-to-back messages show the first"
send prompt '{prompt: "<cross-session-message from=\"u\" from-name=\"a\">one</cross-session-message>\nand then some"}'
is .said "a: one" "text after the closing tag"
send prompt '{prompt: "why <cross-session-message from-name=\"x\">y</cross-session-message> raw?"}'
is .said "why <cross-session-message from-name=\"x\">y</cross-session-message> raw?" "a tag quoted mid-sentence stays as typed"
is .prompts 3 "only the lines typed count: two before, this one, no message from another session"
send prompt '{prompt: "babylon: #859 landed"}'
send prompt '{prompt: "<task-notification><task-id>t1</task-id></task-notification>"}'
is .prompts 3 "a babylon line and a task notification leave it"
send prompt '{prompt: "[Cross-session idle notice] \"orchestrator\", which you asked to be notified when idle, is now idle."}'
is .prompts 3 "an idle notice leaves it"
send prompt '{prompt: "[Cross-session delivery notice] your message to \"orchestrator\" is held."}'
is .prompts 3 "a delivery notice leaves it"
send prompt '{prompt: "and another"}'
is .prompts 4 "a typed line raises it by one"

print '{"session_id": "../x"}' | sh $root/hooks/claude-state.sh tool
claim "a session id cannot leave the dir" test ! -e $work/run/x.json
print 'not json' | sh $root/hooks/claude-state.sh tool
claim "bad input exits 0" test $? = 0

env -u TMUX_PANE sh -c 'jq -nc "{session_id: \"s2\", cwd: \"/\", prompt: \"hi\"}" | sh $0/hooks/claude-state.sh prompt' $root
claim "a session outside tmux still has its record" test "$(jq -r .state $work/run/sessions/s2.json)" = working

send start '{source: "resume"}'
jq '.state = "done"' $rec > $rec.new && mv $rec.new $rec
TMUX_PANE=%8 TMUX=/tmp/other,1,0 send start '{source: "resume"}'
is .pane %8 "a start in a new pane moves the record there"
is .socket /tmp/other "and to its socket"
is .state done "and keeps its state"

ARENA_RETITLE=1 sh -c 'jq -nc "{session_id: \"s3\", cwd: \"/\"}" | sh $0/hooks/claude-state.sh start' $root
claim "the retitle subprocess leaves no record" test ! -e $work/run/sessions/s3.json

mkdir -p $work/gone
print -r -- "{\"id\":\"ghost\",\"cwd\":\"$work/gone\",\"pane\":\"\"}" > $work/run/sessions/ghost.json
print '{}' > $work/run/sessions/ghost.meter
: > $work/run/sessions/ghost.checkpoint
print -r -- "{\"id\":\"alive\",\"cwd\":\"$work/repo\",\"pane\":\"\"}" > $work/run/sessions/alive.json
rmdir $work/gone
send start '{source: "startup"}'
claim "a start sweeps a record whose cwd is gone" test ! -e $work/run/sessions/ghost.json
claim "and its meter" test ! -e $work/run/sessions/ghost.meter
claim "and its checkpoint marker" test ! -e $work/run/sessions/ghost.checkpoint
claim "but leaves one whose cwd exists" test -e $work/run/sessions/alive.json

mkdir -p $work/gone2
print -r -- "{\"id\":\"moved\",\"cwd\":\"$work/gone2\",\"pane\":\"%3\",\"socket\":\"/x\"}" > $work/run/sessions/moved.json
print -r -- "{\"id\":\"deadpane\",\"cwd\":\"$work/gone2\",\"pane\":\"%dead\",\"socket\":\"/x\"}" > $work/run/sessions/deadpane.json
rmdir $work/gone2
send start '{source: "startup"}'
claim "a missing cwd with a live pane is kept" test -e $work/run/sessions/moved.json
claim "a missing cwd with a pane that is gone is swept" test ! -e $work/run/sessions/deadpane.json

# the record as it stands before its end, its times and paths fixed, for the shell's tests to load
mkdir -p $root/test/fixtures
jq --arg work $work '.since = 1767225600 | .at = 1767225600 | .cwd |= "/home/you" + ltrimstr($work)' $rec >$root/test/fixtures/session.golden.json
claim "the golden record is written" test -s $root/test/fixtures/session.golden.json

send prompt '{prompt: "locked"}'
exec {held}>$work/run/sessions/.s1.lock
flock $held
send tool '{tool_name: "Bash", tool_input: {command: "ls", description: "Behind the lock"}}'
exec {held}>&-
is .doing null "a hook that cannot take the record's lock leaves the record as it is"

send waiting '{message: "Claude needs your permission to use Bash\nto run this:\n\trm"}'
claim "what it waits for is one line" test "$(wc -l < $work/opt/@arena_claude_doing)" = 0
claim "with its words kept" test "$(<$work/opt/@arena_claude_doing)" = "allow Bash to run this:  rm"

send tool '{tool_name: "Bash", tool_input: {command: "sleep 9"}, tool_response: {backgroundTaskId: "b1"}}'
exec {held}>$work/run/sessions/.pane7.running.lock
flock $held
send tool '{tool_name: "Bash", tool_input: {command: "sleep 8"}, tool_response: {backgroundTaskId: "b2"}}'
exec {held}>&-
claim "the list of what runs is not written by a hook that cannot take its lock" test "$(jq -c 'map(.id)' $work/opt/@arena_claude_running)" = '["b1"]'
send tool '{tool_name: "Bash", tool_input: {command: "sleep 8"}, tool_response: {backgroundTaskId: "b2"}}'
claim "and is by the next that can" test "$(jq -c 'map(.id)' $work/opt/@arena_claude_running)" = '["b1","b2"]'

: > $work/run/sessions/.s9.Ab12Cd
touch -d '10 minutes ago' $work/run/sessions/.s9.Ab12Cd
: > $work/run/sessions/.s9.Zz99Zz
send start '{source: "resume"}'
claim "a start sweeps a temp file a killed hook left" test ! -e $work/run/sessions/.s9.Ab12Cd
claim "but not one a hook may still be writing" test -e $work/run/sessions/.s9.Zz99Zz
rm -f $work/run/sessions/.s9.Zz99Zz

send tool '{tool_name: "Bash", tool_input: {command: "make"}}'
written=$(stat -c %i $rec)
send tool '{tool_name: "Bash", tool_input: {command: "make"}, tool_response: {stdout: "ok"}}'
claim "a tool call's later event, saying what its first did, leaves the record as it is" test $(stat -c %i $rec) = $written
send tool '{tool_name: "Bash", tool_input: {command: "make test"}}'
claim "and the next call writes it" test $(stat -c %i $rec) != $written
is .doing "Bash make test" "with what it does"

print -r -- '#!/bin/sh
printf "%s\n" "$*" > "'$work'/claude.args"
echo "A New Title"' > $work/bin/claude
chmod +x $work/bin/claude
print -r -- '{"type":"user","message":{"content":"build the thing"}}' > $work/transcript.jsonl
asked() {
  local n=0
  until [[ -e $work/claude.args ]] || (( n++ >= 50 )); do sleep 0.1; done
  [[ -e $work/claude.args ]]
}
print -n 4 > $work/opt/@arena_claude_prompts
ARENA_TITLE_MODEL=sonnet send prompt "{prompt: \"again\", transcript_path: \"$work/transcript.jsonl\"}"
claim "the fifth prompt asks a model for the topic" asked
claim "the model the setting names" grep -q -- '--model sonnet ' $work/claude.args
rm -f $work/claude.args
print -n 9 > $work/opt/@arena_claude_prompts
ARENA_TITLE_MODEL= send prompt "{prompt: \"again\", transcript_path: \"$work/transcript.jsonl\"}"
sleep 1
claim "and none when the setting is empty" test ! -e $work/claude.args

print '{"ctx":41,"model":"Opus 5.5"}' > $work/run/sessions/s1.meter
: > $work/run/sessions/s1.checkpoint
send end '{}'
claim "the end removes the record" test ! -e $rec
claim "and the statusline's meter" test ! -e $work/run/sessions/s1.meter
claim "and the checkpoint marker" test ! -e $work/run/sessions/s1.checkpoint
exit $bad
