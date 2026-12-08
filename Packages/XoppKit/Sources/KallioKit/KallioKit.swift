/// KallioKit reads and writes the `.kallio` notebook format.
/// Spec: `kallio-qa/specs/kallio-format.md`. Foundation and zlib only, no other dependency,
/// so every Apple target (iPad, Mac) can use it.
public enum KallioKit {
    /// Major and minor version of the format this module writes.
    public static let formatVersion = (major: 1, minor: 0)
}
