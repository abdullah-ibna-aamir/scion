/* Model-only tab container mutation; no window, target app or host input. */
#import <AppKit/AppKit.h>
#include <stdio.h>
/* Public APIs implemented in session.m; the compact Scion SDK has no
 * NSTabViewController interface declaration yet. */
@interface NSTabViewController : NSViewController
@property(copy) NSArray<NSTabViewItem *> *tabViewItems;
@property NSInteger selectedTabViewItemIndex;
- (void)addTabViewItem:(NSTabViewItem *)i;
- (void)insertTabViewItem:(NSTabViewItem *)i atIndex:(NSInteger)n;
- (void)removeTabViewItem:(NSTabViewItem *)i;
@end

@interface TabFixtureView : NSView { NSUInteger _moves; }
@property(readonly) NSUInteger moves;
@end
@implementation TabFixtureView
- (NSUInteger)moves { return _moves; }
- (void)viewDidMoveToSuperview { [super viewDidMoveToSuperview]; ++_moves; }
@end
@interface TabFixtureController : NSViewController { NSUInteger _loads; }
@property(readonly) NSUInteger loads;
@end
@implementation TabFixtureController
- (NSUInteger)loads { return _loads; }
- (void)loadView {
    ++_loads;
    self.view = [[[TabFixtureView alloc] initWithFrame:NSMakeRect(0,0,180,100)] autorelease];
    self.preferredContentSize = NSMakeSize(180,100);
}
@end

static NSTabViewItem *item(NSString *label, TabFixtureController *controller) {
    NSTabViewItem *i = [[[NSTabViewItem alloc] initWithIdentifier:label] autorelease];
    i.label = label; i.viewController = controller;
    return i;
}
static BOOL selected(NSTabViewController *t, NSTabViewItem *i, NSInteger index) {
    return t.selectedTabViewItemIndex == index && (index < 0 ||
        (t.tabViewItems.count > (NSUInteger)index && [t.tabViewItems objectAtIndex:(NSUInteger)index] == i));
}
static BOOL visible(NSView *root, TabFixtureController *c) { return c.isViewLoaded && c.view.superview == root; }
static BOOL related(NSTabViewController *t, TabFixtureController *c) {
    return c.parentViewController == t && [t.childViewControllers indexOfObjectIdenticalTo:c] != NSNotFound;
}
static BOOL raises(void (^op)(void), NSString *name) {
    @try { op(); } @catch(NSException *e) { return [e.name isEqualToString:name]; }
    return NO;
}
#define CHECK(name,expr) do { if (!(expr)) { fprintf(stderr,"FAIL: %s\n",name); return 1; } puts("PASS: " name); } while (0)

