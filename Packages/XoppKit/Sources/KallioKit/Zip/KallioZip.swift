import Foundation

public enum KallioZipMethod: UInt16, Sendable {
    case stored = 0
    case deflate = 8
}

public struct KallioZipEntry: Equatable, Sendable {
    public var name: String
    public var method: KallioZipMethod
    public var crc32: UInt32
    public var compressedSize: UInt64
    public var uncompressedSize: UInt64
    public var localHeaderOffset: UInt64

    public init(
        name: String,
        method: KallioZipMethod,
        crc32: UInt32,
        compressedSize: UInt64,
        uncompressedSize: UInt64,
        localHeaderOffset: UInt64
    ) {
        self.name = name
        self.method = method
        self.crc32 = crc32
        self.compressedSize = compressedSize
        self.uncompressedSize = uncompressedSize
        self.localHeaderOffset = localHeaderOffset
    }
}

public enum KallioZipError: Error, Equatable {
    /// Not a ZIP, or the first entry is not a correct `mimetype`.
    case notKallio
    /// No valid central directory anywhere (spec §5.3).
    case damaged(String)
    case missingEntry(String)
    case corruptEntry(name: String, reason: String)
    case tooLarge(String)
    case io(String)
}

public let kallioMimetype = "application/vnd.kallio.notebook+zip"

/// Hostile-file ceilings from spec §2.2 rule 6.
enum KallioZipLimits {
    static let maxEntries: UInt64 = 200_000
    static let maxManifestBytes: UInt64 = 64 * 1024 * 1024
    static let maxEntryBytes: UInt64 = 512 * 1024 * 1024
    static let ratioCheckFloor: UInt64 = 16 * 1024 * 1024
    static let maxRatio: Double = 1000
}

enum KallioZipSignature {
    static let local: UInt32 = 0x0403_4B50
    static let central: UInt32 = 0x0201_4B50
    static let endOfCentralDirectory: UInt32 = 0x0605_4B50
    static let zip64EndOfCentralDirectory: UInt32 = 0x0606_4B50
    static let zip64Locator: UInt32 = 0x0706_4B50
}

/// Little-endian reads and writes for the ZIP records. Every record in this format is little-endian.
enum KallioZipBytes {
    static func u16(_ data: Data, _ offset: Int) -> UInt16 {
        let index = data.startIndex + offset
        return UInt16(data[index]) | (UInt16(data[index + 1]) << 8)
    }

    static func u32(_ data: Data, _ offset: Int) -> UInt32 {
        let index = data.startIndex + offset
        return UInt32(data[index])
            | (UInt32(data[index + 1]) << 8)
            | (UInt32(data[index + 2]) << 16)
            | (UInt32(data[index + 3]) << 24)
    }

    static func u64(_ data: Data, _ offset: Int) -> UInt64 {
        UInt64(u32(data, offset)) | (UInt64(u32(data, offset + 4)) << 32)
    }

    static func put(_ value: UInt16, into data: inout Data) {
        data.append(UInt8(truncatingIfNeeded: value))
        data.append(UInt8(truncatingIfNeeded: value >> 8))
    }

    static func put(_ value: UInt32, into data: inout Data) {
        for shift in stride(from: 0, to: 32, by: 8) {
            data.append(UInt8(truncatingIfNeeded: value >> UInt32(shift)))
        }
    }

    static func put(_ value: UInt64, into data: inout Data) {
        for shift in stride(from: 0, to: 64, by: 8) {
            data.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }
}

/// Reads exactly `count` bytes at `offset`, returning fewer only at end of file.
func kallioPread(_ fd: Int32, _ offset: UInt64, _ count: Int) throws -> Data {
    guard count > 0 else { return Data() }
    var data = Data(count: count)
    var done = 0
    while done < count {
        let read = data.withUnsafeMutableBytes { raw -> Int in
            guard let base = raw.baseAddress else { return 0 }
            return Darwin.pread(fd, base.advanced(by: done), count - done, off_t(bitPattern: offset) + off_t(done))
        }
        if read < 0 {
            if errno == EINTR { continue }
            throw KallioZipError.io("read failed: \(String(cString: strerror(errno)))")
        }
        if read == 0 { break }
        done += read
    }
    if done < count {
        data.removeSubrange(done..<count)
    }
    return data
}

/// The end-of-central-directory record that a state ends with.
private struct KallioEndRecord {
    var eocdOffset: UInt64
    var entryCount: UInt64
    var cdSize: UInt64
    var cdOffset: UInt64
    var zip64: Bool
}

private struct KallioState {
    var entries: [KallioZipEntry]
    var end: KallioEndRecord
}

/// An open `.kallio` file: its central directory, read once. Thread-safe for reads (uses `pread`).
public final class KallioArchive: @unchecked Sendable {
    public let url: URL
    public let entries: [KallioZipEntry]
    public let fileSize: UInt64
    public let commitPoint: UInt64
    public let recovered: Bool
    /// Sum over entries of (30 + name length + compressed size), plus the central directory size, plus 22 (EOCD),
    /// plus 76 when Zip64 records are present. Local extra fields are counted as 0.
    public let liveBytes: UInt64

