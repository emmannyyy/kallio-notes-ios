import UIKit
import XoppCore

/// Left drawer of page thumbnails. Tap jumps, the current page is ringed, a long-press
/// drag reorders, and Select moves or deletes several pages as one step.
final class PageSidebar: UIView, UICollectionViewDataSource, UICollectionViewDelegate, UIGestureRecognizerDelegate {
    var pageCount = 0
    var current = 0
    var selected = Set<Int>()
    var selecting = false
    var imageForPage: ((Int) -> CGImage?)?
    var onNeedImage: ((Int) -> Void)?
    var onJump: ((Int) -> Void)?
    var onToggle: ((Int) -> Void)?
    var onMove: ((Int, Int) -> Void)?
    var onMoveMany: (([Int], Int) -> Void)?
    var onAdd: (() -> Void)?
    var onDeleteSelection: (() -> Void)?
    var onPageAction: ((Int, PageCommand) -> Void)?
    var onEndDisplaying: ((Int) -> Void)?

    private let header = UILabel()
    private let closeButton = UIButton(type: .system)
    private let addButton = UIButton(type: .system)
    private let selectButton = UIButton(type: .system)
    private let deleteButton = UIButton(type: .system)
    private var collection: UICollectionView!
    private var lifted: Int?
    private var liftSelection = false
    private let marker = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = BarChrome.bar
        layer.borderColor = BarChrome.line.cgColor
        layer.borderWidth = 1
        accessibilityIdentifier = "page-sidebar"
        isHidden = true

        header.text = "Pages"
        header.font = .systemFont(ofSize: 17, weight: .semibold)
        header.textColor = BarChrome.ink
        addSubview(header)

        closeButton.setTitle("Close", for: .normal)
        closeButton.accessibilityLabel = "Close pages"
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        addSubview(closeButton)

