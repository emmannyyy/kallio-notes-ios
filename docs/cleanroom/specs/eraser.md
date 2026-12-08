# Behaviour spec: eraser geometry (unit `eraser`)

Approved by the review gate (Lead E), 2026-12-08. 58 acceptance tests.

## 1. Purpose and scope

The geometry behind the two eraser modes. The eraser is an axis-aligned square that follows the pen; each eraser sample
is applied on its own. The unit answers four questions about one stroke:

1. **Point box:** what is the bounding box of the stroke's points?
2. **Whole-stroke test:** does the eraser square touch this stroke? (Used to delete whole strokes. Other app features
   also use it as a "does this point touch this stroke" test.)
3. **Standard erase:** which part of the stroke does the eraser cut out? The answer is one of *untouched*,
   *fully removed*, or an ordered list of remaining pieces (each a new stroke).
4. **Point-walk counter:** a diagnostic count of how often questions 2 and 3 actually had to read a stroke's points.
   A performance test relies on it. It exists in release builds too.

## 2. Data

- A `Stroke` is an ordered list of `StrokePoint`s. The centre line is the polyline through them, in order.
  x, y are in page points; y grows downwards.
- `StrokePoint.z` is the width at that point, or `-1` meaning "no width".
- `Stroke.width` is the stroke's nominal width. `Stroke.cap` is a `CapStyle` (`round`, `butt`, `square`).
- Other `Stroke` fields: `tool`, `color`, `fill`, `dashes`, `fn`, `ts`, `kshape`, and the cached `bounds`.
  A `Stroke` is immutable; the unit never changes its input.
- Eraser input: centre E = (x, y) and a half-size h. The eraser square has side 2h.

## 3. Compatibility numbers

| Quantity | Value |
|---|---|
| Padding factor k, round cap | 0.4 |
| Padding factor k, butt cap | 0.01 |
| Padding factor k, square cap | 0.5 |
| Outer-square half-size H (standard erase) | h + k × `Stroke.width` (nominal width, never the per-point widths) |
| A stroke counts as closed | 3 or more points and first-to-last distance **strictly less than** 0.3 pt |
| Width of the last point of every piece | -1 |
| Whole-stroke test: shortest segment that can be hit between its ends | length ≥ h (and > 0 when h = 0) |
| Whole-stroke test: max perpendicular distance from E to the segment's line | h (inclusive) |
| Whole-stroke test: max distance from E to the segment's midpoint | L/2 + √2·h + 0.1 (inclusive), L = segment length |
| Whole-stroke test: early-reject margin around the point box | 2.5·h + 0.2 |

## 4. Required results

### 4.1 Point box

The smallest axis-aligned box (min x, min y, max x, max y) holding all point positions. Widths do not enlarge it.
A stroke with no points has no box.

### 4.2 Point-walk counter

Each call of the whole-stroke test or of the standard erase adds exactly **1** if it gets past its box check, and
**0** if the box check rejects the stroke. A rejected call must not read the stroke's points (the stroke already has
its box cached, so rejection is constant time). A stroke with no points is always rejected.

- Standard erase rejects when the point box and the closed outer square (half-size H) do not overlap. Touching counts
  as overlapping.
- Whole-stroke test rejects when E lies outside the point box enlarged on all four sides by 2.5·h + 0.2. A point on the
  enlarged box's edge is not rejected.

A rejected standard erase answers *untouched*; a rejected whole-stroke test answers *no*.

### 4.3 Whole-stroke test

Answers **yes** when at least one of these holds, otherwise **no**:

- some point of the stroke lies in the closed eraser square (|px − x| ≤ h and |py − y| ≤ h); or
- some segment between consecutive points, of length L ≥ h and L > 0, satisfies **both**: the perpendicular distance
  from E to the infinite line through the segment is ≤ h, **and** the distance from E to the segment's midpoint is
  ≤ L/2 + √2·h + 0.1.

This is deliberately not an exact square-against-segment test, and users' behaviour depends on it as it is:

- a long segment is hit slightly past its ends (on its own line, up to √2·h + 0.1 beyond an end);
- a slanted segment that only clips a corner of the square, with line distance greater than h, is **not** hit;
- a segment shorter than h is hit only through its end points.

Stroke width, cap and closedness play no part. (Callers that want the width to count enlarge h themselves.)
A one-point stroke is hit only if that point is in the square.

