import AVFoundation
import ImageIO

public enum ScanError: LocalizedError, Equatable {
    case missing(String), unreadable(String)

    public var errorDescription: String? {
        switch self {
        case .missing(let path): "フォルダが見つかりません: \(path)"
        case .unreadable(let path): "フォルダを読めません: \(path)"
        }
    }
}

/// Finds the photos and videos in a folder laid out as YEAR/EVENT/files. Only ever reads.
public struct Scanner: Sendable {
    static let images: Set = ["jpg", "jpeg", "png", "gif", "heic", "heif"]
    static let videos: Set = ["mp4", "mov", "avi", "m4v", "mkv"]

    let media: URL

    public init(media: URL) { self.media = media }

    private struct File: Sendable {
        let path: String
        let type: MediaItem.Kind
        let size: Int
        let modified, created: Double
    }

    private struct Facts: Sendable {
        var time: Double
        var latitude, longitude, ratio: Double?
    }

    /// Opens only files that are new or changed since `known` was made; `progress` is told how many of those are done.
    /// If any folder cannot be read it throws, as its photos would otherwise seem to be gone.
    public func scan(known: [MediaItem], progress: @escaping @Sendable (Int, Int) -> Void = { _, _ in }) async throws -> [MediaItem] {
        let files = try list()
        let old = Dictionary(known.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        var read: [String: Facts] = [:], unread: [File] = []
        for file in files {
            // The index of Media Viewer has no sizes, so after it everything is read once. That also puts right the dates it missed.
            if let item = old[file.path], item.size == file.size, item.modified == file.modified {
                read[file.path] = Facts(time: item.mtime, latitude: item.latitude, longitude: item.longitude, ratio: item.ratio)
            } else {
                unread.append(file)
            }
        }
        try await withThrowingTaskGroup(of: (String, Facts).self) { group in
            var waiting = unread.makeIterator(), done = 0
            func startNext() {
                guard let file = waiting.next() else { return }
                group.addTask { (file.path, await facts(of: file)) }
            }
            for _ in 0..<8 { startNext() }
            while let (path, facts) = try await group.next() {
                try Task.checkCancellation()
                read[path] = facts
                done += 1
                progress(done, unread.count)
                startNext()
            }
        }
        return files.map { file in
            let parts = file.path.split(separator: "/").map(String.init), facts = read[file.path]
            return MediaItem(path: file.path, year: parts[0], event: parts.count > 2 ? parts[1] : parts[0], filename: parts[parts.count - 1],
                             type: file.type, mtime: facts?.time ?? file.created, size: file.size, modified: file.modified,
                             latitude: facts?.latitude, longitude: facts?.longitude, ratio: facts?.ratio)
        }
    }

    private func list() throws -> [File] {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: media.path, isDirectory: &isFolder), isFolder.boolValue else { throw ScanError.missing(media.path) }
        var files: [File] = []
        // Files beside the year folders belong to no year, so they are left out.
        for entry in try entries(of: media) where entry.isFolder { try add(entry, at: entry.name, to: &files) }
        return files
    }

    private struct Entry {
        let url: URL
        let name: String
        let isFolder: Bool
        let values: URLResourceValues
    }

