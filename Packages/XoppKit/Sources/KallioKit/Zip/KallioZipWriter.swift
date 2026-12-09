import Foundation

public struct KallioZipItem: Sendable {
    public var name: String
    /// Uncompressed bytes.
    public var data: Data
    public var method: KallioZipMethod

    public init(name: String, data: Data, method: KallioZipMethod) {
        self.name = name
        self.data = data
        self.method = method
    }
}

/// One item after compression, with the sizes and CRC the records need.
private struct KallioStagedItem {
    var name: String
    var nameBytes: Data
    var method: KallioZipMethod
    var crc: UInt32
    var payload: Data
    var uncompressedSize: UInt64

    var compressedSize: UInt64 { UInt64(payload.count) }
}

/// Writes `.kallio` files: a new file (§5.1), an append save (§5.2) and a compaction (§5.4).
public enum KallioZipWriter {
    // MARK: - New file (§5.1)

    /// Writes a fresh file atomically and returns the archive re-opened from disk.
    public static func writeNew(_ items: [KallioZipItem], to url: URL, level: Int32 = 3) throws -> KallioArchive {
        guard let first = items.first else {
            throw KallioZipError.io("no entries to write")
        }
        guard first.name == "mimetype" else {
            throw KallioZipError.io("the first entry must be mimetype")
        }
        guard first.method == .stored else {
            throw KallioZipError.io("mimetype must be stored")
        }
        var names = Set<String>()
        for item in items {
            guard names.insert(item.name).inserted else {
                throw KallioZipError.io("duplicate entry \(item.name)")
            }
        }

        let staged = try items.map { try stage($0, level: level) }
        let temp = tempURL(nextTo: url)
        let fd = try createFile(temp)
        var closed = false
        do {
            var entries: [KallioZipEntry] = []
            entries.reserveCapacity(staged.count)
            var offset: UInt64 = 0
            for item in staged {
                let entry = KallioZipEntry(
                    name: item.name,
                    method: item.method,
                    crc32: item.crc,
                    compressedSize: item.compressedSize,
                    uncompressedSize: item.uncompressedSize,
                    localHeaderOffset: offset
                )
                let header = localHeader(entry)
                try writeAll(fd, header)
                try writeAll(fd, item.payload)
                offset += UInt64(header.count) + item.compressedSize
                entries.append(entry)
            }
            let cdOffset = offset
            var directory = Data()
            for entry in entries {
                directory.append(centralRecord(entry))
            }
            try writeAll(fd, directory)
            try writeAll(fd, endRecords(entries, cdOffset: cdOffset, cdSize: UInt64(directory.count)))
            try fullSync(fd)
            close(fd)
            closed = true
            try renameOver(temp, url)
            return try KallioArchive.open(url)
        } catch {
            if !closed { close(fd) }
            unlink(temp.path)
            throw error
        }
    }

    // MARK: - Append save (§5.2)

