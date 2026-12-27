#pragma once
#include <math.h>
#include <stdint.h>
/* Numeric weights are guest logical weights, translated to the traditional
 * 0...15 AppKit scale. A named bold face is at least 9. */
static inline int mw_font_manager_weight(double w,int bold){
    int v=!isfinite(w)?5:w<=-.7?1:w<=-.5?2:w<=-.25?3:w<-.1?4:w<.12?5:w<.27?6:w<.39?8:w<.55?9:w<.75?10:12;
    return bold&&v<9?9:v;
}
static inline int mw_font_manager_match(uint32_t actual,uint32_t requested){
    const uint32_t unbold=4u,unitalic=0x01000000u,bold=2u,italic=1u;
    if((requested&unbold)&&(actual&bold))return 0;
    if((requested&unitalic)&&(actual&italic))return 0;
    uint32_t positive=requested&~(unbold|unitalic);
    return (actual&positive)==positive;
}
static inline int mw_font_manager_weight_distance(int w,int hint){
    hint=hint<0?0:hint>15?15:hint;return w>hint?w-hint:hint-w;
}
