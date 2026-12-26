# Electron apps on Windows ARM64

Scion runs four native command-line checks on the original arm64 macOS builds
of Visual Studio Code 1.151.0 and 1.151.1. The original publisher-verified
1.151.1 DMG also completed the direct archive/Node smoke test. **The full
VS Code desktop remains incomplete.** A recent isolated 1.151.1 launch
opened a native window and exited normally after its bounded test, but the
workbench stayed blank and no document was rendered. A window creation event
is insufficient evidence of application compatibility.

Separately, the real Electron 43.8.13 ordinary editor fixture passed 14 named
checks including opening and editing synthetic text, saving the exact copy,
scroll, canvas glyphs and resize, with a visible native window, clean bounded
exit and no renderer losses. This demonstrates the smaller editor workflow,
not the full official VS Code application.

## Repeat the CLI test

Use a trusted release of the macOS arm64 ZIP and its matching publisher SHA-256. These commands assume PowerShell 7, Python 3 and an extracted Scion Windows ARM64 package. Choose a fresh output folder. The verifier keeps framework links in a sidecar beside the bundle and rejects unexpected paths, extra files and hash mismatches.

```powershell
$hash = '8c989517a3b48e8e76e27265c82bfe37b4817919aa67d6303aa5a0e7531a6624'
python.exe -I -B .\probes\verify-zip-bundle.py -z .\vscode.zip -o .\mac --sha256 $hash
if ($LASTEXITCODE) { throw 'ZIP verification failed' }
.\probes\probe-electron-cli.ps1 -Scion .\scion.exe -App '.\mac\Visual Studio Code.app' -OutDir .\runs | ConvertTo-Json -Depth 5
```

The hash above applies only to the tested 1.151.0 ZIP. Add `--verify-only` to check an existing extraction. The CLI driver follows the environment and arguments in the original macOS `bin/code` launcher, including `ELECTRON_RUN_AS_NODE=1`. It uses the original Mach-O executable and the bundled `out/cli.js`. Checks cover the version, help, an empty extension list and one metadata-only fixture in a temporary directory. They do not verify an extension host or editor.

## Original 1.151.1 DMG check

From the source checkout, use the official Apple Silicon DMG and matching
Microsoft exact-version metadata. This is an archive and bundled Node/CLI
smoke test, not a desktop editor test.

```powershell
.\tests\windows-arm64\probe-vscode-dmg.ps1 -Dmg .\VSCode-darwin-arm64.dmg `
  -Sha256 190417e4e8d35dfae2186eb8197eb68534e0b890f9571eee267abece4ff30ace `
  -Version 1.151.1 -Commit 5333c1dd678257d8b3d71cbd683e0923ad2d3d0d `
  -Scion .\bin\win-arm64\scion.exe -OutDir .\out\vscode-dmg-probe
```

These values apply only to 1.151.1. Publisher metadata is available from
[Microsoft's exact-version update endpoint](https://update.code.visualstudio.com/api/versions/1.151.1/darwin-arm64-dmg/stable).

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

## Ordinary editor regression and release gate

The [ordinary Electron editor fixture](../tests/windows-arm64/electron-editor-smoke/README.md)
uses synthetic documents and normal public UI APIs; it does not use personal
files, desktop-wide input or security exceptions. The focused AppKit regression
mode is `tests/windows-arm64/run.ps1 -OrdinaryGuiOnly`.

The [actual VS Code acceptance ledger](../tests/windows-arm64/vscode-acceptance/README.md)
requires a genuine readable workbench, real file edits/save, normal editor
features, terminal, clean quit and reopen. Its portable logic tests do not
count as native application acceptance. Do not mark an official app launch
as successful merely because Scion paints a blank window.