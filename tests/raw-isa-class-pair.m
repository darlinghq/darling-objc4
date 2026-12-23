// A class made at run time directly under NSObject has to follow the switch that turns non-pointer isa off, which programs
// linked with an SDK older than 10.11 get. libobjc aborted in initIsa() when such a class was instantiated.
//
// Build and run in a guest:
//   clang raw-isa-class-pair.m -framework Foundation -o t && OBJC_DISABLE_NONPOINTER_ISA=YES ./t
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

@interface Original : NSObject
@end
@implementation Original
@end

static int bad;
static void try(Class cls, const char *what)
{
	id object = class_createInstance(cls, 0);
	// a raw isa is the class pointer itself
	int ok = object != nil && *(void **)(__bridge void *)object == (__bridge void *)cls;
	printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
	bad += !ok;
}

int main(void)
{
	setvbuf(stdout, NULL, _IONBF, 0);
	Class made = objc_allocateClassPair([NSObject class], "Made", 0);
	objc_registerClassPair(made);
	try(made, "objc_allocateClassPair");
	try(objc_duplicateClass([Original class], "Copy", 0), "objc_duplicateClass");
	return bad != 0;
}
