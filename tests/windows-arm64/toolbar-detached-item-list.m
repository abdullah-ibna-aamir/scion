#import <AppKit/AppKit.h>
#include <stdio.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;}}while(0)
@interface ToolbarModel : NSObject<NSToolbarDelegate>
@property NSUInteger adds,removes,validated,genericValidations;
@property BOOL permit,coherent;
- (void)unusedAction:(id)sender;
@end
@implementation ToolbarModel
- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)t{return @[@"open",NSToolbarFlexibleSpaceItemIdentifier,@"save",NSToolbarFlexibleSpaceItemIdentifier];}
- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)t{return @[@"open",@"save",@"inspect",NSToolbarFlexibleSpaceItemIdentifier];}
- (NSArray *)toolbarSelectableItemIdentifiers:(NSToolbar *)t{return @[@"open",@"save"];}
- (NSToolbarItem *)toolbar:(NSToolbar *)t itemForItemIdentifier:(NSString *)identifier willBeInsertedIntoToolbar:(BOOL)flag{
    if(!flag||![@[@"open",@"save",@"inspect"] containsObject:identifier])return nil;
    NSToolbarItem *i=[[[NSToolbarItem alloc]initWithItemIdentifier:identifier]autorelease];i.target=self;i.action=@selector(unusedAction:);i.label=identifier;
    return i;
}
- (void)unusedAction:(id)sender {}
- (BOOL)validateToolbarItem:(NSToolbarItem *)item {_validated++;return _permit||![item.itemIdentifier isEqual:@"save"];}
- (BOOL)validateUserInterfaceItem:(id)item {_genericValidations++;return YES;}
- (void)toolbarWillAddItem:(NSNotification *)n {
    NSToolbarItem *i=n.userInfo[@"item"];NSToolbar *t=n.object;_adds++;_coherent &= i!=nil&&![t.items containsObject:i]&&!i.toolbar;
}
- (void)toolbarDidRemoveItem:(NSNotification *)n {
    NSToolbarItem *i=n.userInfo[@"item"];NSToolbar *t=n.object;_removes++;_coherent &= i!=nil&&![t.items containsObject:i]&&!i.toolbar;
}
@end
static int guest(void){
 NSToolbar *t=[[NSToolbar alloc]initWithIdentifier:@"editor"];ToolbarModel *m=[ToolbarModel new];m.coherent=YES;t.delegate=m;
 CHECK(t.items.count==4&&t.visibleItems.count==4&&m.adds==4&&m.coherent);
 NSToolbarItem *open=t.items[0],*space=t.items[1],*save=t.items[2];CHECK(open.toolbar==t&&save.toolbar==t&&space.toolbar==t&&space!=t.items[3]&&space.allowsDuplicatesInToolbar&&!open.allowsDuplicatesInToolbar);
 NSArray *snapshot=t.items;
 [t insertItemWithItemIdentifier:@"inspect" atIndex:1];CHECK(t.items.count==5&&t.items[0]==open&&t.items[3]==save&&snapshot.count==4&&m.adds==5);
 [t insertItemWithItemIdentifier:@"unknown" atIndex:5];CHECK(t.items.count==5&&m.adds==5);
 BOOL raised=NO;@try{[t insertItemWithItemIdentifier:@"save" atIndex:0];}@catch(NSException *e){raised=[e.name isEqual:NSInvalidArgumentException];}
 CHECK(raised&&t.items.count==5);
 t.selectedItemIdentifier=@"save";CHECK([t.selectedItemIdentifier isEqual:@"save"]);
 [t validateVisibleItems];CHECK(open.enabled&&!save.enabled&&m.validated==3&&m.genericValidations==0);
 save.autovalidates=NO;save.enabled=YES;NSUInteger before=m.validated;
 [t validateVisibleItems];CHECK(save.enabled&&m.validated==before+2);
 [save validate];CHECK(!save.enabled);m.permit=YES;[save validate];CHECK(save.enabled);
 t.visible=NO;before=m.validated;[t validateVisibleItems];CHECK(t.visibleItems.count==0&&m.validated==before&&t.items.count==5);t.visible=YES;
 [t removeItemAtIndex:3];CHECK(t.items.count==4&&save.toolbar==nil&&t.selectedItemIdentifier==nil&&m.removes==1&&m.coherent);
 [open retain];[t release];CHECK(open.toolbar==nil);[open release];[m release];return 0;
}
int main(void){@autoreleasepool{if(guest())return 1;puts("TOOLBAR DETACHED ITEM LIST OK");}return 0;}
