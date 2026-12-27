/* Public NSString bounded document conversion. No C-string termination.
 * Traverse only the selected UTF-16 range, with a two-unit scalar window. */
#ifndef SCION_FOUNDATION_BOUNDEDTEXT_H
#define SCION_FOUNDATION_BOUNDEDTEXT_H
#include "utf8text.h"
#include "widetext.h"
enum MWBoundedEncoding { MWAscii, MWLatin1, MWUtf8, MWUtf16, MWUtf32 };
typedef uint16_t (*MWUnitAt)(void *,size_t);
typedef struct { size_t units,bytes; } MWEncodedPrefix;
static inline MWEncodedPrefix mw_encode_prefix(void *ctx,MWUnitAt unit,size_t start,size_t n,
        enum MWBoundedEncoding enc,enum MWTextEndian order,bool external,bool lossy,
        unsigned char *out,size_t budget) {
    MWEncodedPrefix r={0,0};
    if(!n)return r;
    if(!out)budget=SIZE_MAX; /* measurement, no destination byte limit */
    unsigned width=enc==MWUtf16?2:enc==MWUtf32?4:0;
    if(width && external && order==MWTextAuto) {
        if(budget<width)return r;
        if(out)mw_wide_write(out,width,false,0xfeff);
        r.bytes=width;
    }
    while(r.units<n) {
        uint16_t a[2]={unit(ctx,start+r.units),0};
        size_t count=1,written=0;
        if(a[0]>=0xd800&&a[0]<=0xdbff&&n-r.units>1) {
            a[1]=unit(ctx,start+r.units+1);
            if(a[1]>=0xdc00&&a[1]<=0xdfff)count=2;
        }
        unsigned char b[4];
        if(enc==MWUtf8) {
            if(!mw_text_utf8_encode(a,count,lossy,b,sizeof b,&written))break;
        } else if(width) {
            if(!mw_wide_encode(a,count,width,order,false,lossy,b,sizeof b,&written))break;
        } else {
            unsigned limit=enc==MWAscii?127:255;
            if(a[0]>limit&&!lossy)break;
            b[0]=a[0]<=limit?(unsigned char)a[0]:'?';
            written=1;
        }
        if(written>budget-r.bytes)break;
        if(out)for(size_t j=0;j<written;j++)out[r.bytes+j]=b[j];
        r.bytes+=written;r.units+=count;
    }
    return r;
}
#endif
