import AVFoundation
import ImageIO
import UniformTypeIdentifiers

public struct Photo: @unchecked Sendable {
    public let image: CGImage
    /// Size of the original in pixels, turned the right way up. `image` may be smaller.
    public let fullSize: CGSize
}

public enum Decoding {
    /// In pixels. The same as Media Viewer's, whose thumbnails are used.
    public static let thumbnailSide = 300

    /// Reads a photo of any format macOS knows, HEIC included, no larger than `longestSide` pixels.
    /// Without a limit it comes in its original size.
    public static func photo(at url: URL, longestSide: Int? = nil) -> Photo? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Double,
              let height = properties[kCGImagePropertyPixelHeight] as? Double else { return nil }
        // Decoded here and now: otherwise it would happen on the main thread when first drawn.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: min(longestSide ?? .max, Int(max(width, height))),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        // From 5 on, the orientations lie on their side.
        let isOnItsSide = (properties[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        return Photo(image: image, fullSize: isOnItsSide ? CGSize(width: height, height: width) : CGSize(width: width, height: height))
    }

    /// The thumbnail already made, or a new one, which is saved for the next time.
    public static func thumbnail(of item: MediaItem, in media: URL, files: LibraryFolder) -> CGImage? {
        let saved = files.thumbnail(of: item.path)
        if let photo = photo(at: saved) { return photo.image }
        let original = media.appending(path: item.path)
        let whole = item.type == .image ? photo(at: original, longestSide: 800)?.image : frame(of: original)
        guard let whole, let square = squared(whole, side: thumbnailSide) else { return nil }
        if let file = CGImageDestinationCreateWithURL(saved as CFURL, UTType.jpeg.identifier as CFString, 1, nil) {
            CGImageDestinationAddImage(file, square, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
            CGImageDestinationFinalize(file)
        }
        return square
    }

    /// Cut like the thumbnail, but finer, for when it is shown larger than that. Not saved.
    public static func square(of item: MediaItem, in media: URL, side: Int) -> CGImage? {
        let original = media.appending(path: item.path)
        let whole = item.type == .image ? photo(at: original, longestSide: side * 2)?.image : frame(of: original, longestSide: CGFloat(side * 2))
        return whole.flatMap { squared($0, side: side) }
    }

    /// Large enough to read small writing in it. Of a video, the frame that is also its thumbnail.
    static func picture(of item: MediaItem, in media: URL) -> CGImage? {
        let original = media.appending(path: item.path)
        return item.type == .image ? photo(at: original, longestSide: 4000)?.image : frame(of: original, longestSide: 2000)
    }

    private static func frame(of video: URL, longestSide: CGFloat = 800) -> CGImage? {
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

    private static func squared(_ image: CGImage, side: Int) -> CGImage? {
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let scale = CGFloat(side) / CGFloat(min(image.width, image.height))
        let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: (CGFloat(side) - size.width) / 2, y: (CGFloat(side) - size.height) / 2,
                                       width: size.width, height: size.height))
        return context.makeImage()
    }
}
