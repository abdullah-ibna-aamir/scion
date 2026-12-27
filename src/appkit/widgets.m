/* widgets.m — the rest of AppKit: colors, fonts, appearance, pasteboard, alerts, panels, controllers, Auto Layout objects
 * and the controls (drawn and interactive). Stack and grid views lay out their subviews; constraints are solved in layout.m. */
#import "internal.h"
#include <string.h>
#include <stdlib.h>

/* ======================================================================= NSColorSpace, NSColor */
extern const CFStringRef kCGColorSpaceExtendedSRGB;
@implementation NSColorSpace { CGColorSpaceRef _space; }
#define CS(name) + (NSColorSpace *)name { static NSColorSpace *s; if (!s) s = [[NSColorSpace alloc] init]; return s; }
CS(sRGBColorSpace) CS(genericRGBColorSpace) CS(deviceRGBColorSpace) CS(displayP3ColorSpace) CS(extendedSRGBColorSpace)
CS(deviceGrayColorSpace) CS(genericGrayColorSpace)
#undef CS
- (void)dealloc { CGColorSpaceRelease(_space); [super dealloc]; }
- (CGColorSpaceRef)CGColorSpace {
    @synchronized(self) {
        if (!_space) {
            if (self == [NSColorSpace deviceGrayColorSpace]) _space = CGColorSpaceCreateDeviceGray();
            else if (self == [NSColorSpace deviceRGBColorSpace]) _space = CGColorSpaceCreateDeviceRGB();
            else if (self == [NSColorSpace genericGrayColorSpace]) _space = CGColorSpaceCreateWithName(kCGColorSpaceGenericGray);
            else if (self == [NSColorSpace genericRGBColorSpace]) _space = CGColorSpaceCreateWithName(kCGColorSpaceGenericRGB);
            else if (self == [NSColorSpace displayP3ColorSpace]) _space = CGColorSpaceCreateWithName(kCGColorSpaceDisplayP3);
            else if (self == [NSColorSpace extendedSRGBColorSpace]) _space = CGColorSpaceCreateWithName(kCGColorSpaceExtendedSRGB);
            else _space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        }
        return _space; /* borrowed for the lifetime of the NSColorSpace */
    }
}
- (NSInteger)numberOfColorComponents { return (NSInteger)CGColorSpaceGetNumberOfComponents(self.CGColorSpace); }
- (NSInteger)colorSpaceModel { return [self numberOfColorComponents] == 1 ? 0 : 1; }
- (NSString *)localizedName {
    if (self == [NSColorSpace deviceGrayColorSpace]) return @"Device Gray";
    if (self == [NSColorSpace genericGrayColorSpace]) return @"Generic Gray";
    if (self == [NSColorSpace deviceRGBColorSpace]) return @"Device RGB";
    if (self == [NSColorSpace genericRGBColorSpace]) return @"Generic RGB";
    if (self == [NSColorSpace displayP3ColorSpace]) return @"Display P3";
    if (self == [NSColorSpace extendedSRGBColorSpace]) return @"Extended sRGB";
    return @"sRGB IEC61966-2.1";
}
@end

/* a color of the system's, or of an asset catalog, has a light and a dark variant: the appearance being drawn picks (K) */
@interface NSColor () { @public CGFloat _c[4], _d[4]; BOOL _dyn; NSColor *(^_provider)(NSAppearance *); CGColorRef _cg, _cgd; } @end
BOOL mw_dark(void) { return [[NSAppearance currentAppearance].name rangeOfString:@"Dark"].location != NSNotFound; }
static NSColor *of_provider(NSColor *c) { return c->_provider([NSAppearance currentAppearance]); }
static const CGFloat *K(NSColor *c) { while (c->_provider) c = of_provider(c); return c->_dyn && mw_dark() ? c->_d : c->_c; }
NSColor *mw_dynamic_color(const CGFloat *light, const CGFloat *dark) {
    NSColor *c = [[[NSColor alloc] init] autorelease]; memcpy(c->_c, light, sizeof c->_c); memcpy(c->_d, dark, sizeof c->_d); c->_dyn = YES; return c;
}
@implementation NSColor
static NSColor *rgba(CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    NSColor *c = [[[NSColor alloc] init] autorelease];
    c->_c[0] = r; c->_c[1] = g; c->_c[2] = b; c->_c[3] = a;
    return c;
}
- (void)dealloc { if (_cg) CGColorRelease(_cg); if (_cgd) CGColorRelease(_cgd); [_provider release]; [super dealloc]; }
- (id)copyWithZone:(NSZone *)z { return [self retain]; }
+ (NSColor *)colorWithRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a { return rgba(r, g, b, a); }
+ (NSColor *)colorWithSRGBRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a { return rgba(r, g, b, a); }
+ (NSColor *)colorWithCalibratedRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a { return rgba(r, g, b, a); }
+ (NSColor *)colorWithDeviceRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a { return rgba(r, g, b, a); }
+ (NSColor *)colorWithDisplayP3Red:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a { return rgba(r, g, b, a); }
+ (NSColor *)colorWithWhite:(CGFloat)w alpha:(CGFloat)a { return rgba(w, w, w, a); }
+ (NSColor *)colorWithCalibratedWhite:(CGFloat)w alpha:(CGFloat)a { return rgba(w, w, w, a); }
+ (NSColor *)colorWithDeviceWhite:(CGFloat)w alpha:(CGFloat)a { return rgba(w, w, w, a); }
+ (NSColor *)colorWithGenericGamma22White:(CGFloat)w alpha:(CGFloat)a { return rgba(w, w, w, a); }
+ (NSColor *)colorWithHue:(CGFloat)h saturation:(CGFloat)s brightness:(CGFloat)v alpha:(CGFloat)a {
    h = fmod(h, 1) * 6; int i = (int)h; CGFloat f = h - i, p = v * (1 - s), q = v * (1 - s * f), t = v * (1 - s * (1 - f));
    switch (i) { case 0: return rgba(v, t, p, a); case 1: return rgba(q, v, p, a); case 2: return rgba(p, v, t, a);
                 case 3: return rgba(p, q, v, a); case 4: return rgba(t, p, v, a); default: return rgba(v, p, q, a); }
}
+ (NSColor *)colorWithCGColor:(CGColorRef)c {
    const CGFloat *k = CGColorGetComponents(c);
    size_t n = CGColorGetNumberOfComponents(c);
    return n >= 4 ? rgba(k[0], k[1], k[2], k[3]) : n == 2 ? rgba(k[0], k[0], k[0], k[1]) : rgba(0, 0, 0, 1);
}
+ (NSColor *)colorWithName:(NSString *)n dynamicProvider:(NSColor * (^)(NSAppearance *))p { NSColor *c = [[[NSColor alloc] init] autorelease]; c->_provider = [p copy]; return c; }
+ (NSColor *)colorWithPatternImage:(NSImage *)i { return rgba(0.5, 0.5, 0.5, 1); }
#define C(name, r, g, b, a) + (NSColor *)name { return rgba(r, g, b, a); }
C(blackColor, 0, 0, 0, 1) C(whiteColor, 1, 1, 1, 1) C(clearColor, 0, 0, 0, 0) C(redColor, 1, 0, 0, 1) C(greenColor, 0, 1, 0, 1)
C(blueColor, 0, 0, 1, 1) C(yellowColor, 1, 1, 0, 1) C(orangeColor, 1, 0.5, 0, 1) C(purpleColor, 0.5, 0, 0.5, 1) C(brownColor, 0.6, 0.4, 0.2, 1)
C(cyanColor, 0, 1, 1, 1) C(magentaColor, 1, 0, 1, 1) C(grayColor, 0.5, 0.5, 0.5, 1) C(lightGrayColor, 2 / 3., 2 / 3., 2 / 3., 1)
C(darkGrayColor, 1 / 3., 1 / 3., 1 / 3., 1)
/* system colors: light, dark */
#define D(name, ...) + (NSColor *)name { static const CGFloat v[2][4] = {__VA_ARGS__}; return mw_dynamic_color(v[0], v[1]); }
D(systemRedColor, {1, 0.231, 0.188, 1}, {1, 0.271, 0.227, 1})
D(systemGreenColor, {0.157, 0.804, 0.255, 1}, {0.196, 0.843, 0.294, 1})
D(systemBlueColor, {0, 0.478, 1, 1}, {0.039, 0.518, 1, 1})
D(systemOrangeColor, {1, 0.584, 0, 1}, {1, 0.624, 0.039, 1})
D(systemYellowColor, {1, 0.8, 0, 1}, {1, 0.839, 0.039, 1})
D(systemPinkColor, {1, 0.176, 0.333, 1}, {1, 0.216, 0.373, 1})
D(systemPurpleColor, {0.686, 0.322, 0.871, 1}, {0.749, 0.353, 0.949, 1})
D(systemTealColor, {0.349, 0.678, 0.769, 1}, {0.353, 0.784, 0.98, 1})
D(systemIndigoColor, {0.345, 0.337, 0.839, 1}, {0.369, 0.361, 0.902, 1})
D(systemBrownColor, {0.635, 0.518, 0.369, 1}, {0.675, 0.557, 0.408, 1})
D(systemGrayColor, {0.557, 0.557, 0.576, 1}, {0.596, 0.596, 0.616, 1})
D(systemMintColor, {0, 0.78, 0.745, 1}, {0.4, 0.831, 0.812, 1})
D(systemCyanColor, {0.333, 0.745, 0.941, 1}, {0.392, 0.824, 1, 1})
D(labelColor, {0, 0, 0, 0.85}, {1, 1, 1, 0.85})
D(secondaryLabelColor, {0, 0, 0, 0.5}, {1, 1, 1, 0.55})
D(tertiaryLabelColor, {0, 0, 0, 0.26}, {1, 1, 1, 0.25})
D(quaternaryLabelColor, {0, 0, 0, 0.1}, {1, 1, 1, 0.1})
D(textColor, {0, 0, 0, 1}, {1, 1, 1, 1})
D(textBackgroundColor, {1, 1, 1, 1}, {0.118, 0.118, 0.118, 1})
D(windowBackgroundColor, {0.925, 0.925, 0.925, 1}, {0.196, 0.196, 0.196, 1})
D(controlColor, {1, 1, 1, 1}, {1, 1, 1, 0.25})
D(controlBackgroundColor, {1, 1, 1, 1}, {0.118, 0.118, 0.118, 1})
D(controlTextColor, {0, 0, 0, 0.85}, {1, 1, 1, 0.85})
D(disabledControlTextColor, {0, 0, 0, 0.25}, {1, 1, 1, 0.25})
D(controlAccentColor, {0, 0.478, 1, 1}, {0.039, 0.518, 1, 1})
D(selectedControlColor, {0.702, 0.843, 1, 1}, {0, 0.345, 0.816, 1})
D(selectedTextBackgroundColor, {0.702, 0.843, 1, 1}, {0.247, 0.388, 0.545, 1})
D(separatorColor, {0, 0, 0, 0.1}, {1, 1, 1, 0.1})
D(gridColor, {0.902, 0.902, 0.902, 1}, {0.102, 0.102, 0.102, 1})
D(linkColor, {0, 0.408, 0.855, 1}, {0.255, 0.612, 1, 1})
D(placeholderTextColor, {0, 0, 0, 0.25}, {1, 1, 1, 0.25})
D(underPageBackgroundColor, {0.588, 0.588, 0.588, 0.9}, {0.157, 0.157, 0.157, 1})
D(unemphasizedSelectedContentBackgroundColor, {0.863, 0.863, 0.863, 1}, {0.275, 0.275, 0.275, 1})
D(selectedContentBackgroundColor, {0, 0.388, 0.882, 1}, {0, 0.345, 0.816, 1})
D(keyboardFocusIndicatorColor, {0, 0.404, 0.957, 0.5}, {0.102, 0.663, 1, 0.5})
D(headerTextColor, {0, 0, 0, 0.85}, {1, 1, 1, 1})
D(shadowColor, {0, 0, 0, 1}, {0, 0, 0, 1})
D(highlightColor, {1, 1, 1, 1}, {0.706, 0.706, 0.706, 1})
D(windowFrameTextColor, {0, 0, 0, 0.85}, {1, 1, 1, 0.85})
D(alternateSelectedControlTextColor, {1, 1, 1, 1}, {1, 1, 1, 1})
D(selectedMenuItemTextColor, {1, 1, 1, 1}, {1, 1, 1, 1})
D(findHighlightColor, {1, 1, 0, 1}, {1, 1, 0, 1})
#undef D
#undef C
+ (NSColor *)colorWithCatalogName:(NSString *)catalog colorName:(NSString *)name {
    if (![catalog isEqualToString:@"System"] || ![name length]) return nil;
    NSString *key = [name hasSuffix:@"Color"] ? name : [name stringByAppendingString:@"Color"];
    if ([key rangeOfString:@":"].location != NSNotFound) return nil;
    SEL getter = NSSelectorFromString(key);
    if (![NSColor respondsToSelector:getter]) return nil;
    id color = [NSColor performSelector:getter];
    return [color isKindOfClass:[NSColor class]] ? color : nil;
}
- (CGFloat)redComponent { return K(self)[0]; }
- (CGFloat)greenComponent { return K(self)[1]; }
- (CGFloat)blueComponent { return K(self)[2]; }
- (CGFloat)alphaComponent { return K(self)[3]; }
- (CGFloat)whiteComponent { return (K(self)[0] + K(self)[1] + K(self)[2]) / 3; }
- (void)getHue:(CGFloat *)h saturation:(CGFloat *)s brightness:(CGFloat *)b alpha:(CGFloat *)a {
    CGFloat mx = fmax(K(self)[0], fmax(K(self)[1], K(self)[2])), mn = fmin(K(self)[0], fmin(K(self)[1], K(self)[2])), d = mx - mn, hh = 0;
    if (d > 0) hh = mx == K(self)[0] ? fmod((K(self)[1] - K(self)[2]) / d, 6) : mx == K(self)[1] ? (K(self)[2] - K(self)[0]) / d + 2 : (K(self)[0] - K(self)[1]) / d + 4;
    if (h) *h = hh < 0 ? hh / 6 + 1 : hh / 6;
    if (s) *s = mx > 0 ? d / mx : 0;
    if (b) *b = mx;
    if (a) *a = K(self)[3];
}
- (CGFloat)hueComponent { CGFloat h; [self getHue:&h saturation:0 brightness:0 alpha:0]; return h; }
- (CGFloat)saturationComponent { CGFloat s; [self getHue:0 saturation:&s brightness:0 alpha:0]; return s; }
- (CGFloat)brightnessComponent { CGFloat b; [self getHue:0 saturation:0 brightness:&b alpha:0]; return b; }
- (CGColorRef)CGColor {
    if (_provider) return of_provider(self).CGColor;
    CGColorRef *g = _dyn && mw_dark() ? &_cgd : &_cg; const CGFloat *k = K(self);
    if (!*g) *g = CGColorCreateSRGB(k[0], k[1], k[2], k[3]);
    return *g;
}
- (NSColorSpace *)colorSpace { return [NSColorSpace sRGBColorSpace]; }
- (NSInteger)numberOfComponents { return 4; }
- (void)getRed:(CGFloat *)r green:(CGFloat *)g blue:(CGFloat *)b alpha:(CGFloat *)a { if (r) *r = K(self)[0]; if (g) *g = K(self)[1]; if (b) *b = K(self)[2]; if (a) *a = K(self)[3]; }
- (void)getComponents:(CGFloat *)c { memcpy(c, K(self), sizeof _c); }
- (NSColor *)colorWithAlphaComponent:(CGFloat)a {
    if (_provider) { NSColor *(^p)(NSAppearance *) = _provider; return [NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *x) { return [p(x) colorWithAlphaComponent:a]; }]; }
    if (!_dyn) return rgba(_c[0], _c[1], _c[2], a);
    NSColor *c = mw_dynamic_color(_c, _d); c->_c[3] = c->_d[3] = a; return c;
}
- (NSColor *)colorUsingColorSpace:(NSColorSpace *)s { const CGFloat *k = K(self); return _dyn || _provider ? rgba(k[0], k[1], k[2], k[3]) : self; }
- (NSColor *)colorUsingColorSpaceName:(NSString *)n { return [self colorUsingColorSpace:nil]; }
- (NSColor *)blendedColorWithFraction:(CGFloat)f ofColor:(NSColor *)o {
    return rgba(K(self)[0] + (K(o)[0] - K(self)[0]) * f, K(self)[1] + (K(o)[1] - K(self)[1]) * f, K(self)[2] + (K(o)[2] - K(self)[2]) * f, K(self)[3] + (K(o)[3] - K(self)[3]) * f);
}
- (NSColor *)highlightWithLevel:(CGFloat)l { return [self blendedColorWithFraction:(l<0?0:l>1?1:l) ofColor:[NSColor highlightColor]]; }
- (NSColor *)shadowWithLevel:(CGFloat)l { return [self blendedColorWithFraction:(l<0?0:l>1?1:l) ofColor:[NSColor shadowColor]]; }
- (BOOL)isEqual:(id)o {
    if (o == self) return YES;
    NSColor *x = o; if (![o isKindOfClass:[NSColor class]] || _dyn != x->_dyn || _provider || x->_provider) return NO;
    return !memcmp(_c, x->_c, sizeof _c) && (!_dyn || !memcmp(_d, x->_d, sizeof _d));
}
- (NSUInteger)hash { return (NSUInteger)(_c[0] * 255) << 24 | (NSUInteger)(_c[1] * 255) << 16 | (NSUInteger)(_c[2] * 255) << 8 | (NSUInteger)(_c[3] * 255); }
- (NSString *)description { return [NSString stringWithFormat:@"sRGB %g %g %g %g", K(self)[0], K(self)[1], K(self)[2], K(self)[3]]; }
- (void)set { CGContextRef c = mw_cg(); CGContextSetRGBFillColor(c, K(self)[0], K(self)[1], K(self)[2], K(self)[3]); CGContextSetRGBStrokeColor(c, K(self)[0], K(self)[1], K(self)[2], K(self)[3]); }
- (void)setFill { CGContextSetRGBFillColor(mw_cg(), K(self)[0], K(self)[1], K(self)[2], K(self)[3]); }
- (void)setStroke { CGContextSetRGBStrokeColor(mw_cg(), K(self)[0], K(self)[1], K(self)[2], K(self)[3]); }
@end

/* ======================================================================= fonts */
/* a font descriptor is its attributes (a CTFontDescriptorRef too): name or family, size, traits */
NSFontDescriptorAttributeName const NSFontNameAttribute = @"NSFontNameAttribute", NSFontFamilyAttribute = @"NSFontFamilyAttribute",
    NSFontSizeAttribute = @"NSFontSizeAttribute", NSFontFaceAttribute = @"NSFontFaceAttribute", NSFontVisibleNameAttribute = @"NSFontVisibleNameAttribute",
    NSFontTraitsAttribute = @"NSCTFontTraitsAttribute", NSFontMatrixAttribute = @"NSFontMatrixAttribute",
    NSFontFixedAdvanceAttribute = @"NSCTFontFixedAdvanceAttribute";
NSFontDescriptorTraitKey const NSFontSymbolicTrait = @"NSCTFontSymbolicTrait", NSFontWeightTrait = @"NSCTFontWeightTrait",
    NSFontWidthTrait = @"NSCTFontProportionTrait", NSFontSlantTrait = @"NSCTFontSlantTrait";
@implementation NSFontDescriptor { NSDictionary *_attrs; }
+ (NSFontDescriptor *)fontDescriptorWithFontAttributes:(NSDictionary *)a { NSFontDescriptor *d = [[[self alloc] init] autorelease]; d->_attrs = [a ?: @{} copy]; return d; }
+ (NSFontDescriptor *)fontDescriptorWithName:(NSString *)n size:(CGFloat)s { return [self fontDescriptorWithFontAttributes:@{NSFontNameAttribute: n ?: @"Helvetica", NSFontSizeAttribute: @(s)}]; }
- (instancetype)initWithFontAttributes:(NSDictionary *)a { if ((self = [super init])) _attrs = [a ?: @{} copy]; return self; }
- (void)dealloc { [_attrs release]; [super dealloc]; }
- (id)copyWithZone:(NSZone *)z { return [self retain]; }
- (NSDictionary *)fontAttributes { return _attrs ?: @{}; }
- (id)objectForKey:(NSString *)k { return _attrs[k]; }
- (CGFloat)pointSize { return [_attrs[NSFontSizeAttribute] doubleValue]; }
- (NSString *)postscriptName { return _attrs[NSFontNameAttribute]; }
- (uint32_t)symbolicTraits {
    uint32_t t = [_attrs[NSFontTraitsAttribute][NSFontSymbolicTrait] unsignedIntValue];
    NSString *n = _attrs[NSFontNameAttribute];
    if ([n rangeOfString:@"Bold"].location != NSNotFound) t |= 2;
    if ([n rangeOfString:@"Italic"].location != NSNotFound || [n rangeOfString:@"Oblique"].location != NSNotFound) t |= 1;
    return t;
}
- (NSFontDescriptor *)fontDescriptorByAddingAttributes:(NSDictionary *)a {
    NSMutableDictionary *m = [[_attrs mutableCopy] autorelease] ?: [NSMutableDictionary dictionary];
    [m addEntriesFromDictionary:a];
    return [NSFontDescriptor fontDescriptorWithFontAttributes:m];
}
- (NSFontDescriptor *)fontDescriptorWithSize:(CGFloat)s { return [self fontDescriptorByAddingAttributes:@{NSFontSizeAttribute: @(s)}]; }
- (NSFontDescriptor *)fontDescriptorWithFamily:(NSString *)f {
    NSMutableDictionary *m = [[_attrs mutableCopy] autorelease]; [m removeObjectForKey:NSFontNameAttribute]; m[NSFontFamilyAttribute] = f;
    return [NSFontDescriptor fontDescriptorWithFontAttributes:m];
}
- (NSFontDescriptor *)fontDescriptorWithSymbolicTraits:(uint32_t)t {
    NSMutableDictionary *traits = [[_attrs[NSFontTraitsAttribute] mutableCopy] autorelease] ?: [NSMutableDictionary dictionary];
    traits[NSFontSymbolicTrait] = @(t);
    return [self fontDescriptorByAddingAttributes:@{NSFontTraitsAttribute: traits}];
}
- (NSArray *)matchingFontDescriptorsWithMandatoryKeys:(NSSet *)k {
    return [(NSArray *)CTFontDescriptorCreateMatchingFontDescriptors((CTFontDescriptorRef)self, (CFSetRef)k) autorelease] ?: @[];
}
- (NSFontDescriptor *)matchingFontDescriptorWithMandatoryKeys:(NSSet *)k {
    return [(NSFontDescriptor *)CTFontDescriptorCreateMatchingFontDescriptor((CTFontDescriptorRef)self, (CFSetRef)k) autorelease];
}
- (BOOL)isEqual:(id)o { return [o isKindOfClass:[NSFontDescriptor class]] && [[self fontAttributes] isEqual:[o fontAttributes]]; }
- (NSUInteger)hash { return [[self fontAttributes] hash]; }
@end
@interface NSFont () { @public CGFloat _size; NSFontWeight _weight; NSString *_name; BOOL _fixed; } @end
@implementation NSFont
static NSFont *font(NSString *name, CGFloat size, NSFontWeight w, BOOL fixed) {
    NSFont *f = [[[NSFont alloc] init] autorelease];
    f->_name = [name copy]; f->_size = size > 0 ? size : 13; f->_weight = w; f->_fixed = fixed;
    return f;
}
- (void)dealloc { [_name release]; [super dealloc]; }
- (id)copyWithZone:(NSZone *)z { return [self retain]; }
+ (NSFont *)systemFontOfSize:(CGFloat)s { return font(@".AppleSystemUIFont", s, NSFontWeightRegular, NO); }
+ (NSFont *)systemFontOfSize:(CGFloat)s weight:(NSFontWeight)w { return font(@".AppleSystemUIFont", s, w, NO); }
/* text styles: macOS 14 sizes */
+ (NSFont *)preferredFontForTextStyle:(NSString *)st options:(NSDictionary *)o {
    static NSDictionary *sizes; if (!sizes) sizes = [@{NSFontTextStyleLargeTitle: @26, NSFontTextStyleTitle1: @22, NSFontTextStyleTitle2: @17, NSFontTextStyleTitle3: @15,
        NSFontTextStyleHeadline: @13, NSFontTextStyleSubheadline: @11, NSFontTextStyleBody: @13, NSFontTextStyleCallout: @12, NSFontTextStyleFootnote: @10,
        NSFontTextStyleCaption1: @10, NSFontTextStyleCaption2: @10} retain];
    CGFloat s = [sizes[st] doubleValue] ?: 13;
    return [st isEqualToString:NSFontTextStyleHeadline] ? [self boldSystemFontOfSize:s] : [self systemFontOfSize:s];
}
+ (NSFont *)preferredFontForTextStyle:(NSString *)st { return [self preferredFontForTextStyle:st options:@{}]; }
+ (NSFont *)boldSystemFontOfSize:(CGFloat)s { return font(@".AppleSystemUIFontBold", s, NSFontWeightBold, NO); }
+ (NSFont *)monospacedSystemFontOfSize:(CGFloat)s weight:(NSFontWeight)w { return font(@".AppleSystemUIFontMonospaced", s, w, YES); }
+ (NSFont *)monospacedDigitSystemFontOfSize:(CGFloat)s weight:(NSFontWeight)w { return font(@".AppleSystemUIFont", s, w, NO); }
+ (NSFont *)userFixedPitchFontOfSize:(CGFloat)s { return font(@"Menlo-Regular", s, NSFontWeightRegular, YES); }
+ (NSFont *)userFontOfSize:(CGFloat)s { return font(@"Helvetica", s, NSFontWeightRegular, NO); }
+ (NSFont *)labelFontOfSize:(CGFloat)s { return [self systemFontOfSize:s]; }
+ (NSFont *)menuFontOfSize:(CGFloat)s { return [self systemFontOfSize:s]; }
+ (NSFont *)messageFontOfSize:(CGFloat)s { return [self systemFontOfSize:s]; }
+ (NSFont *)controlContentFontOfSize:(CGFloat)s { return [self systemFontOfSize:s]; }
+ (NSFont *)fontWithName:(NSString *)n size:(CGFloat)s { return font(n, s, NSFontWeightRegular, [n rangeOfString:@"Mono"].location != NSNotFound || [n hasPrefix:@"Menlo"] || [n hasPrefix:@"Courier"]); }
/* the descriptor's name, else its family with its bold and italic traits ("Family-BoldItalic"), else the system font */
+ (NSFont *)fontWithDescriptor:(NSFontDescriptor *)d size:(CGFloat)s {
    CGFloat size = s ? s : d.pointSize;
    NSString *name = [d objectForKey:NSFontNameAttribute], *family = [d objectForKey:NSFontFamilyAttribute];
    uint32_t t = d.symbolicTraits;
    if (!name && family) name = (t & 3) ? [NSString stringWithFormat:@"%@-%@%@", family, (t & 2) ? @"Bold" : @"", (t & 1) ? @"Italic" : @""] : family;
    if (name && (t & 2) && [name rangeOfString:@"Bold"].location == NSNotFound && ![name hasPrefix:@"."]) name = [name stringByAppendingString:@"-Bold"];
    if (!name) return (t & 2) ? [self boldSystemFontOfSize:size] : [self systemFontOfSize:size];
    if ([name hasPrefix:@".AppleSystemUIFont"] && (t & 2)) return [self boldSystemFontOfSize:size];
    return [self fontWithName:name size:size];
}
+ (CGFloat)systemFontSize { return 13; }
+ (CGFloat)smallSystemFontSize { return 11; }
+ (CGFloat)labelFontSize { return 10; }
+ (CGFloat)systemFontSizeForControlSize:(NSControlSize)c { return c == NSControlSizeMini ? 9 : c == NSControlSizeSmall ? 11 : 13; }
- (CGFloat)pointSize { return _size; }
- (CGFloat)ascender { CGFloat a; mw_font_metrics(self, &a, NULL); return a; }
- (CGFloat)descender { CGFloat d; mw_font_metrics(self, NULL, &d); return -d; }
- (CGFloat)capHeight { return _size * 0.7; }
- (CGFloat)xHeight { return _size * 0.52; }
- (CGFloat)leading { return 0; }
- (CGFloat)underlinePosition { return CTFontGetUnderlinePosition((CTFontRef)self); }
- (CGFloat)underlineThickness { return CTFontGetUnderlineThickness((CTFontRef)self); }
- (NSFontWeight)weight { return _weight; }
- (NSString *)fontName { return _name; }
- (NSString *)familyName {
    if ([_name hasPrefix:@".AppleSystemUIFont"]) return @".AppleSystemUIFont";
    return [[_name componentsSeparatedByString:@"-"] firstObject];
}
- (NSString *)displayName { return _name; }
- (NSFontDescriptor *)fontDescriptor { return [NSFontDescriptor fontDescriptorWithName:_name size:_size]; }
- (BOOL)isFixedPitch { return _fixed; }
- (NSRect)boundingRectForFont { return NSMakeRect(0, self.descender, _size, self.ascender - self.descender); }
- (CGFloat)defaultLineHeightForFont { return ceil(self.ascender - self.descender); }
@end
static NSSize text_size(NSString *s, NSFont *f) { return mw_text_size(s ? s : @"", f); }

/* ======================================================================= appearance */
@implementation NSAppearance { NSString *_name; }
static NSAppearance *g_current;
+ (NSAppearance *)appearanceNamed:(NSAppearanceName)n {
    static NSMutableDictionary *all;
    if (!all) all = [[NSMutableDictionary alloc] init];
    NSAppearance *a = all[n];
    if (!a) { a = [[[NSAppearance alloc] init] autorelease]; a->_name = [n copy]; all[n] = a; }
    return a;
}
+ (NSAppearance *)currentAppearance { return g_current ?: [NSApp effectiveAppearance] ?: mw_system_appearance(); }
+ (void)setCurrentAppearance:(NSAppearance *)a { [a retain]; [g_current release]; g_current = a; }
+ (NSAppearance *)currentDrawingAppearance { return [self currentAppearance]; }
- (NSAppearanceName)name { return _name; }
- (NSAppearanceName)bestMatchFromAppearancesWithNames:(NSArray *)names {
    if ([names containsObject:_name]) return _name;
    BOOL dark = [_name rangeOfString:@"Dark"].location != NSNotFound;
    for (NSString *n in names) if (([n rangeOfString:@"Dark"].location != NSNotFound) == dark) return n;
    return nil;
}
- (void)performAsCurrentDrawingAppearance:(void (^)(void))b { NSAppearance *was = [g_current retain]; [NSAppearance setCurrentAppearance:self]; b(); [NSAppearance setCurrentAppearance:was]; [was release]; }
@end
@implementation NSShadow
- (instancetype)init {
    if((self=[super init]))_shadowColor=[[NSColor colorWithWhite:0 alpha:1./3.] retain];
    return self;
}
- (void)dealloc { [_shadowColor release]; [super dealloc]; }
- (id)copyWithZone:(NSZone *)zone {
    NSShadow *copy=[[NSShadow allocWithZone:zone] init];
    copy.shadowOffset=_shadowOffset;copy.shadowBlurRadius=_shadowBlurRadius;copy.shadowColor=_shadowColor;return copy;
}
- (void)set {
    /* Modern AppKit shadow y offsets point down, unlike CoreGraphics. */
    CGContextSetShadowWithColor(mw_cg(),CGSizeMake(_shadowOffset.width,-_shadowOffset.height),
                                _shadowBlurRadius,[_shadowColor CGColor]);
}
@end
@interface NSParagraphStyle (MW) - (void)_mwCopyFrom:(NSParagraphStyle *)p; @end
@implementation NSTextTab { NSTextAlignment _a; CGFloat _l; NSDictionary *_o; }
- (instancetype)initWithTextAlignment:(NSTextAlignment)a location:(CGFloat)l options:(NSDictionary *)o { _a = a; _l = l; _o = [o copy]; return self; }
- (void)dealloc { [_o release]; [super dealloc]; }
- (id)copyWithZone:(NSZone *)z { return [self retain]; }
- (NSTextAlignment)alignment { return _a; } - (CGFloat)location { return _l; } - (NSDictionary *)options { return _o ?: @{}; }
/* CoreText distinguishes an omitted options dictionary from empty. Keep
 * the existing AppKit public getter's empty-dictionary convenience. */
- (NSDictionary *)_mwTextTabOptionsOrNil { return _o; }
@end
@implementation NSParagraphStyle
+ (NSParagraphStyle *)defaultParagraphStyle { static NSParagraphStyle *p; if (!p) p = [[NSParagraphStyle alloc] init]; return p; }
- (instancetype)init { if ((self = [super init])) { _alignment = NSTextAlignmentNatural; _lineBreakMode = NSLineBreakByWordWrapping; _baseWritingDirection = -1; _ctMaximumLineSpacing=CGFLOAT_MAX; } return self; }
- (void)dealloc { [_tabStops release]; [super dealloc]; }
- (NSTextAlignment)alignment { return _alignment; }
- (NSLineBreakMode)lineBreakMode { return _lineBreakMode; }
- (CGFloat)lineSpacing { return _lineSpacing; } - (CGFloat)paragraphSpacing { return _paragraphSpacing; } - (CGFloat)paragraphSpacingBefore { return _paragraphSpacingBefore; }
- (CGFloat)headIndent { return _headIndent; } - (CGFloat)tailIndent { return _tailIndent; } - (CGFloat)firstLineHeadIndent { return _firstLineHeadIndent; }
- (CGFloat)minimumLineHeight { return _minimumLineHeight; } - (CGFloat)maximumLineHeight { return _maximumLineHeight; }
- (CGFloat)lineHeightMultiple { return _lineHeightMultiple; } - (CGFloat)hyphenationFactor { return _hyphenationFactor; } - (CGFloat)defaultTabInterval { return _defaultTabInterval; }
- (NSInteger)baseWritingDirection { return _baseWritingDirection; } - (NSInteger)lineBreakStrategy { return _lineBreakStrategy; }
- (NSArray *)tabStops { return _tabStops ?: @[]; }
- (BOOL)allowsDefaultTighteningForTruncation { return _allowsDefaultTighteningForTruncation; }
- (CGFloat)_mwMinimumLineSpacing { return _ctMinimumLineSpacing; }
- (CGFloat)_mwMaximumLineSpacing { return _ctMaximumLineSpacing; }
- (CGFloat)_mwLineSpacingAdjustment { return _ctLineSpacingAdjustment; }
- (void)_mwCopyFrom:(NSParagraphStyle *)p {
    if(p==self)return;
    _ctMinimumLineSpacing=p->_ctMinimumLineSpacing; _ctMaximumLineSpacing=p->_ctMaximumLineSpacing;
    _ctLineSpacingAdjustment=p->_ctLineSpacingAdjustment;
    _alignment = p->_alignment; _lineBreakMode = p->_lineBreakMode; _baseWritingDirection = p->_baseWritingDirection; _lineBreakStrategy = p->_lineBreakStrategy;
    _lineSpacing = p->_lineSpacing; _paragraphSpacing = p->_paragraphSpacing; _paragraphSpacingBefore = p->_paragraphSpacingBefore; _headIndent = p->_headIndent;
    _tailIndent = p->_tailIndent; _firstLineHeadIndent = p->_firstLineHeadIndent; _minimumLineHeight = p->_minimumLineHeight; _maximumLineHeight = p->_maximumLineHeight;
    _lineHeightMultiple = p->_lineHeightMultiple; _hyphenationFactor = p->_hyphenationFactor; _defaultTabInterval = p->_defaultTabInterval;
    [_tabStops release]; _tabStops = [p->_tabStops copy]; _allowsDefaultTighteningForTruncation = p->_allowsDefaultTighteningForTruncation;
}
- (id)copyWithZone:(NSZone *)z { if ([self class] == [NSParagraphStyle class]) return [self retain]; NSParagraphStyle *p = [[NSParagraphStyle alloc] init]; [p _mwCopyFrom:self]; return p; }
- (id)mutableCopyWithZone:(NSZone *)z { NSMutableParagraphStyle *p = [[NSMutableParagraphStyle alloc] init]; [p _mwCopyFrom:self]; return p; }
@end
@implementation NSMutableParagraphStyle
@dynamic alignment, lineBreakMode, lineSpacing, paragraphSpacing, paragraphSpacingBefore, headIndent, tailIndent, firstLineHeadIndent,
    minimumLineHeight, maximumLineHeight, lineHeightMultiple, hyphenationFactor, defaultTabInterval, baseWritingDirection, lineBreakStrategy, tabStops,
    allowsDefaultTighteningForTruncation;
- (void)setAlignment:(NSTextAlignment)a { _alignment = a; } - (void)setLineBreakMode:(NSLineBreakMode)m { _lineBreakMode = m; }
- (void)_mwSetMinimumLineSpacing:(CGFloat)v { if(isfinite(v)&&v>=0)_ctMinimumLineSpacing=v; }
- (void)_mwSetMaximumLineSpacing:(CGFloat)v { if(isfinite(v)&&v>=0)_ctMaximumLineSpacing=v; }
- (void)_mwSetLineSpacingAdjustment:(CGFloat)v { if(isfinite(v))_ctLineSpacingAdjustment=v; }
- (void)setLineSpacing:(CGFloat)v { _lineSpacing = v; } - (void)setParagraphSpacing:(CGFloat)v { _paragraphSpacing = v; }
- (void)setParagraphSpacingBefore:(CGFloat)v { _paragraphSpacingBefore = v; } - (void)setHeadIndent:(CGFloat)v { _headIndent = v; }
- (void)setTailIndent:(CGFloat)v { _tailIndent = v; } - (void)setFirstLineHeadIndent:(CGFloat)v { _firstLineHeadIndent = v; }
- (void)setMinimumLineHeight:(CGFloat)v { _minimumLineHeight = v; } - (void)setMaximumLineHeight:(CGFloat)v { _maximumLineHeight = v; }
- (void)setLineHeightMultiple:(CGFloat)v { _lineHeightMultiple = v; } - (void)setHyphenationFactor:(CGFloat)v { _hyphenationFactor = v; }
- (void)setDefaultTabInterval:(CGFloat)v { _defaultTabInterval = v; } - (void)setBaseWritingDirection:(NSInteger)v { _baseWritingDirection = v; }
- (void)setLineBreakStrategy:(NSInteger)v { _lineBreakStrategy = v; } - (void)setTabStops:(NSArray *)t { [_tabStops release]; _tabStops = [t copy]; }
- (void)setAllowsDefaultTighteningForTruncation:(BOOL)f { _allowsDefaultTighteningForTruncation = f; }
- (void)setParagraphStyle:(NSParagraphStyle *)p { [self _mwCopyFrom:p]; }
- (void)addTabStop:(NSTextTab *)t { self.tabStops = [self.tabStops arrayByAddingObject:t]; }
- (void)removeTabStop:(NSTextTab *)t { NSMutableArray *a = [[self.tabStops mutableCopy] autorelease]; [a removeObject:t]; self.tabStops = a; }
- (id)copyWithZone:(NSZone *)z { NSParagraphStyle *p = [[NSParagraphStyle alloc] init]; [p _mwCopyFrom:self]; return p; }
@end
/* ======================================================================= NSPasteboard: the host's clipboard for text; data of
 * other types is kept beside it for this app, for as long as the clipboard has what this app put there.
 * ponytail: images, rich text and files do not go to other programs or come from them */