### 4.4 Standard erase: what is removed

Two closed squares centred on E: the **inner square** I (half-size h) and the **outer square** O (half-size H).

**Passes.** Cut the centre line at the boundary of O. A *pass* is a maximal stretch, connected along the stroke, that
lies in O. A single touch of O's boundary from outside (a corner, or a vertex touching a side and turning back) is not
a pass. A stroke may make several passes; each is judged on its own.

**A pass is removed entirely (from where it enters O to where it leaves O, or to the stroke's end) if it "reaches" I.
Otherwise it is left completely alone.** Brushing through the padding between I and O removes nothing.

A pass reaches I when any of the following holds:

1. it contains a point strictly inside I; or
2. it has a vertex on a side of I (not a corner) at which the arriving segment would continue into I's interior
   (a V whose tip just touches a side counts, as does a stroke ending on a side it arrived at head-on); or
3. it contains the stroke's first point and that point is in the closed square I; or
4. **end rule:** it contains the stroke's first or last point, that end point is in O, and the straight line of the
   end segment, extended outward beyond the end point (away from the rest of that segment), passes through the interior
   of I. So a stroke that starts or stops in the padding, "aimed" from or towards the eraser's core, loses that end.
   An end segment of zero length (repeated end point) has no direction, so the rule does not apply to that end.

These do **not** reach I: a segment running parallel along a side of I; a segment passing exactly through one corner of
I without entering it.

Consequences worth keeping in mind:

- Once a pass reaches I, all of it goes, including long wanderings inside the padding.
- A straight stroke crossing the eraser loses exactly the interval between the two places where it crosses O's boundary
  (for a horizontal line through E: x − H to x + H).
- The part of the stroke outside O is never removed.

**Single-point strokes** have no centre line: *fully removed* if the point is in the closed square I, else *untouched*
(a point in the padding only is untouched). A stroke whose points are all identical behaves the same way.

**Result.** If no pass reaches I: **untouched** (distinct from "one piece equal to the original"). If nothing of the
centre line is left: **fully removed**. Otherwise: **pieces**.

### 4.5 Standard erase: the pieces

Pieces are the maximal stretches of the centre line that remain, listed in stroke order (closed strokes: see below).
Each piece is a polyline:

- first point: the position where the piece begins (a cut position on O's boundary, or the original first point);
- then every original point lying between its two ends, copied unchanged (x, y, z);
- last point: the position where the piece ends (a cut position, or the original last point).

Cut positions are exact linear interpolations on the original segment.

Widths:

- the piece's **first** point takes the z of the original point that starts the segment on which it lies (no
  interpolation of width; that original point may itself have been erased). A piece that begins at the original first
  point therefore keeps the original z there;
- interior points keep their z;
- the piece's **last** point always has z = -1, even if it is the original last point and had a width.

If a cut falls exactly on an original point, a piece may or may not contain that position twice in a row (a zero-length
segment); both are acceptable. Zero-length leftover slivers that arise only from rounding may be dropped or kept.

**Style.** Every piece has the original's `tool`, `color`, `width`, `fill`, `cap`, `dashes`, `fn` and `ts`. The shape
hint `kshape` is **not** carried over (pieces have none), because a cut shape is no longer that shape.

### 4.6 Closed strokes

For a closed stroke (3 or more points, first and last closer than 0.3 pt): when the cut leaves material at **both** the
start and the end of the point list, those two remainders are **one piece** that runs across the seam:

- it begins at the cut position of the final remainder, runs through the remaining original points up to the
  second-to-last one, continues with the original **first** point and onwards, and ends at the cut position of the
  leading remainder;
- the original last point (the near-duplicate of the first) is left out;
- widths follow the rules of 4.5 (first point from the point starting its segment, last point -1);
- this joined piece comes **first** in the list; any other pieces follow in stroke order.

So one cut through a closed outline yields one open piece, and two separate cuts yield two. If the eraser removes the
start or the end of the point list (e.g. it sits on the seam), there is nothing to join and the ordinary rules apply
(the original last point is then kept if it survives).

### 4.7 Boundary coincidences (fall back to "untouched")

When points of the stroke lie **exactly** on the boundary of O in a way that makes it ambiguous where a pass begins or
ends (for example a stroke that starts exactly on O's side heading outwards and returns later, or one that touches O
from outside with a vertex and crosses the eraser later), the result may be either the geometrically correct cut of 4.4
or **untouched**. The unit must prefer *untouched* over any result it cannot make consistent: every removed stretch
must lie inside O, and it must never crash or emit a malformed piece. The deterministic boundary cases are listed in
the tests.

## 5. Edge cases

| Input | Standard erase | Whole-stroke test |
|---|---|---|
| No points | untouched, not counted | no, not counted |
| One point | removed if in I, else untouched | yes if in square |
| Two identical points | same as one point | yes if in square |
| Repeated points mid-stroke | no special effect | no special effect |
| h = 0 | a stroke merely crossing E is untouched | yes if E is on the stroke (within the end allowance of 0.1) |
| h < 0 | untouched | no |
| width = 0 | O equals I; cuts at distance h | width ignored |
| width < 0 | invalid input; must not crash (result unspecified) | width ignored |
| width huge | O is huge; same rules | width ignored |
| NaN x, y or h | untouched | no |
| NaN width | untouched | width ignored |
| Infinite h | untouched | yes (any finite point is inside) |
| NaN point coordinate | must not crash; never emit a piece cut at a NaN position | must not crash |
| Very long segments (±10⁷) | normal cut | normal |

For non-finite inputs the counter value is unspecified.

## 6. Acceptance tests

Tolerance 0.01 pt on coordinates, widths exact unless said otherwise. **Defaults:** `pen`, width 2, cap `round`, all
z = -1, eraser E = (50, 0), h = 5 (so H = 5.8). **L** = the stroke (0,0) → (100,0). "A ‖ B" means two pieces, in that
order. Points are written (x,y) or (x,y,z).

### Box and counter

1. Points (3,-2,9), (-1,7), (5,0), width 50 → box x −1…5, y −2…7. Empty stroke → no box.
2. L, E (50,40): standard untouched, whole no, counter +0 for each.
3. Vertical (56,−10)→(56,10): standard untouched, counter +0. Vertical (55.8,−10)→(55.8,10): untouched, counter +1.
4. L, whole test: E (50,12.7) → no, counter +1; E (50,12.71) → no, counter +0.
5. 5 000 two-point strokes inside (0,0)…(600,300), one standard and one whole call each at E (20000,20000):
   counter stays 0. L at the default eraser: each call adds exactly 1.

### Whole-stroke test

6. L: E (50,0) yes; (50,5) yes; (50,5.01) no; (50,30) no; (50,6) with width 2 no (width ignored).
7. L, past the end: E (107,0) yes; (107.2,0) no; (−7.1,0) yes; (−7.2,0) no; (105.3,5) yes.
8. (100,100)→(200,100), E (203,101): yes.
9. Slanted: (40,16)→(70,−14), E (50,0): yes (line distance 4.24). (40,17.5)→(70,−12.5): no, although it crosses the
   square (line distance 5.30). (42,0)→(50,8): no.
10. Short segments, E (51,0): (40,0)→(45,0) (length = h) yes; (40.1,0)→(45,0) (length < h) no.
11. One point (53,3) yes; (56,0) no. (0,50),(0,0),(100,0) with E (50,2) yes (later segment). Open outline
    (0,0),(100,0),(100,80),(0,80) with E (0,40): no (no implied closing segment).
12. L with h = 0: E (50,0) yes; (50,0.001) no; (100.09,0) yes; (100.11,0) no.

### Standard erase: basic cuts and padding

13. L → (0,0)(44.2,0) ‖ (55.8,0)(100,0), all z −1.
14. L, cap butt → cut ends x = 44.98 and 55.02. Cap square → 44 and 56.
15. L, width 10, h 3: round → 43 and 57; square → 42 and 58.
16. L, width 0 → 45 and 55.
17. (0,−50)→(100,50) → first ends (44.2,−5.8), second starts (55.8,5.8).
18. (10,20)→(90,80), width 3, E (50,50), h 4 → ends (44.8,46.1), starts (55.2,53.9).
19. (0,0),(52,0),(52,100) → (0,0)(44.2,0) ‖ (52,5.8)(52,100).
20. (40,20),(50,4),(60,20) → ends (48.875,5.8) ‖ starts (51.125,5.8). Tip exactly on I's side, (40,20),(50,5),(60,20):
    ends (49.47,5.8) ‖ starts (50.53,5.8). Tip in padding only, (40,20),(50,5.5),(60,20): untouched.
21. (48,0)→(52,0) → fully removed. L with width 1000 → fully removed.
22. L, E (50,40) → untouched. Horizontal at y = 5.5 → untouched. At y = 4.9 → cuts at 44.2 / 55.8. At y = 5 exactly
    (runs along I's side) → untouched (while the whole test says yes). At y = 5.8 → untouched.
23. Width 20, cap butt, horizontal at y = 5.1 (H = 5.2) → untouched.
24. Diagonals: (45.5,15)→(75.5,−15) (misses I, crosses padding corner) → untouched. (44.5,15)→(74.5,−15) →
    ends (53.7,5.8) ‖ starts (55.8,3.7) (cut although the whole test says no).
25. E (0,0), h 4, width 5 (H = 6): (−4,12)→(12,−4) (through I's corner only) → untouched; (−4,11.9)→(11.9,−4) →
    ends (1.9,6) ‖ starts (6,1.9); (−4,16)→(16,−4) (touches O's corner) → untouched.

### Several passes

26. (0,0),(100,0),(100,5.5),(0,5.5) → (0,0)(44.2,0) ‖ (55.8,0)(100,0)(100,5.5)(0,5.5). The padding-only pass stays.
27. (0,0),(100,0),(100,3),(0,3) → three pieces: (0,0)(44.2,0) ‖ (55.8,0)(100,0)(100,3)(55.8,3) ‖ (44.2,3)(0,3).
28. (40,5.5),(48,5.5),(50,0),(52,5.5),(60,5.5) → (40,5.5)(44.2,5.5) ‖ (55.8,5.5)(60,5.5) (one pass; padding parts go).
    (40,5.5),(50,5.4),(60,5.5) → untouched.
29. (0,0),(50,0),(53,5.5),(47,5.5),(44,3),(0,3) → (0,0)(44.2,0) ‖ (44.2,3.17)(44,3)(0,3).
30. (40,−20),(45,20),(50,−20),(55,20),(60,−20) → three pieces: (40,−20)(45,20)(46.775,5.8) ‖
    (48.225,−5.8)(50,−20)(51.775,−5.8) ‖ (53.225,5.8)(55,20)(60,−20).

### Stroke ends

31. (0,0)→(50,0) → one piece (0,0)(44.2,0). (50,0)→(100,0) → one piece (55.8,0)(100,0). (0,0)→(44.5,0) → piece to 44.2.
    (0,0)→(45,0) (ends on I's side) → piece to 44.2. (55,0)→(100,0) → piece from 55.8.
32. (0,0)→(44,0) (stops short of O) → untouched, counter +0.
33. Start in padding, aimed away: (55.5,0)→(100,0) → one piece (55.8,0)(100,0). Reversed point order →
    (100,0)(55.8,0). (55.4,5.4)→(100,50) → (55.8,5.8)(100,50), and its reverse likewise.
34. Start or end in padding, not aimed through I: (55.5,0)→(55.5,30) → untouched; reversed → untouched;
    (55.4,5.4),(60,1),(100,1) → untouched; (55.5,0),(55.2,0),(55.5,20) (heads towards I but turns away first) →
    untouched; (0,5.5),(55.5,5.5),(55.5,3) → untouched.
35. (55.2,0)→(55.6,0) (wholly in padding, radial) → fully removed. (55.5,−1)→(55.5,1) (tangential) → untouched.
36. Repeated end point cancels the end rule: (55.5,0),(55.5,0),(100,0) → untouched; (100,0),(55.5,0),(55.5,0) →
    untouched.

### Single and repeated points

37. E (12,14), h 3: point (12,14) removed; (15,17) (corner of I) removed; (15.5,14) untouched; (30,14) untouched with
    counter +0.
38. (50,0),(50,0) → removed. (55.5,0),(55.5,0) → untouched. (0,0),(50,0),(50,0),(100,0) → cuts at 44.2 / 55.8.

### Widths and style

39. (0,0,1.2),(50,0,1.8),(100,0,1.4) → (0,0,1.2)(44.2,0,−1) ‖ (55.8,0,1.8)(100,0,−1).
40. (0,0,1),(20,0,2),(40,0,3),(60,0,4),(80,0,5),(100,0,6) → (0,0,1)(20,0,2)(40,0,3)(44.2,0,−1) ‖
    (55.8,0,3)(60,0,4)(80,0,5)(100,0,−1). (50,0,1.5)→(100,0,2.5) → (55.8,0,1.5)(100,0,−1).
41. Highlighter, colour (1,2,3), width 2, fill 128, cap butt, dashes [6,3], fn "a.m4a", ts "42", kshape "line", on L →
    two pieces (ends 44.98, 55.02) with every listed field equal to the original except kshape, which is absent. The
    original is unchanged. Written to `.xopp` and read back, each piece has ≥ 2 points and a last z of −1.

### Closed strokes

S = (0,0),(100,0),(100,80),(0,80),(0.1,0.05). R = (0,0),(100,0),(100,80),(0,80),(0,0).

42. S, E (0,40), h 6 → **one** piece (0.06,33.2)(0,0)(100,0)(100,80)(0,80)(0.04,46.8).
43. S, E (50,0) → one piece (55.8,0)(100,0)(100,80)(0,80)(0,0)(44.2,0). S, E (3,0), h 2 → one piece
    (5.8,0)(100,0)(100,80)(0,80)(0,0)(0.2,0).
44. R, E (50,40), h 45 → two pieces in this order: (4.2,80)(0,80)(0,0)(4.2,0) ‖ (95.8,0)(100,0)(100,80)(95.8,80).
45. S, E (0,0) (on the seam) → one piece (5.8,0)(100,0)(100,80)(0,80)(0.09,5.8). R, E (50,40) → untouched.
    R, E (−5.5,40) (padding only) → untouched.
46. (0,0),(100,0),(100,80),(0,80),(g,0), E (50,80): g = 0.29 → one piece (44.2,80)(0,80)(0,0)(100,0)(100,80)(55.8,80);
    g = 0.30 and g = 0.31 → two pieces: (0,0)(100,0)(100,80)(55.8,80) ‖ (44.2,80)(0,80)(g,0).
47. (0,0,1),(100,0,2),(100,80,3),(0,80,4),(0,0,−1), E (50,80) → one piece
    (44.2,80,3)(0,80,4)(0,0,1)(100,0,2)(100,80,3)(55.8,80,−1).
48. (0,0),(100,0),(0,0), E (50,0) → (44.2,0)(0,0)(44.2,0) ‖ (55.8,0)(100,0)(55.8,0).

### Boundary coincidences (E (0,0), h 4, width 5, so H = 6)

49. (−20,6)→(20,6), (6,−20)→(6,20) and (−20,4)→(20,4) → all untouched.
50. (−8,−20),(0,−6),(8,−20) (touches O from outside, turns back) → untouched.
51. (−20,0),(−6,0),(0,0),(20,0) → (−20,0)(−6,0) ‖ (6,0)(20,0). (−20,0),(0,0),(6,0),(20,0) → same geometry (the
    second piece may repeat (6,0)).
52. (−20,0),(0,0),(0,6),(2,6),(2,0),(20,0) (runs along O's side mid-pass) → (−20,0)(−6,0) ‖ (6,0)(20,0).
53. (−20,0)→(6,0) → one piece (−20,0)(−6,0) (no sliver required at x = 6).
54. (−8,−20),(0,−6),(8,−20),(20,0),(−20,0) and (3,−6),(−6,−7),(6,7) → either untouched or the correct cut of 4.4;
    no crash, nothing outside O removed.

### Degenerate and non-finite

55. L: h = 0 → untouched; h = −1 → untouched.
56. L: x = NaN, y = NaN, h = NaN, width = NaN, h = ∞, each → untouched. Whole test: NaN x → no; NaN width → yes;
    h = ∞ → yes.
57. (0,0),(NaN,0),(100,0) and (NaN,0),(100,0) → untouched and whole test no. Width −2 on L → no crash.
58. (−10⁷,0)→(10⁷,0) → (−10⁷,0)(44.2,0) ‖ (55.8,0)(10⁷,0).

## 7. Out of scope

- Which strokes or layers are offered to the eraser, the order they are processed, the "highlighter only" filter, and
  the rule that new pieces are not erased again until the next sample.
- Document edits, undo/redo, XML writing, repainting.
- Study-tape and scribble-to-delete policies (they only call the whole-stroke test with an enlarged h).
- Text, images and other non-stroke elements.
- Interpolating eraser positions between samples; the eraser cursor.
- Using per-point widths to decide what is touched.
