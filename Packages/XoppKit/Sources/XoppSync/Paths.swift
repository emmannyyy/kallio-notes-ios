import Foundation

func assertObjectId(_ id: String) throws {
    let parts = id.split(separator: "-", omittingEmptySubsequences: false)
    let lengths = [8, 4, 4, 4, 12]
    guard parts.count == 5 else { throw CloudFailure(message: "Notebook path id is not a uuid.") }
    for (part, length) in zip(parts, lengths) {
        guard part.count == length, part.allSatisfy(\.isHexDigit) else {
            throw CloudFailure(message: "Notebook path id is not a uuid.")
        }
    }
}

public func xoppObjectPath(ownerId: String, notebookId: String, version: Int, suffix: String? = nil) throws -> String {
    try assertObjectId(ownerId)
    try assertObjectId(notebookId)
    guard version >= 1 else { throw CloudFailure(message: "Version must be a positive integer.") }
    if let suffix {
        let token = suffix.lowercased()
        guard token.count == 8, token.allSatisfy(\.isHexDigit) else {
            throw CloudFailure(message: "Object suffix must be 8 hex characters.")
        }
        return "\(ownerId)/\(notebookId)/v\(version)-\(token).xopp"
    }
    return "\(ownerId)/\(notebookId)/\(version).xopp"
}

/// Eight hex characters so two devices that both read the same version do not share one object name.
public func randomObjectSuffix() -> String {
    String(format: "%08x", UInt32.random(in: 0...UInt32.max))
}

public func pdfObjectPath(ownerId: String, notebookId: String) throws -> String {
    try assertObjectId(ownerId)
    try assertObjectId(notebookId)
    return "\(ownerId)/\(notebookId)/background.pdf"
}

public func notebookFolder(ownerId: String, notebookId: String) throws -> String {
    try assertObjectId(ownerId)
    try assertObjectId(notebookId)
    return "\(ownerId)/\(notebookId)"
}

public func thumbObjectPath(ownerId: String, notebookId: String, ext: String) throws -> String {
    try assertObjectId(ownerId)
    try assertObjectId(notebookId)
    return "\(ownerId)/\(notebookId)/thumb.\(ext)"
}
