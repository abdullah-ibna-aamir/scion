/* Public CoreFoundation text queries through the ordinary NSString bridge,
 * exercising literal, mutable and retained substring objects. No files. */
#import <Foundation/Foundation.h>
#include <CoreFoundation/CoreFoundation.h>
#include <stdio.h>
#define COUNT(a) (sizeof(a)/sizeof((a)[0]))
#define CHECK(c) do { if (!(c)) { printf("FAIL %d: %s\n",__LINE__,#c); return 1; } } while (0)
typedef struct { CFIndex start, contents, end; } Row;
static const UniChar units[]={'A',0xd83d,0xde00,'\r','\n','B',0x85,'C',0x2028,'D',0x2029,'Z'};
static const Row lines[]={{0,3,5},{5,6,7},{7,8,9},{9,10,11},{11,12,12}};
static const Row paragraphs[]={{0,3,5},{5,10,11},{11,12,12}};
static Row containing(const Row *rows,size_t nr,CFIndex index) {
    for(size_t k=0;k+1<nr;k++) if(index<rows[k].end)return rows[k];
    return rows[nr-1];
}
int main(void) {
    @autoreleasepool {
        NSString *source=[NSString stringWithCharacters:units length:COUNT(units)];
        CFStringRef cf=(CFStringRef)source;
        CHECK(CFStringGetLength(cf)==COUNT(units));
        CHECK(CFStringGetLength(CFSTR(""))==0);
        CHECK(CFStringGetLength(CFSTR("plain"))==5);
        for(CFIndex i=0;i<COUNT(units);i++) CHECK(CFStringGetCharacterAtIndex(cf,i)==units[i]);
        for(CFIndex lo=0;lo<=COUNT(units);lo++) for(CFIndex hi=lo;hi<=COUNT(units);hi++) {
            CFRange r=CFRangeMake(lo,hi-lo);
            UniChar buf[COUNT(units)+1];
            for(size_t j=0;j<COUNT(buf);j++)buf[j]=0xffff;
            CFStringGetCharacters(cf,r,buf);
            for(CFIndex j=lo;j<hi;j++)CHECK(buf[j-lo]==units[j]);
            CHECK(buf[hi-lo]==0xffff);
            CFStringRef sub=CFStringCreateWithSubstring(NULL,cf,r);
            CHECK(sub && CFStringGetLength(sub)==hi-lo);
            for(CFIndex j=lo;j<hi;j++)CHECK(CFStringGetCharacterAtIndex(sub,j-lo)==units[j]);
            CFRelease(sub);
            for(int para=0;para<=1;para++) {
                const Row *rows=para?paragraphs:lines;
                size_t count=para?COUNT(paragraphs):COUNT(lines);
                Row start=containing(rows,count,lo), finish=containing(rows,count,hi>lo?hi-1:lo);
                CFIndex a=-1,e=-1,c=-1;
                if(para)CFStringGetParagraphBounds(cf,r,&a,&e,&c);
                else CFStringGetLineBounds(cf,r,&a,&e,&c);
                CHECK(a==start.start && e==finish.end && c==finish.contents);
            }
        }
        CFStringGetCharacters(cf,CFRangeMake(COUNT(units),0),NULL);
        CFIndex ce=-1;
        CFStringGetLineBounds(cf,CFRangeMake(4,0),NULL,NULL,&ce);
        CHECK(ce==3);
        CFStringGetParagraphBounds(cf,CFRangeMake(6,0),NULL,NULL,&ce);
        CHECK(ce==10);

        NSMutableString *m=[NSMutableString stringWithString:@"A😀B"];
        CFStringRef kept=NULL;
        @autoreleasepool {
            CHECK(CFStringGetLength((CFStringRef)m)==4);
            kept=CFStringCreateWithSubstring(NULL,(CFStringRef)m,CFRangeMake(1,2));
            [m replaceCharactersInRange:NSMakeRange(1,2) withString:@"x"];
        }
        CHECK(CFStringGetLength((CFStringRef)m)==3);
        CHECK(kept && CFStringGetLength(kept)==2);
        CHECK(CFStringGetCharacterAtIndex(kept,0)==0xd83d && CFStringGetCharacterAtIndex(kept,1)==0xde00);
        CFRelease(kept);
        puts("PASS CoreFoundation UTF-16 units, all substrings, line and paragraph bounds, retained substring");
        puts("PASS foundation-cfstring-utf16");
    }
    return 0;
}
