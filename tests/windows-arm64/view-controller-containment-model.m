#include "../../src/appkit/alert_controller_model.h"
#include <stdio.h>
#define CHECK(...) do{if(!(__VA_ARGS__)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#__VA_ARGS__);return 1;}}while(0)
static int host(void){
 unsigned cases=0;
 for(size_t n=0;n<=20;n++)for(size_t old=0;old<=n;old++)for(size_t requested=0;requested<=n;requested++){
    size_t remaining[22],actual[22],k=0;
    for(size_t i=0;i<n;i++)if(i!=old)remaining[k++]=i;
    size_t slot=mw_controller_insertion_slot(requested,k),cursor=0;
    for(size_t i=0;i<=k;i++)actual[i]=(i==slot)?old:remaining[cursor++];
    size_t expected=0;while(expected<k&&expected<requested)expected++;
    CHECK(slot==expected&&actual[slot]==old);
    cursor=0;for(size_t i=0;i<=k;i++)if(i!=slot)CHECK(actual[i]==remaining[cursor++]);
    cases++;
 }
 printf("PASS %u insertion/reparent ordering cases\n",cases);return 0;
}
#ifdef __OBJC__
#import <AppKit/AppKit.h>
@interface ParentController : NSViewController
@property NSUInteger changes;
@property(assign) NSViewController *changedChild;
@property NSSize changedSize;
@end
@implementation ParentController
- (void)preferredContentSizeDidChangeForViewController:(NSViewController *)child {
    _changes++;_changedChild=child;_changedSize=child.preferredContentSize;
}
@end
static int guest(void){
 ParentController *p=[ParentController new],*q=[ParentController new];
 NSViewController *a=[NSViewController new],*b=[NSViewController new],*c=[NSViewController new];
 [p addChildViewController:a];[p addChildViewController:b];[p insertChildViewController:c atIndex:1];
 CHECK([p.childViewControllers isEqual:@[a,c,b]]&&a.parentViewController==p&&b.parentViewController==p&&c.parentViewController==p);
 NSArray *snapshot=p.childViewControllers;
 [p addChildViewController:a];CHECK([p.childViewControllers isEqual:@[c,b,a]]&&[snapshot isEqual:@[a,c,b]]);
 b.preferredContentSize=NSMakeSize(123,45);
 CHECK(p.changes==1&&p.changedChild==b&&NSEqualSizes(p.changedSize,NSMakeSize(123,45)));
 b.preferredContentSize=NSMakeSize(123,45);CHECK(p.changes==1);
 [q addChildViewController:b];CHECK(b.parentViewController==q&&[p.childViewControllers isEqual:@[c,a]]&&[q.childViewControllers isEqual:@[b]]);
 b.preferredContentSize=NSMakeSize(100,60);CHECK(p.changes==1&&q.changes==1&&q.changedChild==b);
 [b addChildViewController:a];CHECK([p.childViewControllers isEqual:@[c]]&&a.parentViewController==b);
 BOOL raised=NO;@try{[a addChildViewController:q];}@catch(NSException *e){raised=[e.name isEqual:NSInvalidArgumentException];}
 CHECK(raised&&q.parentViewController==nil&&[q.childViewControllers isEqual:@[b]]&&[b.childViewControllers isEqual:@[a]]);
 raised=NO;@try{p.childViewControllers=@[c,c];}@catch(NSException *e){raised=[e.name isEqual:NSInvalidArgumentException];}
 CHECK(raised&&[p.childViewControllers isEqual:@[c]]);
 raised=NO;@try{[p insertChildViewController:a atIndex:4];}@catch(NSException *e){raised=[e.name isEqual:NSRangeException];}
 CHECK(raised&&a.parentViewController==b);
 p.childViewControllers=@[a,c];CHECK([p.childViewControllers isEqual:@[a,c]]&&a.parentViewController==p&&b.childViewControllers.count==0);
 [a removeFromParentViewController];CHECK(a.parentViewController==nil&&[p.childViewControllers isEqual:@[c]]);
 NSViewController *borrowed=[NSViewController new];[p addChildViewController:borrowed];[borrowed release];
 [q addChildViewController:borrowed];CHECK(borrowed.parentViewController==q&&q.childViewControllers.lastObject==borrowed);
 [p release];CHECK(c.parentViewController==nil);
 [q release];CHECK(b.parentViewController==nil);
 [a release];[b release];[c release];return 0;
}
#endif
int main(void){if(host())return 1;
#ifdef __OBJC__
 @autoreleasepool{if(guest())return 1;puts("VIEW CONTROLLER CONTAINMENT MODEL OK");}
#endif
 return 0;}
