# Secure Transport client subset for Windows ARM64

`libScionTLS.dylib` implements the 19 Secure Transport imports observed in
the original ARM64 macOS CLI helper. It requires a matching Scion host
exporting `_scion_tls`. Scion loads it alongside the other guest libraries.

The guest owns the Objective-C context, calls the Darwin transport callbacks
and buffers partially written encrypted records. The host owns Schannel
credentials, session state, verification and encryption. The connection
pointer is borrowed and never passed to Windows. Callers must serialize
operations on a context, keep their connection valid through callbacks and
release the context with `CFRelease`.

## Scope

- Stream clients using the default allocator, an ASCII DNS hostname
  (including IDNA A-labels) and the system trust store.
- TLS 1.2 or 1.3 within Windows policy. Earlier minimum versions retain
  a TLS 1.2 floor. An upper bound below TLS 1.2 fails.
- A Schannel handshake must complete and its final encrypted output must
  drain before the guest enters the connected state.
- A transport EOF without an authenticated TLS close alert returns
  `errSSLClosedNoNotify`. Partial reads and writes use `errSSLWouldBlock`.
- No servers, datagrams, automatic client credentials, custom certificates,
  custom cipher suites, cipher enumeration, trust overrides, manual trust
  callbacks or `SecTrust` objects. Unsupported security settings fail and
  stop that context from handshaking. Applications that need these settings
  may stop before sending any data.

## Reproduce the local test

From the repository root, point `$stage` at a **private test copy** of the
matching executable and `lib` directory. Set `$llvm` to the LLVM-MinGW root.

```powershell
.\compat\arm64-tls\build.ps1 -LlvmBin "$llvm\bin" -GuestLib "$stage\lib" -Out "$stage\test" -Test
Copy-Item "$stage\test\libScionTLS.dylib" "$stage\lib\" -Force
& "$stage\scion.exe" "$stage\test\tls-test"
```

The fixture passes encrypted records only through in-memory callbacks.
It checks an actual Schannel ClientHello, a blocked partial write, a
fragmented fatal alert, premature EOF, unsupported configuration and the
absence of plaintext after failure. Success prints `TLS OK:` and exits 0.
It does not prove successful server authentication, login or model access.

## ABI references

The guest declarations follow Apple's
[SecureTransport.h](https://github.com/apple-oss-distributions/Security/blob/main/OSX/libsecurity_ssl/lib/SecureTransport.h),
[SecProtocolTypes.h](https://github.com/apple-oss-distributions/Security/blob/main/header_symlinks/Security/SecProtocolTypes.h),
[CipherSuite.h](https://github.com/apple-oss-distributions/Security/blob/main/header_symlinks/Security/CipherSuite.h)
and [SecBase.h](https://github.com/apple-oss-distributions/Security/blob/main/header_symlinks/Security/SecBase.h).
The native peer shutdown sequence follows Microsoft's
[Schannel shutdown guidance](https://learn.microsoft.com/en-us/windows/win32/secauthn/shutting-down-an-schannel-connection).
