/* coretext.m — CoreText layout on attributed strings: typesetters break text into lines, lines hold runs (a range with
 * one set of attributes), framesetters stack lines in a rectangle with their paragraph styles. Also the CoreText font
 * calls draw.m does not have, descriptors, font registration and NSAttributedString drawing (which lays out here).
 *
 * Run positions are indexed by UTF-16; bundled fonts use their SFNT glyph IDs, with zero continuation slots
 * for supplementary scalars. A run is drawn as one string, so the
 * host's own shaping (kerning, ligatures, joined scripts) applies; its glyph positions are spread to match its width.
 * Lines are left to right (ponytail: no bidirectional reordering). */
#import "internal.h"
#import "bundledfont.h"
#include "textkit_model.h"
#include <pthread.h>

/* ======================================================================= attribute names */
#define K(n, v) const CFStringRef n = (CFStringRef)@v;
K(kCTFontManagerRegisteredFontsChangedNotification, "CTFontManagerRegisteredFontsChangedNotification")
K(kCTFontAttributeName, "NSFont") K(kCTForegroundColorAttributeName, "CTForegroundColor")
K(kCTForegroundColorFromContextAttributeName, "CTForegroundColorFromContext") K(kCTBackgroundColorAttributeName, "CTBackgroundColor")
K(kCTParagraphStyleAttributeName, "NSParagraphStyle") K(kCTKernAttributeName, "NSKern") K(kCTTrackingAttributeName, "CTTracking")
K(kCTUnderlineStyleAttributeName, "NSUnderline") K(kCTUnderlineColorAttributeName, "CTUnderlineColor") K(kCTStrokeWidthAttributeName, "NSStrokeWidth")
K(kCTStrokeColorAttributeName, "CTStrokeColor") K(kCTLigatureAttributeName, "NSLigature") K(kCTSuperscriptAttributeName, "NSSuperScript")
K(kCTBaselineOffsetAttributeName, "CTBaselineOffset") K(kCTVerticalFormsAttributeName, "CTVerticalForms") K(kCTGlyphInfoAttributeName, "NSGlyphInfo")
K(kCTLanguageAttributeName, "NSLanguage") K(kCTWritingDirectionAttributeName, "NSWritingDirection")
K(kCTFontNameAttribute, "NSFontNameAttribute") K(kCTFontDisplayNameAttribute, "NSFontVisibleNameAttribute") K(kCTFontFamilyNameAttribute, "NSFontFamilyAttribute")
K(kCTFontStyleNameAttribute, "NSFontFaceAttribute") K(kCTFontTraitsAttribute, "NSCTFontTraitsAttribute") K(kCTFontSizeAttribute, "NSFontSizeAttribute")
K(kCTFontEnabledAttribute, "NSCTFontEnabledAttribute")
K(kCTFontMatrixAttribute, "NSFontMatrixAttribute") K(kCTFontURLAttribute, "NSCTFontFileURLAttribute") K(kCTFontFeatureSettingsAttribute, "NSCTFontFeatureSettingsAttribute")
K(kCTFontSymbolicTrait, "NSCTFontSymbolicTrait") K(kCTFontWeightTrait, "NSCTFontWeightTrait") K(kCTFontWidthTrait, "NSCTFontProportionTrait")
K(kCTFontSlantTrait, "NSCTFontSlantTrait")
K(kCTFontCollectionRemoveDuplicatesOption, "CTFontCollectionRemoveDuplicatesOption")
K(kCTFontCascadeListAttribute, "NSCTFontCascadeListAttribute") K(kCTFontFormatAttribute, "NSCTFontFormatAttribute")
K(kCTFontVariationAttribute, "NSCTFontVariationAttribute") K(kCTFontVariationAxesAttribute, "NSCTFontVariationAxesAttribute")
K(kCTFontVariationAxisIdentifierKey, "CTFontVariationAxisIdentifier")
K(kCTFontVariationAxisDefaultValueKey, "CTFontVariationAxisDefaultValue")
K(kCTFontVariationAxisMaximumValueKey, "CTFontVariationAxisMaximumValue")
K(kCTFontVariationAxisMinimumValueKey, "CTFontVariationAxisMinimumValue")
K(kCTFontCopyrightNameKey, "CTFontCopyrightName") K(kCTFontFamilyNameKey, "CTFontFamilyName") K(kCTFontSubFamilyNameKey, "CTFontSubFamilyName")
K(kCTFontStyleNameKey, "CTFontStyleName") K(kCTFontUniqueNameKey, "CTFontUniqueName") K(kCTFontFullNameKey, "CTFontFullName")
K(kCTFontVersionNameKey, "CTFontVersionName") K(kCTFontPostScriptNameKey, "CTFontPostScriptName")
K(kCTFontTrademarkNameKey, "CTFontTrademarkName") K(kCTFontManufacturerNameKey, "CTFontManufacturerName")
K(kCTFontDesignerNameKey, "CTFontDesignerName") K(kCTFontDescriptionNameKey, "CTFontDescriptionName")
K(kCTFontVendorURLNameKey, "CTFontVendorURLName") K(kCTFontDesignerURLNameKey, "CTFontDesignerURLName")
K(kCTFontLicenseNameKey, "CTFontLicenseName") K(kCTFontLicenseURLNameKey, "CTFontLicenseURLName")
K(kCTFrameProgressionAttributeName, "CTFrameProgression") K(kCTFramePathFillRuleAttributeName, "CTFramePathFillRule")
K(kCTFramePathWidthAttributeName, "CTFramePathWidth")
#undef K
/* the AppKit names: the same strings, as on macOS (CoreText and AppKit attributes mix) */
NSString *const NSFontAttributeName = @"NSFont", *const NSForegroundColorAttributeName = @"NSColor", *const NSBackgroundColorAttributeName = @"NSBackgroundColor",
    *const NSParagraphStyleAttributeName = @"NSParagraphStyle", *const NSKernAttributeName = @"NSKern", *const NSUnderlineStyleAttributeName = @"NSUnderline",
    *const NSUnderlineColorAttributeName = @"NSUnderlineColor", *const NSStrikethroughStyleAttributeName = @"NSStrikethrough",
    *const NSStrikethroughColorAttributeName = @"NSStrikethroughColor", *const NSStrokeWidthAttributeName = @"NSStrokeWidth",
    *const NSStrokeColorAttributeName = @"NSStrokeColor", *const NSShadowAttributeName = @"NSShadow", *const NSLigatureAttributeName = @"NSLigature",
    *const NSSuperscriptAttributeName = @"NSSuperScript", *const NSObliquenessAttributeName = @"NSObliqueness", *const NSExpansionAttributeName = @"NSExpansion",
    *const NSToolTipAttributeName = @"NSToolTip", *const NSAttachmentAttributeName = @"NSAttachment", *const NSCursorAttributeName = @"NSCursor",
    *const NSWritingDirectionAttributeName = @"NSWritingDirection";
#define kUnderlineColorNS NSUnderlineColorAttributeName
#define kBackgroundNS NSBackgroundColorAttributeName
#define kStrikeNS NSStrikethroughStyleAttributeName
#define kBaselineNS NSBaselineOffsetAttributeName
static inline BOOL CFStringIsSurrogateHighCharacter(unichar c) { return c >= 0xD800 && c <= 0xDBFF; }
static inline BOOL CFStringIsSurrogateLowCharacter(unichar c) { return c >= 0xDC00 && c <= 0xDFFF; }

/* ======================================================================= runs and lines */
#include "coretext_line_extent.h"
#include "coretext_typesetter_model.h"
#include "coretext_tab_model.h"
#include "coretext_font_query.h"
#include "coretext_run_slice.h"
#include "coretext_ink_extent.h"
#include "coretext_justification.h"
#include "coretext_paragraph_spacing.h"
#include "coretext_frame_measure.h"
#include "coretext_name_table.h"
#include "coretext_font_copy_model.h"
#include "coretext_post_table.h"
#include "coretext_cgfont_model.h"
@interface NSParagraphStyle (MWCoreTextSpacing)
- (CGFloat)_mwMinimumLineSpacing;
- (CGFloat)_mwMaximumLineSpacing;
- (CGFloat)_mwLineSpacingAdjustment;
@end
@interface NSMutableParagraphStyle (MWCoreTextSpacing)
- (void)_mwSetMinimumLineSpacing:(CGFloat)v;
- (void)_mwSetMaximumLineSpacing:(CGFloat)v;
- (void)_mwSetLineSpacingAdjustment:(CGFloat)v;
@end
@interface _MWCTRun : NSObject { @public
    NSDictionary *attrs; NSFont *font; NSString *text;   /* text: what is drawn (line breaks and tabs left out) */
    CGColorRef color;                                    /* NULL: the context's fill color */
    CFRange range; CFIndex n;
    CGGlyph *glyphs; unichar *chars; CGPoint *pos; CGSize *adv; CFIndex *idx;
    CGFloat x, width, ascent, descent, baseline;
    BOOL positioned; /* explicit inter-word gaps; draw at stored positions */
}
@end
@implementation _MWCTRun
- (void)dealloc { [attrs release]; [font release]; [text release]; CGColorRelease(color); free(glyphs); free(chars); free(pos); free(adv); free(idx); [super dealloc]; }
@end
@interface _MWCTLine : NSObject { @public NSArray *runs; CFRange range; CGFloat width, ascent, descent, leading, trailing; }
@end
@implementation _MWCTLine
- (void)dealloc { [runs release]; [super dealloc]; }
@end
#define RUN(r) ((_MWCTRun *)(r))
#define LINE(l) ((_MWCTLine *)(l))

static NSFont *attr_font(NSDictionary *a) { NSFont *f = a[NSFontAttributeName]; return f ? f : [NSFont fontWithName:@"Helvetica" size:12]; }   /* CoreText's default */
static CGColorRef attr_color(NSDictionary *a) {
    if ([a[(id)kCTForegroundColorFromContextAttributeName] boolValue]) return NULL;
    id c = a[(id)kCTForegroundColorAttributeName];
    if (c) return CGColorRetain((CGColorRef)c);
    NSColor *ns = a[NSForegroundColorAttributeName];
    return CGColorRetain((ns ? ns : [NSColor blackColor]).CGColor);
}
static CGColorRef any_color(NSDictionary *a, NSString *cg, NSString *ns) {
    id c = a[cg];
    if (c) return (CGColorRef)c;
    NSColor *n = a[ns];
    return n ? n.CGColor : NULL;
}
/* A UTF-16 offset strictly inside a valid scalar. Caller bounds the slice separately. */
static BOOL inside_scalar(NSString *s, NSUInteger offset) {
    return offset > 0 && offset < [s length] &&
           CFStringIsSurrogateHighCharacter([s characterAtIndex:offset - 1]) &&
           CFStringIsSurrogateLowCharacter([s characterAtIndex:offset]);
}
@implementation NSTextAttachment
- (void)dealloc {[_image release];[super dealloc];}
- (NSRect)attachmentBoundsForTextContainer:(NSTextContainer *)container proposedLineFragment:(NSRect)lineFrag glyphPosition:(NSPoint)position characterIndex:(NSUInteger)index {
    NSSize imageSize=_image.size;
    MWTKAttachment b=mw_tk_attachment(_bounds.origin.x,_bounds.origin.y,_bounds.size.width,_bounds.size.height,imageSize.width,imageSize.height);
    return NSMakeRect(b.x,b.y,b.width,b.height);
}
@end
@implementation NSAttributedString (NSTextAttachmentSupport)
+ (NSAttributedString *)attributedStringWithAttachment:(NSTextAttachment *)attachment {
    if(!attachment){[NSException raise:NSInvalidArgumentException format:@"Text attachment is nil"];return nil;}
    return [[[NSAttributedString alloc]initWithString:@"￼" attributes:@{NSAttachmentAttributeName:attachment}] autorelease];
}
@end
static NSTextAttachment *attachment_at(NSDictionary *attrs,unichar c) {
    id a=attrs[NSAttachmentAttributeName];return c==0xfffc&&[a isKindOfClass:[NSTextAttachment class]]?a:nil;
}
static NSRect attachment_rect(NSTextAttachment *a,NSUInteger idx,CGFloat pen){
    return [a attachmentBoundsForTextContainer:nil proposedLineFragment:NSZeroRect glyphPosition:NSMakePoint(pen,0) characterIndex:idx];
}
static BOOL is_newline(unichar c) { return c == '\n' || c == '\r' || c == 0x2028 || c == 0x2029 || c == 0x85; }
static NSParagraphStyle *para_at(NSAttributedString *s, NSUInteger i) {
    NSParagraphStyle *p = [s length] ? [s attribute:NSParagraphStyleAttributeName atIndex:MIN(i, [s length] - 1) effectiveRange:NULL] : nil;
    return p ? p : [NSParagraphStyle defaultParagraphStyle];
}
static CGFloat tab_interval(NSParagraphStyle *p) { return p.defaultTabInterval > 0 ? p.defaultTabInterval : 28; }
static CGFloat tab_advance(NSParagraphStyle *p, CGFloat position) {
    double chosen = INFINITY;
    BOOL left = NO;
    for (NSTextTab *tab in p.tabStops) {
        if (![tab isKindOfClass:[NSTextTab class]]) continue;
        double next = mw_ct_tab_candidate(position, chosen, tab.location);
        if (next < chosen) {
            chosen = next;
            left = tab.alignment == NSTextAlignmentLeft;
        }
    }
    return mw_ct_tab_advance_for_stop(position, chosen, left, tab_interval(p));
}

/* the advance of each character: one host measurement per character and font, kept in lazy 1 KB sparse pages
 * (256 pages of 256 atomic float-bit slots across BMP) per font, plus kerning.
 * Thread-safe: static pthread_mutex_t guards table map & page allocation; pages are published with
 * release/acquire and individual entries use relaxed atomic uint32_t bitcasts (sentinel 0xFFFFFFFFu). */
#define MW_ADV_EMPTY_BITS 0xFFFFFFFFu

@interface _MWAdvanceTable : NSObject {
    @public
    uint32_t *pages[256];
}
@end
@implementation _MWAdvanceTable
- (void)dealloc {
    for (int i = 0; i < 256; i++) free(pages[i]);
    [super dealloc];
}
@end

static pthread_mutex_t g_adv_mu = PTHREAD_MUTEX_INITIALIZER;
static NSMutableDictionary *g_adv_tables;

extern void mw_draw_invalidate_measure_cache(void);
static void invalidate_advances(void) {
    pthread_mutex_lock(&g_adv_mu);
    /* Active callers retain their own _MWAdvanceTable snapshot until their autorelease pool drains,
     * so removing entries from g_adv_tables never causes use-after-free. */
    [g_adv_tables removeAllObjects];
    pthread_mutex_unlock(&g_adv_mu);
    mw_draw_invalidate_measure_cache();
}

static _MWAdvanceTable *advance_table(NSFont *f) {
    NSString *k = [NSString stringWithFormat:@"%@\x1f%g\x1f%g", f.fontName, f.pointSize, f.weight];
    pthread_mutex_lock(&g_adv_mu);
    if (!g_adv_tables) g_adv_tables = [[NSMutableDictionary alloc] init];
    _MWAdvanceTable *t = g_adv_tables[k];
    if (!t) {
        t = [[[_MWAdvanceTable alloc] init] autorelease];
        if ([g_adv_tables count] > 64) [g_adv_tables removeAllObjects];
        g_adv_tables[k] = t;
    }
    [t retain];
    pthread_mutex_unlock(&g_adv_mu);
    return [t autorelease];
}
static CGFloat char_advance(NSString *s, NSUInteger i, NSFont *f, CGFloat kern, CGFloat pen, NSParagraphStyle *p, _MWAdvanceTable *table) {
    unichar c = [s characterAtIndex:i];
    if (is_newline(c)) return 0;
    if (c == '\t') return tab_advance(p, pen);
    if (CFStringIsSurrogateLowCharacter(c) && i > 0 && CFStringIsSurrogateHighCharacter([s characterAtIndex:i - 1])) return 0;
    if (CFStringIsSurrogateHighCharacter(c) && i + 1 < [s length] &&
        CFStringIsSurrogateLowCharacter([s characterAtIndex:i + 1]))
        return mw_text_width([s substringWithRange:NSMakeRange(i, 2)], f) + kern;
    if (table) {
        uint8_t hi = (uint8_t)(c >> 8), lo = (uint8_t)(c & 0xFF);
        uint32_t *pg = __atomic_load_n(&table->pages[hi], __ATOMIC_ACQUIRE);
        if (pg) {
            uint32_t bits = __atomic_load_n(&pg[lo], __ATOMIC_RELAXED);
            if (bits != MW_ADV_EMPTY_BITS) {
                float v;
                memcpy(&v, &bits, sizeof v);
                return (CGFloat)v + kern;
            }
        }
        CGFloat w = mw_text_width([NSString stringWithCharacters:&c length:1], f);
        float fw = (float)w;
        uint32_t bits;
        memcpy(&bits, &fw, sizeof bits);
        if (bits != MW_ADV_EMPTY_BITS) {
            pthread_mutex_lock(&g_adv_mu);
            pg = table->pages[hi];
            if (!pg) {
                pg = malloc(256 * sizeof(uint32_t));
                if (pg) {
                    for (int j = 0; j < 256; j++) pg[j] = MW_ADV_EMPTY_BITS;
                    pg[lo] = bits;
                    __atomic_store_n(&table->pages[hi], pg, __ATOMIC_RELEASE);
                }
            } else {
                __atomic_store_n(&pg[lo], bits, __ATOMIC_RELAXED);
            }
            pthread_mutex_unlock(&g_adv_mu);
        }
        return w + kern;
    }
    return mw_text_width([NSString stringWithCharacters:&c length:1], f) + kern;
}

/* Measure the field following a tab through the next tab, newline, or
 * explicit line end using ordinary attributed scalar advances. This is
 * deliberately not decimal alignment or bidirectional/native shaping. */
