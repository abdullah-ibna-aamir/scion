/* Exercise a live, read-only IOSurface grant from an LPAC child to its
 * broker. The only payload on the channel is a port, never pixel bytes. */
#import <Cocoa/Cocoa.h>
#import <CoreVideo/CoreVideo.h>
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/wait.h>
#include <unistd.h>

typedef struct __IOSurface *Surface;
extern NSString *const kIOSurfaceWidth, *const kIOSurfaceHeight;
extern NSString *const kIOSurfaceBytesPerElement, *const kIOSurfacePixelFormat;
extern Surface IOSurfaceCreate(CFDictionaryRef);
extern mach_port_t IOSurfaceCreateMachPort(Surface);
extern Surface IOSurfaceLookupFromMachPort(mach_port_t);
extern size_t IOSurfaceGetWidth(Surface), IOSurfaceGetHeight(Surface), IOSurfaceGetBytesPerRow(Surface);
extern uint32_t IOSurfaceGetPixelFormat(Surface);
extern void *IOSurfaceGetBaseAddress(Surface);
extern int IOSurfaceLock(Surface,uint32_t,uint32_t *), IOSurfaceUnlock(Surface,uint32_t,uint32_t *);
extern mach_port_t bootstrap_port;
extern int CGSSetDenyWindowServerConnections(_Bool);
extern int SetApplicationIsDaemon(unsigned char);
extern kern_return_t bootstrap_look_up(mach_port_t,const char *,mach_port_t *);
extern kern_return_t bootstrap_check_in(mach_port_t,const char *,mach_port_t *);

#define CHECK(x) do { if (!(x)) { fprintf(stderr,"FAIL surface channel %d: %s\n",__LINE__,#x); return 1; } } while (0)
enum { request=1101, grant, hello, frame, redraw, ready, done, width=37, height=19, bgra=0x42475241 };
typedef struct {
    mach_msg_header_t h;
    mach_msg_body_t body;
    mach_msg_port_descriptor_t port;
    mach_msg_audit_trailer_t audit;
} Packet;
enum { payload = offsetof(Packet,audit), timeout = 6000 };

static int sendPacket(mach_port_t dest, int id, mach_port_t right) {
    int complex = id==grant || id==frame;
    Packet p = {0};
    p.h.msgh_remote_port = dest;
    p.h.msgh_id = id;
    p.h.msgh_size = payload;
    p.h.msgh_bits = MACH_MSGH_BITS(id==grant ? MACH_MSG_TYPE_MOVE_SEND_ONCE : MACH_MSG_TYPE_COPY_SEND,0);
    if (complex) {
        p.h.msgh_bits |= MACH_MSGH_BITS_COMPLEX;
        p.body.msgh_descriptor_count = 1;
        p.port.name = right;
        p.port.disposition = id==grant ? MACH_MSG_TYPE_MOVE_RECEIVE : MACH_MSG_TYPE_MOVE_SEND;
    } else if (right) {
        p.h.msgh_local_port = right;
        p.h.msgh_bits |= MACH_MSGH_BITS(0,id==request ? MACH_MSG_TYPE_MAKE_SEND_ONCE : MACH_MSG_TYPE_MAKE_SEND);
    }
    return mach_msg(&p.h,MACH_SEND_MSG|MACH_SEND_TIMEOUT,payload,0,0,timeout,0);
}
static int receivePacket(mach_port_t dest, pid_t peer, int id, Packet *p) {
    int options = MACH_RCV_MSG | MACH_RCV_TIMEOUT | MACH_RCV_TRAILER_ELEMENTS(MACH_RCV_TRAILER_AUDIT);
    CHECK(!mach_msg(&p->h,options,0,sizeof(*p),dest,timeout,0));
    CHECK(p->h.msgh_id == id && p->h.msgh_size == payload && p->audit.msgh_audit.val[5] == (uint32_t)peer);
    if (id==grant || id==frame) {
        CHECK(MACH_MSGH_BITS_IS_COMPLEX(p->h.msgh_bits) && p->body.msgh_descriptor_count == 1);
        CHECK(p->port.type == MACH_MSG_PORT_DESCRIPTOR && MACH_PORT_VALID(p->port.name));
        CHECK(p->port.disposition == (id==grant ? MACH_MSG_TYPE_PORT_RECEIVE : MACH_MSG_TYPE_PORT_SEND));
    } else CHECK(!MACH_MSGH_BITS_IS_COMPLEX(p->h.msgh_bits));
    return 0;
}
static int pixels(Surface s, int number, int writing) {
    CHECK(s && IOSurfaceGetWidth(s)==width && IOSurfaceGetHeight(s)==height && IOSurfaceGetPixelFormat(s)==bgra);
    size_t row = IOSurfaceGetBytesPerRow(s);
    CHECK(row >= width*4 && !IOSurfaceLock(s,writing ? 2 : 1,NULL));
    uint8_t *data = IOSurfaceGetBaseAddress(s);
    CHECK(data);
    for (unsigned y=0; y<height; ++y) for (unsigned x=0; x<width*4; ++x) {
        uint8_t expected = x%4==3 ? 255 : (uint8_t)(x + y*13 + number*59);
        if (writing) data[y*row+x] = expected;
        else CHECK(data[y*row+x] == expected);
    }
    CHECK(!IOSurfaceUnlock(s,writing ? 2 : 1,NULL));
    return 0;
}
/* Restricted workers have no desktop access. They still need paced
 * display callbacks or a client can exhaust memory queuing frames. */
