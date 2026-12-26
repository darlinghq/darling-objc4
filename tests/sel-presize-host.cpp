#include <cassert>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <new>
#include <string>
#include <time.h>
#include <vector>

#include "objc-private.h"

/* Global instrumentation counters. */
static long g_new_calls = 0;
static long g_alloc_live = 0;
static long g_strcmp_calls = 0;
static size_t g_last_buckets = 0;
static long g_grow_count = 0;
static long g_rehashed_keys = 0;
static long g_current_entries = 0;
static bool g_track_alloc = false;
static bool g_in_init = false;
static bool g_lock_held = false;
static bool g_dyld_has_cache = false;

static int g_pass = 0, g_fail = 0;
#define CHECK(cond, msg) do { if (cond) g_pass++; else { g_fail++; std::fprintf(stderr, "FAIL: %s (line %d)\n", msg, __LINE__); } } while (0)

int mock_strcmp(const char *a, const char *b) {
    g_strcmp_calls++;
    while (*a && *a == *b) { a++; b++; }
    return (unsigned char)*a - (unsigned char)*b;
}

void *operator new(std::size_t sz) {
    void *p = std::malloc(sz ? sz : 1);
    if (!p) throw std::bad_alloc();
    if (g_track_alloc) {
        g_new_calls++;
        g_alloc_live++;
        g_last_buckets = sz / sizeof(const char *);
        if (!g_in_init) {
            g_grow_count++;
            g_rehashed_keys += g_current_entries;
        }
    }
    return p;
}
void operator delete(void *p) noexcept {
    if (p) {
        if (g_track_alloc) g_alloc_live--;
        std::free(p);
    }
}
void operator delete(void *p, std::size_t) noexcept {
    if (p) {
        if (g_track_alloc) g_alloc_live--;
        std::free(p);
    }
}

void lockdebug::assert_locked(MockLock *) { assert(g_lock_held); }
void lockdebug::assert_unlocked(MockLock *) { assert(!g_lock_held); }
MockLocker::MockLocker(MockLock &, bool lockIt) : locked(lockIt) {
    if (locked) { assert(!g_lock_held); g_lock_held = true; }
}
MockLocker::~MockLocker() {
    if (locked) { assert(g_lock_held); g_lock_held = false; }
}

MockLock selLock;
SEL SEL_cxx_construct = nullptr;
SEL SEL_cxx_destruct = nullptr;
bool PrintPreopt = false;

const char *_dyld_get_objc_selector(const char *name) {
    (void)name;
    return g_dyld_has_cache ? "builtin" : nullptr;
}
const void *_dyld_get_shared_cache_range(size_t *length) {
    if (length) *length = 0;
    return nullptr;
}
void _objc_inform(const char *, ...) {}
char *strdupIfMutable(const char *s) {
    size_t n = std::strlen(s) + 1;
    char *p = static_cast<char *>(std::malloc(n));
    assert(p);
    std::memcpy(p, s, n);
    return p;
}

/* Pull in real objc-sel.mm implementation. */
#include OBJC_SEL_SOURCE

static void reset_counters() {
    g_new_calls = 0;
    g_strcmp_calls = 0;
    g_last_buckets = 0;
    g_grow_count = 0;
    g_rehashed_keys = 0;
    g_current_entries = 0;
}

/* Helper mirroring map_images_nolock's launch-time sizing rule. */
static size_t launch_selref_estimate(size_t execSelrefs, size_t batchSelrefs) {
#if defined(IS_FIXED)
    size_t estUnique = batchSelrefs / 2;
    return (estUnique > execSelrefs) ? estUnique : execSelrefs;
#else
    (void)batchSelrefs;
    return execSelrefs;
#endif
}

/* Helper mirroring _read_images's non-launch batch reserve. */
static void reserve_for_dlopen_batch(size_t batchSelrefs) {
#if defined(IS_FIXED)
    if (batchSelrefs >= 4) {
        mutex_locker_t lock(selLock);
        sel_reserveNoLock(batchSelrefs / 4);
    }
#else
    (void)batchSelrefs;
#endif
}

