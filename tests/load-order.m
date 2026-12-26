// Order of +load and constructors at launch and at dlopen(), which depends on the callbacks libobjc registers
// with dyld. It has to pass with dyld 852.2 and with dyld4. Only the rules of Apple's +load documentation are
// checked: superclass before subclass, class before its category, the +load methods of an image before its
// constructors, what an image links to before the image itself. The order printed may otherwise differ.
//
// Build and run in a guest:
//   clang -fno-objc-arc -dynamiclib load-order-dependency.m -lobjc -Wl,-U,_loadOrderNote \
//     -install_name @executable_path/load-order-dependency.dylib -o load-order-dependency.dylib
//   clang -fno-objc-arc load-order.m load-order-dependency.dylib -lobjc -o load-order
//   clang -fno-objc-arc -dynamiclib load-order-plugin.m -lobjc -Wl,-U,_loadOrderNote -o load-order-plugin.dylib
//   ./load-order ./load-order-plugin.dylib
#import <objc/NSObject.h>
#import <objc/runtime.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

static const char *events[32];
static int eventCount;
static int failures;

void loadOrderNote(const char *event)
{
	if (eventCount < 32)
		events[eventCount++] = event;
	printf("%s\n", event);
	fflush(stdout);
}

#define CHECK(cond)                                                  \
	do {                                                             \
		if (!(cond)) {                                               \
			printf("FAIL line %d: %s\n", __LINE__, #cond);           \
			failures++;                                              \
		}                                                            \
	} while (0)

// the position of an event, which has to have happened exactly once
static int at(const char *event)
{
	int position = -1, times = 0;
	for (int i = 0; i < eventCount; i++) {
		if (strcmp(events[i], event) == 0) {
			position = i;
			times++;
		}
	}
	if (times != 1) {
		printf("FAIL \"%s\" happened %d times\n", event, times);
		failures++;
	}
	return position;
}

__attribute__((constructor)) static void construct(void)
{
	loadOrderNote("main constructor");
}

@interface LoadBase : NSObject
@end
@interface LoadSub : LoadBase
@end
@interface LoadBase (Extra)
@end

// the subclass and the category come first, so that source order is not what puts them last
@implementation LoadSub
+ (void) load { loadOrderNote("main +load LoadSub"); }
@end

@implementation LoadBase (Extra)
+ (void) load { loadOrderNote("main +load LoadBase(Extra)"); }
+ (void) extraMethod {}
@end

@implementation LoadBase
+ (void) load { loadOrderNote("main +load LoadBase"); }
@end

static int respondsToClassMethod(const char *cls, const char *method)
{
	Class c = objc_getClass(cls);
	return c && class_respondsToSelector(object_getClass(c), sel_registerName(method));
}

int main(int argc, char **argv)
{
	loadOrderNote("main()");
	if (argc != 2) {
		printf("usage: load-order PLUGIN\n");
		return 2;
	}

	CHECK(at("dependency +load") < at("dependency constructor"));
	CHECK(at("dependency constructor") < at("main +load LoadBase"));
	CHECK(at("main +load LoadBase") < at("main +load LoadSub"));
	CHECK(at("main +load LoadBase") < at("main +load LoadBase(Extra)"));
	CHECK(at("main +load LoadSub") < at("main constructor"));
	CHECK(at("main +load LoadBase(Extra)") < at("main constructor"));
	CHECK(at("main constructor") < at("main()"));
	CHECK(respondsToClassMethod("LoadBase", "extraMethod"));
	CHECK(objc_getClass("PluginBase") == Nil);

	void *plugin = dlopen(argv[1], RTLD_NOW);
	if (!plugin) {
		printf("FAIL dlopen: %s\n", dlerror());
		return 1;
	}
	loadOrderNote("dlopen() returned");

	CHECK(at("main()") < at("plugin +load PluginBase"));
	CHECK(at("plugin +load PluginBase") < at("plugin +load PluginSub"));
	CHECK(at("plugin +load PluginBase") < at("plugin +load PluginBase(Extra)"));
	CHECK(at("plugin +load PluginSub") < at("plugin constructor"));
	CHECK(at("plugin +load PluginBase(Extra)") < at("plugin constructor"));
	CHECK(at("plugin constructor") < at("dlopen() returned"));
	CHECK(respondsToClassMethod("PluginBase", "extraMethod"));

	// a dylib with Objective-C in it is never unloaded, so its classes stay and nothing runs a second time
	int loaded = eventCount;
	CHECK(dlclose(plugin) == 0);
	CHECK(objc_getClass("PluginSub") != Nil);
	plugin = dlopen(argv[1], RTLD_NOW);
	CHECK(plugin != NULL);
	CHECK(eventCount == loaded);

	printf(failures ? "FAILED\n" : "PASSED\n");
	return failures != 0;
}
