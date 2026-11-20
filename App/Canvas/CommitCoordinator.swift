import QuartzCore
import XoppCore
import XoppRender

/// Pen-up: model edit (revision + 1) → append into tiles → clear the wet overlay, one transaction.
/// If the stroke cannot be appended, the caller re-renders the crossed tiles and keeps the overlay until they land.
final class CommitCoordinator {
    private(set) var history: History
    private var document: XoppDocument
    private var publishedUndo = false
    private var publishedRedo = false
    var onHistory: ((Bool, Bool) -> Void)?
    var onEdit: (() -> Void)?

    init(document: XoppDocument, history: History? = nil) {
        self.document = document
        self.history = history ?? History()
    }

    var undoCount: Int { history.undoCount }
    var redoCount: Int { history.redoCount }
    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }

    func reset(document: XoppDocument) {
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

    func peekUndoStrokes() -> [(page: Int, layer: Int, stroke: Stroke)] {
        strokes(in: history.peekUndoEdits())
    }

    func peekRedoStrokes() -> [(page: Int, layer: Int, stroke: Stroke)] {
        strokes(in: history.peekRedoEdits())
    }

    /// `append` runs after the stroke is in the model. The third value is the page revision
    /// from before the insert. `renderNow` paints up to four tiles on this thread.
    /// `holdWet` keeps the overlay for tiles that will arrive later.
    func commit(
        pageIndex: Int,
        stroke: Stroke,
        append: (Stroke, Int, Int) -> AppendStrokeResult,
        renderNow: (Int, [TileIndex]) -> [TileIndex],
        clearWet: () -> Void,
        holdWet: (Int, [TileIndex]) -> Void
    ) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let before = pageIndex < document.pages.count ? document.pages[pageIndex].revision : 0
        do {
            let edit = try insertStroke(document, pageIndex: pageIndex, stroke: stroke)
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

    func push(_ edits: [Edit]) {
        history.push(edits)
        publishHistory()
        onEdit?()
    }

    @discardableResult
    func undo() -> [Int] {
        let pages = history.undo(document)
        publishHistory()
        onEdit?()
        return pages
    }

    @discardableResult
    func redo() -> [Int] {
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

    private func strokes(in edits: [Edit]?) -> [(page: Int, layer: Int, stroke: Stroke)] {
        guard let edits else { return [] }
        var found: [(page: Int, layer: Int, stroke: Stroke)] = []
        for edit in edits {
            for piece in edit.inserted {
                if let stroke = piece.model.stroke {
                    found.append((edit.pageIndex, edit.layerIndex, stroke))
                }
            }
        }
        return found
    }
}
