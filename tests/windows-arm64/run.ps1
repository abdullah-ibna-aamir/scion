#requires -Version 7.0
# Cross-compile Darwin ARM64 guests and exercise the native Windows ARM64 host.
# ZIP tests use the Python 3 standard library. Use -RequireZipVerifier in CI
# to fail when Python is unavailable, or -Python to supply an interpreter.
[CmdletBinding()]
param(
    [string]$Llvm = $env:LLVM_MINGW,
    [string]$Scion = "$PSScriptRoot\..\..\bin\win-arm64\scion.exe",
    [string]$OutDir = "$PSScriptRoot\..\..\out\tests-win-arm64",
    [string]$HexFiend,
    [switch]$NoGui,
    [switch]$OrdinaryGuiOnly,
    [switch]$LocalSocket,
    [switch]$Symlinks,
    [switch]$MachMemory,
    [switch]$Pages,
    [switch]$Supplements,
    [switch]$Isolation,
    [switch]$RequireZipVerifier,
    [string]$Python,
    [ValidateRange(5,600)][int]$TimeoutSec = 30
)
$ErrorActionPreference = 'Stop'
if (-not $IsWindows -or [Runtime.InteropServices.RuntimeInformation]::OSArchitecture -ne 'Arm64') {
    throw 'This test suite requires Windows ARM64.'
}
if (!$Llvm) { throw 'Set LLVM_MINGW or pass -Llvm pointing at your extracted LLVM-MinGW folder.' }
if ($NoGui -and $HexFiend) { throw 'Omit -NoGui when testing Hex Fiend.' }
if ($OrdinaryGuiOnly -and ($NoGui -or $HexFiend -or $LocalSocket -or $Symlinks -or
    $MachMemory -or $Pages -or $Supplements -or $Isolation -or $RequireZipVerifier)) {
    throw 'OrdinaryGuiOnly is a focused synthetic AppKit suite; omit unrelated test switches.'
}
if ($Python) {
    $Python = (Resolve-Path -LiteralPath $Python).Path
} else {
    # Avoid invoking an App Installer shortcut on machines without Python.
    $Python = Get-Command -CommandType Application -Name python.exe,python3.exe -All -ErrorAction SilentlyContinue |
        Where-Object Source -NotMatch '\\Microsoft\\WindowsApps\\' | Select-Object -First 1 -ExpandProperty Source
}
if (!$Python -and $RequireZipVerifier) { throw 'ZIP tests require Python 3. Pass -Python with the interpreter path.' }
$repo = (Resolve-Path -LiteralPath "$PSScriptRoot\..\..").Path
$cc = (Resolve-Path -LiteralPath "$Llvm\bin\clang.exe").Path
$ld = (Resolve-Path -LiteralPath "$Llvm\bin\ld.lld.exe").Path
$hostPath = (Resolve-Path -LiteralPath $Scion).Path
$lib = Join-Path (Split-Path -Parent $hostPath) 'lib'
if (!(Test-Path -LiteralPath "$lib\libSystem.B.dylib")) { throw 'Missing the guest lib folder next to scion.exe.' }
if ($HexFiend) {
    $HexFiend = (Resolve-Path -LiteralPath $HexFiend).Path
    if (!(Test-Path -LiteralPath "$HexFiend\Contents\MacOS\Hex Fiend" -PathType Leaf)) {
        throw 'Pass -HexFiend the path to the extracted Hex Fiend.app folder.'
    }
}
$pe = [IO.File]::ReadAllBytes($hostPath)
$nt = [BitConverter]::ToInt32($pe,60)
if ([BitConverter]::ToUInt32($pe,$nt) -ne 0x4550 -or [BitConverter]::ToUInt16($pe,$nt+4) -ne 0xaa64) {
    throw 'scion.exe must be a native ARM64 PE executable.'
}
$out = (New-Item -ItemType Directory -Force -Path $OutDir).FullName
$run = Join-Path $out ("run-" + [Guid]::NewGuid().ToString('N').Substring(0,10))
[void][IO.Directory]::CreateDirectory($run)
$cases = [Collections.Generic.List[object]]::new()
Write-Host "Native ARM64 host SHA-256 $((Get-FileHash -LiteralPath $hostPath).Hash)"
Write-Host "Test output in $run"

