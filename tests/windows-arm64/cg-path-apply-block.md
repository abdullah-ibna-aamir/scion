# CGPathApplyWithBlock

The public block variant of CGPathApply now visits each stored path
element in order, using the existing element representation and
synchronous traversal. The block does not escape; the implementation
retains the path for the duration of the application. Mutation of the
traversed path from a callback is not supported. Close elements have
zero coordinate points to inspect.

Distinct synthetic block fixture checks captured count/state, all
five path element kinds, multiple subpaths, exact coordinates including
quadratic and cubic controls, transformed copy traversal, legacy
callback agreement, unchanged original paths, and empty traversal.
Expected exit 0:
PASS cg-path-apply-block: ordered elements, captured state, transforms and empty traversal

Reference:
https://developer.apple.com/documentation/coregraphics/cgpath/applywithblock(_:)
