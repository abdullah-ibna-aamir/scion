# CoreGraphics transformed hit-test point

[CGPathContainsPoint](https://developer.apple.com/documentation/coregraphics/cgpathcontainspoint.md)
specifies applying the supplied transform to the point before containment
testing. Previously Scion transformed the path instead, reversing translation
and scale hit-testing. The repair leaves the path in its original coordinate
system and maps the query. Regression assertions cover translation, scaling,
shear, reflection, a constant/singular transform, unchanged source path,
nested winding/even-odd regions and a curved interior. Non-finite queries
return false. Exact boundary and curve-flattening parity are outside this
repair. No display or app is launched. Expected exit 0 and marker:
`PASS cg-path-point-transform: transformed query, winding rules, singular affine and unchanged path`.
