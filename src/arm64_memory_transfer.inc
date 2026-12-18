// Local Mach queues own rights independently of the guest's visible names.
// Validate all descriptors before committing any of them, including repeated
// names. Delivery and discard both end the queue's ownership.
int fileport_queue(unsigned,const uint32_t *,uint64_t,unsigned);
static int memory_transfer(unsigned action, const uint32_t *names, uint64_t moves, unsigned count) {
    if (action > 2 || !names || !count || count > 64) return 4;
    if ((names[0]>>28)==7) return fileport_queue(action,names,moves,count);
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

// A Windows section handle always covers the whole object. Never grant a
// shorter companion entry or a write-only entry whose Windows view would
// imply extra access. The temporary read-only view is not a guest mapping.
static bool whole_ipc_section(HANDLE file, uint64_t size, unsigned rights) {
    if (!file || file == INVALID_HANDLE_VALUE || !size || size > (1ull << 34) ||
        (size & 16383) || (rights != 1 && rights != 3)) return false;
    void *view = MapViewOfFile(file,FILE_MAP_READ,0,0,0);
    if (!view) return false;
    MEMORY_BASIC_INFORMATION region{};
    bool valid = VirtualQuery(view,&region,sizeof(region)) && region.Type == MEM_MAPPED &&
                 region.AllocationBase == view && region.RegionSize == size;
    UnmapViewOfFile(view);
    return valid;
}

// Called only by the spawning host for its own reply. The child supplies
// neither the source names nor the target process. Validation and commit
// share the lock with vm_map and mach_port_deallocate. In case of resource
// failure the child cleans up the issued subset on channel revocation.
int ipc_export_memory(HANDLE child, unsigned count, const uint32_t *names, const unsigned *required,
                      const unsigned *moves, const unsigned *queued, HANDLE *sections, uint64_t *sizes, unsigned *rights,
                      volatile LONG *issued) {
    if (!count || count > 64) return -45;
    std::lock_guard<std::mutex> lock(memory_mutex);
    MemoryEntry *items[64]{};
    for (unsigned i=0; i<count; ++i) {
        auto it = entries.find(names[i]);
        if (it == entries.end() || (!required[i] && !queued[i]) || required[i] < moves[i] ||
            it->second.refs < required[i] || it->second.queued < queued[i]) return -22;
        auto &entry = it->second;
        if (!whole_ipc_section(entry.file,entry.size,entry.rights)) return -45;
        items[i] = &entry;
    }
    for (unsigned i=0; i<count; ++i) {
        const auto &entry = *items[i];
        DWORD access = SECTION_QUERY | SECTION_MAP_READ;
        if (entry.rights & 2) access |= SECTION_MAP_WRITE;
        HANDLE copy = nullptr;
        if (!DuplicateHandle(GetCurrentProcess(),entry.file,child,&copy,access,FALSE,0)) return -12;
        sections[i] = copy;
        sizes[i] = entry.size;
        rights[i] = entry.rights;
        __atomic_store_n(issued,(LONG)i+1,__ATOMIC_RELEASE);
    }
    for (unsigned i=0; i<count; ++i) {
        auto &entry = *items[i];
        entry.refs -= moves[i];
        entry.queued -= queued[i];
        if (!entry.refs && !entry.queued) {
            CloseHandle(entry.file);
            entries.erase(names[i]);
        }
    }
    return 0;
}

void ipc_drop_queued(const uint32_t *names,unsigned n) {
    if (n) memory_transfer(2,names,0,n);
}

// Broker imports start as queued references. Use them only for the
// immediate outgoing grant and unwind on a full queue or failed send.
bool relay_take(const uint32_t *names,unsigned count) {
    return !memory_transfer(1,names,0,count);
}
void relay_release(const uint32_t *names,unsigned count) {
    for (unsigned i=0;i<count;++i) release_memory(self_task(),names[i]);
}

// Validate the entire batch and commit moves only after every entry is
// proven to be a whole section minted by this channel's parent.
int child_tickets(uint64_t channel,unsigned count,const uint32_t *names,
                  const unsigned *moves,const unsigned *required,uint32_t *tickets,unsigned *rights) {
    if (!channel || !count || count>64) return -45;
    std::lock_guard<std::mutex> lock(memory_mutex);
    for (unsigned i=0;i<count;++i) {
        auto it=entries.find(names[i]);
        if (it==entries.end() || !required[i] || required[i]<moves[i] ||
            it->second.refs<required[i]) return -22;
        auto &m=it->second;
        if (!m.lease || m.lease->channel!=channel || m.lease->length!=m.size ||
            !whole_ipc_section(m.file,m.size,m.rights)) return -45;
        tickets[i]=m.lease->ticket;
        rights[i]=m.rights;
    }
    for (unsigned i=0;i<count;++i) {
        auto it=entries.find(names[i]);
        auto &m=it->second;
        m.refs-=moves[i];
        if (!m.refs && !m.queued) {
            CloseHandle(m.file);
            entries.erase(it);
        }
    }
    return 0;
}

// The parent-owned grant page is read-only in the receiving child. New
// local names remain inaccessible until the guest consumes the message.
bool ipc_import_memory(unsigned count, const HANDLE *sections, const uint64_t *sizes,
                       const unsigned *rights, const unsigned *aliases, uint32_t *names) {
    if (!count || count > 64) return false;
    for (unsigned i=0; i<count; ++i) {
        DWORD flags = 0;
        if (!aliases[i] || aliases[i] > 64 || !GetHandleInformation(sections[i],&flags) ||
            (flags & HANDLE_FLAG_INHERIT) || !whole_ipc_section(sections[i],sizes[i],rights[i])) return false;
        for (unsigned j=0; j<i; ++j) if (sections[i] == sections[j]) return false;
    }
    std::lock_guard<std::mutex> lock(memory_mutex);
    if (count > 0x70000000u-next_name) return false;
    unsigned inserted = 0;
    try {
        for (; inserted<count; ++inserted) {
            const unsigned i = inserted;
            names[i] = next_name+i;
            entries.emplace(names[i],MemoryEntry{sections[i],sizes[i],0,(int)rights[i],aliases[i]});
        }
    } catch (...) {
        while (inserted) entries.erase(names[--inserted]);
        return false;
    }
    next_name += count;
    return true;
}
