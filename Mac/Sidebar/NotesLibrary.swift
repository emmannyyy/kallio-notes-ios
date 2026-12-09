import Foundation
import XoppCore
import XoppKallio

/// The Mac library: one folder on disk, shown as a tree of folders and notebooks.
///
/// This is the whole file-system model. It has no AppKit views, so it can be unit
/// tested against a temporary folder.
final class NotesLibrary {
    static let shared = NotesLibrary()

    /// UserDefaults key holding the root folder path.
    static let rootKey = "kallio.mac.notesFolder"
    static let notebookExtensions: Set<String> = ["xopp", "kallio"]
    /// ~/Documents/Kallio Notes
    static let defaultRoot = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Documents", isDirectory: true)
        .appendingPathComponent("Kallio Notes", isDirectory: true)
    static let didChange = Notification.Name("KallioNotesLibraryDidChange")

    /// nil until the user picks one.
    private(set) var root: URL?

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        guard let path = defaults.string(forKey: Self.rootKey), !path.isEmpty else { return }
        let url = NotesLibrary.canonical(URL(fileURLWithPath: path))
        var isDirectory: ObjCBool = false
        // A folder that was moved or deleted by hand is not the root any more.
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              isDirectory.boolValue else { return }
        root = url
    }

    /// Creates the folder when `create`, stores the path and tells every panel.
    func setRoot(_ url: URL, create: Bool) throws {
        let target = NotesLibrary.canonical(url)
        if create {
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        }
        root = target
        defaults.set(target.path, forKey: Self.rootKey)
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    // MARK: - Listing

    /// The folder's direct children: visible sub-folders (not packages) and notebook
    /// files, folders first, each group in `localizedStandardCompare` order.
    func children(of folder: URL) throws -> [NotesItem] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .isHiddenKey]
        let contents = try FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: keys,
            options: []
        )
        var items: [NotesItem] = []
        for url in contents {
            let fileName = url.lastPathComponent
            guard !fileName.hasPrefix(".") else { continue }
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            if values.isHidden == true { continue }
            if values.isDirectory == true {
                if values.isPackage == true { continue }
                items.append(NotesItem(url: NotesLibrary.canonical(url), kind: .folder, name: fileName))
            } else {
                guard Self.notebookExtensions.contains(url.pathExtension.lowercased()) else { continue }
                items.append(NotesItem(
                    url: NotesLibrary.canonical(url),
                    kind: .notebook,
                    name: url.deletingPathExtension().lastPathComponent
                ))
            }
        }
        return items.sorted { left, right in
            if left.kind != right.kind { return left.kind == .folder }
            return left.name.localizedStandardCompare(right.name) == .orderedAscending
        }
    }

    /// `folder/base.ext` if that name is free, else `base 2.ext`, `base 3.ext`, …
    /// `ext == nil` is for folders, whose dots belong to their name.
    func uniqueURL(in folder: URL, base: String, ext: String?) -> URL {
        let existing = Set(
            ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
                .map { $0.lowercased() }
        )
        func fileName(_ number: Int) -> String {
            let stem = number == 1 ? base : "\(base) \(number)"
            guard let ext else { return stem }
            return "\(stem).\(ext)"
        }
        var number = 1
        while true {
            let candidate = fileName(number)
            if !existing.contains(candidate.lowercased()) {
                return folder.appendingPathComponent(candidate)
            }
            number += 1
        }
    }

    // MARK: - Creating

    @discardableResult
    func createNotebook(in folder: URL, whiteboard: Bool) throws -> URL {
        let document = whiteboard ? whiteboardDocument() : blankLinedDocument()
        let url = uniqueURL(in: folder, base: whiteboard ? "Whiteboard" : "Untitled", ext: "kallio")
        // Writes a temporary file and renames it into place (amendment G1).
        _ = try KallioNotebook.create(
            at: url,
            from: document,
            notebookId: nil,
            input: KallioSaveInput(
                title: url.deletingPathExtension().lastPathComponent,
                generator: KallioSaver.generator
            )
        )
        return url
    }

    @discardableResult
    func createFolder(in folder: URL) throws -> URL {
        let url = uniqueURL(in: folder, base: "New Folder", ext: nil)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }

    // MARK: - Renaming and moving

    @discardableResult
    func rename(_ item: NotesItem, to newName: String) throws -> URL {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw NotesError.emptyName }
        guard !trimmed.contains("/"), !trimmed.contains(":"), !trimmed.hasPrefix(".") else {
            throw NotesError.invalidName
        }

        let oldURL = NotesLibrary.canonical(item.url)
        let currentName = oldURL.lastPathComponent
        // A notebook keeps its extension; a folder's dots are part of its name.
        let newFileName: String
        switch item.kind {
        case .folder:
            newFileName = trimmed
        case .notebook:
            let ext = oldURL.pathExtension
            newFileName = ext.isEmpty ? trimmed : "\(trimmed).\(ext)"
        }

        guard newFileName != currentName else { return oldURL }

        // A rename that only changes letter case is always allowed, and never clashes
        // with itself on a case-insensitive file system.
        let changesCaseOnly = currentName.lowercased() == newFileName.lowercased()
        if !changesCaseOnly, Self.isTaken(newFileName, in: oldURL.deletingLastPathComponent()) {
            throw NotesError.nameTaken
        }

        let newURL = oldURL.deletingLastPathComponent().appendingPathComponent(newFileName)
        try Self.coordinatedMove(from: oldURL, to: newURL)
        return NotesLibrary.canonical(newURL)
    }

    @discardableResult
    func move(_ item: NotesItem, into folder: URL) throws -> URL {
        let source = NotesLibrary.canonical(item.url)
        let destinationFolder = NotesLibrary.canonical(folder)
        guard let root, NotesLibrary.isInside(destinationFolder, root) else { throw NotesError.notInsideRoot }
        if source.deletingLastPathComponent() == destinationFolder { return source }
        if item.kind == .folder, NotesLibrary.isInside(destinationFolder, source) {
            throw NotesError.moveIntoSelf
        }

        let base: String
        let ext: String?
        switch item.kind {
        case .folder:
            base = source.lastPathComponent
            ext = nil
        case .notebook:
            base = source.deletingPathExtension().lastPathComponent
            ext = source.pathExtension
        }
        let destination = uniqueURL(in: destinationFolder, base: base, ext: ext)
        try Self.coordinatedMove(from: source, to: destination)
        return NotesLibrary.canonical(destination)
    }

    // MARK: - Deleting

    /// Puts the item in the OS Trash, so the user can put it back from Finder.
    @discardableResult
    func trash(_ item: NotesItem) throws -> URL? {
        let target = NotesLibrary.canonical(item.url)
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        var trashError: Error?
        var resultingURL: NSURL?
        coordinator.coordinate(writingItemAt: target, options: .forDeleting, error: &coordinationError) { url in
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: &resultingURL)
            } catch {
                trashError = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let trashError { throw trashError }
        return resultingURL as URL?
    }

    // MARK: - Paths

    static func canonical(_ url: URL) -> URL {
        url.resolvingSymlinksInPath().standardizedFileURL
    }

    /// Equal, or inside `base` proper: `Math 2` is not inside `Math`.
    static func isInside(_ url: URL, _ base: URL) -> Bool {
        let path = canonical(url).path
        let basePath = canonical(base).path
        return path == basePath || path.hasPrefix(basePath + "/")
    }

    private static func isTaken(_ fileName: String, in folder: URL) -> Bool {
        let contents = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return contents.contains { $0.lowercased() == fileName.lowercased() }
    }

    /// A plain `FileManager.moveItem` does not tell `NSDocument`, so renames and moves
    /// go through file coordination: an open notebook then follows its file by itself.
    private static func coordinatedMove(from source: URL, to destination: URL) throws {
        let coordinator = NSFileCoordinator()
        var coordinationError: NSError?
        var moveError: Error?
        coordinator.coordinate(
            writingItemAt: source, options: .forMoving,
            writingItemAt: destination, options: .forReplacing,
            error: &coordinationError
        ) { from, to in
            coordinator.item(at: from, willMoveTo: to)
            do {
                try FileManager.default.moveItem(at: from, to: to)
            } catch {
                moveError = error
            }
            coordinator.item(at: from, didMoveTo: to)
        }
        if let coordinationError { throw coordinationError }
        if let moveError { throw moveError }
    }
}

enum NotesError: Error, Equatable {
    case emptyName
    case invalidName
    case nameTaken
    case notInsideRoot
    case moveIntoSelf
}
