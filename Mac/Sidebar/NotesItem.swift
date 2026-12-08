import Foundation

/// One row in the Notes panel: a folder on disk, or a notebook file in it.
struct NotesItem: Hashable {
    enum Kind: Hashable {
        case folder
        case notebook
    }

    /// Standardized file URL.
    let url: URL
    let kind: Kind
    /// The folder's name, or the notebook's file name without its extension.
    var name: String
}
