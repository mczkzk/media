import Foundation

/// The years and months along the right edge, each at the place where its photos begin in the list.
public struct Timeline: Sendable {
    public struct Stop: Sendable {
        /// From 0 at the top of the list to 1 at its end.
        public let at: Double
        public let year: String
        /// Such as 2015年7月. Nil when the date cannot be trusted, and for folders.
        public let month: String?

        public init(at: Double, year: String, month: String? = nil) {
            self.at = min(1, max(0, at))
            self.year = year
            self.month = month
        }
    }

    /// Room a name needs from top to bottom.
    public static let nameHeight: Double = 20
    public let stops: [Stop]
    private let years: [Stop]

    /// The stops in the order of the list.
    public init(stops: [Stop]) {
        self.stops = stops
        years = stops.indices.filter { $0 == 0 || stops[$0].year != stops[$0 - 1].year }.map { stops[$0] }
    }

    private func stop(at place: Double) -> Stop? { stops.last { $0.at <= place + 1e-9 } ?? stops.first }

    /// What is at a place, such as 2015年7月.
    public func label(at place: Double) -> String {
        guard let stop = stop(at: place) else { return "" }
        return stop.month ?? stop.year + "年"
    }

    /// The years that have room for their name. Short years stand too close together, and are found by pointing there.
    public func names(height: Double) -> [Stop] {
        var found: [Stop] = []
        for year in years where found.last.map({ (year.at - $0.at) * height >= Self.nameHeight }) ?? true { found.append(year) }
        return found
    }

    /// Everything else, as far as it can be told apart.
    public func dots(height: Double) -> [Double] {
        let names = names(height: height).map(\.at)
        var found: [Double] = []
        for stop in stops where (found.last.map { (stop.at - $0) * height >= 5 } ?? true) && !names.contains(where: { abs($0 - stop.at) * height < Self.nameHeight / 2 + 2 }) { found.append(stop.at) }
        return found
    }

    /// Where a click leads: on a name to the start of that year, and otherwise to the start of the month that is there.
    public func target(at place: Double, height: Double) -> Double {
        names(height: height).first { abs($0.at - place) * height <= Self.nameHeight / 2 }?.at ?? stop(at: place)?.at ?? 0
    }

    /// The photos of one year by month. In the order of time, those without a month all stand before or after the others.
    public static func months(of items: [MediaItem]) -> [(items: Range<Int>, month: String?)] {
        var found: [(items: Range<Int>, month: String?)] = []
        for (index, item) in items.enumerated() {
            let month = month(of: item)
            if let last = found.last, last.month == month { found[found.count - 1].items = last.items.lowerBound..<(index + 1) } else { found.append((index..<(index + 1), month)) }
        }
        return found
    }

    private static let calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    /// A scanned or copied photo only knows when its file was made, years later, so it has no month.
    /// A journey over New Year is kept in one of its two years, so the month next to the year is right as well.
    public static func date(of item: MediaItem) -> (year: Int, month: Int)? {
        let parts = calendar.dateComponents([.year, .month], from: Date(timeIntervalSince1970: item.mtime / 1000))
        guard let year = parts.year, let month = parts.month, let folder = Int(item.year) else { return nil }
        let distance = (year - folder) * 12 + month
        return (0...13).contains(distance) ? (year, month) : nil
    }

    public static func month(of item: MediaItem) -> String? { date(of: item).map { "\($0.year)年\($0.month)月" } }
}
