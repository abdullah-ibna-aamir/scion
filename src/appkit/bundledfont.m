/* bundledfont.m: deterministic local fallback for renderer workers which
 * cannot access the host desktop. Only pinned immutable font blobs are
 * parsed; never pass guest-provided data to stb_truetype. */
#import "internal.h"
#include "bundledfont.h"
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#define STBTT_STATIC
#define STB_TRUETYPE_IMPLEMENTATION
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunused-function"
#include "fonts/stb_truetype.h"
#pragma clang diagnostic pop
extern const unsigned char mw_font_sans_regular[], mw_font_sans_regular_end[];
extern const unsigned char mw_font_sans_bold[], mw_font_sans_bold_end[];
extern const unsigned char mw_font_mono_regular[], mw_font_mono_regular_end[];
extern CGAffineTransform _mwCGContextFontOrigin(CGContextRef,CGAffineTransform);
extern CFArrayRef _mwCFArrayCreateRawTags(const uint32_t *, size_t);
struct Face { const unsigned char *data; size_t size; stbtt_fontinfo info; unsigned upem; BOOL ok; };
static struct Face faces[3];
static pthread_once_t once = PTHREAD_ONCE_INIT;
static unsigned u16(const unsigned char *p) { return ((unsigned)p[0]<<8)|p[1]; }
static uint32_t u32(const unsigned char *p) { return ((uint32_t)p[0]<<24)|((uint32_t)p[1]<<16)|((uint32_t)p[2]<<8)|p[3]; }
/* A bounded SFNT table directory reader. The font libraries themselves only
 * ever see the three built-in audited assets. */