@implementation NSPasteboard { NSInteger _changes, _foreign; NSMutableArray *_mine; NSMutableDictionary *_store; }
+ (NSPasteboard *)generalPasteboard { static NSPasteboard *p; if (!p) p = [[self alloc] init]; return p; }
static NSInteger host_changes(void) { return (NSInteger)ui(UI_CLIPBOARD, 2, 0, 0, 0, 0); }   /* what other programs have copied */
static BOOL is_text(NSString *t) { return [t isEqualToString:NSPasteboardTypeString] || [t isEqualToString:NSStringPboardType] || [t isEqualToString:@"public.plain-text"]; }
- (BOOL)_mwMine { return _mine && _foreign == host_changes(); }
- (void)_mwBegin { if (!_mine) { _mine = [[NSMutableArray alloc] init]; _store = [[NSMutableDictionary alloc] init]; } [_mine removeAllObjects]; [_store removeAllObjects]; _foreign = host_changes(); }
- (NSString *)_mwHostText {
    char *p = (char *)(uintptr_t)ui(UI_CLIPBOARD, 0, 0, 0, 0, 0);
    if (!p) return nil;
    NSString *s = [NSString stringWithUTF8String:p];
    ui(UI_FREE, U(p), 0, 0, 0, 0);
    return s.length ? s : nil;
}
- (NSArray *)types { return [self _mwMine] ? [[_mine copy] autorelease] : [self _mwHostText] ? @[NSPasteboardTypeString] : @[]; }
- (NSInteger)changeCount { return _changes + host_changes(); }
- (NSInteger)clearContents { ui(UI_CLIPBOARD, 1, U(""), 0, 0, 0); [self _mwBegin]; _changes++; return self.changeCount; }
- (NSInteger)declareTypes:(NSArray *)t owner:(id)o { [self _mwBegin]; [_mine addObjectsFromArray:t]; _changes++; return self.changeCount; }
- (BOOL)setData:(NSData *)d forType:(NSPasteboardType)t {
    if (!t) return NO;
    if (![self _mwMine]) [self _mwBegin];
    if (![_mine containsObject:t]) [_mine addObject:t];
    if (d) _store[t] = d; else [_store removeObjectForKey:t];
    if (is_text(t)) {
        NSString *s = d ? [[[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] autorelease] : nil;
        if (!s) return NO;
        ui(UI_CLIPBOARD, 1, U([s UTF8String]), 0, 0, 0);
        _foreign = host_changes();
    }
    return YES;
}
- (BOOL)setString:(NSString *)s forType:(NSPasteboardType)t { return [self setData:[s dataUsingEncoding:NSUTF8StringEncoding] forType:t]; }
- (NSData *)dataForType:(NSPasteboardType)t {
    if (!t) return nil;
    if ([self _mwMine]) return _store[t] ?: is_text(t) ? _store[NSPasteboardTypeString] : nil;
    return is_text(t) ? [[self _mwHostText] dataUsingEncoding:NSUTF8StringEncoding] : nil;
}
- (NSString *)stringForType:(NSPasteboardType)t { NSData *d = [self dataForType:t]; return d ? [[[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] autorelease] : nil; }
- (NSArray *)pasteboardItems {
    NSArray *types = self.types; if (!types.count) return @[];
    NSPasteboardItem *i = [[[NSPasteboardItem alloc] init] autorelease];
    for (NSString *t in types) { NSData *d = [self dataForType:t]; if (d) [i setData:d forType:t]; }
    return @[i];
}
- (BOOL)writeObjects:(NSArray *)o {
    BOOL any = NO;
    for (id x in o) {
        if ([x isKindOfClass:[NSString class]]) any |= [self setString:x forType:NSPasteboardTypeString];
        else if ([x isKindOfClass:[NSAttributedString class]]) any |= [self setString:[x string] forType:NSPasteboardTypeString];
        else if ([x isKindOfClass:[NSPasteboardItem class]]) for (NSString *t in [x types]) any |= [self setData:[x dataForType:t] forType:t];
        else if ([x isKindOfClass:[NSURL class]]) {
            any |= [self setString:[x absoluteString] forType:[x isFileURL] ? @"public.file-url" : NSPasteboardTypeURL];
            any |= [self setString:[x isFileURL] ? [x path] : [x absoluteString] forType:NSPasteboardTypeString];
        }
    }
    return any;
}
- (NSArray *)readObjectsForClasses:(NSArray *)c options:(NSDictionary *)o { NSString *s = [self stringForType:NSPasteboardTypeString]; return s ? @[s] : @[]; }
- (NSPasteboardType)availableTypeFromArray:(NSArray *)t { NSArray *have = self.types; for (NSString *x in t) if ([have containsObject:x] || (is_text(x) && [have containsObject:NSPasteboardTypeString])) return x; return nil; }
- (BOOL)canReadObjectForClasses:(NSArray *)c options:(NSDictionary *)o { return [self stringForType:NSPasteboardTypeString] != nil; }
@end
@implementation NSPasteboardItem { NSMutableArray *_types; NSMutableDictionary *_data; }
- (instancetype)init { if ((self = [super init])) { _types = [[NSMutableArray alloc] init]; _data = [[NSMutableDictionary alloc] init]; } return self; }
- (void)dealloc { [_types release]; [_data release]; [super dealloc]; }
- (NSArray *)types { return [[_types copy] autorelease]; }
- (BOOL)setData:(NSData *)d forType:(NSPasteboardType)t { if (!d || !t) return NO; if (![_types containsObject:t]) [_types addObject:t]; _data[t] = d; return YES; }
- (BOOL)setString:(NSString *)s forType:(NSPasteboardType)t { return [self setData:[s dataUsingEncoding:NSUTF8StringEncoding] forType:t]; }
- (BOOL)setPropertyList:(id)p forType:(NSPasteboardType)t { return [self setData:[NSPropertyListSerialization dataWithPropertyList:p format:NSPropertyListXMLFormat_v1_0 options:0 error:NULL] forType:t]; }
- (NSData *)dataForType:(NSPasteboardType)t { return t ? _data[t] : nil; }
- (NSString *)stringForType:(NSPasteboardType)t { NSData *d = [self dataForType:t]; return d ? [[[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] autorelease] : nil; }
- (id)propertyListForType:(NSPasteboardType)t { NSData *d = [self dataForType:t]; return d ? [NSPropertyListSerialization propertyListWithData:d options:0 format:NULL error:NULL] : nil; }
- (NSPasteboardType)availableTypeFromArray:(NSArray *)a { for (NSString *t in a) if ([_types containsObject:t]) return t; return nil; }
@end

/* ======================================================================= NSAlert (a Windows message box), panels */
#include "alert_controller_model.h"
@implementation NSAlert { NSMutableArray *_btns; NSButton *_mwSuppressionButton; }
@synthesize delegate = _mwDelegate, helpAnchor = _mwHelpAnchor;
+ (NSAlert *)alertWithError:(NSError *)e {
    NSAlert *a = [[[self alloc] init] autorelease];
    a.messageText=e.localizedDescription?:@"Error";
    a.informativeText=e.localizedRecoverySuggestion?:@"";
    a.alertStyle=NSAlertStyleCritical;
    /* Earlier Foundation implementations expose the values in userInfo;
       honor a subclass's localized recovery accessor where it exists. */
    NSArray *options=[e respondsToSelector:@selector(localizedRecoveryOptions)]?
        e.localizedRecoveryOptions:e.userInfo[NSLocalizedRecoveryOptionsErrorKey];
    if([options isKindOfClass:[NSArray class]])
        for(id title in options)if([title isKindOfClass:[NSString class]])[a addButtonWithTitle:title];
    if(!a.buttons.count)[a addButtonWithTitle:@"OK"];
    return a;
}
- (instancetype)init { if ((self = [super init])) { _btns = [[NSMutableArray alloc] init]; _messageText = @""; _informativeText = @""; } return self; }
- (void)dealloc { [_btns release]; [_messageText release]; [_informativeText release]; [_icon release]; [_accessoryView release]; [_mwSuppressionButton release];[_mwHelpAnchor release];[super dealloc]; }
- (NSArray *)buttons { return [[_btns copy] autorelease]; }
- (NSString *)_mwSuppressionDefaultTitle {
    return _btns.count>1?@"Do not ask again":@"Do not show this message again";
}
- (NSButton *)addButtonWithTitle:(NSString *)t {
    if(!t){[NSException raise:NSInvalidArgumentException format:@"Alert button title is nil"];return nil;}
    if(_btns.count>(NSUInteger)(NSIntegerMax-NSAlertFirstButtonReturn)){
        [NSException raise:NSRangeException format:@"Too many alert buttons"];return nil;
    }
    BOOL defaultSuppression=_mwSuppressionButton&&[_mwSuppressionButton.title isEqual:[self _mwSuppressionDefaultTitle]];
    NSButton *b=[NSButton buttonWithTitle:t target:nil action:NULL];
    b.tag=NSAlertFirstButtonReturn+(NSInteger)_btns.count;
    MWAlertKey key=mw_alert_key(_btns.count,[t isEqual:@"Cancel"],[t isEqual:@"Don't Save"]||[t isEqual:@"Don’t Save"]);
    if(key==MWAlertReturnKey)b.keyEquivalent=@"\r";
    else if(key==MWAlertEscapeKey)b.keyEquivalent=@"\033";
    else if(key==MWAlertDiscardKey){b.keyEquivalent=@"d";b.keyEquivalentModifierMask=NSEventModifierFlagCommand;}
    [_btns addObject:b];
    if(defaultSuppression)_mwSuppressionButton.title=[self _mwSuppressionDefaultTitle];
    return b;
}
- (void)setShowsSuppressionButton:(BOOL)show {
    _showsSuppressionButton=show;
    if(show&&!_mwSuppressionButton)
        _mwSuppressionButton=[[NSButton checkboxWithTitle:[self _mwSuppressionDefaultTitle] target:nil action:NULL]retain];
}
- (NSButton *)suppressionButton { return _showsSuppressionButton?_mwSuppressionButton:nil; }
- (NSWindow *)window { return nil; }
- (void)layout { }
- (NSModalResponse)runModal {
    int style = _alertStyle == NSAlertStyleCritical ? 2 : _alertStyle == NSAlertStyleWarning ? 1 : 0;
    NSUInteger n = [_btns count] ? [_btns count] : 1;
    const char *labels[32];
    if (n > 32) n = 32;
    for (NSUInteger i = 0; i < n; i++)
        labels[i] = [_btns count] ? [[(NSButton *)_btns[i] title] UTF8String] : "OK";
    int64_t r = ui(UI_ALERT, U([_messageText UTF8String]), U([_informativeText UTF8String]), (uint64_t)style, n, U(labels));
    return NSAlertFirstButtonReturn + r;
}
- (void)beginSheetModalForWindow:(NSWindow *)w completionHandler:(void (^)(NSModalResponse))h { NSModalResponse r = [self runModal]; if (h) h(r); }
@end
/* the Windows file dialogs (IFileOpenDialog / IFileSaveDialog), modal on the host */
extern NSArray *mw_dialog_extensions_for_type(UTType *type);
static void mw_append_dialog_extensions(NSMutableArray *all, NSArray *items) {
    for (NSString *ext in items)
        if (ext.length && ![all containsObject:ext]) [all addObject:ext];
}
/* Pure public type-to-filter mapping, shared by the native file panels and regression. */
NSString *mw_dialog_filter_types(NSArray *legacyTypes, NSArray *contentTypes) {
    NSMutableArray *ext = [NSMutableArray array];
    BOOL unrestricted = NO;
    for (NSString *value in legacyTypes) {
        if (!value.length) continue;
        if ([value hasPrefix:@"."]) {
            mw_append_dialog_extensions(ext, @[[value substringFromIndex:1]]);
            continue;
        }
        NSArray *mapped = mw_dialog_extensions_for_type([UTType typeWithIdentifier:value]);
        if (mapped) {
            if (!mapped.count) unrestricted = YES;
            mw_append_dialog_extensions(ext, mapped);
        } else mw_append_dialog_extensions(ext, @[value]); /* legacy file extension */
    }
    for (id type in contentTypes) {
        if (![type respondsToSelector:@selector(preferredFilenameExtension)]) continue;
        NSArray *mapped = [type isKindOfClass:[UTType class]] ? mw_dialog_extensions_for_type(type) : nil;
        if (mapped) {
            if (!mapped.count) unrestricted = YES;
            mw_append_dialog_extensions(ext, mapped);
        } else if ([[type preferredFilenameExtension] length])
            mw_append_dialog_extensions(ext, @[[type preferredFilenameExtension]]);
    }
    return !unrestricted && ext.count ? [ext componentsJoinedByString:@";"] : nil;
}
@implementation NSSavePanel { @protected NSURL *_url; NSMutableArray *_urls; }
- (instancetype)init {
    struct objc_super sup = {self, [NSResponder class]}; /* a panel needs no window of its own */
    self = ((id (*)(struct objc_super *, SEL))objc_msgSendSuper)(&sup, @selector(init));
    if (self) { _canCreateDirectories = YES; _urls = [[NSMutableArray alloc] init]; }
    return self;
}
+ (NSSavePanel *)savePanel { return [[[self alloc] init] autorelease]; }
- (void)dealloc {
    [_url release]; [_urls release]; [_directoryURL release]; [_nameFieldStringValue release]; [_message release]; [_prompt release];
    [_allowedFileTypes release]; [_allowedContentTypes release];
    [super dealloc];
}
- (NSURL *)URL { return _url; }
- (uint32_t)_mwFlags { return UI_FD_SAVE | (_canCreateDirectories ? UI_FD_CREATE_DIRS : 0) | (_showsHiddenFiles ? UI_FD_HIDDEN : 0); }
- (NSModalResponse)_mwRun:(NSWindow *)owner {
    NSString *types = mw_dialog_filter_types(_allowedFileTypes, _allowedContentTypes);
    NSString *title = self.message.length ? self.message : self.title;
    MwFileDialog d = {[self _mwFlags], owner ? [owner _mwId] : [[NSApp keyWindow] _mwId], [title UTF8String], [_prompt UTF8String],
                      [_directoryURL.path UTF8String], [_nameFieldStringValue UTF8String], [types UTF8String]};
    char *r = (char *)(uintptr_t)ui(UI_FILE_DIALOG, U(&d), 0, 0, 0, 0);
    [_urls removeAllObjects]; [_url release]; _url = nil;
    if (!r) return NSModalResponseCancel;
    for (NSString *line in [[NSString stringWithUTF8String:r] componentsSeparatedByString:@"\n"])
        if ([line length]) [_urls addObject:[NSURL fileURLWithPath:line]];
    ui(UI_FREE, U(r), 0, 0, 0, 0);
    _url = [[_urls firstObject] retain];
    return _url ? NSModalResponseOK : NSModalResponseCancel;
}
- (NSModalResponse)runModal { return [self _mwRun:nil]; }
- (NSInteger)runModalForDirectory:(NSString *)d file:(NSString *)f { self.directoryURL = d ? [NSURL fileURLWithPath:d] : nil; self.nameFieldStringValue = f; return [self runModal]; }
/* the dialog is modal on Windows: the handler runs right after, on the next pass of the main loop */
- (void)beginWithCompletionHandler:(void (^)(NSModalResponse))h { [self beginSheetModalForWindow:nil completionHandler:h]; }
- (void)beginSheetModalForWindow:(NSWindow *)w completionHandler:(void (^)(NSModalResponse))h {
    NSModalResponse r = [self _mwRun:w];
    if (!h) return;
    void (^c)(NSModalResponse) = [h copy];
    [self retain];
    dispatch_async(dispatch_get_main_queue(), ^{ c(r); [c release]; [self release]; });
}
@end
@implementation NSOpenPanel
+ (NSOpenPanel *)openPanel { NSOpenPanel *p = [[[self alloc] init] autorelease]; p.canChooseFiles = YES; return p; }
- (NSArray *)URLs { return [[_urls copy] autorelease]; }
- (uint32_t)_mwFlags {
    return (_canChooseFiles ? UI_FD_FILES : 0) | (_canChooseDirectories ? UI_FD_DIRS : 0) | (_allowsMultipleSelection ? UI_FD_MULTIPLE : 0)
         | (self.showsHiddenFiles ? UI_FD_HIDDEN : 0);
}
@end

/* ======================================================================= controllers */
@implementation NSViewController { NSMutableArray *_mwChildControllers; NSViewController *_mwParentController; }
@synthesize view = _view, preferredContentSize = _preferredContentSize;
- (instancetype)initWithNibName:(NSString *)n bundle:(NSBundle *)b { if ((self = [super init])) { _nibName = [n copy]; _nibBundle = [b retain]; } return self; }
- (instancetype)init { return [self initWithNibName:nil bundle:nil]; }
- (void)dealloc {
    for(NSViewController *child in _mwChildControllers)
        if(child->_mwParentController==self)child->_mwParentController=nil;
    [_mwChildControllers release];[_view release];[_title release];[_representedObject release];[_nibName release];[_nibBundle release];[super dealloc];
}
- (NSView *)view { if (!_view) { [self loadView]; [self viewDidLoad]; } return _view; }
- (void)setView:(NSView *)v { [v retain]; [_view release]; _view = v; }
- (BOOL)isViewLoaded { return _view != nil; }
/* a popover follows its content controller's preferred size (NSHostingController keeps it up to date) */
- (NSSize)preferredContentSize { return _preferredContentSize; }
- (void)setPreferredContentSize:(NSSize)s {
    BOOL changed=!NSEqualSizes(s,_preferredContentSize);
    _preferredContentSize = s;
    id pop = objc_getAssociatedObject(self, "mw_popover");
    if (pop) [pop performSelector:@selector(_mwContentSizeChanged)];
    if(changed&&_mwParentController) {
        [self retain];NSViewController *parent=[_mwParentController retain];
        @try {[parent preferredContentSizeDidChangeForViewController:self];}
        @finally {[parent release];[self release];}
    }
}
- (void)preferredContentSizeDidChangeForViewController:(NSViewController *)viewController {}
- (NSArray *)childViewControllers {return _mwChildControllers?[[_mwChildControllers copy]autorelease]:@[];}
- (NSViewController *)parentViewController {return _mwParentController;}
- (void)_mwCheckChildController:(NSViewController *)child {
    if(![child isKindOfClass:[NSViewController class]]) {
        [NSException raise:NSInvalidArgumentException format:@"Child is not a view controller"];return;
    }
    for(NSViewController *ancestor=self;ancestor;ancestor=ancestor->_mwParentController)
        if(ancestor==child){[NSException raise:NSInvalidArgumentException format:@"Child controller would create a cycle"];return;}
}
- (void)setChildViewControllers:(NSArray *)children {
    NSArray *desired=[[children?:@[] copy]autorelease];
    NSMutableArray *seen=[NSMutableArray array];
    for(NSViewController *child in desired){
        [self _mwCheckChildController:child];
        if([seen indexOfObjectIdenticalTo:child]!=NSNotFound) {
            [NSException raise:NSInvalidArgumentException format:@"Duplicate child view controller"];return;
        }
        [seen addObject:child];
    }
    while(_mwChildControllers.count)[self removeChildViewControllerAtIndex:(NSInteger)_mwChildControllers.count-1];
    for(NSViewController *child in desired)[self addChildViewController:child];
}
- (void)addChildViewController:(NSViewController *)child {
    [self insertChildViewController:child atIndex:(NSInteger)_mwChildControllers.count];
}
- (void)insertChildViewController:(NSViewController *)child atIndex:(NSInteger)index {
    [self _mwCheckChildController:child];
    if(index<0||(NSUInteger)index>_mwChildControllers.count) {
        [NSException raise:NSRangeException format:@"Child controller index out of range"];return;
    }
    [child retain];[self retain];
    @try {
        if(child.parentViewController)[child removeFromParentViewController];
        if(child.parentViewController) {
            [NSException raise:NSInternalInconsistencyException format:@"Child did not detach from its parent"];return;
        }
        if(!_mwChildControllers)_mwChildControllers=[NSMutableArray new];
        NSUInteger slot=mw_controller_insertion_slot((NSUInteger)index,_mwChildControllers.count);
        [_mwChildControllers insertObject:child atIndex:slot];child->_mwParentController=self;
    } @finally {[child release];[self release];}
}
- (void)removeChildViewControllerAtIndex:(NSInteger)index {
    if(index<0||(NSUInteger)index>=_mwChildControllers.count)return;
    NSViewController *child=_mwChildControllers[(NSUInteger)index];
    if(child->_mwParentController==self)child->_mwParentController=nil;
    [_mwChildControllers removeObjectAtIndex:(NSUInteger)index];
}
- (void)removeFromParentViewController {
    NSViewController *parent=_mwParentController;if(!parent)return;
    NSUInteger i=[parent.childViewControllers indexOfObjectIdenticalTo:self];
    if(i!=NSNotFound)[parent removeChildViewControllerAtIndex:(NSInteger)i];
    else _mwParentController=nil;
}
- (void)loadView {
    /* the named nib, or one named after the class (and without its "Controller" suffix), with the controller as File's Owner */
    NSBundle *b = _nibBundle ? _nibBundle : [NSBundle bundleForClass:[self class]];
    NSString *n = _nibName, *cn = NSStringFromClass([self class]);
    if (!n && [cn rangeOfString:@"."].location != NSNotFound) cn = [cn pathExtension]; /* Swift: Module.Class */
    if (!n && [b pathForResource:cn ofType:@"nib"]) n = cn;
    if (!n && [cn hasSuffix:@"Controller"] && [b pathForResource:[cn substringToIndex:[cn length] - 10] ofType:@"nib"]) n = [cn substringToIndex:[cn length] - 10];
    if (n) [b loadNibNamed:n owner:self topLevelObjects:NULL];
    if (!_view) _view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 480, 270)];
}
- (void)viewDidLoad { } - (void)viewWillAppear { } - (void)viewDidAppear { } - (void)viewWillDisappear { } - (void)viewDidDisappear { }
- (void)viewWillLayout { } - (void)viewDidLayout { } - (void)updateViewConstraints { }
- (void)presentViewControllerAsSheet:(NSViewController *)vc { [[NSWindow windowWithContentViewController:vc] makeKeyAndOrderFront:nil]; }
- (void)presentViewControllerAsModalWindow:(NSViewController *)vc { [self presentViewControllerAsSheet:vc]; }
- (void)dismissViewController:(NSViewController *)vc { [vc.view.window close]; }
- (void)dismissController:(id)s { [self.view.window close]; }
@end
@implementation NSWindowController
@synthesize window = _window;
- (instancetype)initWithWindow:(NSWindow *)w { if ((self = [super init])) { self.window = w; _shouldCascadeWindows = YES; } return self; }
- (instancetype)initWithWindowNibName:(NSString *)n { return [self initWithWindowNibName:n owner:self]; }
- (instancetype)initWithWindowNibName:(NSString *)n owner:(id)o { if ((self = [self initWithWindow:nil])) { _windowNibName = [n copy]; _owner = o; } return self; }
- (instancetype)initWithWindowNibPath:(NSString *)p owner:(id)o {
    if ((self = [self initWithWindow:nil])) { _windowNibPath = [p copy]; _windowNibName = [[[p lastPathComponent] stringByDeletingPathExtension] copy]; _owner = o; }
    return self;
}
- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; [_window release]; [_contentViewController release]; [_windowFrameAutosaveName release]; [_windowNibName release]; [_windowNibPath release]; [super dealloc]; }
- (void)setWindow:(NSWindow *)w {
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    if (_window) [nc removeObserver:self name:NSWindowWillCloseNotification object:_window];
    [w retain]; [_window release]; _window = w; w.windowController = self; w.releasedWhenClosed = NO;
    if (w && [self respondsToSelector:@selector(_mwWindowWillClose:)]) [nc addObserver:self selector:@selector(_mwWindowWillClose:) name:NSWindowWillCloseNotification object:w];
}
- (NSWindow *)window { if (!_window) { [self windowWillLoad]; [self loadWindow]; [self windowDidLoad]; } return _window; }
- (BOOL)isWindowLoaded { return _window != nil; }
- (void)setContentViewController:(NSViewController *)vc { [vc retain]; [_contentViewController release]; _contentViewController = vc; self.window.contentViewController = vc; }
- (void)showWindow:(id)s { [self.window makeKeyAndOrderFront:s]; }
- (void)close { [_window close]; }
- (void)loadWindow {
    NSString *name = [self windowNibName], *p = [self windowNibPath];   /* subclasses override these */
    if (_window || (!name && !p)) return;
    NSBundle *b = [NSBundle bundleForClass:[_owner ?: self class]];
    if (!p) p = [b pathForResource:name ofType:@"nib"] ?: [[NSBundle mainBundle] pathForResource:name ofType:@"nib"];
    id doc = self.document;
    if ([doc respondsToSelector:@selector(windowControllerWillLoadNib:)]) [doc windowControllerWillLoadNib:self];
    if (p) [[[[NSNib alloc] initWithNibNamed:p bundle:b] autorelease] instantiateWithOwner:_owner ? _owner : self topLevelObjects:NULL];
    if (!_window) { NSLog(@"%@ could not load its window nib %@", self, name); return; }
    if (doc) [self synchronizeWindowTitleWithDocumentName];
    if ([doc respondsToSelector:@selector(windowControllerDidLoadNib:)]) [doc windowControllerDidLoadNib:self];
}
- (void)windowDidLoad { }
- (void)windowWillLoad { }
@end

