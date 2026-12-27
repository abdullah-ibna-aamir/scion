#ifndef MW_CORETEXT_NAME_TABLE_H
#define MW_CORETEXT_NAME_TABLE_H
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
/* Bounded read-only OpenType name directory model for the bundled OFL
 * faces. Unicode platform and Windows Unicode records are UTF-16BE. */
typedef struct { size_t offset,length; bool englishUS; } MWCTNameSlice;
static inline uint16_t mw_ct_name_u16(const unsigned char *p) {
    return (uint16_t)(((unsigned)p[0]<<8)|p[1]);
}
static inline bool mw_ct_name_utf16(const unsigned char *p,size_t n) {
    if(!n||(n&1))return false;
    for(size_t k=0;k<n;k+=2){
        uint16_t c=mw_ct_name_u16(p+k);
        if(c>=0xD800&&c<=0xDBFF){
            if(n-k<4)return false;
            uint16_t low=mw_ct_name_u16(p+k+2);
            if(low<0xDC00||low>0xDFFF)return false;
            k+=2;
        }else if(c>=0xDC00&&c<=0xDFFF)return false;
    }return true;
}
static inline bool mw_ct_name_slice(const unsigned char *table,size_t size,uint16_t wanted, int localized,MWCTNameSlice *out) {
    *out=(MWCTNameSlice){0};
    if(!table||size<6||mw_ct_name_u16(table)>1)return false;
    size_t count=mw_ct_name_u16(table+2),storage=mw_ct_name_u16(table+4);
    if(count>(size-6)/12||storage<6+count*12||storage>size)return false;
    unsigned priority=0;
    for(size_t k=0;k<count;k++){
        const unsigned char *r=table+6+k*12;
        uint16_t platform=mw_ct_name_u16(r),encoding=mw_ct_name_u16(r+2),lang=mw_ct_name_u16(r+4);
        if(mw_ct_name_u16(r+6)!=wanted)continue;
        if(platform!=0&&(platform!=3||(encoding!=1&&encoding!=10)))continue;
        size_t len=mw_ct_name_u16(r+8),off=mw_ct_name_u16(r+10);
        if(off>size-storage||len>size-storage-off||!mw_ct_name_utf16(table+storage+off,len))continue;
        bool english=platform==3&&lang==0x0409;
        unsigned candidate=localized&&english?3:platform==0?2:1;
        if(candidate<=priority)continue;
        *out=(MWCTNameSlice){storage+off,len,english};priority=candidate;
    }
    return priority!=0;
}
#endif
