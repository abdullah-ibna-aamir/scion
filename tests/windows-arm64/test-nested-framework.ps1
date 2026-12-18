#requires -Version 7.0
<#
.SYNOPSIS
Check that a nested helper loads a real framework via its outer app's sidecar.
.EXAMPLE
.\tests\windows-arm64\test-nested-framework.ps1 -Llvm $env:LLVM_MINGW -Scion .\bin\win-arm64\scion.exe
#>
[CmdletBinding()]
param(
    [string]$Llvm = $env:LLVM_MINGW,
    [string]$Scion = "$PSScriptRoot\..\..\bin\win-arm64\scion.exe",
    [string]$OutDir = "$PSScriptRoot\..\..\out\tests-win-arm64",
    [switch]$BuildOnly
)
$ErrorActionPreference = 'Stop'
$hostPath = (Resolve-Path -LiteralPath $Scion).Path
$lib = Join-Path (Split-Path -Parent $hostPath) 'lib\libSystem.B.dylib'
$cc = (Resolve-Path -LiteralPath "$Llvm\bin\clang.exe").Path
$ld = (Resolve-Path -LiteralPath "$Llvm\bin\ld.lld.exe").Path
$run = [IO.Directory]::CreateDirectory((Join-Path $OutDir ("nested-" + [guid]::NewGuid().ToString('N').Substring(0,10)))).FullName
$app = "$run\Outer.app"
$frameworks = "$app\Contents\Frameworks"
$helper = [IO.Directory]::CreateDirectory("$frameworks\Nested Helper.app\Contents\MacOS").FullName
$version = [IO.Directory]::CreateDirectory("$frameworks\Test Kit.framework\Versions\A").FullName

# The symbol exists only in this dylib. The helper's LC_RPATH must exit the
# inner .app and then resolve the framework link recorded outside Outer.app.
Set-Content -LiteralPath "$run\kit.c" -Encoding utf8NoBOM -Value 'int fixture_product(int n) { return n * 7; }'
@'
extern int fixture_product(int);
extern int puts(const char *);
int main(void) {
    if (fixture_product(6) != 42) return 1;
    puts("NESTED FRAMEWORK OK");
    return 0;
}
'@ | Set-Content -LiteralPath "$run\helper.c" -Encoding utf8NoBOM
foreach ($name in 'kit','helper') {
    & $cc --no-default-config -target arm64-apple-macos11 -O2 -ffreestanding -fno-stack-protector -c "$run\$name.c" -o "$run\$name.o"
    if ($LASTEXITCODE) { throw "Failed to compile $name" }
}
$link = @('-flavor','darwin','-arch','arm64','-platform_version','macos','11.0','11.0','-fixup_chains')
& $ld @link -dylib -install_name '@rpath/Test Kit.framework/Test Kit' -o "$version\Test Kit" "$run\kit.o" $lib
if ($LASTEXITCODE) { throw 'Failed to link framework' }
& $ld @link -rpath '@executable_path/../../../../Frameworks' -o "$helper\Nested Helper" "$run\helper.o" "$version\Test Kit" $lib
if ($LASTEXITCODE) { throw 'Failed to link helper' }
$alias = 'Contents/Frameworks/Test Kit.framework'
$valid = "$alias/Test Kit" + [char]9 + "$alias/Versions/A/Test Kit" + [char]10
[IO.File]::WriteAllText("$app.scion-links", $valid)

# The malformed mapping points at a real, harmless copy of the same dylib.
# If any '..' escape is accepted the helper's call will wrongly succeed.
$badApp = "$run\Invalid.app"
$badHelper = [IO.Directory]::CreateDirectory("$badApp\Contents\Frameworks\Nested Helper.app\Contents\MacOS").FullName
[IO.File]::Copy("$helper\Nested Helper", "$badHelper\Nested Helper")
[IO.File]::Copy("$version\Test Kit", "$run\Outside Kit")
[IO.File]::WriteAllText("$badApp.scion-links", "$alias/Test Kit" + [char]9 + "../Outside Kit" + [char]10)
$checks = @(
    @{ Name = 'nested_framework'; Program = "$helper\Nested Helper"; ExitCode = 0
       Expected = '^NESTED FRAMEWORK OK\s*$'; ExpectedTrace = [regex]::Escape("$version\Test Kit" + ': arm64') }
    @{ Name = 'nested_escape'; Program = "$badHelper\Nested Helper"; ExitCode = 78
       Expected = '^\s*$'; ExpectedTrace = 'unsupported ARM64 import _fixture_product\b' }
)
# Expose the same test cases to run.ps1 so its timeouts and logs apply.
if ($BuildOnly) { return $checks }

foreach ($check in $checks) {
    $start = [Diagnostics.ProcessStartInfo]::new($hostPath)
    $start.WorkingDirectory = $run
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $start.RedirectStandardError = $true
    $start.ArgumentList.Add($check.Program)
    $start.Environment.Clear()
    foreach ($key in 'SystemRoot','windir','SystemDrive','NUMBER_OF_PROCESSORS','PROCESSOR_ARCHITECTURE') {
        $start.Environment[$key] = [Environment]::GetEnvironmentVariable($key)
    }
    $start.Environment['PATH'] = [Environment]::SystemDirectory
    foreach ($key in 'HOME','USERPROFILE','LOCALAPPDATA','APPDATA','TEMP','TMP') { $start.Environment[$key] = $run }
    $start.Environment['SCION_ARCH'] = 'arm64'
    $start.Environment['SCION_TRACE'] = '1'
    $p = [Diagnostics.Process]::Start($start)
    try {
        $stdout = $p.StandardOutput.ReadToEndAsync()
        $stderr = $p.StandardError.ReadToEndAsync()
        if (!$p.WaitForExit(10000)) { $p.Kill($true); throw 'Helper timed out' }
        if ($p.ExitCode -ne $check.ExitCode -or $stdout.Result -cnotmatch $check.Expected -or
            !$stderr.Result.Contains('native ARM64 direct execution:') -or
            $stderr.Result -cnotmatch $check.ExpectedTrace) {
            throw "Failed $($check.Name) (exit $($p.ExitCode))"
        }
        if ($check.ExitCode) { 'NESTED ESCAPE REJECTED' } else { $stdout.Result.Trim() }
    } finally {
        $p.Dispose()
    }
}
