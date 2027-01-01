// The dylib that load-order.m is linked to. load-order.m says how to build it.
#import <objc/NSObject.h>

void loadOrderNote(const char *event);

__attribute__((constructor)) static void construct(void)
{
	loadOrderNote("dependency constructor");
}

@interface DependencyClass : NSObject
@end

@implementation DependencyClass
+ (void) load { loadOrderNote("dependency +load"); }
@end