/* ======================================================================= Auto Layout objects (solved in layout.m) */
@implementation NSLayoutConstraint
@synthesize firstItem = _first, secondItem = _second, firstAttribute = _fa, secondAttribute = _sa, relation = _rel, multiplier = _mul;
+ (instancetype)constraintWithItem:(id)a attribute:(NSLayoutAttribute)aa relatedBy:(NSLayoutRelation)r toItem:(id)b attribute:(NSLayoutAttribute)ba
    multiplier:(CGFloat)m constant:(CGFloat)c {
    NSLayoutConstraint *k = [[[self alloc] init] autorelease];
    k->_first = a; k->_second = b; k->_fa = aa; k->_sa = ba; k->_rel = r; k->_mul = m; k.constant = c; k.priority = NSLayoutPriorityRequired;
    return k;
}
/* the visual format language: "H:|-[a]-(>=8)-[b(==a)]-|", "V:|-20@750-[c(44)]" ... */
typedef struct { NSLayoutRelation rel; CGFloat c; id view; NSLayoutPriority p; } VflPred;
static NSString *vfl_word(NSScanner *sc) {
    NSString *w = nil;
    [sc scanCharactersFromSet:[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_"] intoString:&w];
    return w;
}
static BOOL vfl_number(NSScanner *sc, NSDictionary *metrics, CGFloat *out) {
    double d;
    if ([sc scanDouble:&d]) { *out = d; return YES; }
    NSUInteger at = sc.scanLocation;
    NSString *w = vfl_word(sc);
    if (w && [metrics[w] respondsToSelector:@selector(doubleValue)]) { *out = [metrics[w] doubleValue]; return YES; }
    sc.scanLocation = at;
    return NO;
}
/* one predicate: (relation)? (constant | metric | view) (@priority)? */
static BOOL vfl_pred(NSScanner *sc, NSDictionary *metrics, NSDictionary *views, VflPred *p) {
    p->rel = NSLayoutRelationEqual; p->c = 0; p->view = nil; p->p = NSLayoutPriorityRequired;
    if ([sc scanString:@"==" intoString:NULL]) p->rel = NSLayoutRelationEqual;
    else if ([sc scanString:@">=" intoString:NULL]) p->rel = NSLayoutRelationGreaterThanOrEqual;
    else if ([sc scanString:@"<=" intoString:NULL]) p->rel = NSLayoutRelationLessThanOrEqual;
    if (!vfl_number(sc, metrics, &p->c)) {
        NSString *w = vfl_word(sc);
        if (!w || !views[w]) return NO;
        p->view = views[w];
    }
    if ([sc scanString:@"@" intoString:NULL]) { CGFloat pr; if (vfl_number(sc, metrics, &pr)) p->p = (NSLayoutPriority)pr; }
    return YES;
}
/* a list: a single predicate, or "(pred,pred,...)" */
static NSUInteger vfl_preds(NSScanner *sc, NSDictionary *metrics, NSDictionary *views, VflPred *out, NSUInteger max) {
    NSUInteger n = 0;
    if ([sc scanString:@"(" intoString:NULL]) {
        do { if (n < max && vfl_pred(sc, metrics, views, &out[n])) n++; } while ([sc scanString:@"," intoString:NULL]);
        [sc scanString:@")" intoString:NULL];
    } else if (vfl_pred(sc, metrics, views, &out[0])) n = 1;
    return n;
}
/* b.lead (rel) a.trail + gap (the superview's own edges when a or b is it) */
static void vfl_connect(NSMutableArray *out, id a, BOOL aSuper, id b, BOOL bSuper, const VflPred *gap, NSUInteger ngap, BOOL pending, BOOL standard,
                        NSLayoutAttribute lead, NSLayoutAttribute trail) {
    VflPred one = {NSLayoutRelationEqual, 0, nil, NSLayoutPriorityRequired};
    if (!pending) { gap = &one; ngap = 1; }
    else if (standard) { one.c = (aSuper || bSuper) ? 20 : 8; gap = &one; ngap = 1; }
    for (NSUInteger i = 0; i < ngap; i++) {
        NSLayoutConstraint *c = [NSLayoutConstraint constraintWithItem:b attribute:bSuper ? trail : lead relatedBy:gap[i].rel toItem:a
                                                             attribute:aSuper ? lead : trail multiplier:1 constant:gap[i].c];
        c.priority = gap[i].p;
        [out addObject:c];
    }
}
+ (NSArray *)constraintsWithVisualFormat:(NSString *)f options:(NSLayoutFormatOptions)o metrics:(NSDictionary *)metrics views:(NSDictionary *)views {
    NSMutableArray *out = [NSMutableArray array];
    NSScanner *sc = [NSScanner scannerWithString:[f stringByReplacingOccurrencesOfString:@" " withString:@""]];
    sc.charactersToBeSkipped = nil;
    BOOL vertical = NO;
    if ([sc scanString:@"V:" intoString:NULL]) vertical = YES; else [sc scanString:@"H:" intoString:NULL];
    NSLayoutAttribute lead = vertical ? NSLayoutAttributeTop : NSLayoutAttributeLeading, trail = vertical ? NSLayoutAttributeBottom : NSLayoutAttributeTrailing,
                      size = vertical ? NSLayoutAttributeHeight : NSLayoutAttributeWidth;
    id prev = nil;           /* the item the next connection starts at (a view, or the superview) */
    BOOL prevIsSuper = NO;
    VflPred gap[4]; NSUInteger ngap = 0; BOOL pendingGap = NO, standard = NO;
    NSMutableArray *chain = [NSMutableArray array];
    NSView *superview = nil;
    for (id v in views.allValues) if ([v isKindOfClass:[NSView class]] && [v superview]) { superview = [v superview]; break; }
    while (!sc.isAtEnd) {
        if ([sc scanString:@"|" intoString:NULL]) {
            if (prev) vfl_connect(out, prev, prevIsSuper, superview, YES, gap, ngap, pendingGap, standard, lead, trail);
            prev = superview; prevIsSuper = YES; pendingGap = NO; standard = NO;
        } else if ([sc scanString:@"-" intoString:NULL]) {
            pendingGap = YES; standard = YES;
            NSUInteger at = sc.scanLocation;
            ngap = vfl_preds(sc, metrics, views, gap, 4);
            if (ngap) { standard = NO; [sc scanString:@"-" intoString:NULL]; } else sc.scanLocation = at;
        } else if ([sc scanString:@"[" intoString:NULL]) {
            NSString *name = vfl_word(sc);
            id view = name ? views[name] : nil;
            VflPred sp[4]; NSUInteger nsp = 0;
            if ([sc scanString:@"(" intoString:NULL]) {
                do { if (nsp < 4 && vfl_pred(sc, metrics, views, &sp[nsp])) nsp++; } while ([sc scanString:@"," intoString:NULL]);
                [sc scanString:@")" intoString:NULL];
            }
            [sc scanString:@"]" intoString:NULL];
            if (!view) { NSLog(@"*** VFL: no view named %@ in %@", name, f); return @[]; }
            for (NSUInteger i = 0; i < nsp; i++) {
                NSLayoutConstraint *c = sp[i].view
                    ? [NSLayoutConstraint constraintWithItem:view attribute:size relatedBy:sp[i].rel toItem:sp[i].view attribute:size multiplier:1 constant:0]
                    : [NSLayoutConstraint constraintWithItem:view attribute:size relatedBy:sp[i].rel toItem:nil attribute:NSLayoutAttributeNotAnAttribute multiplier:1 constant:sp[i].c];
                c.priority = sp[i].p;
                [out addObject:c];
            }
            if (prev) vfl_connect(out, prev, prevIsSuper, view, NO, gap, ngap, pendingGap, standard, lead, trail);
            prev = view; prevIsSuper = NO; pendingGap = NO; standard = NO;
            [chain addObject:view];
        } else { NSLog(@"*** VFL: cannot parse %@ at %lu", f, (unsigned long)sc.scanLocation); return out; }
    }
    /* options: align every view of the chain to the first on these attributes */
    for (NSLayoutAttribute a = 1; a <= 12; a++) {
        if (!(o & (1u << a)) || chain.count < 2) continue;
        NSLayoutAttribute attr = a == 11 ? NSLayoutAttributeLastBaseline : a;
        for (NSUInteger i = 1; i < chain.count; i++)
            [out addObject:[NSLayoutConstraint constraintWithItem:chain[i] attribute:attr relatedBy:NSLayoutRelationEqual toItem:chain[0] attribute:attr multiplier:1 constant:0]];
    }
    return out;
}
- (void)_mwSetActiveFlag:(BOOL)a { _active = a; }
+ (void)activateConstraints:(NSArray *)c { for (NSLayoutConstraint *k in c) k.active = YES; }
+ (void)deactivateConstraints:(NSArray *)c { for (NSLayoutConstraint *k in c) k.active = NO; }
- (void)dealloc { [_identifier release]; [super dealloc]; }
- (void)_mwRelayout {
    for (id i in @[_first ? _first : [NSNull null], _second ? _second : [NSNull null]])
        if ([i isKindOfClass:[NSView class]]) { [i setNeedsLayout:YES]; [[i superview] setNeedsLayout:YES]; }
}
- (void)setActive:(BOOL)a {
    if (a == _active) return;
    _active = a;
    NSView *v = [_first isKindOfClass:[NSView class]] ? _first : nil;
    if (a) [v addConstraint:self]; else [v removeConstraint:self];
    [self _mwRelayout];
}
- (void)setConstant:(CGFloat)c { if (c == _constant) return; _constant = c; [self _mwRelayout]; }
- (void)setPriority:(NSLayoutPriority)p { _priority = p; [self _mwRelayout]; }
@end
@implementation NSLayoutAnchor { @public id _item; NSLayoutAttribute _attr; }
+ (instancetype)_mw:(id)item attr:(NSLayoutAttribute)a { NSLayoutAnchor *x = [[[self alloc] init] autorelease]; x->_item = item; x->_attr = a; return x; }
- (NSLayoutConstraint *)_mwTo:(NSLayoutAnchor *)a rel:(NSLayoutRelation)r m:(CGFloat)m c:(CGFloat)c {
    return [NSLayoutConstraint constraintWithItem:_item attribute:_attr relatedBy:r toItem:a ? a->_item : nil
                                        attribute:a ? a->_attr : NSLayoutAttributeNotAnAttribute multiplier:m constant:c];
}
- (NSLayoutConstraint *)constraintEqualToAnchor:(NSLayoutAnchor *)a { return [self _mwTo:a rel:NSLayoutRelationEqual m:1 c:0]; }
- (NSLayoutConstraint *)constraintGreaterThanOrEqualToAnchor:(NSLayoutAnchor *)a { return [self _mwTo:a rel:NSLayoutRelationGreaterThanOrEqual m:1 c:0]; }
- (NSLayoutConstraint *)constraintLessThanOrEqualToAnchor:(NSLayoutAnchor *)a { return [self _mwTo:a rel:NSLayoutRelationLessThanOrEqual m:1 c:0]; }
- (NSLayoutConstraint *)constraintEqualToAnchor:(NSLayoutAnchor *)a constant:(CGFloat)c { return [self _mwTo:a rel:NSLayoutRelationEqual m:1 c:c]; }
- (NSLayoutConstraint *)constraintGreaterThanOrEqualToAnchor:(NSLayoutAnchor *)a constant:(CGFloat)c { return [self _mwTo:a rel:NSLayoutRelationGreaterThanOrEqual m:1 c:c]; }
- (NSLayoutConstraint *)constraintLessThanOrEqualToAnchor:(NSLayoutAnchor *)a constant:(CGFloat)c { return [self _mwTo:a rel:NSLayoutRelationLessThanOrEqual m:1 c:c]; }
@end
@implementation NSLayoutXAxisAnchor
- (NSLayoutConstraint *)constraintEqualToSystemSpacingAfterAnchor:(NSLayoutXAxisAnchor *)a multiplier:(CGFloat)m { return [self _mwTo:a rel:NSLayoutRelationEqual m:1 c:8 * m]; }
@end
@implementation NSLayoutYAxisAnchor
- (NSLayoutConstraint *)constraintEqualToSystemSpacingBelowAnchor:(NSLayoutYAxisAnchor *)a multiplier:(CGFloat)m { return [self _mwTo:a rel:NSLayoutRelationEqual m:1 c:8 * m]; }
@end
@implementation NSLayoutDimension
- (NSLayoutConstraint *)constraintEqualToConstant:(CGFloat)c {
    if ([_item isKindOfClass:[NSView class]]) { /* the one constraint worth honoring without a solver: a fixed size */
        NSView *v = _item; NSSize s = v.frame.size;
        if (_attr == NSLayoutAttributeWidth) s.width = c; else s.height = c;
        [v setFrameSize:s];
    }
    return [self _mwTo:nil rel:NSLayoutRelationEqual m:1 c:c];
}
- (NSLayoutConstraint *)constraintGreaterThanOrEqualToConstant:(CGFloat)c { return [self _mwTo:nil rel:NSLayoutRelationGreaterThanOrEqual m:1 c:c]; }
- (NSLayoutConstraint *)constraintLessThanOrEqualToConstant:(CGFloat)c { return [self _mwTo:nil rel:NSLayoutRelationLessThanOrEqual m:1 c:c]; }
- (NSLayoutConstraint *)constraintEqualToAnchor:(NSLayoutDimension *)a multiplier:(CGFloat)m { return [self _mwTo:a rel:NSLayoutRelationEqual m:m c:0]; }
- (NSLayoutConstraint *)constraintEqualToAnchor:(NSLayoutDimension *)a multiplier:(CGFloat)m constant:(CGFloat)c { return [self _mwTo:a rel:NSLayoutRelationEqual m:m c:c]; }
- (NSLayoutConstraint *)constraintGreaterThanOrEqualToAnchor:(NSLayoutDimension *)a multiplier:(CGFloat)m { return [self _mwTo:a rel:NSLayoutRelationGreaterThanOrEqual m:m c:0]; }
- (NSLayoutConstraint *)constraintLessThanOrEqualToAnchor:(NSLayoutDimension *)a multiplier:(CGFloat)m { return [self _mwTo:a rel:NSLayoutRelationLessThanOrEqual m:m c:0]; }
@end
#define ANCHORS(cls) \
- (NSLayoutXAxisAnchor *)leadingAnchor { return [NSLayoutXAxisAnchor _mw:self attr:NSLayoutAttributeLeading]; } \
- (NSLayoutXAxisAnchor *)trailingAnchor { return [NSLayoutXAxisAnchor _mw:self attr:NSLayoutAttributeTrailing]; } \
- (NSLayoutXAxisAnchor *)leftAnchor { return [NSLayoutXAxisAnchor _mw:self attr:NSLayoutAttributeLeft]; } \
- (NSLayoutXAxisAnchor *)rightAnchor { return [NSLayoutXAxisAnchor _mw:self attr:NSLayoutAttributeRight]; } \
- (NSLayoutXAxisAnchor *)centerXAnchor { return [NSLayoutXAxisAnchor _mw:self attr:NSLayoutAttributeCenterX]; } \
- (NSLayoutYAxisAnchor *)topAnchor { return [NSLayoutYAxisAnchor _mw:self attr:NSLayoutAttributeTop]; } \
- (NSLayoutYAxisAnchor *)bottomAnchor { return [NSLayoutYAxisAnchor _mw:self attr:NSLayoutAttributeBottom]; } \
- (NSLayoutYAxisAnchor *)centerYAnchor { return [NSLayoutYAxisAnchor _mw:self attr:NSLayoutAttributeCenterY]; } \
- (NSLayoutDimension *)widthAnchor { return [NSLayoutDimension _mw:self attr:NSLayoutAttributeWidth]; } \
- (NSLayoutDimension *)heightAnchor { return [NSLayoutDimension _mw:self attr:NSLayoutAttributeHeight]; }
@interface NSLayoutAnchor (MW) + (instancetype)_mw:(id)item attr:(NSLayoutAttribute)a; @end
@implementation NSLayoutGuide
ANCHORS(NSLayoutGuide)
- (NSRect)frame { return _owningView ? (_mwSafeArea ? _owningView.safeAreaRect : _owningView.bounds) : NSZeroRect; }
- (void)dealloc { [_identifier release]; [super dealloc]; }
@end
@implementation NSView (MWAnchors)
ANCHORS(NSView)
- (NSLayoutYAxisAnchor *)firstBaselineAnchor { return [NSLayoutYAxisAnchor _mw:self attr:NSLayoutAttributeFirstBaseline]; }
- (NSLayoutYAxisAnchor *)lastBaselineAnchor { return [NSLayoutYAxisAnchor _mw:self attr:NSLayoutAttributeLastBaseline]; }
@end
@implementation NSView (NSLayoutGuideSupport)
- (void)addLayoutGuide:(NSLayoutGuide *)g { g.owningView = self; }
- (void)removeLayoutGuide:(NSLayoutGuide *)g { g.owningView = nil; }
- (NSArray *)layoutGuides { return @[]; }
- (NSLayoutGuide *)safeAreaLayoutGuide { NSLayoutGuide *g = [[[NSLayoutGuide alloc] init] autorelease]; g.owningView = self; g->_mwSafeArea = YES; return g; }
- (NSLayoutGuide *)layoutMarginsGuide { return [self safeAreaLayoutGuide]; }
@end
@implementation NSAnimationContext
+ (NSAnimationContext *)currentContext { static NSAnimationContext *c; if (!c) c = [[self alloc] init]; return c; }
/* no animations: the changes apply at once, the completion runs on the next pass of the main loop */
+ (void)runAnimationGroup:(void (^)(NSAnimationContext *))changes completionHandler:(void (^)(void))done {
    if (changes) changes([self currentContext]);
    if (done) dispatch_async(dispatch_get_main_queue(), done);
}
+ (void)runAnimationGroup:(void (^)(NSAnimationContext *))changes { [self runAnimationGroup:changes completionHandler:nil]; }
+ (void)beginGrouping { } + (void)endGrouping { }
@end

/* ======================================================================= controls
 * Drawn in an approximation of the macOS appearance, light or dark. Setters that change what a control shows mark it for display. */
static NSColor *W(CGFloat a) { return [NSColor colorWithWhite:mw_dark() ? 1 : 0 alpha:mw_dark() ? a : a * 0.75]; }   /* a shade over the background */
static NSFont *cfont(NSControl *c) { return c.font ? c.font : [NSFont systemFontOfSize:[NSFont systemFontSizeForControlSize:c.controlSize]]; }
static BOOL inside(NSView *v, NSEvent *e) { return NSMouseInRect([v convertPoint:e.locationInWindow fromView:nil], v.bounds, v.isFlipped); }
static NSPoint local(NSView *v, NSEvent *e) { return [v convertPoint:e.locationInWindow fromView:nil]; }
static NSRect center_rect(NSRect b, CGFloat w, CGFloat h) { return NSMakeRect(b.origin.x + (b.size.width - w) / 2, b.origin.y + (b.size.height - h) / 2, w, h); }
#define SET_OBJ(Name, ivar, Type) - (void)set##Name:(Type)v { [v retain]; [ivar release]; ivar = v; self.needsDisplay = YES; }
#define SET_VAL(Name, ivar, Type) - (void)set##Name:(Type)v { ivar = v; self.needsDisplay = YES; }

@implementation NSCell { NSString *_title; NSAttributedString *_attributedStringValue; }
- (instancetype)init { if ((self = [super init])) { _enabled = YES; _type = 1; } return self; }
- (instancetype)initTextCell:(NSString *)s { if ((self = [self init])) self.stringValue = s; return self; }
- (instancetype)initImageCell:(NSImage *)i { if ((self = [self init])) { _type = 2; self.image = i; } return self; }
- (void)dealloc { [_stringValue release]; [_title release]; [_objectValue release]; [_font release]; [_image release]; [_attributedStringValue release];
    [_formatter release]; [_representedObject release]; [_menu release]; [_keyEquivalent release]; [super dealloc]; }
- (id)copyWithZone:(NSZone *)z {
    NSCell *c = [[[self class] alloc] init];
    c.objectValue = _objectValue; c.state = _state; c.font = _font; c.alignment = _alignment; c.image = _image; c.enabled = _enabled;
    c.tag = _tag; c.action = _action; c.target = _target; c.formatter = _formatter; c.lineBreakMode = _lineBreakMode; c.controlView = _controlView;
    return c;
}
/* the value: objectValue, with the string form kept in step */
- (void)setObjectValue:(id)o {
    [o retain]; [_objectValue release]; _objectValue = o;
    NSString *s = _formatter && o ? [_formatter stringForObjectValue:o] : [o isKindOfClass:[NSString class]] ? o : [o isKindOfClass:[NSAttributedString class]] ? [o string] : [o description];
    [_stringValue release]; _stringValue = [s ?: @"" copy];
    [_controlView setNeedsDisplay:YES];
}
- (void)setStringValue:(NSString *)s { self.objectValue = [[s ?: @"" copy] autorelease]; }
- (NSComparisonResult)compare:(id)otherCell {
    if (![otherCell isKindOfClass:[NSCell class]])
        [NSException raise:@"NSBadComparisonException" format:@"NSCell comparison requires another cell"];
    return [(self.stringValue ?: @"") caseInsensitiveCompare:(((NSCell *)otherCell).stringValue ?: @"")];
}
- (NSString *)title { return _title ?: _stringValue ?: @""; }
- (void)setTitle:(NSString *)t { [_title release]; _title = [t copy]; if (_type != 2) self.stringValue = t; }
- (NSAttributedString *)attributedStringValue { return _attributedStringValue ?: [[[NSAttributedString alloc] initWithString:self.stringValue ?: @""] autorelease]; }
- (void)setAttributedStringValue:(NSAttributedString *)a { [_attributedStringValue release]; _attributedStringValue = [a copy]; self.stringValue = a.string; }
- (int)intValue { return [_objectValue respondsToSelector:@selector(intValue)] ? [_objectValue intValue] : 0; }
- (void)setIntValue:(int)v { self.objectValue = @(v); }
- (NSInteger)integerValue { return [_objectValue respondsToSelector:@selector(integerValue)] ? [_objectValue integerValue] : 0; }
- (void)setIntegerValue:(NSInteger)v { self.objectValue = @(v); }
- (float)floatValue { return [_objectValue respondsToSelector:@selector(floatValue)] ? [_objectValue floatValue] : 0; }
- (void)setFloatValue:(float)v { self.objectValue = @(v); }
- (double)doubleValue { return [_objectValue respondsToSelector:@selector(doubleValue)] ? [_objectValue doubleValue] : 0; }
- (void)setDoubleValue:(double)v { self.objectValue = @(v); }
- (BOOL)boolValue { return [_objectValue respondsToSelector:@selector(boolValue)] && [_objectValue boolValue]; }
- (void)setNextState { self.state = _state == NSControlStateValueOn ? NSControlStateValueOff : NSControlStateValueOn; }
- (NSInteger)nextState { return _state == NSControlStateValueOn ? NSControlStateValueOff : NSControlStateValueOn; }
- (BOOL)acceptsFirstResponder { return _enabled && !_refusesFirstResponder; }
- (NSInteger)interiorBackgroundStyle { return _backgroundStyle; }
- (NSSize)cellSize { return [self cellSizeForBounds:NSMakeRect(0, 0, 1e5, 1e5)]; }
- (NSSize)cellSizeForBounds:(NSRect)r {
    if (_type == 2 && _image) return _image.size;
    NSSize t = mw_text_size(self.stringValue, _font ?: [NSFont systemFontOfSize:13]);
    return NSMakeSize(ceil(t.width) + 4, ceil(t.height) + 2);
}
- (NSRect)drawingRectForBounds:(NSRect)r { return NSInsetRect(r, 2, 0); }
- (NSRect)titleRectForBounds:(NSRect)r { return [self drawingRectForBounds:r]; }
- (NSRect)imageRectForBounds:(NSRect)r { return r; }
- (void)drawWithFrame:(NSRect)f inView:(NSView *)v { [self drawInteriorWithFrame:f inView:v]; }
- (void)drawInteriorWithFrame:(NSRect)f inView:(NSView *)v {
    if (_type == 2 || ([_objectValue isKindOfClass:[NSImage class]])) { mw_draw_image(_image ?: _objectValue, [self imageRectForBounds:f], nil, _enabled ? 1 : 0.5); return; }
    NSColor *c = [self respondsToSelector:@selector(textColor)] ? [(id)self textColor] : nil;
    if (!c) c = _enabled ? [NSColor controlTextColor] : [NSColor disabledControlTextColor];
    mw_draw_text_in(self.stringValue, [self titleRectForBounds:f], _font ?: [NSFont systemFontOfSize:13], c, _alignment, _lineBreakMode ?: NSLineBreakByTruncatingTail, _wraps, YES);
}
- (void)highlight:(BOOL)f withFrame:(NSRect)r inView:(NSView *)v { _highlighted = f; [v setNeedsDisplay:YES]; }
- (BOOL)trackMouse:(NSEvent *)e inRect:(NSRect)r ofView:(NSView *)v untilMouseUp:(BOOL)u { return YES; }
- (NSRect)expansionFrameWithFrame:(NSRect)f inView:(NSView *)v { return NSZeroRect; }
- (NSUInteger)hitTestForEvent:(NSEvent *)e inRect:(NSRect)r ofView:(NSView *)v { return 1; }
- (void)resetCursorRect:(NSRect)r inView:(NSView *)v {}
- (void)endEditing:(NSText *)t {}
- (void)drawFocusRingMaskWithFrame:(NSRect)f inView:(NSView *)v {}
- (NSRect)focusRingMaskBoundsForFrame:(NSRect)f inView:(NSView *)v { return f; }
@end
@implementation NSControl
+ (Class)cellClass { return [NSCell class]; }
+ (void)setCellClass:(Class)c { }
- (instancetype)initWithFrame:(NSRect)r { if ((self = [super initWithFrame:r])) { _enabled = YES; _stringValue = @""; } return self; }
- (void)dealloc { [_stringValue release]; [_attributedStringValue release]; [_objectValue release]; [_font release]; [_formatter release]; [_cell release]; [super dealloc]; }
- (void)setStringValue:(NSString *)s {
    s = [[s ? s : @"" copy] autorelease];
    if ([s isEqualToString:_stringValue] && [_objectValue isEqual:s]) return;
    [_stringValue release]; _stringValue = [s retain]; [_objectValue release]; _objectValue = [s retain];
    [self invalidateIntrinsicContentSize]; self.needsDisplay = YES;
}
- (void)setAttributedStringValue:(NSAttributedString *)s { [_attributedStringValue release]; _attributedStringValue = [s copy]; self.stringValue = s.string; }
- (void)setObjectValue:(id)o { [o retain]; [_objectValue release]; _objectValue = o; [_stringValue release]; _stringValue = [((_formatter && o ? [_formatter stringForObjectValue:o] : nil) ?: [o description] ?: @"") copy]; self.needsDisplay = YES; }
- (int)intValue { return [_stringValue intValue]; }
- (void)setIntValue:(int)v { self.stringValue = [NSString stringWithFormat:@"%d", v]; }
- (NSInteger)integerValue { return [_stringValue integerValue]; }
- (void)setIntegerValue:(NSInteger)v { self.stringValue = [NSString stringWithFormat:@"%ld", (long)v]; }
- (float)floatValue { return [_stringValue floatValue]; }
- (void)setFloatValue:(float)v { self.stringValue = [NSString stringWithFormat:@"%.9g", v]; }
- (double)doubleValue { return [_stringValue doubleValue]; }
- (void)setDoubleValue:(double)v { self.stringValue = [NSString stringWithFormat:@"%.17g", v]; }
- (void)setFont:(NSFont *)f { [f retain]; [_font release]; _font = f; [self invalidateIntrinsicContentSize]; self.needsDisplay = YES; }
- (void)setControlSize:(NSControlSize)s { _controlSize = s; [self invalidateIntrinsicContentSize]; self.needsDisplay = YES; }
SET_VAL(Enabled, _enabled, BOOL)
SET_VAL(Highlighted, _highlighted, BOOL)
SET_VAL(Alignment, _alignment, NSTextAlignment)
SET_VAL(LineBreakMode, _lineBreakMode, NSLineBreakMode)
- (BOOL)sendAction:(SEL)a to:(id)t { return a ? [NSApp sendAction:a to:t from:self] : NO; }
- (void)performClick:(id)s { if (_enabled) [self sendAction:_action to:_target]; }
- (void)sizeToFit { NSSize s = [self intrinsicContentSize]; if (s.width > 0 && s.height > 0) [self setFrameSize:s]; }
- (NSSize)sizeThatFits:(NSSize)s { return [self intrinsicContentSize]; }
- (void)takeStringValueFrom:(id)s { self.stringValue = [s stringValue]; }
- (void)takeIntValueFrom:(id)s { self.intValue = [s intValue]; }
- (void)takeDoubleValueFrom:(id)s { self.doubleValue = [s doubleValue]; }
- (void)takeObjectValueFrom:(id)s { self.objectValue = [s objectValue]; }
- (void)takeFloatValueFrom:(id)s { self.floatValue = [s floatValue]; }
- (void)takeIntegerValueFrom:(id)s { self.integerValue = [s integerValue]; }
/* pressed while the mouse is down inside; a click is a release inside */
- (void)mouseDown:(NSEvent *)e { if (_enabled) self.highlighted = YES; }
- (void)mouseDragged:(NSEvent *)e { if (_enabled && inside(self, e) != _highlighted) self.highlighted = !_highlighted; }
- (void)mouseUp:(NSEvent *)e { self.highlighted = NO; if (inside(self, e)) [self performClick:self]; }
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return YES; }
- (NSText *)currentEditor { return nil; }
- (BOOL)abortEditing { return NO; }
- (void)validateEditing { }
- (void)endEditing:(NSText *)t { }
@end

#include "button_content_layout.h"
#include "button_state_model.h"
_Static_assert((unsigned)NSNoImage==MWButtonNoImage && (unsigned)NSImageOnly==MWButtonImageOnly &&
    (unsigned)NSImageLeft==MWButtonImageLeft && (unsigned)NSImageRight==MWButtonImageRight &&
    (unsigned)NSImageBelow==MWButtonImageBelow && (unsigned)NSImageAbove==MWButtonImageAbove &&
    (unsigned)NSImageOverlaps==MWButtonImageOverlaps && (unsigned)NSImageLeading==MWButtonImageLeading &&
    (unsigned)NSImageTrailing==MWButtonImageTrailing,"button position enum contract");
@implementation NSButton { NSButtonType _type; }
+ (instancetype)buttonWithTitle:(NSString *)t target:(id)tg action:(SEL)a {
    NSButton *b = [[[self alloc] initWithFrame:NSZeroRect] autorelease];
    b.title = t; b.target = tg; b.action = a; b.bezelStyle = NSBezelStyleRounded; [b sizeToFit];
    return b;
}
+ (instancetype)buttonWithImage:(NSImage *)i target:(id)tg action:(SEL)a { NSButton *b = [self buttonWithTitle:@"" target:tg action:a]; b.image = i; b.imagePosition=NSImageOnly; [b sizeToFit]; return b; }
+ (instancetype)buttonWithTitle:(NSString *)t image:(NSImage *)i target:(id)tg action:(SEL)a { NSButton *b = [self buttonWithTitle:t target:tg action:a]; b.image = i; b.imagePosition=NSImageLeading; [b sizeToFit]; return b; }
+ (instancetype)checkboxWithTitle:(NSString *)t target:(id)tg action:(SEL)a { NSButton *b = [self buttonWithTitle:t target:tg action:a]; [b setButtonType:NSButtonTypeSwitch]; [b sizeToFit]; return b; }
+ (instancetype)radioButtonWithTitle:(NSString *)t target:(id)tg action:(SEL)a { NSButton *b = [self buttonWithTitle:t target:tg action:a]; [b setButtonType:NSButtonTypeRadio]; [b sizeToFit]; return b; }
- (instancetype)initWithFrame:(NSRect)r { if ((self = [super initWithFrame:r])) { _title = @"Button"; _bordered = YES; _keyEquivalent = @""; _keyEquivalentModifierMask = 0; } return self; }
- (void)dealloc {
    [_title release]; [_alternateTitle release]; [_keyEquivalent release]; [_attributedTitle release]; [_image release]; [_alternateImage release];
    [_bezelColor release]; [_contentTintColor release]; [super dealloc];
}
- (NSInteger)_mwButtonType { return (NSInteger)_type; }
- (void)setButtonType:(NSButtonType)t { _type = t; [self invalidateIntrinsicContentSize]; self.needsDisplay = YES; }
- (void)setTitle:(NSString *)t { [_title release]; _title = [t ? t : @"" copy]; [self invalidateIntrinsicContentSize]; self.needsDisplay = YES; }
- (void)setAttributedTitle:(NSAttributedString *)t { [_attributedTitle release]; _attributedTitle = [t copy]; self.title = t.string; }
- (void)setImage:(NSImage *)i { [i retain]; [_image release]; _image = i; [self invalidateIntrinsicContentSize]; self.needsDisplay = YES; }
SET_OBJ(ContentTintColor, _contentTintColor, NSColor *)
SET_OBJ(BezelColor, _bezelColor, NSColor *)
- (BOOL)_mwOrdinaryButtonValue {
    /* A pop-up carries its own selected item model. The existing pressure
       controls also have distinct value semantics; leave those untouched. */
    return ![self isKindOfClass:[NSPopUpButton class]] &&
        _type!=NSButtonTypeAccelerator && _type!=NSButtonTypeMultiLevelAccelerator;
}
- (void)setState:(NSControlStateValue)s {
    NSControlStateValue normalized=[self _mwOrdinaryButtonValue] ?
        (NSControlStateValue)mw_button_state_integer((long)s,_allowsMixedState):s;
    if (_state!=normalized) { _state=normalized; self.needsDisplay=YES; }
}
- (void)setAllowsMixedState:(BOOL)allow {
    if (_allowsMixedState==allow) return;
    _allowsMixedState=allow;
    if ([self _mwOrdinaryButtonValue]) self.state=_state;
    self.needsDisplay=YES;
}
SET_VAL(Bordered, _bordered, BOOL)
SET_VAL(Transparent, _transparent, BOOL)
- (void)setImagePosition:(NSInteger)p {
    if (_imagePosition==p) return;
    _imagePosition=p; [self invalidateIntrinsicContentSize]; self.needsDisplay=YES;
}
SET_VAL(ImageHugsTitle, _imageHugsTitle, BOOL)
- (NSString *)stringValue { return [NSString stringWithFormat:@"%ld", (long)_state]; }
- (NSInteger)integerValue { return _state; }
- (int)intValue { return (int)_state; }
- (void)setIntValue:(int)v { self.state = v; }
- (void)setIntegerValue:(NSInteger)v { self.state = v; }
- (id)objectValue {
    if (![self _mwOrdinaryButtonValue]) return [super objectValue];
    return _state==NSControlStateValueMixed ? @(-1) : [NSNumber numberWithBool:_state==NSControlStateValueOn];
}
- (void)setObjectValue:(id)v {
    if (![self _mwOrdinaryButtonValue]) { [super setObjectValue:v]; return; }
    self.state=v ? ([v respondsToSelector:@selector(intValue)]?[v intValue]:1):0;
}
- (double)doubleValue { return [self _mwOrdinaryButtonValue]?(double)_state:[super doubleValue]; }
- (float)floatValue { return [self _mwOrdinaryButtonValue]?(float)_state:[super floatValue]; }
- (void)setDoubleValue:(double)v {
    if (![self _mwOrdinaryButtonValue]) { [super setDoubleValue:v]; return; }
    self.state=(NSControlStateValue)mw_button_state_numeric(v,_allowsMixedState);
}
- (void)setFloatValue:(float)v {
    if (![self _mwOrdinaryButtonValue]) { [super setFloatValue:v]; return; }
    self.doubleValue=v;
}
- (void)setStringValue:(NSString *)v {
    if (![self _mwOrdinaryButtonValue]) { [super setStringValue:v]; return; }
    self.state=[v intValue];
}
- (void)setNextState {
    if (_type == NSButtonTypeSwitch || _type == NSButtonTypePushOnPushOff || _type == NSButtonTypeToggle || _type == NSButtonTypeOnOff)
        self.state=(NSControlStateValue)mw_button_next_state((int)_state,_allowsMixedState);
    else if (_type == NSButtonTypeRadio) {
        self.state = NSControlStateValueOn;
        /* radio buttons with the same action in the same superview form a group */
        for (NSView *v in self.superview.subviews)
            if (v != self && [v isKindOfClass:[NSButton class]] && ((NSButton *)v)->_type == NSButtonTypeRadio && ((NSButton *)v).action == self.action) ((NSButton *)v).state = NSControlStateValueOff;
    }
}
- (void)performClick:(id)s { if (!self.isEnabled) return; [self setNextState]; [super performClick:s]; }
- (void)highlight:(BOOL)f { self.highlighted = f; }
- (BOOL)validateUserInterfaceItem:(id)i { return YES; }
- (BOOL)performKeyEquivalent:(NSEvent *)e {
    if (![_keyEquivalent length] || !self.isEnabled || self.isHiddenOrHasHiddenAncestor) return NO;
    NSEventModifierFlags m = e.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption);
    if (![e.charactersIgnoringModifiers isEqualToString:_keyEquivalent] || m != (_keyEquivalentModifierMask & (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption))) return NO;
    [self performClick:self];
    return YES;
}
- (BOOL)_mwCheck { return _type == NSButtonTypeSwitch || _type == NSButtonTypeRadio; }
- (NSSize)_mwButtonImageSize {
    if (!_image || _imagePosition==NSNoImage) return NSZeroSize;
    if ([_image respondsToSelector:@selector(_mwSymbol)] && [(id)_image _mwSymbol]) {
        CGFloat side=cfont(self).pointSize*1.3;
        return NSMakeSize(side,side);
    }
    return _image.size;
}
- (NSSize)intrinsicContentSize {
    NSSize t = [_title length] ? text_size(_title,cfont(self)) : NSZeroSize;
    if ([self _mwCheck]) return NSMakeSize(ceil(t.width)+22,18);
    NSSize i=[self _mwButtonImageSize];
    MWButtonSize n=mw_button_natural((MWButtonSize){i.width,i.height},(MWButtonSize){t.width,t.height},(unsigned)_imagePosition,4);
    BOOL titleShown=_imagePosition!=NSImageOnly && t.width>0 && t.height>0;
    CGFloat h=self.controlSize==NSControlSizeSmall?19:self.controlSize==NSControlSizeMini?16:21;
    BOOL imageShown=i.width>0 && i.height>0;
    CGFloat width=mw_button_fitting_width(n,titleShown,imageShown,_bordered);
    if (!_bordered && imageShown && !titleShown) return NSMakeSize(width,ceil(n.h)+4);
    return NSMakeSize(width,fmax(h,ceil(n.h)+4));
}
- (void)drawRect:(NSRect)r {
    if (_transparent) return;
    NSRect b = self.bounds;
    BOOL en = self.isEnabled, on = _state == NSControlStateValueOn;
    NSFont *f = cfont(self);
    NSColor *text = en ? [NSColor labelColor] : [NSColor disabledControlTextColor];
    if ([self _mwCheck]) {
        NSRect box = NSMakeRect(b.origin.x + 1, b.origin.y + (b.size.height - 14) / 2, 14, 14);
        BOOL filled = on || _state == NSControlStateValueMixed;
        if (_type == NSButtonTypeRadio) {
            NSBezierPath *o = [NSBezierPath bezierPathWithOvalInRect:box];
            [(filled ? [NSColor controlAccentColor] : W(self.isHighlighted ? 0.3 : 0.15)) setFill]; [o fill];
            if (!filled) { [W(0.3) setStroke]; o.lineWidth = 1; [o stroke]; }
            else { [[NSColor whiteColor] setFill]; [[NSBezierPath bezierPathWithOvalInRect:center_rect(box, 6, 6)] fill]; }
        } else {
            mw_fill_round(box, 3.5, filled ? [NSColor controlAccentColor] : W(self.isHighlighted ? 0.3 : 0.15));
            if (!filled) mw_stroke_round(box, 3.5, 1, W(0.3));
            [[NSColor whiteColor] setStroke];
            NSBezierPath *p = [NSBezierPath bezierPath];
            p.lineWidth = 2; p.lineCapStyle = NSLineCapStyleRound; p.lineJoinStyle = NSLineJoinStyleRound;
            BOOL up = !self.isFlipped;
            CGFloat x = box.origin.x, y = box.origin.y, k = up ? 1 : -1, y0 = up ? y : NSMaxY(box);
            if (_state == NSControlStateValueMixed) { [p moveToPoint:NSMakePoint(x + 3.5, y + 7)]; [p lineToPoint:NSMakePoint(x + 10.5, y + 7)]; [p stroke]; }
            else if (on) {
                [p moveToPoint:NSMakePoint(x + 3.5, y0 + k * 7.5)]; [p lineToPoint:NSMakePoint(x + 6, y0 + k * 4.5)]; [p lineToPoint:NSMakePoint(x + 10.5, y0 + k * 10)];
                [p stroke];
            }
        }
        mw_draw_text_in(_title, NSMakeRect(b.origin.x + 20, b.origin.y, fmax(0, b.size.width - 20), b.size.height), f, text, NSTextAlignmentLeft,
                        NSLineBreakByTruncatingTail, NO, YES);
        return;
    }
    CGFloat ch = fmin(b.size.height,fmax(self.intrinsicContentSize.height,
                    self.controlSize==NSControlSizeMini?16:self.controlSize==NSControlSizeSmall?19:22));
    NSRect bezel = _bordered ? NSInsetRect(center_rect(b, b.size.width, ch), 1, 0) : b;
    if (_bordered) {
        BOOL deflt = [_keyEquivalent isEqualToString:@"\r"];
        BOOL toggled = on && (_type == NSButtonTypePushOnPushOff || _type == NSButtonTypeToggle || _type == NSButtonTypeOnOff);
        NSColor *fill = deflt ? [NSColor controlAccentColor] : _bezelColor ? _bezelColor : W(toggled ? 0.32 : 0.2);
        mw_fill_round(bezel, fmin(5, ch / 2), en ? fill : W(0.1));
        if (self.isHighlighted) mw_fill_round(bezel, fmin(5, ch / 2), W(0.15));
        if (deflt && en) text = [NSColor whiteColor];   /* on the accent color */
    } else if (self.isHighlighted) text = [text colorWithAlphaComponent:text.alphaComponent * 0.6];
    NSColor *content = _contentTintColor ? (en ? _contentTintColor : [_contentTintColor colorWithAlphaComponent:0.3]) : text;
    NSString *title=_imagePosition==NSImageOnly?@"":_title;
    NSSize ts=[title length]?text_size(title,f):NSZeroSize, is=[self _mwButtonImageSize];
    CGFloat pad=mw_button_horizontal_padding(ts.width>0&&ts.height>0,is.width>0&&is.height>0,_bordered);
    MWButtonRect inner=mw_button_inset((MWButtonRect){bezel.origin.x,bezel.origin.y,bezel.size.width,bezel.size.height},pad,2);
    MWButtonContents arranged=mw_button_place(inner,
        (MWButtonSize){is.width,is.height},(MWButtonSize){ts.width,ts.height},(unsigned)_imagePosition,4,
        self.imageHugsTitle,self.isFlipped,self.userInterfaceLayoutDirection==NSUserInterfaceLayoutDirectionRightToLeft);
    MWButtonRect ir=arranged.image,tr=arranged.title;
    if (_image && ir.w>0 && ir.h>0) mw_draw_image(_image,NSMakeRect(ir.x,ir.y,ir.w,ir.h),content,1);
    if (tr.w>0 && tr.h>0) mw_draw_text_in(title,NSMakeRect(tr.x,tr.y,tr.w,tr.h),f,content,NSTextAlignmentCenter,
                                          NSLineBreakByClipping,NO,YES);
}
@end

static NSString *mw_dots(NSUInteger n) { return [@"" stringByPaddingToLength:n withString:@"•" startingAtIndex:0]; }
/* A text field edits through its window's field editor, a text view laid over its text, as AppKit does: the first
 * responder while typing is that text view, and the field is its delegate. */
@implementation NSTextField { BOOL _mwWraps, _began, _committing; NSTextView *_editor; }
+ (instancetype)labelWithString:(NSString *)s {
    NSTextField *f = [[[self alloc] initWithFrame:NSZeroRect] autorelease];
    f.stringValue = s; f.editable = NO; f.selectable = NO; f.bezeled = NO; f.bordered = NO; f.drawsBackground = NO; [f sizeToFit];
    return f;
}
+ (instancetype)wrappingLabelWithString:(NSString *)s { NSTextField *f = [self labelWithString:s]; f.selectable = YES; f->_mwWraps = YES; return f; }
+ (instancetype)labelWithAttributedString:(NSAttributedString *)s { NSTextField *f = [self labelWithString:s.string]; f.attributedStringValue = s; return f; }
+ (instancetype)textFieldWithString:(NSString *)s {
    NSTextField *f = [[[self alloc] initWithFrame:NSZeroRect] autorelease];
    f.stringValue = s; f.editable = YES; f.selectable = YES; f.bezeled = YES; f.drawsBackground = YES;
    [f setFrameSize:NSMakeSize(96, 21)];
    return f;
}
- (instancetype)initWithFrame:(NSRect)r { if ((self = [super initWithFrame:r])) { _editable = YES; _selectable = YES; _bezeled = YES; } return self; }
- (void)dealloc { [self _mwDropEditor]; [_placeholderString release]; [_placeholderAttributedString release]; [_textColor release]; [_backgroundColor release]; [super dealloc]; }
SET_OBJ(TextColor, _textColor, NSColor *)
SET_OBJ(BackgroundColor, _backgroundColor, NSColor *)
SET_VAL(DrawsBackground, _drawsBackground, BOOL)
SET_VAL(Bezeled, _bezeled, BOOL)
SET_VAL(Bordered, _bordered, BOOL)
- (void)setPlaceholderString:(NSString *)s { [_placeholderString release]; _placeholderString = [s copy]; self.needsDisplay = YES; }
- (void)_mwSetWraps:(BOOL)w { _mwWraps = w; }
- (NSString *)_mwShownString { return self.stringValue; }
- (BOOL)_mwWrapping { return _mwWraps || (_maximumNumberOfLines != 1 && _preferredMaxLayoutWidth > 0); }
- (NSSize)intrinsicContentSize {
    NSFont *f = cfont(self);
    /* a wrapping label without preferredMaxLayoutWidth wraps at the width layout gave it (Auto Layout's automatic width) */
    CGFloat maxw = _preferredMaxLayoutWidth > 0 ? _preferredMaxLayoutWidth : _mwWraps && self.frame.size.width > 4 ? self.frame.size.width : 0;
    NSSize t = [self _mwWrapping] || maxw > 0 ? mw_text_size_wrapped(self.stringValue, f, maxw - 4) : text_size(self.stringValue, f);
    if (maxw > 0 && _preferredMaxLayoutWidth <= 0) t.width = fmin(t.width, maxw - 4);
    if (![self.stringValue length]) t.height = text_size(@"X", f).height;
    return _bezeled || _bordered ? NSMakeSize(fmax(ceil(t.width) + 8, 40), ceil(t.height) + 5) : NSMakeSize(ceil(t.width) + 4, ceil(t.height));
}
- (BOOL)acceptsFirstResponder { return (_editable || _selectable) && self.isEnabled; }
- (BOOL)becomeFirstResponder { self.needsDisplay = YES; return YES; }
- (BOOL)resignFirstResponder { self.needsDisplay = YES; return YES; }
- (void)selectText:(id)s { if ([self.window makeFirstResponder:self]) [_editor selectAll:nil]; }
- (BOOL)validateUserInterfaceItem:(id)i { return YES; }
/* the click that starts the editing also puts the caret (or the selection) where it is */
- (void)mouseDown:(NSEvent *)e { if ([self acceptsFirstResponder] && [self.window makeFirstResponder:self]) [_editor mouseDown:e]; }
- (void)mouseDragged:(NSEvent *)e { [_editor mouseDragged:e]; }
- (void)mouseUp:(NSEvent *)e { }

