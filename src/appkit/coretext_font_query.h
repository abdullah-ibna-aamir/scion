/* Logical symbolic trait predicates; no font inventory or environment I/O. */
#pragma once
#include <stdbool.h>
#include <stdint.h>
static inline bool mw_ct_font_symbolic_match(uint32_t actual, uint32_t wanted, bool exact) {
    return exact ? actual == wanted : (actual & wanted) == wanted;
}
static inline uint32_t mw_ct_font_requested_traits(uint32_t original, uint32_t value, uint32_t mask) {
    return (original & ~mask) | (value & mask);
}
