#requires -Version 7.0
<#
.SYNOPSIS
Run one trusted extracted Mac app with Scion's ARM64 diagnostics.
.DESCRIPTION
Creates a separate test profile and logs. This is not a sandbox. Scion has
the caller's Windows permissions. Do not use untrusted programs. Guest
AppKit reports its window count and exits after a few seconds. A timeout or
a clean exit alone does not count as a visible application.
.PARAMETER ShortProfile
Use a short temporary home for apps with Darwin local sockets in Library.
Discard this temporary home at exit. Logs stay in OutDir.
.PARAMETER SoftwareRendering
Ask a trusted Electron application to use its own software rendering
mode for this launch only. This does not change sandbox settings.
.PARAMETER IsolateChildren
Use a fresh copy with read/execute rights for a Windows low-privilege
AppContainer. This covers Mach-O children only. The parent retains user
permissions. Use only trusted offline inputs. Unrecognized policies fail.
.PARAMETER ReuseBundle
Use a dedicated, trusted OutDir for repeated tests of the same extracted app.
Share only a byte-verified copy of that bundle and the corresponding read-only
worker identity across runs. Each host, library set, profile and log is fresh.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $App,
    [string] $Scion = "$PSScriptRoot\..\bin\win-arm64\scion.exe",
    [string[]] $File = @(),
    [string] $OutDir = "$PSScriptRoot\..\out\probes",
    [ValidateRange(5,300)][int] $TimeoutSeconds = 25,
    [ValidateRange(0,299)][int] $WindowReportSeconds = 3,
    [switch] $IsolateChildren,
    [switch] $ReuseBundle,
    [switch] $ShortProfile,
    [switch] $SoftwareRendering,
    [ValidatePattern('^[a-f0-9]{12}$')][string]$AcceptanceNonce
)
$ErrorActionPreference = 'Stop'
if ($ReuseBundle -and !$IsolateChildren) { throw 'ReuseBundle requires IsolateChildren' }
$hostPath = (Resolve-Path -LiteralPath $Scion).Path
$bundle = Get-Item -LiteralPath $App
if (!$bundle.PSIsContainer -or $bundle.Extension -ne '.app') { throw "Expected an extracted .app folder" }
$run = [IO.Directory]::CreateDirectory((Join-Path $OutDir ([guid]::NewGuid().ToString('N')))).FullName
if ($IsolateChildren) {
    $version = & $hostPath --version
    if ($LASTEXITCODE -or $version -notmatch 'LPAC probe v1') {
        throw 'This Scion host does not support isolated child probes'
    }
    $stage = & "$PSScriptRoot\stage-probe-container.ps1" -Run $run -HostPath $hostPath -App $bundle.FullName -ReuseBundle:$ReuseBundle
    $hostPath = $stage.HostPath
    $bundle = Get-Item -LiteralPath $stage.App
}
# Windows AF_UNIX has a 108-byte pathname limit. Keep the temporary
# pathname short even when the checkout is several directories deep.
$tmp = (New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) ('scion-' + [IO.Path]::GetFileName($run).Substring(0,12)))).FullName
$profileRoot = if ($ShortProfile) { [IO.Directory]::CreateDirectory("$tmp\p").FullName }
               else { [IO.Directory]::CreateDirectory("$run\profile").FullName }
