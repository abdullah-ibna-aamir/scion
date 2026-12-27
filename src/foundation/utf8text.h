/* Ordinary UTF-8 text representation, with length rather than C-string
 * termination. Strict mode rejects unpaired UTF-16 surrogates and
 * ill-formed input bytes; lossy output substitutes U+FFFD. */
#ifndef SCION_FOUNDATION_UTF8TEXT_H
#define SCION_FOUNDATION_UTF8TEXT_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

static inline bool mw_text_utf8_valid(const unsigned char *s,size_t n) {
    for(size_t i=0;i<n;) {
        unsigned a=s[i++];
        if(a<0x80)continue;
        unsigned count;
        if(a>=0xc2 && a<=0xdf)count=1;
        else if(a>=0xe0 && a<=0xef)count=2;
        else if(a>=0xf0 && a<=0xf4)count=3;
        else return false;
        if(count>n-i)return false;
        unsigned b=s[i];
        if((a==0xe0 && b<0xa0)||(a==0xed && b>=0xa0)||
           (a==0xf0 && b<0x90)||(a==0xf4 && b>=0x90))return false;
        for(unsigned j=0;j<count;++j)if((s[i+j]&0xc0)!=0x80)return false;
        i+=count;
    }
    return true;
}
/* out==NULL measures exact byte count up to capacity. No implicit terminator. */
static inline bool mw_text_utf8_encode(const uint16_t *s,size_t n,bool lossy,
                                       unsigned char *out,size_t capacity,size_t *written) {
    size_t k=0;
    for(size_t i=0;i<n;++i) {
        uint32_t c=s[i];
        if(c>=0xd800 && c<=0xdbff && i+1<n && s[i+1]>=0xdc00 && s[i+1]<=0xdfff) {
            c=0x10000+((c-0xd800)<<10)+(s[++i]-0xdc00);
        } else if(c>=0xd800 && c<=0xdfff) {
            if(!lossy)return false;
            c=0xfffd;
        }
        unsigned char b[4];size_t len;
        if(c<0x80){b[0]=(unsigned char)c;len=1;}
        else if(c<0x800){b[0]=(unsigned char)(0xc0|(c>>6));b[1]=(unsigned char)(0x80|(c&63));len=2;}
        else if(c<0x10000){b[0]=(unsigned char)(0xe0|(c>>12));b[1]=(unsigned char)(0x80|((c>>6)&63));b[2]=(unsigned char)(0x80|(c&63));len=3;}
        else {b[0]=(unsigned char)(0xf0|(c>>18));b[1]=(unsigned char)(0x80|((c>>12)&63));b[2]=(unsigned char)(0x80|((c>>6)&63));b[3]=(unsigned char)(0x80|(c&63));len=4;}
        if(len>capacity-k)return false;
        if(out)for(size_t j=0;j<len;++j)out[k+j]=b[j];
        k+=len;
    }
    *written=k;return true;
}
#endif
