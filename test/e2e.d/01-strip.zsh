check "the strip shows, its first column at the screen's left edge" see '^╭─ 1 one '
check "a row of its own under the strip has a dot per window, centred on it" await dots '●○○'
mouse 35 100 24 M
check "the pointer on it has each window's number and name in place of its dot" see '^ +1 one +2 two +3 three *$'
x=$(col '2 two')
mouse 0 $x 24 M
mouse 0 $x 24 m
key -l i
mouse 35 60 10 M
check "a click on a name goes to its window, and away from the row it is dots again" await dots '○●○'
mouse 35 100 24 M
see '1 one'
mouse 65 100 24 M
mouse 35 60 10 M
check "the wheel down on it goes to the next window" await dots '○○●'
nav_gap
mouse 35 100 24 M
mouse 65 100 24 M
mouse 35 60 10 M
check "and stops at the last" await dots '○○●'
mouse 35 100 24 M
see '1 one'
nav_gap
mouse 64 100 24 M
mouse 35 60 10 M
check "the wheel up, the one before" await dots '○●○'
mouse 35 100 24 M
see '1 one'
x=$(col '1 one')
mouse 0 $x 24 M
mouse 0 $x 24 m
key -l i
mouse 35 60 10 M
await dots '●○○'

# typing and the session list: every key of a sentence is the pane's, or none is
key -l 'echo jhklqnb'
key Enter
check "a sentence with j h k l q n b reaches the pane whole" await typed 'jhklqnb' 2
key C-Space
check "Ctrl+Space opens the menu over the pane" see 'Go to anything'
key Escape
check "and Esc closes it, the pane typed into as before" gone 'Go to anything'
menu p s
check "the menu's pane group gives the session list the keys: SESSIONS in the corner, its keys in the dots' row" await shows '^SESSIONS .*j k session'
key -l 'ytdfuvr'
await drained
check "in the list none of it reaches the pane, and q does not quit" hides 'ytdfuvr'
key -l i
check "i types in the pane again" gone '^SESSIONS'
key -l 'echo back-in'
key Enter
check "and what is typed is the pane's" await typed 'back-in' 2
menu p s
see '^SESSIONS'
key Escape
check "Esc in the list types in the pane too" gone '^SESSIONS'
menu p s
see '^SESSIONS'
mouse 0 60 10 M
mouse 0 60 10 m
check "a click on a pane types in it" gone '^SESSIONS'

# j and k in the session list step to the session below and above, and the list keeps the keys
menu p s
see '^SESSIONS'
key -l j
check "in the list j goes to the next session" await shows '^╭─ 1 solo '
check "and the keys are written under the strip" await shows '^SESSIONS .*j k session'
key -l k
check "k goes back" await shows '^╭─ 1 one '

# the switcher: s lists the Claudes, the sessions and + new session; Enter on a session goes there
key -l s
check "s opens the switcher" see '→ Go to'
check "it lists the sessions in tmux's order, then + new session" see "alpha +[0-9]+ windows?"
key -l j
key Enter
check "Enter on a session goes there, typing in it" await shows '^╭─ 1 solo '
check "and the switcher is closed" gone '→ Go to'
menu p s
see '^SESSIONS'
key -l s
see '→ Go to'
key Escape
check "esc closes it" gone '→ Go to'
menu p s
see '^SESSIONS'
key -l /
check "/ in a pane view opens it too" see '→ Go to'
key Escape
menu p s
see '^SESSIONS'
key -l k
await shows '^╭─ 1 one '
key -l i

