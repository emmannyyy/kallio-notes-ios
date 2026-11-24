import Foundation
import zlib

public struct ZipEntry: Equatable, Sendable {
    public var name: String
    public var data: Data

    public init(name: String, data: Data) {
        self.name = name
        self.data = data
    }
}

public enum ZipError: Error, Equatable {
    case invalidArchive(String)
    case unsupportedCompression(UInt16)
    case crcMismatch(name: String)
}

/// A tiny "stored" (uncompressed) zip writer and reader.
/// The `.xopp` is already gzip and PDFs are already compressed, so deflating again gains almost nothing.
/// Mirrors `xournal-web/src/export/zip.ts` (`docs/SHARING.md` section 5).
public enum ZipArchive {
    private static let utf8Flag: UInt16 = 0x0800
    private static let localHeaderSignature: UInt32 = 0x0403_4b50
    private static let centralHeaderSignature: UInt32 = 0x0201_4b50
    private static let eocdSignature: UInt32 = 0x0605_4b50

    public static func crc32(_ data: Data) -> UInt32 {
        guard !data.isEmpty else { return 0 }
        return data.withUnsafeBytes { raw -> UInt32 in
            guard let base = raw.bindMemory(to: Bytef.self).baseAddress else { return 0 }
            var crc: uLong = zlib.crc32(0, nil, 0)
            var remaining = data.count
            var offset = 0
            let maxChunk = Int(UInt32.max)
            while remaining > 0 {
                let step = min(remaining, maxChunk)
                crc = zlib.crc32(crc, base.advanced(by: offset), uInt(step))
                offset += step
                remaining -= step
            }
            return UInt32(truncatingIfNeeded: crc)
        }
    }

    /// Writes a standard ZIP archive with every entry stored (method 0) at the top level and UTF-8 names.
    public static func writeStored(
        _ entries: [ZipEntry],
        when: Date = Date(),
        calendar: Calendar = .current
    ) -> Data {
        let stamp = dosTimestamp(when, calendar: calendar)
        var body = Data()
        var central = Data()
        var offset: UInt32 = 0

        for entry in entries {
            let nameBytes = Data(entry.name.utf8)
            let crc = crc32(entry.data)
            let size = UInt32(truncatingIfNeeded: entry.data.count)
            let nameLen = UInt16(truncatingIfNeeded: nameBytes.count)

            // Local file header (30 bytes + name + data)
            body.appendLE(localHeaderSignature)
            body.appendLE(UInt16(10)) // version needed to extract
            body.appendLE(utf8Flag)
            body.appendLE(UInt16(0)) // method: STORE
            body.appendLE(stamp.time)
            body.appendLE(stamp.date)
            body.appendLE(crc)
            body.appendLE(size)
            body.appendLE(size)
            body.appendLE(nameLen)
            body.appendLE(UInt16(0)) // extra field length
            body.append(nameBytes)
            body.append(entry.data)

            // Central directory header (46 bytes + name)
            central.appendLE(centralHeaderSignature)
            central.appendLE(UInt16(20)) // version made by
            central.appendLE(UInt16(10)) // version needed
            central.appendLE(utf8Flag)
            central.appendLE(UInt16(0)) // method: STORE
            central.appendLE(stamp.time)
            central.appendLE(stamp.date)
            central.appendLE(crc)
            central.appendLE(size)
            central.appendLE(size)
            central.appendLE(nameLen)
            central.appendLE(UInt16(0)) // extra length
            central.appendLE(UInt16(0)) // comment length
            central.appendLE(UInt16(0)) // disk number start
            central.appendLE(UInt16(0)) // internal file attributes
            central.appendLE(UInt32(0)) // external file attributes
            central.appendLE(offset)
            central.append(nameBytes)

            offset &+= UInt32(30) &+ UInt32(nameBytes.count) &+ size
        }

        let centralSize = UInt32(truncatingIfNeeded: central.count)
        let count = UInt16(truncatingIfNeeded: entries.count)

        var out = Data()
        out.reserveCapacity(body.count + central.count + 22)
        out.append(body)
        out.append(central)
        // End of central directory record (22 bytes)
        out.appendLE(eocdSignature)
        out.appendLE(UInt16(0)) // disk number
        out.appendLE(UInt16(0)) // start disk
        out.appendLE(count)
        out.appendLE(count)
        out.appendLE(centralSize)
        out.appendLE(offset)
        out.appendLE(UInt16(0)) // comment length
        return out
    }

