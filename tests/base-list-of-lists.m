// Classes in the shared cache of macOS 14 and later can have a list of lists as their base methods, tagged with bit 0: the
// lists of categories that the cache builder attached, then the class's own list. libobjc must use the own list, and
// must not ignore the tag or need the cache's table of loaded images. This builds such a class in memory, so no cache is needed.
//
// Build and run in a guest:  clang base-list-of-lists.m -framework Foundation -o t && ./t
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>

struct method { const char *name, *types; IMP imp; };
struct methodList { uint32_t entsize, count; struct method first; };
struct listOfLists { uint32_t entsize, count; uint64_t entries[2]; };
struct readOnly {
	uint32_t flags, instanceStart, instanceSize, reserved;
	const void *ivarLayout;
	const char *name;
	uintptr_t baseMethods;
	const void *baseProtocols, *ivars, *weakIvarLayout, *baseProperties;
};
struct class { void *isa, *superclass; const void *buckets; uintptr_t mask; const struct readOnly *data; };

extern struct objc_cache _objc_empty_cache;
extern Class objc_readClassPair(Class bits, const void *info);

static int bad;
static void expect(int ok, const char *what)
{
	printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
	bad += !ok;
}

static int ownMethod(id self, SEL _cmd) { return 42; }
static int categoryMethod(id self, SEL _cmd) { return 7; }

static struct methodList own = { sizeof(struct method), 1, { "ownMethodOfTheClass", "i16@0:8", (IMP)ownMethod } };
static struct methodList category = { sizeof(struct method), 1, { "methodOfAnUnloadedCategory", "i16@0:8", (IMP)categoryMethod } };
static struct listOfLists lists = { sizeof(uint64_t), 2 };
static struct readOnly metaData = { .flags = 1, .instanceStart = 40, .instanceSize = 40, .name = "ListOfLists" };
static struct readOnly data = { .instanceStart = 8, .instanceSize = 8, .name = "ListOfLists" };
static struct class metaclass = { .data = &metaData }, class = { .isa = &metaclass, .data = &data };

// an entry: the image's index in 16 bits, then the list's distance from the entry in 48
static uint64_t entry(const uint64_t *from, uint16_t image, const void *list)
{
	return image | (uint64_t)((intptr_t)list - (intptr_t)from) << 16;
}

int main(void)
{
	setvbuf(stdout, NULL, _IONBF, 0);
	Class root = [NSObject class];
	lists.entries[0] = entry(&lists.entries[0], 1, &category);
	lists.entries[1] = entry(&lists.entries[1], 2, &own);
	data.baseMethods = (uintptr_t)&lists | 1;
	metaclass.isa = metaclass.superclass = (__bridge void *)object_getClass(root);
	class.superclass = (__bridge void *)root;
	metaclass.buckets = class.buckets = &_objc_empty_cache;

	Class made = objc_readClassPair((__bridge Class)(void *)&class, NULL);
	expect(made != Nil && objc_getClass("ListOfLists") == made, "the class is registered");
	id object = [[made alloc] init];
	SEL ownSelector = sel_registerName("ownMethodOfTheClass");
	expect([object respondsToSelector:ownSelector] && ((int (*)(id, SEL))objc_msgSend)(object, ownSelector) == 42, "its own method works");
	expect(![object respondsToSelector:sel_registerName("methodOfAnUnloadedCategory")], "the category's method isn't there");
	unsigned count = 0;
	free(class_copyMethodList(made, &count));
	expect(count == 1, "class_copyMethodList returns one method");
	Class copy = objc_duplicateClass(made, "ListOfListsCopy", 0);
	expect(copy != Nil && class_getInstanceMethod(copy, ownSelector) != NULL, "a duplicate has it too");
	return bad != 0;
}
