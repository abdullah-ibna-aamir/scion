#requires -Version 7.0
<#
.SYNOPSIS
Check the original macOS Codex CLI helper's stdio initialization under Scion.
.DESCRIPTION
Use only a trusted, extracted helper. Scion runs with the caller's Windows
permissions. A fresh profile avoids reusing credentials but is not a sandbox.
Sends initialize and initialized only, then closes stdin. Raw protocol data
and diagnostics stay in memory. The report excludes paths and user data.
.EXAMPLE
$bundle = (Resolve-Path '.\ChatGPT.app').Path
$cli = Join-Path $bundle 'Contents\Resources\codex-cli\CodexCLI.app\Contents\MacOS\codex'
.\tests\windows-arm64\probe-app-server.ps1 -Executable $cli -Scion .\bin\win-arm64\scion.exe
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string]$Executable,
    [string]$Scion = "$PSScriptRoot\..\..\bin\win-arm64\scion.exe",
    [string]$OutDir = "$PSScriptRoot\..\..\out\probes",
    [ValidateRange(3,120)] [int]$TimeoutSeconds = 9
)
$ErrorActionPreference = 'Stop'
if (!$IsWindows -or [Runtime.InteropServices.RuntimeInformation]::OSArchitecture -ne 'Arm64') {
    throw 'This probe requires Windows ARM64.'
}
if (![IO.Path]::IsPathFullyQualified($Executable) -or !(Test-Path -LiteralPath $Executable -PathType Leaf)) {
    throw 'Pass an absolute path to the trusted macOS CLI executable.'
}

