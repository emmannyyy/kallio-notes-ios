# line-styles-web

`doc.xml` is one uncompressed notebook written by the Kallio Notes web app's own writer (web PR #32),
not by hand.

It holds one A4 page with one layer of eight wavy horizontal strokes, one under the other:

1. a solid pen stroke,
2. the named styles dotted, dashed and dash-dot,
3. wider dotted and dash-dot pen strokes, whose patterns scale with the width and are stored as `cust:` values,
4. a dashed pressure (fountain) stroke,
5. a dotted highlighter stroke.

`StrokeStyleTests.testWebFileRoundTripsByteIdentically` checks that the iPad app reads it, writes it
back byte for byte, and produces the same stroke XML from the same inputs.

The file is frozen test data. It is not regenerated.
