// Guest test: sel_lookUpByName(), objc_isUniquelyReferenced(),
// objc_claimAutoreleasedReturnValue().
// Behaviour follows the objc4 sources (sel_lookUpByName: objc4-838,
// objc_isUniquelyReferenced and objc_claimAutoreleasedReturnValue: objc4-866.9). Prints PASS/FAIL per check.
#include <objc/NSObject.h>
#include <objc/runtime.h>
#include "decls.h"
#include <stdio.h>
#include <string.h>

static int failures;
static void check(const char *name, int ok)
{
    printf("%s: %s\n", ok ? "PASS" : "FAIL", name);
    if (!ok) failures++;
}

@interface CustomRR : NSObject
@end
static unsigned long customCount = 1;
@implementation CustomRR
- (unsigned long)retainCount { return customCount; }
+ (BOOL)allowsWeakReference { return NO; }
- (id)retain { return self; }
- (oneway void)release { }
@end

int main(void)
{
    // sel_lookUpByName: finds what is registered, never registers.
    SEL alloc = sel_lookUpByName("alloc");
    check("lookUp finds a registered selector", alloc && alloc == sel_registerName("alloc"));
    check("lookUp of NULL is NULL", sel_lookUpByName(NULL) == NULL);
    char name[64];
    snprintf(name, sizeof name, "libfixNeverRegistered_%d:", (int)strlen("x"));
    check("lookUp of an unknown name is NULL", sel_lookUpByName(name) == NULL);
    check("the failed lookup did not register it", sel_lookUpByName(name) == NULL);
    SEL made = sel_registerName(name);
    check("lookUp finds the name once registered", sel_lookUpByName(name) == made);

    // objc_isUniquelyReferenced
    check("nil is not uniquely referenced", !objc_isUniquelyReferenced(nil));
    // A tagged pointer is never uniquely referenced (objc4-866.9) and is not
    // dereferenced: only the tag bit matters.
#if __arm64__
    check("a tagged pointer is not uniquely referenced", !objc_isUniquelyReferenced((id)0x8000000000000001UL));
#else
    check("a tagged pointer is not uniquely referenced", !objc_isUniquelyReferenced((id)0x1UL));
#endif
    id o = [[NSObject alloc] init];
    check("a new object is uniquely referenced", objc_isUniquelyReferenced(o));
    [o retain];
    check("a retained object is not", !objc_isUniquelyReferenced(o));
    [o release];
    check("released back to one", objc_isUniquelyReferenced(o));
    [o release];
    // Enough retains to overflow the inline count into the side table.
    {
        const unsigned long n = 1UL << 20;
        id big = [[NSObject alloc] init];
        for (unsigned long i = 0; i < n; i++) [big retain];
        check("overflowed retain count is not unique", !objc_isUniquelyReferenced(big));
        check("the count includes the side table", (unsigned long)[big retainCount] == n + 1);
        for (unsigned long i = 0; i < n; i++) [big release];
        check("and back to one once released", (unsigned long)[big retainCount] == 1);
        check("and unique again", objc_isUniquelyReferenced(big));
        [big release];
    }
    id c = [[CustomRR alloc] init];
    customCount = 1;
    check("custom retainCount 1", objc_isUniquelyReferenced(c));
    customCount = 2;
    check("custom retainCount 2", !objc_isUniquelyReferenced(c));

    // objc_claimAutoreleasedReturnValue: with no optimized-return handshake
    // the caller gets its own +1, like objc_retainAutoreleasedReturnValue.
    id d = [[NSObject alloc] init];
    id claimed = objc_claimAutoreleasedReturnValue(d);
    check("claim returns the object", claimed == d);
    check("claim took a reference", !objc_isUniquelyReferenced(d));
    check("claim nil", objc_claimAutoreleasedReturnValue(nil) == nil);
    [claimed release];
    [d release];

    // From objc4-950: answers NO until the Swift runtime realizes classes eagerly.
    check("_objc_supportsLazyRealization answers NO", _objc_supportsLazyRealization() == NO);

    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
