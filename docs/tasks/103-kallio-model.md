# 103 — Model: stable ids, lazy pages, deferred XML nodes (XoppCore)

Worktree: `/Volumes/Regular Files/Repos/kallio-qa/wt/ios-f103`, branch `kallio/103-model`.
Spec: `/Volumes/Regular Files/Repos/kallio-qa/specs/kallio-format.md` §3.4 (ids) and §0 (why pages load lazily).
Rules: `docs/tasks/1xx-RULES.md` in this repo.

## Why

The iPad's in-memory notebook (`XoppDocument` → `Page` → `Layer` → `Element`) is backed by an XML tree: every page,
layer and element has an `XmlElement` node, and edits splice those nodes. The new `.kallio` file (card 104 builds the
reader and writer) needs three things from this model that it does not have yet:

1. **Stable ids**: a page id (UUID string) and a 64-bit id on every layer and element, kept when an element is moved
   or restyled, new when it is copied or cut into pieces.
2. **Lazy pages**: a page can be created from its size and background only; its layers are loaded the first time
   anything needs them. Opening a 500-page notebook must not build 500 pages of strokes.
3. **Deferred XML nodes**: an element's XML node can be created empty with a closure that fills its attributes and
   children on first access. Building `.xopp` text for every stroke at load would cost hundreds of milliseconds on a
   dense page; most nodes are never serialised.

This card changes only `XoppCore` and its tests. Nothing reads `.kallio` yet.

## Files

Create:
- `Packages/XoppKit/Sources/XoppCore/Model/Ids.swift`
- `Packages/XoppKit/Tests/XoppCoreTests/KallioModelTests.swift`

Change:
- `Packages/XoppKit/Sources/XoppCore/Model/Elements.swift` (ids on `Stroke`, `TextBox`, `ImageBox`; `PayloadRef` provider)
- `Packages/XoppKit/Sources/XoppCore/Model/Layer.swift` (id)
- `Packages/XoppKit/Sources/XoppCore/Model/Page.swift` (id, lazy loading, damage)
- `Packages/XoppKit/Sources/XoppCore/Xml/XmlNode.swift` (deferred fill on `XmlElement`)
- `Packages/XoppKit/Sources/XoppCore/Edit/Transform.swift`, `Edit/Objects.swift`, `Ink/ShapeEdit.swift`,
  `Edit/Structure.swift` (carry ids, rules 6–8)
- `Packages/XoppKit/Sources/XoppRender/Page/PageSnapshot.swift` (carry the stroke id, rule 7)
- `Packages/XoppKit/Sources/XoppCore/Format/ElementXml.swift`, `Format/ModelSignature.swift`,
  `Geometry/ElementBox.swift` (provided payloads, rule 5)

## API

```swift
// Ids.swift
/// Random, never 0 (SystemRandomNumberGenerator; loop until non-zero).
public func newElementId() -> UInt64
/// Lowercase UUID string, 8-4-4-4-12 (`UUID().uuidString.lowercased()`).
public func newPageId() -> String

// Elements.swift
public final class Stroke {      // existing class; add:
    public let id: UInt64
    // init gains a LAST parameter `id: UInt64 = newElementId()`; every existing argument keeps its place.
}
public final class TextBox { public let id: UInt64 }   // same: last init parameter `id: UInt64 = newElementId()`
public final class ImageBox { public let id: UInt64 }  // same
extension Element {
    /// The element's id; nil for `.unknown`.
    public var id: UInt64? { get }
    /// The same element with another id (a new object with every other field equal). `.unknown` is returned as is.
    public func withId(_ id: UInt64) -> Element
}
public final class PayloadRef {  // existing; add:
    /// A payload whose bytes come from elsewhere (a `.kallio` asset). `textNodes` is empty.
    public init(provider: @escaping @Sendable () -> Data?)
    /// True when made with `init(provider:)`.
    public var isProvided: Bool { get }
    // decodedData(): with a provider, returns provider() ?? Data().
    // text: with a provider, the base64 of provider() (no line breaks), "" when nil.
}

// Layer.swift
public final class Layer {       // existing; add:
    public var id: UInt64        // init gains a LAST parameter `id: UInt64 = newElementId()`
}

// Page.swift
public protocol PageContentLoader: AnyObject {
    /// Called at most once per page, on the main thread, the first time the page's `layers` or `node`
    /// children/attributes are needed. Returns the page's layers (each with its node), or throws to mark the page
    /// damaged. Must not touch `page.layers` or `page.node`.
    func loadLayers(for page: Page) throws -> [Layer]
}
public final class Page {        // existing; add:
    public var id: String                         // init gains a LAST parameter `id: String = newPageId()`
    /// Lazy page: nothing is loaded until needed. `backgroundNode` is the page's `<background>` element.
    public init(lazyId id: String, width: Double, height: Double, background: Background,
                backgroundNode: XmlElement, loader: PageContentLoader)
    public var isLoaded: Bool { get }             // true for every eager page, and for a lazy page once loaded
    public private(set) var damage: String?       // set when the loader threw; the page then has no layers
    /// Loads now if it is not loaded yet (same as touching `layers`).
    public func load()
}

// XmlNode.swift
public final class XmlElement {  // existing; add:
    /// An element whose attributes and children are produced by `fill` on first access to `attrs` or `children`
    /// (read or write). `fill` runs at most once, then is released.
    public init(name: String, deferred fill: @escaping () -> (attrs: [XmlAttr], children: [XmlNode]))
    public var isFilled: Bool { get }
}
```

