import AppKit
import MediaLibrary
import SwiftUI

/// Every photo in one long grid, under its year. AppKit, because it stays smooth with thousands of them.
struct GridView: NSViewRepresentable {
    let library: Library
    let thumbnails: Thumbnails
    let revision: Int
    let side: CGFloat
    /// Nil while it stands still.
    let speed: ScrollSpeed?

    func makeCoordinator() -> GridController { GridController(library: library, thumbnails: thumbnails) }

    func makeNSView(context: Context) -> NSScrollView { context.coordinator.scrollView }

    func updateNSView(_ view: NSScrollView, context: Context) { 
        context.coordinator.show(revision, side: side)
        context.coordinator.scroll(at: speed)
    }

    static func dismantleNSView(_ view: NSScrollView, coordinator: GridController) { coordinator.close() }
}

/// As many columns as fit at the smallest width, which then share what is left over.
final class GridLayout: NSCollectionViewFlowLayout {
    var smallest: CGFloat = 150

    override func prepare() {
        if let width = collectionView?.enclosingScrollView?.contentView.bounds.width {
            let gap: CGFloat = 2
            let room = max(smallest, width)
            let columns = floor((room + gap) / (smallest + gap))
            // Rounded down, or the last column could be pushed to the next row.
            let side = floor((room - gap * (columns - 1)) / columns)
            itemSize = NSSize(width: side, height: side)
            minimumInteritemSpacing = gap
            minimumLineSpacing = gap
            sectionInset = NSEdgeInsets(top: 0, left: 0, bottom: 12, right: 0)
            headerReferenceSize = NSSize(width: width, height: 44)
        }
        super.prepare()
    }
}

@MainActor
final class GridController: NSObject, NSCollectionViewDataSource, NSCollectionViewDelegate {
    let scrollView = NSScrollView()
    let collectionView = NSCollectionView()
    private let library: Library
    private let thumbnails: Thumbnails
    private let layout = GridLayout()
    private var place = Place.all
    private var query = ""
    private var oldestFirst = false
    private var revision = -1
    private var sections: [YearSection] = []
    private var ahead: Set<IndexPath> = []
    private var lastTop: CGFloat = 0
    private var width: CGFloat = 0
    private var speed: ScrollSpeed?
    private var link: CADisplayLink?
    private var frames = 0
    private var staysAwake: NSObjectProtocol?
    private var keys: Any?

