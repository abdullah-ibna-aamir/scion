#pragma once
#include <stdint.h>

/* Scion-private policy transport v1. Not an Apple compiled sandbox.
 * This record grants no rights. Never trust guest-supplied role, PID,
 * flags or digests without separately checking the actual launch context. */
enum { SCION_POLICY_MAGIC=0x31504353, SCION_POLICY_VERSION=1 };
enum { SCION_POLICY_RENDERER=1, SCION_POLICY_GPU=2, SCION_POLICY_NETWORK=3 };
enum {
    SCION_POLICY_LOGGING=1, SCION_POLICY_DISTRIBUTED=2, SCION_POLICY_PIDINFO=4,
    SCION_POLICY_DISABLE_CACHE=8, SCION_POLICY_WEBNN=16
};
typedef struct ScionPolicyRecord {
    uint32_t magic, version, size, role;
    uint32_t source_size, param_count, browser_pid, os_version;
    uint32_t flags, reserved;
    uint8_t source_sha256[32], params_sha256[32];
} ScionPolicyRecord;
#ifdef __cplusplus
static_assert(sizeof(ScionPolicyRecord)==104,"Scion ARM64 policy ABI");
#else
_Static_assert(sizeof(ScionPolicyRecord)==104,"Scion ARM64 policy ABI");
#endif

typedef struct ScionPolicySource {
    uint32_t family, role, length, pairs;
    const char *sha256;
} ScionPolicySource;

/* Electron 40 and 43 plus the Chromium 159 family. Match the complete
 * common + role-specific source, never the app name or a prefix. */
static inline const ScionPolicySource *scion_policy_source(const uint8_t sha[32],uint32_t bytes) {
    static const ScionPolicySource known[]={
        {40,SCION_POLICY_RENDERER,11511,9,"5e30dff50e663f5f0ffdc8f66a68c5974396aeda8c4484da89a6af3ebacc0bd3"},
        {40,SCION_POLICY_GPU,13605,14,"0c195fc6526512229fdffa2836cc40b606d78f17fcb30f8ed9c6076d673d1d64"},
        {40,SCION_POLICY_NETWORK,12268,14,"add2366dd0a00ee991329bf89690ffda8cffa71ba0e18d6b87ef1f3e5bf546a0"},
        {43,SCION_POLICY_RENDERER,11442,11,"7edbb00959f648d57e8ab96b2215151c238bbab0ef2e2f05eef4a945ea5179cb"},
        {43,SCION_POLICY_GPU,13305,15,"a79d78a2116b757e164b915c0d65d64cc64217e6bb7ed966ffea3a647d7526be"},
        {43,SCION_POLICY_NETWORK,12069,15,"a939944f31162d28ff9448a1db561a624774bff6cea0f33a13ed65ac282882b3"},
        {159,SCION_POLICY_RENDERER,12555,10,"564e5a7eb661d86dbfc3d63f9358047ff2f95e5872cba3405412b0e6b4645ee3"},
        {159,SCION_POLICY_GPU,15506,15,"28d82ae2c9ed43db0165f7f17984a31834c957865bf0aa4e0e541379dda56ad3"},
        {159,SCION_POLICY_NETWORK,14151,15,"538cb1b6dc4dc5e82937eac185f501c5313b7041f4662e2ef438a3ac62bce487"},
    };
    static const char hex[]="0123456789abcdef";
    for (unsigned i=0;i<sizeof(known)/sizeof(known[0]);++i) {
        if (known[i].length!=bytes) continue;
        unsigned j=0;
        for (;j<32;++j)
            if (known[i].sha256[j*2]!=hex[sha[j]>>4] ||
                known[i].sha256[j*2+1]!=hex[sha[j]&15]) break;
        if (j==32) return &known[i];
    }
    return 0;
}

/* Structural validation only. No digest is an authentication token. */
static inline int scion_policy_record_valid(const ScionPolicyRecord *record) {
    if (!record || record->magic!=SCION_POLICY_MAGIC || record->version!=SCION_POLICY_VERSION ||
        record->size!=sizeof(*record) || record->reserved || !record->browser_pid ||
        record->browser_pid>0x7fffffff || record->os_version<1000 || record->os_version>9999) return 0;
    const ScionPolicySource *source=scion_policy_source(record->source_sha256,record->source_size);
    if (!source || source->role!=record->role || source->pairs!=record->param_count) return 0;
    unsigned allowed=SCION_POLICY_LOGGING;
    if (source->family==43) allowed|=SCION_POLICY_DISTRIBUTED;
    if (source->role==SCION_POLICY_RENDERER && source->family!=40) allowed|=SCION_POLICY_PIDINFO;
    if (source->role==SCION_POLICY_GPU) {
        allowed|=SCION_POLICY_DISABLE_CACHE;
        if (source->family==159) allowed|=SCION_POLICY_WEBNN;
    }
    if (record->flags&~allowed) return 0;
    for (unsigned i=0;i<32;++i) if (record->params_sha256[i]) return 1;
    return 0;
}
