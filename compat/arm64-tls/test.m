/* In-memory transport only. No socket, DNS lookup, account or server.
 * Schannel must produce a ClientHello but never authenticate this fixture. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <string.h>
#include "tls.h"

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "FAIL %d: %s\n", __LINE__, #x); return 1; } } while (0)
typedef struct {
    SSLContextRef context;
    unsigned reads, writes, errors;
    size_t offered, accepted;
    uint8_t next;
    BOOL alert;
} Pipe;

static OSStatus sendRecord(SSLConnectionRef connection, const void *data, size_t *length) {
    Pipe *p = (Pipe *)connection;
    const uint8_t *bytes = data;
    SSLSessionState state;
    if (SSLGetSessionState(p->context, &state) || state != kSSLHandshake) ++p->errors;
    if (++p->writes == 1) {
        if (*length < 6 || bytes[0] != 22 || bytes[1] != 3 || bytes[5] != 1) {
            ++p->errors;
            *length = 0;
            return errSSLClosedAbort;
        }
        if (SSLHandshake(p->context) != errSecBadReq) ++p->errors;
        p->offered = *length;
        p->next = bytes[5];
        *length = p->accepted = 5;
        return errSSLWouldBlock;
    }
    if (p->writes == 2 && (*length != p->offered - 5 || bytes[0] != p->next)) ++p->errors;
    p->accepted += *length;
    return 0;
}
static OSStatus closedWriter(SSLConnectionRef connection, const void *data, size_t *length) {
    (void)connection;
    (void)data;
    *length = 0;
    return errSSLClosedGraceful; /* transport close is not a peer TLS alert */
}
static OSStatus receiveRecord(SSLConnectionRef connection, void *data, size_t *length) {
    Pipe *p = (Pipe *)connection;
    if (p->accepted != p->offered || *length < 7) {
        ++p->errors;
        *length = 0;
        return errSSLClosedAbort;
    }
    ++p->reads;
    *length = 0;
    if (p->reads == 1) return errSSLWouldBlock;
    if (!p->alert) return errSSLClosedGraceful; /* EOF without TLS close_notify */
    /* TLS fatal handshake_failure alert split across two nonblocking reads. */
    static const uint8_t alert[] = {21, 3, 3, 0, 2, 2, 40};
    if (p->reads > 3) return errSSLClosedAbort;
    *length = p->reads == 2 ? 3 : 4;
    memcpy(data, alert + (p->reads == 2 ? 0 : 3), *length);
    return errSSLWouldBlock;
}
static int exercise(BOOL alert) {
    Pipe pipe = {.alert = alert};
    SSLContextRef c = SSLCreateContext(NULL, kSSLClientSide, kSSLStreamType);
    CHECK(c);
    pipe.context = c;
    CHECK(CFRetain((CFTypeRef)c) == (CFTypeRef)c);
    CFRelease((CFTypeRef)c);
    SSLSessionState state;
    SSLConnectionRef connection;
    CHECK(!SSLGetSessionState(c, &state) && state == kSSLIdle);
    CHECK(!SSLSetConnection(c, &pipe));
    CHECK(!SSLGetConnection(c, &connection) && connection == &pipe);
    CHECK(!SSLSetIOFuncs(c, receiveRecord, sendRecord));
    CHECK(SSLSetPeerDomainName(c, "bad\0host", 8) == errSecParam);
    CHECK(SSLSetPeerDomainName(c, "*.invalid", 9) == errSecParam);
    CHECK(SSLSetPeerDomainName(c, "127.0.0.1", 9) == errSecParam);
    CHECK(SSLHandshake(c) == errSecParam && !pipe.writes && !pipe.reads);
    CHECK(!SSLSetPeerDomainName(c, "example.invalid", 15));
    CHECK(!SSLSetProtocolVersionMin(c, kTLSProtocol12));
    CHECK(!SSLSetProtocolVersionMax(c, kTLSProtocol13));
    CHECK(!SSLSetSessionOption(c, 0, 0));
    CHECK(!SSLSetCertificate(c, NULL));
    size_t done = 42;
    uint8_t byte = 0x51;
    CHECK(SSLWrite(c, &byte, 1, &done) == errSecBadReq && !done);
    CHECK(!SSLGetBufferedReadSize(c, &done) && !done);
    CHECK(SSLHandshake(c) == errSSLWouldBlock);
    CHECK(pipe.writes == 1 && !pipe.reads && !pipe.errors);
    CHECK(!SSLGetSessionState(c, &state) && state == kSSLHandshake);
    CHECK(SSLSetConnection(c, NULL) == errSecBadReq);
    CHECK(SSLHandshake(c) == errSSLWouldBlock);
    CHECK(pipe.writes == 2 && pipe.reads == 1 && !pipe.errors && pipe.accepted == pipe.offered);
    OSStatus s = SSLHandshake(c);
    if (alert) {
        CHECK(s == errSSLWouldBlock && pipe.reads == 2);
        s = SSLHandshake(c);
        CHECK(s < 0 && s != errSSLWouldBlock && s != errSSLClosedGraceful && pipe.reads == 3);
    } else CHECK(s == errSSLClosedNoNotify);
    CHECK(!pipe.errors && !SSLGetSessionState(c, &state) && state == kSSLAborted);
    CHECK(SSLRead(c, &byte, 1, &done) == errSSLClosedAbort && !done && byte == 0x51);
    CHECK(SSLWrite(c, &byte, 1, &done) == errSSLClosedAbort && !done);
    SecTrustRef trust = (SecTrustRef)(uintptr_t)1;
    CHECK(SSLCopyPeerTrust(c, &trust) == errSecUnimplemented && !trust);
    CFRelease((CFTypeRef)c);
    return 0;
}

