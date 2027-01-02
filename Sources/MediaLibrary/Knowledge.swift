import Foundation
import MapKit
import os

/// What is known about the content of the photos and the places they were taken, and how to learn the rest.
public actor Knowledge {
    /// In the format of Media Viewer, whose file this began as.
    private struct Tags: Codable {
        var version = 1
        var tags: [String: [String]] = [:]
        /// To be looked at once more. The old tags serve until then.
        var again: Set<String>?
    }

    private let files: LibraryFolder
    private var tags = Tags()
    private var places: [String: [String]] = [:]
    private var faces: [String: [Double]] = [:]
    private var failed: Set<String> = []
    private var failuresInARow = 0

    public init(files: LibraryFolder) {
        self.files = files
        // Whatever cannot be read is learned anew.
        if let saved = try? JSONDecoder().decode(Tags.self, from: Data(contentsOf: files.tags)) { tags = saved }
        if let saved = try? JSONDecoder().decode([String: [String]].self, from: Data(contentsOf: files.places)) { places = saved }
        if let saved = try? JSONDecoder().decode([String: [Double]].self, from: Data(contentsOf: files.faces)) { faces = saved }
    }

    /// Everything a photo can be found by, besides its path.
    public func words(for items: [MediaItem]) -> [String: [String]] {
        var words: [String: [String]] = [:]
        for item in items { words[item.path] = (tags.tags[item.path] ?? []) + (PlaceNames.key(item).flatMap { places[$0] } ?? []) }
        return words
    }

    /// What can link one photo to another. Without the writing in them, which is mostly chance.
    public func clues(for items: [MediaItem]) -> [String: Clues] {
        var clues: [String: Clues] = [:]
        for item in items {
            clues[item.path] = Clues(things: (tags.tags[item.path] ?? []).filter { LabelNames.japanese($0) != nil }, places: PlaceNames.key(item).flatMap { places[$0] } ?? [], faces: faces[item.path])
        }
        return clues
    }

    /// For reading, so without the English name of what also has a Japanese one.
    public func about(_ item: MediaItem) -> (places: [String], tags: [String]) {
        let names = PlaceNames.key(item).flatMap { places[$0] } ?? [], tags = tags.tags[item.path] ?? []
        let japanese = names.filter { $0.contains(#/[\p{Han}\p{Hiragana}\p{Katakana}]/#) }
        return (japanese.isEmpty ? names : japanese, tags.filter { tag in LabelNames.japanese(tag).map { $0 == tag || !tags.contains($0) } ?? true })
    }

    public func forget(_ paths: Set<String>) throws {
        guard !paths.isEmpty else { return }
        for path in paths {
            tags.tags[path] = nil
            faces[path] = nil
        }
        try saveTags()
        try saveFaces()
    }

    public func lookAgain(at items: [MediaItem]) throws {
        tags.again = Set(items.map(\.path))
        try saveTags()
    }

    public func unknown(in items: [MediaItem]) -> [MediaItem] {
        items.filter { tags.tags[$0.path] == nil || tags.again?.contains($0.path) == true }
    }

    public func look(at items: [MediaItem], in media: URL) async throws {
        let found = try await withThrowingTaskGroup(of: (String, [String]).self) { group in
            for item in items {
                group.addTask(priority: .utility) {
                    try Task.checkCancellation()
                    guard let image = Decoding.picture(of: item, in: media) else {
                        // A broken file stays without tags. But if the disk is gone, all of them would.
                        guard FileManager.default.isReadableFile(atPath: media.appending(path: item.path).path) else { throw ScanError.missing(media.path) }
                        return (item.path, [])
                    }
                    return (item.path, try Recognizer.tags(of: image))
                }
            }
            return try await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
        }
        for (path, words) in found {
            tags.tags[path] = words
            tags.again?.remove(path)
        }
    }

    public func withoutFaces(in items: [MediaItem]) -> [MediaItem] { items.filter { faces[$0.path] == nil } }

    /// Looks at the thumbnails, which show a face large enough to matter as well as the photos do, in a fifth of the time.
    public func findFaces(in items: [MediaItem]) async {
        let files = files, lanes = 4
        // Away from Swift's own threads: Vision needs some of them itself, and waits forever when all are taken by those who wait for it.
        let found: [[(String, [Double])]] = await withCheckedContinuation { waiting in
            DispatchQueue.global(qos: .utility).async {
                let found = OSAllocatedUnfairLock(initialState: [[(String, [Double])]]())
                DispatchQueue.concurrentPerform(iterations: lanes) { lane in
                    let part = stride(from: lane, to: items.count, by: lanes).compactMap { index -> (String, [Double])? in
                        // A file that cannot be read has no thumbnail, and no faces.
                        guard let photo = Decoding.photo(at: files.thumbnail(of: items[index].path)) else { return (items[index].path, []) }
                        return (try? Recognizer.faces(in: photo.image)).map { (items[index].path, $0) }
                    }
                    found.withLock { $0.append(part) }
                }
                waiting.resume(returning: found.withLock { $0 })
            }
        }
        for (path, sizes) in found.joined() { faces[path] = sizes }
    }

    public func saveFaces() throws {
        try FileManager.default.createDirectory(at: files.url, withIntermediateDirectories: true)
        try JSONEncoder().encode(faces).write(to: files.faces, options: .atomic)
    }

    /// Apart from learning, as the files are large and it learns in small steps.
    public func save() throws {
        try saveTags()
        try savePlaces()
    }

    private func savePlaces() throws { try JSONEncoder().encode(places).write(to: files.places, options: .atomic) }

    private func saveTags() throws {
        if tags.again?.isEmpty == true { tags.again = nil }
        try FileManager.default.createDirectory(at: files.url, withIntermediateDirectories: true)
        try JSONEncoder().encode(tags).write(to: files.tags, options: .atomic)
    }

    /// One photo for each place that has no name yet.
    public func unnamed(in items: [MediaItem]) -> [MediaItem] {
        var seen = failed
        return items.filter { item in PlaceNames.key(item).map { places[$0] == nil && seen.insert($0).inserted } ?? false }
    }

    /// Waits when Apple asks for a pause. Throws when there seems to be no connection.
    public func name(placeOf item: MediaItem) async throws {
        guard let key = PlaceNames.key(item), let latitude = item.latitude, let longitude = item.longitude else { return }
        while true {
            do {
                places[key] = try await PlaceNames.names(latitude: latitude, longitude: longitude)
                failuresInARow = 0
                return
            } catch let error as MKError where error.code == .loadingThrottled {
                // About 50 questions a minute are allowed, which is 25 places in two languages.
                try savePlaces()
                try await Task.sleep(for: .seconds(60))
            } catch {
                try Task.checkCancellation()
                // One place that fails must not hold up all the others. It is asked for again after the next start.
                failed.insert(key)
                failuresInARow += 1
                if failuresInARow >= 3 {
                    failed = []
                    failuresInARow = 0
                    throw error
                }
                return
            }
        }
    }
}
