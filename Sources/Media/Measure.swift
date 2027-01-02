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