static CGFloat tab_field_width(NSAttributedString *as,NSUInteger begin,NSUInteger end){
    NSString *s=as.string;NSRange ar=NSMakeRange(0,0);NSDictionary *a=nil;
    NSFont *f=nil;CGFloat kern=0,width=0;_MWAdvanceTable *table=nil;
    for(NSUInteger i=begin;i<end;i++){
        unichar ch=[s characterAtIndex:i];if(ch=='\t'||is_newline(ch))break;
        if(!NSLocationInRange(i,ar)){a=[as attributesAtIndex:i effectiveRange:&ar];f=attr_font(a);kern=[a[NSKernAttributeName] doubleValue];table=advance_table(f);}
        NSTextAttachment *attach=attachment_at(a,ch);
        if(attach){NSRect rect=attachment_rect(attach,i,width);CGFloat w=0,up=0,down=0;mw_tk_attachment_advance((MWTKAttachment){rect.origin.x,rect.origin.y,rect.size.width,rect.size.height},&w,&up,&down);width+=w;}
        else width+=char_advance(s,i,f,kern,width,para_at(as,i),table);
    }
    return fmax(0,width);
}
static CGFloat aligned_tab_advance(NSAttributedString *as,NSUInteger i,NSUInteger end,CGFloat position,NSParagraphStyle *p){
    MWCTAlignedTab best={INFINITY,INFINITY};CGFloat width=0;BOOL measured=NO;
    for(NSTextTab *tab in p.tabStops){
        if(![tab isKindOfClass:[NSTextTab class]])continue;
        NSTextAlignment a=tab.alignment;int align=a==NSTextAlignmentLeft?0:a==NSTextAlignmentRight?1:a==NSTextAlignmentCenter?2:-1;
        if(align<0||!isfinite(tab.location)||tab.location<=position||tab.location>=best.anchor)continue;
        if(align&&!measured){width=tab_field_width(as,i+1,end);measured=YES;}
        best=mw_ct_aligned_tab_consider(best,position,tab.location,align?width:0,align);
    }
    return mw_ct_aligned_tab_advance(best,position,tab_interval(p));
}

/* a run of characters [r] with attributes a, starting at pen x within its line */
static _MWCTRun *make_run(NSAttributedString *as,NSRange r,NSDictionary *a,CGFloat x,CGFloat offset,NSUInteger lineEnd){
    _MWCTRun *run = [[[_MWCTRun alloc] init] autorelease];
    NSString *s = as.string;
    run->attrs = [a retain]; run->font = [attr_font(a) retain]; run->color = attr_color(a);
    run->range = CFRangeMake((CFIndex)r.location, (CFIndex)r.length); run->n = (CFIndex)r.length; run->x = x;
    run->glyphs = malloc(r.length * sizeof *run->glyphs + 1); run->chars = malloc(r.length * sizeof *run->chars + 1); run->pos = malloc(r.length * sizeof *run->pos + 1);
    run->adv = malloc(r.length * sizeof *run->adv + 1); run->idx = malloc(r.length * sizeof *run->idx + 1);
    CGFloat kern = [a[NSKernAttributeName] doubleValue], pen = 0, ascent, descent;
    NSParagraphStyle *p = para_at(as, r.location);
    NSMutableString *text = [NSMutableString string];
    BOOL tabs = NO;
    NSUInteger drawnScalars = 0;
    CGFloat attachmentAsc=0,attachmentDesc=0;
    _MWAdvanceTable *table = advance_table(run->font);
    for (NSUInteger k = 0; k < r.length; k++) {
        NSUInteger i = r.location + k;
        unichar c = [s characterAtIndex:i];
        NSTextAttachment *attach=attachment_at(a,c);
        CGFloat w=0;
        if(attach){
            NSRect b=attachment_rect(attach,i,offset+x+pen);
            mw_tk_attachment_advance((MWTKAttachment){b.origin.x,b.origin.y,b.size.width,b.size.height},&w,&attachmentAsc,&attachmentDesc);
            tabs=YES; /* drawable objects retain their own positioned advances */
        } else if(c=='\t')w=aligned_tab_advance(as,i,lineEnd,offset+x+pen,p);
        else w=char_advance(s, i, run->font, kern, offset + x + pen, p, table);
        run->chars[k] = is_newline(c) || c == '\t' ? 0xFFFF : c;
        /* Preserve the UTF-16 slots used by selection geometry, but map a complete scalar
         * to the same bundled glyph ID as CTFontGetGlyphsForCharacters. */
        BOOL pairStart = CFStringIsSurrogateHighCharacter(c) && k+1 < r.length &&
                         CFStringIsSurrogateLowCharacter([s characterAtIndex:i+1]);
        BOOL pairEnd = CFStringIsSurrogateLowCharacter(c) && k > 0 &&
                       CFStringIsSurrogateHighCharacter([s characterAtIndex:i-1]);
        if (run->chars[k] == 0xFFFF || attach) run->glyphs[k] = 0xFFFF;
        else if (mw_bfont_enabled()) {
            uint32_t scalar = pairStart ? 0x10000u + (((uint32_t)c-0xD800u)<<10) +
                                          ((uint32_t)[s characterAtIndex:i+1]-0xDC00u) : c;
            run->glyphs[k] = pairEnd ? 0 : mw_bfont_glyph(run->font, scalar);
        } else run->glyphs[k] = c;
        run->idx[k] = (CFIndex)i; run->adv[k] = CGSizeMake(w, 0); run->pos[k] = CGPointMake(pen, 0);
        pen += w;
        if (c == '\t') tabs = YES;
        if (!pairEnd && !is_newline(c)) drawnScalars++;
        if(attach)continue;
        if (pairStart) [text appendString:[s substringWithRange:NSMakeRange(i,2)]];
        else if (!pairEnd && !is_newline(c)) [text appendFormat:@"%C", (unichar)(c == '\t' ? ' ' : c)];
    }
    /* drawn as a whole, the text may be narrower or wider than its characters' sum: spread them to its width */
    CGFloat whole = tabs ? pen : mw_text_width(text, run->font) + kern * drawnScalars;
    if (!tabs && pen > 0 && whole > 0 && fabs(whole - pen) > 0.01) {
        CGFloat k = whole / pen;
        for (CFIndex j = 0; j < run->n; j++) { run->pos[j].x *= k; run->adv[j].width *= k; }
        pen = whole;
    }
    run->width = pen;
    run->text = [(tabs ? nil : text) copy];
    mw_font_metrics(run->font, &ascent, &descent);
    run->baseline = [a[(id)kCTBaselineOffsetAttributeName] doubleValue] + [a[kBaselineNS] doubleValue]
                  + [a[(id)kCTSuperscriptAttributeName] intValue] * run->font.pointSize * 0.33;
    run->ascent = fmax(ascent,attachmentAsc); run->descent = fmax(descent,attachmentDesc);
    /* Public run positions are relative to the containing line. Finish the
     * geometry once, after local advance rescaling and baseline calculation. */
    for (CFIndex j = 0; j < run->n; j++) {
        run->pos[j].x += x;
        run->pos[j].y = run->baseline;
    }
    return run;
}

/* a line of the characters in r: one run per attribute run */
static _MWCTLine *make_line_at_offset(NSAttributedString *as, NSRange r, CGFloat offset) {
    _MWCTLine *line = [[[_MWCTLine alloc] init] autorelease];
    NSMutableArray *runs = [NSMutableArray array];
    __block CGFloat x = 0;
    NSString *string = as.string;
    [as enumerateAttributesInRange:r options:0 usingBlock:^(NSDictionary *a, NSRange q, BOOL *stop) {
        /* An attribute change can bisect a surrogate pair. The leading unit's
         * attributes describe its one drawable scalar. Do not expand outside
         * an explicitly requested line range. */
        NSUInteger lo = q.location, hi = NSMaxRange(q);
        if (lo > r.location && inside_scalar(string, lo)) lo++;
        if (hi < NSMaxRange(r) && inside_scalar(string, hi)) hi++;
        if (lo >= hi) return;
        _MWCTRun *run = make_run(as,NSMakeRange(lo,hi-lo),a,x,offset,NSMaxRange(r));
        x += run->width;
        [runs addObject:run];
    }];
    line->runs = [runs retain]; line->range = CFRangeMake((CFIndex)r.location, (CFIndex)r.length); line->width = x;
    MWCTVerticalExtent extent = {0, 0};
    for (_MWCTRun *run in runs)
        extent = mw_ct_extent_add(extent, run->ascent, run->descent, run->baseline);
    line->ascent = extent.ascent; line->descent = extent.descent;
    if (![runs count] || line->ascent + line->descent <= 0) {   /* an empty line has the height of its font */
        CGFloat a, d; mw_font_metrics(attr_font([as length] ? [as attributesAtIndex:MIN(r.location, [as length] - 1) effectiveRange:NULL] : @{}), &a, &d);
        line->ascent = a; line->descent = d;
    }
    /* trailing white space (and the line break) */
    NSString *s = as.string;
    for (NSUInteger i = NSMaxRange(r); i > r.location; i--) {
        unichar c = [s characterAtIndex:i - 1];
        if (c != ' ' && c != '\t' && !is_newline(c) && c != 0x3000) break;
        for (_MWCTRun *run in runs) if (NSLocationInRange(i - 1, NSMakeRange((NSUInteger)run->range.location, (NSUInteger)run->range.length)))
            line->trailing += run->adv[(CFIndex)(i - 1) - run->range.location].width;
    }
    return line;
}
static _MWCTLine *make_line(NSAttributedString *as, NSRange r) { return make_line_at_offset(as, r, 0); }

/* ======================================================================= breaking lines */
static BOOL break_after(unichar c) { return c == ' ' || c == '\t' || c == '-' || c == 0x2010 || c == 0x2013 || c == 0x200B || c == 0x3000; }
static BOOL cjk(unichar c) { return (c >= 0x2E80 && c <= 0x9FFF) || (c >= 0xAC00 && c <= 0xD7AF) || (c >= 0xF900 && c <= 0xFAFF) || (c >= 0xFF00 && c <= 0xFFEF); }
/* how many characters from start fit in width: up to a line break, else to the last place a line may break (cluster:
 * any character) that fits; at least one character. White space at the end of a line does not count. */
static CFIndex suggest_break_at_offset(NSAttributedString *as, CFIndex start, double width, BOOL cluster, CGFloat offset) {
    NSString *s = as.string;
    CFIndex n = (CFIndex)[s length], last = -1;
    CGFloat pen = 0;
    NSRange ar = NSMakeRange(0, 0); NSDictionary *a = nil; NSFont *f = nil; CGFloat kern = 0; _MWAdvanceTable *table = nil;
    NSParagraphStyle *p = para_at(as, (NSUInteger)start);
    for (CFIndex i = start; i < n; i++) {
        unichar c = [s characterAtIndex:(NSUInteger)i];
        if (is_newline(c)) return i + 1 - start + (c == '\r' && i + 1 < n && [s characterAtIndex:(NSUInteger)i + 1] == '\n');
        if (!NSLocationInRange((NSUInteger)i, ar)) { a = [as attributesAtIndex:(NSUInteger)i effectiveRange:&ar]; f = attr_font(a); kern = [a[NSKernAttributeName] doubleValue]; table = advance_table(f); }
        NSTextAttachment *attach=attachment_at(a,c);
        CGFloat w=0;
        if(attach){NSRect rect=attachment_rect(attach,(NSUInteger)i,offset+pen);CGFloat asc=0,desc=0;mw_tk_attachment_advance((MWTKAttachment){rect.origin.x,rect.origin.y,rect.size.width,rect.size.height},&w,&asc,&desc);}
        else if(c=='\t')w=aligned_tab_advance(as,(NSUInteger)i,(NSUInteger)n,offset+pen,p);
        else w=char_advance(s,(NSUInteger)i,f,kern,offset+pen,p,table);
        BOOL space = c == ' ' || c == '\t' || c == 0x3000;
        BOOL continuation = i > start && CFStringIsSurrogateLowCharacter(c) &&
                            CFStringIsSurrogateHighCharacter([s characterAtIndex:(NSUInteger)i-1]);
        /* A first scalar wider than the line must still advance as one scalar.
         * Its UTF-16 continuation carries zero width and is never itself a break. */
        if (!space && !continuation && pen + w > width + 0.001 && i > start) {
            if (!cluster && last > start) return last - start;
            return i - start;
        }
        pen += w;
        if (break_after(c) || cjk(c) || (i + 1 < n && cjk([s characterAtIndex:(NSUInteger)i + 1]))) last = i + 1;
    }
    return n - start;
}
static CFIndex suggest_break(NSAttributedString *as, CFIndex start, double width, BOOL cluster) {
    return suggest_break_at_offset(as, start, width, cluster, 0);
}

/* ======================================================================= typesetters, framesetters, frames */
@interface _MWCTTypesetter : NSObject { @public NSAttributedString *s; } @end
@implementation _MWCTTypesetter - (void)dealloc { [s release]; [super dealloc]; } @end
@interface _MWCTFramesetter : NSObject { @public _MWCTTypesetter *ts; } @end
@implementation _MWCTFramesetter - (void)dealloc { [ts release]; [super dealloc]; } @end
@interface _MWCTFrame : NSObject { @public NSArray *lines; CGPoint *origins; CFRange range, visible; CGPathRef path; NSDictionary *attrs; } @end
@implementation _MWCTFrame - (void)dealloc { [lines release]; free(origins); CGPathRelease(path); [attrs release]; [super dealloc]; } @end
#define TS(t) ((_MWCTTypesetter *)(t))

static NSRange full(CFRange r, NSUInteger len) {
    NSUInteger loc = MIN((NSUInteger)MAX(r.location, 0), len);
    return NSMakeRange(loc, r.length > 0 ? MIN((NSUInteger)r.length, len - loc) : len - loc);
}
static double flush_offset(_MWCTLine *l, CGFloat factor, double width) { return fmax(0, (width - (l->width - l->trailing)) * fmax(0, fmin(1, factor))); }
static CGFloat flush_factor(NSTextAlignment a) { return a == NSTextAlignmentRight ? 1 : a == NSTextAlignmentCenter ? 0.5 : 0; }

static _MWCTLine *truncated_line(_MWCTLine *l, double width, CTLineTruncationType type, _MWCTLine *token, NSAttributedString *src);
/* lines of s[r] in a box width wide and (height > 0) that high, top first; origins: baselines from the box's bottom */
static NSArray *lay_out(NSAttributedString *s, NSRange r, CGFloat width, CGFloat height, CGPoint **origins_out, NSUInteger *end_out, MWCTFrameMeasure *measurement, BOOL exactFit) {
    NSMutableArray *lines = [NSMutableArray array];
    NSMutableData *origins = [NSMutableData data];
    NSString *str = s.string;
    CGFloat top = !measurement && height > 0 ? height : 0, y = top;
    NSUInteger i = r.location, end = NSMaxRange(r);
    BOOL first = YES;
    while (i < end || (first && !r.length)) {
        NSParagraphStyle *p = para_at(s, i);
        BOOL starts = i == 0 || is_newline([str characterAtIndex:i - 1]);
        CGFloat indent = starts ? p.firstLineHeadIndent : p.headIndent;
        CGFloat right = p.tailIndent > 0 ? p.tailIndent : width + p.tailIndent, avail = fmax(exactFit?0:1, right - indent);
        NSLineBreakMode mode = p.lineBreakMode;
        BOOL one_line = mode == NSLineBreakByClipping || mode == NSLineBreakByTruncatingHead || mode == NSLineBreakByTruncatingTail || mode == NSLineBreakByTruncatingMiddle;
        CFIndex n = r.length ? suggest_break(s, (CFIndex)i, one_line ? 1e18 : avail, mode == NSLineBreakByCharWrapping) : 0;
        if (i + (NSUInteger)n > end) n = (CFIndex)(end - i);
        _MWCTLine *line = make_line(s, NSMakeRange(i, (NSUInteger)n));
        if (one_line && mode != NSLineBreakByClipping && line->width - line->trailing > avail) {
            CTLineTruncationType t = mode == NSLineBreakByTruncatingHead ? kCTLineTruncationStart : mode == NSLineBreakByTruncatingMiddle ? kCTLineTruncationMiddle : kCTLineTruncationEnd;
            _MWCTLine *cut = truncated_line(line, avail, t, nil, s);
            if (cut) line = cut;
        }
        CGFloat asc = line->ascent, desc = line->descent, h = asc + desc + line->leading;
        if (p.lineHeightMultiple > 0) { CGFloat nh = h * p.lineHeightMultiple; asc += nh - h; h = nh; }
        if (p.minimumLineHeight > 0 && h < p.minimumLineHeight) { asc += p.minimumLineHeight - h; h = p.minimumLineHeight; }
        if (p.maximumLineHeight > 0 && h > p.maximumLineHeight) { asc -= h - p.maximumLineHeight; h = p.maximumLineHeight; }
        CGFloat before = first ? 0 : (starts ? p.paragraphSpacingBefore : 0);
        CGFloat base = y - before - asc;
        if(exactFit) {
            /* Both public frame creation and suggested-size measurement use
             * the same ordinary rectangular fit criterion. Measurement uses
             * a natural top of zero; drawing uses the real public frame top.
             * The internal editable layout keeps its historical progress and
             * tolerance rules. */
            CGFloat visible=fmax(0,line->width-line->trailing);
            CGFloat usedHeight=top-base+desc+line->leading;
            if(height>0&&usedHeight>height+0.000001)break;
            if(!one_line && visible>avail+0.000001)break;
            if(measurement)mw_ct_frame_measure_add(measurement,indent,p.tailIndent,
                one_line?fmin(visible,avail):visible,usedHeight);
        } else {
            if (height > 0 && base - desc < -0.5 && !first) break;
            if (height > 0 && base - desc < -0.5 && first && h > height + 0.5) break;
        }
        [lines addObject:line];
        CGPoint o = CGPointMake(indent + (measurement ? 0 : flush_offset(line, flush_factor(p.alignment), avail)), base);
        [origins appendBytes:&o length:sizeof o];
        i += (NSUInteger)n;
        BOOL ends = n > 0 && is_newline([str characterAtIndex:i - 1]);
        y = base - desc - mw_ct_paragraph_gap(line->leading,p.lineSpacing,[p _mwLineSpacingAdjustment],
            [p _mwMinimumLineSpacing],[p _mwMaximumLineSpacing],ends,p.paragraphSpacing);
        first = NO;
        if (!n) break;
    }
    if (!measurement && height <= 0 && lines.count) {   /* unbounded: baselines were placed down from 0; the box's bottom is the last line's */
        CGPoint *o = (CGPoint *)[origins mutableBytes];
        _MWCTLine *last = [lines lastObject];
        CGFloat shift = -(o[lines.count - 1].y - last->descent - last->leading);
        for (NSUInteger k = 0; k < lines.count; k++) o[k].y += shift;
    }
    if (origins_out) { *origins_out = malloc([origins length] + 1); memcpy(*origins_out, [origins bytes], [origins length]); }
    if (end_out) *end_out = i;
    return lines;
}

/* ======================================================================= drawing */
/* Draw an ordinary glyph-slot slice at the original line-relative positions.
 * The full-line path retains existing whole-string shaping when possible. */
