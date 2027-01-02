import AppKit
import MediaLibrary
import Observation

/// A row of the sidebar.
enum Place: Hashable {
    case all, videos, folders, year(String)
    /// By its path, as a folder can be within another.
    case folder(String)

    var name: String {
        switch self {
        case .all: "ライブラリ"
        case .videos: "動画"
        case .year(let year): year
        case .folders: "フォルダ"
        case .folder(let path): path.split(separator: "/").last.map(String.init) ?? path
        }
    }

    func holds(_ item: MediaItem) -> Bool {
        switch self {
        case .all, .folders: true
        case .videos: item.type == .video
        case .year(let year): item.year == year
        case .folder(let path): item.path.hasPrefix(path + "/")
        }
    }
}

/// How fast the grid moves by itself, in points a second.
enum ScrollSpeed: Double, CaseIterable {
    case slow = 30, medium = 60, fast = 120

    var name: String {
        switch self {
        case .slow: "遅い"
        case .medium: "普通"
        case .fast: "速い"
        }
    }
}

struct Year {
    let year: String
    let folders: [Folder]
}

enum Dates {
    // The index holds the camera's own clock as if it were UTC, so it has to be read back the same way.
    private static func format(_ template: String, in zone: TimeZone = .gmt) -> DateFormatter {
        let format = DateFormatter()
        format.locale = Locale(identifier: "ja_JP")
        format.timeZone = zone
        format.setLocalizedDateFormatFromTemplate(template)
        return format
    }

    private static let day = format("yMMMd"), minute = format("yMMMdEjm")
    /// When a file was changed is a real moment, unlike what the camera wrote.
    private static let change = format("yMMMdEjm", in: .autoupdatingCurrent)

    static func day(_ item: MediaItem) -> String { text(item, day) }
    static func moment(_ item: MediaItem) -> String { text(item, minute) }
    static func changed(_ item: MediaItem) -> String? { item.modified.map { change.string(from: Date(timeIntervalSince1970: $0 / 1000)) } }

    /// A scanned or copied photo only knows when its file was made, years later. The folder it is in is right then.
    private static func text(_ item: MediaItem, _ format: DateFormatter) -> String {
        Timeline.month(of: item) == nil ? "\(item.year)年" : format.string(from: Date(timeIntervalSince1970: item.mtime / 1000))
    }
}

/// What is shown: the photos of one place in order, and which of them is open.
@MainActor @Observable
final class Library {
    private(set) var place = Place.all
    /// What is searched for, within the place.
    private(set) var query = ""
    private(set) var sections: [YearSection] = []
    /// The same photos in one row, which the arrow keys go through.
    private(set) var items: [MediaItem] = []
    private(set) var years: [Year] = []
    private(set) var period = ""
    private(set) var media: URL?
    /// Counts up whenever other photos are to be shown.
    private(set) var revision = 0
    private(set) var problem: String?
    private(set) var hasLoaded = false
    /// New files that have been read, of how many. Nil when there is nothing to wait for.
    private(set) var progress: (done: Int, of: Int)?
    private(set) var isScanning = false
    /// What is being learned about the photos in the background.
    private(set) var activity: String?
    var opened: Int?
    /// Whether the information panel is beside the open photo.
    var showsInfo = false
    private(set) var oldestFirst = false
    /// Whether the grid moves down by itself. It rests while a photo is open.
    var scrollsSlowly = false
    private(set) var scrollSpeed = ScrollSpeed.medium
    private var covers: [String: String] = [:]
    @ObservationIgnored private(set) var lastFolder: String?
    @ObservationIgnored private(set) var thumbnails: Thumbnails?
    /// Whether the search field has the keys.
    var isSearching = false

    /// About how high a row of photos is.
    private(set) var side: CGFloat = 150
    private static let sides: [CGFloat] = [70, 100, 150, 200, 280]
    /// Smallest width of a folder card. It goes with the size of the photos, but stays wide enough to read the name.
    var cardWidth: CGFloat { Self.sides.firstIndex(of: side).map { [100, 130, 160, 220, 300][$0] } ?? 160 }

    @ObservationIgnored private var found: [MediaItem] = []
    private var everything: [YearSection] = []
    @ObservationIgnored private var index: SearchIndex?
    @ObservationIgnored private var indexing: Task<Void, Never>?
    @ObservationIgnored private var knowledge: Knowledge?
    @ObservationIgnored private var learning: Task<Void, Never>?
    @ObservationIgnored private var scan: Task<Void, Never>?
    /// DATA is for checks, which must not touch the real one.
    @ObservationIgnored private let data = ProcessInfo.processInfo.environment["DATA"].map { DataFolder(url: URL(filePath: $0)) }
        ?? DataFolder(bundleID: Bundle.main.bundleIdentifier ?? "io.github.mczkzk.media.dev")