## Behaviour (numbered rules)

1. `XmlElement.attrs` and `children` become computed properties over private storage. Every getter and setter first
   runs the pending `fill` (if any), stores its result, sets the closure to nil, then proceeds. `value(forAttribute:)`
   goes through `attrs`. Eager elements (`init(name:attrs:children:)`) behave exactly as today. Main thread only, like
   the rest of the tree (no locks). `cloneElement(_ XmlElement)` fills first, so a clone is always eager.
2. `Stroke ==` keeps comparing content only, **not** `id`. `TextBox`/`ImageBox` have no `==` today; do not add one.
3. `Page.init(... , id:)` (eager) behaves exactly as today. A **lazy** page:
   - stores `width`, `height`, `background`, `id` at once; these never trigger loading;
   - its `node` is a `XmlElement(name: "page", deferred:)` whose fill (a) calls `loader.loadLayers(for: self)`,
     (b) stores the layers, (c) returns attrs `width`/`height` formatted with `formatCreateNumber` and children
     `[.element(backgroundNode)] + layers.map { .element($0.node) }`;
   - `layers` (get and set) and `load()` force that fill (touch `node.children`);
   - the fill must not capture the page strongly (use `[unowned self]` or `weak`), so there is no retain cycle;
   - loading does **not** bump `revision` and does not change `activeLayer`;
   - if the loader throws, `damage` = the error's description, `layers` = `[]`, and the node's children are just the
     background. (Cards 104–105 keep damaged pages from being edited or overwritten.)
4. `Page.node` keeps its type (`XmlElement`). Change `public let node` only if needed to make rule 3 work; the
   public API stays source-compatible (`page.node` still compiles everywhere).
5. `PayloadRef(provider:)`: `textNodes == []`, `textNode == nil`, `isProvided == true`; `decodedData()` calls the
   provider each time (no caching here; the caller caches); `text` = `provider()?.base64EncodedString() ?? ""`.
   Existing initialisers are unchanged and `isProvided == false` for them. **Every reader of payload text must handle
   a provided payload**, or images and formulas export empty:
   - `ElementXml.swift` `payloadNodes`: when `payload.isProvided`, return `[.text(XmlText(payload.text))]` (today it
     returns an empty text node when `textNodes` is empty);
   - `ModelSignature.swift` `payloadCharacters` (or whatever reads the payload there): use `payload.text` when
     `isProvided`;
   - `Geometry/ElementBox.swift` `imagePixelSize`: when `isProvided`, read `decodedData()` directly (no base64
     round trip);
   - grep for every other use of `.textNodes`, `.textNode` and `payload.text` in `Sources/` and `App/` and list them
     in the PR body with what you did.
   `changePagePaper` (rule 8) re-parses the page from a cloned node: images on such a page must keep their
   `PayloadRef` (carry the old `ImageBox.payload` by position along with the id), not a base64 copy.
6. **Ids kept** (pass `id: old.id`) in `Transform.swift`: `translateElement`, `resizeImage`, `recolorElement`,
   `transformElement`, `rotateElement` (via `transformElement`), `setStrokeWidth`, `setTextSize`, `scaleElement`;
   in `Objects.swift`: both `revisedText` functions (and any other function there that edits an existing element);
   in `ShapeEdit.swift`: `strokeWithShape`.
   **New ids** (leave the default): `cloneElement(_ Element)` (copy/paste/duplicate), `Objects.swift` functions that
   create a brand-new text or image, eraser pieces (`Ink/Eraser.swift`, `EraseEdits.swift`), shapes and pen strokes.
   Before changing, read each function to be sure which kind it is; list your decisions in the PR body.
