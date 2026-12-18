/* Darwin ARM64 fixture. The only observed process is a child copy of this
 * program. No command interpreter or unrelated Windows process is used. */
#include <dispatch/dispatch.h>
#include <mach/mach.h>
#include <spawn.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;
#define CHECK(e) do { if (!(e)) { fprintf(stderr,"FAIL %d: %s\n",__LINE__,#e); return 1; } } while (0)

typedef struct {
    dispatch_source_t source;
    dispatch_semaphore_t ready, canceled;
    int errors, calls, registered, cancels;
    unsigned long data;
} State;
static int wait_signal(dispatch_semaphore_t sem) {
    return (int)dispatch_semaphore_wait(sem,dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC));
}
static void registration(void *info) { ++((State *)info)->registered; }
static void canceled(void *info) {
    State *s = info;
    ++s->cancels;
    dispatch_semaphore_signal(s->canceled);
}
static void event(void *info) {
    State *s = info;
    ++s->calls;
    s->data = dispatch_source_get_data(s->source);
    dispatch_semaphore_signal(s->ready);
}
static void receive(void *info) {
    State *s = info;
    mach_port_t name = (mach_port_t)dispatch_source_get_handle(s->source);
    mach_msg_empty_rcv_t msg;
    int result = mach_msg(&msg.header, MACH_RCV_MSG | MACH_RCV_TIMEOUT, 0, sizeof msg, name, 0, 0);
    if (result || msg.header.msgh_id != 100 + s->calls || msg.header.msgh_local_port != name ||
        s->registered != 1) ++s->errors;
    event(s);
}
static void arm(State *s, dispatch_source_t source, dispatch_function_t handler) {
    s->source = source;
    s->ready = dispatch_semaphore_create(0);
    s->canceled = dispatch_semaphore_create(0);
    dispatch_set_context(source,s);
    dispatch_source_set_event_handler_f(source,handler);
    dispatch_source_set_registration_handler_f(source,registration);
    dispatch_source_set_cancel_handler_f(source,canceled);
}
static int finish(State *s) {
    dispatch_source_cancel(s->source);
    dispatch_source_cancel(s->source);
    CHECK(!wait_signal(s->canceled) && s->cancels == 1 && dispatch_source_testcancel(s->source));
    dispatch_release(s->source);
    dispatch_release(s->ready);
    dispatch_release(s->canceled);
    return 0;
}
static int send_to(mach_port_t port, int id) {
    mach_msg_header_t msg = {.msgh_bits=MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND,0),
                             .msgh_remote_port=port,.msgh_id=id,.msgh_size=sizeof(msg)};
    return mach_msg_send(&msg);
}
static int check_mach(dispatch_queue_t queue) {
    mach_port_options_t options = {.flags=MPO_INSERT_SEND_RIGHT};
    mach_port_t port;
    CHECK(!mach_port_construct(mach_task_self(),&options,0,&port));
    CHECK(!dispatch_source_create(DISPATCH_SOURCE_TYPE_MACH_RECV,port,1,queue));
    CHECK(!send_to(port,100) && !send_to(port,101));
    dispatch_source_t src = dispatch_source_create(DISPATCH_SOURCE_TYPE_MACH_RECV,port,0,queue);
    CHECK(src && dispatch_source_get_handle(src) == port && !dispatch_source_get_mask(src));
    State s = {0};
    arm(&s,src,receive);
    CHECK(dispatch_get_context(src) == &s);
    CHECK(dispatch_semaphore_wait(s.ready,dispatch_time(DISPATCH_TIME_NOW,10*NSEC_PER_MSEC)));
    dispatch_activate(src);
    CHECK(!wait_signal(s.ready) && !wait_signal(s.ready) && s.calls == 2 && !s.errors);
    dispatch_suspend(src);
    CHECK(!send_to(port,102));
    CHECK(dispatch_semaphore_wait(s.ready,dispatch_time(DISPATCH_TIME_NOW,10*NSEC_PER_MSEC)));
    dispatch_resume(src);
    CHECK(!wait_signal(s.ready) && s.calls == 3 && !s.errors);
    CHECK(!finish(&s));

    /* Re-registering the same receive right after cancellation must work. */
    State fresh = {0};
    src = dispatch_source_create(DISPATCH_SOURCE_TYPE_MACH_RECV,port,0,queue);
    CHECK(src);
    arm(&fresh,src,receive);
    dispatch_resume(src);
    CHECK(!send_to(port,100) && !wait_signal(fresh.ready) && !fresh.errors);
    CHECK(!mach_port_destruct(mach_task_self(),port,-1,0));
    CHECK(dispatch_source_testcancel(src) && !finish(&fresh));
    CHECK(!dispatch_source_create(DISPATCH_SOURCE_TYPE_MACH_RECV,port,0,queue));
    puts("DISPATCH MACH OK: prequeued messages, queue rearming, suspend/resume, cancellation and dead rights");
    return 0;
}
static int check_proc(dispatch_queue_t queue, char *self) {
    char *args[] = {self, "--dispatch-child", NULL};
    pid_t pid;
    CHECK(!posix_spawn(&pid,self,NULL,NULL,args,environ) && pid > 0);
    CHECK(!dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC,pid,DISPATCH_PROC_FORK,queue));
    dispatch_source_t src = dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC,pid,DISPATCH_PROC_EXIT,queue);
    CHECK(src && dispatch_source_get_handle(src) == (uintptr_t)pid &&
          dispatch_source_get_mask(src) == DISPATCH_PROC_EXIT);
    State s = {0};
    arm(&s,src,event);
    dispatch_resume(src);
    CHECK(!wait_signal(s.ready) && s.calls == 1 && s.registered == 1 && s.data == DISPATCH_PROC_EXIT);
    int status;
    CHECK(waitpid(pid,&status,0) == pid && WIFEXITED(status) && WEXITSTATUS(status) == 23);
    CHECK(!dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC,pid,DISPATCH_PROC_EXIT,queue));
    CHECK(!finish(&s));
    puts("DISPATCH PROC OK: tracked child exit, one-shot delivery and independent waitpid");
    return 0;
}
int main(int argc, char **argv) {
    if (argc == 2 && !strcmp(argv[1],"--dispatch-child")) { usleep(80000); return 23; }
    dispatch_queue_t q = dispatch_queue_create("scion.dispatch.test",DISPATCH_QUEUE_SERIAL);
    CHECK(q);
    State data = {0};
    dispatch_source_t normal = dispatch_source_create(DISPATCH_SOURCE_TYPE_DATA_ADD,0,0,q);
    CHECK(normal);
    arm(&data,normal,event);
    dispatch_source_merge_data(normal,5);
    dispatch_source_merge_data(normal,6);
    dispatch_resume(normal);
    CHECK(!wait_signal(data.ready) && data.data == 11 && !finish(&data));
    CHECK(!check_mach(q));
    CHECK(!check_proc(q,argv[0]));
    dispatch_release(q);
    puts("DISPATCH OK: original data sources forwarded");
    return 0;
}
