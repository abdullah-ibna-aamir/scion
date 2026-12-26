/* Foundation bitmap wire format: BMP, then indexed nonempty planes. */
#ifndef MW_CHARSET_BITMAP_H
#define MW_CHARSET_BITMAP_H
#include "charsetplanes.h"
static inline NSData *mw_cp_data(const MWCPSet *s) {
    NSMutableData *data=[NSMutableData dataWithCapacity:MW_CP_BYTES];
    uint8_t buf[MW_CP_BYTES];
    for(unsigned p=0;p<MW_CP_PLANES;p++){
        if(p && !mw_cp_plane(s,p))continue;
        if(p){uint8_t tag=(uint8_t)p;[data appendBytes:&tag length:1];}
        for(unsigned i=0;i<MW_CP_BYTES;i++)buf[i]=mw_cp_byte(s,p,i);
        [data appendBytes:buf length:MW_CP_BYTES];
    }
    return data;
}
static inline void mw_cp_import(MWCPSet *s,NSData *data) {
    const uint8_t *bytes=[data bytes];NSUInteger n=[data length],off=0;
    if(!n)return;
    for(unsigned p=0;;){
        NSUInteger remain=n-off, count=remain<MW_CP_BYTES?remain:MW_CP_BYTES;
        if(p && count!=MW_CP_BYTES)break;
        if(p<MW_CP_PLANES){
            if(!s->bits[p]){s->bits[p]=calloc(MW_CP_BYTES,1);if(!s->bits[p])abort();}
            memcpy(s->bits[p],bytes+off,count);
        }
        off+=count;if(off==n)break;
        p=bytes[off++];if(p==0 || p>=MW_CP_PLANES || off==n)break;
    }
}
static inline uint32_t mw_cp_string_scalar(NSString *str,NSUInteger *i,NSUInteger n) {
    uint32_t c=[str characterAtIndex:*i];
    if(c>=0xd800 && c<=0xdbff && *i+1<n){
        uint32_t t=[str characterAtIndex:*i+1];
        if(t>=0xdc00 && t<=0xdfff){(*i)++;return 0x10000+((c-0xd800)<<10)+(t-0xdc00);}
    }
    return c;
}
#endif
