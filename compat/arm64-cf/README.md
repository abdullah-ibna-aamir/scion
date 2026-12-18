# ARM64 guest CoreFoundation supplement

This Objective-C library extends Scion's existing Foundation classes. The host registers it on launches that load Foundation. Its selectors and classes must be registered before the application starts using them.

## Build and test

Use the Windows ARM64 LLVM toolchain, including the Darwin linker driver. Scion's Foundation.dylib, libobjc.A.dylib and libSystem.B.dylib must be present in the guest lib directory.

~~~powershell
.\compat\arm64-cf\build.ps1 -LlvmBin $llvmBin -GuestLib .\bin\lib -Out .\out\cf -Test
Copy-Item .\out\cf\libScionCF.dylib .\bin\lib\
.\bin\scion.exe .\out\cf\cf-test
~~~

The fixture exercises UTF-16 indexing, multibyte conversion, numeric precision, data and collection callbacks, UUID constants, locale objects, the main bundle and notification dispatch. The [keyboard fixture](../../tests/windows-arm64/keyboard.m) also checks CFData copying, byte access, layout snapshots, synthetic space translation, invalid parameters and Touch Bar model behavior. It runs with the AppKit tests.

## Keyboard layout snapshots

The Carbon text input bridge reads the current Windows keyboard layout and lists up to 64 loaded layouts through [GetKeyboardLayoutList](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-getkeyboardlayoutlist). The host tests synthetic character mappings using [VkKeyScanExW](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-vkkeyscanexw) and [ToUnicodeEx](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-tounicodeex). The test allows Shift and AltGr, requires space, ten decimal digits and each Latin letter in at least one case. It makes no assumption about US punctuation positions. No keys are recorded and no input source is activated.

The ASCII lookup prefers the active layout and then the last eligible layout observed by this process. If neither qualifies, it uses the first eligible loaded layout, or returns null for an empty list. Source properties include the Windows locale, display label, identifier, selection, enablement and ASCII eligibility. CFData holds an opaque token for this bridge's `UCKeyTranslate`. Applications that parse a native Apple layout table directly cannot use the token.

The bridge approximates keyboard geometry with the ANSI type and translates individual keys. Dead keys can produce spacing accents. Full composition, IME candidate selection, system-wide input history and layout change notifications are unsupported. The Touch Bar model has no physical display.

## Scope

- Strings use NSString indexing. Byte conversion supports UTF-8, UTF-16, UTF-32, ASCII and Latin-1. Searching uses Scion's case-insensitive, backwards and anchored search flags. Cluster boundaries inherit its Unicode support.
- Numeric conversion covers conventional signed Darwin LP64 integer and floating-point CFNumber types. Out-of-range conversions can lose information and report failure.
- The Data and String NoCopy variants take private copies. Scion's guest library currently uses the same value for the null and default deallocators. The supplement leaves the original storage untouched, so callers expecting automatic deallocation may retain memory.
- Arrays, dictionaries and sets require objects compatible with Foundation. Custom allocator and collection callback policies remain unsupported.
- Core Foundation provides three distinct notification centers. The local center shares NSNotificationCenter.defaultCenter. The distributed and Darwin centers each keep separate subscriptions inside this guest process. All three deliver callbacks synchronously and permit removal during a callback. The local and distributed centers compare sender identity. The Darwin center delivers names only and ignores the sender and user information. Cross-process delivery, system events and suspension policies for these centers are unsupported.
- The separate [Darwin notify API](https://raw.githubusercontent.com/apple-oss-distributions/Libnotify/main/notify.h) supports process-local registrations, polling, named posts, shared 64-bit state and asynchronous delivery on the selected guest queue. Nested suspensions coalesce pending posts. Cancellation suppresses queued deliveries and allows an executing handler to finish. State expires after the last registration is removed. No system events or cross-process posts arrive. File descriptor, Mach port and signal registrations report an unavailable notification server.
- Bundle, date, locale, property-list and UUID functions use existing guest Foundation behavior. No host access to credentials or platform services is added here.
