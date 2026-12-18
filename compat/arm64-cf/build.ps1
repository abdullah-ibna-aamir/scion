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
function Invoke-CFTool([string]$Path, [string[]]$Flags) {
    & $Path @Flags
    if ($LASTEXITCODE -ne 0) { throw "$Path returned $LASTEXITCODE" }
}
$cflags = @('--no-default-config','--target=arm64-apple-macos11','-ffreestanding','-O2','-fno-stack-protector','-fno-builtin','-Wall','-Wextra','-Werror','-fobjc-runtime=macosx-11','-fno-objc-arc','-fobjc-exceptions','-funwind-tables','-fconstant-cfstrings','-fblocks','-isystem',$sdk,'-c')
$lflags = @('-flavor','darwin','-arch','arm64','-platform_version','macos','11.0','11.0')
Invoke-CFTool $cc ($cflags + @("$PSScriptRoot/cf.m",'-o',"$Out/cf.o"))
Invoke-CFTool $cc ($cflags + @("$PSScriptRoot/notify.m",'-o',"$Out/notify.o"))
Invoke-CFTool $cc ($cflags + @("$PSScriptRoot/keyboard.m",'-o',"$Out/keyboard.o"))
Invoke-CFTool $ld ($lflags + @('-dylib','-install_name','/usr/lib/libScionCF.dylib','-U','_scion_list_keyboards','-o',"$Out/libScionCF.dylib","$Out/cf.o","$Out/notify.o","$Out/keyboard.o") + $libs)
if ($Test) {
    Invoke-CFTool $cc ($cflags + @("$PSScriptRoot/test.m",'-o',"$Out/cf-test.o"))
    Invoke-CFTool $ld ($lflags + @('-o',"$Out/cf-test","$Out/cf-test.o","$Out/libScionCF.dylib") + $libs)
    Write-Output "Run Scion on $Out/cf-test with the new dylib beside Foundation.dylib."
}
