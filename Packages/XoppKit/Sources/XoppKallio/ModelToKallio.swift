import Foundation
import KallioKit
import XoppCore

// MARK: - Snapshot

/// One element as it was when the save was planned. Strokes, text and images are immutable;
/// `.unknown` nodes are already serialised.
enum KallioSnapshotElement: Sendable {
    case stroke(Stroke)
    case text(TextBox)
    case image(ImageBox)
    case ready(KElement)
}

struct KallioSnapshotLayer: Sendable {
    var id: UInt64
    var name: String
    var hidden: Bool
    var elements: [KallioSnapshotElement]
}

struct KallioSnapshotPage: Sendable {
    var id: String
    var layers: [KallioSnapshotLayer]

    var imagePayloads: [PayloadRef] {
        layers.flatMap(\.elements).compactMap {
            if case .image(let box) = $0 { return box.payload }
            return nil
        }
    }
}

extension KallioSession {
    /// Main thread. `unsure` is true when the page holds an element whose asset use cannot be known.
    func snapshot(_ page: Page, used: inout Set<UInt64>) -> (page: KallioSnapshotPage, unsure: Bool) {
        var unsure = false
        var layers: [KallioSnapshotLayer] = []
        for layer in page.layers {
            seenIds.insert(layer.id)
            var elements: [KallioSnapshotElement] = []
            elements.reserveCapacity(layer.elements.count)
            for element in layer.elements {
                if let id = element.id {
                    seenIds.insert(id)
                    used.insert(id)
                }
                switch element {
                case .stroke(let stroke):
                    elements.append(.stroke(stroke))
                case .text(let box):
                    elements.append(.text(box))
                case .image(let box):
                    elements.append(.image(box))
                case .unknown(_, let node):
                    let made = opaqueElement(node, used: &used)
                    unsure = unsure || made.unsure
                    elements.append(.ready(made.element))
                }
            }
            layers.append(KallioSnapshotLayer(
                id: layer.id,
                name: layer.name ?? "",
                hidden: !layer.visible,
                elements: elements
            ))
        }
        if layers.isEmpty {
            layers = [KallioSnapshotLayer(id: newElementId(), name: "", hidden: false, elements: [])]
        }
        return (KallioSnapshotPage(id: page.id, layers: layers), unsure)
    }

    /// A placeholder goes back to the element it came from; any other node becomes `Foreign` XML.
    /// A node keeps its id from save to save; a copy of one gets its own.
    private func opaqueElement(_ node: XmlElement, used: inout Set<UInt64>) -> (element: KElement, unsure: Bool) {
        let key = ObjectIdentifier(node)
        let known = opaqueIds[key]?.id
        var element: KElement
        var unsure = false
        let original = placeholderElement(node)
        if let original {
            element = original
            unsure = true
        } else {
            element = KElement(body: .foreign(KForeign(format: "xopp-xml", data: serializeElement(node))))
        }
        var id = known ?? original?.id ?? 0
        let takenByAnother = known == nil && seenIds.contains(id)
        if id == 0 || takenByAnother || used.contains(id) {
            id = newElementId()
        }
        element.id = id
        used.insert(id)
        seenIds.insert(id)
        opaqueIds[key] = (node, id)
        if original == nil, let extra = unknowns.elements[id] {
            element.unknown = extra.element
            if case .foreign(var foreign) = element.body {
                foreign.unknown = extra.body
                element.body = .foreign(foreign)
            }
        }
        return (element, unsure)
    }

    private func placeholderElement(_ node: XmlElement) -> KElement? {
        guard node.name == kallioPlaceholderName,
              let text = node.value(forAttribute: "data"),
              let data = Data(base64Encoded: text),
              let content = try? KallioPageCodec.decode(data) else { return nil }
        return content.layers.first?.elements.first
    }
}

// MARK: - Model → K types

private func kallioRgba(_ color: Rgba) -> UInt32 {
    UInt32(color.r) << 24 | UInt32(color.g) << 16 | UInt32(color.b) << 8 | UInt32(color.a)
}

private func unsignedMilli(_ value: Double) -> UInt32 {
    UInt32(max(0, KallioQuant.milli(value)))
}

private func kallioMatrix(_ m: Matrix) -> KMatrix {
    KMatrix(xx: m.xx, yx: m.yx, xy: m.xy, yy: m.yy, x: m.x, y: m.y)
}

