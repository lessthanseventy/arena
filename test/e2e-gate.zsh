# What counts a failed step. After a section's first FAIL the steps that follow ran on a screen they
# did not expect, so each one is skipped, and counted, instead of polling ten seconds to fail for
# the wrong cause.
section_failed=0 skipped=0 checking=0

fail() {
  if ((section_failed)); then skipped=$((skipped + 1)); return 0; fi
  print "FAIL  $1"
  screen | sed 's/^/      | /'
  fails=$((fails + 1))
  section_failed=1
}

# A wait outside a check that times out fails the run too.
await() {
  if ((section_failed)); then skipped=$((skipped + 1)); return 0; fi
  poll "$@" && return 0
  ((checking)) || fail "waited for: $*"
  return 1
}

check() {
  local name=$1 passed=0
  shift
  if ((section_failed)); then skipped=$((skipped + 1)); return 0; fi
  checking=1
  "$@" && passed=1
  checking=0
  if ((passed)); then print "ok    $name"; else fail "$name"; fi
}

# says what the section just ended skipped, and starts the next one clean
section_close() {
  ((skipped > 0)) && print "SKIP  $skipped steps after the section's first failure"
  section_failed=0 skipped=0
}
