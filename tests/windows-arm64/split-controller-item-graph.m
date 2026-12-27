#include "../../src/appkit/split_controller_model.h"
#include <stdio.h>
#define CHECK(...) do{if(!(__VA_ARGS__)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#__VA_ARGS__);return 1;}}while(0)
static int host(void) {
    unsigned cases=0;
    for(size_t n=0;n<=8;n++)for(unsigned collapsed=0;collapsed<(1u<<n);collapsed++)for(unsigned loaded=0;loaded<(1u<<n);loaded++){
        size_t shown[8],count=0,expected=0;
        for(size_t i=0;i<n;i++){
            int hide=(collapsed>>i)&1,hasView=(loaded>>i)&1;
            MWPaneVisibility got=mw_split_item_visibility(hide,hasView);
            if(got==MWPaneShow)shown[count++]=i;
            if(hide)CHECK(got==(hasView?MWPaneHideLoaded:MWPaneSkipUnloaded));
            else CHECK(got==MWPaneShow);
        }
        for(size_t i=0;i<n;i++)if(!(collapsed&(1u<<i)))CHECK(shown[expected++]==i);
        CHECK(count==expected);cases++;
    }
    unsigned reorder=0;
    for(size_t n=1;n<=20;n++)for(size_t old=0;old<n;old++)for(size_t index=0;index<=n;index++){
        size_t ordered[20],rest[20],k=0,cur=0;
        for(size_t j=0;j<n;j++)if(j!=old)rest[k++]=j;
        size_t slot=mw_split_item_insert_slot(index,k);
        for(size_t j=0;j<n;j++)ordered[j]=j==slot?old:rest[cur++];
        CHECK(ordered[slot]==old&&slot==(index<n?index:n-1));
        cur=0;for(size_t j=0;j<n;j++)if(j!=slot)CHECK(ordered[j]==rest[cur++]);
        reorder++;
    }
    printf("PASS %u split-pane visibility projections and %u item reorder cases\n",cases,reorder);
    return 0;
}
#ifdef __OBJC__
#import <AppKit/AppKit.h>
@interface Pane : NSViewController
@property NSUInteger loadCount;
@end
@implementation Pane
- (void)loadView {
    self.loadCount++;
    NSView *v=[[NSView alloc]initWithFrame:NSMakeRect(0,0,120,75)];self.view=v;[v release];
}
@end
static int guest(void) {
    NSSplitViewController *s=[NSSplitViewController new],*other=[NSSplitViewController new];
    Pane *a=[Pane new],*b=[Pane new],*c=[Pane new];
    NSSplitViewItem *left=[NSSplitViewItem sidebarWithViewController:a],*right=[NSSplitViewItem contentListWithViewController:b];
    CHECK(left.behavior==NSSplitViewItemBehaviorSidebar&&right.behavior==NSSplitViewItemBehaviorContentList);
    CHECK(left.holdingPriority==NSLayoutPriorityDefaultLow&&right.minimumThickness==NSSplitViewItemUnspecifiedDimension);
    left.collapsed=YES;[s addSplitViewItem:left];[s addSplitViewItem:right];[s insertChildViewController:c atIndex:1];
    NSSplitViewItem *middle=[s splitViewItemForViewController:c];
    CHECK(middle&&middle.behavior==NSSplitViewItemBehaviorDefault);
    CHECK([s.splitViewItems isEqual:@[left,middle,right]]&&[s.childViewControllers isEqual:@[a,c,b]]);
    CHECK(!s.isViewLoaded&&a.loadCount==0&&b.loadCount==0&&c.loadCount==0);
    NSSplitView *split=s.splitView;CHECK(s.view==split&&s.isViewLoaded);
    CHECK(a.loadCount==0&&b.loadCount==1&&c.loadCount==1&&[split.subviews isEqual:@[c.view,b.view]]);
    split.vertical=YES;split.frame=NSMakeRect(0,0,360,90);
    left.collapsed=NO;CHECK(a.loadCount==1&&!a.view.isHidden&&[split.subviews isEqual:@[a.view,c.view,b.view]]);
    CHECK(NSMaxX(b.view.frame)==NSMaxX(split.bounds));
    left.collapsed=YES;CHECK(a.view.isHidden&&a.view.superview==nil&&[split.subviews isEqual:@[c.view,b.view]]);
    CHECK([s.childViewControllers isEqual:@[a,c,b]]&&a.parentViewController==s);
    left.collapsed=NO;CHECK(a.loadCount==1&&!a.view.isHidden&&a.view.superview==split);
    NSArray *snapshot=s.splitViewItems;
    s.splitViewItems=@[right,middle,left];
    CHECK([snapshot isEqual:@[left,middle,right]]&&[s.childViewControllers isEqual:@[b,c,a]]);
    CHECK([split.subviews isEqual:@[b.view,c.view,a.view]]);
    [s addChildViewController:b];CHECK([s.splitViewItems isEqual:@[middle,left,right]]&&[split.subviews isEqual:@[c.view,a.view,b.view]]);
    BOOL raised=NO;@try{s.splitViewItems=@[left,left];}@catch(NSException *e){raised=[e.name isEqual:NSInvalidArgumentException];}
    CHECK(raised&&[s.splitViewItems isEqual:@[middle,left,right]]);
    raised=NO;@try{right.viewController=a;}@catch(NSException *e){raised=[e.name isEqual:NSInvalidArgumentException];}
    CHECK(raised&&right.viewController==b);
    [c removeFromParentViewController];CHECK(c.parentViewController==nil&&c.view.superview==nil&&[s.splitViewItems isEqual:@[left,right]]);
    left.collapsed=YES;[other addChildViewController:a];
    CHECK(a.parentViewController==other&&!a.view.isHidden&&[s.splitViewItems isEqual:@[right]]&&other.splitViewItems.count==1);
    [s removeSplitViewItem:right];CHECK(b.parentViewController==nil&&split.subviews.count==0);
    right.viewController=c;CHECK(right.viewController==c);
    [other release];CHECK(a.parentViewController==nil);
    [s release];[a release];[b release];[c release];return 0;
}
#endif
int main(void){
    if(host())return 1;
#ifdef __OBJC__
    @autoreleasepool {if(guest())return 1;puts("SPLIT CONTROLLER ITEM GRAPH OK");}
#endif
    return 0;
}