- (NSRect)_mwEditorFrame {
    BOOL field = _bezeled || _bordered;
    NSRect t = field ? NSInsetRect(self.bounds, 4, 1) : NSInsetRect(self.bounds, 2, 0);
    if ([self _mwWrapping]) return t;
    CGFloat a, d; mw_font_metrics(cfont(self), &a, &d);   /* one line, centered as drawRect: draws it */
    CGFloat h = fmin(ceil(a + d), t.size.height);
    return NSMakeRect(t.origin.x, t.origin.y + floor((t.size.height - h) / 2), t.size.width, h);
}
- (void)setFrameSize:(NSSize)s { [super setFrameSize:s]; if (_editor) _editor.frame = [self _mwEditorFrame]; }
- (void)_mwBeginEditing {
    NSTextView *t = (NSTextView *)[self.window fieldEditor:YES forObject:self];
    if (![t isKindOfClass:[NSTextView class]] || _editor) return;
    t.delegate = nil;
    [t _mwEditorForSingleLine:![self _mwWrapping] secure:[self isKindOfClass:[NSSecureTextField class]] alignment:self.alignment];
    t.editable = _editable; t.selectable = YES; t.textContainer.lineFragmentPadding = 0;
    t.string = @"";
    t.typingAttributes = @{NSFontAttributeName: cfont(self), NSForegroundColorAttributeName: _textColor ?: (_bezeled || _bordered) ? [NSColor textColor] : [NSColor labelColor]};
    t.frame = [self _mwEditorFrame];
    t.string = self.stringValue;
    _editor = [t retain]; _began = NO;
    [self addSubview:t];
    t.delegate = (id)self;
    if (![self.window makeFirstResponder:t]) { [self _mwDropEditor]; return; }
    [t selectAll:nil];   /* as with Tab; a click moves the caret right after */
    self.needsDisplay = YES;
}
- (void)_mwDropEditor {
    NSTextView *t = _editor; _editor = nil;
    if (!t) return;
    if ((id)t.delegate == self) t.delegate = nil;
    if (t.superview == self) [t removeFromSuperview];
    [t release];
}
- (NSText *)currentEditor { return (NSText *)_editor; }
- (void)validateEditing { if (_editor && self.formatter) [self _mwCommit]; }
- (BOOL)abortEditing {
    if (!_editor) return NO;
    [self _mwDropEditor];   /* the window itself gets the keys */
    self.needsDisplay = YES;
    return YES;
}
- (void)endEditing:(NSText *)t { if (t == (id)_editor) [self.window makeFirstResponder:nil]; }
- (void)_mwPost:(NSNotificationName)n to:(SEL)s movement:(NSNumber *)m {
    NSMutableDictionary *u = [NSMutableDictionary dictionary];
    if (_editor) u[@"NSFieldEditor"] = _editor;
    if (m) u[@"NSTextMovement"] = m;
    NSNotification *x = [NSNotification notificationWithName:n object:self userInfo:u];
    if ([(id)self.delegate respondsToSelector:s]) [(id)self.delegate performSelector:s withObject:x];
    [[NSNotificationCenter defaultCenter] postNotification:x];
}
/* the editor's text becomes the field's value (through its formatter, when it has one that reads it) */
- (void)_mwCommit {
    NSString *s = [[_editor.string copy] autorelease];
    id v = nil;
    _committing = YES;
    if (self.formatter && [self.formatter getObjectValue:&v forString:s errorDescription:NULL]) self.objectValue = v;
    else if (![s isEqualToString:self.stringValue]) self.stringValue = s;
    _committing = NO;
}
- (void)setStringValue:(NSString *)s {
    [super setStringValue:s];
    if (_editor && !_committing && ![_editor.string isEqualToString:self.stringValue]) _editor.string = self.stringValue;
}
- (void)setObjectValue:(id)o {
    [super setObjectValue:o];
    if (_editor && !_committing && ![_editor.string isEqualToString:self.stringValue]) _editor.string = self.stringValue;
}
/* the field editor's delegate */
- (BOOL)textShouldBeginEditing:(NSText *)t { return ![(id)self.delegate respondsToSelector:@selector(control:textShouldBeginEditing:)] || [(id)self.delegate control:self textShouldBeginEditing:t]; }
- (BOOL)textShouldEndEditing:(NSText *)t { return ![(id)self.delegate respondsToSelector:@selector(control:textShouldEndEditing:)] || [(id)self.delegate control:self textShouldEndEditing:t]; }
- (void)textDidBeginEditing:(NSNotification *)n { }
- (void)textDidChange:(NSNotification *)n {
    if (!_began) { _began = YES; [self _mwPost:NSControlTextDidBeginEditingNotification to:@selector(controlTextDidBeginEditing:) movement:nil]; }
    if (!self.formatter) [self _mwCommit];
    [self _mwPost:NSControlTextDidChangeNotification to:@selector(controlTextDidChange:) movement:nil];
    if ([self isKindOfClass:[NSSearchField class]]) [self sendAction:self.action to:self.target];   /* a search field searches while one types */
}
- (void)textDidEndEditing:(NSNotification *)n {
    if (!_editor) return;
    if (_editable) {
        [self _mwCommit];
        [self _mwPost:NSControlTextDidEndEditingNotification to:@selector(controlTextDidEndEditing:) movement:n.userInfo[@"NSTextMovement"]];
    }
    [self _mwDropEditor];
    _began = NO; self.needsDisplay = YES;
}
- (BOOL)textView:(NSTextView *)t doCommandBySelector:(SEL)s {
    if ([(id)self.delegate respondsToSelector:@selector(control:textView:doCommandBySelector:)] && [(id)self.delegate control:self textView:t doCommandBySelector:s]) return YES;
    if (s == @selector(insertNewline:)) {   /* the value is done: the action, and the text selected for the next one */
        if (!_editable) return YES;
        [[self retain] autorelease];
        [self _mwCommit];
        [self _mwPost:NSControlTextDidEndEditingNotification to:@selector(controlTextDidEndEditing:) movement:@0x10 /* NSReturnTextMovement */];
        _began = NO;
        [self sendAction:self.action to:self.target];
        [_editor selectAll:nil];
        return YES;
    }
    if (s == @selector(cancelOperation:)) {
        if ([self isKindOfClass:[NSSearchField class]] && [t.string length]) { [t selectAll:nil]; [t deleteBackward:nil]; }
        else [self.nextResponder doCommandBySelector:s];   /* closes a popover or a panel that wants it */
        return YES;
    }
    return NO;
}
/* called by an app on the field itself, not on its editor */
- (void)insertText:(id)s { if ([self.window makeFirstResponder:self]) { [_editor moveToEndOfDocument:nil]; [_editor insertText:s]; } }
- (void)drawRect:(NSRect)r {
    NSRect b = self.bounds;
    BOOL en = self.isEnabled, field = _bezeled || _bordered;
    if (field) {
        mw_fill_round(b, _bezeled ? 4 : 0, _drawsBackground ? (_backgroundColor ? _backgroundColor : [NSColor textBackgroundColor]) : W(0.05));
        BOOL focus = _editor && _editable;
        mw_stroke_round(b, _bezeled ? 4 : 0, focus ? 2 : 1, focus ? [NSColor keyboardFocusIndicatorColor] : W(0.2));
    } else if (_drawsBackground && _backgroundColor) mw_fill_round(b, 0, _backgroundColor);
    NSString *s = [self _mwShownString];
    if (_editor && [s length]) return;   /* the field editor, over it, draws the text */
    NSFont *f = cfont(self);
    NSColor *c = _textColor ? _textColor : field ? [NSColor textColor] : [NSColor labelColor];
    if (!en) c = [c colorWithAlphaComponent:c.alphaComponent * 0.35];
    if (![s length] && [_placeholderString length]) { s = _placeholderString; c = [NSColor placeholderTextColor]; }
    BOOL wrap = [self _mwWrapping] && !field;
    NSRect t = field ? NSInsetRect(b, 4, 1) : NSInsetRect(b, 2, 0);
    mw_draw_text_in(s, t, f, c, self.alignment, wrap ? self.lineBreakMode : (self.lineBreakMode == NSLineBreakByWordWrapping ? NSLineBreakByClipping : self.lineBreakMode),
                    wrap, field || !wrap);
}
@end
@implementation NSSecureTextField
- (NSString *)_mwShownString { return mw_dots([self.stringValue length]); }
@end
@implementation NSComboBox
+ (Class)cellClass { return [NSComboBoxCell class]; }
- (instancetype)initWithFrame:(NSRect)r {
    if ((self = [super initWithFrame:r])) {
        NSComboBoxCell *cell = [[[self class] cellClass] new];
        self.cell = cell; [cell release];
    }
    return self;
}
- (void)dealloc {
    if (self.cell.controlView == self) self.cell.controlView = nil;
    [super dealloc];
}
- (void)setCell:(NSCell *)cell {
    if (cell == [super cell]) return;
    if ([super cell].controlView == self) [super cell].controlView = nil;
    [super setCell:cell]; cell.controlView = self;
}
- (NSComboBoxCell *)_mwComboCell {
    if (!self.cell) {
        NSComboBoxCell *cell = [[[self class] cellClass] new];
        self.cell = cell; [cell release];
    }
    return [self.cell isKindOfClass:[NSComboBoxCell class]] ? (NSComboBoxCell *)self.cell : nil;
}
- (NSInteger)numberOfItems { return [self _mwComboCell].numberOfItems; }
- (NSInteger)indexOfSelectedItem { NSComboBoxCell *cell=[self _mwComboCell]; return cell?cell.indexOfSelectedItem:-1; }
- (NSArray *)objectValues { return [self _mwComboCell].objectValues ?: @[]; }
- (id)objectValueOfSelectedItem { return [self _mwComboCell].objectValueOfSelectedItem; }
- (void)addItemWithObjectValue:(id)value { [[self _mwComboCell] addItemWithObjectValue:value]; }
- (void)addItemsWithObjectValues:(NSArray *)values { [[self _mwComboCell] addItemsWithObjectValues:values]; }
- (void)insertItemWithObjectValue:(id)value atIndex:(NSInteger)index { [[self _mwComboCell] insertItemWithObjectValue:value atIndex:index]; }
- (void)removeItemWithObjectValue:(id)value { [[self _mwComboCell] removeItemWithObjectValue:value]; }
- (void)removeItemAtIndex:(NSInteger)index { [[self _mwComboCell] removeItemAtIndex:index]; }
- (void)removeAllItems { [[self _mwComboCell] removeAllItems]; }
- (id)itemObjectValueAtIndex:(NSInteger)index { return [[self _mwComboCell] itemObjectValueAtIndex:index]; }
- (NSInteger)indexOfItemWithObjectValue:(id)value { NSComboBoxCell *cell=[self _mwComboCell]; return cell?[cell indexOfItemWithObjectValue:value]:NSNotFound; }
- (void)selectItemAtIndex:(NSInteger)index { [[self _mwComboCell] selectItemAtIndex:index]; }
- (void)selectItemWithObjectValue:(id)value { [[self _mwComboCell] selectItemWithObjectValue:value]; }
- (void)deselectItemAtIndex:(NSInteger)index { [[self _mwComboCell] deselectItemAtIndex:index]; }
@end
@implementation NSSearchField
+ (Class)cellClass { return [NSSearchFieldCell class]; }
- (instancetype)initWithFrame:(NSRect)r {
    if ((self = [super initWithFrame:r])) {
        NSSearchFieldCell *cell = [[[self class] cellClass] new];
        self.cell = cell;
        [cell release];
    }
    return self;
}
- (void)dealloc {
    if (self.cell.controlView == self) self.cell.controlView = nil;
    [super dealloc];
}
- (void)setCell:(NSCell *)cell {
    if (cell == [super cell]) return;
    if ([super cell].controlView == self) [super cell].controlView = nil;
    [super setCell:cell];
    cell.controlView = self;
}
- (NSSearchFieldCell *)_mwSearchCell {
    if (!self.cell) {
        NSSearchFieldCell *cell = [[[self class] cellClass] new];
        self.cell = cell;
        [cell release];
    }
    return [self.cell isKindOfClass:[NSSearchFieldCell class]] ? (NSSearchFieldCell *)self.cell : nil;
}
- (NSInteger)maximumRecents { NSSearchFieldCell *cell = [self _mwSearchCell]; return cell ? cell.maximumRecents : 10; }
- (void)setMaximumRecents:(NSInteger)n { [self _mwSearchCell].maximumRecents = n; }
- (NSArray<NSString *> *)recentSearches { return [self _mwSearchCell].recentSearches ?: @[]; }
- (void)setRecentSearches:(NSArray<NSString *> *)items { [self _mwSearchCell].recentSearches = items; }
@end

@implementation NSSegmentedControl { NSMutableArray *_labels, *_widths, *_tags, *_images, *_enabledSegs; NSMutableArray *_sel; NSInteger _pressed; }
+ (instancetype)segmentedControlWithLabels:(NSArray *)l trackingMode:(NSSegmentSwitchTracking)m target:(id)t action:(SEL)a {
    NSSegmentedControl *c = [[[self alloc] initWithFrame:NSZeroRect] autorelease];
    c.segmentCount = (NSInteger)[l count];
    for (NSUInteger i = 0; i < [l count]; i++) [c setLabel:l[i] forSegment:(NSInteger)i];
    c.trackingMode = m; c.target = t; c.action = a;
    [c sizeToFit];
    return c;
}
+ (instancetype)segmentedControlWithImages:(NSArray *)i trackingMode:(NSSegmentSwitchTracking)m target:(id)t action:(SEL)a {
    NSMutableArray *l = [NSMutableArray array];
    for (NSUInteger k = 0; k < [i count]; k++) [l addObject:@""];
    NSSegmentedControl *c = [self segmentedControlWithLabels:l trackingMode:m target:t action:a];
    for (NSUInteger k = 0; k < [i count]; k++) [c setImage:i[k] forSegment:(NSInteger)k];
    return c;
}
- (instancetype)initWithFrame:(NSRect)r {
    if ((self = [super initWithFrame:r])) {
        _labels = [[NSMutableArray alloc] init]; _widths = [[NSMutableArray alloc] init]; _tags = [[NSMutableArray alloc] init];
        _images = [[NSMutableArray alloc] init]; _enabledSegs = [[NSMutableArray alloc] init]; _sel = [[NSMutableArray alloc] init];
        _selectedSegment = -1; _pressed = -1;
    }
    return self;
}
- (void)dealloc { [_labels release]; [_widths release]; [_tags release]; [_images release]; [_enabledSegs release]; [_sel release]; [_selectedSegmentBezelColor release]; [super dealloc]; }
- (void)_mwUpdateSelectedSegment {
    NSNumber *last = [_sel lastObject];
    _selectedSegment = last ? [last integerValue] : -1;
}
- (void)_mwCheckSelectionIndex:(NSInteger)s {
    if (s < 0 || s >= _segmentCount)
        [NSException raise:NSRangeException format:@"Segment index %ld outside %ld segments", (long)s, (long)_segmentCount];
}
- (void)setSegmentCount:(NSInteger)n {
    if (n < 0 || n > 2049) {
        [NSException raise:NSRangeException format:@"Segment count %ld outside 0...2049", (long)n]; return;
    }
    _segmentCount = n;
    while ((NSInteger)[_labels count] < n) { [_labels addObject:@""]; [_widths addObject:@0]; [_tags addObject:@0]; [_images addObject:[NSNull null]]; [_enabledSegs addObject:@YES]; }
    while ((NSInteger)[_labels count] > n) { [_labels removeLastObject]; [_widths removeLastObject]; [_tags removeLastObject]; [_images removeLastObject]; [_enabledSegs removeLastObject]; }
    // Remove deleted segments, retaining both membership and recency of survivors.
    for (NSUInteger i = [_sel count]; i > 0; --i)
        if ([[_sel objectAtIndex:i - 1] integerValue] >= n) [_sel removeObjectAtIndex:i - 1];
    [self _mwUpdateSelectedSegment];
    if (_pressed >= n) _pressed = -1;
    [self invalidateIntrinsicContentSize]; self.needsDisplay = YES;
}
- (void)setSelectedSegment:(NSInteger)s {
    if (s != -1) [self _mwCheckSelectionIndex:s];
    if (s == -1 || _trackingMode != NSSegmentSwitchTrackingSelectAny) [_sel removeAllObjects];
    if (s >= 0) {
        // A unique ordered list also records the most recent surviving selection.
        [_sel removeObject:@(s)];
        [_sel addObject:@(s)];
    }
    [self _mwUpdateSelectedSegment];
    self.needsDisplay = YES;
}
SET_VAL(SegmentDistribution, _segmentDistribution, NSSegmentDistribution)
SET_OBJ(SelectedSegmentBezelColor, _selectedSegmentBezelColor, NSColor *)
- (NSInteger)indexOfSelectedItem { return _selectedSegment; }
- (void)setLabel:(NSString *)l forSegment:(NSInteger)s { if (s >= 0 && s < _segmentCount) { _labels[(NSUInteger)s] = l ? l : @""; [self invalidateIntrinsicContentSize]; self.needsDisplay = YES; } }
- (NSString *)labelForSegment:(NSInteger)s { return s >= 0 && s < _segmentCount ? _labels[(NSUInteger)s] : nil; }
- (void)setWidth:(CGFloat)w forSegment:(NSInteger)s { if (s >= 0 && s < _segmentCount) { _widths[(NSUInteger)s] = @(w); [self invalidateIntrinsicContentSize]; self.needsDisplay = YES; } }
- (CGFloat)widthForSegment:(NSInteger)s { return s >= 0 && s < _segmentCount ? [_widths[(NSUInteger)s] doubleValue] : 0; }
- (void)setEnabled:(BOOL)e forSegment:(NSInteger)s { if (s >= 0 && s < _segmentCount) { _enabledSegs[(NSUInteger)s] = @(e); self.needsDisplay = YES; } }
- (BOOL)isEnabledForSegment:(NSInteger)s { return s >= 0 && s < _segmentCount && [_enabledSegs[(NSUInteger)s] boolValue]; }
- (void)setSelected:(BOOL)f forSegment:(NSInteger)s {
    [self _mwCheckSelectionIndex:s];
    // Momentary tracking has a transient active segment during its ordinary
    // action path. This public programmatic method does not set persistent selection.
    if (_trackingMode == NSSegmentSwitchTrackingMomentary) return;
    if (f) { [self setSelectedSegment:s]; return; }
    [_sel removeObject:@(s)];
    [self _mwUpdateSelectedSegment];
    self.needsDisplay = YES;
}
- (BOOL)isSelectedForSegment:(NSInteger)s {
    [self _mwCheckSelectionIndex:s];
    return [_sel containsObject:@(s)];
}
- (void)setImage:(NSImage *)i forSegment:(NSInteger)s { if (s >= 0 && s < _segmentCount) { _images[(NSUInteger)s] = i ? (id)i : [NSNull null]; [self invalidateIntrinsicContentSize]; self.needsDisplay = YES; } }
- (NSImage *)imageForSegment:(NSInteger)s { id i = s >= 0 && s < _segmentCount ? _images[(NSUInteger)s] : nil; return i == [NSNull null] ? nil : i; }
- (void)setToolTip:(NSString *)t forSegment:(NSInteger)s { }
- (void)setTag:(NSInteger)t forSegment:(NSInteger)s { if (s >= 0 && s < _segmentCount) _tags[(NSUInteger)s] = @(t); }
- (NSInteger)tagForSegment:(NSInteger)s { return s >= 0 && s < _segmentCount ? [_tags[(NSUInteger)s] integerValue] : 0; }
- (BOOL)selectSegmentWithTag:(NSInteger)t { for (NSInteger i = 0; i < _segmentCount; i++) if ([self tagForSegment:i] == t) { self.selectedSegment = i; return YES; } return NO; }
- (void)setMenu:(NSMenu *)m forSegment:(NSInteger)s { }
- (NSInteger)integerValue { return _selectedSegment; }
- (CGFloat)_mwNatural:(NSInteger)i {
    CGFloat w = [self widthForSegment:i];
    if (w > 0) return w;
    return fmax(text_size(_labels[(NSUInteger)i], cfont(self)).width + 18, [self imageForSegment:i] ? 30 : 0);
}
- (NSSize)intrinsicContentSize {
    CGFloat w = 0;
    for (NSInteger i = 0; i < _segmentCount; i++) w += [self _mwNatural:i];
    return NSMakeSize(ceil(w) + 2, self.controlSize == NSControlSizeMini ? 16 : self.controlSize == NSControlSizeSmall ? 20 : 24);
}
/* the segments' widths across the bounds: fixed ones stay, the others share the rest (equally or by their natural size) */
- (void)_mwWidths:(CGFloat *)out {
    CGFloat fixed = 0, natural = 0, avail = self.bounds.size.width - 2;
    NSInteger loose = 0;
    for (NSInteger i = 0; i < _segmentCount; i++) {
        if ([self widthForSegment:i] > 0) fixed += [self widthForSegment:i];
        else { natural += [self _mwNatural:i]; loose++; }
    }
    for (NSInteger i = 0; i < _segmentCount; i++) {
        if ([self widthForSegment:i] > 0) out[i] = [self widthForSegment:i];
        else if (_segmentDistribution == NSSegmentDistributionFillEqually) out[i] = (avail - fixed) / loose;
        else out[i] = natural > 0 && _segmentDistribution != NSSegmentDistributionFit ? [self _mwNatural:i] * (avail - fixed) / natural : [self _mwNatural:i];
    }
}
- (NSInteger)_mwSegmentAt:(NSPoint)p {
    CGFloat w[_segmentCount > 0 ? _segmentCount : 1], x = self.bounds.origin.x + 1;
    [self _mwWidths:w];
    for (NSInteger i = 0; i < _segmentCount; i++) { if (p.x >= x && p.x < x + w[i]) return i; x += w[i]; }
    return -1;
}
- (void)mouseDown:(NSEvent *)e {
    NSInteger s = [self _mwSegmentAt:local(self, e)];
    _pressed = self.isEnabled && [self isEnabledForSegment:s] ? s : -1;
    self.needsDisplay = YES;
}
- (void)mouseDragged:(NSEvent *)e { }
- (void)mouseUp:(NSEvent *)e {
    NSInteger s = [self _mwSegmentAt:local(self, e)], p = _pressed;
    _pressed = -1; self.needsDisplay = YES;
    if (s < 0 || s != p) return;
    if (_trackingMode == NSSegmentSwitchTrackingSelectAny) [self setSelected:![self isSelectedForSegment:s] forSegment:s];
    else self.selectedSegment = s;
    [self sendAction:self.action to:self.target];
    if (_trackingMode == NSSegmentSwitchTrackingMomentary) { [_sel removeAllObjects]; _selectedSegment = -1; }
}
- (void)drawRect:(NSRect)r {
    NSRect b = self.bounds;
    CGFloat h = fmin(b.size.height, [self intrinsicContentSize].height), w[_segmentCount > 0 ? _segmentCount : 1];
    NSRect track = center_rect(b, b.size.width, h);
    mw_fill_round(track, 6, W(0.1));
    [self _mwWidths:w];
    NSFont *f = cfont(self);
    CGFloat x = track.origin.x + 1;
    for (NSInteger i = 0; i < _segmentCount; i++) {
        NSRect seg = NSMakeRect(x, track.origin.y, w[i], h);
        BOOL sel = [self isSelectedForSegment:i], en = self.isEnabled && [self isEnabledForSegment:i];
        if (sel) mw_fill_round(NSInsetRect(seg, 1, 2), 5, en ? (_selectedSegmentBezelColor ? _selectedSegmentBezelColor : W(0.32)) : W(0.15));
        if (_pressed == i) mw_fill_round(NSInsetRect(seg, 1, 2), 5, W(0.12));
        if (i > 0 && !sel && ![self isSelectedForSegment:i - 1]) mw_fill_round(NSMakeRect(x - 0.5, seg.origin.y + h * 0.25, 1, h * 0.5), 0, W(0.15));
        NSColor *c = en ? [NSColor labelColor] : [NSColor tertiaryLabelColor];
        NSImage *img = [self imageForSegment:i];
        if (img) { CGFloat s = fmin(16, h - 6); mw_draw_image(img, center_rect(seg, s, s), c, 1); }
        else mw_draw_text_in(_labels[(NSUInteger)i], NSInsetRect(seg, 4, 0), f, c, NSTextAlignmentCenter, NSLineBreakByTruncatingTail, NO, YES);
        x += w[i];
    }
}
@end

@implementation NSSwitch
- (NSSize)intrinsicContentSize { return self.controlSize == NSControlSizeMini ? NSMakeSize(26, 15) : self.controlSize == NSControlSizeSmall ? NSMakeSize(32, 18) : NSMakeSize(38, 22); }
- (void)setState:(NSControlStateValue)s { _state = s; self.needsDisplay = YES; }
- (void)performClick:(id)s { if (!self.isEnabled) return; self.state = _state == NSControlStateValueOn ? NSControlStateValueOff : NSControlStateValueOn; [super performClick:s]; }
- (NSInteger)integerValue { return _state; }
- (void)drawRect:(NSRect)r {
    NSSize n = [self intrinsicContentSize];
    NSRect b = self.bounds;
    CGFloat h = fmin(b.size.height, n.height), w = fmin(b.size.width, h * n.width / n.height);
    NSRect track = center_rect(b, w, h);
    BOOL on = _state == NSControlStateValueOn;
    mw_fill_round(track, h / 2, on ? (self.isEnabled ? [NSColor controlAccentColor] : W(0.3)) : W(self.isHighlighted ? 0.3 : 0.2));
    CGFloat k = h - 3;
    NSRect knob = NSMakeRect(on ? NSMaxX(track) - 1.5 - k : track.origin.x + 1.5, track.origin.y + 1.5, k, k);
    [[NSColor colorWithWhite:mw_dark() ? 0.95 : 1 alpha:self.isEnabled ? 1 : 0.5] setFill];
    [[NSBezierPath bezierPathWithOvalInRect:knob] fill];
}
@end

@implementation NSSlider
/* Keep a slider's assigned numeric value as a number, not as the result
 * of formatting a double and parsing the resulting display string. String
 * assignments through NSControl still replace the object and its value. */
- (void)setDoubleValue:(double)value { self.objectValue = [NSNumber numberWithDouble:value]; }
- (double)doubleValue {
    id v = self.objectValue;
    return [v respondsToSelector:@selector(doubleValue)] ? [v doubleValue] : [super doubleValue];
}
+ (instancetype)sliderWithTarget:(id)t action:(SEL)a { return [self sliderWithValue:0 minValue:0 maxValue:1 target:t action:a]; }
+ (instancetype)sliderWithValue:(double)v minValue:(double)mn maxValue:(double)mx target:(id)t action:(SEL)a {
    NSSlider *s = [[[self alloc] initWithFrame:NSMakeRect(0, 0, 96, 21)] autorelease];
    s.minValue = mn; s.maxValue = mx; s.doubleValue = v; s.target = t; s.action = a;
    return s;
}
- (instancetype)initWithFrame:(NSRect)r { if ((self = [super initWithFrame:r])) { _maxValue = 1; self.continuous = YES; } return self; }
- (void)dealloc { [_trackFillColor release]; [super dealloc]; }
SET_VAL(MinValue, _minValue, double)
SET_VAL(MaxValue, _maxValue, double)
- (double)tickMarkValueAtIndex:(NSInteger)i {
    NSInteger n = _numberOfTickMarks;
    if (i < 0 || i >= n)
        [NSException raise:NSRangeException format:@"tick mark %ld out of bounds (%ld)", (long)i, (long)n];
    if (i == 0) return _minValue;
    if (i == n-1) return _maxValue;
    double t = (double)i / (double)(n-1);
    return _minValue*(1-t) + _maxValue*t;
}
- (double)closestTickMarkValueToValue:(double)value {
    NSInteger n = _numberOfTickMarks;
    if (n <= 0 || isnan(value)) return value;
    if (n == 1 || _minValue == _maxValue) return _minValue;
    double span = _maxValue-_minValue;
    double t = isfinite(span) ? (value-_minValue)/span
                              : (value*.5-_minValue*.5)/(_maxValue*.5-_minValue*.5);
    if (isnan(t)) return value;
    if (t <= 0) return _minValue;
    if (t >= 1) return _maxValue;
    double i = round(t*(double)(n-1));
    if (i <= 0) return _minValue;
    if (i >= (double)(n-1)) return _maxValue;
    return [self tickMarkValueAtIndex:(NSInteger)i];
}
SET_OBJ(TrackFillColor, _trackFillColor, NSColor *)
- (NSSize)intrinsicContentSize { return _vertical ? NSMakeSize(21, 96) : NSMakeSize(96, 21); }
- (BOOL)_mwVertical { return _vertical || self.bounds.size.height > self.bounds.size.width; }
- (CGFloat)_mwKnob { NSRect b = self.bounds; return fmin(fmin(b.size.width, b.size.height) / 2 - 1, 8); }
- (void)_mwTrack:(NSEvent *)e {
    NSPoint p = local(self, e);
    NSRect b = self.bounds;
    CGFloat k = [self _mwKnob], t;
    if ([self _mwVertical]) { t = (p.y - b.origin.y - k) / (b.size.height - 2 * k); if (self.isFlipped) t = 1 - t; }
    else t = (p.x - b.origin.x - k) / (b.size.width - 2 * k);
    t = fmax(0, fmin(1, t));
    double v = _minValue + t * (_maxValue - _minValue);
    if (_allowsTickMarkValuesOnly && _numberOfTickMarks > 1) { double step = (_maxValue - _minValue) / (_numberOfTickMarks - 1); v = _minValue + round((v - _minValue) / step) * step; }
    if (v != self.doubleValue) { self.doubleValue = v; if (self.isContinuous) [self sendAction:self.action to:self.target]; }
}
- (void)mouseDown:(NSEvent *)e { if (self.isEnabled) { self.highlighted = YES; [self _mwTrack:e]; } }
- (void)mouseDragged:(NSEvent *)e { if (self.isEnabled) [self _mwTrack:e]; }
- (void)mouseUp:(NSEvent *)e { if (!self.isHighlighted) return; self.highlighted = NO; [self sendAction:self.action to:self.target]; }
- (void)drawRect:(NSRect)r {
    NSRect b = self.bounds;
    BOOL vert = [self _mwVertical];
    CGFloat k = [self _mwKnob], range = _maxValue - _minValue, t = range > 0 ? fmax(0, fmin(1, (self.doubleValue - _minValue) / range)) : 0;
    NSColor *fill = self.isEnabled ? (_trackFillColor ? _trackFillColor : [NSColor controlAccentColor]) : W(0.3);
    NSPoint c;
    if (vert) {
        NSRect track = NSMakeRect(NSMidX(b) - 2, b.origin.y + k, 4, b.size.height - 2 * k);
        mw_fill_round(track, 2, W(0.2));
        CGFloat y = self.isFlipped ? NSMaxY(track) - t * track.size.height : track.origin.y + t * track.size.height;
        mw_fill_round(self.isFlipped ? NSMakeRect(track.origin.x, y, 4, NSMaxY(track) - y) : NSMakeRect(track.origin.x, track.origin.y, 4, y - track.origin.y), 2, fill);
        c = NSMakePoint(NSMidX(b), y);
    } else {
        NSRect track = NSMakeRect(b.origin.x + k, NSMidY(b) - 2, b.size.width - 2 * k, 4);
        mw_fill_round(track, 2, W(0.2));
        CGFloat x = track.origin.x + t * track.size.width;
        mw_fill_round(NSMakeRect(track.origin.x, track.origin.y, x - track.origin.x, 4), 2, fill);
        c = NSMakePoint(x, NSMidY(b));
    }
    [[NSColor colorWithWhite:self.isHighlighted ? 0.85 : 0.95 alpha:self.isEnabled ? 1 : 0.5] setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(c.x - k, c.y - k, 2 * k, 2 * k)] fill];
    if (!mw_dark()) { [W(0.3) setStroke]; [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(c.x - k + 0.5, c.y - k + 0.5, 2 * k - 1, 2 * k - 1)] stroke]; }   /* white on a light window */
}
@end
#include "stepper_cell_model.h"
@implementation NSStepperCell
- (instancetype)init {
    if((self=[super init])) {_maxValue=59;_increment=1;_autorepeat=YES;_valueWraps=YES;[super setObjectValue:@0];}
    return self;
}
- (void)_mwStepperChanged {[self.controlView setNeedsDisplay:YES];}
- (void)setObjectValue:(id)o {
    if(![o respondsToSelector:@selector(doubleValue)])return;
    [super setObjectValue:@(mw_stepper_bound([o doubleValue],_minValue,_maxValue))];
}
- (void)setStringValue:(NSString *)s {
    if(self.formatter) {
        id value=nil;
        if([self.formatter getObjectValue:&value forString:s errorDescription:NULL])self.objectValue=value;
    } else self.objectValue=s;
}
- (NSString *)stringValue {
    NSString *formatted=self.formatter?[self.formatter stringForObjectValue:self.objectValue]:nil;
    return formatted?:[super stringValue];
}
- (void)setFormatter:(id)f {[super setFormatter:f];[self _mwStepperChanged];}
- (void)setMinValue:(double)v {
    MWStepperValue result=mw_stepper_min((MWStepperValue){_minValue,_maxValue,self.doubleValue},v);
    _minValue=result.lo;_maxValue=result.hi;self.doubleValue=result.value;
}
- (void)setMaxValue:(double)v {
    MWStepperValue result=mw_stepper_max((MWStepperValue){_minValue,_maxValue,self.doubleValue},v);
    _minValue=result.lo;_maxValue=result.hi;self.doubleValue=result.value;
}
- (void)setIncrement:(double)v {if(isfinite(v)&&v>0){_increment=v;[self _mwStepperChanged];}}
- (void)setValueWraps:(BOOL)v {_valueWraps=v;}
- (void)setAutorepeat:(BOOL)v {_autorepeat=v;}
- (id)copyWithZone:(NSZone *)zone {
    NSStepperCell *c=[super copyWithZone:zone];c.controlView=nil;
    c.minValue=_minValue;c.maxValue=_maxValue;c.increment=_increment;
    c.valueWraps=_valueWraps;c.autorepeat=_autorepeat;c.doubleValue=self.doubleValue;
    return c;
}
- (NSSize)cellSizeForBounds:(NSRect)r {return NSMakeSize(fmax(0,fmin(r.size.width,15)),fmax(0,fmin(r.size.height,22)));}
- (void)drawWithFrame:(NSRect)r inView:(NSView *)view {
    MWStepperRect b=mw_stepper_center((MWStepperRect){r.origin.x,r.origin.y,r.size.width,r.size.height});
    if(b.w<=0||b.h<=0)return;
    mw_fill_round(NSMakeRect(b.x,b.y,b.w,b.h),fmin(4,fmin(b.w,b.h)/2),W(.2));
    NSColor *fg=self.isEnabled?[NSColor controlTextColor]:[NSColor disabledControlTextColor];
    [fg setStroke];
    for(int up=0;up<=1;up++){
        MWStepperRect part=mw_stepper_half(b,up,view.isFlipped);
        CGFloat x=part.x+part.w/2,y=part.y+part.h/2,dx=fmin(3,part.w/3),dy=fmin(2,part.h/3);
        CGFloat sign=(up!=view.isFlipped)?1:-1;
        NSBezierPath *arrow=[NSBezierPath bezierPath];arrow.lineWidth=1;
        arrow.lineCapStyle=NSLineCapStyleRound;arrow.lineJoinStyle=NSLineJoinStyleRound;
        [arrow moveToPoint:NSMakePoint(x-dx,y-sign*dy)];
        [arrow lineToPoint:NSMakePoint(x,y+sign*dy)];
        [arrow lineToPoint:NSMakePoint(x+dx,y-sign*dy)];[arrow stroke];
    }
}
- (void)drawInteriorWithFrame:(NSRect)r inView:(NSView *)view {[self drawWithFrame:r inView:view];}
@end
@implementation NSStepper
+ (Class)cellClass {return [NSStepperCell class];}
- (instancetype)initWithFrame:(NSRect)r {
    if((self=[super initWithFrame:r])){
        NSStepperCell *c=[[[self class]cellClass]new];self.cell=c;[c release];
    }
    return self;
}
- (void)dealloc {if([super cell].controlView==self)[super cell].controlView=nil;[super dealloc];}
- (void)setCell:(NSCell *)cell {
    if(cell==[super cell])return;
    if(cell&&(![cell isKindOfClass:[NSStepperCell class]]||(cell.controlView&&cell.controlView!=self))){
        [NSException raise:NSInvalidArgumentException format:@"Stepper requires an unattached stepper cell"];return;
    }
    if([super cell].controlView==self)[super cell].controlView=nil;
    [super setCell:cell];cell.controlView=self;self.needsDisplay=YES;
}
- (NSStepperCell *)_mwStepperCell {
    if(![super cell]){NSStepperCell *c=[[[self class]cellClass]new];self.cell=c;[c release];}
    return (NSStepperCell *)[super cell];
}
#define MW_STEPPER_FWD(Type,Name,Getter) - (Type)Getter {return [self _mwStepperCell].Getter;} - (void)set##Name:(Type)v {[[self _mwStepperCell] set##Name:v];}
MW_STEPPER_FWD(double,MinValue,minValue)
MW_STEPPER_FWD(double,MaxValue,maxValue)
MW_STEPPER_FWD(double,Increment,increment)
MW_STEPPER_FWD(BOOL,ValueWraps,valueWraps)
MW_STEPPER_FWD(BOOL,Autorepeat,autorepeat)
MW_STEPPER_FWD(double,DoubleValue,doubleValue)
MW_STEPPER_FWD(int,IntValue,intValue)
MW_STEPPER_FWD(NSInteger,IntegerValue,integerValue)
MW_STEPPER_FWD(float,FloatValue,floatValue)
MW_STEPPER_FWD(NSString *,StringValue,stringValue)
MW_STEPPER_FWD(id,ObjectValue,objectValue)
MW_STEPPER_FWD(id,Formatter,formatter)
#undef MW_STEPPER_FWD
- (BOOL)isEnabled {return [self _mwStepperCell].isEnabled;}
- (void)setEnabled:(BOOL)v {[super setEnabled:v];[self _mwStepperCell].enabled=v;}
- (NSSize)intrinsicContentSize {return NSMakeSize(15,22);}
- (void)mouseUp:(NSEvent *)e {
    if (!self.isEnabled || !inside(self, e)) return;
    BOOL up = (local(self, e).y > NSMidY(self.bounds)) != self.isFlipped;
    double v = self.doubleValue + (up ? self.increment : -self.increment);
    if (v > self.maxValue) v = self.valueWraps ? self.minValue : self.maxValue;
    if (v < self.minValue) v = self.valueWraps ? self.maxValue : self.minValue;
    self.doubleValue = v;
    [self sendAction:self.action to:self.target];
}
- (void)drawRect:(NSRect)r {[[self _mwStepperCell] drawWithFrame:self.bounds inView:self];}
@end

/* Store the selected menu item, not its mutable ordinal. The latter is
 * derived from the current menu; callers can insert, delete or reorder
 * entries without silently moving a selection to the wrong command. */
