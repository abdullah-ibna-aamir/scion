/* Bounded translation for a closed set of full profile fingerprints. This
 * file is included by sandbox.c. A record carries no authority by itself. */
#include "policy.h"
extern int scion_policy_prepare(const void *,unsigned) __attribute__((weak_import));
extern int scion_policy_enforce(const void *,unsigned) __attribute__((weak_import));
extern int strncmp(const char *,const char *,size_t);
extern size_t strlen(const char *);
extern char *strstr(const char *,const char *);

enum {
    EXECUTABLE, LOGGING, DENIALS_OFF, BUNDLE, BUNDLE_ID, BROWSER_PID, LOG_PATH, OS, HOME,
    DISTRIBUTED, PIDINFO, USER_DIR, CACHE_DIR, TEMP_DIR, NO_SHADER_CACHE, HELPER_ID, WEBNN,
    NETWORK_COUNT, NETWORK_ROOT, NETWORK_SYMLINK, FIELD_COUNT
};
static const char *const fields[FIELD_COUNT]={
    "EXECUTABLE_PATH","ENABLE_LOGGING","DISABLE_SANDBOX_DENIAL_LOGGING","BUNDLE_PATH",
    "BUNDLE_ID","BROWSER_PID","LOG_FILE_PATH","OS_VERSION","USER_HOMEDIR_AS_LITERAL",
    "ENABLE_DISTRIBUTED_NOTIFICATIONS","ALLOW_RENDERER_PIDINFO","DARWIN_USER_DIR",
    "DARWIN_USER_CACHE_DIR","DARWIN_USER_TEMP_DIR","DISABLE_METAL_SHADER_CACHE",
    "HELPER_BUNDLE_ID","WEBNN_COMPILER_PROCESS","NETWORK_SERVICE_STORAGE_PATHS_COUNT",
    "NETWORK_SERVICE_STORAGE_PATH_0","ALLOW_NETWORK_SYMLINK_CREATION"
};
typedef struct { char value[FIELD_COUNT][1025]; } Values;
static int snapshot_string(char *out,size_t capacity,const char *str) {
    uintptr_t base=(uintptr_t)str;
    if (!base || base>UINTPTR_MAX-capacity) return -1;
    for (size_t i=0;i<capacity;) {
        size_t chunk=256-((base+i)&255);
        if (chunk>capacity-i) chunk=capacity-i;
        if (!copy_for_probe(out+i,base+i,chunk)) return -1;
        size_t end=i+chunk;
        while (i<end && out[i]) ++i;
        if (i!=end) return (int)i;
    }
    return -1;
}
static int balanced(const char *s) {
    if (strncmp(s,"(version 1)\n",12) || !strstr(s,"(deny default") || strstr(s,"(allow default"))
        return 0;
    int depth=0,quoted=0,comment=0;
    for (;*s;++s) {
        unsigned char c=(unsigned char)*s;
        if (c>126 || (c<32 && c!='\n' && c!='\t')) return 0;
        if (comment) { if (c=='\n') comment=0; continue; }
        if (quoted) {
            if (c=='\\') { if (!s[1]) return 0; ++s; }
            else if (c=='"') quoted=0;
        } else if (c==';') comment=1;
        else if (c=='"') quoted=1;
        else if (c=='(') { if (++depth>64) return 0; }
        else if (c==')') { if (--depth<0) return 0; }
        else if (!depth && c!='\n' && c!=' ' && c!='\t') return 0;
    }
    return !depth && !quoted;
}
static int number(const char *s,uint32_t *result) {
    if (!*s || (*s=='0' && s[1])) return 0;
    uint32_t n=0;
    for (;*s;++s) {
        unsigned digit=(unsigned char)*s-'0';
        if (digit>9 || n>(0x7fffffff-digit)/10) return 0;
        n=10*n+digit;
    }
    *result=n;
    return 1;
}
static int identifier(const char *s) {
    if (!*s || *s=='.' || strlen(s)>255) return 0;
    for (;*s;++s) {
        if (*s=='.') { if (!s[1] || s[1]=='.') return 0; }
        else if (!((*s>='0' && *s<='9') || (*s>='A' && *s<='Z') ||
                   (*s>='a' && *s<='z') || *s=='-')) return 0;
    }
    return 1;
}
/* These checks constrain the accepted encoding. The Windows broker never
 * uses strings from the record to open files or grant ACL entries. */
