import AppKit
import MediaLibrary

final class ThumbnailCell: NSCollectionViewItem {
    static let id = NSUserInterfaceItemIdentifier("thumbnail")
    var open: () -> Void = {}
    var choices: () -> NSMenu? = { nil }
    private(set) var shown: MediaItem?
    private weak var thumbnails: Thumbnails?
    private var refining: Task<Void, Never>?
    private var isFine = false
    private var picture: ThumbnailView { view as! ThumbnailView }

    /// For measuring: whether the photo itself is there, and not only its gray place.
    var hasPicture: Bool { picture.layer?.contents != nil }

    override func loadView() {
        let view = ThumbnailView()
        view.open = { [weak self] in self?.open() }
        view.choices = { [weak self] in self?.choices() }
        view.resized = { [weak self] in self?.refine() }
        self.view = view
    }

    func show(_ item: MediaItem, from thumbnails: Thumbnails) {
        stopReading()
        shown = item
        self.thumbnails = thumbnails
        let ready = thumbnails.ready(item)
        picture.show(item, image: ready)
        refine()
        guard ready == nil else { return }
        thumbnails.read(item, for: self) { [weak self] image in
            guard let self, shown?.path == item.path else { return }
            if !isFine { picture.put(image) }
        }
    }

    /// Puts a finer picture in place of the thumbnail where that would look blurred.
    private func refine() {
        refining?.cancel()
        refining = nil
        guard let item = shown, let thumbnails else { return }
        let shorter = min(picture.bounds.width, picture.bounds.height) * (picture.window?.backingScaleFactor ?? 2)
        if let image = thumbnails.readyFine(item, shorter: shorter) { return put(fine: image) }
        refining = Task { [weak self] in
            guard let image = await thumbnails.fine(item, shorter: shorter), let self, shown == item, !Task.isCancelled else { return }
            put(fine: image)
        }
    }

    private func put(fine image: CGImage) {
        isFine = true
        picture.put(image)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        stopReading()
        picture.put(nil)
    }

    private func stopReading() {
        if let shown { thumbnails?.stop(shown, for: self) }
        refining?.cancel()
        refining = nil
        isFine = false
        shown = nil
    }
}

/// Drawn with plain layers: text fields and image views for each photo are too slow while scrolling.
final class ThumbnailView: NSView {
    var open: () -> Void = {}
    var choices: () -> NSMenu? = { nil }
    var resized: () -> Void = {}
    private var size = CGSize.zero
    private let videoMark = CALayer()
    private static let play = NSImage(systemSymbolName: "video.fill", accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: 13, weight: .regular).applying(.init(paletteColors: [.white])))

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.contentsGravity = .resizeAspectFill
        layer?.masksToBounds = true
        // Without this every change would fade in by itself.
        let still: [String: CAAction] = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "hidden": NSNull()]
        videoMark.actions = still
        layer?.addSublayer(videoMark)
        videoMark.contentsGravity = .center
        videoMark.shadowOpacity = 0.5
        videoMark.shadowRadius = 3
        videoMark.shadowOffset = .zero
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) { fatalError("not made from a file") }

    func show(_ item: MediaItem, image: CGImage?) {
        put(image)
        toolTip = item.filename
        videoMark.isHidden = item.type != .video
        setAccessibilityLabel(item.filename)
    }

    func put(_ image: CGImage?) { layer?.contents = image }

    override func layout() {
        super.layout()
        if bounds.size != size {
            size = bounds.size
            resized()
        }
        let scale = window?.backingScaleFactor ?? 2
        videoMark.frame = CGRect(x: 6, y: 6, width: 20, height: 14)
        videoMark.contentsScale = scale
        videoMark.contents = Self.play?.layerContents(forContentsScale: scale)
        effectiveAppearance.performAsCurrentDrawingAppearance { layer?.backgroundColor = NSColor.quaternarySystemFill.cgColor }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsLayout = true
    }

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { open() }
    }

    override func mouseDown(with event: NSEvent) {}

    override func menu(for event: NSEvent) -> NSMenu? { choices() }

    override func accessibilityPerformPress() -> Bool {
        open()
        return true
    }
}
