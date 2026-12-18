#requires -Version 7.0
<#
.SYNOPSIS
Build the portable native Windows ARM64 host and Hex Fiend demonstration.
.DESCRIPTION
See docs/packaging-windows-arm64.md for the two pinned input releases.
All dependencies are read from local files. The default host build needs
Cargo with the aarch64-pc-windows-msvc target and LLVM-MinGW.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $ScionZip,
    [Parameter(Mandatory)] [string] $HexDmg,
    [string] $Llvm = $env:LLVM_MINGW,
    [string] $SevenZip = "$env:ProgramFiles\7-Zip\7z.exe",
    [string] $Output = "$PSScriptRoot\..\bin\Scion-Windows-ARM64",
    [string] $PrebuiltHost,
    [switch] $NoZip
)
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path -LiteralPath "$PSScriptRoot\..").Path
$scionHash = '68d2247982fd90628b47fcf87bcbd98c4c85dc9c2281a9cf34601a06e057916d'
$hexHash = '837041623a21eaae59b9b6c0bb7f75533938ab96580861ee7e276bb926e0e076'
$scionFolder = 'scion-0.4.1-windows-x64'
$hexFolder = 'Hex Fiend 2.18.1'

function Get-VerifiedArchive([string]$Path, [string]$Expected) {
    $file = Get-Item -LiteralPath $Path
    if ($file.PSIsContainer -or (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash -ne $Expected) {
        throw "Unexpected SHA-256 for $Path. Use the exact release in docs/packaging-windows-arm64.md."
    }
    return $file.FullName
}
function Assert-Arm64Host([string]$Path) {
    $reader = [IO.BinaryReader]::new([IO.File]::OpenRead($Path))
    try {
        if ($reader.BaseStream.Length -lt 64 -or $reader.ReadUInt16() -ne 0x5A4D) {
            throw "Expected a Windows executable at $Path"
        }
        $reader.BaseStream.Position = 60
        $reader.BaseStream.Position = $reader.ReadUInt32()
        if ($reader.BaseStream.Position -gt $reader.BaseStream.Length - 6 -or
            $reader.ReadUInt32() -ne 0x4550 -or $reader.ReadUInt16() -ne 0xAA64) {
            throw "Expected a Windows ARM64 PE image at $Path"
        }
    } finally { $reader.Dispose() }
}
function Assert-Arm64Guest([string]$Path) {
    $reader = [IO.BinaryReader]::new([IO.File]::OpenRead($Path))
    try {
        $magic = $reader.ReadUInt32()
        if ($magic -eq 0xfeedfacfu -and $reader.ReadUInt32() -eq 0x0100000c) { return }
        if ($magic -eq 0xbebafecau) {
            $count = [Net.IPAddress]::NetworkToHostOrder($reader.ReadInt32())
            if ($count -gt 0 -and $count -le 32) {
                for ($i = 0; $i -lt $count; $i++) {
                    $reader.BaseStream.Position = 8 + $i * 20
                    if ([Net.IPAddress]::NetworkToHostOrder($reader.ReadInt32()) -ne 0x0100000c) { continue }
                    $reader.BaseStream.Position += 4
                    $reader.BaseStream.Position = [Net.IPAddress]::NetworkToHostOrder($reader.ReadInt32())
                    if ($reader.ReadUInt32() -eq 0xfeedfacfu -and $reader.ReadUInt32() -eq 0x0100000c) { return }
                }
            }
        }
        throw "Expected an ARM64 Mach-O slice at $Path"
    } finally { $reader.Dispose() }
}

function Expand-VerifiedInputs([string]$Temp, [string]$Stage) {
    # Import guest libraries and notices only. Never extract the upstream Intel host or DLLs.
    & $SevenZip x -bd -y -bso0 "-o$Temp\scion" -- $ScionZip "$scionFolder\lib\*" "$scionFolder\licenses\*" "$scionFolder\LICENSE" "$scionFolder\THIRD_PARTY_NOTICES.md"
    if ($LASTEXITCODE) { throw 'Cannot extract Scion guest libraries.' }
    foreach ($item in 'lib','licenses','LICENSE','THIRD_PARTY_NOTICES.md') {
        Copy-Item -LiteralPath "$Temp\scion\$scionFolder\$item" -Destination $Stage -Recurse
    }
    if (@(Get-ChildItem -LiteralPath "$Stage\lib" -File -Filter '*.dylib').Count -ne 30) {
        throw 'Expected 30 universal Scion guest libraries.'
    }

    # HFS+ includes symlinks that are unnecessary for this package. Select the
    # regular files in the app and the original license explicitly.
    $list = & $SevenZip l -slt -ba -bd -sccUTF-8 -- $HexDmg
    if ($LASTEXITCODE) { throw 'Cannot inspect the Hex Fiend DMG.' }
    $items = [Collections.Generic.List[string]]::new()
    $record = @{}
    foreach ($line in (@($list) + '')) {
        if ($line -match '^([^=]+) = (.*)$') { $record[$Matches[1]] = $Matches[2]; continue }
        if ($line -ne '') { continue }
        $p = [string]$record.Path
        if ($record.Folder -eq '-' -and $record.Mode -like '-*' -and $record.'Alternate Stream' -ne '+' -and
            ($p.StartsWith("$hexFolder\Hex Fiend.app\", [StringComparison]::Ordinal) -or $p -eq "$hexFolder\License.txt")) {
            if ($p -match '(?:^|\\)\.\.?(?:\\|$)|[:*?<>|]') { throw "Unexpected path in Hex Fiend DMG." }
            $items.Add($p)
        }
        $record = @{}
    }
    if ($items.Count -ne 309) { throw "Expected 309 regular files on the Hex Fiend image. Found $($items.Count)." }
    $items | Set-Content -LiteralPath "$Temp\hex-files.txt" -Encoding utf8NoBOM
    & $SevenZip x -bd -y -bso0 -spd -scsUTF-8 "-i@$Temp\hex-files.txt" "-o$Temp\hex" -- $HexDmg
    if ($LASTEXITCODE) { throw 'Cannot extract the Hex Fiend DMG.' }
    $bundle = "$Temp\hex\$hexFolder\Hex Fiend.app"
    $files = @(Get-ChildItem -LiteralPath $bundle -Force -Recurse)
    if (@($files | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint }).Count -or
        @($files | Where-Object { !$_.PSIsContainer }).Count -ne 308) {
        throw 'Unexpected Hex Fiend app contents.'
    }
    Copy-Item -LiteralPath $bundle -Destination $Stage -Recurse -Force
    Copy-Item -LiteralPath "$Temp\hex\$hexFolder\License.txt" -Destination "$Stage\licenses\Hex-Fiend.txt"
    [IO.File]::WriteAllBytes("$Stage\Sample.bin", [byte[]](0..255))
}

function New-PortableZip([string]$Directory, [string]$ZipPath, [string[]]$Names) {
    $zip = [IO.Compression.ZipFile]::Open($ZipPath, [IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($relative in $Names) {
            $entry = $zip.CreateEntry($relative, [IO.Compression.CompressionLevel]::Optimal)
            $entry.LastWriteTime = [DateTimeOffset]::new(2000,1,1,0,0,0,[TimeSpan]::Zero)
            $source = [IO.File]::OpenRead("$Directory\$relative")
            try {
                $target = $entry.Open()
                try { $source.CopyTo($target) } finally { $target.Dispose() }
            } finally { $source.Dispose() }
        }
    } finally { $zip.Dispose() }
}

if (!$Llvm) { throw 'Pass -Llvm pointing to the extracted LLVM-MinGW root.' }
$Llvm = (Resolve-Path -LiteralPath $Llvm).Path
$SevenZip = (Resolve-Path -LiteralPath $SevenZip).Path
$ScionZip = Get-VerifiedArchive $ScionZip $scionHash
$HexDmg = Get-VerifiedArchive $HexDmg $hexHash
if ($PrebuiltHost) {
    $PrebuiltHost = (Resolve-Path -LiteralPath $PrebuiltHost).Path
    Assert-Arm64Host $PrebuiltHost
}
$stage = [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($Output, $PWD.Path))
if ((Test-Path -LiteralPath $stage) -or (!$NoZip -and (Test-Path -LiteralPath "$stage.zip"))) {
    throw "Use a new output directory and ZIP name for $stage."
}
$workRoot = [IO.Path]::GetFullPath("$repo\out")
$temp = [IO.Path]::Combine($workRoot, 'package-' + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($temp) | Out-Null
[IO.Directory]::CreateDirectory($stage) | Out-Null
try {
    Write-Host 'Extracting verified Scion and Hex Fiend inputs'
    Expand-VerifiedInputs $temp $stage
    $bundleCheck = & "$repo\tests\windows-arm64\verify-bundle.ps1" -Dmg $HexDmg -App "$stage\Hex Fiend.app" -ExpectedSha256 $hexHash -SevenZip $SevenZip -LinkMap
    if ($bundleCheck.Status -ne 'PASS' -or $bundleCheck.VerifiedFiles -ne 308 -or
        $bundleCheck.MappedLinks -ne 8 -or $bundleCheck.RejectedLinks.Count) {
        throw 'Hex Fiend bundle or internal link map failed verification.'
    }
    if ($PrebuiltHost) {
        Copy-Item -LiteralPath $PrebuiltHost -Destination "$stage\scion.exe"
    } else {
        & "$PSScriptRoot\build-win-arm64.ps1" -Llvm $Llvm -Output $stage -CleanBuild
    }
    Assert-Arm64Host "$stage\scion.exe"
    & "$PSScriptRoot\build-objc-arm64.ps1" -Llvm $Llvm -GuestDir $stage -Output "$temp\objc"
    Copy-Item -LiteralPath "$temp\objc\libobjc.A.dylib" -Destination "$stage\lib\libobjc.A.dylib" -Force
    foreach ($framework in 'Foundation','AppKit') {
        $dest = "$temp\$framework"
        & "$PSScriptRoot\build-foundation-arm64.ps1" -Llvm $Llvm -GuestDir $stage -Output $dest -AppKit:($framework -eq 'AppKit')
        Copy-Item -LiteralPath "$dest\$framework.dylib" -Destination "$stage\lib\$framework.dylib" -Force
    }
    # Build only runtime modules. arm64-spawn is a host/guest test pair.
    $modules = foreach ($name in 'bundle','cf','ports','runloop','zones','tls','fsevents') {
        Get-Item -LiteralPath "$repo\compat\arm64-$name"
    }
    foreach ($module in $modules) {
        $build = Join-Path $module.FullName 'build.ps1'
        if (!(Test-Path -LiteralPath $build -PathType Leaf)) { continue }
        $dest = "$temp\$($module.Name)"
        Write-Host "Building $($module.Name)"
        & $build -LlvmBin "$Llvm\bin" -GuestLib "$stage\lib" -Out $dest
        $products = @(Get-ChildItem -LiteralPath $dest -File -Filter 'libScion*.dylib')
        if (!$products.Count) { throw "No guest library was built by $build" }
        foreach ($product in $products) {
            Copy-Item -LiteralPath $product.FullName -Destination "$stage\lib"
        }
    }
    foreach ($lib in 'Bundle','CF','Ports','RunLoop','Zones','TLS','FSEvents') {
        if (!(Test-Path -LiteralPath "$stage\lib\libScion$lib.dylib")) { throw "Missing ARM64 $lib supplement" }
    }
    foreach ($library in (Get-ChildItem -LiteralPath "$stage\lib" -File -Filter '*.dylib')) {
        Assert-Arm64Guest $library.FullName
    }
    $hexContents = "$stage\Hex Fiend.app\Contents"
    $sparkle = 'Frameworks\Sparkle.framework\Versions\A'
    foreach ($relative in 'MacOS\Hex Fiend','Resources\hexf','Frameworks\HexFiend.framework\Versions\A\HexFiend',
            "$sparkle\Sparkle","$sparkle\Resources\Autoupdate.app\Contents\MacOS\Autoupdate",
            "$sparkle\Resources\Autoupdate.app\Contents\MacOS\fileop",
            'Library\LaunchServices\com.ridiculousfish.HexFiend.PrivilegedHelper') {
        Assert-Arm64Guest "$hexContents\$relative"
    }
    & "$PSScriptRoot\build-hex-launcher.ps1" -Llvm $Llvm -Output $stage
    Assert-Arm64Host "$stage\Hex Fiend.exe"
    $testTools = (New-Item -ItemType Directory -Path "$stage\probes").FullName
    foreach ($file in 'probe-win-arm64.ps1','stage-probe-container.ps1') {
        Copy-Item -LiteralPath "$PSScriptRoot\$file" -Destination $testTools
    }
    foreach ($file in 'verify-zip-bundle.py','probe-electron-cli.ps1') {
        Copy-Item -LiteralPath "$repo\tests\windows-arm64\$file" -Destination $testTools
    }
    @"
Scion for Windows ARM64
Extract the entire folder before opening Hex Fiend.exe. It starts the bundled
macOS Hex Fiend 2.18.1 through Scion with Sample.bin, which contains all 256
possible byte values in order. To try your own file, drag a disposable copy
from a local drive onto Hex Fiend.exe. This build is experimental and cannot
guarantee correct display or safe editing.

Keep scion.exe, lib, Hex Fiend.app, Hex Fiend.app.scion-links and the sample
together. Scion executes guest code with your user permissions. Use trusted
inputs only. The launcher keeps a profile and failure logs under
%LOCALAPPDATA%\ScionHexFiend.

Electron and VS Code test utilities

The probes folder includes a ZIP verifier for Python 3 and test scripts
for PowerShell 7. Use only trusted, original ARM64 Mac releases. Electron
and VS Code are separate downloads. Run the following in this folder after
extracting the app with verify-zip-bundle.py and its official SHA-256.

.\probes\probe-electron-cli.ps1 -Scion .\scion.exe -App '.\Visual Studio Code.app'
.\probes\probe-win-arm64.ps1 -Scion .\scion.exe -App '.\Electron.app' -IsolateChildren -ShortProfile -TimeoutSeconds 12 -WindowReportSeconds 8

Desktop support is experimental. A visible or painted window alone does
not establish that a renderer works. The optional Windows child-only
isolation probe uses a restricted read-only application copy, a fresh
package identity without registration and a single-process job. It can
leave a large scratch copy and local logs in the probe output folder.
The parent remains fully trusted. The limited worker policy does not
provide general macOS Seatbelt or network compatibility.

Scion guest libraries are based on v0.4.1 with a rebuilt Apple Silicon
Objective-C runtime, Foundation, AppKit and additional libraries. See LICENSE,
THIRD_PARTY_NOTICES.md and licenses. Hex Fiend's notice is in
licenses/Hex-Fiend.txt. The app's 308 regular files match the original image.
The adjacent .scion-links file records eight internal framework links from
that image. No Windows symlinks are required to represent these links.

Input archives (SHA-256)
$scionHash  scion-0.4.1-windows-x64.zip
$hexHash  Hex_Fiend_2.18.1.dmg
"@ | Set-Content -LiteralPath "$stage\README.txt" -Encoding utf8NoBOM
    [string[]]$paths = Get-ChildItem -LiteralPath $stage -File -Force -Recurse | ForEach-Object {
        [IO.Path]::GetRelativePath($stage, $_.FullName).Replace('\','/')
    }
    [Array]::Sort($paths, [StringComparer]::Ordinal)
    $manifest = foreach ($name in $paths) {
        $hash = (Get-FileHash -LiteralPath "$stage\$name" -Algorithm SHA256).Hash.ToLowerInvariant()
        "$hash  $name"
    }
    [IO.File]::WriteAllText("$stage\SHA256SUMS.txt", [string]::Join([char]10, [string[]]$manifest) + [char]10)
    if (!$NoZip) {
        New-PortableZip $stage "$stage.zip" ($paths + 'SHA256SUMS.txt')
        Write-Host "Created $stage.zip"
    }
    Write-Host "Built $stage"
} finally {
    # The job owns only a freshly generated scratch directory below repo/out.
    $scratch = (Resolve-Path -LiteralPath $temp -ErrorAction SilentlyContinue).Path
    if ($scratch -and $scratch -eq $temp -and [IO.Path]::GetDirectoryName($scratch) -eq $workRoot -and
        [IO.Path]::GetFileName($scratch) -match '^package-[a-f0-9]{32}$' -and
        !((Get-Item -LiteralPath $scratch).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        Remove-Item -LiteralPath $scratch -Recurse -Force
    }
}
