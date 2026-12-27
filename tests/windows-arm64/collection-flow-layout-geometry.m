#include "../../src/appkit/collection_flow_model.h"
#include <stdio.h>
#define CHECK(...) do{if(!(__VA_ARGS__)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#__VA_ARGS__);return 1;}}while(0)
static int near(double a,double b){return fabs(a-b)<1e-8;}
static int host(void){
    unsigned layouts=0,windows=0;
    for(int width=8;width<=60;width+=2)for(int item=3;item<=12;item++)for(int gap=0;gap<=3;gap++)
    for(size_t count=0;count<=15;count++){
        double available=fmax(0,width-4),used=item;size_t columns=1;
        while(used+gap+item<=available){used+=gap+item;columns++;}
        size_t rows=count?1+(count-1)/columns:0;
        MWCollectionFlow m=mw_flow_section(width,item,7,gap,2,2,2,3,4,count);
        CHECK(m.perLine==columns&&m.lines==rows);
        CHECK(m.main==(rows?3+rows*7+(rows-1)*2+4:0));
        for(size_t i=0;i<count;i++){
            MWCollectionRect a=mw_flow_item(m,13,i,0),b=mw_flow_item(m,13,i,1);
            CHECK(a.x>=2&&a.y==16+9*(i/columns)&&a.w==item&&a.h==7);
            CHECK(near(a.x,b.y)&&near(a.y,b.x)&&a.w==b.h&&a.h==b.w);
            if(i%columns==0)CHECK(a.x==2);
            if(i%columns==columns-1&&columns>1)CHECK(near(a.x+a.w,width-2));
        }
        for(int top=5;top<=13+(int)m.main+3;top+=3){
            int bottom=top+8;MWCollectionLineWindow win=mw_flow_lines_in_range(m,13,top,bottom);
            for(size_t row=0;row<rows;row++){
                double y=16+row*9;int intersects=y<bottom&&y+7>top;
                if(intersects)CHECK(row>=win.first&&row<win.last);
            }
            CHECK(win.first<=win.last&&win.last<=rows);windows++;
        }
        layouts++;
    }
    printf("PASS %u independent fixed-row layout counts/geometry, %u rect-query windows\n",layouts,windows);return 0;
}
#ifdef __OBJC__
#import <AppKit/AppKit.h>
@interface FlowSource : NSObject <NSCollectionViewDataSource>
@property NSUInteger requests;
@end
@implementation FlowSource
- (NSInteger)numberOfSectionsInCollectionView:(NSCollectionView *)v{return 3;}
- (NSInteger)collectionView:(NSCollectionView *)v numberOfItemsInSection:(NSInteger)s{return s==0?5:s==1?0:3;}
- (NSCollectionViewItem *)collectionView:(NSCollectionView *)v itemForRepresentedObjectAtIndexPath:(NSIndexPath *)p{
    _requests++;return [v makeItemWithIdentifier:@"item" forIndexPath:p];
}
@end
static NSIndexPath *path(NSInteger s,NSInteger i){return [NSIndexPath indexPathForItem:i inSection:s];}
static BOOL frame(NSCollectionView *v,NSInteger s,NSInteger i,NSRect expected){
    NSCollectionViewLayoutAttributes *a=[v layoutAttributesForItemAtIndexPath:path(s,i)];
    return a&&NSEqualRects(a.frame,expected)&&[a.indexPath isEqual:path(s,i)];
}
static int guest(void){
    NSCollectionView *grid=[[NSCollectionView alloc]initWithFrame:NSMakeRect(0,0,100,65)];
    NSCollectionViewFlowLayout *flow=[NSCollectionViewFlowLayout new];
    flow.itemSize=NSMakeSize(30,20);flow.minimumInteritemSpacing=5;flow.minimumLineSpacing=4;flow.sectionInset=NSEdgeInsetsMake(3,5,7,5);
    grid.collectionViewLayout=flow;FlowSource *source=[FlowSource new];grid.dataSource=source;
    [grid registerClass:[NSCollectionViewItem class] forItemWithIdentifier:@"item"];[grid reloadData];
    CHECK(flow.collectionView==grid&&NSEqualSizes(flow.collectionViewContentSize,NSMakeSize(100,132)));
    CHECK(frame(grid,0,0,NSMakeRect(5,3,30,20))&&frame(grid,0,1,NSMakeRect(65,3,30,20)));
    CHECK(frame(grid,0,2,NSMakeRect(5,27,30,20))&&frame(grid,0,4,NSMakeRect(5,51,30,20)));
    CHECK(frame(grid,2,0,NSMakeRect(5,81,30,20))&&frame(grid,2,2,NSMakeRect(5,105,30,20)));
    NSArray *hits=[flow layoutAttributesForElementsInRect:NSMakeRect(60,0,35,23)];
    CHECK(hits.count==1&&[((NSCollectionViewLayoutAttributes *)hits[0]).indexPath isEqual:path(0,1)]);
    CHECK([flow layoutAttributesForElementsInRect:NSMakeRect(40,4,5,4)].count==0&&!([grid layoutAttributesForItemAtIndexPath:path(1,0)]));
    CHECK(grid.visibleItems.count==5&&source.requests==5);
    NSCollectionViewItem *first=[[grid itemAtIndexPath:path(0,0)]retain];CHECK(first&&NSEqualRects(first.view.frame,NSMakeRect(5,3,30,20)));
    grid.bounds=NSMakeRect(0,78,100,65);[grid layoutSubtreeIfNeeded];
    CHECK(first.collectionView==nil&&first.view.superview==nil&&grid.visibleItems.count==3&&source.requests==8);
    CHECK(!([grid itemAtIndexPath:path(0,0)])&&NSEqualRects([grid itemAtIndexPath:path(2,0)].view.frame,NSMakeRect(5,81,30,20)));
    [first release];grid.frame=NSMakeRect(0,0,100,100);grid.bounds=NSMakeRect(0,0,100,100);
    flow.scrollDirection=NSCollectionViewScrollDirectionHorizontal;[grid layoutSubtreeIfNeeded];
    CHECK(NSEqualSizes(flow.collectionViewContentSize,NSMakeSize(114,100)));
    CHECK(frame(grid,0,0,NSMakeRect(5,3,30,20))&&frame(grid,0,1,NSMakeRect(5,38,30,20))&&frame(grid,0,3,NSMakeRect(39,3,30,20)));
    CHECK(frame(grid,2,0,NSMakeRect(79,3,30,20)));
    NSCollectionViewLayoutAttributes *a=[grid layoutAttributesForItemAtIndexPath:path(0,0)],*copy=[a copy];
    CHECK(NSEqualRects(a.frame,copy.frame)&&a.alpha==1&&copy.center.x==20&&copy.center.y==13);
    copy.size=NSMakeSize(10,8);CHECK(NSEqualRects(copy.frame,NSMakeRect(15,9,10,8))&&NSEqualRects(a.frame,NSMakeRect(5,3,30,20)));
    [copy release];[grid release];CHECK(flow.collectionView==nil);[flow release];[source release];return 0;
}
#endif
int main(void){
    if(host())return 1;
#ifdef __OBJC__
    @autoreleasepool{if(guest())return 1;puts("COLLECTION FLOW LAYOUT GEOMETRY OK");}
#endif
    return 0;
}
