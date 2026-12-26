#pragma once
#include <stdint.h>
/* Only metadata from a guest-owned open file handle, never host paths. */
struct NativeVnodeSnapshot {
    uint64_t write = 0, change = 0, size = 0, name = 0;
    uint32_t attributes = 0, links = 0;
    bool deleted = false;
};
bool scion_vnode_snapshot(int fd, NativeVnodeSnapshot &state);
