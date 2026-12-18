/* Darwin Secure Transport client wrappers. Schannel does all TLS and trust
 * checks in the Windows host. Only the guest invokes Darwin I/O callbacks. */
#import <Foundation/Foundation.h>
#include <string.h>
#include "tls.h"

enum {
    TLSOpen = 1, TLSDestroy, TLSHandshake, TLSWrite, TLSRead, TLSShutdown,
    TLSFeed, TLSDrain, TLSBuffered, TLSProtocols
};
extern int64_t scion_tls(int op, uint64_t handle, void *buffer, size_t length, size_t *processed);

@interface SCWinTLS : NSObject {
@public
    SSLReadFunc reader;
    SSLWriteFunc writer;
    SSLConnectionRef connection; /* borrowed, opaque to Scion */
    SSLSessionState state;
    uint32_t protocols[2];
    char hostname[254];
    size_t nameLength;
    uint64_t handle;
    BOOL busy, verified, needInput, closing, peerClosed, shutdownSent, unsupported;
    /* Never hand a plaintext buffer to a transport callback. Retain the
     * unsent part of a record across errSSLWouldBlock. */
    uint8_t input[16384], output[16384];
    size_t outputStart, outputEnd;
}
@end

static void destroy(SSLContextRef c) {
    if (c->handle) {
        scion_tls(TLSDestroy, c->handle, NULL, 0, NULL);
        c->handle = 0;
    }
}
@implementation SCWinTLS
- (void)dealloc { destroy(self); [super dealloc]; }
@end

SSLContextRef SSLCreateContext(CFAllocatorRef allocator, SSLProtocolSide side, SSLConnectionType type) {
    if (allocator || side != kSSLClientSide || type != kSSLStreamType) return nil;
    return [SCWinTLS new]; /* Create returns +1. Foundation's CFRelease sends -release. */
}
OSStatus SSLGetSessionState(SSLContextRef c, SSLSessionState *out) {
    if (!c || !out) return errSecParam;
    *out = c->state;
    return 0;
}
static OSStatus configurable(SSLContextRef c) {
    if (!c) return errSecParam;
    return c->state == kSSLIdle && !c->busy ? 0 : errSecBadReq;
}
OSStatus SSLSetIOFuncs(SSLContextRef c, SSLReadFunc read, SSLWriteFunc write) {
    OSStatus s = configurable(c);
    if (s) return s;
    if (!read || !write) return errSecParam;
    c->reader = read;
    c->writer = write;
    return 0;
}
OSStatus SSLSetConnection(SSLContextRef c, SSLConnectionRef connection) {
    OSStatus s = configurable(c);
    if (s) return s;
    c->connection = connection;
    return 0;
}
OSStatus SSLGetConnection(SSLContextRef c, SSLConnectionRef *out) {
    if (!c || !out) return errSecParam;
    *out = c->connection;
    return 0;
}

/* Accept ASCII DNS names including IDNA A-labels. No implicit truncation,
 * IP literals, wildcard matching or empty name to disable host verification. */
