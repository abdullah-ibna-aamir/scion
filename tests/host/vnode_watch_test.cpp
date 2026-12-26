// Portable unit test for the exact state machine used by the Windows ARM64
// adapter. Does not simulate or claim to test Windows filesystem notifications.
#include "../../src/native_vnode_watch.h"
#include <cstdio>
#define EXPECT(x) do { if (!(x)) { std::fprintf(stderr, "line %d: %s\n", __LINE__, #x); return 1; } } while(0)
int main() {
    NativeVnodeSnapshot initial{};
    initial.write=1; initial.size=7; initial.name=19; initial.links=1;
    VnodeEvent w;
    w.configure(initial, V_WRITE|V_EXTEND, 1, 0, true);
    EXPECT(w.pending == 0);
    auto grown=initial; ++grown.size; ++grown.write;
    w.configure(grown, V_WRITE|V_EXTEND, 2, 0x20, true);
    EXPECT(w.pending == (V_WRITE|V_EXTEND) && w.udata == 2 && w.flags == 0x20);
    w.observe(grown);
    EXPECT(w.pending == (V_WRITE|V_EXTEND)); // latched until consumed
    w.pending=0;
    w.observe(grown);
    EXPECT(w.pending == 0);
    auto shrunk=grown; --shrunk.size; ++shrunk.write;
    w.observe(shrunk);
    EXPECT(w.pending == V_WRITE);
    w.configure(shrunk, V_RENAME|V_DELETE, 3, 0, true);
    EXPECT(w.pending == 0); // removed interests can't leak into updated mask
    auto renamed=shrunk; ++renamed.name;
    w.observe(renamed);
    EXPECT(w.pending == V_RENAME);
    auto removed=renamed; removed.deleted=true; removed.links=0;
    w.configure(removed, V_RENAME|V_DELETE, 4, 0, false);
    EXPECT(w.pending == (V_RENAME|V_DELETE) && !w.enabled);
    // Adding an interest after a change is not retroactive.
    VnodeEvent narrow;
    narrow.configure(initial,V_RENAME,5,0,true);
    narrow.configure(grown,V_EXTEND,6,0,true);
    EXPECT(narrow.pending == 0);
    std::puts("VNODE STATE OK: registration baseline, pending update, narrowing, coalescing, rename/delete, no retroactive extension");
}
