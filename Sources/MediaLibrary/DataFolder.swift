import CryptoKit
import Foundation

/// Where the app keeps its own files. Nothing is ever written anywhere else.
public struct DataFolder: Sendable {
    public let url: URL

    public init(url: URL) { self.url = url }

    public init(bundleID: String) { url = .applicationSupportDirectory.appending(path: bundleID) }

    var settings: URL { url.appending(path: "settings.json") }
    var index: URL { url.appending(path: "cache/index.json") }
    public var thumbnails: URL { url.appending(path: "cache/thumbnails") }

    /// Copies what Media Viewer has already made, so that the two apps never share a file.
    /// What is here already is left as it is.
    public func copyMissing(from old: DataFolder) throws {
        let files = FileManager.default
        try files.createDirectory(at: url.appending(path: "cache"), withIntermediateDirectories: true)
        for name in ["settings.json", "covers.json", "cache/index.json", "cache/tags.json", "cache/thumbnails"] {
            let source = old.url.appending(path: name), copy = url.appending(path: name)
            guard files.fileExists(atPath: source.path), !files.fileExists(atPath: copy.path) else { continue }
            // Under another name until it is complete, or a copy that was broken off would pass for a whole one.
            let partial = copy.appendingPathExtension("partial")
            if files.fileExists(atPath: partial.path) { try files.removeItem(at: partial) }
            try files.copyItem(at: source, to: partial)
            try files.moveItem(at: partial, to: copy)
        }
        try files.createDirectory(at: thumbnails, withIntermediateDirectories: true)
    }

    public func mediaFolder() throws -> URL {
        struct Settings: Decodable { let mediaBasePath: String }
        let settings = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: settings))
        return URL(filePath: settings.mediaBasePath, directoryHint: .isDirectory)
    }

    public func items() throws -> [MediaItem] {
        try JSONDecoder().decode([MediaItem].self, from: Data(contentsOf: index))
    }

    /// Named as Media Viewer names them, so that its thumbnails can be used.
    public func thumbnail(of path: String) -> URL {
        let hash = Insecure.MD5.hash(data: Data(path.utf8)).map { String(format: "%02x", $0) }.joined()
        return thumbnails.appending(path: hash + ".jpg")
    }
}