    /// `commitPoint > liveBytes ? commitPoint - liveBytes : 0` (never underflows).
    public var deadBytes: UInt64 { commitPoint > liveBytes ? commitPoint - liveBytes : 0 }

    private let fd: Int32
    private let byName: [String: KallioZipEntry]
    /// The 22 EOCD bytes this archive used. `append` compares them with the file on disk.
    let eocdBytes: Data

    init(
        url: URL,
        fd: Int32,
        entries: [KallioZipEntry],
        fileSize: UInt64,
        commitPoint: UInt64,
        recovered: Bool,
        liveBytes: UInt64,
        eocdBytes: Data
    ) {
        self.url = url
        self.fd = fd
        self.entries = entries
        self.fileSize = fileSize
        self.commitPoint = commitPoint
        self.recovered = recovered
        self.liveBytes = liveBytes
        self.eocdBytes = eocdBytes
        var map: [String: KallioZipEntry] = [:]
        map.reserveCapacity(entries.count)
        for entry in entries {
            map[entry.name] = entry
        }
        self.byName = map
    }

    deinit {
        close(fd)
    }

    // MARK: - Opening

    public static func open(_ url: URL) throws -> KallioArchive {
        let path = url.path
        let fd = Darwin.open(path, O_RDONLY | O_CLOEXEC)
        guard fd >= 0 else {
            throw KallioZipError.io("cannot open \(url.lastPathComponent): \(String(cString: strerror(errno)))")
        }
        do {
            return try load(fd: fd, url: url)
        } catch {
            close(fd)
            throw error
        }
    }

    private static func load(fd: Int32, url: URL) throws -> KallioArchive {
        var info = stat()
        guard fstat(fd, &info) == 0 else {
            throw KallioZipError.io("cannot stat \(url.lastPathComponent)")
        }
        let size = UInt64(info.st_size)
        guard size >= 38 else { throw KallioZipError.notKallio }

        let head = try kallioPread(fd, 0, 38)
        guard head.count == 38,
              head[head.startIndex] == 0x50,
              head[head.startIndex + 1] == 0x4B,
              head[head.startIndex + 2] == 0x03,
              head[head.startIndex + 3] == 0x04,
              head.subdata(in: 30..<38) == Data("mimetype".utf8)
        else {
            throw KallioZipError.notKallio
        }

        var recovered = false
        var state: KallioState
        if size >= 22, let record = try? readEndRecord(fd: fd, at: size - 22) {
            do {
                state = try parseState(fd: fd, size: size, end: record, deep: false)
            } catch KallioZipError.damaged {
                // The last EOCD looks right but its directory does not parse: an earlier state may (§5.3).
                state = try recover(fd: fd, size: size)
                recovered = true
            }
        } else {
            state = try recover(fd: fd, size: size)
            recovered = true
        }

        guard let mimetype = state.entries.first, mimetype.name == "mimetype" else {
            throw KallioZipError.notKallio
        }
        let mimetypeData: Data
        do {
            mimetypeData = try readData(fd: fd, entry: mimetype)
        } catch {
            throw KallioZipError.notKallio
        }
        guard mimetypeData == Data(kallioMimetype.utf8) else {
            throw KallioZipError.notKallio
        }

        let live = liveBytes(entries: state.entries, cdSize: state.end.cdSize, zip64: state.end.zip64)
        let commitPoint = state.end.eocdOffset + 22
        let eocdBytes = try kallioPread(fd, state.end.eocdOffset, 22)
        return KallioArchive(
            url: url,
            fd: fd,
            entries: state.entries,
            fileSize: size,
            commitPoint: commitPoint,
            recovered: recovered,
            liveBytes: live,
            eocdBytes: eocdBytes
        )
    }

