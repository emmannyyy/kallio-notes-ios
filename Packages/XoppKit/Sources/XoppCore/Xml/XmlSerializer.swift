import Foundation

/// Port of `format/xml.ts` `escapeText`, `escapeAttr`, and `serializeXml`.
/// Text that is still a source range is copied when those bytes need no escaping,
/// so a base64 image is not decoded into a `String`.
/// Owned text scans for the next byte that needs an escape and appends each clean run at once.

private let amp = Data("&amp;".utf8)
private let lt = Data("&lt;".utf8)
private let gt = Data("&gt;".utf8)
private let quot = Data("&quot;".utf8)
private let nl = Data("&#10;".utf8)
private let cr = Data("&#13;".utf8)

private enum EscapeMode {
    case text
    case attribute
}

func appendEscapedText(_ string: String, into data: inout Data) {
    appendEscapedUTF8(string, into: &data, mode: .text)
}

func appendEscapedAttr(_ string: String, into data: inout Data) {
    appendEscapedUTF8(string, into: &data, mode: .attribute)
}

private func appendEscapedUTF8(_ string: String, into data: inout Data, mode: EscapeMode) {
    var copied = false
    string.utf8.withContiguousStorageIfAvailable { buffer in
        appendEscaped(buffer, into: &data, mode: mode)
        copied = true
    }
    if copied { return }
    Array(string.utf8).withUnsafeBufferPointer { appendEscaped($0, into: &data, mode: mode) }
}

private func appendEscaped(_ buffer: UnsafeBufferPointer<UInt8>, into data: inout Data, mode: EscapeMode) {
    guard let base = buffer.baseAddress, !buffer.isEmpty else { return }
    var start = 0
    for index in 0..<buffer.count {
        guard let replacement = escape(base[index], mode: mode) else { continue }
        if index > start {
            data.append(base + start, count: index - start)
        }
        data.append(replacement)
        start = index + 1
    }
    if start < buffer.count {
        data.append(base + start, count: buffer.count - start)
    }
}

private func escape(_ byte: UInt8, mode: EscapeMode) -> Data? {
    switch byte {
    case UInt8(ascii: "&"):
        return amp
    case UInt8(ascii: "<"):
        return lt
    case UInt8(ascii: ">"):
        return gt
    case UInt8(ascii: "\""):
        return mode == .attribute ? quot : nil
    case 0x0A:
        return mode == .attribute ? nl : nil
    case 0x0D:
        return mode == .attribute ? cr : nil
    default:
        return nil
    }
}

public func serializeXml(_ document: XmlDocument) -> Data {
    var data = Data()
    appendXmlDocument(document, to: &data, pages: nil)
    return data
}

public func serializeElement(_ element: XmlElement) -> Data {
    var data = Data()
    writeNode(.element(element), to: &data, pages: nil)
    return data
}

func appendXmlDocument(_ document: XmlDocument, to data: inout Data, pages: ((XmlElement) -> Data?)?) {
    let declaration = document.declaration ?? xoppDeclaration
    data.append(contentsOf: declaration.utf8)
    data.append(0x0A)
    writeNode(.element(document.root), to: &data, pages: pages)
    data.append(0x0A)
}

private func writeNode(_ node: XmlNode, to data: inout Data, pages: ((XmlElement) -> Data?)?) {
    switch node {
    case .text(let text):
        text.appendSerialized(into: &data)
    case .comment(let comment):
        data.append(contentsOf: "<!--".utf8)
        data.append(contentsOf: comment.text.utf8)
        data.append(contentsOf: "-->".utf8)
    case .element(let element):
        if let pages, let cached = pages(element) {
            data.append(cached)
            return
        }
        data.append(UInt8(ascii: "<"))
        data.append(contentsOf: element.name.utf8)
        for attr in element.attrs {
            data.append(UInt8(ascii: " "))
            data.append(contentsOf: attr.name.utf8)
            data.append(contentsOf: "=\"".utf8)
            appendEscapedAttr(attr.value, into: &data)
            data.append(UInt8(ascii: "\""))
        }
        if element.children.isEmpty {
            data.append(contentsOf: "/>".utf8)
            return
        }
        data.append(UInt8(ascii: ">"))
        for child in element.children {
            writeNode(child, to: &data, pages: pages)
        }
        data.append(contentsOf: "</".utf8)
        data.append(contentsOf: element.name.utf8)
        data.append(UInt8(ascii: ">"))
    }
}
