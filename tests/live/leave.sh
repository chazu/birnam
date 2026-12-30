#!/bin/sh
# leave.sh COMMAND EXPECTED FILE NAME LAST: run the file with -l 1 to -l LAST.
# Each method leaves its machine code at one operation, and the interpreter
# continues it.  The output must not change.

command=$1 expected=$2 file=$3 name=$4 last=$5 failed=0 n=1
while [ $n -le $last ]; do
  output=build/live/$name-$n.out
  env $command -l $n $file > $output 2>&1
  echo "exit $?" >> $output
  if cmp -s $expected $output; then rm $output; else echo "FAIL: $name -l $n"; failed=1; fi
  n=$((n + 1))
done
[ $failed = 0 ] && echo "live: $name leaves its machine code at $last operations"
exit $failed
