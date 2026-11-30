# Plan's ticket modal: its question and options, its whole ticket, its close button, and the doors that open Plan on a ticket.
base_board
look
outer resize-window -t o -x 200 -y 40
zselect -t 300
normal
key b
see "$plan_up"
key M-b
gone "$plan_up"
outer resize-window -t o -x 200 -y 40
zselect -t 100
$bin -L $in plan 7
see 'Made ─ › tlon'
: >$tmp/babylon
key ' '
check "a ticket's modal opened from a repo's row shows the question and its options by number" see '2 blue'
key 2
checked() { [[ -f $tmp/babylon && $(tail -1 $tmp/babylon) == 'answer 5 2' ]] }
check "and a number answers it through babylon" await checked
check "and closes it" gone '2 blue'
touch $tmp/refuse
key ' '
key 1
refused() { [[ -f $tmp/notified && $(<$tmp/notified) == *'babylon: no session to answer'* ]] }
check "and an answer babylon refuses says why" await refused
rm $tmp/refuse
key ' '
check "space on a row and o show the picked ticket's whole ticket, as babylon tells it" see 'the whole of it'
check "with its close button in the foot" see 'q close'
check "and a send-back's reason whole in it, on as many rows as it takes" see 'last words of it are never cut off'
key j j j j j
check "and j scrolls it no further than its last line" see 'the whole of it'
key Escape
check "Escape puts it away" gone 'the whole of it'
key ' '
see 'the whole of it'
key q
check "q closes it too" gone 'the whole of it'
nofile() { [[ -z $(print -l $tmp/run/babylon/detail-*-7.txt(N)) ]] }
check "leaving no file of it behind" await nofile
close_at() { local l=$(settled | grep -m1 "q close"); print $(( ${#${l%%q close*}} + 1 )) $(settled | grep -n -m1 "q close" | cut -d: -f1) }
key ' '
see 'the whole of it'
mouse 0 ${(z)$(close_at)} M
check "a click on the modal's close button puts it away" gone 'the whole of it'
key ' '
see 'the whole of it'
foot_at=(${(z)$(close_at)})
mouse 0 $(( foot_at[1] - 20 )) $(( foot_at[2] - 3 )) M
check "a click inside the modal leaves it open" eval 'settled | grep -qE "the whole of it"'
mouse 0 70 39 M
check "and a click outside it closes it" gone 'the whole of it'
$bin -L $in plan 7
check "arena plan and a ticket's id, run elsewhere, opens Plan with the pick on it, gone into the repo holding it" see 'Made ─ › tlon'
check "so that its row is picked, its keys in the foot" see '⏎ start'
key ' '
see 'the whole of it'
arena_pid=$(pgrep -x -P $(outer display -p -t o '#{pane_pid}') arena)
kill -STOP $arena_pid
key Escape
$bin -L $in plan 8
zselect -t 10
kill -CONT $arena_pid
zselect -t 10
check "an Escape typed before arena plan moved the pick put the modal away, not Plan after" gone 'the whole of it'
key ' '
check "and the pick is on the new ticket, in the standing alone it is in" see '⏎ go'
key ' '
outer resize-window -t o -x 121 -y 24
two=$(inner list-panes -s -t alpha -F '#{pane_id}' | sed -n 2p)
$bin -L $in show $two
check "arena show and a pane opens it in the middle column, its path starting with the tab" await shows 'making › (renamed|two)'
key Escape
$bin -L $in plan 7
see 'Made ─ › tlon'
$bin -L $in show $two
check "and a show with Plan open opens it in the column too, the tab the pick is on" await shows 'want › (renamed|two)'
key Escape
key Escape
key Escape
gone "$plan_up"
shows '^NORMAL' || key C-Space
see '^NORMAL'
key -l '#'
key -l 7
key Enter
check "# in normal mode and a ticket's number open that ticket's modal over Plan" see 'the whole of it'
key Escape
check "Esc puts the modal away" gone 'the whole of it'
zselect -t 10
key Escape
check "and Escape comes back out of the repo it went into" see "ideas, not yet steps"
key Escape
check "and then closes Plan" gone "$plan_up"
leave "plan modal"
