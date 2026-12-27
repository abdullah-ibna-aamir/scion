#include "../../src/appkit/collection_selection_model.h"
#include <stdio.h>
#define CHECK(...) do{if(!(__VA_ARGS__)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#__VA_ARGS__);return 1;}}while(0)
static int host(void){
    unsigned bounds=0,ordering=0,policy=0;
    for(size_t sections=0;sections<=7;sections++)for(size_t count=0;count<=17;count++)
    for(int s=-2;s<=9;s++)for(int i=-2;i<=19;i++){
        int expected=s>=0&&i>=0&&s<(int)sections&&i<(int)count;
        CHECK(mw_collection_valid_index(s,i,sections,count)==expected);bounds++;
    }
    for(int s=0;s<=8;s++)for(int i=0;i<=12;i++)for(int ss=0;ss<=8;ss++)for(int ii=0;ii<=12;ii++){
        int lhs=s*20+i,rhs=ss*20+ii;
        CHECK(mw_collection_precedes(s,i,ss,ii)==(lhs<rhs));ordering++;
    }
    for(int selectable=0;selectable<2;selectable++)for(int empty=0;empty<2;empty++)
    for(int prior=0;prior<2;prior++)for(int items=0;items<2;items++){
        MWCollectionSelectionFallback expect=MWCollectionEmpty;
        if(selectable&&!empty&&items)expect=prior?MWCollectionKeepPrior:MWCollectionChooseFirst;
        CHECK(mw_collection_selection_fallback(selectable,empty,prior,items)==expect);policy++;
    }
    printf("PASS %u index validity, %u lexicographic ordering, %u required-selection policy cases\n",bounds,ordering,policy);return 0;
}
#ifdef __OBJC__
#import <AppKit/AppKit.h>
@interface TileItem : NSCollectionViewItem @end
@implementation TileItem
- (void)loadView {
    NSView *v=[[NSView alloc]initWithFrame:NSMakeRect(0,0,30,20)];
    NSTextField *label=[[NSTextField alloc]initWithFrame:v.bounds];label.editable=NO;self.textField=label;
    [v addSubview:label];self.view=v;[label release];[v release];
}
@end
@interface CollectionSource : NSObject <NSCollectionViewDataSource>
@property(copy) NSArray *groups;
@property NSUInteger requests;
@end
@implementation CollectionSource
- (void)dealloc {[_groups release];[super dealloc];}
- (NSInteger)numberOfSectionsInCollectionView:(NSCollectionView *)v {return (NSInteger)_groups.count;}
- (NSInteger)collectionView:(NSCollectionView *)v numberOfItemsInSection:(NSInteger)s {return (NSInteger)[_groups[(NSUInteger)s] count];}
- (NSCollectionViewItem *)collectionView:(NSCollectionView *)v itemForRepresentedObjectAtIndexPath:(NSIndexPath *)p {
    _requests++;TileItem *item=(TileItem *)[v makeItemWithIdentifier:@"tile" forIndexPath:p];
    item.representedObject=_groups[(NSUInteger)p.section][(NSUInteger)p.item];
    (void)item.view;item.textField.stringValue=item.representedObject;return item;
}
@end
static NSIndexPath *path(NSInteger s,NSInteger i){return [NSIndexPath indexPathForItem:i inSection:s];}
static int guest(void){
    NSCollectionView *grid=[[NSCollectionView alloc]initWithFrame:NSMakeRect(0,0,150,120)];
    NSCollectionViewFlowLayout *layout=[NSCollectionViewFlowLayout new];layout.itemSize=NSMakeSize(30,20);layout.minimumLineSpacing=6;layout.minimumInteritemSpacing=4;
    grid.collectionViewLayout=layout;[layout release];
    CollectionSource *data=[CollectionSource new];data.groups=@[@[@"A",@"B",@"C"],@[@"D",@"E"]];
    grid.dataSource=data;[grid registerClass:[TileItem class] forItemWithIdentifier:@"tile"];[grid reloadData];
    CHECK(grid.numberOfSections==2&&[grid numberOfItemsInSection:0]==3&&[grid numberOfItemsInSection:1]==2);
    CHECK(grid.visibleItems.count==5&&grid.indexPathsForVisibleItems.count==5&&grid.subviews.count==5&&data.requests==5);
    NSIndexPath *a=path(0,0),*b=path(0,1),*d=path(1,0),*invalid=path(1,3);
    CHECK(a.section==0&&a.item==0&&d.section==1&&d.item==0&&d.length==2);
    NSCollectionViewItem *one=[grid itemAtIndexPath:a],*two=[grid itemAtIndexPath:b],*four=[grid itemAtIndexPath:d];
    CHECK(one.collectionView==grid&&two.collectionView==grid&&[one.identifier isEqual:@"tile"]&&[four.representedObject isEqual:@"D"]);
    CHECK([one.textField.stringValue isEqual:@"A"]&&[grid indexPathForItem:four].section==1&&one.view.superview==grid);
    grid.selectable=YES;grid.allowsMultipleSelection=YES;
    NSMutableSet *wanted=[NSMutableSet setWithObjects:a,d,nil];grid.selectionIndexPaths=wanted;[wanted removeAllObjects];
    CHECK(one.isSelected&&four.isSelected&&!two.isSelected&&grid.selectionIndexPaths.count==2);
    [grid selectItemsAtIndexPaths:[NSSet setWithObject:b] scrollPosition:NSCollectionViewScrollPositionNone];
    CHECK(two.isSelected&&grid.selectionIndexPaths.count==3);
    [grid deselectItemsAtIndexPaths:[NSSet setWithObject:d]];CHECK(!four.isSelected&&grid.selectionIndexPaths.count==2);
    grid.allowsMultipleSelection=NO;CHECK(one.isSelected&&!two.isSelected&&grid.selectionIndexPaths.count==1);
    [grid selectItemsAtIndexPaths:[NSSet setWithObject:b] scrollPosition:NSCollectionViewScrollPositionNone];
    CHECK(!one.isSelected&&two.isSelected);
    BOOL raised=NO;@try{grid.selectionIndexPaths=[NSSet setWithObject:invalid];}@catch(NSException *e){raised=[e.name isEqual:NSInvalidArgumentException];}
    CHECK(raised&&two.isSelected&&grid.selectionIndexPaths.count==1);
    grid.allowsEmptySelection=NO;[grid deselectItemsAtIndexPaths:[NSSet setWithObject:b]];
    CHECK(two.isSelected&&grid.selectionIndexPaths.count==1);
    [one retain];[grid reloadItemsAtIndexPaths:[NSSet setWithObject:a]];
    CHECK([grid itemAtIndexPath:a]!=one&&one.collectionView==nil&&one.view.superview==nil);
    CHECK([grid itemAtIndexPath:b]==two&&two.isSelected&&data.requests==6);[one release];
    data.groups=@[@[@"Z"]];[two retain];[grid reloadData];
    CHECK(two.collectionView==nil&&!two.isSelected&&grid.numberOfSections==1&&[grid numberOfItemsInSection:0]==1);
    CHECK(grid.selectionIndexPaths.count==1&&[grid.selectionIndexPaths containsObject:a]&&[grid itemAtIndexPath:a].isSelected);
    CHECK([[grid itemAtIndexPath:a].textField.stringValue isEqual:@"Z"]&&!([grid itemAtIndexPath:d]));
    [two release];NSCollectionViewItem *remaining=[[grid itemAtIndexPath:a]retain];
    grid.selectable=NO;CHECK(!remaining.isSelected&&grid.selectionIndexPaths.count==0);
    [grid release];CHECK(remaining.collectionView==nil&&remaining.view.superview==nil);
    [remaining release];[data release];return 0;
}
#endif
int main(void){
    if(host())return 1;
#ifdef __OBJC__
    @autoreleasepool{if(guest())return 1;puts("COLLECTION VIEW ITEM SELECTION OK");}
#endif
    return 0;
}
