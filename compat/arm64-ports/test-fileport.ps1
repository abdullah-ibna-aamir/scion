#requires -Version 7.0
# From the repo root, with a current Scion host and libScionPorts.dylib
#   ./compat/arm64-ports/test-fileport.ps1 -Scion ./bin/win-arm64/scion.exe -Llvm $env:LLVM_MINGW
# Creates a synthetic bundle. No existing app or user file is opened by the guest.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Scion,
    [string]$Llvm = $env:LLVM_MINGW,
    [string]$OutDir = "$PSScriptRoot\..\..\out\fileport"
)
$ErrorActionPreference = 'Stop'
if (!$Llvm) { throw 'Supply -Llvm or set LLVM_MINGW.' }
$hostPath = (Resolve-Path -LiteralPath $Scion).Path
$llvmBin = (Resolve-Path -LiteralPath "$Llvm\bin").Path
$lib = Join-Path (Split-Path -Parent $hostPath) 'lib'
$repo = (Resolve-Path -LiteralPath "$PSScriptRoot\..\..").Path
$run = (New-Item -ItemType Directory -Path (Join-Path $OutDir ([guid]::NewGuid().ToString('N')))).FullName
$app = "$run\FP.app"
$profile = (New-Item -ItemType Directory -Path "$run\profile").FullName
New-Item -ItemType Directory -Path "$app\Contents\MacOS","$app\Contents\Resources" | Out-Null
[IO.File]::WriteAllText("$app\Contents\Resources\fixture.pak", 'scion-test-fileport')
[IO.File]::WriteAllText("$app\Contents\Resources\not-package.txt", 'rejected extension')
& "$llvmBin\clang.exe" --no-default-config --target=arm64-apple-macos11 -isysroot "$repo\sdk\darwin" -isystem "$repo\sdk\include" -O2 -Wall -Wextra -Werror -c "$PSScriptRoot\fileport-test.c" -o "$run\fileport.o"
if ($LASTEXITCODE) { throw 'Fileport fixture compilation failed.' }
& "$llvmBin\ld.lld.exe" -flavor darwin -arch arm64 -platform_version macos 11.0 11.0 -o "$app\Contents\MacOS\fileport" "$run\fileport.o" "$lib\libScionPorts.dylib" "$lib\libSystem.B.dylib" -U _getppid
if ($LASTEXITCODE) { throw 'Fileport fixture link failed.' }

$stage = & "$repo\scripts\stage-probe-container.ps1" -Run $run -HostPath $hostPath -App $app
[IO.File]::WriteAllText("$($stage.Root)\outside.pak", 'rejected location')
$start = [Diagnostics.ProcessStartInfo]::new()
$start.FileName = $stage.HostPath
$start.WorkingDirectory = $stage.Root
$start.UseShellExecute = $false
$start.CreateNoWindow = $true
$start.RedirectStandardOutput = $start.RedirectStandardError = $true
$start.ArgumentList.Add("$($stage.App)\Contents\MacOS\fileport")
$start.Environment.Clear()
$start.Environment['SystemRoot'] = [Environment]::GetFolderPath('Windows')
$start.Environment['windir'] = $start.Environment['SystemRoot']
$start.Environment['PATH'] = [Environment]::SystemDirectory
foreach ($key in 'HOME','LOCALAPPDATA','TEMP','TMP','USERPROFILE','APPDATA') {
    $start.Environment[$key] = $profile
}
$start.Environment['SCION_ARCH'] = 'arm64'
$start.Environment['SCION_TRACE'] = '1'
$start.Environment['SCION_CHILD_DIAGNOSTICS'] = '1'
$start.Environment['SCION_PROBE_CONTAINER_SID'] = $stage.Sid
$process = [Diagnostics.Process]::Start($start)
try {
    $outTask = $process.StandardOutput.ReadToEndAsync()
    $errTask = $process.StandardError.ReadToEndAsync()
    if (!$process.WaitForExit(20000)) {
        if (!$process.HasExited) { $process.Kill($true) }
        throw 'Timed out waiting for fileport fixture.'
    }
    $stdout = $outTask.GetAwaiter().GetResult()
    $stderr = $errTask.GetAwaiter().GetResult()
    [IO.File]::WriteAllText("$run\stderr.txt",$stderr)
    [IO.File]::WriteAllText("$run\stdout.txt",$stdout)
    if ($process.ExitCode -or $stdout -cnotmatch '(?m)^FILEPORT OK:' -or
        $stderr -cnotmatch 'verified LPAC child' -or $stderr -cnotmatch 'lpac=1 job=1' -or
        $stderr -match 'guest exception|FAIL fileport|unimplemented import:' -or
        [IO.File]::ReadAllText("$($stage.App)\Contents\Resources\fixture.pak") -cne 'scion-test-fileport') {
        throw "Fileport fixture failed, see $run\stderr.txt"
    }
    Write-Output $stdout.Trim()
} finally {
    $process.Dispose()
}
