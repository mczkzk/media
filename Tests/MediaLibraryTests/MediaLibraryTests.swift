import CoreText
import Foundation
import ImageIO
import simd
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
    let name = LibraryFolder(url: URL(filePath: "/x")).thumbnail(of: "2025/東京/a.jpg").lastPathComponent
    #expect(name == "6c3032266a5fe2b2f2f1fc1f01797226.jpg")
}

@Test func copyLeavesTheOldDataAndWhatIsHereAlone() throws {
    let old = DataFolder(url: try temporaryFolder()), new = DataFolder(url: try temporaryFolder())
    let photos = URL(filePath: "/photos", directoryHint: .isDirectory), others = URL(filePath: "/others", directoryHint: .isDirectory)
    try old.setMediaFolder(photos)
    try new.setMediaFolder(others)
    try FileManager.default.createDirectory(at: old.url.appending(path: "cache"), withIntermediateDirectories: true)
    try JSONEncoder().encode([item("2025/a/1")]).write(to: old.url.appending(path: "cache/index.json"))
    try new.copyMissing(from: old)
    #expect(try new.mediaFolder()?.path == "/others")
    #expect(try new.library(of: photos).items().map(\.path) == ["2025/a/1"])
    #expect(try new.library(of: others).items().isEmpty)
    #expect(try old.mediaFolder()?.path == "/photos")
}

/// A folder of files that hold nothing but text, each written below `root`.
private func write(_ paths: [String], in root: URL) throws {
    for path in paths {
        let url = root.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(path.utf8).write(to: url)
    }
}

@Test func scanFindsWhatMediaViewerFinds() async throws {
    let root = try temporaryFolder()
    try write(["2024/trip/a.JPG", "2024/trip/b.mp4", "2024/trip/.hidden.jpg", "2024/trip/notes.txt", "2024/trip/day2/c.heic", "2023/alone.png", "beside.jpg", ".x/y/z.jpg"], in: root)
    let found = try await Scanner(media: root).scan(known: []).sorted { $0.path < $1.path }
    #expect(found.map(\.path) == ["2023/alone.png", "2024/trip/a.JPG", "2024/trip/b.mp4", "2024/trip/day2/c.heic"])
    #expect(found.map(\.event) == ["2023", "trip", "trip", "trip"])
    #expect(found.map(\.type) == [.image, .image, .video, .image])
}

@Test func scanReadsOnlyWhatIsNewOrChanged() async throws {
    let root = try temporaryFolder()
    try write(["2024/a/1.jpg", "2024/a/2.jpg", "2024/a/3.jpg"], in: root)
    let first = try await Scanner(media: root).scan(known: [])
    // 1 is as it was, 2 comes from Media Viewer's index, 3 had another size, 4 is new, 5 is gone.
    let known = first.compactMap { old -> MediaItem? in
        switch old.filename {
        case "1.jpg": MediaItem(path: old.path, year: old.year, event: old.event, filename: old.filename, type: .image, mtime: 11, size: old.size, modified: old.modified)
        case "2.jpg": item(old.path, 22)
        default: MediaItem(path: old.path, year: old.year, event: old.event, filename: old.filename, type: .image, mtime: 33, size: 1, modified: old.modified)
        }
    } + [item("2024/a/5.jpg", 55)]
    try write(["2024/a/4.jpg"], in: root)
    nonisolated(unsafe) var opened = 0
    let second = try await Scanner(media: root).scan(known: known) { _, count in opened = count }
    let times = Dictionary(uniqueKeysWithValues: second.map { ($0.filename, $0.mtime) })
    #expect(opened == 3)
    #expect(times.keys.sorted() == ["1.jpg", "2.jpg", "3.jpg", "4.jpg"])
    #expect(times["1.jpg"] == 11)
    #expect(["2.jpg", "3.jpg", "4.jpg"].allSatisfy { times[$0]! > 1000 })
    // Saved and read again, nothing looks changed.
    let files = LibraryFolder(url: try temporaryFolder())
    try files.save(second)
    #expect(try files.items() == second)
    #expect(try await Scanner(media: root).scan(known: files.items()) == second)
}

