// Guest test: _objc_beginClassEnumeration() / _objc_enumerateNextClass() /
// _objc_endClassEnumeration() and objc_enumerateClasses() (objc4-866.9).
// Every enumeration is bounded: it names the main image and filters by name
// prefix, protocol or superclass, so no whole-process class list is built.
#include <objc/NSObject.h>
#include <objc/runtime.h>
#include "decls.h"
#include <mach-o/dyld.h>
#include <stdio.h>
#include <string.h>
#include <malloc/malloc.h>
#include <stdlib.h>

static int failures;
static void check(const char *name, int ok)
{
    printf("%s: %s\n", ok ? "PASS" : "FAIL", name);
    if (!ok) failures++;
}

@protocol LibfixProto
@end

@interface LibfixBase : NSObject
@end
@implementation LibfixBase
@end

@interface LibfixChild : LibfixBase <LibfixProto>
@end
@implementation LibfixChild
@end

@interface LibfixGrandchild : LibfixChild
@end
@implementation LibfixGrandchild
@end

@interface LibfixOther : NSObject
@end
@implementation LibfixOther
@end

// Names of the classes an enumeration returns, sorted by call order, as one string.
static void collect(const void *image, const char *prefix, Protocol *proto,
                    Class super_, char *out, size_t outSize)
{
    objc_class_enumerator_t e;
    out[0] = 0;
    _objc_beginClassEnumeration(image, prefix, proto, super_, &e);
    Class c;
    int guard = 0;
    while ((c = _objc_enumerateNextClass(&e)) && guard++ < 64) {
        if (strlen(out) + strlen(class_getName(c)) + 2 < outSize) {
            strcat(out, class_getName(c));
            strcat(out, ",");
        }
    }
    _objc_endClassEnumeration(&e);
}

static int has(const char *list, const char *name)
{
    char key[96];
    snprintf(key, sizeof key, "%s,", name);
    const char *p = list;
    while ((p = strstr(p, key))) {
        if (p == list || p[-1] == ',') return 1;
        p++;
    }
    return 0;
}

// A class never named before the enumeration, so it stays unrealized, whose
// protocol comes from a category.
// Its name matches no other prefix used here, so no enumeration realizes it
// before the category check, which runs first.
@interface ZzCatBase : NSObject
@end
@implementation ZzCatBase
@end
@interface ZzCatBase (Adopts) <LibfixProto>
@end
@implementation ZzCatBase (Adopts)
@end