function New-Guest {
    param([string]$Name, [string]$Source, [string[]]$Extra = @(), [string]$Kind = '',
          [string]$Destination = $run, [switch]$ManualMemoryManagement)
    $flags = @('--no-default-config','-target','arm64-apple-macos11','-isystem',"$repo\sdk\include",'-O2','-fblocks')
    if ($Kind -eq 'Freestanding') {
        $flags += @('-ffreestanding','-fno-stack-protector','-fno-builtin')
    } else {
        $flags += @('-isysroot',"$repo\sdk\darwin")
    }
    # Keep Scion's tests/build.sh link order. libSystem also exports fallback
    # CFRunLoop symbols, which must not shadow Foundation's implementation.
    $libraries = @()
    if ($Source.EndsWith('.m') -or $Source.EndsWith('.mm')) {
        $flags += @('-fobjc-runtime=macosx-11','-fobjc-exceptions','-fconstant-cfstrings',
                    '-Wno-objc-property-no-attribute','-Wno-protocol')
        if ($Kind -eq 'ObjCXX') {
            $flags += @('-fno-objc-arc','-fno-exceptions','-fno-objc-exceptions')
        } elseif ($ManualMemoryManagement -or $Kind -in 'Freestanding','Supplement') {
            $flags += @('-fno-objc-arc','-funwind-tables','-fno-objc-constant-literals')
        } else {
            $flags += '-fobjc-arc'
        }
        # Older guest Foundation releases lack Clang 23's empty-dictionary object.
        if ($Name -eq 'foundation2') { $flags += '-fno-objc-constant-literals' }
        if ($Kind -eq 'AppKit') { $libraries += "$lib\AppKit.dylib" }
        if ($Kind -notin 'ObjC','ObjCXX') { $libraries += "$lib\Foundation.dylib" }
        $libraries += "$lib\libobjc.A.dylib"
    }
    $libraries += "$lib\libSystem.B.dylib"
    & $cc @flags -c $Source -o "$Destination\$Name.o"
    if ($LASTEXITCODE) { throw "Compilation failed for $Name" }
    & $ld -flavor darwin -arch arm64 -platform_version macos 11.0 11.0 -o "$Destination\$Name" "$Destination\$Name.o" @Extra @libraries
    if ($LASTEXITCODE) { throw "Link failed for $Name" }
    $header = [IO.File]::ReadAllBytes("$Destination\$Name")
    if ([BitConverter]::ToUInt32($header,0) -ne 0xfeedfacfu -or [BitConverter]::ToUInt32($header,4) -ne 0x0100000c) {
        throw "Expected an ARM64 Mach-O image for $Name"
    }
}

