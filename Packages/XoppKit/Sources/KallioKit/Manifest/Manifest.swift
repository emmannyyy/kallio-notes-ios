import Foundation

// MARK: - Value types (spec §3)

/// The `manifest.json` of a `.kallio` notebook.
public struct KallioManifest: Equatable, Sendable {
    public var version: Int
    public var minorVersion: Int
    public var requires: [String]
    public var id: String
    public var title: String
    public var created: String
    public var modified: String
    public var generator: String
    public var pages: [KPageInfo]
    public var assets: [String: KAsset]
    public var cover: KThumbRef?
    /// Unknown top-level keys, kept so they are written back (spec §7).
    public var extra: [String: KJSON]

    public init(
        version: Int = 0,
        minorVersion: Int = 0,
        requires: [String] = [],
        id: String = "",
        title: String = "",
        created: String = "",
        modified: String = "",
        generator: String = "",
        pages: [KPageInfo] = [],
        assets: [String: KAsset] = [:],
        cover: KThumbRef? = nil,
        extra: [String: KJSON] = [:]
    ) {
        self.version = version
        self.minorVersion = minorVersion
        self.requires = requires
        self.id = id
        self.title = title
        self.created = created
        self.modified = modified
        self.generator = generator
        self.pages = pages
        self.assets = assets
        self.cover = cover
        self.extra = extra
    }

    /// Whether this app may edit the notebook (spec §7).
    public enum Compatibility: Equatable {
        case editable
        case readOnly(unknownRequires: [String])
        case tooNew
    }

    public func compatibility(
        supportedMajor: Int = 1,
        knownFeatures: Set<String> = []
    ) -> Compatibility {
        if version > supportedMajor {
            return .tooNew
        }
        let unknown = requires.filter { !knownFeatures.contains($0) }
        if !unknown.isEmpty {
            return .readOnly(unknownRequires: unknown)
        }
        return .editable
    }
}

public struct KPageInfo: Equatable, Sendable {
    public var id: String
    public var width: Double
    public var height: Double
    public var background: KBackground
    public var etag: String
    public var bookmark: KBookmark?
    public var thumb: KThumbRef?
    /// Unknown page keys, kept so they are written back (spec §7).
    public var extra: [String: KJSON]

    public init(
        id: String = "",
        width: Double = 0,
        height: Double = 0,
        background: KBackground = KBackground(),
        etag: String = "",
        bookmark: KBookmark? = nil,
        thumb: KThumbRef? = nil,
        extra: [String: KJSON] = [:]
    ) {
        self.id = id
        self.width = width
        self.height = height
        self.background = background
        self.etag = etag
        self.bookmark = bookmark
        self.thumb = thumb
        self.extra = extra
    }

    /// The ZIP entry that holds this page's content (spec §2.3).
    public var entryName: String { "pages/\(id).kpage" }
}

public struct KBackground: Equatable, Sendable {
    /// `paper`, `pdf`, `image`, or an unknown type kept as it is.
    public var type: String
    public var style: String
    /// 0xRRGGBBAA.
    public var color: UInt32
    /// The paper config string.
    public var config: String
    /// The asset key for `pdf` and `image`; `nil` is written as JSON `null`.
    public var asset: String?
    /// The 0-based PDF page.
    public var page: Int
    /// The original file name when the source is missing.
    public var missing: String?
    /// Unknown keys. For an unknown `type`, every key except `type`.
    public var extra: [String: KJSON]

    public init(
        type: String = "",
        style: String = "",
        color: UInt32 = 0,
        config: String = "",
        asset: String? = nil,
        page: Int = 0,
        missing: String? = nil,
        extra: [String: KJSON] = [:]
    ) {
        self.type = type
        self.style = style
        self.color = color
        self.config = config
        self.asset = asset
        self.page = page
        self.missing = missing
        self.extra = extra
    }
}

public struct KBookmark: Equatable, Sendable {
    public var label: String
    public var extra: [String: KJSON]

    public init(label: String = "", extra: [String: KJSON] = [:]) {
        self.label = label
        self.extra = extra
    }
}

public struct KThumbRef: Equatable, Sendable {
    public var path: String
    public var etag: String
    public var extra: [String: KJSON]

    public init(path: String = "", etag: String = "", extra: [String: KJSON] = [:]) {
        self.path = path
        self.etag = etag
        self.extra = extra
    }
}

public struct KAsset: Equatable, Sendable {
    public var path: String
    public var type: String
    public var size: Int
    public var name: String?
    public var extra: [String: KJSON]

    public init(
        path: String = "",
        type: String = "",
        size: Int = 0,
        name: String? = nil,
        extra: [String: KJSON] = [:]
    ) {
        self.path = path
        self.type = type
        self.size = size
        self.name = name
        self.extra = extra
    }
}

