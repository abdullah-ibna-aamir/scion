/* Serialized Unicode document text. Generic input detects its BOM,
 * otherwise big-endian; explicit encodings select byte order directly.
 * Generic external output uses a little-endian signature. */
#ifndef SCION_FOUNDATION_WIDETEXT_H
#define SCION_FOUNDATION_WIDETEXT_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
enum MWTextEndian { MWTextAuto, MWTextBig, MWTextLittle };
static inline uint32_t mw_wide_read(const unsigned char *p,unsigned width,bool be) {
    uint32_t c=0;
    for(unsigned j=0;j<width;j++)c=(c<<8)|p[be?j:width-1-j];
    return c;
}
static inline void mw_wide_write(unsigned char *p,unsigned width,bool be,uint32_t c) {
    for(unsigned j=0;j<width;j++){p[be?width-1-j:j]=(unsigned char)c;c>>=8;}
}
static inline bool mw_wide_scalar(uint32_t c) {
    return c<=0x10ffff && !(c>=0xd800 && c<=0xdfff);
}
/* Measure or decode into UTF16 units; capacity and written count units. */
static inline bool mw_wide_decode(const unsigned char *bytes,size_t n,unsigned width,
                                  enum MWTextEndian order,uint16_t *out,size_t capacity,size_t *written) {
    if((width!=2&&width!=4)||(n&&!bytes)||n%width)return false;
    bool be=order!=MWTextLittle;
    size_t i=0,k=0;
    if(order==MWTextAuto && n>=width) {
        if(mw_wide_read(bytes,width,true)==0xfeff)i=width;
        else if(mw_wide_read(bytes,width,false)==0xfeff){i=width;be=false;}
    }
    while(i<n) {
        uint32_t c=mw_wide_read(bytes+i,width,be);i+=width;
        if(width==2 && c>=0xd800 && c<=0xdbff) {
            if(n-i<2)return false;
            uint32_t d=mw_wide_read(bytes+i,2,be);
            if(d<0xdc00||d>0xdfff)return false;
            i+=2;c=0x10000+((c-0xd800)<<10)+(d-0xdc00);
        }
        if(!mw_wide_scalar(c))return false;
        size_t units=c>=0x10000?2:1;
        if(units>capacity-k)return false;
        if(out) {
            if(units==1)out[k]=(uint16_t)c;
            else {c-=0x10000;out[k]=(uint16_t)(0xd800+(c>>10));out[k+1]=(uint16_t)(0xdc00+(c&1023));}
        }
        k+=units;
    }
    *written=k;return true;
}
/* Non-external length estimates omit the BOM and terminator. */
static inline bool mw_wide_encode(const uint16_t *text,size_t n,unsigned width,
                                  enum MWTextEndian order,bool external,bool lossy,
                                  unsigned char *out,size_t capacity,size_t *written) {
    if((width!=2&&width!=4)||(n&&!text))return false;
    bool be=order==MWTextBig;
    size_t k=0;
    if(order==MWTextAuto && external) {
        if(width>capacity)return false;
        if(out)mw_wide_write(out,width,be,0xfeff);
        k=width;
    }
    for(size_t i=0;i<n;i++) {
        uint32_t c=text[i];
        if(c>=0xd800 && c<=0xdbff && i+1<n && text[i+1]>=0xdc00 && text[i+1]<=0xdfff)
            c=0x10000+((c-0xd800)<<10)+(text[++i]-0xdc00);
        else if(!mw_wide_scalar(c)) {
            if(!lossy)return false;
            c=0xfffd;
        }
        size_t len=width==2&&c>=0x10000?4:width;
        if(len>capacity-k)return false;
        if(out) {
            if(width==2 && c>=0x10000) {
                c-=0x10000;mw_wide_write(out+k,2,be,0xd800+(c>>10));
                mw_wide_write(out+k+2,2,be,0xdc00+(c&1023));
            } else mw_wide_write(out+k,width,be,c);
        }
        k+=len;
    }
    *written=k;return true;
}
#endif