@Test func scanFailsRatherThanLosePhotos() async throws {
    let root = try temporaryFolder()
    await #expect(throws: ScanError.missing(root.path + "/none")) { try await Scanner(media: root.appending(path: "none")).scan(known: []) }
    try write(["2024/a/1.jpg"], in: root)
    let locked = root.appending(path: "2024/a")
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
    await #expect(throws: ScanError.self) { try await Scanner(media: root).scan(known: []) }
}

@Test func timesAreTheClockWhereItWasTaken() {
    #expect(Scanner.milliseconds("2026:04:16 12:08:00") == 1_776_341_280_000)
    #expect(Scanner.milliseconds("2026-04-16T12:08:00+0900") == 1_776_341_280_000)
    #expect(Scanner.milliseconds("0000:00:00 00:00:00") == nil)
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

@Test func kanaAndLetters() {
    #expect(Japanese.reading(of: "2019 東京タワー/IMG_1.jpg") == "とうきょう|たわあ")
    #expect(Japanese.short("とうきょうたわあ") == "ときょたわ")
    #expect(Japanese.short("おおさか") == "おさか")
    for (latin, kana) in ["shinjuku": "しんじゅく", "sinjuku": "しんじゅく", "matcha": "まっちゃ", "onna": "おんな", "sapporo": "さっぽろ", "jinja": "じんじゃ", "sinnjuku": "しんじゅく"] {
        #expect(Japanese.kana(ofLatin: latin)?.kana == kana)
    }
    #expect(Japanese.kana(ofLatin: "sakur")! == ("さく", "r"))
    #expect(Japanese.kana(ofLatin: "toky")! == ("と", "ky"))
    #expect(Japanese.kana(ofLatin: "black") == nil)
    #expect(Japanese.latin(of: "しんじゅく") == "shinjuku")
    #expect(Japanese.latin(of: "まっちゃ") == "matcha")
}

@Test func searchFindsAnyWayOfWriting() {
    var readings: [String: String] = [:]
    let items = ["2024/Kyoto_trip/1.jpg", "2024/a/2.jpg", "2024/a/3.jpg", "2024/か\u{3099}くえん/4.jpg"].map { item($0) }
    let tags = ["2024/a/2.jpg": ["桜", "東京都", "sky"], "2024/a/3.jpg": ["ラーメン", "outdoor", "京都府"]]
    let index = SearchIndex(items: items, tags: tags, readings: &readings)
    func find(_ query: String) -> [String]? { index.paths(for: query).map { $0.map { String($0.split(separator: "/").last!.prefix(1)) }.sorted() } }
    for query in ["桜", "さくら", "サクラ", "sakura", "SAKURA", "ｓａｋｕｒａ", "sakur", "saku", "tokyo", "toukyou", "とうきょう", "tok", "toky", "2024 sky 桜"] { #expect(find(query) == ["2"], "\(query)") }
    for query in ["ramen", "らーめん", "ラーメン", "out"] { #expect(find(query) == ["3"], "\(query)") }
    for query in ["kyoto", "きょうと"] { #expect(find(query) == ["1", "3"], "\(query)") }
    for query in ["がくえん", "gakuen", "ガクエン"] { #expect(find(query) == ["4"], "\(query)") }
    #expect(find("桜 ラーメン") == [])
    #expect(find("  ") == nil)
    #expect(readings["桜"] == "さくら" && readings["sky"] == nil)
}

@Test func addressesBecomeNames() {
    #expect(PlaceNames.parts(of: "清水寺, 〒605-0862, 京都府京都市東山区, 清水1丁目317") == ["清水寺", "京都府京都市東山区", "清水"])
    #expect(PlaceNames.parts(of: "Kiyomizu-dera Temple, 317, Kiyomizu 1-Chōme, Higashiyama, Kyoto, Kyoto, Japan 605-0862")
        == ["Kiyomizu-dera Temple", "Kiyomizu", "Higashiyama", "Kyoto", "Kyoto", "Japan"])
    #expect(PlaceNames.parts(of: "Eiffel Tower, 5 Avenue Anatole France, 75007 Paris, France") == ["Eiffel Tower", "Avenue Anatole France", "Paris", "France"])
    #expect(Scanner.place("+35.6595-139.7005+012.345/")! == (35.6595, -139.7005))
}

@Test func labelsHaveJapaneseNames() {
    #expect(LabelNames.japanese("sky") == "空")
    #expect(LabelNames.japanese("sea") == "海")
    #expect(LabelNames.japanese("nothing_known") == nil)
}

@Test func learnsWhatIsInAPhoto() async throws {
    let root = try temporaryFolder(), files = LibraryFolder(url: try temporaryFolder())
    let folder = root.appending(path: "2024/a")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let context = CGContext(data: nil, width: 1200, height: 400, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill([CGRect(x: 0, y: 0, width: 1200, height: 400)])
    context.textPosition = CGPoint(x: 100, y: 150)
    CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: "GRAND HOTEL", attributes: [.font: CTFontCreateWithName("Helvetica" as CFString, 120, nil)])), context)
    let file = CGImageDestinationCreateWithURL(folder.appending(path: "1.jpg") as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(file, context.makeImage()!, nil)
    CGImageDestinationFinalize(file)
    try Data("broken".utf8).write(to: folder.appending(path: "2.jpg"))

    let items = [item("2024/a/1.jpg"), item("2024/a/2.jpg")], knowledge = Knowledge(files: files)
    #expect(await knowledge.unknown(in: items).count == 2)
    try await knowledge.look(at: items, in: root)
    #expect(await knowledge.words(for: items)["2024/a/1.jpg"]?.contains("GRAND HOTEL") == true)
    try await knowledge.save()
    // The broken one is not tried again at every start.
    #expect(await Knowledge(files: files).unknown(in: items).isEmpty)
    try await knowledge.lookAgain(at: items)
    #expect(await Knowledge(files: files).unknown(in: items).count == 2)
    #expect(await knowledge.words(for: items)["2024/a/1.jpg"]?.isEmpty == false)
    // A disk that is gone teaches nothing.
    await #expect(throws: ScanError.self) { try await knowledge.look(at: items, in: root.appending(path: "gone")) }
}

@Test func foldersWithinFolders() {
    let items = ["2024/b/9.jpg", "2024/b/in/8.jpg", "2024/b/in/7.jpg", "2024/a/6.jpg", "2024/5.jpg"].map { item($0) }
    let folders = Folder.all(in: items, covers: ["2024/b/in": "2024/b/in/7.jpg", "2024/a": "2024/a/gone.jpg"])
    #expect(folders.map(\.path) == ["2024/b", "2024/a"])
    #expect(folders.map(\.count) == [3, 1])
    #expect(folders[0].cover.path == "2024/b/9.jpg")
    #expect(folders[0].children.map(\.cover.path) == ["2024/b/in/7.jpg"])
    #expect(folders[1].cover.path == "2024/a/6.jpg")
    #expect(Folder.path(of: item("2024/5.jpg")) == nil)
}

@Test func coversAreKeptApartForEachMediaFolder() throws {
    let data = DataFolder(url: try temporaryFolder()), one = URL(filePath: "/one"), two = URL(filePath: "/two")
    try data.setCover(of: "2024/a", to: "2024/a/1.jpg", in: one)
    try data.setCover(of: "2024/a", to: "2024/a/2.jpg", in: two)
    try data.setCover(of: "2024/a", to: nil, in: two)
    #expect(try data.covers(of: one) == ["2024/a": "2024/a/1.jpg"])
    #expect(try data.covers(of: two).isEmpty)
    // Chosen by hand, so what cannot be read is not written over.
    try Data("broken".utf8).write(to: data.url.appending(path: "covers.json"))
    #expect(throws: (any Error).self) { try data.setCover(of: "2024/a", to: nil, in: one) }
}

@Test func cameraNames() {
    #expect(PhotoInfo.camera(make: "Canon", model: "Canon EOS R6") == "Canon EOS R6")
    #expect(PhotoInfo.camera(make: "NIKON CORPORATION", model: "NIKON D90") == "NIKON D90")
    #expect(PhotoInfo.camera(make: "Apple", model: "iPhone 15") == "Apple iPhone 15")
    #expect(PhotoInfo.camera(make: " ", model: nil) == nil)
}

@Test func oldestFirstIsTheOtherWayRound() throws {
    let items = [item("2024/a/1", 5), item("2025/a/1", 1), item("2025/b/2", 9), item("2025/a/3", 1)]
    let found = sections(of: items, oldestFirst: true)
    #expect(found.flatMap(\.items).map(\.path) == ["2024/a/1", "2025/a/1", "2025/a/3", "2025/b/2"])
    #expect(Folder.all(in: found[1].items, covers: [:], oldestFirst: true).map(\.path) == ["2025/a", "2025/b"])
}

@Test func theOrderIsKeptWhenAnotherFolderIsChosen() throws {
    let data = DataFolder(url: try temporaryFolder())
    try data.setOldestFirst(true)
    #expect(try data.mediaFolder() == nil)
    try data.setMediaFolder(URL(filePath: "/one"))
    #expect(try data.oldestFirst() == false)
    try data.setOldestFirst(true)
    try data.setScrollSpeed(30)
    try data.setMediaFolder(URL(filePath: "/two"))
    #expect(try data.scrollSpeed() == 30)
    #expect(try data.oldestFirst() && data.mediaFolder()?.path == "/two")
}

@Test func rowsFillTheWidthWithoutCutting() {
    let ratios = (0..<500).map { [1.333, 0.75, 1.778, 1.5, 0.5625, 1, 9][$0 % 7] }
    for width in [300.0, 701, 1370, 3200] as [CGFloat] {
        let rows = Row.fill(ratios, width: width, height: 150, gap: 2)
        #expect(rows.flatMap(\.items) == Array(ratios.indices))
        for (row, next) in zip(rows, rows.dropFirst()) {
            #expect(row.frame(of: row.items.upperBound - 1).maxX == width && next.y == row.y + row.height + 2)
            for item in row.items.dropLast() { #expect(row.frame(of: item).maxX + 2 == row.frame(of: item + 1).minX) }
            for item in row.items where ratios[item] <= 3 { #expect(abs(row.frame(of: item).width - row.height * ratios[item]) < 4) }
        }
    }
    let wide = Row.fill(ratios, width: 1370, height: 150, gap: 2).dropLast()
    #expect(wide.allSatisfy { (105...200).contains($0.height) })
}

@Test func aFewPhotosAreNotStretched() {
    let rows = Row.fill([1.5, 1.5], width: 1370, height: 150, gap: 2)
    #expect(rows.count == 1 && rows[0].frame(of: 1) == CGRect(x: 227, y: 0, width: 225, height: 150))
    #expect(Row.fill([], width: 1370, height: 150, gap: 2).isEmpty)
}

@Test func yearsAtTheEdge() {
    let line = Timeline(stops: [.init(at: 0, year: "2016", month: "2016年12月"), .init(at: 0.2, year: "2016", month: "2016年7月"), .init(at: 0.5, year: "2015", month: "2015年3月"),
                                .init(at: 0.505, year: "2014"), .init(at: 0.9, year: "2013", month: "2013年1月"), .init(at: 1.4, year: "2012")])
    #expect(line.names(height: 1000).map(\.year) == ["2016", "2015", "2013", "2012"])
    #expect(line.names(height: 10000).count == 5)
    #expect(line.dots(height: 1000) == [0.2])
    #expect(line.label(at: 0.3) == "2016年7月" && line.label(at: 0.6) == "2014年" && line.label(at: 1) == "2012年")
    #expect(line.target(at: 0.495, height: 1000) == 0.5 && line.target(at: 0.3, height: 1000) == 0.2 && line.target(at: 0.6, height: 1000) == 0.505 && line.target(at: 7, height: 1000) == 1)
}

@Test func monthOnlyWhenTheYearIsRight() {
    #expect(Timeline.month(of: item("2015/a/1", 1_435_708_800_000)) == "2015年7月")
    #expect(Timeline.month(of: item("2009/a/1", 1_435_708_800_000)) == nil)
}

@Test func photosOfAYearByMonth() {
    let july = 1_435_708_800_000.0, day = 86_400_000.0
    let found = Timeline.months(of: [item("2015/a/1", july + 900 * day), item("2015/a/2", july + 5 * day), item("2015/a/3", july), item("2015/a/4", july - day)])
    #expect(found.map(\.items) == [0..<1, 1..<3, 3..<4] && found.map(\.month) == [nil, "2015年7月", "2015年6月"])
    let row = Row.fill([1.5, 1.5], width: 1370, height: 150, gap: 2)[0].moved(items: 10, y: 36)
    #expect(row.items == 10..<12 && row.frame(of: 11) == CGRect(x: 227, y: 36, width: 225, height: 150))
}

@Test func aJourneyOverNewYearStaysTogether() {
    let eve = 1_798_675_200_000.0, day = 86_400_000.0 // 2026-12-31
    func months(_ year: String, oldestFirst: Bool) -> [String?] {
        let photos = [item(year + "/trip/1", eve), item(year + "/trip/2", eve + day), item(year + "/scan/1", eve + 2000 * day)]
        return sections(of: photos, oldestFirst: oldestFirst).flatMap { Timeline.months(of: $0.items).map(\.month) }
    }
    #expect(months("2026", oldestFirst: false) == [nil, "2027年1月", "2026年12月"] && months("2026", oldestFirst: true) == ["2026年12月", "2027年1月", nil])
    #expect(months("2027", oldestFirst: false) == [nil, "2027年1月", "2026年12月"] && months("2027", oldestFirst: true) == ["2026年12月", "2027年1月", nil])
    #expect(Timeline.month(of: item("2027/a/1", eve - 31 * day)) == nil && Timeline.month(of: item("2025/a/1", eve)) == nil)
}

/// The same numbers each time.
private struct Dice: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9e37_79b9_7f4a_7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
        z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
        return z ^ (z >> 31)
    }
}

/// Ten years of ten photos each, a sea and a snow in every year.
private let memories = (0..<100).map { item("\(2010 + $0 / 10)/trip\($0 / 10)/\($0)", Double($0) * 86_400_000) }
private let memoryClues = Dictionary(uniqueKeysWithValues: memories.enumerated().map { index, item in
    (item.path, Clues(things: ["people"] + (index % 10 == 0 ? ["ocean"] : index % 10 == 1 ? ["snow"] : []), places: index % 10 == 2 ? ["京都"] : []))
})

@Test func walkGoesThroughAllWithoutRepeating() {
    var dice = Dice(state: 1), walk = Walk(items: memories, clues: memoryClues, using: &dice)
    var paths: [String] = []
    while paths.count < 100, let day = walk.nextDay(count: 5, using: &dice) { paths += day.items.map(\.path) }
    #expect(paths.count == 100 && Set(paths).count == 100)
    // Then it goes on, without the ones just seen.
    let more = walk.nextDay(count: 5, using: &dice)?.items.first?.path
    #expect(more != nil && !paths.suffix(8).contains(more!))
}

@Test func walkFollowsWhatPhotosHaveInCommon() {
    var dice = Dice(state: 2), links = 0
    for _ in 0..<50 {
        var walk = Walk(items: memories, clues: memoryClues, using: &dice), last: MediaItem?
        for _ in 0..<10 {
            let (items, link) = walk.nextDay(count: 1, using: &dice)!
            if case .thing(let thing) = link {
                links += 1
                #expect(memoryClues[items[0].path]!.things.contains(thing) && memoryClues[last!.path]!.things.contains(thing))
            }
            last = items[0]
        }
    }
    #expect(links > 20)
}

@Test func walksDiffer() {
    var dice = Dice(state: 3)
    let walks = (0..<20).map { _ in
        var walk = Walk(items: memories, clues: memoryClues, using: &dice)
        return (0..<5).compactMap { _ in walk.nextDay(count: 1, using: &dice)?.items[0].path }
    }
    #expect(Set(walks).count == 20)
}

@Test func walkMixesInAFewCovers() {
    var dice = Dice(state: 4), count = 0
    let covers = Set(memories.prefix(50).map(\.path))
    for _ in 0..<40 {
        var walk = Walk(items: memories, clues: [:], covers: covers, using: &dice)
        for _ in 0..<10 { if walk.nextDay(count: 1, using: &dice)?.link == .best { count += 1 } }
    }
    #expect((15...65).contains(count))
}

@Test func walkLeavesOutPapers() {
    var dice = Dice(state: 5)
    let all = Array(memories.prefix(4))
    let clues = [all[0].path: Clues(things: ["document"]), all[1].path: Clues(things: ["document", "people"]), all[2].path: Clues(things: ["receipt"])]
    #expect(Walk(items: all, clues: clues, covers: [all[2].path], using: &dice).items == Array(all[1...]))
    #expect(Walk(items: [all[0]], clues: clues, using: &dice).items.count == 1)
    var empty = Walk(items: [], clues: [:], using: &dice)
    #expect(empty.nextDay(count: 5, using: &dice) == nil)
}

@Test func timeOfAMemory() {
    // 2010-07-15, and a scan whose file is of 2010 in a folder of 1995.
    #expect(Walk.time(of: item("2010/trip/a", 1_279_152_000_000)) == "2010年 夏")
    #expect(Walk.time(of: item("1995/scan/a", 1_279_152_000_000)) == "1995年")
    #expect([12, 1, 2, 3, 5, 6, 9, 11].map(Walk.season) == [3, 3, 3, 0, 0, 1, 2, 2])
}

@Test func aDayHoldsPhotosOfOneOccasion() {
    var dice = Dice(state: 6)
    // Ten occasions of ten photos each, five minutes apart, and one that left a single photo.
    let days = (0..<100).map { item("\(2010 + $0 / 10)/trip\($0 / 10)/\($0)", Double($0 / 10) * 31_536_000_000 + Double($0 % 10) * 300_000) }
    var full = 0
    for _ in 0..<20 {
        var walk = Walk(items: days + [item("2009/alone/a", -31_536_000_000)], clues: [:], using: &dice)
        let found = walk.nextDay(count: 6, using: &dice)!.items
        #expect(Set(found.map(\.event)).count == 1 && Set(found.map(\.path)).count == found.count)
        if found.count == 6 { full += 1 }
    }
    #expect(full == 20)
}

@Test func walkPrefersPeople() {
    var dice = Dice(state: 7), people = 0
    let clues = Dictionary(uniqueKeysWithValues: memories.enumerated().map { ($1.path, Clues(things: $0 % 2 == 0 ? ["people"] : ["food"])) })
    for _ in 0..<50 {
        var walk = Walk(items: memories, clues: clues, using: &dice)
        for _ in 0..<5 { if clues[walk.nextDay(count: 1, using: &dice)!.items[0].path]?.things == ["people"] { people += 1 } }
    }
    #expect(people > 235)
}

@Test func nameOfAnOccasion() {
    #expect(Walk.name(of: item("2024/20240220_Kyoto_Nara/a")) == "Kyoto Nara")
    #expect(Walk.name(of: item("2024/2024-02-20 遠足/a")) == "遠足")
    #expect(Walk.name(of: item("2024/2024-02-20/a")) == "")
    #expect(Walk.name(of: item("2024/a")) == "")
}

@Test func walkPrefersPeopleTogether() {
    var dice = Dice(state: 8), count = [0, 0, 0, 0]
    // Two friends, someone alone, a selfie, and nobody near.
    let faces = [[0.1, 0.09], [0.1, 0.03], [0.3], []]
    let clues = Dictionary(uniqueKeysWithValues: memories.enumerated().map { ($1.path, Clues(things: ["people"], faces: faces[$0 % 4])) })
    for _ in 0..<200 {
        var walk = Walk(items: memories, clues: clues, using: &dice)
        for _ in 0..<5 { count[faces.firstIndex(of: clues[walk.nextDay(count: 1, using: &dice)!.items[0].path]!.faces!)!] += 1 }
    }
    #expect(count[0] > 550 && count[0] > count[1] * 2 && count[1] > count[2] && count[3] == 0)
}

@Test func aDayIsChosenByPeopleAndHoldsViewsToo() {
    var dice = Dice(state: 9)
    let day = (0..<10).map { item("2015/trip/\($0)", Double($0) * 300_000) }, other = item("2016/party/a", 31_536_000_000)
    let clues = Dictionary(uniqueKeysWithValues: (day + [other]).enumerated().map { ($1.path, $0 == 0 || $1 == other ? Clues(things: ["people"], faces: [0.1, 0.1]) : Clues(things: ["sky"], faces: [])) })
    var walk = Walk(items: day + [other], clues: clues, using: &dice)
    for _ in 0..<20 { #expect([day[0].path, other.path].contains(walk.nextDay(count: 4, using: &dice)!.items[0].path)) }
    for _ in 0..<5 { #expect(walk.nextDay(count: 8, using: &dice)!.items.count <= 2) }
    #expect(walk.pull(of: day[0]) > 0.9 && walk.pull(of: day[1]) < 0.2)
    // The rest of the day hangs behind it, and only then something else.
    var wall: Set<String> = []
    for _ in 0..<9 { wall.insert(walk.around(day[0], without: wall, using: &dice)!.path) }
    #expect(wall == Set(day[1...].map(\.path)))
    #expect(walk.around(day[0], without: wall, using: &dice) == other)
    var views = Walk(items: Array(day[1...]), clues: clues, using: &dice)
    #expect(views.nextDay(count: 4, using: &dice) != nil)
}

@Test func scatteredPhotosLeaveNoHole() {
    var dice = Dice(state: 10)
    for aspect in [1.54, 1.78, 2.39] as [Float] {
        for count in 4...8 {
            for _ in 0..<4 {
                let ratios = (0..<count).map { _ in [0.75, 1.33, 1.5].randomElement(using: &dice)! as Float }, weights = (0..<count).map { _ in Float.random(in: 0.5...1.3, using: &dice) }
                let sizes = Scatter.sizes(ratios: ratios, weights: weights, aspect: aspect), middles = Scatter.middles(of: sizes, aspect: aspect, using: &dice)
                var covered: Float = 0
                for a in 0..<count { for b in (a + 1)..<count { covered += Scatter.overlap(middles[a], sizes[a], middles[b], sizes[b]) } }
                #expect(covered / sizes.reduce(0) { $0 + $1.x * $1.y } < 0.06, "\(aspect) \(count)")
                #expect(Scatter.hole(middles, sizes, aspect: aspect) < 0.85, "\(aspect) \(count)")
            }
        }
    }
}

@Test func aJourneyShowsSeveralOfItsDays() {
    var dice = Dice(state: 11), days = 0
    // Five days of twenty photos, and one more in the same folder months later.
    let journey = (0..<100).map { item("2018/France/\($0)", 1_530_000_000_000 + Double($0 / 20) * 86_400_000 + Double($0 % 20) * 300_000) } + [item("2018/France/late", 1_540_000_000_000)]
    for _ in 0..<20 {
        var walk = Walk(items: Array(journey), clues: [:], using: &dice)
        let found = walk.nextDay(count: 8, using: &dice)!.items
        if found[0].filename == "late" { continue }
        #expect(!found.contains { $0.filename == "late" })
        days += Set(found.map { Int($0.mtime / 86_400_000) }).count
    }
    #expect(days >= 19 * 4)
}
