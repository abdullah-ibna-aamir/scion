/* Read-only package file and private scratch handoff. Run executable from
 * FP.app/Contents/MacOS/fileport with cwd set to FP.app's parent.
 * Resources/fixture.pak contains "scion-test-fileport" without newline.
 * Resources/not-package.txt and outside.pak in cwd are refusal controls. */
#include <mach/mach.h>
#include <stddef.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <errno.h>
#include <sys/wait.h>
#include <unistd.h>
extern int fileport_makeport(int, mach_port_t *);
extern int fileport_makefd(mach_port_t);

extern mach_port_t bootstrap_port;
extern kern_return_t bootstrap_look_up(mach_port_t,const char *,mach_port_t *);
extern kern_return_t bootstrap_check_in(mach_port_t,const char *,mach_port_t *);

#define CHECK(x) do { if (!(x)) { fprintf(stderr,"FAIL fileport %d: %s\n",__LINE__,#x); return 1; } } while (0)
enum { request=1101, grant, hello, transfer, ready };
typedef struct {
    mach_msg_header_t h;
    mach_msg_body_t body;
    mach_msg_port_descriptor_t port;
    mach_msg_audit_trailer_t audit;
} Packet;
enum { payload = offsetof(Packet,audit), timeout = 6000 };

static int sendPacket(mach_port_t dest, int id, mach_port_t right) {
    int complex = id==grant || id==transfer;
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
    if (id==grant || id==transfer) {
        CHECK(MACH_MSGH_BITS_IS_COMPLEX(p->h.msgh_bits) && p->body.msgh_descriptor_count == 1);
        CHECK(p->port.type == MACH_MSG_PORT_DESCRIPTOR && MACH_PORT_VALID(p->port.name));
        CHECK(p->port.disposition == (id==grant ? MACH_MSG_TYPE_PORT_RECEIVE : MACH_MSG_TYPE_PORT_SEND));
    } else CHECK(!MACH_MSGH_BITS_IS_COMPLEX(p->h.msgh_bits));
    return 0;
}
static int reject(char const *path, int flags) {
    int fd=open(path,flags);
    CHECK(fd>=0);
    mach_port_t name=MACH_PORT_NULL;
    CHECK(fileport_makeport(fd,&name)!=0 && !name);
    CHECK(!close(fd));
    return 0;
}
static int childMain(char *service) {
    mach_port_t task=mach_task_self(), server, reply;
    CHECK(!bootstrap_look_up(bootstrap_port,service,&server));
    CHECK(!mach_port_allocate(task,MACH_PORT_RIGHT_RECEIVE,&reply));
    CHECK(!sendPacket(server,request,reply));
    Packet p;
    CHECK(!receivePacket(reply,getppid(),grant,&p));
    mach_port_t a=p.port.name;
    CHECK(!receivePacket(a,getppid(),hello,&p));
    mach_port_t b=p.h.msgh_remote_port;
    CHECK(!receivePacket(a,getppid(),transfer,&p));
    mach_port_type_t type=0;
    CHECK(!mach_port_type(task,p.port.name,&type) && type==MACH_PORT_TYPE_SEND);
    int fd=fileport_makefd(p.port.name);
    CHECK(fd>=0);
    CHECK(!mach_port_deallocate(task,p.port.name));
    CHECK(fileport_makefd(p.port.name)<0);
    CHECK(mach_port_deallocate(task,p.port.name)!=KERN_SUCCESS);
    char buf[64]={0};
    CHECK(read(fd,buf,sizeof buf)==19 && !strcmp(buf,"scion-test-fileport"));
    mach_port_t denied=MACH_PORT_NULL;
    CHECK(fileport_makeport(fd,&denied)!=0 && !denied);
    CHECK(write(fd,"X",1)==-1);
    CHECK(!close(fd));
    CHECK(!receivePacket(a,getppid(),transfer,&p));
    fd=fileport_makefd(p.port.name);
    CHECK(fd>=0 && !mach_port_deallocate(task,p.port.name));
    CHECK(read(fd,buf,sizeof buf)==6 && !memcmp(buf,"parent",6));
    CHECK(lseek(fd,0,SEEK_SET)==0 && write(fd,"worker",6)==6);
    CHECK(fileport_makeport(fd,&denied)!=0 && !denied);
    CHECK(!close(fd));
    CHECK(!sendPacket(b,ready,0));
    CHECK(!mach_port_deallocate(task,b) && !mach_port_destroy(task,a));
    CHECK(!mach_port_deallocate(task,server) && !mach_port_destroy(task,reply));
    return 0;
}
int main(int argc, char **argv) {
    if (argc==2) return childMain(argv[1]);
    CHECK(argc==1 && getenv("SCION_PROBE_CONTAINER_SID"));
    const char *fixture="FP.app/Contents/Resources/fixture.pak";
    CHECK(!reject("outside.pak",O_RDONLY));
    CHECK(!reject("FP.app/Contents/Resources/not-package.txt",O_RDONLY));
    CHECK(!reject(fixture,O_RDWR));
    int fd=open(fixture,O_RDONLY);
    mach_port_t port=0;
    CHECK(fd>=0 && !fileport_makeport(fd,&port) && MACH_PORT_VALID(port));
    CHECK(!close(fd));
    char name[72];
    snprintf(name,sizeof(name),"org.scion.fileport.%d",getpid());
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
    CHECK(!sendPacket(a,transfer,port));
    CHECK(fileport_makefd(port)<0);

    /* Create only after spawn, so the child cannot inherit this handle.
     * Chromium closes its exclusive creator, then immediately opens the
     * same empty file with O_CREAT | O_TRUNC | O_RDWR (Darwin 0x602).
     * An ordinary writable open of the same file must remain ineligible. */
    char path[80];
    snprintf(path,sizeof path,"/tmp/.scion-ipc-%d",getpid());
    int fresh=open(path,O_RDWR|O_CREAT|O_EXCL,0600);
    CHECK(fresh>=0 && !close(fresh));
    int scratch=open(path,O_RDWR|O_CREAT|O_TRUNC,0600);
    CHECK(scratch>=0);
    int ordinary=open(path,O_RDWR);
    CHECK(ordinary>=0);
    mach_port_t denied=MACH_PORT_NULL;
    CHECK(fileport_makeport(scratch,&denied)!=0 && !denied);
    CHECK(!unlink(path));
    CHECK(fileport_makeport(ordinary,&denied)!=0 && !denied);
    CHECK(!close(ordinary));
    CHECK(write(scratch,"parent",6)==6 && lseek(scratch,0,SEEK_SET)==0);
    CHECK(!fileport_makeport(scratch,&port) && MACH_PORT_VALID(port));
    CHECK(!sendPacket(a,transfer,port) && fileport_makefd(port)<0);
    CHECK(!receivePacket(b,child,ready,&p));
    int status=-1;
    CHECK(waitpid(child,&status,0)==child && !status);
    char reply[6];
    CHECK(lseek(scratch,0,SEEK_SET)==0 && read(scratch,reply,6)==6 && !memcmp(reply,"worker",6));
    CHECK(!close(scratch));
    CHECK(!mach_port_deallocate(task,a) && !mach_port_destroy(task,b) && !mach_port_destroy(task,service));
    puts("FILEPORT OK: read-only resource, exclusive unlinked scratch round trip, MOVE_SEND and scope");
    return 0;
}
