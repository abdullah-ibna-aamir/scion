# Build the Windows ARM64 GUI launcher for the portable Hex Fiend package.
[CmdletBinding()]
param(
    [string]$Llvm = $env:LLVM_MINGW,
    [string]$Output = 'bin\win-arm64'
)
$ErrorActionPreference = 'Stop'
Push-Location (Split-Path $PSScriptRoot)
try {
    if (!$Llvm) { throw 'Set LLVM_MINGW or pass -Llvm pointing at the extracted LLVM-MinGW directory.' }
    $cxx = (Resolve-Path -LiteralPath "$Llvm\bin\aarch64-w64-mingw32-clang++.exe").Path
    $out = (New-Item -ItemType Directory -Path $Output -Force).FullName
    $target = Join-Path $out 'Hex Fiend.exe'
    & $cxx -std=c++20 -D_WIN32_WINNT=0x0A00 -Wall -Wextra -O2 -static -s -municode -mwindows '-Wl,--no-insert-timestamp' 'src/hex_launcher.cpp' -lshell32 -lole32 -luuid -luser32 -o $target
    if ($LASTEXITCODE) { throw 'Hex Fiend launcher build failed.' }
    Write-Output "Built $target"
} finally { Pop-Location }
