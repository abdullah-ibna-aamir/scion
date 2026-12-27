/* Shared width state on host; guest exercises public detached table model. */
#include <stdio.h>
#include <math.h>
#include <float.h>
#include "../../src/appkit/table_column_width.h"
#define CHECK(name,expr) do { if (!(expr)) { fprintf(stderr,"FAIL: %s\n",name); return 1; } puts("PASS: " name); } while(0)
static int near(double a,double b) { return fabs(a-b)<1e-9; }
static int same(MWTableColumnWidths s,double min,double max,double w) {
    return near(s.min,min)&&near(s.max,max)&&near(s.width,w);
}
static int widthModel(void) {
    unsigned cases=0;
    for(int lo=0;lo<=50;lo+=5) for(int hi=lo;hi<=70;hi+=5)
    for(int cur=lo;cur<=hi;cur+=5) for(int q=-5;q<=80;q+=5) {
        MWTableColumnWidths start={lo,hi,cur};
        int clamped=q<lo?lo:q>hi?hi:q;
        MWTableColumnWidths got=mw_column_set_width(start,q);
        if(!same(got,lo,hi,clamped))return 1;
        double fit=q<0?0:q;
        got=mw_column_fit_header(start,q);
        if(!same(got,fit<lo?fit:lo,fit>hi?fit:hi,fit))return 1;
        if(q>=lo&&q<=hi) {
            got=mw_column_set_min(start,q);
            if(!same(got,q,hi,cur<q?q:cur))return 1;
            got=mw_column_set_max(start,q);
            if(!same(got,lo,q,cur>q?q:cur))return 1;
            cases+=2;
        }
        cases+=2;
    }
    MWTableColumnWidths s={10,70,30};
    CHECK("minimum beyond maximum keeps ordered width bounds",same(mw_column_set_min(s,80),80,80,80));
    CHECK("maximum below minimum keeps ordered width bounds",same(mw_column_set_max(s,4),4,4,4));
    CHECK("fractional width and header extents remain fractional",same(mw_column_fit_header(s,80.25),10,80.25,80.25));
    CHECK("nonfinite requests preserve accepted width state",
          same(mw_column_set_width(s,__builtin_nan("")),10,70,30)&&
          same(mw_column_set_min(s,__builtin_inf()),10,70,30)&&
          same(mw_column_set_max(s,-__builtin_inf()),10,70,30)&&
          same(mw_column_fit_header(s,__builtin_nan("")),10,70,30));
    printf("PASS %u ordinary column width state cases and 4 edge checks\n",cases);return 0;
}
#ifdef __OBJC__
#import <AppKit/AppKit.h>
@interface KnownHeaderCell : NSTableHeaderCell
@property CGFloat preferred;
@end
@implementation KnownHeaderCell
- (NSSize)cellSize { return NSMakeSize(_preferred,20); }
@end
@interface WidthWitness : NSObject
@property(assign) NSTableView *table;
@property(assign) NSTableColumn *column;
@property CGFloat oldWidth,newWidth;
@property NSUInteger notifications;
@property BOOL coherent;
@end
@implementation WidthWitness
- (void)changed:(NSNotification *)n {
    ++_notifications;
    _oldWidth=[n.userInfo[@"NSOldWidth"] doubleValue];
    _newWidth=_column.width;
    NSInteger i=[_table.tableColumns indexOfObjectIdenticalTo:_column];
    NSRect r=[_table rectOfColumn:i],h=[_table.headerView headerRectOfColumn:i];
    _coherent=n.object==_table && n.userInfo[@"NSTableColumn"]==_column &&
        [n.userInfo[@"NSOldWidth"] isKindOfClass:[NSNumber class]] &&
        near(r.size.width,_newWidth+_table.intercellSpacing.width) && near(h.size.width,r.size.width);
}
@end
static int publicWidths(void) {
    NSTableColumn *col=[[NSTableColumn alloc] initWithIdentifier:@"width"];
    CHECK("documented default width, minimum, maximum and resize mask",
          col.width==100 && col.minWidth==10 && col.maxWidth==(CGFloat)FLT_MAX &&
          col.resizingMask==(NSTableColumnAutoresizingMask|NSTableColumnUserResizingMask) && col.isResizable);
    col.maxWidth=200; col.width=300;
    CHECK("direct width is clamped to upper bound",col.width==200);
    col.minWidth=40; col.width=1;
    CHECK("direct width is clamped to lower bound",col.width==40);
    col.minWidth=90;
    CHECK("setting a new minimum immediately raises current width",col.width==90 && col.minWidth==90);
    col.minWidth=20; col.maxWidth=60;
    CHECK("setting a lower maximum immediately lowers current width",col.width==60 && col.maxWidth==60);
    col.maxWidth=250; col.width=100.5;
    NSTableView *t=[[NSTableView alloc] initWithFrame:NSMakeRect(0,0,400,100)];
    t.columnAutoresizingStyle=NSTableViewNoColumnAutoresizing; t.intercellSpacing=NSMakeSize(2,1);
    [t addTableColumn:col];
    WidthWitness *w=[[WidthWitness alloc] init];
    w.table=t; w.column=col;
    NSNotificationCenter *nc=[NSNotificationCenter defaultCenter];
    [nc addObserver:w selector:@selector(changed:) name:NSTableViewColumnDidResizeNotification object:t];
    t.needsDisplay=NO;
    col.width=130.75;
    CHECK("programmatic column change posts old width with updated table/header geometry",
          w.notifications==1 && near(w.oldWidth,100.5) && near(w.newWidth,130.75) && w.coherent && t.needsDisplay);
    col.width=130.75;
    CHECK("assigning identical width does not notify again",w.notifications==1);
    col.minWidth=140.25;
    CHECK("minimum-driven resizing posts same notification after clamp",
          w.notifications==2 && near(w.oldWidth,130.75) && near(col.width,140.25) && w.coherent);
    col.minWidth=35;
    CHECK("lowering minimum below current width leaves current size and notifications unchanged",
          w.notifications==2 && near(col.width,140.25));
    col.maxWidth=110.5;
    CHECK("maximum-driven resizing posts one change",
          w.notifications==3 && near(w.oldWidth,140.25) && near(col.width,110.5) && w.coherent);
    col.width=999;
    CHECK("assigning beyond a saturated bound is not another change",w.notifications==3 && near(col.width,110.5));
    col.resizingMask=NSTableColumnAutoresizingMask|NSTableColumnUserResizingMask; [col setResizable:NO];
    CHECK("deprecated user resizable flag preserves automatic resize flag",
          !col.isResizable && col.resizingMask==NSTableColumnAutoresizingMask);
    col.width=90;
    CHECK("disabling user resizing does not block programmatic width changes",
          col.width==90 && w.notifications==4 && w.coherent);
    [col setResizable:YES];
    CHECK("reenabling user resizing restores corresponding flag",
          col.isResizable && col.resizingMask==(NSTableColumnAutoresizingMask|NSTableColumnUserResizingMask));
    KnownHeaderCell *header=[[KnownHeaderCell alloc] init]; col.headerCell=header;
    header.preferred=180.5; [col sizeToFit];
    CHECK("sizeToFit honors header cell measurement and raises maximum as needed",
          near(col.width,180.5) && near(col.maxWidth,180.5) && near(col.minWidth,35) &&
          w.notifications==5 && near(w.oldWidth,90) && w.coherent);
    col.minWidth=100; header.preferred=25.25; [col sizeToFit];
    CHECK("sizeToFit reduces minimum to actual narrower header when required",
          near(col.width,25.25) && near(col.minWidth,25.25) && near(col.maxWidth,180.5) &&
          w.notifications==6 && near(w.oldWidth,180.5) && w.coherent);
    [col sizeToFit];
    CHECK("idempotent header fit emits no extra notification",w.notifications==6);
    [t removeTableColumn:col];
    col.width=70;
    CHECK("detached column width changes without former table notification",
          col.tableView==nil && col.width==70 && w.notifications==6);
    [nc removeObserver:w name:NSTableViewColumnDidResizeNotification object:t];
    [header release]; [w release]; [t release]; [col release]; return 0;
}
#endif
int main(void) {
#ifdef __OBJC__
    @autoreleasepool { if(widthModel()||publicWidths())return 1; puts("TABLE COLUMN WIDTH OK"); }
#else
    if(widthModel())return 1;
    puts("TABLE COLUMN WIDTH HOST OK");
#endif
    return 0;
}
