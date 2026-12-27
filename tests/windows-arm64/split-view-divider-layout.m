/* Detached programmatic split view geometry; no pointer/cursor/window use. */
#include <stdio.h>
#include <float.h>
#include "../../src/appkit/split_layout_model.h"
#define CHECK(name,...) do{if(!(__VA_ARGS__)){fprintf(stderr,"FAIL: %s\n",name);return 1;}puts("PASS: " name);}while(0)
static int near(double a,double b){return fabs(a-b)<1e-8*fmax(1,fabs(b));}
static int scalar(void) {
    unsigned cases=0;
    for(size_t n=1;n<=5;n++)for(unsigned extent=0;extent<=200;extent+=5)for(unsigned gap=0;gap<=30;gap+=3)for(int mode=0;mode<4;mode++){
        double weights[5],total=0;MWSplitPane p[5];
        for(size_t i=0;i<n;i++){weights[i]=mode==0?0:mode==1?i+1:mode==2?(i%2?0:i+1):n-i;total+=weights[i];}
        double g=n==1?0:fmin((double)gap,(double)extent/(n-1));
        double available=fmax(0,extent-g*(n-1)),sum=0;
        mw_split_layout(extent,gap,weights,n,p);
        for(size_t i=0;i<n;i++){
            double wanted=available*(total?weights[i]/total:1.0/n);
            if(!near(p[i].start,sum)||!near(p[i].length,wanted)||p[i].length<0)return 1;
            sum+=wanted+(i+1<n?g:0);
        }
        if(!near(sum,extent))return 1;
        if(n>1)for(size_t i=0;i+1<n;i++){
            MWSplitPane a,b;
            double lo=p[i].start,hi=p[i+1].start+p[i+1].length-g;
            for(int z=-1;z<=2;z++){
                double pos=lo+(hi-lo)*z*.5+(z==-1?-1:z==2?1:0);
                mw_split_divide(p[i],p[i+1],g,pos,&a,&b);
                double expected=fmin(hi,fmax(lo,pos));
                if(!near(a.start,lo)||!near(a.length,expected-lo)||!near(b.start,expected+g)||!near(b.start+b.length,p[i+1].start+p[i+1].length)||b.length<0)return 1;
            }
        }
        cases++;
    }
    double huge[]={DBL_MAX,DBL_MAX};MWSplitPane p[2];
    mw_split_layout(100,2,huge,2,p);CHECK("huge weights keep finite equal ratios",near(p[0].length,49)&&near(p[1].length,49));
    double zero[]={NAN,-1};mw_split_layout(20,2,zero,2,p);CHECK("invalid weights use equal shares",near(p[0].length,9)&&near(p[1].length,9));
    printf("PASS %u pane arrangements with adjacency and divider-clamp checks\n",cases);
    return 0;
}
#ifdef __OBJC__
#import <AppKit/AppKit.h>
static int rect(NSView *v,double x,double y,double w,double h){NSRect f=v.frame;return near(f.origin.x,x)&&near(f.origin.y,y)&&near(f.size.width,w)&&near(f.size.height,h);}
@interface ThinSplit : NSSplitView @end
@implementation ThinSplit
- (CGFloat)dividerThickness{return 5;}
@end
static NSView *pane(double w,double h){return [[[NSView alloc]initWithFrame:NSMakeRect(0,0,w,h)]autorelease];}
static int guest(void) {
    NSSplitView *s=[[ThinSplit alloc]initWithFrame:NSMakeRect(0,0,310,100)];
    CHECK("split uses flipped top-to-bottom coordinate model",s.isFlipped&&!s.isVertical);
    s.vertical=YES;s.bounds=NSMakeRect(10,20,310,100);
    NSView *a=pane(50,1),*b=pane(100,1),*c=pane(150,1);
    [s addSubview:a];[s addSubview:b];[s addSubview:c];[s adjustSubviews];
    CHECK("vertical panes fill nonzero bounds in original proportions",rect(a,10,20,50,100)&&rect(b,65,20,100,100)&&rect(c,170,20,150,100));
    CHECK("divider limits constrained by adjacent panes",near([s minPossiblePositionOfDividerAtIndex:0],10)&&near([s maxPossiblePositionOfDividerAtIndex:0],160)&&near([s minPossiblePositionOfDividerAtIndex:1],65)&&near([s maxPossiblePositionOfDividerAtIndex:1],315));
    [s setPosition:100 ofDividerAtIndex:0];
    CHECK("first divider changes only first two adjacent frames",rect(a,10,20,90,100)&&rect(b,105,20,60,100)&&rect(c,170,20,150,100));
    [s setPosition:250 ofDividerAtIndex:0];
    CHECK("divider clamps to second pane far edge",rect(a,10,20,150,100)&&rect(b,165,20,0,100)&&rect(c,170,20,150,100)&&[s isSubviewCollapsed:b]);
    [s setPosition:60 ofDividerAtIndex:0];
    CHECK("collapsed pane can expand programmatically",rect(a,10,20,50,100)&&rect(b,65,20,100,100)&&![s isSubviewCollapsed:b]);
    [s setFrameSize:NSMakeSize(610,120)];
    CHECK("frame resize proportionally allocates new available space",rect(a,10,20,100,120)&&rect(b,115,20,200,120)&&rect(c,320,20,300,120));
    [c removeFromSuperview];[s adjustSubviews];
    CHECK("removing a pane fills remaining area at previous ratio",rect(a,10,20,605.0/3,120)&&rect(b,15+605.0/3,20,1210.0/3,120));
    BOOL raised=NO;@try{[s minPossiblePositionOfDividerAtIndex:1];}@catch(NSException *e){raised=[e.name isEqual:NSRangeException];}
    CHECK("invalid divider index raises a range exception",raised);
    [s release];
    NSSplitView *h=[[ThinSplit alloc]initWithFrame:NSMakeRect(0,0,80,105)];
    h.bounds=NSMakeRect(-2,7,80,105);
    NSView *top=pane(1,25),*bottom=pane(1,75);
    [h addSubview:top];[h addSubview:bottom];[h adjustSubviews];
    CHECK("horizontal dividers arrange panes in top-to-bottom order",rect(top,-2,7,80,25)&&rect(bottom,-2,37,80,75));
    [h setPosition:57 ofDividerAtIndex:0];
    CHECK("horizontal divider uses y coordinate and fills total height",rect(top,-2,7,80,50)&&rect(bottom,-2,62,80,50));
    [top removeFromSuperview];[h adjustSubviews];
    CHECK("single pane consumes all bounds",rect(bottom,-2,7,80,105));
    [h release];return 0;
}
#endif
int main(void){
#ifdef __OBJC__
    @autoreleasepool {if(scalar()||guest())return 1;puts("SPLIT VIEW DIVIDER LAYOUT OK");}
#else
    if(scalar())return 1;
    puts("SPLIT VIEW DIVIDER LAYOUT HOST OK");
#endif
    return 0;
}
