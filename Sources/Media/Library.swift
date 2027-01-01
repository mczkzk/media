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
    private(set) var sections: [YearSection] = []
    /// The same photos in one row, which the arrow keys go through.
    private(set) var items: [MediaItem] = []
    private(set) var years: [Year] = []
    private(set) var period = ""
    private(set) var media: URL?
    private(set) var problem: String?
    var opened: Int?

    /// Smallest width of a photo in the grid.
    private(set) var side: CGFloat = 150
    private static let sides: [CGFloat] = [70, 100, 150, 200, 280]

    @ObservationIgnored private var everything: [YearSection] = []
    @ObservationIgnored let data = DataFolder(bundleID: Bundle.main.bundleIdentifier ?? "io.github.mczkzk.media.dev")

    func load() async {
        let data = data
        do {
            let (found, folder) = try await Task.detached(priority: .userInitiated) {
                try data.copyMissing(from: DataFolder(bundleID: "com.mediaviewer.app"))
                return (MediaLibrary.sections(of: try data.items()), try data.mediaFolder())
            }.value
            everything = found
            years = found.map { section in
                // A file directly below its year has the year for its event, and no folder of its own.
                Year(year: section.year, folders: Set(section.items.map(\.event)).subtracting([section.year]).sorted(by: >))
            }
            media = folder
            go(to: .all)
        } catch {
            problem = error.localizedDescription
        }
    }

    func go(to new: Place) {
        place = new
        opened = nil
        sections = new == .all ? everything : everything.compactMap { section in
            let held = section.items.filter(new.holds)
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
