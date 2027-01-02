import AppKit
import MediaLibrary
import SwiftUI

/// Connects the years at the right edge with the list below them, which is the grid or the folder cards.
@MainActor
final class Scrub {
    /// Nil when there is nothing to move through.
    var timeline: () -> Timeline? = { nil }
    /// Where the list is, from 0 to 1.
    var place: () -> Double = { 0 }
    var move: (Double) -> Void = { _ in }
    fileprivate(set) weak var view: ScrubberView?

    /// To be called when the list has moved.
    func moved() { view?.redraw() }
}

/// The years over the right edge of the list, as in Google Photos. Only there while the pointer is.
struct Scrubber: NSViewRepresentable {
    let scrub: Scrub

    func makeNSView(context: Context) -> ScrubberView { ScrubberView(scrub: scrub) }
    func updateNSView(_ view: ScrubberView, context: Context) {}
}

/// AppKit, because the wheel has to reach the list below, and only a part of the view may take clicks.
final class ScrubberView: NSView {
    static let width: CGFloat = 130
    /// What reacts to the pointer. The room at the very edge is left to the scroll bar.
    private static let zone: CGFloat = 50, scrollBar: CGFloat = 16, margin: CGFloat = 14
    let scrub: Scrub
    var hasYears: Bool { scrub.timeline() != nil }
    /// Height of the pointer from the top, while it is there.
    private var pointer: CGFloat?
    private var start: CGFloat?
    private var isDragging = false
    private var letsThrough = false

    init(scrub: Scrub) {
        self.scrub = scrub
        super.init(frame: .zero)
        wantsLayer = true
        alphaValue = 0
        scrub.view = self
    }

    required init?(coder: NSCoder) { fatalError("not made from a file") }

    override var isFlipped: Bool { true }
    private var length: CGFloat { max(1, bounds.height - 2 * Self.margin) }
    private var active: NSRect { NSRect(x: bounds.width - Self.scrollBar - Self.zone, y: 0, width: Self.zone, height: bounds.height) }

    override func hitTest(_ point: NSPoint) -> NSView? {
        !letsThrough && active.contains(convert(point, from: superview)) && scrub.timeline() != nil ? self : nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: active, options: [.mouseEnteredAndExited, .mouseMoved, .activeInActiveApp], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseMoved(with event: NSEvent) { point(at: convert(event.locationInWindow, from: nil).y) }
    override func mouseExited(with event: NSEvent) { if start == nil { point(at: nil) } }

    /// Shows the years with the pointer at this height, or hides them.
    func point(at y: CGFloat?) {
        let y = scrub.timeline() == nil ? nil : y
        if (y == nil) != (pointer == nil) {
            NSAnimationContext.runAnimationGroup { $0.duration = 0.15; animator().alphaValue = y == nil ? 0 : 1 }
        }
        // Stays as it was while fading away.
        pointer = y
        if y != nil { needsDisplay = true }
    }

    /// Nothing to do while hidden, as this comes at every step of scrolling.
    func redraw() { if pointer != nil { needsDisplay = true } }

    override func mouseDown(with event: NSEvent) {
        let y = convert(event.locationInWindow, from: nil).y
        start = y
        isDragging = false
        point(at: y)
        go(to: y)
    }

    override func mouseDragged(with event: NSEvent) {
        let y = convert(event.locationInWindow, from: nil).y
        // A hand that shakes a little while clicking still means the start of the year.
        if let start, abs(y - start) > 3 { isDragging = true }
        point(at: y)
        go(to: y)
    }

    override func mouseUp(with event: NSEvent) {
        start = nil
        isDragging = false
        if !active.contains(convert(event.locationInWindow, from: nil)) { point(at: nil) }
    }

    override func scrollWheel(with event: NSEvent) {
        letsThrough = true
        defer { letsThrough = false }
        guard let frame = window?.contentView?.superview else { return }
        frame.hitTest(event.locationInWindow)?.scrollWheel(with: event)
    }

    private func target(at y: CGFloat, in timeline: Timeline) -> Double {
        let place = min(1, max(0, (y - Self.margin) / length))
        return isDragging ? place : timeline.target(at: place, height: length)
    }

    private func go(to y: CGFloat) {
        guard let timeline = scrub.timeline() else { return }
        scrub.move(target(at: y, in: timeline))
    }

    override func draw(_ dirty: NSRect) {
        guard let timeline = scrub.timeline(), let pointer else { return }
        let right = bounds.width - Self.scrollBar
        func y(_ place: Double) -> CGFloat { Self.margin + place * length }

        // Each has a light edge, to be seen on dark and light photos.
        for dot in timeline.dots(height: length) {
            let circle = NSBezierPath(ovalIn: NSRect(x: right - 14, y: y(dot) - 2, width: 4, height: 4))
            NSColor.windowBackgroundColor.withAlphaComponent(0.7).setStroke()
            circle.lineWidth = 2
            circle.stroke()
            NSColor.secondaryLabelColor.setFill()
            circle.fill()
        }
        for year in timeline.names(height: length) {
            let text = NSAttributedString(string: year.year, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.labelColor])
            let size = text.size(), area = NSRect(x: right - size.width - 14, y: y(year.at) - 9, width: size.width + 14, height: 18)
            NSColor.windowBackgroundColor.withAlphaComponent(0.8).setFill()
            NSBezierPath(roundedRect: area, xRadius: 9, yRadius: 9).fill()
            text.draw(at: NSPoint(x: area.minX + 7, y: area.midY - size.height / 2))
        }

        NSColor.controlAccentColor.setFill()
        NSRect(x: right - 40, y: y(min(1, max(0, scrub.place()))) - 1, width: 40, height: 2).fill()

        let text = NSAttributedString(string: timeline.label(at: target(at: pointer, in: timeline)),
                                      attributes: [.font: NSFont.systemFont(ofSize: 14, weight: .semibold), .foregroundColor: NSColor.labelColor])
        let size = text.size(), middle = min(bounds.height - 15, max(15, min(y(1), max(y(0), pointer))))
        let area = NSRect(x: right - size.width - 20, y: middle - 14, width: size.width + 20, height: 28), box = NSBezierPath(roundedRect: area, xRadius: 5, yRadius: 5)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = .black.withAlphaComponent(0.3)
        shadow.shadowBlurRadius = 5
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        shadow.set()
        NSColor.windowBackgroundColor.setFill()
        box.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGraphicsContext.saveGraphicsState()
        box.addClip()
        NSColor.controlAccentColor.setFill()
        NSRect(x: area.minX, y: area.maxY - 2, width: area.width, height: 2).fill()
        NSGraphicsContext.restoreGraphicsState()
        text.draw(at: NSPoint(x: area.minX + 10, y: area.midY - size.height / 2 - 1))
    }
}
