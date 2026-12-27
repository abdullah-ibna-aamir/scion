/* Exact shared scalar line placement on host; detached grid on guest. */
#include <stdio.h>
#include <math.h>
#include "../../src/appkit/grid_line_layout.h"
#define CHECK(name,expr) do { if (!(expr)) { fprintf(stderr,"FAIL: %s\n",name);return 1;} puts("PASS: " name); } while(0)
static int near(double a,double b) { return fabs(a-b)<1e-9; }
static int axisModel(void) {
    unsigned cases=0;
    for(unsigned mask=0;mask<32;mask++)for(unsigned n=0;n<=5;n++)for(unsigned spacing=0;spacing<=7;spacing++){
        MWGridLine lines[5];MWGridLinePlacement where[5];
        unsigned shown=0;double total=0;
        for(unsigned i=0;i<n;i++){
            lines[i]=(MWGridLine){i*2.5,(i+1)*.25,(i%2)*1.25,((mask>>i)&1)!=0};
            if(!lines[i].hidden){total+=lines[i].size+lines[i].before+lines[i].after;++shown;}
        }
        if(shown>1)total+=(shown-1)*spacing;
        double got=mw_grid_line_layout(lines,n,spacing,where);
        if(!near(got,total))return 1;
        for(unsigned i=0;i<n;i++)if(!lines[i].hidden){
            double prior=0;unsigned priorCount=0;
            for(unsigned j=0;j<i;j++)if(!lines[j].hidden){prior+=lines[j].size+lines[j].before+lines[j].after;priorCount++;}
            if(!near(where[i].start,prior+priorCount*spacing+lines[i].before)||!near(where[i].size,lines[i].size))return 1;
        }else if(where[i].size!=0)return 1;
        cases++;
    }
    MWGridLine l[4]={{10,2,3,false},{100,50,50,true},{0,4,1,false},{5,0,2,false}};
    MWGridLinePlacement q[4];double total=mw_grid_line_layout(l,4,6,q);
    CHECK("zero-sized visible line has padding and spacing while hidden line has none",
          near(total,39)&&near(q[0].start,2)&&q[1].size==0&&near(q[2].start,25)&&near(q[3].start,32));
    printf("PASS %u visible line placement cases plus 1 tabulated edge case\n",cases);return 0;
}
#ifdef __OBJC__
#import <AppKit/AppKit.h>
@interface GridLineContent:NSView
@property NSSize preferred;
@end
@implementation GridLineContent
- (NSSize)intrinsicContentSize { return _preferred; }
@end
static GridLineContent *child(CGFloat w,CGFloat h) {
    GridLineContent *v=[[[GridLineContent alloc] initWithFrame:NSMakeRect(0,0,w,h)] autorelease];v.preferred=NSMakeSize(w,h);return v;
}
static BOOL pos(NSView *v,CGFloat x,CGFloat y,CGFloat width,CGFloat height) {
    NSRect p=v.frame;return near(p.origin.x,x)&&near(p.origin.y,y)&&near(p.size.width,width)&&near(p.size.height,height);
}
static BOOL size(NSGridView *g,CGFloat w,CGFloat h) { NSSize f=g.fittingSize;return near(f.width,w)&&near(f.height,h); }
static int publicGrid(void) {
    NSView *a=child(10,8),*b=child(40,9),*c=child(12,7),*d=child(80,50),*e=child(100,70),
           *f=child(90,60),*g=child(11,12),*h=child(30,100),*i=child(13,14);
    NSGridView *grid=[NSGridView gridViewWithViews:@[@[a,b,c],@[d,e,f],@[g,h,i]]];
    grid.xPlacement=NSGridCellPlacementLeading;grid.yPlacement=NSGridCellPlacementTop;
    grid.columnSpacing=6;grid.rowSpacing=7;
    NSGridColumn *c0=[grid columnAtIndex:0],*c1=[grid columnAtIndex:1],*c2=[grid columnAtIndex:2];
    NSGridRow *r0=[grid rowAtIndex:0],*r1=[grid rowAtIndex:1],*r2=[grid rowAtIndex:2];
    CHECK("new columns and rows expose grid ownership and size-for-content default",
          c0.gridView==grid&&r2.gridView==grid&&c0.width==NSGridViewSizeForContent&&r2.height==NSGridViewSizeForContent);
    c0.leadingPadding=2;c0.trailingPadding=3;c1.leadingPadding=4;c1.trailingPadding=1;c2.trailingPadding=5;
    r0.topPadding=3;r0.bottomPadding=2;r1.topPadding=4;r1.bottomPadding=6;r2.topPadding=1;
    [grid layoutSubtreeIfNeeded];
    CHECK("asymmetric row/column padding contributes once per axis and shifts content",
          size(grid,297,209)&&pos(a,2,3,10,8)&&pos(b,95,3,40,9)&&pos(d,2,25,80,50)&&pos(i,202,109,13,14));
    CHECK("padding is independent of grid-level spacing and natural content widths",pos(c,202,3,12,7)&&pos(h,95,109,30,100));
    r1.hidden=YES;
    CHECK("fitting size excludes a hidden row's padding and orthogonal preferred content immediately",
          size(grid,91,122));
    [grid layoutSubtreeIfNeeded];
    CHECK("hidden row's views are hidden without shrinking their stored frames",
          d.hidden&&e.hidden&&f.hidden&&pos(d,2,25,80,50)&&pos(e,95,25,100,70));
    CHECK("neighboring visible rows and columns close gaps and recalculate sizes",
          !a.hidden&&!i.hidden&&pos(a,2,3,10,8)&&pos(b,26,3,40,9)&&pos(i,73,22,13,14));
    c1.hidden=YES; [grid layoutSubtreeIfNeeded];
    CHECK("hidden column padding and tall views do not contribute to remaining row sizes",
          size(grid,40,35)&&b.hidden&&h.hidden&&pos(c,22,3,12,7)&&pos(i,22,21,13,14));
    r1.hidden=NO; [grid layoutSubtreeIfNeeded];
    CHECK("unhiding row only restores cells not also hidden by column",
          !d.hidden&&e.hidden&&!f.hidden&&b.hidden&&h.hidden&&size(grid,186,112)&&pos(d,2,24,80,50)&&pos(i,91,98,13,14));
    // A visible column can be measured after restoration even before layout,
    // because grid-suppressed views retain their explicit hidden status.
    c1.hidden=NO;
    CHECK("restored line contributes immediately to fitting model",size(grid,297,209));
    [grid layoutSubtreeIfNeeded];
    CHECK("both visible axes restore original views and positions",
          !b.hidden&&!e.hidden&&!h.hidden&&pos(i,202,109,13,14)&&pos(e,95,25,100,70));
    i.hidden=YES; c2.hidden=YES; r2.hidden=YES; [grid layoutSubtreeIfNeeded]; c2.hidden=NO; r2.hidden=NO;
    [grid layoutSubtreeIfNeeded];
    CHECK("grid visibility restoration respects preexisting explicitly hidden view flag",
          i.hidden&&!h.hidden&&!f.hidden&&[grid cellForView:i]!=nil);
    NSGridCell *hiddenCell=[grid cellAtColumnIndex:0 rowIndex:1]; r1.hidden=YES; [grid layoutSubtreeIfNeeded];
    NSView *replacement=child(14,15); hiddenCell.contentView=replacement;
    CHECK("replacing content in hidden row keeps new member hidden and restores detached old view flag",
          replacement.hidden&&replacement.superview==grid&&!d.hidden&&d.superview==nil);
    [grid removeRowAtIndex:1];
    CHECK("removed hidden row clears grid ownership and restores retained content visibility",
          r1.gridView==nil&&replacement.superview==nil&&!replacement.hidden&&hiddenCell.row==nil);

    NSView *p=child(10,10),*q=child(10,10);
    NSGridView *fixed=[NSGridView gridViewWithViews:@[@[p,q]]];
    fixed.xPlacement=NSGridCellPlacementLeading;fixed.yPlacement=NSGridCellPlacementTop;fixed.columnSpacing=6;
    NSGridColumn *first=[fixed columnAtIndex:0];NSGridRow *only=[fixed rowAtIndex:0];
    first.width=20;first.leadingPadding=2;first.trailingPadding=3;only.height=16;only.topPadding=3;only.bottomPadding=4;
    NSGridCell *pc=[fixed cellAtColumnIndex:0 rowIndex:0];pc.xPlacement=NSGridCellPlacementFill;pc.yPlacement=NSGridCellPlacementFill;
    [fixed layoutSubtreeIfNeeded];
    CHECK("fixed row and column sizes apply to content span plus additive padding",
          size(fixed,41,23)&&pos(p,2,3,20,16)&&pos(q,31,3,10,10));
    first.width=0;[fixed layoutSubtreeIfNeeded];
    CHECK("explicit zero width is distinct from automatic content sizing and keeps visible gap",
          size(fixed,21,23)&&pos(p,2,3,0,16)&&pos(q,11,3,10,10));
    first.width=NSGridViewSizeForContent;[fixed layoutSubtreeIfNeeded];
    CHECK("size-for-content sentinel restores preferred content width and spacing",
          size(fixed,31,23)&&pos(p,2,3,10,16)&&pos(q,21,3,10,10));
    first.leadingPadding=7;only.topPadding=5;
    [fixed layoutSubtreeIfNeeded];
    CHECK("changing padding on existing grid relayouts automatically",
          size(fixed,36,25)&&pos(p,7,5,10,16)&&pos(q,26,5,10,10));
    first.hidden=YES;[fixed layoutSubtreeIfNeeded];
    CHECK("single remaining visible column loses preceding line padding and spacing",
          size(fixed,10,25)&&p.hidden&&!q.hidden&&pos(q,0,5,10,10));
    [fixed removeColumnAtIndex:0];
    CHECK("removing hidden column clears ownership and restores ordinary view state",
          first.gridView==nil&&p.superview==nil&&!p.hidden&&fixed.numberOfColumns==1);
    return 0;
}
#endif
int main(void) {
#ifdef __OBJC__
    @autoreleasepool { if(axisModel()||publicGrid())return 1;puts("GRID LINE LAYOUT OK"); }
#else
    if(axisModel())return 1;
    puts("GRID LINE LAYOUT HOST OK");
#endif
    return 0;
}
