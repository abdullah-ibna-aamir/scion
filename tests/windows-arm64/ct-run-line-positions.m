/* Detached public CoreText geometry: multi-run copy/direct positions, caret and slices. */
#import <Cocoa/Cocoa.h>
#include <CoreText/CoreText.h>
#include <math.h>
#include <stdio.h>

#define CHECK(x) do { if (!(x)) { fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x); return 1; } } while (0)
static BOOL near(double a,double b) { return fabs(a-b)<0.001; }
static BOOL pointNear(CGPoint a,CGPoint b) { return near(a.x,b.x)&&near(a.y,b.y); }

int main(void) {
    @autoreleasepool {
        CTFontRef font=CTFontCreateWithName((CFStringRef)@"Menlo",18,NULL);
        CHECK(font!=NULL);
        NSMutableAttributedString *text=[[NSMutableAttributedString alloc] initWithString:@"ABCDEF"
            attributes:@{(id)kCTFontAttributeName:(id)font}];
        [text addAttribute:(id)kCTBaselineOffsetAttributeName value:@6 range:NSMakeRange(0,2)];
        [text addAttribute:(id)kCTBaselineOffsetAttributeName value:@(-4) range:NSMakeRange(2,2)];
        [text addAttribute:(id)kCTKernAttributeName value:@3 range:NSMakeRange(4,2)];
        CTLineRef line=CTLineCreateWithAttributedString((CFAttributedStringRef)text);
        CHECK(line!=NULL);
        [text replaceCharactersInRange:NSMakeRange(0,6) withString:@"new"];
        [text release];
        CFArrayRef runs=CTLineGetGlyphRuns(line);
        CHECK(CFArrayGetCount(runs)==3 && CTLineGetGlyphCount(line)==6);
        const CGFloat baseline[]={6,-4,0};
        CGPoint expected[6];
        CGFloat advances[6], origin=0;
        for(CFIndex r=0;r<3;r++) {
            CTRunRef run=(CTRunRef)CFArrayGetValueAtIndex(runs,r);
            CHECK(CTRunGetGlyphCount(run)==2);
            CFRange range=CTRunGetStringRange(run);
            CHECK(range.location==r*2 && range.length==2);
            CGPoint copy[2], suffix[2]={{-99,-99},{-88,-88}}, one[2]={{-77,-77},{-66,-66}};
            CGSize widths[2];
            /* Apple permits NULL; this implementation provides direct stable
             * storage, so require it and prove the existing fast path correct. */
            const CGPoint *direct=CTRunGetPositionsPtr(run);
            CHECK(direct!=NULL);
            CTRunGetPositions(run,CFRangeMake(0,0),copy);
            CTRunGetPositions(run,CFRangeMake(1,0),suffix);
            CTRunGetPositions(run,CFRangeMake(0,1),one);
            CTRunGetAdvances(run,CFRangeMake(0,0),widths);
            CHECK(pointNear(suffix[0],copy[1])&&pointNear(suffix[1],CGPointMake(-88,-88)));
            CHECK(pointNear(one[0],copy[0])&&pointNear(one[1],CGPointMake(-66,-66)));
            for(CFIndex j=0;j<2;j++) {
                CFIndex index=r*2+j;
                CHECK(widths[j].width>0);
                expected[index]=CGPointMake(origin,baseline[r]); advances[index]=widths[j].width;
                CHECK(pointNear(copy[j],direct[j])&&pointNear(direct[j],expected[index]));
                CGFloat secondary=-999;
                CHECK(near(CTLineGetOffsetForStringIndex(line,index,&secondary),origin)&&near(secondary,origin));
                CHECK(CTLineGetStringIndexForPosition(line,CGPointMake(origin+0.2*widths[j].width,0))==index);
                origin+=widths[j].width;
            }
            CHECK(direct==CTRunGetPositionsPtr(run));
        }
        CHECK(near(CTLineGetTypographicBounds(line,NULL,NULL,NULL),origin));
        CHECK(near(CTLineGetOffsetForStringIndex(line,6,NULL),origin));
        const CGPoint *actualExpected=expected;
        const CGFloat *actualAdvances=advances;
        __block CFIndex edges=0;
        __block BOOL edgeOK=YES;
        CTLineEnumerateCaretOffsets(line,^(double offset,CFIndex index,bool leading,bool *stop) {
            (void)stop;
            if(index<0||index>=6||!near(offset,actualExpected[index].x+(leading?0:actualAdvances[index]))) edgeOK=NO;
            edges++;
        });
        CHECK(edgeOK&&edges==12);
        CFRelease(line); CFRelease(font);
        puts("CT RUN LINE POSITIONS OK");
    }
    return 0;
}
