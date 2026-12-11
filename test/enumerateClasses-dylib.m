#include "test.h"

@protocol EnumDylibProto
@end

@interface EnumDylibClass : NSObject <EnumDylibProto> @end
@implementation EnumDylibClass @end
