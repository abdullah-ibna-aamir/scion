/* Guided public-API regression for ordinary file-panel type and URL behavior.
 * Refuses unattended launch. Only writes its own freshly generated temp folder.
 * Do not select any file outside that folder, or enter a different Save path. */
#import <AppKit/AppKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <stdio.h>
#include <string.h>

static int checks, failures;
#define CHECK(name, expr) do { BOOL ok = !!(expr); checks++; printf("%s %s\n", ok?"PASS":"FAIL",name); if (!ok) failures++; } while (0)
static BOOL matches(NSURL *url, NSString *path) {
    return url && [url isFileURL] && [url.path.stringByStandardizingPath isEqualToString:path.stringByStandardizingPath];
}
static void step(const char *text) { printf("OPERATOR: %s\n", text); fflush(stdout); }
static void configure(NSSavePanel *panel, NSString *folder, NSString *message) {
    panel.directoryURL = [NSURL fileURLWithPath:folder];
    panel.message = message;
}
int main(int argc, char **argv) {
    if (argc != 2 || strcmp(argv[1], "--guided-dialogs")) {
        fprintf(stderr,"This guided fixture opens genuine dialogs; run only with --guided-dialogs and a test operator.\n"); return 2;
    }
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSFileManager *fm = [NSFileManager defaultManager];
        NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:[@"scion-dialog-" stringByAppendingString:[NSUUID UUID].UUIDString]];
        if (!folder.length || [fm fileExistsAtPath:folder] || ![fm createDirectoryAtPath:folder withIntermediateDirectories:NO attributes:nil error:NULL]) {
            fprintf(stderr,"Cannot create fresh temporary fixture folder\n"); return 3;
        }
        NSString *first = [folder stringByAppendingPathComponent:@"first.txt"];
        NSString *second = [folder stringByAppendingPathComponent:@"second.txt"];
        NSString *excluded = [folder stringByAppendingPathComponent:@"excluded.bin"];
        NSString *child = [folder stringByAppendingPathComponent:@"folder"];
        NSString *jpg = [folder stringByAppendingPathComponent:@"image.jpg"];
        NSString *png = [folder stringByAppendingPathComponent:@"image.png"];
        NSString *saved = [folder stringByAppendingPathComponent:@"saved.txt"];
        NSData *jpegData = [[NSData alloc] initWithBase64EncodedString:@"/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2wBDAQkJCQwLDBgNDRgyIRwhMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/wAARCAACAAIDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwDk6KKK+rPnD//Z" options:0];
        NSData *pngData = [[NSData alloc] initWithBase64EncodedString:@"iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAFklEQVR4nGOUi1/FwMDAxMDAwMDAAAANcgEr3vIjhwAAAABJRU5ErkJggg==" options:0];
        if (![@"first synthetic text\n" writeToFile:first atomically:YES encoding:NSUTF8StringEncoding error:NULL] ||
            ![@"second synthetic text\n" writeToFile:second atomically:YES encoding:NSUTF8StringEncoding error:NULL] ||
            ![[NSData dataWithBytes:"\x01\x02" length:2] writeToFile:excluded atomically:YES] ||
            ![fm createDirectoryAtPath:child withIntermediateDirectories:NO attributes:nil error:NULL] ||
            ![jpegData writeToFile:jpg atomically:YES] || ![pngData writeToFile:png atomically:YES]) {
            fprintf(stderr,"Failed to prepare synthetic fixture files\n"); return 3;
        }
        printf("FIXTURE_FOLDER %s\n", folder.UTF8String);
        NSOpenPanel *open = [NSOpenPanel openPanel];
        configure(open, folder, @"Scion UTI filter test: select first.txt");
        open.prompt = @"Select text";
        open.allowedFileTypes = @[@"public.plain-text"];
        CHECK("open-default-files",open.canChooseFiles && !open.canChooseDirectories && !open.allowsMultipleSelection);
        CHECK("legacy-type-configured",[open.allowedFileTypes isEqualToArray:@[@"public.plain-text"]]);
        step("Check title/prompt and initial text filter; select first.txt in the printed fixture folder only (do not switch to All files).");
        NSModalResponse r = [open runModal];
        CHECK("legacy-uti-open-response",r==NSModalResponseOK);
        CHECK("legacy-uti-open-url",matches(open.URL,first));
        CHECK("single-selection-array",open.URLs.count==1 && matches(open.URLs.firstObject,first));
        if (matches(open.URL,first)) CHECK("first-text-content",[[NSString stringWithContentsOfFile:first encoding:NSUTF8StringEncoding error:NULL] isEqualToString:@"first synthetic text\n"]);
        else return 1;

        /* New content-type property: JPEG aliases and image-family children. */
        open.allowedFileTypes = nil;
        open.allowedContentTypes = @[UTTypeJPEG];
        configure(open,folder,@"Scion JPEG alias test: select image.jpg");
        step("Choose image.jpg using the initial JPEG filter; it must admit the .jpg alias.");
        r=[open runModal]; CHECK("modern-jpeg-alias",r==NSModalResponseOK && matches(open.URL,jpg));
        if (!matches(open.URL,jpg)) return 1;
        open.allowedContentTypes = @[UTTypeImage];
        configure(open,folder,@"Scion image family test: select image.png");
        step("Choose image.png using the initial image family filter, without changing filter.");
        r=[open runModal]; CHECK("modern-image-conformance",r==NSModalResponseOK && matches(open.URL,png));
        if (!matches(open.URL,png)) return 1;

        open.allowedContentTypes = @[UTTypeUTF8PlainText];
        open.allowsMultipleSelection = YES;
        configure(open,folder,@"Scion multiple selection: first.txt and second.txt");
        step("Select exactly first.txt and second.txt using the normal multiple selection UI.");
        r=[open runModal];
        CHECK("multiple-response",r==NSModalResponseOK);
        BOOL gotFirst=NO, gotSecond=NO;
        for (NSURL *url in open.URLs) { gotFirst |= matches(url,first); gotSecond |= matches(url,second); }
        CHECK("multiple-exact-urls",open.URLs.count==2 && gotFirst && gotSecond);
        configure(open,folder,@"Scion cancel test: press Cancel");
        step("Cancel without selecting anything.");
        r=[open runModal];
        CHECK("open-cancel-response",r==NSModalResponseCancel);
        CHECK("cancel-clears-open-results",open.URL==nil && open.URLs.count==0);

        NSSavePanel *save=[NSSavePanel savePanel];
        configure(save,folder,@"Scion Save UTI test: accept proposed name unchanged");
        save.prompt=@"Save fixture";
        save.nameFieldStringValue=@"saved"; save.allowedFileTypes=@[@"public.plain-text"];
        CHECK("save-name-property",[save.nameFieldStringValue isEqualToString:@"saved"]);
        CHECK("save-legacy-type",[save.allowedFileTypes isEqualToArray:@[@"public.plain-text"]]);
        step("Accept proposed name 'saved' unchanged in the printed folder; the panel must append .txt, not .public.plain-text.");
        r=[save runModal];
        CHECK("save-response",r==NSModalResponseOK);
        CHECK("save-default-uti-extension",matches(save.URL,saved));
        /* Do not touch any selection outside the exact freshly generated fixture path. */
        if (!matches(save.URL,saved) || [fm fileExistsAtPath:saved]) return 1;
        NSString *payload=@"Scion synthetic saved content\n";
        CHECK("save-exact-confined-file",[payload writeToFile:saved atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
        CHECK("save-roundtrip-content",[[NSString stringWithContentsOfFile:saved encoding:NSUTF8StringEncoding error:NULL] isEqualToString:payload]);
        configure(save,folder,@"Scion Save completion: press Cancel");
        step("Cancel the Save dialog this time (no file write).");
        __block NSInteger called=0; __block NSModalResponse result=-1;
        [save beginWithCompletionHandler:^(NSModalResponse response){ called++; result=response; }];
        CHECK("completion-not-inline",called==0);
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.25]];
        CHECK("completion-cancel-once",called==1 && result==NSModalResponseCancel && save.URL==nil);
        CHECK("prior-save-unchanged",[[NSString stringWithContentsOfFile:saved encoding:NSUTF8StringEncoding error:NULL] isEqualToString:payload]);

        open.allowedContentTypes=nil; open.allowsMultipleSelection=NO; open.canChooseFiles=NO; open.canChooseDirectories=YES;
        configure(open,folder,@"Scion folder selection: choose folder");
        step("Select the synthetic child directory named 'folder' using the normal directory chooser; do not leave the printed directory.");
        r=[open runModal];
        CHECK("folder-selection",r==NSModalResponseOK && matches(open.URL,child));
        CHECK("folder-selection-array",open.URLs.count==1 && matches(open.URLs.firstObject,child));
        printf("DIALOG_FILE_TYPES_RESULT checks=%d failures=%d\n",checks,failures);
        /* Leave only the self-contained synthetic directory for optional inspection. */
        return failures ? 1 : 0;
    }
}
