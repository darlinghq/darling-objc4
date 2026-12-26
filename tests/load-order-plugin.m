// The dylib of load-order.m, which says how to build it.
#import <objc/NSObject.h>

void loadOrderNote(const char *event);

__attribute__((constructor)) static void construct(void)
{
	loadOrderNote("plugin constructor");
}

@interface PluginBase : NSObject
@end
@interface PluginSub : PluginBase
@end
@interface PluginBase (Extra)
@end

@implementation PluginSub
+ (void) load { loadOrderNote("plugin +load PluginSub"); }
@end

@implementation PluginBase (Extra)
+ (void) load { loadOrderNote("plugin +load PluginBase(Extra)"); }
+ (void) extraMethod {}
@end

@implementation PluginBase
+ (void) load { loadOrderNote("plugin +load PluginBase"); }
@end
