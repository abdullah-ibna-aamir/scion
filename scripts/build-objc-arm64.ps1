#requires -Version 7.0
# Build Scion's Objective-C runtime for Mach-O ARM64 with the same ABI as src/build.sh.
[CmdletBinding()]
param(
    [string]$Llvm = $env:LLVM_MINGW,
    [string]$GuestDir = "$PSScriptRoot\..\bin\win-arm64",
    [string]$Output = "$PSScriptRoot\..\out\objc-arm64"
)
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path -LiteralPath "$PSScriptRoot\..").Path
$lib = (Resolve-Path -LiteralPath "$GuestDir\lib").Path
$bin = (Resolve-Path -LiteralPath "$Llvm\bin").Path
$out = (New-Item -ItemType Directory -Path $Output -Force).FullName
$target = @('--no-default-config','-target','arm64-apple-macos11')
$flags = $target + @('-O2','-fno-stack-protector','-ffreestanding','-funwind-tables','-fexceptions',
                      '-isystem',"$repo\sdk\include",'-Wno-deprecated-non-prototype')
& "$bin\clang.exe" @flags -std=c11 -c "$repo\src\objc\objc.c" -o "$out\objc.o"
if ($LASTEXITCODE) { throw 'Objective-C runtime compilation failed' }
& "$bin\clang.exe" @flags -fobjc-runtime=macosx-11 -fno-objc-arc -fobjc-exceptions -Wno-objc-root-class -c "$repo\src\objc\NSObject.m" -o "$out\NSObject.o"
if ($LASTEXITCODE) { throw 'NSObject compilation failed' }
& "$bin\clang.exe" @target -c "$repo\src\objc\msgsend_arm64.s" -o "$out\msgsend.o"
if ($LASTEXITCODE) { throw 'ARM64 message dispatch assembly failed' }
& "$bin\ld.lld.exe" -flavor darwin -dylib -arch arm64 -platform_version macos 11.0 11.0 -install_name /usr/lib/libobjc.A.dylib -o "$out\libobjc.A.dylib" "$out\objc.o" "$out\NSObject.o" "$out\msgsend.o" "$lib\libc++.1.dylib" "$lib\libSystem.B.dylib"
if ($LASTEXITCODE) { throw 'Objective-C runtime link failed' }
Write-Output "Built $out\libobjc.A.dylib"
