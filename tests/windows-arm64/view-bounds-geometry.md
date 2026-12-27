# View bounds, frame and hit testing

Scion’s AppKit compositor already scales the bounds into the view’s frame.
Its previous coordinate conversion omitted that scale while walking the view tree.
For example, if a 120-point-wide view displays a 60-unit-wide bounds rectangle
with x-origin 3, local x=13 is drawn 20 points from its frame’s left edge, not 10.
A control inside that view could receive hits at a different location than its
painted appearance.

The change brings six existing point, size and rectangle conversion selectors
and the descendant lookup in `hitTest:` into agreement for axis-aligned
views. Sizes are magnitudes and do not include an origin, drawing flip or
backing-pixel scale. Conversion between siblings stops at their shared view.
Zero-sized bounds follow the compositor's no-scale fallback; an individual
collapsed frame axis has no unique inverse and pins to its local origin.
The latter is a deterministic Scion edge policy, not a macOS compatibility claim.

## Tests

Run the scalar assertions on a host with a C11 compiler, from the repo root:

```sh
cc -std=c11 -Wall -Wextra -Werror -pedantic tests/windows-arm64/view-axis-reference.c -lm -o /tmp/scion-view-axis
/tmp/scion-view-axis
```

The guest fixture uses an unordered synthetic window (AppKit specifies that
both views belong to one window). It does not launch a real application,
present a visible window, or send operating-system input. The scenarios cover
unequal per-axis scale, bounds origins, flips, cousins, local versus window
coordinates, size direction, rectangle extents, hit/hidden behavior, and
translation precision. Success is 19 named checks, marker
`VIEW BOUNDS GEOMETRY OK`, and exit 0.

With a **fresh disposable** Windows ARM64 Scion runtime whose AppKit library is
built from this revision, the standard GUI suite includes the new guest:

```powershell
.\tests\windows-arm64\run.ps1 -Llvm <LLVM-MinGW-dir> -Scion <disposable-runtime>\scion.exe -OrdinaryGuiOnly
```

For an isolated fixture-only check, run that runtime’s `scion.exe` with the
cross-linked `view_bounds_geometry` guest executable as its only argument.
Do not overlay an existing working runtime. If applying other AppKit
patches, rebuild the merged source instead of replacing newer libraries
with a framework from this isolated test.

This does not add rotation, backing-pixel conversion, system screen mapping,
or a new public selector. It does not establish what prevents any particular
application from displaying a workbench.

References: [Apple: View Geometry](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/CocoaViewsGuide/Coordinates/Coordinates.html);
[Apple: size conversion to a view](https://developer.apple.com/documentation/appkit/nsview/convert(_:to:)-5nptx);
[Apple: changing bounds size](https://developer.apple.com/documentation/appkit/nsview/setboundssize(_:)).