int main(void) { @autoreleasepool {
    NSTabViewController *tabs = [[NSTabViewController alloc] init];
    TabFixtureController *ca = [[[TabFixtureController alloc] init] autorelease];
    TabFixtureController *cb = [[[TabFixtureController alloc] init] autorelease];
    TabFixtureController *cc = [[[TabFixtureController alloc] init] autorelease];
    TabFixtureController *cd = [[[TabFixtureController alloc] init] autorelease];
    TabFixtureController *ce = [[[TabFixtureController alloc] init] autorelease];
    NSTabViewItem *a = item(@"A",ca), *b = item(@"B",cb), *c = item(@"C",cc), *d = item(@"D",cd);
    CHECK("empty unloaded container has no selection", selected(tabs,nil,-1) && !tabs.isViewLoaded && tabs.childViewControllers.count==0);
    [tabs addTabViewItem:a]; [tabs addTabViewItem:b]; [tabs addTabViewItem:c];
    CHECK("first append selects first tab", selected(tabs,a,0));
    CHECK("each appended tab owns its controller", related(tabs,ca) && related(tabs,cb) && related(tabs,cc));
    CHECK("child order established before any views load", ([tabs.childViewControllers isEqual:@[ca,cb,cc]]));
    CHECK("preparing tabs does not load unselected child views", ca.loads==0 && cb.loads==0 && cc.loads==0);
    tabs.selectedTabViewItemIndex = 1;
    CHECK("selection can be set before container load", selected(tabs,b,1) && !tabs.isViewLoaded);
    NSView *root = tabs.view;
    CHECK("only selected child is loaded and shown", visible(root,cb) && cb.loads==1 && ca.loads==0 && cc.loads==0);
    TabFixtureView *bPage = (TabFixtureView *)cb.view;
    NSUInteger bMoves = bPage.moves;
    NSArray *snapshot = tabs.tabViewItems;
    [tabs insertTabViewItem:d atIndex:0];
    CHECK("insert earlier preserves selected tab identity and index", selected(tabs,b,2) && visible(root,cb));
    CHECK("existing selected page stays attached during insert", bPage.moves==bMoves && cb.loads==1 && cd.loads==0);
    CHECK("child hierarchy follows inserted order", ([tabs.childViewControllers isEqual:@[cd,ca,cb,cc]]));
    CHECK("previous tab array snapshot unaffected", snapshot.count==3 && [snapshot objectAtIndex:1]==b);
    [tabs removeTabViewItem:d];
    CHECK("remove earlier preserves selected page", selected(tabs,b,1) && visible(root,cb) && bPage.moves==bMoves);
    CHECK("removed unselected controller detached without loading", cd.parentViewController==nil && cd.loads==0 && tabs.childViewControllers.count==3);
    tabs.tabViewItems = @[c,a,b];
    CHECK("reordering preserves selected page at its new ordinal", selected(tabs,b,2) && visible(root,cb) && bPage.moves==bMoves);
    CHECK("reordering updates actual child order", ([tabs.childViewControllers isEqual:@[cc,ca,cb]]));
    NSTabViewItem *renamed = item(@"B renamed",cb);
    tabs.tabViewItems = @[c,renamed,a];
    CHECK("replacement descriptor for same selected controller preserves content", selected(tabs,renamed,1) && visible(root,cb) && bPage.moves==bMoves);
    CHECK("replacement ordinals match child hierarchy", ([tabs.childViewControllers isEqual:@[cc,cb,ca]]));

    [tabs removeTabViewItem:renamed];
    CHECK("removing middle selection chooses next page", selected(tabs,a,1) && visible(root,ca) && ca.loads==1);
    CHECK("removed selected page detached and parent cleared", bPage.superview==nil && cb.parentViewController==nil);
    [tabs removeTabViewItem:a];
    CHECK("removing last-position selection chooses previous page", selected(tabs,c,0) && visible(root,cc) && cc.loads==1);
    CHECK("previously visible page is removed", !visible(root,ca) && ca.parentViewController==nil);
    [tabs removeTabViewItem:c];
    CHECK("removing final item clears selection and view", selected(tabs,nil,-1) && tabs.tabViewItems.count==0 &&
        root.subviews.count==0 && cc.view.superview==nil);
    CHECK("final removal clears tab-owned child hierarchy", tabs.childViewControllers.count==0 && cc.parentViewController==nil);
    [tabs addTabViewItem:d];
    CHECK("adding after empty restores visible page", selected(tabs,d,0) && visible(root,cd) && cd.loads==1 && related(tabs,cd));
    tabs.selectedTabViewItemIndex = -1; tabs.selectedTabViewItemIndex=99;
    CHECK("out-of-range selection cannot replace page", selected(tabs,d,0) && visible(root,cd));

    NSTabViewItem *bad = [[[NSTabViewItem alloc] initWithIdentifier:@"No controller"] autorelease];
    CHECK("reject nil insertion", raises(^{[tabs addTabViewItem:nil];},NSInvalidArgumentException));
    CHECK("reject missing child controller", raises(^{[tabs addTabViewItem:bad];},NSInvalidArgumentException));
    CHECK("reject insertion beyond either end", raises(^{[tabs insertTabViewItem:a atIndex:2];},NSRangeException) &&
          raises(^{[tabs insertTabViewItem:a atIndex:-1];},NSRangeException));
    CHECK("reject missing removal and nil", raises(^{[tabs removeTabViewItem:a];},NSInvalidArgumentException) &&
          raises(^{[tabs removeTabViewItem:nil];},NSInvalidArgumentException));
    CHECK("rejected changes leave item, index and child intact", tabs.tabViewItems.count==1 && selected(tabs,d,0) &&
          visible(root,cd) && related(tabs,cd));

    d.viewController = ce;
    tabs.tabViewItems = @[d];
    CHECK("replacing a descriptor controller removes previous child", cd.parentViewController==nil && cd.view.superview==nil);
    CHECK("new associated controller shown and parented", selected(tabs,d,0) && visible(root,ce) && related(tabs,ce) && ce.loads==1);
    tabs.tabViewItems = @[];
    CHECK("assigning empty array clears managed page and children", root.subviews.count==0 && selected(tabs,nil,-1) && ce.parentViewController==nil);
    [tabs addTabViewItem:b];
    CHECK("reusing a previously loaded page after clear", selected(tabs,b,0) && visible(root,cb) && cb.loads==1);
    [tabs release];
    CHECK("container release clears child parent relationship", cb.parentViewController==nil);
    puts("TAB CONTROLLER SELECTION OK"); return 0;
} }
