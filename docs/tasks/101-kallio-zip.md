# 101 — ZIP container for `.kallio` (KallioKit)

Worktree: `/Volumes/Regular Files/Repos/kallio-qa/wt/ios-f101`, branch `kallio/101-zip`.
Spec: `/Volumes/Regular Files/Repos/kallio-qa/specs/kallio-format.md` §1.1, §2 and §5. Read those sections first.
Reference implementation in Python (read it, it is short): `/Volumes/Regular Files/Repos/kallio-qa/specs/kallio-tools/kallio.py`
(functions `local_header`, `central_record`, `eocd`, `write_new`, `append_save`, `Archive`).

## Goal

A new Swift module `KallioKit` in the `XoppKit` package with a ZIP reader and writer that follow the `.kallio` rules:
read only the central directory at open, read single entries on demand, write a new file atomically, **append** a
save to an existing file, **recover** from an interrupted append, and **compact**. No page or manifest logic here
(that is card 102). Pure Foundation + zlib, no other dependency, no dependency on `XoppCore`.

## Files

Create:
- `Packages/XoppKit/Sources/KallioKit/Zip/KallioZip.swift` — types, reader.
- `Packages/XoppKit/Sources/KallioKit/Zip/KallioZipWriter.swift` — writer, append, compact.
- `Packages/XoppKit/Sources/KallioKit/Zip/Deflate.swift` — raw deflate/inflate with zlib (`windowBits = -15`).
- `Packages/XoppKit/Tests/KallioKitTests/KallioZipTests.swift`

`Package.swift` already declares the `KallioKit` target and the `KallioKitTests` test target (merged before this
card, with a placeholder file `Sources/KallioKit/KallioKit.swift` and `Tests/KallioKitTests/PlaceholderTests.swift`).
**Do not edit `Package.swift`** or the placeholder files. Every new file starts with `import Foundation` and, where
zlib is used, `import zlib` (as `Sources/XoppCore/Format/Gzip.swift` does).

## API (public; exact names)

```swift
import Foundation

public enum KallioZipMethod: UInt16, Sendable { case stored = 0, deflate = 8 }

public struct KallioZipEntry: Equatable, Sendable {
    public var name: String
    public var method: KallioZipMethod
    public var crc32: UInt32
    public var compressedSize: UInt64
    public var uncompressedSize: UInt64
    public var localHeaderOffset: UInt64
}

public enum KallioZipError: Error, Equatable {
    case notKallio                         // not a ZIP, or first entry is not a correct `mimetype`
    case damaged(String)                   // no valid central directory anywhere (§5.3)
    case missingEntry(String)
    case corruptEntry(name: String, reason: String)  // bad local header, size or CRC mismatch, inflate error
    case tooLarge(String)                  // §2.2 rule 6 limits
    case io(String)
}

public let kallioMimetype = "application/vnd.kallio.notebook+zip"

/// An open `.kallio` file: its central directory, read once. Thread-safe for reads (uses `pread`).
public final class KallioArchive: @unchecked Sendable {
    public let url: URL
    public let entries: [KallioZipEntry]          // central directory order
    public let fileSize: UInt64                   // size of the file when opened
    public let commitPoint: UInt64                // offset just after the EOCD that was used
    public let recovered: Bool                    // true when §5.3 recovery chose an earlier EOCD
    /// Sum over entries of (30 + name length + compressed size), plus the central directory size, plus 22 (EOCD),
    /// plus 76 when Zip64 records are present. Computed from the central directory only (local extra fields are
    /// counted as 0).
    public let liveBytes: UInt64
    /// `commitPoint > liveBytes ? commitPoint - liveBytes : 0` (never underflows).
    public var deadBytes: UInt64 { commitPoint > liveBytes ? commitPoint - liveBytes : 0 }

    public static func open(_ url: URL) throws -> KallioArchive
    public func entry(_ name: String) -> KallioZipEntry?
    public func read(_ name: String) throws -> Data            // inflated, size and CRC checked
    public func readCompressed(_ name: String) throws -> Data  // the raw stored/deflated bytes
    /// Absolute byte range of a **stored** entry's data in the file (for memory-mapping a PDF). Nil for deflate.
    public func storedDataRange(_ name: String) throws -> Range<UInt64>?
}

public struct KallioZipItem: Sendable {
    public var name: String
    public var data: Data          // uncompressed bytes
    public var method: KallioZipMethod
    public init(name: String, data: Data, method: KallioZipMethod)
}

public enum KallioZipWriter {
    /// §5.1. `items` in file order; items[0] MUST be `mimetype` (stored). Writes `<url>.kallio-tmp-<random>`
    /// next to `url`, fsyncs it, renames it over `url`, returns the archive re-opened from disk.
    public static func writeNew(_ items: [KallioZipItem], to url: URL, level: Int32 = 3) throws -> KallioArchive

    /// §5.2. Appends `changed` (new or replacing entries with the same name), drops `removed`, then writes a new
    /// central directory whose order is `order` (every live name exactly once; names not in `order` follow in their
    /// previous order). `base` must be the archive from the last open or save of this same file.
    public static func append(
        to url: URL, base: KallioArchive, changed: [KallioZipItem], removed: Set<String>,
        order: [String], level: Int32 = 3
    ) throws -> KallioArchive

    /// §5.4. Copies every live entry's compressed bytes (no re-compression) except `drop`, in `order`, into a new
    /// file, then renames it over `url`.
    public static func compact(
        _ url: URL, base: KallioArchive, drop: Set<String>, order: [String]
    ) throws -> KallioArchive
}
```

