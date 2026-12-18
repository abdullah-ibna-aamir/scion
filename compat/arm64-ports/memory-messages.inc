/* One optional 16-byte out-of-line data descriptor may follow the
 * bounded array of 12-byte port descriptors. Only copied bytes cross. */
extern int scion_memory_transfer(unsigned, const uint32_t *, uint64_t, unsigned)
    __attribute__((weak_import));
enum { MEMORY_QUEUE, MEMORY_DELIVER, MEMORY_DISCARD };
static int transfer_identity_locked(mach_msg_port_descriptor_t *,unsigned);
#include "ool.inc"

static int memory_message(mach_msg_header_t *h, size_t bytes, unsigned action) {
    if (!scion_memory_transfer || bytes < sizeof(mach_msg_base_t)) return MACH_SEND_INVALID_TYPE;
    mach_msg_base_t *b = (void *)h;
    unsigned count = b->body.msgh_descriptor_count;
    mach_msg_port_descriptor_t *desc = (void *)(b+1);
    if (!count || count > 64 || count > (bytes - sizeof(*b)) / sizeof(*desc))
        return MACH_SEND_INVALID_TYPE;
    if (ool_tail(h,bytes)) --count;
    if (action!=MEMORY_QUEUE && count==1 && desc[0].pad2==0x5349 && !memory_entry(desc[0].name))
        return transfer_identity_locked(desc,action);
    uint32_t names[64];
    uint64_t moves = 0;
    unsigned memory = 0;
    mach_msg_port_descriptor_t *channel = NULL;
    for (unsigned i=0; i<count; ++i) {
        if (desc[i].type != MACH_MSG_PORT_DESCRIPTOR) return MACH_SEND_INVALID_TYPE;
        int relay=desc[i].pad2==RELAY_MARKER && !memory_entry(desc[i].name) && !file_entry(desc[i].name);
        if ((desc[i].disposition == MACH_MSG_TYPE_MOVE_RECEIVE || relay) && action != MEMORY_QUEUE && !channel) {
            channel = &desc[i];
            if (action == MEMORY_DELIVER) {
                int result = transfer_channel_locked(channel,3);
                if (result) return result;
            }
            continue;
        }
        if (desc[i].disposition == MACH_MSG_TYPE_MOVE_SEND) moves |= 1ull << memory;
        else if (desc[i].disposition != MACH_MSG_TYPE_COPY_SEND) return MACH_SEND_INVALID_TYPE;
        if (!memory_entry(desc[i].name) && !file_entry(desc[i].name)) return MACH_SEND_INVALID_RIGHT;
        names[memory++] = desc[i].name;
    }
    if (memory && scion_memory_transfer(action,names,moves,memory))
        return action == MEMORY_DELIVER ? (MACH_RCV_BODY_ERROR | MACH_MSG_IPC_SPACE) : MACH_SEND_INVALID_RIGHT;
    if (action == MEMORY_DELIVER)
        for (unsigned i=0; i<count; ++i) if (channel != &desc[i]) desc[i].disposition = MACH_MSG_TYPE_PORT_SEND;
    if (channel && (channel->pad2 == 0x5343 || channel->pad2 == RELAY_MARKER))
        return transfer_channel_locked(channel,action);
    return 0;
}

static void destroy_memory_descriptors(mach_msg_header_t *h) {
    if (h->msgh_size < sizeof(mach_msg_base_t)) return;
    mach_msg_base_t *b = (void *)h;
    unsigned count = b->body.msgh_descriptor_count;
    mach_msg_port_descriptor_t *desc = (void *)(b+1);
    if (count > 64 || count > (h->msgh_size-sizeof(*b))/sizeof(*desc)) return;
    mach_msg_ool_descriptor_t *ool=ool_tail(h,h->msgh_size);
    if (ool) {
        --count;
        if (ool->address && ool->size && ool->deallocate) {
            mach_vm_deallocate(mach_task_self(),(uintptr_t)ool->address,ool->size);
            ool->address=NULL;
            ool->deallocate=0;
            ool->size=0;
        }
    }
    for (unsigned i=0; i<count; ++i) {
        if (desc[i].type != MACH_MSG_PORT_DESCRIPTOR) break;
        if (desc[i].disposition == MACH_MSG_TYPE_MOVE_SEND &&
            (memory_entry(desc[i].name) || file_entry(desc[i].name) || (desc[i].name>>28)==5)) {
            mach_port_deallocate(mach_task_self(),desc[i].name);
            desc[i].name = MACH_PORT_NULL;
        } else if (desc[i].disposition == MACH_MSG_TYPE_MOVE_RECEIVE) {
            mach_port_mod_refs(mach_task_self(),desc[i].name,MACH_PORT_RIGHT_RECEIVE,-1);
            desc[i].name = MACH_PORT_NULL;
        }
    }
}