private func kallioStroke(_ stroke: Stroke, extra: KallioElementExtra?) -> KStroke {
    var out = KStroke()
    switch stroke.tool {
    case "pen": out.tool = 0
    case "highlighter": out.tool = 1
    case "eraser": out.tool = 2
    default: out.toolName = stroke.tool
    }
    out.color = kallioRgba(stroke.color)
    out.width = unsignedMilli(stroke.width)
    var points: [Int32] = []
    points.reserveCapacity(stroke.points.count * 2)
    for point in stroke.points {
        points.append(KallioQuant.centi(point.x))
        points.append(KallioQuant.centi(point.y))
    }
    out.points = points
    if strokeHasPressure(stroke) {
        out.pressure = stroke.points.dropLast().map { KallioQuant.milli($0.z) }
    }
    out.fill = stroke.fill == -1 ? nil : UInt32(max(0, min(255, stroke.fill)))
    switch stroke.cap {
    case .round: out.cap = 0
    case .butt: out.cap = 1
    case .square: out.cap = 2
    }
    out.dashes = stroke.dashes.map(unsignedMilli)
    out.shape = stroke.kshape ?? ""
    out.xoppTs = stroke.ts ?? ""
    out.xoppFn = stroke.fn ?? ""
    if let extra {
        out.unknown = extra.body
        if let tool = extra.tool, tool.readAs == stroke.tool {
            out.tool = tool.raw
            out.toolName = tool.name
        }
        if let cap = extra.cap, stroke.cap == .round { out.cap = cap }
    }
    return out
}

private func kallioText(_ box: TextBox, extra: KallioElementExtra?) -> KText {
    var out = KText(
        text: box.text,
        font: box.font,
        size: box.size,
        color: kallioRgba(box.color),
        matrix: kallioMatrix(box.matrix),
        wrap: box.wrap,
        justify: box.justify,
        link: box.kind == .link,
        url: box.url ?? "",
        xoppTs: box.ts ?? "",
        xoppFn: box.fn ?? ""
    )
    switch box.align {
    case .left: out.align = 0
    case .center: out.align = 1
    case .right: out.align = 2
    }
    if let extra {
        out.unknown = extra.body
        if let align = extra.align, box.align == .left { out.align = align }
    }
    return out
}

private func kallioImage(_ box: ImageBox, asset: String, extra: KallioElementExtra?) -> KImage {
    var out = KImage(
        asset: asset,
        latex: box.kind == .teximage ? box.latex ?? "" : nil,
        xoppAttachment: box.attachment ?? "",
        unknown: extra?.body ?? Data()
    )
    if let matrix = box.matrix {
        out.matrix = kallioMatrix(matrix)
    } else if let frame = box.legacy {
        out.frame = KFrame(
            left: frame.left,
            top: frame.top,
            right: frame.right,
            bottom: frame.bottom,
            naturalWidth: frame.naturalWidth,
            naturalHeight: frame.naturalHeight,
            unknown: extra?.frame ?? Data()
        )
    }
    return out
}

// MARK: - Assembly

/// Everything a save needs, taken from the model on the main thread.
struct KallioSaveJob: Sendable {
    /// Pages are final; `assets` and `cover` are still the old ones.
    var manifest: KallioManifest
    var pages: [KallioSnapshotPage]
    var unknowns: KallioUnknowns
    /// The notebook's PDF, when a page background uses it.
    var pdf: (key: String, url: URL, size: Int)?
    var cover: (path: String, etag: String, data: Data)?
    /// Asset keys used by pages that are not written.
    var retained: Set<String>
    /// Set when some page's asset use is unknown: nothing is dropped then.
    var keepAllAssets: Bool
    /// Entries of deleted pages and stale thumbnails.
    var removed: Set<String>