    /// Reads and validates a stored ZIP archive (used for verification and tests).
    public static func readStored(_ data: Data) throws -> [ZipEntry] {
        guard data.count >= 22 else {
            throw ZipError.invalidArchive("archive too short")
        }
        // Locate End of Central Directory (no archive comment expected, search backwards up to 64 KiB + 22).
        let minPos = max(0, data.count - 22 - 65_535)
        var eocdOffset: Int?
        var pos = data.count - 22
        while pos >= minPos {
            if data.readUInt32LE(at: pos) == eocdSignature {
                eocdOffset = pos
                break
            }
            pos -= 1
        }
        guard let eocd = eocdOffset else {
            throw ZipError.invalidArchive("missing EOCD")
        }
        let totalEntries = Int(data.readUInt16LE(at: eocd + 10))
        let centralSize = Int(data.readUInt32LE(at: eocd + 12))
        let centralOffset = Int(data.readUInt32LE(at: eocd + 16))
        guard centralOffset >= 0, centralSize >= 0, centralOffset + centralSize <= eocd else {
            throw ZipError.invalidArchive("central directory out of bounds")
        }

        var entries: [ZipEntry] = []
        entries.reserveCapacity(totalEntries)
        var cursor = centralOffset
        for _ in 0..<totalEntries {
            guard cursor + 46 <= centralOffset + centralSize,
                  data.readUInt32LE(at: cursor) == centralHeaderSignature else {
                throw ZipError.invalidArchive("bad central directory header")
            }
            let method = data.readUInt16LE(at: cursor + 10)
            guard method == 0 else {
                throw ZipError.unsupportedCompression(method)
            }
            let expectedCrc = data.readUInt32LE(at: cursor + 16)
            let compSize = Int(data.readUInt32LE(at: cursor + 20))
            let uncompSize = Int(data.readUInt32LE(at: cursor + 24))
            let nameLen = Int(data.readUInt16LE(at: cursor + 28))
            let extraLen = Int(data.readUInt16LE(at: cursor + 30))
            let commentLen = Int(data.readUInt16LE(at: cursor + 32))
            let localOffset = Int(data.readUInt32LE(at: cursor + 42))
            guard compSize == uncompSize else {
                throw ZipError.invalidArchive("stored entry size mismatch")
            }
            let nameStart = cursor + 46
            guard nameStart + nameLen + extraLen + commentLen <= centralOffset + centralSize else {
                throw ZipError.invalidArchive("central entry truncated")
            }
            let name = String(decoding: data[nameStart..<(nameStart + nameLen)], as: UTF8.self)
            cursor = nameStart + nameLen + extraLen + commentLen

            // Verify matching local file header
            guard localOffset >= 0, localOffset + 30 <= centralOffset,
                  data.readUInt32LE(at: localOffset) == localHeaderSignature else {
                throw ZipError.invalidArchive("bad local header for \(name)")
            }
            let localNameLen = Int(data.readUInt16LE(at: localOffset + 26))
            let localExtraLen = Int(data.readUInt16LE(at: localOffset + 28))
            let payloadStart = localOffset + 30 + localNameLen + localExtraLen
            let payloadEnd = payloadStart + compSize
            guard payloadEnd <= centralOffset else {
                throw ZipError.invalidArchive("payload truncated for \(name)")
            }
            let payload = Data(data[payloadStart..<payloadEnd])
            guard crc32(payload) == expectedCrc else {
                throw ZipError.crcMismatch(name: name)
            }
            entries.append(ZipEntry(name: name, data: payload))
        }
        return entries
    }

    private static func dosTimestamp(_ date: Date, calendar: Calendar) -> (time: UInt16, date: UInt16) {
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = min(2107, max(1980, comps.year ?? 1980))
        let month = min(12, max(1, comps.month ?? 1))
        let day = min(31, max(1, comps.day ?? 1))
        let hour = min(23, max(0, comps.hour ?? 0))
        let minute = min(59, max(0, comps.minute ?? 0))
        let second = min(59, max(0, comps.second ?? 0))
        let dosTime = UInt16((hour << 11) | (minute << 5) | (second / 2))
        let dosDate = UInt16(((year - 1980) << 9) | (month << 5) | day)
        return (dosTime, dosDate)
    }
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }

    mutating func appendLE(_ value: UInt32) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }

    func readUInt16LE(at offset: Int) -> UInt16 {
        let b0 = UInt16(self[startIndex + offset])
        let b1 = UInt16(self[startIndex + offset + 1])
        return b0 | (b1 << 8)
    }

    func readUInt32LE(at offset: Int) -> UInt32 {
        let b0 = UInt32(self[startIndex + offset])
        let b1 = UInt32(self[startIndex + offset + 1])
        let b2 = UInt32(self[startIndex + offset + 2])
        let b3 = UInt32(self[startIndex + offset + 3])
        return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
    }
}
