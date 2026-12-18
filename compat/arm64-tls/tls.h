/* Darwin ARM64 Secure Transport subset. See README.md for the Apple headers. */
#pragma once
#include <CoreFoundation/CoreFoundation.h>
#include <stddef.h>
#include <stdint.h>

typedef int32_t OSStatus;
typedef int32_t SSLProtocol, SSLProtocolSide, SSLConnectionType, SSLSessionOption, SSLSessionState;
typedef uint16_t SSLCipherSuite; /* Apple Silicon, unlike macOS x86_64 */
typedef const void *SSLConnectionRef;
typedef struct __SecTrust *SecTrustRef;
typedef OSStatus (*SSLReadFunc)(SSLConnectionRef, void *, size_t *);
typedef OSStatus (*SSLWriteFunc)(SSLConnectionRef, const void *, size_t *);
#ifdef __OBJC__
@class SCWinTLS;
typedef SCWinTLS *SSLContextRef;
#else
typedef struct SCWinTLS *SSLContextRef;
#endif

enum { kSSLServerSide, kSSLClientSide };
enum { kSSLStreamType, kSSLDatagramType };
enum { kSSLIdle, kSSLHandshake, kSSLConnected, kSSLClosed, kSSLAborted };
enum { kTLSProtocol1 = 4, kTLSProtocol11 = 7, kTLSProtocol12 = 8, kTLSProtocol13 = 10,
       kTLSProtocolMaxSupported = 999 };
enum { errSecUnimplemented = -4, errSecParam = -50, errSecBadReq = -909,
       errSSLProtocol = -9800, errSSLWouldBlock = -9803, errSSLClosedGraceful = -9805,
       errSSLClosedAbort = -9806, errSSLInternal = -9810, errSSLClosedNoNotify = -9816 };

SSLContextRef SSLCreateContext(CFAllocatorRef, SSLProtocolSide, SSLConnectionType);
OSStatus SSLGetSessionState(SSLContextRef, SSLSessionState *);
OSStatus SSLSetIOFuncs(SSLContextRef, SSLReadFunc, SSLWriteFunc);
OSStatus SSLSetConnection(SSLContextRef, SSLConnectionRef);
OSStatus SSLGetConnection(SSLContextRef, SSLConnectionRef *);
OSStatus SSLSetPeerDomainName(SSLContextRef, const char *, size_t);
OSStatus SSLSetProtocolVersionMin(SSLContextRef, SSLProtocol);
OSStatus SSLSetProtocolVersionMax(SSLContextRef, SSLProtocol);
OSStatus SSLSetSessionOption(SSLContextRef, SSLSessionOption, Boolean);
OSStatus SSLSetCertificate(SSLContextRef, CFArrayRef);
OSStatus SSLCopyPeerTrust(SSLContextRef, SecTrustRef *);
OSStatus SSLGetNumberEnabledCiphers(SSLContextRef, size_t *);
OSStatus SSLGetEnabledCiphers(SSLContextRef, SSLCipherSuite *, size_t *);
OSStatus SSLSetEnabledCiphers(SSLContextRef, const SSLCipherSuite *, size_t);
OSStatus SSLHandshake(SSLContextRef);
OSStatus SSLWrite(SSLContextRef, const void *, size_t, size_t *);
OSStatus SSLRead(SSLContextRef, void *, size_t, size_t *);
OSStatus SSLGetBufferedReadSize(SSLContextRef, size_t *);
OSStatus SSLClose(SSLContextRef);