static void draw_run_slice(CGContextRef c, _MWCTRun *run, CGAffineTransform place,
                           CFIndex from, CFIndex end, CGFloat trailing, unsigned parts) {
    if (from >= end) return;
    BOOL whole = from == 0 && end == run->n;
    CGFloat x = whole ? run->x : run->pos[from].x;
    CGFloat right = end < run->n ? run->pos[end].x : run->x + run->width;
    CGFloat width = whole ? run->width : mw_ct_run_slice_width(x, right);
    CGColorRef bg = any_color(run->attrs, (id)kCTBackgroundColorAttributeName, kBackgroundNS);
    if ((parts&1) && bg && width > 0) {
        CGRect r = CGRectApplyAffineTransform(CGRectMake(x, -run->descent + run->baseline, width, run->ascent + run->descent), place);
        CGContextSaveGState(c); CGContextSetFillColorWithColor(c, bg); CGContextFillRect(c, r); CGContextRestoreGState(c);
    }
    if(!(parts&2))return;
    /* An attachment is an in-memory image, not a font glyph. Apply the same
     * line transform as glyph positions, without accessing files or services. */
    for(CFIndex k=from;k<end;k++){
        NSTextAttachment *a=attachment_at(run->attrs,run->chars[k]);if(!a)continue;
        NSRect b=attachment_rect(a,(NSUInteger)run->idx[k],run->pos[k].x);
        if(b.size.width<=0||b.size.height<=0)continue;
        CGImageRef img=[a.image CGImageForProposedRect:&b context:nil hints:nil];
        /* Image representation selection may mutate its proposed rect;
         * preserve attachment's separately declared baseline geometry. */
        if(img){
            b=attachment_rect(a,(NSUInteger)run->idx[k],run->pos[k].x);
            b.origin.x+=run->pos[k].x;b.origin.y+=run->pos[k].y;
            CGContextSaveGState(c);CGContextConcatCTM(c,place);CGContextDrawImage(c,b,img);CGContextRestoreGState(c);
        }
    }
    CGPoint p = CGPointApplyAffineTransform(CGPointMake(x, run->baseline), place);
    if (mw_bfont_enabled() && (!whole || run->positioned || [run->attrs[NSKernAttributeName] doubleValue] != 0)) {
        /* Partial runs use existing glyph positions instead of reshaping a
         * substring. The backend maps one scalar to one drawable glyph. */
        NSMutableData *glyphData = [NSMutableData dataWithLength:(NSUInteger)(end-from) * sizeof(CGGlyph)];
        NSMutableData *posData = [NSMutableData dataWithLength:(NSUInteger)(end-from) * sizeof(CGPoint)];
        CGGlyph *glyphs = [glyphData mutableBytes];
        CGPoint *positions = [posData mutableBytes];
        size_t count = 0;
        for (CFIndex k = from; k < end; k++) {
            if (!mw_ct_run_drawable_slot(run->chars[k], k ? run->chars[k-1] : 0, k > 0) || attachment_at(run->attrs,run->chars[k])) continue;
            glyphs[count] = run->glyphs[k];
            positions[count++] = CGPointApplyAffineTransform(run->pos[k], place);
        }
        if (count) {
            CGContextSaveGState(c);
            CGContextSetTextMatrix(c, CGAffineTransformIdentity);
            if (run->color) CGContextSetFillColorWithColor(c, run->color);
            mw_bfont_draw(run->font, c, glyphs, positions, count);
            CGContextRestoreGState(c);
        }
    } else if (whole && run->text && !run->positioned) mw_draw_text_line(c, run->text, run->font, run->color, p);
    else {
        /* Existing nonbundled whole-string renderer: preserve tab boundaries
         * and use the original positions for each selected contiguous piece.
         * A scalar's leading slot owns its full surrogate pair. */
        CFIndex start = from, textEnd = end;
        if (start > 0 && !mw_ct_run_drawable_slot(run->chars[start], run->chars[start-1], true) &&
            run->chars[start] != 0xFFFF) start++;
        if (textEnd < run->n && CFStringIsSurrogateHighCharacter(run->chars[textEnd-1]) &&
            CFStringIsSurrogateLowCharacter(run->chars[textEnd])) textEnd++;
        for (CFIndex k = start, piece = start; k <= textEnd; k++) {
            if (k < textEnd && run->chars[k] != 0xFFFF && !attachment_at(run->attrs,run->chars[k]) && !(run->positioned && run->chars[k] == ' ')) continue;
            if (k > piece) {
                NSString *text = [NSString stringWithCharacters:run->chars + piece length:(NSUInteger)(k-piece)];
                mw_draw_text_line(c, text, run->font, run->color, CGPointApplyAffineTransform(run->pos[piece], place));
            }
            piece = k + 1;
        }
    }
    int ul = [run->attrs[NSUnderlineStyleAttributeName] intValue], st = [run->attrs[kStrikeNS] intValue];
    CGFloat visible = fmax(0, width - (end == run->n ? fmin(trailing,width) : 0));
    for (int k = 0; k < 2 && visible > 0; k++) {
        int style = k ? st : ul;
        if (!(style & 0xff)) continue;
        CGFloat th = (style & 0xff) == kCTUnderlineStyleThick ? 2 : 1, y = k ? run->ascent * 0.3 : -fmax(1, run->descent * 0.4);
        CGColorRef uc = k ? NULL : any_color(run->attrs, (id)kCTUnderlineColorAttributeName, kUnderlineColorNS);
        CGRect r = CGRectApplyAffineTransform(CGRectMake(x, run->baseline + y - th / 2, visible, th), place);
        CGContextSaveGState(c);
        if (uc || run->color) CGContextSetFillColorWithColor(c, uc ? uc : run->color);
        CGContextFillRect(c, r);
        if ((style & 0xff) == kCTUnderlineStyleDouble) CGContextFillRect(c, CGRectApplyAffineTransform(CGRectMake(x, run->baseline + y - th / 2 - 2, visible, th), place));
        CGContextRestoreGState(c);
    }
}
/* A line with its baseline's left end at the origin of place. */
static void draw_line_runs(CGContextRef c, _MWCTLine *l, CGAffineTransform place, CFRange only) {
    for (_MWCTRun *run in l->runs) {
        if (only.length && (run->range.location + run->n <= only.location || run->range.location >= only.location + only.length)) continue;
        draw_run_slice(c, run, place, 0, run->n, run == [l->runs lastObject] ? l->trailing : 0, 3);
    }
}
static CGAffineTransform text_place(CGContextRef c, CGFloat dx, CGFloat dy) {
    CGAffineTransform tm = CGContextGetTextMatrix(c);
    return CGAffineTransformTranslate(tm, dx, dy);
}

/* ======================================================================= CTLine */
/* Selection APIs use UTF-16 indices, but never return the interior of a valid pair. */
static BOOL run_pair_continuation(_MWCTRun *r, CFIndex k) {
    return k > 0 && CFStringIsSurrogateLowCharacter(r->chars[k]) &&
                    CFStringIsSurrogateHighCharacter(r->chars[k-1]);
}
static CFIndex line_glyphs(_MWCTLine *l) { CFIndex n = 0; for (_MWCTRun *r in l->runs) n += r->n; return n; }
CTLineRef CTLineCreateWithAttributedString(CFAttributedStringRef s) {
    NSAttributedString *as = [[(NSAttributedString *)s copy] autorelease];
    return (CTLineRef)[make_line(as, NSMakeRange(0, [as length])) retain];
}
CFIndex CTLineGetGlyphCount(CTLineRef l) { return line_glyphs(LINE(l)); }
CFArrayRef CTLineGetGlyphRuns(CTLineRef l) { return (CFArrayRef)LINE(l)->runs; }
CFRange CTLineGetStringRange(CTLineRef l) { return LINE(l)->range; }
double CTLineGetPenOffsetForFlush(CTLineRef l, CGFloat f, double w) { return flush_offset(LINE(l), f, w); }
double CTLineGetTypographicBounds(CTLineRef l, CGFloat *a, CGFloat *d, CGFloat *lead) {
    if (!l) { if (a) *a=0; if (d) *d=0; if (lead) *lead=0; return 0; }
    if (a) *a = LINE(l)->ascent;
    if (d) *d = LINE(l)->descent;
    if (lead) *lead = LINE(l)->leading;
    return LINE(l)->width;
}
double CTLineGetTrailingWhitespaceWidth(CTLineRef l) { return LINE(l)->trailing; }
/* Exact outline geometry is available from the existing bundled font
 * backend. Whitespace/continuation slots and empty outlines have no ink.
 * Apply the glyph's stored line-relative position, then requested text
 * space transform, before measuring the actual curve path. */
static void add_run_ink(MWCTInkExtent *extent, _MWCTRun *run, CFIndex first, CFIndex last,
                        CGAffineTransform place, BOOL omitShift) {
    for (CFIndex k=first; k<last; k++) {
        NSTextAttachment *a=attachment_at(run->attrs,run->chars[k]);
        if(a){
            NSRect b=attachment_rect(a,(NSUInteger)run->idx[k],run->pos[k].x);
            b.origin.x+=run->pos[k].x;b.origin.y+=omitShift?0:run->pos[k].y;
            b=CGRectApplyAffineTransform(b,place);
            mw_ct_ink_add(extent,b.origin.x,b.origin.y,b.size.width,b.size.height);continue;
        }
        if (!mw_ct_run_drawable_slot(run->chars[k], k ? run->chars[k-1] : 0, k>0)) continue;
        CGPoint p=run->pos[k];
        CGAffineTransform glyph=CGAffineTransformTranslate(place,p.x,omitShift?0:p.y);
        CGPathRef path=mw_bfont_path(run->font,run->glyphs[k],&glyph);
        if (!path) continue;
        if (!CGPathIsEmpty(path)) {
            CGRect box=CGPathGetPathBoundingBox(path);
            if (!CGRectIsNull(box)) mw_ct_ink_add(extent,box.origin.x,box.origin.y,box.size.width,box.size.height);
        }
        CGPathRelease(path);
    }
}
static CGRect ink_rect(MWCTInkExtent extent) {
    return extent.hasInk ? CGRectMake(extent.minX,extent.minY,extent.maxX-extent.minX,extent.maxY-extent.minY) : CGRectNull;
}
static CGRect line_ink(_MWCTLine *line,CGAffineTransform place,BOOL omitShift) {
    MWCTInkExtent extent={0};
    for (_MWCTRun *run in line->runs) add_run_ink(&extent,run,0,run->n,place,omitShift);
    return ink_rect(extent);
}
CGRect CTLineGetBoundsWithOptions(CTLineRef l, CTLineBoundsOptions o) {
    if (!l) return CGRectNull;
    _MWCTLine *x = LINE(l);
    if ((o & kCTLineBoundsUseGlyphPathBounds) && mw_bfont_enabled())
        return line_ink(x,CGAffineTransformIdentity,(o & kCTLineBoundsExcludeTypographicShifts)!=0);
    MWCTVerticalExtent extent = {x->ascent, x->descent};
    if ((o & kCTLineBoundsExcludeTypographicShifts) && [x->runs count]) {
        /* Measure at the common baseline without the stored per-run offsets.
         * Width and the original empty-line font metrics are unchanged. */
        extent = (MWCTVerticalExtent){0, 0};
        for (_MWCTRun *r in x->runs) extent = mw_ct_extent_add(extent, r->ascent, r->descent, 0);
    }
    MWCTTypographicRect rect = mw_ct_typographic_rect(extent, x->width, x->leading,
        (o & kCTLineBoundsExcludeTypographicLeading) != 0);
    return CGRectMake(rect.x, rect.y, rect.w, rect.h);
}
CGRect CTLineGetImageBounds(CTLineRef l, CGContextRef c) {
    if (!l) return CGRectNull;
    _MWCTLine *x = LINE(l);
    if (mw_bfont_enabled()) return line_ink(x,c?CGContextGetTextMatrix(c):CGAffineTransformIdentity,NO);
    /* The nonbundled text renderer does not supply individual outlines. */
    CGPoint p = c ? CGContextGetTextPosition(c) : CGPointZero;
    return x->width - x->trailing > 0 ? CGRectMake(p.x, p.y - x->descent, x->width - x->trailing, x->ascent + x->descent) : CGRectNull;
}
CGFloat CTLineGetOffsetForStringIndex(CTLineRef l, CFIndex i, CGFloat *secondary) {
    CGFloat off = LINE(l)->width;
    for (_MWCTRun *r in LINE(l)->runs) {
        if (i >= r->range.location && i < r->range.location + r->n) { off = r->pos[i - r->range.location].x; break; }
        if (i < r->range.location) { off = r->x; break; }
    }
    if (secondary) *secondary = off;
    return off;
}
/* the caret position nearest x: before or after the character it falls on */
CFIndex CTLineGetStringIndexForPosition(CTLineRef l, CGPoint p) {
    _MWCTLine *x = LINE(l);
    if (![x->runs count]) return x->range.location;
    for (_MWCTRun *r in x->runs)
        for (CFIndex k = 0; k < r->n; k++) {
            if (run_pair_continuation(r,k)) continue;
            CGFloat a = r->pos[k].x, w = r->adv[k].width;
            if (p.x < a + w / 2) return r->idx[k];
        }
    return x->range.location + x->range.length;
}
void CTLineEnumerateCaretOffsets(CTLineRef l, void (^b)(double, CFIndex, bool, bool *)) {
    bool stop = false;
    for (_MWCTRun *r in LINE(l)->runs)
        for (CFIndex k = 0; k < r->n && !stop; k++) {
            if (run_pair_continuation(r,k)) continue;
            b(r->pos[k].x, r->idx[k], true, &stop);
            if (!stop) b(r->pos[k].x + r->adv[k].width, r->idx[k], false, &stop);
        }
}
void CTLineDraw(CTLineRef l, CGContextRef c) { if (c && l) draw_line_runs(c, LINE(l), text_place(c, 0, 0), CFRangeMake(0, 0)); }
/* Copy the existing shaped slots and immutable attributes. No source string,
 * glyph identity, UTF-16 index, baseline or trailing whitespace is changed. */
static _MWCTRun *justification_run_copy(_MWCTRun *src) {
    _MWCTRun *v=[[[_MWCTRun alloc] init] autorelease];
    v->attrs=[src->attrs retain]; v->font=[src->font retain]; v->text=[src->text retain];
    v->color=CGColorRetain(src->color); v->range=src->range; v->n=src->n;
    v->x=src->x; v->width=src->width; v->baseline=src->baseline;
    v->ascent=src->ascent; v->descent=src->descent; v->positioned=YES;
#define SLOT_COPY(member) do { \
    size_t n=(size_t)src->n*sizeof *src->member; \
    v->member=malloc(n?n:1); if (!v->member) return nil; \
    if(n) memcpy(v->member,src->member,n); \
} while(0)
    SLOT_COPY(glyphs); SLOT_COPY(chars); SLOT_COPY(pos); SLOT_COPY(adv); SLOT_COPY(idx);
#undef SLOT_COPY
    return v;
}
CTLineRef CTLineCreateJustifiedLine(CTLineRef l, CGFloat factor, double width) {
    if (!l) return NULL;
    _MWCTLine *original=LINE(l);
    /* Ordinary horizontal text; only the space between visible words is
     * adjustable. Do not move explicit tab stops or invent script shaping. */
    CFIndex first=-1,last=-1,i=0;
    for (_MWCTRun *r in original->runs) for(CFIndex k=0;k<r->n;k++,i++)
        if(r->chars[k]!=' '&&r->chars[k]!=0xFFFF&&r->chars[k]!=0x3000) {
            if(first<0)first=i; last=i;
        }
    i=0; size_t gaps=0; double available=0; BOOL internalTab=NO;
    for (_MWCTRun *r in original->runs) for(CFIndex k=0;k<r->n;k++,i++) {
        if(i<=first||i>=last)continue;
        if(r->chars[k]==0xFFFF)internalTab=YES;
        if(r->chars[k]==' '&&r->adv[k].width>=0) { gaps++; available+=r->adv[k].width; }
    }
    MWCTJustification j;
    if(!mw_ct_justification(original->width-original->trailing,factor,width,gaps,available,&j))return NULL;
    if(j.delta==0)return (CTLineRef)[original retain];
    if(internalTab)return NULL;
    _MWCTLine *out=[[_MWCTLine alloc] init];
    NSMutableArray *runs=[NSMutableArray arrayWithCapacity:original->runs.count];
    out->range=original->range; out->ascent=original->ascent; out->descent=original->descent;
    out->leading=original->leading; out->trailing=original->trailing;
    i=0; double shift=0;
    for(_MWCTRun *src in original->runs) {
        _MWCTRun *v=justification_run_copy(src);
        if(!v){[out release];return NULL;}
        double startShift=shift;
        v->x+=shift;
        for(CFIndex k=0;k<v->n;k++,i++) {
            v->pos[k].x+=shift;
            if(i>first&&i<last&&v->chars[k]==' '&&v->adv[k].width>=0) {
                double old=v->adv[k].width;
                v->adv[k].width=mw_ct_justified_gap(j,old);
                shift+=v->adv[k].width-old;
            }
        }
        v->width+=shift-startShift;
        [runs addObject:v];
    }
    out->runs=[runs retain]; out->width=original->width+shift;
    return (CTLineRef)out;
}

