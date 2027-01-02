import MediaLibrary
@preconcurrency import MetalKit
import SwiftUI

/// What is written over the lantern.
@MainActor @Observable
final class LanternText {
    var time = ""
    var folder = ""
    var showsTime = false
    var isHeld = false
    var isNear = false
    var showsKeys = false
}

/// A revolving lantern seen from within. Photos of one day float in it, large and small and none in the middle, so that the eye finds its own.
/// One after the other dissolves into sparks that become a photo of the next day. Covers the screen until Esc. Which day follows is up to `Walk`.
@MainActor
final class Lantern: NSObject, MTKViewDelegate {
    private struct Photo {
        let item: MediaItem
        var texture: MTLTexture
    }

    /// Where a photo floats, in halves of the screen's height from the middle.
    private struct Spot {
        var middle: SIMD2<Float>, size: SIMD2<Float>
        var lean: Float, depth: Float
    }

    private final class Floating {
        var photo: Photo, spot: Spot
        /// Those that turn into it. None when it comes out of the flame.
        var former: [(photo: Photo, spot: Spot, seed: Float)] = []
        let day: Int
        var change: Float = 0
        let seed: Float
        /// How near it has come after a click, from 0 to 1.
        var near: Float = 0

        init(photo: Photo, spot: Spot, seed: Float, day: Int) {
            self.day = day
            self.photo = photo
            self.spot = spot
            self.seed = seed
        }
    }

    /// A place on the wall, which gets another photo each time it comes around behind the viewer.
    private final class Place {
        let angle, y, height, seed: Float
        var item: MediaItem?
        /// On its way here, so that no other place takes it too.
        var awaited: String?
        var texture: MTLTexture?
        var shown: Float = 0
        var isStale = true
        var isLoading = false
        /// Seconds until its photo fades, to make room for another day.
        var leavesIn: Float?
        /// Since it got its photo.
        var wasSeen = false

        init(angle: Float, y: Float, height: Float, seed: Float) {
            self.angle = angle
            self.y = y
            self.height = height
            self.seed = seed
        }
    }

    /// Seconds for one photo to become another, from one such change to the next, and for a day to rest when it is complete.
    private static let changeTime: Float = 4.5, pause: Float = 1.5, rest: Float = 8
    /// In radians a second, about two minutes for once around.
    private static let turning: Float = 0.05
    /// How fast the photos float by.
    private static let drift: Float = 0.014

    private let library: Library
    private let media: URL
    private let thumbnails: Thumbnails
    private let renderer: LanternRenderer
    private let text = LanternText()
    private let view: MTKView
    private let window: LanternWindow
    private var random = SystemRandomNumberGenerator()
    private var walk: Walk
    private var scene = LanternRenderer.Scene()
    private var places: [Place] = []
    /// The oldest first.
    private var floating: [Floating] = []
    /// Of the present day, still to come.
    private var queue: [(photo: Photo, spot: Spot)] = []
    private var nextDay: [(photo: Photo, spot: Spot)]?
    private var today: MediaItem?
    private var loading: Task<Void, Never>?
    private var untilNext: Float = 1.5
    private weak var near: Floating?
    private var isImpatient = false
    private var isEnding = false
    private var last: CFTimeInterval?
    private var keysUntil: CFTimeInterval = 0
    private var wakefulness: NSObjectProtocol?

