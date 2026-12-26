# Build the native ARM64 host using LLVM-MinGW and a Windows ARM64 Rust toolchain.
[CmdletBinding()]
param(
    [string]$Llvm = $env:LLVM_MINGW,
    [string]$Output = 'bin\win-arm64',
    [string]$GuestDir,
    [ValidateRange(1,32)][int]$MaxJobs = 4,
    [switch]$CleanBuild
)
$ErrorActionPreference = 'Stop'
Push-Location (Split-Path $PSScriptRoot)
try {
    if (!$Llvm) { throw 'Pass -Llvm pointing at the extracted LLVM-MinGW directory.' }
    $cxx = (Resolve-Path (Join-Path $Llvm 'bin\aarch64-w64-mingw32-clang++.exe')).Path
    $obj = 'out\win-arm64'
    New-Item -ItemType Directory -Path $obj,$Output -Force | Out-Null
    $target = 'aarch64-pc-windows-msvc'
    cargo build --release --locked --manifest-path src/readers/Cargo.toml --target-dir out/rust --target $target
    if ($LASTEXITCODE) { throw "Rust build failed. Check rustup target add $target" }
    $readers = "out/rust/$target/release/scion_readers.lib"
    $headers = (Get-ChildItem src/*.h,src/*.inc,src/metal/mtlbridge.h | Sort-Object LastWriteTimeUtc -Descending)[0].LastWriteTimeUtc
    $objects = @()
    $jobs = @()
    $failed = $false
    foreach ($name in 'host','dyld','arm64_native','arm64_platform','arm64_files','arm64_bundle_links','arm64_power','arm64_tls','arm64_captions','arm64_spelling','arm64_fsevents','arm64_keyboard','ui','uia','install','net','http','proc') {
        $source = "src/$name.cpp"
        $out = "$obj/$name.o"
        $objects += $out
        if (!(Test-Path $source)) { Write-Warning "Missing $source"; continue }
        if (!$CleanBuild -and (Test-Path $out)) {
            $time = (Get-Item $out).LastWriteTimeUtc
            if ($time -gt $headers -and $time -gt (Get-Item $source).LastWriteTimeUtc -and $time -gt (Get-Item $PSCommandPath).LastWriteTimeUtc) { continue }
        }
        $argsList = @('-std=c++20','-D_WIN32_WINNT=0x0A00','-O2','-Wall','-Wno-unused-parameter','-municode','-fno-omit-frame-pointer','-c',$source,'-o',$out)
        $jobs += Start-Process -WindowStyle Hidden -PassThru -FilePath $cxx -ArgumentList $argsList -RedirectStandardError "$obj/$name.log"
        if ($jobs.Count -ge $MaxJobs) {
            foreach ($p in $jobs) { $p.WaitForExit(); if ($p.ExitCode -ne 0) { $failed = $true }; $p.Dispose() }
            $jobs = @()
        }
    }
    foreach ($p in $jobs) { $p.WaitForExit(); if ($p.ExitCode -ne 0) { $failed = $true }; $p.Dispose() }
    if ($failed) { Get-Content "$obj/*.log" | Select-Object -First 80; throw 'C++ compilation failed' }
    $libs = '-lws2_32','-lwinhttp','-lshlwapi','-lbcrypt','-lwinmm','-lsynchronization','-ldwmapi','-lole32','-loleaut32','-luuid','-lgdi32','-lopengl32','-lglu32','-lshell32','-lcomctl32','-lwindowscodecs','-lsecur32','-lruntimeobject'
    & "$Llvm/bin/aarch64-w64-mingw32-windres.exe" -I src -i src/arm64_host.rc -o "$obj/arm64_host.res.o"
    if ($LASTEXITCODE) { throw 'Failed to compile Windows resources' }
    & $cxx -static -municode @objects "$obj/arm64_host.res.o" $readers @libs -lwtsapi32 -lpowrprof -liphlpapi -o "$Output/scion.exe" "-Wl,-Map=$obj/scion.map" '-Wl,--no-insert-timestamp'
    if ($LASTEXITCODE) { throw 'Link failed' }
    if ($GuestDir) {
        if (!(Test-Path "$GuestDir/lib/libSystem.B.dylib")) { throw 'Expected a Scion guest distribution with lib/libSystem.B.dylib' }
        foreach ($file in 'lib','licenses','LICENSE','THIRD_PARTY_NOTICES.md') {
            if(Test-Path "$GuestDir/$file"){Copy-Item -LiteralPath "$GuestDir/$file" -Destination $Output -Recurse -Force}
        }
    }
    Write-Output "Built $Output/scion.exe"
} finally { Pop-Location }
