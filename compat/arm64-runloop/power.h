/* IOKitUser IOPMLib.h and IOKit/IOMessage.h, Darwin ARM64 C ABI subset. */
#pragma once
#include "runloop.h"
#include <stdint.h>
CFRunLoopSourceRef IOPSNotificationCreateRunLoopSource(void (*)(void *), void *);
typedef struct ScionPowerNotification *IONotificationPortRef;
IONotificationPortRef IONotificationPortCreate(uint32_t);
void IONotificationPortSetDispatchQueue(IONotificationPortRef, void *);
typedef void (*IOServiceInterestCallback)(void *, uint32_t, uint32_t, void *);
uint32_t IORegisterForSystemPower(void *, IONotificationPortRef *, IOServiceInterestCallback, uint32_t *);
int32_t IODeregisterForSystemPower(uint32_t *);
int32_t IOAllowPowerChange(uint32_t, intptr_t);
CFRunLoopSourceRef IONotificationPortGetRunLoopSource(IONotificationPortRef);
void IONotificationPortDestroy(IONotificationPortRef);
#define kIOMessageSystemWillSleep 0xe0000280u
#define kIOMessageSystemHasPoweredOn 0xe0000300u
