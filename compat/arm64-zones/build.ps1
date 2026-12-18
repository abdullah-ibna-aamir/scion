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
$libsys = Join-Path $GuestLib 'libSystem.B.dylib'
if (!(Test-Path -LiteralPath $libsys -PathType Leaf)) { throw "Missing $libsys" }
New-Item -ItemType Directory -Path $Out -Force | Out-Null
function Invoke-ZoneTool([string]$Path, [string[]]$Flags) {
    & $Path @Flags
    if ($LASTEXITCODE -ne 0) { throw "$Path returned $LASTEXITCODE" }
}
$cflags = @('--no-default-config','--target=arm64-apple-macos11','-ffreestanding','-O2','-fno-stack-protector','-fno-builtin','-Wall','-Wextra','-Werror','-c')
$lflags = @('-flavor','darwin','-arch','arm64','-platform_version','macos','11.0','11.0')
Invoke-ZoneTool $cc ($cflags + @("$PSScriptRoot/zones.c",'-o',"$Out/zones.o"))
Invoke-ZoneTool $cc ($cflags + @("$PSScriptRoot/darwin.c",'-o',"$Out/darwin.o"))
Invoke-ZoneTool $cc ($cflags + @("$PSScriptRoot/sandbox.c",'-o',"$Out/sandbox.o"))
Invoke-ZoneTool $ld ($lflags + @('-dylib','-install_name','/usr/lib/libScionZones.dylib','-o',"$Out/libScionZones.dylib","$Out/zones.o","$Out/darwin.o","$Out/sandbox.o",$libsys))
if ($Test) {
    Invoke-ZoneTool $cc ($cflags + @("$PSScriptRoot/test.c",'-o',"$Out/zone-test.o"))
    Invoke-ZoneTool $ld ($lflags + @('-o',"$Out/zone-test","$Out/zone-test.o","$Out/libScionZones.dylib",$libsys))
    Invoke-ZoneTool $cc @('--target=aarch64-w64-mingw32','-O2','-Wall','-Wextra','-Werror',"$PSScriptRoot/test.c","$PSScriptRoot/zones.c",'-o',"$Out/zone-test.exe")
    Invoke-ZoneTool "$Out/zone-test.exe" @()
}
