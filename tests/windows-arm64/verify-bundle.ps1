#requires -Version 7.0
<#
.SYNOPSIS
Compare the regular files of a Windows copy of a Mac app with its HFS+ DMG.
.DESCRIPTION
Reads 7-Zip's binary stdout directly. No files are extracted and no guest
code is executed. Checks names, sizes and SHA-256 for the complete regular
file set, including nested bundles. HFS+ symlinks and streams are excluded.
This checks fidelity to the supplied image, not the publisher's signature.
.PARAMETER LinkMap
Create a .scion-links sidecar beside the .app after verification. Only
internal links with verified, resolved targets can be listed. Re-running
this check accepts an identical sidecar and refuses to overwrite other data.
.EXAMPLE
.\tests\windows-arm64\verify-bundle.ps1 -Dmg .\deps\Hex_Fiend_2.18.1.dmg -App '.\bin\Scion-Windows-ARM64\Hex Fiend.app' -ExpectedSha256 837041623a21eaae59b9b6c0bb7f75533938ab96580861ee7e276bb926e0e076
.EXAMPLE
.\tests\windows-arm64\verify-bundle.ps1 -Dmg .\deps\ChatGPT.dmg -App '.\expanded\ChatGPT Installer\ChatGPT.app'
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Dmg,
    [Parameter(Mandatory)] [string] $App,
    [ValidatePattern('^[0-9a-fA-F]{64}$')] [string] $ExpectedSha256,
    [string] $SevenZip = "$env:ProgramFiles\7-Zip\7z.exe",
    [switch] $LinkMap
)
$ErrorActionPreference = 'Stop'
$image = Get-Item -LiteralPath $Dmg
$bundle = Get-Item -LiteralPath $App -Force
$SevenZip = (Resolve-Path -LiteralPath $SevenZip).Path
if ($image.PSIsContainer -or !$bundle.PSIsContainer -or $bundle.Extension -cne '.app') {
    throw 'Provide a disk image and an extracted .app directory.'
}

function Start-ArchiveReader([string[]]$Arguments) {
    $start = [Diagnostics.ProcessStartInfo]::new($SevenZip)
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardError = $true
    $start.RedirectStandardOutput = $true
    $start.StandardErrorEncoding = [Text.Encoding]::UTF8
    $start.StandardOutputEncoding = [Text.Encoding]::UTF8
    foreach ($arg in $Arguments) { $start.ArgumentList.Add($arg) }
    [Diagnostics.Process]::Start($start)
}

function Get-ArchiveRecords {
    $listing = Start-ArchiveReader @('l','-slt','-ba','-bd','-sccUTF-8','--',$image.FullName)
    try {
        $errors = $listing.StandardError.ReadToEndAsync()
        $text = $listing.StandardOutput.ReadToEnd()
        $listing.WaitForExit()
        if ($listing.ExitCode) { throw "7-Zip could not list the image. $($errors.Result)" }
    } finally { $listing.Dispose() }
    foreach ($block in ($text -split '\r?\n\r?\n')) {
        $item = @{}
        foreach ($line in ($block -split '\r?\n')) {
            if ($line -match '^(Path|Mode|Size|Alternate Stream) = (.*)$') { $item[$Matches[1]] = $Matches[2] }
        }
        if ($item.Path -and $item.'Alternate Stream' -eq '-') { $item }
    }
}