function Invoke-GuestTest {
    param([string]$Name, [string]$Expected, [int]$ExitCode = 0,
          [string]$TestDir = $run, [string]$Program = "$TestDir\$Name", [string[]]$Parameters = @(),
          [string]$Launcher = $hostPath, [string]$ExpectedTrace = '', [switch]$HostTool,
          [string]$WorkerSid)
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $Launcher
    $start.WorkingDirectory = $TestDir
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $start.RedirectStandardError = $true
    $start.StandardOutputEncoding = $start.StandardErrorEncoding = [Text.Encoding]::UTF8
    $start.ArgumentList.Add($Program)
    foreach ($arg in $Parameters) { $start.ArgumentList.Add($arg) }
    # The guest sees the host environment. Exclude caller secrets and inherited
    # SCION_* switches, including any previous GUI or timing overrides.
    $start.Environment.Clear()
    $start.Environment['SystemRoot'] = [Environment]::GetFolderPath('Windows')
    $start.Environment['windir'] = $start.Environment['SystemRoot']
    $start.Environment['PATH'] = [Environment]::SystemDirectory
    $start.Environment['PATHEXT'] = '.COM;.EXE'
    foreach ($key in 'HOME','LOCALAPPDATA','TEMP','TMP','USERPROFILE','APPDATA') {
        $start.Environment[$key] = $TestDir
    }
    $start.Environment['SCION_ARCH'] = 'arm64'
    $start.Environment['SCION_TRACE'] = if ($OrdinaryGuiOnly) { 'parent' } else { '1' }
    if ($WorkerSid) {
        $start.Environment['SCION_PROBE_CONTAINER_SID'] = $WorkerSid
        $start.Environment['SCION_TRACE'] = 'parent'
        $start.Environment['SCION_CHILD_DIAGNOSTICS'] = '1'
        $start.RedirectStandardInput = $true
    }
    if ($Name -eq 'hexfiend') {
        $start.Environment['SCION_TEST_GUI'] = '3'
        $start.Environment['SCION_TEST_FRAMES'] = '1'
    }
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $process = [Diagnostics.Process]::Start($start)
    try {
        if ($WorkerSid) { $process.StandardInput.Close() }
        $outTask = $process.StandardOutput.ReadToEndAsync()
        $errTask = $process.StandardError.ReadToEndAsync()
        $timeout = !$process.WaitForExit($TimeoutSec * 1000)
        if ($timeout) {
            if (!$process.HasExited) { $process.Kill($true) }
            if (!$process.WaitForExit(5000)) { throw "Could not stop timed-out test $Name" }
        }
        $rc = $process.ExitCode
        $stdout = if ($outTask.Wait(2000)) { $outTask.Result } else { '' }
        $stderr = if ($errTask.Wait(2000)) { $errTask.Result } else { '' }
    } finally {
        $process.Dispose()
        $timer.Stop()
    }
    [IO.File]::WriteAllText("$TestDir\$Name.stdout.txt",$stdout)
    [IO.File]::WriteAllText("$TestDir\$Name.stderr.txt",$stderr)
    $native = if (!$HostTool) { $stderr -match 'native ARM64 direct execution' }
    $matchesOutput = $stdout -cmatch $Expected
    $matchesTrace = !$ExpectedTrace -or $stderr -cmatch $ExpectedTrace
    $passed = !$timeout -and ($HostTool -or $native) -and ($rc -eq $ExitCode) -and $matchesOutput -and $matchesTrace
    $status = if ($passed) { 'PASS' } elseif ($timeout) { 'TIMEOUT' } else { 'FAIL' }
    $cases.Add([pscustomobject]@{
        test=$Name; status=$status; milliseconds=$timer.ElapsedMilliseconds; native=$native
        actualExit=$rc; expectedExit=$ExitCode; outputMatched=$matchesOutput; outputPattern=$Expected
        traceMatched=$matchesTrace
    })
    Write-Host ("{0,-7} {1,-17} exit {2,4}  {3,6} ms" -f $status,$Name,$rc,$timer.ElapsedMilliseconds)
    if (!$passed) {
        Write-Host "  Expected exit $ExitCode and output /$Expected/."
        if (!$HostTool -and !$native) { Write-Host '  Missing direct ARM64 execution marker.' }
        if (!$matchesTrace) { Write-Host "  Missing trace /$ExpectedTrace/." }
        ($stdout + $stderr).TrimEnd() -split '\r?\n' | Select-Object -Last 4 | ForEach-Object { Write-Host "  $_" }
    }
}

