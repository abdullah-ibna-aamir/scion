/* Pure helper checks on the host; detached NSTableView public model on guest. */
#include <stdio.h>
#include <math.h>
#include "../../src/appkit/table_row_geometry.h"
#define CHECK(name,expr) do { if (!(expr)) { fprintf(stderr,"FAIL: %s\n",name); return 1; } puts("PASS: " name); } while(0)

static int scalarRows(void) {
    static const double strides[]={0.125,0.5,0.7,1,10.75,17,20.15};
    size_t ranges=0, points=0;
    for (size_t n=0;n<=24;n+=3) for (unsigned s=0;s<sizeof strides/sizeof strides[0];s++) {
        double step=strides[s];
        // Independently enumerate all actual row rectangles.
        for (int k=-2;k<=(int)n+1;k++) for (int a=-1;a<=1;a++) {
            double y=(double)k*step;
            y += a*step/1024;
            size_t expected=n;
            for (size_t i=0;i<n;i++) {
                double bottom=(double)i*step+step;
                if (bottom>y) { expected=i; break; }
            }
            if (mw_table_first_end_after(n,step,y)!=expected) { fprintf(stderr,"FAIL row boundary\n"); return 1; }
            points++;
            for (int l=k;l<=(int)n+2;l++) for (int b=-1;b<=1;b++) {
                double end=(double)l*step;
                end += b*step/1024;
                size_t first=0,count=0;
                if (end>y) for (size_t i=0;i<n;i++) {
                    double top=(double)i*step;
                    if (top<end && top+step>y) { if (!count) first=i; ++count; }
                }
                MWTableRowRange got=mw_table_fixed_rows(n,step,y,end);
                if (got.location!=first || got.length!=count) {
                    fprintf(stderr,"FAIL overlap n=%zu stride=%g lo=%.17g hi=%.17g\n",n,step,y,end); return 1;
                }
                ranges++;
            }
        }
    }
    MWTableRowRange z=mw_table_fixed_rows(10,0,0,10);
    CHECK("zero stride has no occupied interval",z.length==0);
    printf("PASS %zu row-boundary and %zu rectangle-overlap scalar cases\n",points,ranges);
    return 0;
}

