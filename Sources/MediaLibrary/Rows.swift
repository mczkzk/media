import Foundation

/// Photos side by side in their own shape, each row as wide as the window.
public struct Row: Equatable, Sendable {
    public let items: Range<Int>
    public let y, height: CGFloat
    /// Where each photo begins, and after the last one where it ends.
    public let edges: [CGFloat]
    private let gap: CGFloat

    public func frame(of item: Int) -> CGRect {
        let place = item - items.lowerBound, isLast = item == items.upperBound - 1
        return CGRect(x: edges[place], y: y, width: edges[place + 1] - edges[place] - (isLast ? 0 : gap), height: height)
    }

    /// The same row further on in the list and further down.
    public func moved(items distance: Int, y down: CGFloat) -> Row {
        Row(items: (items.lowerBound + distance)..<(items.upperBound + distance), y: y + down, height: height, edges: edges, gap: gap)
    }

    /// The narrowest and widest shape shown whole. Beyond that the ends are cut, or a panorama would flatten its row.
    public static let shapes = 0.5...3.0

    /// Rows come out a little higher or lower than `height`, whichever is nearer, so that they fill the width exactly.
    /// The last one is not stretched, as a single photo would become huge. All sizes are whole points, or edges would blur.
    public static func fill(_ ratios: [Double], width: CGFloat, height: CGFloat, gap: CGFloat) -> [Row] {
        var rows: [Row] = [], first = 0, y: CGFloat = 0
        let ratios = ratios.map { min(max($0, shapes.lowerBound), shapes.upperBound) }
        /// How high a row is when this much fills the width.
        func high(_ sum: Double, _ count: Int) -> CGFloat { (width - gap * CGFloat(count - 1)) / sum }
        func add(_ items: Range<Int>, _ sum: Double, isFull: Bool) {
            let count = items.count, height = max(1, (isFull ? high(sum, count) : min(height, high(sum, count))).rounded())
            let room = isFull ? width - gap * CGFloat(count - 1) : height * sum
            var edges: [CGFloat] = [0], done = 0.0
            for (place, item) in items.enumerated() {
                done += ratios[item]
                edges.append((room * done / sum).rounded() + gap * CGFloat(min(place + 1, count - 1)))
            }
            rows.append(Row(items: items, y: y, height: height, edges: edges, gap: gap))
            y += height + gap
        }
        var sum = 0.0
        for item in ratios.indices {
            let with = high(sum + ratios[item], item - first + 1)
            if with <= height {
                if item > first, high(sum, item - first) - height < height - with {
                    add(first..<item, sum, isFull: true)
                    (first, sum) = (item, 0)
                    // Alone it may already be wider than the window.
                    if high(ratios[item], 1) <= height {
                        add(item..<(item + 1), ratios[item], isFull: true)
                        first = item + 1
                        continue
                    }
                } else {
                    add(first..<(item + 1), sum + ratios[item], isFull: true)
                    (first, sum) = (item + 1, 0)
                    continue
                }
            }
            sum += ratios[item]
        }
        if first < ratios.count { add(first..<ratios.count, sum, isFull: false) }
        return rows
    }
}
