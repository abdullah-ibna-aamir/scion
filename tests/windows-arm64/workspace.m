/* Read-only Windows association lookups. No URL or document is opened. */
#import <Cocoa/Cocoa.h>
#include <stdio.h>

@interface NSWorkspace (AssociationTests)
- (NSURL *)URLForApplicationToOpenURL:(NSURL *)url;
- (NSArray<NSURL *> *)URLsForApplicationsToOpenURL:(NSURL *)url;
- (NSURL *)URLForApplicationToOpenContentType:(UTType *)type;
- (NSArray<NSURL *> *)URLsForApplicationsToOpenContentType:(UTType *)type;
@end
extern void mw_workspace_test_dry(void);
extern int mw_workspace_test_last(char *, int);
extern int LSSetDefaultHandlerForURLScheme(const void *, const void *);
extern int LSRegisterURL(const void *, unsigned char);
#define CHECK(x) do { if (!(x)) { fprintf(stderr, "FAIL %d: %s\n", __LINE__, #x); return 1; } } while (0)

int main(void) {
    @autoreleasepool {
        mw_workspace_test_dry();
        CHECK(LSSetDefaultHandlerForURLScheme(NULL, NULL) == -50);
        CHECK(LSSetDefaultHandlerForURLScheme(@"scion-test", @"org.example.Test") == -54);
        CHECK(LSRegisterURL(NULL, 0) == -50);
        CHECK(LSRegisterURL((__bridge const void *)[NSURL fileURLWithPath:@"/tmp/Test.app"], 1) == -4);
        NSWorkspace *ws = NSWorkspace.sharedWorkspace;
        char opened[16];
        CHECK(!mw_workspace_test_last(opened, sizeof opened));
        CHECK(![ws URLForApplicationToOpenURL:nil]);
        CHECK(![ws URLForApplicationToOpenURL:[NSURL URLWithString:@"relative.txt"]]);
        CHECK(![ws URLForApplicationToOpenURL:[NSURL fileURLWithPath:@"/tmp/notafile.txt" isDirectory:YES]]);
        NSArray *bad = @[
            [NSURL URLWithString:@"scion-no-handler-589f3a://test.invalid/"],
            [NSURL fileURLWithPath:@"/tmp/no-extension" isDirectory:NO],
            [NSURL fileURLWithPath:@"/tmp/no.txt;extra" isDirectory:NO],
            [NSURL fileURLWithPath:@"/tmp/no.abcdefghijklmnopqrstuvwxyz123456789" isDirectory:NO]
        ];
        for (NSURL *url in bad) {
            CHECK(![ws URLForApplicationToOpenURL:url]);
            NSArray *choices = [ws URLsForApplicationsToOpenURL:url];
            CHECK(choices && !choices.count);
        }

        NSURL *web = [NSURL URLWithString:@"https://example.invalid/a.txt?ignored=1"];
        NSURL *doc = [NSURL fileURLWithPath:@"/tmp/scion-nonexistent.txt" isDirectory:NO];
        NSURL *browser = [ws URLForApplicationToOpenURL:web];
        NSURL *editor = [ws URLForApplicationToOpenURL:doc];
        // Windows ARM64 desktop test hosts should have one or both defaults.
        CHECK(browser || editor);
        for (NSURL *url in @[web, doc]) {
            NSURL *handler = [ws URLForApplicationToOpenURL:url];
            NSArray *choices = [ws URLsForApplicationsToOpenURL:url];
            CHECK(choices && choices.count == (handler ? 1 : 0));
            if (handler) {
                CHECK(handler.isFileURL && handler.path.isAbsolutePath && !handler.hasDirectoryPath);
                CHECK([choices.firstObject isEqual:handler]);
            }
        }
        if (browser) CHECK([browser isEqual:[ws URLForApplicationToOpenURL:[NSURL URLWithString:@"HTTPS://other.invalid/"]]]);
        if (editor) CHECK([editor isEqual:[ws URLForApplicationToOpenURL:[NSURL fileURLWithPath:@"/tmp/other.TXT" isDirectory:NO]]]);
        UTType *text = [UTType typeWithIdentifier:@"public.plain-text"];
        UTType *folder = [UTType typeWithIdentifier:@"public.folder"];
        CHECK([text.preferredFilenameExtension isEqual:@"txt"]);
        CHECK(![ws URLForApplicationToOpenContentType:folder]);
        CHECK(![ws URLsForApplicationsToOpenContentType:folder].count);
        CHECK(![ws URLForApplicationToOpenContentType:nil]);
        NSURL *app = [ws URLForApplicationToOpenContentType:text];
        CHECK((!app && !editor) || [app isEqual:editor]);
        CHECK([[ws URLsForApplicationsToOpenContentType:text] isEqual:[ws URLsForApplicationsToOpenURL:doc]]);
        CHECK(!mw_workspace_test_last(opened, sizeof opened));
        printf("WORKSPACE OK https=%d txt=%d\n", !!browser, !!editor);
    }
    return 0;
}