function New-OrdinaryGuiFixtures {
    New-Guest font_character_planes "$PSScriptRoot\font-character-planes.m" -Kind AppKit -ManualMemoryManagement
    New-Guest coretext_scalar_boundaries "$PSScriptRoot\coretext-scalar-boundaries.m" -Kind AppKit -ManualMemoryManagement
    New-Guest coretext_unicode_scale "$PSScriptRoot\coretext-unicode-scale.m" -Kind AppKit -ManualMemoryManagement
    New-Guest local_accessibility "$PSScriptRoot\local-accessibility.m" -Kind AppKit
    New-Guest workspace_cwd "$repo\tests\workspace\cwd_paths.c"
    New-Guest terminal_streams "$repo\tests\terminal\streams.c"
    New-Guest autolayout "$repo\tests\appkit\autolayout.m" -Kind AppKit
    New-Guest view_bounds_geometry "$PSScriptRoot\view-bounds-geometry.m" -Kind AppKit -ManualMemoryManagement
    New-Guest window_layout "$PSScriptRoot\window-layout\window_layout.m" -Kind AppKit
    New-Guest menu_hierarchy "$PSScriptRoot\menu-hierarchy.m" -Kind AppKit
    New-Guest named_pasteboard "$PSScriptRoot\named-pasteboard.m" -Kind AppKit
    New-Guest dialog_filter_mapping "$PSScriptRoot\dialog-filter-mapping.m" -Kind AppKit
    New-Guest appkit_editor "$PSScriptRoot\appkit-editor-smoke.m" -Kind AppKit
    New-Guest appkit_icon "$PSScriptRoot\appkit-icon-smoke.m" -Kind AppKit
    New-Guest keyboard "$PSScriptRoot\keyboard.m" -Kind AppKit -Extra @("$lib\libScionCF.dylib")
    New-Guest coretext "$PSScriptRoot\coretext.m" -Kind AppKit
    New-Guest bundled_fonts "$PSScriptRoot\bundled-fonts.m" -Kind AppKit -ManualMemoryManagement
    New-Guest cg_font_state "$PSScriptRoot\cg-font-state.m" -Kind AppKit -ManualMemoryManagement
    New-Guest eventpump "$PSScriptRoot\eventpump.m" -Kind AppKit
}

function Invoke-OrdinaryGuiFixtures {
    Invoke-GuestTest font_character_planes 'PASS font-character-planes: cmap, drawn glyphs, sparse Unicode sets and bitmap round trip' 37
    Invoke-GuestTest coretext_scalar_boundaries 'PASS coretext-scalar-boundaries: attributed pairs, kerned bitmap, start/middle/end clipping' 37
    Invoke-GuestTest coretext_unicode_scale 'PASS coretext-unicode-scale:.*2x bitmap ink=[1-9][0-9]*/[1-9][0-9]*' 37
    Invoke-GuestTest local_accessibility 'LOCAL ACCESSIBILITY OK'
    $workspace = [IO.Directory]::CreateDirectory((Join-Path $run 'workspace')).FullName
    Invoke-GuestTest workspace_cwd 'WORKSPACE: 34/34 passed' -Parameters @($workspace)
    Invoke-GuestTest terminal_streams 'STREAMS: 23/23 passed; interactive PTY not tested'
    Invoke-GuestTest autolayout 'AUTOLAYOUT OK'
    Invoke-GuestTest view_bounds_geometry 'VIEW BOUNDS GEOMETRY OK'
    Invoke-GuestTest window_layout 'WINDOW_LAYOUT_RESULT checks=25 failures=0'
    Invoke-GuestTest menu_hierarchy 'MENU HIERARCHY OK'
    Invoke-GuestTest named_pasteboard 'NAMED PASTEBOARD OK'
    Invoke-GuestTest dialog_filter_mapping 'DIALOG FILTER RESULT checks=20 failures=0'
    $editorInput = Join-Path $run 'editor-fixture-input.txt'
    $editorOutput = Join-Path $run 'editor-fixture-output.txt'
    $editorOriginal = "Scion fixture`n" + ((1..80 | ForEach-Object {"Synthetic editor line $_ with café and text"}) -join "`n") + "`n"
    [IO.File]::WriteAllText($editorInput,$editorOriginal,[Text.UTF8Encoding]::new($false))
    Invoke-GuestTest appkit_editor 'APPKIT EDITOR OK:.*paints=[1-9][0-9]*' 37 -Parameters @($editorInput,$editorOutput)
    if ($cases[$cases.Count-1].status -eq 'PASS') {
        $editorExpected = $editorOriginal.Replace('Scion fixture','Scion edited fixture')
        if (!(Test-Path -LiteralPath $editorOutput -PathType Leaf) -or
            [IO.File]::ReadAllText($editorOutput) -cne $editorExpected -or
            [IO.File]::ReadAllText($editorInput) -cne $editorOriginal) {
            $cases[$cases.Count-1].status='FAIL'
            Write-Host '  Independent host check: editor fixture output mismatch or original modified.'
        }
    }
    Invoke-GuestTest appkit_icon 'APPKIT ICON OK:' 37
    Invoke-GuestTest keyboard 'KEYBOARD OK:'
    Invoke-GuestTest coretext 'CORETEXT BRIDGE OK'
    Invoke-GuestTest bundled_fonts 'PASS bundled-fonts:.*raster ink=[1-9][0-9]*' 37
    Invoke-GuestTest cg_font_state 'PASS CGContext fonts:.*size ink=[1-9][0-9]*/[1-9][0-9]*' 37
    Invoke-GuestTest eventpump 'EVENT PUMP OK'
}

