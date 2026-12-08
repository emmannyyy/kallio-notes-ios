# 102 — Page codec and manifest (KallioKit)

Worktree: `/Volumes/Regular Files/Repos/kallio-qa/wt/ios-f102`, branch `kallio/102-codec`.
Spec: `/Volumes/Regular Files/Repos/kallio-qa/specs/kallio-format.md` §3, §4, §7. Read them first.
Reference implementation in Python (short, read it): `/Volumes/Regular Files/Repos/kallio-qa/specs/kallio-tools/kallio.py`
(`varint`, `zz`, `parse_fields`, `SCHEMA`, `decode`, `encode`, `q`, `stroke_xy`, `check_manifest`).

## Goal

Pure Swift value types for the manifest and page entries, a fast hand-written Protocol Buffers wire codec that
keeps unknown fields, a JSON manifest codec that keeps unknown keys, and the quantisation helpers. No file I/O, no
ZIP (card 101 does that, in the same module, in parallel), no dependency on `XoppCore`.

## Files

Create:
- `Packages/XoppKit/Sources/KallioKit/Codec/Wire.swift` — varint/zig-zag reader and writer on byte buffers.
- `Packages/XoppKit/Sources/KallioKit/Codec/PageContent.swift` — the page types and `KallioPageCodec`.
- `Packages/XoppKit/Sources/KallioKit/Codec/Quantize.swift`
- `Packages/XoppKit/Sources/KallioKit/Manifest/JSONValue.swift` — `KJSON` and its compact writer.
- `Packages/XoppKit/Sources/KallioKit/Manifest/Manifest.swift` — `KallioManifest` and friends.
- `Packages/XoppKit/Sources/KallioKit/Codec/KallioFormatError.swift`
- `Packages/XoppKit/Tests/KallioKitTests/PageCodecTests.swift`
- `Packages/XoppKit/Tests/KallioKitTests/ManifestTests.swift`

`Package.swift` already declares the `KallioKit` target and the `KallioKitTests` test target (merged before this
card). **Do not edit `Package.swift`** or the placeholder files `Sources/KallioKit/KallioKit.swift` and
`Tests/KallioKitTests/PlaceholderTests.swift`.

## API (public; exact names)

```swift
public enum KallioFormatError: Error, Equatable {
    case corruptPage(String)          // bad wire data
    case invalidManifest(String)      // breaks spec §3 (say which key / page)
}

// Quantize.swift — spec §4.2
public enum KallioQuant {
    /// v × 100 rounded half away from zero (Swift: `(v * 100).rounded()`), clamped to [-2^30, 2^30]. NaN/∞ → 0.
    public static func centi(_ v: Double) -> Int32
    /// v × 1000, same rounding and clamp.
    public static func milli(_ v: Double) -> Int32
    public static func fromCenti(_ q: Int32) -> Double   // Double(q) / 100
    public static func fromMilli(_ q: Int32) -> Double   // Double(q) / 1000
}

// PageContent.swift — mirrors the proto in spec §4. `unknown` holds the raw bytes of fields this codec
// does not know, in the order read; they are written back after the known fields.
public struct KPageContent: Equatable, Sendable {
    public var pageId: String
    public var layers: [KLayer]
    public var unknown: Data
}
public struct KLayer: Equatable, Sendable {
    public var id: UInt64; public var name: String; public var hidden: Bool
    public var elements: [KElement]; public var unknown: Data
}
public struct KElement: Equatable, Sendable {
    public var id: UInt64
    public var body: KBody
    public var unknown: Data
}
public enum KBody: Equatable, Sendable {
    case stroke(KStroke), text(KText), image(KImage), foreign(KForeign)
    case none                      // no known body field (an unknown body stays in `KElement.unknown`)
}
public struct KStroke: Equatable, Sendable {
    public var tool: UInt32            // 0 pen, 1 highlighter, 2 eraser, other values kept
    public var toolName: String
    public var color: UInt32           // 0xRRGGBBAA
    public var width: UInt32           // millipoints
    public var points: [Int32]         // ABSOLUTE centipoints x0,y0,x1,y1,… (the codec does the deltas)
    public var pressure: [Int32]?      // ABSOLUTE millipoints, n−1 values; nil = no pressure
    public var fill: UInt32?           // nil = no fill
    public var cap: UInt32             // 0 round, 1 butt, 2 square
    public var dashes: [UInt32]
    public var shape: String
    public var xoppTs: String
    public var xoppFn: String
    public var unknown: Data
}
public struct KMatrix: Equatable, Sendable { public var xx, yx, xy, yy, x, y: Double }   // identity = 1,0,0,1,0,0
public struct KText: Equatable, Sendable {
    public var text: String; public var font: String; public var size: Double; public var color: UInt32
    public var matrix: KMatrix; public var wrap: Double?; public var align: UInt32; public var justify: Bool
    public var link: Bool; public var url: String; public var xoppTs: String; public var xoppFn: String
    public var unknown: Data
}
public struct KFrame: Equatable, Sendable {
    public var left, top, right, bottom: Double; public var naturalWidth: Double?; public var naturalHeight: Double?
    public var unknown: Data
}
public struct KImage: Equatable, Sendable {
    public var asset: String; public var matrix: KMatrix?; public var frame: KFrame?
    public var latex: String?; public var xoppAttachment: String; public var unknown: Data
}
public struct KForeign: Equatable, Sendable { public var format: String; public var data: Data; public var unknown: Data }
```
Give **every** public struct in this card (including the manifest types below: `KallioManifest`, `KPageInfo`,
`KBackground`, `KBookmark`, `KThumbRef`, `KAsset`) a memberwise `public init` with defaults (`""`, `0`, `false`, `[]`, `nil`, `Data()`), and
`KMatrix.identity`. Unknown bytes inside `KMatrix` are dropped (matrix has no `unknown`; that is accepted).