#ifdef __OBJC__
#import <AppKit/AppKit.h>
@interface TableGeometryModel : NSObject <NSTableViewDataSource,NSTableViewDelegate>
@property NSInteger count;
@property NSUInteger invalidQueries;
@end
@implementation TableGeometryModel
- (NSInteger)numberOfRowsInTableView:(NSTableView *)t { return _count; }
- (CGFloat)tableView:(NSTableView *)t heightOfRow:(NSInteger)r {
    const double h[]={7.25,13.5,5.5};
    if (r<0 || r>=_count || r>=3) { ++_invalidQueries; return 0; }
    return h[r];
}
@end
static BOOL rangeIs(NSRange r, NSUInteger loc, NSUInteger len) {
    return r.length==len && (!len || r.location==loc);
}
static int guestQueries(void) {
    NSTableView *t=[[NSTableView alloc] initWithFrame:NSMakeRect(0,0,260,120)];
    TableGeometryModel *model=[[TableGeometryModel alloc] init];
    model.count=3;
    t.rowHeight=10.25; t.intercellSpacing=NSMakeSize(2,0.5);
    t.dataSource=model;
    NSTableColumn *a=[[NSTableColumn alloc] initWithIdentifier:@"A"];
    NSTableColumn *b=[[NSTableColumn alloc] initWithIdentifier:@"B"];
    NSTableColumn *c=[[NSTableColumn alloc] initWithIdentifier:@"C"];
    a.width=40; b.width=60; c.width=20;
    [t addTableColumn:a]; [t addTableColumn:b]; [t addTableColumn:c];
    CHECK("uniform row rectangles keep fractional heights and placement",
          NSEqualRects([t rectOfRow:1],NSMakeRect(0,10.75,260,10.75)));
    CHECK("invalid negative and one-past rows return zero rect",
          NSEqualRects([t rectOfRow:-1],NSZeroRect) && NSEqualRects([t rectOfRow:3],NSZeroRect));
    CHECK("invalid negative and one-past columns return zero rect",
          NSEqualRects([t rectOfColumn:-1],NSZeroRect) && NSEqualRects([t rectOfColumn:3],NSZeroRect));
    CHECK("invalid cell indexes return zero rect rather than negative or fictitious geometry",
          NSEqualRects([t frameOfCellAtColumn:-1 row:1],NSZeroRect) &&
          NSEqualRects([t frameOfCellAtColumn:3 row:1],NSZeroRect) &&
          NSEqualRects([t frameOfCellAtColumn:0 row:3],NSZeroRect) &&
          NSEqualRects([t frameOfCellAtColumn:0 row:-1],NSZeroRect));
    CHECK("valid cell frame retains intercell insets",
          NSEqualRects([t frameOfCellAtColumn:1 row:1],NSMakeRect(43,11,60,10.25)));
    CHECK("row query includes leading boundary and excludes trailing boundary",
          [t rowAtPoint:NSMakePoint(2,0)]==0 && [t rowAtPoint:NSMakePoint(2,10.75)]==1 &&
          [t rowAtPoint:NSMakePoint(2,21.5)]==2 && [t rowAtPoint:NSMakePoint(2,32.25)]==-1);
    CHECK("row point outside either horizontal side is not a row",
          [t rowAtPoint:NSMakePoint(-1,5)]==-1 && [t rowAtPoint:NSMakePoint(260,5)]==-1);
    CHECK("column point outside either vertical side is not a column",
          [t columnAtPoint:NSMakePoint(4,-1)]==-1 && [t columnAtPoint:NSMakePoint(4,120)]==-1);
    CHECK("column query still identifies ordinary inside locations",
          [t columnAtPoint:NSMakePoint(4,5)]==0 && [t columnAtPoint:NSMakePoint(42,5)]==1 &&
          [t columnAtPoint:NSMakePoint(104,5)]==2 && [t columnAtPoint:NSMakePoint(140,5)]==-1);
    CHECK("sub-hundredth rectangle selects only actual intersecting row",
          rangeIs([t rowsInRect:NSMakeRect(0,10.75,4,0.001)],1,1));
    CHECK("fractional overlap spanning boundary includes both adjacent rows",
          rangeIs([t rowsInRect:NSMakeRect(0,10.7495,4,0.001)],0,2));
    CHECK("exact row-sized interval excludes the next row",
          rangeIs([t rowsInRect:NSMakeRect(0,10.75,4,10.75)],1,1));
    CHECK("rectangle above first row or beyond last row is empty",
          rangeIs([t rowsInRect:NSMakeRect(0,-2,4,1)],0,0) &&
          rangeIs([t rowsInRect:NSMakeRect(0,32.25,4,5)],0,0));
    CHECK("a zero area rectangle selects no rows",
          rangeIs([t rowsInRect:NSMakeRect(0,10,0,2)],0,0) &&
          rangeIs([t rowsInRect:NSMakeRect(0,10,4,0)],0,0));
    CHECK("rectangle extending beyond both ends contains all rows",
          rangeIs([t rowsInRect:NSMakeRect(0,-5,4,60)],0,3));
    CHECK("row-range selection depends on the vertical interval",
          rangeIs([t rowsInRect:NSMakeRect(1000,10.75,4,0.5)],1,1));
    CHECK("column intersections include distinct visible columns",
          [[t columnIndexesInRect:NSMakeRect(39,0,5,30)] isEqualToIndexSet:
             [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0,2)]]);
    b.hidden=YES;
    CHECK("hidden column does not contribute to point or rectangle queries",
          [t columnAtPoint:NSMakePoint(43,5)]==2 &&
          [t columnIndexesInRect:NSMakeRect(0,0,100,30)].count==2 &&
          [[t columnIndexesInRect:NSMakeRect(0,0,100,30)] containsIndex:0] &&
          [[t columnIndexesInRect:NSMakeRect(0,0,100,30)] containsIndex:2] &&
          ![[t columnIndexesInRect:NSMakeRect(0,0,100,30)] containsIndex:1]);
    CHECK("hidden cell has no drawable frame and zero-area column query is empty",
          NSEqualRects([t frameOfCellAtColumn:1 row:1],NSZeroRect) &&
          [t columnIndexesInRect:NSMakeRect(0,0,4,0)].count==0);
    b.hidden=NO;
    t.delegate=model;
    [t noteHeightOfRowsWithIndexesChanged:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0,3)]];
    CHECK("variable row starts and heights reflect delegate",
          NSEqualRects([t rectOfRow:1],NSMakeRect(0,7.75,260,14)) &&
          NSEqualRects([t rectOfRow:2],NSMakeRect(0,21.75,260,6)));
    CHECK("variable row tiny intervals honor both exact boundary sides",
          rangeIs([t rowsInRect:NSMakeRect(0,21.75,5,0.001)],2,1) &&
          rangeIs([t rowsInRect:NSMakeRect(0,21.7495,5,0.001)],1,2));
    CHECK("variable rows above and below the occupied extent are empty",
          rangeIs([t rowsInRect:NSMakeRect(0,-1,5,0.9)],0,0) &&
          rangeIs([t rowsInRect:NSMakeRect(0,27.75,5,1)],0,0));
    CHECK("point query respects successive variable boundaries",
          [t rowAtPoint:NSMakePoint(4,7.75)]==1 && [t rowAtPoint:NSMakePoint(4,21.75)]==2 &&
          [t rowAtPoint:NSMakePoint(4,27.75)]==-1);
    CHECK("invalid geometry never asks row-height delegate for invalid row",
          NSEqualRects([t rectOfRow:-1],NSZeroRect) && NSEqualRects([t rectOfRow:3],NSZeroRect) &&
          NSEqualRects([t frameOfCellAtColumn:0 row:4],NSZeroRect) && model.invalidQueries==0);
    model.count=0; [t reloadData];
    CHECK("empty data source has no row point, range or rectangle",
          [t rowAtPoint:NSMakePoint(2,0)]==-1 &&
          rangeIs([t rowsInRect:NSMakeRect(0,-10,4,100)],0,0) &&
          NSEqualRects([t rectOfRow:0],NSZeroRect) && model.invalidQueries==0);
    t.delegate=nil; t.dataSource=nil; [t release]; [a release]; [b release]; [c release]; [model release];
    return 0;
}
#endif
int main(void) {
#ifdef __OBJC__
    @autoreleasepool { if (scalarRows() || guestQueries()) return 1; puts("TABLE GEOMETRY QUERIES OK"); }
#else
    if (scalarRows()) return 1;
    puts("TABLE GEOMETRY HOST OK");
#endif
    return 0;
}
