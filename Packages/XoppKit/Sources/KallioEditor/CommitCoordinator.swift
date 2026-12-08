import QuartzCore
import XoppCore
import XoppRender

/// Pen-up: model edit (revision + 1) → append into tiles → clear the wet overlay, one transaction.
/// If the stroke cannot be appended, the caller re-renders the crossed tiles and keeps the overlay until they land.
public final class CommitCoordinator {
    public private(set) var history: History
    private var document: XoppDocument
    private var publishedUndo = false
    private var publishedRedo = false
    public var onHistory: ((Bool, Bool) -> Void)?
    public var onEdit: (() -> Void)?

    public init(document: XoppDocument, history: History? = nil) {
        self.document = document
        self.history = history ?? History()
    }

    public var undoCount: Int { history.undoCount }
    public var redoCount: Int { history.redoCount }
    public var canUndo: Bool { history.canUndo }
    public var canRedo: Bool { history.canRedo }

    public func reset(document: XoppDocument) {
        self.document = document
        let wasUndo = publishedUndo
        let wasRedo = publishedRedo
        history.clear()
        publishedUndo = false
        publishedRedo = false
        if wasUndo || wasRedo {
            onHistory?(false, false)
        }
    }

    public func peekUndoStrokes() -> [(page: Int, layer: Int, stroke: Stroke)] {
        strokes(in: history.peekUndoEdits())
    }

    public func peekRedoStrokes() -> [(page: Int, layer: Int, stroke: Stroke)] {
        strokes(in: history.peekRedoEdits())
    }

    /// `append` runs after the stroke is in the model. The third value is the page revision
    /// from before the insert. `renderNow` paints up to four tiles on this thread.
    /// `holdWet` keeps the overlay for tiles that will arrive later.
    public func commit(
        pageIndex: Int,
        stroke: Stroke,
        layer: Int? = nil,
        append: (Stroke, Int, Int) -> AppendStrokeResult,
        renderNow: (Int, [TileIndex]) -> [TileIndex],
        clearWet: () -> Void,
        holdWet: (Int, [TileIndex]) -> Void
    ) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let before = pageIndex < document.pages.count ? document.pages[pageIndex].revision : 0
        do {
            let edit = try insertStroke(document, pageIndex: pageIndex, stroke: stroke, preferredLayer: layer)
            history.push([edit])
            let result = append(stroke, edit.layerIndex, before)
            if result.needsTiles {
                // No tiles under the pen. Leave the overlay; the caller syncs and clears it
                // when the bitmaps land, so the stroke does not vanish for a second.
            } else if result.committed || result.missed.isEmpty {
                clearWet()
            } else if result.missed.count <= 4 {
                let pending = renderNow(pageIndex, result.missed)
                if pending.isEmpty {
                    clearWet()
                } else {
                    holdWet(pageIndex, pending)
                }
            } else {
                holdWet(pageIndex, result.missed)
            }
        } catch {
            clearWet()
        }
        CATransaction.commit()
        publishHistory()
        onEdit?()
    }

    public func push(_ edits: [Edit]) {
        history.push(edits)
        publishHistory()
        onEdit?()
    }

    /// Page and layer edits. Goes through the same publish as an element edit, so the
    /// Undo button tracks the last structural step.
    public func pushStructure(_ step: StructureStep, pages: [Int]) {
        history.pushStructure(step, document: document, pages: pages)
        publishHistory()
        onEdit?()
    }

    @discardableResult
    public func undo() -> [Int] {
        let pages = history.undo(document)
        publishHistory()
        onEdit?()
        return pages
    }

    @discardableResult
    public func redo() -> [Int] {
        let pages = history.redo(document)
        publishHistory()
        onEdit?()
        return pages
    }

    private func publishHistory() {
        let undo = history.canUndo
        let redo = history.canRedo
        guard undo != publishedUndo || redo != publishedRedo else { return }
        publishedUndo = undo
        publishedRedo = redo
        onHistory?(undo, redo)
    }

    /// The fast tile path is only "one stroke was appended". A move, paste, duplicate,
    /// resize, or recolour also has `removed` (or more than one stroke) and must
    /// repaint every tile it used to occupy.
    private func strokes(in edits: [Edit]?) -> [(page: Int, layer: Int, stroke: Stroke)] {
        guard let edits, edits.count == 1 else { return [] }
        let edit = edits[0]
        guard edit.removed.isEmpty, edit.inserted.count == 1, let stroke = edit.inserted[0].model.stroke else {
            return []
        }
        return [(edit.pageIndex, edit.layerIndex, stroke)]
    }
}
