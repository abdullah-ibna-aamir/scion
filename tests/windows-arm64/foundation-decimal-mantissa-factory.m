// Valid NSDecimalNumber mantissa factory samples using existing scalar initializer.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <math.h>
#define CHECK(...) do { if(!(__VA_ARGS__)){fprintf(stderr,"DECIMAL FACTORY FAIL %d: %s\n",__LINE__,#__VA_ARGS__);return 1;} } while(0)
static BOOL same_decimal(NSDecimal x,NSDecimal y) {
    if(x._exponent!=y._exponent || x._length!=y._length || x._isNegative!=y._isNegative || x._isCompact!=y._isCompact) return NO;
    for(NSUInteger i=0;i<x._length;++i)if(x._mantissa[i]!=y._mantissa[i])return NO;
    return YES;
}
static BOOL ordinary_case(unsigned long long m,short e,BOOL neg,double value) {
    NSDecimalNumber *number=[NSDecimalNumber decimalNumberWithMantissa:m exponent:e isNegative:neg];
    NSDecimalNumber *direct=[[[NSDecimalNumber alloc]initWithMantissa:m exponent:e isNegative:neg]autorelease];
    return [number isKindOfClass:[NSDecimalNumber class]] &&
      same_decimal(number.decimalValue,direct.decimalValue) &&
      [number.stringValue isEqualToString:direct.stringValue] &&
      fabs(number.doubleValue-value)<1e-12;
}
int main(void){@autoreleasepool{
    CHECK(ordinary_case(125,-3,NO,.125));
    CHECK(ordinary_case(125,-3,YES,-.125));
    CHECK(ordinary_case(65537,0,NO,65537.0));
    CHECK(ordinary_case(42,2,NO,4200.0));
    NSDecimalNumber *multi=[NSDecimalNumber decimalNumberWithMantissa:65537 exponent:0 isNegative:NO];
    NSDecimal d=multi.decimalValue;
    CHECK(multi.integerValue==65537 && d._length==2 && d._mantissa[0]==1 && d._mantissa[1]==1);
    puts("DECIMAL FACTORY MANTISSA AND SIGN OK");
    NSDecimalNumber *zero=[NSDecimalNumber decimalNumberWithMantissa:0 exponent:0 isNegative:NO];
    CHECK([zero.stringValue isEqualToString:@"0"]);
    CHECK(same_decimal(zero.decimalValue,[[[[NSDecimalNumber alloc] initWithMantissa:0 exponent:0 isNegative:NO]autorelease] decimalValue]));
    NSDecimalNumber *nan=[NSDecimalNumber decimalNumberWithMantissa:0 exponent:0 isNegative:YES],*canonical=[NSDecimalNumber notANumber];
    CHECK([nan.stringValue isEqualToString:@"NaN"]);
    CHECK(nan.decimalValue._length==0 && nan.decimalValue._isNegative);
    CHECK(same_decimal(nan.decimalValue,canonical.decimalValue));
    puts("DECIMAL FACTORY ZERO AND NAN REPRESENTATION OK");
    NSDecimalNumber *retained=nil;
    @autoreleasepool{
        retained=[[NSDecimalNumber decimalNumberWithMantissa:125 exponent:-3 isNegative:YES]retain];
    }
    CHECK([retained isKindOfClass:[NSDecimalNumber class]] && fabs(retained.doubleValue+.125)<1e-12);
    [retained release];
    puts("DECIMAL FACTORY AUTORELEASE OWNERSHIP OK");
    puts("FOUNDATION DECIMAL MANTISSA FACTORY OK");
    return 0;
}}
