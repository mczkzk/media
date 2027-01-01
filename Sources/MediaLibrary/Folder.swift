import Foundation

/// A folder below a year, shown as a card with one of its photos.
public struct Folder: Identifiable, Sendable, Equatable {
    /// From the media folder, as "2013/2013-05-14_RTW/Canada".
    public let path: String
    public let name: String
    public let year: String
    /// Everything in it, subfolders included.
    public let count: Int
    public let cover: MediaItem
    public let children: [Folder]
    public var id: String { path }

    /// The folder a photo is in, which it can be the cover of. Years have no card, so they need no cover.
    public static func path(of item: MediaItem) -> String? {
        let parts = item.path.split(separator: "/")
        return parts.count > 2 ? parts.dropLast().joined(separator: "/") : nil
    }

    /// The first of the photos is the cover, unless another one has been chosen and is still there.
    public static func all(in items: [MediaItem], covers: [String: String], oldestFirst: Bool = false) -> [Folder] {
        folders(in: items.map { ($0, $0.path.split(separator: "/")) }, depth: 2, covers: covers, order: oldestFirst ? .orderedAscending : .orderedDescending)
    }

    private static func folders(in items: [(item: MediaItem, parts: [Substring])], depth: Int, covers: [String: String], order: ComparisonResult) -> [Folder] {
        // Names begin with a date, so this is the order of the photos too.
        Dictionary(grouping: items.filter { $0.parts.count > depth }) { $0.parts[..<depth].joined(separator: "/") }.map { path, held in
            let chosen = covers[path].flatMap { cover in held.first { $0.item.path == cover } }
            return Folder(path: path, name: String(held[0].parts[depth - 1]), year: String(held[0].parts[0]), count: held.count,
                          cover: (chosen ?? held[0]).item, children: folders(in: held, depth: depth + 1, covers: covers, order: order))
        }.sorted { $0.path.localizedStandardCompare($1.path) == order }
    }
}
