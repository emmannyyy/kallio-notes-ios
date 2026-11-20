public final class XoppDocument {
    public var creator: String
    public var fileversion: Int
    public var title: String
    public var pages: [Page]
    public let xml: XmlDocument
    /// Page-byte cache for later saves. One writer per document.
    public let saver = XoppWriter()
    /// Bumped on every edit, undo, and redo. Page revisions cannot answer
    /// "is the file on disk current?" because a delete makes their sum go down.
    public private(set) var generation = 0
    /// Bumped whenever the page list changes (insert, delete, move, and their undo and redo).
    /// Anything cached by page index must be dropped when this changes.
    public private(set) var structureGeneration = 0

    func bumpGeneration() {
        generation += 1
    }

    func bumpStructure() {
        structureGeneration += 1
    }

    public init(creator: String, fileversion: Int, title: String, pages: [Page], xml: XmlDocument) {
        self.creator = creator
        self.fileversion = fileversion
        self.title = title
        self.pages = pages
        self.xml = xml
    }
}
