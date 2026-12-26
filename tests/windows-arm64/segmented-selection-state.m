/* Public programmatic segmented-control state only; no windows, synthetic
 * events, action dispatch, system settings, target software or user data. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#define CHECK(...) do { if (!(__VA_ARGS__)) { fprintf(stderr,"SEGMENTED STATE FAIL line %d: %s\n",__LINE__,#__VA_ARGS__); return 1; } } while (0)
static BOOL raisesRange(void (^operation)(void)) {
    @try { operation(); return NO; }
    @catch (NSException *e) { return [e.name isEqualToString:NSRangeException]; }
}
@interface SegmentStateTarget : NSObject
@property NSInteger calls;
- (void)activated:(id)sender;
@end
@implementation SegmentStateTarget
- (void)activated:(id)sender { (void)sender; _calls++; }
@end
int main(void) { @autoreleasepool {
    [NSApplication sharedApplication];
    NSSegmentedControl *c=[[[NSSegmentedControl alloc] initWithFrame:NSZeroRect] autorelease];
    SegmentStateTarget *target=[[SegmentStateTarget new] autorelease]; c.target=target; c.action=@selector(activated:);
    c.segmentCount=4; c.trackingMode=NSSegmentSwitchTrackingSelectOne;
    CHECK(c.selectedSegment==-1 && c.indexOfSelectedItem==-1);
    [c setLabel:@"preserved" forSegment:1]; [c setTag:21 forSegment:1]; [c setWidth:33 forSegment:1]; [c setEnabled:NO forSegment:1];
    [c setLabel:@"discarded" forSegment:3]; [c setTag:39 forSegment:3]; [c setWidth:51 forSegment:3]; [c setEnabled:NO forSegment:3];
    c.selectedSegment=0;
    CHECK(c.selectedSegment==0 && [c isSelectedForSegment:0] && ![c isSelectedForSegment:1]);
    [c setSelected:YES forSegment:2];
    CHECK(c.selectedSegment==2 && ![c isSelectedForSegment:0] && [c isSelectedForSegment:2]);
    CHECK(raisesRange(^{c.selectedSegment=4;}));
    CHECK(raisesRange(^{c.selectedSegment=-2;}));
    CHECK(raisesRange(^{[c setSelected:YES forSegment:-1];}));
    CHECK(raisesRange(^{[c setSelected:NO forSegment:4];}));
    CHECK(raisesRange(^{(void)[c isSelectedForSegment:-1];}));
    CHECK(raisesRange(^{(void)[c isSelectedForSegment:4];}));
    CHECK(raisesRange(^{c.segmentCount=-1;}));
    CHECK(raisesRange(^{c.segmentCount=2050;}));
    CHECK(c.segmentCount==4 && c.selectedSegment==2 && [c isSelectedForSegment:2]);
    [c setSelected:NO forSegment:2]; CHECK(c.selectedSegment==-1);
    puts("SEGMENTED SINGLE RANGE OK: exclusive selection, invalid ranges do not mutate state");

    c.trackingMode=NSSegmentSwitchTrackingSelectAny;
    c.selectedSegment=0; [c setSelected:YES forSegment:1]; [c setSelected:YES forSegment:3]; [c setSelected:YES forSegment:2];
    CHECK(c.selectedSegment==2 && [c isSelectedForSegment:0] && [c isSelectedForSegment:1] && [c isSelectedForSegment:2] && [c isSelectedForSegment:3]);
    [c setSelected:YES forSegment:1]; // selecting again refreshes recency, not membership count
    CHECK(c.selectedSegment==1 && [c isSelectedForSegment:1]);
    [c setSelected:NO forSegment:1];
    CHECK(c.selectedSegment==2 && [c isSelectedForSegment:0] && [c isSelectedForSegment:3] && ![c isSelectedForSegment:1]);
    [c setSelected:YES forSegment:1]; [c setSelected:YES forSegment:3];
    CHECK(c.selectedSegment==3);
    c.segmentCount=2;
    CHECK(c.selectedSegment==1 && c.indexOfSelectedItem==1 && [c isSelectedForSegment:0] && [c isSelectedForSegment:1]);
    CHECK([[c labelForSegment:1] isEqualToString:@"preserved"] && [c tagForSegment:1]==21 && [c widthForSegment:1]==33 && ![c isEnabledForSegment:1]);
    c.segmentCount=4;
    CHECK(![c isSelectedForSegment:2] && ![c isSelectedForSegment:3] && [c isSelectedForSegment:0] && [c isSelectedForSegment:1]);
    CHECK([[c labelForSegment:3] isEqualToString:@""] && [c tagForSegment:3]==0 && [c widthForSegment:3]==0 && [c isEnabledForSegment:3]);
    [c setSelected:NO forSegment:1]; CHECK(c.selectedSegment==0 && [c isSelectedForSegment:0]);
    c.segmentCount=0; CHECK(c.selectedSegment==-1 && c.indexOfSelectedItem==-1);
    c.segmentCount=2; CHECK(![c isSelectedForSegment:0] && ![c isSelectedForSegment:1]);
    c.selectedSegment=0; c.selectedSegment=1; c.selectedSegment=-1;
    CHECK(c.selectedSegment==-1 && ![c isSelectedForSegment:0] && ![c isSelectedForSegment:1]);
    puts("SEGMENTED ANY RESIZE OK: most-recent surviving selection, shrink/regrow, no stale segments");

    c.trackingMode=NSSegmentSwitchTrackingMomentary;
    [c setSelected:YES forSegment:0]; [c setSelected:NO forSegment:0]; [c setSelected:YES forSegment:1];
    CHECK(c.selectedSegment==-1 && ![c isSelectedForSegment:0] && ![c isSelectedForSegment:1]);
    CHECK(raisesRange(^{[c setSelected:YES forSegment:2];}));
    CHECK(target.calls==0); // state methods must not invoke the action
    puts("SEGMENTED MOMENTARY STATE OK: public programmatic setSelected no-op and no action calls");
    puts("SEGMENTED_SELECTION_STATE_OK");
} return 0; }
