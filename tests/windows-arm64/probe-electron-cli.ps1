#requires -Version 7.0
<#
.SYNOPSIS
Probe the built-in CLI in a trusted macOS ARM64 Visual Studio Code bundle.
.DESCRIPTION
Verify the extracted bundle against its official ZIP with verify-zip-bundle.py
--verify-only first. This script follows the packaged bin/code launcher using
the macOS Code executable and out/cli.js. It checks empty and nonempty
extension listings. The fixture is metadata only, outside the application.
Each process gets a fresh local profile. Scion has the caller's permissions.
No user files or extension names are printed. Raw output stays in memory.
.EXAMPLE
.\tests\windows-arm64\probe-electron-cli.ps1 -App '.\Visual Studio Code.app' -Scion .\bin\win-arm64\scion.exe | ConvertTo-Json -Depth 4
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string]$App,
    [string]$Scion = "$PSScriptRoot\..\..\bin\win-arm64\scion.exe",
    [string]$OutDir = "$PSScriptRoot\..\..\out\cli-probes",
    [ValidateRange(3,120)] [int]$TimeoutSeconds = 15
)
$ErrorActionPreference = 'Stop'
if (!$IsWindows -or [Runtime.InteropServices.RuntimeInformation]::OSArchitecture -ne 'Arm64') {
    throw 'This probe requires Windows ARM64.'
}
$hostPath = (Resolve-Path -LiteralPath $Scion).Path
$bundle = (Resolve-Path -LiteralPath $App).Path
$code = Join-Path $bundle 'Contents\MacOS\Code'
$resources = Join-Path $bundle 'Contents\Resources\app'
$cli = Join-Path $resources 'out\cli.js'
$root = [IO.Path]::GetFullPath($OutDir)
if (!$bundle.EndsWith('.app') -or $root -eq $bundle -or
    $root.StartsWith("$bundle\", [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Use an extracted .app and a separate output directory.'
}
if (!([IO.File]::ReadAllText("$resources\bin\code").Contains('ELECTRON_RUN_AS_NODE=1 "$ELECTRON" "$CLI" "$@"'))) {
    throw 'This bundle does not contain the expected macOS bin/code launcher.'
}
$version = (Get-Content -LiteralPath "$resources\package.json" -Raw | ConvertFrom-Json).version
$commit = (Get-Content -LiteralPath "$resources\product.json" -Raw | ConvertFrom-Json).commit
if ($version -notmatch '^\d+\.\d+\.\d+$' -or $commit -notmatch '^[0-9a-f]{40}$') {
    throw 'Expected a stable VS Code version and Git commit in the bundle.'
}
$pe = [IO.BinaryReader]::new([IO.File]::OpenRead($hostPath))
try {
    $pe.BaseStream.Position = 60
    $pe.BaseStream.Position = $pe.ReadUInt32()
    if ($pe.ReadUInt32() -ne 0x4550 -or $pe.ReadUInt16() -ne 0xaa64) { throw 'Expected an ARM64 PE host.' }
} finally { $pe.Dispose() }
$mach = [IO.BinaryReader]::new([IO.File]::OpenRead($code))
try {
    if ($mach.ReadUInt32() -ne 0xfeedfacfu -or $mach.ReadUInt32() -ne 0x0100000c) {
        throw 'Expected an ARM64 Mach-O Code executable.'
    }
} finally { $mach.Dispose() }
$codeHash = (Get-FileHash -LiteralPath $code).Hash
$cliHash = (Get-FileHash -LiteralPath $cli).Hash

function Invoke-CliProbe {
    param([ValidateSet('--version','--help','--list-extensions')] [string]$Option, [switch]$Fixture)
    $name = 'cli-' + [guid]::NewGuid().ToString('N')
    $run = [IO.Directory]::CreateDirectory((Join-Path $root $name)).FullName
    $p = $null
    try {
        $profileRoot = [IO.Directory]::CreateDirectory("$run\profile").FullName
        $tmp = [IO.Directory]::CreateDirectory("$run\tmp").FullName
        $start = [Diagnostics.ProcessStartInfo]::new($hostPath)
        foreach ($arg in $code,$cli,$Option) { $start.ArgumentList.Add($arg) }
        if ($Fixture) {
            $ext = [IO.Directory]::CreateDirectory("$run\extensions\sciontest.metadata-1.2.3")
            $metadata = @{ name='metadata'; publisher='sciontest'; version='1.2.3'; engines=@{vscode='^1.40.0'} }
            [IO.File]::WriteAllText("$($ext.FullName)\package.json", ($metadata | ConvertTo-Json))
            foreach ($arg in '--show-versions','--extensions-dir',"$run\extensions") { $start.ArgumentList.Add($arg) }
        }
        $start.WorkingDirectory = $run
        $start.UseShellExecute = $false
        $start.CreateNoWindow = $true
        $start.Environment.Clear()
        foreach ($key in 'SystemRoot','windir','SystemDrive','NUMBER_OF_PROCESSORS','PROCESSOR_ARCHITECTURE') {
            $start.Environment[$key] = [Environment]::GetEnvironmentVariable($key)
        }
        $start.Environment['PATH'] = [Environment]::SystemDirectory
        foreach ($key in 'HOME','USERPROFILE','LOCALAPPDATA','APPDATA') { $start.Environment[$key] = $profileRoot }
        foreach ($key in 'TMP','TEMP') { $start.Environment[$key] = $tmp }
        $start.Environment['SCION_TRACE'] = 'parent'
        $start.Environment['SCION_ARCH'] = 'arm64'
        $start.Environment['SCION_CHILD_DIAGNOSTICS'] = '1'
        $start.Environment['SCION_TEST_GUI'] = '3'
        $start.Environment['ELECTRON_RUN_AS_NODE'] = '1'
        $start.Environment['VSCODE_NODE_OPTIONS'] = ''
        $start.Environment['VSCODE_NODE_REPL_EXTERNAL_MODULE'] = ''
        $start.RedirectStandardInput = $start.RedirectStandardOutput = $start.RedirectStandardError = $true
        $start.StandardOutputEncoding = $start.StandardErrorEncoding = [Text.Encoding]::UTF8
        $watch = [Diagnostics.Stopwatch]::StartNew()
        $p = [Diagnostics.Process]::Start($start)
        $p.StandardInput.Close()
        $o = $p.StandardOutput.ReadToEndAsync()
        $e = $p.StandardError.ReadToEndAsync()
        $timeout = !$p.WaitForExit($TimeoutSeconds * 1000)
        if ($timeout) { $p.Kill($true); $p.WaitForExit() }
        if (!$o.Wait(3000) -or !$e.Wait(3000)) { throw 'A diagnostic pipe remained open.' }
        $watch.Stop()
        $out = $o.Result.Trim().Replace("`r`n","`n")
        $err = $e.Result
        $native = $err.Contains('native ARM64 direct execution:')
        $scriptRead = $err.Contains('/Contents/Resources/app/out/cli.js -> ok')
        $fault = [regex]::Match($err,'guest exception (0x[0-9a-fA-F]+)').Groups[1].Value
        $missing = [regex]::Match($err,'unsupported ARM64 import ([A-Za-z0-9_.$]+)').Groups[1].Value
        $matched = switch ($Option) {
            '--version' { $out -ceq ($version + [char]10 + $commit + [char]10 + 'arm64') }
            '--help' { $out.Contains('--version') -and $out.Contains('--help') -and $out.Contains('--list-extensions') }
            '--list-extensions' { if ($Fixture) { $out -ceq 'sciontest.metadata@1.2.3' } else { $out.Length -eq 0 } }
        }
        $clean = !$timeout -and !$p.ExitCode -and !$fault -and !$missing -and
                 $err -notmatch 'FATAL:|unrecognized selector|scion: guest exception|\[scion\] abort\(\)|unsupported ARM64 import'
        [pscustomobject]@{
            option=$Option; passed=$clean -and $native -and $scriptRead -and $matched
            exit_code=$p.ExitCode; timed_out=$timeout; elapsed_ms=$watch.ElapsedMilliseconds
            direct_arm64=$native; cli_script_read=$scriptRead; output_matches=$matched
            metadata_fixture=[bool]$Fixture
            exception=$fault; missing_import=$missing
        }
    } finally {
        if ($p) {
            if (!$p.HasExited) { $p.Kill($true); [void]$p.WaitForExit(3000) }
            $p.Dispose()
        }
        if ([IO.Path]::GetDirectoryName($run) -eq [IO.Path]::TrimEndingDirectorySeparator($root) -and
            [IO.Path]::GetFileName($run) -ceq $name -and $name -cmatch '^cli-[a-f0-9]{32}$' -and
            (Test-Path -LiteralPath $run -PathType Container) -and
            !((Get-Item -LiteralPath $run).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            Remove-Item -LiteralPath $run -Recurse -Force
        }
    }
}
$checks = @(foreach ($option in '--version','--help','--list-extensions') { Invoke-CliProbe -Option $option })
$checks += Invoke-CliProbe -Option '--list-extensions' -Fixture
[pscustomobject]@{
    passed= !($checks | Where-Object { !$_.passed })
    expected_version=$version; expected_commit=$commit
    host_sha256=(Get-FileHash -LiteralPath $hostPath).Hash; code_sha256=$codeHash; cli_sha256=$cliHash
    checks=$checks
}
