/* Sparse Unicode plane bitmaps. Each allocated plane stores exceptions to
 * inverted's default value. Caller supplies allocation/string primitives. */
#ifndef MW_CHARSET_PLANES_H
#define MW_CHARSET_PLANES_H
enum { MW_CP_PLANES = 17, MW_CP_BYTES = 8192, MW_CP_LIMIT = 0x110000 };
typedef struct { uint8_t *bits[MW_CP_PLANES]; int inverted; } MWCPSet;
static inline void mw_cp_free(MWCPSet *s) {
    for (unsigned p=0;p<MW_CP_PLANES;p++) free(s->bits[p]);
}
static inline uint8_t mw_cp_byte(const MWCPSet *s,unsigned p,unsigned i) {
    return (s->bits[p]?s->bits[p][i]:0) ^ (s->inverted?255:0);
}
static inline int mw_cp_has(const MWCPSet *s,uint32_t cp) {
    return cp<MW_CP_LIMIT && (mw_cp_byte(s,cp>>16,(cp&65535)>>3)&(1u<<(cp&7)))!=0;
}
static inline int mw_cp_plane(const MWCPSet *s,unsigned p) {
    if(p>=MW_CP_PLANES)return 0;
    if(!s->bits[p])return s->inverted;
    for(unsigned i=0;i<MW_CP_BYTES;i++)if(mw_cp_byte(s,p,i))return 1;
    return 0;
}
static inline void mw_cp_range(MWCPSet *s,uint64_t loc,uint64_t len,int add) {
    if(loc>=MW_CP_LIMIT || !len)return;
    uint32_t start=(uint32_t)loc, end=start+(uint32_t)(len>MW_CP_LIMIT-loc?MW_CP_LIMIT-loc:len);
    int set=!!add!=!!s->inverted;
    while(start<end){
        unsigned p=start>>16, limit=(p+1u)<<16;
        unsigned first=start&65535, last=(end<limit?end:limit)-(p<<16);
        uint8_t *b=s->bits[p];
        if(!b && set){ s->bits[p]=b=calloc(MW_CP_BYTES,1); if(!b)abort(); }
        if(b){
            while(first<last && (first&7)){uint8_t m=1u<<(first&7); if(set)b[first>>3]|=m;else b[first>>3]&=(uint8_t)~m;first++;}
            unsigned n=(last-first)>>3;
            if(n){memset(b+(first>>3),set?255:0,n);first+=n*8;}
            while(first<last){uint8_t m=1u<<(first&7);if(set)b[first>>3]|=m;else b[first>>3]&=(uint8_t)~m;first++;}
        }
        start=(p<<16)+last;
    }
}
static inline void mw_cp_copy(MWCPSet *to,const MWCPSet *from) {
    to->inverted=from->inverted;
    for(unsigned p=0;p<MW_CP_PLANES;p++)if(from->bits[p]){
        to->bits[p]=malloc(MW_CP_BYTES); if(!to->bits[p])abort();
        memcpy(to->bits[p],from->bits[p],MW_CP_BYTES);
    }
}
/* Evaluate union/intersection from sparse actual bits; an absent right plane is empty.
 * Inputs may alias (self-assignment); later bytes still use the original inversion. */
static inline void mw_cp_combine(MWCPSet *s,const MWCPSet *other,int intersect) {
    if(s==other)return;
    const int inv=intersect?(s->inverted && other->inverted):(s->inverted || other->inverted);
    for(unsigned p=0;p<MW_CP_PLANES;p++){
        if(!s->bits[p]&&!other->bits[p])continue;
        uint8_t *out=malloc(MW_CP_BYTES);if(!out)abort();
        int any=0;
        for(unsigned i=0;i<MW_CP_BYTES;i++){
            uint8_t a=mw_cp_byte(s,p,i),b=mw_cp_byte(other,p,i);
            out[i]=(intersect?(a&b):(a|b))^(inv?255:0); any|=out[i];
        }
        free(s->bits[p]);if(!any){free(out);out=0;}s->bits[p]=out;
    }
    s->inverted=inv;
}
#endif
