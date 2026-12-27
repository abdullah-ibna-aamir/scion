/* Numeric enum values of the ordinary public NSCompositingOperation and
 * CGBlendMode contracts. Highlight has no Quartz equivalent. */
#ifndef MW_NSGRAPHICS_STATE_H
#define MW_NSGRAPHICS_STATE_H
static inline int mw_context_cg_blend(unsigned op) {
    if(op<=1)return 16+(int)op;
    if(op==2)return 0;
    if(op>=3&&op<=10)return 18+(int)op-3;
    if(op==11)return 26;
    if(op==13)return 27;
    if(op>=14&&op<=28)return 1+(int)op-14;
    return 0;
}
static inline unsigned mw_context_ns_composite(int blend) {
    if(blend>=1&&blend<=15)return 14+(unsigned)blend-1;
    if(blend>=16&&blend<=17)return (unsigned)blend-16;
    if(blend>=18&&blend<=25)return 3+(unsigned)blend-18;
    if(blend==26)return 11;
    if(blend==27)return 13;
    return 2;
}
#endif
