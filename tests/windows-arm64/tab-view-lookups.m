// Pure tab model query/selection checks, with no child views or native window.
#import <AppKit/AppKit.h>
#include <stdio.h>
#define CHECK(c) do{if(!(c)){fprintf(stderr,"TAB LOOKUP FAIL %d: %s\n",__LINE__,#c);return 1;}printf("PASS %d: %s\n",__LINE__,#c);}while(0)
int main(void){@autoreleasepool{
 NSTabView *tabs=[[[NSTabView alloc] initWithFrame:NSZeroRect] autorelease];
 NSString *one=@"Synthetic General",*two=@"Synthetic Network",*three=@"Synthetic Advanced";
 NSTabViewItem *a=[[[NSTabViewItem alloc] initWithIdentifier:one] autorelease],*b=[[[NSTabViewItem alloc] initWithIdentifier:two] autorelease],*c=[[[NSTabViewItem alloc] initWithIdentifier:three] autorelease];
 NSTabViewItem *foreign=[[[NSTabViewItem alloc] initWithIdentifier:one] autorelease];
 CHECK(tabs.numberOfTabViewItems==0);CHECK([tabs indexOfTabViewItem:a]==NSNotFound);CHECK([tabs indexOfTabViewItemWithIdentifier:one]==NSNotFound);
 [tabs addTabViewItem:a];[tabs addTabViewItem:b];
 CHECK(tabs.numberOfTabViewItems==2&&tabs.tabViewItems.count==2);
 CHECK([tabs indexOfTabViewItem:a]==0&&[tabs indexOfTabViewItem:b]==1);
 CHECK([tabs indexOfTabViewItemWithIdentifier:one]==0&&[tabs indexOfTabViewItemWithIdentifier:two]==1);
 CHECK([tabs indexOfTabViewItem:foreign]==NSNotFound&&[tabs indexOfTabViewItemWithIdentifier:@"Synthetic Missing"]==NSNotFound);
 [tabs selectTabViewItemAtIndex:1];CHECK(tabs.selectedTabViewItem==b);
 NSArray *snapshot=tabs.tabViewItems;[tabs addTabViewItem:c];
 CHECK(tabs.numberOfTabViewItems==3&&snapshot.count==2&&[tabs indexOfTabViewItem:c]==2&&[tabs indexOfTabViewItemWithIdentifier:three]==2);
 CHECK(tabs.selectedTabViewItem==b);puts("TAB VIEW LOOKUPS OK");return 0;
}}
