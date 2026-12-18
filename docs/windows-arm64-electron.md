# Electron apps on Windows ARM64

Scion runs four command-line checks on the original arm64 macOS build of Visual Studio Code 1.151.0. Electron 40.10.6 and 43.8.13 were tested with their default app still in place. **Desktop rendering remains incomplete.** The Electron probes did not display the default application. VS Code painted a host window and then lost its renderer. A window creation event is insufficient evidence of application compatibility.

## Repeat the CLI test

Use a trusted release of the macOS arm64 ZIP and its matching publisher SHA-256. These commands assume PowerShell 7, Python 3 and an extracted Scion Windows ARM64 package. Choose a fresh output folder. The verifier keeps framework links in a sidecar beside the bundle and rejects unexpected paths, extra files and hash mismatches.

```powershell
$hash = '8c989517a3b48e8e76e27265c82bfe37b4817919aa67d6303aa5a0e7531a6624'
python.exe -I -B .\probes\verify-zip-bundle.py -z .\vscode.zip -o .\mac --sha256 $hash
if ($LASTEXITCODE) { throw 'ZIP verification failed' }
.\probes\probe-electron-cli.ps1 -Scion .\scion.exe -App '.\mac\Visual Studio Code.app' -OutDir .\runs | ConvertTo-Json -Depth 5
```

The hash above applies only to the tested 1.151.0 ZIP. Add `--verify-only` to check an existing extraction. The CLI driver follows the environment and arguments in the original macOS `bin/code` launcher, including `ELECTRON_RUN_AS_NODE=1`. It uses the original Mach-O executable and the bundled `out/cli.js`. Checks cover the version, help, an empty extension list and one metadata-only fixture in a temporary directory. They do not verify an extension host or editor.

## Desktop diagnostic

```powershell
.\probes\probe-win-arm64.ps1 -Scion .\scion.exe -App '.\mac\Visual Studio Code.app' -OutDir .\runs -IsolateChildren -ShortProfile -TimeoutSeconds 20 -WindowReportSeconds 13
```

Use a trusted bundle only. The parent executes with the caller's rights. The opt-in worker probe stages a read-only copy for restricted helper processes with a Windows Low Privilege AppContainer token and job limits. It recognizes a limited set of worker profiles. Other versions may fail policy validation. This is not a general substitute for macOS sandboxing. Check local logs for sensitive paths before sharing them. A probe may leave a large scratch directory.

## Software rendering and IPC

For Electron diagnostics, add `-SoftwareRendering` to the isolated desktop command above. A dedicated output folder with `-ReuseBundle` permits repeated probes of the same trusted package. Scion verifies the cached copy and reuses its read-only worker identity. Logs and host copies still consume disk space.

The ARM64 bridge now supports bounded out-of-line messages, paired helper channels, callbacks, selected file descriptors and shared CPU surfaces. The original Electron and VS Code packages reached real Windows surface presentation. The observed pixels were uniform and VS Code logged a near-heap-limit warning. The editor remains unusable. Check the surface samples as well as the window count. A successful probe exit alone is insufficient.

Run `compat/arm64-ports/test-isolated.ps1` and `test-fileport.ps1` for additional coverage. See the [transport limitations](../compat/arm64-ports/README.md).

For the regression suite see [Windows ARM64](windows-arm64.md). Add `-Isolation -RequireZipVerifier` to exercise restricted workers and require the archive verification tests.
