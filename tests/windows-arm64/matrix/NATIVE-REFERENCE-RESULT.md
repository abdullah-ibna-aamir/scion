# Native ARM64 reference result

**PASS: 769 distinct observed assertion expressions in 19 rebuilt native fixture programs.**

- Runtime source: `6a37919faa4191fdb311397565de1967718cfebc`, host SHA-256 `3ccce3029ded5b06a0bde6aac3016533e537a04639820b3e3b0fcf3898e0b887`.
- Exact tested matrix-source commit (clean tree): `f036af97408de12619ea4ea0eae5704b5cb48c29`.
- Device: Windows ARM64, Snapdragon X Plus, 26 December 2026.
- The full 29-process combined headless smoke kit first returned 29/29 PASS, independently checked against its raw outputs, exits and native execution traces. Those process tests overlap this matrix and are not added to the assertion count.
- The instrumented matrix was rebuilt and run twice: 19/19 complete native fixture passes and 769/769 distinct observed assertion expressions each time. Final committed runner independently audited all raw logs; all outputs, completion records, exits and native traces agreed.
- 3,767 assertion evaluations including repeated loop/thread executions; these are **not** extra test cases. Zero failed distinct assertions and zero observed assertions from incomplete fixtures. Unexecuted conditional paths (e.g. the optional symlink checks requiring OS support) are not counted.

| Existing fixture | Observed source callsites | Native result |
|---|---:|---|
| `atomics` | 91 | PASS |
| `signal_self` | 19 | PASS |
| `local_socket` | 17 | PASS |
| `pages` | 82 | PASS |
| `memory` | 40 | PASS |
| `runtime` | 23 | PASS |
| `foundation` | 47 | PASS |
| `foundation2` | 56 | PASS |
| `regex` | 15 | PASS |
| `invocations` | 19 | PASS |
| `exceptions` | 11 | PASS |
| `ports` | 189 | PASS |
| `zones` | 44 | PASS |
| `cf` | 87 | PASS |
| `bundle` | 32 | PASS |
| `runloop` | 21 | PASS |
| `power` | 16 | PASS |
| `power_events` | 14 | PASS |
| `machport` | 17 | PASS |

The global 769 figure is deduplicated by source file and normalized assertion expression; the per-fixture callsite counts can overlap or have repeated expressions and must not be summed as distinct cases.

This is a repeatable instrumentation and evidence layer for existing regression tests, not 769 newly written programs or a comprehensive application compatibility claim. The local synchronous signal test explicitly observes the cross-thread `ENOTSUP` boundary; full asynchronous delivery and masks remain unsupported. No GUI/AppKit, installer, Electron or VS Code runtime support, external services, actual device sleep/wake, full CI, or cross-process Mach delivery is established by this run.

Sanitized, machine-readable summary: `NATIVE-REFERENCE-RESULT.json`. The original local stdout/stderr and scratch data are deliberately not included in Git.
