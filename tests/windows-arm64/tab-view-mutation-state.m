/* Public NSTabView selection and list changes; no window or host input. */
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface TabMutationPage : NSView { NSUInteger _moves; }
@property(readonly) NSUInteger moves;
@end
@implementation TabMutationPage
- (NSUInteger)moves { return _moves; }
- (void)viewDidMoveToSuperview { [super viewDidMoveToSuperview]; ++_moves; }
@end
@interface TabMutationDelegate : NSObject <NSTabViewDelegate>
@property(retain) NSMutableArray *events;
@property(assign) NSTabViewItem *veto, *removeOnShould, *oldSelection, *observedSelection;
@property BOOL didObserveAttached;
@property NSInteger observedCount;
@end
@implementation TabMutationDelegate
- (instancetype)init { if ((self=[super init])) _events=[[NSMutableArray alloc] init]; return self; }
- (void)dealloc { [_events release]; [super dealloc]; }
- (BOOL)tabView:(NSTabView *)tab shouldSelectTabViewItem:(NSTabViewItem *)i {
    [_events addObject:@"should"]; _oldSelection=tab.selectedTabViewItem;
    if (i && i==_removeOnShould) [tab removeTabViewItem:i];
    return !_veto || _veto!=i;
}
- (void)tabView:(NSTabView *)tab willSelectTabViewItem:(NSTabViewItem *)i {
    [_events addObject:@"will"]; _oldSelection=tab.selectedTabViewItem;
}
- (void)tabView:(NSTabView *)tab didSelectTabViewItem:(NSTabViewItem *)i {
    [_events addObject:@"did"]; _observedSelection=tab.selectedTabViewItem;
    _didObserveAttached = i ? i.view.superview==tab : tab.selectedTabViewItem==nil;
}
- (void)tabViewDidChangeNumberOfTabViewItems:(NSTabView *)tab {
    [_events addObject:@"count"]; _observedCount=tab.numberOfTabViewItems;
}
@end

static TabMutationPage *page(void) {
    return [[[TabMutationPage alloc] initWithFrame:NSMakeRect(0,0,40,30)] autorelease];
}
static NSTabViewItem *item(NSString *label) {
    NSTabViewItem *i=[[[NSTabViewItem alloc] initWithIdentifier:label] autorelease];
    i.label=label; i.view=page(); return i;
}
static BOOL shown(NSTabView *t, NSTabViewItem *i) {
    return t.selectedTabViewItem==i && (i ? i.view.superview==t : t.subviews.count==0);
}
static BOOL raises(void (^op)(void), NSString *name) {
    @try { op(); } @catch(NSException *e) { return [e.name isEqualToString:name]; }
    return NO;
}
#define CHECK(name,expr) do { if (!(expr)) { fprintf(stderr,"FAIL: %s\n",name); return 1; } puts("PASS: " name); } while(0)

