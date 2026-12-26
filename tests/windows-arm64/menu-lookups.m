/* Ordinary guest menu lookup regression; all data is synthetic and in memory.
 * No windows, event injection, action dispatch, host data, or target application.
 * MRC fixture: target objects are retained in the enclosing autorelease pool. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#define CHECK(c) do { if (!(c)) { fprintf(stderr,"FAIL %d: %s\n",__LINE__,#c); return 1; } printf("PASS %d: %s\n",__LINE__,#c); } while (0)
@interface LookupTarget : NSObject
@property int calls;
- (void)first:(id)sender;
- (void)second:(id)sender;
@end
@implementation LookupTarget
- (void)first:(id)sender { (void)sender; _calls++; }
- (void)second:(id)sender { (void)sender; _calls++; }
@end
int main(void) { @autoreleasepool {
    [NSApplication sharedApplication];
    NSMenu *m = [[[NSMenu alloc] initWithTitle:@"Synthetic menu"] autorelease];
    LookupTarget *t = [[LookupTarget new] autorelease], *u = [[LookupTarget new] autorelease], *missingTarget = [[LookupTarget new] autorelease];
    NSObject *shared = [[NSObject new] autorelease], *other = [[NSObject new] autorelease], *missing = [[NSObject new] autorelease];
    NSMenuItem *a = [m addItemWithTitle:@"First" action:@selector(first:) keyEquivalent:@""];
    NSMenuItem *b = [m addItemWithTitle:@"Second" action:@selector(second:) keyEquivalent:@""];
    NSMenuItem *c = [m addItemWithTitle:@"Third" action:@selector(first:) keyEquivalent:@""];
    NSMenuItem *d = [m addItemWithTitle:@"Fourth" action:@selector(first:) keyEquivalent:@""];
    a.target=t; b.target=t; c.target=u; d.target=t;
    a.representedObject=shared; b.representedObject=other; c.representedObject=shared; d.representedObject=shared;
    CHECK([m indexOfItemWithRepresentedObject:shared] == 0);
    CHECK([m indexOfItemWithRepresentedObject:other] == 1);
    CHECK([m indexOfItemWithRepresentedObject:missing] == -1);
    CHECK([m indexOfItemWithTarget:t andAction:NULL] == 0);
    CHECK([m indexOfItemWithTarget:t andAction:@selector(first:)] == 0);
    CHECK([m indexOfItemWithTarget:t andAction:@selector(second:)] == 1);
    CHECK([m indexOfItemWithTarget:u andAction:@selector(first:)] == 2);
    CHECK([m indexOfItemWithTarget:u andAction:@selector(second:)] == -1);
    CHECK([m indexOfItemWithTarget:missingTarget andAction:NULL] == -1);
    NSPopUpButton *p = [[[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO] autorelease];
    p.menu=m; [p selectItemAtIndex:1];
    CHECK([p indexOfItemWithRepresentedObject:shared] == 0);
    CHECK([p indexOfItemWithRepresentedObject:other] == 1);
    CHECK([p indexOfItemWithRepresentedObject:missing] == -1);
    CHECK([p indexOfItemWithTarget:t andAction:NULL] == 0);
    CHECK([p indexOfItemWithTarget:t andAction:@selector(second:)] == 1);
    CHECK([p indexOfItemWithTarget:u andAction:@selector(second:)] == -1);
    CHECK([p indexOfItemWithTarget:missingTarget andAction:NULL] == -1);
    CHECK(p.selectedItem == b && p.indexOfSelectedItem == 1 && t.calls == 0 && u.calls == 0);
    [m removeItem:a];
    CHECK([m indexOfItemWithRepresentedObject:shared] == 1 && [p indexOfItemWithRepresentedObject:shared] == 1);
    CHECK([m indexOfItemWithTarget:t andAction:NULL] == 0 && [p indexOfItemWithTarget:t andAction:@selector(first:)] == 2);
    p.menu=nil;
    CHECK([p indexOfItemWithRepresentedObject:shared] == -1 && [p indexOfItemWithTarget:t andAction:NULL] == -1);
    CHECK(t.calls == 0 && u.calls == 0 && missingTarget.calls == 0);
    puts("MENU LOOKUPS OK"); return 0;
} }
