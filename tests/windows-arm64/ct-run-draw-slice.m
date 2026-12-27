/* Host: exact run range/slot geometry helper. Guest: detached synthetic
 * bitmap comparison of a run slice against the public glyph drawing API. */
#include <stdio.h>
#include <limits.h>
#include <string.h>
#include "../../src/appkit/coretext_run_slice.h"
#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#include <CoreText/CoreText.h>
#include <stdlib.h>
#endif
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
static int model(void) {
    unsigned cases=0;
    for(long n=0;n<=6;n++)for(long start=-1;start<=n+1;start++)for(long length=-1;length<=n+1;length++){
        long end=-999;
        bool valid=start>=0&&start<=n&&length>=0&&start+length<=n;
        CHECK(mw_ct_run_slice(n,start,length,&end)==valid);
        CHECK(end==(valid?(length?start+length:n):-999));cases++;
    }
    long e=-5;
    CHECK(!mw_ct_run_slice(4,LONG_MIN,1,&e)&&e==-5);
    CHECK(!mw_ct_run_slice(4,1,LONG_MAX,&e)&&e==-5);
    CHECK(mw_ct_run_slice(LONG_MAX,LONG_MAX-2,0,&e)&&e==LONG_MAX);
    cases+=3;
    struct{uint16_t u,p;bool prior,draw;}slots[]={
        {'A',0,false,true},{0xffff,0,false,false},{0xd83d,'A',true,true},
        {0xde7c,0xd83d,true,false},{0xde7c,'A',true,true},{0xde7c,0,false,true},
        {0xd800,0xdbff,true,true},{0xdc00,0xffff,true,true}};
    for(unsigned i=0;i<sizeof slots/sizeof slots[0];i++){
        CHECK(mw_ct_run_drawable_slot(slots[i].u,slots[i].p,slots[i].prior)==slots[i].draw);cases++;
    }
    CHECK(mw_ct_run_slice_width(11.5,38.25)==26.75);
    CHECK(mw_ct_run_slice_width(8,8)==0);
    CHECK(mw_ct_run_slice_width(9,3)==0);
    printf("PASS %u range/slot cases and 3 extent cases\n",cases);
    return 0;
}
#ifdef __OBJC__
enum{W=260,H=100};
static unsigned char actual[W*H*4],expected[W*H*4];
static CGContextRef bitmap(unsigned char *pixels) {
    memset(pixels,0,W*H*4);
    CGColorSpaceRef s=CGColorSpaceCreateDeviceRGB();
    CGContextRef c=CGBitmapContextCreate(pixels,W,H,8,W*4,s,kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(s);
    if(c)CGContextSetRGBFillColor(c,1,1,1,1);
    return c;
}
static BOOL compareSlice(CTRunRef run,CTFontRef font,CFRange range,const CFIndex *indices,size_t count) {
    CGContextRef a=bitmap(actual),b=bitmap(expected);
    if(!a||!b){if(a)CGContextRelease(a);if(b)CGContextRelease(b);return NO;}
    CGContextSetTextPosition(a,12,47);
    CTRunDraw(run,a,range);
    if(count){
        const CGGlyph *g=CTRunGetGlyphsPtr(run); const CGPoint *positions=CTRunGetPositionsPtr(run);
        CGGlyph glyphs[8];CGPoint points[8];
        if(!g||!positions||count>8){CGContextRelease(a);CGContextRelease(b);return NO;}
        for(size_t i=0;i<count;i++){
            glyphs[i]=g[indices[i]];points[i]=CGPointMake(12+positions[indices[i]].x,47+positions[indices[i]].y);
        }
        CTFontDrawGlyphs(font,glyphs,points,count,b);
    }
    CGContextRelease(a);CGContextRelease(b);
    BOOL hasInk=NO;for(size_t i=0;i<sizeof expected;i++)if(expected[i]){hasInk=YES;break;}
    return hasInk==(count!=0)&&memcmp(actual,expected,sizeof actual)==0;
}
static int drawing(void){
    setenv("SCION_BUNDLED_FONTS","1",1);
    CTFontRef font=CTFontCreateWithName(CFSTR("Menlo"),24,NULL);
    CHECK(font);
    /* Second run has nonzero line origin and baseline; supplementary scalar
     * owns the leading slot, tab and continuation do not draw ink. */
    const UniChar units[]={'Z','A',0xd83d,0xde7c,'B','\t','C'};
    NSMutableAttributedString *s=[[[NSMutableAttributedString alloc] initWithString:[NSString stringWithCharacters:units length:7]
      attributes:@{(id)kCTFontAttributeName:(id)font,(id)kCTForegroundColorFromContextAttributeName:@YES}] autorelease];
    [s addAttribute:(id)kCTKernAttributeName value:@3 range:NSMakeRange(1,6)];
    [s addAttribute:(id)kCTBaselineOffsetAttributeName value:@4 range:NSMakeRange(1,6)];
    CTLineRef line=CTLineCreateWithAttributedString((CFAttributedStringRef)s);
    CHECK(line);
    CFArrayRef runs=CTLineGetGlyphRuns(line);CHECK(CFArrayGetCount(runs)==2);
    CTRunRef run=(CTRunRef)CFArrayGetValueAtIndex(runs,1);
    CHECK(CTRunGetGlyphCount(run)==6&&CTRunGetStringRange(run).location==1);
    const CGPoint *p=CTRunGetPositionsPtr(run);CHECK(p&&p[0].x>0&&p[0].y==4);
    const CFIndex all[]={0,1,3,5},suffix[]={3,5},pair[]={1},last[]={5};
    CHECK(compareSlice(run,font,CFRangeMake(0,0),all,4));
    CHECK(compareSlice(run,font,CFRangeMake(1,1),pair,1));
    CHECK(compareSlice(run,font,CFRangeMake(3,0),suffix,2));
    CHECK(compareSlice(run,font,CFRangeMake(5,1),last,1));
    CHECK(compareSlice(run,font,CFRangeMake(2,1),NULL,0)); /* continuation */
    CHECK(compareSlice(run,font,CFRangeMake(4,1),NULL,0)); /* tab */
    CHECK(compareSlice(run,font,CFRangeMake(6,0),NULL,0)); /* empty suffix */
    CHECK(compareSlice(run,font,CFRangeMake(7,0),NULL,0));
    CHECK(compareSlice(run,font,CFRangeMake(-1,1),NULL,0));
    CHECK(compareSlice(run,font,CFRangeMake(1,LONG_MAX),NULL,0));
    CHECK(compareSlice(run,font,CFRangeMake(1,-1),NULL,0));
    const CGSize *adv=CTRunGetAdvancesPtr(run);
    CHECK(adv&&fabs(CTRunGetTypographicBounds(run,CFRangeMake(3,0),NULL,NULL,NULL)-(adv[3].width+adv[4].width+adv[5].width))<.001);
    CGFloat ascent=99,descent=99,leading=99;
    CHECK(CTRunGetTypographicBounds(run,CFRangeMake(-1,1),&ascent,&descent,&leading)==0&&ascent==0&&descent==0&&leading==0);
    CHECK(CGRectIsNull(CTRunGetImageBounds(run,NULL,CFRangeMake(1,LONG_MAX))));
    CGGlyph sentinel=0x1234; /* public invalid range leaves supplied buffer unchanged */
    CTRunGetGlyphs(run,CFRangeMake(7,0),&sentinel);CHECK(sentinel==0x1234);
    CFRelease(line);
    /* A selected space paints just its own decorated width, not all spaces. */
    NSAttributedString *spaces=[[[NSAttributedString alloc] initWithString:@"   "
      attributes:@{(id)kCTFontAttributeName:(id)font,NSBackgroundColorAttributeName:[NSColor redColor]}] autorelease];
    line=CTLineCreateWithAttributedString((CFAttributedStringRef)spaces);CHECK(line);
    run=(CTRunRef)CFArrayGetValueAtIndex(CTLineGetGlyphRuns(line),0);
    p=CTRunGetPositionsPtr(run);adv=CTRunGetAdvancesPtr(run);CHECK(p&&adv&&adv[1].width>0);
    CTRunGetTypographicBounds(run,CFRangeMake(1,1),&ascent,&descent,NULL);
    CGContextRef a=bitmap(actual),b=bitmap(expected);CHECK(a&&b);
    CGContextSetTextPosition(a,12,47); CTRunDraw(run,a,CFRangeMake(1,1));
    CGContextSetFillColorWithColor(b,[NSColor redColor].CGColor);
    CGContextFillRect(b,CGRectMake(12+p[1].x,47-descent,adv[1].width,ascent+descent));
    CGContextRelease(a);CGContextRelease(b);
    CHECK(memcmp(actual,expected,sizeof actual)==0);
    CFRelease(line);CFRelease(font);return 0;
}
#endif
int main(void){
#ifdef __OBJC__
    @autoreleasepool { if(model()||drawing())return 1;puts("CT RUN DRAW SLICE OK"); }
#else
    if(model())return 1;
    puts("CT RUN DRAW SLICE HOST OK");
#endif
    return 0;
}
