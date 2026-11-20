import Foundation

private let xmlDeclaration: [UInt8] = Array("<?xml".utf8)
private let processingInstruction: [UInt8] = Array("<?".utf8)
private let commentOpen: [UInt8] = Array("<!--".utf8)
private let commentClose: [UInt8] = Array("-->".utf8)
private let cdataOpen: [UInt8] = Array("<![CDATA[".utf8)
private let cdataClose: [UInt8] = Array("]]>".utf8)
private let piClose: [UInt8] = [UInt8(ascii: "?"), UInt8(ascii: ">")]
private let utf8BOM: [UInt8] = [0xEF, 0xBB, 0xBF]

/// Byte parser. Attribute order, whitespace, comments, and CDATA are kept.
/// Text without `&` stays a range into `data` until it is read.
/// Port of `format/xml.ts` `parseXml`.
public func parseXml(_ data: Data) throws -> XmlDocument {
    try data.withUnsafeBytes { raw in
        let bytes = raw.bindMemory(to: UInt8.self)
        var parser = XmlParser(data: data, bytes: bytes)
        return try parser.parse()
    }
}

public func parseXml(_ xml: String) throws -> XmlDocument {
    try parseXml(Data(xml.utf8))
}

/// Named entities and numeric character references. A reference that is not a
/// Unicode scalar (`&#xD800;`, a value past U+10FFFF, an over-long number) stays
/// in the text. Hex digits are ASCII only, and only a lowercase `&#x` matches,
/// the same as the web's regular expression.
func decodeXmlEntities(_ s: String) -> String {
    guard s.contains("&") else { return s }
    var out = String()
    out.reserveCapacity(s.utf8.count)
    var i = s.startIndex
    while i < s.endIndex {
        if s[i] != "&" {
            let next = s[i...].firstIndex(of: "&") ?? s.endIndex
            out.append(contentsOf: s[i..<next])
            i = next
            continue
        }
        let amp = i
        var j = s.index(after: i)
        if j < s.endIndex, s[j] == "#" {
            j = s.index(after: j)
            let hex = j < s.endIndex && s[j] == "x"
            if hex { j = s.index(after: j) }
            let digitStart = j
            if hex {
                while j < s.endIndex, isASCIIHex(s[j]) { j = s.index(after: j) }
            } else {
                while j < s.endIndex, isASCIIDigit(s[j]) { j = s.index(after: j) }
            }
            if j > digitStart, j < s.endIndex, s[j] == ";" {
                if let scalar = xmlScalar(s[digitStart..<j], hex: hex) {
                    out.append(Character(scalar))
                    i = s.index(after: j)
                    continue
                }
            }
        } else {
            let nameStart = j
            while j < s.endIndex, isASCIILetter(s[j]) { j = s.index(after: j) }
            if j > nameStart, j < s.endIndex, s[j] == ";" {
                let name = String(s[nameStart..<j])
                if let value = xmlEntities[name] {
                    out.append(value)
                } else {
                    out.append(contentsOf: s[amp...j])
                }
                i = s.index(after: j)
                continue
            }
        }
        out.append("&")
        i = s.index(after: amp)
    }
    return out
}

private func xmlScalar(_ digits: Substring, hex: Bool) -> Unicode.Scalar? {
    guard let cp = UInt32(digits, radix: hex ? 16 : 10) else { return nil }
    return Unicode.Scalar(cp)
}

private let xmlEntities: [String: String] = [
    "lt": "<",
    "gt": ">",
    "amp": "&",
    "quot": "\"",
    "apos": "'",
]

private let maxXmlDepth = 200

private func isASCIIDigit(_ c: Character) -> Bool {
    guard let v = c.asciiValue else { return false }
    return v >= 48 && v <= 57
}

private func isASCIIHex(_ c: Character) -> Bool {
    guard let v = c.asciiValue else { return false }
    return (v >= 48 && v <= 57) || (v >= 65 && v <= 70) || (v >= 97 && v <= 102)
}

private func isASCIILetter(_ c: Character) -> Bool {
    guard let v = c.asciiValue else { return false }
    return (v >= 65 && v <= 90) || (v >= 97 && v <= 122)
}

private struct XmlParser {
    let data: Data
    let bytes: UnsafeBufferPointer<UInt8>
    var i = 0
    var declaration: String?

    mutating func parse() throws -> XmlDocument {
        if startsWith(utf8BOM) { i = 3 }
        if startsWith(xmlDeclaration) {
            guard let end = find(piClose, from: i) else {
                throw XoppFormatError("Unclosed XML declaration")
            }
            declaration = string(from: i, to: end + 2)
            i = end + 2
        }
        skipSpace()
        let root = try parseElement(depth: 1)
        return XmlDocument(declaration: declaration, root: root)
    }

    mutating func parseNodes(depth: Int) throws -> [XmlNode] {
        var nodes: [XmlNode] = []
        while i < bytes.count {
            if startsWith(processingInstruction) {
                guard let end = find(piClose, from: i) else {
                    throw XoppFormatError("Unclosed processing instruction")
                }
                i = end + 2
                continue
            }
            if startsWith(commentOpen) {
                guard let end = find(commentClose, from: i + 4) else {
                    throw XoppFormatError("Unclosed comment")
                }
                nodes.append(.comment(XmlComment(string(from: i + 4, to: end))))
                i = end + 3
                continue
            }
            if startsWith(cdataOpen) {
                guard let end = find(cdataClose, from: i + 9) else {
                    throw XoppFormatError("Unclosed CDATA")
                }
                nodes.append(.text(XmlText(source: data, start: i + 9, end: end, cdata: true, needsEscape: true)))
                i = end + 3
                continue
            }
            if bytes[i] == UInt8(ascii: "<") {
                if i + 1 < bytes.count, bytes[i + 1] == UInt8(ascii: "/") { break }
                nodes.append(.element(try parseElement(depth: depth + 1)))
                continue
            }
            let start = i
            while i < bytes.count, bytes[i] != UInt8(ascii: "<") { i += 1 }
            nodes.append(.text(makeText(start: start, end: i)))
        }
        return nodes
    }