// MARK: - Identifiers

public enum KallioIDs {
    /// A random lowercase 8-4-4-4-12 UUID.
    public static func newUUID() -> String {
        UUID().uuidString.lowercased()
    }

    /// 16 lowercase hex digits from a random 64-bit value.
    public static func newEtag() -> String {
        String(format: "%016llx", UInt64.random(in: UInt64.min...UInt64.max))
    }

    /// A random 64-bit element id that is never 0.
    public static func newElementId() -> UInt64 {
        UInt64.random(in: 1...UInt64.max)
    }
}

// MARK: - Parsing

public extension KallioManifest {
    /// Parses and validates a `manifest.json`. Every failure is
    /// `KallioFormatError.invalidManifest` naming the key or page (spec §3).
    static func parse(_ data: Data) throws -> KallioManifest {
        let root = try KJSON.parse(data)
        guard case .object(let object) = root else {
            throw invalid("not JSON")
        }

        guard case .string(let format)? = object["format"], format == "kallio" else {
            throw invalid("format")
        }
        guard let version = integer(object["version"]) else {
            throw invalid("version")
        }
        guard let minorVersion = integer(object["minorVersion"]) else {
            throw invalid("minorVersion")
        }
        guard case .array(let requiresArray)? = object["requires"] else {
            throw invalid("requires")
        }
        var requires: [String] = []
        requires.reserveCapacity(requiresArray.count)
        for item in requiresArray {
            guard case .string(let name) = item else {
                throw invalid("requires")
            }
            requires.append(name)
        }
        guard let id = string(object["id"]), isLowercaseUUID(id) else {
            throw invalid("id")
        }
        guard let title = string(object["title"]) else {
            throw invalid("title")
        }
        guard let created = string(object["created"]) else {
            throw invalid("created")
        }
        guard let modified = string(object["modified"]) else {
            throw invalid("modified")
        }
        guard let generator = string(object["generator"]) else {
            throw invalid("generator")
        }

        let assets = try parseAssets(object["assets"])

        guard case .array(let pageArray)? = object["pages"] else {
            throw invalid("pages")
        }
        guard !pageArray.isEmpty else {
            throw invalid("pages: no pages")
        }
        var pages: [KPageInfo] = []
        pages.reserveCapacity(pageArray.count)
        var seenIDs = Set<String>()
        for (index, item) in pageArray.enumerated() {
            let label = "page \(index + 1)"
            pages.append(try parsePage(item, label: label, seenIDs: &seenIDs))
        }

        var cover: KThumbRef?
        if let value = nonNull(object["cover"]) {
            cover = try parseThumbRef(value, label: "cover")
        }

        var extra = object
        for key in [
            "format", "version", "minorVersion", "requires", "id", "title",
            "created", "modified", "generator", "pages", "assets", "cover",
        ] {
            extra.removeValue(forKey: key)
        }

        return KallioManifest(
            version: version,
            minorVersion: minorVersion,
            requires: requires,
            id: id,
            title: title,
            created: created,
            modified: modified,
            generator: generator,
            pages: pages,
            assets: assets,
            cover: cover,
            extra: extra
        )
    }

    private static func parsePage(
        _ value: KJSON,
        label: String,
        seenIDs: inout Set<String>
    ) throws -> KPageInfo {
        guard case .object(let page) = value else {
            throw invalid(label)
        }
        guard let id = string(page["id"]), isLowercaseUUID(id) else {
            throw invalid("\(label): id")
        }
        guard !seenIDs.contains(id) else {
            throw invalid("\(label): duplicate page id")
        }
        seenIDs.insert(id)

        guard let width = number(page["width"]) else {
            throw invalid("\(label): width")
        }
        guard let height = number(page["height"]) else {
            throw invalid("\(label): height")
        }
        guard let etag = string(page["etag"]), isLowercaseHex(etag, count: 16) else {
            throw invalid("\(label): etag")
        }
        guard case .object(let backgroundObject)? = page["background"] else {
            throw invalid("\(label): background")
        }
        let background = try parseBackground(backgroundObject, label: "\(label): background")

        var bookmark: KBookmark?
        if let value = nonNull(page["bookmark"]) {
            guard case .object(let bookmarkObject) = value else {
                throw invalid("\(label): bookmark")
            }
            var bookmarkLabel = ""
            if let labelValue = nonNull(bookmarkObject["label"]) {
                guard case .string(let text) = labelValue else {
                    throw invalid("\(label): bookmark label")
                }
                bookmarkLabel = text
            }
            var bookmarkExtra = bookmarkObject
            bookmarkExtra.removeValue(forKey: "label")
            bookmark = KBookmark(label: bookmarkLabel, extra: bookmarkExtra)
        }

        var thumb: KThumbRef?
        if let value = nonNull(page["thumb"]) {
            thumb = try parseThumbRef(value, label: "\(label): thumb")
        }

        var extra = page
        for key in ["id", "width", "height", "background", "etag", "bookmark", "thumb"] {
            extra.removeValue(forKey: key)
        }

        return KPageInfo(
            id: id,
            width: clampPageSize(width),
            height: clampPageSize(height),
            background: background,
            etag: etag,
            bookmark: bookmark,
            thumb: thumb,
            extra: extra
        )
    }

