#import <Foundation/Foundation.h>
#include <stdio.h>
#define CHECK(x) do{if(!(x)){printf("FAIL undo history %d\n",__LINE__);return 1;}}while(0)
@interface UndoModel : NSObject { @public NSInteger value; NSUndoManager *manager; }
- (void)change:(NSNumber *)v;
@end
@implementation UndoModel
- (void)change:(NSNumber *)v{
    [manager registerUndoWithTarget:self selector:@selector(change:) object:@(value)];
    value=[v integerValue];
}
@end
static void edit(NSUndoManager *m,UndoModel *a,NSInteger v,NSString *title){
    [m beginUndoGrouping];[a change:@(v)];[m setActionName:title];[m endUndoGrouping];
}
int main(void){@autoreleasepool{
 NSUndoManager *m=[[[NSUndoManager alloc]init]autorelease];[m setGroupsByEvent:NO];
 UndoModel *a=[[[UndoModel alloc]init]autorelease],*b=[[[UndoModel alloc]init]autorelease];a->manager=m;b->manager=m;
 [m beginUndoGrouping];[a change:@1];[m beginUndoGrouping];[b change:@2];[m endUndoGrouping];
 CHECK([m canUndo]&&[m groupingLevel]==1);[m setActionName:@"Edit both"];[m endUndoGrouping];
 CHECK([[m undoMenuItemTitle]isEqual:@"Undo Edit both"]);[m removeAllActionsWithTarget:b];
 [m undo];CHECK(a->value==0&&b->value==2&&[m canRedo]&&![m canUndo]);
 [m redo];CHECK(a->value==1&&b->value==2&&[m canUndo]);
 [m removeAllActionsWithTarget:a];CHECK(![m canUndo]&&![m canRedo]&&[[m undoMenuItemTitle]isEqual:@"Undo"]);
 edit(m,a,2,@"First");edit(m,a,3,@"Second");edit(m,a,4,@"Third");
 [m setLevelsOfUndo:1];[m undo];CHECK(a->value==3&&![m canUndo]&&[m canRedo]);
 [m redo];CHECK(a->value==4);
 [m removeAllActions];[m setLevelsOfUndo:0];[m disableUndoRegistration];[m disableUndoRegistration];
 CHECK(![m isUndoRegistrationEnabled]);[m enableUndoRegistration];CHECK(![m isUndoRegistrationEnabled]);
 [m removeAllActionsWithTarget:a];CHECK(![m isUndoRegistrationEnabled]);
 [m removeAllActions];CHECK([m isUndoRegistrationEnabled]);
 BOOL raised=NO;@try{[m enableUndoRegistration];}@catch(NSException *e){raised=[[e name]isEqual:NSInternalInconsistencyException];}
 CHECK(raised);
 [m beginUndoGrouping];[a change:@5];[m setActionName:@"Viewport"];[m setActionIsDiscardable:YES];[m endUndoGrouping];
 CHECK([m undoActionIsDiscardable]);[m undo];CHECK(a->value==4&&[m redoActionIsDiscardable]);[m redo];CHECK(a->value==5&&[m undoActionIsDiscardable]);
 [m beginUndoGrouping];[a change:@6];[m setActionIsDiscardable:YES];[b change:@3];[m endUndoGrouping];
 CHECK(![m undoActionIsDiscardable]);
 [m removeAllActionsWithTarget:b];CHECK([m undoActionIsDiscardable]);[m undo];CHECK(a->value==5&&b->value==3);
 [m removeAllActions];
 puts("PASS foundation-undo-history");return 0;
}}