static char popupSelectionKey;
@implementation NSPopUpButton
@synthesize pullsDown = _pullsDown;
@synthesize autoenablesItems = _autoenablesItems;
@synthesize altersStateOfSelectedItem = _altersStateOfSelectedItem;
- (instancetype)initWithFrame:(NSRect)r pullsDown:(BOOL)f {
    if ((self = [super initWithFrame:r])) {
        _pullsDown = f; _autoenablesItems = YES; _altersStateOfSelectedItem = YES;
        self.menu = [[[NSMenu alloc] init] autorelease];
    }
    return self;
}
- (instancetype)initWithFrame:(NSRect)r { return [self initWithFrame:r pullsDown:NO]; }
+ (instancetype)popUpButtonWithMenu:(NSMenu *)m target:(id)t action:(SEL)a { NSPopUpButton *b = [[[self alloc] initWithFrame:NSZeroRect pullsDown:NO] autorelease]; b.menu = m; b.target = t; b.action = a; if (m.numberOfItems) [b selectItemAtIndex:0]; [b sizeToFit]; return b; }
+ (instancetype)pullDownButtonWithTitle:(NSString *)t menu:(NSMenu *)m { NSPopUpButton *b = [[[self alloc] initWithFrame:NSZeroRect pullsDown:YES] autorelease]; b.menu = m; b.title = t; [b sizeToFit]; return b; }
- (void)setMenu:(NSMenu *)m {
    if (m == _menu) return;
    [m retain];
    [self selectItem:nil];
    [_menu release]; _menu = m;
    if (m) objc_setAssociatedObject(m, "mw_popup", @YES, 1); /* item_valid in menu.m */
    if (m) _autoenablesItems = m.autoenablesItems;
    [self synchronizeTitleAndSelectedItem];
}
- (void)dealloc { objc_setAssociatedObject(self, &popupSelectionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); [_menu release]; [super dealloc]; }
- (BOOL)autoenablesItems { return _menu ? _menu.autoenablesItems : _autoenablesItems; }
- (void)setAutoenablesItems:(BOOL)f { _autoenablesItems = f; _menu.autoenablesItems = f; }
- (void)setPullsDown:(BOOL)f {
    if (_pullsDown == f) return;
    /* A pull-down does not own the selected item's checkmark. Clear the
     * old pop-up's linked mark before changing styles, without moving its
     * selection or rewriting any other menu item's state. */
    if (f && _altersStateOfSelectedItem) self.selectedItem.state = NSControlStateValueOff;
    _pullsDown = f;
    [self invalidateIntrinsicContentSize];
    self.needsDisplay = YES;
}
- (BOOL)altersStateOfSelectedItem { return _altersStateOfSelectedItem; }
- (void)setAltersStateOfSelectedItem:(BOOL)f {
    if (_altersStateOfSelectedItem == f) return;
    _altersStateOfSelectedItem = f;
    if (!_pullsDown) self.selectedItem.state = f ? NSControlStateValueOn : NSControlStateValueOff;
}
- (NSInteger)_sel {
    NSMenuItem *item = objc_getAssociatedObject(self, &popupSelectionKey);
    return item && _menu ? [_menu indexOfItem:item] : -1;
}
- (NSInteger)numberOfItems { return _menu.numberOfItems; }
- (NSInteger)indexOfSelectedItem { return [self _sel]; }
- (NSArray *)itemArray { return _menu.itemArray ?: @[]; }
- (NSArray *)itemTitles { NSMutableArray *a = [NSMutableArray array]; for (NSMenuItem *i in _menu.itemArray) [a addObject:i.title]; return [[a copy] autorelease]; }
- (NSMenuItem *)selectedItem { NSInteger i = [self _sel]; return i >= 0 ? [_menu itemAtIndex:i] : nil; }
- (NSMenuItem *)lastItem { return [_menu.itemArray lastObject]; }
- (NSString *)titleOfSelectedItem { return self.selectedItem.title; }
- (NSInteger)selectedTag { NSMenuItem *item = self.selectedItem; return item ? item.tag : -1; }
- (NSString *)title { return _pullsDown ? [super title] : (self.titleOfSelectedItem ?: @""); }
- (void)setTitle:(NSString *)t {
    if (_pullsDown) { [super setTitle:t]; return; }
    /* A pop-up's title denotes its selected item. Create the choice when
     * necessary, while updating the inherited button label internally. */
    NSString *text = t ?: @"";
    NSMenuItem *item = [_menu itemWithTitle:text];
    if (!item) {
        [self addItemWithTitle:text];
        item = [_menu itemWithTitle:text];
    }
    [self selectItem:item];
}
- (void)addItemWithTitle:(NSString *)t { [self insertItemWithTitle:t atIndex:self.numberOfItems]; }
- (void)addItemsWithTitles:(NSArray *)t { for (NSString *s in t) [self addItemWithTitle:s]; }
- (void)insertItemWithTitle:(NSString *)t atIndex:(NSInteger)i {
    if (!_menu) {
        BOOL automatic = _autoenablesItems;
        self.menu = [[[NSMenu alloc] init] autorelease];
        self.autoenablesItems = automatic;
    }
    NSString *text = [[(t ?: @"") copy] autorelease];
    NSMenuItem *old = [_menu itemWithTitle:text];
    if (old) {
        if (old == self.selectedItem) [self selectItem:nil];
        [_menu removeItem:old];
    }
    [_menu insertItemWithTitle:text action:NULL keyEquivalent:@"" atIndex:i];
    [self synchronizeTitleAndSelectedItem];
}
- (void)removeItemWithTitle:(NSString *)t {
    NSMenuItem *i = [_menu itemWithTitle:t];
    if (i) [self removeItemAtIndex:[_menu indexOfItem:i]];
}
- (void)removeItemAtIndex:(NSInteger)i {
    NSMenuItem *item = [_menu itemAtIndex:i];
    if (!item) return;
    if (item == self.selectedItem) [self selectItem:nil];
    [_menu removeItemAtIndex:i];
    [self synchronizeTitleAndSelectedItem];
}
- (void)removeAllItems {
    [self selectItem:nil];
    [_menu removeAllItems];
    [self synchronizeTitleAndSelectedItem];
}
- (void)selectItem:(NSMenuItem *)i {
    if (i && (!_menu || [_menu indexOfItem:i] < 0)) i = nil;
    NSMenuItem *old = objc_getAssociatedObject(self, &popupSelectionKey);
    BOOL mark = !_pullsDown && _altersStateOfSelectedItem;
    if (mark && old != i && old.menu == _menu) old.state = NSControlStateValueOff;
    objc_setAssociatedObject(self, &popupSelectionKey, i, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (mark) i.state = NSControlStateValueOn;
    if (!_pullsDown) [super setTitle:i.title ?: @""];
    self.needsDisplay = YES;
}
- (void)selectItemAtIndex:(NSInteger)i { [self selectItem:[_menu itemAtIndex:i]]; }
- (void)selectItemWithTitle:(NSString *)t { [self selectItem:t.length ? [_menu itemWithTitle:t] : nil]; }
- (BOOL)selectItemWithTag:(NSInteger)t {
    NSMenuItem *item = [_menu itemWithTag:t];
    if (!item) return NO;
    [self selectItem:item]; return YES;
}
- (NSMenuItem *)itemAtIndex:(NSInteger)i { return [_menu itemAtIndex:i]; }
- (NSMenuItem *)itemWithTitle:(NSString *)t { return [_menu itemWithTitle:t]; }
- (NSString *)itemTitleAtIndex:(NSInteger)i { return [_menu itemAtIndex:i].title; }
- (NSInteger)indexOfItemWithTitle:(NSString *)t { return _menu ? [_menu indexOfItemWithTitle:t] : -1; }
- (NSInteger)indexOfItemWithTag:(NSInteger)t { return _menu ? [_menu indexOfItemWithTag:t] : -1; }
- (NSInteger)indexOfItem:(NSMenuItem *)i { return _menu ? [_menu indexOfItem:i] : -1; }
- (NSInteger)indexOfItemWithRepresentedObject:(id)object { return _menu ? [_menu indexOfItemWithRepresentedObject:object] : -1; }
- (NSInteger)indexOfItemWithTarget:(id)t andAction:(SEL)a { return _menu ? [_menu indexOfItemWithTarget:t andAction:a] : -1; }
- (void)synchronizeTitleAndSelectedItem {
    /* Do not pick a different choice for an item still in the menu. The
     * first item is the documented fallback when selection has been lost.
     * Retain Scion's existing explicit pull-down title convention. */
    [self selectItem:self.selectedItem ?: [_menu itemAtIndex:0]];
    [self invalidateIntrinsicContentSize];
    self.needsDisplay = YES;
}
- (void)setNextState { }
- (NSSize)intrinsicContentSize { CGFloat w = text_size(self.title, cfont(self)).width; for (NSMenuItem *i in _menu.itemArray) w = fmax(w, text_size(i.title, cfont(self)).width); return NSMakeSize(ceil(w) + 40, 21); }
/* the menu opens below the button; the chosen item becomes the selection and the button sends its action */
- (void)mouseDown:(NSEvent *)e {
    if (!self.isEnabled || !_menu.numberOfItems) return;
    self.highlighted = YES;
    NSRect b = self.bounds;
    NSPoint at = [self convertPoint:NSMakePoint(b.origin.x, self.isFlipped ? NSMaxY(b) : b.origin.y) toView:nil];
    NSMenuItem *i = mw_popup_choose(_menu, self.window, at);
    self.highlighted = NO;
    if (i && i.enabled) [self _mwChose:i];
}
- (void)_mwChose:(NSMenuItem *)i {
    if (!_pullsDown) { [self selectItem:i]; mw_store_binding(self, @"selectedIndex", @([self _sel])); mw_store_binding(self, @"selectedTag", @(i.tag)); }
    if (i.action && i.action != @selector(_popUpItemAction:)) [NSApp sendAction:i.action to:i.target from:i];
    [self sendAction:self.action to:self.target];
}
- (void)mouseUp:(NSEvent *)e { }
- (void)drawRect:(NSRect)r {
    NSRect b = self.bounds, bezel = NSInsetRect(center_rect(b, b.size.width, fmin(b.size.height, 22)), 1, 0);
    mw_fill_round(bezel, 5, W(self.isHighlighted ? 0.3 : 0.2));
    NSColor *c = self.isEnabled ? [NSColor labelColor] : [NSColor disabledControlTextColor];
    mw_draw_text_in(_pullsDown ? self.title : (self.titleOfSelectedItem ? self.titleOfSelectedItem : @""), NSMakeRect(bezel.origin.x + 8, bezel.origin.y, bezel.size.width - 30, bezel.size.height),
                    cfont(self), c, NSTextAlignmentLeft, NSLineBreakByTruncatingTail, NO, YES);
    NSRect arrow = NSMakeRect(NSMaxX(bezel) - 19, bezel.origin.y + (bezel.size.height - 16) / 2, 16, 16);
    mw_fill_round(arrow, 4, self.isEnabled ? [NSColor controlAccentColor] : W(0.2));
    mw_draw_image([NSImage imageWithSystemSymbolName:_pullsDown ? @"chevron.down" : @"chevron.up.chevron.down" accessibilityDescription:nil], NSInsetRect(arrow, 2, 2), [NSColor whiteColor], 1);
}
@end
@implementation NSColorWell
- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; [_color release]; [super dealloc]; }
- (void)setColor:(NSColor *)c {
    c = [c copy]; [_color release]; _color = c; self.needsDisplay = YES;
    if (_active && ![[NSColorPanel sharedColorPanel].color isEqual:c]) [NSColorPanel sharedColorPanel].color = c;
}
- (void)takeColorFrom:(id)s { self.color = [s color]; }
/* an active well follows the color panel */
- (void)activate:(BOOL)exclusive {
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter]; NSColorPanel *p = [NSColorPanel sharedColorPanel];
    if (exclusive) [nc postNotificationName:@"mw_color_well_exclusive" object:self];
    if (!_active) {
        if (_color) p.color = _color;
        [nc addObserver:self selector:@selector(_mwPanelColor:) name:NSColorPanelColorDidChangeNotification object:p];
        [nc addObserver:self selector:@selector(_mwOther:) name:@"mw_color_well_exclusive" object:nil];
        [nc addObserver:self selector:@selector(deactivate) name:NSWindowWillCloseNotification object:p];
        _active = YES; self.needsDisplay = YES;
    }
    [p orderFront:nil];
}
- (void)deactivate { if (!_active) return; [[NSNotificationCenter defaultCenter] removeObserver:self]; _active = NO; self.needsDisplay = YES; }
- (void)_mwOther:(NSNotification *)n { if (n.object != self) [self deactivate]; }
- (void)_mwPanelColor:(NSNotification *)n {
    if (!self.window.isVisible) { [self deactivate]; return; }   /* its sheet or window went away */
    NSColor *c = [(NSColorPanel *)n.object color]; if ([c isEqual:_color]) return;
    self.color = c; [self sendAction:self.action to:self.target];
}
- (void)viewWillMoveToWindow:(NSWindow *)w { if (!w) [self deactivate]; [super viewWillMoveToWindow:w]; }
- (void)mouseDown:(NSEvent *)e { if (!self.isEnabled) return; if (_active) [self deactivate]; else [self activate:!(e.modifierFlags & NSEventModifierFlagShift)]; }
- (void)drawRect:(NSRect)r {
    mw_fill_round(self.bounds, 4, _active ? [NSColor controlAccentColor] : W(0.2));
    mw_fill_round(NSInsetRect(self.bounds, 3, 3), 2, _color ? _color : [NSColor blackColor]);
}
@end
#include "level_indicator_model.h"
static MWLevelRect mw_level_rect(NSRect r){return (MWLevelRect){r.origin.x,r.origin.y,r.size.width,r.size.height};}
static NSRect mw_level_nsrect(MWLevelRect r){return NSMakeRect(r.x,r.y,r.w,r.h);}
@implementation NSLevelIndicatorCell
- (instancetype)init {return [self initWithLevelIndicatorStyle:NSDiscreteCapacityLevelIndicatorStyle];}
- (instancetype)initWithLevelIndicatorStyle:(NSLevelIndicatorStyle)style {
    if((self=[super init])) {
        _levelIndicatorStyle=style;_maxValue=10;_warningValue=8;_criticalValue=9;
        [super setObjectValue:@0];
    }
    return self;
}
- (void)dealloc {[_fillColor release];[_warningFillColor release];[_criticalFillColor release];[super dealloc];}
- (void)_mwLevelChanged {[self.controlView setNeedsDisplay:YES];}
- (void)setObjectValue:(id)value {
    double v=[value respondsToSelector:@selector(doubleValue)]?[value doubleValue]:_minValue;
    [super setObjectValue:@(mw_level_clamp(v,_minValue,_maxValue))];
}
- (void)setMinValue:(double)v {
    if(!isfinite(v))return;
    _minValue=v;if(_maxValue<v)_maxValue=v;self.doubleValue=self.doubleValue;
}
- (void)setMaxValue:(double)v {
    if(!isfinite(v))return;
    _maxValue=v;if(_minValue>v)_minValue=v;self.doubleValue=self.doubleValue;
}
- (void)setWarningValue:(double)v {if(!isfinite(v))return;_warningValue=v;[self _mwLevelChanged];}
- (void)setCriticalValue:(double)v {if(!isfinite(v))return;_criticalValue=v;[self _mwLevelChanged];}
- (void)setLevelIndicatorStyle:(NSLevelIndicatorStyle)v {
    if(v>NSRatingLevelIndicatorStyle)return;_levelIndicatorStyle=v;[self _mwLevelChanged];
}
- (void)setNumberOfTickMarks:(NSInteger)v {_numberOfTickMarks=MAX(0,v);[self _mwLevelChanged];}
- (void)setNumberOfMajorTickMarks:(NSInteger)v {_numberOfMajorTickMarks=MAX(0,v);[self _mwLevelChanged];}
- (void)setTickMarkPosition:(NSTickMarkPosition)v {if(v<=1){_tickMarkPosition=v;[self _mwLevelChanged];}}
#define MW_LEVEL_COLOR(Name,Ivar) - (void)set##Name:(NSColor *)v {[v retain];[Ivar release];Ivar=v;[self _mwLevelChanged];}
MW_LEVEL_COLOR(FillColor,_fillColor)
MW_LEVEL_COLOR(WarningFillColor,_warningFillColor)
MW_LEVEL_COLOR(CriticalFillColor,_criticalFillColor)
#undef MW_LEVEL_COLOR
- (BOOL)_mwCheckTick:(NSInteger)i {
    if(i>=0&&i<_numberOfTickMarks)return YES;
    [NSException raise:NSRangeException format:@"Invalid level indicator tick index"];return NO;
}
- (double)tickMarkValueAtIndex:(NSInteger)i {
    if(![self _mwCheckTick:i])return 0;
    return mw_level_tick_value(_minValue,_maxValue,(size_t)i,(size_t)_numberOfTickMarks);
}
- (NSRect)rectOfTickMarkAtIndex:(NSInteger)i {
    if(![self _mwCheckTick:i])return NSZeroRect;
    NSView *v=self.controlView;if(!v)return NSZeroRect;
    return mw_level_nsrect(mw_level_tick_rect(mw_level_rect(v.bounds),(size_t)i,(size_t)_numberOfTickMarks,(size_t)_numberOfMajorTickMarks,_tickMarkPosition,v.isFlipped));
}
- (id)copyWithZone:(NSZone *)zone {
    NSLevelIndicatorCell *c=[super copyWithZone:zone];
    c.minValue=_minValue;c.maxValue=_maxValue;c.doubleValue=self.doubleValue;
    c.warningValue=_warningValue;c.criticalValue=_criticalValue;c.levelIndicatorStyle=_levelIndicatorStyle;
    c.numberOfTickMarks=_numberOfTickMarks;c.numberOfMajorTickMarks=_numberOfMajorTickMarks;c.tickMarkPosition=_tickMarkPosition;
    c.fillColor=_fillColor;c.warningFillColor=_warningFillColor;c.criticalFillColor=_criticalFillColor;
    c.controlView=nil;c.editable=self.isEditable;return c;
}
- (NSSize)cellSizeForBounds:(NSRect)r {return NSMakeSize(fmin(100,fmax(0,r.size.width)),fmin(18,fmax(0,r.size.height)));}
- (void)drawWithFrame:(NSRect)frame inView:(NSView *)view {
    MWLevelRect r=mw_level_rect(frame);
    if(r.w<=0||r.h<=0)return;
    BOOL vertical=r.h>r.w,flipped=view.isFlipped;
    MWLevelRect track=mw_level_track(r,_numberOfTickMarks>0,_tickMarkPosition,flipped);
    if(track.w<=0||track.h<=0)return;
    double fraction=mw_level_fraction(self.doubleValue,_minValue,_maxValue);
    MWLevelBand band=mw_level_band(self.doubleValue,_warningValue,_criticalValue);
    NSColor *color=!self.isEnabled?[NSColor disabledControlTextColor]:
       band==MWLevelCritical?(_criticalFillColor?:[NSColor systemRedColor]):
       band==MWLevelWarning?(_warningFillColor?:[NSColor systemOrangeColor]):
       (_fillColor?:[NSColor systemGreenColor]);
    if(_levelIndicatorStyle==NSDiscreteCapacityLevelIndicatorStyle||_levelIndicatorStyle==NSRatingLevelIndicatorStyle) {
        double axis=vertical?track.h:track.w;
        size_t segments=(size_t)fmax(1,fmin(fmin(100,_maxValue-_minValue),fmax(1,axis/3)));
        size_t filled=(size_t)round(fraction*segments);
        for(size_t i=0;i<segments;i++){
            double start=axis*i/segments,end=axis*(i+1)/segments,gap=fmin(1,(end-start)/4),n=fmax(0,end-start-gap);
            MWLevelRect piece=vertical?(MWLevelRect){track.x,track.y+(flipped?axis-end:start),track.w,n}
                                     :(MWLevelRect){track.x+start,track.y,n,track.h};
            [(i<filled?color:W(.17)) setFill];NSRectFill(mw_level_nsrect(piece));
        }
    } else {
        [W(.17) setFill];NSRectFill(mw_level_nsrect(track));
        MWLevelRect fill=mw_level_fill(track,fraction,vertical,flipped);
        if(fill.w>0&&fill.h>0){[color setFill];NSRectFill(mw_level_nsrect(fill));}
    }
    [[NSColor separatorColor] setFill];
    for(NSInteger i=0;i<_numberOfTickMarks&&i<4096;i++){
        MWLevelRect tick=mw_level_tick_rect(r,(size_t)i,(size_t)_numberOfTickMarks,(size_t)_numberOfMajorTickMarks,_tickMarkPosition,flipped);
        if(tick.w>0&&tick.h>0)NSRectFill(mw_level_nsrect(tick));
    }
}
- (void)drawInteriorWithFrame:(NSRect)frame inView:(NSView *)view {[self drawWithFrame:frame inView:view];}
@end
@implementation NSLevelIndicator
+ (Class)cellClass {return [NSLevelIndicatorCell class];}
- (instancetype)initWithFrame:(NSRect)r {
    if((self=[super initWithFrame:r])) {
        NSLevelIndicatorCell *c=[[[self class]cellClass]new];self.cell=c;[c release];
    }
    return self;
}
- (void)dealloc {if([super cell].controlView==self)[super cell].controlView=nil;[super dealloc];}
- (void)setCell:(NSCell *)cell {
    if(cell==[super cell])return;
    if(cell&&![cell isKindOfClass:[NSLevelIndicatorCell class]]) {
        [NSException raise:NSInvalidArgumentException format:@"Level indicator requires a level indicator cell"];return;
    }
    if([super cell].controlView==self)[super cell].controlView=nil;
    [super setCell:cell];cell.controlView=self;self.needsDisplay=YES;
}
- (NSLevelIndicatorCell *)_mwLevelCell {
    if(![super cell]) {
        NSLevelIndicatorCell *c=[[[self class]cellClass]new];self.cell=c;[c release];
    }
    return (NSLevelIndicatorCell *)[super cell];
}
#define MW_LEVEL_FORWARD(Type,Name,Getter) - (Type)Getter {return [self _mwLevelCell].Getter;} - (void)set##Name:(Type)v {[[self _mwLevelCell] set##Name:v];}
MW_LEVEL_FORWARD(double,MinValue,minValue)
MW_LEVEL_FORWARD(double,MaxValue,maxValue)
MW_LEVEL_FORWARD(double,WarningValue,warningValue)
MW_LEVEL_FORWARD(double,CriticalValue,criticalValue)
MW_LEVEL_FORWARD(NSLevelIndicatorStyle,LevelIndicatorStyle,levelIndicatorStyle)
MW_LEVEL_FORWARD(NSInteger,NumberOfTickMarks,numberOfTickMarks)
MW_LEVEL_FORWARD(NSInteger,NumberOfMajorTickMarks,numberOfMajorTickMarks)
MW_LEVEL_FORWARD(NSTickMarkPosition,TickMarkPosition,tickMarkPosition)
MW_LEVEL_FORWARD(NSColor *,FillColor,fillColor)
MW_LEVEL_FORWARD(NSColor *,WarningFillColor,warningFillColor)
MW_LEVEL_FORWARD(NSColor *,CriticalFillColor,criticalFillColor)
MW_LEVEL_FORWARD(double,DoubleValue,doubleValue)
MW_LEVEL_FORWARD(float,FloatValue,floatValue)
MW_LEVEL_FORWARD(int,IntValue,intValue)
MW_LEVEL_FORWARD(NSInteger,IntegerValue,integerValue)
MW_LEVEL_FORWARD(NSString *,StringValue,stringValue)
MW_LEVEL_FORWARD(id,ObjectValue,objectValue)
#undef MW_LEVEL_FORWARD
- (BOOL)isEditable {return [self _mwLevelCell].isEditable;}
- (void)setEditable:(BOOL)v {[self _mwLevelCell].editable=v;}
- (BOOL)isEnabled {return [self _mwLevelCell].isEnabled;}
- (void)setEnabled:(BOOL)v {[super setEnabled:v];[self _mwLevelCell].enabled=v;}
- (double)tickMarkValueAtIndex:(NSInteger)i {return [[self _mwLevelCell] tickMarkValueAtIndex:i];}
- (NSRect)rectOfTickMarkAtIndex:(NSInteger)i {return [[self _mwLevelCell] rectOfTickMarkAtIndex:i];}
- (NSSize)intrinsicContentSize {return [[self _mwLevelCell] cellSize];}
- (void)drawRect:(NSRect)r {[[self _mwLevelCell] drawWithFrame:self.bounds inView:self];}
@end
#include "progress_indicator_geometry.h"
@implementation NSProgressIndicator { NSTimer *_anim; BOOL _animating; }
- (instancetype)initWithFrame:(NSRect)r { if ((self = [super initWithFrame:r])) { _maxValue = 100; _indeterminate = YES; _usesThreadedAnimation = YES; _displayedWhenStopped = YES; } return self; }
- (void)dealloc { [_anim invalidate]; [super dealloc]; }
SET_VAL(DoubleValue, _doubleValue, double)
SET_VAL(MinValue, _minValue, double)
SET_VAL(MaxValue, _maxValue, double)
SET_VAL(Indeterminate, _indeterminate, BOOL)
SET_VAL(DisplayedWhenStopped, _displayedWhenStopped, BOOL)
- (void)setStyle:(NSProgressIndicatorStyle)s {
    if (_style==s) return;
    _style=s; [self invalidateIntrinsicContentSize]; self.needsDisplay=YES;
}
- (void)setControlSize:(NSControlSize)s {
    if (_controlSize==s) return;
    _controlSize=s; [self invalidateIntrinsicContentSize]; self.needsDisplay=YES;
}
/* animation: redraws ~30 times a second while it runs (the timer holds the view until it stops) */
- (void)startAnimation:(id)s {
    if (_animating) return;
    _animating = YES;
    _anim = [NSTimer timerWithTimeInterval:1.0 / 30 repeats:YES block:^(NSTimer *t) { if (self.window.isVisible && !self.isHiddenOrHasHiddenAncestor) self.needsDisplay = YES; }];
    [[NSRunLoop mainRunLoop] addTimer:_anim forMode:NSRunLoopCommonModes];
    self.needsDisplay = YES;
}
- (void)stopAnimation:(id)s { _animating = NO; [_anim invalidate]; _anim = nil; self.needsDisplay = YES; }
- (void)viewDidMoveToWindow { if (!self.window) [self stopAnimation:nil]; }
- (void)incrementBy:(double)d { self.doubleValue = _doubleValue + d; }
- (void)sizeToFit {
    NSSize desired=[self intrinsicContentSize], current=self.frame.size;
    /* A bar has a recommended thickness but no intrinsic width. */
    if (desired.width < 0) desired.width=current.width;
    if (desired.height < 0) desired.height=current.height;
    [self setFrameSize:desired];
}
- (NSSize)intrinsicContentSize {
    if (_style == NSProgressIndicatorStyleSpinning) return _controlSize == NSControlSizeSmall ? NSMakeSize(16, 16) : _controlSize == NSControlSizeMini ? NSMakeSize(10, 10) : NSMakeSize(32, 32);
    return NSMakeSize(-1, _controlSize == NSControlSizeSmall ? 12 : 20);
}
- (void)drawRect:(NSRect)r {
    NSRect b = self.bounds;
    double now = CACurrentMediaTime();
    if (_style == NSProgressIndicatorStyleSpinning) {
        if (!_animating && !_displayedWhenStopped) return;
        CGFloat rad = fmin(b.size.width, b.size.height) / 2 - 0.5;
        int step = (int)(now * 12) % 12;
        NSBezierPath *p = [NSBezierPath bezierPath];
        p.lineWidth = fmax(1, rad * 0.2); p.lineCapStyle = NSLineCapStyleRound;
        for (int i = 0; i < 12; i++) {
            CGFloat a = M_PI / 2 - i * M_PI / 6;
            [p removeAllPoints];
            [p moveToPoint:NSMakePoint(NSMidX(b) + cos(a) * rad * 0.5, NSMidY(b) + sin(a) * rad * 0.5)];
            [p lineToPoint:NSMakePoint(NSMidX(b) + cos(a) * (rad - p.lineWidth / 2), NSMidY(b) + sin(a) * (rad - p.lineWidth / 2))];
            [W(0.2 + 0.7 * (double)((i - step + 12) % 12 == 0 ? 1 : 1 - ((i - step + 12) % 12) / 12.0)) setStroke];
            [p stroke];
        }
        return;
    }
    if (!(b.size.width>0 && b.size.height>0)) return;
    if (_indeterminate && !_animating && !_displayedWhenStopped) return;
    CGFloat h = fmin(b.size.height, 6);
    NSRect track = center_rect(b, b.size.width, h);
    mw_fill_round(track, fmin(h,track.size.width)/2, W(0.15));
    if (_indeterminate) {
        if (!_animating) return;
        CGFloat w = track.size.width * 0.3, x = track.origin.x + fmod(now * 0.6, 1.3) * track.size.width - w;
        NSRect seg = NSIntersectionRect(NSMakeRect(x, track.origin.y, w, h), track);
        if (seg.size.width > 0) mw_fill_round(seg, h / 2, [NSColor controlAccentColor]);
        return;
    }
    CGFloat filled=mw_progress_fill_width(track.size.width,_doubleValue,_minValue,_maxValue);
    if (filled>0) mw_fill_round(NSMakeRect(track.origin.x,track.origin.y,filled,h),
                                fmin(h,filled)/2,[NSColor controlAccentColor]);
}
@end
#include "image_view_layout.h"
_Static_assert((unsigned)NSImageScaleProportionallyDown == MWImageScaleDown &&
    (unsigned)NSImageScaleAxesIndependently == MWImageScaleStretch &&
    (unsigned)NSImageScaleNone == MWImageScaleUnchanged &&
    (unsigned)NSImageScaleProportionallyUpOrDown == MWImageScaleFit, "NSImageScaling layout modes");
_Static_assert((unsigned)NSImageAlignCenter == MWImageAlignCenter &&
    (unsigned)NSImageAlignTop == MWImageAlignTop &&
    (unsigned)NSImageAlignTopLeft == MWImageAlignTopLeft &&
    (unsigned)NSImageAlignTopRight == MWImageAlignTopRight &&
    (unsigned)NSImageAlignLeft == MWImageAlignLeft &&
    (unsigned)NSImageAlignBottom == MWImageAlignBottom &&
    (unsigned)NSImageAlignBottomLeft == MWImageAlignBottomLeft &&
    (unsigned)NSImageAlignBottomRight == MWImageAlignBottomRight &&
    (unsigned)NSImageAlignRight == MWImageAlignRight, "NSImageAlignment layout modes");
@implementation NSImageView
+ (instancetype)imageViewWithImage:(NSImage *)i { NSImageView *v = [[[self alloc] initWithFrame:NSMakeRect(0, 0, i.size.width, i.size.height)] autorelease]; v.image = i; return v; }
- (void)dealloc { [_image release]; [_contentTintColor release]; [super dealloc]; }
SET_OBJ(Image, _image, NSImage *)
SET_OBJ(ContentTintColor, _contentTintColor, NSColor *)
SET_VAL(ImageScaling, _imageScaling, NSImageScaling)
SET_VAL(ImageAlignment, _imageAlignment, NSImageAlignment)
- (NSSize)intrinsicContentSize { return _image ? _image.size : NSMakeSize(-1, -1); }
- (void)mouseDown:(NSEvent *)e { }
- (void)mouseUp:(NSEvent *)e { }
- (void)drawRect:(NSRect)r {
    if (!_image) return;
    NSRect b = self.bounds;
    NSSize s = _image.size;
    MWImageViewRect dest = mw_image_view_layout((MWImageViewRect){b.origin.x,b.origin.y,b.size.width,b.size.height},
        s.width,s.height,(unsigned)_imageScaling,(unsigned)_imageAlignment,self.isFlipped);
    if (dest.w <= 0 || dest.h <= 0) return;
    mw_draw_image(_image, NSMakeRect(dest.x,dest.y,dest.w,dest.h), _contentTintColor, self.isEnabled ? 1 : 0.5);
}
@end
#include "box_content_layout.h"
@implementation NSBox
- (instancetype)initWithFrame:(NSRect)r {
    if ((self=[super initWithFrame:r])) {
        _borderWidth=1; _contentViewMargins=NSMakeSize(5,5);
        NSView *c=[[NSView alloc] initWithFrame:NSZeroRect];
        c.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
        self.contentView=c; [c release];
    }
    return self;
}
- (void)dealloc { [_title release]; [_fillColor release]; [_borderColor release]; [_contentView release]; [super dealloc]; }
- (CGFloat)_mwContentBorder {
    if (_transparent || _boxType==NSBoxSeparator) return 0;
    return _boxType==NSBoxCustom?fmax(0,_borderWidth):1;
}
- (void)_mwUpdateBoxContentFrame {
    if (!_contentView) return;
    NSRect b=self.bounds;
    MWBoxRect content=mw_box_content((MWBoxRect){b.origin.x,b.origin.y,b.size.width,b.size.height},
        _contentViewMargins.width,_contentViewMargins.height,[self _mwContentBorder]);
    NSRect desired=NSMakeRect(content.x,content.y,content.w,content.h);
    if (!NSEqualRects(_contentView.frame,desired)) [_contentView setFrame:desired];
}
- (void)setContentView:(NSView *)v {
    if (_contentView==v) return;
    if (v && (v==self || [self isDescendantOf:v])) {
        [NSException raise:NSInvalidArgumentException format:@"A box cannot contain itself or its ancestor"]; return;
    }
    [v retain]; [_contentView removeFromSuperview]; [_contentView release]; _contentView=v;
    if (v) { [self addSubview:v]; [self _mwUpdateBoxContentFrame]; }
    [self invalidateIntrinsicContentSize]; self.needsDisplay=YES;
}
- (void)setContentViewMargins:(NSSize)m {
    /* Merely assigning margins leaves content unchanged until resizing/fitting. */
    _contentViewMargins=m; [self invalidateIntrinsicContentSize];
}
- (void)resizeSubviewsWithOldSize:(NSSize)old {
    /* The box alone owns the content frame; other subviews retain their
       usual autoresizing behavior. Do not resize the content twice. */
    for (NSView *v in self.subviews) if (v!=_contentView) [v resizeWithOldSuperviewSize:old];
    [self _mwUpdateBoxContentFrame];
}
- (void)setFrameSize:(NSSize)s { [super setFrameSize:s]; [self _mwUpdateBoxContentFrame]; }
- (void)setFrameFromContentFrame:(NSRect)contentFrame {
    /* Ordinary untitled boxes; requested content frame is in superview space. */
    MWBoxRect frame=mw_box_around((MWBoxRect){contentFrame.origin.x,contentFrame.origin.y,contentFrame.size.width,contentFrame.size.height},
        _contentViewMargins.width,_contentViewMargins.height,[self _mwContentBorder]);
    [self setFrame:NSMakeRect(frame.x,frame.y,frame.w,frame.h)];
    [self _mwUpdateBoxContentFrame]; self.needsDisplay=YES;
}
- (void)sizeToFit {
    NSView *c=[_contentView retain];
    if (!c) return;
    [self retain];
    @try {
        NSRect visible=c.bounds;
        if ([c respondsToSelector:@selector(sizeToFit)]) {
            [(id)c sizeToFit]; visible=c.bounds;
        } else {
            BOOL first=YES;
            for (NSView *v in c.subviews) {
                if (first) { visible=v.frame; first=NO; }
                else visible=NSUnionRect(visible,v.frame);
            }
        }
        if (_contentView!=c) return;
        NSRect target=[c convertRect:visible toView:self.superview];
        BOOL resize=c.autoresizesSubviews; c.autoresizesSubviews=NO;
        @try {
            [self setFrameFromContentFrame:target];
            if (_contentView==c) [c setBounds:NSMakeRect(visible.origin.x,visible.origin.y,c.frame.size.width,c.frame.size.height)];
        } @finally { c.autoresizesSubviews=resize; }
    } @finally { [c release]; [self release]; }
}
SET_OBJ(FillColor, _fillColor, NSColor *)
SET_OBJ(BorderColor, _borderColor, NSColor *)
- (void)setBoxType:(NSBoxType)t { _boxType=t; [self _mwUpdateBoxContentFrame]; [self invalidateIntrinsicContentSize]; self.needsDisplay=YES; }
- (void)setBorderWidth:(CGFloat)w { _borderWidth=w; [self _mwUpdateBoxContentFrame]; self.needsDisplay=YES; }
SET_VAL(CornerRadius, _cornerRadius, CGFloat)
- (void)setTransparent:(BOOL)b { _transparent=b; [self _mwUpdateBoxContentFrame]; self.needsDisplay=YES; }
- (NSSize)intrinsicContentSize { return _boxType == NSBoxSeparator ? NSMakeSize(-1, 1) : NSMakeSize(-1, -1); }
- (void)drawRect:(NSRect)r {
    if (_transparent) return;
    NSRect b = self.bounds;
    if (_boxType == NSBoxSeparator) {
        NSRect line = b.size.width >= b.size.height ? NSMakeRect(b.origin.x, NSMidY(b) - 0.5, b.size.width, 1) : NSMakeRect(NSMidX(b) - 0.5, b.origin.y, 1, b.size.height);
        mw_fill_round(line, 0, [NSColor separatorColor]);
    } else if (_boxType == NSBoxCustom) {
        if (_fillColor) mw_fill_round(b, _cornerRadius, _fillColor);
        mw_stroke_round(b, _cornerRadius, _borderWidth, _borderColor ? _borderColor : W(0.1));
    } else { mw_fill_round(b, 5, W(0.04)); mw_stroke_round(b, 5, 1, W(0.1)); }
}
@end
@implementation NSVisualEffectView
- (void)dealloc { [_maskImage release]; [super dealloc]; }
/* no blur behind windows: a translucent material */
- (void)drawRect:(NSRect)r { mw_fill_round(self.bounds, self.layer ? self.layer.cornerRadius : 0, [NSColor colorWithWhite:mw_dark() ? 0.14 : 0.95 alpha:0.94]); }
@end
@implementation NSClipView { BOOL _mwChangingDocument; }
- (instancetype)initWithFrame:(NSRect)r {
    if((self=[super initWithFrame:r]))self.postsBoundsChangedNotifications=YES;
    return self;
}
- (void)_mwStopObservingDocument {
    if(!_documentView)return;
    NSNotificationCenter *nc=[NSNotificationCenter defaultCenter];
    [nc removeObserver:self name:NSViewFrameDidChangeNotification object:_documentView];
    [nc removeObserver:self name:NSViewBoundsDidChangeNotification object:_documentView];
}
- (void)dealloc { [self _mwStopObservingDocument]; [_documentView release]; [_backgroundColor release]; [super dealloc]; }
- (BOOL)isFlipped { return YES; }
- (void)_mwReflectDocumentGeometry {
    self.needsDisplay=YES;
    NSView *parent=self.superview;
    if([parent isKindOfClass:[NSScrollView class]])[(NSScrollView *)parent reflectScrolledClipView:self];
}
- (void)_mwRefreshDocumentGeometry {
    NSPoint old=self.bounds.origin;
    [self scrollToPoint:old];
    /* scrollToPoint reflects a moving viewport itself, but a size change
       also affects indicators when the origin remains stationary. */
    if(NSEqualPoints(old,self.bounds.origin))[self _mwReflectDocumentGeometry];
}
- (void)setDocumentView:(NSView *)v {
    if(v==_documentView)return;
    [self retain];[v retain];_mwChangingDocument=YES;
    @try {
        [self _mwStopObservingDocument];
        [_documentView removeFromSuperview];
        [_documentView release];_documentView=v;
        if(v) {
            [self addSubview:v];
            v.postsFrameChangedNotifications=YES;
            v.postsBoundsChangedNotifications=YES;
            NSNotificationCenter *nc=[NSNotificationCenter defaultCenter];
            [nc addObserver:self selector:@selector(viewFrameChanged:) name:NSViewFrameDidChangeNotification object:v];
            [nc addObserver:self selector:@selector(viewFrameChanged:) name:NSViewBoundsDidChangeNotification object:v];
        }
        NSPoint origin=v?v.frame.origin:NSZeroPoint;
        if(!NSEqualPoints(self.bounds.origin,origin))[self setBoundsOrigin:origin];
        [self _mwReflectDocumentGeometry];
    } @finally { _mwChangingDocument=NO;[self release]; }
}
- (void)viewFrameChanged:(NSNotification *)note {
    if(_mwChangingDocument || !_documentView || (note && note.object!=_documentView))return;
    [self retain];_mwChangingDocument=YES;
    @try { [self _mwRefreshDocumentGeometry]; }
    @finally { _mwChangingDocument=NO;[self release]; }
}
- (void)setFrameSize:(NSSize)s {
    BOOL changed=!NSEqualSizes(self.frame.size,s);
    if(_mwChangingDocument || !changed){[super setFrameSize:s];return;}
    [self retain];_mwChangingDocument=YES;
    @try {
        [super setFrameSize:s];
        [self _mwRefreshDocumentGeometry];
    } @finally { _mwChangingDocument=NO;[self release]; }
}
@end
#include "scroll_indicator_model.h"
@implementation NSScrollView { NSScroller *_verticalScroller,*_horizontalScroller;BOOL _mwTiling; }
- (instancetype)initWithFrame:(NSRect)r {
    if ((self = [super initWithFrame:r])) {
        NSClipView *c = [[NSClipView alloc] initWithFrame:NSMakeRect(0, 0, r.size.width, r.size.height)];
        self.contentView = c; [c release];
    }
    return self;
}
- (void)dealloc { [_contentView release]; [_verticalScroller release]; [_horizontalScroller release]; [_backgroundColor release]; [super dealloc]; }
- (void)setContentView:(NSClipView *)c {
    if(c==_contentView)return;
    [c retain];[_contentView removeFromSuperview];[_contentView release];_contentView=c;
    if(c)[self addSubview:c];
    [self tile];
}
- (NSView *)documentView { return _contentView.documentView; }
- (void)setDocumentView:(NSView *)v { _contentView.documentView = v; }
- (NSSize)contentSize { return _contentView.frame.size; }
- (NSScroller *)verticalScroller{return _verticalScroller;}
- (NSScroller *)horizontalScroller{return _horizontalScroller;}
- (void)setVerticalScroller:(NSScroller *)scroller {
    if(scroller==_verticalScroller)return;
    [scroller retain];[_verticalScroller removeFromSuperview];[_verticalScroller release];_verticalScroller=scroller;
    if(scroller&&_hasVerticalScroller)[self addSubview:scroller];
    [self tile];
}
- (void)setHorizontalScroller:(NSScroller *)scroller {
    if(scroller==_horizontalScroller)return;
    [scroller retain];[_horizontalScroller removeFromSuperview];[_horizontalScroller release];_horizontalScroller=scroller;
    if(scroller&&_hasHorizontalScroller)[self addSubview:scroller];
    [self tile];
}
- (void)setHasVerticalScroller:(BOOL)flag {
    if(_hasVerticalScroller==flag)return;
    _hasVerticalScroller=flag;
    if(flag) {
        if(!_verticalScroller)_verticalScroller=[[NSScroller alloc]initWithFrame:NSZeroRect];
        if(_verticalScroller.superview!=self)[self addSubview:_verticalScroller];
    } else [_verticalScroller removeFromSuperview];
    [self tile];
}
- (void)setHasHorizontalScroller:(BOOL)flag {
    if(_hasHorizontalScroller==flag)return;
    _hasHorizontalScroller=flag;
    if(flag) {
        if(!_horizontalScroller)_horizontalScroller=[[NSScroller alloc]initWithFrame:NSZeroRect];
        if(_horizontalScroller.superview!=self)[self addSubview:_horizontalScroller];
    } else [_horizontalScroller removeFromSuperview];
    [self tile];
}
- (void)setAutohidesScrollers:(BOOL)flag {if(_autohidesScrollers==flag)return;_autohidesScrollers=flag;[self tile];}
- (void)setBorderType:(NSBorderType)border {if(_borderType==border)return;_borderType=border;[self tile];}
- (MWScrollTile)_mwScrollTile {
    NSRect b=self.bounds; NSSize doc=_contentView.documentView.frame.size;
    return mw_scroll_tile(b.size.width,b.size.height,_borderType==NSNoBorder?0:1,[NSScroller scrollerWidth],doc.width,doc.height,
        _hasVerticalScroller&&_verticalScroller!=nil,_hasHorizontalScroller&&_horizontalScroller!=nil,_autohidesScrollers);
}
- (void)tile {
    if(_mwTiling||!_contentView)return;
    [self retain];_mwTiling=YES;
    @try {
        NSRect b=self.bounds;CGFloat e=_borderType==NSNoBorder?0:1;MWScrollTile layout=[self _mwScrollTile];
        CGFloat x=b.origin.x+fmin(e,b.size.width/2),y=b.origin.y+fmin(e,b.size.height/2);
        CGFloat cy=self.isFlipped?y:y+layout.horizontal;
        NSRect content=NSMakeRect(x,cy,layout.width,layout.height);
        if(!NSEqualRects(_contentView.frame,content))_contentView.frame=content;
        if(_hasVerticalScroller) {
            _verticalScroller.hidden=layout.vertical==0;
            _verticalScroller.frame=NSMakeRect(x+layout.width,cy,layout.vertical,layout.height);
        }
        if(_hasHorizontalScroller) {
            _horizontalScroller.hidden=layout.horizontal==0;
            _horizontalScroller.frame=NSMakeRect(x,self.isFlipped?y+layout.height:y,layout.width,layout.horizontal);
        }
        [self reflectScrolledClipView:_contentView];
        self.needsDisplay=YES;
    } @finally {_mwTiling=NO;[self release];}
}
- (void)resizeSubviewsWithOldSize:(NSSize)old {
    [super resizeSubviewsWithOldSize:old];[self tile];
}
- (void)reflectScrolledClipView:(NSClipView *)c {
    if(c!=_contentView||!c)return;
    if(!_mwTiling&&_autohidesScrollers) {
        MWScrollTile t=[self _mwScrollTile];
        if((_hasVerticalScroller&&_verticalScroller&&(t.vertical==0)!=_verticalScroller.isHidden)||
            (_hasHorizontalScroller&&_horizontalScroller&&(t.horizontal==0)!=_horizontalScroller.isHidden)){[self tile];return;}
    }
    NSRect b=c.bounds,d=c.documentRect;
    MWScrollIndicator vx=mw_scroll_indicator(d.size.width,b.size.width,b.origin.x-d.origin.x),
                      vy=mw_scroll_indicator(d.size.height,b.size.height,b.origin.y-d.origin.y);
    if(_hasVerticalScroller){_verticalScroller.knobProportion=vy.proportion;_verticalScroller.doubleValue=vy.value;_verticalScroller.enabled=vy.enabled;}
    if(_hasHorizontalScroller){_horizontalScroller.knobProportion=vx.proportion;_horizontalScroller.doubleValue=vx.value;_horizontalScroller.enabled=vx.enabled;}
    for(NSView *v in self.subviews)
        if(v!=c&&[v isKindOfClass:[NSClipView class]]) {
            NSRect header=v.bounds;
            if(header.origin.x!=b.origin.x){header.origin.x=b.origin.x;[v setBoundsOrigin:header.origin];v.needsDisplay=YES;}
        }
}
@end
static void mw_text_option_set(id self, SEL _cmd, void *v) { }
@implementation NSText
- (void)dealloc { [_string release]; [_font release]; [_textColor release]; [_backgroundColor release]; [super dealloc]; }
- (BOOL)acceptsFirstResponder { return _editable || _selectable; }
- (void)keyDown:(NSEvent *)e { if (_editable) [self interpretKeyEvents:@[e]]; else [super keyDown:e]; }
- (void)insertText:(id)s { if (!_editable) return; NSString *t = [s isKindOfClass:[NSAttributedString class]] ? [s string] : s; self.string = [(_string ? _string : @"") stringByAppendingString:t]; }
- (void)deleteBackward:(id)s { if (_editable && [_string length]) self.string = [_string substringToIndex:[_string length] - 1]; }
/* the many text options apps set (spelling, substitutions, link detection...): accepted and ignored */
+ (BOOL)resolveInstanceMethod:(SEL)sel {
    const char *n = sel_getName(sel); size_t l = strlen(n);
    if (l > 4 && !strncmp(n, "set", 3) && strchr(n, ':') == n + l - 1) {
        class_addMethod(self, sel, (IMP)mw_text_option_set, "v@:@"); return YES;
    }
    return [super resolveInstanceMethod:sel];
}
@end
NSNotificationName const NSTextDidBeginEditingNotification = @"NSTextDidBeginEditingNotification", NSTextDidEndEditingNotification = @"NSTextDidEndEditingNotification",
    NSTextDidChangeNotification = @"NSTextDidChangeNotification", NSTextViewDidChangeSelectionNotification = @"NSTextViewDidChangeSelectionNotification";