# Use file objects found on disk for all reads. No path supplied by the
# archive is ever used to open a local file. Reject links before descent.
function Get-BundleFiles([IO.DirectoryInfo]$Root, $DiskDirs) {
    $files = [Collections.Generic.Dictionary[string,IO.FileInfo]]::new([StringComparer]::Ordinal)
    $pending = [Collections.Generic.Stack[IO.DirectoryInfo]]::new()
    $pending.Push($Root)
    while ($pending.Count) {
        $dir = $pending.Pop()
        if ($dir.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Unexpected link at $dir" }
        $null = $DiskDirs.Add([IO.Path]::GetRelativePath($Root.FullName, $dir.FullName))
        foreach ($file in $dir.EnumerateFileSystemInfos()) {
            if ($file -is [IO.DirectoryInfo]) { $pending.Push($file); continue }
            if ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Unexpected link at $file" }
            $files.Add([IO.Path]::GetRelativePath($Root.FullName, $file.FullName), $file)
        }
    }
    return $files
}

function Assert-LinkComponent([string]$Part) {
    if (!$Part -or $Part.Length -gt 255 -or $Part -match '[\p{Cc}\p{Cf}<>:"/\\|?*]|[. ]$' -or
        $Part -match '^(CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|(?:COM|LPT)[0-9¹²³])(?: *\.|$)') {
        throw 'invalid path component'
    }
}

function Resolve-LinkTarget($Name, $Targets, $Dirs, $Files, $DiskDirs) {
    # Apply ".." after following any intervening symlink. A lexical
    # collapse of the original string could incorrectly accept an escape.
    $path = [Collections.Generic.List[string]]::new()
    $todo = [Collections.Generic.Stack[string]]::new()
    $parts = $Name.Split('/')
    foreach ($part in $parts) { Assert-LinkComponent $part }
    for ($i = $parts.Length - 1; $i -ge 0; --$i) { $todo.Push($parts[$i]) }
    $depth = 0
    while ($todo.Count) {
        $part = $todo.Pop()
        if ($part -eq '.') { continue }
        if ($part -eq '..') {
            if (!$path.Count) { throw 'target leaves the app' }
            $path.RemoveAt($path.Count - 1)
            continue
        }
        Assert-LinkComponent $part
        $path.Add($part)
        $candidate = $path -join '/'
        if ($Targets.ContainsKey($candidate)) {
            if ((++$depth) -gt 40) { throw 'cyclic or excessive indirection' }
            $raw = $Targets[$candidate]
            if (!$raw -or $raw.Length -gt 4096 -or $raw.StartsWith('/') -or $raw.Contains('\')) {
                throw 'absolute, invalid or oversized target'
            }
            $path.RemoveAt($path.Count - 1)
            $parts = $raw.Split('/')
            for ($i = $parts.Length - 1; $i -ge 0; --$i) { $todo.Push($parts[$i]) }
        } elseif (!$Dirs.Contains($candidate) -and ($todo.Count -or !$Files.ContainsKey($candidate.Replace('/','\')))) {
            throw 'target absent from verified bundle'
        }
    }
    $resolved = $path -join '/'
    if (!$resolved -or $Name.StartsWith($resolved + '/', [StringComparison]::Ordinal)) {
        throw 'target is an ancestor'
    }
    # A source directory containing only links may be absent from the
    # Windows copy. Resolve through the image tree, then require the
    # endpoint to exist in both the image and the extracted app.
    if ($Dirs.Contains($resolved) -and !$DiskDirs.Contains($resolved.Replace('/','\'))) {
        throw 'target directory absent from verified bundle'
    }
    return $resolved
}

function Write-LinkMap($Targets, $Dirs, $Files, $DiskDirs) {
    $rows = [Collections.Generic.List[string]]::new()
    $rejected = [Collections.Generic.List[string]]::new()
    foreach ($name in $Targets.Keys) {
        try {
            $target = Resolve-LinkTarget $name $Targets $Dirs $Files $DiskDirs
            $rows.Add($name + [char]9 + $target + [char]10)
        } catch {
            $reason = ($name -replace '[\p{Cc}\p{Cf}]','?') + ' - ' + $_.Exception.Message
            $rejected.Add($reason)
            Write-Warning "Skipped link $reason"
        }
    }
    $rows.Sort([StringComparer]::Ordinal)
    $map = $bundle.FullName + '.scion-links'
    $data = [Text.Encoding]::UTF8.GetBytes(($rows -join ''))
    if ([IO.File]::Exists($map)) {
        $file = Get-Item -LiteralPath $map -Force
        if (($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $file.Length -ne $data.Length -or
            ![Collections.StructuralComparisons]::StructuralEqualityComparer.Equals([IO.File]::ReadAllBytes($map),$data)) {
            throw "Refusing to replace a different or linked sidecar at $map"
        }
    } else {
        $stream = [IO.File]::Open($map, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        try { $stream.Write($data,0,$data.Length) } finally { $stream.Dispose() }
    }
    [pscustomobject]@{ MappedLinks = $rows.Count; RejectedLinks = $rejected.ToArray() }
}

function Compare-Bundle([string]$ImageHash) {
    $records = @(Get-ArchiveRecords)
    $pattern = '^[^\\]+\\' + [Regex]::Escape($bundle.Name) + '$'
    $roots = @($records | Where-Object { $_.Mode -like 'd*' -and $_.Path -cmatch $pattern })
    if ($roots.Count -ne 1) { throw "Expected one top-level $($bundle.Name) on an HFS+ volume." }
    $prefix = $roots[0].Path + '\'
    $diskDirs = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $files = Get-BundleFiles $bundle $diskDirs
    $expected = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $order = [Collections.Generic.List[string]]::new()
    $entries = [Collections.Generic.List[object]]::new()
    $dirs = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $targets = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    $utf8 = [Text.UTF8Encoding]::new($false,$true)
    $names = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $links = 0
    [long]$bytes = 0
    foreach ($item in $records) {
        if (!$item.Path.StartsWith($prefix, [StringComparison]::Ordinal)) { continue }
        $name = $item.Path.Substring($prefix.Length)
        if (!$names.Add($name)) { throw "Ambiguous entry in the image at $name" }
        if ($item.Mode -like 'd*') {
            $order.Add($item.Path + '\')
            if ($LinkMap) { $null = $dirs.Add($name.Replace('\','/')) }
            continue
        }
        if ($item.Size -notmatch '^[0-9]+$') { throw "Unknown file length for $($item.Path)" }
        $order.Add($item.Path)
        $entries.Add($item)
        if ($item.Mode -like 'l*') { ++$links; continue }
        if ($item.Mode -notlike '-*') { throw "Unsupported HFS+ entry at $($item.Path)" }
        $null = $expected.Add($name)
        if (!$files.ContainsKey($name)) { throw "Missing file at $name" }
        if ($files[$name].Length -ne [long]$item.Size) { throw "Length mismatch at $name" }
        $bytes += [long]$item.Size
    }
    if (!$expected.Count) { throw 'No regular files found in the image bundle.' }
    foreach ($name in $files.Keys) {
        if (!$expected.Contains($name)) { throw "Extra file at $name" }
    }

    # Direct all messages to stderr, which is drained concurrently. The
    # payload stream concatenates file contents in archive order. Verify
    # the 7-Zip verbose log against the listing before accepting a result.
    $reader = Start-ArchiveReader @('x','-so','-bso2','-bse2','-bsp0','-sccUTF-8','-bb1','-sns-','--',$image.FullName,($prefix + '*'))
    $sha = [Security.Cryptography.IncrementalHash]::CreateHash('SHA256')
    try {
        $messages = $reader.StandardError.ReadToEndAsync()
        $stream = $reader.StandardOutput.BaseStream
        $buf = [byte[]]::new(262144)
        foreach ($item in $entries) {
            $remaining = [long]$item.Size
            $capture = $LinkMap -and $item.Mode -like 'l*' -and $remaining -le 4096
            if ($capture) { $link = [byte[]]::new($remaining) }
            while ($remaining -gt 0) {
                $n = $stream.Read($buf, 0, [Math]::Min([long]$buf.Length, $remaining))
                if (!$n) { throw "Truncated archive stream at $($item.Path)" }
                if ($capture) { [Array]::Copy($buf, 0, $link, $link.Length - $remaining, $n) }
                $sha.AppendData($buf, 0, $n)
                $remaining -= $n
            }
            $digest = [BitConverter]::ToString($sha.GetHashAndReset()).Replace('-', '')
            $name = $item.Path.Substring($prefix.Length)
            if ($item.Mode -like 'l*') {
                if ($LinkMap) {
                    $raw = ''
                    if ($capture) {
                        try { $raw = $utf8.GetString($link) } catch [Text.DecoderFallbackException] { $raw = '' }
                    }
                    $targets.Add($name.Replace('\','/'), $raw)
                }
                continue
            }
            $local = Get-FileHash -Algorithm SHA256 -LiteralPath $files[$name].FullName
            if ($digest -ne $local.Hash) { throw "SHA-256 mismatch at $name" }
        }
        if ($stream.ReadByte() -ne -1) { throw 'Unexpected extra bytes from 7-Zip.' }
        $reader.WaitForExit()
        $log = $messages.Result
        if ($reader.ExitCode) { throw "7-Zip could not stream the image. $($log.Substring([Math]::Max(0,$log.Length-500)))" }
        $index = 0
        foreach ($line in ($log -split '\r?\n')) {
            if (!$line.StartsWith('- ', [StringComparison]::Ordinal)) { continue }
            if ($index -ge $order.Count -or $line.Substring(2) -cne $order[$index]) {
                throw "7-Zip stream order differs at entry $index"
            }
            ++$index
        }
        if ($index -ne $order.Count) { throw 'Incomplete 7-Zip stream log.' }
    } finally {
        $sha.Dispose()
        if (!$reader.HasExited) { $reader.Kill(); $reader.WaitForExit() }
        $reader.Dispose()
    }
    $result = [ordered]@{
        Status = 'PASS'
        Bundle = $bundle.Name
        ImageSha256 = $ImageHash
        VerifiedFiles = $expected.Count
        VerifiedBytes = $bytes
        OmittedSymlinks = $links
    }
    if ($LinkMap) {
        $map = Write-LinkMap $targets $dirs $files $diskDirs
        $result.MappedLinks = $map.MappedLinks
        $result.RejectedLinks = $map.RejectedLinks
    }
    [pscustomobject]$result
}

# Hold a shared read handle to the same image for listing and streaming.
$inputFile = [IO.File]::OpenRead($image.FullName)
try {
    $hash = (Get-FileHash -InputStream $inputFile -Algorithm SHA256).Hash
    if ($ExpectedSha256 -and $ExpectedSha256 -ne $hash) { throw 'Unexpected DMG SHA-256.' }
    Compare-Bundle $hash
} finally { $inputFile.Dispose() }
