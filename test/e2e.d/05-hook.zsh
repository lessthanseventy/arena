windows alpha "one two three" && inner rename-window -t alpha:two renamed
dots '●○○' && key M-l
await dots '○●○'
# arena's Claude Code hook, as Claude Code runs it in a pane of the session: event, then its JSON
inner send-keys -t alpha:one 'echo news' Enter
await pane_said alpha:one news
check "output alone marks no window" holds dots '○●○'
claude alpha:one prompt
check "a Claude working marks its window's dot ◐" await dots '◐●○'
claude alpha:one stop '{"background_tasks": [{"id": "b1", "status": "running"}]}'
check "between turns, with work in the background, ◔" await dots '◔●○'
claude alpha:one stop '{"last_assistant_message": "\"status\": \"running\"", "background_tasks": []}'
check "done and not looked at, ◉, whatever its last words say" await dots '◉●○'
claude alpha:three waiting
check "waiting on an answer, ▲, in another window's dot" await dots '◉●▲'
opt() { inner show -pqv -t alpha:one @arena_claude_$1 }
is_opt() { [[ $(opt $1) == $2 ]] }
claude alpha:one prompt $'{"prompt": "\\n  \\nfix the \\"rail\\"\\nand the rest"}'
check "the prompt's first line with words in it is kept" is_opt prompt 'fix the "rail"'
claude alpha:one tool '{"tool_name": "Bash", "tool_input": {"command": "mise run check\nand more"}}'
check "a command is the tool's first line" is_opt doing 'Bash mise run check'
since=$(opt since)
claude alpha:one tool '{"tool_name": "Edit", "tool_input": {"file_path": "/src/app.zig", "old_string": "a"}}'
check "a file is the tool's name of it" is_opt doing 'Edit app.zig'
check "still working, the time it began working stays" is_opt since $since
claude alpha:one tool '{"tool_name": "TodoWrite", "tool_input": {"todos": []}}'
check "a tool with nothing to name is its name" is_opt doing 'TodoWrite '
claude alpha:one waiting '{"message": "Claude needs your permission to use Bash"}'
check "waiting, what it waits for, in short" is_opt doing 'allow Bash'
stamped() { [[ -n $(opt since) && $(opt since) -le $(date +%s) ]] }
check "and when it began waiting" stamped
# no hook says a permission prompt was answered: the pane's dialog going away does
claude alpha:one tool '{"tool_name": "Bash", "tool_input": {"command": "sleep 30"}}'
inner send-keys -t alpha:one 'clear; printf "Do you want to proceed?\n  Esc to cancel\n"' Enter
footer() { inner capture-pane -p -t alpha:one | grep -q 'Esc to cancel$' }
await footer
claude alpha:one waiting '{"notification_type": "permission_prompt", "message": "Claude needs your permission to use Bash"}'
sleep 1
check "a permission prompt on the screen is still waiting" is_opt doing 'allow Bash'
inner send-keys -t alpha:one 'clear' Enter
answered() { [[ $(inner show -pqv -t alpha:one @arena_claude) == working && $(opt doing) == 'Bash sleep 30' ]] }
check "answered, it is working on the tool at once, not when the tool ends" await answered
claude alpha:one waiting '{"message": "Claude needs your permission to use Bash"}'
claude alpha:one answered '{}'
check "an elicitation's answer is working too" await answered
claude alpha:one tool "{\"tool_name\": \"Bash\", \"tool_input\": {\"command\": \"$(printf 'x%.0s' {1..100})\"}}"
check "the text is at most 80 characters" is_opt doing "Bash $(printf 'x%.0s' {1..75})"
claude alpha:one stop
check "a stop leaves the prompt" is_opt prompt 'fix the "rail"'
check "and nothing doing" is_opt doing ''
claude alpha:one prompt
claude alpha:one stopfailure '{"error": "rate_limit", "error_details": "You are out of usage credits.\nRun /usage-credits"}'
marked() { [[ $(inner show -pqv -t alpha:one @arena_claude) == stalled ]] }
check "a turn that ends on an API error is stalled, not working" marked
check "and says the error's first line" is_opt said 'You are out of usage credits.'
claude alpha:one end
claude alpha:three end
check "a session's end takes its mark off" await dots '○●○'
unset_all() { [[ -z $(inner show -p -t alpha:one | grep arena_claude) ]] }
check "and every option the hook set" unset_all
claude alpha:three waiting '{"message": "Claude needs your permission to use Bash"}'
claude alpha:one prompt '{"prompt": "go"}'
claude beta:solo tool '{"tool_name": "Read", "tool_input": {"file_path": "/a/b.zig"}}'
claude alpha:three end
claude alpha:one end
claude beta:solo end