    /// Sum over entries of (30 + name length + compressed size), plus the central directory, plus the end records.
    static func liveBytes(entries: [KallioZipEntry], cdSize: UInt64, zip64: Bool) -> UInt64 {
        var total = UInt64(22) + cdSize
        if zip64 { total += 76 }
        for entry in entries {
            total += 30 + UInt64(entry.name.utf8.count) + entry.compressedSize
        }
        return total
    }

    // MARK: - Reading

    public func entry(_ name: String) -> KallioZipEntry? {
        byName[name]
    }

    /// Inflated bytes, with the size and CRC checked.
    public func read(_ name: String) throws -> Data {
        guard let entry = byName[name] else { throw KallioZipError.missingEntry(name) }
        guard entry.uncompressedSize <= UInt64(Int.max) else {
            throw KallioZipError.corruptEntry(name: name, reason: "entry is too large to read")
        }
        let compressed = try KallioArchive.readData(fd: fd, entry: entry)
        let data: Data
        switch entry.method {
        case .stored:
            data = compressed
        case .deflate:
            do {
                data = try KallioDeflate.decompress(compressed, limit: Int(entry.uncompressedSize))
            } catch KallioDeflateError.outputTooLarge {
                throw KallioZipError.corruptEntry(
                    name: name,
                    reason: "inflates to more than \(entry.uncompressedSize) bytes"
                )
            } catch {
                throw KallioZipError.corruptEntry(name: name, reason: "inflate failed")
            }
        }
        guard UInt64(data.count) == entry.uncompressedSize else {
            throw KallioZipError.corruptEntry(
                name: name,
                reason: "size \(data.count) but the directory says \(entry.uncompressedSize)"
            )
        }
        guard kallioCRC32(data) == entry.crc32 else {
            throw KallioZipError.corruptEntry(name: name, reason: "CRC mismatch")
        }
        return data
    }

    /// The raw stored/deflated bytes, exactly as they sit in the file.
    public func readCompressed(_ name: String) throws -> Data {
        guard let entry = byName[name] else { throw KallioZipError.missingEntry(name) }
        return try KallioArchive.readData(fd: fd, entry: entry)
    }

    /// Absolute byte range of a **stored** entry's data in the file (for memory-mapping a PDF). Nil for deflate.
    public func storedDataRange(_ name: String) throws -> Range<UInt64>? {
        guard let entry = byName[name] else { throw KallioZipError.missingEntry(name) }
        guard entry.method == .stored else { return nil }
        let start = try KallioArchive.dataOffset(fd: fd, entry: entry)
        let (end, overflow) = start.addingReportingOverflow(entry.compressedSize)
        guard !overflow, end <= fileSize else {
            throw KallioZipError.corruptEntry(name: name, reason: "data runs past the end of the file")
        }
        return start..<end
    }

    // MARK: - Entry bytes

    /// Offset of the entry's data: the local header, its name and its local extra field.
    static func dataOffset(fd: Int32, entry: KallioZipEntry) throws -> UInt64 {
        let header = try kallioPread(fd, entry.localHeaderOffset, 30)
        guard header.count == 30, KallioZipBytes.u32(header, 0) == KallioZipSignature.local else {
            throw KallioZipError.corruptEntry(name: entry.name, reason: "bad local header")
        }
        let nameLength = UInt64(KallioZipBytes.u16(header, 26))
        let extraLength = UInt64(KallioZipBytes.u16(header, 28))
        let (offset, overflow) = entry.localHeaderOffset
            .addingReportingOverflow(30)
        guard !overflow else {
            throw KallioZipError.corruptEntry(name: entry.name, reason: "bad local header")
        }
        let (withName, overflowName) = offset.addingReportingOverflow(nameLength)
        let (dataOffset, overflowExtra) = withName.addingReportingOverflow(extraLength)
        guard !overflowName, !overflowExtra else {
            throw KallioZipError.corruptEntry(name: entry.name, reason: "bad local header")
        }
        return dataOffset
    }

