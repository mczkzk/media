import AppKit
import MediaLibrary

/// Reads the photo that is open, and the ones beside it before they are asked for.
@MainActor
final class Photos {
    private var reading: [String: Task<Photo?, Never>] = [:]
    private var longestSide = 0

    func photo(_ item: MediaItem, in media: URL, longestSide: Int) async -> Photo? {
        if longestSide != self.longestSide {
            // The window has another size now, so what was read for the old one would look blurred.
            reading = [:]
            self.longestSide = longestSide
        }
        return await task(for: item, in: media, priority: .userInitiated).value
    }

    /// Reads these ahead, in this order, and lets go of everything but them and `current`.
    func prepare(_ items: [MediaItem], beside current: MediaItem, in media: URL) {
        let wanted = Set(([current] + items).map(\.path))
        for (path, task) in reading where !wanted.contains(path) {
            task.cancel()
            reading[path] = nil
        }
        for item in items where item.type == .image { _ = task(for: item, in: media, priority: .utility) }
    }

    private func task(for item: MediaItem, in media: URL, priority: TaskPriority) -> Task<Photo?, Never> {
        if let task = reading[item.path] { return task }
        let url = media.appending(path: item.path), longestSide = longestSide
        let task = Task.detached(priority: priority) { () -> Photo? in
            Task.isCancelled ? nil : Decoding.photo(at: url, longestSide: longestSide)
        }
        reading[item.path] = task
        return task
    }
}
