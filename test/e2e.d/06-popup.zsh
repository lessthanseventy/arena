claude alpha:three waiting '{"message": "Claude needs your permission to use Bash"}'
inner switch-client -t alpha:three
await at alpha:three
zselect -t 300
key M-3
zselect -t 300
# the popup: a Claude's pane in another session, read-only, over the strip
inner send-keys -t alpha:three 'echo three-pane-line' Enter
shows '^NORMAL' || key C-Space
see '^NORMAL'

before=$(screen)
beside() { screen | sed -n '24p' }
beside_before=$(beside)
key -l ' '
check "space opens the popup, its head naming the Claude and its window" await shows '^.*╭─ ▲ three .*alpha'
check "and the pane's own line is in it, from the session arena is not in" await shows '│ ?three-pane-line'
check "with live while it follows the pane" await shows ' live'
check "and its keys in the foot" await shows '╰─ j k scroll .*a ask  r reply'
check "no cell outside it has changed its text" eval '[[ $(beside) == "$beside_before" ]]'
key -l 'x'
key -l 'jkgG'
check "a key of its own is not typed into the pane" eval '! screen | grep -q "three-pane-linex"'
key -l q
check "q closes it" await hides '╰─ j k scroll'
check "and the screen is as it was" await eval '[[ $(screen) == "$before" ]]'
key -l ' '
see '╰─ j k scroll'
key Escape
check "Esc closes it too" gone '╰─ j k scroll'

# answering and replying from the popup, without going there
mkdir -p $tmp/run/babylon
print -r -- '{"tickets":[{"id":324,"repo":"arena","title":"Lights","kind":"ticket","status":"doing","priority":"med","claimed_by":"%99",'\
'"claimed_at":"'$(date -u +%Y-%m-%dT%H:%M:%SZ)'","blocked_by":[],"ask":{"id":7,"question":"Keep it?","options":["yes","no"]}}]}' >$tmp/run/babylon/board.json
inner set -p -t beta:solo @arena_claude_branch t324-lights
claude beta:solo prompt
zselect -t 300
key -l j
await at beta:solo
key -l ' '
see '╭─ .*solo'
key -l a
check "a puts babylon's question at the foot with its options numbered" await shows 'answer: Keep it\?'
check "and the options" await shows ' 1 yes +2 no'
key -l 2
check "a digit answers it through babylon" await grep -q '^answer 7 2' $tmp/babylon
check "and the popup stays open" shows '╭─ .* solo'
key -l r
key -l 'hello there'
check "r opens a reply line at the foot" await shows 'reply: hello there'
key Enter
check "and Enter types it into the pane" await eval 'inner capture-pane -p -t beta:solo | grep -q "hello there"'
check "the popup stays open" shows '╭─ .* solo'
key -l q
rm -f $tmp/run/babylon/board.json
zselect -t 300
