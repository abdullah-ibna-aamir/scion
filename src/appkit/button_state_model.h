/* Common ordinary button state arithmetic, independent of input handling. */
#pragma once
#include <math.h>
static inline int mw_button_state_integer(long value,int mixed) {
    return value==0?0:value<0&&mixed?-1:1;
}
static inline int mw_button_state_numeric(double value,int mixed) {
    /* Normal numeric setters convert to integer (truncate toward zero).
       Avoid overflowing a C conversion for non-finite/huge input. */
    if(isnan(value)||fabs(value)<1)return 0;
    return value<0&&mixed?-1:1;
}
static inline int mw_button_next_state(int state,int mixed) {
    state=mw_button_state_integer(state,mixed);
    return state==1?0:(mixed&&state==0?-1:1);
}