    mutating func parseElement(depth: Int) throws -> XmlElement {
        if depth > maxXmlDepth {
            throw XoppFormatError("XML nesting is too deep")
        }
        guard i < bytes.count, bytes[i] == UInt8(ascii: "<") else {
            throw XoppFormatError("Expected element at \(i)")
        }
        i += 1
        let nameStart = i
        while i < bytes.count, !isElementNameEnd(bytes[i]) { i += 1 }
        let nameByteCount = i - nameStart
        let name = string(from: nameStart, to: i)
        if name.isEmpty { throw XoppFormatError("Empty element name") }
        var attrs: [XmlAttr] = []
        while true {
            skipSpace()
            if i >= bytes.count { throw XoppFormatError("Unclosed element <\(name)>") }
            let mark = bytes[i]
            if mark == UInt8(ascii: ">") || mark == UInt8(ascii: "/") { break }
            let attrStart = i
            while i < bytes.count, !isAttributeNameEnd(bytes[i]) { i += 1 }
            let attrName = string(from: attrStart, to: i)
            skipSpace()
            if i >= bytes.count || bytes[i] != UInt8(ascii: "=") {
                throw XoppFormatError("Expected = after attribute \(attrName)")
            }
            i += 1
            skipSpace()
            if i >= bytes.count {
                throw XoppFormatError("Expected quote for \(attrName)")
            }
            let quote = bytes[i]
            if quote != UInt8(ascii: "\"") && quote != UInt8(ascii: "'") {
                throw XoppFormatError("Expected quote for \(attrName)")
            }
            i += 1
            let valueStart = i
            while i < bytes.count, bytes[i] != quote { i += 1 }
            if i >= bytes.count { throw XoppFormatError("Unclosed attribute \(attrName)") }
            let value = decodeXmlEntities(string(from: valueStart, to: i))
            i += 1
            attrs.append(XmlAttr(name: attrName, value: value))
        }
        if bytes[i] == UInt8(ascii: "/") {
            i += 1
            if i >= bytes.count || bytes[i] != UInt8(ascii: ">") {
                throw XoppFormatError("Expected /> for <\(name)>")
            }
            i += 1
            return XmlElement(name: name, attrs: attrs, children: [])
        }
        guard bytes[i] == UInt8(ascii: ">") else {
            throw XoppFormatError("Expected > for <\(name)>")
        }
        i += 1
        let children = try parseNodes(depth: depth)
        if !startsWith(closingTag(name)) {
            throw XoppFormatError("Unclosed element <\(name)>")
        }
        i += 2 + nameByteCount
        skipSpace()
        if i >= bytes.count || bytes[i] != UInt8(ascii: ">") {
            throw XoppFormatError("Expected > after </\(name)>")
        }
        i += 1
        return XmlElement(name: name, attrs: attrs, children: children)
    }

    func makeText(start: Int, end: Int) -> XmlText {
        let escape = contains(UInt8(ascii: "&"), from: start, to: end)
            || contains(UInt8(ascii: ">"), from: start, to: end)
        return XmlText(source: data, start: start, end: end, cdata: false, needsEscape: escape)
    }

    mutating func skipSpace() {
        while i < bytes.count, bytes[i] <= 32 { i += 1 }
    }

    func startsWith(_ literal: [UInt8]) -> Bool {
        if i + literal.count > bytes.count { return false }
        for offset in 0..<literal.count where bytes[i + offset] != literal[offset] {
            return false
        }
        return true
    }

    func find(_ pattern: [UInt8], from: Int) -> Int? {
        let n = pattern.count
        if n == 0 || from < 0 || from + n > bytes.count { return nil }
        var index = from
        let last = bytes.count - n
        while index <= last {
            if bytes[index] == pattern[0] {
                var matched = true
                for offset in 1..<n where bytes[index + offset] != pattern[offset] {
                    matched = false
                    break
                }
                if matched { return index }
            }
            index += 1
        }
        return nil
    }

    func contains(_ byte: UInt8, from: Int, to: Int) -> Bool {
        var index = from
        while index < to {
            if bytes[index] == byte { return true }
            index += 1
        }
        return false
    }

    func string(from: Int, to: Int) -> String {
        if from >= to || from < 0 || to > bytes.count { return "" }
        return String(decoding: bytes[from..<to], as: UTF8.self)
    }

    func closingTag(_ name: String) -> [UInt8] {
        var bytes = [UInt8]()
        bytes.reserveCapacity(name.utf8.count + 2)
        bytes.append(UInt8(ascii: "<"))
        bytes.append(UInt8(ascii: "/"))
        bytes.append(contentsOf: name.utf8)
        return bytes
    }
}

private func isElementNameEnd(_ byte: UInt8) -> Bool {
    byte <= 32 || byte == UInt8(ascii: "/") || byte == UInt8(ascii: ">")
}

private func isAttributeNameEnd(_ byte: UInt8) -> Bool {
    isElementNameEnd(byte) || byte == UInt8(ascii: "=")
}
