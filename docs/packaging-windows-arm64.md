# Portable Scion build for Windows on ARM64

Use PowerShell 7 on Windows ARM64, a local 7-Zip installation and LLVM-MinGW for ARM64. Building the native host also requires Cargo and the aarch64-pc-windows-msvc Rust target. The script reads local archives and invokes the build tools. It does not install or launch the applications.

## Pinned inputs

| Download | SHA-256 |
|---|---|
| [Scion v0.4.1 Windows release](https://github.com/inigo99/scion/releases/download/v0.4.1/scion-0.4.1-windows-x64.zip) | 68d2247982fd90628b47fcf87bcbd98c4c85dc9c2281a9cf34601a06e057916d |
| [Hex Fiend 2.18.1 DMG](https://github.com/HexFiend/HexFiend/releases/download/v2.18.1/Hex_Fiend_2.18.1.dmg) | 837041623a21eaae59b9b6c0bb7f75533938ab96580861ee7e276bb926e0e076 |
| [LLVM-MinGW 20261215 UCRT ARM64](https://github.com/mstorsjo/llvm-mingw/releases/download/20261215/llvm-mingw-20261215-ucrt-aarch64.zip) | 229e7ee3a76c1a8a1814691508bbd1671976262f7b63b9c260aeac3bad047bc6 |

The package script checks the first two file hashes before extracting them. GitHub release metadata lists the Scion and LLVM digests. The Hex Fiend digest was measured from the release asset. Check the toolchain ZIP with Get-FileHash before unpacking it. The reference build used 7-Zip 26.01 ARM64.

## Build

Run from the repository root. This example assumes the two archives and extracted toolchain are under deps. Change the arguments to match your directories. Choose a fresh output directory each time.

~~~powershell
$inputs = @{
    Llvm = '.\deps\llvm-mingw-20261215-ucrt-aarch64'
    ScionZip = '.\deps\scion-0.4.1-windows-x64.zip'
    HexDmg = '.\deps\Hex_Fiend_2.18.1.dmg'
    SevenZip = "$env:ProgramFiles\7-Zip\7z.exe"
    Output = '.\bin\Scion-Windows-ARM64'
}
.\scripts\package-win-arm64.ps1 @inputs
~~~

The default build compiles the Windows host from the checkout. To reuse your own ARM64 host, add -PrebuiltHost with the path to scion.exe. This skips host compilation and avoids concurrent writes to the host compiler’s object directory. The launcher, guest frameworks and supplements still build from source. Add -NoZip to stop after producing the portable directory.

## Contents and checks

1. The Scion archive supplies universal Mac libraries and the license files. Its Intel Windows binaries are excluded.
2. The script cross-compiles Foundation and AppKit, then builds all compat/arm64-*/build.ps1 supplements in private object directories.
3. The script extracts 308 regular files from Hex Fiend.app and its separate license. It verifies each file against the image and maps all eight internal HFS+ symlinks into Hex Fiend.app.scion-links beside the app. Sample.bin contains the values 0 through 255 in order.
4. Both Windows executables must have ARM64 machine type 0xAA64. Every guest library and the seven Mach-O binaries in the Hex Fiend bundle must contain an ARM64 slice. Some unchanged universal files also contain Intel slices.
5. SHA256SUMS.txt covers the files relative to the portable directory. The ZIP uses sorted payload names and fixed entry timestamps. Compiler versions, linker-generated IDs and host executable timestamps can affect byte-for-byte hashes between builds.

Extract the full archive before opening Hex Fiend.exe. The launcher, scion.exe, Hex Fiend.app, Hex Fiend.app.scion-links, lib and Sample.bin must stay together. Use disposable copies for editing tests. The compatibility layer has the same access as the account running it. The bundle includes the Scion license, its third-party notices and licenses/Hex-Fiend.txt. ChatGPT and the development toolchain are separate downloads.

## Verify a bundle or create a link map

~~~powershell
.\tests\windows-arm64\verify-bundle.ps1 -Dmg $inputs.HexDmg -App '.\bin\Scion-Windows-ARM64\Hex Fiend.app' -ExpectedSha256 '837041623a21eaae59b9b6c0bb7f75533938ab96580861ee7e276bb926e0e076' -LinkMap
~~~

The verifier inventories regular files, streams the original bytes through 7-Zip and compares the exact paths, sizes and SHA-256 hashes, including nested bundles. It excludes alternate streams and checks the order reported by 7-Zip. Without -LinkMap it makes no filesystem changes.

With -LinkMap the verifier writes a separate file beside the app with the suffix .scion-links. The file uses UTF-8 without a byte order mark and LF line endings. Each row contains a link path, a tab and its resolved target path. Both paths are relative to the .app root with forward slashes. For example, Contents/Frameworks/HexFiend.framework/HexFiend points to Contents/Frameworks/HexFiend.framework/Versions/A/HexFiend.

The verifier follows links within the image to resolve chains. Absolute, escaping, cyclic, malformed and missing targets are rejected and reported. It leaves the app unchanged and refuses to overwrite a different sidecar. The package requires all eight expected links and covers the generated sidecar in SHA256SUMS.txt. This verifies correspondence with the supplied image. It does not authenticate the publisher.
