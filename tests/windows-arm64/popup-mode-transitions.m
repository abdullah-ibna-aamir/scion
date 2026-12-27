/* Ordinary model-only regression for selectedTag and pullsDown's linked mark. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#define CHECK(n,e) do { if (!(e)) { fprintf(stderr,"FAIL: %s\n",n); return 1; } puts("PASS: " n); } while (0)

int main(void) { @autoreleasepool {
    NSPopUpButton *mode = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    CHECK("empty popup tag is minus one", mode.selectedItem == nil && mode.selectedTag == -1);
    [mode addItemsWithTitles:@[@"Other",@"Current"]];
    NSMenuItem *other = [mode itemAtIndex:0];
    NSMenuItem *current = [[mode itemAtIndex:1] retain];
    current.tag = 0;
    [mode selectItem:current];
    CHECK("selected zero tag distinct from no selection", mode.selectedItem == current &&
          mode.indexOfSelectedItem == 1 && mode.selectedTag == 0 && current.state == NSControlStateValueOn);

    current.tag = 722;
    other.state = NSControlStateValueMixed;
    mode.pullsDown = YES;
    CHECK("linked popup-to-pulldown clears old mark only", mode.pullsDown &&
          mode.selectedItem == current && mode.selectedTag == 722 && mode.numberOfItems == 2 &&
          current.state == NSControlStateValueOff && other.state == NSControlStateValueMixed);

    current.state = NSControlStateValueMixed;
    mode.pullsDown = YES;
    CHECK("assigning unchanged pulldown preserves manual state", mode.selectedItem == current &&
          current.state == NSControlStateValueMixed);

    mode.pullsDown = NO;
    mode.altersStateOfSelectedItem = NO;
    current.state = NSControlStateValueMixed;
    mode.pullsDown = YES;
    CHECK("unlinked popup-to-pulldown preserves manual state", mode.selectedItem == current &&
          current.state == NSControlStateValueMixed && other.state == NSControlStateValueMixed);

    [mode selectItem:nil];
    CHECK("empty pulldown tag is also minus one", mode.selectedItem == nil && mode.selectedTag == -1);
    [mode selectItem:current];
    [mode selectItemWithTitle:@"Missing"];
    CHECK("title-driven deselection tag is minus one", mode.selectedItem == nil && mode.selectedTag == -1);
    [mode selectItem:current];
    [mode.menu removeItem:current];
    CHECK("detached selection tag is minus one", mode.selectedItem == nil && mode.selectedTag == -1);
    mode.menu = nil;
    CHECK("nil menu tag is minus one", mode.selectedItem == nil && mode.selectedTag == -1);

    [current release]; [mode release];
    puts("POPUP MODE TRANSITIONS OK");
    return 0;
} }