    /// For checks: how long the graphics chip took for each frame, when each was drawn, and how the days are linked.
    private(set) var work: [Double] = [], moments: [Double] = [], links: [Walk.Link] = []
    private(set) var days = 0
    var isComplete: Bool { days > 0 && queue.isEmpty && floating.allSatisfy { $0.change >= 1 } }
    var isHeld: Bool { text.isHeld }
    var nearItem: MediaItem? { near?.photo.item }
    var shownItems: [MediaItem] { floating.map(\.photo.item) }
    var pixels: String { "\(Int(view.drawableSize.width)) x \(Int(view.drawableSize.height)):" }
    /// How many photos hang on the wall, and how many of them more than once.
    var wall: (all: Int, twice: Int) {
        let paths = places.compactMap { $0.item?.path }
        return (paths.count, paths.count - Set(paths).count)
    }
    var writing: NSView? { view.subviews.first }
    /// How much of the photos lies under others.
    var covered: Float {
        var hidden: Float = 0, all: Float = 0
        for (index, one) in floating.enumerated() {
            all += one.spot.size.x * one.spot.size.y
            for other in floating[(index + 1)...] { hidden += Scatter.overlap(one.spot.middle, one.spot.size, other.spot.middle, other.spot.size) }
        }
        return all > 0 ? hidden / all : 0
    }
    /// How far the emptiest point is from a photo, in halves of the screen's height.
    var hole: Float { Scatter.hole(floating.map(\.spot.middle), floating.map(\.spot.size), aspect: aspect) }
    func middle(of item: MediaItem) -> CGPoint? {
        floating.first { $0.photo.item == item }.map { CGPoint(x: CGFloat($0.spot.middle.x / aspect + 1) / 2 * view.bounds.width, y: CGFloat(1 - $0.spot.middle.y) / 2 * view.bounds.height) }
    }

    static func start(_ library: Library) async {
        guard library.lantern == nil, !library.isLighting, let media = library.media, let thumbnails = library.thumbnails, !library.items.isEmpty,
              let screen = NSApp.keyWindow?.screen ?? NSApp.windows.first(where: \.isVisible)?.screen ?? NSScreen.main, let device = MTLCreateSystemDefaultDevice() else { return }
        library.isLighting = true
        defer { library.isLighting = false }
        library.scrollsSlowly = false
        let items = library.items, clues = await library.clues(for: items), covers = library.coverPaths, seen = Set(library.seenInLantern)
        do {
            let (renderer, walk) = try await Task.detached(priority: .userInitiated) {
                var random = SystemRandomNumberGenerator()
                return (try LanternRenderer(device: device), Walk(items: items, clues: clues, covers: covers, seenBefore: seen, using: &random))
            }.value
            guard let renderer else { return }
            library.lantern = Lantern(library: library, media: media, thumbnails: thumbnails, renderer: renderer, walk: walk, screen: screen)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    private init(library: Library, media: URL, thumbnails: Thumbnails, renderer: LanternRenderer, walk: Walk, screen: NSScreen) {
        self.library = library
        self.media = media
        self.thumbnails = thumbnails
        self.renderer = renderer
        self.walk = walk
        view = MTKView(frame: CGRect(origin: .zero, size: screen.frame.size), device: renderer.device)
        window = LanternWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        super.init()
        view.colorPixelFormat = LanternRenderer.drawableFormat
        view.colorspace = CGColorSpace(name: CGColorSpace.displayP3)
        view.preferredFramesPerSecond = screen.maximumFramesPerSecond
        view.delegate = self
        scene.turn = .random(in: 0..<(2 * .pi), using: &random)
        for row in 0..<3 {
            for column in 0..<12 {
                let jitter = Float.random(in: -0.15...0.15, using: &random)
                places.append(Place(angle: (Float(column) + (row == 1 ? 0.5 : 0)) * .pi / 6 + jitter * 0.3, y: Float(1 - row) * 2.95 + jitter, height: .random(in: 2.0...2.65, using: &random), seed: .random(in: 0..<50, using: &random)))
            }
        }

        let over = NSHostingView(rootView: LanternOverlay(text: text, click: { [weak self] in self?.click(at: $0) }, move: { [weak self] in self?.pointerMoved() }, open: { [weak self] in self?.openPhoto() }))
        over.frame = view.bounds
        over.autoresizingMask = [.width, .height]
        view.addSubview(over)
        window.contentView = view
        window.setFrame(screen.frame, display: false)
        window.backgroundColor = .black
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.fullScreenAuxiliary]
        window.press = { [weak self] in self?.press($0) ?? false }
        window.alphaValue = 0
        if ProcessInfo.processInfo.environment["MEASURE"] == nil {
            window.makeKeyAndOrderFront(nil)
            NSApp.presentationOptions = [.hideDock, .hideMenuBar]
        } else {
            // A check leaves the screen and the keys to the user, but draws as many pixels.
            let scale = screen.backingScaleFactor, shape = ProcessInfo.processInfo.environment["SHAPE"].flatMap(Double.init) ?? screen.frame.width / screen.frame.height
            let size = CGSize(width: screen.frame.height / 4 * shape, height: screen.frame.height / 4)
            window.level = .floating
            window.setFrame(CGRect(origin: screen.visibleFrame.origin, size: size), display: false)
            window.orderFrontRegardless()
            view.autoResizeDrawable = false
            view.drawableSize = CGSize(width: screen.frame.height * scale * shape, height: screen.frame.height * scale)
        }
        wakefulness = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Lantern")
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 1.2
            window.animator().alphaValue = 1
        }
        pointerMoved()
        prepareDay()
    }

