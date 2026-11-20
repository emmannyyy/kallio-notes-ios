import Foundation

/// `read(data)` / `write(document)`. Gzip on the way out. The document's `saver`
/// keeps the page cache across calls.
public func read(data: Data) throws -> XoppDocument {
    try readXopp(data)
}

public func write(_ document: XoppDocument) throws -> Data {
    try document.saver.write(document)
}
