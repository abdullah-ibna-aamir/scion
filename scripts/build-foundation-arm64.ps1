#requires -Version 7.0
# Cross-build Foundation for Apple Silicon from Scion sources on Windows.
[CmdletBinding()]
param(
    [string]$Llvm = $env:LLVM_MINGW,
    [string]$GuestDir = "$PSScriptRoot\..\bin\win-arm64",
    [string]$Output = "$PSScriptRoot\..\out\foundation-arm64",
    [switch]$AppKit
)
$ErrorActionPreference = 'Stop'
if (!$Llvm) { throw 'Set LLVM_MINGW or pass -Llvm pointing at the extracted LLVM-MinGW directory.' }
$cc = (Resolve-Path -LiteralPath "$Llvm\bin\clang.exe").Path
$ld = (Resolve-Path -LiteralPath "$Llvm\bin\ld.lld.exe").Path
$repo = (Resolve-Path -LiteralPath "$PSScriptRoot\..").Path
$lib = (Resolve-Path -LiteralPath "$GuestDir\lib").Path
$out = (New-Item -ItemType Directory -Path $Output -Force).FullName
$obj = (New-Item -ItemType Directory -Path "$out\obj" -Force).FullName
# Keep the object order consistent with the shell glob in src/build.sh.
$names = 'NSString','appleevents','calendar','cf','coder','collections','constlit','eventkit','extra','json','kvo','more','plist','regex','runloop','swift','system','url','xpc'
$framework = 'Foundation'
$version = 'A'
$libraries = @("$lib\libobjc.A.dylib", "$lib\libSystem.B.dylib")
$flags = @('-target','arm64-apple-macos11','-O2','-fno-stack-protector','-ffreestanding',
    '-isystem',"$repo\sdk\include",'-fobjc-runtime=macosx-11','-fno-objc-arc','-fobjc-exceptions',
    '-funwind-tables','-fconstant-cfstrings','-fexceptions','-fno-objc-constant-literals',
    '-Wno-objc-protocol-method-implementation','-Wno-nonnull','-Wno-missing-noescape',
    '-Wno-unused-property-ivar','-Wno-objc-missing-super-calls','-Wno-objc-designated-initializers',
    '-Wno-incomplete-implementation','-Wno-objc-method-access','-Wno-atomic-property-with-user-defined-accessor',
    '-Wno-gnu-folding-constant','-Wno-mismatched-parameter-types')
if ($AppKit) {
    $framework = 'AppKit'
    $version = 'C'
    $names = 'access','session','app','assets','captions','cg','cgdraw','coretext','document','draw','iokit','kits','layout','location','lzfse','menu','misc','nib','notify','spelling','opengl','statusbar','table','widgets','window'
    $flags = @($flags | Where-Object { $_ -ne '-ffreestanding' }) + @('-isysroot',"$repo\sdk\darwin",'-Wno-objc-property-no-attribute','-Wno-objc-protocol-property-synthesis','-Wno-protocol','-Wno-deprecated-declarations')
    $libraries = @('-U','_scion_caption_settings','-U','_scion_spelling',"$lib\Metal.dylib","$lib\Foundation.dylib") + $libraries
}
$objects = @()
$jobs = @()
foreach ($name in $names) {
    $outputObj = "$obj\$name.o"
    $objects += $outputObj
    $si = [Diagnostics.ProcessStartInfo]::new()
    $si.FileName = $cc
    $si.UseShellExecute = $false
    $si.CreateNoWindow = $true
    foreach ($arg in ($flags + @('-c',"$repo\src\$($framework.ToLowerInvariant())\$name.m",'-o',$outputObj))) {
        $si.ArgumentList.Add($arg)
    }
    $jobs += [Diagnostics.Process]::Start($si)
}
$failed = @()
for ($i=0; $i -lt $jobs.Count; ++$i) {
    $jobs[$i].WaitForExit()
    if ($jobs[$i].ExitCode) { $failed += $names[$i] }
    $jobs[$i].Dispose()
}
if ($failed.Count) { throw "$framework compilation failed for $failed" }
if ($AppKit) {
    $glObject = "$obj\opengl-c.o"
    & $cc -target arm64-apple-macos11 -O2 -fno-stack-protector -ffreestanding -std=c11 -c "$repo\src\opengl.c" -o $glObject
    if ($LASTEXITCODE) { throw 'AppKit OpenGL bridge compilation failed' }
    $objects += $glObject
}

& $ld -flavor darwin -dylib -arch arm64 -platform_version macos 11.0 11.0 -install_name "/System/Library/Frameworks/$framework.framework/Versions/$version/$framework" -o "$out\$framework.dylib" @objects @libraries
if ($LASTEXITCODE) { throw "$framework link failed" }
Write-Output "Built $out\$framework.dylib"