/* the characters of the line that fit with the token ("…" in the line's last attributes) at the end, start or middle */
static NSAttributedString *line_string(_MWCTLine *l, NSAttributedString *src) {
    NSMutableAttributedString *m = [[[NSMutableAttributedString alloc] init] autorelease];
    for (_MWCTRun *r in l->runs) {
        /* Work in UTF-16, not independent %C format conversions. A surrogate
         * pair can only round-trip as a scalar when both units stay together. */
        NSMutableData *data = [NSMutableData dataWithLength:(NSUInteger)r->n * sizeof(unichar)];
        unichar *units = [data mutableBytes];
        for (CFIndex k = 0; k < r->n; k++)
            units[k] = r->chars[k] == 0xFFFF ? (src ? [src.string characterAtIndex:(NSUInteger)r->idx[k]] : ' ') : r->chars[k];
        NSString *t = [NSString stringWithCharacters:units length:(NSUInteger)r->n];
        [m appendAttributedString:[[[NSAttributedString alloc] initWithString:t attributes:r->attrs] autorelease]];
    }
    return m;
}
static _MWCTLine *truncated_line(_MWCTLine *l, double width, CTLineTruncationType type, _MWCTLine *token, NSAttributedString *src) {
    if (l->width - l->trailing <= width) return l;
    NSAttributedString *s = line_string(l, src);
    NSAttributedString *tok = token ? line_string(token, nil)
        : [[[NSAttributedString alloc] initWithString:(src ? @"…" : @"") attributes:[l->runs count] ? ((_MWCTRun *)(type == kCTLineTruncationStart ? l->runs[0] : [l->runs lastObject]))->attrs : @{}] autorelease];
    /* Paragraph layout may supply its default ellipsis; the public CTLine
     * call with NULL token simply clips at a scalar boundary. */
    CGFloat tw = make_line(tok, NSMakeRange(0, [tok length]))->width;
    if (tw > width) return nil;
    NSUInteger n = [s length], scalarCount = 0;
    NSString *str = s.string;
    NSMutableData *data = [NSMutableData dataWithLength:(n + 1) * sizeof(NSUInteger)];
    NSUInteger *offsets = [data mutableBytes];
    offsets[0] = 0;
    for (NSUInteger i = 0; i < n;) {
        i += (inside_scalar(str, i + 1) ? 2 : 1);
        offsets[++scalarCount] = i;
    }
    NSUInteger lo = 0, hi = scalarCount;
    NSAttributedString *best = tok;
    while (lo < hi) {   /* the most characters kept that fit */
        NSUInteger mid = (lo + hi + 1) / 2;
        NSMutableAttributedString *m = [[[NSMutableAttributedString alloc] init] autorelease];
        NSUInteger left = type == kCTLineTruncationStart ? 0 : type == kCTLineTruncationEnd ? mid : (mid + 1)/2;
        NSUInteger right = mid - left;
        if (left) [m appendAttributedString:[s attributedSubstringFromRange:NSMakeRange(0, offsets[left])]];
        if ([tok length]) [m appendAttributedString:tok];
        if (right) {
            NSUInteger from = offsets[scalarCount - right];
            [m appendAttributedString:[s attributedSubstringFromRange:NSMakeRange(from, n - from)]];
        }
        _MWCTLine *x = make_line(m, NSMakeRange(0, [m length]));
        if (x->width - x->trailing <= width) { lo = mid; best = m; } else hi = mid - 1;
    }
    _MWCTLine *out = make_line(best, NSMakeRange(0, [best length]));
    out->range = l->range;
    return out;
}
CTLineRef CTLineCreateTruncatedLine(CTLineRef l, double width, CTLineTruncationType type, CTLineRef token) {
    _MWCTLine *t = truncated_line(LINE(l), width, type, LINE(token), nil);
    return (CTLineRef)[t retain];
}

/* ======================================================================= CTRun */
CFIndex CTRunGetGlyphCount(CTRunRef r) { return RUN(r)->n; }
CFDictionaryRef CTRunGetAttributes(CTRunRef r) { return (CFDictionaryRef)RUN(r)->attrs; }
CTRunStatus CTRunGetStatus(CTRunRef r) { return kCTRunStatusNoStatus; }
CFRange CTRunGetStringRange(CTRunRef r) { return RUN(r)->range; }
CGAffineTransform CTRunGetTextMatrix(CTRunRef r) { return CGAffineTransformIdentity; }
static BOOL run_sub_range(_MWCTRun *r, CFRange *q) {
    long last;
    if (!r || !mw_ct_run_slice(r->n, q->location, q->length, &last)) return NO;
    q->length = last - q->location;
    return YES;
}
const CGGlyph *CTRunGetGlyphsPtr(CTRunRef r) { return RUN(r)->glyphs; }
const CGPoint *CTRunGetPositionsPtr(CTRunRef r) { return RUN(r)->pos; }
const CGSize *CTRunGetAdvancesPtr(CTRunRef r) { return RUN(r)->adv; }
const CFIndex *CTRunGetStringIndicesPtr(CTRunRef r) { return RUN(r)->idx; }
void CTRunGetGlyphs(CTRunRef r, CFRange q, CGGlyph b[]) { if (!b || !run_sub_range(RUN(r), &q) || !q.length) return; memcpy(b, RUN(r)->glyphs + q.location, (size_t)q.length * sizeof *b); }
/* positions are in line space (from the line's start), as CoreText gives them */
void CTRunGetPositions(CTRunRef r, CFRange q, CGPoint b[]) {
    if (!b || !run_sub_range(RUN(r), &q) || !q.length) return;
    memcpy(b, RUN(r)->pos + q.location, (size_t)q.length * sizeof *b);
}
void CTRunGetAdvances(CTRunRef r, CFRange q, CGSize b[]) { if (!b || !run_sub_range(RUN(r), &q) || !q.length) return; memcpy(b, RUN(r)->adv + q.location, (size_t)q.length * sizeof *b); }
void CTRunGetStringIndices(CTRunRef r, CFRange q, CFIndex b[]) { if (!b || !run_sub_range(RUN(r), &q) || !q.length) return; memcpy(b, RUN(r)->idx + q.location, (size_t)q.length * sizeof *b); }
double CTRunGetTypographicBounds(CTRunRef r, CFRange q, CGFloat *a, CGFloat *d, CGFloat *lead) {
    _MWCTRun *x = RUN(r);
    if (!run_sub_range(x, &q)) { if (a) *a = 0; if (d) *d = 0; if (lead) *lead = 0; return 0; }
    if (a) *a = x->ascent;
    if (d) *d = x->descent;
    if (lead) *lead = 0;
    double w = 0; for (CFIndex k = 0; k < q.length; k++) w += x->adv[q.location + k].width;
    return w;
}
CGRect CTRunGetImageBounds(CTRunRef r, CGContextRef c, CFRange q) {
    _MWCTRun *x = RUN(r);
    if (!run_sub_range(x, &q) || !q.length) return CGRectNull;
    if (mw_bfont_enabled()) {
        MWCTInkExtent extent={0};
        add_run_ink(&extent,x,q.location,q.location+q.length,c?CGContextGetTextMatrix(c):CGAffineTransformIdentity,NO);
        return ink_rect(extent);
    }
    CGFloat w = 0; for (CFIndex k = 0; k < q.length; k++) w += x->adv[q.location + k].width;
    CGPoint p = c ? CGContextGetTextPosition(c) : CGPointZero;
    return CGRectMake(p.x + (q.length ? x->pos[q.location].x : x->x), p.y + x->baseline - x->descent, w, x->ascent + x->descent);
}
void CTRunDraw(CTRunRef r, CGContextRef c, CFRange q) {
    if (!c || !run_sub_range(RUN(r), &q) || !q.length) return;
    draw_run_slice(c, RUN(r), text_place(c, 0, 0), q.location, q.location+q.length, 0, 3);
}

/* ======================================================================= CTTypesetter */
CTTypesetterRef CTTypesetterCreateWithAttributedString(CFAttributedStringRef s) {
    _MWCTTypesetter *t = [[_MWCTTypesetter alloc] init];
    t->s = [(NSAttributedString *)s copy];
    return (CTTypesetterRef)t;
}
CTTypesetterRef CTTypesetterCreateWithAttributedStringAndOptions(CFAttributedStringRef s, CFDictionaryRef o) { return CTTypesetterCreateWithAttributedString(s); }
CTLineRef CTTypesetterCreateLineWithOffset(CTTypesetterRef t, CFRange r, double off) {
    if (!t) return NULL;
    CFIndex count = (CFIndex)[TS(t)->s length], length;
    /* The public typesetter contract is strict; do not clamp unlike the
     * existing internal framesetter convenience range. Zero means remainder. */
    if (!mw_ct_typesetter_slice(count, r.location, r.length, &length)) return NULL;
    return (CTLineRef)[make_line_at_offset(TS(t)->s, NSMakeRange((NSUInteger)r.location, (NSUInteger)length), off) retain];
}
CTLineRef CTTypesetterCreateLine(CTTypesetterRef t, CFRange r) { return CTTypesetterCreateLineWithOffset(t, r, 0); }
static CFIndex typesetter_break(CTTypesetterRef t, CFIndex start, double w, double off, BOOL cluster) {
    if (!t || start < 0 || start >= (CFIndex)[TS(t)->s length]) return 0;
    /* Preserve the existing width-minus-offset convention, but measure tab
     * stops using the same line position as CTTypesetterCreateLineWithOffset. */
    return suggest_break_at_offset(TS(t)->s, start, w - off, cluster, off);
}
CFIndex CTTypesetterSuggestLineBreak(CTTypesetterRef t, CFIndex start, double w) { return typesetter_break(t, start, w, 0, NO); }
CFIndex CTTypesetterSuggestLineBreakWithOffset(CTTypesetterRef t, CFIndex start, double w, double off) { return typesetter_break(t, start, w, off, NO); }
CFIndex CTTypesetterSuggestClusterBreak(CTTypesetterRef t, CFIndex start, double w) { return typesetter_break(t, start, w, 0, YES); }
CFIndex CTTypesetterSuggestClusterBreakWithOffset(CTTypesetterRef t, CFIndex start, double w, double off) { return typesetter_break(t, start, w, off, YES); }

/* ======================================================================= CTFramesetter, CTFrame */
CTFramesetterRef CTFramesetterCreateWithTypesetter(CTTypesetterRef t) {
    _MWCTFramesetter *f = [[_MWCTFramesetter alloc] init];
    f->ts = [(id)t retain];
    return (CTFramesetterRef)f;
}
CTFramesetterRef CTFramesetterCreateWithAttributedString(CFAttributedStringRef s) {
    CTTypesetterRef t = CTTypesetterCreateWithAttributedString(s);
    CTFramesetterRef f = CTFramesetterCreateWithTypesetter(t);
    CFRelease(t);
    return f;
}
CTTypesetterRef CTFramesetterGetTypesetter(CTFramesetterRef f) { return (CTTypesetterRef)((_MWCTFramesetter *)f)->ts; }
/* ponytail: the path's bounding box, not its shape */
CTFrameRef CTFramesetterCreateFrame(CTFramesetterRef fs, CFRange r, CGPathRef path, CFDictionaryRef attrs) {
    NSAttributedString *s = ((_MWCTFramesetter *)fs)->ts->s;
    CGRect box = path ? CGPathGetBoundingBox(path) : CGRectZero;
    _MWCTFrame *f = [[_MWCTFrame alloc] init];
    NSRange nr = full(r, [s length]);
    NSUInteger end = nr.location;
    f->lines = nr.length && mw_ct_has_frame_space(box.size.width,box.size.height)
        ? [lay_out(s,nr,box.size.width,box.size.height,&f->origins,&end,NULL,YES) retain] : [[NSArray alloc] init];
    f->range = CFRangeMake((CFIndex)nr.location, (CFIndex)nr.length);
    f->visible = CFRangeMake((CFIndex)nr.location, (CFIndex)(end - nr.location));
    f->path = CGPathRetain(path); f->attrs = [(NSDictionary *)attrs copy];
    return (CTFrameRef)f;
}
CGSize CTFramesetterSuggestFrameSizeWithConstraints(CTFramesetterRef fs, CFRange r, CFDictionaryRef attrs, CGSize cons, CFRange *fit) {
    if(fit)*fit=CFRangeMake(0,0);
    if(!fs)return CGSizeZero;
    NSAttributedString *s=((_MWCTFramesetter *)fs)->ts->s;
    CFIndex length;
    if(!mw_ct_typesetter_slice((CFIndex)[s length],r.location,r.length,&length))return CGSizeZero;
    if(fit)*fit=CFRangeMake(r.location,0);
    if(!length||!mw_ct_has_frame_space(cons.width,cons.height))return CGSizeZero;
    NSRange nr=NSMakeRange((NSUInteger)r.location,(NSUInteger)length);
    /* CGFLOAT_MAX (and positive infinity) has no bound. A finite
     * constraint, even zero or a small fraction, is not unbounded. */
    CGFloat w=cons.width>=CGFLOAT_MAX ? CGFLOAT_MAX : cons.width;
    CGFloat h=cons.height>=CGFLOAT_MAX ? 0 : cons.height;
    NSUInteger end=nr.location; MWCTFrameMeasure measured={0};
    lay_out(s,nr,w,h,NULL,&end,&measured,YES);
    if(fit)*fit=CFRangeMake(r.location,(CFIndex)(end-nr.location));
    return CGSizeMake(mw_ct_measured_dimension(measured.width,cons.width),
                       mw_ct_measured_dimension(measured.height,cons.height));
}
#define FRAME(f) ((_MWCTFrame *)(f))
CFRange CTFrameGetStringRange(CTFrameRef f) { return FRAME(f)->range; }
CFRange CTFrameGetVisibleStringRange(CTFrameRef f) { return FRAME(f)->visible; }
CGPathRef CTFrameGetPath(CTFrameRef f) { return FRAME(f)->path; }
CFDictionaryRef CTFrameGetFrameAttributes(CTFrameRef f) { return (CFDictionaryRef)FRAME(f)->attrs; }
CFArrayRef CTFrameGetLines(CTFrameRef f) { return (CFArrayRef)FRAME(f)->lines; }
void CTFrameGetLineOrigins(CTFrameRef f, CFRange r, CGPoint o[]) {
    CFIndex length;
    if(!f||!o||!mw_ct_typesetter_slice((CFIndex)[FRAME(f)->lines count],r.location,r.length,&length)||!length)return;
    memcpy(o,FRAME(f)->origins+r.location,(NSUInteger)length*sizeof *o);
}
void CTFrameDraw(CTFrameRef f, CGContextRef c) {
    if (!c) return;
    CGRect box = FRAME(f)->path ? CGPathGetBoundingBox(FRAME(f)->path) : CGRectZero;
    CGAffineTransform tm = CGContextGetTextMatrix(c);
    for (NSUInteger k = 0; k < [FRAME(f)->lines count]; k++) {
        CGPoint o = FRAME(f)->origins[k];
        CGAffineTransform place = tm; place.tx = box.origin.x + o.x; place.ty = box.origin.y + o.y;
        draw_line_runs(c, FRAME(f)->lines[k], place, CFRangeMake(0, 0));
    }
}

/* ======================================================================= text in views: NSAttributedString drawing, NSTextView
 * A layout is the lines of a string wrapped at a width, with their baselines measured down from the top. */
@implementation _MWTextLayout
- (void)dealloc { [lines release]; free(base); free(x); [super dealloc]; }
@end
_MWTextLayout *mw_text_layout(NSAttributedString *s, CGFloat width) {
    _MWTextLayout *t = [[[_MWTextLayout alloc] init] autorelease];
    CGPoint *o = NULL;
    NSArray *lines = lay_out(s, NSMakeRange(0, [s length]), width > 0 ? width : 1e7, 0, &o, NULL, NULL, NO);
    t->lines = [lines retain]; t->length = [s length];
    t->base = malloc((lines.count + 1) * sizeof *t->base); t->x = malloc((lines.count + 1) * sizeof *t->x);
    CGFloat top = lines.count ? o[0].y + ((_MWCTLine *)lines[0])->ascent : 0;
    for (NSUInteger k = 0; k < lines.count; k++) { t->base[k] = top - o[k].y; t->x[k] = o[k].x; }
    t->height = top;
    t->trailing_newline = [s length] && is_newline([s.string characterAtIndex:[s length] - 1]);
    if (t->trailing_newline && lines.count) {   /* the empty line after a final line break */
        _MWCTLine *last = [lines lastObject];
        t->height += last->ascent + last->descent;
    }
    free(o);
    return t;
}
/* Only complete lines are allocated in the existing rectangular,
 * single-container LTR model. Unallocated glyphs remain in the storage. */
_MWTextLayout *mw_text_layout_allocated(NSAttributedString *s,CGFloat width,CGFloat h,NSUInteger maximum){
    _MWTextLayout *t=mw_text_layout(s,width);NSUInteger count=t->lines.count,k=0,end=0;
    CGFloat bottom=0;
    for(;k<count;k++){
        _MWCTLine *l=LINE(t->lines[k]);CGFloat next=t->base[k]+l->descent+l->leading;
        if(!mw_tk_allocate_line(k,maximum,next,h))break;
        bottom=fmax(bottom,next);end=(NSUInteger)(l->range.location+l->range.length);
    }
    if(k<count){
        NSArray *prefix=[[t->lines subarrayWithRange:NSMakeRange(0,k)] retain];[t->lines release];t->lines=prefix;
        t->length=MIN(t->length,end);t->height=bottom;t->trailing_newline=NO;
    }else if(t->trailing_newline && (!mw_tk_allocate_line(k,maximum,t->height,h))){
        t->trailing_newline=NO;t->height=bottom;
    }
    return t;
}
NSRect mw_text_layout_used_rect(_MWTextLayout *t,CGFloat pad,CGFloat w,CGFloat h){
    if(!t||!t->length||!t->lines.count)return NSZeroRect;
    CGFloat right=0,bottom=0;
    for(NSUInteger k=0;k<t->lines.count;k++){
        _MWCTLine *l=LINE(t->lines[k]);
        right=fmax(right,t->x[k]+fmax(0,l->width-l->trailing)+2*pad);
        bottom=fmax(bottom,t->base[k]+l->descent+l->leading);
    }
    return NSMakeRect(0,0,w>0?fmin(w,right):right,h>0?fmin(h,bottom):bottom);
}
static void layout_draw(_MWTextLayout *t, CGContextRef c, NSPoint at, BOOL flipped, CGFloat clip_h) {
    for (NSUInteger k = 0; k < t->lines.count; k++) {
        _MWCTLine *l = t->lines[k];
        if (clip_h > 0 && t->base[k] - l->ascent > clip_h + 0.5) break;
        CGAffineTransform place = flipped ? CGAffineTransformMake(1, 0, 0, -1, at.x + t->x[k], at.y + t->base[k])
                                          : CGAffineTransformMake(1, 0, 0, 1, at.x + t->x[k], at.y - t->base[k]);
        draw_line_runs(c, l, place, CFRangeMake(0, 0));
    }
}
/* at: the top-left of the text (flipped views) or its top-left in y-up coordinates */
void mw_text_layout_draw(_MWTextLayout *t, NSPoint at) {
    CGContextRef c = mw_cg();
    if (c) layout_draw(t, c, at, [[NSGraphicsContext currentContext] isFlipped], 0);
}
static NSUInteger line_of(_MWTextLayout *t, NSUInteger i) {
    for (NSUInteger k = 0; k < t->lines.count; k++) {
        CFRange r = ((_MWCTLine *)t->lines[k])->range;
        if ((CFIndex)i < r.location + r.length || k + 1 == t->lines.count) return k;
    }
    return 0;
}
/* the caret before character i: x, the top of its line and the line's height, from the top-left of the text */
NSRect mw_text_caret(_MWTextLayout *t, NSUInteger i, NSFont *empty) {
    if (!t->lines.count || (i >= t->length && t->trailing_newline)) {
        CGFloat a, d; mw_font_metrics(empty ? empty : [NSFont systemFontOfSize:12], &a, &d);
        _MWCTLine *last = [t->lines lastObject];
        CGFloat y = last ? t->base[t->lines.count - 1] + last->descent : 0;
        if (last) { a = last->ascent; d = last->descent; }
        return NSMakeRect(0, y, 1, a + d);
    }
    NSUInteger k = line_of(t, i);
    _MWCTLine *l = t->lines[k];
    CGFloat x = t->x[k] + CTLineGetOffsetForStringIndex((CTLineRef)l, (CFIndex)i, NULL);
    /* at a soft line break the caret goes to the start of the next line */
    return NSMakeRect(x, t->base[k] - l->ascent, 1, l->ascent + l->descent);
}
/* the character index nearest p (from the top-left of the text) */
NSUInteger mw_text_index(_MWTextLayout *t, NSPoint p) {
    if (!t->lines.count) return 0;
    NSUInteger k = 0;
    while (k + 1 < t->lines.count && p.y > t->base[k] + ((_MWCTLine *)t->lines[k])->descent) k++;
    if (t->trailing_newline && k + 1 == t->lines.count && p.y > t->base[k] + ((_MWCTLine *)t->lines[k])->descent) return t->length;
    _MWCTLine *l = t->lines[k];
    CFIndex i = CTLineGetStringIndexForPosition((CTLineRef)l, CGPointMake(p.x - t->x[k], 0));
    CFIndex end = l->range.location + l->range.length;   /* not past the line's own break */
    if (i >= end && end > l->range.location && k + 1 < t->lines.count) i = end - 1;
    return (NSUInteger)i;
}
/* the index on the line above (dir -1) or below (+1) nearest the same x; NSNotFound past the first or last */
NSUInteger mw_text_vertical(_MWTextLayout *t, NSUInteger i, int dir, NSFont *f) {
    NSRect c = mw_text_caret(t, i, f);
    CGFloat y = dir < 0 ? c.origin.y - 1 : NSMaxY(c) + 1;
    if (y < 0) return NSNotFound;
    if (y > t->height) return NSNotFound;
    return mw_text_index(t, NSMakePoint(c.origin.x, y));
}
/* rectangles covering the characters of r, line by line, from the top-left of the text */
NSArray *mw_text_rects(_MWTextLayout *t, NSRange r) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSUInteger k = 0; k < t->lines.count; k++) {
        _MWCTLine *l = t->lines[k];
        NSRange lr = NSMakeRange((NSUInteger)l->range.location, (NSUInteger)l->range.length), q = NSIntersectionRange(lr, r);
        if (!q.length) continue;
        CGFloat a = CTLineGetOffsetForStringIndex((CTLineRef)l, (CFIndex)q.location, NULL), b = CTLineGetOffsetForStringIndex((CTLineRef)l, (CFIndex)NSMaxRange(q), NULL);
        [out addObject:[NSValue valueWithRect:NSMakeRect(t->x[k] + a, t->base[k] - l->ascent, fmax(b - a, 4), l->ascent + l->descent)]];
    }
    return out;
}
/* TextKit uses the same UTF-16 glyph-slot model as CoreText above.
 * Return an enclosing rect limited to selected slots, not the whole text.
 * Include the actual bundled outline overhang and rendered decorations. */

