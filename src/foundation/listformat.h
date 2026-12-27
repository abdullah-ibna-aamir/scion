/* Ordinary CLDR-style conjunction lists.  The locale set is explicit:
 * en-US, en-AU/GB/CA, fr, de, it, pt, nl, ru, ko, ja and zh.  Other
 * identifiers fall back to US English; full CLDR contextual grammar is not
 * claimed.  Match case-insensitive language and country subtags. */
#ifndef SCION_LISTFORMAT_H
#define SCION_LISTFORMAT_H
#include <stddef.h>
#include <stdbool.h>
typedef struct { const char *pair, *middle, *end; } MWListPattern;
static inline unsigned char mw_list_lower(unsigned char c) {
    return c >= 'A' && c <= 'Z' ? c + 'a' - 'A' : c;
}
static inline bool mw_list_delimiter(char c) { return !c || c=='-' || c=='_' || c=='@' || c=='.'; }
static inline bool mw_list_subtag(const char *s, size_t n, const char *tag) {
    size_t i=0;
    while (i<n && tag[i] && mw_list_lower((unsigned char)s[i])==(unsigned char)tag[i]) ++i;
    return i==n && !tag[i];
}
static inline MWListPattern mw_list_pattern(const char *locale) {
    if (!locale) locale="";
    size_t lang=0;
    while (!mw_list_delimiter(locale[lang])) ++lang;
    if (mw_list_subtag(locale,lang,"en")) {
        const char *p=locale+lang;
        while (*p=='-' || *p=='_') {
            ++p;
            size_t n=0; while (!mw_list_delimiter(p[n])) ++n;
            if (mw_list_subtag(p,n,"au") || mw_list_subtag(p,n,"gb") || mw_list_subtag(p,n,"ca"))
                return (MWListPattern){" and ",", "," and "};
            p+=n;
        }
    }
    if (mw_list_subtag(locale,lang,"fr")) return (MWListPattern){" et ",", "," et "};
    if (mw_list_subtag(locale,lang,"de")) return (MWListPattern){" und ",", "," und "};
    if (mw_list_subtag(locale,lang,"it") || mw_list_subtag(locale,lang,"pt")) return (MWListPattern){" e ",", "," e "};
    if (mw_list_subtag(locale,lang,"nl")) return (MWListPattern){" en ",", "," en "};
    if (mw_list_subtag(locale,lang,"ru")) return (MWListPattern){" и ",", "," и "};
    if (mw_list_subtag(locale,lang,"ko")) return (MWListPattern){" 및 ",", "," 및 "};
    if (mw_list_subtag(locale,lang,"ja")) return (MWListPattern){"、","、","、"};
    if (mw_list_subtag(locale,lang,"zh")) return (MWListPattern){"和","、","和"};
    return (MWListPattern){" and ",", ",", and "};
}
static inline const char *mw_list_separator(MWListPattern p,size_t count,size_t index) {
    if (!index || index>=count) return "";
    return count==2 ? p.pair : index==count-1 ? p.end : p.middle;
}
#endif
