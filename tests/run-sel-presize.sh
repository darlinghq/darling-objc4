#!/usr/bin/env bash
set -euo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd -- "$here/.." && pwd)
out=${SEL_PRESIZE_OUT:-/tmp/claude/objc4-sel-presize-host}
mkdir -p "$out/hdr"

cat > "$out/hdr/TargetConditionals.h" <<'EOF'
#pragma once
#define TARGET_OS_OSX 1
#define TARGET_OS_IPHONE 0
EOF

cat > "$out/hdr/objc-private.h" <<'EOF'
#pragma once
#include <cassert>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <cstdlib>
#include <new>
typedef const char *SEL;
typedef struct objc_class *Class;
typedef signed char BOOL;
#define YES ((BOOL)1)
#define NO  ((BOOL)0)
#define nil nullptr
#define __OBJC2__ 1
#define SUPPORT_PREOPT 1
#define ASSERT assert
#define powerof2(x) ((((x) - 1) & (x)) == 0)
#define fastpath(x) __builtin_expect(!!(x), 1)
#define slowpath(x) __builtin_expect(!!(x), 0)
#define malloc_size(p) ((size_t)0)
#define ptrauth_densemap_buckets
extern SEL sel_registerNameNoLock(const char *str, bool copy);
extern SEL _sel_searchBuiltins(const char *str);
template <typename T> struct DisguisedPtr {
    uintptr_t value;
    DisguisedPtr(T *p = nullptr) : value(~reinterpret_cast<uintptr_t>(p)) {}
    operator T*() const { return reinterpret_cast<T*>(~value); }
    bool operator==(const DisguisedPtr &r) const { return value == r.value; }
};
extern int mock_strcmp(const char *a, const char *b);
#define strcmp mock_strcmp
static inline uint32_t _objc_strhash(const char *s) {
    uint32_t hash = 0;
    for (;;) {
        int a = *s++;
        if (0 == a) break;
        hash += (hash << 8) + a;
    }
    return hash;
}
static inline uint32_t ptr_hash(uintptr_t x) {
    return (uint32_t)(x ^ (x >> 4) ^ (x >> 11));
}
struct MockLock {
    MockLock &get() { return *this; }
};
namespace lockdebug {
    void assert_locked(MockLock *);
    void assert_unlocked(MockLock *);
}
struct MockLocker {
    bool locked;
    MockLocker(MockLock &m, bool lockIt = true);
    ~MockLocker();
};
using mutex_locker_t = MockLocker;
using conditional_mutex_locker_t = MockLocker;
extern MockLock selLock;
extern SEL SEL_cxx_construct;
extern SEL SEL_cxx_destruct;
extern bool PrintPreopt;
extern const char *_dyld_get_objc_selector(const char *name);
extern const void *_dyld_get_shared_cache_range(size_t *length);
extern void _objc_inform(const char *fmt, ...);
extern void _objc_fatal(const char *fmt, ...) __attribute__((noreturn));
extern char *strdupIfMutable(const char *s);
inline void _objc_fatal(const char *, ...) { std::abort(); }
// operator new, so that the test counts the allocations
inline void *alloc_overflow(size_t n, size_t m) { return ::operator new(n * m); }
EOF

: > "$out/hdr/objc-config.h"

for h in DenseMapExtras.h InitWrappers.h llvm-DenseMap.h llvm-DenseSet.h llvm-DenseMapInfo.h llvm-type_traits.h llvm-MathExtras.h llvm-AlignOf.h; do
    cp "$repo/runtime/$h" "$out/hdr/$h"
done

cxx=${CXX:-c++}
compile_and_run() {
    local label=$1 src=$2 mode=$3 def=$4
    local copy_src="$out/hdr/$label-objc-sel.mm"
    cp "$src" "$copy_src"
    local flags=(-std=c++17 -Wall -Wextra -Werror -Wno-unused-parameter -Wno-unused-function -I"$out/hdr" -DOBJC_SEL_SOURCE="\"$copy_src\"" $def)
    if [ "$mode" = "asan" ]; then
        flags+=(-O1 -g -fsanitize=address,undefined -fno-sanitize-recover=all)
    else
        flags+=(-O2)
    fi
    "$cxx" "${flags[@]}" "$here/sel-presize-host.cpp" -o "$out/$label-$mode"
    echo "=== $label ($mode) ==="
    "$out/$label-$mode"
}

compile_and_run fixed "$repo/runtime/objc-sel.mm" std "-DIS_FIXED=1"
compile_and_run fixed "$repo/runtime/objc-sel.mm" asan "-DIS_FIXED=1"

clamp_src="$out/clamp-src.mm"
sed 's/MaxSelReserve = 1u << 22;/MaxSelReserve = 64;/' "$repo/runtime/objc-sel.mm" > "$clamp_src"
compile_and_run clamp "$clamp_src" asan "-DIS_CLAMP_TEST=1"

if [ "${CHECK_BASELINE:-1}" = "1" ]; then
    base_src="$out/objc-sel-base.mm"
    if [ -n "${BASELINE_SEL_MM:-}" ]; then
        cp "$BASELINE_SEL_MM" "$base_src"
    else
        # the last 951.7 version without the reserve
        git -C "$repo" show e75e1b71d535d3f6327f9a18d0dd1c0486eea7d4:runtime/objc-sel.mm > "$base_src"
    fi
    echo "=== baseline red check (expected FAIL on zero grows) ==="
    set +e
    compile_and_run base "$base_src" std ""
    echo "baseline_rc=$?"
    set -e
    echo "=== benchmark (15-run -O2 med/min) ==="
    echo "--- baseline ---"
    "$out/base-std" --bench
    echo "--- fixed ---"
    "$out/fixed-std" --bench
fi