/* Compute the same bounds for direct range queries and inverse viewport
 * queries, including attached images, bundled outline ink and decorations. */
static MWTKBounds tk_run_bounds(_MWCTRun *run,CFIndex first,CFIndex end,CGFloat left,CGFloat base){
    MWTKBounds b={0};
    CGFloat x=run->pos[first].x,right=end<run->n?run->pos[end].x:run->x+run->width;
    CGFloat w=mw_ct_run_slice_width(x,right);
    mw_tk_include(&b,left+x,base-run->baseline-run->ascent,w,run->ascent+run->descent);
    if(mw_bfont_enabled()){
        MWCTInkExtent ink={0};
        add_run_ink(&ink,run,first,end,CGAffineTransformMake(1,0,0,-1,left,base),NO);
        if(ink.hasInk)mw_tk_include(&b,ink.minX,ink.minY,ink.maxX-ink.minX,ink.maxY-ink.minY);
    }
    int styles[]={[run->attrs[NSUnderlineStyleAttributeName] intValue],[run->attrs[kStrikeNS] intValue]};
    for(int i=0;i<2;i++){
        int s=styles[i]&0xff;if(!s)continue;
        CGFloat th=s==kCTUnderlineStyleThick?2:1,y=i?run->ascent*0.3:-fmax(1,run->descent*0.4);
        CGFloat top=base-run->baseline-y-th/2;
        mw_tk_include(&b,left+x,top,w,th+(s==kCTUnderlineStyleDouble?2:0));
    }
    return b;
}
NSRect mw_text_glyph_range_bounds(_MWTextLayout *t,NSRange r,CGFloat padding){
    MWTKRange q=mw_tk_clip((MWTKRange){r.location,r.length},t->length);
    if(!q.length)return NSZeroRect;
    MWTKBounds b={0};
    for(NSUInteger k=0;k<t->lines.count;k++){
        _MWCTLine *line=t->lines[k];CGFloat left=padding+t->x[k],base=t->base[k];
        for(_MWCTRun *run in line->runs){
            CFIndex first=(CFIndex)MAX(q.location,(NSUInteger)run->range.location)-run->range.location;
            CFIndex end=(CFIndex)MIN(q.location+q.length,(NSUInteger)(run->range.location+run->n))-run->range.location;
            if(first>=end||first>=run->n||end<=0)continue;
            if(run_pair_continuation(run,first))first--;
            if(end<run->n&&run_pair_continuation(run,end))end++;
            MWTKBounds slice=tk_run_bounds(run,first,end,left,base);
            if(slice.valid)mw_tk_include(&b,slice.minx,slice.miny,slice.maxx-slice.minx,slice.maxy-slice.miny);
        }
    }
    return b.valid?NSMakeRect(b.minx,b.miny,b.maxx-b.minx,b.maxy-b.miny):NSZeroRect;
}
NSRange mw_text_glyph_range_in_viewport(_MWTextLayout *t,NSRect viewport,CGFloat padding){
    if(!t||!t->length||NSIsEmptyRect(viewport))return NSMakeRange(0,0);
    MWTKRangeHull hull={0};
    MWTKRect v={viewport.origin.x,viewport.origin.y,viewport.size.width,viewport.size.height};
    for(NSUInteger k=0;k<t->lines.count;k++){
        _MWCTLine *line=t->lines[k];CGFloat left=padding+t->x[k],base=t->base[k];
        for(_MWCTRun *run in line->runs)for(CFIndex i=0;i<run->n;){
            CFIndex end=i+1;if(end<run->n&&run_pair_continuation(run,end))end++;
            MWTKRange q=mw_tk_clip((MWTKRange){(NSUInteger)(run->range.location+i),(NSUInteger)(end-i)},t->length);
            if(q.length)mw_tk_viewport_add(&hull,tk_run_bounds(run,i,end,left,base),v,q);
            i=end;
        }
    }
    return hull.valid?NSMakeRange(hull.lo,hull.hi-hull.lo):NSMakeRange(0,0);
}
/* Read-only inverse geometry, not event handling. Use the same positioned
 * line/run glyph advances as the renderer; return a fractional advance
 * rather than CTLine's nearest insertion-character result. */
NSUInteger mw_text_glyph_at(_MWTextLayout *t,NSPoint p,double *fraction){
    if(fraction)*fraction=0;
    if(!t->lines.count||!t->length||!isfinite(p.x)||!isfinite(p.y))return 0;
    NSUInteger k=0;
    while(k+1<t->lines.count&&p.y>t->base[k]+LINE(t->lines[k])->descent)k++;
    _MWCTLine *l=LINE(t->lines[k]);MWTKHit hit={0};
    for(_MWCTRun *run in l->runs)for(CFIndex n=0;n<run->n;n++){
        if(run_pair_continuation(run,n))continue;
        mw_tk_hit_span(&hit,(NSUInteger)run->idx[n],p.x,t->x[k]+run->pos[n].x,run->adv[n].width);
    }
    if(hit.valid){if(fraction)*fraction=hit.fraction;return hit.index;}
    return MIN((NSUInteger)l->range.location,t->length-1);
}
/* Single rectangular-container TextKit queries use the existing
 * positioned lines, including paragraph alignment and line padding. */
BOOL mw_text_line_fragment(_MWTextLayout *t,NSUInteger idx,CGFloat width,CGFloat padding,
                           NSRange *range,NSRect *fragment,NSRect *used,NSPoint *location){
    if(range)*range=NSMakeRange(NSNotFound,0);
    if(fragment)*fragment=NSZeroRect;if(used)*used=NSZeroRect;if(location)*location=NSZeroPoint;
    if(idx>=t->length)return NO;
    for(NSUInteger k=0;k<t->lines.count;k++){
        _MWCTLine *l=LINE(t->lines[k]);
        NSRange lr=NSMakeRange((NSUInteger)l->range.location,(NSUInteger)l->range.length);
        if(!NSLocationInRange(idx,lr))continue;
        if(range)*range=lr;
        MWTKRect f=mw_tk_fragment(width,t->x[k],t->base[k],l->ascent,l->descent,l->leading,l->width,l->trailing,padding,0);
        MWTKRect u=mw_tk_fragment(width,t->x[k],t->base[k],l->ascent,l->descent,l->leading,l->width,l->trailing,padding,1);
        if(fragment)*fragment=NSMakeRect(f.x,f.y,f.w,f.h);if(used)*used=NSMakeRect(u.x,u.y,u.w,u.h);
        if(location){
            CGFloat x=CTLineGetOffsetForStringIndex((CTLineRef)l,(CFIndex)idx,NULL),dy=0;
            for(_MWCTRun *run in l->runs)if(idx>=(NSUInteger)run->range.location && idx-(NSUInteger)run->range.location<(NSUInteger)run->n){
                CFIndex j=(CFIndex)idx-run->range.location;
                if(run_pair_continuation(run,j))j--;
                x=run->pos[j].x;dy=run->pos[j].y;break;
            }
            *location=NSMakePoint(padding+t->x[k]+x,l->ascent-dy);
        }
        return YES;
    }
    return NO;
}
/* Separate foreground and background passes use the same range clipping,
 * original glyph positions and line origins as the existing renderer. */
void mw_text_layout_draw_range(_MWTextLayout *t,NSRange r,NSPoint at,BOOL background){
    CGContextRef c=mw_cg();
    MWTKRange wanted=mw_tk_clip((MWTKRange){r.location,r.length},t->length);
    if(!c||!wanted.length)return;
    BOOL flipped=[[NSGraphicsContext currentContext] isFlipped];
    CGContextSaveGState(c);
    for(NSUInteger k=0;k<t->lines.count;k++){
        _MWCTLine *l=LINE(t->lines[k]);
        CGAffineTransform place=flipped?CGAffineTransformMake(1,0,0,-1,at.x+t->x[k],at.y+t->base[k])
                                          :CGAffineTransformMake(1,0,0,1,at.x+t->x[k],at.y-t->base[k]);
        for(_MWCTRun *run in l->runs){
            MWTKRange q=mw_tk_intersect(wanted,(MWTKRange){(NSUInteger)run->range.location,(NSUInteger)run->n},t->length);
            if(!q.length)continue;
            CFIndex first=(CFIndex)q.location-run->range.location,end=first+(CFIndex)q.length;
            if(run_pair_continuation(run,first))first--;
            if(end<run->n&&run_pair_continuation(run,end))end++;
            draw_run_slice(c,run,place,first,end,run==[l->runs lastObject]?l->trailing:0,background?1:2);
        }
    }
    CGContextRestoreGState(c);
}
/* Ordinary NSStringDrawingOptions share this layout for measurements
 * and rendering. Without line-fragment origin, render first line only
 * from its baseline; with it, use top-left and bounded line widths.
 * Nonzero height constrains only multiline rendering, not size reporting. */
static CGFloat drawing_extra_leading(_MWCTLine *l,BOOL include){
    CGFloat leading=0;for(_MWCTRun *r in l->runs)leading=fmax(leading,CTFontGetLeading((CTFontRef)r->font));
    return mw_tk_include_line_leading(leading,l->leading,include);
}
static NSUInteger drawing_visible_count(_MWTextLayout *t,CGFloat height,BOOL leading){
    if(height<=0)return t->lines.count;
    CGFloat extra=0;NSUInteger visible=0;
    for(NSUInteger k=0;k<t->lines.count;k++){
        _MWCTLine *l=LINE(t->lines[k]);CGFloat add=drawing_extra_leading(l,leading);
        if(!mw_tk_line_fits(t->base[k]+l->descent+l->leading+extra+add,height))break;
        visible++;extra+=add;
    }
    /* A clipped first line is possible in a tiny positive-height rect. */
    return visible?visible:MIN((NSUInteger)1,t->lines.count);
}
static BOOL drawing_truncates(NSAttributedString *text,_MWTextLayout *t,NSSize size,NSStringDrawingOptions opts,BOOL leading,NSUInteger *limit){
    *limit=t->lines.count;
    if(!mw_tk_truncate_enabled((opts&NSStringDrawingUsesLineFragmentOrigin)!=0,
        (opts&NSStringDrawingTruncatesLastVisibleLine)!=0,YES,size.width,size.height))return NO;
    NSUInteger visible=drawing_visible_count(t,size.height,leading);
    if(!visible||visible>=t->lines.count)return NO;
    _MWCTLine *last=LINE(t->lines[visible-1]);NSParagraphStyle *p=para_at(text,(NSUInteger)last->range.location);
    if(p.lineBreakMode!=NSLineBreakByWordWrapping&&p.lineBreakMode!=NSLineBreakByCharWrapping)return NO;
    *limit=visible;return YES;
}
static _MWCTLine *drawing_ellipsis(NSAttributedString *text,_MWCTLine *line,CGFloat fullWidth,CGFloat *x){
    NSUInteger start=(NSUInteger)line->range.location,n=(NSUInteger)line->range.length;
    n=MIN(n,text.length-start);NSString *str=text.string;
    while(n){unichar c=[str characterAtIndex:start+n-1];if(!is_newline(c)&&c!=' '&&c!='	')break;n--;}
    NSParagraphStyle *p=para_at(text,start);BOOL first=start==0||is_newline([str characterAtIndex:start-1]);
    CGFloat indent=first?p.firstLineHeadIndent:p.headIndent,right=p.tailIndent>0?p.tailIndent:fullWidth+p.tailIndent;
    CGFloat available=fmax(0,right-indent);
    if(available<=0)return nil;
    NSMutableDictionary *attrs=[[[text attributesAtIndex:MIN(text.length-1,start+(n?n-1:0)) effectiveRange:NULL] mutableCopy] autorelease];
    [attrs removeObjectForKey:NSAttachmentAttributeName];
    NSAttributedString *token=[[[NSAttributedString alloc]initWithString:@"…" attributes:attrs] autorelease];
    NSMutableAttributedString *candidate=[[[NSMutableAttributedString alloc]initWithAttributedString:[text attributedSubstringFromRange:NSMakeRange(start,n)]] autorelease];
    [candidate appendAttributedString:token];
    _MWCTLine *l=make_line(candidate,NSMakeRange(0,candidate.length));
    if(l->width-l->trailing>available){
        _MWCTLine *tok=make_line(token,NSMakeRange(0,token.length));
        l=truncated_line(l,available,kCTLineTruncationEnd,tok,candidate);
    }
    if(l)*x=indent+flush_offset(l,flush_factor(p.alignment),available);
    return l;
}
NSRect mw_text_drawing_bounds(NSAttributedString *text,NSSize size,NSStringDrawingOptions options){
    if(!text.length)return NSZeroRect;
    BOOL multi=(options&NSStringDrawingUsesLineFragmentOrigin)!=0,leading=(options&NSStringDrawingUsesFontLeading)!=0;
    _MWTextLayout *t=mw_text_layout(text,multi?size.width:0);
    if(!t->lines.count)return NSZeroRect;
    if(!multi){
        _MWCTLine *l=LINE(t->lines[0]);
        MWTKDrawing b=mw_tk_drawing_single(l->width,l->ascent,l->descent,drawing_extra_leading(l,leading),size.width,leading);
        return NSMakeRect(0,b.y,b.width,b.height);
    }
    CGFloat w=0,h=0,extra=0;NSUInteger limit=0;
    BOOL truncate=drawing_truncates(text,t,size,options,leading,&limit);
    for(NSUInteger k=0;k<limit;k++){
        _MWCTLine *l=LINE(t->lines[k]);CGFloat x=t->x[k],base=t->base[k];
        if(truncate&&k+1==limit)l=drawing_ellipsis(text,l,size.width,&x);
        if(!l)continue;
        extra+=drawing_extra_leading(l,leading);
        w=fmax(w,x+l->width-l->trailing);h=fmax(h,base+l->descent+l->leading+extra);
    }
    return NSMakeRect(0,0,w,h);
}
void mw_text_drawing_render(NSAttributedString *text,NSRect rect,NSStringDrawingOptions options){
    CGContextRef c=mw_cg();if(!c||!text.length)return;
    BOOL multi=(options&NSStringDrawingUsesLineFragmentOrigin)!=0,leading=(options&NSStringDrawingUsesFontLeading)!=0;
    BOOL flipped=[[NSGraphicsContext currentContext] isFlipped];
    _MWTextLayout *t=mw_text_layout(text,multi?rect.size.width:0);
    CGContextSaveGState(c);
    /* Positive width/height constrain the advertised rendering rectangle.
     * For baseline drawing the height is intentionally ignored. */
    if(rect.size.width>0||(multi&&rect.size.height>0)){
        CGRect clip=CGContextGetClipBoundingBox(c);
        if(rect.size.width>0){clip.origin.x=rect.origin.x;clip.size.width=rect.size.width;}
        if(multi&&rect.size.height>0){clip.origin.y=flipped?rect.origin.y:rect.origin.y-rect.size.height;clip.size.height=rect.size.height;}
        CGContextClipToRect(c,clip);
    }
    CGFloat extra=0;NSUInteger limit=0;
    BOOL truncate=drawing_truncates(text,t,rect.size,options,leading,&limit);
    for(NSUInteger k=0;k<limit;k++){
        _MWCTLine *l=LINE(t->lines[k]);if(!multi&&k)break;
        CGFloat down=multi?t->base[k]+extra:0,lineX=multi?t->x[k]:0;
        if(multi&&rect.size.height>0&&down-l->ascent>=rect.size.height)break;
        if(truncate&&k+1==limit)l=drawing_ellipsis(text,l,rect.size.width,&lineX);
        if(!l)continue;
        CGFloat x=rect.origin.x+lineX,y=rect.origin.y+(flipped?down:-down);
        draw_line_runs(c,l,flipped?CGAffineTransformMake(1,0,0,-1,x,y):CGAffineTransformMake(1,0,0,1,x,y),CFRangeMake(0,0));
        extra+=drawing_extra_leading(l,leading);
    }
    CGContextRestoreGState(c);
}
NSSize mw_attr_size(NSAttributedString *s, CGFloat maxw) {
    _MWTextLayout *t = mw_text_layout(s, maxw);
    CGFloat w = 0;
    for (NSUInteger k = 0; k < t->lines.count; k++) { _MWCTLine *l = t->lines[k]; w = fmax(w, t->x[k] + l->width - l->trailing); }
    _MWCTLine *last = [t->lines lastObject];
    return NSMakeSize(ceil(w), ceil(last ? t->base[t->lines.count - 1] + last->descent + last->leading : 0));
}
/* lines from the top of r down (in flipped views from its top-left, in others from its top too) */
void mw_attr_draw(NSAttributedString *s, NSRect r, BOOL wrap) {
    CGContextRef c = mw_cg();
    if (!c || ![s length]) return;
    BOOL flipped = [[NSGraphicsContext currentContext] isFlipped];
    _MWTextLayout *t = mw_text_layout(s, wrap && r.size.width > 0 ? r.size.width : 0);
    layout_draw(t, c, NSMakePoint(r.origin.x, flipped ? r.origin.y : NSMaxY(r)), flipped, r.size.height);
}