if ($OrdinaryGuiOnly) {
    New-Guest foundation_workspace "$PSScriptRoot\foundation-workspace.m"
    New-Guest framework_watch_lookup "$PSScriptRoot\framework-watch-lookup.c" -Extra @('-needed_library', "$lib\Foundation.dylib")
    New-Guest editor_file_watch "$PSScriptRoot\editor-file-watch.c"
    New-OrdinaryGuiFixtures
    Invoke-GuestTest foundation_workspace 'FOUNDATION WORKSPACE OK:'
    Invoke-GuestTest framework_watch_lookup '(?s)PUBLIC FRAMEWORK LOOKUPS: 18/18.*FRAMEWORK SCOPE: 4/4'
    Invoke-GuestTest editor_file_watch 'EDITOR FILE WATCH OK:'
    Invoke-OrdinaryGuiFixtures
    $cases | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath (Join-Path $run 'results.json') -Encoding utf8
    $failures = @($cases | Where-Object status -ne 'PASS')
    Write-Host "$($cases.Count - $failures.Count) of $($cases.Count) ordinary GUI fixtures passed"
    if ($failures.Count) { exit 1 }
    exit 0
}
New-Guest hello "$PSScriptRoot\hello.c" -Extra '-no_fixup_chains'
New-Guest hello_chained "$PSScriptRoot\hello.c" -Extra '-fixup_chains'
New-Guest threadio "$PSScriptRoot\threadio.c"
New-Guest signal_self "$PSScriptRoot\signal_self.c"
$nested = & "$PSScriptRoot\test-nested-framework.ps1" -Llvm $Llvm -Scion $hostPath -OutDir $run -BuildOnly
if ($Pages) {
    New-Guest pages "$PSScriptRoot\pages.c" -Extra @('-U','_mach_make_memory_entry_64','-U','_mach_vm_map')
}
if ($LocalSocket -or $Symlinks) { New-Guest local_socket "$PSScriptRoot\local_socket.c" }
if ($MachMemory) {
    $ports = (Resolve-Path -LiteralPath "$lib\libScionPorts.dylib").Path
    New-Guest memory "$PSScriptRoot\memory.c" -Extra @($ports,'-U','_mach_make_memory_entry_64','-U','_mach_vm_map','-U','_vm_map')
}
if ($Supplements) {
    # Link only against the libraries shipped next to the host being tested.
    # The compat build scripts would otherwise rebuild the libraries as well.
    $suppDir = [IO.Directory]::CreateDirectory("$run\supplements").FullName
    & "$repo\compat\arm64-spawn\build.ps1" -LlvmBin (Split-Path -Parent $cc) -GuestLib $lib -Out $run
    $fixtures = @(
        @{ Name='ports';    Source='ports\test.c';           Libs=@('Ports');           Expected='PORTS OK: 8192 lifetimes on 8 threads' }
        @{ Name='dispatch'; Source='ports\dispatch-test.c'; Libs=@('Ports');           Expected='DISPATCH OK:' }
        @{ Name='parent_ipc'; Source='ports\parent-ipc-test.c'; Libs=@('Ports');       Expected='PARENT IPC OK:' }
        @{ Name='trailer'; Source='ports\trailer-test.c'; Libs=@('Ports'); Expected='TRAILER OK: verified'; Link=@('-U','_getppid') }
        @{ Name='fsevents'; Source='fsevents\test.m'; Libs=@('FSEvents'); Expected='FSEVENTS OK:' }
        @{ Name='timer_race'; Source='runloop\timer-race-test.m'; Libs=@('RunLoop'); Expected='TIMER RACE OK:' }
        @{ Name='policy'; Source='zones\policy-test.c'; Libs=@(); Freestanding=$true; Expected='POLICY OK:'; Link=@('-U','_scion_policy_prepare','-U','_scion_policy_enforce') }
        @{ Name='parent_memory'; Source='ports\parent-memory-test.c'; Libs=@('Ports'); Expected='CHILD MEMORY OK:'; Link=@('-U','_getppid','-U','_mach_make_memory_entry_64','-U','_mach_vm_map') }
        @{ Name='channel'; Source='ports\channel-test.c'; Libs=@('Ports'); Expected='CHANNEL OK:'; Link=@('-U','_getppid','-U','_mach_make_memory_entry_64','-U','_mach_vm_map') }
        @{ Name='runloop';  Source='runloop\test.m';         Libs=@('RunLoop');         Expected='(?s)SOURCE OK:.*OBSERVER OK:.*RUNLOOP OK:' }
        @{ Name='reachability'; Source='runloop\reachability-test.m'; Libs=@('RunLoop'); Expected='REACHABILITY OK:' }
        @{ Name='power';    Source='runloop\power-test.m';   Libs=@('RunLoop');         Expected='POWER REGISTER OK:' }
        @{ Name='machport'; Source='runloop\machport-test.m';Libs=@('RunLoop','Ports'); Expected='(?s)CFMACHPORT OK:.*CFMACHPORT LIFETIME OK:' }
        @{ Name='cf';       Source='cf\test.m';              Libs=@('CF');              Expected='PASS ARM64 CF:'; Freestanding=$true }
        @{ Name='zones';    Source='zones\test.c';           Libs=@('Zones');           Expected='PASS ARM64 malloc zones:'; Freestanding=$true }
        @{ Name='darwin';   Source='zones\darwin-test.c';    Libs=@('Zones');           Expected='DARWIN OK:'; Freestanding=$true }
        @{ Name='locks';    Source='zones\locks-test.c';     Libs=@('Zones');           Expected='LOCKS OK:' }
        @{ Name='tls';      Source='tls\test.m';             Libs=@('TLS');             Expected='TLS OK:' }
        @{ Name='bundle';   Source='bundle\test.m';          Libs=@('Bundle');          Expected='PASS bundle'; Freestanding=$true }
        @{ Name='system_config'; Source='bundle\system-configuration-test.m'; Libs=@('Bundle','RunLoop'); Expected='(?s)PASS SystemConfiguration interface.*PASS SystemConfiguration local'; Freestanding=$true; Link=@('-U','_if_nametoindex') }
    )
    foreach ($f in $fixtures) {
        $kind = if ($f.Freestanding) { 'Freestanding' } else { 'Supplement' }
        $extra = @(foreach ($library in $f.Libs) {
            (Resolve-Path -LiteralPath "$lib\libScion$library.dylib").Path
        })
        if ($f.Link) { $extra += $f.Link }
        New-Guest $f.Name "$repo\compat\arm64-$($f.Source)" -Extra $extra -Kind $kind -Destination $suppDir
    }
}
New-Guest stress "$PSScriptRoot\arm64_stress.c" -Extra '-no_fixup_chains'
New-Guest stress_chained "$PSScriptRoot\arm64_stress.c" -Extra '-fixup_chains'
New-Guest fibonacci "$repo\tests\c\hello.c"
New-Guest atomics "$repo\tests\c\atomics.c"
New-Guest gcd "$repo\tests\c\gcd.c"
New-Guest mylib.dylib "$repo\tests\c\dylib\mylib.c" -Extra '-dylib','-install_name','@rpath/mylib.dylib'
New-Guest tlv "$repo\tests\c\dylib\main.c" -Extra '-rpath','@executable_path',"$run\mylib.dylib"
New-Guest runtime "$repo\tests\objc\runtime.m" -Kind ObjC
New-Guest construct "$PSScriptRoot\construct.mm" -Kind ObjCXX
New-Guest appleevents "$PSScriptRoot\appleevents.m"
New-Guest foundation_workspace "$PSScriptRoot\foundation-workspace.m"
New-Guest proc_exit "$PSScriptRoot\proc_exit.c"
New-Guest pipes "$PSScriptRoot\pipes.c"
New-Guest process_limits "$PSScriptRoot\process-limits.c" -Extra @('-U','_task_name_for_pid','-U','_posix_spawnattr_set_csm_np','-U','_task_policy_get','-U','_task_policy_set')
New-Guest kqueue "$PSScriptRoot\kqueue.c"
New-Guest kqueue_vnode "$PSScriptRoot\kqueue-vnode.c"
New-Guest editor_file_watch "$PSScriptRoot\editor-file-watch.c"
if ($Pages) { New-Guest shared "$PSScriptRoot\shared.c" -Extra @('-U','_msync','-U','_msync$NOCANCEL') }
foreach ($name in 'foundation','foundation2','regex','invocations') {
    New-Guest $name "$repo\tests\objc\$name.m"
}
if (!$NoGui) {
    New-OrdinaryGuiFixtures
    New-Guest window "$PSScriptRoot\window.m" -Kind AppKit
    New-Guest legacy_notify "$PSScriptRoot\legacy_notify.m" -Kind AppKit
    New-Guest workspace "$PSScriptRoot\workspace.m" -Kind AppKit -Extra @('-U','_LSSetDefaultHandlerForURLScheme','-U','_LSRegisterURL')
    New-Guest images "$PSScriptRoot\images.m" -Kind AppKit -Extra @("$lib\Metal.dylib")
    New-Guest surface "$PSScriptRoot\surface.m" -Kind AppKit
    New-Guest spelling "$PSScriptRoot\spelling.m" -Kind AppKit
}