## Behaviour (numbered rules)

1. Byte layout exactly as `kallio.py`: local header = signature `0x04034b50`, version needed 20, flags `0x0800`,
   method, time `0x0000`, date `0x0021`, CRC, compressed size, uncompressed size, name length, extra length 0, name.
   Central record = signature `0x02014b50`, version made by `0x0314`, version needed 20, flags `0x0800`, method,
   time, date, CRC, sizes, name length, extra 0, comment 0, disk 0, internal 0, external 0, offset, name.
   EOCD = `0x06054b50`, disk 0, disk 0, count, count, CD size, CD offset, comment length 0. All little-endian.
2. **Zip64** (spec §2.1 rule 9): write it only when an offset or size ≥ `0xFFFFFFFF` or entries > 65,534; read it
   always (Zip64 EOCD record `0x06064b50`, locator `0x07064b50` at `eocd - 20`, Zip64 extra field id `0x0001` in
   central records, whose values replace the fields that are `0xFFFFFFFF`). Version needed 45 for a Zip64 entry.
3. `writeNew`: refuse (`KallioZipError.io`) if `items` is empty, `items[0].name != "mimetype"`, its method is not
   stored, or two items share a name. `mimetype`, and every item whose method is `.stored`, is stored as-is.
   Deflate items are compressed with zlib raw deflate at `level`; **if the result is not smaller, store it instead**
   (and record method 0).
4. `open`: first, if the file is shorter than 38 bytes, or bytes 0..<4 are not `50 4B 03 04`, or bytes 30..<38 are
   not `mimetype` → `notKallio` (before any EOCD search). Then read the last 22 bytes; if they are a valid EOCD (signature, comment length 0, CD offset + CD size == EOCD
   offset, or the Zip64 equivalent), use it. Otherwise run **recovery**: search backwards from the end of the file
   for `50 4B 05 06` and take the first candidate that passes the three checks in spec §5.3 (CD ends at the
   candidate — for Zip64: the locator at candidate − 20 points at a Zip64 EOCD record ending at candidate − 20 whose
   CD offset + size equal that record's offset; every record parses with signature `50 4B 01 02` and the count
   matches; `mimetype` and `manifest.json` records exist and `manifest.json` reads with a correct CRC; **every
   entry whose name starts with `pages/` reads with a correct CRC**). Then `recovered = true`. Read the
   file in 1 MiB blocks backwards for the search; do not load a big file into memory. If no candidate passes:
   `damaged`. If the first 4 bytes are not `PK\3\4` or bytes 30..<38 are not `mimetype`: `notKallio`.
