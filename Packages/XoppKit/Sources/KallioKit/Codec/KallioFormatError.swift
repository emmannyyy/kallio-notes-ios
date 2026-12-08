import Foundation

/// Why a `.kallio` value could not be read.
public enum KallioFormatError: Error, Equatable {
    /// The bytes of a page entry do not follow spec §4 (bad wire data).
    case corruptPage(String)
    /// The manifest breaks spec §3; the message names the key or page.
    case invalidManifest(String)
}
