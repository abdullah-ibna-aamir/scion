#pragma once
#include "native_vnode.h"

/* Darwin NOTE_* values for the native Windows vnode adapter. */
static constexpr uint32_t V_DELETE=1, V_WRITE=2, V_EXTEND=4, V_ATTRIB=8, V_LINK=16, V_RENAME=32, V_REVOKE=64;
struct VnodeEvent {
    NativeVnodeSnapshot state{};
    uint32_t interest = 0, pending = 0;
    uint64_t udata = 0;
    uint16_t flags = 0;
    bool enabled = true;

    void observe(const NativeVnodeSnapshot &now) {
        uint32_t changes=0;
        auto &prev=state;
        if (now.deleted && !prev.deleted) changes |= V_DELETE;
        if (now.write != prev.write || now.size != prev.size) changes |= V_WRITE;
        if (now.size > prev.size) changes |= V_EXTEND;
        if (now.attributes != prev.attributes || (now.change != prev.change && !(changes & V_WRITE))) changes |= V_ATTRIB;
        if (now.links != prev.links) changes |= V_LINK;
        if (now.name && prev.name && now.name != prev.name) changes |= V_RENAME;
        pending |= changes & interest;
        state = now;
    }

    void configure(const NativeVnodeSnapshot &now, uint32_t requested, uint64_t cookie,
                   uint16_t options, bool active) {
        // EV_ADD updates a registration in place. Collect changes observed under the
        // previous mask before changing it, retaining only notes still requested.
        // A newly constructed watch has no prior interests, so this only sets a baseline.
        observe(now);
        pending &= requested;
        interest = requested;
        udata = cookie;
        flags = options;
        enabled = active;
    }
};