static int path_value(const char *s) {
    if (*s!='/' || !s[1]) return 0;
    const char *part=s+1;
    for (const char *p=part;;++p) {
        unsigned char c=(unsigned char)*p;
        if (!c || c=='/') {
            if (part==p || p[-1]=='.' || p[-1]==' ') return 0;
            if (!c) return 1;
            part=p+1;
        } else if (c<32 || c>126 || c==':' || c=='\\' || c=='*' || c=='?' ||
                   c=='"' || c=='<' || c=='>' || c=='|') return 0;
    }
}
static int below(const char *base,const char *path) {
    size_t n=strlen(base);
    return n && !strncmp(base,path,n) && path[n]=='/';
}
static int boolean(const char *s,uint32_t *flags,uint32_t mask) {
    if (!strcmp(s,"FALSE")) return 1;
    if (strcmp(s,"TRUE")) return 0;
    *flags|=mask;
    return 1;
}
#define FIELD(n) (1u<<(n))
static unsigned required(const ScionPolicySource *spec) {
    unsigned result=FIELD(HOME+1)-1;
    if (spec->family==43) result|=FIELD(DISTRIBUTED);
    if (spec->role==SCION_POLICY_RENDERER) {
        if (spec->family!=40) result|=FIELD(PIDINFO);
    } else {
        result|=FIELD(USER_DIR)|FIELD(CACHE_DIR)|FIELD(TEMP_DIR);
        if (spec->role==SCION_POLICY_GPU) {
            result|=FIELD(NO_SHADER_CACHE)|FIELD(HELPER_ID);
            if (spec->family==159) result|=FIELD(WEBNN);
        } else {
            result|=FIELD(NETWORK_COUNT)|FIELD(NETWORK_ROOT);
            if (spec->family==159) result|=FIELD(NETWORK_SYMLINK);
        }
    }
    return result;
}
static int validate_values(const ScionPolicySource *spec,Values *values,
                           const char *const *input,ScionPolicyRecord *r) {
    const char *pairs[2*FIELD_COUNT+1];
    if (spec->pairs>FIELD_COUNT || !copy_for_probe(pairs,(uintptr_t)input,
        (2*spec->pairs+1)*sizeof(*pairs)) || pairs[spec->pairs*2]) return 0;
    unsigned seen=0,needed=required(spec);
    char (*v)[1025]=values->value;
    for (unsigned i=0;i<spec->pairs;++i) {
        char key[64];
        if (snapshot_string(key,sizeof(key),pairs[2*i])<=0) return 0;
        unsigned id=0;
        while (id<FIELD_COUNT && strcmp(key,fields[id])) ++id;
        if (id==FIELD_COUNT || (seen&FIELD(id)) || !(needed&FIELD(id))) return 0;
        seen|=FIELD(id);
        if (snapshot_string(v[id],sizeof(v[id]),pairs[2*i+1])<0) return 0;
    }
    if (seen!=needed || !number(v[BROWSER_PID],&r->browser_pid) || !r->browser_pid ||
        !number(v[OS],&r->os_version) || !identifier(v[BUNDLE_ID]) ||
        !path_value(v[BUNDLE]) || !path_value(v[EXECUTABLE]) || !path_value(v[HOME]) ||
        !below(v[BUNDLE],v[EXECUTABLE]) || strlen(v[BUNDLE])<5 ||
        strcmp(v[BUNDLE]+strlen(v[BUNDLE])-4,".app") ||
        strncmp(v[EXECUTABLE]+strlen(v[BUNDLE]),"/Contents/",10) ||
        !strstr(v[EXECUTABLE],".app/Contents/MacOS/") ||
        !boolean(v[LOGGING],&r->flags,SCION_POLICY_LOGGING) ||
        strcmp(v[DENIALS_OFF],(r->flags&SCION_POLICY_LOGGING)?"FALSE":"TRUE") ||
        (*v[LOG_PATH] && (!path_value(v[LOG_PATH]) || !below(v[HOME],v[LOG_PATH])))) return 0;
    if ((needed&FIELD(DISTRIBUTED)) && !boolean(v[DISTRIBUTED],&r->flags,SCION_POLICY_DISTRIBUTED)) return 0;
    if ((needed&FIELD(PIDINFO)) && !boolean(v[PIDINFO],&r->flags,SCION_POLICY_PIDINFO)) return 0;
    if (spec->role!=SCION_POLICY_RENDERER &&
        (!path_value(v[USER_DIR]) || !path_value(v[CACHE_DIR]) || !path_value(v[TEMP_DIR]))) return 0;
    if (spec->role==SCION_POLICY_GPU &&
        (!identifier(v[HELPER_ID]) || !boolean(v[NO_SHADER_CACHE],&r->flags,SCION_POLICY_DISABLE_CACHE))) return 0;
    if ((needed&FIELD(WEBNN)) && !boolean(v[WEBNN],&r->flags,SCION_POLICY_WEBNN)) return 0;
    if (spec->role==SCION_POLICY_NETWORK &&
        (strcmp(v[NETWORK_COUNT],"1") || !path_value(v[NETWORK_ROOT]) ||
         !below(v[HOME],v[NETWORK_ROOT]) ||
         ((needed&FIELD(NETWORK_SYMLINK)) && strcmp(v[NETWORK_SYMLINK],"FALSE")))) return 0;

    /* SHA-256 of index + SHA-256(value) in schema order. No untrusted
     * text, pointers or parameter names cross into the transport. */
    uint8_t digests[FIELD_COUNT*33];
    unsigned n=0;
    for (unsigned i=0;i<FIELD_COUNT;++i) if (seen&FIELD(i)) {
        digests[n++]=(uint8_t)i;
        if (!CC_SHA256(v[i],(uint32_t)strlen(v[i]),digests+n)) return 0;
        n+=32;
    }
    return CC_SHA256(digests,n,r->params_sha256)!=NULL;
}
#undef FIELD