/* ======================================================================= more of CTFont, descriptors, collections */
CTFontRef CTFontCreateWithNameAndOptions(CFStringRef n, CGFloat size, const CGAffineTransform *m, CFOptionFlags o) { return CTFontCreateWithName(n, size, m); }
static NSString *font_family(NSString *name);
static NSFont *logical_font_with_traits(NSString *family, NSFont *original, CGFloat size, CTFontSymbolicTraits traits) {
    if (![family length]) return nil;
    NSArray *names = (NSArray *)CTFontManagerCopyAvailablePostScriptNames();
    NSMutableArray *candidates = [NSMutableArray array];
    /* Only actual advertised logical faces or the established standard UI
     * font factories can satisfy an exact logical trait request. */
    for (NSString *name in names) {
        NSString *fam = font_family(name);
        if (fam && [fam caseInsensitiveCompare:family] == NSOrderedSame) {
            NSFont *font = [NSFont fontWithName:name size:size];
            if ([font.fontName isEqualToString:name]) [candidates addObject:font];
        }
    }
    [names release];
    if ([family caseInsensitiveCompare:@".AppleSystemUIFont"] == NSOrderedSame) {
        [candidates addObjectsFromArray:@[[NSFont systemFontOfSize:size],
            [NSFont boldSystemFontOfSize:size],
            [NSFont monospacedSystemFontOfSize:size weight:NSFontWeightRegular],
            [NSFont monospacedSystemFontOfSize:size weight:NSFontWeightBold]]];
        /* The system factory accepts logical weights beyond the named
         * regular/bold faces. Preserve a same-family weighted source if
         * its exact trait mask is requested. */
        if (CTFontGetSymbolicTraits((CTFontRef)original) == traits) {
            if ([original.fontName isEqualToString:@".AppleSystemUIFont"])
                [candidates insertObject:[NSFont systemFontOfSize:size weight:original.weight] atIndex:0];
            if ([original.fontName isEqualToString:@".AppleSystemUIFontMonospaced"])
                [candidates insertObject:[NSFont monospacedSystemFontOfSize:size weight:original.weight] atIndex:0];
        }
    }
    NSFont *preferred = nil;
    for (NSFont *font in candidates) {
        if (!mw_ct_font_symbolic_match(CTFontGetSymbolicTraits((CTFontRef)font), traits, true)) continue;
        if ([font.fontName isEqualToString:original.fontName]) return font;
        if (!preferred) preferred = font;
    }
    return preferred;
}
CTFontRef CTFontCreateCopyWithSymbolicTraits(CTFontRef f, CGFloat size, const CGAffineTransform *m, CTFontSymbolicTraits v, CTFontSymbolicTraits mask) {
    if (!f) return NULL;
    NSFont *nf = (NSFont *)f;
    CTFontSymbolicTraits t = mw_ct_font_requested_traits(CTFontGetSymbolicTraits(f), v, mask);
    return (CTFontRef)[logical_font_with_traits(font_family(nf.fontName), nf, size > 0 ? size : nf.pointSize, t) retain];
}
CTFontRef CTFontCreateCopyWithFamily(CTFontRef f, CGFloat size, const CGAffineTransform *m, CFStringRef family) {
    if (!f || !family) return NULL;
    NSFont *nf = (NSFont *)f;
    return (CTFontRef)[logical_font_with_traits((NSString *)family, nf, size > 0 ? size : nf.pointSize, CTFontGetSymbolicTraits(f)) retain];
}
CTFontDescriptorRef CTFontCopyFontDescriptor(CTFontRef f) { return (CTFontDescriptorRef)[[(NSFont *)f fontDescriptor] retain]; }
CTFontRef CTFontCreateForStringWithLanguage(CTFontRef f, CFStringRef s, CFRange range, CFStringRef language) {
    /* Scion delegates script shaping and fallback to the Windows renderer. */
    if (!f || !s || range.location < 0 || range.length < 0) return NULL;
    CFIndex length = (CFIndex)[(NSString *)s length];
    if (range.location > length || range.length > length - range.location) return NULL;
    return CTFontCreateForString(f, s, range);
}
static NSString *font_family(NSString *name) {
    /* Standard UI variants belong to the same logical family. */
    if ([name hasPrefix:@".AppleSystemUIFont"]) return @".AppleSystemUIFont";
    return [[name componentsSeparatedByString:@"-"] firstObject];
}
static NSString *font_face(NSString *name) {
    if (![name length]) return nil;
    NSArray *parts = [name componentsSeparatedByString:@"-"];
    if (parts.count > 1) return parts.lastObject;
    return [name isEqualToString:@".AppleSystemUIFontBold"] ? @"Bold" : @"Regular";
}
CGAffineTransform CTFontGetMatrix(CTFontRef f) { return CGAffineTransformIdentity; }
CTFontSymbolicTraits CTFontGetSymbolicTraits(CTFontRef f) {
    NSFont *nf = (NSFont *)f; NSString *n = nf.fontName;
    CTFontSymbolicTraits t = nf.isFixedPitch ? kCTFontTraitMonoSpace : 0;
    if (nf.weight >= 0.3 || [n rangeOfString:@"Bold"].location != NSNotFound || [n rangeOfString:@"Black"].location != NSNotFound || [n rangeOfString:@"Heavy"].location != NSNotFound) t |= kCTFontTraitBold;
    if ([n rangeOfString:@"Italic"].location != NSNotFound || [n rangeOfString:@"Oblique"].location != NSNotFound) t |= kCTFontTraitItalic;
    if ([n hasPrefix:@".AppleSystemUIFont"]) t |= kCTFontTraitUIOptimized;
    return t;
}
CFDictionaryRef CTFontCopyTraits(CTFontRef f) {
    CTFontSymbolicTraits t = CTFontGetSymbolicTraits(f);
    return (CFDictionaryRef)[@{(id)kCTFontSymbolicTrait: @(t), (id)kCTFontWeightTrait: @((t & kCTFontTraitBold) ? 0.4 : ((NSFont *)f).weight),
                               (id)kCTFontWidthTrait: @0, (id)kCTFontSlantTrait: @((t & kCTFontTraitItalic) ? 0.07 : 0)} copy];
}
CFTypeRef CTFontCopyAttribute(CTFontRef f, CFStringRef k) {
    if (!f || !k) return NULL;
    NSFont *nf = (NSFont *)f; NSString *key = (NSString *)k;
    id v = [key isEqualToString:(id)kCTFontNameAttribute] ? nf.fontName : [key isEqualToString:(id)kCTFontFamilyNameAttribute] ? font_family(nf.fontName)
         : [key isEqualToString:(id)kCTFontStyleNameAttribute] ? font_face(nf.fontName)
         : [key isEqualToString:(id)kCTFontDisplayNameAttribute] ? nf.displayName : [key isEqualToString:(id)kCTFontSizeAttribute] ? @(nf.pointSize)
         : [key isEqualToString:(id)kCTFontTraitsAttribute] ? [(id)CTFontCopyTraits(f) autorelease] : [nf.fontDescriptor objectForKey:key];
    return [v retain];
}
/* Keep guest logical family/face identity for existing name queries. The
 * backing immutable bundled face supplies its own license and metadata, not
 * guessed metadata for the macOS face whose name is being mapped. */
static int font_metadata_id(CFStringRef key) {
    const CFStringRef names[]={kCTFontCopyrightNameKey,kCTFontVersionNameKey,kCTFontTrademarkNameKey,
        kCTFontManufacturerNameKey,kCTFontDesignerNameKey,kCTFontDescriptionNameKey,kCTFontVendorURLNameKey,
        kCTFontDesignerURLNameKey,kCTFontLicenseNameKey,kCTFontLicenseURLNameKey};
    const int ids[]={0,5,7,8,9,10,11,12,13,14};
    for(size_t i=0;i<sizeof ids/sizeof ids[0];i++)if(CFEqual(key,names[i]))return ids[i];
    return -1;
}
static CFStringRef font_backing_metadata(NSFont *f,int nameID,BOOL localized,CFStringRef *language) {
    if(!mw_bfont_enabled())return NULL;
    CFDataRef table=mw_bfont_table(f,0x6e616d65u);
    if(!table)return NULL;
    NSData *data=(NSData *)table;
    const unsigned char *bytes=data.bytes;
    MWCTNameSlice slice;CFStringRef name=NULL;
    if(mw_ct_name_slice(bytes,data.length,(uint16_t)nameID,localized,&slice)) {
        name=CFStringCreateWithBytes(kCFAllocatorDefault,bytes+slice.offset,
            (CFIndex)slice.length,kCFStringEncodingUTF16BE,false);
        if(name&&language&&slice.englishUS)*language=(CFStringRef)CFRetain(CFSTR("en-US"));
    }
    CFRelease(table);return name;
}
CFStringRef CTFontCopyName(CTFontRef f, CFStringRef k) {
    if (!f || !k) return NULL;
    NSFont *nf = (NSFont *)f; NSString *key = (NSString *)k;
    int metadata=font_metadata_id(k);
    if(metadata>=0)return font_backing_metadata(nf,metadata,NO,NULL);
    id v = [key isEqualToString:(id)kCTFontPostScriptNameKey] || [key isEqualToString:(id)kCTFontUniqueNameKey] ? nf.fontName
         : [key isEqualToString:(id)kCTFontFamilyNameKey] ? font_family(nf.fontName) : [key isEqualToString:(id)kCTFontFullNameKey] ? nf.displayName
         : [key isEqualToString:(id)kCTFontStyleNameKey] || [key isEqualToString:(id)kCTFontSubFamilyNameKey] ? font_face(nf.fontName) : nil;
    return (CFStringRef)[v copy];
}
CFStringRef CTFontCopyLocalizedName(CTFontRef f, CFStringRef key, CFStringRef *language) {
    if(language)*language=NULL;
    if(!f||!key)return NULL;
    int metadata=font_metadata_id(key);
    if(metadata>=0)return font_backing_metadata((NSFont *)f,metadata,YES,language);
    /* Logical alias identity has no localization table. */
    return CTFontCopyName(f,key);
}
unsigned CTFontGetUnitsPerEm(CTFontRef f) { return mw_bfont_enabled()?mw_bfont_upem((NSFont*)f):2048; }
CFIndex CTFontGetGlyphCount(CTFontRef f) { return mw_bfont_enabled()?mw_bfont_glyph_count((NSFont*)f):65535; }
CGRect CTFontGetBoundingBox(CTFontRef f) { if(mw_bfont_enabled())return mw_bfont_font_bounds((NSFont*)f); NSFont *nf = (NSFont *)f; return CGRectMake(-nf.pointSize * 0.2, -CTFontGetDescent(f), nf.pointSize * 1.4, CTFontGetAscent(f) + CTFontGetDescent(f)); }
CGFloat CTFontGetSlantAngle(CTFontRef f) { return (CTFontGetSymbolicTraits(f) & kCTFontTraitItalic) ? -12 : 0; }
static NSData *font_post_table(NSFont *f,MWCTPostTable *post) {
    NSData *data=(NSData *)mw_bfont_table(f,0x706f7374u);
    if(!data)return nil;
    if(!mw_ct_post_open(data.bytes,data.length,(unsigned)mw_bfont_glyph_count(f),post)) {
        [data release]; return nil;
    }
    return data; /* retained while view into its immutable bytes is used */
}
/* AppKit distinguishes a missing name (NSGlyph -1) from an encoded
 * glyph zero. CTFont and CGFont instead report zero for both. */
__attribute__((visibility("hidden")))
BOOL mw_ct_font_lookup_glyph_name(NSFont *f,NSString *s,CGGlyph *glyph) {
    *glyph=0;
    if(!f||!s)return NO;
    if(mw_bfont_enabled()) {
        MWCTPostTable post;NSData *data=font_post_table(f,&post);
        if(!data)return NO;
        NSData *name=[s dataUsingEncoding:NSUTF8StringEncoding];
        unsigned foundGlyph=0;
        BOOL found=mw_ct_post_lookup_found(&post,name.bytes,name.length,&foundGlyph);
        *glyph=(CGGlyph)foundGlyph;
        [data release];return found;
    }
    /* Keep the unbundled renderer's previous scalar aliases. */
    if(s.length==1){*glyph=[s characterAtIndex:0];return YES;}
    if([s isEqualToString:@"space"]){*glyph=' ';return YES;}
    return NO;
}
CGGlyph CTFontGetGlyphWithName(CTFontRef f, CFStringRef n) {
    CGGlyph glyph=0;
    mw_ct_font_lookup_glyph_name((NSFont *)f,(NSString *)n,&glyph);
    return glyph;
}
CGPathRef CTFontCreatePathForGlyph(CTFontRef f, CGGlyph g, const CGAffineTransform *m) { return mw_bfont_enabled()?mw_bfont_path((NSFont*)f,g,m):NULL; }

CTFontDescriptorRef CTFontDescriptorCreateWithNameAndSize(CFStringRef n, CGFloat s) {
    if (s == 0) return (CTFontDescriptorRef)[[NSFontDescriptor fontDescriptorWithFontAttributes:@{NSFontNameAttribute:(NSString *)n ?: @"Helvetica"}] retain];
    return (CTFontDescriptorRef)[[NSFontDescriptor fontDescriptorWithName:(NSString *)n size:s] retain];
}
CTFontDescriptorRef CTFontDescriptorCreateWithAttributes(CFDictionaryRef a) { return (CTFontDescriptorRef)[[NSFontDescriptor fontDescriptorWithFontAttributes:(NSDictionary *)a] retain]; }
CTFontDescriptorRef CTFontDescriptorCreateCopyWithAttributes(CTFontDescriptorRef d, CFDictionaryRef a) { return (CTFontDescriptorRef)[[(NSFontDescriptor *)d fontDescriptorByAddingAttributes:(NSDictionary *)a] retain]; }
/* CoreText copy-with-family/traits returns an actual normalized matching
 * descriptor, unlike AppKit's general descriptor attribute constructors. */
static CTFontDescriptorRef copy_matching_descriptor(CTFontDescriptorRef d, NSString *family,
                                                     CTFontSymbolicTraits value, CTFontSymbolicTraits mask) {
    if (!d) return NULL;
    NSFontDescriptor *source=(NSFontDescriptor *)CTFontDescriptorCreateMatchingFontDescriptor(d,NULL);
    if (!source) return NULL;
    NSDictionary *meta=source.fontAttributes;
    NSDictionary *oldTraits=[meta objectForKey:NSFontTraitsAttribute];
    CTFontSymbolicTraits traits=mw_ct_font_requested_traits([[oldTraits objectForKey:NSFontSymbolicTrait] unsignedIntValue],value,mask);
    NSString *targetFamily=family ?: [meta objectForKey:NSFontFamilyAttribute];
    NSNumber *size=[meta objectForKey:NSFontSizeAttribute];
    NSFont *original=[NSFont fontWithName:source.postscriptName size:[size doubleValue]];
    NSFont *chosen=logical_font_with_traits(targetFamily,original,original.pointSize,traits);
    if (!chosen) { [source release]; return NULL; }
    NSDictionary *actualTraits=(NSDictionary *)CTFontCopyTraits((CTFontRef)chosen);
    NSMutableDictionary *result=[@{NSFontNameAttribute:chosen.fontName,
        NSFontFamilyAttribute:font_family(chosen.fontName),NSFontFaceAttribute:font_face(chosen.fontName),
        NSFontTraitsAttribute:actualTraits,(id)kCTFontEnabledAttribute:@YES} mutableCopy];
    /* Keep the original descriptor's optional size attribute (including
     * absence); the temporary matching font's default size is not a new
     * requested size. */
    if (size) result[NSFontSizeAttribute]=size;
    NSFontDescriptor *candidate=[NSFontDescriptor fontDescriptorWithFontAttributes:result];
    /* Do not return a descriptor whose existing font constructor cannot
     * recreate the chosen logical face and its exact symbolic traits. */
    NSFont *roundTrip=[NSFont fontWithDescriptor:candidate size:chosen.pointSize];
    CTFontDescriptorRef copy=[roundTrip.fontName isEqualToString:chosen.fontName] &&
        CTFontGetSymbolicTraits((CTFontRef)roundTrip)==traits ? (CTFontDescriptorRef)[candidate retain] : NULL;
    [result release]; [actualTraits release]; [source release];
    return copy;
}
CTFontDescriptorRef CTFontDescriptorCreateCopyWithFamily(CTFontDescriptorRef d, CFStringRef f) {
    return f ? copy_matching_descriptor(d,(NSString *)f,0,0) : NULL;
}
CTFontDescriptorRef CTFontDescriptorCreateCopyWithSymbolicTraits(CTFontDescriptorRef d, CTFontSymbolicTraits v, CTFontSymbolicTraits m) {
    return copy_matching_descriptor(d,nil,v,m);
}
CFTypeID CTFontDescriptorGetTypeID(void) {
    /* Match the type assigned to bridged descriptors by guest Foundation. */
    return CFGetTypeID((CFTypeRef)[NSFontDescriptor fontDescriptorWithName:@"Helvetica" size:0]);
}
bool CTFontDescriptorIsSystemUIFont(CTFontDescriptorRef d) {
    NSFontDescriptor *fd = (NSFontDescriptor *)d;
    return [fd.postscriptName hasPrefix:@".AppleSystemUIFont"] ||
           (fd.symbolicTraits & kCTFontTraitUIOptimized) != 0;
}
CFTypeRef CTFontDescriptorCopyAttribute(CTFontDescriptorRef d, CFStringRef k) {
    if (!d || !k) return NULL;
    NSFontDescriptor *fd = (NSFontDescriptor *)d;
    NSString *key = (NSString *)k;
    id value = [fd objectForKey:key];
    if (!value) {
        NSString *name = fd.postscriptName;
        if ([key isEqualToString:NSFontFamilyAttribute]) value = font_family(name);
        else if ([key isEqualToString:NSFontFaceAttribute]) value = font_face(name);
        else if ([key isEqualToString:NSFontVisibleNameAttribute]) value = name ?: [fd objectForKey:NSFontFamilyAttribute];
        else if ([key isEqualToString:NSFontTraitsAttribute] && name)
            return CTFontCopyTraits((CTFontRef)[NSFont fontWithDescriptor:fd size:0]);
    }
    return [value retain];
}
CFTypeRef CTFontDescriptorCopyLocalizedAttribute(CTFontDescriptorRef d, CFStringRef k, CFStringRef *language) {
    if (language) *language = NULL;
    return CTFontDescriptorCopyAttribute(d, k);
}
CFDictionaryRef CTFontDescriptorCopyAttributes(CTFontDescriptorRef d) { return (CFDictionaryRef)[[(NSFontDescriptor *)d fontAttributes] copy]; }
/* Implemented below, alongside the shared advertised-face query. */

