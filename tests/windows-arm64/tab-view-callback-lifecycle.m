/* Model-only ordinary view/delegate lifecycle. No window, app or input. */
#import <AppKit/AppKit.h>
#include <stdio.h>

static NSUInteger endedTabs;
@interface TabLifecycleView : NSTabView @end
@implementation TabLifecycleView
- (void)dealloc { ++endedTabs; [super dealloc]; }
@end

typedef NS_ENUM(NSInteger, TabDropMode) { TabDropNone, TabDropOnCount, TabDropOnSelection };
@interface TabLifecycleDelegate : NSObject <NSTabViewDelegate>
@property TabDropMode mode;
@property BOOL survivedDetach, detached, countSawPage, selectionSawPage;
@property NSUInteger counts, selections;
@property NSInteger lastCount;
- (void)reset;
@end
@implementation TabLifecycleDelegate
- (void)reset {
    _mode=TabDropNone; _survivedDetach=NO; _detached=NO;
    _countSawPage=NO; _selectionSawPage=NO; _counts=0; _selections=0; _lastCount=-1;
}
- (void)detachTab:(NSTabView *)tab {
    _mode=TabDropNone;
    NSUInteger before=endedTabs;
    // The superview is the last outside owner. Detach it by the ordinary
    // AppKit hierarchy method, rather than inspecting a reference count.
    [tab removeFromSuperview];
    _survivedDetach=endedTabs==before;
    if (_survivedDetach) _detached=tab.superview==nil;
}
- (void)tabView:(NSTabView *)tab didSelectTabViewItem:(NSTabViewItem *)i {
    ++_selections;
    if (_mode==TabDropOnSelection) [self detachTab:tab];
    if (_detached || _mode!=TabDropNone)
        _selectionSawPage=(_survivedDetach || !_detached) && tab.selectedTabViewItem==i &&
            (!i.view || i.view.superview==tab);
}
- (void)tabViewDidChangeNumberOfTabViewItems:(NSTabView *)tab {
    ++_counts;
    if (_mode==TabDropOnCount) [self detachTab:tab];
    if (_detached && _survivedDetach) {
        _lastCount=tab.numberOfTabViewItems;
        _countSawPage=tab.selectedTabViewItem && tab.selectedTabViewItem.view.superview==tab;
    }
}
@end

/* Only the temporary holder owns this container after returning. The
 * delegate can release that ownership during an ordinary callback. */
static NSTabView *heldTab(NSView *holder, TabLifecycleDelegate *delegate) {
    TabLifecycleView *t=[[TabLifecycleView alloc] initWithFrame:NSMakeRect(0,0,180,100)];
    t.delegate=delegate;
    [holder addSubview:t]; [t release]; return t;
}
static NSView *plainPage(void) {
    return [[[NSView alloc] initWithFrame:NSMakeRect(0,0,30,20)] autorelease];
}
static NSTabViewItem *item(NSString *label) {
    NSTabViewItem *i=[[[NSTabViewItem alloc] initWithIdentifier:label] autorelease];
    i.view=plainPage(); return i;
}
static BOOL ended(NSUInteger before, NSView *holder, NSTabViewItem *i) {
    return endedTabs==before+1 && holder.subviews.count==0 && i.tabView==nil && i.view.superview==nil;
}

@interface TabChangingPage : NSView
@property(assign) NSTabViewItem *item;
@property(retain) NSView *replacement;
@property BOOL armed;
@property NSUInteger arrivals, departures;
@end
@implementation TabChangingPage
- (void)dealloc { [_replacement release]; [super dealloc]; }
- (void)viewWillMoveToSuperview:(NSView *)v {
    [super viewWillMoveToSuperview:v];
    if (!v) { ++_departures; return; }
    ++_arrivals;
    if (_armed) {
        _armed=NO;
        NSView *next=[_replacement retain];
        self.replacement=nil;
        _item.view=next;  // change the selected item's view during attachment
        [next release];
    }
}
@end
static TabChangingPage *changing(NSTabViewItem *i, NSView *replacement) {
    TabChangingPage *p=[[[TabChangingPage alloc] initWithFrame:NSMakeRect(0,0,30,20)] autorelease];
    p.item=i; p.replacement=replacement; p.armed=YES; return p;
}
@interface TabPageWitness : NSObject <NSTabViewDelegate>
@property BOOL sawCurrentPage;
@property NSUInteger selections;
@end
@implementation TabPageWitness
- (void)tabView:(NSTabView *)t didSelectTabViewItem:(NSTabViewItem *)i {
    ++_selections; _sawCurrentPage=t.selectedTabViewItem==i && t.subviews.count==(i.view?1u:0u) &&
        (!i.view || (i.view.superview==t && [t.subviews objectAtIndex:0]==i.view));
}
@end
static BOOL onlyPage(NSTabView *t, NSTabViewItem *i, NSView *page) {
    NSArray *children=t.subviews;
    return t.selectedTabViewItem==i && i.view==page && children.count==(page?1u:0u) &&
           (!page || (page.superview==t && [children objectAtIndex:0]==page));
}
#define CHECK(name,expr) do { if (!(expr)) { fprintf(stderr,"FAIL: %s\n",name); return 1; } puts("PASS: " name); } while(0)

