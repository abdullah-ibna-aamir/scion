/* Guest-only translator checks. Run on an ordinary, non-isolated host.
 * An optional framework filename enables exact-profile tests without
 * embedding or dumping any third-party source in this repository. */
#include "sandbox.c"
extern int puts(const char *),printf(const char *,...),open(const char *,int,...),close(int);
extern long pread(int,void *,unsigned long,long);
extern int setenv(const char *,const char *,int),unsetenv(const char *);
extern void *memcpy(void *,const void *,size_t),*memchr(const void *,int,size_t);
extern int memcmp(const void *,const void *,size_t);
#define REQUIRE(x) do { if (!(x)) { printf("POLICY FAIL line %d\n",__LINE__); return 1; } } while (0)

static int test_one(char *text,const ScionPolicySource *spec) {
    char pid[32];
    snprintf(pid,sizeof(pid),"%d",getpid());
    const char *values[FIELD_COUNT]={
        "/test/F.app/Contents/Frameworks/H.app/Contents/MacOS/H","FALSE","TRUE","/test/F.app",
        "org.example.F",pid,"","1500","/test/home",
        "FALSE","FALSE","/test/user","/test/cache","/test/tmp",
        "TRUE","org.example.F.helper","FALSE","1","/test/home/storage","FALSE"
    };
    const char *pairs[FIELD_COUNT*2+1]={0};
    Params *params=sandbox_create_params();
    REQUIRE(params);
    unsigned count=0;
    for (unsigned i=0;i<FIELD_COUNT;++i) if (required(spec)&(1u<<i)) {
        REQUIRE(!sandbox_set_param(params,fields[i],values[i]));
        pairs[count++]=fields[i];
        pairs[count++]=values[i];
    }
    REQUIRE(count==spec->pairs*2);
    ScionPolicyRecord r,other;
    REQUIRE(collect_policy(text,params,NULL,&r));
    REQUIRE(collect_policy(text,NULL,pairs,&other) && !memcmp(&r,&other,sizeof(r)));
    REQUIRE(r.role==spec->role && r.browser_pid==(unsigned)getpid() && scion_policy_record_valid(&r));
    const char *saved=pairs[0];
    pairs[0]="EXECUTABLE_PATH_EXTRA";
    REQUIRE(!collect_policy(text,NULL,pairs,&other));
    pairs[0]=pairs[2];
    REQUIRE(!collect_policy(text,NULL,pairs,&other));
    pairs[0]=saved;
    saved=pairs[1];
    pairs[1]="/test/F.app/Contents/../outside";
    REQUIRE(!collect_policy(text,NULL,pairs,&other));
    pairs[1]="/test/F.app.fake/Contents/MacOS/H";
    REQUIRE(!collect_policy(text,NULL,pairs,&other));
    pairs[1]=(const char *)1;
    REQUIRE(!collect_policy(text,NULL,pairs,&other));
    pairs[1]=saved;
    pairs[3]="true";
    REQUIRE(!collect_policy(text,NULL,pairs,&other));
    pairs[3]="FALSE";
    pairs[2*BROWSER_PID+1]="0";
    REQUIRE(!collect_policy(text,NULL,pairs,&other));
    pairs[2*BROWSER_PID+1]="4294967296";
    REQUIRE(!collect_policy(text,NULL,pairs,&other));
    pairs[2*BROWSER_PID+1]=pid;
    pairs[count]="UNKNOWN";
    REQUIRE(!collect_policy(text,NULL,pairs,&other));
    pairs[count]=NULL;
    char old=text[9];
    text[9]='2';
    REQUIRE(!collect_policy(text,NULL,pairs,&other));
    text[9]=old;
    old=text[spec->length-1];
    text[spec->length-1]=' ';
    REQUIRE(!collect_policy(text,NULL,pairs,&other));
    text[spec->length-1]=old;
    REQUIRE(collect_policy(text,NULL,pairs,&other) && !memcmp(&r,&other,sizeof(r)));
    other.role=r.role==SCION_POLICY_GPU ? SCION_POLICY_NETWORK : SCION_POLICY_GPU;
    REQUIRE(!scion_policy_record_valid(&other));
    other=r;
    other.source_sha256[31]^=1;
    REQUIRE(!scion_policy_record_valid(&other));
    other=r;
    other.reserved=1;
    REQUIRE(!scion_policy_record_valid(&other));
    other=r;
    other.flags|=0x80000000u;
    REQUIRE(!scion_policy_record_valid(&other));
    /* Even byte-for-byte reviewed inputs and guest marker variables cannot
     * grant isolation to a worker that the host has not independently verified. */
    Profile encoded={NULL,(const uint8_t *)&r,sizeof(r)};
    REQUIRE(!sandbox_compile_string(text,params,NULL) && *__error()==NOT_SUPPORTED);
    REQUIRE(sandbox_init_with_parameters(text,0,pairs,NULL)==-1 && *__error()==NOT_SUPPORTED);
    REQUIRE(sandbox_apply(&encoded)==-1 && *__error()==NOT_SUPPORTED);
    encoded.builtin="unknown";
    REQUIRE(sandbox_apply(&encoded)==-1 && *__error()==NOT_SUPPORTED);
    encoded.builtin=NULL;
    encoded.size--;
    REQUIRE(sandbox_apply(&encoded)==-1 && *__error()==NOT_SUPPORTED);
    encoded.size++;
    REQUIRE(sandbox_init_with_parameters(text,1,pairs,NULL)==-1 && *__error()==NOT_SUPPORTED);
    REQUIRE(!setenv("SCION_PROBE_CONTAINER_SID","S-1-15-2-1",1));
    REQUIRE(!sandbox_compile_string(text,params,NULL) && *__error()==NOT_SUPPORTED);
    REQUIRE(!unsetenv("SCION_PROBE_CONTAINER_SID"));
    REQUIRE(!setenv("SCION_LPAC_SID","S-1-15-2-1",1));
    REQUIRE(sandbox_init_with_parameters(text,0,pairs,NULL)==-1 && *__error()==NOT_SUPPORTED);
    REQUIRE(sandbox_apply(&encoded)==-1 && *__error()==NOT_SUPPORTED);
    REQUIRE(!unsetenv("SCION_LPAC_SID"));
    REQUIRE(!sandbox_check(getpid(),NULL,0));
    sandbox_free_params(params);
    printf("POLICY OK family=%u role=%u params=%u bytes=%u\n",spec->family,spec->role,r.param_count,r.source_size);
    return 0;
}

