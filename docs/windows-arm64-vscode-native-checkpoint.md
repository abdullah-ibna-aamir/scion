# Apple Silicon Visual Studio Code on Windows ARM64: native checkpoint

**Status: the macOS editor is not usable through Scion yet.** This checkpoint represents a genuine startup fix plus independent GUI and file-operation improvements, not a release. No pass below substitutes for seeing and using the original workbench.

## What the original application actually did

| Observation on the Snapdragon Windows ARM64 host | Result |
| --- | --- |
| Official macOS ARM64 application | Visual Studio Code 1.151.1, publisher commit `5333c1dd678257d8b3d71cbd683e0923ad2d3d0d`; unmodified bundle from the original disk image |
| Original bundled CLI | 4/4: version, help, empty extension list, list with one metadata-only fixture. No extension code was executed. |
| Why its user-directory watcher failed at startup | All 12 expected CoreFoundation lookups succeeded, but all six documented FSEvents imports were missing from the CoreServices framework handle. The ordinary directory existed; the ENOENT did not mean it was missing. |
| Evidence of a real fix | 18/18 public lookups and 4/4 scope controls passed. The original app's bundled Node registered a nonrecursive watcher and received a real content-change event on a disposable file. The corresponding error disappeared from the app's own startup log. |
| Real desktop after that fix | One visible window. At 3, 6, and 9 seconds, each observation sampled 36,344 window-interior points and found one color. No renderer log and no readable workbench observed. The separate missing login shell is not established as the cause. |
| Exact desktop-from-DMG release gate | **Not passed.** Verified disk-image ingestion and a staged .app desktop run are distinct. Neither proves direct desktop launch from the original DMG. |

The initial safe GUI observation used the scoped watch fix before the later Foundation/font-only batch. The final combined runtime below was tested with the full ordinary suite, the original app's CLI and the bundled Node watcher. Do not describe those tests as another full VS Code desktop run.

## Ordinary application compatibility

The official-app tests use isolated app-owned synthetic data and leave the guest and host security policies intact. The ordinary regression ran as real ARM64 guest code on the Windows ARM64 host: **20 of 21 fixture programs passed**. These are programs, not 21 claims about VS Code:

- Foundation: relative file URLs, directory enumeration and file metadata, edit/save/reopen; POSIX working-directory allocation and Unicode file names.
- Graphics: supplementary glyphs, attributed scalar boundaries and kerning; 1x/2x measurement and pixel output; font coverage and sparse Unicode character-set bitmap round trips.
- AppKit: local accessibility, numeric slider state, synthetic document editor, undo, layout, menu, local pasteboard, file-dialog filter mapping, keyboard and event dispatch. Guided interactive file pickers were not certified.
- POSIX stream prerequisites: all 23 pipe/redirection and terminal error assertions passed. This does not prove interactive terminal support.
- Unresolved: the independent native vnode file-watcher fixture does not reliably observe rapid content/parent changes. Ordinary public Node directory registration and a change callback now work, but the broader Node fixture saw only a rename event, not the expected change for an in-place same-size edit of the watched file. It stops at that failing check. No missing event has been treated as a pass.

The acceptance ledger's 35 portable tests verify the ledger itself, **not the editor**. Editor evidence must come from the official visible workbench, including opening, modifying, saving and reopening a file; the actual integrated terminal and language features; and genuine direct-DMG provenance. See [acceptance instructions](../tests/windows-arm64/vscode-acceptance/README.md).

## Reproduction and artifact identities

Run the trusted, project-local Windows ARM64 build with the supplied pinned compiler and an isolated destination. `scripts/build-app-guest-arm64.py --help` documents the explicit baseline hashes, compiler, upstream LLVM 18.1.8 unwind source archive and new output folder. No proprietary application data or raw machine logs belong in Git.

```powershell
.\tests\windows-arm64\run.ps1 -Llvm <llvm-directory> -Scion <native-runtime>\scion.exe -OutDir <new-scratch> -OrdinaryGuiOnly
.\tests\windows-arm64\probe-electron-cli.ps1 -App '<verified Visual Studio Code.app>' -Scion <native-runtime>\scion.exe -OutDir <separate-scratch>
python -m unittest discover -s tests/windows-arm64/vscode-acceptance -p test_acceptance.py
```

| Artifact, final tested combined runtime | SHA-256 |
| --- | --- |
| Native Windows ARM64 Scion executable | `51d1e5b8e243f4fbce5cb403dda2025badb712b7479408b88c05142ce7db2547` |
| Guest libSystem | `f78f11093ca75d4c95554f20c493bae635b9565ffbcf42bda493066bde69e5ba` |
| Guest Foundation | `18c7bf4a0d35ff9066aa5e550214870d246947e331624177a03fef86186c5df7` |
| Guest AppKit | `52d6bd51e1ec944974c1f7f711932692cf5c498b9a8f7005943b6e43cbb4c83c` |
| Official input DMG | `190417e4e8d35dfae2186eb8197eb68534e0b890f9571eee267abece4ff30ace` |

Keep raw run output private: it can contain machine-specific paths. This checkpoint deliberately contains no personal paths, screenshots or licensed application binaries.