/* the fonts NSFontManager knows of, and those registered here */
static NSMutableArray *g_registered;   /* PostScript names */
CFArrayRef CTFontManagerCopyAvailablePostScriptNames(void) {
    NSMutableArray *a = [[[NSFontManager sharedFontManager] availableFonts] mutableCopy];
    @synchronized([NSFontManager class]) { for (NSString *n in g_registered) if (![a containsObject:n]) [a addObject:n]; }
    return (CFArrayRef)a;
}
CFArrayRef CTFontManagerCopyAvailableFontFamilyNames(void) {
    NSMutableArray *a = [[[NSFontManager sharedFontManager] availableFontFamilies] mutableCopy];
    @synchronized([NSFontManager class]) {
        for (NSString *n in g_registered) { NSString *fam = [[n componentsSeparatedByString:@"-"] firstObject]; if (![a containsObject:fam]) [a addObject:fam]; }
    }
    return (CFArrayRef)a;
}
CTFontCollectionRef CTFontCollectionCreateFromAvailableFonts(CFDictionaryRef o) {
    /* CTFontManagerCopyAvailablePostScriptNames already removes duplicates. */
    return (CTFontCollectionRef)CTFontManagerCopyAvailablePostScriptNames();
}
static BOOL font_collection_remove_duplicates(NSDictionary *options) {
    /* Keep the local exported key stable; accept the upstream spelling too. */
    id value = [options objectForKey:(id)kCTFontCollectionRemoveDuplicatesOption] ?: [options objectForKey:@"NSCTFontCollectionRemoveDuplicatesOption"];
    return [value respondsToSelector:@selector(boolValue)] && [value boolValue];
}
static CFArrayRef matching_descriptors(CTFontCollectionRef c, NSString *family, NSDictionary *options) {
    if (!c) return NULL;
    BOOL unique = font_collection_remove_duplicates(options);
    NSMutableArray *a = [[NSMutableArray alloc] init];
    for (NSString *n in (NSArray *)c) {
        if (family && [font_family(n) caseInsensitiveCompare:family] != NSOrderedSame) continue;
        NSFontDescriptor *d = [NSFontDescriptor fontDescriptorWithName:n size:0];
        if (!unique || ![a containsObject:d]) [a addObject:d];
    }
    return (CFArrayRef)a;
}
CFArrayRef CTFontCollectionCreateMatchingFontDescriptors(CTFontCollectionRef c) {
    return matching_descriptors(c, nil, nil);
}
CFArrayRef CTFontCollectionCreateMatchingFontDescriptorsForFamily(CTFontCollectionRef c, CFStringRef family, CFDictionaryRef options) {
    return matching_descriptors(c, (NSString *)family, (NSDictionary *)options);
}
/* Match the query against Scion's actual advertised font faces. In this
 * representation a collection holds PostScript names. Never synthesize
 * the four styles of a family merely because a family was requested. */
/* Do not silently broaden a query with an unimplemented selector (e.g. a
 * URL or variation). A point size is not a face selector. Numeric traits
 * can only match the existing logical metadata exactly, not a fuzzy font
 * weight lookup. The guest has an advertised-name inventory, not a full
 * SFNT match engine. */
static BOOL font_collection_query_supported(NSFontDescriptor *query) {
    for (id key in query.fontAttributes) {
        if (![key isEqual:(id)kCTFontNameAttribute] && ![key isEqual:(id)kCTFontFamilyNameAttribute] &&
            ![key isEqual:(id)kCTFontStyleNameAttribute] && ![key isEqual:(id)kCTFontSizeAttribute] &&
            ![key isEqual:(id)kCTFontTraitsAttribute] && ![key isEqual:(id)kCTFontEnabledAttribute]) return NO;
    }
    id traits = [query objectForKey:(id)kCTFontTraitsAttribute];
    if (traits && ![traits isKindOfClass:[NSDictionary class]]) return NO;
    for (id key in (NSDictionary *)traits) {
        if (![key isEqual:(id)kCTFontSymbolicTrait] && ![key isEqual:(id)kCTFontWeightTrait] &&
            ![key isEqual:(id)kCTFontWidthTrait] && ![key isEqual:(id)kCTFontSlantTrait]) return NO;
        if (![[traits objectForKey:key] isKindOfClass:[NSNumber class]]) return NO;
    }
    return YES;
}
static BOOL font_collection_query_matches(NSFontDescriptor *query, NSString *name) {
    id requestedName = [query objectForKey:(id)kCTFontNameAttribute];
    id requestedFamily = [query objectForKey:(id)kCTFontFamilyNameAttribute];
    id requestedStyle = [query objectForKey:(id)kCTFontStyleNameAttribute];
    if (requestedName && (![requestedName isKindOfClass:[NSString class]] ||
        [name caseInsensitiveCompare:requestedName] != NSOrderedSame)) return NO;
    NSString *family = font_family(name);
    if (requestedFamily && (![requestedFamily isKindOfClass:[NSString class]] || !family ||
        [family caseInsensitiveCompare:requestedFamily] != NSOrderedSame)) return NO;
    if (requestedStyle) {
        if (![requestedStyle isKindOfClass:[NSString class]]) return NO;
        NSString *face = [font_face(name) stringByReplacingOccurrencesOfString:@" " withString:@""];
        NSString *style = [requestedStyle stringByReplacingOccurrencesOfString:@" " withString:@""];
        if (!face || [face caseInsensitiveCompare:style] != NSOrderedSame) return NO;
    }
    id traits = [query objectForKey:(id)kCTFontTraitsAttribute];
    if (traits && ![traits isKindOfClass:[NSDictionary class]]) return NO;
    if ([traits count]) {
        NSFont *actual = [NSFont fontWithName:name size:13];
        if (!actual) return NO;
        NSDictionary *available = [(NSDictionary *)CTFontCopyTraits((CTFontRef)actual) autorelease];
        for (id key in traits) {
            id wanted = [traits objectForKey:key], got = [available objectForKey:key];
            if (!got || ![wanted isKindOfClass:[NSNumber class]]) return NO;
            if ([key isEqual:(id)kCTFontSymbolicTrait]) {
                CTFontSymbolicTraits required = [wanted unsignedIntValue];
                if (!mw_ct_font_symbolic_match([got unsignedIntValue], required, false)) return NO;
            } else if (![got isEqual:wanted]) return NO;
        }
    }
    id enabled = [query objectForKey:(id)kCTFontEnabledAttribute];
    /* Our enumeration contains available faces, not a disabled-font registry. */
    if (enabled && (![enabled respondsToSelector:@selector(boolValue)] || ![enabled boolValue])) return NO;
    return YES;
}
/* Normalize the supported face selection against the guest's logical catalog.
 * Reject unknown selectors rather than fabricate a font. Required keys must
 * exist in the query and exactly match the canonical candidate values. */
CFArrayRef CTFontDescriptorCreateMatchingFontDescriptors(CTFontDescriptorRef d, CFSetRef m) {
    NSFontDescriptor *query = (NSFontDescriptor *)d;
    if (!query || !font_collection_query_supported(query)) return NULL;
    NSDictionary *requested = query.fontAttributes;
    NSSet *mandatory = (NSSet *)m;
    for (id key in mandatory) if (![requested objectForKey:key]) return NULL;
    id size = [requested objectForKey:NSFontSizeAttribute];
    if (size && (![size isKindOfClass:[NSNumber class]] ||
                 !isfinite([size doubleValue]) || [size doubleValue] < 0)) return NULL;
    NSMutableArray *names = (NSMutableArray *)CTFontManagerCopyAvailablePostScriptNames();
    /* System UI faces are created by the standard font factories even
     * though they are not in the user-selectable availableFonts list. */
    NSString *wanted = [requested objectForKey:NSFontNameAttribute];
    if ([wanted isKindOfClass:[NSString class]] && [wanted hasPrefix:@"."]) {
        NSArray *uiNames = @[[NSFont systemFontOfSize:13].fontName,
                             [NSFont boldSystemFontOfSize:13].fontName,
                             [NSFont monospacedSystemFontOfSize:13 weight:NSFontWeightRegular].fontName];
        for (NSString *name in uiNames)
            if ([name caseInsensitiveCompare:wanted] == NSOrderedSame && ![names containsObject:name])
                [names addObject:name];
    }
    NSMutableArray *matches = [[NSMutableArray alloc] init];
    for (NSString *name in names) {
        if (![name isKindOfClass:[NSString class]] || !name.length ||
            !font_collection_query_matches(query, name)) continue;
        NSFont *font = [NSFont fontWithName:name size:[size doubleValue]];
        if (![font.fontName isEqualToString:name]) continue;
        NSDictionary *actualTraits = [(NSDictionary *)CTFontCopyTraits((CTFontRef)font) autorelease];
        NSMutableDictionary *attrs = [@{NSFontNameAttribute:name, NSFontFamilyAttribute:font_family(name),
                                        NSFontFaceAttribute:font_face(name), NSFontTraitsAttribute:actualTraits,
                                        (id)kCTFontEnabledAttribute:@YES} mutableCopy];
        if (size) attrs[NSFontSizeAttribute] = size;
        BOOL exact = YES;
        for (id key in mandatory) {
            id actual = [attrs objectForKey:key], wantedValue = [requested objectForKey:key];
            if ([key isEqual:NSFontTraitsAttribute]) {
                /* Trait queries may specify just one subattribute. Exact
                 * matching compares each explicitly requested trait value. */
                for (id traitKey in wantedValue) {
                    id got = [actual objectForKey:traitKey], value = [wantedValue objectForKey:traitKey];
                    BOOL same = got && ([traitKey isEqual:(id)kCTFontSymbolicTrait] ?
                        mw_ct_font_symbolic_match([got unsignedIntValue], [value unsignedIntValue], true) : [got isEqual:value]);
                    if (!same) { exact = NO; break; }
                }
            } else if (!actual || ![actual isEqual:wantedValue]) exact = NO;
            if (!exact) break;
        }
        if (exact) {
            NSFontDescriptor *candidate = [NSFontDescriptor fontDescriptorWithFontAttributes:attrs];
            if ([candidate isEqual:query]) candidate = query;
            if (![matches containsObject:candidate]) [matches addObject:candidate];
        }
        [attrs release];
    }
    [names release];
    if (!matches.count) { [matches release]; return NULL; }
    return (CFArrayRef)matches;
}
CTFontDescriptorRef CTFontDescriptorCreateMatchingFontDescriptor(CTFontDescriptorRef d, CFSetRef m) {
    NSArray *matches = (NSArray *)CTFontDescriptorCreateMatchingFontDescriptors(d, m);
    NSFontDescriptor *preferred = [[matches firstObject] retain];
    [matches release];
    return (CTFontDescriptorRef)preferred;
}
/* A pure resize is not a new face request. Preserve the exact logical UI
 * weight and fixed-pitch factory instead of rebuilding a name-only descriptor. */
static NSFont *font_resize_original(NSFont *source,CGFloat point) {
    if(point==source.pointSize)return source;
    NSString *name=source.fontName;
    if([name isEqualToString:@".AppleSystemUIFont"])
        return [NSFont systemFontOfSize:point weight:source.weight];
    if([name isEqualToString:@".AppleSystemUIFontMonospaced"])
        return [NSFont monospacedSystemFontOfSize:point weight:source.weight];
    if([name isEqualToString:@".AppleSystemUIFontBold"])return [NSFont boldSystemFontOfSize:point];
    return [NSFont fontWithName:name size:point];
}
static NSFont *font_copy_named(NSString *name,CGFloat point) {
    if([name isEqualToString:@".AppleSystemUIFont"])return [NSFont systemFontOfSize:point];
    if([name isEqualToString:@".AppleSystemUIFontMonospaced"])
        return [NSFont monospacedSystemFontOfSize:point weight:NSFontWeightRegular];
    if([name isEqualToString:@".AppleSystemUIFontBold"])return [NSFont boldSystemFontOfSize:point];
    return [NSFont fontWithName:name size:point];
}
/* The existing face is preferred when it already satisfies every new
 * supported selector. Checking its actual traits avoids losing source bold
 * or UI weight on an unchanged optional width/slant/weight request. */
static BOOL font_copy_base_matches(NSFont *base,NSString *family,NSString *style,NSDictionary *traits) {
    NSString *actualFamily=font_family(base.fontName);
    if(!actualFamily||!family||[actualFamily caseInsensitiveCompare:family]!=NSOrderedSame)return NO;
    if(style) {
        NSString *a=[font_face(base.fontName) stringByReplacingOccurrencesOfString:@" " withString:@""];
        NSString *b=[style stringByReplacingOccurrencesOfString:@" " withString:@""];
        if(!a||[a caseInsensitiveCompare:b]!=NSOrderedSame)return NO;
    }
    if(!traits.count)return YES;
    NSDictionary *actual=(NSDictionary *)CTFontCopyTraits((CTFontRef)base);
    BOOL matches=YES;
    for(id key in traits) {
        id wanted=traits[key],got=actual[key];
        if(!got||![wanted isKindOfClass:[NSNumber class]]) { matches=NO; break; }
        if([key isEqual:NSFontSymbolicTrait]) {
            uint32_t old=[got unsignedIntValue];
            if(mw_ct_font_copy_traits(old,[wanted unsignedIntValue])!=old){matches=NO;break;}
        } else if(![got isEqual:wanted]) {matches=NO;break;}
    }
    [actual release];
    return matches;
}
CTFontRef CTFontCreateCopyWithAttributes(CTFontRef f,CGFloat size,const CGAffineTransform *m,CTFontDescriptorRef d) {
    if(!f)return NULL;
    NSFont *original=(NSFont *)f;
    CGFloat point=mw_ct_font_copy_size(original.pointSize,size);
    NSFont *resized=font_resize_original(original,point);
    NSDictionary *extra=[(NSFontDescriptor *)d fontAttributes];
    NSString *name=extra[NSFontNameAttribute],*family=extra[NSFontFamilyAttribute],*style=extra[NSFontFaceAttribute];
    if(![name isKindOfClass:[NSString class]]||!name.length)name=nil;
    if(![family isKindOfClass:[NSString class]]||!family.length)family=nil;
    if(![style isKindOfClass:[NSString class]]||!style.length)style=nil;
    NSDictionary *traits=extra[NSFontTraitsAttribute];
    if(![traits isKindOfClass:[NSDictionary class]])traits=nil;
    if(!name&&!family&&!style&&!traits.count)return (CTFontRef)[resized retain];
    NSFont *base=resized;
    /* New name/family selection takes precedence over the old descriptor's
     * PostScript name. Look up advertised names instead of forcing old name
     * plus a suffix, which could create a nonexistent logical face. */
    if(name&&[original.fontName caseInsensitiveCompare:name]!=NSOrderedSame) {
        NSFontDescriptor *query=[NSFontDescriptor fontDescriptorWithName:name size:point];
        NSFontDescriptor *matched=(NSFontDescriptor *)CTFontDescriptorCreateMatchingFontDescriptor((CTFontDescriptorRef)query,NULL);
        if(matched)base=font_copy_named(matched.postscriptName,point);
        [matched release];
    }
    NSString *target=family?:font_family(base.fontName);
    NSNumber *symbolic=traits[NSFontSymbolicTrait];
    if(![symbolic isKindOfClass:[NSNumber class]])symbolic=nil;
    if(!style&&!traits.count&&!family)return (CTFontRef)[base retain];
    if(font_copy_base_matches(base,target,style,traits))return (CTFontRef)[base retain];
    if(!style&&(!traits.count||(traits.count==1&&symbolic))){
        CTFontSymbolicTraits requested=CTFontGetSymbolicTraits((CTFontRef)base);
        if(symbolic)requested=mw_ct_font_copy_traits(requested,symbolic.unsignedIntValue);
        NSFont *chosen=logical_font_with_traits(target,base,point,requested);
        if(chosen)return (CTFontRef)[chosen retain];
    }
    NSMutableDictionary *query=[NSMutableDictionary dictionaryWithObject:target forKey:NSFontFamilyAttribute];
    if(style)query[NSFontFaceAttribute]=style;
    if(traits.count)query[NSFontTraitsAttribute]=traits;
    NSFontDescriptor *fd=[NSFontDescriptor fontDescriptorWithFontAttributes:query];
    NSFontDescriptor *candidate=(NSFontDescriptor *)CTFontDescriptorCreateMatchingFontDescriptor((CTFontDescriptorRef)fd,NULL);
    NSFont *chosen=candidate?font_copy_named(candidate.postscriptName,point):base;
    [candidate release];
    return (CTFontRef)[chosen retain];
}
CTFontCollectionRef CTFontCollectionCreateWithFontDescriptors(CFArrayRef d, CFDictionaryRef o) {
    BOOL unique = font_collection_remove_duplicates((NSDictionary *)o);
    NSMutableArray *matches = [[NSMutableArray alloc] init];
    NSArray *names = (NSArray *)CTFontManagerCopyAvailablePostScriptNames();
    /* A NULL/empty query retains the upstream empty-collection behavior.
       This is the supported name/family/style/symbolic-traits subset, not
       a complete implementation of CoreText's font-matching engine. */
    for (id query in (NSArray *)d) {
        if (![query isKindOfClass:[NSFontDescriptor class]] || !font_collection_query_supported(query)) continue;
        for (id name in names) {
            if (![name isKindOfClass:[NSString class]] || ![name length]) continue;
            if (font_collection_query_matches(query, name) && (!unique || ![matches containsObject:name]))
                [matches addObject:name];
        }
    }
    [names release];
    return (CTFontCollectionRef)matches;
}
CFArrayRef CTFontCopyDefaultCascadeListForLanguages(CTFontRef f, CFArrayRef languages) {
    if (!f) return NULL;
    /* Only expose Scion's UI fallback. The host chooses per-script faces. */
    NSFont *fallback = [NSFont systemFontOfSize:CTFontGetSize(f)];
    if ([fallback.fontName isEqualToString:((NSFont *)f).fontName]) return (CFArrayRef)[[NSArray alloc] init];
    return (CFArrayRef)[@[fallback.fontDescriptor] retain];
}
CFDictionaryRef CTFontCopyVariation(CTFontRef f) {
    return (CFDictionaryRef)CTFontCopyAttribute(f, kCTFontVariationAttribute);
}
CFArrayRef CTFontCopyVariationAxes(CTFontRef f) {
    return (CFArrayRef)CTFontCopyAttribute(f, kCTFontVariationAxesAttribute);
}
CFArrayRef CTFontCopyVariationAxesInternal(CTFontRef f) { return CTFontCopyVariationAxes(f); }

