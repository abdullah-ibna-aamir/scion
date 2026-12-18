<#
.SYNOPSIS
Build and run a standalone native Windows ARM64 LPAC probe.
.DESCRIPTION
Each run gets a fresh output directory. The executable stages an identical
copy with read/execute access for a random, unregistered package SID. It
tests both an empty grant list and an explicitly inherited test pipe.
An ephemeral IPv4 loopback listener checks network availability. The
probe distinguishes an inaccessible Winsock provider from access denial.
No app bundle, Scion build or AppContainer profile installation is needed.
A failure at launch includes the Windows error code. This test intentionally
fails if the required Windows facilities are unavailable.
.EXAMPLE
.\tests\windows-arm64\test-lpac.ps1 -Llvm $llvm -Out .\out\lpac
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)] [string] $Llvm,
    [Parameter(Mandatory=$true)] [string] $Out
)
$ErrorActionPreference = 'Stop'
$cxx = (Resolve-Path -LiteralPath (Join-Path $Llvm 'bin\aarch64-w64-mingw32-clang++.exe')).Path
$source = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot 'lpac.cpp')).Path
$base = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
[void][IO.Directory]::CreateDirectory($base)
$run = (New-Item -ItemType Directory -Path (Join-Path $base ('lpac-' + [guid]::NewGuid().ToString('N')))).FullName
$binary = Join-Path $run 'lpac.exe'
$oldTemp = $env:TEMP
$oldTmp = $env:TMP
try {
    $env:TEMP = $run
    $env:TMP = $run
    Write-Host "Building native LPAC probe in $run"
    & $cxx '-std=c++20' -static -municode '-D_WIN32_WINNT=0x0A00' -O2 -Wall -Wextra -Werror $source -o $binary -luserenv -lbcrypt -ladvapi32 -lws2_32 '-Wl,--no-insert-timestamp'
    if ($LASTEXITCODE) { throw "LPAC probe compilation failed ($LASTEXITCODE)" }
    & $binary
    if ($LASTEXITCODE) { throw "LPAC capability probe failed ($LASTEXITCODE)" }
} finally {
    $env:TEMP = $oldTemp
    $env:TMP = $oldTmp
}