transcript=$tmp/transcript.jsonl
{
  print -r -- '{"type":"ai-title","aiTitle":"Started Here"}'
  for p in one two; print -r -- '{"type":"user","message":{"content":"ask '$p'"}}'
  print -r -- '{"type":"user","message":{"content":[{"type":"tool_result","content":"no"}]}}'
  print -r -- '{"type":"user","message":{"content":"<command-name>/clear</command-name>"}}'
  print -r -- '{"type":"user","message":{"content":"This session is being continued from a previous conversation"}}'
  print -r -- '{"type":"queue-operation","operation":"enqueue","content":"ask three"}'
} >$transcript
said() { claude alpha:one $1 '{"prompt": "p", "transcript_path": "'$transcript'"}' }
titled() { [[ $(inner show -pqv -t alpha:one @arena_claude_title) == $1 ]] }
said prompt
check "a Claude is called by the title its conversation began with" titled 'Started Here'
repeat 4 said prompt
check "every fifth prompt Haiku is asked what it is about now" await titled 'Topic From Haiku'
asked() { [[ $(<$tmp/asked) == $'Began as: Started Here\nCalled now: Started Here\nLatest requests, oldest first:\nask one\nask two\nask three' && -z $(<$tmp/asked-pane) ]] }
check "from what was typed, sent while it worked too, with no pane for its own hooks to mark" asked
said stop
check "a stop keeps that topic" titled 'Topic From Haiku'
print -r -- '{"type":"custom-title","customTitle":"Named By Hand"}' >>$transcript
said stop
check "a conversation renamed is called by its name" titled 'Named By Hand'
rm $tmp/asked
repeat 5 said prompt
check "and Haiku is not asked again" holds test ! -e $tmp/asked
print -r -- '{"type":"assistant","message":{"usage":{"input_tokens":4,"cache_read_input_tokens":253118,"cache_creation_input_tokens":68}}}' >>$transcript
claude alpha:one stop '{"last_assistant_message": "## **Done.** It loads\nmore", "cwd": "'$src'", "transcript_path": "'$transcript'",
  "background_tasks": [{"id": "a1", "type": "subagent", "status": "running", "description": "Explore the rail"},
    {"id": "b1", "type": "shell", "status": "running", "command": "sleep 9\nmore"}, {"id": "b0", "type": "shell", "status": "done", "command": "x"}]}'
check "a stop keeps the first line of its answer, plain" is_opt said 'Done. It loads'
check "its subagents still in the background" is_opt agents 'Explore the rail'
check "and the shells there" is_opt background '1 shell: sleep 9'
check "the context its last answer was given" is_opt tokens 253190
check "and the branch it works on" is_opt branch "$(worked_on | cut -c1-40)"
claude alpha:one tool '{"agent_id": "a1", "agent_type": "Explore", "tool_name": "Grep", "tool_input": {"pattern": "rail"}}'
check "a subagent's tool leaves the session as it was" [ "$(opt doing)" = '' -a "$(inner show -pqv -t alpha:one @arena_claude)" = background ]
check "and what runs as it was" [ "$(opt agents)" = 'Explore the rail' -a "$(opt background)" = '1 shell: sleep 9' ]
claude alpha:one prompt '{"prompt": "<task-notification>\n<task-id>b1</task-id>\n<status>completed</status>\n</task-notification>"}'
check "a shell's notice that it finished takes it off" [ "$(opt agents)" = 'Explore the rail' -a "$(opt background)" = '' ]
check "and is not taken for a prompt" is_opt prompt 'p'
claude alpha:one prompt '{"prompt": "<agent-message from=\"a1\">\ndone\n</agent-message>"}'
check "nor is a subagent's, which takes it off too" is_opt agents ''
claude alpha:one stop '{"last_assistant_message": "Waiting", "background_tasks": [{"id": "a4", "type": "subagent", "status": "waiting", "description": "Hug it"},
  {"id": "b4", "type": "shell", "status": "completed", "command": "x"}]}'
check "a subagent waiting on its own work at a stop is still what runs" is_opt agents 'Hug it'
check "and the session has work in the background" [ "$(inner show -pqv -t alpha:one @arena_claude)" = background ]
claude alpha:one prompt '{"prompt": "<agent-message from=\"a4\">\ndone\n</agent-message>"}'
claude alpha:one stop '{"last_assistant_message": "Waiting", "background_tasks": [{"id": "a5", "type": "subagent", "description": "No word"}]}'
check "one with no status is listed" is_opt agents 'No word'
check "and the session has it in the background too" [ "$(inner show -pqv -t alpha:one @arena_claude)" = background ]
claude alpha:one prompt '{"prompt": "<agent-message from=\"a5\">\ndone\n</agent-message>"}'
claude alpha:one tool '{"agent_id": "a2", "agent_type": "Plan", "tool_name": "Grep", "tool_input": {"pattern": "rail"}}'
check "with nothing running, a subagent's tool is shown as what runs" is_opt background 'agent Plan: Grep rail'
claude alpha:one tool '{"hook_event_name": "PostToolUse", "tool_name": "Bash", "tool_input": {"command": "sleep 9", "description": "Soak it"},
  "tool_response": {"backgroundTaskId": "b2"}}'
check "a shell put in the background is listed" is_opt background '1 shell: Soak it'
claude alpha:one tool '{"hook_event_name": "PostToolUse", "tool_name": "Agent", "tool_input": {},
  "tool_response": {"status": "async_launched", "agentId": "a3", "description": "Review it"}}'
