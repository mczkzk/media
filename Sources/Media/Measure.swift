import AppKit
import AVKit
import MediaLibrary

/// Scrolls and turns pages by itself and prints how fast it went: see compare/run.sh.
/// compare/measure.js does the same in Media Viewer, so a change here belongs there too.
@MainActor
enum Measure {
    static func runIfAsked(_ library: Library) async {
        guard let part = ProcessInfo.processInfo.environment["MEASURE"] else { return }
        Task {
            try? await Task.sleep(for: .seconds(120))
            print("FAILED: took too long")
            exit(1)
        }
        if part == "folders" {
            while !library.hasLoaded { try? await Task.sleep(for: .milliseconds(50)) }
            guard let window = NSApp.windows.first(where: \.isVisible), let content = window.contentView else { print("FAILED: no window"); exit(1) }
            window.level = .floating
            window.orderFrontRegardless()
            await FolderCheck.run(library, in: content)
            exit(1)
        }
        while library.items.isEmpty {
            if let problem = library.problem { print("FAILED: \(problem)"); exit(1) }
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard let window = NSApp.windows.first(where: \.isVisible), let content = window.contentView else { print("FAILED: no window"); exit(1) }
        // In front of everything without taking the keys: a covered window is drawn less often.
        if part == "lantern" {
            await lantern(library)
            exit(0)
        }
        window.level = .floating
        window.setContentSize(NSSize(width: 1600, height: 1000))
        window.orderFrontRegardless()
        try? await Task.sleep(for: .seconds(3))
        guard let grid = find(NSCollectionView.self, in: content), let scroll = grid.enclosingScrollView else { print("FAILED: no grid"); exit(1) }

        if part == "look" {
            // Draws each screen into a file by itself, which needs no permission to record the screen: see compare/look.sh.
            guard let folder = ProcessInfo.processInfo.environment["PICTURES"], let frame = content.superview else { print("FAILED: set PICTURES"); exit(1) }
            let photo = library.items.firstIndex { $0.type == .image } ?? 0
            func draw(_ view: NSView, as name: String) {
                guard let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
                view.cacheDisplay(in: view.bounds, to: picture)
                try? picture.representation(using: .png, properties: [:])?.write(to: URL(filePath: folder).appending(path: name + ".png"))
            }
            func cards() -> NSView? {
                func all(in view: NSView) -> [NSScrollView] { ((view as? NSScrollView).map { [$0] } ?? []) + view.subviews.flatMap(all) }
                return all(in: content).compactMap(\.documentView).filter { !($0 is NSCollectionView || $0 is NSOutlineView) }.max { $0.frame.height < $1.frame.height }
            }
            let steps: [(String, () -> Void)] = [
                ("library", {}), ("larger", { library.resize(by: 1) }), ("moving", { library.scrollsSlowly = true }), ("still", { library.scrollsSlowly = false }), ("photo", { library.opened = photo + 3 }),
                ("videos", { library.go(to: .videos) }), ("video", { library.opened = 0 }),
                ("info", { library.go(to: .all); library.showsInfo = true; library.opened = library.items.firstIndex { $0.type == .image && $0.latitude != nil } }),
                ("info-no-place", { library.opened = library.items.firstIndex { $0.type == .image && $0.latitude == nil && $0.path.lowercased().hasSuffix("jpg") } }),
                ("info-video", { library.opened = library.items.firstIndex { $0.type == .video } }),
                ("folders", { library.go(to: .folders) }), ("cards-down", { cards()?.scroll(NSPoint(x: 0, y: 1500)) }),
                ("cards-small", { library.resize(by: -3) }), ("cards-large", { library.resize(by: 4) }), ("cards-back", { library.resize(by: -1) }),
                ("subfolders", { library.go(to: library.years.flatMap(\.folders).first { !$0.children.isEmpty }.map { .folder($0.path) } ?? .all) }),
                ("oldest", { library.go(to: .all); library.sort(oldestFirst: true) }), ("newest", { library.sort(oldestFirst: false) }),
                ("year", { library.go(to: .year("2024")) }), ("back", { library.go(to: .all) }),
                ("search", { library.search(for: "sakura") }), ("nothing", { library.search(for: "zzzz") }), ("cleared", { library.search(for: "") }),
            ]
            // ONLY=years leaves out the rest, for a quick look.
            for (name, step) in ProcessInfo.processInfo.environment["ONLY"] == "years" ? [] : steps {
                let start = CACurrentMediaTime()
                step()
                print(String(format: "%.1f ms", (CACurrentMediaTime() - start) * 1000), terminator: "  ")
                try? await Task.sleep(for: .seconds(1.5))
                draw(frame, as: name)
                let first = find(NSCollectionView.self, in: content)?.item(at: IndexPath(item: 0, section: 0)) as? ThumbnailCell
                print(first?.shown?.path == library.items.first?.path || library.items.isEmpty ? "ok" : "FAILED", name, library.items.count)
                if let video = find(AVPlayerView.self, in: content)?.player {
                    print("video: ready \(video.currentItem?.status == .readyToPlay), at \(video.currentTime().seconds) s")
                }
            }
            // The years at the right edge, with the pointer on them, over the photos and over the cards.
            for (place, name) in [(Place.all, "years"), (.folders, "card-years")] {
                library.go(to: place)
                try? await Task.sleep(for: .seconds(1))
                guard let view = find(ScrubberView.self, in: content, where: { $0.hasYears }), let line = view.scrub.timeline() else { print("FAILED", name); continue }
                for (part, index) in [("middle", line.stops.count / 2), ("last", line.stops.count - 1), ("first", 0)] {
                    let stop = line.stops[index]
                    view.scrub.move(stop.at)
                    view.point(at: 14 + stop.at * (view.bounds.height - 28))
                    try? await Task.sleep(for: .seconds(1))
                    draw(frame, as: name + "-" + part)
                    print(abs(view.scrub.place() - stop.at) < 0.1 ? "ok" : "FAILED", name, part, view.scrub.place(), stop.at)
                }
                view.point(at: nil)
            }
            // Glass and video come out empty in these pictures, so the list is drawn alone and the video only asked.
            if let list = find(NSOutlineView.self, in: content) {
                draw(list, as: "sidebar")
                if let activity = library.activity, let area = list.enclosingScrollView {
                    let below = area.convert(area.bounds, to: nil).minY
                    print(below > 20 ? " ok " : "FAILED", "list ends \(Int(below)) points above the bottom, with: \(activity)")
                }
            }
            exit(0)
        }

        var result: [String: Any] = ["period": 1000 / Double(window.screen?.maximumFramesPerSecond ?? 60)]
        let frames = Frames(view: grid)
        func go(to y: CGFloat) {
            scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
        func missing() -> (missing: Int, all: Int) {
            let area = scroll.contentView.bounds
            let places = grid.collectionViewLayout?.layoutAttributesForElements(in: area).filter { $0.representedElementCategory == .item } ?? []
            let there = places.filter { $0.indexPath.map { (grid.item(at: $0) as? ThumbnailCell)?.hasPicture == true } ?? false }
            return (places.count - there.count, places.count)
        }

        // At the largest size finer pictures are read as well.
        while ProcessInfo.processInfo.environment["LARGE"] != nil, library.canResize(by: 1) { library.resize(by: 1) }
        // MEASURE=scroll or MEASURE=turns does only that half; anything else does both.
        var jumps: [Double] = []
        for place in part == "turns" ? [] : [0.35, 0.62, 0.15, 0.8, 0.5, 0.95] {
            let start = CACurrentMediaTime()
            go(to: (grid.frame.height - 1000) * place)
            repeat { _ = await frames.next() } while missing().missing > 0 && CACurrentMediaTime() - start < 10
            jumps.append((CACurrentMediaTime() - start) * 1000)
            try? await Task.sleep(for: .milliseconds(700))
        }
        result["jumps"] = jumps

        var scrolls: [[String: Any]] = []
        for (speed, from) in part == "turns" ? [] : [(2000.0, 3000.0), (8000, 20000), (30000, 60000)] {
            go(to: from)
            try? await Task.sleep(for: .seconds(1))
            let start = await frames.next()
            var last = start, intervals: [Double] = [], lacking: [Double] = []
            while last - start < 4 {
                go(to: from + (last - start) * speed)
                let now = await frames.next()
                intervals.append((now - last) * 1000)
                let count = missing()
                lacking.append(Double(count.missing) / Double(max(1, count.all)))
                last = now
            }
            scrolls.append(["speed": speed, "intervals": intervals, "lacking": lacking])
        }
        result["scrolls"] = scrolls

        var turns: [[String: Any]] = []
        library.showsInfo = ProcessInfo.processInfo.environment["INFO"] != nil
        for (name, ending) in part == "scroll" ? [] : [("heic", "heic"), ("jpeg", "jpg")] {
            let run = 11
            // Places in the library where that many photos of the kind follow one another.
            let starts = library.items.indices.dropLast(run).filter { first in
                library.items[first..<(first + run)].allSatisfy { $0.path.lowercased().hasSuffix(ending) }
            }
            guard !starts.isEmpty else { continue }
            for part in [0.2, 0.8] {
                let first = starts[Int(Double(starts.count - 1) * part)]
                var times: [Double] = []
                for index in first..<(first + run) {
                    let start = CACurrentMediaTime()
                    library.opened = index
                    repeat { _ = await frames.next() } while find(ViewerBox.self, in: content)?.shownIndex != index && CACurrentMediaTime() - start < 10
                    times.append((CACurrentMediaTime() - start) * 1000)
                    try? await Task.sleep(for: .milliseconds(350))
                }
                library.opened = nil
                try? await Task.sleep(for: .milliseconds(300))
                turns.append(["kind": name, "first": library.items[first].path, "times": times])
            }
        }
        result["turns"] = turns
        print(String(decoding: try! JSONSerialization.data(withJSONObject: result), as: UTF8.self))
        exit(0)
    }

    /// Lets a lantern turn for two days, draws it at several moments, and says whether it kept up with the screen.
    private static func lantern(_ library: Library) async {
        // Drawing pictures holds up the frames, so the speed only counts without them.
        let folder = ProcessInfo.processInfo.environment["PICTURES"]
        func draw(_ name: String) { if let folder { library.lantern?.picture(at: URL(filePath: folder).appending(path: "lantern-\(name).png")) } }
        await Lantern.start(library)
        guard let lantern = library.lantern else { print("FAILED: no lantern"); return }
        func wait(_ name: String, until isThere: () -> Bool) async {
            let start = CACurrentMediaTime()
            while !isThere(), CACurrentMediaTime() - start < 30 { try? await Task.sleep(for: .milliseconds(5)) }
            print(isThere() ? "ok" : "FAILED", name)
        }
        await wait("first day comes") { lantern.days == 1 }
        try? await Task.sleep(for: .seconds(3))
        draw("1-coming")
        await wait("first day is complete") { lantern.isComplete }
        draw("1-complete")
        let first = lantern.shownItems
        print(String(format: "%d photos, %.0f%% covered by others, emptiest point %.2f away", first.count, lantern.covered * 100, lantern.hole))
        await wait("second day comes") { lantern.days == 2 }
        for part in 1...4 {
            try? await Task.sleep(for: .seconds(3))
            draw("2-coming\(part)")
        }
        await wait("second day is complete") { lantern.isComplete }
        draw("2-complete")
        print(Set(lantern.shownItems.map(\.path)).isDisjoint(with: first.map(\.path)) ? "ok" : "FAILED", String(format: "%d other photos, %.0f%% covered, emptiest point %.2f away", lantern.shownItems.count, lantern.covered * 100, lantern.hole))
        let steps = zip(lantern.moments.dropFirst(60), lantern.moments.dropFirst(59)).map { ($0 - $1) * 1000 }, period = (steps.sorted()[steps.count / 2])
        let work = lantern.work.sorted()
        print(String(format: "\(lantern.pixels) frames %d, every %.1f ms, late %d, longest %.1f ms; graphics chip: median %.1f ms, longest %.1f ms", steps.count, period, steps.filter { $0 > period * 1.5 }.count, steps.max() ?? 0, work[work.count / 2], work.last ?? 0))
        if folder == nil { print("late after seconds:", zip(steps, lantern.moments.dropFirst(60)).filter { $0.0 > period * 1.5 }.map { String(format: "%.1f (%.0f ms)", $0.1 - lantern.moments[0], $0.0) }) }
        print(lantern.links)
        print(lantern.wall.twice == 0 && lantern.wall.all > 0 ? "ok" : "FAILED", "no photo twice among \(lantern.wall.all) on the wall")
        func press(_ key: String, _ code: UInt16) {
            if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code) { _ = lantern.press(event) }
        }
        press(" ", 49)
        let held = lantern.shownItems, item = held.last!
        if let point = lantern.middle(of: item) { lantern.click(at: point) }
        try? await Task.sleep(for: .seconds(2))
        print(lantern.nearItem != nil && lantern.isHeld && lantern.shownItems == held ? "ok" : "FAILED", "a click brings a photo near, and the others wait")
        draw("near")
        if let folder, let view = lantern.writing, let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: picture)
            try? picture.representation(using: .png, properties: [:])?.write(to: URL(filePath: folder).appending(path: "lantern-writing.png"))
        }
        press("\u{1b}", 53)
        print(lantern.nearItem == nil && library.lantern != nil ? "ok" : "FAILED", "Esc first puts it back")
        if let point = lantern.middle(of: item) { lantern.click(at: point) }
        let near = lantern.nearItem
        press("\r", 36)
        print(library.opened.map { library.items[$0] } == near && near != nil ? "ok" : "FAILED", "opens the photo among \(library.items.count)")
        try? await Task.sleep(for: .seconds(1.5))
        print(library.lantern == nil ? "ok" : "FAILED", "ends")
        library.go(to: .all)
        await Lantern.start(library)
        try? await Task.sleep(for: .seconds(1))
        if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53) { _ = library.lantern?.press(event) }
        try? await Task.sleep(for: .seconds(1.5))
        print(library.lantern == nil && library.opened == nil && library.place == .all ? "ok" : "FAILED", "Esc leads back to the list")
    }

    static func find<T: NSView>(_ type: T.Type, in view: NSView, where isWanted: (T) -> Bool = { _ in true }) -> T? {
        if let view = view as? T, isWanted(view) { return view }
        for child in view.subviews { if let found = find(type, in: child, where: isWanted) { return found } }
        return nil
    }
}

/// Waits for the screen's next frame.
@MainActor
private final class Frames: NSObject {
    private var link: CADisplayLink?
    private var waiting: CheckedContinuation<Double, Never>?

    init(view: NSView) {
        super.init()
        link = view.displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    func next() async -> Double { await withCheckedContinuation { waiting = $0 } }

    @objc private func tick() {
        waiting?.resume(returning: CACurrentMediaTime())
        waiting = nil
    }
}
