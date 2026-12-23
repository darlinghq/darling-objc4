// TEST_CONFIG OS=macosx
// Classes in the macOS shared cache that have preattached categories store a
// tagged relative list-of-lists in their class_ro_t base lists. libobjc must
// still find the class's own base methods. CUICatalog is such a class and
// declares -initWithName:fromBundle:error: itself.

#include "test.h"
#include <objc/runtime.h>
#include <dlfcn.h>
#include <stdlib.h>

int main()
{
    Dl_info info;
    if (dladdr((void *)class_getName, &info))
        testprintf("image: %s\n", info.dli_fname);

    void *handle = dlopen("/System/Library/PrivateFrameworks/CoreUI.framework/CoreUI", RTLD_LAZY);
    if (!handle)
        testprintf("dlopen CoreUI failed: %s\n", dlerror());

    Class cls = objc_getClass("CUICatalog");
    if (!cls) {
        testwarn("SKIP: CUICatalog is not present");
        succeed(__FILE__);
    }

    SEL sel = sel_registerName("initWithName:fromBundle:error:");
    Method m = class_getInstanceMethod(cls, sel);
    testprintf("CUICatalog: initWithName:fromBundle:error: %s\n", m ? "found" : "missing");
    testassert(m != NULL);

    unsigned int count = 0;
    free(class_copyMethodList(cls, &count));
    testprintf("CUICatalog: %u instance methods\n", count);
    // CoreUI's preattached categories contribute 11 methods; the own base list adds >100.
    testassert(count > 11);

    unsigned int propCount = 0;
    free(class_copyPropertyList(cls, &propCount));
    unsigned int protoCount = 0;
    free(class_copyProtocolList(cls, &protoCount));
    unsigned int metaCount = 0;
    free(class_copyMethodList(object_getClass(cls), &metaCount));
    testprintf("CUICatalog: props=%u protos=%u metaMethods=%u\n",
               propCount, protoCount, metaCount);

    Class dup = objc_duplicateClass(cls, "CUICatalog_preattached_dup", 0);
    testassert(dup != Nil);
    testassert(class_getInstanceMethod(dup, sel) != NULL);

    succeed(__FILE__);
}
