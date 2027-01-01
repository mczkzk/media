import Foundation
import MediaLibrary
import Observation

/// A row of the sidebar.
enum Place: Hashable {
    case all, videos, year(String), folder(year: String, name: String)

    var name: String {
        switch self {
        case .all: "ライブラリ"
        case .videos: "動画"
        case .year(let year): year
        case .folder(_, let name): name
        }
    }

    func holds(_ item: MediaItem) -> Bool {
        switch self {
        case .all: true
        case .videos: item.type == .video
        case .year(let year): item.year == year
        case .folder(let year, let name): item.year == year && item.event == name
        }
    }
}

struct Year {
    let year: String
    let folders: [String]
}

enum Dates {
    // The index holds the camera's own clock as if it were UTC, so it has to be read back the same way.
    private static func format(_ template: String) -> DateFormatter {
        let format = DateFormatter()
        format.locale = Locale(identifier: "ja_JP")
        format.timeZone = .gmt
        format.setLocalizedDateFormatFromTemplate(template)
        return format
    }

    private static let day = format("yMMMd"), minute = format("yMMMdEjm")

    static func day(_ item: MediaItem) -> String { text(item, day) }
    static func moment(_ item: MediaItem) -> String { text(item, minute) }

    /// A scanned or copied photo only knows when its file was made, years later. The folder it is in is right then.
    private static func text(_ item: MediaItem, _ format: DateFormatter) -> String {
        let date = Date(timeIntervalSince1970: item.mtime / 1000)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return String(calendar.component(.year, from: date)) == item.year ? format.string(from: date) : "\(item.year)年"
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
    /// Photos whose file was changed since they were last shown.
    private(set) var changed: Set<String> = []
    private(set) var problem: String?
    private(set) var hasLoaded = false
    /// New files that have been read, of how many. Nil when there is nothing to wait for.
    private(set) var progress: (done: Int, of: Int)?
    private(set) var isScanning = false
    /// What is being learned about the photos in the background.
    private(set) var activity: String?
    var opened: Int?
    /// Whether the search field has the keys.
    var isSearching = false

    /// Smallest width of a photo in the grid.
    private(set) var side: CGFloat = 150
    private static let sides: [CGFloat] = [70, 100, 150, 200, 280]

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
        media = folder
        place = .all
        query = ""
        index = nil
        show(saved, changed: [])
        rescan()
    }

    func rescan() {
        guard let media, let files, !isScanning else { return }
        isScanning = true
        let known = found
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
        self.changed = changed
        everything = MediaLibrary.sections(of: new)
        years = everything.map { section in
            // A file directly below its year has the year for its event, and no folder of its own.
            Year(year: section.year, folders: Set(section.items.map(\.event)).subtracting([section.year]).sorted(by: >))
        }
        if !new.contains(where: place.holds) { place = .all }
        refresh()
        makeIndex()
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
            let items = await left(everything.flatMap(\.items))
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
        select()
    }

    func go(to new: Place) {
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
        // The newest comes first.
        let days = [items.last, items.first].compactMap { $0 }.map(Dates.day)
        period = Set(days).count > 1 ? days.joined(separator: " – ") : days.first ?? ""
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
