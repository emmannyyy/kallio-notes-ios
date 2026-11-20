import Foundation

/// A page or layer change. The operations themselves arrive with later milestones;
/// history already knows how to undo and redo one.
public protocol StructureStep: AnyObject {
    func undo(_ document: XoppDocument)
    func redo(_ document: XoppDocument)
}

private enum Step {
    case elements([Edit])
    case structure(StructureStep, pages: [Int])
}

/// Undo and redo for one open document. A step is one pen stroke, one eraser drag, or one structure change.
public final class History {
    private var undoStack: [Step] = []
    private var redoStack: [Step] = []
    private let limit: Int
    /// True when the last undo or redo moved pages or layers, so the view must relayout.
    public private(set) var structural = false

    public init(limit: Int = 100) {
        self.limit = limit
    }

    /// Drops both stacks. Used when a session replaces the open document.
    public func clear() {
        undoStack.removeAll()
        redoStack.removeAll()
        structural = false
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }
    public var undoCount: Int { undoStack.count }
    public var redoCount: Int { redoStack.count }

    /// The element edits the next undo would revert. Nil when the next undo is structural.
    public func peekUndoEdits() -> [Edit]? {
        if case .elements(let edits) = undoStack.last { return edits }
        return nil
    }

    /// The element edits the next redo would apply.
    public func peekRedoEdits() -> [Edit]? {
        if case .elements(let edits) = redoStack.last { return edits }
        return nil
    }

    /// The next undo moves pages or layers.
    public var undoIsStructural: Bool {
        if case .structure = undoStack.last { return true }
        return false
    }

    /// The next redo moves pages or layers.
    public var redoIsStructural: Bool {
        if case .structure = redoStack.last { return true }
        return false
    }

    public func push(_ edits: [Edit]) {
        if edits.isEmpty { return }
        pushStep(.elements(edits))
    }

    public func pushStructure(_ step: StructureStep, document: XoppDocument, pages: [Int]) {
        pushStep(.structure(step, pages: pages))
        document.bumpGeneration()
    }

    public func undo(_ document: XoppDocument) -> [Int] {
        guard let group = undoStack.popLast() else { return [] }
        let pages = revert(group, document)
        redoStack.append(group)
        structural = isStructure(group)
        return pages
    }

    public func redo(_ document: XoppDocument) -> [Int] {
        guard let group = redoStack.popLast() else { return [] }
        let pages = apply(group, document)
        undoStack.append(group)
        structural = isStructure(group)
        return pages
    }

    private func pushStep(_ step: Step) {
        undoStack.append(step)
        if undoStack.count > limit { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    private func isStructure(_ step: Step) -> Bool {
        if case .structure = step { return true }
        return false
    }

    private func apply(_ step: Step, _ document: XoppDocument) -> [Int] {
        switch step {
        case .elements(let edits):
            for edit in edits { applyEdit(document, edit) }
            return pagesOf(edits)
        case .structure(let structure, let pages):
            structure.redo(document)
            document.bumpGeneration()
            return pages
        }
    }

    private func revert(_ step: Step, _ document: XoppDocument) -> [Int] {
        switch step {
        case .elements(let edits):
            for edit in edits.reversed() { revertEdit(document, edit) }
            return pagesOf(edits)
        case .structure(let structure, let pages):
            structure.undo(document)
            document.bumpGeneration()
            return pages
        }
    }
}

private func pagesOf(_ edits: [Edit]) -> [Int] {
    var seen = Set<Int>()
    var pages: [Int] = []
    for edit in edits where seen.insert(edit.pageIndex).inserted {
        pages.append(edit.pageIndex)
    }
    return pages
}