```swift
public enum KallioPageCodec {
    public static func encode(_ page: KPageContent) -> Data          // canonical form, spec §4.1
    public static func decode(_ data: Data) throws -> KPageContent   // KallioFormatError.corruptPage on bad input
}
```

```swift
// JSONValue.swift
public indirect enum KJSON: Equatable, Sendable {
    case null, bool(Bool), number(Double), string(String), array([KJSON]), object([String: KJSON])
    public static func parse(_ data: Data) throws -> KJSON          // via JSONSerialization; numbers become Double
    public func serialized() -> Data                                  // compact, rules below
}

// Manifest.swift — spec §3
public struct KallioManifest: Equatable, Sendable {
    public var version: Int; public var minorVersion: Int; public var requires: [String]
    public var id: String; public var title: String; public var created: String; public var modified: String
    public var generator: String
    public var pages: [KPageInfo]
    public var assets: [String: KAsset]
    public var cover: KThumbRef?
    public var extra: [String: KJSON]          // unknown top-level keys
    public static func parse(_ data: Data) throws -> KallioManifest   // validates §3, throws invalidManifest
    public func serialized() -> Data
    public enum Compatibility: Equatable { case editable, readOnly(unknownRequires: [String]), tooNew }
    public func compatibility(supportedMajor: Int = 1, knownFeatures: Set<String> = []) -> Compatibility
}
public struct KPageInfo: Equatable, Sendable {
    public var id: String; public var width: Double; public var height: Double
    public var background: KBackground; public var etag: String
    public var bookmark: KBookmark?; public var thumb: KThumbRef?
    public var extra: [String: KJSON]
    public var entryName: String { "pages/\(id).kpage" }
}
public struct KBackground: Equatable, Sendable {
    public var type: String                    // "paper", "pdf", "image", or unknown
    public var style: String; public var color: UInt32; public var config: String   // paper
    public var asset: String?                  // pdf/image; nil = written as JSON null
    public var page: Int                       // pdf
    public var missing: String?                // pdf/image
    public var extra: [String: KJSON]          // unknown keys; for an unknown `type`, every key except `type`
}
public struct KBookmark: Equatable, Sendable { public var label: String; public var extra: [String: KJSON] }
public struct KThumbRef: Equatable, Sendable { public var path: String; public var etag: String; public var extra: [String: KJSON] }
public struct KAsset: Equatable, Sendable {
    public var path: String; public var type: String; public var size: Int; public var name: String?
    public var extra: [String: KJSON]
}
public enum KallioIDs {
    public static func newUUID() -> String              // lowercase 8-4-4-4-12
    public static func newEtag() -> String              // 16 lowercase hex digits from a random UInt64
    public static func newElementId() -> UInt64         // random, never 0
}
```

