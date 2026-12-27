#include <stdio.h>
#include <string.h>
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#else
#include "../../src/foundation/boundedtext.h"
static uint16_t next(void *p,size_t i) { return ((uint16_t*)p)[i]; }
#endif
#define CK(x) do { if(!(x)){printf("FAIL bounded encoding line %d\n",__LINE__);return 1;} }while(0)
#ifdef __OBJC__
int main(void){ @autoreleasepool {
    unichar u[]={'x','A',0xd83d,0xde00,0,0xe9,'y'};
    NSString *s=[NSString stringWithCharacters:u length:7]; unsigned char b[12]; NSUInteger used;
    NSRange left,part=NSMakeRange(1,5); memset(b,0x66,sizeof b);
    CK([s getBytes:b maxLength:4 usedLength:&used encoding:NSUTF8StringEncoding options:0 range:part remainingRange:&left]);
    CK(used==1&&b[0]=='A'&&b[1]==0x66&&left.location==2&&left.length==4);
    CK([s getBytes:b maxLength:7 usedLength:&used encoding:NSUTF8StringEncoding options:0 range:left remainingRange:&left]);
    CK(used==7&&memcmp(b,"\xf0\x9f\x98\x80\x00\xc3\xa9",7)==0&&b[7]==0x66&&left.location==6&&!left.length);
    CK([s getBytes:NULL maxLength:0 usedLength:&used encoding:NSUTF32StringEncoding options:NSStringEncodingConversionExternalRepresentation range:part remainingRange:&left]);
    CK(used==20&&!left.length);
    CK([s getBytes:b maxLength:4 usedLength:&used encoding:NSUTF16BigEndianStringEncoding options:0 range:NSMakeRange(2,2) remainingRange:&left]);
    CK(used==4&&memcmp(b,"\xd8\x3d\xde\x00",4)==0&&!left.length);
    CK(![s getBytes:b maxLength:10 usedLength:&used encoding:NSASCIIStringEncoding options:0 range:NSMakeRange(5,1) remainingRange:&left]&&used==0&&left.location==5);
    CK([s getBytes:b maxLength:1 usedLength:&used encoding:NSISOLatin1StringEncoding options:0 range:NSMakeRange(5,1) remainingRange:NULL]&&used==1&&b[0]==0xe9);
    puts("PASS foundation-bounded-text-encoding");return 0;
}}
#else
/* Reference vectors for UTF-16 sequence: narrow ASCII, embedded zero, Latin-1,
 * a full surrogate pair, a BMP non-Latin, and unmatched halves. Independent of codecs. */
int main(void){
 uint16_t units[]={'A',0,0xe9,0xd83d,0xde00,0x4e00,0xd800,'Q',0xdc00};
 unsigned encs[]={MWAscii,MWLatin1,MWUtf8,MWUtf16,MWUtf16,MWUtf16,MWUtf32,MWUtf32,MWUtf32};
 enum MWTextEndian orders[]={0,0,0,MWTextAuto,MWTextBig,MWTextLittle,MWTextAuto,MWTextBig,MWTextLittle};
 unsigned long cases=0;
 for(size_t lo=0;lo<=9;lo++)for(size_t hi=lo;hi<=9;hi++)for(size_t e=0;e<9;e++)
 for(int ext=0;ext<=1;ext++)for(int loss=0;loss<=1;loss++)for(size_t cap=0;cap<=42;cap++)for(int measure=0;measure<2;measure++){
    unsigned char actual[50],expect[50];memset(actual,0xa5,50);memset(expect,0xa5,50);
    size_t p=lo,k=0,budget=measure?49:cap; unsigned width=e>=6?4:e>=3?2:0;
    if(lo<hi && ext && width && orders[e]==MWTextAuto && budget>=width) {memset(expect,0,width);expect[0]=0xff;expect[1]=0xfe;k=width;}
    if(!(lo<hi && ext && width && orders[e]==MWTextAuto && budget<width))while(p<hi){
       unsigned v=units[p], step=1;
       if(v==0xd83d && p+1<hi && units[p+1]==0xde00){v=0x1f600;step=2;}
       if(v>=0xd800&&v<=0xdfff){if(!loss)break;v=0xfffd;}
       unsigned char tmp[4]; size_t n=0;
       if(e<2){ if(v>(e==0?127:255)){if(!loss)break;v='?';} tmp[n++]=(unsigned char)v; }
       else if(e==2){ if(v<128)tmp[n++]=(unsigned char)v;
          else if(v==0xe9){memcpy(tmp,"\xc3\xa9",2);n=2;}
          else if(v==0x4e00){memcpy(tmp,"\xe4\xb8\x80",3);n=3;}
          else if(v==0xfffd){memcpy(tmp,"\xef\xbf\xbd",3);n=3;}
          else{memcpy(tmp,"\xf0\x9f\x98\x80",4);n=4;}
       } else{
          unsigned vals[2]={v,0},vn=1;if(width==2 && v==0x1f600){vals[0]=0xd83d;vals[1]=0xde00;vn=2;}
          for(unsigned q=0;q<vn;q++)for(unsigned j=0;j<width;j++)tmp[n++]=(unsigned char)(vals[q]>>(8*(orders[e]==MWTextBig?width-1-j:j)));
       }
       if(n>budget-k)break;
       memcpy(expect+k,tmp,n);k+=n;p+=step;
    }
    MWEncodedPrefix r=mw_encode_prefix(units,next,lo,hi-lo,encs[e],orders[e],ext,loss,measure?NULL:actual,cap);
    CK(r.units==p-lo && r.bytes==k && (measure || !memcmp(actual,expect,50))); cases++;
 }
 printf("PASS bounded text host %lu output/measurement cases\n",cases);return 0;
}
#endif
