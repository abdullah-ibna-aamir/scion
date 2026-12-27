/* Model-only selection tests. No window, tracking, input, external app or file. */
#import <AppKit/AppKit.h>
#include <stdio.h>

#define CHECK(n,e) do { if (!(e)) { fprintf(stderr, "FAIL: %s\n", n); return 1; } puts("PASS: " n); } while (0)
static BOOL title(NSPopUpButton *button, NSString *expected) { return [button.title isEqualToString:expected]; }
static BOOL selected(NSPopUpButton *button, NSMenuItem *item, NSInteger index) {
    return button.selectedItem == item && button.indexOfSelectedItem == index;
}

int main(void) { @autoreleasepool {
    NSPopUpButton *b = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0,0,120,24) pullsDown:NO];
    CHECK("empty initial choice", b.numberOfItems == 0 && selected(b,nil,-1) && title(b,@""));
    CHECK("defaults", b.autoenablesItems && b.altersStateOfSelectedItem);
    [b insertItemWithTitle:@"Beta" atIndex:0];
    NSMenuItem *beta = [[b itemAtIndex:0] retain];
    CHECK("insert into empty selects first", selected(b,beta,0) && beta.state == NSControlStateValueOn && title(b,@"Beta"));
    [b addItemsWithTitles:@[@"Gamma",@"Delta"]];
    NSMenuItem *gamma = [[b itemWithTitle:@"Gamma"] retain];
    NSMenuItem *delta = [[b itemWithTitle:@"Delta"] retain];
    gamma.tag = 722;
    CHECK("append preserves identity", selected(b,beta,0) && b.numberOfItems == 3);
    CHECK("tag selection", [b selectItemWithTag:722] && selected(b,gamma,1) && b.selectedTag == 722);
    CHECK("selected and prior checkmarks", gamma.state == NSControlStateValueOn && beta.state == NSControlStateValueOff);
    [b insertItemWithTitle:@"Alpha" atIndex:0];
    CHECK("insert before selection preserves identity", selected(b,gamma,2) && title(b,@"Gamma"));
    [b removeItemWithTitle:@"Alpha"];
    CHECK("remove before selection preserves identity", selected(b,gamma,1) && gamma.state == NSControlStateValueOn);
    [b addItemWithTitle:@"Beta"];
    CHECK("append existing title replaces rather than duplicates", b.numberOfItems == 3 &&
          ([b.itemTitles isEqual:@[@"Gamma",@"Delta",@"Beta"]]) && [b itemWithTitle:@"Beta"] != beta);
    CHECK("replacing unrelated item preserves selection", selected(b,gamma,0));
    [b insertItemWithTitle:@"Delta" atIndex:0];
    CHECK("insert duplicate at requested position", b.numberOfItems == 3 &&
          [[b itemAtIndex:0].title isEqualToString:@"Delta"] && [b itemAtIndex:0] != delta);
    CHECK("insertion retains selection at new index", selected(b,gamma,1));
    CHECK("missing tag preserves selection", ![b selectItemWithTag:9999] && selected(b,gamma,1));
    [b setTitle:@"Beta"];
    CHECK("title selects existing item without adding", b.numberOfItems == 3 && selected(b,[b itemWithTitle:@"Beta"],2) && title(b,@"Beta"));
    [b setTitle:@"New choice"];
    NSMenuItem *newItem = [b itemWithTitle:@"New choice"];
    CHECK("title creates and selects absent item", b.numberOfItems == 4 && selected(b,newItem,3) && title(b,@"New choice"));
    newItem.title = @"Renamed";
    [b synchronizeTitleAndSelectedItem];
    CHECK("synchronization updates renamed item", selected(b,newItem,3) && title(b,@"Renamed"));
    [b.menu insertItemWithTitle:@"Direct" action:NULL keyEquivalent:@"" atIndex:1];
    CHECK("direct menu insertion follows selected identity", selected(b,newItem,4));
    [b.menu removeItem:newItem];
    CHECK("removed selected item is not replaced by stale index", selected(b,nil,-1) && b.titleOfSelectedItem == nil);
    [b synchronizeTitleAndSelectedItem];
    CHECK("synchronization chooses first when selection absent", selected(b,[b itemAtIndex:0],0) && title(b,@"Delta"));
    [b selectItemWithTitle:@"does not exist"];
    CHECK("unknown title deselects", selected(b,nil,-1) && title(b,@""));
    [b setTitle:@""];
    CHECK("empty title can create actual empty entry", b.selectedItem && [b.selectedItem.title length] == 0);
    [b selectItemWithTitle:@""];
    CHECK("select with empty string deselects", selected(b,nil,-1));
    [b selectItemAtIndex:1];
    NSMenuItem *before = b.selectedItem;
    [b selectItemAtIndex:-1];
    CHECK("minus one deselects and clears its mark", selected(b,nil,-1) && before.state == NSControlStateValueOff);
    [b selectItemAtIndex:0];
    [b removeItemAtIndex:0];
    CHECK("deleting a selected item synchronizes to first", selected(b,[b itemAtIndex:0],0) && title(b,@"Direct"));
    [b removeAllItems];
    CHECK("remove all resets visible and query state", b.numberOfItems == 0 && selected(b,nil,-1) && title(b,@""));

    NSMenu *replacement = [[NSMenu alloc] initWithTitle:@"Replacement"];
    [replacement addItemWithTitle:@"One" action:NULL keyEquivalent:@""];
    [replacement addItemWithTitle:@"Two" action:NULL keyEquivalent:@""];
    b.menu = replacement;
    NSMenuItem *one = [b itemAtIndex:0], *two = [b itemAtIndex:1];
    CHECK("replace menu selects new first item", selected(b,one,0) && one.state == NSControlStateValueOn && title(b,@"One"));
    b.autoenablesItems = NO;
    CHECK("button disables automatic validation on actual menu", !b.autoenablesItems && !replacement.autoenablesItems);
    replacement.autoenablesItems = YES;
    CHECK("button reflects menu's validation policy", b.autoenablesItems);
    b.altersStateOfSelectedItem = NO;
    CHECK("unlink clears previously managed mark", one.state == NSControlStateValueOff);
    one.state = NSControlStateValueMixed;
    two.state = NSControlStateValueOff;
    [b selectItem:two];
    CHECK("unlinked selection leaves existing states unchanged", selected(b,two,1) &&
          one.state == NSControlStateValueMixed && two.state == NSControlStateValueOff);
    b.altersStateOfSelectedItem = YES;
    CHECK("relink marks current selection", selected(b,two,1) && two.state == NSControlStateValueOn);
    [b selectItem:nil];
    CHECK("nil deselects without clearing unrelated state", selected(b,nil,-1) &&
          one.state == NSControlStateValueMixed && two.state == NSControlStateValueOff);
    b.menu = nil;
    CHECK("nil menu has no items or lookups", b.numberOfItems == 0 && b.itemArray.count == 0 &&
          [b indexOfItemWithTitle:@"One"] == -1 && ![b selectItemWithTag:1] && selected(b,nil,-1));
    [b addItemWithTitle:@"Restored"];
    CHECK("adding after nil menu recreates choice", b.menu && b.numberOfItems == 1 && title(b,@"Restored"));
    [b setTitle:[NSString stringWithFormat:@"Dynamic %d",123]];
    [b addItemWithTitle:b.selectedItem.title];
    CHECK("duplicate title may alias the item removed", b.numberOfItems == 2 &&
          [b itemWithTitle:@"Dynamic 123"] && title(b,@"Restored"));

    NSPopUpButton *pull = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
    pull.title = @"Commands";
    [pull addItemsWithTitles:@[@"Cut",@"Copy"]];
    NSMenuItem *cut=[pull itemAtIndex:0], *copy=[pull itemAtIndex:1];
    cut.state=NSControlStateValueMixed; copy.state=NSControlStateValueOff;
    [pull selectItem:copy]; pull.altersStateOfSelectedItem=NO;
    CHECK("pull-down programmatic selection does not impose marks", selected(pull,copy,1) &&
          cut.state == NSControlStateValueMixed && copy.state == NSControlStateValueOff);
    CHECK("pull-down retains explicit command caption", title(pull,@"Commands"));
    [pull release]; [beta release]; [gamma release]; [delta release]; [b release]; [replacement release];
    puts("POPUP SELECTION STATE OK"); return 0;
} }
