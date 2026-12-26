/* Candidate Unicode spans of stb's selected subtable in Scion's pinned
 * bundled faces. Leaf membership still comes from stbtt_FindGlyphIndex. */
#ifndef MW_CMAP_RANGES_H
#define MW_CMAP_RANGES_H
typedef void (*MWCmapSpan)(void *,unsigned,unsigned);
static inline unsigned mw_cm16(const unsigned char *p) {return ((unsigned)p[0]<<8)|p[1];}
static inline unsigned mw_cm32(const unsigned char *p) {return (mw_cm16(p)<<16)|mw_cm16(p+2);}
static inline void mw_cm_span(MWCmapSpan cb,void *ctx,unsigned lo,unsigned hi) {
    if(lo<=hi && lo<0x110000u)cb(ctx,lo,hi<0x110000u?hi:0x10ffffu);
}
static inline void mw_cmap_ranges(const unsigned char *m,size_t avail,MWCmapSpan cb,void *ctx) {
    if(avail<4)return;
    unsigned fmt=mw_cm16(m);
    if((fmt==12 || fmt==13) && avail>=16){
        size_t len=mw_cm32(m+4);unsigned n=mw_cm32(m+12);
        if(len>=16 && len<=avail && n<=(len-16)/12)
            for(unsigned g=0;g<n;g++)mw_cm_span(cb,ctx,mw_cm32(m+16+12*g),mw_cm32(m+20+12*g));
    }else if(fmt==4 && avail>=16){
        size_t len=mw_cm16(m+2);unsigned n=mw_cm16(m+6)/2;
        if(len>=16 && len<=avail && n<=(len-16)/8)
            for(unsigned g=0;g<n;g++)mw_cm_span(cb,ctx,mw_cm16(m+16+2*n+2*g),mw_cm16(m+14+2*g));
    }else if(fmt==0 && avail>=262 && mw_cm16(m+2)>=262){mw_cm_span(cb,ctx,0,255);}
    else if(fmt==6 && avail>=10){
        unsigned n=mw_cm16(m+8),lo=mw_cm16(m+6); size_t len=mw_cm16(m+2);
        if(n && len<=avail && len>=10 && n<=(len-10)/2)mw_cm_span(cb,ctx,lo,lo+n-1);
    }
}
#endif
