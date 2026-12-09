import Foundation
import XoppCore

/// `.xopp` bytes of a stored `.kallio`, for places that still need `.xopp` (the cloud, sharing).
public enum KallioXopp {
    /// Opens its own notebook (never shared with a session) and loads every page, on the calling
    /// queue. Throws when a page cannot be read, so a damaged notebook is never turned into a
    /// `.xopp` with empty pages.
    public static func bytes(fromKallioAt url: URL) throws -> Data {
        let notebook = try KallioNotebook.open(url)
        let document = notebook.document
        for page in document.pages {
            page.load()
            if let damage = page.damage { throw KallioOpenError.damaged(damage) }
        }
        return try write(document)
    }
}
