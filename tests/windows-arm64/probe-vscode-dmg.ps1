#requires -Version 7.0
<#
.SYNOPSIS
Probe the original macOS ARM64 VS Code DMG through Scion's archive entry point.
.DESCRIPTION
Requires a publisher-verified, explicitly selected DMG. This starts its
bundled Electron/Node executable in Node mode, not the editor or a sandbox.
The selected cache and test home remain inside OutDir. No installation,
shortcuts, account sign-in or extension download is performed. Logs stay local.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Dmg,
    [Parameter(Mandatory)][ValidatePattern('^[a-fA-F0-9]{64}$')][string]$Sha256,
    [Parameter(Mandatory)][ValidatePattern('^\d+\.\d+\.\d+$')][string]$Version,
    [Parameter(Mandatory)][ValidatePattern('^[a-fA-F0-9]{40}$')][string]$Commit,
    [Parameter(Mandatory)][string]$Scion,
    [Parameter(Mandatory)][string]$OutDir,
    [ValidateRange(10,300)][int]$TimeoutSeconds=150
)
$ErrorActionPreference='Stop'
if (!$IsWindows -or [Runtime.InteropServices.RuntimeInformation]::OSArchitecture -ne 'Arm64') { throw 'Expected Windows ARM64' }
$dmgPath=(Resolve-Path -LiteralPath $Dmg).Path
$hostPath=(Resolve-Path -LiteralPath $Scion).Path
if ((Get-FileHash -LiteralPath $dmgPath -Algorithm SHA256).Hash -ine $Sha256) { throw 'DMG hash mismatch; nothing launched' }
$run=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetFullPath($OutDir)) ('dmg-'+[Guid]::NewGuid().ToString('N')))).FullName
$profile=[IO.Directory]::CreateDirectory("$run\p").FullName
$tmp=[IO.Directory]::CreateDirectory("$run\tmp").FullName
$start=[Diagnostics.ProcessStartInfo]::new($hostPath)
$start.ArgumentList.Add($dmgPath);$start.ArgumentList.Add('--version')
$start.WorkingDirectory=$run;$start.UseShellExecute=$false;$start.CreateNoWindow=$true
$start.Environment.Clear()
foreach ($key in 'SystemRoot','windir','SystemDrive','NUMBER_OF_PROCESSORS','PROCESSOR_ARCHITECTURE') {
    $start.Environment[$key]=[Environment]::GetEnvironmentVariable($key)
}
$start.Environment['PATH']=[Environment]::SystemDirectory
foreach ($key in 'HOME','USERPROFILE','LOCALAPPDATA','APPDATA') { $start.Environment[$key]=$profile }
foreach ($key in 'TMP','TEMP') { $start.Environment[$key]=$tmp }
$start.Environment['ELECTRON_RUN_AS_NODE']='1';$start.Environment['SCION_ARCH']='arm64'
$start.Environment['SCION_TRACE']='parent';$start.Environment['SCION_CHILD_DIAGNOSTICS']='1'
$start.RedirectStandardInput=$start.RedirectStandardOutput=$start.RedirectStandardError=$true
$watch=[Diagnostics.Stopwatch]::StartNew();$p=[Diagnostics.Process]::Start($start)
$stdout=[IO.File]::Create("$run\stdout.txt");$stderr=[IO.File]::Create("$run\stderr.txt")
try {
    $p.StandardInput.Close()
    $o=$p.StandardOutput.BaseStream.CopyToAsync($stdout);$e=$p.StandardError.BaseStream.CopyToAsync($stderr)
    $timedOut=!$p.WaitForExit(1000*$TimeoutSeconds)
    if ($timedOut) { $p.Kill($true);$p.WaitForExit() }
    $rc=$p.ExitCode
    if (![Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($o,$e),5000)) { throw 'A diagnostic pipe remained open' }
} finally {
    $watch.Stop()
    if (!$p.HasExited) { $p.Kill($true);[void]$p.WaitForExit(5000) }
    $p.Dispose();$stdout.Dispose();$stderr.Dispose()
}
$out=[IO.File]::ReadAllText("$run\stdout.txt").Trim();$err=[IO.File]::ReadAllText("$run\stderr.txt")
$native=$err.Contains('native ARM64 direct execution:')
$cache=Join-Path $profile 'scion\apps'
$apps=@(if (Test-Path -LiteralPath $cache) {
    Get-ChildItem -LiteralPath $cache -Directory | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName '.scion-ok') -PathType Leaf } |
        ForEach-Object { Get-ChildItem -LiteralPath $_.FullName -Directory -Filter '*.app' }
})
$metadata=$false;$arm64=$false
if ($apps.Count -eq 1) {
    $bundle=$apps[0].FullName
    $json=Join-Path $bundle 'Contents\Resources\app'
    $versionFound=(Get-Content -LiteralPath (Join-Path $json 'package.json') -Raw | ConvertFrom-Json).version
    $commitFound=(Get-Content -LiteralPath (Join-Path $json 'product.json') -Raw | ConvertFrom-Json).commit
    $metadata=$versionFound -ceq $Version -and $commitFound -ieq $Commit
    $m=[IO.BinaryReader]::new([IO.File]::OpenRead((Join-Path $bundle 'Contents\MacOS\Code')))
    try { $arm64=$m.ReadUInt32() -eq 0xfeedfacfu -and $m.ReadUInt32() -eq 0x0100000c } finally { $m.Dispose() }
}
$result=[ordered]@{
    passed=(!$timedOut -and !$rc -and $native -and $metadata -and $arm64 -and ($out -cmatch '^v\d+\.\d+\.\d+$'))
    expected_version=$Version; expected_commit=$Commit; dmg_sha256=$Sha256.ToLowerInvariant()
    host_sha256=(Get-FileHash -LiteralPath $hostPath).Hash.ToLowerInvariant()
    exit_code=$rc; timed_out=$timedOut; elapsed_ms=$watch.ElapsedMilliseconds
    direct_arm64=$native; complete_cache_count=$apps.Count; metadata_matches=$metadata; macho_arm64=$arm64
    node_version=if($out -cmatch '^v\d+\.\d+\.\d+$'){$out}else{$null}
}
$result | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath "$run\result.json" -Encoding UTF8
[pscustomobject]$result