/* a text view: the text is its NSTextStorage, laid out with its runs and paragraph styles (coretext.m); the selection
 * and a caret; clicking and dragging, typing, deleting, moving by character, word and line, and copy/paste. A window's
 * field editor is one too: on a single line it scrolls sideways, and over a password it shows dots.
 * text an input method is still composing is not shown (only what it commits). */
#include "textkit_model.h"
@implementation NSTextView {
    NSTextStorage *_storage; NSLayoutManager *_lm; NSTextContainer *_tc; NSDictionary *_typing; NSColor *_ipColor; NSUndoManager *_textUndo;
    NSRange _sel; NSArray *_selectionRanges; NSDictionary *_selectionAttributes; id<NSTextViewDelegate> _tvDelegate; BOOL _allowsUndo, _fieldEditor, _ending, _vres, _hres; NSInteger _movement; NSSize _minSize, _maxSize, _inset;
    _MWTextLayout *_layout; NSString *_layoutText; CGFloat _layoutWidth,_layoutHeight; NSUInteger _layoutLines,_anchor;
    BOOL _single, _secure; NSTextAlignment _align; CGFloat _scrollX;
}
@synthesize fieldEditor = _fieldEditor, verticallyResizable = _vres, horizontallyResizable = _hres, minSize = _minSize, maxSize = _maxSize, textContainerInset = _inset;
/* a text view of this class inside a scroll view (macOS 10.14) */
+ (NSScrollView *)scrollableTextView {
    NSScrollView *sv = [[[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 240, 135)] autorelease];
    sv.hasVerticalScroller = YES;
    NSTextView *tv = [[[self alloc] initWithFrame:NSMakeRect(0, 0, 240, 135)] autorelease];
    tv.autoresizingMask = NSViewWidthSizable;
    sv.documentView = tv;
    return sv;
}
+ (NSScrollView *)scrollablePlainDocumentContentTextView { return [self scrollableTextView]; }
+ (NSScrollView *)scrollableDocumentContentTextView { return [self scrollableTextView]; }
- (instancetype)initWithFrame:(NSRect)r textContainer:(NSTextContainer *)c {
    if ((self = [super initWithFrame:r])) {
        /* A supplied container may already be part of an assembled text
         * system. Reuse its storage and layout manager, not a new document.
         * The local implementation retains its three objects and uses
         * nonretained reverse links so an ordinary detached graph cannot cycle. */
        if(c.textView){[self release];[NSException raise:NSInvalidArgumentException format:@"Text container already has a text view"];return nil;}
        _tc=c?[c retain]:[[NSTextContainer alloc] initWithSize:NSMakeSize(r.size.width,1e7)];
        _lm=_tc.layoutManager?[_tc.layoutManager retain]:[[NSLayoutManager alloc]init];
        _storage=_lm.textStorage?[_lm.textStorage retain]:[[NSTextStorage alloc]init];
        [_storage addLayoutManager:_lm];[_lm addTextContainer:_tc];
        if(!c)_tc.widthTracksTextView=YES;
        _tc.textView=self;
        self.editable = YES; self.selectable = YES; self.drawsBackground = YES; self.richText = YES;
        _vres = YES; _maxSize = NSMakeSize(1e7, 1e7);
        _typing = [@{NSFontAttributeName: [NSFont systemFontOfSize:12], NSForegroundColorAttributeName: [NSColor textColor]} copy];
    }
    return self;
}
- (instancetype)initWithFrame:(NSRect)r { return [self initWithFrame:r textContainer:nil]; }
- (void)dealloc {
    if(_tc.textView==self)_tc.textView=nil;
    [_textUndo removeAllActions];[_textUndo release];[_storage release];[_lm release];[_tc release];
    [_typing release];[_ipColor release];[_selectionRanges release];[_selectionAttributes release];[_layout release];[_layoutText release];[super dealloc];
}
- (BOOL)isFlipped { return YES; }
- (NSTextStorage *)textStorage { return _storage; }
- (NSLayoutManager *)layoutManager { return _lm; }
- (NSTextContainer *)textContainer { return _tc; }
- (void)setTextContainer:(NSTextContainer *)c {
    if(c==_tc)return;
    if(c&&(c.layoutManager||c.textView)){[NSException raise:NSInvalidArgumentException format:@"Replacement container must be unattached"];return;}
    NSArray *list=_lm.textContainers;NSUInteger idx=[list indexOfObjectIdenticalTo:_tc];
    [c retain];
    if(_tc.textView==self)_tc.textView=nil;
    if(idx!=NSNotFound)[_lm removeTextContainerAtIndex:idx];
    [_tc release];_tc=c;
    if(c){[_lm insertTextContainer:c atIndex:mw_tk_replacement_index(idx,_lm.textContainers.count)];c.textView=self;}
    [_layout release];_layout=nil;[_layoutText release];_layoutText=nil;
    self.needsDisplay=YES;
}
- (void)replaceTextContainer:(NSTextContainer *)c {
    if(!c){[NSException raise:NSInvalidArgumentException format:@"Replacement text container is nil"];return;}
    self.textContainer=c;
}
- (id<NSTextViewDelegate>)delegate { return _tvDelegate; }
- (void)setDelegate:(id<NSTextViewDelegate>)d { _tvDelegate = d; }
- (NSDictionary *)typingAttributes { return _typing; }
- (void)setTypingAttributes:(NSDictionary *)a { [_typing release]; _typing = [a copy]; }
- (NSColor *)insertionPointColor { return _ipColor ?: [NSColor textColor]; }
- (void)setInsertionPointColor:(NSColor *)c { [c retain]; [_ipColor release]; _ipColor = c; }
- (NSString *)string { return [[_storage.string copy] autorelease]; }
- (void)setString:(NSString *)s {
    [_textUndo removeAllActions];
    [_storage replaceCharactersInRange:NSMakeRange(0, [_storage length]) withAttributedString:[[[NSAttributedString alloc] initWithString:s ?: @"" attributes:_typing] autorelease]];
    [_selectionRanges release];_selectionRanges=nil;
    _sel = NSMakeRange([_storage length], 0); [self _mwLayout];
}
- (NSFont *)font { return [_storage length] ? [_storage attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL] : _typing[NSFontAttributeName]; }
- (void)setFont:(NSFont *)f { if (!f) return; [self _mwType:NSFontAttributeName value:f]; }
- (NSColor *)textColor { return _typing[NSForegroundColorAttributeName]; }
- (void)setTextColor:(NSColor *)c { if (!c) return; [self _mwType:NSForegroundColorAttributeName value:c]; }
- (void)_mwType:(NSString *)k value:(id)v {
    NSMutableDictionary *t = [[_typing mutableCopy] autorelease]; t[k] = v; self.typingAttributes = t;
    if ([_storage length]) [_storage addAttribute:k value:v range:NSMakeRange(0, [_storage length])];
    self.needsDisplay = YES;
}
- (NSRange)selectedRange { MWTKRange q=mw_tk_clip((MWTKRange){_sel.location,_sel.length},_storage.length);return NSMakeRange(q.location,q.length); }
- (void)_mwApplySelectedRange:(NSRange)r ranges:(NSArray *)a {
    NSUInteger n = [_storage length];MWTKRange q=mw_tk_clip((MWTKRange){r.location,r.length},n);r=NSMakeRange(q.location,q.length);
    [a retain];[_selectionRanges release];_selectionRanges=a;_sel=r;self.needsDisplay=YES;
    if (_anchor != r.location && _anchor != NSMaxRange(r)) _anchor = r.location;   /* where Shift extends it from */
    /* typing continues in the style of the text before the caret */
    if (n && self.richText) { NSDictionary *a = [_storage attributesAtIndex:r.location ? r.location - 1 : 0 effectiveRange:NULL]; if ([a count]) self.typingAttributes = a; }
    if ([(id)_tvDelegate respondsToSelector:@selector(textViewDidChangeSelection:)]) [_tvDelegate textViewDidChangeSelection:[NSNotification notificationWithName:NSTextViewDidChangeSelectionNotification object:self]];
}
- (void)setSelectedRange:(NSRange)r {[self _mwApplySelectedRange:r ranges:nil];}
- (NSArray *)_mwNormalizedSelections:(NSArray *)a {
    NSUInteger count=a.count;MWTKRange *buf=calloc(count?count:1,sizeof(*buf));
    if(!buf)return @[[NSValue valueWithRange:self.selectedRange]];
    for(NSUInteger i=0;i<count;i++){NSRange r=[a[i] rangeValue];buf[i]=(MWTKRange){r.location,r.length};}
    NSUInteger n=mw_tk_selection_normalize(buf,count,_storage.length,self.selectedRange.location);
    NSMutableArray *out=[NSMutableArray arrayWithCapacity:n];
    for(NSUInteger i=0;i<n;i++)[out addObject:[NSValue valueWithRange:NSMakeRange(buf[i].location,buf[i].length)]];
    free(buf);return [[out copy] autorelease];
}
- (NSArray *)selectedRanges { return _selectionRanges?[self _mwNormalizedSelections:_selectionRanges]:@[[NSValue valueWithRange:self.selectedRange]]; }
- (void)setSelectedRanges:(NSArray *)a {
    if(!a.count)return;
    NSArray *ranges=[self _mwNormalizedSelections:a];
    [self _mwApplySelectedRange:[ranges[0] rangeValue] ranges:ranges.count>1?ranges:nil];
}
/* Display-only selection styles; the immutable snapshot never changes
 * the document, typing attributes, or layout-affecting font values. */
- (NSDictionary *)selectedTextAttributes {
    return _selectionAttributes?:@{NSBackgroundColorAttributeName:[NSColor selectedTextBackgroundColor]};
}
- (void)setSelectedTextAttributes:(NSDictionary *)attributes {
    NSMutableDictionary *valid=[NSMutableDictionary dictionary];
    for(NSString *key in @[NSForegroundColorAttributeName,NSBackgroundColorAttributeName,NSUnderlineStyleAttributeName]){
        id value=attributes[key];
        if(value&&[value isKindOfClass:[key isEqual:NSUnderlineStyleAttributeName]?[NSNumber class]:[NSColor class]])valid[key]=value;
    }
    NSDictionary *next=attributes?[valid copy]:nil;
    [_selectionAttributes release];_selectionAttributes=next;self.needsDisplay=YES;
}
- (BOOL)hasMarkedText { return NO; }
- (BOOL)allowsUndo { return _allowsUndo; }
- (void)setAllowsUndo:(BOOL)enabled {
    _allowsUndo = enabled;
    if (!enabled) { [_textUndo removeAllActions]; [_textUndo release]; _textUndo = nil; }
}
- (NSUndoManager *)undoManager {
    if (!_allowsUndo || _secure) return nil;
    if (!_textUndo) _textUndo = [NSUndoManager new];
    return _textUndo;
}
- (void)undo:(id)sender { if (self.isEditable) [self.undoManager undo]; }
- (void)redo:(id)sender { if (self.isEditable) [self.undoManager redo]; }
/* geometry: the text wrapped at the view's width less the insets and the container's line padding */
- (void)_mwEditorForSingleLine:(BOOL)single secure:(BOOL)secure alignment:(NSTextAlignment)a {
    if (secure) { [_textUndo removeAllActions]; [_textUndo release]; _textUndo = nil; }
    _single = single; _secure = secure; _align = a; _scrollX = 0; self.drawsBackground = !single; self.editable = YES; _tc.lineFragmentPadding = 5;
}
- (BOOL)isFieldEditor { return _fieldEditor; }
/* one line: how far it is scrolled so that the caret shows, or where its alignment puts it */
- (CGFloat)_mwLineX {
    CGFloat w = self.bounds.size.width, tw = ceil(mw_text_caret([self _mwLayoutNow], [_storage length], self.font).origin.x) + 1;
    if (tw <= w) { _scrollX = 0; return _align == NSTextAlignmentCenter ? floor((w - tw) / 2) : _align == NSTextAlignmentRight ? w - tw : 0; }
    CGFloat x = mw_text_caret([self _mwLayoutNow], [self _mwHead], self.font).origin.x;
    if (x < _scrollX) _scrollX = x;
    if (x > _scrollX + w - 1) _scrollX = x - w + 1;
    _scrollX = fmax(0, fmin(_scrollX, tw - w));
    return -_scrollX;
}
- (void)_mwUpdateContainerTracking {
    if(!_tc)return;NSSize b=self.bounds.size,s=_tc.size;
    s.width=mw_tk_tracked_extent(b.width,_inset.width,s.width,_tc.widthTracksTextView);
    s.height=mw_tk_tracked_extent(b.height,_inset.height,s.height,_tc.heightTracksTextView);
    _tc.size=s;self.needsDisplay=YES;
}
- (void)setTextContainerInset:(NSSize)s {_inset=NSMakeSize(fmax(0,s.width),fmax(0,s.height));[self _mwUpdateContainerTracking];}
- (NSPoint)textContainerOrigin {NSPoint p=self.bounds.origin;return NSMakePoint(p.x+_inset.width,p.y+_inset.height);}
- (NSRect)_mwTextRect {
    NSRect b=self.bounds;CGFloat pad=_tc?fmax(0,_tc.lineFragmentPadding):5;
    if(_single)return NSMakeRect([self _mwLineX],0,1e6,b.size.height);
    NSPoint p=self.textContainerOrigin;NSSize s=_tc?_tc.size:b.size;
    return NSMakeRect(p.x+pad,p.y,s.width>0?fmax(.001,s.width-2*pad):1e7,s.height);
}
/* the layout, kept while the text, its attributes and the width stay the same */
- (_MWTextLayout *)_mwLayoutNow {
    NSRect r=_single?NSZeroRect:[self _mwTextRect];
    CGFloat w=_single?1e6:r.size.width,h=_single?0:r.size.height;
    NSUInteger maxLines=_single?0:_tc.maximumNumberOfLines;
    NSString *key = [NSString stringWithFormat:@"%lu %lu", (unsigned long)[_storage length], (unsigned long)[_storage hash]];
    NSAttributedString *snap = [[_storage copy] autorelease];
    if (!_layout || w != _layoutWidth || h!=_layoutHeight || maxLines!=_layoutLines || ![_layoutText isEqual:key] || ![objc_getAssociatedObject(self, "mw_snap") isEqualToAttributedString:snap]) {
        NSAttributedString *shown = _secure && [snap length] ? [[[NSAttributedString alloc] initWithString:mw_dots([snap length]) attributes:_typing] autorelease] : snap;
        [_layout release]; _layout = [mw_text_layout_allocated(shown,w,h,maxLines) retain];
        [_layoutText release]; _layoutText = [key copy]; _layoutWidth = w;_layoutHeight=h;_layoutLines=maxLines;
        objc_setAssociatedObject(self, "mw_snap", snap, OBJC_ASSOCIATION_RETAIN);
    }
    return _layout;
}
- (NSSize)_mwTextSize:(NSString *)s {
    _MWTextLayout *t = [self _mwLayoutNow];
    CGFloat a, d; mw_font_metrics(self.font, &a, &d);
    return NSMakeSize(0, fmax(t->height, ceil(a + d)));
}
- (void)_mwLayout {
    if (_vres) {   /* grow with the text, like a text view in a scroll view */
        CGFloat natural=[self _mwTextSize:_storage.string].height;
        if(_tc.heightTracksTextView&&!_single){
            _MWTextLayout *full=mw_text_layout_allocated(_storage,[self _mwTextRect].size.width,0,_tc.maximumNumberOfLines);
            natural=fmax(natural,full->height);
        }
        CGFloat h=natural+2*_inset.height;
        CGFloat want = fmin(fmax(h, _minSize.height), _maxSize.height), min = self.superview ? self.superview.bounds.size.height : 0;
        if (fabs(fmax(want, min) - self.frame.size.height) > 0.5) [self setFrameSize:NSMakeSize(self.frame.size.width, fmax(want, min))];
    }
    self.needsDisplay = YES;
}
- (void)drawRect:(NSRect)r {
    if (self.drawsBackground) mw_fill_round(self.bounds, 0, self.backgroundColor ?: [NSColor textBackgroundColor]);
    NSRect t = [self _mwTextRect];
    _MWTextLayout *l = [self _mwLayoutNow];
    NSArray *selections=self.isSelectable?self.selectedRanges:@[];
    NSDictionary *style=self.selectedTextAttributes;NSColor *bg=style[NSBackgroundColorAttributeName];
    unsigned flags=(style[NSForegroundColorAttributeName]?MWTKStyleForeground:0)|(bg?MWTKStyleBackground:0)|
                   (style[NSUnderlineStyleAttributeName]?MWTKStyleUnderline:0);
    NSAttributedString *display=_secure?_storage:[_lm _mwTemporaryDrawingText];
    NSMutableAttributedString *overlay=nil;
    for(NSValue *selection in selections){
        NSRange r=selection.rangeValue;
        MWTKSelectionPaint p=mw_tk_selection_paint((MWTKRange){r.location,r.length},l->length,flags,_secure);
        if(!p.styles)continue;r=NSMakeRange(p.range.location,p.range.length);
        if(p.styles&MWTKStyleBackground)for(NSValue *v in mw_text_rects(l,r)){
            NSRect q=v.rectValue;q.origin.x+=t.origin.x;q.origin.y+=t.origin.y;mw_fill_round(q,0,bg);
        }
        /* Preserve the secure field's masked layout and the existing default
         * paint path. For ordinary custom styles, overlay after temporary
         * display attributes on a private copy, never the text storage. */
        if(!_secure&&_selectionAttributes&&display.length){
            if(!overlay)overlay=[[display mutableCopy] autorelease];
            [overlay addAttributes:style range:r];
        }
    }
    if(overlay)display=overlay;
    _MWTextLayout *visual=(display&&display!=_storage)?mw_text_layout_allocated(display,_single?1e6:t.size.width,_single?0:t.size.height,_single?0:_tc.maximumNumberOfLines):l;
    mw_text_layout_draw(visual,t.origin);
    if (self.window.firstResponder == self && self.isEditable && !_sel.length && _sel.location<=l->length) {
        NSRect c = mw_text_caret(l, _sel.location, self.font);
        [self.insertionPointColor setFill];
        NSRectFill(NSMakeRect(t.origin.x + c.origin.x, t.origin.y + c.origin.y, 1, c.size.height));
    }
}
- (NSUInteger)characterIndexForInsertionAtPoint:(NSPoint)p {
    NSRect t = [self _mwTextRect];
    return mw_text_index([self _mwLayoutNow], NSMakePoint(p.x - t.origin.x, p.y - t.origin.y));
}
- (NSRect)firstRectForCharacterRange:(NSRange)r actualRange:(NSRangePointer)ar {
    NSRect t = [self _mwTextRect], c = mw_text_caret([self _mwLayoutNow], r.location, self.font);
    c.origin.x += t.origin.x; c.origin.y += t.origin.y;
    if (ar) *ar = r;
    return [self.window convertRectToScreen:[self convertRect:c toView:nil]];
}
- (BOOL)acceptsFirstResponder { return self.isSelectable; }
- (BOOL)becomeFirstResponder {
    if ([(id)_tvDelegate respondsToSelector:@selector(textShouldBeginEditing:)] && ![_tvDelegate textShouldBeginEditing:self]) return NO;
    NSNotification *n = [NSNotification notificationWithName:NSTextDidBeginEditingNotification object:self];
    if ([(id)_tvDelegate respondsToSelector:@selector(textDidBeginEditing:)]) [_tvDelegate textDidBeginEditing:n];
    [[NSNotificationCenter defaultCenter] postNotification:n];
    self.needsDisplay = YES; return YES;
}
- (BOOL)resignFirstResponder {
    if (!_ending && [(id)_tvDelegate respondsToSelector:@selector(textShouldEndEditing:)] && ![_tvDelegate textShouldEndEditing:self]) return NO;
    if (_ending) return YES;   /* the delegate takes a field editor out of its window: that resigns again */
    _ending = YES;
    NSNotification *n = [NSNotification notificationWithName:NSTextDidEndEditingNotification object:self userInfo:@{@"NSTextMovement": @(_movement)}];
    _movement = 0;
    if ([(id)_tvDelegate respondsToSelector:@selector(textDidEndEditing:)]) [_tvDelegate textDidEndEditing:n];
    [[NSNotificationCenter defaultCenter] postNotification:n];
    _ending = NO;
    self.needsDisplay = YES; return YES;
}
- (void)mouseDown:(NSEvent *)e {
    [self.window makeFirstResponder:self];
    NSUInteger i = [self characterIndexForInsertionAtPoint:[self convertPoint:e.locationInWindow fromView:nil]];
    if (e.clickCount >= 2) {   /* a word, or the paragraph */
        NSString *s = _storage.string;
        if (e.clickCount >= 3 || ![s length]) { self.selectedRange = [s paragraphRangeForRange:NSMakeRange(MIN(i, [s length]), 0)]; return; }
        NSUInteger a = MIN(i, [s length] - 1), b = a;
        NSCharacterSet *w = [NSCharacterSet alphanumericCharacterSet];
        while (a > 0 && [w characterIsMember:[s characterAtIndex:a - 1]]) a--;
        while (b < [s length] && [w characterIsMember:[s characterAtIndex:b]]) b++;
        self.selectedRange = NSMakeRange(a, MAX(b, a + 1) - a);
        return;
    }
    if (e.modifierFlags & NSEventModifierFlagShift) { [self _mwMove:i extend:YES]; return; }
    _anchor = i;
    self.selectedRange = NSMakeRange(i, 0);
}
- (void)mouseDragged:(NSEvent *)e {
    NSUInteger i = [self characterIndexForInsertionAtPoint:[self convertPoint:e.locationInWindow fromView:nil]];
    self.selectedRange = NSMakeRange(MIN(_anchor, i), (NSUInteger)labs((long)i - (long)_anchor));
}
/* Ctrl (or Command) with C, X, V or A when no menu took it: an app without an Edit menu still copies and pastes */
- (void)keyDown:(NSEvent *)e {
    NSEventModifierFlags m = e.modifierFlags & (NSEventModifierFlagControl | NSEventModifierFlagCommand | NSEventModifierFlagOption);
    if (m == NSEventModifierFlagControl || m == NSEventModifierFlagCommand) {
        NSString *k = [e.charactersIgnoringModifiers lowercaseString];
        SEL s = [k isEqualToString:@"c"] ? @selector(copy:) : [k isEqualToString:@"x"] ? @selector(cut:) : [k isEqualToString:@"v"] ? @selector(paste:) : [k isEqualToString:@"a"] ? @selector(selectAll:) : 0;
        if ([k isEqualToString:@"z"] && self.undoManager) {
            if (e.modifierFlags & NSEventModifierFlagShift) [self redo:self]; else [self undo:self];
            return;
        }
        if (m == NSEventModifierFlagControl && [k isEqualToString:@"y"] && self.undoManager) {
            [self redo:self]; return;
        }
        if (s) { ((void (*)(id, SEL, id))objc_msgSend)(self, s, self); return; }
        unichar c = [k length] ? [k characterAtIndex:0] : 0;
        if (c >= 0x20 && c < 0x7f) { [super keyDown:e]; return; }   /* another shortcut, not text */
    }
    if (self.isEditable || self.isSelectable) [self interpretKeyEvents:@[e]]; else [super keyDown:e];
}
- (NSMenu *)menuForEvent:(NSEvent *)e {
    if (self.menu || !self.isSelectable) return self.menu;
    NSMenu *m = [[[NSMenu alloc] initWithTitle:@""] autorelease];
    if (self.isEditable) [m addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@""].target = self;
    [m addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@""].target = self;
    if (self.isEditable) [m addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@""].target = self;
    [m addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@""].target = self;
    return m;
}
- (void)doCommandBySelector:(SEL)s {
    if ([(id)_tvDelegate respondsToSelector:@selector(textView:doCommandBySelector:)] && [_tvDelegate textView:self doCommandBySelector:s]) return;
    if ([self respondsToSelector:s]) ((void (*)(id, SEL, id))objc_msgSend)(self, s, self);
}
- (BOOL)shouldChangeTextInRange:(NSRange)r replacementString:(NSString *)s {
    if (!self.isEditable) return NO;
    return ![(id)_tvDelegate respondsToSelector:@selector(textView:shouldChangeTextInRange:replacementString:)] || [_tvDelegate textView:self shouldChangeTextInRange:r replacementString:s];
}
- (void)didChangeText {
    [self _mwLayout];
    NSNotification *n = [NSNotification notificationWithName:NSTextDidChangeNotification object:self];
    if ([(id)_tvDelegate respondsToSelector:@selector(textDidChange:)]) [_tvDelegate textDidChange:n];
    [[NSNotificationCenter defaultCenter] postNotification:n];
}
/* Register only the affected attributed range, not a complete document
 * snapshot. The reciprocal operation registered during undo is the redo. */
- (void)_mwReplaceAttributed:(NSRange)r with:(NSAttributedString *)text selection:(NSRange)selection {
    NSUInteger n = [_storage length];
    if (r.location > n || r.length > n-r.location || !text) return;
    NSUndoManager *u = self.undoManager;
    if (u && u.isUndoRegistrationEnabled) {
        NSAttributedString *old = [_storage attributedSubstringFromRange:r];
        NSDictionary *inverse = @{ @"range": [NSValue valueWithRange:NSMakeRange(r.location,text.length)],
                                    @"text": old, @"selection": [NSValue valueWithRange:_sel] };
        [u registerUndoWithTarget:self selector:@selector(_mwApplyTextUndo:) object:inverse];
        [u setActionName:@"Typing"];
    }
    [_storage replaceCharactersInRange:r withAttributedString:text];
    n = [_storage length];
    if (selection.location > n) selection = NSMakeRange(n,0);
    if (selection.length > n-selection.location) selection.length = n-selection.location;
    [_selectionRanges release];_selectionRanges=nil;_sel = selection; _anchor = _sel.location;
    [self didChangeText];
    self.selectedRange = _sel;
    [self scrollRangeToVisible:_sel];
}
- (void)_mwApplyTextUndo:(NSDictionary *)operation {
    [self _mwReplaceAttributed:[operation[@"range"] rangeValue] with:operation[@"text"]
                     selection:[operation[@"selection"] rangeValue]];
}
- (void)_mwReplace:(NSRange)r with:(NSString *)t {
    NSUInteger n = [_storage length];
    if (r.location > n || r.length > n-r.location || ![self shouldChangeTextInRange:r replacementString:t]) return;
    NSAttributedString *replacement = [[[NSAttributedString alloc] initWithString:t attributes:_typing] autorelease];
    [self _mwReplaceAttributed:r with:replacement selection:NSMakeRange(r.location+[t length],0)];
}
- (void)insertText:(id)s replacementRange:(NSRange)r {
    NSString *t = [s isKindOfClass:[NSAttributedString class]] ? [s string] : s;
    if (!self.isEditable) return;
    if (_single) t = [[t componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]] componentsJoinedByString:@" "];   /* a pasted line break */
    [self _mwReplace:r.location == NSNotFound ? _sel : r with:t ?: @""];
}
- (void)insertText:(id)s { [self insertText:s replacementRange:NSMakeRange(NSNotFound, 0)]; }
- (void)insertNewline:(id)s {
    if (!_fieldEditor) { [self insertText:@"\n"]; return; }
    id d = _tvDelegate;
    _movement = 0x10;   /* NSReturnTextMovement */
    [self.window makeFirstResponder:[d isKindOfClass:[NSTableView class]] ? d : nil];
}
- (void)insertLineBreak:(id)s { [self insertText:@"\n"]; }
- (void)insertNewlineIgnoringFieldEditor:(id)s { [self insertText:@"\n"]; }
- (void)insertTab:(id)s { if (_fieldEditor) [self.window selectNextKeyView:self]; else [self insertText:@"\t"]; }
- (void)insertBacktab:(id)s { [self.window selectPreviousKeyView:self]; }
- (void)deleteBackward:(id)s {
    if (_sel.length) [self _mwReplace:_sel with:@""];
    else if (_sel.location > 0) { NSRange c = [_storage.string rangeOfComposedCharacterSequenceAtIndex:_sel.location - 1]; [self _mwReplace:c with:@""]; }
}
- (void)deleteForward:(id)s {
    if (_sel.length) [self _mwReplace:_sel with:@""];
    else if (_sel.location < [_storage length]) [self _mwReplace:[_storage.string rangeOfComposedCharacterSequenceAtIndex:_sel.location] with:@""];
}
/* the end of the selection that moves (the other one is the anchor), and moving it */
- (NSUInteger)_mwHead { return _sel.length && _anchor == NSMaxRange(_sel) ? _sel.location : NSMaxRange(_sel); }
- (void)_mwMove:(NSUInteger)i extend:(BOOL)x {
    i = MIN(i, [_storage length]);
    if (!x) _anchor = i;
    self.selectedRange = NSMakeRange(MIN(_anchor, i), MAX(_anchor, i) - MIN(_anchor, i));
    [self scrollRangeToVisible:NSMakeRange(i, 0)];
}
- (NSUInteger)_mwBefore:(NSUInteger)i { return i ? [_storage.string rangeOfComposedCharacterSequenceAtIndex:i - 1].location : 0; }
- (NSUInteger)_mwAfter:(NSUInteger)i { return i < [_storage length] ? NSMaxRange([_storage.string rangeOfComposedCharacterSequenceAtIndex:i]) : i; }
/* over what separates words, then over the word; a password is one word, its spaces are nobody's business */
- (NSUInteger)_mwWord:(NSUInteger)i dir:(int)d {
    NSString *s = _storage.string; NSUInteger n = [s length];
    if (_secure) return d < 0 ? 0 : n;
    NSCharacterSet *w = [NSCharacterSet alphanumericCharacterSet];
    if (d < 0) { while (i > 0 && ![w characterIsMember:[s characterAtIndex:i - 1]]) i--; while (i > 0 && [w characterIsMember:[s characterAtIndex:i - 1]]) i--; }
    else { while (i < n && ![w characterIsMember:[s characterAtIndex:i]]) i++; while (i < n && [w characterIsMember:[s characterAtIndex:i]]) i++; }
    return i;
}
- (NSUInteger)_mwLineStart:(NSUInteger)i { return [_storage.string lineRangeForRange:NSMakeRange(i, 0)].location; }
- (NSUInteger)_mwLineEnd:(NSUInteger)i { NSRange l = [_storage.string lineRangeForRange:NSMakeRange(i, 0)]; NSUInteger e = NSMaxRange(l); if (e > l.location && [_storage.string characterAtIndex:e - 1] == '\n') e--; return e; }
- (NSUInteger)_mwVertical:(NSUInteger)i dir:(int)d { NSUInteger r = mw_text_vertical([self _mwLayoutNow], i, d, self.font); return r == NSNotFound ? (d < 0 ? 0 : [_storage length]) : r; }
- (NSUInteger)_mwPage:(int)d {
    CGFloat h = self.superview ? self.superview.bounds.size.height : self.bounds.size.height; NSUInteger i = [self _mwHead];
    CGFloat line = fmax(1, mw_text_caret([self _mwLayoutNow], i, self.font).size.height);
    for (int k = (int)fmax(1, h / line - 1); k > 0; k--) i = [self _mwVertical:i dir:d];
    return i;
}
#define MOVE(name, ...) \
    - (void)name:(id)s { NSUInteger h = [self _mwHead]; [self _mwMove:(__VA_ARGS__) extend:NO]; } \
    - (void)name##AndModifySelection:(id)s { NSUInteger h = [self _mwHead]; [self _mwMove:(__VA_ARGS__) extend:YES]; }