## Behaviour (numbered rules)

### Wire codec
1. Encode exactly per spec §4.1 canonical form: fields in increasing number; defaults omitted, except `fill`,
   `wrap`, `natural_width`, `natural_height` and `latex`, which are written whenever non-nil (so `fill = 0` is
   written as `38 00`); `KText.matrix` always written; `KImage.matrix` written when non-nil; `KMatrix` zero fields
   omitted; a double equal to `-0.0` is treated as `0.0` (omitted, or written as `+0.0` when it must be written);
   packed repeated as one length-delimited field, omitted when empty; `unknown` bytes appended after the
   known fields of that message, unchanged.
2. `points` → `xy`: first pair as is, then differences from the previous pair, zig-zag varints. `pressure` the same
   (first value as is, then differences). Before encoding, clamp every absolute value to `[-2^30, 2^30]` and every
   pressure value to `[0, 2^30]`; compute differences in `Int64` (they then always fit `Int32`). An odd `points`
   count: encode only the complete pairs. `encode` never traps.
3. Decode: accept fields in any order; a repeated scalar field written unpacked (wire type 0, one key per value) or
   as several packed runs is concatenated in order. A known field with the wrong wire type → `corruptPage`.
   Wire types 3, 4, 6, 7, field number 0, a truncated varint / length / fixed, a varint over 10 bytes →
   `corruptPage`. Rebuild absolute values by running sums in `Int64`; a sum outside `Int32` → `corruptPage`.
4. Unknown field numbers (wire types 0, 1, 2, 5) → their complete raw bytes (key + value) are appended to that
   message's `unknown`. An `Element` with an unknown oneof field gets `body = .none` and the field in `unknown`.
5. Strings must be valid UTF-8 (`corruptPage` otherwise). Enums are kept as their number. A decoded double that is
   NaN or ±∞ becomes `0.0`. An odd number of `xy` values: drop the last one. A `Text` without `matrix` on the wire
   gets `KMatrix.identity`.
6. Performance: decode works on `UnsafeRawBufferPointer` (`data.withUnsafeBytes`), reserves array capacity from the
   packed length, and does no per-value allocation. Gate: decoding a page of 5,000 strokes × 100 points (500,000
   points, no pressure) takes **under 15 ms** in a release build (`scripts/test.sh -c release`); in a debug build only
   check it finishes.

### Quantisation
7. `centi(100) = 10000`, `centi(0.125) = 13`, `centi(-0.125) = -13`, `centi(1.005)`: whatever `(1.005*100).rounded()`
   gives (100 or 101 depending on the double; test with the expression, not a literal), `centi(.nan) = 0`,
   `centi(1e12) = 1_073_741_824` (2^30), `centi(-1e12) = -1_073_741_824`, `milli(1.41) = 1410`.

### JSON
8. `KJSON.serialized()`: no whitespace; object keys sorted by Unicode scalar values
   (`a.unicodeScalars.lexicographicallyPrecedes(b.unicodeScalars)`, not `String <`); strings escaped:
   `"` → `\"`, `\` → `\\`, U+0000–U+001F → `\u00XX` (lowercase hex) except `\n`, `\r`, `\t`; `/` not escaped;
   non-ASCII written as UTF-8. Numbers: a finite integral value with magnitude < 2^53 is written as an integer
   (`595`, `-3`, `0`); any other finite value as Swift's `"\(double)"` (`595.276`, `1e-05`); NaN/∞ as `0`.
9. `JSONSerialization` gives `NSNumber`; a boolean `NSNumber` (`CFGetTypeID(n) == CFBooleanGetTypeID()`) is
   `.bool`, otherwise `.number(n.doubleValue)`.
10. `KallioManifest.serialized()` always writes `"format":"kallio"`, then every known key and every `extra` key, through
    `KJSON.serialized()` (so key order is sorted — fine, order has no meaning). Background keys per type:
    `paper` → `type`, `style`, `color`, `config`; `pdf` → `type`, `asset`, `page`, plus `missing` when non-nil;
    `image` → `type`, `asset`, plus `missing`; unknown type → `type` plus its `extra`. Every type also writes its
    `extra`. `asset: nil` with type pdf/image is written as `"asset":null`; `missing`, `bookmark`, `thumb`, `cover`, `name` are omitted when nil. `color` is
    written `#rrggbbaa` lowercase. Pages keep their array order.
