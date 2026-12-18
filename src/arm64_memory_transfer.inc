// Local Mach queues own rights independently of the guest's visible names.
// Validate all descriptors before committing any of them, including repeated
// names. Delivery and discard both end the queue's ownership.
static int memory_transfer(unsigned action, const uint32_t *names, uint64_t moves, unsigned count) {
    if (action > 2 || !names || !count || count > 64) return 4;
    struct Change { uint32_t name; unsigned count, moved; MemoryEntry *entry; };
    Change changes[64]{};
    unsigned used = 0;
    std::lock_guard<std::mutex> lock(memory_mutex);
    for (unsigned i=0; i<count; ++i) {
        const auto name = names[i];
        unsigned k = 0;
        while (k < used && changes[k].name != name) ++k;
        if (k == used) {
            auto it = entries.find(name);
            if (it == entries.end()) return 15;
            changes[used++] = Change{name,0,0,&it->second};
        }
        auto &c = changes[k];
        if (action == 0 && c.entry->refs <= c.moved) return 17;
        ++c.count;
        c.moved += (moves >> i) & 1;
        if (action != 0 && c.count > c.entry->queued) return 17;
        if (action == 1 && c.entry->refs > 65535 - c.count) return 19;
        if (action == 0 && c.entry->queued > UINT32_MAX - c.count) return 19;
    }
    for (unsigned k=0; k<used; ++k) {
        const auto &c = changes[k];
        auto &entry = *c.entry;
        if (action == 0) {
            entry.refs -= c.moved;
            entry.queued += c.count;
        } else {
            entry.queued -= c.count;
            if (action == 1) entry.refs += c.count;
            if (!entry.queued && !entry.refs) {
                CloseHandle(entry.file);
                entries.erase(c.name);
            }
        }
    }
    return 0;
}