    /// A search finds photos, and not folders.
    var showsCards: Bool { place == .folders && query.isEmpty }
    var showsYears: Bool {
        if case .folder = place { return false }
        return true
    }
    /// Elsewhere there are too few photos in a month, and the rows would mostly be empty.
    var showsMonths: Bool {
        guard query.isEmpty else { return false }
        switch place {
        case .all, .year, .folder: return true
        case .videos, .folders: return false
        }
    }
    var canScrollSlowly: Bool { opened == nil && !showsCards && !items.isEmpty }

    /// The years at the right edge of the grid.
    @ObservationIgnored let scrub = Scrub()

    /// The lantern that covers the screen at the moment.
    @ObservationIgnored var lantern: Lantern?
    /// While it is being made ready, so that a second click does not make another.
    @ObservationIgnored var isLighting = false
    /// What was in front in the lanterns since the start of the app, the latest last.
    @ObservationIgnored private(set) var seenInLantern: [String] = []
    var canLight: Bool { opened == nil && !items.isEmpty }
    var coverPaths: Set<String> { Set(covers.values) }

    func noteSeenInLantern(_ item: MediaItem) { seenInLantern = seenInLantern.suffix(499) + [item.path] }

    func clues(for items: [MediaItem]) async -> [String: Clues] { await knowledge?.clues(for: items) ?? [:] }

    /// Opens a photo among the others of its folder.
    func reveal(_ item: MediaItem) {
        query = ""
        go(to: Folder.path(of: item).map(Place.folder) ?? .year(item.year))
        opened = items.firstIndex { $0.path == item.path }
    }

    func scroll(at speed: ScrollSpeed) {
        scrollSpeed = speed
        // If it cannot be saved, the next start only begins with the other speed.
        try? data.setScrollSpeed(speed.rawValue)
    }

    var hasPhotos: Bool { !everything.isEmpty }
    var photoCount: Int { found.count }

    /// What the app has made for the folder that is shown.
    var files: LibraryFolder? { media.map(data.library) }

    func load() async {
        let data = data
        do {
            let folder = try await Task.detached(priority: .userInitiated) {
                if ProcessInfo.processInfo.environment["DATA"] == nil { try data.copyMissing(from: DataFolder(bundleID: "com.mediaviewer.app")) }
                return try data.mediaFolder()
            }.value
            if let folder { await show(folder) }
        } catch {
            problem = error.localizedDescription
        }
        hasLoaded = true
    }

    func choose(_ folder: URL) async {
        guard folder.path != media?.path else { return rescan() }
        do {
            try data.setMediaFolder(folder)
            await show(folder)
        } catch {
            problem = error.localizedDescription
        }
    }

    /// First as it was the last time, then with what has come since.
    private func show(_ folder: URL) async {
        scan?.cancel()
        scan = nil
        learning?.cancel()
        learning = nil
        activity = nil
        isScanning = false
        progress = nil
        problem = nil
        let files = data.library(of: folder)
        // An index that cannot be read is no loss: the scan makes a new one.
        let (saved, knowledge) = await Task.detached(priority: .userInitiated) { ((try? files.items()) ?? [], Knowledge(files: files)) }.value
        self.knowledge = knowledge
        // Without them the folders still show their first photo.
        covers = (try? data.covers(of: folder)) ?? [:]
        oldestFirst = (try? data.oldestFirst()) ?? false
        scrollSpeed = (try? data.scrollSpeed()).flatMap(ScrollSpeed.init) ?? .medium
        scrollsSlowly = false
        lastFolder = nil
        thumbnails = Thumbnails(media: folder, files: files)
        media = folder
        place = .all
        query = ""
        index = nil
        show(saved, changed: [])
        rescan()
    }

    /// Reads the files that are new, or all of them.
    func rescan(all: Bool = false) {
        guard let media, let files, !isScanning else { return }
        isScanning = true
        let known = all ? found.map(\.unread) : found
        scan = Task {
            do {
                let (new, changed) = try await Self.look(in: media, known: known, files: files) { done, count in
                    Task { @MainActor in
                        // A late report from a folder that is not shown any more, or after the end.
                        if self.isScanning, self.media == media { self.progress = (done, count) }
                    }
                }
                try Task.checkCancellation()
                problem = nil
                if new != known {
                    try? await knowledge?.forget(changed)
                    show(new, changed: changed)
                }
                learn()
            } catch {
                // Another folder has taken over, and with it everything below.
                if Task.isCancelled { return }
                problem = error.localizedDescription
            }
            isScanning = false
            progress = nil
        }
    }