    private var aspect: Float { scene.slope.x / scene.slope.y }
    /// As many as there is room for.
    private var count: Int { min(9, max(5, Int((aspect * 3.2).rounded()))) }

    // MARK: - What the viewer does

    func end(then done: @escaping () -> Void = {}) {
        guard !isEnding else { return }
        isEnding = true
        loading?.cancel()
        NSCursor.setHiddenUntilMouseMoves(false)
        NSApp.presentationOptions = []
        if let wakefulness { ProcessInfo.processInfo.endActivity(wakefulness) }
        done()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.7
            window.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated {
                self.view.isPaused = true
                self.view.delegate = nil
                self.window.orderOut(nil)
                self.library.lantern = nil
            }
        }
    }

    func press(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.isDisjoint(with: [.command, .option, .control]) else { return false }
        switch event.charactersIgnoringModifiers {
        case "\u{1b}":
            if near == nil { end() } else { bringNear(nil) }
        case " ":
            if near == nil { text.isHeld.toggle() } else { bringNear(nil) }
        case "\r": openPhoto()
        default:
            guard event.specialKey == .rightArrow else { return false }
            bringNear(nil)
            text.isHeld = false
            isImpatient = true
        }
        return true
    }

    func openPhoto() {
        guard let item = near?.photo.item else { return }
        end { self.library.reveal(item) }
    }

    /// Only a photo the viewer has chosen comes to the middle.
    func click(at point: CGPoint) {
        if near != nil { return bringNear(nil) }
        let x = (Float(point.x / view.bounds.width) * 2 - 1) * aspect, y = 1 - Float(point.y / view.bounds.height) * 2
        bringNear(floating.last { $0.change > 0.8 && abs($0.spot.middle.x - x) < $0.spot.size.x / 2 && abs($0.spot.middle.y - y) < $0.spot.size.y / 2 })
    }

    private func bringNear(_ one: Floating?) {
        near = one
        text.isNear = one != nil
        write(one?.photo.item ?? today)
        guard let one else { return }
        let item = one.photo.item
        Task {
            // So large it needs more pixels.
            if let texture = await texture(of: item, side: Int(min(1800, view.drawableSize.height * 0.85))), one.photo.item == item { one.photo.texture = texture }
        }
    }

    private func write(_ item: MediaItem?) {
        guard let item else { return }
        text.time = Walk.time(of: item)
        text.folder = Walk.name(of: item)
    }

    private func pointerMoved() {
        keysUntil = CACurrentMediaTime() + 4
        text.showsKeys = true
    }

    // MARK: - Photos

    private func prepareDay() {
        nextDay = nil
        loading = Task {
            // Files that cannot be read are passed over. If none can, the disk is probably gone.
            for _ in 0..<10 {
                guard !Task.isCancelled, let (items, link) = walk.nextDay(count: count, using: &random) else { return }
                var photos: [Photo] = []
                for item in items {
                    if let texture = await texture(of: item, side: 800) { photos.append(Photo(item: item, texture: texture)) }
                    guard !Task.isCancelled else { return }
                }
                guard !photos.isEmpty else { continue }
                links.append(link)
                for photo in photos { library.noteSeenInLantern(photo.item) }
                let spots = await plan(photos)
                guard !Task.isCancelled else { return }
                nextDay = Array(zip(photos, spots))
                return
            }
        }
    }

    private func texture(of item: MediaItem, side: Int) async -> MTLTexture? {
        let media = media, renderer = renderer
        // Away from Swift's own threads, as reading a video makes its thread wait.
        return await withCheckedContinuation { waiting in
            DispatchQueue.global(qos: .userInitiated).async { waiting.resume(returning: Decoding.preview(of: item, in: media, side: side).flatMap(renderer.texture)) }
        }
    }

    /// Where the photos of a day are to float. Friends together get more room than a view.
    private func plan(_ photos: [Photo]) async -> [Spot] {
        let aspect = aspect, ratios = photos.map { min(2.6, max(0.5, Float($0.texture.width) / Float($0.texture.height))) }, weights = photos.map { 0.5 + 0.8 * Float(walk.pull(of: $0.item)) }
        return await Task.detached(priority: .userInitiated) {
            var random = SystemRandomNumberGenerator()
            let sizes = Scatter.sizes(ratios: ratios, weights: weights, aspect: aspect), middles = Scatter.middles(of: sizes, aspect: aspect, using: &random)
            return zip(sizes, middles).map { size, middle in
                // A little to the left, as it floats to the right from there.
                Spot(middle: [max(size.x / 2 + 0.03 - aspect, middle.x - 0.1), middle.y], size: size, lean: .random(in: -0.035...0.035, using: &random), depth: .random(in: 4.7...5.6, using: &random))
            }
        }.value
    }

    /// Lets the next photo of the day come, out of one or more of the day before, so that none of those is left in the end.
    private func bringNext() {
        let (photo, spot) = queue.removeFirst(), new = Floating(photo: photo, spot: spot, seed: .random(in: 0..<50, using: &random), day: days)
        let old = floating.filter { $0.day < days }, number = (old.count + queue.count) / (queue.count + 1)
        // Those that have only just come are spared as long as others can go.
        let going = old.filter { $0.change >= 1 || queue.isEmpty }.prefix(number)
        new.former = going.map { ($0.photo, $0.spot, $0.seed) }
        floating.removeAll { one in going.contains { $0 === one } }
        floating.append(new)
    }

    private func beginDay(_ photos: [(photo: Photo, spot: Spot)]) {
        queue = photos
        today = photos[0].photo.item
        days += 1
        isImpatient = false
        text.showsTime = false
        prepareDay()
        // The whole lantern becomes another day, one place after the other.
        if days > 1 { for place in places { place.leavesIn = .random(in: 0...8, using: &random) } }
    }

    private func hang(_ place: Place) {
        guard !place.isLoading, let today else { return }
        place.isLoading = true
        let others = Set(places.flatMap { [$0.item?.path, $0.awaited].compactMap { $0 } } + floating.map(\.photo.item.path))
        guard let item = walk.around(today, without: others, using: &random) else {
            // Too few photos for another one. The old one stays.
            place.isStale = false
            place.isLoading = false
            return
        }
        place.awaited = item.path
        Task {
            let renderer = renderer
            if let image = await thumbnails.image(of: item), let texture = await Task.detached(operation: { renderer.texture(of: image) }).value {
                place.item = item
                place.texture = texture
                place.shown = 0
            }
            place.awaited = nil
            place.isStale = false
            place.isLoading = false
        }
    }

    /// Between -π and π, with 0 straight ahead.
    private static func around(_ angle: Float) -> Float { remainder(angle, 2 * .pi) }

    private func panel(of place: Place) -> LanternRenderer.Panel? {
        guard let texture = place.texture else { return nil }
        let ratio = Float(texture.width) / Float(texture.height), width = min(place.height * ratio, 4.2)
        return .init(angle: Self.around(place.angle + scene.turn), y: place.y, width: width / LanternRenderer.radius, height: width / ratio, shown: place.shown, seed: place.seed)
    }

    // MARK: - Time

    private func move(by step: Float) {
        scene.time += step
        scene.turn += step * Self.turning
        scene.sway = [0.10 * sin(scene.time * 0.19), 0.07 * sin(scene.time * 0.14)]
        // Two slow waves and a quick one make a flame that never repeats.
        scene.flame = 1 + 0.05 * sin(scene.time * 2.3) + 0.04 * sin(scene.time * 3.7 + 1) + 0.025 * sin(scene.time * 11.3) * sin(scene.time * 1.3)

        let isStill = text.isHeld || near != nil
        for one in floating {
            one.change = min(1, one.change + step / Self.changeTime)
            if one.change >= 1 { one.former = [] }
            // Smaller ones float a little faster, as if they were lighter.
            if !isStill {
                let way = step * Self.drift * (1.4 - 0.6 * one.spot.size.y)
                one.spot.middle.x += way
                for index in one.former.indices { one.former[index].spot.middle.x += way }
            }
            let goal: Float = one === near ? 1 : 0
            one.near += (goal - one.near) * (1 - exp(-3.5 * step))
        }
        if !isStill {
            untilNext -= step
            if untilNext <= 0 || isImpatient && queue.isEmpty {
                if queue.isEmpty, let photos = nextDay { beginDay(photos) }
                if !queue.isEmpty {
                    bringNext()
                    // The first ones come quickly, as there is nothing else to see yet.
                    untilNext = queue.isEmpty ? Self.changeTime + Self.rest : days == 1 ? 0.7 : Self.pause
                    // Most of what is seen is of that day now.
                    if queue.count <= count / 2, near == nil {
                        write(today)
                        text.showsTime = true
                    }
                }
            }
        }

        let edge = atan(scene.slope.x) + 0.5
        for place in places {
            let isBehind = abs(Self.around(place.angle + scene.turn)) > edge
            if !isBehind {
                place.wasSeen = true
            } else if place.wasSeen {
                place.wasSeen = false
                place.isStale = true
            }
            if place.isStale, isBehind || place.texture == nil { hang(place) }
            if let rest = place.leavesIn {
                place.leavesIn = rest - step
                if rest <= 0 { place.shown *= exp(-1.8 * step) }
                if rest <= 0, place.shown < 0.03, !place.isLoading {
                    place.leavesIn = nil
                    place.item = nil
                    place.texture = nil
                    place.isStale = true
                }
            } else if place.texture != nil {
                place.shown += (1 - place.shown) * (1 - exp(-0.8 * step))
            }
        }

        if text.showsKeys, CACurrentMediaTime() > keysUntil {
            text.showsKeys = false
            if window.isKeyWindow { NSCursor.setHiddenUntilMouseMoves(true) }
        }
    }

    // MARK: - Drawing

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime(), passed = now - (last ?? now)
        last = now
        LanternRenderer.aim(&scene, width: Int(view.drawableSize.width), height: Int(view.drawableSize.height))
        // After the computer slept, or the window was covered, it goes on from where it was.
        move(by: Float(min(0.1, passed)))
        moments.append(now)
        if moments.count > 4000 { moments.removeFirst(2000) }
        guard let drawable = view.currentDrawable else { return }
        draw(into: drawable.texture) { buffer in
            buffer.present(drawable)
            buffer.addCompletedHandler { [weak self] done in
                let time = (done.gpuEndTime - done.gpuStartTime) * 1000
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.work.append(time)
                    if self.work.count > 4000 { self.work.removeFirst(2000) }
                }
            }
        }
    }

    private func print(_ spot: Spot, near: Float, light: Float, change: Float, comes: Float, seed: Float) -> LanternRenderer.Print {
        // Eased, and as large as the screen allows.
        let way = near * near * (3 - 2 * near), fitting = min(1.66 / spot.size.y, aspect * 1.8 / spot.size.x), depth = spot.depth + (4.2 - spot.depth) * way
        let unit = depth * scene.slope.y, middle = (spot.middle * (1 - way) + SIMD2(0, 0.08) * way) * unit, size = spot.size * (1 + (fitting - 1) * way) * unit
        return .init(place: [middle.x, middle.y, -depth, spot.lean * (1 - way)], size: size, change: change, comes: comes, light: light, seed: seed)
    }

    private func draw(into target: MTLTexture, finishing: (MTLCommandBuffer) -> Void) {
        let edge = atan(scene.slope.x) + 0.3, nearest = floating.map(\.near).max() ?? 0
        let panels = places.compactMap { place in panel(of: place).flatMap { panel in place.texture.map { (panel, $0) } } }.filter { abs($0.0.angle) < edge }
        // The one that is looked at lies over the others, which step back into the dark.
        let pairs = floating.sorted { $0.near < $1.near }.flatMap { one in
            let light = 1 - 0.72 * (nearest - one.near)
            let new = print(one.spot, near: one.near, light: light, change: one.change, comes: 1, seed: one.seed)
            if one.former.isEmpty { return [LanternRenderer.Pair(old: .init(place: new.place, size: new.size, change: one.change, comes: -1, light: light, seed: one.seed), new: new, before: nil, after: one.photo.texture)] }
            return one.former.map { .init(old: print($0.spot, near: 0, light: light, change: one.change, comes: 0, seed: $0.seed), new: new, before: $0.photo.texture, after: one.photo.texture) }
        }
        renderer.draw(scene, panels: panels, pairs: pairs, into: target, finishing: finishing)
    }

    /// The present frame as a file, for checks. The writing over it is not in it.
    func picture(at url: URL) {
        let size = view.drawableSize, width = Int(size.width), height = Int(size.height)
        let about = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: LanternRenderer.drawableFormat, width: width, height: height, mipmapped: false)
        about.usage = .renderTarget
        about.storageMode = .shared
        guard let target = renderer.device.makeTexture(descriptor: about) else { return }
        draw(into: target) { buffer in
            buffer.addCompletedHandler { _ in
                var bytes = [UInt8](repeating: 0, count: width * height * 4)
                target.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
                guard let data = CGDataProvider(data: Data(bytes) as CFData), let space = CGColorSpace(name: CGColorSpace.displayP3),
                      let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return }
                try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
            }
        }
    }
}

