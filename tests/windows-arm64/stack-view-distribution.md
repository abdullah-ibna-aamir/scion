# NSStackView equal and proportional distribution

Detached model-only views with explicit intrinsic sizes. Apple's documented equal distribution keeps stacking-axis sizes equal; proportional distribution allocates that axis according to intrinsic sizes; spacing is minimum inter-view separation and edge insets are inside padding:
- https://developer.apple.com/documentation/appkit/nsstackview/distribution-swift.enum
- https://developer.apple.com/documentation/appkit/nsstackview/distribution-swift.property
- https://developer.apple.com/documentation/appkit/nsstackview/spacing
- https://developer.apple.com/documentation/appkit/nsstackview/edgeinsets

Before: equal distribution added the same extra amount to unequal preferred sizes, leaving them unequal. Proportional distribution did not divide the available axis at all. Synthesized setters for distribution, ordinary spacing, cross-axis alignment, edge insets, and hidden participation failed to invalidate a completed layout. After: subtract gaps and insets, then allocate equal or proportional axis extents with a zero-natural-total equal fallback; fit equal stacks to the largest preferred size per child; mark relevant property changes as needing layout; retain existing other distribution behaviors. Negative remaining budget is clamped to zero child size.

Native guest program `stack-view-distribution.m`: build with the repo's normal AppKit fixture flags, manual reference counting, expected exit 0 and marker `STACK VIEW DISTRIBUTION OK`. Guest checks explicit measured frames, equal and proportional fitting sizes, horizontal/vertical transitions, dynamic settings and visibility participation, and empty/single-view cases. The same source built as C on host (`cc -x c -std=c11 -Wall -Wextra -Werror -O2 tests/windows-arm64/stack-view-distribution.m -lm`) tests tabulated expected results against the exact scalar size helper; host marker `STACK DISTRIBUTION HOST OK`. No AppKit guest execution implied by C host passage.

Limits: this is the existing simple frame-based stack layout, not the full Auto Layout priority system or physical hidden-view detachment; preferred sizes use the existing fitting-size path (intrinsic sizes of ordinary unconstrained children), and impossible gap budgets can overflow the parent while never producing negative child extents. No actual windows, app, input, native launch, or renderer.
