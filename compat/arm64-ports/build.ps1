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
$sdk = Join-Path $PSScriptRoot '../../sdk'
$system = Join-Path $GuestLib 'libSystem.B.dylib'
if (!(Test-Path -LiteralPath $system -PathType Leaf)) { throw "Missing $system" }
New-Item -ItemType Directory -Path $Out -Force | Out-Null
function Invoke-PortsTool([string]$Path, [string[]]$Flags) {
    & $Path @Flags
    if ($LASTEXITCODE -ne 0) { throw "$Path returned $LASTEXITCODE" }
}
$cflags = @('--no-default-config','--target=arm64-apple-macos11','-isysroot',"$sdk/darwin",'-isystem',"$sdk/include",
            '-O2','-Wall','-Wextra','-Werror','-c')
$lflags = @('-flavor','darwin','-arch','arm64','-platform_version','macos','11.0','11.0')
$dylib = "$Out/libScionPorts.dylib"
Invoke-PortsTool $cc ($cflags + @("$PSScriptRoot/ports.c",'-o',"$Out/ports.o"))
Invoke-PortsTool $ld ($lflags + @('-dylib','-install_name','/usr/lib/libScionPorts.dylib','-o',$dylib,"$Out/ports.o",
                                '-U','_scion_memory_deallocate','-U','_scion_memory_mod_refs',
                                '-U','_scion_kqueue_generation','-U','_scion_pipe_readable',$system))
if ($Test) {
    Invoke-PortsTool $cc ($cflags + @("$PSScriptRoot/test.c",'-o',"$Out/ports-test.o"))
    Invoke-PortsTool $ld ($lflags + @('-o',"$Out/ports-test","$Out/ports-test.o",$dylib,$system))
}
