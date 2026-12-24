#!/bin/bash
# quick.sh world/truth [seconds] [lines] (WS3): builds and runs one test. Casts that the compiler calls redundant are removed
# from my files, and only errors and the end of the output are shown.
cd "$(dirname "$0")/../../.."
log=/tmp/quick-$(echo $1 | tr / -).log
for i in 1 2 3 4; do
  timeout ${2:-110} python3 scripts/test.py --show $1 > $log 2>&1
  if grep -q "redundant" $log && grep -q " error" $log; then
    python3 tests/world/tools/uncast.py $log
    grep -A4 " error" $log | grep -v instantiated | awk '!s[$0]++' | head -${3:-24}
  else break; fi
done
grep -v "warning:\|\^~\|redundant\|instantiated from" $log | tail -${3:-30}