int main(void) { @autoreleasepool {
    NSView *holder=[[[NSView alloc] initWithFrame:NSMakeRect(0,0,200,150)] autorelease];
    TabLifecycleDelegate *d=[[[TabLifecycleDelegate alloc] init] autorelease];

    // Count callback after insertion drops the last external owner.
    NSUInteger before=endedTabs;
    NSTabView *t=heldTab(holder,d); NSTabViewItem *a=item(@"A");
    d.mode=TabDropOnCount;
    [t addTabViewItem:a];
    CHECK("count callback can detach receiver and still observe its item", d.survivedDetach && d.detached &&
          d.counts==1 && d.lastCount==1 && d.countSawPage);
    CHECK("first insertion releases its temporary lifetime after returning", ended(before,holder,a));

    // Nested initial selection drops the owner before outer count delivery.
    [d reset]; before=endedTabs; t=heldTab(holder,d); a=item(@"B");
    d.mode=TabDropOnSelection; [t addTabViewItem:a];
    CHECK("drop in initial selection still permits subsequent count delivery", d.survivedDetach && d.detached &&
          d.selections==1 && d.selectionSawPage && d.counts==1 && d.lastCount==1 && d.countSawPage);
    CHECK("selection-retained container dies only after outer insertion", ended(before,holder,a));

    // Selected removal chooses another tab; its selection delegate drops owner.
    [d reset]; before=endedTabs; t=heldTab(holder,d); a=item(@"C"); NSTabViewItem *b=item(@"D");
    [t addTabViewItem:a]; [t addTabViewItem:b]; [d reset]; d.mode=TabDropOnSelection;
    [t removeTabViewItem:a];
    CHECK("fallback-selection callback survives through removal count notification", d.survivedDetach && d.detached &&
          d.selections==1 && d.selectionSawPage && d.counts==1 && d.lastCount==1 && d.countSawPage);
    CHECK("removed and remaining items lose parent when outer removal finishes", ended(before,holder,b) && a.tabView==nil && a.view.superview==nil);

    // Removing an inactive item also has a count callback and receiver lifetime.
    [d reset]; before=endedTabs; t=heldTab(holder,d); a=item(@"E"); b=item(@"F");
    [t addTabViewItem:a]; [t addTabViewItem:b]; [d reset]; d.mode=TabDropOnCount;
    [t removeTabViewItem:b];
    CHECK("inactive removal count callback survives last-owner detachment", d.survivedDetach && d.detached &&
          d.selections==0 && d.counts==1 && d.lastCount==1 && d.countSawPage);
    CHECK("inactive removal finalizes retained scope without keeping receiver alive", ended(before,holder,a) && b.tabView==nil);

    // Page changes in willMoveToSuperview happen while NSView.addSubview
    // is still completing. The final managed view must be the latest choice.
    NSTabView *pageTabs=[[NSTabView alloc] initWithFrame:NSMakeRect(0,0,200,120)];
    TabPageWitness *w=[[[TabPageWitness alloc] init] autorelease]; pageTabs.delegate=w;
    NSTabViewItem *p=item(@"Page"); NSView *finalPage=plainPage();
    TabChangingPage *stale=changing(p,finalPage); p.view=stale;
    [pageTabs addTabViewItem:p];
    CHECK("initial attachment callback can replace the selected page", onlyPage(pageTabs,p,finalPage) && stale.superview==nil);
    CHECK("didSelect sees final content, not obsolete attachment", w.selections==1 && w.sawCurrentPage && stale.arrivals==1 && stale.departures==1);

    NSView *last=plainPage();
    TabChangingPage *middle=changing(p,last);
    TabChangingPage *first=changing(p,middle);
    p.view=first;
    CHECK("finite replacement cascade reconciles latest page once", onlyPage(pageTabs,p,last) &&
          first.superview==nil && middle.superview==nil && finalPage.superview==nil);
    CHECK("cascade leaves no duplicate/stale children or extra selection callbacks", first.arrivals==1 && first.departures==1 &&
          middle.arrivals==1 && middle.departures==1 && w.selections==1);

    // A finite return to the original desired view must not add it twice.
    TabChangingPage *again=changing(p,nil), *intermediate=changing(p,again);
    again.replacement=intermediate; p.view=again;
    CHECK("one-shot return to same page keeps one attachment", onlyPage(pageTabs,p,again) && intermediate.superview==nil &&
          again.arrivals==2 && again.departures==1 && intermediate.arrivals==1 && intermediate.departures==1);
    TabChangingPage *clears=changing(p,nil); p.view=clears;
    CHECK("clearing selected item's view during attachment leaves no stale page", onlyPage(pageTabs,p,nil) &&
          clears.superview==nil && again.superview==nil && clears.arrivals==1 && clears.departures==1);
    p.view=plainPage();
    CHECK("normal assignment still restores content after nested callbacks", onlyPage(pageTabs,p,p.view) && w.selections==1);
    [pageTabs release];

    puts("TAB VIEW CALLBACK LIFECYCLE OK"); return 0;
} }
