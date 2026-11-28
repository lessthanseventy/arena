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
zselect -t 50
mouse 35 100 24 M
mouse 65 100 24 M
mouse 35 60 10 M
check "and stops at the last" await dots '○○●'
mouse 35 100 24 M
see '1 one'
zselect -t 30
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

# insert and normal: every key of a sentence is the pane's, or none is
key -l 'echo jhklqnb'
key Enter
check "in insert a sentence with j h k l q n b reaches the pane whole" await typed 'jhklqnb' 2
key C-Space
check "Ctrl+Space is normal mode, NORMAL in the corner and its key in the dots' row" await shows '^NORMAL .*i insert'
key -l 'ytdfuvr'
zselect -t 50
check "in normal none of it reaches the pane, and q does not quit" hides 'ytdfuvr'
key -l i
check "i is insert again" gone '^NORMAL'
key -l 'echo back-in'
key Enter
check "and what is typed is the pane's" await typed 'back-in' 2
key C-Space
see '^NORMAL'
key Escape
check "Esc in normal is insert too" gone '^NORMAL'
key C-Space
see '^NORMAL'
mouse 0 60 10 M
mouse 0 60 10 m
check "a click on a pane is insert" gone '^NORMAL'

# j and k in normal mode step to the session below and above, and stay in normal
key C-Space
see '^NORMAL'
key -l j
check "in normal mode j goes to the next session" await shows '^╭─ 1 solo '
check "and the keys are written under the strip" await shows '^NORMAL .*j k session'
key -l k
check "k goes back" await shows '^╭─ 1 one '

# the switcher: s lists the Claudes, the sessions and + new session; Enter on a session goes there
key -l s
check "s opens the switcher" see '→ Go to'
check "it lists the sessions in tmux's order, then + new session" see "alpha +[0-9]+ windows?"
key -l j
key Enter
check "Enter on a session goes there, in insert" await shows '^╭─ 1 solo '
check "and the switcher is closed" gone '→ Go to'
key C-Space
see '^NORMAL'
key -l s
see '→ Go to'
key Escape
check "esc closes it" gone '→ Go to'
key C-Space
see '^NORMAL'
key -l /
check "/ in a pane view opens it too" see '→ Go to'
key Escape
key C-Space
see '^NORMAL'
key -l k
await shows '^╭─ 1 one '
key -l i

