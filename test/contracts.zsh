#!/usr/bin/env zsh
emulate -R zsh
# CONTRACTS.md against arena's source: each shared name is still in the file the list names
root=${0:A:h:h}
bad=0 n=0
while IFS='|' read -r _ _ _ _ has file _; do
  has=${${has//\`/}//[[:space:]]/} file=${${file//\`/}//[[:space:]]/}
  [[ -n $has && -n $file && $file != inarena* && $file != ---* ]] || continue
  (( n++ ))
  if grep -qF -- $has $root/$file 2>/dev/null; then print "ok    $file has $has"; else print "FAIL  $file has no $has"; bad=1; fi
done < $root/CONTRACTS.md
(( n >= 10 )) || { print "FAIL  read only $n rows of CONTRACTS.md"; bad=1 }
exit $bad