int main(void){ @autoreleasepool {
    NSTabView *t=[[NSTabView alloc] initWithFrame:NSMakeRect(5,6,240,120)];
    TabMutationDelegate *d=[[TabMutationDelegate alloc] init]; t.delegate=d;
    NSTabViewItem *a=item(@"A"), *b=item(@"B"), *c=item(@"C"), *x=item(@"X"), *y=item(@"Y");
    CHECK("empty tab view has no item or visible page", shown(t,nil) && t.numberOfTabViewItems==0);
    [t addTabViewItem:a];
    CHECK("initial item is owned and displayed", a.tabView==t && shown(t,a));
    CHECK("initial selection sends delegate notifications", ([d.events isEqual:@[@"should",@"will",@"did",@"count"]]));
    CHECK("delegate sees old and new selection in the correct phase", d.oldSelection==nil && d.observedSelection==a && d.didObserveAttached);
    CHECK("page sized to the tab content bounds", NSEqualRects(a.view.frame,t.bounds) && d.observedCount==1);

    NSUInteger originalMoves=((TabMutationPage *)a.view).moves;
    [d.events removeAllObjects]; [t addTabViewItem:b]; [t addTabViewItem:c];
    CHECK("unselected appends preserve earlier page", shown(t,a) && ((TabMutationPage *)a.view).moves==originalMoves);
    CHECK("append sets ownership and reports item counts", b.tabView==t && c.tabView==t && d.observedCount==3 &&
          ([d.events isEqual:@[@"count",@"count"]]));
    CHECK("index lookup returns current member and safely handles absent index", [t tabViewItemAtIndex:1]==b &&
          [t tabViewItemAtIndex:-1]==nil && [t tabViewItemAtIndex:3]==nil);
    [d.events removeAllObjects]; d.veto=b; [t selectTabViewItemAtIndex:1];
    CHECK("delegate veto keeps previously selected page", shown(t,a) && b.view.superview==nil && ([d.events isEqual:@[@"should"]]));
    d.veto=nil; [d.events removeAllObjects];
    [t selectTabViewItemWithIdentifier:[NSMutableString stringWithString:@"B"]];
    CHECK("selection by equal identifier displays its page", shown(t,b) && a.view.superview==nil);
    CHECK("approved selection notifies should will and did in order", ([d.events isEqual:@[@"should",@"will",@"did"]]) &&
          d.oldSelection==a && d.observedSelection==b && d.didObserveAttached);
    TabMutationPage *bPage=(TabMutationPage *)b.view; NSUInteger bMoves=bPage.moves;
    [d.events removeAllObjects]; [t selectTabViewItem:b];
    CHECK("selecting same item does not detach or re-notify", shown(t,b) && bPage.moves==bMoves && d.events.count==0);
    NSArray *snapshot=t.tabViewItems;
    [t insertTabViewItem:x atIndex:0];
    CHECK("insert at front preserves selected identity", shown(t,b) && [t indexOfTabViewItem:b]==2 && bPage.moves==bMoves && x.tabView==t);
    CHECK("insert notifies list change only", ([d.events isEqual:@[@"count"]]) && d.observedCount==4);
    CHECK("original item-array snapshot remains unchanged", snapshot.count==3 && [snapshot objectAtIndex:1]==b);
    [d.events removeAllObjects]; [t removeTabViewItem:x];
    CHECK("earlier removal preserves page and clears removed owner", shown(t,b) && [t indexOfTabViewItem:b]==1 && bPage.moves==bMoves && x.tabView==nil);
    CHECK("earlier removal sends count callback only", ([d.events isEqual:@[@"count"]]) && d.observedCount==3);

    NSTabView *other=[[NSTabView alloc] initWithFrame:NSZeroRect];
    CHECK("attached item is never silently duplicated or transferred", raises(^{[t addTabViewItem:b];},NSInvalidArgumentException) &&
          raises(^{[other addTabViewItem:b];},NSInvalidArgumentException) && other.numberOfTabViewItems==0 && b.tabView==t);
    CHECK("invalid insertion is rejected without mutation", raises(^{[t insertTabViewItem:x atIndex:4];},NSRangeException) &&
          raises(^{[t insertTabViewItem:x atIndex:-1];},NSRangeException) && t.numberOfTabViewItems==3 && shown(t,b));
    [t selectTabViewItemAtIndex:999]; [t selectTabViewItemWithIdentifier:@"Missing"]; [t selectTabViewItem:x];
    CHECK("unknown selection does not clear existing content", shown(t,b) && bPage.moves==bMoves);
    [other release];

    [d.events removeAllObjects];
    TabMutationPage *replacement=page(); b.view=replacement;
    CHECK("replacing selected view swaps page without selecting another item", shown(t,b) && bPage.superview==nil && replacement.superview==t);
    CHECK("selected-page replacement does not emit selection callbacks", d.events.count==0);
    c.view=page();
    CHECK("replacing unselected view does not display it", c.view.superview==nil && shown(t,b));
    [t selectTabViewItem:nil];
    CHECK("explicit deselection detaches page and reports nil selection", shown(t,nil) && replacement.superview==nil && d.observedSelection==nil);
    [t selectTabViewItem:b];
    CHECK("reselect restores current associated page", shown(t,b) && replacement.superview==t);

    [d.events removeAllObjects]; [t removeTabViewItem:b];
    CHECK("remove selected middle item chooses next available page", shown(t,c) && b.tabView==nil && replacement.superview==nil);
    CHECK("removal notifies accepted fallback and then count", ([d.events isEqual:@[@"should",@"will",@"did",@"count"]]) && d.observedCount==2);
    [t removeTabViewItem:c];
    CHECK("remove last-position selection chooses previous page", shown(t,a) && c.tabView==nil && c.view.superview==nil);
    [t removeTabViewItem:a];
    CHECK("remove last item clears selection and managed view", shown(t,nil) && t.numberOfTabViewItems==0 && a.tabView==nil && a.view.superview==nil);

    [t addTabViewItem:x]; [t addTabViewItem:y];
    CHECK("adding again after empty restores first selection", shown(t,x) && x.tabView==t && y.tabView==t);
    [d.events removeAllObjects]; d.removeOnShould=y; [t selectTabViewItem:y]; d.removeOnShould=nil;
    CHECK("delegate removal of candidate cannot select a detached item", shown(t,x) && y.tabView==nil &&
          ([d.events isEqual:@[@"should",@"count"]]) && d.observedCount==1);
    [t addTabViewItem:y]; d.veto=y; [d.events removeAllObjects]; [t removeTabViewItem:x];
    CHECK("vetoed replacement after removal leaves no stale page", shown(t,nil) && y.tabView==t && x.tabView==nil);
    CHECK("vetoed fallback still reports count change", ([d.events isEqual:@[@"should",@"count"]]) && d.observedCount==1);
    d.veto=nil; [t selectTabViewItem:y];
    CHECK("valid selection after veto is available", shown(t,y));
    t.delegate=nil; [t release];
    CHECK("container deallocation clears remaining tab owner", y.tabView==nil && y.view.superview==nil);
    [d release];
    puts("TAB VIEW MUTATION STATE OK"); return 0;
} }