    /// Appends `changed`, drops `removed` and writes a new central directory in `order`.
    public static func append(
        to url: URL,
        base: KallioArchive,
        changed: [KallioZipItem],
        removed: Set<String>,
        order: [String],
        level: Int32 = 3
    ) throws -> KallioArchive {
        guard base.url.standardizedFileURL == url.standardizedFileURL else {
            throw KallioZipError.io("the base archive belongs to another file")
        }
        guard !removed.contains("mimetype") else {
            throw KallioZipError.io("mimetype cannot be removed")
        }
        guard !changed.contains(where: { $0.name == "mimetype" }) else {
            throw KallioZipError.io("mimetype cannot be changed")
        }
        var names = Set<String>()
        for item in changed {
            guard names.insert(item.name).inserted else {
                throw KallioZipError.io("duplicate entry \(item.name)")
            }
        }

        let staged = try changed.map { try stage($0, level: level) }
        let fd = Darwin.open(url.path, O_RDWR | O_CLOEXEC)
        guard fd >= 0 else {
            throw KallioZipError.io(
                "cannot open \(url.lastPathComponent) for writing: \(String(cString: strerror(errno)))"
            )
        }
        var closed = false
        do {
            var info = stat()
            guard fstat(fd, &info) == 0 else {
                throw KallioZipError.io("cannot stat \(url.lastPathComponent)")
            }
            let size = UInt64(info.st_size)
            guard base.commitPoint >= 22, size >= base.commitPoint else {
                throw KallioZipError.io("file changed on disk")
            }
            let tail = try kallioPread(fd, base.commitPoint - 22, 22)
            guard tail == base.eocdBytes else {
                throw KallioZipError.io("file changed on disk")
            }

            // Drop the leftovers of an interrupted save, then append at the commit point.
            guard ftruncate(fd, off_t(bitPattern: base.commitPoint)) == 0,
                  lseek(fd, off_t(bitPattern: base.commitPoint), SEEK_SET) >= 0
            else {
                throw KallioZipError.io("cannot truncate \(url.lastPathComponent)")
            }

            var offset = base.commitPoint
            var appended: [KallioZipEntry] = []
            appended.reserveCapacity(staged.count)
            for item in staged {
                let entry = KallioZipEntry(
                    name: item.name,
                    method: item.method,
                    crc32: item.crc,
                    compressedSize: item.compressedSize,
                    uncompressedSize: item.uncompressedSize,
                    localHeaderOffset: offset
                )
                let header = localHeader(entry)
                try writeAll(fd, header)
                try writeAll(fd, item.payload)
                offset += UInt64(header.count) + item.compressedSize
                appended.append(entry)
            }
            // The data must reach the disk before the directory that points at it.
            try barrierSync(fd)

            var live: [String: KallioZipEntry] = [:]
            live.reserveCapacity(base.entries.count + appended.count)
            for entry in base.entries {
                live[entry.name] = entry
            }
            for entry in appended {
                live[entry.name] = entry
            }
            for name in removed {
                live[name] = nil
            }
            let ordered = orderedNames(
                order: order,
                live: Set(live.keys),
                previous: base.entries.map(\.name),
                appended: appended.map(\.name)
            )
            let liveEntries = ordered.compactMap { live[$0] }

            let cdOffset = offset
            var directory = Data()
            for entry in liveEntries {
                directory.append(centralRecord(entry))
            }
            try writeAll(fd, directory)
            try writeAll(fd, endRecords(liveEntries, cdOffset: cdOffset, cdSize: UInt64(directory.count)))
            try fullSync(fd)
            close(fd)
            closed = true
            return try KallioArchive.open(url)
        } catch {
            if !closed { close(fd) }
            throw error
        }
    }

    // MARK: - Compaction (§5.4)

    /// Copies every live entry's compressed bytes, except `drop`, into a new file and renames it over `url`.
    public static func compact(
        _ url: URL,
        base: KallioArchive,
        drop: Set<String>,
        order: [String]
    ) throws -> KallioArchive {
        guard base.url.standardizedFileURL == url.standardizedFileURL else {
            throw KallioZipError.io("the base archive belongs to another file")
        }
        guard !drop.contains("mimetype") else {
            throw KallioZipError.io("mimetype cannot be dropped")
        }
        try writeCompacted(
            to: url,
            base: base,
            replace: [:],
            drop: drop,
            order: order,
            level: 3,
            skipUnreadableNonHead: false
        )
        return try KallioArchive.open(url)
    }

    /// Writes a compacted copy of `base` to `destination` without changing `base`.
    /// Entries in `replace` are staged fresh; all other live entries copy raw compressed bytes
    /// without decompressing or re-deflating, preserving unreadable/damaged page payloads.
    public static func compactCopy(
        to destination: URL,
        base: KallioArchive,
        replace: [String: KallioZipItem] = [:],
        drop: Set<String> = [],
        order: [String],
        level: Int32 = 3
    ) throws {
        guard destination.standardizedFileURL != base.url.standardizedFileURL else {
            throw KallioZipError.io("a compact copy cannot replace the notebook itself")
        }
        guard !drop.contains("mimetype") else {
            throw KallioZipError.io("mimetype cannot be dropped")
        }
        try writeCompacted(
            to: destination,
            base: base,
            replace: replace,
            drop: drop,
            order: order,
            level: level,
            skipUnreadableNonHead: true
        )
    }

