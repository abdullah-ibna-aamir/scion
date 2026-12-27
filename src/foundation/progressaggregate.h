/* Simple explicit weighted progress model. No threads or notifications. */
#ifndef SCION_PROGRESSAGGREGATE_H
#define SCION_PROGRESSAGGREGATE_H
#include <stdbool.h>
#include <stdint.h>
typedef struct { int64_t finished; double partial; } MWProgressWeight;
typedef struct { int64_t completed; double fraction; bool finished,indeterminate; } MWProgressSnapshot;
static inline int64_t mw_progress_add(int64_t a,int64_t b) {
    if(b>0&&a>INT64_MAX-b)return INT64_MAX;
    if(b<0&&a<INT64_MIN-b)return INT64_MIN;
    return a+b;
}
static inline int64_t mw_progress_subtract_weight(int64_t n,int64_t weight) {
    if(weight<0)return n;
    return n<INT64_MIN+weight?INT64_MIN:n-weight;
}
static inline void mw_progress_weight(MWProgressWeight *sum,int64_t units,double fraction,bool finished) {
    if(units<=0)return;
    if(finished)sum->finished=mw_progress_add(sum->finished,units);
    else if(__builtin_isfinite(fraction)&&fraction>0)
        sum->partial+=(double)units*(fraction>1?1:fraction);
}
static inline bool mw_progress_indeterminate(int64_t total,int64_t done) {
    return total<0||done<0||(total==0&&done==0);
}
static inline double mw_progress_fraction(int64_t total,int64_t done,double partial) {
    if(total<=0||mw_progress_indeterminate(total,done))return 0;
    return ((double)done+partial)/(double)total;
}
static inline MWProgressSnapshot mw_progress_snapshot(int64_t total,int64_t direct,MWProgressWeight w) {
    int64_t done=mw_progress_add(direct,w.finished);
    bool indeterminate=mw_progress_indeterminate(total,done);
    return (MWProgressSnapshot){done,mw_progress_fraction(total,done,w.partial),
        total>0&&!indeterminate&&done>=total,indeterminate};
}
#endif
