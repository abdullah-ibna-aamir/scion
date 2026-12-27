/* Locale-configured ordinary decimal field normalization. Input is bounded
 * UTF-8 text, separators are complete literal UTF-8 sequences. Output is
 * ASCII numeric notation; signs and currency/percent affixes are handled
 * separately by the formatter. No grouping allowed within fractional data. */
#ifndef SCION_FOUNDATION_FIELDNUMBER_H
#define SCION_FOUNDATION_FIELDNUMBER_H
#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>
static inline size_t mw_nf_len(const char *s){size_t n=0;if(s)while(s[n])n++;return n;}
static inline bool mw_nf_match(const char *s,size_t left,const char *token,size_t len){
    if(!len||len>left)return false;
    for(size_t i=0;i<len;i++)if(s[i]!=token[i])return false;
    return true;
}
static inline bool mw_nf_normalize(const char *s,size_t n,const char *decimal,const char *group,
       bool allow_floats,bool allow_group,size_t group_size,char *out,size_t capacity,bool *fraction){
    size_t dlen=mw_nf_len(decimal),glen=mw_nf_len(group),i=0,k=0,segment=0,total=0;
    bool separated=false,frac=false;
    while(i<n){
        bool digit=s[i]>='0'&&s[i]<='9';
        if(digit){
            if(k+1>=capacity)return false;
            out[k++]=s[i++];total++;if(!frac)segment++;
        }else if(!frac&&mw_nf_match(s+i,n-i,decimal,dlen)){
            if(!allow_floats||(separated&&segment!=group_size)||k+1>=capacity)return false;
            out[k++]='.';frac=true;i+=dlen;
        }else if(!frac&&allow_group&&group_size&&mw_nf_match(s+i,n-i,group,glen)){
            if(!segment||(!separated&&segment>group_size)||(separated&&segment!=group_size))return false;
            separated=true;segment=0;i+=glen;
        }else return false;
    }
    if(!total||(!frac&&separated&&segment!=group_size)||k>=capacity)return false;
    out[k]=0;if(fraction)*fraction=frac;return true;
}
/* Decode magnitude without rounding large integer fields through a double. */
static inline bool mw_nf_u64(const char*s,uint64_t *value){
    uint64_t v=0;if(!s||!*s)return false;
    for(;*s;s++){if(*s<'0'||*s>'9')return false;unsigned d=(unsigned)(*s-'0');if(v>(UINT64_MAX-d)/10)return false;v=v*10+d;}
    *value=v;return true;
}
#endif
