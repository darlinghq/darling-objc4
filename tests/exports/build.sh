#!/usr/bin/env bash
# Cross-compile the libobjc export tests for arm64 Darling on the host.
# usage: build.sh OUTDIR [LIBOBJC]   (LIBOBJC: the dylib to link against, default the prefix's)
set -euo pipefail
OUT=${1:?usage: build.sh OUTDIR [LIBOBJC]}
# Machine-specific inputs, all required (no defaults):
#   LIBFIX_BUILD   a Darling build tree (ld64, adhoc-sign under src/ and src/buildtools)
#   LIBFIX_SRC     a Darling source tree holding Developer/.../MacOSX.sdk, basic-headers, framework-include
#   LIBFIX_ROOT    a Darling system root (the prefix's libexec/darling), used as -syslibroot
#   LIBFIX_CLANG_INC   the host clang's resource include directory
B=${LIBFIX_BUILD:?set LIBFIX_BUILD}; T=${LIBFIX_SRC:?set LIBFIX_SRC}
ROOT=${LIBFIX_ROOT:?set LIBFIX_ROOT}; CLANG_INC=${LIBFIX_CLANG_INC:?set LIBFIX_CLANG_INC}
SDK=$T/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk
LIB=${2:-$ROOT/usr/lib/libobjc.A.dylib}
HERE=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$OUT"
cc() {
  clang -w -target aarch64-apple-darwin20 -mmacosx-version-min=11.0 -fno-objc-arc -fblocks \
    -nostdinc -isystem "$CLANG_INC" -I"$T/basic-headers" -isysroot "$SDK" \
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
