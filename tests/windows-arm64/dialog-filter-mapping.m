/* Deterministic ordinary UTType / file filter checks. Never opens a dialog,
 * reads a document, or invokes native file-selection UI. */
#import <AppKit/AppKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <stdio.h>
extern NSString *mw_dialog_filter_types(NSArray *legacyTypes, NSArray *contentTypes);
extern NSArray *mw_dialog_extensions_for_type(UTType *type);
static unsigned checks, failures;
#define CHECK(name, expr) do { ++checks; BOOL ok = !!(expr); printf("%s %s\n",ok?"PASS":"FAIL",name); if(!ok) ++failures; } while(0)
static NSArray *parts(NSString *filter){return filter ? [filter componentsSeparatedByString:@";"] : @[];}
int main(void){@autoreleasepool {
    UTType *plain=[UTType typeWithIdentifier:@"public.plain-text"];
    UTType *jpeg=[UTType typeWithIdentifier:@"public.jpeg"];
    NSArray *text=parts(mw_dialog_filter_types(@[@"public.plain-text"],nil));
    NSArray *images=parts(mw_dialog_filter_types(nil,@[[UTType typeWithIdentifier:@"public.image"]]));
    NSArray *jpg=parts(mw_dialog_filter_types(nil,@[jpeg]));
    CHECK("plain-preferred",[[text firstObject] isEqualToString:@"txt"]);
    CHECK("plain-known-descendant",[text containsObject:@"csv"]);
    CHECK("plain-no-literal-identifier",![text containsObject:@"public.plain-text"]);
    CHECK("legacy-modern-same",[[mw_dialog_extensions_for_type(plain) componentsJoinedByString:@";"] isEqual:mw_dialog_filter_types(@[@"public.plain-text"],nil)]);
    CHECK("jpeg-preferred",[[jpg firstObject] isEqualToString:@"jpeg"]);
    CHECK("jpeg-alias",[jpg containsObject:@"jpg"]);
    CHECK("jpeg-legacy-modern-match",[mw_dialog_filter_types(@[@"public.jpeg"],nil) isEqual:mw_dialog_filter_types(nil,@[jpeg])]);
    CHECK("image-png",[images containsObject:@"png"]);
    CHECK("image-jpeg",[images containsObject:@"jpeg"] && [images containsObject:@"jpg"]);
    CHECK("image-webp",[images containsObject:@"webp"]);
    CHECK("image-not-literal",![images containsObject:@"public.image"]);
    CHECK("plain-and-jpeg-ordered",[[parts(mw_dialog_filter_types(@[@"public.plain-text"],@[jpeg])) firstObject] isEqual:@"txt"]);
    CHECK("dedupe-legacy-extension",[mw_dialog_filter_types(@[@"txt",@".txt",@"md"],nil) isEqualToString:@"txt;md"]);
    CHECK("empty-extensions",!mw_dialog_filter_types(@[@"",@"."],nil));
    CHECK("abstract-item-unrestricted",!mw_dialog_filter_types(@[@"txt",@"public.item"],nil));
    CHECK("abstract-data-unrestricted",!mw_dialog_filter_types(@[@"txt"],@[[UTType typeWithIdentifier:@"public.data"]]));
    CHECK("abstract-content-unrestricted",!mw_dialog_filter_types(nil,@[[UTType typeWithIdentifier:@"public.content"],jpeg]));
    CHECK("json-extension",[mw_dialog_filter_types(@[@"public.json"],nil) isEqualToString:@"json"]);
    CHECK("legacy-dot-literal",[mw_dialog_filter_types(@[@".unknown"],nil) isEqualToString:@"unknown"]);
    CHECK("no-requested-filter",!mw_dialog_filter_types(nil,nil));
    printf("DIALOG FILTER RESULT checks=%u failures=%u\n",checks,failures);
    return failures?1:0;
}}
