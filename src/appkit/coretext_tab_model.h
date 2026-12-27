/* Nearest ordinary left tab geometry; other stops retain the old fallback. */
#pragma once
#include <stdbool.h>
#include <math.h>
#include "coretext_typesetter_model.h"
static inline double mw_ct_tab_candidate(double pen, double chosen, double candidate) {
    return isfinite(candidate) && candidate > pen && candidate < chosen ? candidate : chosen;
}
static inline double mw_ct_tab_advance_for_stop(double pen, double chosen, bool left, double interval) {
    return left && isfinite(chosen) && chosen > pen ? chosen - pen : mw_ct_repeating_tab_advance(pen, interval);
}