static BOOL dnsName(const char *name, size_t length) {
    if (!name || !length || length > 253) return NO;
    size_t label = 0;
    BOOL hasLetter = NO;
    for (size_t i = 0; i < length; ++i) {
        unsigned char ch = name[i];
        if (ch == '.') {
            if (!label || name[i - 1] == '-') return NO;
            label = 0;
            continue;
        }
        if ((ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z')) hasLetter = YES;
        else if (!(ch >= '0' && ch <= '9') && !(label && ch == '-')) return NO;
        if (++label > 63) return NO;
    }
    return hasLetter && label && name[length - 1] != '-';
}
OSStatus SSLSetPeerDomainName(SSLContextRef c, const char *name, size_t length) {
    OSStatus s = configurable(c);
    if (s) return s;
    c->nameLength = 0;
    if (!dnsName(name, length)) return errSecParam;
    memcpy(c->hostname, name, length);
    c->hostname[length] = 0;
    c->nameLength = length;
    return 0;
}
static OSStatus version(SSLContextRef c, int maximum, SSLProtocol value) {
    OSStatus s = configurable(c);
    if (s) return s;
    /* A minimum below TLS 1.2 cannot lower the native client policy. */
    if (!maximum && (value == kTLSProtocol1 || value == kTLSProtocol11)) value = kTLSProtocol12;
    if (maximum && value == kTLSProtocolMaxSupported) value = kTLSProtocol13;
    if (value != kTLSProtocol12 && value != kTLSProtocol13) {
        c->unsupported = YES;
        return errSecUnimplemented;
    }
    if (maximum ? c->protocols[0] > (uint32_t)value
                : c->protocols[1] && c->protocols[1] < (uint32_t)value) return errSecParam;
    c->protocols[maximum] = (uint32_t)value;
    return 0;
}
OSStatus SSLSetProtocolVersionMin(SSLContextRef c, SSLProtocol v) { return version(c, 0, v); }
OSStatus SSLSetProtocolVersionMax(SSLContextRef c, SSLProtocol v) { return version(c, 1, v); }

/* Refuse settings that the backend cannot enforce. Do not continue with a
 * different policy if a client ignores the setter's failure. */
static OSStatus unsupported(SSLContextRef c) {
    c->unsupported = YES;
    return errSecUnimplemented;
}
OSStatus SSLSetSessionOption(SSLContextRef c, SSLSessionOption option, Boolean enabled) {
    OSStatus s = configurable(c);
    if (s) return s;
    if (option < 0 || option > 9) return errSecParam;
    /* Break-on-auth/cert/hello, false start, identity change and protocol
     * fallback are disabled. Never substitute a synthetic trust challenge. */
    if (!enabled && (option <= 3 || (option >= 5 && option <= 7))) return 0;
    return unsupported(c);
}
OSStatus SSLSetCertificate(SSLContextRef c, CFArrayRef chain) {
    OSStatus s = configurable(c);
    if (s) return s;
    return chain ? unsupported(c) : 0;
}
OSStatus SSLCopyPeerTrust(SSLContextRef c, SecTrustRef *out) {
    if (!out) return errSecParam;
    *out = NULL;
    return c ? errSecUnimplemented : errSecParam;
}
OSStatus SSLGetNumberEnabledCiphers(SSLContextRef c, size_t *count) {
    if (!count) return errSecParam;
    *count = 0;
    return c ? errSecUnimplemented : errSecParam;
}
OSStatus SSLGetEnabledCiphers(SSLContextRef c, SSLCipherSuite *suites, size_t *count) {
    return SSLGetNumberEnabledCiphers(suites ? c : nil, count);
}
OSStatus SSLSetEnabledCiphers(SSLContextRef c, const SSLCipherSuite *suites, size_t count) {
    OSStatus s = configurable(c);
    if (s) return s;
    if (!suites || !count) return errSecParam;
    return unsupported(c);
}

static OSStatus backend(SSLContextRef c, int op, void *buffer, size_t size, size_t *processed) {
    if (!c->handle) return errSecBadReq;
    int64_t status = scion_tls(op, c->handle, buffer, size, processed);
    if (status > 0 || status < INT32_MIN) return errSSLInternal;
    return (OSStatus)status;
}
static OSStatus drain(SSLContextRef c) {
    for (;;) {
        if (c->outputStart == c->outputEnd) {
            c->outputStart = c->outputEnd = 0;
            OSStatus s = backend(c, TLSDrain, c->output, sizeof c->output, &c->outputEnd);
            if (s || !c->outputEnd) return s;
            if (c->outputEnd > sizeof c->output) return errSSLInternal;
        }
        size_t offered = c->outputEnd - c->outputStart, sent = offered;
        OSStatus s = c->writer(c->connection, c->output + c->outputStart, &sent);
        if (sent > offered) return errSSLInternal;
        c->outputStart += sent;
        if (s) return s == errSSLClosedGraceful ? errSSLClosedNoNotify : s;
        if (sent < offered) return errSSLWouldBlock;
    }
}
static OSStatus supply(SSLContextRef c, BOOL *blocked) {
    if (*blocked) return errSSLWouldBlock;
    size_t received = sizeof c->input;
    OSStatus s = c->reader(c->connection, c->input, &received);
    if (s && s != errSSLWouldBlock) {
        /* A transport EOF alone is not an authenticated TLS close_notify. */
        return s == errSSLClosedGraceful ? errSSLClosedNoNotify : s;
    }
    if (received > sizeof c->input) return errSSLInternal;
    if (!received) return s ? s : errSSLClosedNoNotify;
    *blocked = s == errSSLWouldBlock;
    size_t accepted = 0;
    s = backend(c, TLSFeed, c->input, received, &accepted);
    if (!s && accepted != received) return errSSLInternal;
    return s;
}
static OSStatus handshake(SSLContextRef c) {
    if (c->state == kSSLConnected) return 0;
    if (c->state == kSSLIdle) {
        if (c->unsupported) return errSecUnimplemented;
        if (!c->nameLength || !c->reader || !c->writer) return errSecParam;
        int64_t id = scion_tls(TLSOpen, 0, c->hostname, c->nameLength, NULL);
        if (id <= 0) return id < 0 && id >= INT32_MIN ? (OSStatus)id : errSSLInternal;
        c->handle = (uint64_t)id;
        c->state = kSSLHandshake;
        OSStatus s = backend(c, TLSProtocols, c->protocols, sizeof c->protocols, NULL);
        if (s) return s;
    }
    BOOL blocked = NO;
    for (;;) {
        OSStatus s = drain(c);
        if (s) return s;
        if (c->verified) {
            c->state = kSSLConnected;
            return 0;
        }
        if (c->needInput) {
            s = supply(c, &blocked);
            if (s) return s;
        }
        s = backend(c, TLSHandshake, NULL, 0, NULL);
        if (s && s != errSSLWouldBlock) {
            (void)drain(c); /* send any fatal alert; retain the original error */
            return s;
        }
        /* Schannel's completed, validated handshake may have one final token.
         * Do not allow application data before the transport accepts it. */
        c->verified = s == 0;
        c->needInput = !c->verified;
    }
}
static OSStatus transfer(SSLContextRef c, int op, uint8_t *data, size_t length, size_t *done) {
    if (c->state == kSSLIdle) return errSecBadReq;
    OSStatus s = handshake(c);
    if (s) return s;
    BOOL blocked = NO;
    for (;;) {
        s = drain(c);
        if (s || *done == length) return s;
        size_t count = 0;
        s = backend(c, op, data + *done, length - *done, &count);
        if (count > length - *done) return errSSLInternal;
        *done += count;
        if (s && s != errSSLWouldBlock) return s;
        if (op == TLSWrite) {
            if (s) return s;
            if (!count) return errSSLInternal;
            continue; /* backend may consume less than one full input buffer */
        }
        /* TLS 1.3 post-handshake messages can also queue encrypted output. */
        OSStatus flushed = drain(c);
        if (flushed) return flushed;
        if (count) return s;
        if (!s) return errSSLInternal;
        s = supply(c, &blocked);
        if (s) return s;
    }
}
static OSStatus shutdownTLS(SSLContextRef c) {
    c->closing = YES;
    if (c->state != kSSLConnected) return 0;
    OSStatus s = drain(c);
    if (s) return s;
    if (!c->shutdownSent) {
        s = backend(c, TLSShutdown, NULL, 0, NULL);
        if (s) return s;
        c->shutdownSent = YES;
    }
    return drain(c);
}

/* A client serializes operations on its context. Hold a reference across
 * callbacks and reject recursive I/O while leaving state getters available. */
static OSStatus operate(SSLContextRef c, int op, void *data, size_t length, size_t *done) {
    if (!c) return errSecParam;
    if (c->busy) return errSecBadReq;
    if (c->state == kSSLClosed) return op == TLSShutdown ? 0 : errSSLClosedGraceful;
    if (c->state == kSSLAborted) return errSSLClosedAbort;
    if (c->closing && !c->peerClosed && op != TLSShutdown) return errSecBadReq;
    [c retain];
    c->busy = YES;
    OSStatus s = errSSLInternal;
    @try {
        if (op == TLSShutdown) s = shutdownTLS(c);
        else if (c->peerClosed) s = errSSLClosedGraceful;
        else if (op == TLSHandshake) s = handshake(c);
        else s = transfer(c, op, data, length, done);
        /* Only Schannel can authenticate a peer close_notify. Send the
         * reciprocal alert before freeing the native session. A blocked
         * transport may resume this step via another read or SSLClose. */
        if (s == errSSLClosedGraceful && op != TLSShutdown && c->state == kSSLConnected) {
            c->peerClosed = YES;
            OSStatus response = shutdownTLS(c);
            if (response) s = response;
        }
    } @finally {
        if (s == errSSLClosedGraceful || (!s && op == TLSShutdown)) {
            c->state = kSSLClosed;
            destroy(c);
        } else if (s && s != errSSLWouldBlock && c->state != kSSLIdle) {
            c->state = kSSLAborted;
            destroy(c);
        }
        c->busy = NO;
        [c release];
    }
    return s;
}
OSStatus SSLHandshake(SSLContextRef c) { return operate(c, TLSHandshake, NULL, 0, NULL); }
OSStatus SSLClose(SSLContextRef c) { return operate(c, TLSShutdown, NULL, 0, NULL); }
OSStatus SSLWrite(SSLContextRef c, const void *data, size_t length, size_t *processed) {
    if (!processed) return errSecParam;
    *processed = 0;
    if (!data && length) return errSecParam;
    return operate(c, TLSWrite, (void *)data, length, processed);
}
OSStatus SSLRead(SSLContextRef c, void *data, size_t length, size_t *processed) {
    if (!processed) return errSecParam;
    *processed = 0;
    if (!data) return errSecParam;
    return operate(c, TLSRead, data, length, processed);
}
OSStatus SSLGetBufferedReadSize(SSLContextRef c, size_t *out) {
    if (!out) return errSecParam;
    *out = 0;
    if (!c) return errSecParam;
    return c->state == kSSLConnected ? backend(c, TLSBuffered, NULL, 0, out) : 0;
}