    static func readData(fd: Int32, entry: KallioZipEntry) throws -> Data {
        guard entry.compressedSize <= UInt64(Int.max) else {
            throw KallioZipError.corruptEntry(name: entry.name, reason: "entry is too large to read")
        }
        let start = try dataOffset(fd: fd, entry: entry)
        let data = try kallioPread(fd, start, Int(entry.compressedSize))
        guard UInt64(data.count) == entry.compressedSize else {
            throw KallioZipError.corruptEntry(name: entry.name, reason: "data runs past the end of the file")
        }
        return data
    }

    // MARK: - End records

    /// Reads and checks the EOCD at `offset`, including its Zip64 records when it uses them.
    private static func readEndRecord(fd: Int32, at offset: UInt64) throws -> KallioEndRecord {
        guard offset >= 22 else { throw KallioZipError.damaged("truncated end record") }
        let record = try kallioPread(fd, offset, 22)
        guard record.count == 22, KallioZipBytes.u32(record, 0) == KallioZipSignature.endOfCentralDirectory else {
            throw KallioZipError.damaged("no end of central directory record")
        }
        let count = UInt64(KallioZipBytes.u16(record, 10))
        let cdSize32 = KallioZipBytes.u32(record, 12)
        let cdOffset32 = KallioZipBytes.u32(record, 16)
        guard KallioZipBytes.u16(record, 20) == 0 else {
            throw KallioZipError.damaged("archive comment must be empty")
        }

        if count == 0xFFFF || cdSize32 == 0xFFFF_FFFF || cdOffset32 == 0xFFFF_FFFF {
            guard offset >= 20 else { throw KallioZipError.damaged("truncated Zip64 locator") }
            let locator = try kallioPread(fd, offset - 20, 20)
            guard locator.count == 20, KallioZipBytes.u32(locator, 0) == KallioZipSignature.zip64Locator else {
                throw KallioZipError.damaged("missing Zip64 locator")
            }
            let zip64Offset = KallioZipBytes.u64(locator, 8)
            let zip64 = try kallioPread(fd, zip64Offset, 56)
            guard zip64.count == 56, KallioZipBytes.u32(zip64, 0) == KallioZipSignature.zip64EndOfCentralDirectory else {
                throw KallioZipError.damaged("missing Zip64 end of central directory record")
            }
            let recordSize = KallioZipBytes.u64(zip64, 4)
            let (recordEnd, overflowRecord) = zip64Offset.addingReportingOverflow(12 + recordSize)
            guard !overflowRecord, recordEnd == offset - 20 else {
                throw KallioZipError.damaged("Zip64 end record does not end at its locator")
            }
            let entries = KallioZipBytes.u64(zip64, 32)
            let cdSize = KallioZipBytes.u64(zip64, 40)
            let cdOffset = KallioZipBytes.u64(zip64, 48)
            let (cdEnd, overflowCD) = cdOffset.addingReportingOverflow(cdSize)
            guard !overflowCD, cdEnd == zip64Offset else {
                throw KallioZipError.damaged("central directory does not end at the Zip64 record")
            }
            return KallioEndRecord(
                eocdOffset: offset,
                entryCount: entries,
                cdSize: cdSize,
                cdOffset: cdOffset,
                zip64: true
            )
        }

        let cdSize = UInt64(cdSize32)
        let cdOffset = UInt64(cdOffset32)
        let (cdEnd, overflow) = cdOffset.addingReportingOverflow(cdSize)
        guard !overflow, cdEnd == offset else {
            throw KallioZipError.damaged("central directory does not end at the end record")
        }
        return KallioEndRecord(
            eocdOffset: offset,
            entryCount: count,
            cdSize: cdSize,
            cdOffset: cdOffset,
            zip64: false
        )
    }

    // MARK: - Central directory

