# CoreText run line-relative positions

Expected exit 0 and marker `CT RUN LINE POSITIONS OK`. Tests detached public
CoreText geometry with three distinct attribute runs: positive/negative baseline
shifts and explicit kern. It compares direct/copy position data, bounded suffix
and single-position copies, line-relative x, run-specific y, hit-testing,
caret edges, total line width, and original attributed-text snapshot after
mutation. Scion intentionally provides the direct array; Apple permits other
implementations to return NULL and use the copy API instead.

Source contract: [CTRunGetPositionsPtr](https://developer.apple.com/documentation/coretext/ctrungetpositionsptr(_:)), [CTRunGetPositions](https://developer.apple.com/documentation/coretext/ctrungetpositions(_:_:_:)).
The old model stored run-local coordinates in the direct array but recomputed
line-relative coordinates in the copy API. A single line-relative geometry array
now backs both, also used by the existing drawing, caret and hit-testing model.
This does not add shaping, bidirectional layout or real ink-bound measurement.