int main(void)
{
    const void *image = _dyld_get_image_header(0);   // the main program
    char got[1024];

    // Conformance added by a category on a class that was not realized yet
    // (the unattached-category branch of the unrealized conformance test).
    collect(image, "ZzCat", @protocol(LibfixProto), Nil, got, sizeof got);
    check("protocol adopted by a category", has(got, "ZzCatBase"));
    collect(image, "ZzCat", NULL, objc_getClass("LibfixOther"), got, sizeof got);
    check("a class that is not a subclass is excluded", !has(got, "ZzCatBase"));

    collect(image, "Libfix", NULL, Nil, got, sizeof got);
    check("prefix finds all four", has(got, "LibfixBase") && has(got, "LibfixChild")
          && has(got, "LibfixGrandchild") && has(got, "LibfixOther"));
    check("prefix excludes unrelated names", !has(got, "NSObject"));

    collect(image, "LibfixC", NULL, Nil, got, sizeof got);
    check("narrower prefix", has(got, "LibfixChild") && !has(got, "LibfixBase") && !has(got, "LibfixOther"));

    collect(image, "Libfix", @protocol(LibfixProto), Nil, got, sizeof got);
    check("protocol: the adopter and its subclass", has(got, "LibfixChild") && has(got, "LibfixGrandchild")
          && !has(got, "LibfixBase") && !has(got, "LibfixOther"));

    collect(image, "Libfix", NULL, objc_getClass("LibfixBase"), got, sizeof got);
    check("subclassing: proper subclasses only", has(got, "LibfixChild") && has(got, "LibfixGrandchild")
          && !has(got, "LibfixBase") && !has(got, "LibfixOther"));

    collect(image, "NoSuchPrefixAnywhere", NULL, Nil, got, sizeof got);
    check("no match ends at once", got[0] == 0);

    // The enumerator is usable again after end, and returns Nil forever at the end.
    objc_class_enumerator_t e;
    _objc_beginClassEnumeration(image, "LibfixO", NULL, Nil, &e);
    Class first = _objc_enumerateNextClass(&e);
    check("first match", first && strcmp(class_getName(first), "LibfixOther") == 0);
    check("then Nil", _objc_enumerateNextClass(&e) == Nil);
    check("and still Nil", _objc_enumerateNextClass(&e) == Nil);
    _objc_endClassEnumeration(&e);

    // Dynamically registered classes: only those, filtered by prefix.
    Class dyn = objc_allocateClassPair([NSObject class], "LibfixDynamic", 0);
    objc_registerClassPair(dyn);
    Class unregistered = objc_allocateClassPair([NSObject class], "LibfixNotRegistered", 0);
    {
        const void *dynamic = (const void *)-1;   // OBJC_DYNAMIC_CLASSES
        collect(dynamic, "Libfix", NULL, Nil, got, sizeof got);
        check("dynamic: the registered class appears", has(got, "LibfixDynamic"));
        check("dynamic: static classes do not", !has(got, "LibfixBase") && !has(got, "LibfixOther"));
        check("dynamic: an unregistered class does not", !has(got, "LibfixNotRegistered"));
        // The enumerator owns a class list while it runs; end releases it, and
        // repeating begin/end must neither crash nor grow without bound.
        _objc_beginClassEnumeration(dynamic, "LibfixDyn", NULL, Nil, &e);
        check("dynamic: begin makes a class list", e.imageClassList != NULL && e.imageClassCount >= 1);
        _objc_endClassEnumeration(&e);
        // Count live malloc blocks around batches of begin/end pairs. A first batch
        // warms up lazy allocations; a leaked class list would then add one block
        // per pair to every later batch. A control batch of malloc/free checks that
        // malloc_zone_statistics counts blocks in use rather than allocations.
        malloc_statistics_t s0, s1, s2, c0, c1;
        for (int i = 0; i < 1000; i++) {
            _objc_beginClassEnumeration(dynamic, "LibfixDyn", NULL, Nil, &e);
            _objc_endClassEnumeration(&e);
        }
        malloc_zone_statistics(NULL, &s0);
        for (int i = 0; i < 1000; i++) {
            _objc_beginClassEnumeration(dynamic, "LibfixDyn", NULL, Nil, &e);
            _objc_endClassEnumeration(&e);
        }
        malloc_zone_statistics(NULL, &s1);
        malloc_zone_statistics(NULL, &c0);
        for (int i = 0; i < 1000; i++) free(malloc(64));
        malloc_zone_statistics(NULL, &c1);
        (void)s2;
        long grown = (long)s1.blocks_in_use - (long)s0.blocks_in_use;
        long control = (long)c1.blocks_in_use - (long)c0.blocks_in_use;
        printf("info: blocks grown by 1000 begin/end pairs: %ld; by 1000 malloc/free: %ld\n", grown, control);
        if (control >= 500)
            printf("SKIP: malloc_zone_statistics counts allocations, not blocks in use\n");
        else
            check("dynamic: begin/end pairs do not leak the class list", grown < 100);
        __block int viaBlock = 0;
        objc_enumerateClasses(dynamic, "LibfixDyn", NULL, Nil, ^(Class c, BOOL *stop) { (void)c; viaBlock++; });
        check("dynamic: objc_enumerateClasses", viaBlock == 1);
    }
    objc_disposeClassPair(unregistered);

    // The block API, the caller's own image (image == NULL).
    __block int seen = 0;
    objc_enumerateClasses(NULL, "Libfix", @protocol(LibfixProto), Nil, ^(Class c, BOOL *stop) {
        (void)c;
        seen++;
    });
    check("objc_enumerateClasses with the caller's image", seen == 2);

    // Stopping early.
    __block int calls = 0;
    objc_enumerateClasses(image, "Libfix", NULL, Nil, ^(Class c, BOOL *stop) {
        (void)c;
        calls++;
        *stop = YES;
    });
    check("stop ends the enumeration", calls == 1);

    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