- (void)moveLeft:(id)s { [self _mwMove:_sel.length ? _sel.location : [self _mwBefore:_sel.location] extend:NO]; }
- (void)moveRight:(id)s { [self _mwMove:_sel.length ? NSMaxRange(_sel) : [self _mwAfter:_sel.location] extend:NO]; }
- (void)moveLeftAndModifySelection:(id)s { [self _mwMove:[self _mwBefore:[self _mwHead]] extend:YES]; }
- (void)moveRightAndModifySelection:(id)s { [self _mwMove:[self _mwAfter:[self _mwHead]] extend:YES]; }
MOVE(moveUp, [self _mwVertical:h dir:-1])
MOVE(moveDown, [self _mwVertical:h dir:1])
MOVE(moveWordLeft, [self _mwWord:h dir:-1])
MOVE(moveWordRight, [self _mwWord:h dir:1])
MOVE(moveWordBackward, [self _mwWord:h dir:-1])
MOVE(moveWordForward, [self _mwWord:h dir:1])
MOVE(moveToBeginningOfLine, [self _mwLineStart:h])
MOVE(moveToEndOfLine, [self _mwLineEnd:h])
MOVE(moveToLeftEndOfLine, [self _mwLineStart:h])
MOVE(moveToRightEndOfLine, [self _mwLineEnd:h])
MOVE(moveToBeginningOfDocument, (void)h, 0)
MOVE(moveToEndOfDocument, (void)h, [_storage length])
MOVE(pageUp, (void)h, [self _mwPage:-1])
MOVE(pageDown, (void)h, [self _mwPage:1])
#undef MOVE
- (void)_mwDeleteTo:(NSUInteger)i { if (_sel.length) [self _mwReplace:_sel with:@""]; else if (i != _sel.location) [self _mwReplace:NSMakeRange(MIN(i, _sel.location), MAX(i, _sel.location) - MIN(i, _sel.location)) with:@""]; }
- (void)deleteWordBackward:(id)s { [self _mwDeleteTo:[self _mwWord:_sel.location dir:-1]]; }
- (void)deleteWordForward:(id)s { [self _mwDeleteTo:[self _mwWord:_sel.location dir:1]]; }
- (void)deleteToBeginningOfLine:(id)s { [self _mwDeleteTo:[self _mwLineStart:_sel.location]]; }
- (void)deleteToEndOfLine:(id)s { [self _mwDeleteTo:[self _mwLineEnd:_sel.location]]; }
- (void)selectAll:(id)s { self.selectedRange = NSMakeRange(0, [_storage length]); }
- (void)cancelOperation:(id)s { }
- (void)complete:(id)s { }   /* ponytail: no completion list */
- (NSRange)rangeForUserCompletion { return NSMakeRange(_sel.location, 0); }
- (void)checkTextInDocument:(id)s { } - (void)showFindIndicatorForRange:(NSRange)r { }
- (void)copy:(id)s {
    if (!_sel.length || _secure) return;   /* a password is not copied */
    NSPasteboard *pb = [NSPasteboard generalPasteboard]; [pb clearContents]; [pb setString:[_storage.string substringWithRange:_sel] forType:NSPasteboardTypeString];
}
- (void)cut:(id)s { if (_sel.length && self.isEditable && !_secure) { [self copy:s]; [self _mwReplace:_sel with:@""]; } }
- (void)paste:(id)s { NSString *t = [[NSPasteboard generalPasteboard] stringForType:NSPasteboardTypeString]; if (t) [self insertText:t]; }
- (void)pasteAsPlainText:(id)s { [self paste:s]; }
- (void)scrollRangeToVisible:(NSRange)r {
    if (_fieldEditor || ![self.superview isKindOfClass:[NSClipView class]] || r.location==NSNotFound) return;
    NSUInteger n=_storage.length;if(r.location>n)return;
    MWTKRange q=mw_tk_clip((MWTKRange){r.location,r.length},n);
    NSRect t=[self _mwTextRect];_MWTextLayout *layout=[self _mwLayoutNow];
    MWTKBounds b={0};NSRange selected=NSMakeRange(q.location,q.length);
    if(q.length){
        NSRect ink=mw_text_glyph_range_bounds(layout,selected,0);
        mw_tk_include(&b,ink.origin.x,ink.origin.y,ink.size.width,ink.size.height);
        /* Include selected whitespace/newline geometry too, as used by
         * the actual TextView highlight. Do not move insertion selection. */
        for(NSValue *v in mw_text_rects(layout,selected)){
            NSRect z=v.rectValue;mw_tk_include(&b,z.origin.x,z.origin.y,z.size.width,z.size.height);
        }
    }
    if(!b.valid){
        NSRect caret=mw_text_caret(layout,q.location,self.font);
        mw_tk_include(&b,caret.origin.x,caret.origin.y,caret.size.width,caret.size.height);
    }
    MWTKRect rect=mw_tk_reveal_rect(b,t.origin.x,t.origin.y);
    if(b.valid)[self scrollRectToVisible:NSMakeRect(rect.x,rect.y,rect.w,rect.h)];
}
- (void)setFrameSize:(NSSize)s {[super setFrameSize:s];[self _mwUpdateContainerTracking];}
- (void)setBounds:(NSRect)b {[super setBounds:b];[self _mwUpdateContainerTracking];}
- (void)sizeToFit { [self _mwLayout]; }
@end

/* ---------------------------------------------------------------- NSStackView: lays its arranged views out in a row or column */
#include "stack_axis_layout.h"
@implementation NSStackView { NSMutableArray *_arranged; NSMapTable *_custom; }
+ (instancetype)stackViewWithViews:(NSArray *)v { NSStackView *s = [[[self alloc] initWithFrame:NSZeroRect] autorelease]; for (NSView *x in v) [s addArrangedSubview:x]; return s; }
- (instancetype)initWithFrame:(NSRect)r {
    if ((self = [super initWithFrame:r])) {
        _arranged = [[NSMutableArray alloc] init]; _spacing = 8; _detachesHiddenViews = YES;
        _alignment = NSLayoutAttributeCenterY; _distribution = NSStackViewDistributionFill;
        _custom = [[NSMapTable alloc] initWithKeyOptions:NSPointerFunctionsObjectPointerPersonality valueOptions:NSPointerFunctionsStrongMemory capacity:0];
    }
    return self;
}
- (void)dealloc { [_arranged release]; [_custom release]; [super dealloc]; }
- (BOOL)isFlipped { return YES; }
- (void)setOrientation:(NSUserInterfaceLayoutOrientation)o {
    _orientation = o;
    if (o == NSUserInterfaceLayoutOrientationVertical && _alignment == NSLayoutAttributeCenterY) _alignment = NSLayoutAttributeCenterX;
    if (o == NSUserInterfaceLayoutOrientationHorizontal && _alignment == NSLayoutAttributeCenterX) _alignment = NSLayoutAttributeCenterY;
    self.needsLayout = YES;
}
- (void)setDistribution:(NSStackViewDistribution)d { if (_distribution != d) { _distribution=d; self.needsLayout=YES; } }
- (void)setSpacing:(CGFloat)s { if (_spacing != s) { _spacing=s; [self invalidateIntrinsicContentSize]; self.needsLayout=YES; } }
- (void)setAlignment:(NSLayoutAttribute)a { if (_alignment != a) { _alignment=a; self.needsLayout=YES; } }
- (void)setEdgeInsets:(NSEdgeInsets)e { _edgeInsets=e; self.needsLayout=YES; }
- (void)setDetachesHiddenViews:(BOOL)d { if (_detachesHiddenViews != d) { _detachesHiddenViews=d; self.needsLayout=YES; } }
- (NSArray *)arrangedSubviews { return [[_arranged copy] autorelease]; }
- (NSArray *)views { return [self arrangedSubviews]; }
- (NSArray *)detachedViews { return @[]; }
- (void)insertArrangedSubview:(NSView *)v atIndex:(NSInteger)i {
    [_arranged removeObjectIdenticalTo:v];
    [_arranged insertObject:v atIndex:(NSUInteger)(i < 0 ? 0 : i > (NSInteger)[_arranged count] ? (NSInteger)[_arranged count] : i)];
    if (v.superview != self) [self addSubview:v];
    self.needsLayout = YES;
}
- (void)addArrangedSubview:(NSView *)v { [self insertArrangedSubview:v atIndex:(NSInteger)[_arranged count]]; }
- (void)removeArrangedSubview:(NSView *)v {
    if ([_arranged indexOfObjectIdenticalTo:v]==NSNotFound) return;
    [_custom removeObjectForKey:v];
    [_arranged removeObjectIdenticalTo:v];
    [self invalidateIntrinsicContentSize]; self.needsLayout=YES;
}
- (void)willRemoveSubview:(NSView *)v {
    [self removeArrangedSubview:v];
    [super willRemoveSubview:v];
}
- (void)addView:(NSView *)v inGravity:(NSStackViewGravity)g { [self addArrangedSubview:v]; }
- (void)insertView:(NSView *)v atIndex:(NSUInteger)i inGravity:(NSStackViewGravity)g { [self insertArrangedSubview:v atIndex:(NSInteger)i]; }
- (void)removeView:(NSView *)v { [v removeFromSuperview]; }
- (void)setViews:(NSArray *)v inGravity:(NSStackViewGravity)g { for (NSView *x in [[_arranged copy] autorelease]) [x removeFromSuperview]; for (NSView *x in v) [self addArrangedSubview:x]; }
- (NSArray *)viewsInGravity:(NSStackViewGravity)g { return [self arrangedSubviews]; }
- (void)setCustomSpacing:(CGFloat)s afterView:(NSView *)v {
    if (!v || [_arranged indexOfObjectIdenticalTo:v]==NSNotFound) {
        [NSException raise:NSInvalidArgumentException format:@"Custom spacing requires an arranged stack view"]; return;
    }
    if (s==NSStackViewSpacingUseDefault) [_custom removeObjectForKey:v];
    else [_custom setObject:@(s) forKey:v];
    [self invalidateIntrinsicContentSize]; self.needsLayout=YES;
}
- (CGFloat)customSpacingAfterView:(NSView *)v { NSNumber *n = [_custom objectForKey:v]; return n ? [n doubleValue] : _spacing; }
- (void)setHuggingPriority:(NSLayoutPriority)p forOrientation:(NSLayoutConstraintOrientation)o { }
- (void)setClippingResistancePriority:(NSLayoutPriority)p forOrientation:(NSLayoutConstraintOrientation)o { }
- (void)setVisibilityPriority:(float)p forView:(NSView *)v { }
static NSSize fit(NSView *v) {
    NSSize s = [v fittingSize];
    NSSize f = v.frame.size;
    if (s.width < 0 || (f.width > 0 && v.constraints.count)) s.width = f.width;
    if (s.height < 0 || (f.height > 0 && v.constraints.count)) s.height = f.height;
    return s;
}
- (NSSize)intrinsicContentSize { return [self fittingSize]; } /* AppKit's internal constraints size a stack to its views */
- (NSArray *)_shown { NSMutableArray *a = [NSMutableArray array]; for (NSView *v in _arranged) if (!(v.isHidden && _detachesHiddenViews)) [a addObject:v]; return a; }
- (NSSize)fittingSize {
    BOOL h = _orientation == NSUserInterfaceLayoutOrientationHorizontal;
    CGFloat main = 0, cross = 0, gaps = 0, largest = 0;
    NSArray *shown = [self _shown];
    for (NSUInteger i = 0; i < [shown count]; i++) {
        NSSize s = fit(shown[i]);
        CGFloat m = fmax(0, h ? s.width : s.height);
        main += m; largest = fmax(largest, m);
        if (i + 1 < [shown count]) gaps += [self customSpacingAfterView:shown[i]];
        cross = fmax(cross, h ? s.height : s.width);
    }
    if (_distribution == NSStackViewDistributionFillEqually) main = largest * [shown count];
    main += gaps;
    return h ? NSMakeSize(main + _edgeInsets.left + _edgeInsets.right, cross + _edgeInsets.top + _edgeInsets.bottom)
             : NSMakeSize(cross + _edgeInsets.left + _edgeInsets.right, main + _edgeInsets.top + _edgeInsets.bottom);
}
- (void)layout {
    BOOL h = _orientation == NSUserInterfaceLayoutOrientationHorizontal;
    NSArray *shown = [self _shown];
    NSRect b = self.bounds;
    CGFloat x = _edgeInsets.left, y = _edgeInsets.top;
    CGFloat availMain = h ? b.size.width - _edgeInsets.left - _edgeInsets.right : b.size.height - _edgeInsets.top - _edgeInsets.bottom;
    CGFloat availCross = h ? b.size.height - _edgeInsets.top - _edgeInsets.bottom : b.size.width - _edgeInsets.left - _edgeInsets.right;
    CGFloat natural = 0, gaps = 0;
    for (NSUInteger i = 0; i < [shown count]; i++) {
        NSSize s = fit(shown[i]); natural += fmax(0, h ? s.width : s.height);
        if (i + 1 < [shown count]) gaps += [self customSpacingAfterView:shown[i]];
    }
    CGFloat used = natural + gaps;
    CGFloat extra = [shown count] && _distribution == NSStackViewDistributionEqualSpacing ? (availMain - used) : 0;
    /* Equal/proportional distributions divide the whole usable axis, not
       the difference added to each view's unequal preferred size. Limits
       from a full priority/constraint solver remain outside this layout. */
    CGFloat availableForViews = fmax(0, availMain - gaps);
    for (NSUInteger i = 0; i < [shown count]; i++) {
        NSView *v = shown[i];
        NSSize s = fit(v);
        CGFloat m = h ? s.width : s.height, c = h ? s.height : s.width;
        if (_distribution == NSStackViewDistributionFillEqually || _distribution == NSStackViewDistributionFillProportionally)
            m = mw_stack_axis_size(availableForViews, [shown count], m, natural, _distribution == NSStackViewDistributionFillProportionally);
        if (_distribution == NSStackViewDistributionFill && i + 1 == [shown count] && availMain > used) m += availMain - used; /* the last one stretches */
        BOOL fillCross = (h && (_alignment == NSLayoutAttributeTop || _alignment == NSLayoutAttributeBottom) && NO) || _alignment == NSLayoutAttributeWidth || _alignment == NSLayoutAttributeHeight;
        if (fillCross) c = availCross;
        CGFloat off = (_alignment == NSLayoutAttributeCenterX || _alignment == NSLayoutAttributeCenterY) ? (availCross - c) / 2
                    : (_alignment == NSLayoutAttributeTrailing || _alignment == NSLayoutAttributeRight || _alignment == NSLayoutAttributeBottom) ? availCross - c : 0;
        if (h) [v setFrame:NSMakeRect(x, _edgeInsets.top + off, m, c)];
        else [v setFrame:NSMakeRect(_edgeInsets.left + off, y, c, m)];
        CGFloat gap = i + 1 < [shown count] ? [self customSpacingAfterView:v] : 0;
        if (_distribution == NSStackViewDistributionEqualSpacing && [shown count] > 1) gap += extra / ([shown count] - 1);
        if (h) x += m + gap; else y += m + gap;
    }
}
@end

/* ---------------------------------------------------------------- NSGridView: rows x columns, sized to the cells' contents */
#include "grid_line_layout.h"
@interface NSGridColumn () { @public NSGridView *_grid; } @end
@interface NSGridRow () { @public NSGridView *_grid; } @end
@interface NSGridView () { @public NSMutableArray *_rows, *_cols, *_cells; /* _cells: rows of NSGridCell */ } @end
@implementation NSGridCell { BOOL _gridSuppressed, _hiddenBeforeGrid; }
@synthesize column = _column, row = _row;
+ (NSView *)emptyContentView { static NSView *v; if (!v) v = [[NSView alloc] initWithFrame:NSZeroRect]; return v; }
- (void)dealloc { [_contentView release]; [_customPlacementConstraints release]; [super dealloc]; }
- (void)_mwSetSuppressedByGrid:(BOOL)suppressed {
    if (!_contentView) { _gridSuppressed=NO; return; }
    if (suppressed) {
        if (!_gridSuppressed) { _hiddenBeforeGrid=_contentView.isHidden; _gridSuppressed=YES; }
        if (!_contentView.isHidden) _contentView.hidden=YES;
    } else if (_gridSuppressed) {
        BOOL previous=_hiddenBeforeGrid; _gridSuppressed=NO;
        if (_contentView.isHidden!=previous) _contentView.hidden=previous;
    }
}
- (BOOL)_mwContentExplicitlyHidden { return _gridSuppressed ? _hiddenBeforeGrid : _contentView.isHidden; }
- (void)_mwSetColumn:(NSGridColumn *)c row:(NSGridRow *)r {
    if (!c || !r) [self _mwSetSuppressedByGrid:NO];
    _column = c; _row = r;
}
- (NSGridView *)_mwGrid { return _row ? _row->_grid : nil; }
- (void)setContentView:(NSView *)v {
    if (v==[NSGridCell emptyContentView]) v=nil;
    if (_contentView==v) return;
    NSGridView *grid=[self _mwGrid];
    if (grid && v && (v==grid || [grid isDescendantOf:v])) {
        [NSException raise:NSInvalidArgumentException format:@"Grid cell cannot contain its grid or an ancestor"]; return;
    }
    if (grid && v && [v.superview isKindOfClass:[NSGridView class]] && v.superview!=grid) {
        NSGridCell *foreign=[(NSGridView *)v.superview cellForView:v];
        if (foreign.contentView==v) {
            [NSException raise:NSInvalidArgumentException format:@"Content view belongs to another grid cell"]; return;
        }
    }
    [self retain]; [grid retain]; [v retain];
    [self _mwSetSuppressedByGrid:NO];
    /* A view cannot occupy two cells in the same grid. Preserve one
       attached owner by emptying its prior slot before attaching here. */
    NSGridCell *prior=grid && v ? [grid cellForView:v] : nil;
    if (prior && prior!=self && prior.contentView==v) prior.contentView=nil;
    NSView *old=_contentView; _contentView=[v retain];
    if (grid && old.superview==grid) [old removeFromSuperview];
    [old release];
    if (grid && [self _mwGrid]==grid && _contentView==v && v && v.superview!=grid) {
        [grid addSubview:v];
        /* An ordinary subclass can update a cell while moving a view.
           Don't leave an obsolete attachment behind. */
        if ((_contentView!=v || [self _mwGrid]!=grid) && v.superview==grid && ![grid cellForView:v])
            [v removeFromSuperview];
    }
    if ([self _mwGrid]==grid && _contentView==v && grid)
        [self _mwSetSuppressedByGrid:_row.isHidden || _column.isHidden];
    grid.needsLayout=YES;
    [v release]; [grid release]; [self release];
}
- (void)setXPlacement:(NSGridCellPlacement)p { if (_xPlacement!=p) { _xPlacement=p; [self _mwGrid].needsLayout=YES; } }
- (void)setYPlacement:(NSGridCellPlacement)p { if (_yPlacement!=p) { _yPlacement=p; [self _mwGrid].needsLayout=YES; } }
@end
@implementation NSGridColumn
- (instancetype)init { if ((self=[super init])) _width=NSGridViewSizeForContent; return self; }
- (NSGridView *)gridView { return _grid; }
- (NSInteger)numberOfCells { return _grid ? (NSInteger)[_grid->_rows count] : 0; }
- (NSGridCell *)cellAtIndex:(NSInteger)i { return [_grid cellAtColumnIndex:[_grid indexOfColumn:self] rowIndex:i]; }
- (void)mergeCellsInRange:(NSRange)r { }
- (void)setWidth:(CGFloat)w { _width = w; _grid.needsLayout = YES; }
- (void)setLeadingPadding:(CGFloat)p { if (_leadingPadding!=p) { _leadingPadding=p; _grid.needsLayout=YES; } }
- (void)setTrailingPadding:(CGFloat)p { if (_trailingPadding!=p) { _trailingPadding=p; _grid.needsLayout=YES; } }
- (void)setXPlacement:(NSGridCellPlacement)p { if (_xPlacement!=p) { _xPlacement=p; _grid.needsLayout=YES; } }
- (void)setHidden:(BOOL)h { _hidden = h; _grid.needsLayout = YES; }
@end
@implementation NSGridRow
- (instancetype)init { if ((self=[super init])) _height=NSGridViewSizeForContent; return self; }
- (NSGridView *)gridView { return _grid; }
- (NSInteger)numberOfCells { return _grid ? (NSInteger)[_grid->_cols count] : 0; }
- (NSGridCell *)cellAtIndex:(NSInteger)i { return [_grid cellAtColumnIndex:i rowIndex:[_grid indexOfRow:self]]; }
- (void)mergeCellsInRange:(NSRange)r { }
- (void)setHeight:(CGFloat)h { _height = h; _grid.needsLayout = YES; }
- (void)setTopPadding:(CGFloat)p { if (_topPadding!=p) { _topPadding=p; _grid.needsLayout=YES; } }
- (void)setBottomPadding:(CGFloat)p { if (_bottomPadding!=p) { _bottomPadding=p; _grid.needsLayout=YES; } }
- (void)setYPlacement:(NSGridCellPlacement)p { if (_yPlacement!=p) { _yPlacement=p; _grid.needsLayout=YES; } }
- (void)setHidden:(BOOL)h { _hidden = h; _grid.needsLayout = YES; }
@end
@implementation NSGridView
+ (instancetype)gridViewWithNumberOfColumns:(NSInteger)c rows:(NSInteger)r {
    NSGridView *g = [[[self alloc] initWithFrame:NSZeroRect] autorelease];
    for (NSInteger i = 0; i < c; i++) [g addColumnWithViews:@[]];
    for (NSInteger i = 0; i < r; i++) [g addRowWithViews:@[]];
    return g;
}
+ (instancetype)gridViewWithViews:(NSArray *)rows { NSGridView *g = [[[self alloc] initWithFrame:NSZeroRect] autorelease]; for (NSArray *r in rows) [g addRowWithViews:r]; return g; }
- (instancetype)initWithFrame:(NSRect)r {
    if ((self = [super initWithFrame:r])) {
        _rows = [[NSMutableArray alloc] init]; _cols = [[NSMutableArray alloc] init]; _cells = [[NSMutableArray alloc] init];
        _rowSpacing = 6; _columnSpacing = 6; _xPlacement = NSGridCellPlacementLeading; _yPlacement = NSGridCellPlacementCenter;
    }
    return self;
}
- (void)dealloc {
    for (NSArray *row in _cells) for (NSGridCell *cell in row) [cell _mwSetColumn:nil row:nil];
    for (NSGridRow *row in _rows) row->_grid=nil;
    for (NSGridColumn *col in _cols) col->_grid=nil;
    [_cells release]; [_rows release]; [_cols release]; [super dealloc];
}
- (BOOL)isFlipped { return YES; }
- (void)setRowSpacing:(CGFloat)s { if (_rowSpacing!=s) { _rowSpacing=s; self.needsLayout=YES; } }
- (void)setColumnSpacing:(CGFloat)s { if (_columnSpacing!=s) { _columnSpacing=s; self.needsLayout=YES; } }
- (void)setXPlacement:(NSGridCellPlacement)p { if (_xPlacement!=p) { _xPlacement=p; self.needsLayout=YES; } }
- (void)setYPlacement:(NSGridCellPlacement)p { if (_yPlacement!=p) { _yPlacement=p; self.needsLayout=YES; } }
- (NSInteger)numberOfRows { return (NSInteger)[_rows count]; }
- (NSInteger)numberOfColumns { return (NSInteger)[_cols count]; }
- (NSGridRow *)rowAtIndex:(NSInteger)i { return [_rows objectAtIndex:(NSUInteger)i]; }
- (NSGridColumn *)columnAtIndex:(NSInteger)i { return [_cols objectAtIndex:(NSUInteger)i]; }
- (NSInteger)indexOfRow:(NSGridRow *)r { NSUInteger i = [_rows indexOfObjectIdenticalTo:r]; return i == NSNotFound ? -1 : (NSInteger)i; }
- (NSInteger)indexOfColumn:(NSGridColumn *)c { NSUInteger i = [_cols indexOfObjectIdenticalTo:c]; return i == NSNotFound ? -1 : (NSInteger)i; }
- (NSGridCell *)cellAtColumnIndex:(NSInteger)c rowIndex:(NSInteger)r { return _cells[(NSUInteger)r][(NSUInteger)c]; }
- (NSGridCell *)cellForView:(NSView *)v {
    for (NSView *ancestor=v; ancestor && ancestor != self; ancestor=ancestor.superview)
        for (NSArray *row in _cells) for (NSGridCell *cell in row)
            if (cell.contentView == ancestor) return cell;
    return nil;
}
- (NSGridCell *)_newCell:(NSView *)v col:(NSGridColumn *)c row:(NSGridRow *)r {
    NSGridCell *cell = [[[NSGridCell alloc] init] autorelease];
    [cell _mwSetColumn:c row:r];
    if (v) cell.contentView = v;
    return cell;
}
- (NSGridColumn *)_addColumn { NSGridColumn *c = [[[NSGridColumn alloc] init] autorelease]; c->_grid = self; [_cols addObject:c]; for (NSUInteger i = 0; i < [_rows count]; i++) [_cells[i] addObject:[self _newCell:nil col:c row:_rows[i]]]; return c; }
- (NSGridRow *)insertRowAtIndex:(NSInteger)idx withViews:(NSArray *)views {
    while ([_cols count] < [views count]) [self _addColumn];
    NSGridRow *r = [[[NSGridRow alloc] init] autorelease];
    r->_grid = self;
    NSMutableArray *cells = [NSMutableArray array];
    for (NSUInteger i = 0; i < [_cols count]; i++) [cells addObject:[self _newCell:i < [views count] ? views[i] : nil col:_cols[i] row:r]];
    NSUInteger at = (NSUInteger)(idx < 0 ? 0 : idx > (NSInteger)[_rows count] ? (NSInteger)[_rows count] : idx);
    [_rows insertObject:r atIndex:at];
    [_cells insertObject:cells atIndex:at];
    self.needsLayout = YES;
    return r;
}
- (NSGridRow *)addRowWithViews:(NSArray *)v { return [self insertRowAtIndex:(NSInteger)[_rows count] withViews:v]; }
- (NSGridColumn *)insertColumnAtIndex:(NSInteger)idx withViews:(NSArray *)views {
    /* Mirror row insertion: grow the orthogonal dimension if necessary,
       keep empty placeholders, preserve all existing grid cell identities. */
    while ([_rows count] < [views count]) [self addRowWithViews:@[]];
    NSUInteger at=(NSUInteger)(idx<0 ? 0 : idx>self.numberOfColumns ? self.numberOfColumns : idx);
    NSGridColumn *col=[[[NSGridColumn alloc] init] autorelease]; col->_grid=self;
    [_cols insertObject:col atIndex:at];
    for (NSUInteger r=0;r<_rows.count;r++) {
        NSView *v=r<views.count ? views[r] : nil;
        NSGridCell *cell=[self _newCell:v col:col row:_rows[r]];
        [_cells[r] insertObject:cell atIndex:at];
    }
    self.needsLayout=YES; return col;
}
- (NSGridColumn *)addColumnWithViews:(NSArray *)v { return [self insertColumnAtIndex:self.numberOfColumns withViews:v]; }
- (void)removeRowAtIndex:(NSInteger)i {
    NSGridRow *r=_rows[(NSUInteger)i];
    for (NSGridCell *c in _cells[(NSUInteger)i]) {
        [c.contentView removeFromSuperview]; [c _mwSetColumn:nil row:nil];
    }
    r->_grid=nil;
    [_cells removeObjectAtIndex:(NSUInteger)i]; [_rows removeObjectAtIndex:(NSUInteger)i]; self.needsLayout=YES;
}
- (void)removeColumnAtIndex:(NSInteger)i {
    NSGridColumn *col=_cols[(NSUInteger)i];
    for (NSMutableArray *row in _cells) {
        NSGridCell *cell=row[(NSUInteger)i];
        [cell.contentView removeFromSuperview]; [cell _mwSetColumn:nil row:nil];
        [row removeObjectAtIndex:(NSUInteger)i];
    }
    col->_grid=nil;
    [_cols removeObjectAtIndex:(NSUInteger)i]; self.needsLayout=YES;
}
static void mw_move_grid_member(NSMutableArray *array, NSInteger from, NSInteger to) {
    if (from==to) return;
    id item=[array[(NSUInteger)from] retain];
    [array removeObjectAtIndex:(NSUInteger)from];
    [array insertObject:item atIndex:(NSUInteger)to]; [item release];
}
- (void)moveRowAtIndex:(NSInteger)from toIndex:(NSInteger)to {
    if (from<0 || to<0 || from>=self.numberOfRows || to>=self.numberOfRows) {
        [NSException raise:NSRangeException format:@"Grid row move indexes out of range"]; return;
    }
    if (from==to) return;
    mw_move_grid_member(_rows,from,to); mw_move_grid_member(_cells,from,to);
    self.needsLayout=YES;
}
- (void)moveColumnAtIndex:(NSInteger)from toIndex:(NSInteger)to {
    if (from<0 || to<0 || from>=self.numberOfColumns || to>=self.numberOfColumns) {
        [NSException raise:NSRangeException format:@"Grid column move indexes out of range"]; return;
    }
    if (from==to) return;
    mw_move_grid_member(_cols,from,to);
    for (NSMutableArray *row in _cells) mw_move_grid_member(row,from,to);
    self.needsLayout=YES;
}
- (void)mergeCellsInHorizontalRange:(NSRange)h verticalRange:(NSRange)v { }
- (void)_mwGridLines:(MWGridLine *)columns rows:(MWGridLine *)rows {
    NSUInteger nc=_cols.count,nr=_rows.count;
    for (NSUInteger c=0;c<nc;c++) {
        NSGridColumn *col=_cols[c];
        columns[c]=(MWGridLine){0,col.leadingPadding,col.trailingPadding,col.isHidden};
    }
    for (NSUInteger r=0;r<nr;r++) {
        NSGridRow *row=_rows[r];
        rows[r]=(MWGridLine){0,row.topPadding,row.bottomPadding,row.isHidden};
        if (row.isHidden) continue;
        for (NSUInteger c=0;c<nc;c++) {
            if (columns[c].hidden) continue;
            NSGridCell *cell=_cells[r][c];
            NSView *v=cell.contentView;
            if (!v || [cell _mwContentExplicitlyHidden]) continue;
            NSSize preferred=fit(v);
            columns[c].size=fmax(columns[c].size,preferred.width);
            rows[r].size=fmax(rows[r].size,preferred.height);
        }
    }
    for (NSUInteger c=0;c<nc;c++) {
        NSGridColumn *col=_cols[c];
        if (!columns[c].hidden && isfinite(col.width) && col.width>=0 && col.width!=NSGridViewSizeForContent)
            columns[c].size=col.width;
    }
    for (NSUInteger r=0;r<nr;r++) {
        NSGridRow *row=_rows[r];
        if (!rows[r].hidden && isfinite(row.height) && row.height>=0 && row.height!=NSGridViewSizeForContent)
            rows[r].size=row.height;
    }
}
- (NSSize)intrinsicContentSize { return [self fittingSize]; }
- (NSSize)fittingSize {
    NSUInteger nc=_cols.count,nr=_rows.count;
    MWGridLine columns[nc?nc:1],rows[nr?nr:1];
    [self _mwGridLines:columns rows:rows];
    return NSMakeSize(mw_grid_line_layout(columns,nc,_columnSpacing,NULL),mw_grid_line_layout(rows,nr,_rowSpacing,NULL));
}
static NSGridCellPlacement place(NSGridCellPlacement cell, NSGridCellPlacement line, NSGridCellPlacement grid) {
    return cell != NSGridCellPlacementInherited ? cell : line != NSGridCellPlacementInherited ? line : grid;
}
- (void)layout {
    NSUInteger nc=_cols.count,nr=_rows.count;
    MWGridLine columns[nc?nc:1],rows[nr?nr:1];
    MWGridLinePlacement xp[nc?nc:1],yp[nr?nr:1];
    [self _mwGridLines:columns rows:rows];
    mw_grid_line_layout(columns,nc,_columnSpacing,xp);
    mw_grid_line_layout(rows,nr,_rowSpacing,yp);
    for (NSUInteger r=0;r<nr;r++) for (NSUInteger c=0;c<nc;c++) {
        NSGridCell *cell=_cells[r][c];
        BOOL suppressed=columns[c].hidden||rows[r].hidden;
        [cell _mwSetSuppressedByGrid:suppressed];
        NSView *v=cell.contentView;
        if (suppressed || !v || [cell _mwContentExplicitlyHidden]) continue;
        NSSize preferred=fit(v);
        NSGridCellPlacement hx=place(cell.xPlacement,[_cols[c] xPlacement],_xPlacement),
                            vy=place(cell.yPlacement,[_rows[r] yPlacement],_yPlacement);
        CGFloat cw=xp[c].size,rh=yp[r].size;
        CGFloat w=hx==NSGridCellPlacementFill ? cw : fmax(0,fmin(preferred.width,cw));
        CGFloat h=vy==NSGridCellPlacementFill ? rh : fmax(0,fmin(preferred.height,rh));
        CGFloat ox=hx==NSGridCellPlacementTrailing ? cw-w : hx==NSGridCellPlacementCenter ? (cw-w)/2 : 0;
        CGFloat oy=vy==NSGridCellPlacementBottom ? rh-h : vy==NSGridCellPlacementCenter ? (rh-h)/2 : 0;
        [v setFrame:NSMakeRect(xp[c].start+ox,yp[r].start+oy,w,h)];
    }
}
@end
#include "split_layout_model.h"
@implementation NSSplitView { BOOL _mwAdjusting; }
- (instancetype)initWithFrame:(NSRect)r {
    if ((self=[super initWithFrame:r])) {
        _dividerStyle=NSSplitViewDividerStyleThick;
        _dividerThickness=9;
    }
    return self;
}
- (BOOL)isFlipped { return YES; }
- (void)setVertical:(BOOL)v {
    if(v==_vertical)return;
    _vertical=v; [self adjustSubviews]; self.needsDisplay=YES;
}
- (void)setDividerStyle:(NSSplitViewDividerStyle)style {
    if(style<NSSplitViewDividerStyleThick||style>NSSplitViewDividerStylePaneSplitter)return;
    if(_dividerStyle==style)return;
    _dividerStyle=style;
    self.dividerThickness=style==NSSplitViewDividerStyleThin?1:9;
    self.needsDisplay=YES;
}
- (void)setDividerThickness:(CGFloat)thickness {
    thickness=mw_split_nonnegative(thickness);
    if(thickness==_dividerThickness)return;
    _dividerThickness=thickness; [self adjustSubviews]; self.needsDisplay=YES;
}
- (NSColor *)dividerColor {
    return _dividerStyle==NSSplitViewDividerStyleThick?[NSColor clearColor]:[NSColor separatorColor];
}
- (CGFloat)_mwSplitExtent { return _vertical?self.bounds.size.width:self.bounds.size.height; }
- (CGFloat)_mwSplitOrigin { return _vertical?self.bounds.origin.x:self.bounds.origin.y; }
- (CGFloat)_mwSplitGap {
    return mw_split_gap([self _mwSplitExtent],self.dividerThickness,self.subviews.count);
}
- (MWSplitPane)_mwPaneForView:(NSView *)v {
    NSRect f=v.frame; CGFloat origin=[self _mwSplitOrigin];
    if(_vertical)return (MWSplitPane){f.origin.x-origin,f.size.width};
    if(self.isFlipped)return (MWSplitPane){f.origin.y-origin,f.size.height};
    return (MWSplitPane){NSMaxY(self.bounds)-NSMaxY(f),f.size.height};
}
- (NSRect)_mwFrameForPane:(MWSplitPane)p {
    NSRect b=self.bounds;
    if(_vertical)return NSMakeRect(b.origin.x+p.start,b.origin.y,p.length,mw_split_nonnegative(b.size.height));
    return NSMakeRect(b.origin.x,self.isFlipped?b.origin.y+p.start:NSMaxY(b)-p.start-p.length,mw_split_nonnegative(b.size.width),p.length);
}
- (void)adjustSubviews {
    if(_mwAdjusting)return;
    NSArray *views=[self.subviews copy];NSUInteger count=views.count;
    if(!count){[views release];return;}
    if(count>SIZE_MAX/sizeof(MWSplitPane)||count>SIZE_MAX/sizeof(double)){[views release];return;}
    MWSplitPane *panes=calloc(count,sizeof(*panes));double *weights=calloc(count,sizeof(*weights));
    if(!panes||!weights){free(panes);free(weights);[views release];return;}
    [self retain]; _mwAdjusting=YES;
    @try {
        for(NSUInteger i=0;i<count;i++)weights[i]=[self _mwPaneForView:views[i]].length;
        mw_split_layout([self _mwSplitExtent],self.dividerThickness,weights,count,panes);
        for(NSUInteger i=0;i<count;i++){
            NSView *v=views[i];
            if(v.superview==self){NSRect f=[self _mwFrameForPane:panes[i]];if(!NSEqualRects(v.frame,f))v.frame=f;}
        }
        self.needsDisplay=YES;
    } @finally { _mwAdjusting=NO;free(panes);free(weights);[views release];[self release]; }
}
- (void)resizeSubviewsWithOldSize:(NSSize)old { [self adjustSubviews]; }
- (BOOL)_mwDividerIndexValid:(NSInteger)i views:(NSArray *)views {
    return i>=0&&views.count>1&&(NSUInteger)i<views.count-1;
}
- (CGFloat)minPossiblePositionOfDividerAtIndex:(NSInteger)i {
    NSArray *views=self.subviews;
    if(![self _mwDividerIndexValid:i views:views]) { [NSException raise:NSRangeException format:@"Invalid split divider %ld",(long)i];return 0; }
    MWSplitPane left=[self _mwPaneForView:views[(NSUInteger)i]];
    if(!_vertical&&!self.isFlipped){ MWSplitPane right=[self _mwPaneForView:views[(NSUInteger)i+1]];return NSMaxY(self.bounds)-right.start-right.length; }
    return [self _mwSplitOrigin]+left.start;
}
- (CGFloat)maxPossiblePositionOfDividerAtIndex:(NSInteger)i {
    NSArray *views=self.subviews;
    if(![self _mwDividerIndexValid:i views:views]) { [NSException raise:NSRangeException format:@"Invalid split divider %ld",(long)i];return 0; }
    MWSplitPane right=[self _mwPaneForView:views[(NSUInteger)i+1]];
    if(!_vertical&&!self.isFlipped){ MWSplitPane left=[self _mwPaneForView:views[(NSUInteger)i]];return NSMaxY(self.bounds)-left.start-[self _mwSplitGap]; }
    return [self _mwSplitOrigin]+right.start+right.length-[self _mwSplitGap];
}
- (void)setPosition:(CGFloat)position ofDividerAtIndex:(NSInteger)i {
    NSArray *views=self.subviews;
    if(![self _mwDividerIndexValid:i views:views]) { [NSException raise:NSRangeException format:@"Invalid split divider %ld",(long)i];return; }
    if(_mwAdjusting||!isfinite(position))return;
    NSView *a=[views[(NSUInteger)i] retain],*b=[views[(NSUInteger)i+1] retain];
    CGFloat gap=[self _mwSplitGap],origin=[self _mwSplitOrigin];
    MWSplitPane left=[self _mwPaneForView:a],right=[self _mwPaneForView:b],x,y;
    CGFloat offset=!_vertical&&!self.isFlipped?NSMaxY(self.bounds)-position-gap:position-origin;
    mw_split_divide(left,right,gap,offset,&x,&y);
    [self retain];_mwAdjusting=YES;
    @try {
        if(a.superview==self)a.frame=[self _mwFrameForPane:x];
        if(b.superview==self)b.frame=[self _mwFrameForPane:y];
        self.needsDisplay=YES;
    } @finally { _mwAdjusting=NO;[a release];[b release];[self release]; }
}
- (BOOL)isSubviewCollapsed:(NSView *)subview {
    return subview&&subview.superview==self&&[self _mwPaneForView:subview].length<=0;
}
- (void)drawDividerInRect:(NSRect)rect {
    [self.dividerColor set]; NSRectFill(rect);
}
- (void)drawRect:(NSRect)dirty {
    NSArray *views=self.subviews;CGFloat gap=[self _mwSplitGap];
    if(gap<=0||views.count<2)return;
    for(NSUInteger i=0;i+1<views.count;i++){
        MWSplitPane p=[self _mwPaneForView:views[i]];
        NSRect r=[self _mwFrameForPane:(MWSplitPane){p.start+p.length,gap}];
        if(!NSIsEmptyRect(NSIntersectionRect(r,dirty)))[self drawDividerInRect:r];
    }
}
@end
#include "split_controller_model.h"
const CGFloat NSSplitViewItemUnspecifiedDimension=-1;
@interface NSSplitViewItem (MWSplitItemOwner)
- (NSSplitViewController *)_mwSplitOwner;
- (void)_mwSetSplitOwner:(NSSplitViewController *)owner;
- (void)_mwConcealLoadedView;
- (void)_mwRestoreConcealedView;
@end
@interface NSSplitViewController (MWSplitItemChange)
- (void)_mwSplitItemChanged:(NSSplitViewItem *)item;
@end
@implementation NSSplitViewItem {
    NSSplitViewController *_mwSplitOwner;
    NSView *_mwConcealedView;
    BOOL _mwWasHidden;
}
- (instancetype)init {
    if((self=[super init])) {
        _holdingPriority=NSLayoutPriorityDefaultLow;
        _minimumThickness=_maximumThickness=_preferredThicknessFraction=NSSplitViewItemUnspecifiedDimension;
    }
    return self;
}
+ (instancetype)splitViewItemWithViewController:(NSViewController *)vc {
    NSSplitViewItem *item=[[[self alloc]init]autorelease];item.viewController=vc;return item;
}
+ (instancetype)sidebarWithViewController:(NSViewController *)vc {
    NSSplitViewItem *item=[self splitViewItemWithViewController:vc];item->_behavior=NSSplitViewItemBehaviorSidebar;
    item.canCollapse=YES;return item;
}
+ (instancetype)contentListWithViewController:(NSViewController *)vc {
    NSSplitViewItem *item=[self splitViewItemWithViewController:vc];item->_behavior=NSSplitViewItemBehaviorContentList;return item;
}
- (void)dealloc {[_mwConcealedView release];[_viewController release];[super dealloc];}
- (void)setViewController:(NSViewController *)vc {
    if(vc==_viewController)return;
    if(_mwSplitOwner|| (vc&&![vc isKindOfClass:[NSViewController class]])) {
        [NSException raise:NSInvalidArgumentException format:@"Cannot change the view controller of an attached split item"];return;
    }
    [vc retain];[_viewController release];_viewController=vc;
}
- (NSSplitViewController *)_mwSplitOwner {return _mwSplitOwner;}
- (void)_mwSetSplitOwner:(NSSplitViewController *)owner {_mwSplitOwner=owner;}
- (void)_mwConcealLoadedView {
    NSView *view=_viewController.isViewLoaded?_viewController.view:nil;
    if(!view)return;
    if(view!=_mwConcealedView) {
        [self _mwRestoreConcealedView];_mwConcealedView=[view retain];_mwWasHidden=view.isHidden;
    }
    view.hidden=YES;
}
- (void)_mwRestoreConcealedView {
    if(_mwConcealedView){
        NSView *view=_mwConcealedView;_mwConcealedView=nil;view.hidden=_mwWasHidden;[view release];
    }
}
- (void)setCollapsed:(BOOL)flag {
    if(_collapsed==flag)return;
    _collapsed=flag;[_mwSplitOwner _mwSplitItemChanged:self];
}
@end
@implementation NSSplitViewController {
    NSMutableArray *_mwSplitItems;
    BOOL _mwChangingSplitItems,_mwSyncingSplitViews,_mwSyncSplitAgain;
}
- (void)dealloc {
    for(NSSplitViewItem *item in _mwSplitItems){[item _mwSetSplitOwner:nil];[item _mwRestoreConcealedView];}
    [_mwSplitItems release];[super dealloc];
}
- (NSArray *)splitViewItems {return _mwSplitItems?[[_mwSplitItems copy]autorelease]:@[];}
- (NSSplitViewItem *)splitViewItemForViewController:(NSViewController *)vc {
    for(NSSplitViewItem *item in _mwSplitItems)if(item.viewController==vc)return item;
    return nil;
}
- (void)_mwSyncSplitViews {
    if(!self.isViewLoaded)return;
    if(_mwSyncingSplitViews){_mwSyncSplitAgain=YES;return;}
    [self retain];_mwSyncingSplitViews=YES;
    @try {
        do {
            _mwSyncSplitAgain=NO;
            NSArray *items=self.splitViewItems;NSSplitView *split=(NSSplitView *)[super view];
            NSMutableArray *visible=[NSMutableArray array];
            for(NSSplitViewItem *item in items){
                NSViewController *vc=item.viewController;
                switch(mw_split_item_visibility(item.isCollapsed,vc.isViewLoaded)){
                    case MWPaneSkipUnloaded:break;
                    case MWPaneHideLoaded:[item _mwConcealLoadedView];break;
                    case MWPaneShow: {
                        NSView *v=vc.view;if(!v)break;
                        if(v==split||[split isDescendantOf:v]||[visible indexOfObjectIdenticalTo:v]!=NSNotFound) {
                            [NSException raise:NSInvalidArgumentException format:@"Split item views must be distinct and acyclic"];break;
                        }
                        [item _mwRestoreConcealedView];[visible addObject:v];break;
                    }
                }
            }
            split.subviews=visible;[split adjustSubviews];split.needsLayout=YES;
        }while(_mwSyncSplitAgain);
    } @finally {_mwSyncingSplitViews=NO;[self release];}
}
- (void)_mwSplitItemChanged:(NSSplitViewItem *)item {
    if([item _mwSplitOwner]==self)[self _mwSyncSplitViews];
}
- (void)loadView {
    NSSplitView *split=[[NSSplitView alloc]initWithFrame:NSMakeRect(0,0,480,270)];
    self.view=split;[split release];
}
- (NSSplitView *)splitView {return (NSSplitView *)self.view;}
- (void)setSplitView:(NSSplitView *)split {self.view=split;}
- (void)setView:(NSView *)view {
    if(view&&![view isKindOfClass:[NSSplitView class]]) {
        [NSException raise:NSInvalidArgumentException format:@"Split controller requires a split view"];return;
    }
    if(self.isViewLoaded&&[super view]==view)return;
    if(self.isViewLoaded)[super view].subviews=@[];
    [super setView:view];[self _mwSyncSplitViews];
}
- (void)_mwCheckSplitItem:(NSSplitViewItem *)item {
    if(![item isKindOfClass:[NSSplitViewItem class]]||!item.viewController||
        ([item _mwSplitOwner]&&[item _mwSplitOwner]!=self)) {
        [NSException raise:NSInvalidArgumentException format:@"Split item needs an unattached view controller"];return;
    }
    [self _mwCheckChildController:item.viewController];
}
- (void)setSplitViewItems:(NSArray *)items {
    if(_mwChangingSplitItems)return;
    NSArray *desired=[[items?:@[] copy]autorelease];NSMutableArray *children=[NSMutableArray array];
    for(NSSplitViewItem *item in desired){
        [self _mwCheckSplitItem:item];
        if([children indexOfObjectIdenticalTo:item.viewController]!=NSNotFound) {
            [NSException raise:NSInvalidArgumentException format:@"Duplicate split view item/controller"];return;
        }
        [children addObject:item.viewController];
    }
    [self retain];_mwChangingSplitItems=YES;
    @try {
        @try {
            [super setChildViewControllers:children];
            for(NSSplitViewItem *item in _mwSplitItems) {
                [item _mwSetSplitOwner:nil];
                if([desired indexOfObjectIdenticalTo:item]==NSNotFound)[item _mwRestoreConcealedView];
            }
            [_mwSplitItems release];_mwSplitItems=[desired mutableCopy];
            for(NSSplitViewItem *item in _mwSplitItems)[item _mwSetSplitOwner:self];
        } @finally {_mwChangingSplitItems=NO;}
        [self _mwSyncSplitViews];
    } @finally {[self release];}
}
- (void)addSplitViewItem:(NSSplitViewItem *)item {[self insertSplitViewItem:item atIndex:(NSInteger)_mwSplitItems.count];}
- (void)insertSplitViewItem:(NSSplitViewItem *)item atIndex:(NSInteger)index {
    [self _mwCheckSplitItem:item];
    if(index<0||(NSUInteger)index>_mwSplitItems.count) {
        [NSException raise:NSRangeException format:@"Split item index out of range"];return;
    }
    if([self splitViewItemForViewController:item.viewController]) {
        [NSException raise:NSInvalidArgumentException format:@"Duplicate split item"];return;
    }
    NSMutableArray *items=[NSMutableArray arrayWithArray:self.splitViewItems];
    [items insertObject:item atIndex:(NSUInteger)index];self.splitViewItems=items;
}
- (void)removeSplitViewItem:(NSSplitViewItem *)item {
    NSUInteger index=[self.splitViewItems indexOfObjectIdenticalTo:item];
    if(index==NSNotFound){[NSException raise:NSInvalidArgumentException format:@"Unknown split item"];return;}
    NSMutableArray *items=[NSMutableArray arrayWithArray:self.splitViewItems];
    [items removeObjectAtIndex:index];self.splitViewItems=items;
}
- (void)setChildViewControllers:(NSArray *)children {
    if(_mwChangingSplitItems){[super setChildViewControllers:children];return;}
    NSMutableArray *items=[NSMutableArray array];
    for(NSViewController *vc in children){
        [self _mwCheckChildController:vc];
        NSSplitViewItem *item=[self splitViewItemForViewController:vc]?:[NSSplitViewItem splitViewItemWithViewController:vc];
        [items addObject:item];
    }
    self.splitViewItems=items;
}
- (void)insertChildViewController:(NSViewController *)vc atIndex:(NSInteger)index {
    if(_mwChangingSplitItems){[super insertChildViewController:vc atIndex:index];return;}
    [self _mwCheckChildController:vc];
    if(index<0||(NSUInteger)index>_mwSplitItems.count) {
        [NSException raise:NSRangeException format:@"Split child index out of range"];return;
    }
    NSSplitViewItem *item=[self splitViewItemForViewController:vc];
    if(!item){[self insertSplitViewItem:[NSSplitViewItem splitViewItemWithViewController:vc] atIndex:index];return;}
    NSMutableArray *items=[NSMutableArray arrayWithArray:self.splitViewItems];[items removeObjectIdenticalTo:item];
    [items insertObject:item atIndex:mw_split_item_insert_slot((NSUInteger)index,items.count)];self.splitViewItems=items;
}
- (void)removeChildViewControllerAtIndex:(NSInteger)index {
    if(_mwChangingSplitItems){[super removeChildViewControllerAtIndex:index];return;}
    if(index<0||(NSUInteger)index>=_mwSplitItems.count)return;
    [self removeSplitViewItem:_mwSplitItems[(NSUInteger)index]];
}
@end
@interface NSTabViewItem (MWTabOwnership)
- (void)_mwSetTabView:(NSTabView *)tab;
@end
@interface NSTabView (MWTabPage)
- (void)_mwTabPageChanged:(NSTabViewItem *)item;
@end
@implementation NSTabViewItem
@synthesize tabView = _tabView, view = _view;
- (instancetype)initWithIdentifier:(id)i { if ((self = [super init])) self.identifier = i; return self; }
+ (instancetype)tabViewItemWithViewController:(NSViewController *)vc { NSTabViewItem *t = [[[self alloc] initWithIdentifier:nil] autorelease]; t.viewController = vc; t.view = vc.view; t.label = vc.title; return t; }
- (void)_mwSetTabView:(NSTabView *)tab { _tabView = tab; }
- (void)setView:(NSView *)v {
    if (v == _view) return;
    [v retain]; [_view release]; _view = v;
    [_tabView _mwTabPageChanged:self];
}
- (void)dealloc { [_label release]; [_view release]; [_identifier release]; [_viewController release]; [super dealloc]; }
@end
@implementation NSTabView {
    NSMutableArray *_items;
    NSTabViewItem *_selected;
    NSView *_shownPage;
    BOOL _selecting, _reconcilingPage;
}
- (void)dealloc {
    for (NSTabViewItem *i in _items) [i _mwSetTabView:nil];
    [_shownPage release]; [_selected release]; [_items release]; [super dealloc];
}
- (void)_mwUpdateTabPage {
    // A selected item's view can change inside its own superview callback.
    // Finish the current hierarchy operation before applying the newest page.
    // Recursively adding/removing the unfinished page can leave it attached
    // twice, or attach an obsolete page after the newer one has been shown.
    if (_reconcilingPage) return;
    [self retain]; _reconcilingPage = YES;
    @try {
        for (;;) {
            NSView *wanted = [_selected.view retain];
            @try {
                if (_shownPage != wanted) {
                    NSView *old = _shownPage;
                    _shownPage = [wanted retain];
                    @try {
                        if (old.superview == self) [old removeFromSuperview];
                    } @finally { [old release]; }
                }
                if (_selected.view != wanted) continue;
                if (wanted) {
                    wanted.frame = self.bounds;
                    if (_selected.view != wanted) continue;
                    wanted.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
                    if (_selected.view != wanted) continue;
                    if (wanted.superview != self) [self addSubview:wanted];
                }
                // A will/didMove callback may have changed the desired page
                // while addSubview was still attaching this one.
                if (_selected.view != wanted) continue;
                break;
            } @finally { [wanted release]; }
        }
        self.needsDisplay = YES;
    } @finally {
        _reconcilingPage = NO; [self release];
    }
}
- (void)_mwTabPageChanged:(NSTabViewItem *)item {
    if (item == _selected) [self _mwUpdateTabPage];
}
- (void)_mwApplyTabSelection:(NSTabViewItem *)item {
    NSTabViewItem *old = _selected; _selected = [item retain]; [old release];
    [self _mwUpdateTabPage];
}
- (void)_mwTabCountChanged {
    id<NSTabViewDelegate> d = [_delegate retain];
    @try {
        if ([d respondsToSelector:@selector(tabViewDidChangeNumberOfTabViewItems:)])
            [d tabViewDidChangeNumberOfTabViewItems:self];
        [self invalidateIntrinsicContentSize]; self.needsDisplay = YES;
    } @finally { [d release]; }
}
- (void)addTabViewItem:(NSTabViewItem *)i {
    [self insertTabViewItem:i atIndex:(NSInteger)_items.count];
}
- (void)insertTabViewItem:(NSTabViewItem *)i atIndex:(NSInteger)index {
    // A tab item belongs to just one container. Do not silently transfer
    // an already-attached item or give it two different ordinals.
    if (![i isKindOfClass:[NSTabViewItem class]] || i.tabView)
        [NSException raise:NSInvalidArgumentException format:@"Expected an unattached tab item"];
    if (index < 0 || (NSUInteger)index > _items.count)
        [NSException raise:NSRangeException format:@"Tab insertion index %ld out of range", (long)index];
    // Selection and count delegates may detach the receiver, releasing its
    // last outside owner. Keep it alive until the entire mutation returns.
    [self retain];
    @try {
        if (!_items) _items = [[NSMutableArray alloc] init];
        [_items insertObject:i atIndex:(NSUInteger)index];
        [i _mwSetTabView:self];
        // Track selection by identity, not by the changing list index.
        if (_items.count == 1) [self selectTabViewItem:i];
        [self _mwTabCountChanged];
    } @finally { [self release]; }
}
- (void)removeTabViewItem:(NSTabViewItem *)i {
    NSInteger index = [self indexOfTabViewItem:i];
    if (index == NSNotFound) return;
    // The same lifetime guarantee covers selected-page detachment, fallback
    // selection and the subsequent count-change callback.
    [self retain];
    @try {
        BOOL selected = _selected == i;
        [i _mwSetTabView:nil];
        [_items removeObjectAtIndex:(NSUInteger)index];
        if (selected) [self _mwApplyTabSelection:nil];
        // With the old choice gone, try the nearest surviving neighbor. If
        // the delegate refuses that choice, remain unselected, never stale.
        if (selected && !_selected && _items.count)
            [self selectTabViewItem:[_items objectAtIndex:(NSUInteger)MIN(index,(NSInteger)_items.count-1)]];
        [self _mwTabCountChanged];
    } @finally { [self release]; }
}
- (void)selectTabViewItem:(NSTabViewItem *)item {
    if (_selecting || (item && item.tabView != self)) return;
    if (_selected == item) { [self _mwUpdateTabPage]; return; }
    // Delegates can mutate the item list during ordinary synchronous selection
    // callbacks. Keep the requested item alive and re-check its membership.
    [self retain]; [item retain]; id<NSTabViewDelegate> d = [_delegate retain];
    _selecting = YES;
    @try {
        if ([d respondsToSelector:@selector(tabView:shouldSelectTabViewItem:)] &&
            ![d tabView:self shouldSelectTabViewItem:item]) return;
        if (item && item.tabView != self) return;
        if ([d respondsToSelector:@selector(tabView:willSelectTabViewItem:)])
            [d tabView:self willSelectTabViewItem:item];
        if (item && item.tabView != self) return;
        [self _mwApplyTabSelection:item];
        if (_selected == item && [d respondsToSelector:@selector(tabView:didSelectTabViewItem:)])
            [d tabView:self didSelectTabViewItem:item];
    } @finally {
        _selecting = NO; [d release]; [item release]; [self release];
    }
}
- (void)selectTabViewItemAtIndex:(NSInteger)i {
    NSTabViewItem *item = [self tabViewItemAtIndex:i];
    if (item) [self selectTabViewItem:item];
}
- (void)selectTabViewItemWithIdentifier:(id)identifier {
    NSInteger index = [self indexOfTabViewItemWithIdentifier:identifier];
    if (index != NSNotFound) [self selectTabViewItemAtIndex:index];
}
- (NSArray *)tabViewItems { return _items ? [[_items copy] autorelease] : @[]; }
- (NSInteger)numberOfTabViewItems { return (NSInteger)[_items count]; }
- (NSTabViewItem *)tabViewItemAtIndex:(NSInteger)i {
    return i >= 0 && (NSUInteger)i < _items.count ? [_items objectAtIndex:(NSUInteger)i] : nil;
}
- (NSInteger)indexOfTabViewItem:(NSTabViewItem *)item {
    if (!item || !_items) return NSNotFound;
    return (NSInteger)[_items indexOfObjectIdenticalTo:item];
}
- (NSInteger)indexOfTabViewItemWithIdentifier:(id)identifier {
    if (!identifier) return NSNotFound;
    NSInteger n = 0;
    for (NSTabViewItem *item in _items) {
        id value = item.identifier;
        if (value == identifier || [value isEqual:identifier]) return n;
        ++n;
    }
    return NSNotFound;
}
- (NSTabViewItem *)selectedTabViewItem { return _selected; }
@end