static void generate_selectors(std::vector<std::string> &out, size_t n, size_t salt) {
    static const char *parts[] = {
        "initWith", "update", "handle", "compute", "register", "resolve",
        "layout", "prepare", "render", "validate", "fetch", "encode"
    };
    static const char *nouns[] = {
        "Frame", "View", "Layer", "Document", "Editor", "Context",
        "Session", "Request", "Plugin", "Schema", "Range", "Descriptor"
    };
    out.clear();
    out.reserve(n);
    for (size_t i = 0; i < n; i++) {
        char buf[96];
        std::snprintf(buf, sizeof(buf), "%s%s:forKey_%zu:options_%zu:", parts[(i + salt * 7) % 12], nouns[(i / 12 + salt * 3) % 12], salt, i);
        out.emplace_back(buf);
    }
}

struct Batch {
    std::vector<const char *> refs;
    size_t selrefCount;
};

struct Workload {
    const char *name;
    size_t execSelrefs;
    std::vector<std::string> pool;
    Batch launch;
    std::vector<Batch> plugins;
};

static Workload build_workload(int kind) {
    Workload w;
    if (kind == 0) {
        w.name = "xcode_launch_and_plugins";
        w.execSelrefs = 200;
        generate_selectors(w.pool, 55000, 1);
        for (size_t i = 0; i < 35000; i++) w.launch.refs.push_back(w.pool[i].c_str());
        for (size_t i = 0; i < 85000; i++) w.launch.refs.push_back(w.pool[i % 35000].c_str());
        w.launch.selrefCount = w.launch.refs.size();
        for (size_t p = 0; p < 25; p++) {
            Batch b;
            size_t base = 35000 + p * 800;
            for (size_t i = 0; i < 800; i++) b.refs.push_back(w.pool[base + i].c_str());
            for (size_t i = 0; i < 3200; i++) b.refs.push_back(w.pool[(p * 131 + i * 7) % (base + 800)].c_str());
            b.selrefCount = b.refs.size();
            w.plugins.push_back(std::move(b));
        }
    } else if (kind == 1) {
        w.name = "late_large_dlopen_batches";
        w.execSelrefs = 500;
        generate_selectors(w.pool, 40300, 2);
        for (size_t i = 0; i < 300; i++) w.launch.refs.push_back(w.pool[i].c_str());
        for (size_t i = 0; i < 200; i++) w.launch.refs.push_back(w.pool[i % 300].c_str());
        w.launch.selrefCount = w.launch.refs.size();
        for (size_t p = 0; p < 10; p++) {
            Batch b;
            size_t base = 300 + p * 4000;
            for (size_t i = 0; i < 4000; i++) b.refs.push_back(w.pool[base + i].c_str());
            for (size_t i = 0; i < 8000; i++) b.refs.push_back(w.pool[(p * 257 + i * 11) % (base + 4000)].c_str());
            b.selrefCount = b.refs.size();
            w.plugins.push_back(std::move(b));
        }
    } else {
        w.name = "tiny_dup_heavy_plugins";
        w.execSelrefs = 40000;
        generate_selectors(w.pool, 40750, 3);
        for (size_t i = 0; i < 40000; i++) w.launch.refs.push_back(w.pool[i].c_str());
        w.launch.selrefCount = w.launch.refs.size();
        for (size_t p = 0; p < 30; p++) {
            Batch b;
            size_t base = 40000 + p * 25;
            for (size_t i = 0; i < 25; i++) b.refs.push_back(w.pool[base + i].c_str());
            for (size_t i = 0; i < 475; i++) b.refs.push_back(w.pool[(p * 97 + i * 13) % 40000].c_str());
            b.selrefCount = b.refs.size();
            w.plugins.push_back(std::move(b));
        }
    }
    return w;
}

static uint64_t now_ns() {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;
}