static const unsigned char *table(const struct Face *f, uint32_t tag, size_t *len) {
    if (!f || f->size < 12) return NULL;
    unsigned n = u16(f->data + 4);
    if (n > (f->size - 12) / 16) return NULL;
    for (unsigned i=0; i<n; i++) {
        const unsigned char *r = f->data + 12 + 16*i;
        uint32_t off = u32(r+8), bytes = u32(r+12);
        if (u32(r) == tag && off <= f->size && bytes <= f->size-off) { if (len) *len=bytes; return f->data+off; }
    }
    return NULL;
}
static void init_one(struct Face *f, const unsigned char *d, const unsigned char *end) {
    f->data=d; f->size=(size_t)(end-d);
    size_t n=0; const unsigned char *h=table(f,0x68656164,&n); /* head */
    if (!h || n<54 || !(f->upem=u16(h+18))) return;
    f->ok=stbtt_InitFont(&f->info,d,0);
}
static void initialize(void) {
    init_one(&faces[0],mw_font_sans_regular,mw_font_sans_regular_end);
    init_one(&faces[1],mw_font_sans_bold,mw_font_sans_bold_end);
    init_one(&faces[2],mw_font_mono_regular,mw_font_mono_regular_end);
}
BOOL mw_bfont_enabled(void) {
    const char *opt = getenv("SCION_BUNDLED_FONTS");
    if (opt && !strcmp(opt,"1")) return YES;
    /* The LPAC marker only chooses a pure software font. No privilege is
       granted and no checks depend on this choice. */
    return getenv("SCION_LPAC_SID") != NULL;
}
static const struct Face *select_face(NSFont *f) {
    pthread_once(&once,initialize);
    NSString *n=f.fontName;
    unsigned i=f.isFixedPitch || (n && ([n rangeOfString:@"Mono"].location!=NSNotFound || [n rangeOfString:@"Menlo"].location!=NSNotFound || [n rangeOfString:@"Courier"].location!=NSNotFound)) ? 2 : (f.weight>=0.3 || (n && [n rangeOfString:@"Bold"].location!=NSNotFound)) ? 1 : 0;
    return faces[i].ok ? &faces[i] : faces[0].ok ? &faces[0] : NULL;
}
static CGFloat size_for(NSFont *f) { CGFloat s=f.pointSize; return isfinite(s)&&s>0&&s<=4096?s:13; }
static CGFloat scale_for(NSFont *f,const struct Face *face) { return face ? size_for(f)/face->upem : 0; }
static BOOL valid(const struct Face *f,CGGlyph g) { return f && g < f->info.numGlyphs; }
CGGlyph mw_bfont_glyph(NSFont *f, uint32_t cp) {
    const struct Face *face=select_face(f);
    return face && cp<=0x10ffff ? (CGGlyph)stbtt_FindGlyphIndex(&face->info,(int)cp) : 0;
}
CGFloat mw_bfont_advance(NSFont *f, CGGlyph g) {
    const struct Face *face=select_face(f); int advance=0;
    if (valid(face,g)) stbtt_GetGlyphHMetrics(&face->info,g,&advance,NULL);
    return advance*scale_for(f,face);
}
CGRect mw_bfont_bounds(NSFont *f, CGGlyph g) {
    const struct Face *face=select_face(f); int x0,y0,x1,y1;
    if (!valid(face,g)||!stbtt_GetGlyphBox(&face->info,g,&x0,&y0,&x1,&y1)) return CGRectZero;
    CGFloat s=scale_for(f,face); return CGRectMake(x0*s,y0*s,(x1-x0)*s,(y1-y0)*s);
}
CGRect mw_bfont_font_bounds(NSFont *f) {
    const struct Face *face=select_face(f);int x0,y0,x1,y1;
    if (!face) return CGRectZero;
    stbtt_GetFontBoundingBox(&face->info,&x0,&y0,&x1,&y1);CGFloat s=scale_for(f,face);
    return CGRectMake(x0*s,y0*s,(x1-x0)*s,(y1-y0)*s);
}
void mw_bfont_metrics(NSFont *f,CGFloat *a,CGFloat *d,CGFloat *l) {
    const struct Face *face=select_face(f);int asc=0,desc=0,gap=0;
    if (face) stbtt_GetFontVMetrics(&face->info,&asc,&desc,&gap);
    CGFloat s=scale_for(f,face);if(a)*a=asc*s;if(d)*d=-desc*s;if(l)*l=gap*s;
}
CGFloat mw_bfont_cap_height(NSFont *f) { CGRect r=mw_bfont_bounds(f,mw_bfont_glyph(f,'H'));return CGRectGetMaxY(r); }
CGFloat mw_bfont_x_height(NSFont *f) { CGRect r=mw_bfont_bounds(f,mw_bfont_glyph(f,'x'));return CGRectGetMaxY(r); }
unsigned mw_bfont_upem(NSFont *f) { const struct Face *face=select_face(f);return face?face->upem:0; }
CFIndex mw_bfont_glyph_count(NSFont *f) { const struct Face *face=select_face(f);return face?face->info.numGlyphs:0; }
CFDataRef mw_bfont_table(NSFont *f,uint32_t tag) {
    const struct Face *face=select_face(f);size_t len=0;const unsigned char *p=table(face,tag,&len);
    return p?(CFDataRef)[[NSData alloc] initWithBytes:p length:(NSUInteger)len]:NULL;
}
CFArrayRef mw_bfont_tables(NSFont *f) {
    const struct Face *face=select_face(f);if(!face||face->size<12)return NULL;
    unsigned n=u16(face->data+4);if(n>(face->size-12)/16||n>256)return NULL;
    uint32_t tags[256];for(unsigned i=0;i<n;i++)tags[i]=u32(face->data+12+16*i);
    return _mwCFArrayCreateRawTags(tags,n);
}
/* Enumerate the selected Unicode cmap's candidate ranges, using the same
 * glyph lookup as CTFontGetGlyphsForCharacters to filter holes and glyph 0.
 * This is for the three immutable bundled faces, not arbitrary input fonts. */