Invoke-GuestTest hello 'HELLO ARM64 argc=1 result=12 fraction=1\.25' 37
Invoke-GuestTest hello_chained 'HELLO ARM64 argc=2 result=42 fraction=1\.25' 37 -Parameters 'extra'
Invoke-GuestTest threadio 'PTHREAD TLS OK\r?\nFILE IO OK'
Invoke-GuestTest signal_self '(?s)SELF SIGNAL OK:.*CROSS THREAD SIGNAL LIMIT: ENOTSUP'
foreach ($check in $nested) { Invoke-GuestTest @check }
if ($Isolation) {
    Invoke-GuestTest lpac 'LPAC OK: ARM64' -HostTool -Launcher "$PSHOME\pwsh.exe" -Program '-NoProfile' -Parameters @(
        '-File',"$PSScriptRoot\test-lpac.ps1",'-Llvm',(Resolve-Path -LiteralPath $Llvm).Path,'-Out',"$run\lpac")
    if ($Supplements) {
        # The guest is a single headless Mach-O. Only the private executable
        # and libraries are readable by the fresh capability-free worker.
        New-Guest surface_channel "$PSScriptRoot\surface-channel.m" -Kind AppKit -Extra @(
            "$lib\libScionPorts.dylib",'-U','_getppid','-U','_mach_vm_map',
            '-U','_CGSSetDenyWindowServerConnections','-U','_SetApplicationIsDaemon')
        $stage = & "$repo\scripts\stage-probe-container.ps1" -Run $run -HostPath $hostPath -App "$run\surface_channel"
        $trace = '(?s)\[scion\] verified LPAC child pid=(\d+)\b.*\[scion:worker\] pid=\1 parent=\d+ role=0 lpac=1 job=1'
        Invoke-GuestTest surface_channel 'SURFACE CHANNEL OK:' -Launcher $stage.HostPath -Program $stage.App -WorkerSid $stage.Sid -ExpectedTrace $trace
    }
}
if ($Python) {
    Invoke-GuestTest zip_bundle '^ZIP BUNDLE OK:' -HostTool -Launcher $Python -Program '-I' -Parameters @('-B',"$PSScriptRoot\test-zip-bundle.py")
} else {
    Write-Warning 'SKIP zip_bundle (no Python 3 found). Pass -Python with the interpreter path.'
}
if ($Symlinks) {
    Invoke-GuestTest local_socket 'PRIVATE DIRECTORY OK\r?\nLOCAL SOCKET OK\r?\nSYMLINK OK' -Parameters 'links'
} elseif ($LocalSocket) {
    Invoke-GuestTest local_socket 'PRIVATE DIRECTORY OK\r?\nLOCAL SOCKET OK'
}
if ($MachMemory) { Invoke-GuestTest memory 'MEMORY OK: 64 live alias cycles' }
if ($Pages) { Invoke-GuestTest pages 'PAGES OK: 16 KiB rounding, protection, partial release, fixed mappings, hints' }
if ($Supplements) {
    foreach ($f in $fixtures) { Invoke-GuestTest $f.Name $f.Expected -TestDir $suppDir }
    Invoke-GuestTest spawn '(?s)HANDLE FILTER OK:.*SPAWN OK:.*INHERITANCE OK:' -Launcher "$run\handle-test.exe" -Program $hostPath -Parameters "$run\spawn-test"
}
foreach ($name in 'stress','stress_chained') {
    Invoke-GuestTest $name 'TLS OK 64 threads,.*\r?\nABI OK unsigned 128-bit input and double return'
}
Invoke-GuestTest fibonacci 'fib\(49\) = 7778742049' 42
Invoke-GuestTest atomics 'ATOMICS OK'
Invoke-GuestTest gcd 'failures=0'
Invoke-GuestTest tlv 'dylib @rpath OK' 42
Invoke-GuestTest runtime 'all OK'
Invoke-GuestTest construct 'CONSTRUCT OK:'
Invoke-GuestTest appleevents 'APPLE EVENTS OK'
Invoke-GuestTest foundation_workspace 'FOUNDATION WORKSPACE OK:'
Invoke-GuestTest proc_exit 'PROC EXIT OK:'
Invoke-GuestTest pipes 'PIPES OK:'
Invoke-GuestTest process_limits 'LIMITS OK:'
Invoke-GuestTest kqueue 'KQUEUE OK:'
Invoke-GuestTest kqueue_vnode 'KQUEUE VNODE OK:'
Invoke-GuestTest editor_file_watch 'EDITOR FILE WATCH OK:'
if ($Pages) { Invoke-GuestTest shared '(?s)SHARED FILE OK:.*SHARED CLEANUP OK:' }
foreach ($name in 'foundation','foundation2','regex','invocations') {
    Invoke-GuestTest $name ($name.ToUpperInvariant() + ' OK')
}
if (!$NoGui) {
    Invoke-OrdinaryGuiFixtures
    Invoke-GuestTest window 'APPKIT OK paints=[1-9][0-9]*'
    Invoke-GuestTest legacy_notify 'LEGACY NOTIFY OK'
    Invoke-GuestTest workspace 'WORKSPACE OK'
    Invoke-GuestTest images 'IMAGES OK'
    Invoke-GuestTest surface 'SURFACE OK:'
    if ($Supplements) {
        Invoke-GuestTest surface_window 'SURFACE HWND OK:' -Program "$run\surface" -Parameters @('--window') -ExpectedTrace 'window painted'
    }
    Invoke-GuestTest spelling 'SPELLING OK'
}
if ($HexFiend) {
    [IO.File]::WriteAllBytes("$run\sample.bin",[byte[]](0..255))
    Invoke-GuestTest hexfiend 'APP OK: [1-9][0-9]* visible windows.*documents: 1, sample\.bin(?:;|\s|$)' -Program $HexFiend -Parameters "$run\sample.bin"
}
$cases | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath "$run\results.json" -Encoding utf8
$failures = @($cases | Where-Object status -ne 'PASS')
Write-Host "$($cases.Count - $failures.Count) of $($cases.Count) tests passed"
if ($failures.Count) { exit 1 }
exit 0
