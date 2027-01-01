import AVFoundation
import ImageIO

/// What a file says about itself, for the information panel. Read when it is asked for, as only one is shown at a time.
public struct PhotoInfo: Sendable, Equatable {
    public var width, height: Int?
    public var camera, lens: String?
    public var iso: Int?
    public var aperture, exposure, focalLength: Double?
    public var seconds, framesPerSecond: Double?
    public var codec: String?

    public init() {}

    public static func read(_ item: MediaItem, in media: URL) async -> PhotoInfo {
        let url = media.appending(path: item.path)
        return item.type == .image ? photo(url) : await video(url)
    }

    private static func photo(_ url: URL) -> PhotoInfo {
        var info = PhotoInfo()
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return info }
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:], tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        info.width = properties[kCGImagePropertyPixelWidth] as? Int
        info.height = properties[kCGImagePropertyPixelHeight] as? Int
        // From 5 on, the photo is stored lying on its side.
        if let orientation = properties[kCGImagePropertyOrientation] as? Int, orientation >= 5 { swap(&info.width, &info.height) }
        info.camera = camera(make: tiff[kCGImagePropertyTIFFMake] as? String, model: tiff[kCGImagePropertyTIFFModel] as? String)
        info.lens = text(exif[kCGImagePropertyExifLensModel] as? String)
        info.iso = (exif[kCGImagePropertyExifISOSpeedRatings] as? [Int])?.first
        // Some cameras write 0 for what they do not know.
        func number(_ key: CFString) -> Double? { (exif[key] as? Double).flatMap { $0 > 0 ? $0 : nil } }
        info.aperture = number(kCGImagePropertyExifFNumber)
        info.exposure = number(kCGImagePropertyExifExposureTime)
        info.focalLength = number(kCGImagePropertyExifFocalLength)
        return info
    }

    private static func video(_ url: URL) async -> PhotoInfo {
        var info = PhotoInfo()
        let asset = AVURLAsset(url: url)
        info.seconds = (try? await asset.load(.duration)).map(\.seconds).flatMap { $0.isFinite ? $0 : nil }
        if let track = try? await asset.loadTracks(withMediaType: .video).first,
           let (size, transform, rate, formats) = try? await track.load(.naturalSize, .preferredTransform, .nominalFrameRate, .formatDescriptions) {
            let turned = size.applying(transform)
            info.width = Int(abs(turned.width).rounded())
            info.height = Int(abs(turned.height).rounded())
            info.framesPerSecond = rate > 0 ? Double(rate) : nil
            info.codec = formats.first.map { name(ofCodec: $0.mediaSubType) }
        }
        if let metadata = try? await asset.load(.metadata) {
            func value(_ name: AVMetadataIdentifier) async -> String? {
                try? await AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: name).first?.load(.stringValue)
            }
            info.camera = camera(make: await value(.quickTimeMetadataMake), model: await value(.quickTimeMetadataModel))
        }
        return info
    }

    private static func name(ofCodec type: CMFormatDescription.MediaSubType) -> String {
        switch type {
        case .h264: "H.264"
        case .hevc: "HEVC"
        case .mpeg4Video: "MPEG-4"
        case .jpeg, .jpeg_OpenDML: "Motion JPEG"
        default: type.description.trimmingCharacters(in: CharacterSet(charactersIn: "' "))
        }
    }

    private static func text(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)), !text.isEmpty else { return nil }
        return text
    }

    /// "Canon" and "Canon EOS R6" are not to be read as "Canon Canon EOS R6".
    static func camera(make: String?, model: String?) -> String? {
        guard let model = text(model) else { return text(make) }
        guard let make = text(make), let brand = make.split(separator: " ").first, !model.lowercased().hasPrefix(brand.lowercased()) else { return model }
        return make + " " + model
    }
}