/* CT and CG font references share Scion's NSFont. The host exposes names
 * and metrics, but no backing SFNT bytes or stream-based font registration. */
CGFontRef CTFontCopyGraphicsFont(CTFontRef f, CTFontDescriptorRef *attributes) {
    if (attributes) *attributes = CTFontCopyFontDescriptor(f);
    return (CGFontRef)[(NSFont *)f retain];
}
/* A CGFont represents the logical face, not the CoreText carrier size.
 * Match existing advertised PostScript/full logical names, not fabricated
 * unknown faces. UI aliases come from their established font factories. */
CGFontRef CGFontCreateWithFontName(CFStringRef rawName) {
    NSString *name=(NSString *)rawName;
    if(!name.length)return NULL;
    NSMutableArray *names=(NSMutableArray *)CTFontManagerCopyAvailablePostScriptNames();
    for(NSString *ui in @[@".AppleSystemUIFont",@".AppleSystemUIFontBold",@".AppleSystemUIFontMonospaced"])
        if(![names containsObject:ui])[names addObject:ui];
    NSFont *chosen=nil;
    for(NSString *candidate in names) {
        NSString *full=[candidate stringByReplacingOccurrencesOfString:@"-" withString:@" "];
        if([name caseInsensitiveCompare:candidate]==NSOrderedSame||[name caseInsensitiveCompare:full]==NSOrderedSame) {
            chosen=font_copy_named(candidate,12);break;
        }
    }
    [names release];return (CGFontRef)[chosen retain];
}
CFStringRef CGFontCopyPostScriptName(CGFontRef f) {
    return f?CTFontCopyPostScriptName((CTFontRef)f):NULL;
}
CFStringRef CGFontCopyFullName(CGFontRef f) {
    return f?CTFontCopyFullName((CTFontRef)f):NULL;
}
size_t CGFontGetNumberOfGlyphs(CGFontRef f) {
    return f?(size_t)CTFontGetGlyphCount((CTFontRef)f):0;
}
int CGFontGetUnitsPerEm(CGFontRef f) {
    return f?(int)CTFontGetUnitsPerEm((CTFontRef)f):0;
}
CTFontRef CTFontCreateWithGraphicsFont(CGFontRef f,CGFloat size,const CGAffineTransform *m,CTFontDescriptorRef attributes) {
    if(!f)return NULL;
    return CTFontCreateCopyWithAttributes((CTFontRef)f,mw_ct_graphics_font_size(size),m,attributes);
}
CFStringRef CGFontCopyGlyphNameForGlyph(CGFontRef f,CGGlyph glyph) {
    if(!f||!mw_bfont_enabled())return NULL;
    MWCTPostTable post;NSData *data=font_post_table((NSFont *)f,&post);
    if(!data)return NULL;
    MWCTPostName name;CFStringRef result=NULL;
    if(mw_ct_post_name(&post,glyph,&name))
        result=CFStringCreateWithBytes(kCFAllocatorDefault,name.bytes,(CFIndex)name.length,kCFStringEncodingASCII,false);
    [data release];return result;
}
CGFontRef CGFontRetain(CGFontRef f) { return (CGFontRef)[(NSFont *)f retain]; }
void CGFontRelease(CGFontRef f) { [(NSFont *)f release]; }
CGGlyph CGFontGetGlyphWithGlyphName(CGFontRef f, CFStringRef name) {
    return f ? CTFontGetGlyphWithName((CTFontRef)f, name) : 0;
}
CTFontDescriptorRef CTFontManagerCreateFontDescriptorFromData(CFDataRef data) { return NULL; }
CGFontRef CGFontCreateWithDataProvider(CGDataProviderRef provider) { return NULL; }
CFArrayRef CTFontCopyAvailableTables(CTFontRef f, uint32_t options) { return mw_bfont_enabled()?mw_bfont_tables((NSFont*)f):NULL; }
CFDataRef CTFontCopyTable(CTFontRef f, uint32_t tag, uint32_t options) { return mw_bfont_enabled()?mw_bfont_table((NSFont*)f,tag):NULL; }
CFDataRef CGFontCopyTableForTag(CGFontRef f, uint32_t tag) { return CTFontCopyTable((CTFontRef)f, tag, 0); }

/* font files: the host takes them (UI_FONT_ADD) and tells their PostScript names */
static NSArray *register_file(NSURL *u, NSError **e) {
    char names[4096] = {0};
    int64_t n = [u isFileURL] ? ui(UI_FONT_ADD, U([[u path] fileSystemRepresentation]), U(names), sizeof names, 0, 0) : -1;
    if (n <= 0) {
        if (e) *e = [NSError errorWithDomain:@"com.apple.CoreText.CTFontManagerErrorDomain" code:n == 0 ? 104 : 101 /* not registered / invalid file */
                                    userInfo:@{NSURLErrorKey: u ?: [NSNull null], NSLocalizedDescriptionKey: @"The file could not be registered."}];
        return nil;
    }
    NSArray *ps = [[NSString stringWithUTF8String:names] componentsSeparatedByString:@"\n"];
    @synchronized([NSFontManager class]) {
        if (!g_registered) g_registered = [[NSMutableArray alloc] init];
        for (NSString *p in ps) if ([p length] && ![g_registered containsObject:p]) [g_registered addObject:p];
    }
    invalidate_advances();
    return ps;
}
bool CTFontManagerRegisterFontsForURL(CFURLRef u, CTFontManagerScope scope, CFErrorRef *err) {
    NSError *e = nil;
    BOOL ok = register_file((NSURL *)u, &e) != nil;
    if (!ok && err) *err = (CFErrorRef)[e retain];
    return ok;
}
bool CTFontManagerUnregisterFontsForURL(CFURLRef u, CTFontManagerScope scope, CFErrorRef *err) { return true; }   /* ponytail: they stay */
bool CTFontManagerRegisterFontsForURLs(CFArrayRef urls, CTFontManagerScope scope, CFArrayRef *errs) {
    NSMutableArray *bad = [NSMutableArray array];
    for (NSURL *u in (NSArray *)urls) { NSError *e = nil; if (!register_file(u, &e) && e) [bad addObject:e]; }
    if (errs) *errs = [bad count] ? (CFArrayRef)[bad retain] : NULL;
    return ![bad count];
}
void CTFontManagerRegisterFontURLs(CFArrayRef urls, CTFontManagerScope scope, bool enabled, bool (^handler)(CFArrayRef, bool)) {
    CFArrayRef errs = NULL;
    CTFontManagerRegisterFontsForURLs(urls, scope, &errs);
    if (handler) handler(errs ? errs : (CFArrayRef)@[], true);
    if (errs) CFRelease(errs);
}
CFArrayRef CTFontManagerCreateFontDescriptorsFromURL(CFURLRef u) {
    NSArray *ps = register_file((NSURL *)u, NULL);
    if (!ps) return NULL;
    NSMutableArray *a = [[NSMutableArray alloc] init];
    for (NSString *n in ps) if ([n length]) [a addObject:[NSFontDescriptor fontDescriptorWithFontAttributes:@{NSFontNameAttribute: n, (id)kCTFontURLAttribute: (NSURL *)u}]];
    return (CFArrayRef)a;
}
/* an app's own fonts (Info.plist ATSApplicationFontsPath, a folder inside its Resources) are there when it starts */
__attribute__((constructor)) static void app_fonts(void) {
    NSString *rel = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"ATSApplicationFontsPath"];
    if (![rel isKindOfClass:[NSString class]]) return;
    NSString *dir = [[[NSBundle mainBundle] resourcePath] stringByAppendingPathComponent:rel];
    for (NSString *f in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:NULL]) {
        NSString *ext = [[f pathExtension] lowercaseString];
        if ([@[@"ttf", @"otf", @"ttc", @"otc"] containsObject:ext]) register_file([NSURL fileURLWithPath:[dir stringByAppendingPathComponent:f]], NULL);
    }
}

/* ======================================================================= text tabs and paragraph styles */
CTTextTabRef CTTextTabCreate(CTTextAlignment alignment, double location, CFDictionaryRef options) {
    return (CTTextTabRef)[[NSTextTab alloc] initWithTextAlignment:mw_alignment(alignment)
                                                        location:location options:(NSDictionary *)options];
}
CTTextAlignment CTTextTabGetAlignment(CTTextTabRef tab) { return (CTTextAlignment)mw_ct_alignment([(NSTextTab *)tab alignment]); }
double CTTextTabGetLocation(CTTextTabRef tab) { return [(NSTextTab *)tab location]; }
@interface NSTextTab (MWCoreTextOptions)
- (NSDictionary *)_mwTextTabOptionsOrNil;
@end
CFDictionaryRef CTTextTabGetOptions(CTTextTabRef tab) { return (CFDictionaryRef)[(NSTextTab *)tab _mwTextTabOptionsOrNil]; }

static size_t paragraph_value_size(CTParagraphStyleSpecifier spec) {
    switch (spec) {
    case kCTParagraphStyleSpecifierAlignment: return sizeof(CTTextAlignment);
    case kCTParagraphStyleSpecifierLineBreakMode: return sizeof(CTLineBreakMode);
    case kCTParagraphStyleSpecifierBaseWritingDirection: return sizeof(CTWritingDirection);
    case kCTParagraphStyleSpecifierTabStops: return sizeof(CFArrayRef);
    case kCTParagraphStyleSpecifierFirstLineHeadIndent: case kCTParagraphStyleSpecifierHeadIndent:
    case kCTParagraphStyleSpecifierTailIndent: case kCTParagraphStyleSpecifierDefaultTabInterval:
    case kCTParagraphStyleSpecifierLineHeightMultiple: case kCTParagraphStyleSpecifierMaximumLineHeight:
    case kCTParagraphStyleSpecifierMinimumLineHeight: case kCTParagraphStyleSpecifierLineSpacing:
    case kCTParagraphStyleSpecifierMinimumLineSpacing: case kCTParagraphStyleSpecifierMaximumLineSpacing:
    case kCTParagraphStyleSpecifierLineSpacingAdjustment:
    case kCTParagraphStyleSpecifierParagraphSpacing: case kCTParagraphStyleSpecifierParagraphSpacingBefore:
        return sizeof(CGFloat);
    default: return 0;
    }
}
static NSArray *paragraph_sorted_tabs(NSArray *tabs) {
    if (![tabs isKindOfClass:[NSArray class]]) return nil;
    NSMutableArray *sorted = [NSMutableArray array];
    for (NSTextTab *tab in tabs) {
        if (![tab isKindOfClass:[NSTextTab class]] || !isfinite(tab.location)) return nil;
        NSUInteger at = 0;
        while (at < sorted.count && [(NSTextTab *)sorted[at] location] <= tab.location) at++;
        [sorted insertObject:tab atIndex:at];
    }
    return sorted;
}
static NSArray *paragraph_default_tabs(void) {
    NSMutableArray *tabs = [NSMutableArray array];
    for (NSUInteger i = 1; i <= 12; i++) {
        CTTextTabRef tab = CTTextTabCreate(kCTTextAlignmentLeft, i*28.0, NULL);
        [tabs addObject:(id)tab]; CFRelease(tab);
    }
    return tabs;
}
CTParagraphStyleRef CTParagraphStyleCreate(const CTParagraphStyleSetting *s, size_t n) {
    NSMutableParagraphStyle *p = [[NSMutableParagraphStyle alloc] init];
    p.tabStops = paragraph_default_tabs();
    for (size_t i = 0; s && i < n; i++) {
        const void *v = s[i].value;
        size_t expected = paragraph_value_size(s[i].spec);
        if (!v || !expected || s[i].valueSize != expected) continue;
        CGFloat f = 0;
        if (expected == sizeof(CGFloat) && s[i].spec != kCTParagraphStyleSpecifierTabStops)
            memcpy(&f, v, sizeof f);
        switch (s[i].spec) {
        case kCTParagraphStyleSpecifierAlignment: p.alignment = mw_alignment(*(const uint8_t *)v); break;
        case kCTParagraphStyleSpecifierLineBreakMode: p.lineBreakMode = (NSLineBreakMode)*(const uint8_t *)v; break;
        case kCTParagraphStyleSpecifierBaseWritingDirection: p.baseWritingDirection = *(const int8_t *)v; break;
        case kCTParagraphStyleSpecifierTabStops: {
            CFArrayRef tabs; memcpy(&tabs, v, sizeof tabs);
            NSArray *sorted = paragraph_sorted_tabs((NSArray *)tabs);
            if (sorted) p.tabStops = sorted;
            break;
        }
        case kCTParagraphStyleSpecifierFirstLineHeadIndent: p.firstLineHeadIndent = f; break;
        case kCTParagraphStyleSpecifierHeadIndent: p.headIndent = f; break;
        case kCTParagraphStyleSpecifierTailIndent: p.tailIndent = f; break;
        case kCTParagraphStyleSpecifierDefaultTabInterval: p.defaultTabInterval = f; break;
        case kCTParagraphStyleSpecifierLineHeightMultiple: p.lineHeightMultiple = f; break;
        case kCTParagraphStyleSpecifierMaximumLineHeight: p.maximumLineHeight = f; break;
        case kCTParagraphStyleSpecifierMinimumLineHeight: p.minimumLineHeight = f; break;
        case kCTParagraphStyleSpecifierLineSpacing: if(isfinite(f)&&f>=0)p.lineSpacing=f; break;
        case kCTParagraphStyleSpecifierMinimumLineSpacing: [p _mwSetMinimumLineSpacing:f]; break;
        case kCTParagraphStyleSpecifierMaximumLineSpacing: [p _mwSetMaximumLineSpacing:f]; break;
        case kCTParagraphStyleSpecifierLineSpacingAdjustment: [p _mwSetLineSpacingAdjustment:f]; break;
        case kCTParagraphStyleSpecifierParagraphSpacing: p.paragraphSpacing = f; break;
        case kCTParagraphStyleSpecifierParagraphSpacingBefore: p.paragraphSpacingBefore = f; break;
        default: break;   /* line bounds options */
        }
    }
    CTParagraphStyleRef immutable = (CTParagraphStyleRef)[p copy];
    [p release]; return immutable;
}
CTParagraphStyleRef CTParagraphStyleCreateCopy(CTParagraphStyleRef p) { return (CTParagraphStyleRef)[(id)p copy]; }
bool CTParagraphStyleGetValueForSpecifier(CTParagraphStyleRef ps, CTParagraphStyleSpecifier spec, size_t size, void *buf) {
    NSParagraphStyle *p = (NSParagraphStyle *)ps;
    if (!p || !buf) return false;
    size_t expected = paragraph_value_size(spec);
    if (!expected) { memset(buf, 0, size); return false; }
    if (size < expected) return false;
    if (spec == kCTParagraphStyleSpecifierTabStops) {
        CFArrayRef tabs = (CFArrayRef)p.tabStops;
        memcpy(buf, &tabs, sizeof tabs); return true;
    }
    CGFloat f = 0; uint8_t b = 0; BOOL isf = YES;
    switch (spec) {
    case kCTParagraphStyleSpecifierAlignment: b = mw_ct_alignment(p.alignment); isf = NO; break;
    case kCTParagraphStyleSpecifierLineBreakMode: b = (uint8_t)p.lineBreakMode; isf = NO; break;
    case kCTParagraphStyleSpecifierBaseWritingDirection: b = (uint8_t)(int8_t)p.baseWritingDirection; isf = NO; break;
    case kCTParagraphStyleSpecifierFirstLineHeadIndent: f = p.firstLineHeadIndent; break;
    case kCTParagraphStyleSpecifierHeadIndent: f = p.headIndent; break;
    case kCTParagraphStyleSpecifierTailIndent: f = p.tailIndent; break;
    case kCTParagraphStyleSpecifierDefaultTabInterval: f = p.defaultTabInterval; break;
    case kCTParagraphStyleSpecifierLineHeightMultiple: f = p.lineHeightMultiple; break;
    case kCTParagraphStyleSpecifierMaximumLineHeight: f = p.maximumLineHeight; break;
    case kCTParagraphStyleSpecifierMinimumLineHeight: f = p.minimumLineHeight; break;
    case kCTParagraphStyleSpecifierLineSpacing: f=p.lineSpacing; break;
    case kCTParagraphStyleSpecifierMinimumLineSpacing: f=[p _mwMinimumLineSpacing]; break;
    case kCTParagraphStyleSpecifierMaximumLineSpacing: f=[p _mwMaximumLineSpacing]; break;
    case kCTParagraphStyleSpecifierLineSpacingAdjustment: f=[p _mwLineSpacingAdjustment]; break;
    case kCTParagraphStyleSpecifierParagraphSpacing: f = p.paragraphSpacing; break;
    case kCTParagraphStyleSpecifierParagraphSpacingBefore: f = p.paragraphSpacingBefore; break;
    default: return false;
    }
    if (isf) memcpy(buf, &f, sizeof f);
    else memcpy(buf, &b, sizeof b);
    return true;
}
