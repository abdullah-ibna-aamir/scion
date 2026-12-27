# NSImageView image alignment

[Apple's imageAlignment property](https://developer.apple.com/documentation/appkit/nsimageview/imagealignment)
supports nine centre/edge/corner modes and defaults to centered.
[Image scaling](https://developer.apple.com/documentation/appkit/nsimagescaling)
supports four fit modes. Previously Scion's image view always centered its
image and did not expose the alignment property. The new destination
geometry respects alignment in both flipped and unflipped bounds, retaining
the four existing scale modes and normal compositor clipping for oversized
unscaled images. Setting alignment invalidates display; it does not change the
frame or scaling mode.

The host fixture exercises 364 placements using the production geometry
helper and independent tabulated expected sizes and anchors (all alignment,
scale, flip combinations; large and small images; nonzero/fractional origins;
empty geometry). The guest fixture additionally checks public property
defaults and round-trip display invalidation on a detached NSImageView.
Expected guest exit 0 and marker `IMAGE VIEW ALIGNMENT OK`.

This does not implement NSImageCell drawing/alignment, image frame styles,
pixel-level rounding parity, or animated/editable image interactions. No
window or target application is needed; guest/native execution unverified.
