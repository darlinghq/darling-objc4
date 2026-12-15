#!/usr/bin/env bash
# Cross-compile the libobjc export tests for arm64 Darling on the host.
# usage: build.sh OUTDIR [LIBOBJC]   (LIBOBJC: the dylib to link against, default the prefix's)
set -euo pipefail
OUT=$1
R=/home/cristi/tmp-opencode/xcode-run; B=$R/fresh/build; T=$R/fresh/src
SDK=$T/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk
ROOT=/home/cristi/.claude/xcode-scratch/reduce/slots/uiq-rmin/prefix/libexec/darling
LIB=${2:-$ROOT/usr/lib/libobjc.A.dylib}
HERE=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$OUT"
cc() {
  clang -w -target aarch64-apple-darwin20 -mmacosx-version-min=11.0 -fno-objc-arc -fblocks \
    -nostdinc -isystem /usr/lib/clang/23/include -I"$T/basic-headers" -isysroot "$SDK" \
    -I"$SDK/usr/include" -I"$HERE" \
    -fuse-ld="$B/src/external/cctools-port/cctools/ld64/src/aarch64-apple-darwin20-ld" \
    -B "$B/src/external/cctools-port/cctools/misc/" -arch arm64 \
    -Wl,-syslibroot,"$ROOT" "$@"
}
for t in sel-refcount enumerate-classes load-image2; do
  cc "$HERE/$t.m" "$LIB" -o "$OUT/$t"
  "$B/src/buildtools/adhoc-sign" --identifier=libfix-$t "$OUT/$t"
done
cc -dynamiclib "$HERE/load-image2-dylib.m" "$LIB" -install_name @rpath/libfix-loaded-later.dylib -o "$OUT/libfix-loaded-later.dylib"
"$B/src/buildtools/adhoc-sign" --identifier=libfix-loaded-later "$OUT/libfix-loaded-later.dylib"
# Lubos Dolezel's existing test of _class_setCustomDeallocInitiation (needs Foundation and libdispatch).
cc -framework Foundation -F"$SDK/System/Library/Frameworks" -F"$SDK/System/Library/Frameworks/CoreServices.framework/Frameworks" -I"$T/framework-include" "$HERE/../custom-dealloc-initiation.m" "$LIB" -o "$OUT/custom-dealloc-initiation"
"$B/src/buildtools/adhoc-sign" --identifier=libfix-custom-dealloc-initiation "$OUT/custom-dealloc-initiation"
