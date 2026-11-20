public final class XoppDocument {
    public var creator: String
    public var fileversion: Int
    public var title: String
    public var pages: [Page]
    public let xml: XmlDocument
    /// Page-byte cache for later saves. One writer per document.
    public let saver = XoppWriter()

    public init(creator: String, fileversion: Int, title: String, pages: [Page], xml: XmlDocument) {
        self.creator = creator
        self.fileversion = fileversion
        self.title = title
        self.pages = pages
        self.xml = xml
    }
}
