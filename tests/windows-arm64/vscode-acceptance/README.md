# Real VS Code UI acceptance (Windows ARM64)

This is a guided acceptance ledger, not a runtime change. It uses only ordinary
public UI behavior and read-only Windows window observations for the **explicit
test Scion PID**. It never launches or kills an app, sends keys/clicks, reads
another app's title, captures a desktop, modifies the official VS Code bundle,
or changes sandbox/security settings.

## Validation

Python 3.9+; use the same current Scion native ARM64 build throughout the run.
Eight portable harness-logic tests pass on Linux with synthetic files/mock
window facts (`python -m unittest -v test_acceptance`). No case from the actual
VS Code application is claimed passed by this cloud-only work. On Windows the
harness itself additionally checks OS ARM64, the selected process's public
image identity/creation time, actual ARM64 PE machine value and host SHA-256,
window ownership, visible title and real dimensions. Window creation alone
cannot pass the acceptance suite.

## Start a fresh run

Use the original trusted Microsoft Apple Silicon DMG and current, publisher-
verified SHA-256, version and commit; do not reuse a personal VS Code profile.
Use a short disposable output root on the test device.

```powershell
$H = 'path\to\acceptance.py'
$init = python $H init --dmg "$Dmg" --sha256 "$PublisherSha256" --version "$Version" --commit "$Commit" --scion "$Scion" --out "$ShortScratch" | ConvertFrom-Json
$R = $init.run; $N = $init.nonce
$W = $init.workspace
```

The three fixture files are purpose-built for this run. The nonce marks the
visible output. In the following commands use a separate variable
`$ScionPid` (not PowerShell's reserved `$PID`). If more than one VS Code
title window is present in that PID, specify the **test** HWND with `--hwnd`.
Do not select an existing editor, another process or an unrelated window.
`observe --run "$R" --pid $ScionPid` is read-only, returns the verified window
dimensions and handle, and records nothing.

Run the repo's existing `tests/windows-arm64/probe-vscode-dmg.ps1` using the
same verified digest, version, commit and Scion binary, with `-OutDir "$R\launch"`.
It performs the original DMG entry-point/metadata check, not the desktop
editor. Capture its **actual** result.json path as `$DmgProbeResult`.

```powershell
python $H record --run "$R" --case dmg-source --outcome pass --evidence "$DmgProbeResult"
```

Launch the actual unmodified official app through the existing trusted Scion
GUI launcher with its existing isolated children and disposable profile.
Place its stdout/stderr and result.json beneath `$R\launch`. For the existing
`scripts/probe-win-arm64.ps1`, the input is the publisher-verified extracted
.app, `-OutDir "$R\launch"`, `-WindowReportSeconds 0` (no automatic small
window-report exit), `-File "$W\fixture.txt"`, and a bounded timeout (e.g. 300s).
Keep the existing isolation behavior; do not invent additional workarounds,
change the official package, or run unrelated profile/workspace inputs.
The direct-DMG GUI launcher, if available, may instead open the actual DMG.
Report which one was used; **a staged .app launch does not prove a direct
DMG-to-workbench workflow**.

Use whatever public UI controls the target window visibly offers (manual
operator or existing authorized UI tooling); no blind coordinate clicks or
global keystrokes. If access is unavailable, record BLOCKED instead. Cases
requiring a visually read marker take an explicit `--attest --seen ...`;
the marker must be actually visible in the editor, selection, symbol list, or
terminal output, not merely inferred from the expected file or this README.
The harness checks the exact synthetic marker and saves the attestation; it
does not OCR the window. When the editor is blank, do not claim any workbench
pass. Preserve failures honestly.

## Ordered acceptance checklist

Use `python $H record --run "$R" --case <id> --outcome pass ...` only after
observing the specified behavior. Substitute PID and markers from this run.
A failed automated predicate rejects PASS rather than silently accepting it.

| Case | Required actual observation | Additional arguments |
| --- | --- | --- |
| dmg-source | Existing DMG probe confirms SHA/version/commit and native ARM64 entry | `--evidence "$DmgProbeResult"` |
| window | Actual selected native Scion PID owns a visible Visual Studio Code title window | `--pid $ScionPid --launch-kind staged-official-app` (or direct-dmg) |
| workbench | Genuine workbench visible: readable editor, Explorer/sidebar/chrome and first fixture's text | `--pid $ScionPid --attest --seen "SCION_WORKBENCH_$N"` |
| secondary | Open only the supplied secondary.txt via Explorer or File/Open and read marker | `--pid $ScionPid --attest --seen "SCION_SECONDARY_$N"` |
| selection-menu | Return to fixture.txt, select **only** its third-line token; open Command Palette via menu/listed shortcut, confirm it displays, dismiss it and confirm selection or reselect | `--pid $ScionPid --attest --seen "select_$N"` |
| save | Replace only the selected third-line token with edited_<nonce>, and use File/Save; visually verify edited text | `--pid $ScionPid --attest --seen "edited_$N"` |
| resize-before | Snapshot current app dimensions while the edited file is visible | `--pid $ScionPid` |
| resize-after | Resize via the normal window border/title UI by at least 40 pixels; check that editor redraws and edited text remains readable | `--pid $ScionPid --attest --seen "edited_$N"` |
| language-feature | Open sample.js; run built-in Go to Symbol in Editor from Command Palette, see its function in the actual symbol list and select it. No external extension installation. | `--pid $ScionPid --attest --seen "scionProof_$N"` |
| terminal | Open integrated terminal through visible menu and run exactly `echo SCION_TERMINAL_<nonce>` locally. Observe the actual echoed output line, not just the input command. No network, downloads, or personal commands. | `--pid $ScionPid --attest --seen "SCION_TERMINAL_$N"` |
| close | Quit the test app via normal UI. Do not force-kill it; the original window must disappear. | `--attest` |
| native-trace | Wait for the bounded launcher to finish and read the **actual GUI** stderr and result.json (not DMG Node-mode logs). Native main Code execution + visible-window trace, matching host SHA, exit 0, no timeout, reported renderer loss or fatal error. | `--evidence "$GuiStderr" --launch-result "$GuiResult"` |
| reopen | Through the same authorized launcher, reopen a fresh isolated app window and the same fixture.txt; read persisted edit, verify no recovery popup or blank screen. | `--pid $NewScionPid --attest --seen "edited_$N"` |

Save and reopen also independently check actual UTF-8 file contents (LF/CRLF
normalized), and unchanged companion files. The gate does not modify fixtures
after creation: only the app's actual UI Save can satisfy the intended edit.
Normal-close verification demands a non-timeout clean launcher result in the
next case; a test kill/early exit/blank window cannot pass the full ledger.

If a case fails or can't be exercised, e.g.:
```powershell
python $H record --run "$R" --case workbench --outcome fail --note "Window visible but no editor text"
python $H audit --run "$R"
```
Use `--outcome blocked` for unavailable interaction/unsupported feature.
The audit creates a machine-readable JSON with 13 required case statuses,
observed pass count, final saved-file correctness, and the declared launch
kind. It exits nonzero until **all** cases genuinely pass. Re-recording an
earlier result makes later evidence stale until retested. If source/host changes
or another test process replaces the original during editing, start a new run.

Keep all raw logs local; the report stores no raw window title or screenshots.
Use synthetic files only and notes that omit personal paths or credentials.
The ledger is a reproducible engineering acceptance test, not a tamperproof
attestation. An all-pass report means the tested core workflow was successful,
not universal compatibility with every VS Code feature or extension. Source
DMG checksum/metadata and direct graphical launch mode are distinguished;
operator-reported launch mode must match the actual invocation.