check "and an agent sent off" [ "$(opt agents)" = 'Review it' -a "$(opt background)" = '1 shell: Soak it' ]
claude alpha:one tool '{"hook_event_name": "PostToolUse", "tool_name": "Agent", "tool_input": {},
  "tool_response": {"status": "async_launched", "agentId": "a6", "description": "Test it"}}'
check "a second one after it, a unit separator between" is_opt agents $'Review it\x1fTest it'
inner set -p -t alpha:one @arena_claude_began $(($(date +%s) - 3725))
claude alpha:one stop '{"last_assistant_message": "Done. It loads"}'
took() { [[ $(opt took) == 372[56] ]] }
check "a stop says how long its turn took" took
claude alpha:one prompt '{"prompt": "go on"}'
inner set -p -t alpha:one @arena_claude_at $(($(date +%s) - 700))
inner set -p -t alpha:one @arena_claude_ctx 88
mkdir $tmp/norepo
claude alpha:one stop '{"cwd": "'$tmp/norepo'"}'
check "outside a repo, no repo" is_opt branch 'no repo'
git -C $tmp/norepo init -q && git -C $tmp/norepo -c user.name=e2e -c user.email=e2e@localhost commit -q --allow-empty -m one &&
  git -C $tmp/norepo checkout -q --detach
claude alpha:one stop '{"cwd": "'$tmp/norepo'"}'
check "on no branch, detached and its commit" is_opt branch "detached $(git -C $tmp/norepo rev-parse --short HEAD)"
said end
check "the end takes the title and its count off too" await [ -z "$(inner show -p -t alpha:one | grep arena_claude)" ]

in_view_cleared() { [[ -z $(inner show -pqv -t alpha:renamed @arena_claude) ]] }
claude alpha:renamed prompt
claude alpha:three waiting '{"message": "Claude needs your permission to use Bash"}'
await dots '○●▲'
check "a Claude out of view come to wait is a desktop notification" await eval '[[ $(tail -1 $tmp/notified 2>/dev/null) == "-a|arena|--hint=string:x-canonical-private-synchronous:arena-%"*"|--|three|allow Bash|" ]]'
told=$(wc -l <$tmp/notified)
claude alpha:renamed stop '{"last_assistant_message": "All done"}'
await in_view_cleared
check "and the one in view is not" [ $(wc -l <$tmp/notified) -eq $told ]
told=$(wc -l <$tmp/notified)
# short: the hook clips a notice's words to 80 characters, and a long checkout name makes $tmp longer than that
# outside $tmp, so nothing removes it after: clear one a failed run left under the same pid
ran=/tmp/e2e-ran-$$
rm -f $ran
for round in 1 2; do
  claude alpha:three stop '{"last_assistant_message": "$(touch '$ran') \"q\" `x` #{pane_id}"}'
  await dots '○●◉'
  claude alpha:three prompt
  await dots '○●◐'
done
check "a Claude cycling between working and done is no notice" [ $(wc -l <$tmp/notified) -eq $told ]
claude alpha:three stopfailure '{"error": "rate_limit", "error_details": "$(touch '$ran') \"q\" `x` #{pane_id}"}'
await dots '○●✖'
check "a Claude out of view come to stall is no notice" [ $(wc -l <$tmp/notified) -eq $told ]
check "and its words are run by no shell" [ ! -e $ran ]
claude alpha:three prompt
await dots '○●◐'
claude alpha:three waiting '{"message": "Claude needs your permission to use $(touch '$ran') \"q\" `x` #{pane_id}"}'
await dots '○●▲'
hostile='allow $(touch '$ran') "q" `x` #{pane_id}'
wait_notice() { [[ $(tail -1 $tmp/notified) == "-a|arena|--hint=string:x-canonical-private-synchronous:arena-%"*"|--|three|$hostile|" ]] }
check "a notice gives a waiting Claude's words as they are" await wait_notice
check "run by no shell, nor by tmux" [ ! -e $ran ]
claude alpha:three prompt
await dots '○●◐'
claude alpha:three waiting '{"message": "Claude needs your permission to use Bash"}'
await dots '○●▲'
strip_at=$(inner list-clients -F '#{session_name}:#{window_name}')
key M-n
check "Alt+n opens the Claude that most wants looking at in the middle column" await shows 'making › three'
check "and visits no window of the strip" at $strip_at
key M-n
check "and stays where it is with no other waiting or done" shows 'making › three'
key Escape
key q
key Enter
claude alpha:one waiting '{"message": "Claude is waiting for your input"}'
inner set -p -t alpha:one @arena_claude_since $(($(date +%s) - 100))
await dots '▲●▲'
key M-n
check "with another, Alt+n opens the longer waiting first" await shows 'making › one'
key M-n
check "then goes on to the next" await shows 'making › three'
key M-n
check "and round to the first" await shows 'making › one'
key M-N
check "Alt+N goes back" await shows 'making › three'
key M-n
await shows 'making › one'
claude alpha:one end
await hides 'one · waiting'
key M-n
check "from a Claude not listed, Alt+n goes to the first" await shows 'making › three'
key Escape
key q
key Enter
await dots '○●▲'

