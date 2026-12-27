#ifndef MW_CORETEXT_POST_TABLE_H
#define MW_CORETEXT_POST_TABLE_H
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
#include <string.h>
/* Fixed Macintosh standard glyph-name order specified by the public Apple
 * TrueType Reference Manual and OpenType post specification. */
static const char *const mw_ct_post_standard[258]={
    ".notdef",".null","nonmarkingreturn","space","exclam","quotedbl","numbersign","dollar",
    "percent","ampersand","quotesingle","parenleft","parenright","asterisk","plus","comma",
    "hyphen","period","slash","zero","one","two","three","four",
    "five","six","seven","eight","nine","colon","semicolon","less",
    "equal","greater","question","at","A","B","C","D",
    "E","F","G","H","I","J","K","L",
    "M","N","O","P","Q","R","S","T",
    "U","V","W","X","Y","Z","bracketleft","backslash",
    "bracketright","asciicircum","underscore","grave","a","b","c","d",
    "e","f","g","h","i","j","k","l",
    "m","n","o","p","q","r","s","t",
    "u","v","w","x","y","z","braceleft","bar",
    "braceright","asciitilde","Adieresis","Aring","Ccedilla","Eacute","Ntilde","Odieresis",
    "Udieresis","aacute","agrave","acircumflex","adieresis","atilde","aring","ccedilla",
    "eacute","egrave","ecircumflex","edieresis","iacute","igrave","icircumflex","idieresis",
    "ntilde","oacute","ograve","ocircumflex","odieresis","otilde","uacute","ugrave",
    "ucircumflex","udieresis","dagger","degree","cent","sterling","section","bullet",
    "paragraph","germandbls","registered","copyright","trademark","acute","dieresis","notequal",
    "AE","Oslash","infinity","plusminus","lessequal","greaterequal","yen","mu",
    "partialdiff","summation","product","pi","integral","ordfeminine","ordmasculine","Omega",
    "ae","oslash","questiondown","exclamdown","logicalnot","radical","florin","approxequal",
    "Delta","guillemotleft","guillemotright","ellipsis","nonbreakingspace","Agrave","Atilde","Otilde",
    "OE","oe","endash","emdash","quotedblleft","quotedblright","quoteleft","quoteright",
    "divide","lozenge","ydieresis","Ydieresis","fraction","currency","guilsinglleft","guilsinglright",
    "fi","fl","daggerdbl","periodcentered","quotesinglbase","quotedblbase","perthousand","Acircumflex",
    "Ecircumflex","Aacute","Edieresis","Egrave","Iacute","Icircumflex","Idieresis","Igrave",
    "Oacute","Ocircumflex","apple","Ograve","Uacute","Ucircumflex","Ugrave","dotlessi",
    "circumflex","tilde","macron","breve","dotaccent","ring","cedilla","hungarumlaut",
    "ogonek","caron","Lslash","lslash","Scaron","scaron","Zcaron","zcaron",
    "brokenbar","Eth","eth","Yacute","yacute","Thorn","thorn","minus",
    "multiply","onesuperior","twosuperior","threesuperior","onehalf","onequarter","threequarters","franc",
    "Gbreve","gbreve","Idotaccent","Scedilla","scedilla","Cacute","cacute","Ccaron",
    "ccaron","dcroat",
};
typedef struct { const unsigned char *bytes; size_t length; } MWCTPostName;
typedef struct {
    const unsigned char *table; size_t size,storage;
    unsigned count,customCount; bool format1;
} MWCTPostTable;
static inline unsigned mw_ct_post_u16(const unsigned char *p){return ((unsigned)p[0]<<8)|p[1];}
static inline bool mw_ct_post_open(const unsigned char *d,size_t len,unsigned expected,MWCTPostTable *v) {
    *v=(MWCTPostTable){0};
    if(!d||len<32)return false;
    unsigned major=mw_ct_post_u16(d),minor=mw_ct_post_u16(d+2);
    if(major==1&&minor==0&&expected==258){*v=(MWCTPostTable){d,len,32,258,0,true};return true;}
    if(major!=2||minor!=0||len<34)return false;
    unsigned count=mw_ct_post_u16(d+32);
    if(!count||count!=expected||count>(len-34)/2)return false;
    size_t storage=34+2*(size_t)count,at=storage;unsigned custom=0;
    for(unsigned i=0;i<count;i++){unsigned index=mw_ct_post_u16(d+34+2*i);if(index>=258&&index-257>custom)custom=index-257;}
    /* Validate referenced Pascal strings (name indices are ordinals). */
    for(unsigned i=0;i<custom;i++){
        if(at>=len)return false;
        size_t n=d[at++];if(!n||n>len-at)return false;
        for(size_t k=0;k<n;k++)if(!d[at+k]||d[at+k]>127)return false;
        at+=n;
    }
    *v=(MWCTPostTable){d,len,storage,count,custom,false};return true;
}
static inline unsigned mw_ct_post_index(const MWCTPostTable *v,unsigned glyph) {
    return v->format1?glyph:mw_ct_post_u16(v->table+34+2*glyph);
}
static inline bool mw_ct_post_name(const MWCTPostTable *v,unsigned glyph,MWCTPostName *out) {
    *out=(MWCTPostName){0};
    if(!v->table||glyph>=v->count)return false;
    unsigned idx=mw_ct_post_index(v,glyph);
    if(idx<258){const char *s=mw_ct_post_standard[idx];*out=(MWCTPostName){(const unsigned char *)s,strlen(s)};return true;}
    unsigned want=idx-258;size_t at=v->storage;
    if(want>=v->customCount)return false;
    for(unsigned k=0;k<want;k++)at+=1+v->table[at];
    *out=(MWCTPostName){v->table+at+1,v->table[at]};return true;
}
static inline bool mw_ct_post_lookup_found(const MWCTPostTable *v,const unsigned char *s,size_t n,unsigned *glyph) {
    *glyph=0;
    if(!v->table||!s||!n||n>255)return false;
    unsigned idx=UINT32_MAX;
    for(unsigned k=0;k<258;k++)if(strlen(mw_ct_post_standard[k])==n&&!memcmp(mw_ct_post_standard[k],s,n)){idx=k;break;}
    if(idx==UINT32_MAX) {
        size_t at=v->storage;
        for(unsigned k=0;k<v->customCount;k++){
            size_t len=v->table[at++];
            if(len==n&&!memcmp(v->table+at,s,n)){idx=k+258;break;}
            at+=len;
        }
    }
    if(idx==UINT32_MAX)return false;
    for(unsigned g=0;g<v->count;g++)if(mw_ct_post_index(v,g)==idx){*glyph=g;return true;}
    return false;
}
static inline unsigned mw_ct_post_lookup(const MWCTPostTable *v,const unsigned char *s,size_t n) {
    unsigned glyph=0;mw_ct_post_lookup_found(v,s,n,&glyph);return glyph;
}
#endif
