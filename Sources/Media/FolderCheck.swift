import AppKit
import ImageIO
import MediaLibrary
import UniformTypeIdentifiers

/// Lets files come, go and change below an open window, and looks whether the app keeps up: see compare/folders.sh.
/// Works on photos it makes itself in a temporary folder, with data of its own.
@MainActor
enum FolderCheck {
    private static var hasFailed = false

    static func run(_ library: Library, in content: NSView) async {
        let root = URL.temporaryDirectory.appending(path: "media-check-" + UUID().uuidString)
        let one = root.appending(path: "one"), two = root.appending(path: "two"), red = CGColor(red: 1, green: 0, blue: 0, alpha: 1)
        let green = CGColor(red: 0, green: 1, blue: 0, alpha: 1), blue = CGColor(red: 0, green: 0, blue: 1, alpha: 1)
        for number in 0..<400 { make(one, "2024/trip/\(number).jpg", red, minute: number) }
        make(two, "2024/trip/7.jpg", blue, minute: 7)

        expect(library.media == nil && library.hasLoaded, "starts without a folder")
        await library.choose(one)
        await settle(library)
        expect(library.items.count == 400, "finds the photos")
        guard let grid = Measure.find(NSCollectionView.self, in: content), let scroll = grid.enclosingScrollView else { return expect(false, "has a grid") }
        func cell(_ path: String) -> ThumbnailCell? { grid.visibleItems().compactMap { $0 as? ThumbnailCell }.first { $0.shown?.path == path } }
        func top() -> String? { (grid.delegate as? GridController)?.topPath.map { library.sections[$0.section].items[$0.item].path } }

        scroll.contentView.scroll(to: NSPoint(x: 0, y: 2000))
        scroll.reflectScrolledClipView(scroll.contentView)
        try? await Task.sleep(for: .milliseconds(500))
        let before = top()
        for number in 0..<30 { make(one, "2025/new/\(number).jpg", green, minute: number) }
        await settle(library)
        expect(library.items.count == 430 && library.years.map(\.year) == ["2025", "2024"], "finds new photos")
        expect(before != nil && top() == before, "stays at the same photos: \(before ?? "-"), \(top() ?? "-")")

        library.resize(by: 1)
        try? await Task.sleep(for: .milliseconds(300))
        let row = library.items.firstIndex { $0.path == top() }.map { library.items[$0..<min($0 + 12, library.items.count)].map(\.path) } ?? []
        expect(before.map(row.contains) == true, "also when they are made larger")

        let size = grid.window?.contentLayoutRect.size ?? .zero, scale = grid.window?.backingScaleFactor ?? 1
        func widest() -> (place: CGFloat, picture: Int) {
            let cell = grid.visibleItems().first { $0.view.visibleRect.height > 50 } as? ThumbnailCell
            let contents = cell?.view.layer?.contents
            return (min(cell?.view.bounds.width ?? 0, cell?.view.bounds.height ?? 0) * scale, contents.map { CFGetTypeID($0 as CFTypeRef) == CGImage.typeID ? min(($0 as! CGImage).width, ($0 as! CGImage).height) : 0 } ?? 0)
        }
        while library.canResize(by: 1) { library.resize(by: 1) }
        for wider in stride(from: CGFloat(0), to: 400, by: 20) where widest().place <= 300 {
            grid.window?.setContentSize(NSSize(width: size.width + wider, height: size.height))
            try? await Task.sleep(for: .milliseconds(50))
        }
        try? await Task.sleep(for: .milliseconds(800))
        expect(widest().place > 300 && widest().picture >= 600, "reads a finer picture for a large place: \(widest())")
        while library.side > 200 { library.resize(by: -1) }
        grid.window?.setContentSize(size)
        try? await Task.sleep(for: .milliseconds(300))

        library.opened = library.items.firstIndex { $0.path == "2024/trip/200.jpg" }
        try? await Task.sleep(for: .milliseconds(500))
        try? FileManager.default.removeItem(at: one.appending(path: "2025/new/3.jpg"))
        await settle(library)
        expect(library.items.count == 429, "notices a photo that is gone")
        expect(library.opened.map { library.items[$0].path } == "2024/trip/200.jpg", "keeps the open photo open")
        expect(Measure.find(ViewerBox.self, in: content)?.shownIndex == library.opened, "and knows its new number")

        library.go(to: .folder("2024/trip"))
        try? await Task.sleep(for: .milliseconds(500))
        expect(color(cell("2024/trip/399.jpg")) == "red", "shows the thumbnail")
        make(one, "2024/trip/399.jpg", green, minute: 399)
        await settle(library)
        expect(color(cell("2024/trip/399.jpg")) == "green", "makes a new thumbnail for a changed photo")
        expect(library.place == .folder("2024/trip"), "stays in the folder")

        library.go(to: .all)
        make(one, "2026/stay/1.jpg", CGColor(gray: 1, alpha: 1), minute: 1, text: "GRAND HOTEL")
        await settle(library)
        library.search(for: "grand hotel")
        for _ in 0..<150 where library.items.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
        expect(library.items.map(\.path) == ["2026/stay/1.jpg"], "finds a new photo by the text in it")
        library.search(for: "")
        try? FileManager.default.removeItem(at: one.appending(path: "2026"))
        await settle(library)
        library.go(to: .folder("2024/trip"))

        let newest = library.items.first?.path
        library.opened = 5
        let open = library.items[5].path
        library.sort(oldestFirst: true)
        expect(library.items.last?.path == newest && library.opened.map { library.items[$0].path } == open, "puts the oldest first, and keeps the open photo open")
        library.sort(oldestFirst: false)
        library.opened = nil

        // What has a check mark among these names, in the toolbar and the menu bar. Each menu has to agree.
        func checked(_ names: [String]) -> [String] {
            func menus(in view: NSView) -> [NSMenu] {
                ((view as? NSSegmentedControl).map { control in (0..<control.segmentCount).compactMap(control.menu(forSegment:)) } ?? []) + view.subviews.flatMap(menus)
            }
            func marks(in menu: NSMenu) -> [String] {
                menu.delegate?.menuNeedsUpdate?(menu)
                menu.update()
                return menu.items.flatMap { ($0.state == .on && names.contains($0.title) ? [$0.title] : []) + ($0.submenu.map(marks) ?? []) }
            }
            let bar = [NSApp.mainMenu].compactMap { $0 }, tools = grid.window?.toolbar?.items.compactMap(\.menuFormRepresentation?.submenu) ?? []
            return (bar + tools + (grid.window?.contentView?.superview.map(menus) ?? [])).flatMap(marks)
        }
        for speed in [ScrollSpeed.fast, .slow, .medium] {
            library.scroll(at: speed)
            try? await Task.sleep(for: .milliseconds(200))
            let marks = checked(ScrollSpeed.allCases.map(\.name))
            expect(Set(marks) == [speed.name], "marks the speed in the menu: \(speed.name), \(marks)")
        }
        for oldest in [true, false] {
            library.sort(oldestFirst: oldest)
            try? await Task.sleep(for: .milliseconds(200))
            let marks = checked(["新しい順", "古い順"])
            expect(marks.count >= 2 && Set(marks) == [oldest ? "古い順" : "新しい順"], "marks the order in the menu: \(marks)")
        }

        func y() -> CGFloat { scroll.contentView.bounds.minY }
        func press(_ key: String, code: UInt16) {
            if let window = grid.window, let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                                      context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code) { NSApp.sendEvent(event) }
        }
        press(" ", code: 49)
        try? await Task.sleep(for: .milliseconds(300))
        let start = y(), clock = ContinuousClock.now
        try? await Task.sleep(for: .seconds(2))
        let speed = (y() - start) / ((ContinuousClock.now - clock) / .seconds(1))
        expect(library.scrollsSlowly && (45...75).contains(speed), "scrolls slowly after the space key: \(Int(speed)) points a second")
        library.opened = 5
        try? await Task.sleep(for: .milliseconds(300))
        let rest = y()
        try? await Task.sleep(for: .milliseconds(500))
        expect(y() == rest, "rests while a photo is open")
        library.opened = nil
        try? await Task.sleep(for: .milliseconds(500))
        expect(y() > rest, "and goes on afterwards")
        press(" ", code: 49)
        try? await Task.sleep(for: .milliseconds(200))
        let stopped = y()
        try? await Task.sleep(for: .milliseconds(300))
        expect(!library.scrollsSlowly && y() == stopped, "stops with the space key")
        scroll.contentView.scroll(to: NSPoint(x: 0, y: grid.frame.height - scroll.contentView.bounds.height - 10))
        library.scrollsSlowly = true
        try? await Task.sleep(for: .milliseconds(800))
        expect(!library.scrollsSlowly && abs(y() - (grid.frame.height - scroll.contentView.bounds.height)) < 1, "stops by itself at the end")
        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)

        try? await Task.sleep(for: .milliseconds(500))
        let made = library.files.map { $0.thumbnail(of: "2024/trip/399.jpg") }, tags = await library.about(library.items[0]).tags
        func number(_ url: URL?) -> Int? { url.flatMap { try? FileManager.default.attributesOfItem(atPath: $0.path)[.systemFileNumber] as? Int } }
        let old = number(made)
        library.clearCache()
        await settle(library)
        expect(old != nil && number(made) != nil && number(made) != old && cell("2024/trip/399.jpg")?.hasPicture == true, "makes the thumbnails again after clearing the cache")
        expect(await library.about(library.items[0]).tags == tags && library.items.count == 400, "and keeps the photos and tags")

        let away = root.appending(path: "away")
        try? FileManager.default.moveItem(at: one, to: away)
        await settle(library)
        expect(library.items.count == 400 && library.problem != nil, "keeps what it knows when the disk is gone")
        try? FileManager.default.moveItem(at: away, to: one)
        await settle(library)
        expect(library.items.count == 400 && library.problem == nil, "and goes on when it is back")

        await library.choose(two)
        await settle(library)
        guard let other = Measure.find(NSCollectionView.self, in: content) else { return expect(false, "shows the other folder") }
        expect(library.items.count == 1 && color(other.visibleItems().first as? ThumbnailCell) == "blue", "does not mix up photos of the same name in another folder")
        for number in 1...2 { make(two, "2024/trip/sub/\(number).jpg", green, minute: number) }
        await settle(library)
        func sub() -> Folder? { library.years.first?.folders.first?.children.first }
        library.go(to: .folder("2024/trip"))
        expect(library.items.count == 3 && library.subfolders.map(\.name) == ["sub"] && sub()?.cover.filename == "2.jpg", "shows a folder within a folder")
        if let item = library.items.first(where: { $0.path == "2024/trip/sub/1.jpg" }) { library.toggleCover(item) }
        expect(sub()?.cover.filename == "1.jpg", "takes the chosen cover")
        library.go(to: .folder("2024/trip/sub"))
        library.goUp()
        expect(library.place == .folder("2024/trip"), "goes up to the folder around it")
        await library.choose(one)
        await library.choose(two)
        expect(sub()?.cover.filename == "1.jpg", "still has the cover when the folder is chosen again")
        try? FileManager.default.removeItem(at: two.appending(path: "2024/trip/sub/1.jpg"))
        await settle(library)
        expect(sub()?.cover.filename == "2.jpg", "takes another cover when the chosen one is gone")
        await settle(library)

        await library.choose(one)
        expect(library.items.count == 429, "knows the first folder at once when it is chosen again")
        await settle(library)
        try? FileManager.default.removeItem(at: root)
        exit(hasFailed ? 1 : 0)
    }

    private static func expect(_ isRight: Bool, _ what: String) {
        print(isRight ? "ok" : "FAILED", what)
        if !isRight { hasFailed = true }
    }

    /// Looks again, and waits until the thumbnails are there too.
    private static func settle(_ library: Library) async {
        library.rescan()
        while library.isScanning { try? await Task.sleep(for: .milliseconds(20)) }
        try? await Task.sleep(for: .milliseconds(700))
    }

    private static func make(_ root: URL, _ path: String, _ color: CGColor, minute: Int, text: String? = nil) {
        let url = root.appending(path: path)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let context = CGContext(data: nil, width: 900, height: 600, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(color)
        context.fill([CGRect(x: 0, y: 0, width: 900, height: 600)])
        if let text {
            context.textPosition = CGPoint(x: 60, y: 260)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 100)])), context)
        }
        let time = String(format: "%@:05:01 %02d:%02d:00", String(path.prefix(4)), 8 + minute / 60, minute % 60)
        let file = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(file, context.makeImage()!, [kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: time]] as CFDictionary)
        CGImageDestinationFinalize(file)
    }

    private static func color(_ cell: ThumbnailCell?) -> String {
        guard let contents = cell?.view.layer?.contents, CFGetTypeID(contents as CFTypeRef) == CGImage.typeID else { return "none" }
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        context?.draw(contents as! CGImage, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return ["red", "green", "blue"][pixel.prefix(3).enumerated().max { $0.element < $1.element }!.offset]
    }
}
