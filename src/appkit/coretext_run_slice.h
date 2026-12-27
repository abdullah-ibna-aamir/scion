/* Pure ordinary run-local slice, UTF-16 drawable slot and geometry helpers. */
#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <math.h>
#include "coretext_typesetter_model.h"
static inline bool mw_ct_run_slice(long count, long start, long length, long *end) {
    long actual;
    if (!mw_ct_typesetter_slice(count,start,length,&actual)) return false;
    *end=start+actual; return true;
}
static inline bool mw_ct_run_drawable_slot(uint16_t unit,uint16_t previous,bool hasPrevious) {
    return unit!=0xffff && !(hasPrevious && unit>=0xdc00u && unit<=0xdfffu &&
                            previous>=0xd800u && previous<=0xdbffu);
}
static inline double mw_ct_run_slice_width(double left,double right) {
    return fmax(0,right-left);
}
