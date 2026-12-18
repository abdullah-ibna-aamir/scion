#pragma once

/* A watcher only observes a local receive right. The caller owns no Port
 * pointer and must recheck the full name after a slot has been reused. */
enum { SCION_PORT_SLOTS = 4096 };
typedef void (*ScionPortEvent)(unsigned name, int dead);
int scion_port_watch(unsigned name, ScionPortEvent event);
/* Dispatch and CF independently observe the same queue. */
int scion_dispatch_port_watch(unsigned name, ScionPortEvent event);