#include "fonts/cmap_ranges.h"
typedef struct { NSMutableCharacterSet *set; const struct Face *face; } MWFontCoverage;
static void add_cmap_span(void *ctx,unsigned lo,unsigned hi) {
    MWFontCoverage *coverage=ctx;
    unsigned first=0;BOOL in=NO;
    for(unsigned cp=lo;cp<=hi;cp++){
        BOOL has=!(cp>=0xd800 && cp<=0xdfff) && stbtt_FindGlyphIndex(&coverage->face->info,(int)cp)!=0;
        if(has && !in){first=cp;in=YES;}
        else if(!has && in){[coverage->set addCharactersInRange:NSMakeRange(first,cp-first)];in=NO;}
    }
    if(in)[coverage->set addCharactersInRange:NSMakeRange(first,hi+1-first)];
}
CFCharacterSetRef mw_bfont_charset(NSFont *f) {
    const struct Face *face=select_face(f);
    NSMutableCharacterSet *set=[[NSMutableCharacterSet alloc] init];
    if(face && face->info.index_map>=0 && (size_t)face->info.index_map<face->size){
        MWFontCoverage coverage={set,face};
        mw_cmap_ranges(face->data+face->info.index_map,face->size-(size_t)face->info.index_map,
                       add_cmap_span,&coverage);
    }
    NSCharacterSet *snapshot=[set copy];[set release];return (CFCharacterSetRef)snapshot;
}
CGPathRef mw_bfont_path(NSFont *f,CGGlyph g,const CGAffineTransform *transform) {
    const struct Face *face=select_face(f);if(!valid(face,g))return NULL;
    stbtt_vertex *vertices=NULL;int n=stbtt_GetGlyphShape(&face->info,g,&vertices);
    CGMutablePathRef p=CGPathCreateMutable();CGFloat s=scale_for(f,face);BOOL contour=NO;
    for(int i=0;i<n;i++) { const stbtt_vertex *v=vertices+i;
        switch(v->type){case STBTT_vmove:if(contour)CGPathCloseSubpath(p);CGPathMoveToPoint(p,transform,v->x*s,v->y*s);contour=YES;break;
        case STBTT_vline:CGPathAddLineToPoint(p,transform,v->x*s,v->y*s);break;
        case STBTT_vcurve:CGPathAddQuadCurveToPoint(p,transform,v->cx*s,v->cy*s,v->x*s,v->y*s);break;
        case STBTT_vcubic:CGPathAddCurveToPoint(p,transform,v->cx*s,v->cy*s,v->cx1*s,v->cy1*s,v->x*s,v->y*s);break;}
    }
    if(contour)CGPathCloseSubpath(p);if(vertices)stbtt_FreeShape(&face->info,vertices);return p;
}
void mw_bfont_draw(NSFont *f,CGContextRef c,const CGGlyph *glyphs,const CGPoint *positions,size_t n) {
    if(!c||!glyphs||!positions||!n)return;
    CGPathRef original=CGContextCopyPath(c);CGAffineTransform tm=CGContextGetTextMatrix(c);
    CGContextBeginPath(c);
    for(size_t i=0;i<n;i++) {
        CGAffineTransform m=CGAffineTransformConcat(CGAffineTransformMakeTranslation(positions[i].x,positions[i].y),tm);
        m=_mwCGContextFontOrigin(c,m);
        CGPathRef p=mw_bfont_path(f,glyphs[i],&m);if(p){CGContextAddPath(c,p);CGPathRelease(p);}
    }
    CGContextFillPath(c);if(original){CGContextAddPath(c,original);CGPathRelease(original);}
}
static uint32_t codepoint_at(NSString *s,NSUInteger *i) {
    uint32_t cp=[s characterAtIndex:*i];if(cp>=0xd800&&cp<=0xdbff&&*i+1<[s length]){uint32_t b=[s characterAtIndex:*i+1];if(b>=0xdc00&&b<=0xdfff){cp=0x10000+((cp-0xd800)<<10)+(b-0xdc00);(*i)++;}}
    return cp;
}
CGFloat mw_bfont_width(NSFont *f,NSString *s) {
    CGFloat width=0;for(NSUInteger i=0;i<[s length];i++)width+=mw_bfont_advance(f,mw_bfont_glyph(f,codepoint_at(s,&i)));return width;
}
void mw_bfont_draw_text(NSFont *f,CGContextRef c,NSString *s,CGColorRef col,CGPoint p) {
    if(!c||![s length])return;NSUInteger n=[s length];if(n>SIZE_MAX/sizeof(CGPoint))return;
    CGGlyph *g=malloc(n*sizeof(*g));CGPoint *pos=malloc(n*sizeof(*pos));if(!g||!pos){free(g);free(pos);return;}
    size_t k=0;for(NSUInteger i=0;i<n;i++){g[k]=mw_bfont_glyph(f,codepoint_at(s,&i));pos[k]=p;p.x+=mw_bfont_advance(f,g[k]);k++;}
    CGContextSaveGState(c);CGContextSetTextMatrix(c,CGAffineTransformIdentity);if(col)CGContextSetFillColorWithColor(c,col);mw_bfont_draw(f,c,g,pos,k);CGContextRestoreGState(c);free(g);free(pos);
}

#include "fonts/design_metrics.h"
/* CGFont metrics are in design space. Bundled face identity is resolved
 * from the same logical NSFont as the existing glyph lookup. */