    private static func writeCompacted(
        to destination: URL,
        base: KallioArchive,
        replace: [String: KallioZipItem],
        drop: Set<String>,
        order: [String],
        level: Int32,
        skipUnreadableNonHead: Bool
    ) throws {
        var live: [String: KallioZipEntry] = [:]
        live.reserveCapacity(base.entries.count)
        for entry in base.entries where !drop.contains(entry.name) {
            live[entry.name] = entry
        }
        let ordered = orderedNames(
            order: order,
            live: Set(live.keys),
            previous: base.entries.map(\.name),
            appended: []
        )

        let temp = tempURL(nextTo: destination)
        let fd = try createFile(temp)
        var closed = false
        do {
            var entries: [KallioZipEntry] = []
            entries.reserveCapacity(ordered.count)
            var offset: UInt64 = 0
            for name in ordered {
                if let replacement = replace[name] {
                    let staged = try stage(replacement, level: level)
                    let entry = KallioZipEntry(
                        name: name,
                        method: staged.method,
                        crc32: staged.crc,
                        compressedSize: staged.compressedSize,
                        uncompressedSize: staged.uncompressedSize,
                        localHeaderOffset: offset
                    )
                    let header = localHeader(entry)
                    try writeAll(fd, header)
                    try writeAll(fd, staged.payload)
                    offset += UInt64(header.count) + staged.compressedSize
                    entries.append(entry)
                    continue
                }
                guard let source = live[name] else { continue }
                let payload: Data
                do {
                    let data = try base.readCompressed(name)
                    guard UInt64(data.count) == source.compressedSize else {
                        throw KallioZipError.corruptEntry(name: name, reason: "compressed size changed on disk")
                    }
                    payload = data
                } catch {
                    if skipUnreadableNonHead && name != "mimetype" && name != "manifest.json" {
                        continue
                    }
                    throw error
                }
                let entry = KallioZipEntry(
                    name: name,
                    method: source.method,
                    crc32: source.crc32,
                    compressedSize: source.compressedSize,
                    uncompressedSize: source.uncompressedSize,
                    localHeaderOffset: offset
                )
                let header = localHeader(entry)
                try writeAll(fd, header)
                try writeAll(fd, payload)
                offset += UInt64(header.count) + source.compressedSize
                entries.append(entry)
            }
            guard entries.first?.name == "mimetype" else {
                throw KallioZipError.notKallio
            }
            let cdOffset = offset
            var directory = Data()
            for entry in entries {
                directory.append(centralRecord(entry))
            }
            try writeAll(fd, directory)
            try writeAll(fd, endRecords(entries, cdOffset: cdOffset, cdSize: UInt64(directory.count)))
            try fullSync(fd)
            close(fd)
            closed = true
            try renameOver(temp, destination)
        } catch {
            if !closed { close(fd) }
            unlink(temp.path)
            throw error
        }
    }

    // MARK: - Entry order

