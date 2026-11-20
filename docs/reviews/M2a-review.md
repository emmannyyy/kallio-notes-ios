# M2a review (Fable, read-only, 91f7af8) — apply at the start of the next milestone

## Must-fix
1. False `Sendable` on image payloads — Xml/XmlNode.swift:37-44, Model/Elements.swift:198,220. XmlText.text getter mutates (owned = value; source = nil) yet PayloadRef is @unchecked Sendable and ImageBox is Sendable → data race between background decode and main-thread save; also copies each payload into a String while the source buffer stays pinned.
   Fix: add non-mutating `func withSourceBytes<R>(_ body: (UnsafeBufferPointer<UInt8>) throws -> R) rethrows -> R?` on XmlText; PayloadRef exposes bytes through it (base64-decode straight from the range); the `text` getter stops caching for range-backed nodes. Only the main thread may set `text`.

## Should-fix
2. Text-range flags — XmlParser.swift:222-227, XmlNode.swift:24. Record `needsEscape` (CDATA, or `>` seen alongside `&`) so the writer memcpys only clean ranges and re-escapes the rest like the web (`a &amp; b`, `&gt;`).
3. Bad character refs throw — XmlParser.swift:54-56 (`&#xD800;`, over-long numbers, fullwidth digits accepted by Character.isHexDigit). Keep the literal text; ASCII-only hex checks; web only matches lowercase `&#x`.
4. No depth limit — XmlParser.swift:157/209 and textContent. Throw past depth ~200 (512 KB background stack).
5. Gunzip growth — Gzip.swift:42. Reserve from the gzip ISIZE trailer (last 4 bytes LE, capped) or inflate into the reserved Data.
6. Numbers.swift:5 `@_silgen_name("strtod_l")` uses Swift calling convention — call Darwin `strtod_l(ptr, nil, nil)` directly.
7. Test gaps: add a real fixture truncated mid-stream and inside the 8-byte trailer, trailing garbage, a gzipped perf document (perf currently excludes gunzip; payload is 5 MB of 'A'), and a synthetic file with single-quoted attrs, CRLF, `&apos;`/`&#x41;`/`&#10;` in attrs, `>` in text, multibyte UTF-8, a 1.2 `<preview>`, an old `pressures` stroke, and an unknown element.
8. Error messages: if first non-space byte isn't `<`, throw "not a Xournal++ file" (PDF/zip/empty).

## Later notes
- M2b memory: serializer must never call `.text` on range nodes (would cache a second copy).
- M2b page cache: key on page identity + revision, not index. Root children between pages and page add/remove/reorder sit outside page revisions; size/background edits and undo must bump revision.
- M2b byte equality: invalid UTF-8 becomes U+FFFD on the web but survives raw memcpy.
- M2c: never open with .mappedIfSafe (plain-XML .xopp returns the same Data, Gzip.swift:22; in-place overwrite would corrupt the live tree). Plain read + atomic replace. Parse on a background task, hand over once. Map XoppFormatError to an alert; never autosave over a file that failed to parse; keep previous file until the new write lands.
- M2d images: decode from payload bytes via #1 (skip base64 whitespace), cache decoded images by node identity, never hold the base64 String. Teximage payload is PNG in 1.0, PDF in 1.1+: sniff magic bytes.
- M2d LaTeX: `text` attribute keeps literal newlines (linebreaksLatex).