static const struct Face *design_face(CGFontRef f) {
    return f && mw_bfont_enabled()?select_face((NSFont *)f):NULL;
}
static CGFloat design_scale(CGFontRef f) {
    CGFloat s=f?CTFontGetSize((CTFontRef)f):0;
    return s>0?CGFontGetUnitsPerEm(f)/s:0;
}
static int vertical(CGFontRef f,int which) {
    if (!f) return 0;
    const struct Face *face=design_face(f);
    if (face) { int a,d,l;stbtt_GetFontVMetrics(&face->info,&a,&d,&l);return which==0?a:which==1?d:l; }
    CTFontRef c=(CTFontRef)f;
    return (int)round((which==0?CTFontGetAscent(c):which==1?-CTFontGetDescent(c):CTFontGetLeading(c))*design_scale(f));
}
int CGFontGetAscent(CGFontRef f){return vertical(f,0);}
int CGFontGetDescent(CGFontRef f){return vertical(f,1);}
int CGFontGetLeading(CGFontRef f){return vertical(f,2);}
static int font_height(CGFontRef f,int cap){
    if (!f) return 0;
    const struct Face *face=design_face(f);
    if(face){
        size_t n=0;const unsigned char *p=table(face,0x4f532f32,&n);
        int a=0,b=0,c=0,d=0;stbtt_GetCodepointBox(&face->info,cap?'H':'x',&a,&b,&c,&d);
        return mw_font_os2_height(p,n,cap,d);
    }
    return (int)round((cap?CTFontGetCapHeight((CTFontRef)f):CTFontGetXHeight((CTFontRef)f))*design_scale(f));
}
int CGFontGetCapHeight(CGFontRef f){return font_height(f,1);}
int CGFontGetXHeight(CGFontRef f){return font_height(f,0);}
static CGRect design_rect(CGRect r,CGFloat s) {
    return CGRectMake(r.origin.x*s,r.origin.y*s,r.size.width*s,r.size.height*s);
}
CGRect CGFontGetFontBBox(CGFontRef f){
    if (!f) return CGRectZero;
    const struct Face *face=design_face(f);
    if(face){int a,b,c,d;stbtt_GetFontBoundingBox(&face->info,&a,&b,&c,&d);return CGRectMake(a,b,c-a,d-b);}
    return design_rect(CTFontGetBoundingBox((CTFontRef)f),design_scale(f));
}
static bool glyph_range(CGFontRef f,const CGGlyph *gs,size_t n,const void *out) {
    if (!f || (n && (!gs || !out))) return false;
    size_t limit=CGFontGetNumberOfGlyphs(f);
    for(size_t i=0;i<n;i++) if(gs[i]>=limit)return false;
    return true;
}
bool CGFontGetGlyphAdvances(CGFontRef f,const CGGlyph *gs,size_t n,int *out){
    if(!glyph_range(f,gs,n,out))return false;
    const struct Face *face=design_face(f); CGFloat s=face?0:design_scale(f);
    for(size_t i=0;i<n;i++) {
        if(face){stbtt_GetGlyphHMetrics(&face->info,gs[i],out+i,NULL);}
        else {CGSize a={0}; CTFontGetAdvancesForGlyphs((CTFontRef)f,0,gs+i,&a,1);out[i]=(int)round(a.width*s);}
    }return true;
}
bool CGFontGetGlyphBBoxes(CGFontRef f,const CGGlyph *gs,size_t n,CGRect *out){
    if(!glyph_range(f,gs,n,out))return false;
    const struct Face *face=design_face(f);CGFloat s=face?0:design_scale(f);
    for(size_t i=0;i<n;i++) {
        if(face){int a,b,c,d;out[i]=stbtt_GetGlyphBox(&face->info,gs[i],&a,&b,&c,&d)?CGRectMake(a,b,c-a,d-b):CGRectZero;}
        else {CGRect r=CGRectZero;CTFontGetBoundingRectsForGlyphs((CTFontRef)f,0,gs+i,&r,1);out[i]=design_rect(r,s);}
    }return true;
}
BOOL mw_bfont_underline(NSFont *f,BOOL thickness,CGFloat *out) {
    const struct Face *face=select_face(f);if(!face)return NO;
    size_t n=0;const uint8_t *p=table(face,0x706f7374,&n);
    return mw_font_post_line(p,n,face->upem,f.pointSize,thickness,out);
}