5. After choosing the EOCD, check `mimetype` content equals `kallioMimetype` (else `notKallio`; this check is NOT
   part of the candidate test in rule 4, so a wrong mimetype gives `notKallio`, never `damaged`). Names must be unique
   (else `damaged`). Flags other than bits 11 and 3, or methods other than 0/8: `damaged` naming the entry.
6. `read`: `pread` the local header at `localHeaderOffset`, check its signature, skip `30 + local name length +
   local extra length` (local lengths may differ from central ones), read `compressedSize` bytes, inflate with an
   output cap of `uncompressedSize`, check size and CRC (`crc32` from zlib). Any failure → `corruptEntry`.
7. Limits (spec §2.2 rule 6): more than 200,000 entries → `tooLarge`; `manifest.json` over 64 MiB uncompressed,
   any other deflate entry over 512 MiB → `tooLarge`; deflate entry with uncompressed > 16 MiB and ratio > 1000 →
   `tooLarge`.
8. `append`: open the file for update (`FileHandle(forUpdating:)` or `open(O_RDWR)`), **truncate to
   `base.commitPoint`** (drops leftovers of an earlier crash), seek to the end, write each changed item's local
   header + data, then a write barrier `fcntl(fd, F_BARRIERFSYNC)` (fall back to `fsync` if it fails), then write
   the new central directory and EOCD, then `fcntl(fd, F_FULLFSYNC)` (fall back to `fsync`). Return a fresh `KallioArchive` describing the new state
   (it may be built in memory; it must equal what `open` would return). Changing `mimetype` is not allowed (`io`).
9. `append` opens the file **by path** (never reuses a descriptor from `base`). Before writing it checks: current
   size `>= base.commitPoint`, and the 22 bytes at `base.commitPoint - 22` equal the EOCD bytes `base` used (keep
   them in the archive). Otherwise `io("file changed on disk")` and nothing is written. `append` refuses (`io`) to
   change or remove `mimetype`. Names in `order` that are not live are ignored; duplicates count once.
10. `writeNew` and `compact`: write to a temp file in the same folder, `F_FULLFSYNC`, then POSIX `rename(2)` over
    `url` (works whether or not `url` exists; do not use `FileManager.replaceItemAt`). Deflate data is copied raw; the
    CRC and sizes are copied from the central directory.
11. Every public function is synchronous and does its own I/O; callers choose the queue. No global state.

## Tests (`KallioZipTests.swift`), input → expected

Write the files under `FileManager.default.temporaryDirectory` with a UUID folder; delete it in `tearDown`.

1. `testExampleMatchesReferenceBytes`: embed the 788-byte reference file
   `/Volumes/Regular Files/Repos/kallio-qa/specs/kallio-tools/example/example.kallio` in the test as a base64
   string constant (make it with `base64 -i <that file>`), write it to a temp file, and check that `open` + `read("pages/0d4f7a30-5c1e-4b9a-8f62-2b9e1d7c4a55.kpage")` returns 86 bytes
   whose hex starts `0A 24 30 64` and ends `F4 03 96 01`; `entries.map(\.name)` == `["mimetype", "manifest.json",
   "pages/0d4f7a30-5c1e-4b9a-8f62-2b9e1d7c4a55.kpage"]`; `recovered == false`; `deadBytes == 0`.
2. `testWriteNewRoundTrip`: three items (`mimetype` stored, `manifest.json` deflate `{"a":1}`, `assets/x.pdf` stored
   1,000 random bytes) → `open` → every `read` returns the input; `entries[2].method == .stored`;
   the file starts with bytes `50 4B 03 04` and has `mimetype` at offset 30.
