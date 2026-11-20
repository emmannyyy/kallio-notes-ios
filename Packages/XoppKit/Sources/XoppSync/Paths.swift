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

public func xoppObjectPath(ownerId: String, notebookId: String, version: Int) throws -> String {
    try assertObjectId(ownerId)
    try assertObjectId(notebookId)
    guard version >= 1 else { throw CloudFailure(message: "Version must be a positive integer.") }
    return "\(ownerId)/\(notebookId)/\(version).xopp"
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
