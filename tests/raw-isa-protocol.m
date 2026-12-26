// A protocol made at run time has to follow the switch that turns non-pointer isa off, which programs linked with an SDK
// older than 10.11 get. objc4-951.7 aborted in initIsa() when such a program called objc_allocateProtocol().
//
// Build and run in a guest:
//   clang raw-isa-protocol.m -framework Foundation -o t && OBJC_DISABLE_NONPOINTER_ISA=YES ./t
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

static int bad;
static void expect(int ok, const char *what)
{
	printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
	bad += !ok;
}

static int hasRawIsa(Protocol *protocol)
{
	// a raw isa is the class pointer itself
	return *(void **)(__bridge void *)protocol == (__bridge void *)object_getClass(protocol);
}

int main(void)
{
	setvbuf(stdout, NULL, _IONBF, 0);
	Protocol *made = objc_allocateProtocol("MadeProtocol");
	expect(made != nil && hasRawIsa(made), "objc_allocateProtocol");
	protocol_addMethodDescription(made, @selector(description), "@@:", YES, YES);
	objc_registerProtocol(made);
	expect(hasRawIsa(made) && objc_getProtocol("MadeProtocol") == made, "objc_registerProtocol");
	expect(class_addProtocol([NSObject class], made) && [NSObject conformsToProtocol:made], "a class adopts it");
	return bad != 0;
}
