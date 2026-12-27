# Ordinary line justification
Apple's CTLineCreateJustifiedLine supports the interpolation from the original
to the requested width, including negative justification and no-op factors.
This fixture exercises positive expansion, limited compression, partial and
clamped factor, immutable source, actual run advances/positions across mixed
attributes, string indices, retained trailing space and actual bundled ink bounds.
The deterministic horizontal interword model uses ASCII spaces. Explicit
internal tabs, insufficient gaps and over-compression return NULL; advanced
script-specific justification is not claimed.
Host tests measure the shared pure calculation, not guest execution.
Expected guest exit 0 and marker CT JUSTIFIED LINE OK.
