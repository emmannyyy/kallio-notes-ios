import Foundation

/// Port of `format/xml.ts` `escapeText`, `escapeAttr`, and `serializeXml`.
/// Text that is still a source range is copied when those bytes need no escaping,
/// so a base64 image is not decoded into a `String`.

func appendEscapedText(_ string: String, into data: inout Data) {
    for byte in string.utf8 {
        switch byte {
        case UInt8(ascii: "&"):
            data.append(contentsOf: "&amp;".utf8)
        case UInt8(ascii: "<"):
            data.append(contentsOf: "&lt;".utf8)
        case UInt8(ascii: ">"):
            data.append(contentsOf: "&gt;".utf8)
        default:
            data.append(byte)
        }
    }
}

func appendEscapedAttr(_ string: String, into data: inout Data) {
    for byte in string.utf8 {
        switch byte {
        case UInt8(ascii: "&"):
            data.append(contentsOf: "&amp;".utf8)
        case UInt8(ascii: "\""):
            data.append(contentsOf: "&quot;".utf8)
        case UInt8(ascii: "<"):
            data.append(contentsOf: "&lt;".utf8)
        case UInt8(ascii: ">"):
            data.append(contentsOf: "&gt;".utf8)
        case 0x0A:
            data.append(contentsOf: "&#10;".utf8)
        case 0x0D:
            data.append(contentsOf: "&#13;".utf8)
        default:
            data.append(byte)
        }
    }
}

public func serializeXml(_ document: XmlDocument) -> Data {
    var data = Data()
    appendXmlDocument(document, to: &data, pages: nil)
    return data
}

func serializeElement(_ element: XmlElement) -> Data {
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