    init(library: Library, thumbnails: Thumbnails) {
        self.library = library
        self.thumbnails = thumbnails
        super.init()
        collectionView.collectionViewLayout = layout
        collectionView.register(ThumbnailCell.self, forItemWithIdentifier: ThumbnailCell.id)
        collectionView.register(YearHeader.self, forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader, withIdentifier: YearHeader.id)
        collectionView.dataSource = self
        collectionView.delegate = self
        scrollView.documentView = collectionView
        scrollView.hasVerticalScroller = true
        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollView.postsFrameChangedNotifications = true
        // The flow layout keeps its old item size when only the width changes.
        NotificationCenter.default.addObserver(self, selector: #selector(widened), name: NSView.frameDidChangeNotification, object: scrollView)
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // In the search field a space is a space, and an open video plays and stops with it.
            guard let self, event.window === scrollView.window, event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]),
                  !(event.window?.firstResponder is NSText), library.canScrollSlowly else { return event }
            switch event.charactersIgnoringModifiers {
            case " ": library.scrollsSlowly.toggle()
            case "\u{1b}" where library.scrollsSlowly: library.scrollsSlowly = false
            default: return event
            }
            return nil
        }
    }

    func close() {
        scroll(at: nil)
        if let keys { NSEvent.removeMonitor(keys) }
        keys = nil
    }

    func scroll(at new: ScrollSpeed?) {
        guard new != speed else { return }
        speed = new
        link?.invalidate()
        link = nil
        if let staysAwake { ProcessInfo.processInfo.endActivity(staysAwake) }
        staysAwake = nil
        guard new != nil else { return }
        frames = 0
        link = scrollView.displayLink(target: self, selector: #selector(moveOn))
        link?.add(to: .main, forMode: .common)
        // Nobody touches the Mac while watching, and the screen would go dark.
        staysAwake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Scrolling slowly")
    }

    @objc private func moveOn(_ link: CADisplayLink) {
        guard let speed, link.duration > 0 else { return }
        // The same whole number of pixels each time, as uneven steps are seen as trembling at this speed.
        let scale = scrollView.window?.backingScaleFactor ?? 2, wanted = speed.rawValue * link.duration * scale
        let pixels = max(1, wanted.rounded())
        frames += 1
        guard frames % max(1, Int((pixels / wanted).rounded())) == 0 else { return }
        // From where it is now, so that the wheel can be used meanwhile.
        let now = scrollView.contentView.bounds, end = collectionView.frame.height - now.height
        guard now.minY < end else { return library.scrollsSlowly = false }
        scroll(to: min(end, now.minY + pixels / scale))
    }

    func show(_ revision: Int, side: CGFloat) {
        if layout.smallest != side { resize(to: side) }
        // Opening a photo comes by here too, and must leave the grid as it is.
        guard revision != self.revision else { return }
        self.revision = revision
        for path in ahead { thumbnails.stopPreparing(item(at: path)) }
        ahead = []
        // New files in the same place must not move the photos someone is looking at.
        let isSamePlace = library.place == place && library.query == query && library.oldestFirst == oldestFirst
        let top = isSamePlace && scrollView.contentView.bounds.minY > 0 ? topPath.map(item(at:)) : nil
        place = library.place
        query = library.query
        oldestFirst = library.oldestFirst
        sections = library.sections
        collectionView.reloadData()
        collectionView.layoutSubtreeIfNeeded()
        if let top, let section = sections.firstIndex(where: { $0.year == top.year }),
           let index = sections[section].items.firstIndex(where: { $0.path == top.path }) {
            scroll(toTop: IndexPath(item: index, section: section))
        } else {
            scroll(to: 0)
        }
        scrolled()
    }

    /// The photo at the top stays there, whatever the number of columns becomes.
    private func resize(to side: CGFloat) {
        let top = topPath
        layout.smallest = side
        layout.invalidateLayout()
        collectionView.layoutSubtreeIfNeeded()
        if let top { scroll(toTop: top) }
    }

    /// The first photo in sight. The collection view's own list of visible items also holds some above that.
    var topPath: IndexPath? {
        let area = scrollView.contentView.bounds
        return layout.layoutAttributesForElements(in: area)
            .filter { $0.representedElementCategory == .item && $0.frame.maxY > area.minY + 1 }.compactMap(\.indexPath).min()
    }

    private func scroll(toTop path: IndexPath) {
        guard let place = layout.layoutAttributesForItem(at: path) else { return }
        scroll(to: path.item == 0 ? place.frame.minY - layout.headerReferenceSize.height : place.frame.minY)
    }

    @objc private func widened() {
        guard scrollView.contentView.bounds.width != width else { return }
        width = scrollView.contentView.bounds.width
        resize(to: layout.smallest)
    }

    private func scroll(to y: CGFloat) {
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: y))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private func item(at path: IndexPath) -> MediaItem { sections[path.section].items[path.item] }

    func numberOfSections(in collectionView: NSCollectionView) -> Int { sections.count }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int { sections[section].items.count }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt path: IndexPath) -> NSCollectionViewItem {
        let cell = collectionView.makeItem(withIdentifier: ThumbnailCell.id, for: path)
        if let cell = cell as? ThumbnailCell {
            cell.show(item(at: path), from: thumbnails)
            cell.choices = { [weak self] in self.flatMap { $0.coverMenu(for: $0.item(at: path)) } }
            cell.open = { [weak self] in
                guard let self else { return }
                library.opened = sections[..<path.section].reduce(path.item) { $0 + $1.items.count }
            }
        }
        return cell
    }

    private func coverMenu(for item: MediaItem) -> NSMenu? {
        guard Folder.path(of: item) != nil else { return nil }
        let menu = NSMenu(), row = NSMenuItem(title: library.isCover(item) ? "フォルダのカバーから外す" : "フォルダのカバーにする", action: #selector(toggleCover), keyEquivalent: "")
        row.target = self
        row.representedObject = item.path
        menu.addItem(row)
        return menu
    }

    @objc private func toggleCover(_ row: NSMenuItem) {
        if let item = library.items.first(where: { $0.path == row.representedObject as? String }) { library.toggleCover(item) }
    }

    func collectionView(_ collectionView: NSCollectionView, viewForSupplementaryElementOfKind kind: String, at path: IndexPath) -> NSView {
        let view = collectionView.makeSupplementaryView(ofKind: kind, withIdentifier: YearHeader.id, for: path)
        (view as? YearHeader)?.show(sections[path.section])
        return view
    }

    /// Reads what comes next before it is on the screen. AppKit's own prefetching asks too late when scrolling fast.
    @objc private func scrolled() {
        let area = scrollView.contentView.bounds
        let distance = area.minY - lastTop
        lastTop = area.minY
        guard !sections.isEmpty else { return }
        // The faster it goes, the further ahead, as reading takes the same time. A jump to another place has no direction.
        let isJump = abs(distance) > area.height * 2
        let far = isJump ? area.height : min(area.height * 4, max(area.height, abs(distance) * 10)), near = area.height / 2
        let above = distance < 0 && !isJump ? far : near, below = distance < 0 && !isJump ? near : far
        let wanted = NSRect(x: 0, y: area.minY - above, width: area.width, height: above + area.height + below)
        let paths = Set(layout.layoutAttributesForElements(in: wanted).filter { $0.representedElementCategory == .item }.compactMap(\.indexPath))
        for path in ahead.subtracting(paths) { thumbnails.stopPreparing(item(at: path)) }
        for path in paths.subtracting(ahead).sorted() { thumbnails.prepare(item(at: path)) }
        ahead = paths
    }
}

final class YearHeader: NSView {
    static let id = NSUserInterfaceItemIdentifier("year")
    private let label = NSTextField(labelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not made from a file") }

    func show(_ section: YearSection) {
        let text = NSMutableAttributedString(string: section.year, attributes: [.font: NSFont.systemFont(ofSize: 20, weight: .semibold), .foregroundColor: NSColor.labelColor])
        text.append(NSAttributedString(string: "  \(section.items.count)件", attributes: [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.secondaryLabelColor]))
        label.attributedStringValue = text
    }
}