11. `parse` validates (each failure → `invalidManifest` naming the key and page number):
    `format == "kallio"`; integers `version`, `minorVersion`; arrays/strings for `requires`, `title`, `created`,
    `modified`, `generator`; `id` and every page `id` lowercase UUID (regex
    `^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$`); at least one page; no duplicate page ids;
    `width`, `height` numbers (out-of-range values are **clamped** to `[1, 1_000_000]`, not an error, spec §8);
    `etag` 16 lowercase hex; `background` object with string `type`; for `paper`: string `style`, `config`, and
    `color` matching `^#[0-9a-f]{8}$`; for `pdf`: key `asset` present (string or null), integer `page` ≥ 0; for
    `image`: key `asset` present (string or null); `assets` object whose keys are 64 lowercase hex and values have
    string `path`, `type`, integer `size`, and `path == "assets/<key>.<ext>"` with ext `pdf`/`png`/`jpg` matching
    `type` `application/pdf`/`image/png`/`image/jpeg`; `bookmark` (if present and not null) an object whose `label`
    is a string (missing label = ""); `thumb`/`cover` (if present and not null) objects with string `path` and
    `etag`. An optional key whose value is `null` is treated as absent. "Integer" means a JSON number whose double
    is finite and equals its truncation. A missing `config` for paper is an error (spec: required). Any
    `JSONSerialization` error, or a top-level value that is not an object, → `invalidManifest("not JSON")`.
12. `parse(serialized(m)) == m` for every valid manifest, including `extra` at every level.
13. `compatibility`: `version > supportedMajor` → `.tooNew`; else any `requires` name not in `knownFeatures` →
    `.readOnly(those names, in order)`; else `.editable`.

## Tests, input → expected

PageCodecTests:
1. `testWorkedExample`: page id `0d4f7a30-5c1e-4b9a-8f62-2b9e1d7c4a55`, one layer id `0x1111111111111111`, one
   element id `0x2222222222222222`, stroke tool 0, color `0x000000FF`, width 1410, points
   `[10000, 20000, 10150, 20225, 10400, 20300]` → `encode` gives exactly these 86 bytes (hex):
   `0A 24 30 64 34 66 37 61 33 30 2D 35 63 31 65 2D 34 62 39 61 2D 38 66 36 32 2D 32 62 39 65 31 64 37 63 34 61 35 35
   12 2E 09 11 11 11 11 11 11 11 11 22 23 09 22 22 22 22 22 22 22 22 12 18 1D FF 00 00 00 20 82 0B 2A 0E A0 9C 01
   C0 B8 02 AC 02 C2 03 F4 03 96 01`; `decode` of those bytes gives the input back.
2. `testRoundTripEverything`: one page with two layers (one hidden, named "Tape"), elements: pressure stroke with
   negative deltas, highlighter with `fill = 0`, dashed stroke `dashes = [6000, 3000]` with `shape = "arrow"`,
   `tool = 7` with `toolName = "magic"`, text with `wrap = 0` and `link = true`, url, unicode text "Ünïcödé 数学 🙂",
   image with matrix, image with `frame` and `naturalWidth`, LaTeX image (`latex = "\\frac{a}{b}"`), foreign
   (`format "xopp-xml"`, data `<audio/>`) → `decode(encode(x)) == x`, and `encode(decode(encode(x))) == encode(x)`.
