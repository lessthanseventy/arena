#!/usr/bin/env zsh
# A picture of arena as the human sees it, without touching their screen or their babylon: arena
# runs in tmux servers of this script's own, on a copy of the live board with the machine's
# palette, takes the keys given, and its screen is drawn to a PNG in the terminal's font.
# babylon is a stand-in that only reads (detail, show) and records everything else it is asked.
# usage: zsh test/look.zsh OUT.png [-s COLSxROWS] [-b BOARD.json] [-f N:MS] [-r FROM-TO] [key …]
#   -f N:MS takes N pictures MS apart with motion on and lays them one under another, for what
#   moves: a still cannot say whether a mark turns. -r keeps only those rows of each (from 1).
#   keys are tmux's names (j, Enter, Tab, M-b …); `sleep:300` waits that many ms between keys.
#   The plan is opened first. The text of the screen is left beside the PNG as OUT.txt.
#   LOOK_REFUSE=WORDS has the stand-in refuse every write in those words, to see a refusal.
set -eu
zmodload zsh/zselect
root=${0:A:h:h}
out=${1:?usage: zsh test/look.zsh OUT.png [-s COLSxROWS] [-b BOARD.json] [key …]}
shift
size=220x51
board=${XDG_RUNTIME_DIR:-/run/user/$UID}/babylon/board.json
frames=1 every=0 keep=
while [[ ${1:-} == -[sbfr] ]]; do
  case $1 in
  -s) size=$2 ;;
  -b) board=$2 ;;
  -f) frames=${2%:*} every=${2#*:} ;;
  -r) keep=${2/-/,} ;;
  esac
  shift 2
done
((frames > 1)) && still= || still=ARENA_REDUCED_MOTION=1
cols=${size%x*} rows=${size#*x}
bin=${ARENA_BIN:-$root/zig-out/bin/arena}
[[ -x $bin ]] || { print -u2 "look: no arena at $bin (mise run build)"; exit 2 }
[[ -r $board ]] || { print -u2 "look: no board at $board"; exit 2 }
real=${commands[babylon]:-}

# /tmp: a tmux socket's path has a length limit
tmp=$(mktemp -d /tmp/arena-look.XXXXXX)
in=arena-look-in-$$ outn=arena-look-out-$$
# arena runs babylon through its tmux server (run-shell), so the server too must find the
# stand-in first: started with the caller's PATH it reaches the live babylon and changes it
# and should a babylon other than the stand-in be found all the same, it has no node to reach
inner() { PATH=$tmp/bin:$PATH BABYLON_URL=http://127.0.0.1:9/ tmux -L $in -f /dev/null "$@" }
outer() { tmux -L $outn -f /dev/null "$@" }
cleanup() {
  outer kill-server 2>/dev/null || true
  inner kill-server 2>/dev/null || true
  rm -f ${TMUX_TMPDIR:-/tmp}/tmux-$UID/{$in,$outn}
  rm -rf $tmp
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP

mkdir -p $tmp/run/babylon $tmp/bin $tmp/.config/ficciones/theme
cp $board $tmp/run/babylon/board.json
[[ -r $HOME/.config/ficciones/theme/palette.sh ]] && cp $HOME/.config/ficciones/theme/palette.sh $tmp/.config/ficciones/theme/
cat >$tmp/bin/babylon <<STUB
#!/bin/sh
echo "\$@" >>$tmp/asked
case "\$1" in detail|show) [ -n "$real" ] && exec env -u BABYLON_URL HOME=$HOME XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-} "$real" "\$@" ;; esac
[ -n "${LOOK_REFUSE:-}" ] && { echo "${LOOK_REFUSE:-}"; exit 1; }
exit 0
STUB
chmod +x $tmp/bin/babylon

inner new-session -d -s look -n one -x 100 -y 30 sh
outer new-session -d -s o -x $cols -y $rows \
  "env -u TMUX PATH=$tmp/bin:$PATH BABYLON_URL=http://127.0.0.1:9/ HOME=$tmp XDG_RUNTIME_DIR=$tmp/run $still $bin -L $in look 2>$tmp/err; cat"
zselect -t 60 || true
outer send-keys -t o M-b
zselect -t 60 || true
for key in "$@"; do
  if [[ $key == sleep:* ]]; then zselect -t $((${key#sleep:} / 10)) || true; continue; fi
  outer send-keys -t o $key
  zselect -t 25 || true
done
zselect -t 40 || true

outer capture-pane -p -t o >${out:r}.txt
# LOOK_TEXT=1: the words of the screen are enough, no picture is drawn
if [[ -n ${LOOK_TEXT:-} ]]; then
  [[ -s $tmp/asked ]] && { print "babylon was asked:"; cat $tmp/asked }
  print ${out:A:r}.txt
  exit 0
fi
shown=$rows
[[ -n $keep ]] && shown=$((${keep#*,} - ${keep%,*} + 1))
{
  print '<!doctype html><meta charset="utf-8"><style>html,body{margin:0;background:#000}'
  print 'pre{margin:22px;font:11pt/19px "ComicShannsMono Nerd Font","Comic Shanns Mono",monospace;color:#ddd;white-space:pre}'
  # a glyph the font lacks comes from another, wider, narrower or taller: each is held to one cell
  print 'b{display:inline-block;width:1ch;height:19px;vertical-align:top;font-weight:inherit}</style>'
  for n in {1..$frames}; do
    outer capture-pane -e -p -t o >$tmp/screen.ansi
    [[ -n $keep ]] && { sed -n "${keep}p" $tmp/screen.ansi >$tmp/kept.ansi; mv $tmp/kept.ansi $tmp/screen.ansi }
    nix shell nixpkgs#aha -c aha --no-header --black <$tmp/screen.ansi |
      sed -E 's/(<[^>]*>)|(&[a-z#0-9]+;|[^<&])/\1<b>\2<\/b>/g; s/<b><\/b>//g' | { print -n '<pre>'; cat; print '</pre>' }
    ((n < frames)) && zselect -t $((every / 10)) || true
  done
} >$tmp/screen.html
browse() { agent-browser --session arena-look-$$ "$@" >/dev/null }
browse set viewport $((cols * 9 + 60)) $(((shown * 19 + 50) * frames + 20))
browse open file://$tmp/screen.html
browse screenshot ${out:A}
browse close
[[ -s $tmp/asked ]] && { print "babylon was asked:"; cat $tmp/asked }
print ${out:A}
