# Native Windows ARM64 CLI smoke test

Build the host using scripts/build-win-arm64.ps1 and a Scion guest distribution with ARM64 libraries. Run tests/windows-arm64/run.ps1 using PowerShell 7 on Windows ARM64. The hello and hello_chained fixtures check the direct ARM64 trace, output and exit code. No GUI or supplementary guest libraries in this stage. Use trusted programs only.
