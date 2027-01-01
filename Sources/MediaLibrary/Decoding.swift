import AVFoundation
import ImageIO
import UniformTypeIdentifiers

public struct Photo: @unchecked Sendable {
    public let image: CGImage
    /// Size of the original in pixels, turned the right way up. `image` may be smaller.
    public let fullSize: CGSize
}

public enum Decoding {
    /// Of the shorter side, in pixels.
    public static let thumbnailSide = 300

    /// The right way up.
    static func size(_ properties: [CFString: Any]) -> CGSize? {
        guard let width = properties[kCGImagePropertyPixelWidth] as? Double, let height = properties[kCGImagePropertyPixelHeight] as? Double else { return nil }
        // From 5 on, the orientations lie on their side.
        let isOnItsSide = (properties[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        return isOnItsSide ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }

    /// Reads a photo of any format macOS knows, HEIC included, no larger than `longestSide` pixels.
    /// Without a limit it comes in its original size.
    public static func photo(at url: URL, longestSide: Int? = nil) -> Photo? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let size = size(properties) else { return nil }
        // Decoded here and now: otherwise it would happen on the main thread when first drawn.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: min(longestSide ?? .max, Int(max(size.width, size.height))),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return Photo(image: image, fullSize: size)
    }

    /// The thumbnail already made, or a new one, which is saved for the next time.
    public static func thumbnail(of item: MediaItem, in media: URL, files: LibraryFolder) -> CGImage? {
        let saved = files.thumbnail(of: item.path)
        if let photo = photo(at: saved) { return photo.image }
        guard let image = preview(of: item, in: media, side: thumbnailSide) else { return nil }
        let data = NSMutableData()
        if let file = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) {
            CGImageDestinationAddImage(file, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
            // At once, as another thread may be about to read it.
            if CGImageDestinationFinalize(file) { try? data.write(to: saved, options: .atomic) }
        }
        return image
    }

    /// The whole photo, with its shorter side this long. Not saved.
    public static func preview(of item: MediaItem, in media: URL, side: Int) -> CGImage? {
        let original = media.appending(path: item.path), ratio = item.ratio ?? 2
        // A long panorama is not read higher than it is worth.
        let longest = Int((Double(side) * min(6, max(ratio, 1 / ratio))).rounded(.up))
        return item.type == .image ? photo(at: original, longestSide: longest)?.image : frame(of: original, longestSide: CGFloat(longest))
    }

    /// Large enough to read small writing in it. Of a video, the frame that is also its thumbnail.
    static func picture(of item: MediaItem, in media: URL) -> CGImage? {
        let original = media.appending(path: item.path)
        return item.type == .image ? photo(at: original, longestSide: 4000)?.image : frame(of: original, longestSide: 2000)
    }

    private static func frame(of video: URL, longestSide: CGFloat) -> CGImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: video))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: longestSide, height: longestSide)
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var frame: CGImage?
        generator.generateCGImageAsynchronously(for: CMTime(seconds: 1, preferredTimescale: 600)) { image, _, _ in
            frame = image
            done.signal()
        }
        done.wait()
        return frame
    }
}