    private static func parseState(fd: Int32, size: UInt64, end: KallioEndRecord, deep: Bool) throws -> KallioState {
        guard end.entryCount <= KallioZipLimits.maxEntries else {
            throw KallioZipError.tooLarge("more than \(KallioZipLimits.maxEntries) entries")
        }
        let (cdEnd, overflow) = end.cdOffset.addingReportingOverflow(end.cdSize)
        guard !overflow, cdEnd <= size, end.cdSize <= UInt64(Int.max) else {
            throw KallioZipError.damaged("central directory runs past the end of the file")
        }
        let directory = try kallioPread(fd, end.cdOffset, Int(end.cdSize))
        guard UInt64(directory.count) == end.cdSize else {
            throw KallioZipError.damaged("truncated central directory")
        }

        var entries: [KallioZipEntry] = []
        entries.reserveCapacity(Int(end.entryCount))
        var names = Set<String>()
        var offset = 0
        for _ in 0..<end.entryCount {
            guard offset + 46 <= directory.count,
                  KallioZipBytes.u32(directory, offset) == KallioZipSignature.central
            else {
                throw KallioZipError.damaged("bad central directory record")
            }
            let flags = KallioZipBytes.u16(directory, offset + 8)
            let methodRaw = KallioZipBytes.u16(directory, offset + 10)
            let crc = KallioZipBytes.u32(directory, offset + 16)
            let compressed32 = KallioZipBytes.u32(directory, offset + 20)
            let uncompressed32 = KallioZipBytes.u32(directory, offset + 24)
            let nameLength = Int(KallioZipBytes.u16(directory, offset + 28))
            let extraLength = Int(KallioZipBytes.u16(directory, offset + 30))
            let commentLength = Int(KallioZipBytes.u16(directory, offset + 32))
            let localOffset32 = KallioZipBytes.u32(directory, offset + 42)
            let recordEnd = offset + 46 + nameLength + extraLength + commentLength
            guard recordEnd <= directory.count else {
                throw KallioZipError.damaged("truncated central directory record")
            }
            let nameData = directory.subdata(in: (offset + 46)..<(offset + 46 + nameLength))
            guard let name = String(data: nameData, encoding: .utf8) else {
                throw KallioZipError.damaged("entry name is not UTF-8")
            }
            let extra = directory.subdata(in: (offset + 46 + nameLength)..<(offset + 46 + nameLength + extraLength))
            offset = recordEnd

            guard flags & ~0x0808 == 0 else {
                throw KallioZipError.damaged("\(name): flag bits \(String(flags, radix: 16)) are not allowed")
            }
            guard let method = KallioZipMethod(rawValue: methodRaw) else {
                throw KallioZipError.damaged("\(name): compression method \(methodRaw) is not allowed")
            }

            var uncompressed = UInt64(uncompressed32)
            var compressed = UInt64(compressed32)
            var localOffset = UInt64(localOffset32)
            if uncompressed32 == 0xFFFF_FFFF || compressed32 == 0xFFFF_FFFF || localOffset32 == 0xFFFF_FFFF {
                let values = try zip64Values(
                    extra,
                    uncompressed32: uncompressed32,
                    compressed32: compressed32,
                    localOffset32: localOffset32
                )
                uncompressed = values.uncompressed
                compressed = values.compressed
                localOffset = values.offset
            }

            guard names.insert(name).inserted else {
                throw KallioZipError.damaged("duplicate entry \(name)")
            }
            entries.append(
                KallioZipEntry(
                    name: name,
                    method: method,
                    crc32: crc,
                    compressedSize: compressed,
                    uncompressedSize: uncompressed,
                    localHeaderOffset: localOffset
                )
            )
        }
        guard offset == directory.count else {
            throw KallioZipError.damaged("central directory size mismatch")
        }
        guard entries.contains(where: { $0.name == "mimetype" }) else {
            throw KallioZipError.notKallio
        }

        try checkLimits(entries)

        if deep {
            guard let manifest = entries.first(where: { $0.name == "manifest.json" }) else {
                throw KallioZipError.damaged("no manifest.json entry")
            }
            _ = try readInflated(fd: fd, entry: manifest)
            for entry in entries where entry.name.hasPrefix("pages/") {
                _ = try readInflated(fd: fd, entry: entry)
            }
        }

        return KallioState(entries: entries, end: end)
    }