static void run_workload_once(const Workload &w) {
    reset_counters();
    g_track_alloc = true;
    g_in_init = true;
    sel_init(launch_selref_estimate(w.execSelrefs, w.launch.selrefCount));
    g_in_init = false;
    g_current_entries = 2; /* .cxx_construct, .cxx_destruct */

    {
        mutex_locker_t lock(selLock);
        for (const char *s : w.launch.refs) {
            SEL sel = sel_registerNameNoLock(s, false);
            assert(sel != nullptr);
            g_current_entries = (long)namedSelectors.get().size();
        }
    }
    for (const auto &b : w.plugins) {
        reserve_for_dlopen_batch(b.selrefCount);
        mutex_locker_t lock(selLock);
        for (const char *s : b.refs) {
            SEL sel = sel_registerNameNoLock(s, false);
            assert(sel != nullptr);
            g_current_entries = (long)namedSelectors.get().size();
        }
    }
    namedSelectors.get().~DenseSet();
    g_track_alloc = false;
}

static void bench_workload(const Workload &w) {
    uint64_t samples[15];
    long grows = 0, rehashed = 0, strcmps = 0;
    size_t buckets = 0;
    for (int r = 0; r < 15; r++) {
        uint64_t t0 = now_ns();
        run_workload_once(w);
        uint64_t t1 = now_ns();
        samples[r] = t1 - t0;
        if (r == 0) {
            grows = g_grow_count;
            rehashed = g_rehashed_keys;
            strcmps = g_strcmp_calls;
            buckets = g_last_buckets;
        }
    }
    std::qsort(samples, 15, sizeof(uint64_t), [](const void *a, const void *b) {
        uint64_t x = *(const uint64_t *)a, y = *(const uint64_t *)b;
        return (x > y) - (x < y);
    });
    std::printf("BENCH %-28s med_us=%7.1f min_us=%7.1f grows=%2ld rehashed=%6ld strcmp=%7ld buckets=%zu\n",
                w.name, samples[7] / 1000.0, samples[0] / 1000.0, grows, rehashed, strcmps, buckets);
}

