# Paragraph line-spacing settings and frame geometry
The ordinary CTParagraphStyle minimum, maximum and adjustment CGFloat settings
are separate immutable values, rather than aliases of deprecated lineSpacing.
An unset maximum is unbounded in this model. Explicit limits clamp the sum of
leading, legacy line spacing and adjustment within a paragraph; a paragraph
break instead adds paragraphSpacing and the next paragraph's spacingBefore.
Tests compare baseline differences at a fixed font and width, preserving line
counts. Explicit zero maximum, negative adjustment, min/max binding, copies,
typed output and paragraph boundaries are exercised. Mixed writing direction
and platform-specific natural font leading parity are not claimed.
Host helper results are not guest execution. Expected guest exit 0 and marker
CT PARAGRAPH SPACING MODEL OK.