int main(void) {
    @autoreleasepool {
        CHECK(!SSLCreateContext(NULL, kSSLServerSide, kSSLStreamType));
        CHECK(!SSLCreateContext(NULL, kSSLClientSide, kSSLDatagramType));
        CHECK(SSLHandshake(nil) == errSecParam);
        SSLContextRef c = SSLCreateContext(NULL, kSSLClientSide, kSSLStreamType);
        SSLCipherSuite suite = 0x1301;
        size_t count = 1;
        CHECK(SSLGetNumberEnabledCiphers(c, &count) == errSecUnimplemented && !count);
        CHECK(SSLGetEnabledCiphers(c, &suite, &count) == errSecUnimplemented && !count);
        CHECK(SSLSetEnabledCiphers(c, &suite, 1) == errSecUnimplemented);
        CHECK(SSLSetCertificate(c, (CFArrayRef)@[]) == errSecUnimplemented);
        CHECK(SSLSetSessionOption(c, 0, 1) == errSecUnimplemented);
        CHECK(SSLSetProtocolVersionMax(c, kTLSProtocol11) == errSecUnimplemented);
        CHECK(SSLHandshake(c) == errSecUnimplemented);
        CHECK(!SSLClose(c));
        SSLSessionState state;
        CHECK(!SSLGetSessionState(c, &state) && state == kSSLClosed);
        CFRelease((CFTypeRef)c);
        c = SSLCreateContext(NULL, kSSLClientSide, kSSLStreamType);
        Pipe pipe = {.context = c};
        CHECK(!SSLSetConnection(c, &pipe));
        CHECK(!SSLSetIOFuncs(c, receiveRecord, closedWriter));
        CHECK(!SSLSetPeerDomainName(c, "example.invalid", 15));
        CHECK(SSLHandshake(c) == errSSLClosedNoNotify);
        CHECK(!SSLGetSessionState(c, &state) && state == kSSLAborted && !pipe.reads);
        CFRelease((CFTypeRef)c);
        CHECK(!exercise(NO));
        CHECK(!exercise(YES));
        puts("TLS OK: partial I/O, TLS alert and unauthenticated EOF rejected");
    }
    return 0;
}
