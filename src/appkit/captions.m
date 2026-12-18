/* MediaAccessibility appearance queries. Darwin uses CFIndex for both
 * domain and behavior. A platform default allows content to override it. */
#import <Cocoa/Cocoa.h>
#import <CoreText/CoreText.h>
extern int scion_caption_settings(int32_t *, unsigned) __attribute__((weak_import));

static unsigned preference(CFIndex domain, CFIndex *behavior, unsigned index, unsigned limit) {
    int32_t record[9] = {0};
    unsigned value = 0;
    if (domain == 1 && scion_caption_settings && scion_caption_settings(record,9) &&
        (unsigned)record[index] <= limit) value = record[index];
    if (behavior) *behavior = value ? 0 : 1;
    return value;
}
static CGColorRef caption_color(CFIndex domain, CFIndex *behavior, unsigned index) {
    // Red, green and blue channels packed into bits 2, 1 and 0.
    static const unsigned rgb[] = {0,7,0,4,2,1,6,5,3};
    unsigned value = preference(domain,behavior,index,8);
    unsigned c = value ? rgb[value] : (index == 0 ? 7 : 0);
    return CGColorCreateGenericRGB(!!(c & 4),!!(c & 2),!!(c & 1),1);
}
static CGFloat opacity(CFIndex domain, CFIndex *behavior, unsigned index, CGFloat fallback) {
    static const CGFloat levels[] = {0,1,.75,.25,0};
    unsigned value = preference(domain,behavior,index,4);
    return value ? levels[value] : fallback;
}
CGColorRef MACaptionAppearanceCopyForegroundColor(CFIndex d, CFIndex *b) { return caption_color(d,b,0); }
CGColorRef MACaptionAppearanceCopyBackgroundColor(CFIndex d, CFIndex *b) { return caption_color(d,b,1); }
CGColorRef MACaptionAppearanceCopyWindowColor(CFIndex d, CFIndex *b) { return caption_color(d,b,2); }
CGFloat MACaptionAppearanceGetForegroundOpacity(CFIndex d, CFIndex *b) { return opacity(d,b,3,1); }
CGFloat MACaptionAppearanceGetBackgroundOpacity(CFIndex d, CFIndex *b) { return opacity(d,b,4,1); }
CGFloat MACaptionAppearanceGetWindowOpacity(CFIndex d, CFIndex *b) { return opacity(d,b,5,0); }
CGFloat MACaptionAppearanceGetWindowRoundedCornerRadius(CFIndex d, CFIndex *b) {
    if (b) *b = 1;
    return 0;
}
CGFloat MACaptionAppearanceGetRelativeCharacterSize(CFIndex d, CFIndex *b) {
    static const CGFloat scale[] = {1,.5,1,1.5,2};
    return scale[preference(d,b,6,4)];
}
CFIndex MACaptionAppearanceGetTextEdgeStyle(CFIndex d, CFIndex *b) { return preference(d,b,8,5); }
CTFontDescriptorRef MACaptionAppearanceCopyFontDescriptorForStyle(CFIndex d, CFIndex *b, CFIndex style) {
    static NSString *const family[] = {@"Segoe UI",@"Courier New",@"Times New Roman",@"Consolas",
                                       @"Arial",@"Comic Sans MS",@"Segoe Script",@"Segoe UI"};
    unsigned choice = preference(d,b,7,7);
    if (!choice && style > 0 && style <= 7) choice = (unsigned)style;
    return CTFontDescriptorCreateWithNameAndSize((CFStringRef)family[choice],0);
}
