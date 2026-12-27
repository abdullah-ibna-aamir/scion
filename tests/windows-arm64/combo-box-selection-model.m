/* Detached ordinary combo box list/selection, independent of editable text. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#define CHECK(name,...) do{if(!(__VA_ARGS__)){fprintf(stderr,"FAIL: %s\n",name);return 1;}puts("PASS: " name);}while(0)
@interface SelectionObserver : NSObject
@property NSInteger calls;
@property(assign) NSComboBox *expected;
@property BOOL valid;
- (void)changed:(NSNotification *)n;
@end
@implementation SelectionObserver
- (void)changed:(NSNotification *)n {
    _calls++;_valid &= n.object==_expected&&n.userInfo==nil;
}
@end
int main(void){
 @autoreleasepool {
    NSComboBox *box=[[NSComboBox alloc]initWithFrame:NSMakeRect(0,0,150,25)];
    NSComboBoxCell *cell=(NSComboBoxCell *)box.cell;
    CHECK("combo uses a real combo cell",[cell isKindOfClass:[NSComboBoxCell class]]&&cell.controlView==box&&box.numberOfItems==0&&box.indexOfSelectedItem==-1&&box.objectValueOfSelectedItem==nil);
    NSDictionary *record=@{@"value":@42};NSNumber *number=@7;
    [box addItemWithObjectValue:record];[cell addItemsWithObjectValues:@[@"sample",number,@"sample"]];
    CHECK("object list keeps heterogeneous values and duplicates",box.numberOfItems==4&&[box.objectValues isEqual:@[record,@"sample",number,@"sample"]]&&[box itemObjectValueAtIndex:0]==record&&[cell itemObjectValueAtIndex:2]==number);
    CHECK("first equal match and not found sentinel",[box indexOfItemWithObjectValue:@"sample"]==1&&[box indexOfItemWithObjectValue:@"missing"]==NSNotFound);
    NSArray *snapshot=[[box.objectValues retain]autorelease];
    box.stringValue=@"editable text";
    SelectionObserver *observer=[SelectionObserver new];observer.expected=box;observer.valid=YES;
    NSNotificationCenter *nc=[NSNotificationCenter defaultCenter];
    [nc addObserver:observer selector:@selector(changed:) name:NSComboBoxSelectionDidChangeNotification object:box];
    [box selectItemWithObjectValue:@"sample"];
    CHECK("selection picks first match without overwriting field",box.indexOfSelectedItem==1&&[cell.objectValueOfSelectedItem isEqual:@"sample"]&&[box.stringValue isEqual:@"editable text"]&&observer.calls==1&&observer.valid);
    [cell selectItemAtIndex:1];
    CHECK("reselecting same row posts no duplicate notice",observer.calls==1);
    [cell selectItemAtIndex:3];
    CHECK("equal duplicate at another row is distinct selection",box.indexOfSelectedItem==3&&observer.calls==2);
    [box insertItemWithObjectValue:@"prefix" atIndex:0];
    CHECK("insertion preserves selected occurrence",box.indexOfSelectedItem==4&&[box.objectValueOfSelectedItem isEqual:@"sample"]&&observer.calls==2&&snapshot.count==4);
    [box removeItemAtIndex:1];
    CHECK("removing preceding object remaps selection",box.indexOfSelectedItem==3&&observer.calls==2);
    [box deselectItemAtIndex:0];
    CHECK("deselect different row does not change selection",box.indexOfSelectedItem==3&&observer.calls==2);
    [box removeItemWithObjectValue:@"sample"];
    CHECK("remove all equal occurrences clears selected row once",box.numberOfItems==2&&[box.objectValues isEqual:@[@"prefix",number]]&&box.indexOfSelectedItem==-1&&observer.calls==3&&box.objectValueOfSelectedItem==nil&&[box.stringValue isEqual:@"editable text"]);
    [box selectItemWithObjectValue:number];
    CHECK("non-string object selected as list value",box.indexOfSelectedItem==1&&box.objectValueOfSelectedItem==number&&observer.calls==4);
    [box deselectItemAtIndex:1];
    CHECK("explicit deselection clears only list selection",box.indexOfSelectedItem==-1&&observer.calls==5&&[box.stringValue isEqual:@"editable text"]);
    [box selectItemAtIndex:0];
    NSComboBoxCell *copy=[cell copy];
    CHECK("cell copy keeps list and selection, not source control",copy!=cell&&copy.controlView==nil&&copy.indexOfSelectedItem==0&&[copy.objectValues isEqual:cell.objectValues]);
    [copy removeAllItems];
    CHECK("copy edits do not affect original",copy.numberOfItems==0&&box.numberOfItems==2&&box.indexOfSelectedItem==0&&observer.calls==6);
    [copy release];
    [box removeAllItems];
    CHECK("clearing list removes selected row and sends one notice",box.numberOfItems==0&&box.indexOfSelectedItem==-1&&observer.calls==7&&observer.valid);
    BOOL raised=NO;@try{[box itemObjectValueAtIndex:1];}@catch(NSException *e){raised=[e.name isEqual:NSRangeException];}CHECK("out of range object lookup raises",raised);
    raised=NO;@try{[box insertItemWithObjectValue:@"bad" atIndex:1];}@catch(NSException *e){raised=[e.name isEqual:NSRangeException];}CHECK("out of range insertion raises",raised);
    [nc removeObserver:observer];[observer release];
    NSComboBoxCell *replacement=[NSComboBoxCell new];[replacement addItemWithObjectValue:@"replacement"];[replacement selectItemAtIndex:0];
    [cell retain];box.cell=replacement;
    CHECK("replacement cell is shared through control",box.numberOfItems==1&&[box.objectValueOfSelectedItem isEqual:@"replacement"]&&cell.controlView==nil&&replacement.controlView==box);
    [cell release];[box release];
    CHECK("retained cell has no stale released owner",replacement.controlView==nil);
    [replacement release];puts("COMBO BOX SELECTION MODEL OK");
 }return 0;
}