3. `testDeflateFallsBackToStored`: a deflate item of 64 random bytes → its entry's method is `.stored`.
4. `testAppendReplacesOneEntry`: writeNew with mimetype, manifest `{"v":1}`, `pages/a.kpage` = 10 KB of
   `0x41`, `pages/b.kpage` = 10 KB of `0x42`; append changed = [manifest `{"v":2}`, `pages/a.kpage` = 5 bytes
   `hello`], order = `["mimetype","manifest.json","pages/a.kpage","pages/b.kpage"]` → re-`open` from disk:
   `read("pages/a.kpage") == "hello"`, `read("pages/b.kpage")` unchanged, `read("manifest.json") == {"v":2}`,
   `recovered == false`, `deadBytes > 0`, and the first `base.commitPoint` bytes of the file are byte-identical to
   the file before the append.
5. `testAppendRemovesEntry`: append with `removed = ["pages/b.kpage"]` → `entry("pages/b.kpage") == nil`.
6. `testRecoveryAfterInterruptedAppend`: after test 4's append (file size `S1`; the pre-append size was `S0`),
   write 5,000 bytes of `PK\3\4` + random bytes at the end → `open` gives `recovered == true` and the post-append
   contents (`hello`). Then truncate the file to `S1 - 10` (this cuts into the newest EOCD) → `open` gives
   `recovered == true` and the **pre-append** state (`pages/a.kpage` = 10 KB of `0x41`, manifest `{"v":1}`),
   `commitPoint == S0`.
7. `testRecoveryThenAppendTruncatesGarbage`: from the recovered archive of test 6 (the file is still longer than
   its `commitPoint`), append another change → re-open
   gives `recovered == false`, and file size == the returned archive's `commitPoint`.
8. `testDamaged`: a file of 100 random bytes starting with `PK\3\4` + `mimetype` at 30 but no EOCD → `damaged`;
   a PNG file → `notKallio`; a `.kallio` whose `mimetype` content is `text/plain` → `notKallio`.
9. `testCorruptEntryCRC`: flip one byte inside `pages/b.kpage`'s data on disk → `read("pages/b.kpage")` throws
   `corruptEntry`; `read("pages/a.kpage")` still works.
10. `testCompact`: after two appends, `compact(drop: ["pages/b.kpage"])` → re-open: `deadBytes == 0`, file size
    == `commitPoint`, contents equal, entry b gone; compressed bytes of `manifest.json` identical before and after.
11. `testStoredDataRange`: for the stored asset in test 2, reading the file bytes in `storedDataRange` gives the
    asset bytes; for a deflate entry it returns nil.
12. `testZip64Read`: build in the test, by hand, a minimal file whose EOCD has `0xFFFF` counts and `0xFFFFFFFF`
    offset with a Zip64 EOCD record and locator (two entries: `mimetype`, `manifest.json` `{}` stored) → `open`
    and `read` work.
13. `testFileChangedOnDisk`: open, then replace the file with another valid `.kallio` of different size, then
    `append` with the old base → throws `io`.
14. `testPythonReaderAgrees` (wrap in `#if os(macOS)`; skip with `XCTSkip` if `/usr/bin/python3` is missing): after test 4's append, run
    `/usr/bin/python3 -I -c "import zipfile,sys; z=zipfile.ZipFile(sys.argv[1]); assert z.testzip() is None; print(sorted(z.namelist()))" <file>`
    and expect exit status 0 and output `['manifest.json', 'mimetype', 'pages/a.kpage', 'pages/b.kpage']`.

## Commands

```bash
cd "/Volumes/Regular Files/Repos/kallio-qa/wt/ios-f101"
"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" kallio-101 scripts/test.sh --filter KallioKitTests
```

## Done

All 14 tests pass with that command; `scripts/test.sh --filter XoppCoreTests.RoundTripTests` still passes (proves
the `exclude` change did not break the old test target); PR open to `master` titled
`KallioKit: ZIP container for .kallio (card 101)`.

## Do not touch

Anything outside the files listed; `XoppCore` sources; `project.yml`; the app.
