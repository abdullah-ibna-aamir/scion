#requires -Version 7.0
[CmdletBinding()]
param([Parameter(Mandatory)][string]$App,[Parameter(Mandatory)][string]$Scion,[Parameter(Mandatory)][string]$OutDir)
$ErrorActionPreference='Stop'
if (!$IsWindows -or [Runtime.InteropServices.RuntimeInformation]::OSArchitecture -ne 'Arm64') {throw 'Windows ARM64 required'}
$bundle=(Resolve-Path -LiteralPath $App).Path
if (!(Split-Path -Leaf $bundle).Equals('Visual Studio Code.app',[StringComparison]::OrdinalIgnoreCase)){throw 'Expected a verified official Visual Studio Code.app'}
$dir=[IO.Path]::GetFullPath($OutDir)
if ($dir.Equals($bundle,[StringComparison]::OrdinalIgnoreCase) -or $dir.StartsWith($bundle+[IO.Path]::DirectorySeparatorChar,[StringComparison]::OrdinalIgnoreCase)){throw 'Use an independent output folder outside the app'}
$dir=[IO.Directory]::CreateDirectory((Join-Path $dir ('file-urls-'+[Guid]::NewGuid().ToString('N')))).FullName
$start=[Diagnostics.ProcessStartInfo]::new((Resolve-Path -LiteralPath $Scion).Path)
$start.WorkingDirectory=$dir;$start.UseShellExecute=$false;$start.CreateNoWindow=$true
$start.ArgumentList.Add("$bundle\Contents\MacOS\Code");$start.ArgumentList.Add("$PSScriptRoot\vscode-workbench-file-urls.cjs")
$resbase="$bundle\Contents\Resources\app\out";$start.ArgumentList.Add($resbase)
foreach($f in @('vs/code/electron-browser/workbench/workbench.html','vs/code/electron-browser/workbench/workbench.js','vs/workbench/workbench.desktop.main.css','vs/workbench/workbench.desktop.main.js')){$start.ArgumentList.Add((Get-FileHash -LiteralPath (Join-Path $resbase $f)).Hash.ToLowerInvariant())}
$start.RedirectStandardOutput=$start.RedirectStandardError=$true;$start.Environment.Clear()
foreach ($key in 'SystemRoot','windir','SystemDrive','NUMBER_OF_PROCESSORS','PROCESSOR_ARCHITECTURE') {$start.Environment[$key]=[Environment]::GetEnvironmentVariable($key)}
foreach ($key in 'TMP','TEMP','HOME','USERPROFILE','APPDATA','LOCALAPPDATA','PATH') {$start.Environment[$key]=$dir}
$start.Environment['SCION_ARCH']='arm64';$start.Environment['ELECTRON_RUN_AS_NODE']='1'
$p=[Diagnostics.Process]::Start($start)
try {$o=$p.StandardOutput.ReadToEndAsync();$e=$p.StandardError.ReadToEndAsync();if(!$p.WaitForExit(18000)){$p.Kill($true);$p.WaitForExit();throw 'Timed out'}
$text=$o.GetAwaiter().GetResult();$null=$e.GetAwaiter().GetResult();$safe=@($text.Split([char]10) | Where-Object {$_ -cmatch '^SCION_PUBLIC_WORKBENCH_FILE_URL '})
if(!$safe.Count){throw ('No public resource result, guest exit '+$p.ExitCode)}
$res=@{hostSHA=(Get-FileHash $start.FileName).Hash;result=($safe[0].Substring('SCION_PUBLIC_WORKBENCH_FILE_URL '.Length)|ConvertFrom-Json);exitCode=$p.ExitCode};$res|ConvertTo-Json -Depth 6|Set-Content (Join-Path $dir 'result.json');$res|ConvertTo-Json -Depth 6;if($p.ExitCode -ne 0 -or !$res.result.passed){throw 'Original application resources did not pass'} } finally {$p.Dispose()}
