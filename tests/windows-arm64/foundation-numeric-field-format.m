#include <stdio.h>
#include <stdint.h>
#include <string.h>
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#else
#include "../../src/foundation/fieldnumber.h"
#endif
#define CHECK(x) do{if(!(x)){printf("FAIL numeric field line %d\n",__LINE__);return 1;}}while(0)
#ifdef __OBJC__
int main(void){@autoreleasepool{
 NSNumberFormatter *f=[[[NSNumberFormatter alloc]init]autorelease];
 CHECK([f isKindOfClass:[NSFormatter class]]);
 f.locale=[NSLocale localeWithLocaleIdentifier:@"en_US"];
 f.numberStyle=NSNumberFormatterDecimalStyle;
 CHECK([[f stringFromNumber:@1234.5]isEqual:@"1,234.5"]);
 CHECK([[f numberFromString:@"1,234.5"]doubleValue]==1234.5);
 CHECK([f numberFromString:@"1,2,3"]==nil);
 f.locale=[NSLocale localeWithLocaleIdentifier:@"de_DE"];
 CHECK([[f decimalSeparator]isEqual:@","]&&[[f groupingSeparator]isEqual:@"."]);
 CHECK([[f stringFromNumber:@1234.5]isEqual:@"1.234,5"]);
 CHECK([[f numberFromString:@"1.234,5"]doubleValue]==1234.5);
 f.numberStyle=NSNumberFormatterCurrencyStyle;
 CHECK([[f stringFromNumber:@1234.5]isEqual:@"1.234,50 €"]);
 CHECK([[f numberFromString:@"1.234,50 €"]doubleValue]==1234.5);
 f.locale=[NSLocale localeWithLocaleIdentifier:@"en_GB"];
 CHECK([[f stringFromNumber:@1234.5]isEqual:@"£1,234.50"]);
 f.numberStyle=NSNumberFormatterPercentStyle;
 CHECK([[f stringFromNumber:@0.25]isEqual:@"25%"]);
 CHECK([[f numberFromString:@"25%"]doubleValue]==0.25);
 f.numberStyle=NSNumberFormatterDecimalStyle;
 CHECK([[f stringFromNumber:@1234.5]isEqual:@"1,234.5"]);
 f.minimum=@0;f.maximum=@5000;
 CHECK([f numberFromString:@"-1"]==nil&&[f numberFromString:@"5001"]==nil);
 f.allowsFloats=NO;
 CHECK([f numberFromString:@"1.2"]==nil&&[[f numberFromString:@"12"]intValue]==12);
 f.usesGroupingSeparator=NO;f.minimumIntegerDigits=5;f.maximumIntegerDigits=7;
 CHECK([[f stringFromNumber:@12]isEqual:@"00012"]);
 NSNumberFormatter *copy=[[f copy]autorelease];
 f.minimumIntegerDigits=1;f.locale=[NSLocale localeWithLocaleIdentifier:@"de_DE"];f.allowsFloats=YES;
 CHECK(copy!=f&&[[copy locale].localeIdentifier isEqual:@"en_GB"]&&copy.minimumIntegerDigits==5&&!copy.allowsFloats);
 CHECK([f numberFromString:@"1,2"]!=nil&&[copy numberFromString:@"1.2"]==nil);
 f.minimum=nil;f.maximum=nil;f.minimumIntegerDigits=1;f.maximumIntegerDigits=42;f.numberStyle=NSNumberFormatterNoStyle;
 CHECK([[f stringFromNumber:[NSNumber numberWithUnsignedLongLong:UINT64_MAX]]isEqual:@"18446744073709551615"]);
 CHECK([[f numberFromString:@"18446744073709551615"]unsignedLongLongValue]==UINT64_MAX);
 f.maximum=[NSNumber numberWithUnsignedLongLong:UINT64_MAX-1];
 CHECK([f numberFromString:@"18446744073709551615"]==nil);
 CHECK([[f numberFromString:@"18446744073709551614"]unsignedLongLongValue]==UINT64_MAX-1);
 f.maximum=nil;
 id obj=nil;NSString *err=nil;
 CHECK(![f getObjectValue:&obj forString:@"nope" errorDescription:&err]&&err&&obj==nil);
 puts("PASS foundation-numeric-field-format");return 0;
}}
#else
int main(void){
 unsigned valid=0,invalid=0;char input[160],expected[160],out[160];
 const char *ds[]={".",",","::"},*gs[]={",",".","__"};
 for(unsigned loc=0;loc<3;loc++)for(unsigned n=1;n<=36;n++)for(unsigned g=1;g<=6;g++)for(unsigned frac=0;frac<=4;frac++){
   size_t k=0,p=0;
   for(unsigned i=0;i<n;i++){char x=(char)('1'+i%8);input[k++]=x;expected[p++]=x;
      if(i+1<n&&(n-i-1)%g==0){size_t z=strlen(gs[loc]);memcpy(input+k,gs[loc],z);k+=z;}}
   if(frac){size_t z=strlen(ds[loc]);memcpy(input+k,ds[loc],z);k+=z;expected[p++]='.';
       for(unsigned i=0;i<frac;i++){char x=(char)('0'+i);input[k++]=x;expected[p++]=x;}}
   input[k]=expected[p]=0;bool has=false;
   CHECK(mw_nf_normalize(input,k,ds[loc],gs[loc],true,true,g,out,sizeof out,&has)&&!strcmp(out,expected)&&has==(frac!=0));
   valid++;
   if(frac){CHECK(!mw_nf_normalize(input,k,ds[loc],gs[loc],false,true,g,out,sizeof out,0));invalid++;}
   size_t z=strlen(gs[loc]);memcpy(input+k,gs[loc],z);
   CHECK(!mw_nf_normalize(input,k+z,ds[loc],gs[loc],true,true,g,out,sizeof out,0));invalid++;
   CHECK(!mw_nf_normalize(input,k,ds[loc],gs[loc],true,true,g,out,p,0));invalid++;
 }
 uint64_t v;CHECK(mw_nf_u64("18446744073709551615",&v)&&v==UINT64_MAX);
 CHECK(!mw_nf_u64("18446744073709551616",&v)&&!mw_nf_u64("1.5",&v));
 printf("PASS decimal field host %u valid and %u rejected normalization cases, exact u64 limits\n",valid,invalid);return 0;
}
#endif
