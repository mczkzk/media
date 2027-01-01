import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import MediaLibrary

private func item(_ path: String, _ time: Double = 0) -> MediaItem {
    let parts = path.split(separator: "/").map(String.init)
    return MediaItem(path: path, year: parts[0], event: parts.count > 2 ? parts[1] : parts[0], filename: parts.last!, type: .image, mtime: time)
}

private func temporaryFolder() throws -> URL {
    let url = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@Test func newestFirstAndStable() {
    let found = sections(of: [item("2024/a/1", 5), item("2025/a/1", 1), item("2025/a/2", 9), item("2025/a/3", 1)])
    #expect(found.map(\.year) == ["2025", "2024"])
    #expect(found[0].items.map(\.path) == ["2025/a/2", "2025/a/1", "2025/a/3"])
}

@Test func thumbnailNameMatchesMediaViewer() {
    // From `md5 -s "2025/東京/a.jpg"`, which is how Media Viewer names it.
    let name = DataFolder(url: URL(filePath: "/x")).thumbnail(of: "2025/東京/a.jpg").lastPathComponent
    #expect(name == "6c3032266a5fe2b2f2f1fc1f01797226.jpg")
}

@Test func copyLeavesTheOldDataAndWhatIsHereAlone() throws {
    let old = DataFolder(url: try temporaryFolder()), new = DataFolder(url: try temporaryFolder())
    try FileManager.default.createDirectory(at: old.thumbnails, withIntermediateDirectories: true)
    try Data("old".utf8).write(to: old.settings)
    try Data("covers".utf8).write(to: old.url.appending(path: "covers.json"))
    try Data("new".utf8).write(to: new.settings)
    try new.copyMissing(from: old)
    #expect(try Data(contentsOf: new.settings) == Data("new".utf8))
    #expect(try Data(contentsOf: new.url.appending(path: "covers.json")) == Data("covers".utf8))
    #expect(try Data(contentsOf: old.settings) == Data("old".utf8))
}

@Test func decodesSmallerAndTurned() throws {
    let url = try temporaryFolder().appending(path: "x.jpg")
    let context = CGContext(data: nil, width: 400, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let file = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(file, context.makeImage()!, [kCGImagePropertyOrientation: 6] as CFDictionary)
    CGImageDestinationFinalize(file)
    let small = try #require(Decoding.photo(at: url, longestSide: 100))
    #expect(small.fullSize == CGSize(width: 200, height: 400))
    #expect((small.image.width, small.image.height) == (50, 100))
    #expect(Decoding.photo(at: url)?.image.height == 400)
}

@Test func zoomKeepsThePointAndTheEdges() {
    var zoom = Zoom()
    let photo = CGSize(width: 800, height: 600), view = CGSize(width: 800, height: 600)
    zoom.magnify(to: 2, around: CGPoint(x: 100, y: 50), photo: photo, view: view)
    #expect(zoom.offset == CGPoint(x: -100, y: -50))
    zoom.move(by: CGPoint(x: 9999, y: 0), photo: photo, view: view)
    #expect(zoom.offset.x == 400)
    zoom.magnify(to: 100, around: .zero, photo: photo, view: view)
    #expect(zoom.scale == 8)
    zoom.magnify(to: 0.1, around: .zero, photo: photo, view: view)
    #expect(zoom == Zoom())
}
