/* Common Latin/Greek/Cyrillic case/diacritic-insensitive search. Fold only
 * those bounded script ranges; preserve exact other scalars. Mapping follows
 * source grapheme spans so a returned UTF-16 highlight does not split a
 * precomposed/decomposed accent or a case-fold expansion. Not ICU collation. */
#ifndef SCION_LOCALIZEDSEARCH16_H
#define SCION_LOCALIZEDSEARCH16_H
#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>
#include "grapheme16.h"
typedef struct {uint32_t scalar;unsigned count;uint32_t folded[3];} MWSearchMapping;
#include "localizedsearch16_data.h"
typedef struct {uint32_t cp;size_t start,end;} MWSearchAtom;
static inline bool mw_search_base(uint32_t c) {
    return c<=0x24f||(c>=0x370&&c<=0x52f)||(c>=0x1e00&&c<=0x1fff)||
       (c>=0x2c60&&c<=0x2c7f)||(c>=0xa640&&c<=0xa69f)||(c>=0xa720&&c<=0xa7ff)||
       (c>=0xab30&&c<=0xab6f)||(c>=0x10780&&c<=0x107bf)||(c>=0x1df00&&c<=0x1dfff);
}
static inline bool mw_search_mark(uint32_t c) {
    return (c>=0x300&&c<=0x36f)||(c>=0x1ab0&&c<=0x1aff)||(c>=0x1dc0&&c<=0x1dff)||
           (c>=0x20d0&&c<=0x20ff)||(c>=0xfe20&&c<=0xfe2f);
}
static inline unsigned mw_search_fold(uint32_t c,uint32_t out[3]) {
    size_t a=0,b=sizeof mw_search_mappings/sizeof mw_search_mappings[0];
    while(a<b){size_t m=a+(b-a)/2;const MWSearchMapping *p=&mw_search_mappings[m];
      if(c<p->scalar)b=m;else if(c>p->scalar)a=m+1;else{
          for(unsigned j=0;j<p->count;++j)out[j]=p->folded[j];
          return p->count;
      }
    }
    out[0]=c;return 1;
}
static inline uint32_t mw_search_scalar(const void *text,MWGripUnit get,size_t end,size_t *index){
    uint32_t c=get(text,(*index)++);
    if(c>=0xd800&&c<=0xdbff&&*index<end){
        uint32_t d=get(text,*index);if(d>=0xdc00&&d<=0xdfff){++*index;return 0x10000+((c-0xd800)<<10)+(d-0xdc00);}
    }
    return c;
}
static inline size_t mw_search_atoms(const void *text,MWGripUnit get,size_t n,MWSearchAtom *out){
    size_t count=0;
    for(size_t a=0;a<n;){
        size_t end=mw_g_next(text,get,n,a),pos=a;bool strip=false,first=true;
        while(pos<end){
            uint32_t c=mw_search_scalar(text,get,end,&pos);
            if(first){strip=mw_search_base(c)&&!mw_search_mark(c);first=false;}
            else if(strip&&mw_search_mark(c))continue;
            uint32_t v[3];unsigned k=mw_search_fold(c,v);
            for(unsigned j=0;j<k;++j)out[count++]=(MWSearchAtom){v[j],a,end};
        }
        a=end;
    }
    return count;
}
static inline MWGSpan mw_search_first(MWSearchAtom *hay,size_t n,MWSearchAtom *needle,size_t m,size_t *failure){
    if(!m||m>n)return (MWGSpan){SIZE_MAX,0};
    failure[0]=0;
    for(size_t i=1,k=0;i<m;++i){
        while(k&&needle[k].cp!=needle[i].cp)k=failure[k-1];
        if(needle[k].cp==needle[i].cp)++k;
        failure[i]=k;
    }
    for(size_t i=0,k=0;i<n;++i){
        while(k&&needle[k].cp!=hay[i].cp)k=failure[k-1];
        if(needle[k].cp==hay[i].cp)++k;
        if(k==m){
            size_t first=i+1-m;
            if((!first||hay[first].start!=hay[first-1].start)&&
               (i+1==n||hay[i].start!=hay[i+1].start))
               return (MWGSpan){hay[first].start,hay[i].end-hay[first].start};
            k=failure[k-1];
        }
    }
    return (MWGSpan){SIZE_MAX,0};
}
#endif
