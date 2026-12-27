/* Standard padded Base64 decoding for ordinary binary-data serialization.
 * Feed byte or UTF-16-unit values so embedded NUL is never an end marker.
 * Complete quanta emit 1-3 bytes; whitespace/unknown letters are optional. */
#ifndef SCION_FOUNDATION_BASE64DECODE_H
#define SCION_FOUNDATION_BASE64DECODE_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
typedef struct {
    unsigned char q[4];
    unsigned count;
    bool finished;
} MWBase64Decoder;
static inline int mw_base64_digit(unsigned c) {
    if(c>='A' && c<='Z')return (int)(c-'A');
    if(c>='a' && c<='z')return (int)(c-'a'+26);
    if(c>='0' && c<='9')return (int)(c-'0'+52);
    if(c=='+')return 62;
    if(c=='/')return 63;
    if(c=='=')return 64;
    return -1;
}
static inline bool mw_base64_feed(MWBase64Decoder *d, unsigned c,
                                  bool ignore, unsigned char out[3], size_t *written) {
    *written=0;
    int digit=mw_base64_digit(c);
    if(digit<0)return ignore;
    if(d->finished)return false;
    // Padding is allowed only in the final two positions of a quantum.
    if(digit==64 && d->count<2)return false;
    if(d->count==3 && d->q[2]==64 && digit!=64)return false;
    d->q[d->count++]=(unsigned char)digit;
    if(d->count<4)return true;
    out[0]=(unsigned char)((d->q[0]<<2)|(d->q[1]>>4));
    *written=1;
    if(d->q[2]!=64) {
        out[1]=(unsigned char)((d->q[1]<<4)|(d->q[2]>>2));
        *written=2;
        if(d->q[3]!=64) {
            out[2]=(unsigned char)((d->q[2]<<6)|d->q[3]);
            *written=3;
        }
    }
    d->finished=d->q[3]==64;
    d->count=0;
    return true;
}
static inline bool mw_base64_complete(const MWBase64Decoder *d) { return d->count==0; }
#endif