$start = [Diagnostics.ProcessStartInfo]::new($hostPath)
$start.ArgumentList.Add($bundle.FullName)
if ($SoftwareRendering) { $start.ArgumentList.Add('--disable-gpu') }
foreach ($f in $File) { $start.ArgumentList.Add((Resolve-Path -LiteralPath $f).Path) }
$start.WorkingDirectory = $run
$start.UseShellExecute = $false
$start.CreateNoWindow = $true
$start.Environment.Clear()
foreach ($key in 'SystemRoot','windir','SystemDrive','NUMBER_OF_PROCESSORS','PROCESSOR_ARCHITECTURE') {
    $start.Environment[$key] = [Environment]::GetEnvironmentVariable($key)
}
$start.Environment['PATH'] = "$env:windir\System32"
foreach ($key in 'HOME','USERPROFILE','LOCALAPPDATA','APPDATA') { $start.Environment[$key] = $profileRoot }
foreach ($key in 'TMP','TEMP') { $start.Environment[$key] = $tmp }
$start.Environment['SCION_TRACE'] = 'parent'
$start.Environment['SCION_CHILD_DIAGNOSTICS'] = '1'
if ($IsolateChildren) { $start.Environment['SCION_PROBE_CONTAINER_SID'] = $stage.Sid }
if ($WindowReportSeconds -gt 0) {
    $start.Environment['SCION_TEST_GUI'] = $WindowReportSeconds.ToString()
}
$start.Environment['SCION_ARCH'] = 'arm64'
$start.RedirectStandardOutput = $true
$start.RedirectStandardError = $true
$start.RedirectStandardInput = $true
$watch = [Diagnostics.Stopwatch]::StartNew()
$p = [Diagnostics.Process]::Start($start)
# Capture the actual ordinary launcher arguments and process identity.
# This launcher takes an extracted .app, never an original DMG.
$created=$null
try { $created=([DateTimeOffset]$p.StartTime).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.ffffffzzz') } catch {}
# Record exact arguments only for an explicit synthetic acceptance run.
$initialArg=$null;$launchArgs=@()
if ($AcceptanceNonce) {
    $initialArg=$start.ArgumentList[0]
    $launchArgs=@($start.ArgumentList | ForEach-Object { [string]$_ })
}
$launchProvenance=[ordered]@{
    schema=1; run_nonce=$AcceptanceNonce; launch_kind='staged-official-app'; mode='desktop'
    node_mode=($start.Environment.ContainsKey('ELECTRON_RUN_AS_NODE') -and $start.Environment['ELECTRON_RUN_AS_NODE'] -eq '1')
    initial_input_argument=$initialArg; arguments=$launchArgs
    pid=$p.Id; process_created_utc=$created
    automatic_window_report_seconds=$WindowReportSeconds
}
$stdout = [IO.File]::Create("$run\stdout.txt")
$stderr = [IO.File]::Create("$run\stderr.txt")
try {
    $p.StandardInput.Close()
    $o = $p.StandardOutput.BaseStream.CopyToAsync($stdout)
    $e = $p.StandardError.BaseStream.CopyToAsync($stderr)
    $timedOut = !$p.WaitForExit(1000 * $TimeoutSeconds)
    if ($timedOut) { $p.Kill($true); $p.WaitForExit() }
    $rc = $p.ExitCode
    if (![Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($o,$e),5000)) {
        throw 'A process still holds the diagnostic pipe. Check logs before interpreting results.'
    }
} finally {
    $watch.Stop()
    $p.Dispose()
    $stdout.Dispose()
    $stderr.Dispose()
    if ([IO.Path]::GetDirectoryName($tmp) -eq [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetTempPath()) -and
        [IO.Path]::GetFileName($tmp) -match '^scion-[a-f0-9]{12}$' -and
        (Test-Path -LiteralPath $tmp -PathType Container) -and
        !((Get-Item -LiteralPath $tmp).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction Continue
    }
}
$err = [IO.File]::ReadAllText("$run\stderr.txt")
$out = [IO.File]::ReadAllText("$run\stdout.txt")
$missing = @([regex]::Matches($err,'unimplemented import: ([^\r\n]+)') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
$encountered = @([regex]::Matches($err,'unsupported ARM64 import ([^ \r\n]+)') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
$windows = [regex]::Match($out,'APP OK: (\d+) visible windows')
$visible = if ($windows.Success) { [int]$windows.Groups[1].Value } else { $null }
$report = [ordered]@{
    app = $bundle.Name
    launch_provenance = $launchProvenance
    host_sha256 = (Get-FileHash -LiteralPath $hostPath).Hash
    elapsed_ms = $watch.ElapsedMilliseconds
    window_report_seconds = $WindowReportSeconds
    direct_arm64 = $err.Contains('native ARM64 direct execution:')
    timed_out = $timedOut
    exit_code = $rc
    reported_visible_windows = $visible
    modal_alerts = ([regex]::Matches($err,'\[scion\] modal alert style=')).Count
    renderer_losses = ([regex]::Matches($err,'renderer process gone')).Count
    rendezvous_failures = ([regex]::Matches($err,'No rendezvous client|Mach rendezvous failed')).Count
    worker_policies = @([regex]::Matches($err,'\[scion:worker\] pid=(\d+) role=(\d+) Windows lockdown active job_ui=all') |
        ForEach-Object { [ordered]@{ pid=[int]$_.Groups[1].Value; role=@('unknown','renderer','gpu','network')[[int]$_.Groups[2].Value] } })
    require_isolated_children = [bool]$IsolateChildren
    short_profile = [bool]$ShortProfile
    software_rendering_requested = [bool]$SoftwareRendering
    isolated_children = @([regex]::Matches($err,'\[scion\] verified LPAC child pid=(\d+)') |
        ForEach-Object { [int]$_.Groups[1].Value } | Sort-Object -Unique)
    container_launch_errors = @([regex]::Matches($err,'\[scion\] LPAC launch failed error=(\d+)') |
        ForEach-Object { [int]$_.Groups[1].Value } | Sort-Object -Unique)
    created_window_ids = @([regex]::Matches($err,'\[scion\] window created id=(\d+)') |
        ForEach-Object { [int]$_.Groups[1].Value } | Sort-Object -Unique)
    shown_window_ids = @([regex]::Matches($err,'\[scion\] window visibility id=(\d+) shown=1') |
        ForEach-Object { [int]$_.Groups[1].Value } | Sort-Object -Unique)
    first_visible_paints = @([regex]::Matches($err,'\[scion\] window painted id=(\d+) size=(\d+)x(\d+)') |
        ForEach-Object { [ordered]@{ id=[int]$_.Groups[1].Value; width=[int]$_.Groups[2].Value; height=[int]$_.Groups[3].Value } })
    child_roles = @([regex]::Matches($err,'\[scion\] child role pid=(\d+) type=([a-z-]+)') |
        ForEach-Object { [ordered]@{ pid=[int]$_.Groups[1].Value; role=$_.Groups[2].Value } })
    gpu_exit_reports = ([regex]::Matches($err,'GPU process exited unexpectedly')).Count
    gpu_unusable = $err.Contains("GPU process isn't usable")
    network_exit_reports = ([regex]::Matches($err,'Network service crashed')).Count
    sandbox_init_failures = ([regex]::Matches($err,'(?:Failed to initialize sandbox\.)+')).Count
    sandbox_policies = @([regex]::Matches($err,'\[scion:sandbox\] pid=(\d+) api=(\w+) type=(\w+) params=(-?\d+) bytes=(-?\d+) sha256=([a-f0-9]{64}|unavailable) errno=(\d+)') |
        ForEach-Object { [ordered]@{
            pid=[int]$_.Groups[1].Value; api=$_.Groups[2].Value; type=$_.Groups[3].Value
            parameters=[int]$_.Groups[4].Value; bytes=[int]$_.Groups[5].Value
            sha256=$_.Groups[6].Value; errno=[int]$_.Groups[7].Value
        } })
    window_test_passed = ($rc -eq 0 -and $visible -gt 0 -and !$timedOut -and
        $err -notmatch 'renderer process gone|No rendezvous client|Mach rendezvous failed|modal alert style=|FATAL:|Failed to initialize sandbox|scion: guest exception')
    unresolved_import_count = $missing.Count
    import_scope = 'main process'
    spawned_children = @([regex]::Matches($err,'(?m)^\[scion\] posix_spawn (.+) -> ([1-9][0-9]*)\s*$') | ForEach-Object {
        [ordered]@{ name = [IO.Path]::GetFileName($_.Groups[1].Value); pid = [int]$_.Groups[2].Value }
    })
    sandbox_diagnostics = @([regex]::Matches($err,'(?im)^.*(?:failed to initialize sandbox|sandbox policy unavailable|sandbox compilation failed).*$') | ForEach-Object { $_.Value.Trim() } | Select-Object -Unique -First 4)
    reached_missing_imports = $encountered
    reached_missing_selectors = @([regex]::Matches($err,'[-+]\[[^\]\r\n]{1,256}\](?=: unrecognized selector)') |
        ForEach-Object { $_.Value } | Sort-Object -Unique)
    mach_send_errors = @([regex]::Matches($err,'mach_msg send[^()\r\n]*\(os/kern\) failure \((0x[0-9a-f]+)\)') |
        ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
    mach_errors = @([regex]::Matches($err,'mach_msg[^()\r\n]*\(os/kern\) failure \((0x[0-9a-f]+)\)') |
        ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
    mach_receive_errors = @([regex]::Matches($err,'mach_msg receive[^()\r\n]*\(os/kern\) failure \((0x[0-9a-f]+)\)') |
        ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
    child_exits = @([regex]::Matches($err,'\[scion\] guest child pid=(\d+) exit=(-?\d+)') |
        ForEach-Object { [ordered]@{ pid=[int]$_.Groups[1].Value; exit_code=[long]$_.Groups[2].Value } })
    fatal = @([regex]::Matches($err,'(?m)^.*(?:FATAL:|Terminating app due to uncaught exception|scion: guest exception|scion: unsupported ARM64|\[scion\] abort\(\)).*$') | ForEach-Object { $_.Value.Trim() } | Select-Object -Last 8)
}
[IO.File]::WriteAllLines("$run\unresolved.txt",[string[]]$missing)
$report | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath "$run\result.json" -Encoding utf8
Write-Host "Logs saved in $run"
[pscustomobject]$report
