/* Address-only subset of SystemConfiguration/SCNetworkReachability.h. */
#pragma once
#include "runloop.h"
#include <stdint.h>
struct sockaddr;
typedef struct SCWinReachabilityObject *SCNetworkReachabilityRef;
typedef uint32_t SCNetworkReachabilityFlags;
typedef CFRunLoopTimerContext SCNetworkReachabilityContext;
typedef void (*SCNetworkReachabilityCallBack)(SCNetworkReachabilityRef, SCNetworkReachabilityFlags, void *);
enum { kSCNetworkReachabilityFlagsReachable = 1u << 1 };
SCNetworkReachabilityRef SCNetworkReachabilityCreateWithAddress(CFAllocatorRef, const struct sockaddr *);
Boolean SCNetworkReachabilityGetFlags(SCNetworkReachabilityRef, SCNetworkReachabilityFlags *);
Boolean SCNetworkReachabilitySetCallback(SCNetworkReachabilityRef, SCNetworkReachabilityCallBack, SCNetworkReachabilityContext *);
Boolean SCNetworkReachabilityScheduleWithRunLoop(SCNetworkReachabilityRef, CFRunLoopRef, CFStringRef);
Boolean SCNetworkReachabilityUnscheduleFromRunLoop(SCNetworkReachabilityRef, CFRunLoopRef, CFStringRef);
