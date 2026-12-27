/* Public ordinary menu copies, no application, tracking, input or actions. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#define CHECK(name,expr) do { if (!(expr)) { fprintf(stderr,"FAIL: %s\n",name); return 1; } puts("PASS: " name); } while(0)
@interface CopyMenuTarget:NSObject<NSMenuDelegate>
- (void)unusedAction:(id)sender;
@end
@implementation CopyMenuTarget
- (void)unusedAction:(id)sender { (void)sender; }
@end
int main(void) { @autoreleasepool {
    NSMenu *root=[[NSMenu alloc] initWithTitle:@"Main"];
    NSMenu *sub=[[NSMenu alloc] initWithTitle:@"Sub"];
    NSMenu *deep=[[NSMenu alloc] initWithTitle:@"Deep"];
    CopyMenuTarget *target=[[CopyMenuTarget alloc] init];
    NSMutableString *represented=[NSMutableString stringWithString:@"shared model"];
    NSAppearance *dark=[NSAppearance appearanceNamed:NSAppearanceNameDarkAqua], *light=[NSAppearance appearanceNamed:NSAppearanceNameAqua];
    NSFont *font=[NSFont systemFontOfSize:13];
    NSImage *image=[[[NSImage alloc] initWithSize:NSMakeSize(12,12)] autorelease];
    NSImage *on=[[[NSImage alloc] initWithSize:NSMakeSize(10,10)] autorelease];
    NSImage *off=[[[NSImage alloc] initWithSize:NSMakeSize(14,14)] autorelease];
    CHECK("fixture uses ordinary logical menu metadata",dark&&light&&font&&image&&on&&off);
    root.autoenablesItems=NO; root.showsStateColumn=NO; root.minimumWidth=173.5;
    root.delegate=target; root.font=font; root.appearance=dark;
    sub.minimumWidth=109; sub.autoenablesItems=NO; deep.appearance=light;
    NSMenuItem *parent=[[NSMenuItem alloc] initWithTitle:@"Parent" action:NULL keyEquivalent:@""];
    parent.hidden=YES; parent.submenu=sub; [root addItem:parent];
    NSMenuItem *middle=[[NSMenuItem alloc] initWithTitle:@"Middle" action:NULL keyEquivalent:@""];
    middle.submenu=deep; [sub addItem:middle];
    NSAttributedString *attributeTitle=[[[NSAttributedString alloc] initWithString:@"Styled title" attributes:@{NSForegroundColorAttributeName:[NSColor redColor]}] autorelease];
    NSMenuItem *leaf=[[NSMenuItem alloc] initWithTitle:@"Leaf" action:@selector(unusedAction:) keyEquivalent:@"k"];
    leaf.attributedTitle=attributeTitle; leaf.title=@"Plain title";
    leaf.toolTip=@"More detail"; leaf.target=target; leaf.tag=77; leaf.indentationLevel=2;
    leaf.state=NSControlStateValueMixed; leaf.enabled=NO; leaf.alternate=YES;
    leaf.keyEquivalentModifierMask=NSEventModifierFlagCommand|NSEventModifierFlagOption;
    leaf.allowsKeyEquivalentWhenHidden=YES; leaf.representedObject=represented;
    leaf.image=image; leaf.onStateImage=on; leaf.offStateImage=off; [deep addItem:leaf];
    [deep addItem:[NSMenuItem separatorItem]];
    CHECK("original menu hierarchy remains attached",parent.menu==root&&sub.supermenu==root&&middle.parentItem==parent&&
          deep.supermenu==sub&&leaf.parentItem==middle&&leaf.menu==deep);
    NSMenu *copied=[root copy];
    CHECK("root copy is independent and preserves supported menu properties",
          copied!=root&&copied.supermenu==nil&&[copied.title isEqualToString:root.title]&&
          copied.minimumWidth==173.5&&!copied.autoenablesItems&&!copied.showsStateColumn&&
          copied.delegate==target&&copied.font==font&&copied.appearance==dark);
    NSMenuItem *cp=[copied itemAtIndex:0]; NSMenu *cs=cp.submenu;
    NSMenuItem *cm=[cs itemAtIndex:0]; NSMenu *cd=cm.submenu;
    NSMenuItem *cl=[cd itemAtIndex:0], *separator=[cd itemAtIndex:1];
    CHECK("every copied hierarchy level has distinct menu and item identity",
          cp!=parent&&cs!=sub&&cm!=middle&&cd!=deep&&cl!=leaf&&separator!=[deep itemAtIndex:1]&&
          copied.numberOfItems==1&&cs.numberOfItems==1&&cd.numberOfItems==2);
    CHECK("copied ownership and parent chain refer only to copied tree",
          cp.menu==copied&&cp.parentItem==nil&&cs.supermenu==copied&&cm.menu==cs&&cm.parentItem==cp&&
          cd.supermenu==cs&&cl.parentItem==cm&&cl.menu==cd);
    CHECK("explicit and inherited appearances preserved in copied tree",
          copied.effectiveAppearance==dark&&cs.appearance==nil&&cs.effectiveAppearance==dark&&
          cd.appearance==light&&cd.effectiveAppearance==light&&cs.minimumWidth==109&&!cs.autoenablesItems);
    CHECK("copy preserves hidden ancestor without setting every descendant hidden",
          cp.hidden&&cl.hiddenOrHasHiddenAncestor&&!cl.hidden);
    CHECK("supported ordinary leaf title, attributed title, tooltip and indentation retained",
          [cl.title isEqualToString:@"Plain title"]&&[cl.attributedTitle isEqualToAttributedString:attributeTitle]&&
          [cl.toolTip isEqualToString:@"More detail"]&&cl.indentationLevel==2);
    CHECK("copy preserves tag/action/target and represented object identity",
          cl.target==target&&cl.action==@selector(unusedAction:)&&cl.tag==77&&cl.representedObject==represented);
    CHECK("copy preserves selection/checkmark state, enabled/alternate and keys",
          cl.state==NSControlStateValueMixed&&!cl.enabled&&cl.alternate&&cl.allowsKeyEquivalentWhenHidden&&
          [cl.keyEquivalent isEqualToString:@"k"]&&cl.keyEquivalentModifierMask==(NSEventModifierFlagCommand|NSEventModifierFlagOption));
    CHECK("image metadata and separator semantics survive copying",
          cl.image==image&&cl.onStateImage==on&&cl.offStateImage==off&&separator.isSeparatorItem&&!separator.enabled);
    NSMenuItem *detached=[middle copy];
    NSMenuItem *detachedLeaf=[detached.submenu itemAtIndex:0];
    CHECK("direct item copy detaches from source menu and independently copies submenu",
          detached!=middle&&detached.menu==nil&&detached.parentItem==nil&&detached.submenu!=deep&&
          detached.submenu.supermenu==nil&&detachedLeaf.parentItem==detached&&detachedLeaf.menu==detached.submenu);
    parent.hidden=NO; leaf.title=@"Edited source"; leaf.tag=-4; sub.appearance=light;
    [deep removeItemAtIndex:1];
    CHECK("mutating original hierarchy does not change independent duplicate",
          cp.hidden&&cl.hiddenOrHasHiddenAncestor&&[cl.title isEqualToString:@"Plain title"]&&
          cl.tag==77&&cs.appearance==nil&&cd.numberOfItems==2);
    cp.hidden=NO; cl.tag=123; cl.toolTip=@"Only copy"; [cd addItemWithTitle:@"New" action:NULL keyEquivalent:@""];
    CHECK("changing copied hierarchy leaves original metadata and members intact",
          !cl.hiddenOrHasHiddenAncestor&&leaf.tag==-4&&[leaf.toolTip isEqualToString:@"More detail"]&&deep.numberOfItems==1);
    // Shared represented objects are application data; hierarchy/state is copied.
    [represented appendString:@" remains shared"];
    CHECK("represented object retains intentional shared application-model identity",
          cl.representedObject==leaf.representedObject&&[cl.representedObject isEqualToString:@"shared model remains shared"]);
    [root removeAllItems]; [parent release]; [sub release]; [middle release]; [deep release]; [leaf release]; [root release];
    CHECK("copied menu and independently copied item survive original removal",
          cp.menu==copied&&cl.parentItem==cm&&cd.numberOfItems==3&&detachedLeaf.parentItem==detached);
    [detached release]; [copied release]; [target release];
    puts("MENU COPY TREE OK");return 0;
} }
