/* Public AppKit accessibility metadata regression: detached, app-owned
 * synthetic views only. No host accessibility client, window, desktop input,
 * clipboard, external data, or system-wide accessibility queries. */
#import <AppKit/AppKit.h>
#include <stdio.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { fprintf(stderr, "FAIL %d: %s\n", __LINE__, #__VA_ARGS__); return 1; } \
                       printf("PASS %d: %s\n", __LINE__, #__VA_ARGS__); } while (0)

int main(void) {
    @autoreleasepool {
        NSView *custom = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 30)];
        NSView *other = [[NSView alloc] initWithFrame:NSZeroRect];
        CHECK(custom && other && !custom.window && !other.window);
        CHECK(!custom.accessibilityRole && !custom.accessibilitySubrole);
        CHECK(!custom.isAccessibilityElement && custom.isAccessibilityEnabled);
        CHECK(!custom.accessibilityLabel && !custom.accessibilityTitle && !custom.accessibilityValue);
        NSMutableString *role = [NSMutableString stringWithString:@"AXButton"];
        custom.accessibilityRole = role;
        [role appendString:@" different"];
        CHECK([custom.accessibilityRole isEqual:@"AXButton"]);
        custom.accessibilitySubrole = @"AXExampleSubrole";
        CHECK([custom.accessibilitySubrole isEqual:@"AXExampleSubrole"]);
        CHECK(!other.accessibilityRole && !other.accessibilitySubrole);
        custom.accessibilityElement = YES;
        CHECK(custom.isAccessibilityElement && !other.isAccessibilityElement);
        custom.accessibilityEnabled = NO;
        CHECK(!custom.isAccessibilityEnabled && other.isAccessibilityEnabled);
        custom.accessibilityEnabled = YES;
        CHECK(custom.isAccessibilityEnabled);
        NSMutableString *label = [NSMutableString stringWithString:@"Synthetic control"];
        custom.accessibilityLabel = label;
        [label appendString:@" different"];
        CHECK([custom.accessibilityLabel isEqual:@"Synthetic control"]);
        custom.accessibilityTitle = @"Custom title";
        custom.accessibilityIdentifier = @"fixture-id";
        custom.accessibilityHelp = @"Fixture help";
        custom.accessibilityValue = @72;
        CHECK([custom.accessibilityTitle isEqual:@"Custom title"]);
        CHECK([custom.accessibilityIdentifier isEqual:@"fixture-id"]);
        CHECK([custom.accessibilityHelp isEqual:@"Fixture help"]);
        CHECK([custom.accessibilityValue isEqual:@72]);
        custom.accessibilityRole = nil;
        custom.accessibilitySubrole = nil;
        custom.accessibilityValue = nil;
        custom.accessibilityElement = NO;
        CHECK(!custom.accessibilityRole && !custom.accessibilitySubrole && !custom.accessibilityValue);
        CHECK(!custom.isAccessibilityElement);

        NSButton *button = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 100, 30)];
        button.title = @"Save sample";
        CHECK([button.accessibilityRole isEqual:@"AXButton"]);
        CHECK([button.accessibilityTitle isEqual:@"Save sample"]);
        CHECK([button.accessibilityLabel isEqual:@"Save sample"]);
        CHECK(!button.accessibilityValue);
        CHECK(button.isAccessibilityEnabled);
        button.title = @"Reload sample";
        CHECK([button.accessibilityLabel isEqual:@"Reload sample"]);
        CHECK([button.accessibilityTitle isEqual:@"Reload sample"]);
        button.accessibilityTitle = @"Explicit title";
        CHECK([button.accessibilityTitle isEqual:@"Explicit title"]);
        button.accessibilityLabel = @"Explicit label";
        CHECK([button.accessibilityLabel isEqual:@"Explicit label"]);
        button.accessibilityTitle = nil;
        button.accessibilityLabel = nil;
        CHECK([button.accessibilityLabel isEqual:@"Reload sample"]);
        button.accessibilityRole = @"AXLink";
        CHECK([button.accessibilityRole isEqual:@"AXLink"]);
        button.accessibilityRole = nil;
        CHECK([button.accessibilityRole isEqual:@"AXButton"]);
        button.enabled = NO;
        CHECK(!button.isAccessibilityEnabled);
        button.accessibilityEnabled = YES;
        CHECK(!button.isAccessibilityEnabled && !button.isEnabled);
        button.enabled = YES;
        CHECK(button.isAccessibilityEnabled);
        button.accessibilityEnabled = NO;
        CHECK(!button.isAccessibilityEnabled && button.isEnabled);
        button.accessibilityEnabled = YES;

        NSButton *check = [[NSButton alloc] initWithFrame:NSZeroRect];
        [check setButtonType:NSButtonTypeSwitch];
        check.title = @"Example option";
        check.state = NSControlStateValueOff;
        CHECK([check.accessibilityRole isEqual:@"AXCheckBox"]);
        CHECK([check.accessibilityLabel isEqual:@"Example option"]);
        CHECK([check.accessibilityValue integerValue] == NSControlStateValueOff);
        check.state = NSControlStateValueOn;
        CHECK([check.accessibilityValue integerValue] == NSControlStateValueOn);
        check.accessibilityValue = @23;
        CHECK([check.accessibilityValue isEqual:@23]);
        check.accessibilityValue = nil;
        CHECK([check.accessibilityValue integerValue] == NSControlStateValueOn);
        NSButton *radio = [[NSButton alloc] initWithFrame:NSZeroRect];
        [radio setButtonType:NSButtonTypeRadio];
        radio.state = NSControlStateValueOn;
        CHECK([radio.accessibilityRole isEqual:@"AXRadioButton"]);
        CHECK([radio.accessibilityValue integerValue] == NSControlStateValueOn);

        NSTextField *field = [[NSTextField alloc] initWithFrame:NSZeroRect];
        field.placeholderString = @"Example heading";
        field.stringValue = @"Synthetic draft";
        CHECK([field.accessibilityRole isEqual:@"AXTextField"]);
        CHECK([field.accessibilityLabel isEqual:@"Example heading"]);
        CHECK([field.accessibilityValue isEqual:@"Synthetic draft"]);
        field.stringValue = @"Edited draft";
        CHECK([field.accessibilityValue isEqual:@"Edited draft"]);
        field.accessibilityValue = @"Alternative description";
        CHECK([field.accessibilityValue isEqual:@"Alternative description"]);
        field.accessibilityValue = nil;
        CHECK([field.accessibilityValue isEqual:@"Edited draft"]);
        field.enabled = NO;
        CHECK(!field.isAccessibilityEnabled);
        field.enabled = YES;
        field.editable = NO;
        CHECK([field.accessibilityRole isEqual:@"AXStaticText"]);
        CHECK([field.accessibilityValue isEqual:@"Edited draft"]);
        CHECK(!field.accessibilityLabel);

        NSTextView *editor = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)];
        editor.string = @"line one\nline two";
        CHECK([editor.accessibilityRole isEqual:@"AXTextArea"]);
        CHECK([editor.accessibilityValue isEqual:@"line one\nline two"]);
        editor.accessibilityLabel = @"Synthetic editor";
        editor.string = @"revised line";
        CHECK([editor.accessibilityLabel isEqual:@"Synthetic editor"]);
        CHECK([editor.accessibilityValue isEqual:@"revised line"]);
        editor.fieldEditor = YES;
        CHECK(!editor.accessibilityValue);
        editor.fieldEditor = NO;
        CHECK([editor.accessibilityValue isEqual:@"revised line"]);

        NSSlider *slider = [[NSSlider alloc] initWithFrame:NSZeroRect];
        slider.minValue = 0; slider.maxValue = 1; slider.doubleValue = 0.25;
        CHECK([slider.accessibilityRole isEqual:@"AXSlider"]);
        CHECK([slider.accessibilityValue doubleValue] == 0.25);
        slider.doubleValue = 0.75;
        CHECK([slider.accessibilityValue doubleValue] == 0.75);
        CHECK(slider.doubleValue == 0.75);
        CHECK([slider.objectValue isKindOfClass:[NSNumber class]]);
        slider.stringValue = @"0.5";
        CHECK(slider.doubleValue == 0.5);
        CHECK([slider.accessibilityValue doubleValue] == 0.5);
        slider.doubleValue = 0.125;
        CHECK([slider.accessibilityValue doubleValue] == 0.125);
        slider.enabled = NO;
        CHECK(!slider.isAccessibilityEnabled);
        NSProgressIndicator *progress = [[NSProgressIndicator alloc] initWithFrame:NSZeroRect];
        progress.minValue = 0; progress.maxValue = 100; progress.doubleValue = 45;
        progress.indeterminate = NO;
        CHECK([progress.accessibilityRole isEqual:@"AXProgressIndicator"]);
        CHECK([progress.accessibilityValue doubleValue] == 45);
        progress.doubleValue = 80;
        CHECK([progress.accessibilityValue doubleValue] == 80);
        progress.indeterminate = YES;
        CHECK(!progress.accessibilityValue);

        NSPopUpButton *popup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
        [popup addItemsWithTitles:@[@"First", @"Second"]];
        [popup selectItemAtIndex:0];
        CHECK([popup.accessibilityRole isEqual:@"AXPopUpButton"]);
        CHECK([popup.accessibilityValue isEqual:@"First"]);
        [popup selectItemAtIndex:1];
        CHECK([popup.accessibilityValue isEqual:@"Second"]);
        CHECK(!popup.window && !field.window && !editor.window);
        puts("LOCAL ACCESSIBILITY OK");
        return 0;
    }
}
