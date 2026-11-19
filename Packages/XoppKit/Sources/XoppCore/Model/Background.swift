public enum Background: Hashable, Sendable {
    case solid(color: Rgba, style: String, config: String)
    case pdf(pageIndex: Int, filename: String?, domain: String?)
    case pixmap(filename: String?, domain: String?)
}
