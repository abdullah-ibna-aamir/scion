# Independent dashed path geometry
[Apple C reference](https://developer.apple.com/documentation/coregraphics/cgpathcreatecopybydashingpath).
Guest tests phased line runs, unchanged original, independent lifetime, translated copy, solid transformed copy, connected/multiple/closed subpaths and synthetic bitmap parity. Optional transform follows the C-reference wording (convert then transform); nontranslation transform ordering needs native parity checks because Swift/C descriptions differ. Curves remain flattened software approximations; microscopic and zero-length cap edge cases not claimed.
Expected exit 0: `PASS cg-path-dashed-copy: independent dashed geometry, phase, translation, solid-copy and drawing parity`.
