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

/// The photos of each year in rows, whole and without space between them.
final class GridLayout: NSCollectionViewLayout {
    private static let monthHeight: CGFloat = 36
    /// A folder is within one year, and its name and count are in the title already.
    var showsYears = true
    private var headerHeight: CGFloat { showsYears ? 44 : 0 }
    static let month = "month"
    private static let gap: CGFloat = 2, below: CGFloat = 12
    /// About how high a row is.
    var height: CGFloat = 150
    /// The shapes of the photos in each year.
    var ratios: [[Double]] = []
    /// Where each month begins among the photos of its year. Empty for a year without headings for its months.
    var months: [[Int]] = []
    private var years: [(y: CGFloat, rows: [Row], months: [CGFloat])] = []
    private var size = NSSize.zero

    override var collectionViewContentSize: NSSize { size }

    override func prepare() {
        super.prepare()
        let width = max(height, collectionView?.enclosingScrollView?.contentView.bounds.width ?? 0)
        var y: CGFloat = 0
        years = ratios.enumerated().map { section, ratios in
            let top = y, starts = months.indices.contains(section) ? months[section] : []
            var rows: [Row] = [], headings: [CGFloat] = [], down: CGFloat = 0
            for (place, start) in (starts.isEmpty ? [0] : starts).enumerated() {
                let end = place + 1 < starts.count ? starts[place + 1] : ratios.count
                if !starts.isEmpty {
                    headings.append(down)
                    down += Self.monthHeight
                }
                rows += Row.fill(Array(ratios[start..<end]), width: width, height: height, gap: Self.gap).map { $0.moved(items: start, y: down) }
                down = rows.last.map { $0.y + $0.height } ?? down
            }
            y += headerHeight + (rows.last.map { $0.y + $0.height } ?? 0) + Self.below
            return (top, rows, headings)
        }
        size = NSSize(width: width, height: y)
    }

    override func layoutAttributesForElements(in area: NSRect) -> [NSCollectionViewLayoutAttributes] {
        var found: [NSCollectionViewLayoutAttributes] = []
        for (section, year) in years.enumerated() {
            let end = section + 1 < years.count ? years[section + 1].y : size.height
            guard end > area.minY, year.y < area.maxY else { continue }
            if showsYears, year.y + headerHeight > area.minY { found.append(header(section)) }
            let top = area.minY - year.y - headerHeight, bottom = area.maxY - year.y - headerHeight
            for (place, y) in year.months.enumerated() where y + Self.monthHeight > top && y < bottom { found.append(monthHeader(place, in: section)) }
            // Asked at every step of scrolling, so the first row is searched for by halves.
            var low = 0, high = year.rows.count
            while low < high {
                let middle = (low + high) / 2
                if year.rows[middle].y + year.rows[middle].height <= top { low = middle + 1 } else { high = middle }
            }
            for row in year.rows[low...].prefix(while: { $0.y < bottom }) { found += row.items.map { attributes($0, in: section, row) } }
        }
        return found
    }

    override func layoutAttributesForItem(at path: IndexPath) -> NSCollectionViewLayoutAttributes? {
        guard years.indices.contains(path.section) else { return nil }
        let rows = years[path.section].rows
        var low = 0, high = rows.count
        while low < high {
            let middle = (low + high) / 2
            if rows[middle].items.upperBound <= path.item { low = middle + 1 } else { high = middle }
        }
        return rows.indices.contains(low) ? attributes(path.item, in: path.section, rows[low]) : nil
    }

    override func layoutAttributesForSupplementaryView(ofKind kind: NSCollectionView.SupplementaryElementKind, at path: IndexPath) -> NSCollectionViewLayoutAttributes? {
        guard years.indices.contains(path.section) else { return nil }
        guard kind == Self.month else { return showsYears ? header(path.section) : nil }
        return years[path.section].months.indices.contains(path.item) ? monthHeader(path.item, in: path.section) : nil
    }

    private func attributes(_ item: Int, in section: Int, _ row: Row) -> NSCollectionViewLayoutAttributes {
        let attributes = NSCollectionViewLayoutAttributes(forItemWith: IndexPath(item: item, section: section))
        attributes.frame = row.frame(of: item).offsetBy(dx: 0, dy: years[section].y + headerHeight)
        return attributes
    }

    /// Where to scroll to for a photo. The first one of a month or year takes its headings along.
    func top(of path: IndexPath) -> CGFloat? {
        guard let photo = layoutAttributesForItem(at: path) else { return nil }
        if path.item == 0 { return years[path.section].y }
        guard months.indices.contains(path.section), months[path.section].contains(path.item) else { return photo.frame.minY }
        return photo.frame.minY - Self.monthHeight
    }

    private func monthHeader(_ place: Int, in section: Int) -> NSCollectionViewLayoutAttributes {
        let attributes = NSCollectionViewLayoutAttributes(forSupplementaryViewOfKind: Self.month, with: IndexPath(item: place, section: section))
        attributes.frame = NSRect(x: 0, y: years[section].y + headerHeight + years[section].months[place], width: size.width, height: Self.monthHeight)
        return attributes
    }