static void run_tests() {
    g_track_alloc = true;
    /* Edge: sel_init(0), nullptr, copy=true/false dedup, sel_isMapped */
    g_in_init = true;
    sel_init(0);
    g_in_init = false;
    {
        mutex_locker_t lock(selLock);
        CHECK(sel_registerNameNoLock(nullptr, false) == nullptr, "nullptr returns nullptr");
        const char *lit = "uniqueSelector:";
        char dupbuf[32];
        std::strcpy(dupbuf, lit);
        SEL s1 = sel_registerNameNoLock(lit, false);
        SEL s2 = sel_registerNameNoLock(dupbuf, true);
        CHECK(s1 == s2, "duplicate string returns canonical SEL");
        CHECK(s1 == (SEL)lit, "first non-copy pointer preserved");
    }
    {
        char stackCopy[] = "uniqueSelector:";
        CHECK(sel_isMapped((SEL)stackCopy) == NO, "stack/different ptr not mapped");
    }
    CHECK(sel_isMapped((SEL)"neverRegistered:") == NO, "unregistered selector not mapped");
    SEL mapped = sel_registerName("mappedOne:");
    CHECK(sel_isMapped(mapped) == YES, "registered SEL is mapped");
    std::free((void *)mapped);
    namedSelectors.get().~DenseSet();

#if defined(IS_CLAMP_TEST)
    /* Compiled with MaxSelReserve rewritten to 64 (no production test knob). */
    g_in_init = true;
    sel_init(SIZE_MAX);
    g_in_init = false;
    CHECK(g_last_buckets == 128, "sel_init(SIZE_MAX) clamps to 2x cap buckets");
    CHECK(namedSelectors.get().size() == 2, "sel_init(SIZE_MAX) registers builtins");
    {
        mutex_locker_t lock(selLock);
        long before = g_new_calls;
        sel_reserveNoLock(SIZE_MAX);
        CHECK(g_new_calls == before, "sel_reserveNoLock(SIZE_MAX) is a no-op when already at cap");
    }
    namedSelectors.get().~DenseSet();

    g_in_init = true;
    sel_init(1);
    g_in_init = false;
    {
        mutex_locker_t lock(selLock);
        sel_reserveNoLock(65);
        CHECK(g_last_buckets == 128, "sel_reserveNoLock(65) clamps to cap buckets");
        static char clampBufs[60][32];
        for (int i = 0; i < 60; i++) {
            std::snprintf(clampBufs[i], sizeof(clampBufs[i]), "clamp_sel_%d:", i);
            sel_registerNameNoLock(clampBufs[i], false);
        }
        long before = g_new_calls;
        sel_reserveNoLock(10);
        sel_reserveNoLock(SIZE_MAX);
        CHECK(g_new_calls == before, "sel_reserveNoLock near cap does not overflow or exceed cap");
    }
    namedSelectors.get().~DenseSet();
    CHECK(g_alloc_live == 0, "clamp test zero leaked table allocations");
    g_track_alloc = false;
    return;
#endif

#if defined(IS_FIXED)
    /* Overflow & no-op guards for sel_init and sel_reserveNoLock. */
    g_in_init = true;
    sel_init(1);
    g_in_init = false;
    {
        mutex_locker_t lock(selLock);
        long before = g_new_calls;
        sel_reserveNoLock(0);
        CHECK(g_new_calls == before, "sel_reserveNoLock(0) is a no-op");
        sel_reserveNoLock(64);
        CHECK(g_last_buckets >= 64, "sel_reserveNoLock(64) grows table");
        before = g_new_calls;
        sel_reserveNoLock(8);
        CHECK(g_new_calls == before, "sel_reserveNoLock is a no-op when already sized");
    }
    namedSelectors.get().~DenseSet();

    /* hCount == 0 launch batch followed by first ObjC batch still presizes. */
    g_track_alloc = false;
    {
        Workload w = build_workload(0);
        reset_counters();
        g_track_alloc = true;
        g_in_init = true;
        sel_init(0);
        g_in_init = false;
        g_current_entries = 2;
        reserve_for_dlopen_batch(w.launch.selrefCount);
        mutex_locker_t lock(selLock);
        for (const char *s : w.launch.refs) {
            assert(sel_registerNameNoLock(s, false) != nullptr);
            g_current_entries = (long)namedSelectors.get().size();
        }
        CHECK(g_grow_count <= 2, "hCount=0 launch batch still avoids repeated grows");
        namedSelectors.get().~DenseSet();
        g_track_alloc = false;
    }
    CHECK(launch_selref_estimate(1000, 1000) == 1000, "exec-only parity");
    CHECK(launch_selref_estimate(200, 120000) == 60000, "launch batch estimate");
#endif
    CHECK(g_alloc_live == 0, "zero leaked table allocations");
    g_track_alloc = false;
    for (int k = 0; k < 3; k++) {
        Workload w = build_workload(k);
        run_workload_once(w);
        if (k == 0) CHECK(g_grow_count == 0, "xcode_launch_and_plugins zero grows");
        else if (k == 1) CHECK(g_grow_count <= 4, "late_large_dlopen_batches reduces grows vs baseline (6)");
        else if (k == 2) CHECK(g_last_buckets <= 65536, "tiny_dup_heavy_plugins does not double buckets");
    }
}

int main(int argc, char **argv) {
    bool bench = false;
    for (int i = 1; i < argc; i++) {
        if (argv[i][0] == '-' && argv[i][1] == '-' && argv[i][2] == 'b') bench = true;
    }
    if (bench) {
        for (int k = 0; k < 3; k++) bench_workload(build_workload(k));
        return 0;
    }
    run_tests();
    std::printf("SUMMARY: PASS=%d FAIL=%d alloc_live=%ld\n", g_pass, g_fail, g_alloc_live);
    return g_fail ? 1 : 0;
}
