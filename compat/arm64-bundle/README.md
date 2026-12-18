# ARM64 guest bundle and file lookup

Scion loads `libScionBundle.dylib` beside the guest Foundation library. It
provides Core Foundation URL and symbol lookup functions and runs directory
filters and comparison callbacks with the Darwin ARM64 calling convention.

## Build and test

From the repository root in PowerShell 7, set `LLVM_MINGW` to the extracted
LLVM-MinGW directory. Use a disposable copy of the ARM64 package with its
guest libraries in `lib`. These commands replace the copy's bundle library.

~~~powershell
$stage = (Resolve-Path '.\bin\win-arm64').Path
$out = '.\out\bundle-arm64'
.\compat\arm64-bundle\build.ps1 -LlvmBin "$env:LLVM_MINGW\bin" -GuestLib "$stage\lib" -Out $out -Test
Copy-Item "$out\libScionBundle.dylib" "$stage\lib\" -Force
Push-Location $out
try {
    & "$stage\scion.exe" (Resolve-Path '.\bundle-test').Path
    if ($LASTEXITCODE) { throw "Bundle test exited with $LASTEXITCODE" }
} finally { Pop-Location }
~~~

Expect `PASS fnmatch`, `PASS scandir` and `PASS bundle`. The test creates a
process-specific directory under its working directory. It sorts 19 locale
files in reverse order and excludes a hidden file, an unrelated file and
a directory with a matching extension. It also tests empty results, omitted
callbacks and a missing directory. It removes the fixtures before returning.
The URL checks use sample path and HTTPS strings without network access.

To exercise the libraries already in a package, run the broader suite.

~~~powershell
.\tests\windows-arm64\run.ps1 -Scion "$stage\scion.exe" -NoGui -Supplements
~~~

## Scope and limits

- `scandir` uses the guest's 64-bit Darwin directory entries. The caller
  frees every returned entry and then the pointer array. Enumeration uses
  the host filesystem through Scion's existing directory functions.
- `fnmatch` uses byte-oriented matching for stars, single-character
  wildcards, bracket ranges, negation and escapes. It handles path separators,
  leading periods and leading directory matches. Case folding covers ASCII.
  Unicode collation and POSIX named character classes are unsupported.
- URL creation and copying use Foundation objects and follow Core Foundation
  ownership rules. POSIX paths and Windows separator conversion are supported.
  Classic HFS paths and custom allocators are unsupported.
- `CFBundleGetFunctionPointerForName` uses the bundle executable path and
  Scion's guest dynamic loader. Unavailable symbols return a null pointer.
  The host handles extracted bundle link manifests separately.
- Open Directory session and node lookups report unavailable services.
  Managed preference checks return false. The caption notification constant
  provides a name for observers without a system notification source.