        addButton.setTitle("Add page", for: .normal)
        addButton.accessibilityLabel = "Add page"
        addButton.accessibilityIdentifier = "add-page"
        addButton.addTarget(self, action: #selector(addTapped), for: .touchUpInside)
        addSubview(addButton)

        selectButton.setTitle("Select", for: .normal)
        selectButton.accessibilityLabel = "Select pages"
        selectButton.addTarget(self, action: #selector(selectTapped), for: .touchUpInside)
        addSubview(selectButton)

        deleteButton.setTitle("Delete", for: .normal)
        deleteButton.accessibilityLabel = "Delete pages"
        deleteButton.addTarget(self, action: #selector(deleteTapped), for: .touchUpInside)
        deleteButton.isHidden = true
        addSubview(deleteButton)

        let layout = UICollectionViewFlowLayout()
        layout.itemSize = CGSize(width: 168, height: 248)
        layout.minimumLineSpacing = 8
        layout.sectionInset = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collection.backgroundColor = .clear
        collection.dataSource = self
        collection.delegate = self
        collection.isPrefetchingEnabled = false
        collection.register(PageThumbCell.self, forCellWithReuseIdentifier: "page")
        collection.accessibilityIdentifier = "page-thumbs"
        marker.backgroundColor = BarChrome.accent
        marker.isHidden = true
        marker.isUserInteractionEnabled = false
        collection.addSubview(marker)
        addSubview(collection)

        let press = UILongPressGestureRecognizer(target: self, action: #selector(drag(_:)))
        press.minimumPressDuration = 0.4
        press.cancelsTouchesInView = false
        press.delegate = self
        collection.addGestureRecognizer(press)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func reload() {
        deleteButton.isHidden = !selecting || selected.isEmpty
        selectButton.setTitle(selecting ? "Done" : "Select", for: .normal)
        setNeedsLayout()
        collection.reloadData()
    }

    var visiblePages: [Int] {
        collection.indexPathsForVisibleItems.map(\.item)
    }

    func noteImage(_ page: Int) {
        guard let cell = collection.cellForItem(at: IndexPath(item: page, section: 0)) as? PageThumbCell else { return }
        cell.setImage(imageForPage?(page))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        header.frame = CGRect(x: 12, y: 8, width: 80, height: 32)
        closeButton.frame = CGRect(x: bounds.width - 72, y: 8, width: 64, height: 32)
        addButton.frame = CGRect(x: 8, y: 44, width: 96, height: 36)
        selectButton.frame = CGRect(x: 108, y: 44, width: 72, height: 36)
        deleteButton.frame = CGRect(x: 8, y: 80, width: bounds.width - 16, height: selecting && !selected.isEmpty ? 36 : 0)
        let top: CGFloat = selecting && !selected.isEmpty ? 120 : 84
        collection.frame = CGRect(x: 0, y: top, width: bounds.width, height: max(0, bounds.height - top))
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        pageCount
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "page", for: indexPath) as! PageThumbCell
        let index = indexPath.item
        let number = index + 1
        cell.fill(
            number: number,
            image: imageForPage?(index),
            current: index == current,
            picked: selected.contains(index),
            lifted: lifted == index
        )
        cell.menu = pageMenu(index)
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        onNeedImage?(indexPath.item)
    }

    func collectionView(_ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        onEndDisplaying?(indexPath.item)
    }

    func collectionView(_ collectionView: UICollectionView, canMoveItemAt indexPath: IndexPath) -> Bool {
        true
    }

    func collectionView(_ collectionView: UICollectionView, moveItemAt sourceIndexPath: IndexPath, to destinationIndexPath: IndexPath) {
        let from = sourceIndexPath.item
        let to = destinationIndexPath.item
        let many = liftSelection
        let picked = Array(selected)
        lifted = nil
        marker.isHidden = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if many {
                self.onMoveMany?(picked, to)
            } else if from != to {
                self.onMove?(from, to)
            }
        }
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        if selecting {
            onToggle?(indexPath.item)
        } else {
            onJump?(indexPath.item)
        }
    }

    private func pageMenu(_ index: Int) -> UIMenu {
        func item(_ title: String, _ command: PageCommand) -> UIAction {
            UIAction(title: title) { [weak self] _ in self?.onPageAction?(index, command) }
        }
        return UIMenu(title: "Page \(index + 1)", children: [
            item("Insert page before", .insertBefore),
            item("Insert page after", .insertAfter),
            item("Duplicate page", .duplicate),
            item("Delete page…", .delete),
            item("Add page…", .addPage),
            item("Page paper…", .paper),
        ])
    }

    @objc private func drag(_ gesture: UILongPressGestureRecognizer) {
        let point = gesture.location(in: collection)
        switch gesture.state {
        case .began:
            guard let indexPath = collection.indexPathForItem(at: point) else { return }
            lifted = indexPath.item
            liftSelection = selecting && selected.contains(indexPath.item) && selected.count > 1
            collection.beginInteractiveMovementForItem(at: indexPath)
        case .changed:
            collection.updateInteractiveMovementTargetPosition(point)
            if let dest = collection.indexPathForItem(at: point),
               let attrs = collection.layoutAttributesForItem(at: dest) {
                marker.isHidden = false
                marker.frame = CGRect(x: 8, y: attrs.frame.minY - 2, width: max(0, collection.bounds.width - 16), height: 3)
                collection.bringSubviewToFront(marker)
            }
        case .ended:
            marker.isHidden = true
            collection.endInteractiveMovement()
        case .cancelled, .failed:
            marker.isHidden = true
            lifted = nil
            collection.cancelInteractiveMovement()
            collection.reloadData()
        default:
            break
        }
    }

    @objc private func closeTapped() { isHidden = true }
    @objc private func addTapped() { onAdd?() }
    @objc private func deleteTapped() { onDeleteSelection?() }
    @objc private func selectTapped() {
        selecting.toggle()
        if !selecting { selected.removeAll() }
        reload()
        setNeedsLayout()
    }
}

private final class PageThumbCell: UICollectionViewCell {
    private let imageView = UIImageView()
    private let caption = UILabel()
    private let menuButton = UIButton(type: .system)
    var menu: UIMenu? {
        didSet {
            menuButton.menu = menu
            menuButton.showsMenuAsPrimaryAction = true
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = false
        contentView.layer.cornerRadius = 8
        contentView.layer.borderWidth = 1
        contentView.layer.borderColor = BarChrome.line.cgColor
        imageView.contentMode = .scaleAspectFit
        imageView.backgroundColor = .white
        imageView.clipsToBounds = true
        caption.font = .systemFont(ofSize: 13, weight: .medium)
        caption.textColor = BarChrome.ink
        caption.textAlignment = .center
        menuButton.setTitle("⋯", for: .normal)
        menuButton.titleLabel?.font = .systemFont(ofSize: 18, weight: .bold)
        contentView.addSubview(imageView)
        contentView.addSubview(caption)
        contentView.addSubview(menuButton)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        imageView.frame = CGRect(x: 8, y: 8, width: contentView.bounds.width - 16, height: contentView.bounds.height - 52)
        caption.frame = CGRect(x: 8, y: contentView.bounds.height - 40, width: 48, height: 32)
        menuButton.frame = CGRect(x: contentView.bounds.width - 48, y: contentView.bounds.height - 44, width: 44, height: 44)
    }

    func setImage(_ image: CGImage?) {
        imageView.image = image.map { UIImage(cgImage: $0) }
    }

    func fill(number: Int, image: CGImage?, current: Bool, picked: Bool, lifted: Bool) {
        caption.text = "\(number)"
        imageView.image = image.map { UIImage(cgImage: $0) }
        imageView.accessibilityIdentifier = "page-thumb-\(number)"
        imageView.isAccessibilityElement = true
        imageView.accessibilityLabel = "Page \(number)"
        menuButton.accessibilityLabel = "Page \(number) menu"
        contentView.layer.borderWidth = current || picked ? 3 : 1
        contentView.layer.borderColor = (current ? BarChrome.accent : (picked ? BarChrome.ink : BarChrome.line)).cgColor
        contentView.alpha = lifted ? 0.55 : 1
    }
}
