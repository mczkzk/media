import Foundation

/// A photo or video, as the index of Media Viewer describes it.
public struct MediaItem: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case image, video }

    /// Path below the media folder, such as "2025/20250412_Trip/IMG_0001.HEIC".
    public let path: String
    public let year: String
    public let event: String
    public let filename: String
    public let type: Kind
    /// When it was taken, in milliseconds since 1970. The name is the one in the index file.
    public let mtime: Double
    /// Size and date of the file when it was read, to notice a change. Not in an index made by Media Viewer.
    public let size: Int?
    public let modified: Double?
    /// Where it was taken.
    public let latitude, longitude: Double?
    /// Width by height, the right way up. Missing until the file has been read.
    public let ratio: Double?

    public init(path: String, year: String, event: String, filename: String, type: Kind, mtime: Double, size: Int? = nil, modified: Double? = nil, latitude: Double? = nil, longitude: Double? = nil, ratio: Double? = nil) {
        self.path = path
        self.year = year
        self.event = event
        self.filename = filename
        self.type = type
        self.mtime = mtime
        self.size = size
        self.modified = modified
        self.latitude = latitude
        self.longitude = longitude
        self.ratio = ratio
    }

    /// Without what the scanner goes by, so that it opens the file once more.
    public var unread: MediaItem { MediaItem(path: path, year: year, event: event, filename: filename, type: type, mtime: mtime, ratio: ratio) }
}

public struct YearSection: Sendable {
    public let year: String
    public let items: [MediaItem]

    public init(year: String, items: [MediaItem]) {
        self.year = year
        self.items = items
    }
}

/// Newest year first, and newest first within a year, or both the other way round. Files taken at the same moment keep their order.
public func sections(of items: [MediaItem], oldestFirst: Bool = false) -> [YearSection] {
    Dictionary(grouping: items, by: \.year)
        .sorted { oldestFirst ? $0.key < $1.key : $0.key > $1.key }
        .map { year, items in
            let sorted = items.enumerated().sorted { a, b in
                guard a.element.mtime != b.element.mtime else { return a.offset < b.offset }
                return oldestFirst ? a.element.mtime < b.element.mtime : a.element.mtime > b.element.mtime
            }
            return YearSection(year: year, items: sorted.map(\.element))
        }
}
