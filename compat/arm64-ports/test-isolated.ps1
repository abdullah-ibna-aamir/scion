#requires -Version 7.0
# Exercise Mach tests under the same isolation used by the app probe.
# The parent runs normally. Each child receives no capabilities.
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Scion,
    [Parameter(Mandatory)] [string] $Fixtures,
    [Parameter(Mandatory)] [string] $Out
)
$ErrorActionPreference = 'Stop'
$binary = (Resolve-Path -LiteralPath $Scion).Path
if ((& $binary --version) -notmatch 'LPAC probe v1' -or $LASTEXITCODE) {
    throw 'An isolated-probe-capable Scion host is required'
}
$run = (New-Item -ItemType Directory -Path (Join-Path $Out ([guid]::NewGuid().ToString('N')))).FullName
$cases = [ordered]@{ 'trailer-test'='TRAILER OK'; 'parent-memory-test'='CHILD MEMORY OK'; 'channel-test'='CHANNEL OK'; 'relay-test'='RELAY OK' }
$source = (New-Item -ItemType Directory -Path "$run\fixtures").FullName
foreach ($name in $cases.Keys) { Copy-Item -LiteralPath (Join-Path $Fixtures $name) -Destination $source }
$stage = & "$PSScriptRoot/../../scripts/stage-probe-container.ps1" -Run $run -HostPath $binary -App $source
foreach ($name in $cases.Keys) {
    $start = [Diagnostics.ProcessStartInfo]::new($stage.HostPath)
    $start.ArgumentList.Add((Join-Path $stage.App $name))
    $start.WorkingDirectory = $run
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.Environment.Clear()
    foreach ($key in 'SystemRoot','windir','SystemDrive','NUMBER_OF_PROCESSORS','PROCESSOR_ARCHITECTURE') {
        $start.Environment[$key] = [Environment]::GetEnvironmentVariable($key)
    }
    $start.Environment['PATH'] = "$env:windir\System32"
    foreach ($key in 'HOME','USERPROFILE','LOCALAPPDATA','APPDATA','TMP','TEMP') { $start.Environment[$key] = $run }
    $start.Environment['SCION_TRACE'] = 'parent'
    $start.Environment['SCION_PROBE_CONTAINER_SID'] = $stage.Sid
    $start.Environment['SCION_ARCH'] = 'arm64'
    $start.RedirectStandardOutput = $start.RedirectStandardError = $start.RedirectStandardInput = $true
    $p = [Diagnostics.Process]::Start($start)
    try {
        $p.StandardInput.Close()
        $stdout = $p.StandardOutput.ReadToEndAsync()
        $stderr = $p.StandardError.ReadToEndAsync()
        if (!$p.WaitForExit(20000)) {
            $p.Kill($true)
            throw "$name timed out"
        }
        if (![Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($stdout,$stderr),3000)) {
            throw "$name left a child process attached"
        }
        [IO.File]::WriteAllText("$run\$name.log", $stderr.Result)
        if ($p.ExitCode -or $stdout.Result -notmatch ('(?m)^' + $cases[$name]) -or
            $stderr.Result -notmatch 'verified LPAC child pid=[1-9]' -or $stderr.Result -match 'Invalid child') {
            throw "Failed $name. See $run\$name.log"
        }
        if ($name -eq 'relay-test') {
            $ids = [regex]::Matches($stderr.Result, 'verified LPAC child pid=([1-9][0-9]*)') |
                ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique
            if (@($ids).Count -ne 2) { throw "Expected two verified helpers in $run\$name.log" }
            Write-Output "$name passed with two verified isolated children"
        } else { Write-Output "$name passed with a verified isolated child" }
    } finally { $p.Dispose() }
}
