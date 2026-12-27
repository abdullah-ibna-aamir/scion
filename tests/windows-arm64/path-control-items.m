/* Detached lexical public path-control model; no files or URLs are opened. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#define CHECK(name,expr) do { if(!(expr)){fprintf(stderr,"FAIL: %s\n",name);return 1;} puts("PASS: " name); } while(0)
static BOOL text(NSString *a,NSString *b){return a==b||[a isEqualToString:b];}
static BOOL badItems(NSPathControl *p,id items) {
    @try{p.pathItems=items;}@catch(NSException *e){return text(e.name,NSInvalidArgumentException);}
    return NO;
}
static BOOL badValue(NSPathControl *p,id value) {
    @try{p.objectValue=value;}@catch(NSException *e){return text(e.name,NSInvalidArgumentException);}
    return NO;
}
static int guest(void) {
    NSPathControl *p=[[NSPathControl alloc] initWithFrame:NSMakeRect(0,0,300,24)];
    CHECK("initial path empty and style standard",p.URL==nil&&p.objectValue==nil&&p.pathItems.count==0&&p.pathStyle==NSPathStyleStandard&&p.clickedPathItem==nil);
    NSURL *u=[NSURL URLWithString:@"file:///scion-fixture/Folder%20Name/doc.txt"];
    p.URL=u;
    CHECK("URL and object value preserve assigned original",text(p.URL.absoluteString,u.absoluteString)&&p.objectValue==p.URL);
    NSArray<NSPathControlItem *> *items=p.pathItems;
    CHECK("file components include root, directories and leaf",items.count==4&&text(items[0].title,@"/")&&text(items[1].title,@"scion-fixture")&&text(items[2].title,@"Folder Name")&&text(items[3].title,@"doc.txt"));
    CHECK("each component has correct ancestor URL",text(items[0].URL.path,@"/")&&text(items[1].URL.path,@"/scion-fixture")&&text(items[2].URL.path,@"/scion-fixture/Folder Name")&&text(items[3].URL.absoluteString,u.absoluteString));
    CHECK("standard textual representation contains its breadcrumb titles",text(p.stringValue,@"/ › scion-fixture › Folder Name › doc.txt"));
    p.pathStyle=NSPathStylePopUp;
    CHECK("popup representation shows only last component without losing path",text(p.stringValue,@"doc.txt")&&p.pathItems.count==4&&p.URL==u);
    p.pathStyle=NSPathStyleStandard;
    items[2].title=@"Project docs";
    CHECK("renaming existing item updates visible breadcrumb",text(p.stringValue,@"/ › scion-fixture › Project docs › doc.txt")&&text(items[2].URL.path,@"/scion-fixture/Folder Name"));
    NSMutableAttributedString *at=[[[NSMutableAttributedString alloc] initWithString:@"Working title"] autorelease];
    items[2].attributedTitle=at;[at replaceCharactersInRange:NSMakeRange(0,7) withString:@"Changed"];
    CHECK("attributed title is copied and plain title agrees",text(items[2].title,@"Working title")&&text(items[2].attributedTitle.string,@"Working title"));
    NSImage *icon=[[NSImage alloc] initWithSize:NSMakeSize(12,12)];items[2].image=icon;
    CHECK("explicit item icon retained",items[2].image==icon);[icon release];
    p.URL=u;
    CHECK("setting URL regenerates original component titles",p.pathItems.count==4&&text(p.pathItems[2].title,@"Folder Name"));
    NSURL *remote=[NSURL URLWithString:@"https://example.invalid:8443/Docs/A%2FB?q=term#anchor"];
    p.objectValue=remote;
    CHECK("virtual URL preserves scheme, port, escaping, query and fragment",text(p.URL.absoluteString,remote.absoluteString));
    items=p.pathItems;
    CHECK("encoded slash is a single lexical component",items.count==3&&text(items[0].title,@"example.invalid")&&text(items[1].title,@"Docs")&&text(items[2].title,@"A/B"));
    CHECK("parent URL omits leaf query and fragment",text(items[0].URL.absoluteString,@"https://example.invalid:8443/")&&text(items[1].URL.absoluteString,@"https://example.invalid:8443/Docs/"));
    CHECK("leaf URL exactly preserves original",text(items[2].URL.absoluteString,remote.absoluteString));
    NSPathControlItem *custom=[[NSPathControlItem alloc] init];custom.title=@"Manual destination";
    NSMutableArray *provided=[NSMutableArray arrayWithArray:@[items[0],custom]];
    p.pathItems=provided;[provided removeAllObjects];
    CHECK("manual array snapshot is independent but keeps items",p.pathItems.count==2&&p.pathItems.lastObject==custom&&p.URL==nil&&text(p.stringValue,@"example.invalid › Manual destination"));
    custom.title=@"Renamed";CHECK("manual title mutation updates the textual model",text(p.stringValue,@"example.invalid › Renamed"));
    CHECK("invalid supplied item arrays preserve existing path",badItems(p,nil)&&badItems(p,@[@"bad"])&&p.pathItems.count==2);
    CHECK("invalid control value preserves existing path",badValue(p,@42)&&p.pathItems.lastObject==custom);
    NSMutableArray *types=[NSMutableArray arrayWithArray:@[@"public.folder",@"txt"]];
    p.allowedTypes=types;[types removeAllObjects];p.doubleAction=@selector(description);
    CHECK("allowed-type metadata copied and double-action selector stored",p.allowedTypes.count==2&&p.doubleAction==@selector(description));
    p.pathItems=@[];CHECK("empty item array clears URL and visible path",p.URL==nil&&p.objectValue==nil&&p.pathItems.count==0&&p.stringValue.length==0);
    [custom release];
    p.objectValue=@"/fixture path/document.txt";
    CHECK("absolute path-string assignment creates lexical file URL",p.URL.isFileURL&&text(p.URL.path,@"/fixture path/document.txt")&&p.pathItems.count==3);
    p.URL=nil;CHECK("nil URL clears control state",p.URL==nil&&p.pathItems.count==0&&p.clickedPathItem==nil);
    [p release];return 0;
}
int main(void){@autoreleasepool{if(guest())return 1;puts("PATH CONTROL ITEMS OK");}return 0;}
