/* Binary search using ranges, directions and anchors. The pure production
 * helper and two public APIs use the same independent all-matches oracle. */
#include <stddef.h>
#include <stdbool.h>
#include <stdio.h>
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#include <CoreFoundation/CoreFoundation.h>
#else
#include "../../src/foundation/datasearch.h"
#endif
#define CHECK(c) do { if (!(c)) { printf("FAIL %d: %s\n",__LINE__,#c); return 1; } } while (0)
static size_t reference(const unsigned char *hay,const unsigned char *needle,size_t m,
                        size_t loc,size_t length,unsigned flags) {
    if(!m || m>length)return (size_t)-1;
    size_t first=(size_t)-1,last=(size_t)-1;
    for(size_t i=loc;i+m<=loc+length;++i) {
        size_t j=0;while(j<m && hay[i+j]==needle[j])++j;
        if(j==m) { if(first==(size_t)-1)first=i;last=i; }
    }
    size_t wanted=(flags&1)?last:first;
    if((flags&2) && wanted!=((flags&1)?loc+length-m:loc))return (size_t)-1;
    return wanted;
}
static void pattern(unsigned char *bytes,size_t n,unsigned mask) {
    for(size_t i=0;i<n;++i)bytes[i]=(mask&(1u<<i))?0xff:0;
}
#ifndef __OBJC__
int main(void) {
    unsigned checks=0;
    for(unsigned h=0;h<128;++h) {
        unsigned char hay[7];pattern(hay,7,h);
        for(size_t m=0;m<=4;++m)for(unsigned p=0;p<(1u<<m);++p) {
            unsigned char needle[4];pattern(needle,m,p);
            for(size_t loc=0;loc<=7;++loc)for(size_t len=0;len<=7-loc;++len)
            for(unsigned flags=0;flags<4;++flags) {
                CHECK(mw_data_find(hay,needle,m,loc,len,(flags&1)!=0,(flags&2)!=0)==reference(hay,needle,m,loc,len,flags));
                ++checks;
            }
        }
    }
    CHECK(mw_data_find(NULL,NULL,0,0,0,false,false)==MW_DATA_NOT_FOUND);
    printf("PASS %u binary search oracle cases and empty data\n",checks);
    return 0;
}
#else
/* Test that the CF bridge works with the normal NSData primitive contract,
 * not just the concrete built-in NSData storage. */
@interface ModelBytes : NSData @end
@implementation ModelBytes
- (NSUInteger)length { return 6; }
- (const void *)bytes {
    static const unsigned char content[]={0,0xff,0,0xff,0,0xfe};return content;
}
@end
int main(void) {
    @autoreleasepool {
        unsigned checks=0;
        for(unsigned h=0;h<16;++h) {
            @autoreleasepool {
                unsigned char hay[4];pattern(hay,4,h);
                NSData *source=[NSData dataWithBytes:hay length:4];
                for(size_t m=0;m<=2;++m)for(unsigned p=0;p<(1u<<m);++p) {
                    unsigned char needle[2];pattern(needle,m,p);
                    NSData *term=[NSData dataWithBytes:needle length:m];
                    for(size_t loc=0;loc<=4;++loc)for(size_t len=0;len<=4-loc;++len)
                    for(unsigned flags=0;flags<4;++flags) {
                        size_t expected=reference(hay,needle,m,loc,len,flags);
                        CFDataSearchFlags cf=(CFDataSearchFlags)flags;
                        CFRange got=CFDataFind((CFDataRef)source,(CFDataRef)term,CFRangeMake(loc,len),cf);
                        NSRange ns=[source rangeOfData:term options:(NSDataSearchOptions)flags range:NSMakeRange(loc,len)];
                        CHECK(got.location==(expected==(size_t)-1?kCFNotFound:(CFIndex)expected));
                        CHECK(ns.location==(expected==(size_t)-1?NSNotFound:expected));
                        CHECK(got.length==(CFIndex)ns.length && ns.length==(expected==(size_t)-1?0:m));
                        ++checks;
                    }
                }
            }
        }
        ModelBytes *source=[[ModelBytes alloc] init];
        const unsigned char find[]={0,0xff};
        NSData *needle=[NSData dataWithBytes:find length:2];
        CFRange first=CFDataFind((CFDataRef)source,(CFDataRef)needle,CFRangeMake(1,5),0);
        CHECK(first.location==2 && first.length==2);
        CFRange last=CFDataFind((CFDataRef)source,(CFDataRef)needle,CFRangeMake(0,5),kCFDataSearchBackwards);
        CHECK(last.location==2 && last.length==2);
        CFRange none=CFDataFind((CFDataRef)source,(CFDataRef)needle,CFRangeMake(1,5),kCFDataSearchAnchored);
        CHECK(none.location==kCFNotFound && none.length==0);
        CFRange tail=CFDataFind((CFDataRef)source,(CFDataRef)needle,CFRangeMake(0,4),kCFDataSearchBackwards|kCFDataSearchAnchored);
        CHECK(tail.location==2 && tail.length==2);
        [source release];
        printf("PASS foundation-cfdata-find: %u public CF/NS range searches and subclass bytes\n",checks);
    }
    return 0;
}
#endif
