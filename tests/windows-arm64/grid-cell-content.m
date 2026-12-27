/* Real AppKit detached grid content, hierarchy and ordinary layout model. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <math.h>
#define CHECK(name,expr) do { if (!(expr)) { fprintf(stderr,"FAIL: %s\n",name); return 1; } puts("PASS: " name); } while(0)
@interface GridContentView : NSView
@property NSSize preferred;
@property NSUInteger attached, detached;
@end
@implementation GridContentView
- (NSSize)intrinsicContentSize { return _preferred; }
- (void)viewWillMoveToSuperview:(NSView *)parent {
    [super viewWillMoveToSuperview:parent];
    if(parent)++_attached; else ++_detached;
}
@end
static GridContentView *child(CGFloat w,CGFloat h) {
    GridContentView *v=[[[GridContentView alloc] initWithFrame:NSMakeRect(0,0,w,h)] autorelease];
    v.preferred=NSMakeSize(w,h);return v;
}
static BOOL frame(NSView *v,CGFloat x,CGFloat y,CGFloat w,CGFloat h) {
    NSRect r=v.frame;return fabs(r.origin.x-x)<1e-8&&fabs(r.origin.y-y)<1e-8&&fabs(r.size.width-w)<1e-8&&fabs(r.size.height-h)<1e-8;
}
int main(void) { @autoreleasepool {
    GridContentView *a=child(10,10),*b=child(10,10),*c=child(10,10),*d=child(10,10);
    NSGridView *grid=[NSGridView gridViewWithViews:@[@[a,b],@[c,d]]];
    NSGridCell *cell=[grid cellAtColumnIndex:0 rowIndex:0];
    NSGridCell *other=[grid cellAtColumnIndex:1 rowIndex:0];
    [grid layoutSubtreeIfNeeded];
    CHECK("initial content views attach once and fill original grid",
          grid.subviews.count==4 && a.attached==1 && a.superview==grid && frame(a,0,0,10,10)&&frame(b,16,0,10,10));
    GridContentView *wide=child(30,20); NSView *inner=[[[NSView alloc] initWithFrame:NSMakeRect(0,0,1,1)] autorelease];
    [wide addSubview:inner]; cell.contentView=wide;
    CHECK("replacing content removes old drawing view and attaches new exactly once",
          cell.contentView==wide && a.superview==nil && a.detached==1 && wide.superview==grid &&
          wide.attached==1 && grid.subviews.count==4);
    CHECK("cell identity and descendant lookup follow replacement not obsolete view",
          [grid cellAtColumnIndex:0 rowIndex:0]==cell && [grid cellForView:a]==nil &&
          [grid cellForView:wide]==cell && [grid cellForView:inner]==cell);
    [grid layoutSubtreeIfNeeded];
    CHECK("replacing preferred content updates row and column extents used by siblings",
          frame(wide,0,0,30,20)&&frame(b,36,5,10,10)&&frame(c,0,26,10,10)&&frame(d,36,26,10,10));
    CHECK("grid fitting size tracks changed natural content",NSEqualSizes(grid.fittingSize,NSMakeSize(46,36)));
    cell.contentView=wide; [grid layoutSubtreeIfNeeded];
    CHECK("assigning same content has no duplicate lifecycle move",wide.attached==1&&wide.detached==0&&grid.subviews.count==4);
    cell.contentView=nil; [grid layoutSubtreeIfNeeded];
    CHECK("nil clears cell and its attached view without changing matrix shape",
          cell.contentView==nil && wide.superview==nil && wide.detached==1 &&
          [grid cellForView:inner]==nil && grid.numberOfRows==2 && grid.numberOfColumns==2 && grid.subviews.count==3);
    CHECK("clearing content restores sibling geometry based on remaining cells",
          frame(b,16,0,10,10)&&frame(c,0,16,10,10)&&frame(d,16,16,10,10));
    cell.contentView=a;
    NSView *sentinel=[NSGridCell emptyContentView]; cell.contentView=sentinel;
    CHECK("empty content sentinel clears cell without becoming a real child",
          cell.contentView==nil && sentinel.superview==nil && a.superview==nil && [grid cellForView:sentinel]==nil);
    cell.contentView=b;
    CHECK("reassigning an occupied view within same grid leaves one cell owner",
          other.contentView==nil && cell.contentView==b && [grid cellForView:b]==cell && b.superview==grid && grid.subviews.count==3);
    // Restore the original column structure before independent placement test.
    other.contentView=wide; [grid layoutSubtreeIfNeeded];
    CHECK("populating an empty cell after grid creation also lays out real child",
          other.contentView==wide && wide.superview==grid && grid.subviews.count==4 && [grid cellForView:inner]==other);
    NSGridCell *removedCell=[grid cellAtColumnIndex:0 rowIndex:1];
    [grid removeRowAtIndex:1];
    GridContentView *notAttached=child(18,11); removedCell.contentView=notAttached;
    CHECK("retained removed cell may change detached model without affecting former grid",
          removedCell.row==nil && removedCell.column==nil && removedCell.contentView==notAttached &&
          notAttached.superview==nil && grid.numberOfRows==1 && [grid cellForView:notAttached]==nil);

    GridContentView *p=child(10,12),*q=child(10,12),*r=child(10,12),*s=child(10,12);
    NSGridView *layout=[NSGridView gridViewWithViews:@[@[p,q],@[r,s]]];
    NSGridColumn *col=[layout columnAtIndex:0]; col.width=50;
    NSGridRow *row=[layout rowAtIndex:0]; row.height=30;
    NSGridCell *pc=[layout cellAtColumnIndex:0 rowIndex:0];
    [layout layoutSubtreeIfNeeded];
    CHECK("fixed row and column dimensions preserve inherited default placement",frame(p,0,9,10,12)&&frame(q,56,9,10,12));
    pc.xPlacement=NSGridCellPlacementTrailing; pc.yPlacement=NSGridCellPlacementBottom;
    [layout layoutSubtreeIfNeeded];
    CHECK("direct cell placement changes automatically relayout already arranged view",frame(p,40,18,10,12)&&frame(q,56,9,10,12));
    pc.xPlacement=NSGridCellPlacementInherited; pc.yPlacement=NSGridCellPlacementInherited;
    col.xPlacement=NSGridCellPlacementCenter; row.yPlacement=NSGridCellPlacementTop;
    [layout layoutSubtreeIfNeeded];
    CHECK("row and column placement updates apply to inheriting cells",frame(p,20,0,10,12)&&frame(q,56,0,10,12));
    col.xPlacement=NSGridCellPlacementInherited; row.yPlacement=NSGridCellPlacementInherited;
    layout.xPlacement=NSGridCellPlacementTrailing; layout.yPlacement=NSGridCellPlacementBottom;
    [layout layoutSubtreeIfNeeded];
    CHECK("grid default placement changes also relayout inherited cells",frame(p,40,18,10,12)&&frame(q,56,18,10,12));
    layout.columnSpacing=11; layout.rowSpacing=9; [layout layoutSubtreeIfNeeded];
    CHECK("changing grid spacing updates existing layout positions",frame(q,61,18,10,12)&&frame(r,40,39,10,12));
    pc.xPlacement=NSGridCellPlacementFill; pc.yPlacement=NSGridCellPlacementFill;
    [layout layoutSubtreeIfNeeded];
    CHECK("cell fill placement consumes full specified row and column extent",frame(p,0,0,50,30));
    GridContentView *oversize=child(80,40); pc.contentView=oversize;
    [layout layoutSubtreeIfNeeded];
    CHECK("new content follows existing cell fill and fixed size, not preferred oversize dimensions",
          frame(oversize,0,0,50,30)&&p.superview==nil&&oversize.superview==layout&&[layout cellForView:oversize]==pc);
    puts("GRID CELL CONTENT OK"); return 0;
} }