    /// Any queue. The new manifest, the entries to write (manifest first, pages, assets, cover) and
    /// the entries to remove. `base` is the archive being appended to, nil for a new file.
    func assemble(
        base: KallioArchive?,
        source: KallioEntrySource,
        store: KallioAssetStore
    ) throws -> (manifest: KallioManifest, items: [KallioZipItem], removed: Set<String>) {
        var next = manifest
        var added: [String: Data] = [:]
        var used = Set<String>()
        var pageItems: [KallioZipItem] = []

        func inBase(_ key: String) -> Bool {
            guard let base, let path = store.asset(key)?.path else { return false }
            return base.entry(path) != nil
        }

        func add(_ data: Data, key: String, kind: KallioAssetKind, name: String? = nil) {
            if store.asset(key) == nil {
                store.register(KAsset(path: kind.path(key), type: kind.type, size: data.count, name: name), key: key)
            }
            if !inBase(key), let path = store.asset(key)?.path { added[path] = data }
        }

        /// The asset key for a picture ("" = none), or nil when its bytes are not a picture.
        func imageKey(_ payload: PayloadRef) -> String? {
            if let key = store.key(for: payload) {
                if key.isEmpty || inBase(key) { return key }
                // Not in this file (new file, or dropped by an earlier save): store it again.
                if let data = payload.decodedData(), !data.isEmpty,
                   let bytes = kallioInterchangeBytes(data), KallioHash.sha256(bytes.data) == key {
                    add(bytes.data, key: key, kind: bytes.kind)
                }
                return key
            }
            let data = payload.decodedData() ?? Data()
            if data.isEmpty {
                store.remember(payload, key: "")
                return ""
            }
            guard let bytes = kallioInterchangeBytes(data) else { return nil }
            let key = KallioHash.sha256(bytes.data)
            add(bytes.data, key: key, kind: bytes.kind)
            store.remember(payload, key: key)
            return key
        }

        func encode(_ element: KallioSnapshotElement) -> KElement {
            switch element {
            case .stroke(let stroke):
                let extra = unknowns.elements[stroke.id]
                return KElement(
                    id: stroke.id,
                    body: .stroke(kallioStroke(stroke, extra: extra)),
                    unknown: extra?.element ?? Data()
                )
            case .text(let box):
                let extra = unknowns.elements[box.id]
                return KElement(id: box.id, body: .text(kallioText(box, extra: extra)), unknown: extra?.element ?? Data())
            case .image(let box):
                let extra = unknowns.elements[box.id]
                guard let key = imageKey(box.payload) else {
                    // Not PDF, PNG, JPEG or anything ImageIO reads: keep the bytes as `.xopp` XML.
                    let xml = serializeElement(imageToNode(box))
                    return KElement(id: box.id, body: .foreign(KForeign(format: "xopp-xml", data: xml)))
                }
                if !key.isEmpty { used.insert(key) }
                return KElement(
                    id: box.id,
                    body: .image(kallioImage(box, asset: key, extra: extra)),
                    unknown: extra?.element ?? Data()
                )
            case .ready(let element):
                return element
            }
        }

        for page in pages {
            autoreleasepool {
                let layers = page.layers.map { layer in
                    KLayer(
                        id: layer.id,
                        name: layer.name,
                        hidden: layer.hidden,
                        elements: layer.elements.map(encode),
                        unknown: unknowns.layers[layer.id] ?? Data()
                    )
                }
                let content = KPageContent(pageId: page.id, layers: layers, unknown: unknowns.pages[page.id] ?? Data())
                pageItems.append(KallioZipItem(
                    name: "pages/\(page.id).kpage",
                    data: KallioPageCodec.encode(content),
                    method: .deflate
                ))
            }
        }

        // Backgrounds, loaded or not.
        for info in next.pages {
            guard let key = info.background.asset else { continue }
            used.insert(key)
            if let pdf, pdf.key == key {
                if store.asset(key) == nil {
                    store.register(KAsset(
                        path: KallioAssetKind.pdf.path(key),
                        type: KallioAssetKind.pdf.type,
                        size: pdf.size,
                        name: pdf.url.lastPathComponent
                    ), key: key)
                }
                if !inBase(key), let path = store.asset(key)?.path, added[path] == nil {
                    added[path] = try Data(contentsOf: pdf.url, options: .alwaysMapped)
                }
            } else if !inBase(key), let path = store.asset(key)?.path, added[path] == nil {
                // A page brought back by undo after a save dropped its asset.
                if let data = try? source.read(path) { added[path] = data }
            }
        }

        var removedEntries = removed
        if !keepAllAssets {
            for (key, asset) in next.assets where !used.contains(key) && !retained.contains(key) {
                next.assets[key] = nil
                removedEntries.insert(asset.path)
            }
        }
        for key in used where next.assets[key] == nil {
            guard let asset = store.asset(key),
                  base?.entry(asset.path) != nil || added[asset.path] != nil else { continue }
            next.assets[key] = asset
        }

        if let cover {
            if let old = next.cover, old.path != cover.path { removedEntries.insert(old.path) }
            next.cover = KThumbRef(path: cover.path, etag: cover.etag, extra: next.cover?.extra ?? [:])
        }

        var items = [KallioZipItem(name: "manifest.json", data: next.serialized(), method: .deflate)]
        items += pageItems
        items += added.keys.sorted().map { KallioZipItem(name: $0, data: added[$0] ?? Data(), method: .stored) }
        if let cover { items.append(KallioZipItem(name: cover.path, data: cover.data, method: .stored)) }
        removedEntries.subtract(items.map(\.name))
        return (next, items, removedEntries)
    }
}

/// `mimetype`, `manifest.json`, pages in document order, then everything else sorted by name.
func kallioEntryOrder(_ manifest: KallioManifest, names: [String]) -> [String] {
    let head = ["mimetype", "manifest.json"] + manifest.pages.map(\.entryName)
    let taken = Set(head)
    let rest = Set(names).subtracting(taken).sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }
    return head + rest
}
