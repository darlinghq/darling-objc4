#!/bin/bash
# Guest script: each export test runs against the prefix's libobjc ("old") and the
# staged one ("new", DYLD_LIBRARY_PATH set for that test binary only).
# The guest has no timeout(1): each run gets a background kill timer.
# Build the tests with build.sh into $H/bin and stage the library in $H/stage/usr/lib.
H=${LIBFIX_OBJC4:?set LIBFIX_OBJC4 to the guest path of the directory holding bin/ and stage/}
for t in sel-refcount enumerate-classes load-image2 custom-dealloc-initiation; do
  for v in old new; do
    arg=""; [ $t = load-image2 ] && arg=$H/bin/libfix-loaded-later.dylib
    if [ $v = new ]; then export DYLD_LIBRARY_PATH=$H/stage/usr/lib; else unset DYLD_LIBRARY_PATH; fi
    $H/bin/$t $arg > /tmp/libfix-objc4-$t-$v.out 2>&1 & p=$!
    ( sleep 60; kill -9 $p 2>/dev/null ) & k=$!
    wait $p; rc=$?; kill $k 2>/dev/null
    echo "=== $t $v rc=$rc"
    tail -40 /tmp/libfix-objc4-$t-$v.out
  done
done
unset DYLD_LIBRARY_PATH