7. `XoppRender/Page/PageSnapshot.swift` line ~34 builds a `Stroke` from an existing one for drawing: pass its id.
8. `Structure.swift` and `Objects.swift`:
   - `Page` gets `public var backgroundElement: XmlElement { get }`: for an eager page, the `<background>` child of
     `node` (as today); for a lazy page, the `backgroundNode` it was made with, **without loading the page**. Change
     `carryPdfFilename` and `backgroundForInsert` to use it, and `makeInsertedPage` to read the source size from
     `source.width`/`source.height` (formatted with `formatCreateNumber`) instead of `source.node` attributes, so
     inserting a page or deleting the first PDF page does not load lazy pages.
   - `Objects.swift` `usesWrap` (it scans every page's layers): only look at pages where `isLoaded` is true.
   - `Objects.swift` `createTexImage` (and any helper that builds the replacement for an edited formula): add an
     `id: UInt64 = newElementId()` parameter so editing a formula can keep its id (the app's `LatexDialog` can pass
     the old id later).
   - `changePagePaper`: the new page keeps the old page's `id`; its layers take the old layers' ids by position, and
     every element takes the id of the element at the same position in the same old layer (use `withId`). The page
     is re-parsed from a clone, so counts and order match; if they don't (they always should), keep the new ids.
   - `duplicatePageModel`, `makeInsertedPage`, `makeTemplatePage`: new page id, new layer and element ids (that is
     what parsing gives; check it).
   - `blankLayer()` and every other place that makes a `Layer`: new id (the default).
   - moving, deleting and undoing pages keep the same `Page` objects, so ids are kept for free.
9. `parsePage` / `parseElement` (reading `.xopp`) give new random ids (the defaults). Do not write ids into `.xopp`.
10. Make these existing internal functions `public` (card 104 calls them from another module), with no other
    change: `serializeElement(_:)` (`Xml/XmlSerializer.swift`), `formatCreateNumber(_:)` and `roundedPageSize(_:)`
    (`Format/Create.swift`), and the constants `xoppTitle` and `xoppDeclaration` if they are not public yet.
11. Nothing else changes behaviour: every existing test must still pass.

## Tests (`KallioModelTests.swift`), input → expected

1. `testNewIds`: 1,000 `newElementId()` are non-zero and distinct; `newPageId()` matches
   `^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$`.
2. `testStrokeEqualityIgnoresId`: two strokes with the same fields and different ids are `==`.
3. `testTransformsKeepIds`: for a stroke, a text box and an image (`Matrix.identity`, any payload):
   `translateElement(e, 5, 5).id == e.id`; same for `recolorElement`, `transformElement(e, scaleAbout(0,0,2))`,
   `setStrokeWidth` (stroke), `setTextSize` (text), `revisedText` (text); `cloneElement(e).id != e.id`.
4. `testShapeEditKeepsId`: `strokeWithShape(stroke, shape).id == stroke.id` (build a line shape the way
   `ShapeEditTests` does).
5. `testEraserPiecesGetNewIds`: erase through the middle of a 3-point horizontal stroke the way `EraserSpecTests`
   does → every resulting piece's id differs from the original's and from each other.
6. `testChangePagePaperKeepsIds`: a document with one page, two layers, three strokes; `changePagePaper(doc, 0,
   style: "graph", color: <a valid template colour id>)` then apply the step → the page has the old page id, the old
   layer ids in order, the old element ids in order.
7. `testDuplicatePageNewIds`: `duplicatePageModel(page)` → different page id, and no layer or element id in common.
8. `testDeferredElementFillsOnce`: `XmlElement(name: "stroke", deferred: { count += 1; return (attrs, children) })`
   → `count == 0` after init; reading `attrs` twice and `children` once → `count == 1`; `isFilled == true`;
   `serializeElement` of a deferred node built from `strokeToNode(s)`'s attrs/children equals
   `serializeElement(strokeToNode(s))` byte for byte.
9. `testLazyPage`: a test loader that counts calls and returns one layer with one stroke (the layer's node built with
   `strokeToNode`). Make the lazy page → loader count 0; read `width`, `height`, `background`, `id`, `isLoaded`
   (false) → still 0; read `layers` → 1 layer, count 1; read `layers` and `node.children` again → count stays 1;
   `isLoaded == true`; `revision == 0`; `node.children.count == 2` (background + layer).
10. `testLazyPageThroughNode`: a fresh lazy page; touching `node.children` first loads it (count 1) and then
    `layers.count == 1`.
11. `testLazyPageDamaged`: a loader that throws → `layers == []`, `damage != nil`, node children = background only.
12. `testLazyPageSerialisesLikeEager`: build an eager document from `documentFromPdf`/`Create.swift` helpers (any
    1-page document with a few strokes), and a lazy page with the same background node and layers; put each in an
    `XmlDocument` root and compare `serializeElement(page.node)` → identical bytes.
13. `testPayloadProvider`: `PayloadRef(provider: { Data([1,2,3]) })` → `decodedData() == Data([1,2,3])`,
    `text == "AQID"`, `textNode == nil`, `isProvided`.
14. `testNoRetainCycle`: make a lazy page in an `autoreleasepool`/scope, load it, keep only a `weak` reference →
    after the scope it is nil.

## Commands

```bash
cd "/Volumes/Regular Files/Repos/kallio-qa/wt/ios-f103"
"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" kallio-103 scripts/test.sh --filter KallioModelTests
"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" kallio-103-all scripts/test.sh
"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" kallio-103-app scripts/build-app.sh
```

## Done

The 14 new tests pass; the whole package test run passes (same failures as `master`, if any: run `scripts/test.sh` on
an untouched checkout first if something unrelated fails, and say so); `scripts/build-app.sh` succeeds (the app still
compiles: it calls these initialisers); PR titled `XoppCore: stable ids, lazy pages, deferred XML nodes (card 103)`,
whose body lists every function from rule 6 and whether it keeps or renews ids.

## Do not touch

`KallioKit`, `Package.swift`, `project.yml`, the app's sources (if the app fails to compile because of a changed
initialiser, fix the model so it stays source-compatible instead), `.xopp` output.