static int inspect_framework(const char *file) {
    enum { BLOCK=131072, STEP=BLOCK/2 };
    int fd=open(file,0);
    REQUIRE(fd>=0);
    char *data=calloc(1,BLOCK), *profile=calloc(1,MAX_SOURCE);
    REQUIRE(data && profile);
    unsigned seen=0;
    for (long off=0;!seen && off<1024L*1024*1024;off+=STEP) {
        long size=pread(fd,data,BLOCK,off);
        REQUIRE(size>=0);
        if (!size) break;
        for (long i=0;i<STEP && i+12<size && !seen;++i) {
            if (data[i]!='(' || memcmp(data+i,"(version 1)\n",12)) continue;
            char *end=memchr(data+i,0,size-i);
            if (!end) continue;
            size_t common=end-data-i;
            if (common<8000 || common>11000) continue;
            memcpy(profile,data+i,common);
            for (char *p=end+1;p<data+size && p-end<32768;) {
                char *next=memchr(p,0,(size_t)(data+size-p));
                if (!next) break;
                size_t suffix=next-p;
                if (suffix>2000 && suffix<6000) {
                    memcpy(profile+common,p,suffix+1);
                    uint8_t digest[32];
                    REQUIRE(CC_SHA256(profile,(uint32_t)(common+suffix),digest));
                    const ScionPolicySource *s=scion_policy_source(digest,(uint32_t)(common+suffix));
                    if (s && !(seen&(1u<<s->role))) {
                        REQUIRE(!test_one(profile,s));
                        seen|=1u<<s->role;
                    }
                }
                p=next+1;
            }
        }
        if (size<BLOCK) break;
    }
    REQUIRE(!close(fd));
    free(profile);
    free(data);
    REQUIRE(seen==14);
    return 0;
}
int main(int argc,char **argv) {
    REQUIRE(!marked("SCION_LPAC_SID") && !marked("SCION_PROBE_CONTAINER_SID"));
    REQUIRE(!balanced("(version 1)\n(deny default"));
    REQUIRE(!balanced("(version 1)\n(deny default)\n(allow default)"));
    REQUIRE(!balanced("(version 1)\n(deny default)\n\""));
    REQUIRE(!path_value("/tmp/..") && !path_value("/tmp//a") && !path_value("/tmp/a:stream"));
    REQUIRE(!identifier("com..example") && !identifier(".test"));
    Profile bad={NULL,(const uint8_t *)1,sizeof(ScionPolicyRecord)};
    REQUIRE(sandbox_apply(&bad)==-1 && *__error()==NOT_SUPPORTED);
    sandbox_free_profile(&bad);
    REQUIRE(*__error()==INVALID);
    REQUIRE(!sandbox_compile_string("(version 1)\n(deny default)",(void *)1,NULL));
    REQUIRE(!sandbox_check(getpid(),NULL,0));
    REQUIRE(sandbox_check(getpid(),"file-read*",0)==-1);
    for (int i=1;i<argc;++i) REQUIRE(!inspect_framework(argv[i]));
    puts("POLICY OK: malformed and unenforced requests refused");
    return 0;
}
