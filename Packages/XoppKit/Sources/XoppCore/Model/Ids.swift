import Foundation

/// Layer and element ids (kallio-format §3.4). Runtime and `.kallio` only: `.xopp` never carries them.

/// Random, never 0.
public func newElementId() -> UInt64 {
    var generator = SystemRandomNumberGenerator()
    var id: UInt64 = 0
    while id == 0 { id = generator.next() }
    return id
}

/// Lowercase UUID string, 8-4-4-4-12.
public func newPageId() -> String {
    UUID().uuidString.lowercased()
}
