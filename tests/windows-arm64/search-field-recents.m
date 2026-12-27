/* Detached ordinary search history model. */
#include <stdio.h>
#include <limits.h>
#include <stdint.h>
#include "../../src/appkit/search_recents_model.h"
#define CHECK(name,...) do { if(!(__VA_ARGS__)){fprintf(stderr,"FAIL: %s\n",name);return 1;} puts("PASS: " name); } while(0)
static int scalar(void) {
    unsigned cases=0;
    for (long n=-50;n<=300;n++) {
        long expected=n<0?10:n>254?254:n;
        if(mw_search_recents_limit(n)!=expected)return 1;
        for(size_t count=0;count<=400;count++) {
            size_t wanted=count>(size_t)expected?(size_t)expected:count;
            if(mw_search_recents_count(count,n)!=wanted)return 1;
            cases++;
        }
    }
    CHECK("long and size extremes are safe",mw_search_recents_limit(LONG_MIN)==10&&mw_search_recents_limit(LONG_MAX)==254&&mw_search_recents_count(SIZE_MAX,LONG_MAX)==254);
    printf("PASS %u limit/count combinations plus 351 normalization checks\n",cases);
    return 0;
}
#ifdef __OBJC__
#import <AppKit/AppKit.h>
static int guest(void) {
    NSSearchField *field=[[NSSearchField alloc] initWithFrame:NSMakeRect(0,0,120,22)];
    NSSearchFieldCell *cell=(NSSearchFieldCell *)field.cell;
    CHECK("field exposes its real search cell",[cell isKindOfClass:[NSSearchFieldCell class]]&&cell.controlView==field&&[NSSearchField cellClass]==[NSSearchFieldCell class]);
    CHECK("empty initial history and documented default",field.maximumRecents==10&&cell.maximumRecents==10&&field.recentSearches.count==0);
    NSMutableString *mutable=[NSMutableString stringWithString:@"newest"];
    NSMutableArray *supplied=[NSMutableArray arrayWithArray:@[mutable,@"middle",@"oldest"]];
    field.recentSearches=supplied;
    [supplied removeAllObjects];[mutable appendString:@" mutated"];
    CHECK("history snapshot owns list and string values",[field.recentSearches isEqual:@[@"newest",@"middle",@"oldest"]]);
    CHECK("cell and field read the same list",[cell.recentSearches isEqual:field.recentSearches]);
    NSArray *before=[[field.recentSearches retain] autorelease];
    cell.maximumRecents=2;
    CHECK("changing cell's limit trims oldest in field",field.maximumRecents==2&&[field.recentSearches isEqual:@[@"newest",@"middle"]]);
    CHECK("previous immutable snapshot remains intact",before.count==3);
    field.maximumRecents=0;
    CHECK("zero history limit empties both models",cell.maximumRecents==0&&cell.recentSearches.count==0);
    field.recentSearches=@[@"discard"];
    CHECK("zero limit also constrains subsequent assignment",field.recentSearches.count==0);
    field.maximumRecents=-20;
    CHECK("negative limit returns to default",field.maximumRecents==10&&cell.maximumRecents==10);
    NSMutableArray *strings=[NSMutableArray array];
    for(NSUInteger i=0;i<300;i++)[strings addObject:[NSString stringWithFormat:@"query-%lu",(unsigned long)i]];
    field.maximumRecents=999;
    cell.recentSearches=strings;
    CHECK("oversized limit clamps and retains newest range",field.maximumRecents==254&&field.recentSearches.count==254&&[field.recentSearches.lastObject isEqual:@"query-253"]);
    NSSearchFieldCell *cloned=[cell copy];
    CHECK("cell copy retains independent history configuration",cloned!=cell&&cloned.maximumRecents==254&&[cloned.recentSearches isEqual:cell.recentSearches]&&cloned.controlView==nil);
    cloned.maximumRecents=1;
    CHECK("copy mutation does not disturb field",field.recentSearches.count==254&&cloned.recentSearches.count==1);
    [cloned release];
    [cell retain];
    NSSearchFieldCell *replacement=[[NSSearchFieldCell alloc] initTextCell:@"text"];
    replacement.maximumRecents=3;replacement.recentSearches=@[@"other"];
    field.cell=replacement;
    CHECK("replacing cell exposes replacement model and detaches old",field.maximumRecents==3&&[field.recentSearches isEqual:@[@"other"]]&&replacement.controlView==field&&cell.controlView==nil);
    [cell release];
    [field setRecentSearches:@[@"fresh"]];
    CHECK("programmatic field update reaches replacement", [replacement.recentSearches isEqual:@[@"fresh"]]);
    replacement.recentSearches=nil;
    CHECK("nil cell assignment clears list",field.recentSearches.count==0);
    [field release];
    CHECK("retained cell no longer refers to released field",replacement.controlView==nil);
    [replacement release];
    return 0;
}
#endif
int main(void) {
#ifdef __OBJC__
    @autoreleasepool { if(scalar()||guest())return 1;puts("SEARCH FIELD RECENTS OK"); }
#else
    if(scalar())return 1;
    puts("SEARCH FIELD RECENTS HOST OK");
#endif
    return 0;
}
