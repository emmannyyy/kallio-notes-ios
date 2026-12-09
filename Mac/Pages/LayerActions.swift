import Foundation
import XoppCore

/// The Layers panel's commands (PAG-11–PAG-16), as the model sees them. Nothing here shows UI:
/// the panel asks, the editor confirms, and the tests call these directly.
///
/// Adding, renaming, moving and deleting are undo steps, pushed through `InkController.pushStructure`.
/// `setLayerVisible` is not a step in XoppCore (visibility is not saved), so it takes the
/// `visibilityChanged` path instead: the caller marks the document edited and repaints the page.
struct LayerActions {
    let model: XoppDocument
    /// `InkController.pushStructure`: the step is already applied to `model`.
    let push: (StructureStep, [Int]) -> Void
    /// A layer was hidden or shown: repaint the page and let the file record `KLayer.hidden`.
    let visibilityChanged: (Int) -> Void
    /// A read-only notebook, or a damaged page, takes no layer edits.
    let isEditable: (Page) -> Bool

    private func page(_ index: Int) -> Page? {
        guard model.pages.indices.contains(index) else { return nil }
        let page = model.pages[index]
        page.load()
        return page
    }

    func canEdit(_ pageIndex: Int) -> Bool {
        guard let page = page(pageIndex) else { return false }
        return isEditable(page)
    }

    /// The layer the page edits into: the chosen one, else the top one that is not "Tape".
    func activeIndex(_ page: Page) -> Int {
        let fallback = unchosenLayerIndex(page)
        guard let chosen = page.activeLayer, page.layers.indices.contains(chosen) else { return fallback }
        return chosen
    }

    func canDelete(_ pageIndex: Int, _ index: Int) -> Bool {
        guard let page = page(pageIndex), page.layers.indices.contains(index) else { return false }
        return page.layers.count > 1
    }

    /// `deleteLayer` replaces a lone layer with a blank one instead of returning nil, so the
    /// "at least one layer" rule is enforced here.
    @discardableResult
    func delete(_ pageIndex: Int, _ index: Int) -> Bool {
        guard canEdit(pageIndex), canDelete(pageIndex, index),
              let step = try? deleteLayer(model, pageIndex: pageIndex, index) else { return false }
        push(step, [pageIndex])
        return true
    }

    @discardableResult
    func add(_ pageIndex: Int) -> Bool {
        guard canEdit(pageIndex), let step = try? addLayer(model, pageIndex: pageIndex, placement: .above) else {
            return false
        }
        push(step, [pageIndex])
        return true
    }

    @discardableResult
    func rename(_ pageIndex: Int, _ index: Int, _ name: String) -> Bool {
        guard canEdit(pageIndex),
              let step = try? renameLayer(model, pageIndex: pageIndex, index, name) else { return false }
        push(step, [pageIndex])
        return true
    }

    /// Up is `index + 1` (layers stack towards the top of the list), down is `index - 1`.
    @discardableResult
    func move(_ pageIndex: Int, _ index: Int, to destination: Int) -> Bool {
        guard canEdit(pageIndex),
              let step = try? moveLayer(model, pageIndex: pageIndex, from: index, to: destination) else {
            return false
        }
        push(step, [pageIndex])
        return true
    }

    /// The clicked row becomes the page's editing layer. A hidden layer is shown, so the user can
    /// see what they are about to write on.
    @discardableResult
    func select(_ pageIndex: Int, _ index: Int) -> Bool {
        guard canEdit(pageIndex), let page = page(pageIndex), page.layers.indices.contains(index) else {
            return false
        }
        page.activeLayer = index
        guard !page.layers[index].visible else { return true }
        return setVisible(pageIndex, index, true)
    }

    @discardableResult
    func setVisible(_ pageIndex: Int, _ index: Int, _ visible: Bool) -> Bool {
        guard canEdit(pageIndex), let page = page(pageIndex), page.layers.indices.contains(index) else {
            return false
        }
        guard page.layers[index].visible != visible else { return false }
        setLayerVisible(page, index, visible)
        visibilityChanged(pageIndex)
        return true
    }

    func toggle(_ pageIndex: Int, _ index: Int) -> Bool {
        guard let page = page(pageIndex), page.layers.indices.contains(index) else { return false }
        return setVisible(pageIndex, index, !page.layers[index].visible)
    }
}
