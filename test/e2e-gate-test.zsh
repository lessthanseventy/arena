#!/usr/bin/env zsh
emulate -R zsh
# test/e2e-gate.zsh: a section with two failing steps reports one FAIL and the steps it skipped
root=${0:A:h:h}
fails=0
screen() { print screen; }
poll() { "$@" }
source $root/test/e2e-gate.zsh
out=$(
  fails=0
  check one false
  await false
  check two false
  check three true
  section_close
  print "fails=$fails"
)
want=$'FAIL  one\n      | screen\nSKIP  3 steps after the section\'s first failure\nfails=1'
if [[ $out == $want ]]; then print "ok    a section stops at its first failure"; else print "FAIL  got: $out"; exit 1; fi