    private func header(_ section: Int) -> NSCollectionViewLayoutAttributes {
        let attributes = NSCollectionViewLayoutAttributes(forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader, with: IndexPath(item: 0, section: section))
        attributes.frame = NSRect(x: 0, y: years[section].y, width: size.width, height: headerHeight)
        return attributes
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
    private var months: [[(items: Range<Int>, month: String?)]] = []
    private var ahead: Set<IndexPath> = []
    private var lastTop: CGFloat = 0
    private var width: CGFloat = 0
    private var speed: ScrollSpeed?
    private var link: CADisplayLink?
    private var frames = 0
    private var staysAwake: NSObjectProtocol?
    private var keys: Any?
    /// Kept until the photos have other places.
    private var timeline: (end: CGFloat, line: Timeline)?

    init(library: Library, thumbnails: Thumbnails) {
        self.library = library
        self.thumbnails = thumbnails
        super.init()
        collectionView.collectionViewLayout = layout
        collectionView.register(ThumbnailCell.self, forItemWithIdentifier: ThumbnailCell.id)
        collectionView.register(YearHeader.self, forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader, withIdentifier: YearHeader.id)
        collectionView.register(YearHeader.self, forSupplementaryViewOfKind: GridLayout.month, withIdentifier: YearHeader.id)
        collectionView.dataSource = self
        collectionView.delegate = self
        scrollView.documentView = collectionView
        scrollView.hasVerticalScroller = true
        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollView.postsFrameChangedNotifications = true
        // The layout is not asked again by itself when only the width changes.
        NotificationCenter.default.addObserver(self, selector: #selector(widened), name: NSView.frameDidChangeNotification, object: scrollView)
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
        library.scrub.timeline = { [weak self] in self?.currentTimeline() }
        library.scrub.place = { [weak self] in self.map { $0.scrollView.contentView.bounds.minY / max(1, $0.end) } ?? 0 }
        library.scrub.move = { [weak self] place in self.map { $0.scroll(to: (place * $0.end).rounded()) } }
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
        if layout.height != side { resize(to: side) }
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
        months = sections.map { Timeline.months(of: $0.items) }
        // Scanned photos know no month, so a year of nothing else has no headings. Most folders are a journey within one month,
        // which the title tells already.
        let fewest = library.showsYears ? 1 : 2
        layout.showsYears = library.showsYears
        layout.months = library.showsMonths ? months.map { $0.count { $0.month != nil } >= fewest ? $0.map(\.items.lowerBound) : [] } : []
        timeline = nil
        // Square until the file has been read.
        layout.ratios = sections.map { $0.items.map { $0.ratio ?? 1 } }
        layout.invalidateLayout()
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

    /// The photo at the top stays there, however the rows are filled then.
    private func resize(to side: CGFloat) {
        let top = topPath
        layout.height = side
        timeline = nil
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
        if let y = layout.top(of: path) { scroll(to: y) }
    }

    @objc private func widened() {
        guard scrollView.contentView.bounds.width != width else { return }
        width = scrollView.contentView.bounds.width
        resize(to: layout.height)
    }

    /// How far down it can go.
    private var end: CGFloat { collectionView.frame.height - scrollView.contentView.bounds.height }

    private func currentTimeline() -> Timeline? {
        guard library.opened == nil, !library.showsCards, sections.count > 1, end > 0 else { return nil }
        if let timeline, timeline.end == end { return timeline.line }
        var stops: [Timeline.Stop] = []
        for (section, year) in sections.enumerated() {
            for group in months[section] {
                stops.append(.init(at: (layout.top(of: IndexPath(item: group.items.lowerBound, section: section)) ?? 0) / end, year: year.year, month: group.month))
            }
        }
        let line = Timeline(stops: stops)
        timeline = (end, line)
        return line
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
        let year = sections[path.section]
        if kind == GridLayout.month {
            let group = months[path.section][path.item]
            // With the year, as its own heading is far above in a long one.
            (view as? YearHeader)?.show(group.month ?? "月不明", count: group.items.count, size: 15)
        } else {
            (view as? YearHeader)?.show(year.year, count: year.items.count, size: 20)
        }
        return view
    }

    /// Reads what comes next before it is on the screen. AppKit's own prefetching asks too late when scrolling fast.
    @objc private func scrolled() {
        let area = scrollView.contentView.bounds
        let distance = area.minY - lastTop
        lastTop = area.minY
        library.scrub.moved()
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

    func show(_ name: String, count: Int, size: CGFloat) {
        let text = NSMutableAttributedString(string: name, attributes: [.font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: NSColor.labelColor])
        text.append(NSAttributedString(string: "  \(count)件", attributes: [.font: NSFont.systemFont(ofSize: size * 0.7 + 1), .foregroundColor: NSColor.secondaryLabelColor]))
        label.attributedStringValue = text
    }
}