static uint64_t firstTick, sixthTick;
static unsigned ticks;
static CVReturn tick(CVDisplayLinkRef link, const CVTimeStamp *now, const CVTimeStamp *next,
                     CVOptionFlags input, CVOptionFlags *output, void *context) {
    unsigned n=__atomic_load_n(&ticks,__ATOMIC_RELAXED);
    if (!n) firstTick=now->hostTime;
    if (n==5) sixthTick=now->hostTime;
    __atomic_store_n(&ticks,n+1,__ATOMIC_RELEASE);
    return kCVReturnSuccess;
}

static int producer(char *service) {
    mach_port_t task=mach_task_self(), server, reply;
    CHECK(!bootstrap_look_up(bootstrap_port,service,&server));
    CHECK(!mach_port_allocate(task,MACH_PORT_RIGHT_RECEIVE,&reply));
    CHECK(!sendPacket(server,request,reply));
    Packet p;
    CHECK(!receivePacket(reply,getppid(),grant,&p));
    mach_port_t a=p.port.name;
    CHECK(!receivePacket(a,getppid(),hello,&p));
    mach_port_t b=p.h.msgh_remote_port;
    NSDictionary *props = @{kIOSurfaceWidth:@(width), kIOSurfaceHeight:@(height),
                             kIOSurfaceBytesPerElement:@4, kIOSurfacePixelFormat:@(bgra)};
    Surface surface=IOSurfaceCreate((__bridge CFDictionaryRef)props);
    CHECK(!pixels(surface,1,1));
    mach_port_t port=IOSurfaceCreateMachPort(surface);
    CHECK(MACH_PORT_VALID(port));
    CHECK(!sendPacket(b,frame,port));
    CHECK(!IOSurfaceLookupFromMachPort(port)); /* MOVE_SEND consumed the name. */
    CHECK(!receivePacket(a,getppid(),redraw,&p));
    CHECK(!pixels(surface,2,1) && !sendPacket(b,ready,0));
    CHECK(!receivePacket(a,getppid(),done,&p));
    CFRelease(surface);
    CVDisplayLinkRef display=NULL;
    CHECK(!CVDisplayLinkCreateWithActiveCGDisplays(&display));
    CHECK(!CVDisplayLinkSetOutputCallback(display,tick,NULL) && !CVDisplayLinkStart(display));
    for (unsigned i=0;i<200 && __atomic_load_n(&ticks,__ATOMIC_ACQUIRE)<6;++i) usleep(10000);
    CHECK(!CVDisplayLinkStop(display));
    CVDisplayLinkRelease(display);
    printf("WORKER DISPLAY: %u callbacks, first five intervals %llu us\n",ticks,
           (unsigned long long)((sixthTick-firstTick)/1000));
    CHECK(ticks >= 6 && sixthTick >= firstTick + 50000000);
    CHECK(!mach_port_deallocate(task,b) && !mach_port_destroy(task,a));
    CHECK(!mach_port_deallocate(task,server) && !mach_port_destroy(task,reply));
    return 0;
}
int main(int argc, char **argv) {
    @autoreleasepool {
        // Neither the trusted broker nor a role-free LPAC fixture is an
        // audited, policy-locked Chromium worker. No desktop transition is
        // available merely because an isolation environment is present.
        CHECK(CGSSetDenyWindowServerConnections(0) != 0 &&
              CGSSetDenyWindowServerConnections(1) != 0);
        CHECK(SetApplicationIsDaemon(0) != 0 && SetApplicationIsDaemon(1) != 0);
        if (argc==2) return producer(argv[1]);
        CHECK(argc==1 && getenv("SCION_PROBE_CONTAINER_SID"));
        char name[72];
        snprintf(name,sizeof(name),"org.scion.surface.%d",getpid());
        mach_port_t task=mach_task_self(), service, a, b;
        CHECK(!bootstrap_check_in(bootstrap_port,name,&service));
        char *args[]={argv[0],name,NULL};
        pid_t child;
        CHECK(!posix_spawn(&child,argv[0],NULL,NULL,args,NULL));
        Packet p;
        CHECK(!receivePacket(service,child,request,&p));
        CHECK(!mach_port_allocate(task,MACH_PORT_RIGHT_RECEIVE,&a));
        CHECK(!mach_port_insert_right(task,a,a,MACH_MSG_TYPE_MAKE_SEND));
        CHECK(!mach_port_allocate(task,MACH_PORT_RIGHT_RECEIVE,&b));
        CHECK(!sendPacket(a,hello,b) && !sendPacket(p.h.msgh_remote_port,grant,a));
        CHECK(!receivePacket(b,child,frame,&p));
        Surface view=IOSurfaceLookupFromMachPort(p.port.name);
        CHECK(view && IOSurfaceLock(view,0,NULL)==KERN_PROTECTION_FAILURE);
        mach_vm_address_t addr=0;
        int rw=VM_PROT_READ|VM_PROT_WRITE;
        CHECK(mach_vm_map(task,&addr,4096,0,VM_FLAGS_ANYWHERE,p.port.name,0,FALSE,rw,rw,VM_INHERIT_NONE)
              == KERN_INVALID_RIGHT && !addr);
        CHECK(!mach_port_deallocate(task,p.port.name));
        CHECK(!pixels(view,1,0) && !sendPacket(a,redraw,0));
        CHECK(!receivePacket(b,child,ready,&p) && !pixels(view,2,0));
        CHECK(!sendPacket(a,done,0));
        int status=-1;
        CHECK(waitpid(child,&status,0)==child && !status);
        CHECK(!pixels(view,2,0));
        CFRelease(view);
        CHECK(!mach_port_deallocate(task,a) && !mach_port_destroy(task,b) && !mach_port_destroy(task,service));
        puts("SURFACE CHANNEL OK: LPAC producer, two live BGRA frames and read-only post-exit view");
        return 0;
    }
}
