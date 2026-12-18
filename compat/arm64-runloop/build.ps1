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
$libs = @("$GuestLib/Foundation.dylib", "$GuestLib/libobjc.A.dylib", "$GuestLib/libSystem.B.dylib")
foreach ($lib in $libs) {
    if (!(Test-Path -LiteralPath $lib -PathType Leaf)) { throw "Missing $lib" }
}
New-Item -ItemType Directory -Path $Out -Force | Out-Null
function Invoke-RunLoopTool([string]$Path, [string[]]$Flags) {
    & $Path @Flags
    if ($LASTEXITCODE -ne 0) { throw "$Path returned $LASTEXITCODE" }
}
$cflags = @('--no-default-config','--target=arm64-apple-macos11','-isysroot',"$sdk/darwin",'-isystem',"$sdk/include",
            '-fblocks','-fobjc-runtime=macosx-11','-fobjc-exceptions','-fconstant-cfstrings','-fno-objc-constant-literals',
            '-O2','-Wall','-Wextra','-Werror','-c')
$lflags = @('-flavor','darwin','-arch','arm64','-platform_version','macos','11.0','11.0')
$dylib = "$Out/libScionRunLoop.dylib"
Invoke-RunLoopTool $cc ($cflags + @("$PSScriptRoot/runloop.m",'-o',"$Out/runloop.o"))
Invoke-RunLoopTool $cc ($cflags + @("$PSScriptRoot/power.m",'-o',"$Out/power.o"))
Invoke-RunLoopTool $cc ($cflags + @("$PSScriptRoot/reachability.m",'-o',"$Out/reachability.o"))
Invoke-RunLoopTool $ld ($lflags + @('-dylib','-install_name','/usr/lib/libScionRunLoop.dylib','-o',$dylib,"$Out/runloop.o","$Out/power.o",
    "$Out/reachability.o",'-U','_scion_route_reachable',
    '-U','_scion_power_open','-U','_scion_power_wait','-U','_scion_power_close',
    '-U','_scion_port_watch','-U','_mach_port_construct','-U','_mach_port_destruct','-U','_mach_port_peek') + $libs)
if ($Test) {
    Invoke-RunLoopTool $cc ($cflags + @("$PSScriptRoot/test.m",'-o',"$Out/runloop-test.o"))
    Invoke-RunLoopTool $ld ($lflags + @('-o',"$Out/runloop-test","$Out/runloop-test.o",$dylib) + $libs)
    Invoke-RunLoopTool $cc ($cflags + @("$PSScriptRoot/timer-race-test.m",'-o',"$Out/timer-race-test.o"))
    Invoke-RunLoopTool $ld ($lflags + @('-o',"$Out/timer-race-test","$Out/timer-race-test.o",$dylib) + $libs)
    Invoke-RunLoopTool $cc ($cflags + @("$PSScriptRoot/power-test.m",'-o',"$Out/power-test.o"))
    Invoke-RunLoopTool $ld ($lflags + @('-o',"$Out/power-test","$Out/power-test.o",$dylib) + $libs)
    Invoke-RunLoopTool $cc ($cflags + @('-DSCION_POWER_EVENTS',"$PSScriptRoot/power-test.m",'-o',"$Out/power-events-test.o"))
    Invoke-RunLoopTool $ld ($lflags + @('-export_dynamic','-o',"$Out/power-events-test","$Out/power-events-test.o",$dylib) + $libs)
    Invoke-RunLoopTool $cc ($cflags + @("$PSScriptRoot/reachability-test.m",'-o',"$Out/reachability-test.o"))
    Invoke-RunLoopTool $ld ($lflags + @('-o',"$Out/reachability-test","$Out/reachability-test.o",$dylib) + $libs)
    Invoke-RunLoopTool $cc ($cflags + @('-DSCION_ROUTE_EVENTS',"$PSScriptRoot/reachability-test.m",'-o',"$Out/reachability-events-test.o"))
    Invoke-RunLoopTool $ld ($lflags + @('-export_dynamic','-o',"$Out/reachability-events-test","$Out/reachability-events-test.o",$dylib) + $libs)
    $ports = "$GuestLib/libScionPorts.dylib"
    if (Test-Path -LiteralPath $ports -PathType Leaf) {
        Invoke-RunLoopTool $cc ($cflags + @("$PSScriptRoot/machport-test.m",'-o',"$Out/machport-test.o"))
        Invoke-RunLoopTool $ld ($lflags + @('-o',"$Out/machport-test","$Out/machport-test.o",$dylib,$ports) + $libs)
    }
}
