// Guest test: objc_addLoadImageFunc2() (objc4-906) and
// _objc_supportsLazyRealization() (objc4-950). The function is called at
// once for every image already loaded, then for an image loaded later.
// Darling's dyld has no section location metadata, so the second argument is
// NULL here (Apple passes a dyld pointer).
#include <objc/NSObject.h>
#include <objc/runtime.h>
#include "decls.h"
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <stdio.h>
#include <string.h>

static int failures;
static void check(const char *name, int ok)
{
    printf("%s: %s\n", ok ? "PASS" : "FAIL", name);
    if (!ok) failures++;
}

static int calls, sawMain;
static const struct mach_header *seen[512];
static int seenCount;

static void loaded(const struct mach_header *mh, struct _dyld_section_location_info_s *info)
{
    (void)info;
    calls++;
    if (mh == (const struct mach_header *)_dyld_get_image_header(0)) sawMain = 1;
    if (seenCount < 512) seen[seenCount++] = mh;
}

int main(int argc, char **argv)
{
    objc_addLoadImageFunc2(loaded);
    check("called for the images already loaded", calls > 0);
    check("including the main program", sawMain);

    if (argc > 1) {
        int before = calls;
        void *h = dlopen(argv[1], RTLD_NOW);
        check("dlopen of the later image", h != NULL);
        if (h) {
            Dl_info info;
            void *marker = dlsym(h, "libfix_marker");
            check("marker found", marker && dladdr(marker, &info));
            int found = 0;
            for (int i = before; i < seenCount; i++)
                if (marker && (const void *)seen[i] == info.dli_fbase) found = 1;
            check("callback ran for the later image's header", calls > before && found);
        }
    }

    // Also from objc4-950: the runtime answers NO until Swift realizes classes eagerly.
    check("_objc_supportsLazyRealization answers NO", _objc_supportsLazyRealization() == NO);

    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