$phase = 'validating binaries'
$p = $run = $null
try {
    $hostPath = (Resolve-Path -LiteralPath $Scion).Path
    $pe = [IO.BinaryReader]::new([IO.File]::OpenRead($hostPath))
    try {
        $pe.BaseStream.Position = 60
        $pe.BaseStream.Position = $pe.ReadUInt32()
        if ($pe.ReadUInt32() -ne 0x4550 -or $pe.ReadUInt16() -ne 0xaa64) { throw 'Expected an ARM64 PE host.' }
    } finally { $pe.Dispose() }
    $mach = [IO.BinaryReader]::new([IO.File]::OpenRead($Executable))
    try {
        if ($mach.ReadUInt32() -ne 0xfeedfacfu -or $mach.ReadUInt32() -ne 0x0100000c) {
            throw 'Expected the ARM64 Mach-O helper.'
        }
    } finally { $mach.Dispose() }

    $phase = 'creating an isolated profile'
    $root = [IO.Directory]::CreateDirectory($OutDir).FullName
    $name = 'stdio-' + [guid]::NewGuid().ToString('N')
    $run = [IO.Directory]::CreateDirectory((Join-Path $root $name)).FullName
    $profileRoot = [IO.Directory]::CreateDirectory("$run\profile").FullName
    $tmp = [IO.Directory]::CreateDirectory("$run\tmp").FullName
    # Scion represents a Windows drive with a lower-case /<drive>/ prefix.
    $expectedHome = '/' + $profileRoot.Substring(0,1).ToLowerInvariant() + $profileRoot.Substring(2).Replace('\','/') + '/.codex'
    $start = [Diagnostics.ProcessStartInfo]::new($hostPath)
    foreach ($arg in $Executable,'app-server','--listen','stdio://') { $start.ArgumentList.Add($arg) }
    $start.WorkingDirectory = $run
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardInput = $start.RedirectStandardOutput = $start.RedirectStandardError = $true
    $start.StandardInputEncoding = $start.StandardOutputEncoding = [Text.UTF8Encoding]::new($false)
    $start.Environment.Clear()
    foreach ($key in 'SystemRoot','windir','SystemDrive','NUMBER_OF_PROCESSORS','PROCESSOR_ARCHITECTURE') {
        $start.Environment[$key] = [Environment]::GetEnvironmentVariable($key)
    }
    $start.Environment['PATH'] = [Environment]::SystemDirectory
    foreach ($key in 'HOME','USERPROFILE','LOCALAPPDATA','APPDATA') { $start.Environment[$key] = $profileRoot }
    foreach ($key in 'TEMP','TMP') { $start.Environment[$key] = $tmp }
    $start.Environment['SCION_ARCH'] = 'arm64'
    $start.Environment['SCION_TRACE'] = 'parent'
    $start.Environment['SCION_TRACE_ERRORS'] = '1'

    $phase = 'starting the helper'
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $p = [Diagnostics.Process]::Start($start)
    $stderr = $p.StandardError.ReadToEndAsync()
    $phase = 'waiting for initialize'
    $p.StandardInput.NewLine = [char]10
    $p.StandardInput.WriteLine('{"id":1,"method":"initialize","params":{"clientInfo":{"name":"scion_test","version":"0.1","title":"Scion test"}}}')
    $p.StandardInput.Flush()
    do {
        $remaining = [int](1000 * $TimeoutSeconds - $watch.ElapsedMilliseconds)
        $line = $p.StandardOutput.ReadLineAsync()
        if ($remaining -le 0 -or !$line.Wait($remaining) -or $null -eq $line.Result) { throw 'No reply.' }
        $reply = ConvertFrom-Json -InputObject $line.Result -AsHashtable
    } until ($reply.id -eq 1)

    $phase = 'checking initialize metadata'
    $result = $reply.result
    if ($reply.error -or $result.userAgent -cnotlike 'scion_test/*' -or
        $result.platformFamily -cne 'unix' -or $result.platformOs -cne 'macos' -or
        $result.codexHome -ne $expectedHome) { throw 'Unexpected result.' }
    $phase = 'closing the stdio session'
    $p.StandardInput.WriteLine('{"method":"initialized"}')
    $p.StandardInput.Flush()
    $p.StandardInput.Close()
    $drain = $p.StandardOutput.BaseStream.CopyToAsync([IO.Stream]::Null)
    if (!$p.WaitForExit(3000) -or !$drain.Wait(2000) -or !$stderr.Wait(2000)) { throw 'Shutdown timeout.' }
    $watch.Stop()
    $trace = $stderr.Result
    $phase = 'checking native execution'
    # The loader catalogs unresolved imports even when they are never used.
    # Accessing one reports a separate unsupported import diagnostic.
    $direct = $trace.Contains('native ARM64 direct execution:')
    $unresolved = [regex]::Matches($trace,'\[scion\] unimplemented import:').Count
    $reached = [regex]::Matches($trace,'scion: unsupported (?:ARM64 import|direct Darwin syscall)').Count
    $symbols = @([regex]::Matches($trace,'(?m)^scion: unsupported ARM64 import (_[A-Za-z0-9_$]{1,120}) \((?:call|data)\)\r?$') |
        ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
    $exceptions = [regex]::Matches($trace,'scion: guest exception').Count
    $fatal = $trace -match 'panicked at|fatal runtime error|FATAL:|\[scion\] abort\(\)'
    $passed = ($direct -and !$reached -and !$exceptions -and !$fatal -and $p.ExitCode -eq 0)
    [pscustomobject]@{
        passed = $passed
        direct_arm64 = $direct
        initialized = $true
        isolated_home = $true
        platform = 'unix/macos'
        exit_code = $p.ExitCode
        elapsed_ms = $watch.ElapsedMilliseconds
        unresolved_import_count = $unresolved
        unsupported_access_count = $reached
        unsupported_imports = $symbols
        guest_exception_count = $exceptions
        fatal = $fatal
    }
    if (!$passed) {
        $phase += " (exit=$($p.ExitCode), direct=$direct, unsupported=$reached, exceptions=$exceptions, fatal=$fatal)"
        if ($symbols) { $phase += " [$($symbols -join ', ')]" }
        throw 'Native execution failed.'
    }
} catch {
    # Never echo the underlying JSON parse error, profile or trace.
    throw "App-server probe failed while $phase."
} finally {
    if ($p) {
        if (!$p.HasExited) { $p.Kill($true); [void]$p.WaitForExit(3000) }
        $p.Dispose()
    }
    if ($run -and [IO.Path]::GetDirectoryName($run) -eq [IO.Path]::TrimEndingDirectorySeparator($root) -and
        [IO.Path]::GetFileName($run) -ceq $name -and $name -cmatch '^stdio-[a-f0-9]{32}$' -and
        (Test-Path -LiteralPath $run -PathType Container) -and
        !((Get-Item -LiteralPath $run).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        Remove-Item -LiteralPath $run -Recurse -Force
    }
}
