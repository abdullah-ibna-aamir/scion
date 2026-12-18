/* Client-only Secure Transport bridge for native ARM64. The guest invokes
 * its own read/write callbacks. This translation unit never opens a socket,
 * supplies a client identity or accesses a guest function pointer.
 *
 * Documentation:
 * https://learn.microsoft.com/windows/win32/api/schannel/ns-schannel-sch_credentials
 * https://learn.microsoft.com/windows/win32/secauthn/initializesecuritycontext--schannel
 * https://learn.microsoft.com/windows/win32/secauthn/extra-buffers-returned-by-schannel
 * https://learn.microsoft.com/windows/win32/secauthn/shutting-down-an-schannel-connection
 */
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#define SECURITY_WIN32
#define SCHANNEL_USE_BLACKLISTS
#include <windows.h>
#include <winternl.h>
#include <security.h>
#include <schannel.h>
#include <algorithm>
#include <cstdint>
#include <cstring>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

namespace transport {
enum Operation {
    Open = 1, Destroy, Handshake, Write, Read, Shutdown, Feed, Drain,
    Buffered, Versions, NegotiatedVersion, NegotiatedCipher
};
enum Status {
    unsupported = -4, invalid = -50, memory = -108, protocol = -9800, negotiation = -9801,
    wouldBlock = -9803, graceful = -9805, aborted = -9806, badChain = -9807, badCert = -9808,
    cryptoError = -9809, internal = -9810, unknownRoot = -9812, expired = -9814,
    overflow = -9817, badMac = -9820, revoked = -9827, noRenegotiation = -9840,
    hostnameMismatch = -9843
};
constexpr uint32_t tls12 = 8, tls13 = 10;  // Darwin SSLProtocol
constexpr size_t queueLimit = 512*1024, sessionLimit = 256;
constexpr ULONG requirements = ISC_REQ_ALLOCATE_MEMORY | ISC_REQ_STREAM | ISC_REQ_CONFIDENTIALITY |
    ISC_REQ_REPLAY_DETECT | ISC_REQ_SEQUENCE_DETECT | ISC_REQ_USE_SUPPLIED_CREDS;
using Bytes = std::vector<unsigned char>;

static int translate(SECURITY_STATUS status) {
    switch (status) {
    case SEC_E_UNTRUSTED_ROOT: case CERT_E_UNTRUSTEDROOT: return unknownRoot;
    case SEC_E_WRONG_PRINCIPAL: case CERT_E_CN_NO_MATCH: return hostnameMismatch;
    case SEC_E_CERT_EXPIRED: case CERT_E_EXPIRED: return expired;
    case CRYPT_E_REVOKED: case CERT_E_REVOKED: return revoked;
    case SEC_E_CERT_UNKNOWN: case SEC_E_CERT_WRONG_USAGE: return badCert;
    case CRYPT_E_NO_REVOCATION_CHECK: case CRYPT_E_REVOCATION_OFFLINE:
    case CERT_E_CHAINING: case CERT_E_REVOCATION_FAILURE: return badChain;
    case SEC_E_ALGORITHM_MISMATCH: case SEC_E_DOWNGRADE_DETECTED: return negotiation;
    case SEC_E_MESSAGE_ALTERED: return badMac;
    case SEC_E_INSUFFICIENT_MEMORY: return memory;
    case SEC_I_INCOMPLETE_CREDENTIALS: case SEC_E_INCOMPLETE_CREDENTIALS:
    case SEC_E_NO_CREDENTIALS: case SEC_E_UNSUPPORTED_FUNCTION: return unsupported;
    case SEC_E_CONTEXT_EXPIRED: return aborted;
    default: return protocol;
    }
}

// Schannel receives the exact NUL-terminated ASCII DNS name for SNI and
// certificate validation. Never silently truncate a name or accept a URL.
// Internationalized names must first be converted to ASCII by the caller.
static bool serverName(const unsigned char *bytes, size_t n) {
    if (!bytes || !n || n > 253) return false;
    bool alpha = false;
    size_t label = 0;
    for (size_t i=0; i<n; ++i) {
        unsigned char c = bytes[i];
        if (c == '.') {
            if (!label || bytes[i-1] == '-') return false;
            label = 0;
            continue;
        }
        if ((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z')) alpha = true;
        else if (!(c >= '0' && c <= '9') && !(label && c == '-')) return false;
        if (++label > 63) return false;
    }
    return alpha && label && bytes[n-1] != '-';
}

static void wipe(Bytes &bytes) {
    if (!bytes.empty()) SecureZeroMemory(bytes.data(),bytes.size());
    bytes.clear();
}
static void take(Bytes &bytes, void *dst, size_t count, size_t *processed) {
    size_t n = std::min(count,bytes.size());
    if (n) {
        memcpy(dst,bytes.data(),n);
        memmove(bytes.data(),bytes.data()+n,bytes.size()-n);
        SecureZeroMemory(bytes.data()+bytes.size()-n,n);
        bytes.resize(bytes.size()-n);
    }
    *processed = n;
}

struct Output {
    SecBuffer buffers[2]{{0,SECBUFFER_TOKEN,nullptr},{0,SECBUFFER_ALERT,nullptr}};
    SecBufferDesc desc{SECBUFFER_VERSION,2,buffers};
    ~Output() {
        for (auto &b : buffers) if (b.pvBuffer) FreeContextBuffer(b.pvBuffer);
    }
};

struct Client {
    std::mutex mutex;
    std::wstring server;
    CredHandle cred;
    CtxtHandle context;
    SecPkgContext_StreamSizes sizes{};
    uint32_t minimum = tls12, maximum = tls13, version = 0, cipher = 0;
    Bytes inbound, outbound, plain;
    bool ready = false, closed = false, peerClosed = false, destroyed = false;
    int failure = 0;

    Client(const unsigned char *bytes, size_t n) : server(bytes,bytes+n) {
        SecInvalidateHandle(&cred);
        SecInvalidateHandle(&context);
    }
    ~Client() {
        wipe(inbound);
        wipe(plain);
        if (SecIsValidHandle(&context)) DeleteSecurityContext(&context);
        if (SecIsValidHandle(&cred)) FreeCredentialsHandle(&cred);
    }
    int fail(int code) {
        failure = code;
        wipe(inbound);
        wipe(plain);
        wipe(outbound);
        return code;
    }
    int configure(const void *arg, size_t len) {
        if (!arg || len != 2*sizeof(uint32_t) || SecIsValidHandle(&cred)) return invalid;
        uint32_t limits[2];
        memcpy(limits,arg,sizeof limits);
        auto low = limits[0] ? limits[0] : tls12;
        auto high = limits[1] ? limits[1] : tls13;
        if ((low != tls12 && low != tls13) || (high != tls12 && high != tls13) || low > high)
            return fail(unsupported);
        minimum = low;
        maximum = high;
        return 0;
    }
    int acquire() {
        TLS_PARAMETERS params{};
        params.grbitDisabledProtocols = SP_PROT_PCT1_CLIENT | SP_PROT_SSL2_CLIENT |
            SP_PROT_SSL3_CLIENT | SP_PROT_TLS1_0_CLIENT | SP_PROT_TLS1_1_CLIENT;
        if (minimum == tls13) params.grbitDisabledProtocols |= SP_PROT_TLS1_2_CLIENT;
        if (maximum == tls12) params.grbitDisabledProtocols |= SP_PROT_TLS1_3_CLIENT;
        SCH_CREDENTIALS settings{};
        settings.dwVersion = SCH_CREDENTIALS_VERSION;
        settings.dwFlags = SCH_CRED_AUTO_CRED_VALIDATION | SCH_CRED_NO_DEFAULT_CREDS |
            SCH_USE_STRONG_CRYPTO | SCH_CRED_REVOCATION_CHECK_CHAIN_EXCLUDE_ROOT;
        settings.cTlsParameters = 1;
        settings.pTlsParameters = &params;
        wchar_t package[] = UNISP_NAME_W;
        auto status = AcquireCredentialsHandleW(nullptr,package,SECPKG_CRED_OUTBOUND,nullptr,
                                                &settings,nullptr,nullptr,&cred,nullptr);
        if (status != SEC_E_OK) return fail(translate(status));
        return 0;
    }
    int verify(ULONG attributes) {
        // An unknown version or an unavailable security attribute must
        // never be interpreted as a successfully authenticated channel.
        constexpr ULONG required = ISC_RET_CONFIDENTIALITY | ISC_RET_STREAM;
        if ((attributes & required) != required) return fail(negotiation);
        SecPkgContext_ConnectionInfo info{};
        SecPkgContext_CipherInfo suite{};
        suite.dwVersion = SECPKGCONTEXT_CIPHERINFO_V1;
        if (QueryContextAttributesW(&context,SECPKG_ATTR_CONNECTION_INFO,&info) != SEC_E_OK ||
            QueryContextAttributesW(&context,SECPKG_ATTR_CIPHER_INFO,&suite) != SEC_E_OK ||
            QueryContextAttributesW(&context,SECPKG_ATTR_STREAM_SIZES,&sizes) != SEC_E_OK)
            return fail(internal);
        uint32_t selected = info.dwProtocol == SP_PROT_TLS1_2_CLIENT ? tls12 :
                            info.dwProtocol == SP_PROT_TLS1_3_CLIENT ? tls13 : 0;
        if (selected < minimum || selected > maximum || info.dwCipherStrength < 128 ||
            !suite.dwCipherSuite || suite.dwCipherSuite > 0xffff) return fail(negotiation);
        if (!sizes.cbMaximumMessage || sizes.cbMaximumMessage > 16384 ||
            sizes.cbHeader > 4096 || sizes.cbTrailer > 4096) return fail(internal);
        version = selected;
        cipher = suite.dwCipherSuite;
        ready = true;
        return 0;
    }
    bool appendToken(const SecBuffer &token) {
        if (!token.cbBuffer) return true;
        if (!token.pvBuffer || token.BufferType != SECBUFFER_TOKEN ||
            token.cbBuffer > queueLimit-outbound.size()) return false;
        auto start = static_cast<unsigned char *>(token.pvBuffer);
        outbound.insert(outbound.end(),start,start+token.cbBuffer);
        return true;
    }
    bool consume(const SecBufferDesc &input) {
        size_t extra = 0;
        for (ULONG i=0; i<input.cBuffers; ++i) {
            auto &buf = input.pBuffers[i];
            if (buf.BufferType == SECBUFFER_EXTRA) extra = buf.cbBuffer;
        }
        if (extra > inbound.size()) return false;
        if (extra) memmove(inbound.data(),inbound.data()+inbound.size()-extra,extra);
        if (extra < inbound.size()) SecureZeroMemory(inbound.data()+extra,inbound.size()-extra);
        inbound.resize(extra);
        return true;
    }
    int handshake(bool postHandshake = false) {
        if (closed || peerClosed) return graceful;
        if (ready) return 0;
        if (!SecIsValidHandle(&cred) && acquire()) return failure;
        for (;;) {
            bool first = !SecIsValidHandle(&context);
            size_t before = inbound.size();
            if (!first && !before && !postHandshake) return wouldBlock;
            SecBuffer input[2]{{ULONG(before),SECBUFFER_TOKEN,before ? inbound.data() : nullptr},
                               {0,SECBUFFER_EMPTY,nullptr}};
            SecBufferDesc desc{SECBUFFER_VERSION,2,input};
            Output output;
            ULONG attributes = 0;
            auto status = InitializeSecurityContextW(&cred,first ? nullptr : &context,server.data(),
                requirements,0,0,first ? nullptr : &desc,0,&context,&output.desc,&attributes,nullptr);
            if (status == SEC_E_INCOMPLETE_MESSAGE) return wouldBlock;
            if (status != SEC_I_CONTINUE_NEEDED && status != SEC_E_OK) return fail(translate(status));
            if (!appendToken(output.buffers[0])) return fail(overflow);
            if (!first && !consume(desc)) return fail(internal);
            if (status == SEC_E_OK) return verify(attributes);
            if (!inbound.size()) return wouldBlock;
            if (!first && inbound.size() >= before) return fail(protocol);
            postHandshake = false;
        }
    }
    int write(const void *src, size_t len, size_t *processed) {
        if (closed || peerClosed) return graceful;
        if (!ready || !outbound.empty()) return wouldBlock;
        if (!len) return 0;
        ULONG count = ULONG(std::min(len,size_t(sizes.cbMaximumMessage)));
        Bytes block(size_t(sizes.cbHeader)+count+sizes.cbTrailer);
        auto data = block.data()+sizes.cbHeader;
        memcpy(data,src,count);
        SecBuffer parts[4]{{sizes.cbHeader,SECBUFFER_STREAM_HEADER,block.data()},
                           {count,SECBUFFER_DATA,data},
                           {sizes.cbTrailer,SECBUFFER_STREAM_TRAILER,data+count},
                           {0,SECBUFFER_EMPTY,nullptr}};
        SecBufferDesc desc{SECBUFFER_VERSION,4,parts};
        auto status = EncryptMessage(&context,0,&desc,0);
        if (status != SEC_E_OK) { wipe(block); return fail(translate(status)); }
        for (unsigned i=0; i<3; ++i) {
            auto p = static_cast<unsigned char *>(parts[i].pvBuffer);
            size_t n = parts[i].cbBuffer;
            if (!n) continue;
            if (p < block.data() || p > block.data()+block.size() || n > size_t(block.data()+block.size()-p))
                return fail(internal);
            outbound.insert(outbound.end(),p,p+n);
        }
        if (outbound.empty()) return fail(cryptoError);
        *processed = count;
        return 0;
    }
    int read(void *dst, size_t len, size_t *processed) {
        if (closed || peerClosed) return graceful;
        if (!version) return wouldBlock;
        if (!len) return 0;
        while (plain.empty()) {
            if (!ready) {
                int result = handshake();
                if (result) return result;
            }
            if (inbound.empty()) return wouldBlock;
            size_t before = inbound.size();
            SecBuffer parts[4]{{ULONG(before),SECBUFFER_DATA,inbound.data()}};
            SecBufferDesc desc{SECBUFFER_VERSION,4,parts};
            auto status = DecryptMessage(&context,&desc,0,nullptr);
            if (status == SEC_E_INCOMPLETE_MESSAGE) return wouldBlock;
            if (status == SEC_I_CONTEXT_EXPIRED) {
                peerClosed = true;
                wipe(inbound);
                return graceful;
            }
            if (status == SEC_I_RENEGOTIATE) {
                // TLS 1.3 can deliver post-handshake messages here. Resume
                // only through Schannel and recheck the negotiated policy.
                if (version != tls13) return fail(noRenegotiation);
                if (!consume(desc)) return fail(internal);
                ready = false;
                int result = handshake(true);
                if (result) return result;
                if (inbound.size() >= before) return fail(protocol);
                continue;
            }
            if (status != SEC_E_OK) return fail(translate(status));
            for (auto &part : parts) {
                if (part.BufferType != SECBUFFER_DATA || !part.cbBuffer) continue;
                auto p = static_cast<unsigned char *>(part.pvBuffer);
                if (p < inbound.data() || p > inbound.data()+before ||
                    part.cbBuffer > size_t(inbound.data()+before-p)) return fail(internal);
                plain.insert(plain.end(),p,p+part.cbBuffer);
            }
            if (!consume(desc) || inbound.size() >= before) return fail(protocol);
        }
        take(plain,dst,len,processed);
        return 0;
    }
    int shutdown() {
        if (closed) return 0;
        if (!ready) return invalid;
        DWORD token = SCHANNEL_SHUTDOWN;
        SecBuffer control{sizeof token,SECBUFFER_TOKEN,&token};
        SecBufferDesc desc{SECBUFFER_VERSION,1,&control};
        auto status = ApplyControlToken(&context,&desc);
        if (status != SEC_E_OK) return fail(translate(status));
        ULONG attributes = 0;
        Output output;
        status = InitializeSecurityContextW(&cred,&context,server.data(),requirements,0,0,
                                            nullptr,0,&context,&output.desc,&attributes,nullptr);
        if (status != SEC_E_OK && status != SEC_I_CONTEXT_EXPIRED) return fail(translate(status));
        if (!appendToken(output.buffers[0])) return fail(overflow);
        if (!output.buffers[0].cbBuffer && !peerClosed) return fail(protocol);
        closed = true;
        wipe(plain);
        wipe(inbound);
        return 0;
    }
    int run(int op, void *arg, size_t n, size_t *processed) {
        if (destroyed) return invalid;
        if (op == Destroy) { destroyed = true; return 0; }
        if (failure) return failure;
        switch (op) {
        case Handshake: return handshake();
        case Write: return write(arg,n,processed);
        case Read: return read(arg,n,processed);
        case Shutdown: return shutdown();
        case Feed: {
            if (closed || peerClosed) return graceful;
            if (!SecIsValidHandle(&context) || !n) return invalid;
            if (n > queueLimit-inbound.size()) return fail(overflow);
            auto p = static_cast<unsigned char *>(arg);
            inbound.insert(inbound.end(),p,p+n);
            *processed = n;
            return 0;
        }
        case Drain: take(outbound,arg,n,processed); return 0;
        case Buffered: *processed = plain.size(); return 0;
        case Versions: return configure(arg,n);
        case NegotiatedVersion: case NegotiatedCipher:
            if (!ready) return wouldBlock;
            *processed = op == NegotiatedVersion ? version : cipher;
            return 0;
        default: return unsupported;
        }
    }
};
static std::mutex registry;
static std::map<uint64_t,std::shared_ptr<Client>> clients;
static uint64_t nextId;
} // namespace transport

// Darwin ARM64 and native Windows ARM64 use the same general registers
// for this fixed-width, nonvariadic interface. Handles are opaque integers.
int64_t scion_tls(int op, uint64_t handle, void *arg, size_t length, size_t *processed) {
    using namespace transport;
    if (processed) *processed = 0;
    if (length && !arg) return invalid;
    if (!processed && (op == Feed || op == Drain || op == Read || op == Write ||
                       op == Buffered || op == NegotiatedVersion || op == NegotiatedCipher)) return invalid;
    std::shared_ptr<Client> client;
    try {
        {
            std::lock_guard<std::mutex> guard(registry);
            if (op == Open) {
                auto name = static_cast<const unsigned char *>(arg);
                if (handle || !serverName(name,length)) return invalid;
                if (clients.size() >= sessionLimit || nextId >= INT64_MAX) return memory;
                clients.emplace(++nextId,std::make_shared<Client>(name,length));
                return int64_t(nextId);
            }
            auto it = clients.find(handle);
            if (it == clients.end()) return invalid;
            client = it->second;
            if (op == Destroy) clients.erase(it);
        }
        std::lock_guard<std::mutex> guard(client->mutex);
        try {
            return client->run(op,arg,length,processed);
        } catch (...) {
            return client->fail(memory);
        }
    } catch (...) {
        return memory;
    }
}
