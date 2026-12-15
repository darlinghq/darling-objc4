// Declarations of the libobjc entry points under test, as in the runtime's
// objc-internal.h (the SDK's copy of that header does not carry them).
#include <objc/runtime.h>
#include <stdbool.h>
#include <stddef.h>

struct mach_header;
struct _dyld_section_location_info_s;

extern SEL sel_lookUpByName(const char *name);
extern bool objc_isUniquelyReferenced(id obj);
extern id objc_claimAutoreleasedReturnValue(id obj);
extern BOOL _objc_supportsLazyRealization(void);
extern void objc_addLoadImageFunc2(void (*func)(const struct mach_header *header,
                                               struct _dyld_section_location_info_s *info));

typedef struct objc_class_enumerator {
    const void *image;
    const char *namePrefix;
    Protocol *conformingTo;
    Class subclassing;
    size_t namePrefixLen;
    const Class *imageClassList;
    size_t imageClassNdx;
    size_t imageClassCount;
} objc_class_enumerator_t;

extern void _objc_beginClassEnumeration(const void *image, const char *namePrefix,
                                        Protocol *conformingTo, Class subclassing,
                                        objc_class_enumerator_t *enumerator);
extern Class _objc_enumerateNextClass(objc_class_enumerator_t *enumerator);
extern void _objc_endClassEnumeration(objc_class_enumerator_t *enumerator);

extern void objc_enumerateClasses(const void *image, const char *namePrefix,
                                  Protocol *conformingTo, Class subclassing,
                                  void (^block)(Class aClass, BOOL *stop));
