/* Complex messages containing local memory-entry send rights only. No
 * pointers, out-of-line data or Windows handles are taken from the body. */
extern int scion_memory_transfer(unsigned, const uint32_t *, uint64_t, unsigned)
    __attribute__((weak_import));
enum { MEMORY_QUEUE, MEMORY_DELIVER, MEMORY_DISCARD };

static int memory_message(mach_msg_header_t *h, size_t bytes, unsigned action) {
    if (!scion_memory_transfer || bytes < sizeof(mach_msg_base_t)) return MACH_SEND_INVALID_TYPE;
    mach_msg_base_t *b = (void *)h;
    unsigned count = b->body.msgh_descriptor_count;
    mach_msg_port_descriptor_t *desc = (void *)(b+1);
    if (!count || count > 64 || count > (bytes - sizeof(*b)) / sizeof(*desc))
        return MACH_SEND_INVALID_TYPE;
    uint32_t names[64];
    uint64_t moves = 0;
    for (unsigned i=0; i<count; ++i) {
        if (desc[i].type != MACH_MSG_PORT_DESCRIPTOR) return MACH_SEND_INVALID_TYPE;
        if (desc[i].disposition == MACH_MSG_TYPE_MOVE_SEND) moves |= 1ull << i;
        else if (desc[i].disposition != MACH_MSG_TYPE_COPY_SEND) return MACH_SEND_INVALID_TYPE;
        names[i] = desc[i].name;
        if (!memory_entry(names[i])) return MACH_SEND_INVALID_RIGHT;
    }
    if (scion_memory_transfer(action,names,moves,count))
        return action == MEMORY_DELIVER ? (MACH_RCV_BODY_ERROR | MACH_MSG_IPC_SPACE) : MACH_SEND_INVALID_RIGHT;
    if (action == MEMORY_DELIVER)
        for (unsigned i=0; i<count; ++i) desc[i].disposition = MACH_MSG_TYPE_PORT_SEND;
    return 0;
}

static void destroy_memory_descriptors(mach_msg_header_t *h) {
    if (h->msgh_size < sizeof(mach_msg_base_t)) return;
    mach_msg_base_t *b = (void *)h;
    unsigned count = b->body.msgh_descriptor_count;
    mach_msg_port_descriptor_t *desc = (void *)(b+1);
    if (count > 64 || count > (h->msgh_size-sizeof(*b))/sizeof(*desc)) return;
    for (unsigned i=0; i<count; ++i) {
        if (desc[i].type != MACH_MSG_PORT_DESCRIPTOR) break;
        if (desc[i].disposition == MACH_MSG_TYPE_MOVE_SEND && memory_entry(desc[i].name)) {
            mach_port_deallocate(mach_task_self(),desc[i].name);
            desc[i].name = MACH_PORT_NULL;
        }
    }
}
