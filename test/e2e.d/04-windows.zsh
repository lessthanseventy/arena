wide() { [[ $(inner display -p -t alpha:one '#{window_width} #{@arena_width}') == $1 ]] }
# a ; that ends an argument ends the command for tmux, unless escaped
key -l $'\e\\;'
check "Alt+; makes the window narrower" see '╭─ 1 one ─{73}╮'
check "and tmux has it that wide, and keeps the width" await wide '81 69'
key "M-'"
check "Alt+' makes it wider" see '╭─ 1 one ─{86}╮'

mouse 0 4 1 M
mouse 32 111 1 M
mouse 32 113 1 M
mouse 32 116 1 M
mouse 0 116 1 m
check "a title dropped on another column takes its place, and goes no further" await windows alpha 'two one three'
see '─╮ ╭─ 2 one '
mouse 0 22 1 M
mouse 32 2 1 M
mouse 0 2 1 m
check "and back" await windows alpha 'one two three'
see '^╭─ 1 one '

key M-l
check "Alt+l focuses the next window, its neighbour peeking" see '─╮ ╭─ 2 two ─'
key 'echo e2e-$((6*7))' Enter
check "typing reaches the focused pane" see 'e2e-42'
lists; key j; key -l i
check "in the session list j goes to the next session" see '╭─ 1 solo '
key M-k
check "Alt+k comes back, to the window left" see '╭─ 2 two '
inner new-window -d -t beta: -n second sh
server=$(inner display -p '#{pid}')
lists
kill -STOP $server
key j M-2
await drained
kill -CONT $server
beta_at() { [[ $(inner display -p -t beta: '#{window_name}') == $1 ]] }
check "Alt+2 typed before tmux has switched sessions selects the window of the session asked for" await beta_at second
kill -STOP $server
key -l i
check "a tmux that has stopped answering is said in the foot" await shows 'tmux not answering · [0-9]+s'
kill -CONT $server
check "and no longer once it answers" gone 'tmux not answering'
key BSpace
key M-k
inner kill-window -t beta:second
# wheel 64 and 65 are up and down, 66 and 67 left and right
mouse 65 81 10 M
mouse 67 81 10 M
mouse 65 81 10 M
nav_gap
mouse 66 81 10 M
nav_gap
check "a sideways wheel among a swipe down is not a step, nor is one on its own" current two
repeat 3 mouse 66 81 10 M
check "three sideways the same way are a step" await current one
nav_gap
repeat 8 mouse 67 81 10 M
nav_gap
check "a swipe steps once however far it goes" await current two
key M-h
await current one
key M-l
see '╭─ 2 two '

inner send-keys -t beta:solo "clear; printf '%%end 1 1 1\\n%%begin 1 1 1\\n'" Enter
lists; key j; key -l i
see '╭─ 1 solo '
check "a pane showing lines like tmux's own replies is drawn whole" see '│%begin 1 1 1 '
key M-k
see '╭─ 2 two '

key M-J
check "Alt+J moves the session down, and its place is kept in tmux" await order 1beta2alpha
key M-K
check "Alt+K moves it up" await order 1alpha2beta

lists; key -l s
see '→ Go to'
key -l jj
key Enter
check "Enter on the switcher's + new session makes a session" await sessions 3
lists; key -l s
see '→ Go to'
key -l jj
key -l x
check "x on a session of the switcher asks before closing it" see 'Close session [0-9]+\?'
key y
check "and closes it" await sessions 2
key M-k
see '╭─ 2 two '

key C-Space
check "Ctrl+Space opens the menu on what the keys go to, a group of actions under each letter" see '◆ alpha: two'
check "the groups in two columns" see '▸ +Ticket +t +▸ +Window +w'
key s
check "a group's letter goes into it" see '◆ session'
key g
check "what cannot be had here keeps its key, and pressing it says why" see '✗ no Claude is on it'
key BSpace
check "Backspace is back to the root" see '▸ +Ticket +t'
key w
check "w holds the window's menu" see 'New window +n'
key Escape
check "Escape goes back to the root" see '▸ +Ticket +t'
key Escape
check "and Escape there closes it" gone '▸ +Ticket +t'
gone '◆ alpha: two'

key C-Space
key w v
check "the menu splits the pane" await panes 2
check "and the split is drawn" see 'echo e2e.* │sh-[0-9.]+\$ +│'
wrote() { grep -q -- "$1" $tmp/raw }
first() { [[ $(inner list-panes -t alpha:two -F '#{pane_width}' | head -1) -eq $1 ]] }
mouse 35 61 5 M
check "over the line between panes the pointer is the one for resizing" await wrote $'\e]22;ew-resize'
mouse 0 61 5 M
mouse 32 54 5 M
mouse 0 54 5 m
check "dragging the line resizes the panes" await first 40

key C-Space
key w r
key 'renamed' Enter
check "the menu renames the window" see '╭─ 2 renamed '

key 'cat -v' Enter
key M-p
key Enter
check "in insert, Alt+p reaches the pane: Claude Code's model picker is its own" see '\^\[p'
key C-c
key 'stty -echo -icanon; cat -v' Enter
key C-Enter S-Enter
check "in insert, Ctrl+Enter and Shift+Enter reach the pane as their own keys, so Claude Code sends a queued message now and adds a line" see '\^\[\[27;5;13~\^\[\[27;2;13~'
key C-c
key 'stty sane' Enter
lists; key /
check "in the session list / opens the jump prompt" see '→ Go to'
key 'sol'
check "and finds a Claude's window by its name" see '› solo'
key 'o' Enter
check "/ jumps to a window of another session" see '╭─ 1 solo '

lists; key O
check "O in the session list shows every session's windows" see '╭─ 1 one ─+╮ ╭─ 2 renamed '
mouse 0 64 4 M
mouse 32 4 4 M
mouse 0 4 4 m
check "a picture dropped on another takes its place" await windows alpha 'three one renamed'
see '╭─ 1 three ─+╮ ╭─ 2 one '
mouse 0 4 4 M
mouse 32 64 4 M
mouse 0 64 4 m
check "and back" await windows alpha 'one renamed three'
see '╭─ 1 one ─+╮ ╭─ 2 renamed '
mouse 0 64 4 M
mouse 32 4 12 M
mouse 0 4 12 m
check "on one of another session, it goes there in front of it" await windows beta 'three solo'
see '╭─ 1 three ─+╮ ╭─ 2 solo '
mouse 0 4 12 M
mouse 32 74 4 M
mouse 0 74 4 m
check "and on the rest of a session's row, to that session's end" await windows alpha 'one renamed three'
see '╭─ 3 three '
key Escape
check "Escape leaves the overview" see '╭─ 1 solo ─{40}'

pane_fits() { [[ $(inner display -p -t beta:solo '#{pane_width}') == $(( $(outer display -p -t o '#{window_width}') - 2 )) ]] }
await pane_fits
settled >/dev/null
edge() {
  local i
  for i in 1 2 3; do
    key 'printf "\033[%dGX\bY\n" $(tput cols)' Enter
    poll shows ' Y│$' && return 0
  done
  return 1
}
check "a step back from the last column lands where tmux puts it" edge
lists; key k
key -l i

