import CoreGraphics

/// How far a photo is magnified, and how far it is moved from the middle of the view.
public struct Zoom: Equatable, Sendable {
    public private(set) var scale: CGFloat = 1
    public private(set) var offset: CGPoint = .zero

    public init() {}

    /// Magnifies while the point of the photo under `point` stays where it is. `point` is measured from the middle of the view.
    public mutating func magnify(to wanted: CGFloat, around point: CGPoint, photo: CGSize, view: CGSize) {
        let new = min(8, max(1, wanted))
        offset.x = point.x - (point.x - offset.x) * new / scale
        offset.y = point.y - (point.y - offset.y) * new / scale
        scale = new
        keepInside(photo: photo, view: view)
    }

    public mutating func move(by distance: CGPoint, photo: CGSize, view: CGSize) {
        offset.x += distance.x
        offset.y += distance.y
        keepInside(photo: photo, view: view)
    }

    /// The edge of the photo may not be drawn past the edge of the view.
    public mutating func keepInside(photo: CGSize, view: CGSize) {
        let x = max(0, (photo.width * scale - view.width) / 2), y = max(0, (photo.height * scale - view.height) / 2)
        offset.x = min(x, max(-x, offset.x))
        offset.y = min(y, max(-y, offset.y))
    }
}
