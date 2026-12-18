[CmdletBinding()]
param (
    [Parameter(Mandatory=$true)] [string] $LlvmBin,
    [Parameter(Mandatory=$true)] [string] $GuestLib,
    [Parameter(Mandatory=$true)] [string] $Out,
    [switch] $Test
)
$ErrorActionPreference = 'Stop'
$cc = Join-Path $LlvmBin 'clang.exe'
$ld = Join-Path $LlvmBin 'ld.lld.exe'
$sdk = Join-Path $PSScriptRoot '../../sdk/include'
$libs = @("$GuestLib/Foundation.dylib","$GuestLib/libobjc.A.dylib","$GuestLib/libSystem.B.dylib")
New-Item -ItemType Directory -Path $Out -Force | Out-Null
function Invoke-BundleTool([string]$Path, [string[]]$Flags) {
    & $Path @Flags
    if ($LASTEXITCODE -ne 0) { throw "$Path returned $LASTEXITCODE" }
}
$cflags = @('--no-default-config','--target=arm64-apple-macos11','-ffreestanding','-O2','-fno-stack-protector','-fno-builtin','-Wall','-Wextra','-Werror','-fobjc-runtime=macosx-11','-fno-objc-arc','-fobjc-exceptions','-funwind-tables','-fconstant-cfstrings','-fblocks','-isystem',$sdk,'-c')
$lflags = @('-flavor','darwin','-arch','arm64','-platform_version','macos','11.0','11.0')
Invoke-BundleTool $cc ($cflags + @("$PSScriptRoot/bundle.m",'-o',"$Out/bundle.o"))
Invoke-BundleTool $cc ($cflags + @("$PSScriptRoot/system-configuration.m",'-o',"$Out/system-configuration.o"))
$optionalImports = @('-U','_CFRunLoopSourceCreate','-U','_CFRunLoopSourceSignal','-U','_CFRunLoopSourceIsValid','-U','_getifaddrs','-U','_freeifaddrs','-U','_scion_current_session')
Invoke-BundleTool $ld ($lflags + @('-dylib','-install_name','/usr/lib/libScionBundle.dylib','-o',"$Out/libScionBundle.dylib","$Out/bundle.o","$Out/system-configuration.o") + $optionalImports + $libs)
if ($Test) {
    Invoke-BundleTool $cc ($cflags + @("$PSScriptRoot/test.m",'-o',"$Out/bundle-test.o"))
    Invoke-BundleTool $ld ($lflags + @('-o',"$Out/bundle-test","$Out/bundle-test.o","$Out/libScionBundle.dylib") + $libs)
    Write-Output "Run Scion on $Out/bundle-test with the new dylib beside Foundation.dylib."
    if (Test-Path -LiteralPath "$GuestLib/libScionRunLoop.dylib") {
        Invoke-BundleTool $cc ($cflags + @("$PSScriptRoot/system-configuration-test.m",'-o',"$Out/system-configuration-test.o"))
        Invoke-BundleTool $ld ($lflags + @('-U','_if_nametoindex','-o',"$Out/system-configuration-test","$Out/system-configuration-test.o","$Out/libScionBundle.dylib","$GuestLib/libScionRunLoop.dylib") + $libs)
        Write-Output "Run Scion on $Out/system-configuration-test with the bundle and run loop dylibs."
    }
}