    private static func zip64Values(
        _ extra: Data,
        uncompressed32: UInt32,
        compressed32: UInt32,
        localOffset32: UInt32
    ) throws -> (uncompressed: UInt64, compressed: UInt64, offset: UInt64) {
        var index = 0
        while index + 4 <= extra.count {
            let field = KallioZipBytes.u16(extra, index)
            let length = Int(KallioZipBytes.u16(extra, index + 2))
            let fieldEnd = index + 4 + length
            guard fieldEnd <= extra.count else {
                throw KallioZipError.damaged("truncated extra field")
            }
            if field == 0x0001 {
                var cursor = index + 4
                var uncompressed = UInt64(uncompressed32)
                var compressed = UInt64(compressed32)
                var offset = UInt64(localOffset32)
                if uncompressed32 == 0xFFFF_FFFF {
                    guard cursor + 8 <= fieldEnd else { throw KallioZipError.damaged("truncated Zip64 extra field") }
                    uncompressed = KallioZipBytes.u64(extra, cursor)
                    cursor += 8
                }
                if compressed32 == 0xFFFF_FFFF {
                    guard cursor + 8 <= fieldEnd else { throw KallioZipError.damaged("truncated Zip64 extra field") }
                    compressed = KallioZipBytes.u64(extra, cursor)
                    cursor += 8
                }
                if localOffset32 == 0xFFFF_FFFF {
                    guard cursor + 8 <= fieldEnd else { throw KallioZipError.damaged("truncated Zip64 extra field") }
                    offset = KallioZipBytes.u64(extra, cursor)
                }
                return (uncompressed, compressed, offset)
            }
            index = fieldEnd
        }
        throw KallioZipError.damaged("missing Zip64 extra field")
    }

    private static func checkLimits(_ entries: [KallioZipEntry]) throws {
        for entry in entries {
            guard entry.method == .deflate else { continue }
            if entry.name == "manifest.json" {
                guard entry.uncompressedSize <= KallioZipLimits.maxManifestBytes else {
                    throw KallioZipError.tooLarge("manifest.json is larger than 64 MiB")
                }
            } else {
                guard entry.uncompressedSize <= KallioZipLimits.maxEntryBytes else {
                    throw KallioZipError.tooLarge("\(entry.name) is larger than 512 MiB")
                }
            }
            if entry.uncompressedSize > KallioZipLimits.ratioCheckFloor {
                let ratio = entry.compressedSize == 0
                    ? Double.infinity
                    : Double(entry.uncompressedSize) / Double(entry.compressedSize)
                guard ratio <= KallioZipLimits.maxRatio else {
                    throw KallioZipError.tooLarge("\(entry.name) expands more than 1000:1")
                }
            }
        }
    }

    private static func readInflated(fd: Int32, entry: KallioZipEntry) throws -> Data {
        guard entry.uncompressedSize <= UInt64(Int.max) else {
            throw KallioZipError.corruptEntry(name: entry.name, reason: "entry is too large to read")
        }
        let compressed = try readData(fd: fd, entry: entry)
        let data: Data
        switch entry.method {
        case .stored:
            data = compressed
        case .deflate:
            do {
                data = try KallioDeflate.decompress(compressed, limit: Int(entry.uncompressedSize))
            } catch {
                throw KallioZipError.corruptEntry(name: entry.name, reason: "inflate failed")
            }
        }
        guard UInt64(data.count) == entry.uncompressedSize else {
            throw KallioZipError.corruptEntry(name: entry.name, reason: "size mismatch")
        }
        guard kallioCRC32(data) == entry.crc32 else {
            throw KallioZipError.corruptEntry(name: entry.name, reason: "CRC mismatch")
        }
        return data
    }

    // MARK: - Recovery (§5.3)

    /// Searches backwards from the end for an EOCD whose state passes every §5.3 check.
    private static func recover(fd: Int32, size: UInt64) throws -> KallioState {
        let blockSize: UInt64 = 1024 * 1024
        var blockEnd = size
        while true {
            let start = blockEnd > blockSize ? blockEnd - blockSize : 0
            let readEnd = min(size, blockEnd + 3)
            let block = try kallioPread(fd, start, Int(readEnd - start))
            var index = block.count - 4
            while index >= 0 {
                if block[block.startIndex + index] == 0x50,
                   block[block.startIndex + index + 1] == 0x4B,
                   block[block.startIndex + index + 2] == 0x05,
                   block[block.startIndex + index + 3] == 0x06 {
                    let candidate = start + UInt64(index)
                    if let record = try? readEndRecord(fd: fd, at: candidate),
                       let state = try? parseState(fd: fd, size: size, end: record, deep: true) {
                        return state
                    }
                }
                index -= 1
            }
            if start == 0 { break }
            blockEnd = start
        }
        throw KallioZipError.damaged("no valid central directory")
    }
}
