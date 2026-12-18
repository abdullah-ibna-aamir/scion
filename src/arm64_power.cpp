/* Suspend and resume events are consumed by a guest thread. Windows
 * callback threads never execute guest instructions or access guest TLS. */
#include "scion.h"
#include <powerbase.h>
#include <condition_variable>
#include <memory>
#include <mutex>

namespace native_platform {
namespace {
struct Subscription {
    HPOWERNOTIFY handle{};
    std::condition_variable ready;
    bool closed = false;
    int pending[8]{};
    unsigned size = 0, next = 0;
};
std::mutex subscriptions_lock;
std::map<uint64_t,std::shared_ptr<Subscription>> subscriptions;
uint64_t next_cookie = 1;
ULONG CALLBACK power_event(void *context, ULONG type, void *) {
    int value = type == PBT_APMSUSPEND ? 1 :
                (type == PBT_APMRESUMEAUTOMATIC || type == PBT_APMRESUMECRITICAL) ? 2 : 0;
    if (!value) return ERROR_SUCCESS;
    std::lock_guard<std::mutex> lock(subscriptions_lock);
    auto it = subscriptions.find((uint64_t)context);
    if (it == subscriptions.end()) return ERROR_SUCCESS;
    auto &p = *it->second;
    if (p.size == 8) { p.next = (p.next+1)%8; --p.size; }
    p.pending[(p.next+p.size++)%8] = value;
    p.ready.notify_one();
    return ERROR_SUCCESS;
}
}
uint64_t power_open() {
    auto p = std::make_shared<Subscription>();
    uint64_t id;
    {
        std::lock_guard<std::mutex> lock(subscriptions_lock);
        id = next_cookie++;
    }
    // DEVICE_NOTIFY_SUBSCRIBE_PARAMETERS is missing in older MinGW headers.
    struct Parameters { decltype(&power_event) callback; void *context; } params{power_event,(void *)id};
    constexpr DWORD callback_mode = 2; // DEVICE_NOTIFY_CALLBACK
    DWORD r = PowerRegisterSuspendResumeNotification(callback_mode,&params,&p->handle);
    TRACE("power notification registration: %lu\n",r);
    if (r != ERROR_SUCCESS) return 0;
    std::lock_guard<std::mutex> lock(subscriptions_lock);
    subscriptions.emplace(id,p);
    return id;
}
int power_wait(uint64_t id) {
    std::unique_lock<std::mutex> lock(subscriptions_lock);
    auto it = subscriptions.find(id);
    if (it == subscriptions.end()) return -1;
    auto p = it->second;
    p->ready.wait(lock,[&]{return p->size || p->closed;});
    if (p->closed) return -1;
    int result = p->pending[p->next];
    p->next = (p->next+1)%8;
    --p->size;
    return result;
}
void power_close(uint64_t id) {
    std::shared_ptr<Subscription> p;
    {
        std::lock_guard<std::mutex> lock(subscriptions_lock);
        auto it = subscriptions.find(id);
        if (it == subscriptions.end()) return;
        p = it->second;
        subscriptions.erase(it);
        p->closed = true;
        p->ready.notify_all();
    }
    PowerUnregisterSuspendResumeNotification(p->handle);
}
}
