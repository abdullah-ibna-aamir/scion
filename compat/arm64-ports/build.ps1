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
Invoke-PortsTool $cc ($cflags + @("$PSScriptRoot/dispatch.c",'-o',"$Out/dispatch.o"))
Invoke-PortsTool $ld ($lflags + @('-dylib','-install_name','/usr/lib/libScionPorts.dylib','-o',$dylib,"$Out/ports.o",
                                "$Out/dispatch.o",'-U','_scion_dispatch_original_create','-U','_scion_dispatch_original_cancel',
                                '-U','_scion_child_watch_open','-U','_scion_child_watch_check','-U','_scion_child_watch_close',
                                '-U','_scion_ipc_publish','-U','_scion_ipc_unpublish','-U','_scion_ipc_lookup',
                                '-U','_scion_ipc_send','-U','_scion_ipc_receive','-U','_scion_ipc_receive_from',
                                '-U','_scion_ipc_close','-U','_scion_ipc_live','-U','_scion_ipc_channel',
                                '-U','_scion_memory_deallocate','-U','_scion_memory_mod_refs','-U','_scion_memory_transfer','-U','_scion_fileport',
                                '-U','_scion_kqueue_generation','-U','_scion_pipe_readable',$system))
if ($Test) {
    Invoke-PortsTool $cc ($cflags + @("$PSScriptRoot/test.c",'-o',"$Out/ports-test.o"))
    Invoke-PortsTool $ld ($lflags + @('-o',"$Out/ports-test","$Out/ports-test.o",$dylib,$system))
    Invoke-PortsTool $cc ($cflags + @("$PSScriptRoot/parent-ipc-test.c",'-o',"$Out/parent-ipc-test.o"))
    Invoke-PortsTool $ld ($lflags + @('-o',"$Out/parent-ipc-test","$Out/parent-ipc-test.o",$dylib,$system))
    Invoke-PortsTool $cc ($cflags + @("$PSScriptRoot/trailer-test.c",'-o',"$Out/trailer-test.o"))
    Invoke-PortsTool $ld ($lflags + @('-o',"$Out/trailer-test","$Out/trailer-test.o",$dylib,$system,'-U','_getppid'))
    Invoke-PortsTool $cc ($cflags + @("$PSScriptRoot/parent-memory-test.c",'-o',"$Out/parent-memory-test.o"))
    Invoke-PortsTool $ld ($lflags + @('-o',"$Out/parent-memory-test","$Out/parent-memory-test.o",$dylib,$system,
                                     '-U','_getppid','-U','_mach_make_memory_entry_64','-U','_mach_vm_map'))
    if (Test-Path -LiteralPath "$PSScriptRoot/channel-test.c") {
        Invoke-PortsTool $cc ($cflags + @("$PSScriptRoot/channel-test.c",'-o',"$Out/channel-test.o"))
        Invoke-PortsTool $ld ($lflags + @('-o',"$Out/channel-test","$Out/channel-test.o",$dylib,$system,
                                         '-U','_getppid','-U','_mach_make_memory_entry_64','-U','_mach_vm_map'))
    }
    Invoke-PortsTool $cc ($cflags + @("$PSScriptRoot/relay-test.c",'-o',"$Out/relay-test.o"))
    Invoke-PortsTool $ld ($lflags + @('-o',"$Out/relay-test","$Out/relay-test.o",$dylib,$system,
                                     '-U','_getppid','-U','_mach_make_memory_entry_64','-U','_mach_vm_map'))
    if (Test-Path -LiteralPath "$PSScriptRoot/dispatch-test.c") {
        Invoke-PortsTool $cc ($cflags + @('-fblocks',"$PSScriptRoot/dispatch-test.c",'-o',"$Out/dispatch-test.o"))
        Invoke-PortsTool $ld ($lflags + @('-o',"$Out/dispatch-test","$Out/dispatch-test.o",$dylib,$system))
    }
}
