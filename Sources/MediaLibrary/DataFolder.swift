import CryptoKit
import Foundation

private func md5(_ text: String) -> String {
    Insecure.MD5.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
}

/// Where the app keeps its own files. Nothing is ever written anywhere else.
public struct DataFolder: Sendable {
    public let url: URL

    public init(url: URL) { self.url = url }

    public init(bundleID: String) { url = .applicationSupportDirectory.appending(path: bundleID) }

    private struct Settings: Codable {
        var mediaBasePath: String
        /// Missing in a file from Media Viewer.
        var oldestFirst: Bool?
        /// Of the slow scrolling, in points a second.
        var scrollSpeed: Double?
    }

    var settings: URL { url.appending(path: "settings.json") }

    /// What is known about one media folder. Each has its own, as two folders may hold different photos under the same name.
    public func library(of media: URL) -> LibraryFolder {
        LibraryFolder(url: url.appending(path: "libraries/" + md5(media.path)))
    }

    private func savedSettings() throws -> Settings? {
        guard FileManager.default.fileExists(atPath: settings.path) else { return nil }
        return try JSONDecoder().decode(Settings.self, from: Data(contentsOf: settings))
    }

    /// Nil until a folder has been chosen.
    public func mediaFolder() throws -> URL? {
        try savedSettings().map { URL(filePath: $0.mediaBasePath, directoryHint: .isDirectory) }
    }

    public func oldestFirst() throws -> Bool { try savedSettings()?.oldestFirst ?? false }

    public func scrollSpeed() throws -> Double? { try savedSettings()?.scrollSpeed }

    public func setScrollSpeed(_ speed: Double) throws {
        guard var new = try savedSettings() else { return }
        new.scrollSpeed = speed
        try JSONEncoder().encode(new).write(to: settings, options: .atomic)
    }

    /// Does nothing before a folder has been chosen, as there is nothing to put in order then.
    public func setOldestFirst(_ isOldestFirst: Bool) throws {
        guard var new = try savedSettings() else { return }
        new.oldestFirst = isOldestFirst
        try JSONEncoder().encode(new).write(to: settings, options: .atomic)
    }

    public func setMediaFolder(_ media: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        // Settings that cannot be read are replaced, or no folder could ever be chosen again.
        var new = (try? savedSettings()) ?? Settings(mediaBasePath: media.path)
        new.mediaBasePath = media.path
        try JSONEncoder().encode(new).write(to: settings, options: .atomic)
    }

    private var covers: URL { url.appending(path: "covers.json") }

    /// Chosen covers of all media folders, in the format of Media Viewer: media folder, then folder, then file.
    private func allCovers() throws -> [String: [String: String]] {
        guard FileManager.default.fileExists(atPath: covers.path) else { return [:] }
        return try JSONDecoder().decode([String: [String: String]].self, from: Data(contentsOf: covers))
    }

    public func covers(of media: URL) throws -> [String: String] { try allCovers()[media.path] ?? [:] }

    /// Without a file the folder goes back to its first photo.
    public func setCover(of folder: String, to file: String?, in media: URL) throws {
        // Chosen by hand, so a file that cannot be read is an error and not written over.
        var all = try allCovers()
        all[media.path, default: [:]][folder] = file
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try JSONEncoder().encode(all).write(to: covers, options: .atomic)
    }

    /// Copies what Media Viewer has already made, so that the two apps never share a file.
    /// What is here already is left as it is.
    public func copyMissing(from old: DataFolder) throws {
        guard let media = try old.mediaFolder() else { return }
        let library = library(of: media).url
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        for name in ["settings.json", "covers.json"] { try copy(old.url.appending(path: name), to: url.appending(path: name)) }
        for name in ["index.json", "tags.json"] { try copy(old.url.appending(path: "cache/" + name), to: library.appending(path: name)) }
    }

    private func copy(_ source: URL, to copy: URL) throws {
        let files = FileManager.default
        guard files.fileExists(atPath: source.path), !files.fileExists(atPath: copy.path) else { return }
        // Under another name until it is complete, or a copy that was broken off would pass for a whole one.
        let partial = copy.appendingPathExtension("partial")
        if files.fileExists(atPath: partial.path) { try files.removeItem(at: partial) }
        try files.copyItem(at: source, to: partial)
        try files.moveItem(at: partial, to: copy)
    }
}

public struct LibraryFolder: Sendable {
    public let url: URL

    var index: URL { url.appending(path: "index.json") }
    var tags: URL { url.appending(path: "tags.json") }
    var places: URL { url.appending(path: "places.json") }
    var faces: URL { url.appending(path: "faces.json") }
    private var readings: URL { url.appending(path: "readings.json") }
    var thumbnails: URL { url.appending(path: "previews") }
    /// Cut to squares, as Media Viewer and this app made them before version 2. Not used any more.
    private var squares: URL { url.appending(path: "thumbnails") }

    private struct Index: Codable {
        /// Goes up when the scanner learns to read more, so that every file is opened once more.
        static let current = 3
        var version = current
        let items: [MediaItem]
    }

    public func items() throws -> [MediaItem] {
        guard FileManager.default.fileExists(atPath: index.path) else { return [] }
        let data = try Data(contentsOf: index)
        if let index = try? JSONDecoder().decode(Index.self, from: data) {
            // Without the size the scanner takes each file for unread.
            return index.version == Index.current ? index.items : index.items.map(\.unread)
        }
        // From Media Viewer.
        return try JSONDecoder().decode([MediaItem].self, from: data).map(\.unread)
    }

    public func save(_ items: [MediaItem]) throws {
        try FileManager.default.createDirectory(at: thumbnails, withIntermediateDirectories: true)
        try JSONEncoder().encode(Index(items: items)).write(to: index, options: .atomic)
    }

    /// Working out how kanji are read takes a second, so it is kept from one start to the next.
    public func searchIndex(of items: [MediaItem], tags: [String: [String]]) -> SearchIndex {
        let known = (try? JSONDecoder().decode([String: String].self, from: Data(contentsOf: readings))) ?? [:]
        var new = known
        let index = SearchIndex(items: items, tags: tags, readings: &new)
        // If it cannot be saved it is only worked out again.
        if new != known { try? JSONEncoder().encode(new).write(to: readings, options: .atomic) }
        return index
    }

    public func withoutThumbnail(_ items: [MediaItem]) -> [MediaItem] {
        let made = Set((try? FileManager.default.contentsOfDirectory(atPath: thumbnails.path)) ?? [])
        return items.filter { !made.contains(thumbnail(of: $0.path).lastPathComponent) }
    }

    public func thumbnail(of path: String) -> URL { thumbnails.appending(path: md5(path) + ".jpg") }

    /// They are made again when they are next shown. Only the thumbnails: tags and place names take long to learn.
    public func forgetThumbnails() throws {
        for folder in [thumbnails, squares] where FileManager.default.fileExists(atPath: folder.path) {
            for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where file.pathExtension == "jpg" {
                try FileManager.default.removeItem(at: file)
            }
        }
    }

    /// For a photo that has been changed since, so that a new one is made.
    public func forgetThumbnail(of path: String) { try? FileManager.default.removeItem(at: thumbnail(of: path)) }
}
