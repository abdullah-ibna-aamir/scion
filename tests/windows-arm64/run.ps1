#requires -Version 7.0
# Cross-compile Darwin ARM64 guests and exercise the native Windows ARM64 host.
[CmdletBinding()]
param(
    [string]$Llvm = $env:LLVM_MINGW,
    [string]$Scion = "$PSScriptRoot\..\..\bin\win-arm64\scion.exe",
    [string]$OutDir = "$PSScriptRoot\..\..\out\tests-win-arm64",
    [ValidateRange(5,600)][int]$TimeoutSec = 30
)
$ErrorActionPreference = 'Stop'
if (-not $IsWindows -or [Runtime.InteropServices.RuntimeInformation]::OSArchitecture -ne 'Arm64') {
    throw 'This test suite requires Windows ARM64.'
}
if (!$Llvm) { throw 'Set LLVM_MINGW or pass -Llvm pointing at your extracted LLVM-MinGW folder.' }
$repo = (Resolve-Path -LiteralPath "$PSScriptRoot\..\..").Path
$cc = (Resolve-Path -LiteralPath "$Llvm\bin\clang.exe").Path
$ld = (Resolve-Path -LiteralPath "$Llvm\bin\ld.lld.exe").Path
$hostPath = (Resolve-Path -LiteralPath $Scion).Path
$lib = Join-Path (Split-Path -Parent $hostPath) 'lib'
if (!(Test-Path -LiteralPath "$lib\libSystem.B.dylib")) { throw 'Missing the guest lib folder next to scion.exe.' }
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
          [string]$Destination = $run)
    $flags = @('--no-default-config','-target','arm64-apple-macos11','-isystem',"$repo\sdk\include",'-O2','-fblocks')
    if ($Kind -eq 'Freestanding') {
        $flags += @('-ffreestanding','-fno-stack-protector','-fno-builtin')
    } else {
        $flags += @('-isysroot',"$repo\sdk\darwin")
    }
    # Keep Scion's tests/build.sh link order. libSystem also exports fallback
    # CFRunLoop symbols, which must not shadow Foundation's implementation.
    $libraries = @()
    if ($Source.EndsWith('.m')) {
        $flags += @('-fobjc-runtime=macosx-11','-fobjc-exceptions','-fconstant-cfstrings',
                    '-Wno-objc-property-no-attribute','-Wno-protocol')
        if ($Kind -in 'Freestanding','Supplement') {
            $flags += @('-fno-objc-arc','-funwind-tables','-fno-objc-constant-literals')
        } else {
            $flags += '-fobjc-arc'
        }
        # Older guest Foundation releases lack Clang 23's empty-dictionary object.
        if ($Name -eq 'foundation2') { $flags += '-fno-objc-constant-literals' }
        if ($Kind -eq 'AppKit') { $libraries += "$lib\AppKit.dylib" }
        if ($Kind -ne 'ObjC') { $libraries += "$lib\Foundation.dylib" }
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
          [string]$TestDir = $run, [string]$Program = "$TestDir\$Name", [string[]]$Parameters = @())
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $hostPath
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
    foreach ($key in 'LOCALAPPDATA','TEMP','TMP','USERPROFILE','APPDATA') {
        $start.Environment[$key] = $TestDir
    }
    $start.Environment['SCION_ARCH'] = 'arm64'
    $start.Environment['SCION_TRACE'] = '1'
    if ($Name -eq 'hexfiend') {
        $start.Environment['SCION_TEST_GUI'] = '3'
        $start.Environment['SCION_TEST_FRAMES'] = '1'
    }
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $process = [Diagnostics.Process]::Start($start)
    try {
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
    $native = $stderr -match 'native ARM64 direct execution'
    $matchesOutput = $stdout -cmatch $Expected
    $passed = !$timeout -and $native -and ($rc -eq $ExitCode) -and $matchesOutput
    $status = if ($passed) { 'PASS' } elseif ($timeout) { 'TIMEOUT' } else { 'FAIL' }
    $cases.Add([pscustomobject]@{
        test=$Name; status=$status; milliseconds=$timer.ElapsedMilliseconds; native=$native
        actualExit=$rc; expectedExit=$ExitCode; outputMatched=$matchesOutput; outputPattern=$Expected
    })
    Write-Host ("{0,-7} {1,-17} exit {2,4}  {3,6} ms" -f $status,$Name,$rc,$timer.ElapsedMilliseconds)
    if (!$passed) {
        Write-Host "  Expected exit $ExitCode and output /$Expected/ with the native trace marker."
        ($stdout + $stderr).TrimEnd() -split '\r?\n' | Select-Object -Last 4 | ForEach-Object { Write-Host "  $_" }
    }
}

New-Guest hello "$PSScriptRoot\hello.c" -Extra '-no_fixup_chains'
New-Guest hello_chained "$PSScriptRoot\hello.c" -Extra '-fixup_chains'

Invoke-GuestTest hello 'HELLO ARM64 argc=1 result=12 fraction=1\.25' 37
Invoke-GuestTest hello_chained 'HELLO ARM64 argc=2 result=42 fraction=1\.25' 37 -Parameters 'extra'

$cases | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath "$run\results.json" -Encoding utf8
$failures = @($cases | Where-Object status -ne 'PASS')
Write-Host "$($cases.Count - $failures.Count) of $($cases.Count) tests passed"
if ($failures.Count) { exit 1 }
exit 0
