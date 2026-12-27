/* Detached ordinary grouped toolbar item membership and most-recent selection. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#define CHECK(name,...) do { if(!(__VA_ARGS__)){fprintf(stderr,"FAIL: %s\n",name);return 1;} puts("PASS: " name); } while(0)
static NSToolbarItem *item(NSString *identifier) {
    NSToolbarItem *i=[[[NSToolbarItem alloc]initWithItemIdentifier:identifier]autorelease];
    i.label=identifier;return i;
}
int main(void) {
    @autoreleasepool {
        NSToolbarItemGroup *g=[[NSToolbarItemGroup alloc]initWithItemIdentifier:@"view-options"];
        CHECK("empty default and no selected index",g.subitems.count==0&&g.selectedIndex==-1&&[g.itemIdentifier isEqual:@"view-options"]);
        NSToolbarItem *a=item(@"Left"),*b=item(@"Middle"),*c=item(@"Right"),*d=item(@"Other");
        NSMutableArray *supplied=[NSMutableArray arrayWithArray:@[a,b,c]];
        g.subitems=supplied;[supplied removeAllObjects];
        CHECK("group owns ordered subitem snapshot",[g.subitems isEqual:@[a,b,c]]);
        g.selectionMode=NSToolbarItemGroupSelectionModeSelectOne;
        [g setSelected:YES atIndex:0];
        CHECK("select-one sets exactly a single member",g.selectedIndex==0&&[g isSelectedAtIndex:0]&&![g isSelectedAtIndex:1]);
        g.selectedIndex=2;
        CHECK("select-one switches highlighted member",g.selectedIndex==2&&[g isSelectedAtIndex:2]&&![g isSelectedAtIndex:0]);
        [g setSelected:NO atIndex:2];
        CHECK("explicit deselection clears single membership",g.selectedIndex==-1&&![g isSelectedAtIndex:2]);
        g.selectionMode=NSToolbarItemGroupSelectionModeSelectAny;
        [g setSelected:YES atIndex:2];[g setSelected:YES atIndex:0];
        CHECK("select-any stores independent membership and recency",g.selectedIndex==0&&[g isSelectedAtIndex:2]&&[g isSelectedAtIndex:0]&&![g isSelectedAtIndex:1]);
        g.selectedIndex=1;
        CHECK("selectedIndex updates latest without clearing other members",g.selectedIndex==1&&[g isSelectedAtIndex:0]&&[g isSelectedAtIndex:1]&&[g isSelectedAtIndex:2]);
        [g setSelected:NO atIndex:1];
        CHECK("deselect latest falls back to surviving recent member",g.selectedIndex==0&&[g isSelectedAtIndex:0]&&[g isSelectedAtIndex:2]&&![g isSelectedAtIndex:1]);
        NSArray *before=[[g.subitems retain]autorelease];
        g.subitems=@[c,d,a];
        CHECK("replacement remaps membership by identity",g.selectedIndex==2&&[g isSelectedAtIndex:0]&&[g isSelectedAtIndex:2]&&![g isSelectedAtIndex:1]);
        CHECK("previous array is an immutable snapshot",[before isEqual:@[a,b,c]]);
        g.subitems=@[c,d];
        CHECK("removing latest selected object leaves surviving selection",g.selectedIndex==0&&[g isSelectedAtIndex:0]&&![g isSelectedAtIndex:1]);
        [g setSelected:YES atIndex:1];
        g.selectionMode=NSToolbarItemGroupSelectionModeSelectOne;
        CHECK("select-any to select-one retains newest membership",g.selectedIndex==1&&[g isSelectedAtIndex:1]&&![g isSelectedAtIndex:0]);
        g.controlRepresentation=NSToolbarItemGroupControlRepresentationCollapsed;
        CHECK("representation choice does not change membership",g.controlRepresentation==NSToolbarItemGroupControlRepresentationCollapsed&&[g isSelectedAtIndex:1]);
        g.selectionMode=NSToolbarItemGroupSelectionModeMomentary;
        CHECK("momentary keeps last index without persistent membership",g.selectedIndex==1&&![g isSelectedAtIndex:1]);
        [g setSelected:YES atIndex:0];
        CHECK("momentary programmatic model records newest index only",g.selectedIndex==0&&![g isSelectedAtIndex:0]&&![g isSelectedAtIndex:1]);
        g.subitems=@[d,c];
        CHECK("momentary latest item follows reordering",g.selectedIndex==1&&![g isSelectedAtIndex:1]);
        g.selectionMode=NSToolbarItemGroupSelectionModeSelectAny;
        CHECK("leaving momentary doesn't invent selection",g.selectedIndex==-1&&![g isSelectedAtIndex:1]);
        g.subitems=@[a,b,a];
        [g setSelected:YES atIndex:2];
        g.subitems=@[a,a,b];
        CHECK("repeated object occurrences retain slot identity",g.selectedIndex==1&&[g isSelectedAtIndex:1]&&![g isSelectedAtIndex:0]);
        g.selectedIndex=-1;
        CHECK("setting no index clears all members",g.selectedIndex==-1&&![g isSelectedAtIndex:1]);
        [g setSelected:YES atIndex:10];
        CHECK("out-of-range model updates do not create stale membership",g.selectedIndex==-1&&![g isSelectedAtIndex:10]&&![g isSelectedAtIndex:-1]);
        g.subitems=@[];
        CHECK("empty replacement clears selection",g.subitems.count==0&&g.selectedIndex==-1);
        [g release];
        puts("TOOLBAR GROUP SELECTION OK");
    }
    return 0;
}
