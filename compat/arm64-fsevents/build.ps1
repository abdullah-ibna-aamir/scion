[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string]$LlvmBin,
    [Parameter(Mandatory)] [string]$GuestLib,
    [Parameter(Mandatory)] [string]$Out,
    [switch]$Test
)
$ErrorActionPreference = 'Stop'
$cc = Join-Path $LlvmBin 'clang.exe'
$ld = Join-Path $LlvmBin 'ld.lld.exe'
$sdk = Join-Path $PSScriptRoot '../../sdk'
$libs = @("$GuestLib/Foundation.dylib", "$GuestLib/libobjc.A.dylib", "$GuestLib/libSystem.B.dylib")
New-Item -ItemType Directory -Path $Out -Force | Out-Null
function Invoke-FSEventsTool([string]$Path, [string[]]$Flags) {
    & $Path @Flags
    if ($LASTEXITCODE) { throw "$Path returned $LASTEXITCODE" }
}
$cflags = @('--no-default-config','--target=arm64-apple-macos11','-isysroot',"$sdk/darwin",'-isystem',"$sdk/include",
            '-fblocks','-fobjc-runtime=macosx-11','-fno-objc-arc','-fobjc-exceptions','-fconstant-cfstrings',
            '-fno-objc-constant-literals','-O2','-Wall','-Wextra','-Werror','-c')
$lflags = @('-flavor','darwin','-arch','arm64','-platform_version','macos','11.0','11.0')
$dylib = "$Out/libScionFSEvents.dylib"
Invoke-FSEventsTool $cc ($cflags + @("$PSScriptRoot/fsevents.m",'-o',"$Out/fsevents.o"))
Invoke-FSEventsTool $ld ($lflags + @('-dylib','-install_name','/usr/lib/libScionFSEvents.dylib','-o',$dylib,
    "$Out/fsevents.o",'-U','_scion_fsevents') + $libs)
if ($Test) {
    Invoke-FSEventsTool $cc ($cflags + @("$PSScriptRoot/test.m",'-o',"$Out/fsevents-test.o"))
    Invoke-FSEventsTool $ld ($lflags + @('-o',"$Out/fsevents-test","$Out/fsevents-test.o",$dylib) + $libs)
}
