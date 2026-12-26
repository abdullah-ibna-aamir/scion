/* A standalone ordinary AppKit editor workflow, no user input or real documents.
 * The caller supplies a test input file and a fresh output path in its scratch
 * directory. All changes stay inside the fixture's own window and output file. */
#import <Cocoa/Cocoa.h>
#include <stdio.h>
#include <stdlib.h>
#include <math.h>

static NSUInteger paints;
#define CHECK(x) do { if (!(x)) { fprintf(stderr,"FAIL editor line %d: %s\n",__LINE__,#x); return 1; } } while (0)

@interface EditorBackground : NSView @end
@implementation EditorBackground
- (void)drawRect:(NSRect)dirty { ++paints; [[NSColor colorWithCalibratedWhite:0.92 alpha:1] setFill]; NSRectFill(dirty); }
@end

@interface EditorHarness : NSObject
@property(nonatomic,strong) NSWindow *window;
@property(nonatomic,strong) NSTextView *editor;
@property(nonatomic,strong) NSTextField *status;
@property(nonatomic,strong) NSString *outputPath;
@property(nonatomic) BOOL saved;
- (void)save:(id)sender;
- (void)finish:(NSTimer *)timer;
@end
@implementation EditorHarness
- (void)save:(id)sender {
    NSError *error=nil;
    self.saved=[self.editor.string writeToFile:self.outputPath atomically:YES encoding:NSUTF8StringEncoding error:&error];
    self.status.stringValue=self.saved?@"Saved test document":@"Save failed";
}
- (void)finish:(NSTimer *)timer {
    if (!self.saved || paints==0 || !self.window.isVisible) {
        fprintf(stderr,"FAIL editor finish saved=%d paints=%lu visible=%d\n",(int)self.saved,(unsigned long)paints,(int)self.window.isVisible);
        exit(1);
    }
    printf("APPKIT EDITOR OK: text selection, edit, undo/redo, scroll, button action, UTF-8 save, resize, paints=%lu\n",(unsigned long)paints);
    [self.window orderOut:nil];
    exit(37);
}
@end

int main(int argc,char **argv) {
 @autoreleasepool {
    CHECK(argc==3);
    NSString *input=[NSString stringWithUTF8String:argv[1]],*output=[NSString stringWithUTF8String:argv[2]];
    CHECK(input && output && ![input isEqualToString:output]);
    CHECK(![[NSFileManager defaultManager] fileExistsAtPath:output]);
    NSError *error=nil;
    NSString *original=[NSString stringWithContentsOfFile:input encoding:NSUTF8StringEncoding error:&error];
    CHECK(original && [original hasPrefix:@"Scion fixture\n"] && original.length>300);
    [NSApplication sharedApplication];
    EditorHarness *h=[EditorHarness new];
    h.outputPath=output;
    h.window=[[NSWindow alloc] initWithContentRect:NSMakeRect(100,100,640,440)
      styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskResizable
      backing:NSBackingStoreBuffered defer:NO];
    CHECK(h.window);
    h.window.title=@"Scion isolated editor test";
    EditorBackground *root=[[EditorBackground alloc] initWithFrame:NSMakeRect(0,0,640,440)];
    h.window.contentView=root;
    NSScrollView *scroll=[[NSScrollView alloc] initWithFrame:NSMakeRect(16,60,608,364)];
    scroll.hasVerticalScroller=YES;
    scroll.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
    h.editor=[[NSTextView alloc] initWithFrame:NSMakeRect(0,0,608,1800)];
    h.editor.editable=YES; h.editor.selectable=YES; h.editor.verticallyResizable=YES;
    h.editor.font=[NSFont userFixedPitchFontOfSize:14];
    CHECK(!h.editor.allowsUndo && !h.editor.undoManager);
    h.editor.allowsUndo=YES;
    NSUndoManager *undo=h.editor.undoManager;
    CHECK(undo && !undo.canUndo && !undo.canRedo);
    h.editor.string=original;
    scroll.documentView=h.editor;
    [root addSubview:scroll];
    h.status=[NSTextField labelWithString:@"Unsaved test document"];
    h.status.frame=NSMakeRect(16,14,320,30);
    [root addSubview:h.status];
    NSButton *save=[[NSButton alloc] initWithFrame:NSMakeRect(508,10,116,36)];
    save.title=@"Save test copy";save.target=h;save.action=@selector(save:);
    [root addSubview:save];
    CHECK(scroll.documentView==h.editor && scroll.hasVerticalScroller);
    CHECK([h.editor.string isEqualToString:original]);
    h.editor.selectedRange=NSMakeRange(0,5);
    CHECK(h.editor.selectedRange.location==0 && h.editor.selectedRange.length==5);
    [h.editor insertText:@"Scion edited" replacementRange:h.editor.selectedRange];
    CHECK([h.editor.string hasPrefix:@"Scion edited fixture\n"]);
    CHECK(h.editor.selectedRange.location==12 && h.editor.selectedRange.length==0);
    CHECK(undo.canUndo && !undo.canRedo);
    [h.editor undo:nil];
    CHECK([h.editor.string isEqualToString:original]);
    CHECK(h.editor.selectedRange.location==0 && h.editor.selectedRange.length==5 && undo.canRedo);
    [h.editor redo:nil];
    CHECK([h.editor.string hasPrefix:@"Scion edited fixture\n"] && h.editor.selectedRange.location==12 && undo.canUndo && !undo.canRedo);
    h.editor.allowsUndo=NO;
    CHECK(!h.editor.undoManager && !undo.canUndo && !undo.canRedo);
    NSRect initialVisible=scroll.documentVisibleRect;
    [h.editor scrollRangeToVisible:NSMakeRange(h.editor.string.length-1,1)];
    CHECK(scroll.documentVisibleRect.size.height>0 && fabs(scroll.documentVisibleRect.origin.y-initialVisible.origin.y)>1);
    [save performClick:nil];
    CHECK(h.saved && [h.status.stringValue isEqualToString:@"Saved test document"]);
    NSString *copy=[NSString stringWithContentsOfFile:output encoding:NSUTF8StringEncoding error:&error];
    CHECK([copy isEqualToString:h.editor.string] && ![copy isEqualToString:original]);
    [h.window setContentSize:NSMakeSize(680,480)];
    CHECK(fabs(h.window.contentView.frame.size.width-680)<2 && fabs(h.window.contentView.frame.size.height-480)<2);
    [h.window makeKeyAndOrderFront:nil];
    CHECK([h.window makeFirstResponder:h.editor]);
    [root setNeedsDisplay:YES];
    [NSTimer scheduledTimerWithTimeInterval:1.5 target:h selector:@selector(finish:) userInfo:nil repeats:NO];
    [NSApp run];
 }
 return 10;
}
