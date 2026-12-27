/* Detached menu validation, delegate state changes and single submenu ownership. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
@interface MenuModelTarget : NSObject
@property BOOL permit;
@property NSUInteger itemValidations, fallbackValidations;
@property(assign) NSMenuItem *removeDuringValidation;
- (void)unusedAction:(id)sender;
@end
@implementation MenuModelTarget
- (void)unusedAction:(id)sender {}
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    _itemValidations++;
    item.title=_permit?@"Open workspace":@"No workspace";
    item.state=_permit?NSControlStateValueOn:NSControlStateValueOff;
    if(_removeDuringValidation){[_removeDuringValidation.menu removeItem:_removeDuringValidation];_removeDuringValidation=nil;}
    return _permit;
}
- (BOOL)validateUserInterfaceItem:(id)item {_fallbackValidations++;return YES;}
@end
@interface MenuFallbackTarget : NSObject
@property NSUInteger validations;
- (void)unusedAction:(id)sender;
@end
@implementation MenuFallbackTarget
- (void)unusedAction:(id)sender {}
- (BOOL)validateUserInterfaceItem:(id)item {_validations++;return YES;}
@end
@interface MenuModelDelegate : NSObject <NSMenuDelegate>
@property NSUInteger calls;
@property BOOL created;
@property(assign) MenuFallbackTarget *target;
@end
@implementation MenuModelDelegate
- (void)menuNeedsUpdate:(NSMenu *)m {
    _calls++;
    if(!_created){
        _created=YES;NSMenuItem *i=[m addItemWithTitle:@"Recent file" action:@selector(unusedAction:) keyEquivalent:@""];
        i.target=_target;i.enabled=NO;
    }
    [m update]; /* synchronous same-menu recursion is ignored in this pass */
}
@end
static int guest(void){
 NSMenu *root=[[NSMenu alloc]initWithTitle:@"Root"],*sub=[[NSMenu alloc]initWithTitle:@"Sub"],*nested=[[NSMenu alloc]initWithTitle:@"Manual"];
 NSMenuItem *top=[root addItemWithTitle:@"File" action:NULL keyEquivalent:@""],*manual=[sub addItemWithTitle:@"Settings" action:NULL keyEquivalent:@""];
 top.submenu=sub;manual.submenu=nested;
 MenuModelTarget *t=[MenuModelTarget new];MenuFallbackTarget *f=[MenuFallbackTarget new];MenuModelDelegate *d=[MenuModelDelegate new];d.target=f;sub.delegate=d;
 NSMenuItem *autoItem=[sub addItemWithTitle:@"Workspace" action:@selector(unusedAction:) keyEquivalent:@""];autoItem.target=t;
 NSMenuItem *removed=[sub addItemWithTitle:@"Remove during validation" action:@selector(unusedAction:) keyEquivalent:@""];removed.target=t;
 [removed retain];t.removeDuringValidation=removed;
 NSMenuItem *missing=[sub addItemWithTitle:@"Unavailable" action:NSSelectorFromString(@"missingAction:") keyEquivalent:@""];missing.target=t;
 NSMenuItem *fixed=[nested addItemWithTitle:@"Pinned title" action:@selector(unusedAction:) keyEquivalent:@""];fixed.target=t;fixed.state=NSControlStateValueMixed;fixed.enabled=YES;nested.autoenablesItems=NO;
 [root update];NSMenuItem *recent=[sub itemWithTitle:@"Recent file"];
 CHECK(d.calls==1&&recent&&recent.enabled&&f.validations==1&&t.itemValidations==1&&t.fallbackValidations==0);
 CHECK(!autoItem.enabled&&autoItem.state==NSControlStateValueOff&&[autoItem.title isEqual:@"No workspace"]&&!missing.enabled&&removed.menu==nil);
 CHECK(fixed.enabled&&fixed.state==NSControlStateValueMixed&&[fixed.title isEqual:@"Pinned title"]&&top.enabled&&manual.enabled);
 t.permit=YES;[root update];
 CHECK(autoItem.enabled&&autoItem.state==NSControlStateValueOn&&[autoItem.title isEqual:@"Open workspace"]&&d.calls==2&&t.itemValidations==2&&f.validations==2);
 NSMenuItem *other=[root addItemWithTitle:@"Other" action:NULL keyEquivalent:@""];
 BOOL raised=NO;@try{other.submenu=sub;}@catch(NSException *e){raised=[e.name isEqual:NSInvalidArgumentException];}
 CHECK(raised&&other.submenu==nil&&top.submenu==sub&&sub.supermenu==root&&autoItem.parentItem==top);
 NSMenuItem *cycle=[sub addItemWithTitle:@"Cycle" action:NULL keyEquivalent:@""];
 raised=NO;@try{cycle.submenu=root;}@catch(NSException *e){raised=[e.name isEqual:NSInvalidArgumentException];}
 CHECK(raised&&!cycle.hasSubmenu&&root.supermenu==nil);
 NSMenuItem *detached=[[NSMenuItem alloc]initWithTitle:@"Detached" action:NULL keyEquivalent:@""];
 NSMenu *freeMenu=[[NSMenu alloc]initWithTitle:@"Detached submenu"];detached.submenu=freeMenu;
 raised=NO;@try{[freeMenu addItem:detached];}@catch(NSException *e){raised=[e.name isEqual:NSInvalidArgumentException];}
 CHECK(raised&&freeMenu.numberOfItems==0&&detached.menu==nil&&detached.submenu==freeMenu);
 top.submenu=nil;other.submenu=sub;
 CHECK(other.submenu==sub&&sub.supermenu==root&&autoItem.parentItem==other&&top.submenu==nil);
 [detached release];[freeMenu release];[removed release];[root release];[sub release];[nested release];[t release];[d release];[f release];return 0;
}
int main(void){@autoreleasepool{if(guest())return 1;puts("MENU NESTED MODEL UPDATE OK");}return 0;}
