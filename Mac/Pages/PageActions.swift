import Foundation
import XoppCore

/// One page command from the Journal menu or the Pages sidebar (card 007).
enum PageCommand {
    case insertBefore
    case insertAfter
    case duplicate
    case delete
    case moveUp
    case moveDown
}

/// Applies a page command to the model and records exactly one undo step through `push`
/// (`InkController.pushStructure`). It never shows UI: the callers confirm a delete and open
/// the paper sheet.
struct PageActions {
    let model: XoppDocument
    /// `InkController.pushStructure`: the step is already applied to `model`.
    let push: (StructureStep, [Int]) -> Void

    /// Applies `command` to page `index` and returns the page to show afterwards, or nil when
    /// nothing changed (delete of the only page, move up of the first page, …).
    @discardableResult
    func run(_ command: PageCommand, at index: Int) throws -> Int? {
        switch command {
        case .insertBefore:
            guard model.pages.indices.contains(index) else { return nil }
            let step = try insertBlankPage(model, index, like: index)
            push(step, [])
            return index
        case .insertAfter:
            guard model.pages.indices.contains(index) else { return nil }
            let step = try insertBlankPage(model, index + 1, like: index)
            push(step, [])
            return index + 1
        case .duplicate:
            guard isUndamaged(index) else { return nil }
            let step = try duplicatePage(model, index)
            push(step, [])
            return index + 1
        case .delete:
            guard let step = deletePage(model, index) else { return nil }
            push(step, [])
            return max(0, min(index, model.pages.count - 1))
        case .moveUp:
            guard let step = movePage(model, from: index, to: index - 1) else { return nil }
            push(step, [])
            return index - 1
        case .moveDown:
            guard let step = movePage(model, from: index, to: index + 1) else { return nil }
            push(step, [])
            return index + 1
        }
    }

    /// Moves `indexes` as one block to the gap before `destination` (0…count, as a
    /// `NSCollectionView` `.before` drop index). Returns the block's new first page.
    @discardableResult
    func move(_ indexes: [Int], to destination: Int) -> Int? {
        guard let moved = movePages(model, indexes, to: destination) else { return nil }
        push(moved.step, [])
        return moved.at
    }

    /// Deletes several pages as one undo step. The caller has already confirmed. Returns the
    /// page to show, or nil when at least one page would remain but none was selected.
    @discardableResult
    func delete(_ indexes: [Int]) -> Int? {
        let picked = indexes.filter { model.pages.indices.contains($0) }.sorted()
        guard let first = picked.first, let step = deletePages(model, picked) else { return nil }
        push(step, [])
        return max(0, min(first, model.pages.count - 1))
    }

    /// Gives page `index` new paper. False when the page is a PDF or image, or nothing changed.
    @discardableResult
    func setPaper(
        at index: Int,
        style: String,
        color: String,
        size: (width: Double, height: Double)?
    ) throws -> Bool {
        guard isUndamaged(index) else { return false }
        guard let step = try changePagePaper(model, index, style: style, color: color, size: size) else {
            return false
        }
        push(step, [index])
        return true
    }

    private func isUndamaged(_ index: Int) -> Bool {
        guard model.pages.indices.contains(index) else { return false }
        let page = model.pages[index]
        page.load()
        return page.damage == nil
    }
}
