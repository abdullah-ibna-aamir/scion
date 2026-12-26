/* Public Foundation editor workflow. Only touches this fixture's own fresh
 * temporary workspace; no external files, services, or application state. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <unistd.h>
#define CHECK(...) do { if (!(__VA_ARGS__)) { fprintf(stderr, "Foundation workspace line %d: %s\n", __LINE__, #__VA_ARGS__); return NO; } } while (0)

static BOOL putsFile(NSURL *u, NSString *s) {
    return [[s dataUsingEncoding:NSUTF8StringEncoding] writeToURL:u options:NSDataWritingAtomic error:NULL];
}
static BOOL equal(NSString *a, NSString *b) { return [a isEqualToString:b]; }
static NSSet *urlNames(NSArray *urls) {
    NSMutableSet *out = [NSMutableSet set];
    for (NSURL *u in urls) [out addObject:u.lastPathComponent];
    return out;
}

static BOOL verifyWorkspace(NSURL *root) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSError *error = nil;
    NSURL *project = [root URLByAppendingPathComponent:@"project space" isDirectory:YES];
    NSURL *empty = [project URLByAppendingPathComponent:@"empty folder" isDirectory:YES];
    NSURL *hidden = [project URLByAppendingPathComponent:@".cache" isDirectory:YES];
    CHECK([fm createDirectoryAtURL:empty withIntermediateDirectories:YES attributes:nil error:&error]);
    CHECK([fm createDirectoryAtURL:hidden withIntermediateDirectories:NO attributes:nil error:&error]);
    CHECK([[fm contentsOfDirectoryAtURL:empty includingPropertiesForKeys:nil options:0 error:&error] count] == 0);
    CHECK([fm contentsOfDirectoryAtURL:empty includingPropertiesForKeys:nil options:0 error:&error] != nil);
    CHECK(putsFile([hidden URLByAppendingPathComponent:@"generated.txt"], @"ignored"));
    NSString *name = @"résumé #1%.txt", *original = @"draft: café", *edited = @"saved: café\nsecond line";
    NSURL *file = [NSURL fileURLWithPath:name isDirectory:NO relativeToURL:project];
    CHECK(file.isFileURL && [file.baseURL.path isEqual:project.path] && equal(file.relativePath, name));
    CHECK(equal(file.path, [project.path stringByAppendingPathComponent:name]));
    CHECK(equal(file.pathExtension, @"txt") && equal(file.lastPathComponent, name));
    CHECK([file.relativeString rangeOfString:@"%20"].location != NSNotFound &&
          [file.relativeString rangeOfString:@"%23"].location != NSNotFound &&
          [file.relativeString rangeOfString:@"%25"].location != NSNotFound);
    CHECK(putsFile(file, original));
    NSURL *fromString = [NSURL URLWithString:file.absoluteString];
    NSURL *fromData = [NSURL URLWithDataRepresentation:file.dataRepresentation relativeToURL:project];
    CHECK(equal(fromString.path, file.path) && equal(fromData.path, file.path));
    CHECK(equal([NSString stringWithContentsOfURL:fromData encoding:NSUTF8StringEncoding error:&error], original));

    NSURL *inferredEmpty = [NSURL fileURLWithPath:@"empty folder" relativeToURL:file];
    CHECK(inferredEmpty.hasDirectoryPath && equal(inferredEmpty.path, empty.path));
    CHECK(equal([[file URLByDeletingPathExtension] URLByAppendingPathExtension:@"txt"].path, file.path));
    CHECK(equal(file.URLByDeletingLastPathComponent.path, project.path));

    NSDictionary *attrs = [fm attributesOfItemAtPath:file.path error:&error];
    unsigned long long len = [[original dataUsingEncoding:NSUTF8StringEncoding] length];
    CHECK([attrs[NSFileSize] unsignedLongLongValue] == len);
    CHECK(equal(attrs[NSFileType], NSFileTypeRegular) && [attrs[NSFileReferenceCount] unsignedIntValue] >= 1);
    CHECK([attrs[NSFileCreationDate] isKindOfClass:[NSDate class]]);
    NSArray *keys = @[NSURLNameKey, NSURLIsDirectoryKey, NSURLIsRegularFileKey, NSURLFileSizeKey,
                      NSURLCreationDateKey, NSURLContentModificationDateKey, NSURLLinkCountKey];
    NSDictionary *metadata = [file resourceValuesForKeys:keys error:&error];
    CHECK(equal(metadata[NSURLNameKey], name) && [metadata[NSURLFileSizeKey] unsignedLongLongValue] == len);
    CHECK(![metadata[NSURLIsDirectoryKey] boolValue] && [metadata[NSURLIsRegularFileKey] boolValue]);
    CHECK([metadata[NSURLCreationDateKey] isEqual:attrs[NSFileCreationDate]]);
    CHECK([metadata[NSURLContentModificationDateKey] isEqual:attrs[NSFileModificationDate]]);
    CHECK([metadata[NSURLLinkCountKey] isEqual:attrs[NSFileReferenceCount]]);

    NSArray *listed = [fm contentsOfDirectoryAtURL:project includingPropertiesForKeys:keys options:NSDirectoryEnumerationSkipsHiddenFiles | NSDirectoryEnumerationProducesRelativePathURLs error:&error];
    CHECK([listed count] == 2 && [urlNames(listed) isEqualToSet:[NSSet setWithArray:@[name, @"empty folder"]]]);
    for (NSURL *u in listed) {
        CHECK(equal(u.baseURL.path, project.path) && equal(u.relativePath, u.lastPathComponent));
        CHECK([fm fileExistsAtPath:u.path]);
    }
    NSDirectoryEnumerator *paths = [fm enumeratorAtPath:root.path];
    NSMutableSet *all = [NSMutableSet set];
    NSString *p;
    while ((p = [paths nextObject])) [all addObject:p];
    NSSet *expected = [NSSet setWithArray:@[@"project space", @"project space/empty folder", @"project space/.cache",
                                            @"project space/.cache/generated.txt", [@"project space" stringByAppendingPathComponent:name]]];
    CHECK([all isEqualToSet:expected]);

    NSDirectoryEnumerator *urls = [fm enumeratorAtURL:root includingPropertiesForKeys:keys
        options:NSDirectoryEnumerationSkipsHiddenFiles | NSDirectoryEnumerationProducesRelativePathURLs errorHandler:nil];
    NSMutableSet *visible = [NSMutableSet set];
    NSURL *u;
    while ((u = [urls nextObject])) {
        CHECK(equal(u.baseURL.path, root.path));
        [visible addObject:u.relativePath];
        CHECK(urls.level == [u.relativePath pathComponents].count);
        if (equal(u.path, empty.path)) {
            CHECK([urls.fileAttributes[NSFileType] isEqual:NSFileTypeDirectory]);
            [urls skipDescendants];
            CHECK([urls.fileAttributes[NSFileType] isEqual:NSFileTypeDirectory]); // skip does not discard current item
        }
    }
    CHECK([visible isEqualToSet:[NSSet setWithArray:@[@"project space", @"project space/empty folder",
                              [@"project space" stringByAppendingPathComponent:name]]]]);
    NSDirectoryEnumerator *shallow = [fm enumeratorAtURL:root includingPropertiesForKeys:nil
        options:NSDirectoryEnumerationSkipsSubdirectoryDescendants errorHandler:nil];
    CHECK(equal([[shallow nextObject] path], project.path) && shallow.level == 1 && [shallow nextObject] == nil);

    CHECK(putsFile(file, edited));
    CHECK(equal([NSString stringWithContentsOfURL:fromString encoding:NSUTF8StringEncoding error:&error], edited));
    len = [[edited dataUsingEncoding:NSUTF8StringEncoding] length];
    CHECK([[[fm attributesOfItemAtPath:file.path error:&error] objectForKey:NSFileSize] unsignedLongLongValue] == len);
    NSURL *copy = [project URLByAppendingPathComponent:@"draft copy.txt"];
    NSURL *moved = [project URLByAppendingPathComponent:@"renamed text.txt"];
    CHECK([fm copyItemAtURL:file toURL:copy error:&error]);
    CHECK([fm moveItemAtURL:copy toURL:moved error:&error] && ![fm fileExistsAtPath:copy.path]);
    CHECK(equal([NSString stringWithContentsOfURL:moved encoding:NSUTF8StringEncoding error:&error], edited));
    CHECK([fm removeItemAtURL:moved error:&error] && ![fm fileExistsAtPath:moved.path]);

    NSURL *missing = [root URLByAppendingPathComponent:@"missing folder" isDirectory:YES];
    __block NSUInteger calls = 0; __block BOOL correct = YES;
    NSDirectoryEnumerator *absent = [fm enumeratorAtURL:missing includingPropertiesForKeys:nil options:0 errorHandler:^BOOL(NSURL *bad, NSError *failure) {
        ++calls; correct &= equal(bad.path, missing.path) && failure != nil; return NO;
    }];
    CHECK([absent nextObject] == nil && calls == 1 && correct);
    CHECK([absent nextObject] == nil && calls == 1);
    error = nil;
    CHECK([fm contentsOfDirectoryAtURL:missing includingPropertiesForKeys:nil options:0 error:&error] == nil && error != nil);

    NSURL *transient = [root URLByAppendingPathComponent:@"transient" isDirectory:YES];
    NSURL *gone = [transient URLByAppendingPathComponent:@"gone" isDirectory:YES];
    NSURL *stay = [transient URLByAppendingPathComponent:@"stay.txt"];
    CHECK([fm createDirectoryAtURL:gone withIntermediateDirectories:YES attributes:nil error:&error]);
    CHECK(putsFile(stay, @"keep"));
    calls = 0; correct = YES;
    NSDirectoryEnumerator *changing = [fm enumeratorAtURL:transient includingPropertiesForKeys:nil options:0 errorHandler:^BOOL(NSURL *bad, NSError *failure) {
        ++calls; correct &= equal(bad.path, gone.path) && failure != nil; return YES;
    }];
    BOOL sawGone = NO, sawStay = NO;
    while ((u = [changing nextObject])) {
        if (equal(u.path, gone.path)) { sawGone = YES; CHECK([fm removeItemAtURL:gone error:&error]); }
        else if (equal(u.path, stay.path)) sawStay = YES;
        else CHECK(NO);
    }
    CHECK(sawGone && sawStay && calls == 1 && correct);
    return YES;
}

int main(void) {
    @autoreleasepool {
        char directory[] = "/tmp/scion-foundation-workspace-XXXXXX";
        if (!mkdtemp(directory)) { perror("mkdtemp"); return 1; }
        NSURL *root = [NSURL fileURLWithPath:[NSString stringWithUTF8String:directory] isDirectory:YES];
        BOOL ok = verifyWorkspace(root);
        if (![[NSFileManager defaultManager] removeItemAtURL:root error:NULL]) {
            fprintf(stderr, "Foundation workspace cleanup failed\n"); ok = NO;
        }
        if (!ok) return 1;
        puts("FOUNDATION WORKSPACE OK: relative Unicode URLs, empty and recursive directories, metadata, save/reopen, changes and cleanup");
        return 0;
    }
}