    private func entries(of folder: URL) throws -> [Entry] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey, .nameKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: .skipsHiddenFiles) else {
            throw ScanError.unreadable(folder.path)
        }
        return try urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { throw ScanError.unreadable(url.path) }
            guard let name = values.name else { return nil }
            return Entry(url: url, name: name, isFolder: values.isDirectory == true && values.isPackage != true, values: values)
        }
    }

    private func add(_ folder: Entry, at path: String, to files: inout [File]) throws {
        try Task.checkCancellation()
        for entry in try entries(of: folder.url) {
            let path = path + "/" + entry.name
            if entry.isFolder {
                try add(entry, at: path, to: &files)
            } else if entry.values.isRegularFile == true {
                let ending = entry.url.pathExtension.lowercased()
                guard let type: MediaItem.Kind = Self.images.contains(ending) ? .image : Self.videos.contains(ending) ? .video : nil else { continue }
                // Whole milliseconds, so that a date is still the same after having been saved.
                let modified = ((entry.values.contentModificationDate?.timeIntervalSince1970 ?? 0) * 1000).rounded()
                let created = entry.values.creationDate.map { ($0.timeIntervalSince1970 * 1000).rounded() } ?? modified
                files.append(File(path: path, type: type, size: entry.values.fileSize ?? 0, modified: modified, created: created))
            }
        }
    }

    private func facts(of file: File) async -> Facts {
        let url = media.appending(path: file.path)
        let (time, place, ratio) = file.type == .image ? Self.photoFacts(url) : await Self.videoFacts(url)
        // Cameras without a fix yet write 0, 0, which is in the sea.
        let isPlace = place.map { $0 != (0, 0) && abs($0.0) <= 90 && abs($0.1) <= 180 } ?? false
        return Facts(time: time.flatMap(Self.milliseconds) ?? file.created, latitude: isPlace ? place?.0 : nil, longitude: isPlace ? place?.1 : nil, ratio: ratio)
    }

    private static func photoFacts(_ url: URL) -> (time: String?, place: (Double, Double)?, ratio: Double?) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return (nil, nil, nil) }
        let ratio = Decoding.size(properties).flatMap(ratio)
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any], tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let time = (exif?[kCGImagePropertyExifDateTimeOriginal] ?? tiff?[kCGImagePropertyTIFFDateTime]) as? String ?? rawTime(url)
        guard let gps = properties[kCGImagePropertyGPSDictionary] as? [CFString: Any],
              let latitude = gps[kCGImagePropertyGPSLatitude] as? Double, let longitude = gps[kCGImagePropertyGPSLongitude] as? Double else { return (time, nil, ratio) }
        let isSouth = gps[kCGImagePropertyGPSLatitudeRef] as? String == "S", isWest = gps[kCGImagePropertyGPSLongitudeRef] as? String == "W"
        return (time, (isSouth ? -latitude : latitude, isWest ? -longitude : longitude), ratio)
    }

    private static func videoFacts(_ url: URL) async -> (time: String?, place: (Double, Double)?, ratio: Double?) {
        let video = AVURLAsset(url: url)
        var shape: Double?
        if let track = try? await video.loadTracks(withMediaType: .video).first, let (size, turned) = try? await track.load(.naturalSize, .preferredTransform) {
            shape = ratio(CGRect(origin: .zero, size: size).applying(turned).size)
        }
        guard let metadata = try? await video.load(.metadata) else { return (nil, nil, shape) }
        func text(_ name: AVMetadataIdentifier) async -> String? {
            try? await AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: name).first?.load(.stringValue)
        }
        return (await text(.quickTimeMetadataCreationDate), await text(.quickTimeMetadataLocationISO6709).flatMap(place), shape)
    }

    /// Rounded, as more digits would only make the index longer.
    private static func ratio(_ size: CGSize) -> Double? { size.width > 0 && size.height > 0 ? (size.width / size.height * 1000).rounded() / 1000 : nil }

    /// Reads "+35.6595+139.7005+012.345/".
    static func place(_ text: String) -> (Double, Double)? {
        guard let match = text.firstMatch(of: #/^([+-]\d+(?:\.\d+)?)([+-]\d+(?:\.\d+)?)/#), let latitude = Double(match.1), let longitude = Double(match.2) else { return nil }
        return (latitude, longitude)
    }

    /// Some apps, such as Microsoft Pix, write the date with milliseconds, and macOS then leaves it out. It is still there as text at the start of the file.
    private static func rawTime(_ url: URL) -> String? {
        guard ["jpg", "jpeg"].contains(url.pathExtension.lowercased()), let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        guard let start = try? file.read(upToCount: 65536) else { return nil }
        return String(decoding: start, as: Unicode.ASCII.self).firstMatch(of: #/\d{4}:\d\d:\d\d \d\d:\d\d:\d\d\.\d/#).map { String($0.output) }
    }

    private static func videoTime(_ url: URL) async -> String? {
        guard let metadata = try? await AVURLAsset(url: url).load(.metadata),
              let item = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: .quickTimeMetadataCreationDate).first else { return nil }
        return try? await item.load(.stringValue)
    }

    /// Reads "2026:04:16 12:08:00" and "2026-04-16T12:08:00+0900" alike. The clock where it was taken counts, so the zone is dropped.
    static func milliseconds(_ text: String) -> Double? {
        guard let match = text.firstMatch(of: #/(\d{4})[:-](\d\d)[:-](\d\d)[ T](\d\d):(\d\d):(\d\d)/#) else { return nil }
        let numbers = [match.1, match.2, match.3, match.4, match.5, match.6].compactMap { Int($0) }
        // Cameras whose clock was never set write zeros.
        guard numbers[0] > 0, (1...12).contains(numbers[1]), (1...31).contains(numbers[2]) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let parts = DateComponents(year: numbers[0], month: numbers[1], day: numbers[2], hour: numbers[3], minute: numbers[4], second: numbers[5])
        return calendar.date(from: parts).map { $0.timeIntervalSince1970 * 1000 }
    }
}