    private static func parseBackground(
        _ value: [String: KJSON],
        label: String
    ) throws -> KBackground {
        guard case .string(let type)? = value["type"] else {
            throw invalid("\(label) type")
        }
        switch type {
        case "paper":
            guard let style = string(value["style"]) else {
                throw invalid("\(label) style")
            }
            guard let colorText = string(value["color"]), isColor(colorText) else {
                throw invalid("\(label) color")
            }
            guard let config = string(value["config"]) else {
                throw invalid("\(label) config")
            }
            var extra = value
            for key in ["type", "style", "color", "config"] {
                extra.removeValue(forKey: key)
            }
            return KBackground(
                type: type,
                style: style,
                color: parseColor(colorText),
                config: config,
                extra: extra
            )
        case "pdf", "image":
            guard value["asset"] != nil else {
                throw invalid("\(label) asset")
            }
            var asset: String?
            if let assetValue = nonNull(value["asset"]) {
                guard case .string(let text) = assetValue else {
                    throw invalid("\(label) asset")
                }
                asset = text
            }
            var page = 0
            if type == "pdf" {
                guard let pageNumber = integer(value["page"]), pageNumber >= 0 else {
                    throw invalid("\(label) page")
                }
                page = pageNumber
            }
            var missing: String?
            if let missingValue = nonNull(value["missing"]) {
                guard case .string(let text) = missingValue else {
                    throw invalid("\(label) missing")
                }
                missing = text
            }
            var extra = value
            for key in ["type", "asset", "page", "missing"] {
                extra.removeValue(forKey: key)
            }
            return KBackground(
                type: type,
                asset: asset,
                page: page,
                missing: missing,
                extra: extra
            )
        default:
            var extra = value
            extra.removeValue(forKey: "type")
            return KBackground(type: type, extra: extra)
        }
    }

    private static func parseThumbRef(_ value: KJSON, label: String) throws -> KThumbRef {
        guard case .object(let object) = value else {
            throw invalid(label)
        }
        guard let path = string(object["path"]) else {
            throw invalid("\(label) path")
        }
        guard let etag = string(object["etag"]) else {
            throw invalid("\(label) etag")
        }
        var extra = object
        for key in ["path", "etag"] {
            extra.removeValue(forKey: key)
        }
        return KThumbRef(path: path, etag: etag, extra: extra)
    }

    private static func parseAssets(_ value: KJSON?) throws -> [String: KAsset] {
        guard let value = nonNull(value) else {
            return [:]
        }
        guard case .object(let object) = value else {
            throw invalid("assets")
        }
        var assets: [String: KAsset] = [:]
        assets.reserveCapacity(object.count)
        for (key, assetValue) in object {
            guard isLowercaseHex(key, count: 64) else {
                throw invalid("assets: key \(key)")
            }
            guard case .object(let asset) = assetValue else {
                throw invalid("asset \(key)")
            }
            guard let path = string(asset["path"]) else {
                throw invalid("asset \(key): path")
            }
            guard let type = string(asset["type"]) else {
                throw invalid("asset \(key): type")
            }
            guard let size = integer(asset["size"]) else {
                throw invalid("asset \(key): size")
            }
            let ext: String
            switch type {
            case "application/pdf": ext = "pdf"
            case "image/png": ext = "png"
            case "image/jpeg": ext = "jpg"
            default: throw invalid("asset \(key): type")
            }
            guard path == "assets/\(key).\(ext)" else {
                throw invalid("asset \(key): path")
            }
            var name: String?
            if let nameValue = nonNull(asset["name"]) {
                guard case .string(let text) = nameValue else {
                    throw invalid("asset \(key): name")
                }
                name = text
            }
            var extra = asset
            for field in ["path", "type", "size", "name"] {
                extra.removeValue(forKey: field)
            }
            assets[key] = KAsset(path: path, type: type, size: size, name: name, extra: extra)
        }
        return assets
    }
}

// MARK: - Serialising

