/* Ordinary in-memory logical composition with deterministic short circuit.
 * The evaluator callback supplies each child result on demand. */
#ifndef SCION_COMPOUNDPREDICATE_H
#define SCION_COMPOUNDPREDICATE_H
#include <stdbool.h>
#include <stddef.h>
typedef enum { MWPredicateNot=0, MWPredicateAnd=1, MWPredicateOr=2 } MWPredicateType;
typedef bool (*MWPredicateEvaluate)(void *context,size_t child);
static inline bool mw_compound_valid(unsigned type,size_t n) {
    return type==MWPredicateNot ? n==1 : type==MWPredicateAnd || type==MWPredicateOr;
}
static inline bool mw_compound_evaluate(unsigned type,size_t n,MWPredicateEvaluate child,void *context,bool *result) {
    if (!mw_compound_valid(type,n) || !child || !result) return false;
    if (type==MWPredicateNot) { *result=!child(context,0); return true; }
    bool identity=type==MWPredicateAnd;
    for(size_t i=0;i<n;++i) {
        if (child(context,i)!=identity) { *result=!identity; return true; }
    }
    *result=identity;
    return true;
}
#endif
