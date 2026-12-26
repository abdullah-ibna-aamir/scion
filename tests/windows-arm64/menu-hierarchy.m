/* Deterministic AppKit menu regression. No native input injection or windows.
 * Exercises explicit appearance inheritance, ownership, hidden ancestors,
 * and keyboard action/validation using synthetic in-process events. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL %d: %s\n", __LINE__, #c); return 1; } \
                      printf("PASS %d: %s\n", __LINE__, #c); } while (0)

@interface MenuTarget : NSObject
@property(assign) int actions;
@property(assign) BOOL permits;
- (void)perform:(id)sender;
- (BOOL)validateMenuItem:(NSMenuItem *)item;
@end
@implementation MenuTarget
- (void)perform:(id)sender { (void)sender; _actions++; }
- (BOOL)validateMenuItem:(NSMenuItem *)item { (void)item; return _permits; }
@end

static NSEvent *key(NSString *chars, NSEventModifierFlags flags) {
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
                      modifierFlags:flags timestamp:0 windowNumber:0 context:nil
                         characters:chars charactersIgnoringModifiers:chars
                          isARepeat:NO keyCode:0];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSAppearance *light = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
        NSAppearance *dark = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        CHECK(light && dark);
        NSMenu *root = [[NSMenu alloc] initWithTitle:@"root"];
        NSMenu *sub = [[NSMenu alloc] initWithTitle:@"sub"];
        NSMenu *deep = [[NSMenu alloc] initWithTitle:@"deep"];
        NSMenuItem *top = [root addItemWithTitle:@"top" action:NULL keyEquivalent:@""];
        NSMenuItem *middle = [sub addItemWithTitle:@"middle" action:NULL keyEquivalent:@""];
        NSMenuItem *leaf = [deep addItemWithTitle:@"leaf" action:NULL keyEquivalent:@""];
        top.submenu = sub; middle.submenu = deep;
        CHECK(top.menu == root && middle.menu == sub && leaf.menu == deep);
        CHECK(sub.supermenu == root && deep.supermenu == sub);
        CHECK(top.parentItem == nil && middle.parentItem == top && leaf.parentItem == middle);
        CHECK(!top.hiddenOrHasHiddenAncestor && !middle.hiddenOrHasHiddenAncestor && !leaf.hiddenOrHasHiddenAncestor);
        top.hidden = YES;
        CHECK(top.hiddenOrHasHiddenAncestor && middle.hiddenOrHasHiddenAncestor && leaf.hiddenOrHasHiddenAncestor);
        CHECK(!middle.hidden && !leaf.hidden);
        top.hidden = NO; middle.hidden = YES;
        CHECK(!top.hiddenOrHasHiddenAncestor && middle.hiddenOrHasHiddenAncestor && leaf.hiddenOrHasHiddenAncestor);
        middle.hidden = NO; leaf.hidden = YES;
        CHECK(!top.hiddenOrHasHiddenAncestor && !middle.hiddenOrHasHiddenAncestor && leaf.hiddenOrHasHiddenAncestor);
        leaf.hidden = NO;
        root.appearance = light;
        CHECK(root.effectiveAppearance == light && sub.effectiveAppearance == light && deep.effectiveAppearance == light);
        sub.appearance = dark;
        CHECK(root.effectiveAppearance == light && sub.effectiveAppearance == dark && deep.effectiveAppearance == dark);
        deep.appearance = light;
        CHECK(deep.effectiveAppearance == light);
        deep.appearance = nil; sub.appearance = nil;
        CHECK(sub.effectiveAppearance == light && deep.effectiveAppearance == light);
        [sub removeItem:middle];
        CHECK(middle.parentItem == nil && deep.supermenu == nil && leaf.parentItem == middle);
        middle.hidden = YES;
        CHECK(leaf.hiddenOrHasHiddenAncestor);
        middle.hidden = NO;
        [sub addItem:middle];
        CHECK(deep.supermenu == sub && leaf.parentItem == middle);
        NSMenu *temporary = [[NSMenu alloc] initWithTitle:@"temporary"];
        NSMenu *childMenu = [[NSMenu alloc] initWithTitle:@"child"];
        NSMenuItem *heldItem = [[NSMenuItem alloc] initWithTitle:@"held" action:NULL keyEquivalent:@""];
        [temporary addItem:heldItem]; heldItem.submenu = childMenu;
        CHECK(childMenu.supermenu == temporary);
        temporary = nil;
        CHECK(childMenu.supermenu == nil);
        CHECK([heldItem menu] == nil);
        heldItem = nil;
        CHECK(childMenu.supermenu == nil);
        MenuTarget *target = [MenuTarget new]; target.permits = YES;
        NSMenu *actions = [[NSMenu alloc] initWithTitle:@"Actions"];
        NSMenuItem *action = [actions addItemWithTitle:@"Run" action:@selector(perform:) keyEquivalent:@"k"];
        action.target = target;
        CHECK([actions performKeyEquivalent:key(@"k", NSEventModifierFlagCommand)] && target.actions == 1);
        CHECK(![actions performKeyEquivalent:key(@"k", 0)] && target.actions == 1);
        target.permits = NO;
        CHECK(![actions performKeyEquivalent:key(@"k", NSEventModifierFlagCommand)] && target.actions == 1);
        target.permits = YES;
        CHECK([actions performKeyEquivalent:key(@"k", NSEventModifierFlagCommand)] && target.actions == 2);
        action.hidden = YES;
        CHECK(![actions performKeyEquivalent:key(@"k", NSEventModifierFlagCommand)] && target.actions == 2);
        action.hidden = NO;
        CHECK([actions performKeyEquivalent:key(@"k", NSEventModifierFlagCommand)] && target.actions == 3);
        puts("MENU HIERARCHY OK");
        return 0;
    }
}