    /// `order` first (live names only, once each), then the previous directory order, then new names.
    private static func orderedNames(
        order: [String],
        live: Set<String>,
        previous: [String],
        appended: [String]
    ) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        for name in order where live.contains(name) {
            if seen.insert(name).inserted { result.append(name) }
        }
        for name in previous where live.contains(name) {
            if seen.insert(name).inserted { result.append(name) }
        }
        for name in appended where live.contains(name) {
            if seen.insert(name).inserted { result.append(name) }
        }
        return result
    }

    // MARK: - Compression

    private static func stage(_ item: KallioZipItem, level: Int32) throws -> KallioStagedItem {
        let nameBytes = Data(item.name.utf8)
        guard nameBytes.count <= 255 else {
            throw KallioZipError.io("entry name is longer than 255 bytes: \(item.name)")
        }
        var method: KallioZipMethod = item.name == "mimetype" ? .stored : item.method
        var payload = item.data
        if method == .deflate {
            let compressed: Data
            do {
                compressed = try KallioDeflate.compress(item.data, level: level)
            } catch {
                throw KallioZipError.io("could not compress \(item.name)")
            }
            if compressed.count < item.data.count {
                payload = compressed
            } else {
                method = .stored
                payload = item.data
            }
        }
        return KallioStagedItem(
            name: item.name,
            nameBytes: nameBytes,
            method: method,
            crc: kallioCRC32(item.data),
            payload: payload,
            uncompressedSize: UInt64(item.data.count)
        )
    }

    // MARK: - Records

    private static func localHeader(_ entry: KallioZipEntry) -> Data {
        let name = Data(entry.name.utf8)
        var extraValues: [UInt64] = []
        if entry.uncompressedSize >= 0xFFFF_FFFF { extraValues.append(entry.uncompressedSize) }
        if entry.compressedSize >= 0xFFFF_FFFF { extraValues.append(entry.compressedSize) }
        let extra = zip64Extra(extraValues)

        var out = Data()
        out.reserveCapacity(30 + name.count + extra.count)
        KallioZipBytes.put(KallioZipSignature.local, into: &out)
        KallioZipBytes.put(extra.isEmpty ? UInt16(20) : UInt16(45), into: &out)
        KallioZipBytes.put(UInt16(0x0800), into: &out)
        KallioZipBytes.put(entry.method.rawValue, into: &out)
        KallioZipBytes.put(UInt16(0x0000), into: &out)
        KallioZipBytes.put(UInt16(0x0021), into: &out)
        KallioZipBytes.put(entry.crc32, into: &out)
        KallioZipBytes.put(size32(entry.compressedSize), into: &out)
        KallioZipBytes.put(size32(entry.uncompressedSize), into: &out)
        KallioZipBytes.put(UInt16(name.count), into: &out)
        KallioZipBytes.put(UInt16(extra.count), into: &out)
        out.append(name)
        out.append(extra)
        return out
    }

    private static func centralRecord(_ entry: KallioZipEntry) -> Data {
        let name = Data(entry.name.utf8)
        var extraValues: [UInt64] = []
        if entry.uncompressedSize >= 0xFFFF_FFFF { extraValues.append(entry.uncompressedSize) }
        if entry.compressedSize >= 0xFFFF_FFFF { extraValues.append(entry.compressedSize) }
        if entry.localHeaderOffset >= 0xFFFF_FFFF { extraValues.append(entry.localHeaderOffset) }
        let extra = zip64Extra(extraValues)

        var out = Data()
        out.reserveCapacity(46 + name.count + extra.count)
        KallioZipBytes.put(KallioZipSignature.central, into: &out)
        KallioZipBytes.put(UInt16(0x0314), into: &out)
        KallioZipBytes.put(extra.isEmpty ? UInt16(20) : UInt16(45), into: &out)
        KallioZipBytes.put(UInt16(0x0800), into: &out)
        KallioZipBytes.put(entry.method.rawValue, into: &out)
        KallioZipBytes.put(UInt16(0x0000), into: &out)
        KallioZipBytes.put(UInt16(0x0021), into: &out)
        KallioZipBytes.put(entry.crc32, into: &out)
        KallioZipBytes.put(size32(entry.compressedSize), into: &out)
        KallioZipBytes.put(size32(entry.uncompressedSize), into: &out)
        KallioZipBytes.put(UInt16(name.count), into: &out)
        KallioZipBytes.put(UInt16(extra.count), into: &out)
        KallioZipBytes.put(UInt16(0), into: &out)  // file comment length
        KallioZipBytes.put(UInt16(0), into: &out)  // disk number start
        KallioZipBytes.put(UInt16(0), into: &out)  // internal attributes
        KallioZipBytes.put(UInt32(0), into: &out)  // external attributes
        KallioZipBytes.put(size32(entry.localHeaderOffset), into: &out)
        out.append(name)
        out.append(extra)
        return out
    }

    private static func endRecords(_ entries: [KallioZipEntry], cdOffset: UInt64, cdSize: UInt64) -> Data {
        let count = UInt64(entries.count)
        let needsZip64 = count >= 0xFFFF || cdOffset >= 0xFFFF_FFFF || cdSize >= 0xFFFF_FFFF
        var out = Data()
        if needsZip64 {
            let zip64Offset = cdOffset + cdSize
            KallioZipBytes.put(KallioZipSignature.zip64EndOfCentralDirectory, into: &out)
            KallioZipBytes.put(UInt64(44), into: &out)
            KallioZipBytes.put(UInt16(45), into: &out)
            KallioZipBytes.put(UInt16(45), into: &out)
            KallioZipBytes.put(UInt32(0), into: &out)
            KallioZipBytes.put(UInt32(0), into: &out)
            KallioZipBytes.put(count, into: &out)
            KallioZipBytes.put(count, into: &out)
            KallioZipBytes.put(cdSize, into: &out)
            KallioZipBytes.put(cdOffset, into: &out)
            KallioZipBytes.put(KallioZipSignature.zip64Locator, into: &out)
            KallioZipBytes.put(UInt32(0), into: &out)
            KallioZipBytes.put(zip64Offset, into: &out)
            KallioZipBytes.put(UInt32(1), into: &out)
        }
        KallioZipBytes.put(KallioZipSignature.endOfCentralDirectory, into: &out)
        KallioZipBytes.put(UInt16(0), into: &out)
        KallioZipBytes.put(UInt16(0), into: &out)
        KallioZipBytes.put(count >= 0xFFFF ? UInt16(0xFFFF) : UInt16(count), into: &out)
        KallioZipBytes.put(count >= 0xFFFF ? UInt16(0xFFFF) : UInt16(count), into: &out)
        KallioZipBytes.put(cdSize >= 0xFFFF_FFFF ? UInt32(0xFFFF_FFFF) : UInt32(cdSize), into: &out)
        KallioZipBytes.put(cdOffset >= 0xFFFF_FFFF ? UInt32(0xFFFF_FFFF) : UInt32(cdOffset), into: &out)
        KallioZipBytes.put(UInt16(0), into: &out)
        return out
    }

    private static func zip64Extra(_ values: [UInt64]) -> Data {
        guard !values.isEmpty else { return Data() }
        var out = Data()
        KallioZipBytes.put(UInt16(0x0001), into: &out)
        KallioZipBytes.put(UInt16(values.count * 8), into: &out)
        for value in values {
            KallioZipBytes.put(value, into: &out)
        }
        return out
    }

    private static func size32(_ value: UInt64) -> UInt32 {
        value >= 0xFFFF_FFFF ? 0xFFFF_FFFF : UInt32(value)
    }

    // MARK: - File helpers

    private static func tempURL(nextTo url: URL) -> URL {
        let name = url.lastPathComponent + ".kallio-tmp-" + String(UUID().uuidString.prefix(8))
        return url.deletingLastPathComponent().appendingPathComponent(name)
    }

    private static func createFile(_ url: URL) throws -> Int32 {
        let fd = Darwin.open(url.path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0o644)
        guard fd >= 0 else {
            throw KallioZipError.io("cannot create \(url.lastPathComponent): \(String(cString: strerror(errno)))")
        }
        return fd
    }

    private static func writeAll(_ fd: Int32, _ data: Data) throws {
        try data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var written = 0
            while written < raw.count {
                let count = Darwin.write(fd, base.advanced(by: written), raw.count - written)
                if count < 0 {
                    if errno == EINTR { continue }
                    throw KallioZipError.io("write failed: \(String(cString: strerror(errno)))")
                }
                if count == 0 {
                    throw KallioZipError.io("write made no progress")
                }
                written += count
            }
        }
    }

    private static func barrierSync(_ fd: Int32) throws {
        if fcntl(fd, F_BARRIERFSYNC) != 0 {
            guard fsync(fd) == 0 else {
                throw KallioZipError.io("fsync failed: \(String(cString: strerror(errno)))")
            }
        }
    }

    private static func fullSync(_ fd: Int32) throws {
        if fcntl(fd, F_FULLFSYNC) != 0 {
            guard fsync(fd) == 0 else {
                throw KallioZipError.io("fsync failed: \(String(cString: strerror(errno)))")
            }
        }
    }

    private static func renameOver(_ source: URL, _ destination: URL) throws {
        guard Darwin.rename(source.path, destination.path) == 0 else {
            throw KallioZipError.io(
                "cannot rename \(source.lastPathComponent): \(String(cString: strerror(errno)))"
            )
        }
    }
}