static int collect_policy(const char *source,const Params *parameters,
                          const char *const *pairs,ScionPolicyRecord *record) {
    ScionPolicyRecord r={0};
    char *text=calloc(1,MAX_SOURCE);
    if (!text) return 0;
    int n=snapshot_string(text,MAX_SOURCE,source);
    int syntax=n>0 && balanced(text) && CC_SHA256(text,(uint32_t)n,r.source_sha256);
    free(text);
    if (!syntax) return 0;
    const ScionPolicySource *spec=scion_policy_source(r.source_sha256,(uint32_t)n);
    if (!spec) return 0;
    if (parameters) {
        Params copy;
        if (!copy_for_probe(&copy,(uintptr_t)parameters,sizeof(copy)) ||
            copy.size!=spec->pairs*2 || !copy.params) return 0;
        pairs=(const char *const *)copy.params;
    }
    r.magic=SCION_POLICY_MAGIC;
    r.version=SCION_POLICY_VERSION;
    r.size=sizeof(r);
    r.role=spec->role;
    r.source_size=spec->length;
    r.param_count=spec->pairs;
    Values *values=calloc(1,sizeof(*values));
    if (!values) return 0;
    int valid=validate_values(spec,values,pairs,&r) && scion_policy_record_valid(&r);
    free(values);
    if (valid) *record=r;
    return valid;
}
typedef struct { const char *builtin; const uint8_t *data; size_t size; } Profile;
typedef struct { Profile profile; ScionPolicyRecord record; } OwnedProfile;
_Static_assert(sizeof(Profile)==24,"Darwin sandbox profile layout");
static OwnedProfile *owned_profiles[64];
static OwnedProfile reserved_slot;
static unsigned applied;
static int marked(const char *key) {
    const char *sid=getenv(key);
    return sid && !strncmp(sid,"S-1-15-2-",9) && sid[9];
}
static Profile *prepare_record(ScionPolicyRecord *record) {
    if (record->role!=SCION_POLICY_RENDERER || record->browser_pid!=(uint32_t)getpid() ||
        !scion_policy_prepare || !marked("SCION_PROBE_CONTAINER_SID") || marked("SCION_LPAC_SID")) return NULL;
    OwnedProfile *owned=calloc(1,sizeof(*owned));
    if (!owned) return NULL;
    owned->record=*record;
    owned->profile.data=(const uint8_t *)&owned->record;
    owned->profile.size=sizeof(owned->record);
    for (unsigned i=0;i<64;++i) {
        OwnedProfile *empty=NULL;
        if (!__atomic_compare_exchange_n(owned_profiles+i,&empty,&reserved_slot,0,__ATOMIC_ACQ_REL,__ATOMIC_RELAXED)) continue;
        if (!scion_policy_prepare(&owned->record,sizeof(owned->record))) {
            __atomic_store_n(owned_profiles+i,owned,__ATOMIC_RELEASE);
            return &owned->profile;
        }
        __atomic_store_n(owned_profiles+i,NULL,__ATOMIC_RELEASE);
        break;
    }
    free(owned);
    return NULL;
}
static void release_profile(void *profile) {
    if (!profile) return;
    if (profile==&reserved_slot) { fail(INVALID); return; }
    for (unsigned i=0;i<64;++i) {
        OwnedProfile *p=profile;
        if (__atomic_compare_exchange_n(owned_profiles+i,&p,NULL,0,__ATOMIC_ACQ_REL,__ATOMIC_RELAXED)) {
            free(p);
            return;
        }
    }
    fail(INVALID);
}
static int enforce_record(const ScionPolicyRecord *record) {
    if (!scion_policy_record_valid(record) || !scion_policy_enforce ||
        !marked("SCION_LPAC_SID") || marked("SCION_PROBE_CONTAINER_SID")) return 0;
    unsigned idle=0;
    if (!__atomic_compare_exchange_n(&applied,&idle,2,0,__ATOMIC_ACQ_REL,__ATOMIC_RELAXED)) return 0;
    int result=scion_policy_enforce(record,sizeof(*record));
    __atomic_store_n(&applied,result==0 ? 1 : 0,__ATOMIC_RELEASE);
    return result==0;
}