3. `testUnknownFieldsPreserved`: take test 1's bytes and insert, inside the Stroke message, the bytes
   `F8 06 2A` (field 111 varint 42) and `82 07 03 61 62 63` (field 112 length 3 "abc"), and at the end of the
   PageContent `A2 06 02 08 01` (field 100, an embedded message) — fix up every enclosing length → `decode` keeps them
   in the right `unknown`; `encode(decode(b))` equals the canonical bytes: the stroke's unknown bytes come right after
   its known fields, the page's after its layers.
4. `testUnpackedAndSplitRepeated`: a Stroke with `xy` written as six separate wire-type-0 fields `28 <zz>` decodes to
   the same points as packed; two packed runs `2A 02 <a> <b>` `2A 02 <c> <d>` concatenate.
5. `testCanonicalOmitsDefaults`: a stroke with every field default encodes to the 0-byte message; an element with id
   1 and that stroke encodes to `09 01 00 00 00 00 00 00 00 12 00`.
6. `testRejectsBadInput` → each throws `corruptPage`: wire type 3 key (`0B`), truncated varint (`08 FF`), length past
   the end (`0A 05 61`), field number 0 (`00 00`), 11-byte varint, invalid UTF-8 page id (`0A 01 FF`), a stroke
   whose running sum leaves Int32.
7. `testPressureCountLeftToCaller`: decode does not truncate points when `pressure.count != points.count/2 − 1`
   (the bridge does that); it returns both arrays as stored.
8. `testDecodePerformance`: build 5,000 strokes × 100 points with small random deltas, encode, decode once to
   warm up, then time 5 decodes (`ContinuousClock`) and take the minimum; print `kallio decode 500k points: X ms`;
   assert `< 15 ms` inside `#if !DEBUG` only.

ManifestTests:
9. `testParsesExample`: the manifest JSON from spec Appendix A.1 (copy it in as a string) → fields as written;
   `pages[0].background.type == "paper"`, `color == 0xffffffff`, `entryName ==
   "pages/0d4f7a30-5c1e-4b9a-8f62-2b9e1d7c4a55.kpage"`.
10. `testUnknownKeysSurvive`: add `"future": {"x": [1, 2.5, null, true]}` at top level, `"zoomHint": 2` on the page,
    `"tint": "#ff0000ff"` in the background, `"pin": true` in the bookmark, and a page background
    `{"type": "hologram", "power": 9}` → `parse(serialized(parse(json)))` equals `parse(json)` and keeps all of them;
    the hologram background serialises back to `{"power":9,"type":"hologram"}`.
11. `testValidation` → each throws `invalidManifest`: `format` "xopp"; no `pages`; empty `pages`; two pages with the
    same id; page id in uppercase; etag of 15 digits; paper `color` "#fff"; pdf background without `asset` key;
    asset key of 63 hex digits; `version` "1" (a string).
12. `testClamp`: `width: 0` → parsed width 1; `height: 2e6` → 1,000,000.
13. `testCompatibility`: version 2 → `.tooNew`; version 1 with `requires: ["layers-v2"]` → `.readOnly(["layers-v2"])`;
    with `knownFeatures: ["layers-v2"]` → `.editable`.
14. `testJSONWriter`: `KJSON.object(["b": .number(1), "a": .string("x\"\n\u{1}"), "c": .number(0.5)])` serialises to
    `{"a":"x\"\n\u0001","b":1,"c":0.5}`.
15. `testIDs`: 1,000 `newUUID()` match the regex and are unique; `newEtag()` is 16 lowercase hex;
    `newElementId() != 0`.

## Commands

```bash
cd "/Volumes/Regular Files/Repos/kallio-qa/wt/ios-f102"
"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" kallio-102 scripts/test.sh --filter KallioKitTests
"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" kallio-102-rel scripts/test.sh -c release --filter KallioKitTests.PageCodecTests/testDecodePerformance
```

## Done

All tests pass with both commands (the release run prints the decode time under 15 ms);
`scripts/test.sh --filter XoppCoreTests.RoundTripTests` still passes; PR open to `master` titled
`KallioKit: page codec and manifest (card 102)`.

## Do not touch

Anything outside the files listed (card 101 creates `Sources/KallioKit/Zip/` in parallel: do not create files
there); `XoppCore`; `project.yml`; the app.
