#requires -Version 7.0
<#
.SYNOPSIS
Run one trusted extracted Mac app with Scion's ARM64 diagnostics.
.DESCRIPTION
Creates a separate test profile and logs. This is not a sandbox. Scion has
the caller's Windows permissions. Do not use untrusted programs. Guest
AppKit reports its window count and exits after a few seconds. A timeout or
a clean exit alone does not count as a visible application.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $App,
    [string] $Scion = "$PSScriptRoot\..\bin\win-arm64\scion.exe",
    [string[]] $File = @(),
    [string] $OutDir = "$PSScriptRoot\..\out\probes",
    [ValidateRange(5,300)][int] $TimeoutSeconds = 25,
    [ValidateRange(0,299)][int] $WindowReportSeconds = 3
)
$ErrorActionPreference = 'Stop'
$hostPath = (Resolve-Path -LiteralPath $Scion).Path
$bundle = Get-Item -LiteralPath $App
if (!$bundle.PSIsContainer -or $bundle.Extension -ne '.app') { throw "Expected an extracted .app folder" }
$run = [IO.Directory]::CreateDirectory((Join-Path $OutDir ([guid]::NewGuid().ToString('N')))).FullName
$profileRoot = [IO.Directory]::CreateDirectory("$run\profile").FullName
# Windows AF_UNIX has a 108-byte pathname limit. Keep the temporary
# pathname short even when the checkout is several directories deep.
$tmp = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('scion-' + [IO.Path]::GetFileName($run).Substring(0,12)))).FullName
$start = [Diagnostics.ProcessStartInfo]::new($hostPath)
$start.ArgumentList.Add($bundle.FullName)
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
if ($WindowReportSeconds -gt 0) {
    $start.Environment['SCION_TEST_GUI'] = $WindowReportSeconds.ToString()
}
$start.Environment['SCION_ARCH'] = 'arm64'
$start.RedirectStandardOutput = $true
$start.RedirectStandardError = $true
$start.RedirectStandardInput = $true
$watch = [Diagnostics.Stopwatch]::StartNew()
$p = [Diagnostics.Process]::Start($start)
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
    host_sha256 = (Get-FileHash -LiteralPath $hostPath).Hash
    elapsed_ms = $watch.ElapsedMilliseconds
    window_report_seconds = $WindowReportSeconds
    direct_arm64 = $err.Contains('native ARM64 direct execution:')
    timed_out = $timedOut
    exit_code = $rc
    reported_visible_windows = $visible
    window_test_passed = ($rc -eq 0 -and $visible -gt 0 -and !$timedOut)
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