/// Without a frame a window gets no keys, unless it says that it wants them.
private final class LanternWindow: NSWindow {
    var press: (NSEvent) -> Bool = { _ in false }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, press(event) { return }
        super.sendEvent(event)
    }
}

private struct LanternOverlay: View {
    let text: LanternText
    let click: (CGPoint) -> Void
    let move: () -> Void
    let open: () -> Void

    var body: some View {
        ZStack {
            Color.clear.contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .local) { click($0) }
                .onContinuousHover { if case .active = $0 { move() } }
            VStack(spacing: 10) {
                Spacer()
                HStack(alignment: .firstTextBaseline, spacing: 22) {
                    Text(text.time).font(.custom("Hiragino Mincho ProN", size: 24)).tracking(4)
                    Text(text.folder).font(.custom("Hiragino Mincho ProN", size: 18)).tracking(2).lineLimit(1)
                }
                .foregroundStyle(Color(red: 1, green: 0.9, blue: 0.76).opacity(0.85))
                    .opacity(text.showsTime || text.isNear ? 1 : 0).animation(.easeInOut(duration: 1.2), value: text.showsTime)
                HStack(spacing: 16) {
                    if text.isNear {
                        Button("この写真を開く", action: open).buttonStyle(.glass)
                    } else {
                        Text("写真をクリックで大きく　スペースで止める　→ で次の日へ　Esc で終わる").allowsHitTesting(false)
                    }
                }
                .font(.callout).foregroundStyle(.white.opacity(0.6)).frame(height: 30)
                .opacity(text.isNear || text.showsKeys ? 1 : 0).animation(.easeInOut(duration: 0.5), value: text.showsKeys)
            }
            .shadow(color: .black.opacity(0.8), radius: 6)
            .padding(.bottom, 28)
        }
        .environment(\.colorScheme, .dark)
    }
}