    private nonisolated static func look(in media: URL, known: [MediaItem], files: LibraryFolder,
                                         progress: @escaping @Sendable (Int, Int) -> Void) async throws -> ([MediaItem], Set<String>) {
        let new = try await Scanner(media: media).scan(known: known) { done, count in
            if done % 20 == 0 { progress(done, count) }
        }
        guard new != known else { return (new, []) }
        let old = Dictionary(known.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        let changed = Set(new.filter { item in old[item.path].map { $0.size != nil && ($0.size != item.size || $0.modified != item.modified) } ?? false }.map(\.path))
        try Task.checkCancellation()
        for path in changed { files.forgetThumbnail(of: path) }
        try files.save(new)
        return (new, changed)
    }

    private func show(_ new: [MediaItem], changed: Set<String>) {
        found = new
        for path in changed { thumbnails?.forget(path) }
        putInOrder()
        if !new.contains(where: place.holds) { place = .all }
        refresh()
        makeIndex()
    }

    private func putInOrder() {
        everything = MediaLibrary.sections(of: found, oldestFirst: oldestFirst)
        makeFolders()
    }

    private func makeFolders() {
        years = everything.map { Year(year: $0.year, folders: Folder.all(in: $0.items, covers: covers, oldestFirst: oldestFirst)) }
    }

    func sort(oldestFirst new: Bool) {
        guard new != oldestFirst else { return }
        oldestFirst = new
        // If it cannot be saved, the next start only begins with the other order.
        try? data.setOldestFirst(new)
        putInOrder()
        refresh()
    }

    /// Makes the thumbnails anew and reads every file once more. What takes long to learn or was chosen by hand stays.
    func clearCache() {
        guard let media, let files, !isScanning else { return }
        do {
            // Without the disk there would be nothing to make them from.
            _ = try FileManager.default.contentsOfDirectory(atPath: media.path)
            try files.forgetThumbnails()
            thumbnails?.forgetAll()
            rescan(all: true)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    /// The folders within the one that is shown.
    var subfolders: [Folder] {
        guard case .folder(let path) = place, query.isEmpty else { return [] }
        var folders = years.first { path.hasPrefix($0.year + "/") }?.folders ?? []
        while let next = folders.first(where: { path == $0.path || path.hasPrefix($0.path + "/") }) {
            if next.path == path { return next.children }
            folders = next.children
        }
        return []
    }

    /// From a folder within another to that one, and otherwise to all folders.
    func goUp() {
        guard case .folder(let path) = place else { return }
        let parts = path.split(separator: "/")
        go(to: parts.count > 2 ? .folder(parts.dropLast().joined(separator: "/")) : .folders)
    }

    func isCover(_ item: MediaItem) -> Bool { Folder.path(of: item).map { covers[$0] == item.path } ?? false }

    func toggleCover(_ item: MediaItem) {
        guard let media, let folder = Folder.path(of: item) else { return }
        let file = isCover(item) ? nil : item.path
        do {
            try data.setCover(of: folder, to: file, in: media)
            covers[folder] = file
            makeFolders()
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    func about(_ item: MediaItem) async -> (places: [String], tags: [String]) { await knowledge?.about(item) ?? ([], []) }

    func searchEverywhere(for new: String) {
        place = .all
        opened = nil
        scrollsSlowly = false
        query = new
        select()
    }

    /// The old index serves until the new one is ready. Files it does not know are not found until then.
    private func makeIndex() {
        guard let files, let knowledge else { return }
        let items = found
        indexing?.cancel()
        indexing = Task {
            let new = await Task.detached(priority: .userInitiated) { files.searchIndex(of: items, tags: await knowledge.words(for: items)) }.value
            guard !Task.isCancelled else { return }
            index = new
            if !query.isEmpty { refresh() }
        }
    }

    /// Looks at the photos nothing is known about yet, then asks for the names of new places.
    /// If the disk or the connection goes away it stops, and goes on after the next scan.
    private func learn() {
        guard let media, let knowledge, learning == nil else { return }
        learning = Task {
            do {
                try await makeThumbnails()
                try await findFaces()
                // Asked anew each time, as more files may have come meanwhile.
                try await learn("写真の中身を調べています", from: { await knowledge.unknown(in: $0) }, inStepsOf: 4) { try await knowledge.look(at: $0, in: media) }
                try await learn("撮影地を調べています", from: { await knowledge.unnamed(in: $0) }, inStepsOf: 1) { try await knowledge.name(placeOf: $0[0]) }
            } catch {
                if !Task.isCancelled { NSLog("Learning stopped: \(error)") }
            }
            try? await knowledge.save()
            guard !Task.isCancelled else { return }
            activity = nil
            learning = nil
        }
    }

    /// All that are missing, so that no place stays gray when it is scrolled to for the first time.
    private func makeThumbnails() async throws {
        guard let media, let files else { return }
        let all = everything.flatMap(\.items), missing = await Task.detached { files.withoutThumbnail(all) }.value
        for start in stride(from: 0, to: missing.count, by: 16) {
            try Task.checkCancellation()
            guard FileManager.default.fileExists(atPath: media.path) else { throw ScanError.missing(media.path) }
            activity = "サムネイルを作っています \(start) / \(missing.count)"
            let now = missing[start..<min(start + 16, missing.count)]
            // Away from Swift's own threads, as reading a video makes its thread wait.
            await withCheckedContinuation { waiting in
                DispatchQueue.global(qos: .utility).async {
                    DispatchQueue.concurrentPerform(iterations: now.count) { _ = Decoding.thumbnail(of: now[now.startIndex + $0], in: media, files: files) }
                    waiting.resume()
                }
            }
        }
    }

    /// For the lantern. Quick enough not to be saved in between.
    private func findFaces() async throws {
        guard let knowledge else { return }
        let missing = await knowledge.withoutFaces(in: everything.flatMap(\.items))
        guard !missing.isEmpty else { return }
        for start in stride(from: 0, to: missing.count, by: 40) {
            try Task.checkCancellation()
            activity = "写っている顔を探しています \(start) / \(missing.count)"
            await knowledge.findFaces(in: Array(missing[start..<min(start + 40, missing.count)]))
        }
        try await knowledge.saveFaces()
    }

    private func learn(_ name: String, from left: ([MediaItem]) async -> [MediaItem], inStepsOf step: Int, _ work: ([MediaItem]) async throws -> Void) async throws {
        var done = 0, saved = 0
        func keep() async throws {
            guard done > saved, let knowledge else { return }
            saved = done
            try await knowledge.save()
            try Task.checkCancellation()
            makeIndex()
        }
        while true {
            // The newest first, as those are looked for first.
            let items = await left(oldestFirst ? everything.flatMap(\.items).reversed() : everything.flatMap(\.items))
            try Task.checkCancellation()
            guard !items.isEmpty else { return try await keep() }
            activity = "\(name) \(done) / \(done + items.count)"
            let now = Array(items.prefix(step))
            try await work(now)
            try Task.checkCancellation()
            done += now.count
            if done - saved >= 40 { try await keep() }
        }
    }

    func learnAgain() async {
        try? await knowledge?.lookAgain(at: found)
        learn()
    }

    func search(for new: String) {
        guard new != query else { return }
        query = new
        opened = nil
        scrollsSlowly = false
        select()
    }

    func go(to new: Place) {
        scrollsSlowly = false
        // Remembered by the card in the list of all folders, also when coming from a folder within it.
        if case .folder(let path) = new { lastFolder = path.split(separator: "/").prefix(2).joined(separator: "/") }
        place = new
        opened = nil
        select()
    }

    /// Shows the same place again after something has changed. The open photo stays open, wherever it is now.
    private func refresh() {
        let open = opened.map { items[$0].path }
        opened = nil
        select()
        if let open { opened = items.firstIndex { $0.path == open } }
    }

    private func select() {
        revision += 1
        let paths = index?.paths(for: query)
        sections = place == .all && paths == nil ? everything : everything.compactMap { section in
            let held = section.items.filter { place.holds($0) && paths?.contains($0.path) != false }
            return held.isEmpty ? nil : YearSection(year: section.year, items: held)
        }
        items = sections.flatMap(\.items)
        let days = (oldestFirst ? [items.first, items.last] : [items.last, items.first]).compactMap { $0 }.map(Dates.day)
        // Of a day and only its year, the day says it all.
        let whole = days.max { $0.count < $1.count } ?? ""
        period = days.allSatisfy(whole.hasPrefix) ? whole : days.joined(separator: " – ")
    }

    func step(by distance: Int) {
        guard let opened, items.indices.contains(opened + distance) else { return }
        self.opened = opened + distance
    }

    func canResize(by steps: Int) -> Bool {
        opened == nil && Self.sides.firstIndex(of: side).map { Self.sides.indices.contains($0 + steps) } ?? false
    }

    func resize(by steps: Int) {
        guard canResize(by: steps), let now = Self.sides.firstIndex(of: side) else { return }
        side = Self.sides[now + steps]
    }
}
