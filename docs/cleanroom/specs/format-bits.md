# Spec: `.xopp` writer details (unit `format-bits`)

Approved by the review gate (Lead E), 2026-12-08. 51 acceptance tests.

## 1. Purpose and scope

Four pieces of the `.xopp` writer, used when the app writes a **new or changed** element (unchanged elements keep
their original XML and never come here):

1. the value of a stroke's `style` attribute from its dash pattern;
2. two yes/no classifications of a `Matrix`;
3. the XML node for a text box;
4. the XML node for an image or LaTeX image (`teximage`) box.

These are file-format facts: files must open in desktop Xournal++ (1.2 and 1.3) and read back identically here.

## 2. Data

- Dash pattern: a list of lengths in page points (on, off, on, off, …). Empty = solid.
- `Matrix` (xx, yx, xy, yy, x, y): maps local (u, v) to page (`xx·u + xy·v + x`, `yx·u + yy·v + y`). `apply` does this.
- `TextBox`: kind (`text` or `link`), font, size, color, matrix, text, optional wrap, align (`left`/`center`/`right`),
  justify, optional url, optional fn, optional ts.
- `ImageBox`: kind (`image` or `teximage`), optional matrix, optional `LegacyFrame` (left, top, right, bottom,
  optional naturalWidth, optional naturalHeight), payload (an ordered list of `XmlText` nodes holding base64), optional
  latex source, optional attachment path.
- Output: `XmlElement` with ordered `XmlAttr`s and children; or a string.

Helpers already available: `formatXoppNumber` (every number below is written with it: 8 significant digits, `%.8g`
style; zero, negative zero and non-finite values become `0`), `formatXoppColor`, `formatMatrix` (writes
`xx yx xy yy x y`, space separated), `imagePixelSize`, `aabbOf`, `apply`.

## 3. Dash pattern → `style` value

| Pattern | Result |
|---|---|
| empty | no value (the stroke gets no `style` attribute) |
| exactly `6, 3` | `dash` |
| exactly `6, 3, 0.5, 3` | `dashdot` |
| exactly `0.5, 3` | `dot` |
| anything else | `cust: ` followed by every length with **exactly two decimals**, separated by single spaces |

- "Exactly" means the same count and every number exactly equal: no tolerance. `6.0000001, 3` is custom (and prints
  as `cust: 6.00 3.00`).
- The custom form is `cust:`, one space, then the numbers; no trailing space. The decimal separator is always `.`
  (independent of the device's locale). No thousands separators, no exponent notation.
- Rounding is that of C's `%.2f` on the double value (so `0.125` → `0.12`, `2.675` → `2.67`).
- Values are not validated or clamped: zeros, negatives and non-finite values print as `%.2f` prints them
  (`0.00`, `-0.00`, `-1.00`, `nan`, `inf`). A single-element or odd-length pattern is written as it is.

## 4. Matrix classifications

Tolerance **ε = 1e-8**; "≈" means the absolute difference is **strictly less than** ε.

- **Uniform positive scale** (translation allowed): `yx ≈ 0`, `xy ≈ 0`, `xx ≈ yy`, and `xx > 0`.
- **Positive per-axis scale** (translation allowed): `yx ≈ 0`, `xy ≈ 0`, `xx > 0`, and `yy > 0`.

The sign tests are exact (no tolerance). Translation (x, y) is not looked at. A NaN in xx, yx, xy or yy makes both
checks false. So rotations, shears, mirrors, 180° turns and zero scale fail both; unequal positive scales pass only
the second.

## 5. Text node

A box of kind `link` is written by the app's separate link writer, which is not part of this unit; pass such boxes to
it unchanged. Everything below is for kind `text`.

Element name `text`. Exactly one child: a text node holding the box's string unchanged (present even when the string
is empty). XML escaping is done by the serializer, not here.

Attributes, **in this order** (rows marked "only if" are otherwise omitted):