// Launch metadata keys are present even when the host supplies no launch context.
NSString *const NSApplicationLaunchUserNotificationKey = @"NSApplicationLaunchUserNotificationKey";
NSString *const NSUserActivityTypeBrowsingWeb = @"NSUserActivityTypeBrowsingWeb";
NSString *const NSUserNotificationDefaultSoundName = @"NSUserNotificationDefaultSoundName";
NSString *const NSPasteboardTypeHTML = @"public.html";
NSString *const NSPasteboardTypeRTF = @"public.rtf";
NSString *const NSPasteboardTypeTIFF = @"public.tiff";

/* Public, detached collection model. The flow layout supports uniform item
 * geometry and lazy visible item creation; supplementary views, animation,
 * delegate layout overrides and native input remain separate future work. */
#include "collection_selection_model.h"
#include "collection_flow_model.h"
@implementation NSIndexPath (NSCollectionViewAdditions)
+ (instancetype)indexPathForItem:(NSInteger)item inSection:(NSInteger)section {
    if(item<0||section<0){[NSException raise:NSInvalidArgumentException format:@"Collection index path requires nonnegative indexes"];return nil;}
    NSUInteger indexes[]={(NSUInteger)section,(NSUInteger)item};
    return [self indexPathWithIndexes:indexes length:2];
}
- (NSInteger)item {return self.length>=2?(NSInteger)[self indexAtPosition:1]:(NSInteger)NSNotFound;}
- (NSInteger)section {return self.length>=1?(NSInteger)[self indexAtPosition:0]:(NSInteger)NSNotFound;}
@end
@interface NSCollectionViewItem (MWCollectionOwnership)
- (void)_mwSetCollectionView:(NSCollectionView *)view;
@end
@implementation NSCollectionViewItem
- (void)loadView {
    NSView *v=[[NSView alloc]initWithFrame:NSZeroRect];self.view=v;[v release];
}
- (void)dealloc {[_textField release];[_imageView release];[_identifier release];[super dealloc];}
- (void)_mwSetCollectionView:(NSCollectionView *)view {_collectionView=view;}
- (void)setSelected:(BOOL)v {
    if(_selected==v)return;_selected=v;if(self.isViewLoaded)self.view.needsDisplay=YES;
}
- (void)setHighlightState:(NSCollectionViewItemHighlightState)v {
    if(_highlightState==v)return;_highlightState=v;if(self.isViewLoaded)self.view.needsDisplay=YES;
}
- (void)prepareForReuse {self.selected=NO;self.highlightState=NSCollectionViewItemHighlightNone;}
@end
@implementation NSCollectionViewLayoutAttributes
@synthesize frame=_frame;
- (instancetype)init {if((self=[super init]))_alpha=1;return self;}
+ (instancetype)layoutAttributesForItemWithIndexPath:(NSIndexPath *)path {
    NSCollectionViewLayoutAttributes *a=[[[self alloc]init]autorelease];a.indexPath=path;return a;
}
- (void)dealloc {[_indexPath release];[super dealloc];}
- (NSSize)size {return _frame.size;}
- (void)setSize:(NSSize)s {NSPoint c=self.center;_frame.size=s;self.center=c;}
- (NSPoint)center {return NSMakePoint(NSMidX(_frame),NSMidY(_frame));}
- (void)setCenter:(NSPoint)p {_frame.origin=NSMakePoint(p.x-_frame.size.width/2,p.y-_frame.size.height/2);}
- (id)copyWithZone:(NSZone *)zone {
    NSCollectionViewLayoutAttributes *a=[[[self class]allocWithZone:zone]init];a.indexPath=_indexPath;
    a.frame=_frame;a.alpha=_alpha;a.zIndex=_zIndex;a.hidden=_hidden;return a;
}
@end
@interface NSCollectionViewLayout (MWCollectionLayoutOwnership)
- (void)_mwSetCollectionView:(NSCollectionView *)view;
@end
@implementation NSCollectionViewLayout
- (void)_mwSetCollectionView:(NSCollectionView *)view {_collectionView=view;}
- (void)prepareLayout {}
- (void)invalidateLayout {self.collectionView.needsLayout=YES;}
- (BOOL)shouldInvalidateLayoutForBoundsChange:(NSRect)bounds {
    return !NSEqualSizes(self.collectionView.bounds.size,bounds.size);
}
- (NSSize)collectionViewContentSize {return NSZeroSize;}
- (NSCollectionViewLayoutAttributes *)layoutAttributesForItemAtIndexPath:(NSIndexPath *)path {return nil;}
- (NSArray *)layoutAttributesForElementsInRect:(NSRect)rect {return @[];}
@end
static NSIndexPath *mw_collection_first_path(NSSet *paths){
    NSIndexPath *first=nil;
    for(NSIndexPath *p in paths)if(!first||mw_collection_precedes(p.section,p.item,first.section,first.item))first=p;
    return first;
}
@implementation NSCollectionView {
    NSArray *_mwSectionCounts;
    NSMutableDictionary *_mwItemClasses,*_mwActiveItems;
    NSSet *_mwSelection;
    BOOL _mwLayingOut,_mwReloading;
}
- (instancetype)initWithFrame:(NSRect)r {
    if((self=[super initWithFrame:r])){
        _allowsEmptySelection=YES;_mwSectionCounts=[@[] copy];_mwSelection=[[NSSet alloc]init];
        _mwItemClasses=[NSMutableDictionary new];_mwActiveItems=[NSMutableDictionary new];
    }
    return self;
}
- (BOOL)isFlipped {return YES;}
- (void)_mwDetachItem:(NSCollectionViewItem *)item {
    [item _mwSetCollectionView:nil];item.selected=NO;
    if(item.isViewLoaded&&item.view.superview==self)[item.view removeFromSuperview];
}
- (void)dealloc {
    for(NSCollectionViewItem *item in [_mwActiveItems allValues])[self _mwDetachItem:item];
    [_collectionViewLayout _mwSetCollectionView:nil];[_collectionViewLayout release];
    [_mwSectionCounts release];[_mwSelection release];[_mwItemClasses release];[_mwActiveItems release];[super dealloc];
}
- (void)setCollectionViewLayout:(NSCollectionViewLayout *)layout {
    if(layout==_collectionViewLayout)return;
    if(layout.collectionView&&layout.collectionView!=self){
        [NSException raise:NSInvalidArgumentException format:@"Collection layout already belongs to another view"];return;
    }
    [layout retain];[_collectionViewLayout _mwSetCollectionView:nil];[_collectionViewLayout release];_collectionViewLayout=layout;
    [layout _mwSetCollectionView:self];[layout invalidateLayout];self.needsLayout=YES;
}
- (NSInteger)numberOfSections {return (NSInteger)_mwSectionCounts.count;}
- (NSInteger)numberOfItemsInSection:(NSInteger)section {
    return section>=0&&(NSUInteger)section<_mwSectionCounts.count?[_mwSectionCounts[(NSUInteger)section] integerValue]:0;
}
- (BOOL)_mwValidPath:(NSIndexPath *)path {
    if(![path isKindOfClass:[NSIndexPath class]]||path.length!=2)return NO;
    return mw_collection_valid_index(path.section,path.item,_mwSectionCounts.count,(size_t)[self numberOfItemsInSection:path.section]);
}
- (void)_mwCheckPaths:(NSSet *)paths {
    for(NSIndexPath *p in paths)if(![self _mwValidPath:p]){
        [NSException raise:NSInvalidArgumentException format:@"Invalid collection item index path"];return;
    }
}
- (NSIndexPath *)_mwFirstModelPath {
    for(NSInteger section=0;section<self.numberOfSections;section++)
        if([self numberOfItemsInSection:section]>0)return [NSIndexPath indexPathForItem:0 inSection:section];
    return nil;
}
- (NSSet *)selectionIndexPaths {return [[_mwSelection copy]autorelease];}
- (void)_mwUpdateSelection:(NSSet *)paths {
    NSSet *desired=paths?:[NSSet set];NSIndexPath *first=mw_collection_first_path(desired);
    if(!_selectable)desired=[NSSet set];
    else if(first&&!_allowsMultipleSelection)desired=[NSSet setWithObject:first];
    else if(!first){
        NSIndexPath *prior=mw_collection_first_path(_mwSelection),*model=[self _mwFirstModelPath];
        if(prior&&![self _mwValidPath:prior])prior=nil;
        MWCollectionSelectionFallback fallback=mw_collection_selection_fallback(_selectable,_allowsEmptySelection,prior!=nil,model!=nil);
        if(fallback==MWCollectionKeepPrior)desired=[NSSet setWithObject:prior];
        else if(fallback==MWCollectionChooseFirst)desired=[NSSet setWithObject:model];
    }
    NSSet *next=[desired copy];[_mwSelection release];_mwSelection=next;
    for(NSIndexPath *p in _mwActiveItems)[_mwActiveItems[p] setSelected:[_mwSelection containsObject:p]];
}
- (void)setSelectionIndexPaths:(NSSet *)paths {
    [self _mwCheckPaths:paths];[self _mwUpdateSelection:paths];
}
- (void)setSelectable:(BOOL)v {_selectable=v;[self _mwUpdateSelection:_mwSelection];}
- (void)setAllowsMultipleSelection:(BOOL)v {_allowsMultipleSelection=v;[self _mwUpdateSelection:_mwSelection];}
- (void)setAllowsEmptySelection:(BOOL)v {_allowsEmptySelection=v;[self _mwUpdateSelection:_mwSelection];}
- (void)selectItemsAtIndexPaths:(NSSet *)paths scrollPosition:(NSCollectionViewScrollPosition)position {
    [self _mwCheckPaths:paths];if(!_selectable||!paths.count)return;
    if(!_allowsMultipleSelection){[self _mwUpdateSelection:paths];return;}
    NSMutableSet *next=[NSMutableSet setWithSet:_mwSelection];for(NSIndexPath *p in paths)[next addObject:p];[self _mwUpdateSelection:next];
}
- (void)deselectItemsAtIndexPaths:(NSSet *)paths {
    [self _mwCheckPaths:paths];NSMutableSet *next=[NSMutableSet setWithSet:_mwSelection];
    for(NSIndexPath *p in paths)[next removeObject:p];[self _mwUpdateSelection:next];
}
- (void)registerClass:(Class)klass forItemWithIdentifier:(NSString *)identifier {
    if(!identifier.length||(klass&&![klass isSubclassOfClass:[NSCollectionViewItem class]])) {
        [NSException raise:NSInvalidArgumentException format:@"Invalid collection item registration"];return;
    }
    if(klass)_mwItemClasses[identifier]=klass;else [_mwItemClasses removeObjectForKey:identifier];
}
- (NSCollectionViewItem *)makeItemWithIdentifier:(NSString *)identifier forIndexPath:(NSIndexPath *)path {
    Class klass=_mwItemClasses[identifier];if(!klass||![self _mwValidPath:path]){
        [NSException raise:NSInvalidArgumentException format:@"Unknown collection item identifier or index path"];return nil;
    }
    NSCollectionViewItem *item=[[[klass alloc]init]autorelease];item.identifier=identifier;return item;
}
- (NSCollectionViewItem *)itemAtIndexPath:(NSIndexPath *)path {return path?_mwActiveItems[path]:nil;}
- (NSIndexPath *)indexPathForItem:(NSCollectionViewItem *)item {
    for(NSIndexPath *p in _mwActiveItems)if(_mwActiveItems[p]==item)return p;
    return nil;
}
- (NSArray *)visibleItems {
    NSMutableArray *items=[NSMutableArray array];
    for(NSIndexPath *p in [[_mwActiveItems allKeys] sortedArrayUsingComparator:^NSComparisonResult(NSIndexPath *a,NSIndexPath *b){
        if(mw_collection_precedes(a.section,a.item,b.section,b.item))return NSOrderedAscending;
        if(mw_collection_precedes(b.section,b.item,a.section,a.item))return NSOrderedDescending;return NSOrderedSame;
    }])[items addObject:_mwActiveItems[p]];
    return [[items copy]autorelease];
}
- (NSSet *)indexPathsForVisibleItems {return [NSSet setWithArray:[_mwActiveItems allKeys]];}
- (NSCollectionViewLayoutAttributes *)layoutAttributesForItemAtIndexPath:(NSIndexPath *)path {
    return [self _mwValidPath:path]?[_collectionViewLayout layoutAttributesForItemAtIndexPath:path]:nil;
}
- (void)reloadData {
    if(_mwReloading||_mwLayingOut)return;
    _mwReloading=YES;[self retain];
    @try {
        NSInteger sections=_dataSource?([_dataSource respondsToSelector:@selector(numberOfSectionsInCollectionView:)]?
                          [_dataSource numberOfSectionsInCollectionView:self]:1):0;
        if(sections<0){[NSException raise:NSInvalidArgumentException format:@"Negative collection section count"];return;}
        NSMutableArray *counts=[NSMutableArray arrayWithCapacity:(NSUInteger)sections];
        for(NSInteger s=0;s<sections;s++){
            NSInteger n=[_dataSource collectionView:self numberOfItemsInSection:s];
            if(n<0){[NSException raise:NSInvalidArgumentException format:@"Negative collection item count"];return;}
            [counts addObject:@(n)];
        }
        for(NSCollectionViewItem *item in [_mwActiveItems allValues])[self _mwDetachItem:item];
        [_mwActiveItems removeAllObjects];
        [_mwSectionCounts release];_mwSectionCounts=[counts copy];
        NSMutableSet *valid=[NSMutableSet set];for(NSIndexPath *p in _mwSelection)if([self _mwValidPath:p])[valid addObject:p];
        [self _mwUpdateSelection:valid];[_collectionViewLayout invalidateLayout];self.needsLayout=YES;
        [self layout];
    } @finally {_mwReloading=NO;[self release];}
}
- (void)reloadItemsAtIndexPaths:(NSSet *)paths {
    if(_mwReloading||_mwLayingOut)return;[self _mwCheckPaths:paths];
    for(NSIndexPath *p in paths){
        NSCollectionViewItem *item=_mwActiveItems[p];if(item)[self _mwDetachItem:item];[_mwActiveItems removeObjectForKey:p];
    }
    [_collectionViewLayout invalidateLayout];self.needsLayout=YES;[self layout];
}
- (void)setBounds:(NSRect)b {[super setBounds:b];self.needsLayout=YES;}
- (void)setFrameSize:(NSSize)s {[super setFrameSize:s];self.needsLayout=YES;}
- (void)layout {
    if(_mwLayingOut)return;
    [self retain];_mwLayingOut=YES;
    @try {
        [_collectionViewLayout prepareLayout];
        NSArray *attributes=[_collectionViewLayout layoutAttributesForElementsInRect:self.visibleRect]?:@[];
        NSMutableDictionary *next=[NSMutableDictionary dictionary];NSMutableArray *views=[NSMutableArray array];
        for(NSCollectionViewLayoutAttributes *a in attributes){
            NSIndexPath *path=a.indexPath;
            if(a.isHidden||![self _mwValidPath:path]||next[path]||!NSIntersectsRect(a.frame,self.visibleRect))continue;
            NSCollectionViewItem *item=_mwActiveItems[path];
            if(!item)item=[_dataSource collectionView:self itemForRepresentedObjectAtIndexPath:path];
            if(![item isKindOfClass:[NSCollectionViewItem class]]||(item.collectionView&&item.collectionView!=self)||
                [[next allValues] indexOfObjectIdenticalTo:item]!=NSNotFound||
                (item.collectionView==self&&_mwActiveItems[path]!=item)) {
                [NSException raise:NSInvalidArgumentException format:@"Collection data source returned an invalid or duplicate item"];return;
            }
            NSView *v=item.view;
            if(!v||v==self||[self isDescendantOf:v]||(v.superview&&v.superview!=self)||[views indexOfObjectIdenticalTo:v]!=NSNotFound){
                [NSException raise:NSInvalidArgumentException format:@"Collection item requires a unique, detached view"];return;
            }
            v.frame=a.frame;v.alphaValue=a.alpha;item.selected=[_mwSelection containsObject:path];
            next[path]=item;[views addObject:v];
        }
        for(NSIndexPath *p in _mwActiveItems)if(_mwActiveItems[p]!=next[p])[self _mwDetachItem:_mwActiveItems[p]];
        [_mwActiveItems setDictionary:next];
        for(NSCollectionViewItem *item in [next allValues])[item _mwSetCollectionView:self];
        self.subviews=views;self.needsDisplay=YES;
    } @finally {_mwLayingOut=NO;[self release];}
}
@end
@implementation NSCollectionViewFlowLayout
- (instancetype)init {
    if((self=[super init])){_itemSize=NSMakeSize(50,50);_minimumLineSpacing=10;_minimumInteritemSpacing=10;}
    return self;
}
- (void)setScrollDirection:(NSCollectionViewScrollDirection)v {
    if(v==NSCollectionViewScrollDirectionVertical||v==NSCollectionViewScrollDirectionHorizontal){_scrollDirection=v;[self invalidateLayout];}
}
- (void)setItemSize:(NSSize)v {
    _itemSize=NSMakeSize(mw_flow_positive(v.width),mw_flow_positive(v.height));[self invalidateLayout];
}
- (void)setMinimumInteritemSpacing:(CGFloat)v {_minimumInteritemSpacing=mw_flow_nonnegative(v);[self invalidateLayout];}
- (void)setMinimumLineSpacing:(CGFloat)v {_minimumLineSpacing=mw_flow_nonnegative(v);[self invalidateLayout];}
- (void)setSectionInset:(NSEdgeInsets)v {
    _sectionInset=NSEdgeInsetsMake(mw_flow_nonnegative(v.top),mw_flow_nonnegative(v.left),mw_flow_nonnegative(v.bottom),mw_flow_nonnegative(v.right));[self invalidateLayout];
}
- (MWCollectionFlow)_mwFlowForSection:(NSInteger)s {
    NSSize size=self.collectionView.bounds.size;BOOL h=_scrollDirection==NSCollectionViewScrollDirectionHorizontal;
    return mw_flow_section(h?size.height:size.width,h?_itemSize.height:_itemSize.width,h?_itemSize.width:_itemSize.height,
                           _minimumInteritemSpacing,_minimumLineSpacing,h?_sectionInset.top:_sectionInset.left,
                           h?_sectionInset.bottom:_sectionInset.right,h?_sectionInset.left:_sectionInset.top,
                           h?_sectionInset.right:_sectionInset.bottom,(size_t)[self.collectionView numberOfItemsInSection:s]);
}
- (NSSize)collectionViewContentSize {
    NSCollectionView *v=self.collectionView;if(!v)return NSZeroSize;CGFloat main=0;
    for(NSInteger s=0;s<v.numberOfSections;s++)main+=([self _mwFlowForSection:s]).main;
    return _scrollDirection==NSCollectionViewScrollDirectionHorizontal?NSMakeSize(main,v.bounds.size.height):NSMakeSize(v.bounds.size.width,main);
}
- (NSCollectionViewLayoutAttributes *)_mwAttributesForPath:(NSIndexPath *)p metric:(MWCollectionFlow)metric start:(CGFloat)start {
    MWCollectionRect r=mw_flow_item(metric,start,(size_t)p.item,_scrollDirection==NSCollectionViewScrollDirectionHorizontal);
    NSCollectionViewLayoutAttributes *a=[NSCollectionViewLayoutAttributes layoutAttributesForItemWithIndexPath:p];a.frame=NSMakeRect(r.x,r.y,r.w,r.h);return a;
}
- (NSCollectionViewLayoutAttributes *)layoutAttributesForItemAtIndexPath:(NSIndexPath *)p {
    NSCollectionView *v=self.collectionView;if(!p||p.length!=2||p.section<0||p.section>=v.numberOfSections||p.item<0||p.item>=[v numberOfItemsInSection:p.section])return nil;
    CGFloat start=0;for(NSInteger s=0;s<p.section;s++)start+=([self _mwFlowForSection:s]).main;
    return [self _mwAttributesForPath:p metric:[self _mwFlowForSection:p.section] start:start];
}
- (NSArray *)layoutAttributesForElementsInRect:(NSRect)rect {
    if(NSIsEmptyRect(rect)||!isfinite(rect.origin.x)||!isfinite(rect.origin.y)||
        !isfinite(rect.size.width)||!isfinite(rect.size.height)||!isfinite(NSMaxX(rect))||!isfinite(NSMaxY(rect)))return @[];
    NSCollectionView *v=self.collectionView;NSMutableArray *found=[NSMutableArray array];CGFloat start=0;
    BOOL h=_scrollDirection==NSCollectionViewScrollDirectionHorizontal;
    for(NSInteger s=0;s<v.numberOfSections;s++){
        MWCollectionFlow m=[self _mwFlowForSection:s];
        MWCollectionLineWindow lines=mw_flow_lines_in_range(m,start,h?NSMinX(rect):NSMinY(rect),h?NSMaxX(rect):NSMaxY(rect));
        for(size_t row=lines.first;row<lines.last;row++){
            size_t first=row*m.perLine,remaining=m.count-first,n=remaining<m.perLine?remaining:m.perLine;
            /* Restrict each row to the query's cross-axis extent as well. */
            double crossMin=(h?NSMinY(rect):NSMinX(rect))-m.crossLead,crossMax=(h?NSMaxY(rect):NSMaxX(rect))-m.crossLead,pitch=m.itemCross+m.crossGap;
            double firstColumn=floor(crossMin/pitch),lastColumn=ceil(crossMax/pitch);
            size_t a=firstColumn<=0?0:firstColumn>=(double)n?n:(size_t)firstColumn;
            size_t b=lastColumn<=0?0:lastColumn>=(double)n?n:(size_t)lastColumn;
            for(size_t col=a;col<b;col++){
                NSIndexPath *p=[NSIndexPath indexPathForItem:(NSInteger)(first+col) inSection:s];
                NSCollectionViewLayoutAttributes *attr=[self _mwAttributesForPath:p metric:m start:start];
                if(NSIntersectsRect(rect,attr.frame))[found addObject:attr];
            }
        }
        start+=m.main;
    }
    return [[found copy]autorelease];
}
@end
