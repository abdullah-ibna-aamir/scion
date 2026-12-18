[CmdletBinding()]
param (
    [Parameter(Mandatory=$true)] [string] $LlvmBin,
    [Parameter(Mandatory=$true)] [string] $GuestLib,
    [Parameter(Mandatory=$true)] [string] $Out
)
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Path $Out -Force | Out-Null
$sdk = Join-Path $PSScriptRoot '../../sdk'
& "$LlvmBin/clang.exe" --no-default-config --target=arm64-apple-macos11 -isysroot "$sdk/darwin" -isystem "$sdk/include" -O2 -Wall -Wextra -Werror -c "$PSScriptRoot/test.c" -o "$Out/spawn-test.o"
if ($LASTEXITCODE) { throw 'Failed to compile spawn test' }
& "$LlvmBin/ld.lld.exe" -flavor darwin -arch arm64 -platform_version macos 11.0 11.0 -o "$Out/spawn-test" "$Out/spawn-test.o" "$GuestLib/libSystem.B.dylib"
if ($LASTEXITCODE) { throw 'Failed to link spawn test' }
& "$LlvmBin/aarch64-w64-mingw32-clang.exe" -municode -O2 -Wall -Wextra -Werror "$PSScriptRoot/handle-test.c" -o "$Out/handle-test.exe"
if ($LASTEXITCODE) { throw 'Failed to build native ARM64 handle inheritance probe' }
Write-Output "Run $Out/handle-test.exe with the absolute paths to scion.exe and $Out/spawn-test."