| # | Name | Value when the matrix is a uniform positive scale (§4) | Value otherwise |
|---|---|---|---|
| 1 | `font` | font, verbatim | same |
| 2 | `size` | `xx × size` | `size` (unscaled) |
| 3 | `x` | matrix x | matrix x |
| 4 | `y` | matrix y | matrix y |
| 5 | `matrix` | **omitted** | `formatMatrix(matrix)` |
| 6 | `color` | `formatXoppColor` of the box colour with alpha **255** (the box's own alpha is ignored) | same |
| 7 | `wrap` | only if wrap is present (also when 0 or negative) | same |
| 8 | `align` | only if not left: `center` or `right` | same |
| 9 | `justify` | only if justify is on: `true` | same |
| 10 | `ts` | only if present (also when empty), verbatim | same |
| 11 | `fn` | only if present (also when empty), verbatim | same |

Why both forms carry `x`/`y`: Xournal++ 1.3 reads `matrix`, and 1.2 needs `x`/`y` or it fails to open the file.
A url on a `text`-kind box is not written.

## 6. Image and teximage node

Element name = the kind: `image` or `teximage`.

### 6.1 Attributes, in order

1. `text` — **teximage only**, always present: the latex source, or the empty string when there is none. Never written
   for `image`, even if a latex string is set.
2. Geometry, as below.

Definitions: the **stored natural size** exists when the legacy frame exists and has **both** naturalWidth and
naturalHeight (whatever their values). A size is **positive** when both numbers are `> 0` (NaN is not).

The group "frame attributes" is, in order: `left`, `top`, `right`, `bottom`, then `natural_size` (written as
`w h`, one space).

| Situation | Geometry written |
|---|---|
| **A.** Matrix present, it is a positive per-axis scale (§4), and a positive stored natural size (w, h) exists | frame attributes with left = x, top = y, right = x + xx·w, bottom = y + yy·h, natural_size = w h. **No `matrix` attribute.** The legacy frame's own left/top/right/bottom are ignored. |
| **B.** Matrix present, any other case | First, a size F: the stored natural size if it exists, otherwise `imagePixelSize(box)` (which reads PNG/JPEG headers from the payload). If F exists and is positive: frame attributes where left/top/right/bottom are the axis-aligned bounding box of the matrix applied to the corners of the rectangle (0, 0)–(F.w, F.h), and natural_size = F. Then, **always**, `matrix` = `formatMatrix(matrix)`, last. |
| **C.** No matrix, legacy frame present | `left`, `top`, `right`, `bottom` copied from the legacy frame as they are (not sorted or normalised); `natural_size` only if a positive stored natural size exists. |
| **D.** Neither | no geometry attributes. |

Consequences worth keeping:

- A positive-scale matrix **without** a stored natural size is case B: if the payload yields a size, the node has both
  the frame attributes and `matrix`.
- A stored natural size that exists but is not positive (e.g. 0 × 5) in case B suppresses the frame: the payload is
  **not** consulted, and only `matrix` is written.
- A legacy frame with only one of naturalWidth / naturalHeight has no stored natural size.
- A rotated, sheared or mirrored image carries the bounding-box frame so that Xournal++ 1.2 can still open the file,
  and `matrix` so that 1.3 places it exactly.

### 6.2 Children, in order

1. The payload: a copy of each of the payload's text nodes, in order, content unchanged (white space included). If the
   payload has no text node, one empty text node.
2. Only if an attachment path is present: an element `attachment` with the single attribute `path` = that path.

The copies must be new `XmlText` objects. A payload node that is still backed by a byte range of the source file must
stay that way, both in the original and in the copy: do not read it into a `String` (payloads can be many megabytes).
`XmlText` already offers a copy that behaves like this. Do not join several nodes into one string. The input box and
its nodes are not modified.

## 7. Edge cases

- Non-finite numbers in matrix, size, wrap or frame print as `0` (through `formatXoppNumber`); the classifications of
  §4 still apply to the raw values.
- Empty text, empty latex, empty payload: see the rules above; the node is still produced.
- No input may crash or throw.

## 8. Acceptance tests

Matrices are written `[xx yx xy yy x y]`. Colour "red" is `Rgba(255,0,0)`. Unless stated, text boxes are font `Sans`,
size 12, red, text `A`, no wrap, align left, justify off, no url/fn/ts; image payload is the single string `QQ==`.
Expected XML is the exact output of the app's element serializer (`\n` below is a real newline). All values were
measured on the current app.

### Dash patterns

1. `[]` → no value.
2. `[6,3]` → `dash`; `[0.5,3]` → `dot`; `[6,3,0.5,3]` → `dashdot`.
3. `[3,6]` → `cust: 3.00 6.00`; `[6,3,0.5]` → `cust: 6.00 3.00 0.50`.
4. `[6.0000001,3]` → `cust: 6.00 3.00`.
5. `[3]` → `cust: 3.00`; `[6,3,6,3]` → `cust: 6.00 3.00 6.00 3.00`; `[0.5,3,0.5,3]` → `cust: 0.50 3.00 0.50 3.00`.
6. `[1.5,2.25]` → `cust: 1.50 2.25`; `[0.5,4.52]` → `cust: 0.50 4.52`.
7. `[0.125,2.675]` → `cust: 0.12 2.67`.
8. `[0,0]` → `cust: 0.00 0.00`; `[-0.0,-1]` → `cust: -0.00 -1.00`.
9. `[1000000.126, 1e-9]` → `cust: 1000000.13 0.00`; `[NaN, +∞]` → `cust: nan inf`.

### Matrix classifications (uniform, per-axis)

10. identity, `[2 0 0 2 0 0]`, `[1e-12 0 0 1e-12 0 0]`, `[1 0 0 1 NaN ∞]` → (true, true).
11. `[2 0 0 3 0 0]` → (false, true).
12. `[-1 0 0 -1 0 0]`, `[0 0 0 0 0 0]`, `[-1 0 0 1 0 0]`, `[1 0 0 -1 0 0]`, `[1 0 0.5 1 0 0]`, `[NaN 0 0 1 0 0]`
    → (false, false).
13. `[1 5e-9 -5e-9 1 0 0]` → (true, true).
14. yx = 2e-8, yx = 1e-8 (exactly ε), or xy = −2e-8, otherwise identity → (false, false).
15. yy = 1 + 5e-9 → (true, true); yy = 1 + 2e-8 → (false, true).

### Text nodes

16. `[1 0 0 1 10 20.5]`, text `Hello\nthere & co <b>` →
    `<text font="Sans" size="12" x="10" y="20.5" color="#ff0000ff">Hello\nthere &amp; co &lt;b&gt;</text>`
17. `[2 0 0 2 3 4]` → `<text font="Sans" size="24" x="3" y="4" color="#ff0000ff">A</text>`
18. `[2 0 0 3 3 4]` → `<text font="Sans" size="12" x="3" y="4" matrix="2 0 0 3 3 4" color="#ff0000ff">A</text>`
19. `[0 1 -1 0 5 6]`, wrap 40, align center, justify on, fn `a.mp3`, ts `9` →
    `<text font="Sans" size="12" x="5" y="6" matrix="0 1 -1 0 5 6" color="#ff0000ff" wrap="40" align="center" justify="true" ts="9" fn="a.mp3">A</text>`
20. Mirrored `[-1 0 0 1 100 50]` →
    `<text font="Sans" size="12" x="100" y="50" matrix="-1 0 0 1 100 50" color="#ff0000ff">A</text>`
21. 180° with scale `[-2 0 0 -2 1 1]` → `size="12"`, `x="1"`, `y="1"`, `matrix="-2 0 0 -2 1 1"`.
22. Shear `[1 0 0.5 1 0 0]` → `matrix="1 0 0.5 1 0 0"`, `x="0"`, `y="0"`.
23. identity, size 14.166666666, colour (1,171,3, alpha 10), wrap 0, align right, fn `""`, ts `""` →
    `<text font="Sans" size="14.166667" x="0" y="0" color="#01ab03ff" wrap="0" align="right" ts="" fn="">A</text>`
24. `[1 0 0 1 -0.0 110.222815]`, empty text, url `https://x` →
    `<text font="Sans" size="12" x="0" y="110.22281" color="#ff0000ff"></text>`
25. `[1.5 0 0 1.5 0.3333333333333333 123456789.5]`, size 11, wrap 100.123456789 →
    `<text font="Sans" size="16.5" x="0.33333333" y="1.2345679e+08" color="#ff0000ff" wrap="100.12346">A</text>`
26. `[1.000000005 5e-9 0 1 2 3]` (inside tolerance) → `<text font="Sans" size="12" x="2" y="3" color="#ff0000ff">A</text>`
27. identity, wrap −5 → `... color="#ff0000ff" wrap="-5">A</text>` with `size="12" x="0" y="0"`.

### Image and teximage nodes

Notation: frame(l,t,r,b,w,h) = legacy frame with natural size; frame(l,t,r,b) without.
`P` = `iVBORw0KGgoAAAANSUhEUgAAAB4AAAAUCAYAAAA=` (a PNG header, 30 × 20 pixels);
`J` = `/9j/wAARCAAZACMDASIAAhEBAxEB` (a JPEG header, 35 × 25 pixels).
`PS` = `[2 0 0 3 1 4]`; `ROT` = `[0 1 -1 0 40 40]`.

28. image, PS, frame(9,9,9,9,10,5) →
    `<image left="1" top="4" right="21" bottom="19" natural_size="10 5">QQ==</image>`
29. image, `[0.5 0 0 0.25 0.1 0.2]`, frame(0,0,0,0,3,7) →
    `<image left="0.1" top="0.2" right="1.6" bottom="1.95" natural_size="3 7">QQ==</image>`
30. image, ROT, frame(0,0,0,0,8,6) →
    `<image left="34" top="40" right="40" bottom="48" natural_size="8 6" matrix="0 1 -1 0 40 40">QQ==</image>`
31. image, ROT, no frame → `<image matrix="0 1 -1 0 40 40">QQ==</image>`
32. image, ROT, no frame, payload P → `<image left="20" top="40" right="40" bottom="70" natural_size="30 20"
    matrix="0 1 -1 0 40 40">P</image>` (one line, P spelled out). With J: `left="15" top="40" right="40" bottom="75"
    natural_size="35 25"`.
33. image, PS, no frame, payload P → `left="1" top="4" right="61" bottom="64" natural_size="30 20"
    matrix="2 0 0 3 1 4"`. With payload `QQ==`: only `matrix="2 0 0 3 1 4"`.
34. image, mirrored `[-1 0 0 1 100 10]`, frame(0,0,0,0,20,10) → `<image left="80" top="10" right="100" bottom="20"
    natural_size="20 10" matrix="-1 0 0 1 100 10">QQ==</image>`
35. image, sheared `[1 0 0.5 1 0 0]`, frame(0,0,0,0,20,10) → `left="0" top="0" right="25" bottom="10"
    natural_size="20 10" matrix="1 0 0.5 1 0 0"`.
36. image, 45° `[0.7071067811865476 0.7071067811865476 -0.7071067811865476 0.7071067811865476 100 100]`,
    frame(0,0,0,0,10,10) → `left="92.928932" top="100" right="107.07107" bottom="114.14214" natural_size="10 10"
    matrix="0.70710678 0.70710678 -0.70710678 0.70710678 100 100"`.
37. image, PS, payload P, stored size 0 × 5, or NaN × 5 → only `matrix="2 0 0 3 1 4"`. Same for ROT with stored size
    −4 × 5 → only `matrix`.
38. image, PS, payload P, naturalWidth 10 and no naturalHeight → as test 33's first result (size 30 20 from P).
39. image, no matrix, frame(12,30,92,70,160,80) →
    `<image left="12" top="30" right="92" bottom="70" natural_size="160 80">QQ==</image>`
40. image, no matrix, frame(92,70,12,30) → `<image left="92" top="70" right="12" bottom="30">QQ==</image>`
41. image, no matrix, frame(1,2,3,4) with stored size 0 × 80, or with only naturalWidth 10 →
    `<image left="1" top="2" right="3" bottom="4">QQ==</image>`
42. image, no matrix, no frame, payload `QQ==` → `<image>QQ==</image>`; with no payload nodes → `<image></image>`.
43. image, frame(1,2,3,4), payload nodes `QU`, `JD`, attachment `bg.png` →
    `<image left="1" top="2" right="3" bottom="4">QUJD<attachment path="bg.png"/></image>` (two separate text
    children plus the element).
44. image, frame(1,2,3,4), no payload nodes, attachment `a&b "c".png` →
    `<image left="1" top="2" right="3" bottom="4"><attachment path="a&amp;b &quot;c&quot;.png"/></image>`
45. teximage, frame(14.5,15,44.5,33,40,16), latex `x^2\n+1 <"&` → `<teximage text="x^2&#10;+1 &lt;&quot;&amp;"
    left="14.5" top="15" right="44.5" bottom="33" natural_size="40 16">QQ==</teximage>`
46. teximage, no matrix, no frame, no latex → `<teximage text="">QQ==</teximage>`. image with latex `ignored` →
    `<image>QQ==</image>`.
47. teximage, PS, frame(0,0,0,0,10,5), latex `a` →
    `<teximage text="a" left="1" top="4" right="21" bottom="19" natural_size="10 5">QQ==</teximage>`
48. teximage, ROT, frame(0,0,0,0,8,8), latex `b`, attachment `f.pdf` → `<teximage text="b" left="32" top="40"
    right="40" bottom="48" natural_size="8 8" matrix="0 1 -1 0 40 40">QQ==<attachment path="f.pdf"/></teximage>`
49. image, ROT, no frame, payload of white space only (`"   \n "`) → `<image matrix="0 1 -1 0 40 40">` + that white
    space unchanged + `</image>`.
50. A box parsed from a file (payload still a source byte range): after writing, the original node and the child node
    are different objects and both are still source-backed.

### Round trip

51. Writing and re-reading test 19's box gives the same text, matrix, wrap, align, justify, ts and fn; test 30's node
    reads back with the same matrix and no legacy frame; test 39's with the same frame and natural size.

The package's existing `RoundTripTests` must still pass.

## 9. Out of scope

Link boxes; stroke nodes other than the `style` value; reading/parsing `.xopp`; number and colour formatting; XML
serialization and escaping; computing dash patterns for a pen width; recognising which line style a pattern is.
