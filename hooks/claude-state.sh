#!/bin/sh
# shellcheck disable=SC2016 # jq's own $variables sit in single quotes
# Claude Code's hook for arena: sets the pane option @arena_claude, which arena marks the window
# by, @arena_claude_since, when that last changed, and what it is about: @arena_claude_prompt, the
# turn's prompt, @arena_claude_doing, the tool it is on or what it waits for,
# @arena_claude_title, what the conversation is about, @arena_claude_said, the first line of its
# last answer, @arena_claude_tokens, its context in tokens, @arena_claude_agents, its subagents in
# the background, @arena_claude_background, what its shells there are doing, and
# @arena_claude_branch, the git branch it works on. The same state, as idle |
# working | done | waiting, goes to the session's record at $XDG_RUNTIME_DIR/sessions/<id>.json,
# which the desktop shell, `session` and babylon's meter read; its `prompts` counts the lines the
# human typed (not babylon's, a peer's, nor a task's notification). $1 is the
# event (start | prompt | tool | stop | stopfailure | waiting | answered |
# end), the hook's JSON is on stdin. A hook must never fail a turn: every miss is silent and the
# exit is 0. Without jq the text is left out.
# The record: {v, id, state, since, at, cwd, repo, socket, pane, said, doing, prompts, goal, next}.
# `v` is its shape's major version, 1: a new field does not raise it; one removed, renamed or
# changed in meaning does. A reader ignores fields it does not know, and one that meets a higher
# `v` keeps its last good read and says the record is newer than it.
pane=${TMUX_PANE:-}
# a session outside tmux still has its record; only the pane options are skipped
[ -n "$pane" ] || tmux() { return 0; }
# the retitle subprocess below is a Claude of its own: it has no session worth a record
[ -z "${ARENA_RETITLE:-}" ] || exit 0
json=$(cat)
now=$(date +%s)
# when the session or one of its subagents last did anything, for arena to tell a quiet one
[ "${1:-}" = end ] || tmux set -p -t "$pane" @arena_claude_at "$now" 2>/dev/null
opt() { tmux set -p -t "$pane" "$1" "$2" 2>/dev/null; }
sessions="${XDG_RUNTIME_DIR:-/tmp}/sessions"
# A tool and what it is used on: its command's first line, its file's name, its pattern.
tool_text='.tool_name + " " + (.tool_input | .command // (.file_path // .path // "" | split("/") | last) // .pattern // .description // .url // "" | tostring | split("\n")[0])'
# every event's fields in one jq: a tool call runs this hook three times
{ IFS= read -r sid && IFS= read -r transcript && IFS= read -r cwd && IFS= read -r agent && IFS= read -r doing && IFS= read -r starts; } <<EOF
$(printf '%s' "$json" | jq -r '(.session_id // ""), (.transcript_path // ""), (.cwd // ""), (.agent_id // ""),
	('"$tool_text"' | tostring | gsub("[\t\r\n]"; " ") | .[0:80]),
	(if (.tool_response | type) == "object" and (.tool_response.backgroundTaskId != null or .tool_response.status == "async_launched") then "1" else "" end)' 2>/dev/null)
EOF
case $sid in "" | */* | .*) sid= ;; esac
# The session's record, in state $1 (idle | working | done | waiting | stalled). `session set` writes goal
# and next into the same file, so it is read and written under the lock or they are lost.
record() {
	[ -n "$sid" ] || return 0
	(
		top=$(git -C "${cwd:-.}" rev-parse --show-toplevel 2>/dev/null) || top=$cwd
		[ -d "$sessions" ] || mkdir -m 700 "$sessions" 2>/dev/null
		# without the lock nothing is written: a write over another's would lose its goal and next
		{ exec 9>"$sessions/.$sid.lock" && flock -w 2 9; } 2>/dev/null || exit 0
		prev=$(jq -c . "$sessions/$sid.json" 2>/dev/null)
		[ -n "$prev" ] || prev='{}'
		tmp=$(mktemp "$sessions/.$sid.XXXXXX") || exit 0
		trap 'rm -f "$tmp"; exit 0' HUP INT TERM
		if printf '%s' "$json" | jq --argjson prev "$prev" --arg event "${event:-}" --arg state "$1" \
			--arg repo "${top##*/}" --arg socket "${TMUX%%,*}" --arg pane "$pane" --argjson now "$now" '
			def short: gsub("\\s+"; " ") | if length > 72 then .[:71] + "…" else . end;
			def said: gsub("\\s+"; " ") | capture("^ ?<cross-session-message(?<attrs>[^>]*)>(?<text>.*?)(</cross-session-message>|$)") as $m
				| ($m.attrs | capture("from-name=\"(?<n>[^\"]+)\"").n // "another session") + ": " + ($m.text | sub(" $"; ""))
				| short;
			def typed: $event == "prompt" and (.prompt // "" | test("^\\s*(<(task-notification|agent-message|cross-session-message)|babylon:|Another Claude session|\\[Cross-session (idle|delivery) notice\\])") | not);
			def doing: (.tool_input // {}) as $t | .tool_name as $tool
				| if $t.description then $t.description
					elif $t.file_path then "\($tool) \($t.file_path | sub(".*/"; ""))"
					elif ($t.pattern // $t.url // $t.command) then "\($tool) \($t.pattern // $t.url // $t.command)"
					else $tool end | tostring | short;
			. as $in | { v: 1, id: $in.session_id, state: $state,
			  since: (if $prev.state == $state then $prev.since else $now end),
			  at: $now, cwd: $in.cwd, repo: $repo, socket: $socket, pane: $pane,
			  said: (if $event == "prompt" then ($in.prompt // "" | said // short) else $prev.said end),
			  doing: (if $event == "tool" then ($in | doing) elif $event == "prompt" then null else $prev.doing end),
			  prompts: (($prev.prompts // 0) + (if ($in | typed) then 1 else 0 end)),
			  goal: $prev.goal, next: $prev.next }
			' >"$tmp" 2>/dev/null; then
			mv -f "$tmp" "$sessions/$sid.json"
		else
			rm -f "$tmp"
		fi
	)
}
event=${1:-}
# A line of the hook's JSON, picked out by jq, at most 80 characters. arena reads it between tabs.
text() { command -v jq >/dev/null && printf '%s' "$json" | jq -r "$1"' | tostring | gsub("[\t\r\n]"; " ") | .[0:80]' 2>/dev/null; }
# What the conversation is about: the name it was renamed to, else the topic `retitle` last gave
# it, else the title Claude Code gave it at its start. grep first, as a transcript runs to
# hundreds of megabytes.
title() {
	[ -f "$transcript" ] || return 0
	line=$(grep '"type":"custom-title"' "$transcript" | tail -1)
	[ -n "$line" ] && {
		json=$line text '.customTitle // ""'
		return 0
	}
	topic=$(tmux show -pqv -t "$pane" @arena_claude_topic 2>/dev/null)
	[ -n "$topic" ] && {
		printf '%s\n' "$topic"
		return 0
	}
	line=$(grep '"type":"ai-title"' "$transcript" | tail -1)
	[ -n "$line" ] && json=$line text '.aiTitle // ""'
}
# Claude Code titles a conversation once, at its start; this asks Haiku for its topic now, from the
# last prompts typed, unless it has been renamed. Without TMUX_PANE that Claude's own hooks here
# mark nothing.
retitle() {
	# set empty, no model is called and the title stays Claude Code's own
	model=${ARENA_TITLE_MODEL-haiku}
	[ -n "$model" ] && [ -f "$transcript" ] && command -v claude >/dev/null || return 0
	grep -q '"type":"custom-title"' "$transcript" && return 0
	# a message sent while it works is queued, not a user record; the summary a compaction leaves is not one
	prompts=$(grep -E '"type":"user"|"operation":"enqueue"' "$transcript" | tail -400 | jq -r '
		if .type == "queue-operation" then .content // "" else .message.content end |
		if type == "string" then . else ([.[]? | select(.type == "text") | .text] | join(" ")) end |
		select(length > 0 and (test("^(<|\\[|Another Claude session|This session is being continued)") | not)) |
		gsub("\\s+"; " ") | .[0:300]' 2>/dev/null | uniq | tail -10)
	[ -n "$prompts" ] || return 0
	began=$(grep '"type":"ai-title"' "$transcript" | head -1 | jq -r '.aiTitle // ""' 2>/dev/null)
	now=$(tmux show -pqv -t "$pane" @arena_claude_title 2>/dev/null)
	topic=$(printf 'Began as: %s\nCalled now: %s\nLatest requests, oldest first:\n%s\n' "$began" "$now" "$prompts" |
		env -u TMUX_PANE ARENA_RETITLE=1 timeout 90 claude -p --safe-mode --model "$model" --tools "" --no-session-persistence \
			"Above is how a user's conversation with a coding agent began, what it is called now, and what \
they asked since. Short replies like 'yes' or 'go ahead' continue the work before them. If what it is \
called now still fits the latest requests, reply with it unchanged. Otherwise reply with a title of 2 to 4 \
words for what they are building now, the thing and not a detail of it, title case, nothing else: \
no colon, no quotes, no explanation. Examples: Agents List In Rail; Godot House Scene; Erlang \
Install Fix." 2>/dev/null |
		head -1 | tr -d '"*`' | tr '\t' ' ' | sed 's/.*: *//' | awk '{ NF = NF > 5 ? 5 : NF; print }' | cut -c1-40)
	[ -n "$topic" ] || return 0
	opt @arena_claude_topic "$topic"
	opt @arena_claude_title "$topic"
}
# The branch, "detached" and its commit, or "no repo".
branch() {
	[ -d "$cwd" ] || return 0
	if ! git -C "$cwd" rev-parse --git-dir >/dev/null 2>&1; then
		b='no repo'
	else
		b=$(git -C "$cwd" branch --show-current 2>/dev/null)
		[ -n "$b" ] || b="detached $(git -C "$cwd" rev-parse --short HEAD 2>/dev/null)"
	fi
	opt @arena_claude_branch "$(printf '%s' "$b" | cut -c1-40)"
}
# The context its last answer was given: what was read from cache, written to it, and sent new.
tokens() {
	[ -f "$transcript" ] || return 0
	grep '"type":"assistant"' "$transcript" | tail -1 | jq -r '.message.usage |
		(.input_tokens // 0) + (.cache_read_input_tokens // 0) + (.cache_creation_input_tokens // 0)' 2>/dev/null
}
# What runs in the background is kept in @arena_claude_running, as JSON: an entry of id, type
# and description for each shell and subagent started, until a notification says it finished or
# a stop lists what runs. arena shows that list from @arena_claude_agents, the subagents'
# descriptions with a unit separator between them, each as Claude Code's own list of agents names
# it, and @arena_claude_background, the shells.
running() {
	r=$(tmux show -pqv -t "$pane" @arena_claude_running 2>/dev/null)
	printf '%s' "${r:-[]}"
}
keep() {
	opt @arena_claude_running "$1"
	opt @arena_claude_agents "$(printf '%s' "$1" | jq -r '[.[] | select(.type == "subagent") | .description // "" |
		gsub("[\t\u001f]"; " ") | .[0:80] | select(length > 0)] | join("\u001f")' 2>/dev/null)"
	opt @arena_claude_background "$(json=$1 text 'map(select(.type != "subagent")) | if length == 0 then "" else
		"\(length) shell\(if length > 1 then "s" else "" end): " + (map(.description) | join(" · "))
	end')"
}
# Does $1, a jq filter on the hook's JSON, to the JSON of `running` as $list, keeps what it
# gives and prints it. The list is read, changed and kept under a lock: of two hooks at once,
# each would drop what the other listed. One that cannot take it changes nothing; the next stop
# lists anew.
listed() {
	[ -d "$sessions" ] || mkdir -m 700 "$sessions" 2>/dev/null
	(
		{ exec 8>"$sessions/.pane${pane#%}.running.lock" && flock -w 2 8; } 2>/dev/null || exit 1
		l=$(printf '%s' "$json" | jq -c --argjson list "$(running)" "$1" 2>/dev/null) && [ -n "$l" ] || exit 1
		keep "$l"
		printf '%s' "$l"
	)
}
case ${1:-} in
start)
	# A Claude killed before its SessionEnd (no hook runs) leaves a record. One whose cwd is gone and
	# whose pane is empty or no longer there is provably dead; a live pane keeps it, its next event
	# rewrites it.
	for f in "$sessions"/*.json; do
		[ -e "$f" ] || continue
		{ read -r d && read -r p && read -r s; } <<EOF
$(jq -r '.cwd // "", .pane // "", .socket // ""' "$f" 2>/dev/null)
EOF
		{ [ -z "$d" ] || [ -d "$d" ]; } && continue
		[ "${f##*/}" = "$sid.json" ] && continue
		if [ -n "$p" ]; then
			if [ -n "$s" ]; then
				command tmux -S "$s" display-message -p -t "$p" '' >/dev/null 2>&1 && continue
			else command tmux display-message -p -t "$p" '' >/dev/null 2>&1 && continue; fi
		fi
		id=${f##*/}
		id=${id%.json}
		(
			exec 9>"$sessions/.$id.lock" && flock -w 2 9 2>/dev/null
			rm -f "$f" "$sessions/$id.meter" "$sessions/$id.menard" "$sessions/$id.nudged" "$sessions/$id.checkpoint" "$sessions/.$id.lock"
		)
	done
	# a hook killed mid-write leaves its temp file; one this old is no longer being written
	find "$sessions" -maxdepth 1 -type f -name '.*.??????' -mmin +1 -delete 2>/dev/null
	if [ -e "$sessions/$sid.json" ]; then
		# a resumed session is in a new pane, maybe on a new server: where it is changes, what it was doing does not
		[ -n "$sid" ] && tmp=$(mktemp "$sessions/.$sid.XXXXXX") &&
			if jq -c --arg socket "${TMUX%%,*}" --arg pane "$pane" '.socket = $socket | .pane = $pane' "$sessions/$sid.json" >"$tmp" 2>/dev/null; then
				mv -f "$tmp" "$sessions/$sid.json"
			else
				rm -f "$tmp"
			fi
	else
		record idle
	fi
	exit 0
	;;
# A shell or subagent finishing comes as a prompt, which nobody typed: it is taken off the list.
prompt)
	mark=working
	if [ -n "$(text '.prompt // "" | select(test("^(<(task-notification|agent-message)|Another Claude session)"))')" ]; then
		listed '[.prompt | scan("<task-id>([^<]+)</task-id>|<agent-message from=\"([^\"]+)\"") | .[] | select(.)] as $done |
			$list | map(select(.id as $id | $done | index($id) | not))' >/dev/null
		[ "$(tmux show -pqv -t "$pane" @arena_claude 2>/dev/null)" = "$mark" ] || opt @arena_claude_since "$now"
		opt @arena_claude "$mark"
		record working
		exit 0
	fi
	opt @arena_claude_began "$now"
	opt @arena_claude_took ''
	opt @arena_claude_prompt "$(text '[.prompt // "" | splits("\n") | select(test("\\S"))][0] // ""')"
	opt @arena_claude_doing ''
	opt @arena_claude_said ''
	branch
	t=$(title) && [ -n "$t" ] && opt @arena_claude_title "$t"
	# every fifth prompt the topic is asked again, apart from the turn
	n=$(($(tmux show -pqv -t "$pane" @arena_claude_prompts 2>/dev/null || echo 0) + 1))
	opt @arena_claude_prompts "$n"
	# one at a time: a topic still being asked is not asked again beside it
	[ $((n % 5)) -eq 0 ] && ({ exec 7>"$sessions/.pane${pane#%}.retitle.lock" && flock -n 7; } && retitle) </dev/null >/dev/null 2>&1 &
	;;
# A subagent's tool is its own: the session's state and what it is doing stay as they are, and
# with nothing listed running it is shown as what runs. A shell or subagent the session starts
# in the background is listed.
tool)
	if [ -n "$agent" ]; then
		opt @arena_claude_stirred "$now"
		[ "$(running)" = '[]' ] && opt @arena_claude_background "$(text '"agent " + (.agent_type // "") + ": " + ('"$tool_text"')')"
		exit 0
	fi
	mark=working
	# a call's second and third events say what its first did: the record is not written again
	[ "$(tmux show -pqv -t "$pane" @arena_claude_doing 2>/dev/null)" = "$doing" ] && same=1
	opt @arena_claude_doing "$doing"
	[ -n "$starts" ] && listed 'if .tool_response.backgroundTaskId then
			$list + [{id: .tool_response.backgroundTaskId, type: "shell",
				description: (.tool_input.description // .tool_input.command // "" | split("\n")[0])}]
		elif .tool_response.status == "async_launched" then
			$list + [{id: .tool_response.agentId, type: "subagent", description: (.tool_response.description // "")}]
		else empty end' >/dev/null
	;;
# Claude Code has no hook for a permission prompt's answer (the next event is the tool's end), so
# a watcher reads the pane: once the dialog's footer has shown and is gone, it was answered.
# ElicitationResult is the hook for the other dialog.
waiting)
	mark=waiting
	[ "$(tmux show -pqv -t "$pane" @arena_claude 2>/dev/null)" = waiting ] ||
		opt @arena_claude_before "$(tmux show -pqv -t "$pane" @arena_claude_doing 2>/dev/null)"
	opt @arena_claude_doing "$(text '.message // "" | sub("^Claude needs your permission to use "; "allow ") | sub("^Claude "; "")')"
	if [ -n "$pane" ] && [ "$(text '.notification_type // ""')" = permission_prompt ]; then
		[ -d "$sessions" ] || mkdir -m 700 "$sessions" 2>/dev/null
		(
			# one watcher a pane: a repeated notice does not start a second
			{ exec 6>"$sessions/.pane${pane#%}.watch.lock" && flock -n 6; } 2>/dev/null || exit 0
			shown=
			n=0
			# the case's end marks the pane waiting: the first look comes after it
			while sleep 0.3 && [ $n -lt 12000 ]; do
				[ "$(tmux show -pqv -t "$pane" @arena_claude 2>/dev/null)" = waiting ] || exit 0
				if tmux capture-pane -p -t "$pane" 2>/dev/null | grep -v '^ *$' | tail -n 6 | grep -q 'Esc to cancel'; then
					[ -n "$shown" ] || opt @arena_claude_asked 1
					shown=1
				elif [ -n "$shown" ]; then
					printf '%s' "$json" | sh "$0" answered
					exit 0
				elif [ $n -ge 20 ]; then
					exit 0
				fi
				n=$((n + 1))
			done
		) </dev/null >/dev/null 2>&1 &
	fi
	;;
# The human answered: Claude carries on, on the tool it was at, or on what comes next.
answered)
	[ "$(tmux show -pqv -t "$pane" @arena_claude 2>/dev/null)" = waiting ] || exit 0
	mark=working
	opt @arena_claude_doing "$(tmux show -pqv -t "$pane" @arena_claude_before 2>/dev/null)"
	tmux set -pu -t "$pane" @arena_claude_asked 2>/dev/null
	;;
# Quotes inside the JSON's strings are escaped, so only a field of its own matches. A task not
# yet finished is still there whatever else it is doing: pending, paused, waiting on its own.
stopfailure)
	mark=stalled
	opt @arena_claude_doing ''
	began=$(tmux show -pqv -t "$pane" @arena_claude_began 2>/dev/null)
	[ -n "$began" ] && opt @arena_claude_took "$((now - began))"
	opt @arena_claude_said "$(text '[.error_details // .last_assistant_message // .error // "" | tostring | splits("\n") | gsub("^[#>*\\s-]+|[*`]"; "") | select(test("\\S"))][0] // ""')"
	branch
	;;
stop)
	if printf '%s' "$json" | grep -Eo '"status" *: *"[a-z_]*"' | grep -Evq '"(completed|failed|killed|done)"$'; then mark=background; else mark='done'; fi
	opt @arena_claude_doing ''
	began=$(tmux show -pqv -t "$pane" @arena_claude_began 2>/dev/null)
	[ -n "$began" ] && opt @arena_claude_took "$((now - began))"
	t=$(title) && [ -n "$t" ] && opt @arena_claude_title "$t"
	opt @arena_claude_said "$(text '[.last_assistant_message // "" | tostring | splits("\n") | gsub("^[#>*\\s-]+|[*`]"; "") | select(test("\\S"))][0] // ""')"
	l=$(listed '[.background_tasks[]? | select(.status | IN("completed", "failed", "killed", "done") | not) |
		{id, type, description: (.description // .command // "" | split("\n")[0])}]') && {
		# what is listed is what runs: the grep above stands only where jq is missing
		if [ "$l" = '[]' ]; then mark='done'; else mark=background; fi
	}
	n=$(tokens) && [ -n "$n" ] && opt @arena_claude_tokens "$n"
	branch
	;;
end)
	[ -z "$sid" ] || rm -f "$sessions/$sid.json" "$sessions/$sid.meter" "$sessions/$sid.menard" "$sessions/$sid.nudged" "$sessions/$sid.checkpoint" "$sessions/.$sid.lock" "$sessions/.pane${pane#%}.retitle.lock"
	rm -f "$sessions/.pane${pane#%}.running.lock" "$sessions/.pane${pane#%}.watch.lock"
	for o in @arena_claude @arena_claude_since @arena_claude_prompt @arena_claude_doing @arena_claude_title \
		@arena_claude_topic @arena_claude_prompts @arena_claude_said @arena_claude_tokens @arena_claude_agents @arena_claude_background \
		@arena_claude_running \
		@arena_claude_branch @arena_claude_at @arena_claude_began @arena_claude_took @arena_claude_ctx \
		@arena_claude_stirred @arena_claude_before @arena_claude_asked; do
		tmux set -pu -t "$pane" $o 2>/dev/null
	done
	exit 0
	;;
*) exit 0 ;;
esac
was=$(tmux show -pqv -t "$pane" @arena_claude 2>/dev/null)
[ "$was" = "$mark" ] || opt @arena_claude_since "$now"
opt @arena_claude "$mark"
[ -n "${same:-}" ] && [ "$was" = "$mark" ] && exit 0
case $mark in background) record working ;; *) record "$mark" ;; esac
exit 0
