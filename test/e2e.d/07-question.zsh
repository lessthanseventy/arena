claude alpha:three waiting '{"message": "Claude needs your permission to use Bash"}'
inner switch-client -t alpha:three
await at alpha:three
await current three
settled >/dev/null
key M-3
normal
key -l j
await at beta:solo
# Claude Code's own question, on the screen
inner send-keys -t alpha:three "printf 'Do you want to proceed?\n❯ 1. Yes\n  2. No\n'" Enter
key -l k
await at alpha:three
key -l ' '
see '╭─ ▲ three'
see 'Do you want to proceed'
key -l a
check "its own question is read from the screen, with its options" await shows 'answer: Do you want to proceed\?'
check "and the options" await shows ' 1 Yes +2 No'
key -l 2
check "a digit is typed into the pane" await eval 'inner capture-pane -p -t alpha:three | grep -q "sh-5.3\$ 2"'
key -l q
claude alpha:three end
claude beta:solo end

normal; key j
await at beta:solo
claude beta:solo tool
claude beta:solo stop
in_view_cleared() { [[ -z $(inner show -pqv -t beta:solo @arena_claude) ]] }
check "a done Claude in view is taken as looked at" await in_view_cleared
for w in $(inner list-windows -t alpha -F "#{window_index}"); claude alpha:$w stop
key M-k
looked() { [[ -z $(inner show -pqv -t "alpha:$(inner display -p -t alpha '#{window_index}')" @arena_claude) ]] }
await looked
settled >/dev/null
own_replies() { ! screen | grep -qE '│[01] [01] [01] [01] [01] [01] ' }
check "and going to one leaves every pane its own reply" own_replies
for w in $(inner list-windows -t alpha -F "#{window_index}"); claude alpha:$w end
normal; key j Enter
see '╭─ 1 solo '


key 'echo hello brave world' Enter
see '│hello brave world'
row=$(settled | grep -n '│hello brave world' | cut -d: -f1)
mouse 0 8 $row M
mouse 32 18 $row M
mouse 0 18 $row m
copied() { [[ $(outer show-buffer 2>/dev/null) == $1 ]] }
check "dragging selects text and copies it" await copied 'brave world'

highlit() { outer capture-pane -p -e -t o | grep -q $'\e\\[7mbrave' }
key M-/
key 'brave' Enter
check "Alt+/ finds text in the history" await highlit
key Escape

normal; key m
key w b
check "the menu opens the browser in a window of its own, in view" see '╭─ [0-9] browser ─'
check "running terminal-browser on its start page, for new tabs too" see '│browser-stub 1 terminal-browser://start'
key Enter
gone 'browser-stub'

key 'exit' Enter
# three was the last window dropped on alpha, which makes it the one alpha shows
check "a session ending moves arena to one that is left" see '╭─ 3 three '
check "and the session is gone" await sessions 1

