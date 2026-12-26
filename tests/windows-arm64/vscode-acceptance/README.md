# Real VS Code UI acceptance (Windows ARM64)

This is a guided acceptance ledger, not a runtime change. It uses only ordinary
public UI behavior and read-only Windows window observations for the **explicit
test Scion PID**. It never launches or kills an app, sends keys/clicks, reads
another app's title, captures a desktop, modifies the official VS Code bundle,
or changes sandbox/security settings.

## Validation

Python 3.9+; use the same current Scion native ARM64 build throughout the run.
Twenty-six portable harness-logic tests pass on Linux with synthetic files/mock
window facts (`python -m unittest -v test_acceptance`), including direct-source receipt checks. No case from the actual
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
visible output. Schema 2 also pins the resolved original DMG path, byte count
and verified digest in the private local run manifest. The summary contains
only version and digest identifiers, not the original path. In the following commands use a separate variable
`$ScionPid` (not PowerShell's reserved `$PID`). If more than one VS Code
title window is present in that PID, specify the **test** HWND with `--hwnd`.
Do not select an existing editor, another process or an unrelated window.
`observe --run "$R" --pid $ScionPid` is read-only, returns the verified window
dimensions and handle, and records nothing.

Run the repo's existing `tests/windows-arm64/probe-vscode-dmg.ps1` using the
same verified digest, version, commit and Scion binary, with `-OutDir "$R\launch"`.
It performs the original DMG entry-point/metadata check in Node mode,
**not** the desktop editor or the direct-DMG desktop launch gate. Capture its **actual** result.json path as `$DmgProbeResult`.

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
DMG-to-workbench workflow**. The existing staged launcher and Node-mode DMG
probe do not produce direct-DMG desktop provenance. Their core checks remain
useful; the exact-target gate stays blocked.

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
## Two independent completion gates

The audit creates a schema-2 machine-readable JSON report:

- `core_acceptance_pass`: all 13 actual UI/source cases passed and the final
  edited file and unchanged companion files match. A staged official app
  can pass this gate.
- `direct_dmg_acceptance_pass`: the verified original DMG itself was the
  starting input of the same native **desktop GUI** launch, not a separately
  extracted app or a Node-only probe. See the receipt contract below.
- `exact_target_acceptance_pass`: both gates passed. This is the default
  audit exit criterion. A staged 13/13 report is partial, exits 1, and must
  not be presented as exact-target completion.
- `direct_dmg_gate`: machine-readable PASS, BLOCKED, INVALID or NOT_RUN
  status with a reason. The operator's launch-kind label alone never passes it.

For automation explicitly testing only the core workflow:

```powershell
python $H audit --run "$R" --core-only
```

This changes only the exit criterion, not the report or exact-target status.
Re-recording an earlier result makes later evidence stale until retested. If
source/host changes or another test process replaces the original during
editing, start a new run. Legacy schema-1 run manifests can be audited for the
core workflow but do not pin the original DMG input and cannot pass the
direct-DMG gate; create a new run.

### Direct-DMG desktop launcher receipt (required, not yet produced)

An actual supported direct-DMG desktop launcher must produce a
`direct_dmg_launch` object in **its own actual GUI result.json** before the
`native-trace` observation is recorded. This is a future evidence producer
contract, not an instruction to hand-create a passing receipt. Do not
hand-edit the launcher evidence, mark a Node-mode result as a desktop result,
or use a staged `.app` with a direct-DMG label.

The trusted launcher must capture the following from the actual verified
launch, not copy claims from the acceptance report:

| Receipt field | Required observed value |
| --- | --- |
| `schema` | Integer 1 |
| `run_nonce` | Nonce of the acceptance run |
| `launch_kind`, `mode`, `node_mode` | `direct-dmg`, `desktop`, JSON false |
| `initial_input_argument` | Original DMG's resolved absolute path, taken from the actual starting launch argument (same canonical path pinned by init) |
| `verified_before_launch`, `dmg_sha256`, `dmg_size` | JSON true and digest/byte count of that original DMG independently verified immediately before launching |
| `metadata_matches`, `macho_arm64` | JSON true, verified against the unmodified original app |
| `app_version`, `app_commit`, `host_sha256` | Actual verified app and native host identities matching the manifest |
| `pid`, `process_created_utc` | Actual GUI launch process ID and creation time (timezone-aware ISO 8601; compared to the observed window's process identity within 1 ms) |
| `gui_trace_sha256` | Digest of the completed actual GUI stderr evidence file |

This same GUI result must satisfy the normal native-trace gate (ARM64 direct
execution, visible-window trace, clean untimed exit, explicit zero reported
renderer losses, empty fatal-error list). The source probe must independently
report a successful, untimed Node result with verified publisher/host
identities and architecture. The ledger hashes the source and GUI evidence
files when recording observations, and verifies those hashes again for the
direct-DMG gate to reject later substitutions. Missing receipt evidence is
BLOCKED; malformed, mismatched or changed evidence is INVALID. Supported
direct desktop launch and the resulting receipt must be demonstrated on the
native test device before any exact-target pass can be claimed.

Keep all raw logs, the private run manifest and receipts local; the summary
stores no raw window title, screenshots or original DMG path. Use synthetic
files only and notes that omit personal paths or credentials. The ledger is
a reproducible engineering acceptance test, not a tamperproof attestation or
a cryptographic proof from an untrusted producer. An all-pass exact-target
report establishes the observed core workflow starting with the verified
DMG, not universal compatibility with every VS Code feature or extension.
