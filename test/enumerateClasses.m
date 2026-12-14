/*
TEST_CONFIG MEM=mrc
TEST_BUILD
  $C{COMPILE} $DIR/enumerateClasses-dylib.m -o enumerateClasses-dylib.dylib -dynamiclib
  $C{COMPILE} $DIR/enumerateClasses.m -o enumerateClasses.exe
END
*/

#include "test.h"
#include <objc/runtime.h>
#include <objc/objc-internal.h>
#include <mach-o/dyld.h>
#include <dlfcn.h>
#include <string.h>

@protocol EnumProto
@end

@interface EnumBase : NSObject @end
@implementation EnumBase @end
@interface EnumChild : EnumBase <EnumProto> @end
@implementation EnumChild @end
@interface EnumGrandchild : EnumChild @end
@implementation EnumGrandchild @end
@interface OtherEnumClass : NSObject @end
@implementation OtherEnumClass @end

static int count(const void *image, const char *prefix, Protocol *proto, Class super_, const char *expect[], int expectCount)
{
    __block int found = 0;
    __block int matched = 0;
    objc_enumerateClasses(image, prefix, proto, super_, ^(Class cls, BOOL *stop) {
        found++;
        for (int i = 0; i < expectCount; i++)
            if (strcmp(class_getName(cls), expect[i]) == 0) matched++;
    });
    testassert(matched == expectCount);
    return found;
}

int main()
{
    // the caller's image (the test executable), by name prefix, protocol and superclass
    const char *all[] = {"EnumBase", "EnumChild", "EnumGrandchild", "OtherEnumClass"};
    testassert(count(NULL, "Enum", nil, nil, all, 3) == 3);
    testassert(count(NULL, "OtherEnum", nil, nil, all + 3, 1) == 1);
    testassert(count(NULL, "Enum", @protocol(EnumProto), nil, all + 1, 2) == 2);

    // subclassing: the subclasses of the given class, not the class itself (observed on macOS 26.7.3)
    __block BOOL sawBase = NO, sawChild = NO, sawGrandchild = NO, sawOther = NO;
    objc_enumerateClasses(NULL, "Enum", nil, [EnumChild class], ^(Class cls, BOOL *stop) {
        if (strcmp(class_getName(cls), "EnumBase") == 0) sawBase = YES;
        if (strcmp(class_getName(cls), "EnumChild") == 0) sawChild = YES;
        if (strcmp(class_getName(cls), "EnumGrandchild") == 0) sawGrandchild = YES;
        if (strcmp(class_getName(cls), "OtherEnumClass") == 0) sawOther = YES;
    });
    testassert(sawGrandchild && !sawChild && !sawBase && !sawOther);

    // the Mach header of the executable and a dlopen handle give the same classes
    const void *header = _dyld_get_image_header(0);
    testassert(count(header, "Enum", nil, nil, all, 3) == 3);
    // the handle of the main program is not the handle of an image: nothing is enumerated (observed on macOS 26.7.3,
    // which logs "unable to find mach header for image")
    void *handle = dlopen(NULL, RTLD_NOW);
    __block int viaMainHandle = 0;
    objc_enumerateClasses(handle, "OtherEnum", nil, nil, ^(Class cls, BOOL *stop) { viaMainHandle++; });
    testassert(viaMainHandle == 0);
    // a pointer that is neither a Mach header nor a handle: nothing either
    objc_enumerateClasses((const void *)0x1234, "Enum", nil, nil, ^(Class cls, BOOL *stop) { viaMainHandle++; });
    testassert(viaMainHandle == 0);

    // the handle of a dylib: its classes, unrealized when filtered by a protocol it declares
    void *dylib = dlopen("enumerateClasses-dylib.dylib", RTLD_NOW);
    testassert(dylib);
    __block int dylibClasses = 0, dylibConforming = 0;
    objc_enumerateClasses(dylib, "EnumDylib", nil, nil, ^(Class cls, BOOL *stop) { dylibClasses++; });
    testassert(dylibClasses == 1);
    objc_enumerateClasses(dylib, NULL, objc_getProtocol("EnumDylibProto"), nil, ^(Class cls, BOOL *stop) {
        testassert(strcmp(class_getName(cls), "EnumDylibClass") == 0);
        dylibConforming++;
    });
    testassert(dylibConforming == 1);

    // the block can stop the enumeration
    __block int calls = 0;
    objc_enumerateClasses(NULL, "Enum", nil, nil, ^(Class cls, BOOL *stop) { calls++; *stop = YES; });
    testassert(calls == 1);

    // dynamically registered classes only
    Class dyn = objc_allocateClassPair([NSObject class], "EnumDynamicClass", 0);
    objc_registerClassPair(dyn);
    const char *dynNames[] = {"EnumDynamicClass"};
    testassert(count(OBJC_DYNAMIC_CLASSES, "Enum", nil, nil, dynNames, 1) == 1);

    succeed(__FILE__);
}
