/* Native ARM64 regression: Node's plain BSD kevent uses vnode and pipe
 * filters. Observe actual file metadata and pipe readiness; no fake events. */
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/event.h>
#include <unistd.h>
#define CHECK(c) do { if (!(c)) { fprintf(stderr,"FAIL vnode line=%d: %s errno=%d\n",__LINE__,#c,errno); return 1; } } while(0)
int main(void) {
    struct timespec immediate={0,0}, bounded={1,0};
    struct kevent c,e;
    char path[]="/tmp/scion-vnode-XXXXXX";
    int f=mkstemp(path), kq=kqueue();
    CHECK(f>=0 && kq>=0);
    EV_SET(&c,f,EVFILT_VNODE,EV_ADD|EV_ONESHOT,NOTE_WRITE|NOTE_EXTEND,0,(void *)71);
    CHECK(!kevent(kq,&c,1,0,0,0));
    CHECK(!kevent(kq,0,0,&e,1,&immediate));
    CHECK(write(f,"abc",3)==3);
    CHECK(kevent(kq,0,0,&e,1,&bounded)==1);
    CHECK(e.ident==(unsigned)f && e.filter==EVFILT_VNODE && e.udata==(void *)71);
    CHECK((e.fflags&(NOTE_WRITE|NOTE_EXTEND))==(NOTE_WRITE|NOTE_EXTEND));
    CHECK(!kevent(kq,0,0,&e,1,&immediate));
    EV_SET(&c,f,EVFILT_VNODE,EV_ADD|EV_DISABLE,NOTE_EXTEND,0,(void *)72);
    CHECK(!kevent(kq,&c,1,0,0,0));
    CHECK(write(f,"d",1)==1);
    CHECK(!kevent(kq,0,0,&e,1,&immediate));
    EV_SET(&c,f,EVFILT_VNODE,EV_ENABLE,0,0,0);
    CHECK(!kevent(kq,&c,1,0,0,0));
    CHECK(kevent(kq,0,0,&e,1,&bounded)==1 && e.udata==(void *)72 && (e.fflags&NOTE_EXTEND));
    CHECK(!kevent(kq,0,0,&e,1,&immediate));
    EV_SET(&c,f,EVFILT_VNODE,EV_DELETE,0,0,0);
    CHECK(!kevent(kq,&c,1,0,0,0));
    CHECK(kevent(kq,&c,1,0,0,0)==-1 && errno==ENOENT);
    CHECK(!close(f)); CHECK(!unlink(path));
    EV_SET(&c,999999,EVFILT_VNODE,EV_ADD,NOTE_WRITE,0,0);
    CHECK(kevent(kq,&c,1,0,0,0)==-1 && errno==EBADF);
    int pipefd[2];char data[3];CHECK(!pipe(pipefd));
    EV_SET(&c,pipefd[0],EVFILT_READ,EV_ADD|EV_CLEAR,0,0,(void *)73);
    CHECK(!kevent(kq,&c,1,0,0,0));
    CHECK(!kevent(kq,0,0,&e,1,&immediate));
    CHECK(write(pipefd[1],"xy",2)==2);
    CHECK(kevent(kq,0,0,&e,1,&bounded)==1 && e.ident==(unsigned)pipefd[0] && e.data==2 && e.udata==(void *)73);
    CHECK(read(pipefd[0],data,2)==2 && !memcmp(data,"xy",2));
    CHECK(!kevent(kq,0,0,&e,1,&immediate));
    CHECK(write(pipefd[1],"z",1)==1);
    CHECK(kevent(kq,0,0,&e,1,&bounded)==1 && e.data==1);
    CHECK(read(pipefd[0],data,1)==1 && data[0]=='z');
    CHECK(!kevent(kq,0,0,&e,1,&immediate));
    CHECK(!close(pipefd[1]));
    CHECK(kevent(kq,0,0,&e,1,&bounded)==1 && (e.flags&EV_EOF));
    CHECK(!close(pipefd[0]));CHECK(!close(kq));
    puts("KQUEUE VNODE OK: real writes, disabled watch, deletion, errors, pipe readiness and EOF");
    return 0;
}