public extension KallioManifest {
    /// Compact JSON with `"format":"kallio"` first in the sorted key order.
    func serialized() -> Data {
        var object = extra
        object["format"] = .string("kallio")
        object["version"] = .number(Double(version))
        object["minorVersion"] = .number(Double(minorVersion))
        object["requires"] = .array(requires.map { KJSON.string($0) })
        object["id"] = .string(id)
        object["title"] = .string(title)
        object["created"] = .string(created)
        object["modified"] = .string(modified)
        object["generator"] = .string(generator)
        object["pages"] = .array(pages.map { $0.json })
        object["assets"] = .object(assets.mapValues { $0.json })
        if let cover = cover {
            object["cover"] = cover.json
        }
        return KJSON.object(object).serialized()
    }
}

extension KPageInfo {
    var json: KJSON {
        var object = extra
        object["id"] = .string(id)
        object["width"] = .number(width)
        object["height"] = .number(height)
        object["background"] = background.json
        object["etag"] = .string(etag)
        if let bookmark = bookmark {
            object["bookmark"] = bookmark.json
        }
        if let thumb = thumb {
            object["thumb"] = thumb.json
        }
        return .object(object)
    }
}

extension KBackground {
    var json: KJSON {
        var object = extra
        object["type"] = .string(type)
        switch type {
        case "paper":
            object["style"] = .string(style)
            object["color"] = .string(colorText)
            object["config"] = .string(config)
        case "pdf":
            object["asset"] = asset.map { KJSON.string($0) } ?? .null
            object["page"] = .number(Double(page))
            if let missing = missing {
                object["missing"] = .string(missing)
            }
        case "image":
            object["asset"] = asset.map { KJSON.string($0) } ?? .null
            if let missing = missing {
                object["missing"] = .string(missing)
            }
        default:
            break
        }
        return .object(object)
    }

    private var colorText: String {
        String(format: "#%08x", color)
    }
}

extension KBookmark {
    var json: KJSON {
        var object = extra
        object["label"] = .string(label)
        return .object(object)
    }
}

extension KThumbRef {
    var json: KJSON {
        var object = extra
        object["path"] = .string(path)
        object["etag"] = .string(etag)
        return .object(object)
    }
}

extension KAsset {
    var json: KJSON {
        var object = extra
        object["path"] = .string(path)
        object["type"] = .string(type)
        object["size"] = .number(Double(size))
        if let name = name {
            object["name"] = .string(name)
        }
        return .object(object)
    }
}

// MARK: - Validation helpers

private func invalid(_ detail: String) -> KallioFormatError {
    .invalidManifest(detail)
}

/// `nil` for an absent key and for a key whose value is JSON `null`.
private func nonNull(_ value: KJSON?) -> KJSON? {
    guard let value = value else { return nil }
    if case .null = value { return nil }
    return value
}

private func string(_ value: KJSON?) -> String? {
    guard case .string(let text)? = value else { return nil }
    return text
}

private func number(_ value: KJSON?) -> Double? {
    guard case .number(let value)? = value else { return nil }
    return value
}

/// A JSON number whose double is finite and equal to its truncation.
private func integer(_ value: KJSON?) -> Int? {
    guard case .number(let value)? = value else { return nil }
    guard value.isFinite, value == value.rounded() else { return nil }
    guard value >= -9_007_199_254_740_992, value <= 9_007_199_254_740_992 else { return nil }
    return Int(value)
}

/// Page sizes are clamped rather than rejected (spec §8).
private func clampPageSize(_ value: Double) -> Double {
    if !value.isFinite { return 1 }
    if value < 1 { return 1 }
    if value > 1_000_000 { return 1_000_000 }
    return value
}

private func isLowercaseUUID(_ value: String) -> Bool {
    let bytes = Array(value.utf8)
    guard bytes.count == 36 else { return false }
    for (index, byte) in bytes.enumerated() {
        switch index {
        case 8, 13, 18, 23:
            if byte != 0x2D { return false }
        default:
            if !isLowercaseHexDigit(byte) { return false }
        }
    }
    return true
}

private func isLowercaseHex(_ value: String, count: Int) -> Bool {
    let bytes = Array(value.utf8)
    guard bytes.count == count else { return false }
    for byte in bytes where !isLowercaseHexDigit(byte) {
        return false
    }
    return true
}

@inline(__always)
private func isLowercaseHexDigit(_ byte: UInt8) -> Bool {
    (byte >= 0x30 && byte <= 0x39) || (byte >= 0x61 && byte <= 0x66)
}

private func isColor(_ value: String) -> Bool {
    let bytes = Array(value.utf8)
    guard bytes.count == 9, bytes[0] == 0x23 else { return false }
    for byte in bytes.dropFirst() where !isLowercaseHexDigit(byte) {
        return false
    }
    return true
}

private func parseColor(_ value: String) -> UInt32 {
    UInt32(value.dropFirst(), radix: 16) ?? 0
}
