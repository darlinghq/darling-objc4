// The runtime finds the class of a tagged pointer by its tag, and does not read from the pointer.
//
// Registers a class for a free tag of each of the two kinds (objc-internal.h), and passes tagged pointers of it to
// functions of the runtime that take any object. Without the check for the tag they crash.
//
// clang tagged-pointer-class.m -framework Foundation -lobjc -o tagged-pointer-class && ./tagged-pointer-class
#import <Foundation/Foundation.h>
#include <objc/objc-internal.h>
#include <objc/objc-sync.h>
#include <objc/runtime.h>

static int failures;

#define CHECK(...) do { if (!(__VA_ARGS__)) { failures++; printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); } } while (0)

#if OBJC_HAVE_TAGGED_POINTERS
@interface Tagged : NSObject
@end

@implementation Tagged

- (uintptr_t)value
{
    return _objc_getTaggedPointerValue(self);
}

@end

static void test(int first, int last)
{
    int tag = first;
    while (tag <= last && _objc_getClassForTag(tag) != Nil)
        tag++;
    if (tag > last)
    {
        printf("no free tag from %d to %d\n", first, last);
        return;
    }
    _objc_registerTaggedPointerClass(tag, [Tagged class]);

    for (uintptr_t value = 0; value < 40; value++)
    {
        id object = (id)_objc_makeTaggedPointer(tag, value);
        CHECK(object_getClass(object) == [Tagged class]);
        CHECK(strcmp(object_getClassName(object), "Tagged") == 0);
        CHECK(!object_isClass(object));
        CHECK([object class] == [Tagged class]);
        CHECK([object isKindOfClass:[NSObject class]]);
        CHECK([object value] == value);
        CHECK(objc_retain(object) == object);
        objc_release(object);
        CHECK([[object retain] autorelease] == object);
        [object release];

        id weak = nil;
        objc_storeWeak(&weak, object);
        CHECK(objc_loadWeak(&weak) == object);
        objc_storeWeak(&weak, nil);

        static char key;
        objc_setAssociatedObject(object, &key, @"value", OBJC_ASSOCIATION_RETAIN);
        CHECK(objc_getAssociatedObject(object, &key) == @"value");
        objc_setAssociatedObject(object, &key, nil, OBJC_ASSOCIATION_RETAIN);

        CHECK(objc_sync_enter(object) == OBJC_SYNC_SUCCESS);
        CHECK(objc_sync_exit(object) == OBJC_SYNC_SUCCESS);
    }
}
#endif

int main(void)
{
    @autoreleasepool
    {
#if OBJC_HAVE_TAGGED_POINTERS
        test(OBJC_TAG_First60BitPayload, OBJC_TAG_Last60BitPayload);
        test(OBJC_TAG_First52BitPayload, OBJC_TAG_Last52BitPayload);
#endif
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
