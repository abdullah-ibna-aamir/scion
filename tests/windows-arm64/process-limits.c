/* Resource reporting and task-name scope used by Mach-O Node clients. */
#include <errno.h>
#include <mach/mach.h>
#include <spawn.h>
#include <stdio.h>
#include <sys/resource.h>
#include <sys/sysctl.h>
#include <unistd.h>
#define CHECK(x) do { if (!(x)) { fprintf(stderr,"process limits failed at %d\n",__LINE__); return 1; } } while (0)
int main(void) {
    int mib[] = {CTL_HW, HW_AVAILCPU};
    int cores = 0, named = 0;
    size_t size = 0;
    CHECK(!sysctl(mib,2,NULL,&size,NULL,0) && size == sizeof(cores));
    CHECK(!sysctl(mib,2,&cores,&size,NULL,0) && cores > 0 && cores == sysconf(_SC_NPROCESSORS_ONLN));
    CHECK(!sysctlbyname("hw.availcpu",&named,&size,NULL,0) && named == cores);
    CHECK(!sysctlbyname("hw.activecpu",&named,&size,NULL,0) && named == cores);
    CHECK(sysctl(mib,2,NULL,&size,&cores,sizeof(cores)) == -1 && errno == EPERM);
    size = sizeof(cores)-1;
    named = -1;
    CHECK(sysctl(mib,2,&named,&size,NULL,0) == -1 && errno == ENOMEM && named == -1);
    struct rlimit value = {0};
    /* Immutable physical capacity must be identical by name and numeric MIB. */
    uint64_t memory=0, numeric_memory=0;
    size_t mem_size=0;
    CHECK(!sysctlbyname("hw.memsize",NULL,&mem_size,NULL,0) && mem_size==sizeof memory);
    CHECK(!sysctlbyname("hw.memsize",&memory,&mem_size,NULL,0) && memory>=1048576);
    int mem_mib[2]={6,24};mem_size=sizeof numeric_memory;
    CHECK(!sysctl(mem_mib,2,&numeric_memory,&mem_size,NULL,0) && numeric_memory==memory);
    mem_size=1;
    CHECK(sysctlbyname("hw.memsize",&numeric_memory,&mem_size,NULL,0)==-1 && errno==ENOMEM);
    mem_size=sizeof numeric_memory;
    CHECK(sysctlbyname("hw.memsize",&numeric_memory,&mem_size,&memory,sizeof memory)==-1 && errno==EPERM);
    CHECK(!getrlimit(RLIMIT_AS,&value));
    CHECK(value.rlim_cur == RLIM_INFINITY && value.rlim_max == RLIM_INFINITY);
    CHECK(!setrlimit(RLIMIT_AS,&value));
    value.rlim_cur = 65536;
    CHECK(setrlimit(RLIMIT_AS,&value) == -1 && errno == ENOTSUP);
    CHECK(!getrlimit(RLIMIT_AS,&value) && value.rlim_cur == RLIM_INFINITY);
    CHECK(!getrlimit(RLIMIT_NOFILE,&value) && value.rlim_cur >= 3);
    mach_port_name_t name = 0;
    CHECK(!task_name_for_pid(mach_task_self(),getpid(),&name) && name == mach_task_self());
    CHECK(task_name_for_pid(mach_task_self(),1,&name) != KERN_SUCCESS && name == MACH_PORT_NULL);
    CHECK(task_name_for_pid(MACH_PORT_NULL,getpid(),&name) != KERN_SUCCESS);
    integer_t role = 2;
    mach_msg_type_number_t count = 1;
    boolean_t defaults = 0;
    CHECK(task_policy_set(mach_task_self(),1,&role,count)==KERN_SUCCESS);
    role = 0;
    CHECK(task_policy_get(mach_task_self(),1,&role,&count,&defaults)==KERN_SUCCESS && role==2);
    role = 1;
    CHECK(task_policy_set(mach_task_self(),1,&role,1)==KERN_SUCCESS);
    integer_t qos[] = {0xff0001,0xfe0001};
    CHECK(task_policy_set(mach_task_self(),8,qos,1)==KERN_INVALID_ARGUMENT);
    CHECK(task_policy_set(mach_task_self(),8,qos,2)==KERN_SUCCESS);
    count = 2;
    qos[0] = qos[1] = 0;
    CHECK(task_policy_get(mach_task_self(),8,qos,&count,&defaults)==KERN_SUCCESS);
    CHECK(qos[0]==0xff0001 && qos[1]==0xfe0001);
    posix_spawnattr_t attr;
    CHECK(!posix_spawnattr_init(&attr));
    CHECK(!posix_spawnattr_set_csm_np(&attr,0));
    CHECK(posix_spawnattr_set_csm_np(&attr,1) == ENOTSUP);
    CHECK(!posix_spawnattr_destroy(&attr));
    puts("LIMITS OK: virtual address space, self-only task lookup and unsupported CPU policy");
    return 0;
}
