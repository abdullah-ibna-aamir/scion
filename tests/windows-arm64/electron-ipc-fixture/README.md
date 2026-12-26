# Isolated Electron renderer regression

This is a self-contained synthetic Electron app. It contains no Microsoft or
Apple application code. Test it on a disposable copy of a trusted official
Electron **darwin-arm64** distribution (43.8.13 was used for the native run).
Validate the publisher's SHA-256 checksum, then copy this directory's
`package.json`, `main.cjs`, `preload.cjs`, `renderer.js`, `index.html` and
`style.css` to the copied bundle's `Contents/Resources/app/` folder. Do not
modify an installed app, an existing account, or an original download.

Run the prepared copy using `scripts/probe-win-arm64.ps1` with a dedicated
output directory, `-IsolateChildren -ShortProfile -SoftwareRendering` and a
bounded window report (e.g. 25 seconds; use a longer timeout). The fixture
keeps context isolation, sandbox and Node integration settings intact. A
visible window or clean process exit alone is **not** a pass. The main
process stdout must contain:

- `SCION_RENDERER_IPC_START` followed by the intended Electron/V8 version.
- `SCION_RENDERER_IPC_RESULT` followed by a JSON array of **61 distinct
  expected cases**, every case marked `passed:true`.
- No `SCION_RENDERER_GONE` or `SCION_RENDERER_LOAD_FAILED` reports.

The checks cover a real canvas pixel test, raster glyph ink and text
measurement, DOM event/input updates, contextBridge IPC sync/invoke,
bidirectional byte payloads to 15,708,472 bytes, process memory information,
event IPC, MessagePort acquisition and supported copy semantics, special
value types, and cached synthetic configurations of 100–30,000 messages.
The graphical ink assertion deliberately fails when rendering text does not
change enough canvas pixels. This is a renderer compatibility regression,
not a claim that VS Code itself works. The synthetic values do not include
private files, accounts, credentials or network requests.
