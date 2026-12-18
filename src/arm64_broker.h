#pragma once
#include <memory>

// An allocation ticket never leaves its original channel. Every local
// companion and mapped view keeps the same lease until its last use.
namespace spawn_ipc {
struct Lease {
    uint64_t channel;
    uint32_t ticket;
    uint64_t length;
};
using LeasePtr = std::shared_ptr<Lease>;
HANDLE new_section(uint64_t size,unsigned rights,LeasePtr &lease);
}
namespace native_platform {
int child_tickets(uint64_t channel, unsigned count, const uint32_t *names,
                  const unsigned *moves, const unsigned *required, uint32_t *tickets, unsigned *rights);
}
