import AVKit
import MediaLibrary
import SwiftUI

/// One photo or video in place of the grid. Its name and date are in the title bar.
struct ViewerView: View {
    let library: Library
    let media: URL
    let index: Int
    @State private var isPointedAt = false

    var body: some View {
        HStack(spacing: 0) {
            photo
            if library.showsInfo {
                Divider()
                InfoBeside(library: library, media: media, item: library.items[index]).frame(width: 280)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var photo: some View {
        ViewerContent(library: library, media: media, index: index)
            .overlay(alignment: .leading) {
                if isPointedAt, index > 0 { arrow("前へ", "chevron.left") { library.step(by: -1) } }
            }
            .overlay(alignment: .trailing) {
                if isPointedAt, index < library.items.count - 1 { arrow("次へ", "chevron.right") { library.step(by: 1) } }
            }
            .onHover { isPointedAt = $0 }
    }

    private func arrow(_ name: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(name, systemImage: symbol, action: action)
            .labelStyle(.iconOnly).font(.title2)
            .buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.large)
            .help(name).padding(12)
    }
}

/// Follows a moment later, as making the map would hold up the photo when turning quickly.
private struct InfoBeside: View {
    let library: Library
    let media: URL
    let item: MediaItem
    @State private var settled: MediaItem?

    var body: some View {
        InfoPanel(library: library, media: media, item: settled ?? item)
            .task(id: item) {
                if settled != nil { try? await Task.sleep(for: .milliseconds(150)) }
                if !Task.isCancelled { settled = item }
            }
    }
}

private struct ViewerContent: NSViewRepresentable {
    let library: Library
    let media: URL
    let index: Int

    func makeNSView(context: Context) -> ViewerBox { ViewerBox(library: library, media: media) }

    func updateNSView(_ view: ViewerBox, context: Context) { view.show(index) }

    static func dismantleNSView(_ view: ViewerBox, coordinator: ()) { view.close() }
}

final class ViewerBox: NSView {
    private let library: Library
    private let media: URL
    private let photos = Photos()
    private let photoView = PhotoView()
    private let unreadable = NSTextField(labelWithString: "このファイルを読み込めません")
    private var player: AVPlayerView?
    private var index: Int?
    private var path: String?
    private var keys: Any?
    private var reading: Task<Void, Never>?

    /// For measuring: which photo is really on the screen.
    private(set) var shownIndex: Int?

    init(library: Library, media: URL) {
        self.library = library
        self.media = media
        super.init(frame: .zero)
        fill(with: photoView)
        unreadable.textColor = .secondaryLabelColor
        unreadable.isHidden = true
        unreadable.translatesAutoresizingMaskIntoConstraints = false
        addSubview(unreadable)
        NSLayoutConstraint.activate([
            unreadable.centerXAnchor.constraint(equalTo: centerXAnchor),
            unreadable.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        photoView.needsFullSize = { [weak self] in self?.readFullSize() }
        // Seen before any view gets them, because the player would use the arrows to move within the video.
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === window, event.modifierFlags.isDisjoint(with: [.command, .option, .control]) else { return event }
            switch event.specialKey {
            case .leftArrow: library.step(by: -1)
            case .rightArrow: library.step(by: 1)
            default:
                guard event.charactersIgnoringModifiers == "\u{1b}" else { return event }
                library.opened = nil
            }
            return nil
        }
    }

    required init?(coder: NSCoder) { fatalError("not made from a file") }

    func close() {
        reading?.cancel()
        player?.player?.pause()
        if let keys { NSEvent.removeMonitor(keys) }
        keys = nil
    }

    private var longestSide: Int {
        // Before it is in the window it has no size yet; then the screen's is the safe choice.
        let size = bounds.isEmpty ? (NSScreen.main?.frame.size ?? CGSize(width: 2000, height: 2000)) : bounds.size
        return Int(max(size.width, size.height) * (window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2))
    }

    func show(_ new: Int) {
        let item = library.items[new]
        guard item.path != path else {
            // The same photo at another number, because files have come or gone before it.
            if shownIndex != nil { shownIndex = new }
            index = new
            return
        }
        let goesBack = new < (index ?? 0)
        index = new
        path = item.path
        shownIndex = nil
        reading?.cancel()
        player?.player?.pause()
        player?.removeFromSuperview()
        player = nil

        let order = goesBack ? [-1, -2, 1] : [1, 2, -1]
        let beside = order.map { new + $0 }.filter(library.items.indices.contains).map { library.items[$0] }
        if item.type == .video {
            photoView.show(nil)
            unreadable.isHidden = true
            play(media.appending(path: item.path))
            shownIndex = new
            photos.prepare(beside, beside: item, in: media)
            return
        }
        // The photo before stays until this one is ready, instead of a black flash.
        reading = Task {
            let photo = await photos.photo(item, in: media, longestSide: longestSide)
            guard !Task.isCancelled else { return }
            photoView.show(photo)
            shownIndex = photo == nil ? nil : index
            unreadable.isHidden = photo != nil
            photos.prepare(beside, beside: item, in: media)
        }
    }

    private func play(_ url: URL) {
        let view = AVPlayerView()
        view.player = AVPlayer(url: url)
        view.player?.volume = 0.3
        fill(with: view)
        player = view
        view.player?.play()
    }

    private func readFullSize() {
        guard let path else { return }
        let url = media.appending(path: path)
        Task {
            let photo = await Task.detached(priority: .userInitiated) { Decoding.photo(at: url) }.value
            if path == self.path, let photo { photoView.sharpen(photo) }
        }
    }

    private func fill(with view: NSView) {
        view.frame = bounds
        view.autoresizingMask = [.width, .height]
        addSubview(view)
    }
}

/// A photo that can be magnified with the wheel, a pinch or a double click, and dragged.
final class PhotoView: NSView {
    var needsFullSize: () -> Void = {}
    private let picture = CALayer()
    private var photo: Photo?
    private var zoom = Zoom()
    private var hasAskedForFullSize = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.addSublayer(picture)
        picture.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        picture.minificationFilter = .trilinear
    }

    required init?(coder: NSCoder) { fatalError("not made from a file") }

    func show(_ new: Photo?) {
        photo = new
        zoom = Zoom()
        hasAskedForFullSize = false
        picture.contents = new?.image
        place()
    }

    /// The same photo with more pixels, without moving it.
    func sharpen(_ new: Photo) {
        photo = new
        picture.contents = new.image
    }

    private var fitted: CGSize {
        guard let size = photo?.fullSize, size.width > 0, size.height > 0 else { return .zero }
        // A small photo is not blown up.
        let scale = min(1, bounds.width / size.width, bounds.height / size.height)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    private func place() {
        zoom.keepInside(photo: fitted, view: bounds.size)
        picture.bounds.size = CGSize(width: fitted.width * zoom.scale, height: fitted.height * zoom.scale)
        picture.position = CGPoint(x: bounds.midX + zoom.offset.x, y: bounds.midY + zoom.offset.y)
        if zoom.scale > 1, !hasAskedForFullSize {
            hasAskedForFullSize = true
            needsFullSize()
        }
    }

    override func layout() {
        super.layout()
        place()
    }

    private func magnify(to scale: CGFloat, at event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        zoom.magnify(to: scale, around: CGPoint(x: point.x - bounds.midX, y: point.y - bounds.midY), photo: fitted, view: bounds.size)
        place()
    }

    override func scrollWheel(with event: NSEvent) {
        // A mouse wheel counts in lines, a trackpad in points.
        let distance = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 16)
        magnify(to: zoom.scale * exp(distance * 0.002), at: event)
    }

    override func magnify(with event: NSEvent) { magnify(to: zoom.scale * (1 + event.magnification), at: event) }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { magnify(to: zoom.scale > 1 ? 1 : 2.5, at: event) }
    }

    override func mouseDragged(with event: NSEvent) {
        zoom.move(by: CGPoint(x: event.deltaX, y: -event.deltaY), photo: fitted, view: bounds.size)
        place()
    }
}
