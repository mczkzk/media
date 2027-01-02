import Foundation

/// What a photo can be linked by, besides its date.
public struct Clues: Sendable {
    /// Vision's names of what is in it.
    public let things: [String]
    public let places: [String]
    /// How large the faces are, or nil when nobody has looked yet.
    public let faces: [Double]?

    public init(things: [String] = [], places: [String] = [], faces: [Double]? = nil) {
        self.faces = faces
        self.things = things
        self.places = places
    }
}

/// Goes from day to day as memories do: from one sea to the sea of another year, and now and then somewhere else altogether.
/// Several photos of a day come together, as a single one often leaves one wondering what it was.
public struct Walk: Sendable {
    public enum Link: Equatable, Sendable {
        case thing(String), place(String), season(Int)
        /// Nothing in common with the one before.
        case leap
        /// Chosen by hand as the cover of a folder.
        case best
    }

    /// Papers bring back little, unless someone is in the picture too.
    private static let dull: Set<String> = ["document", "screenshot", "receipt", "printed_page", "chart", "diagram"]

    private static let open: Set<String> = ["outdoor", "sky", "land", "water_body", "cityscape", "night_sky"]
    private static let meals: Set<String> = ["food", "tableware", "drink"]

    public let items: [MediaItem]
    private let clues: [Clues]
    private let seasons: [Int?]
    private let years: [Int]
    private let folders: [String: [Int]]
    /// How likely a photo is to move someone.
    private let hearts: [Double]
    /// Those that a day may be chosen by.
    private let fronts: Set<Int>
    private let things, places: [String: [Int]]
    private let bySeason: [Int: [Int]]
    private let best: [Int]
    private let seenBefore: Set<String>
    /// How much things, places and seasons count, different each time so that no two walks feel alike.
    private let mood: [Double]
    private var used: Set<Int> = []
    private var last: [Int] = []

    /// `seenBefore` are photos of the walks before this one, which seldom come again.
    public init(items all: [MediaItem], clues known: [String: Clues], covers: Set<String> = [], seenBefore: Set<String> = [], using random: inout some RandomNumberGenerator) {
        func isDull(_ item: MediaItem) -> Bool {
            guard let things = known[item.path]?.things, !covers.contains(item.path) else { return false }
            return !things.contains("people") && things.contains(where: Self.dull.contains)
        }
        let bright = all.filter { !isDull($0) }
        items = bright.isEmpty ? all : bright
        let clues = items.map { known[$0.path] ?? Clues() }
        self.clues = clues
        let dates = items.map(Timeline.date), seasons = dates.map { $0.map { Self.season(ofMonth: $0.month) } }
        self.seasons = seasons
        years = zip(items, dates).map { item, date in date?.year ?? Int(item.year) ?? 0 }
        folders = Dictionary(grouping: items.indices) { [items] in Self.folder(items[$0]) }
        let newest = years.max() ?? 0
        hearts = zip(clues, years).map { clue, year in Self.heart(clue) * min(2, 1 + Double(newest - year) / 20) }
        let people = Set(items.indices.filter { Self.showsSomeone(clues[$0]) })
        // In a folder of nothing but views, a view is what there is.
        let fronts = people.isEmpty ? Set(items.indices) : people
        self.fronts = fronts
        best = fronts.sorted().filter { [items] in covers.contains(items[$0].path) }
        self.seenBefore = seenBefore
        mood = [3, 2, 1].map { $0 * Double.random(in: 0.3...1.7, using: &random) }

        // What is in most of the photos links nothing, and what is in only one leads nowhere.
        let most = max(2, items.count / 8)
        func photos(with words: KeyPath<Clues, [String]>) -> [String: [Int]] {
            var found: [String: [Int]] = [:]
            for (index, clue) in clues.enumerated() { for word in Set(clue[keyPath: words]) { found[word, default: []].append(index) } }
            return found.filter { (2...most).contains($0.value.count) }
        }
        things = photos(with: \.things)
        places = photos(with: \.places)
        bySeason = Dictionary(grouping: items.indices.filter { seasons[$0] != nil }) { seasons[$0]! }
    }

    private static func showsSomeone(_ clue: Clues) -> Bool {
        let hasPeople = clue.things.contains("people")
        guard let faces = clue.faces else { return hasPeople || clue.things.isEmpty }
        // Children at play often have their backs turned.
        return faces.first ?? 0 >= 0.03 || hasPeople && (clue.things.contains("baby") || clue.things.contains("child"))
    }

    /// People are what memories are about. A view may bring a day back, but a plate alone hardly does.
    /// The faces tell friends from passers-by. Beyond that larger is not better, or the winners would be selfies:
    /// what counts is being together.
    private static func heart(_ clue: Clues) -> Double {
        let things = Set(clue.things), isChild = things.contains("baby") || things.contains("child")
        if let faces = clue.faces {
            if let largest = faces.first, largest >= 0.03 {
                // Far smaller ones are people in the background.
                let together = faces.filter { $0 >= max(0.03, largest * 0.4) }.count
                let worth = together > 2 ? 2 : together == 2 ? 1.6 : isChild ? 1.2 : largest > 0.18 ? 0.1 : 0.3
                return 0.1 + worth * min(1, largest / 0.07)
            }
            // A face turned away or asleep is not found.
            if things.contains("people") { return isChild ? 0.3 : 0.1 }
        }
        if things.isEmpty { return 0.5 }
        if things.contains("people") { return isChild ? 1.5 : 1 }
        if !things.isDisjoint(with: meals) { return 0.01 }
        return things.isDisjoint(with: open) ? 0.04 : 0.12
    }

    /// What an occasion is called, without the date in front: "20240220_Kyoto_Nara" is Kyoto Nara. Empty for photos without a folder.
    public static func name(of item: MediaItem) -> String {
        guard item.event != item.year else { return "" }
        return item.event.replacing(#/^[\d\s_.-]+/#, with: "").replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
    }

    private static func folder(_ item: MediaItem) -> String { item.year + "/" + item.event }

    /// 0 for spring to 3 for winter.
    public static func season(ofMonth month: Int) -> Int { (month + 9) % 12 / 3 }

    /// Such as 2010年 夏, or only the year when the date cannot be trusted.
    public static func time(of item: MediaItem) -> String {
        guard let date = Timeline.date(of: item) else { return item.year + "年" }
        return "\(date.year)年 \(["春", "夏", "秋", "冬"][season(ofMonth: date.month)])"
    }

    /// From 0 for a view taken for the record to 1 for friends together.
    public func pull(of item: MediaItem) -> Double { items.firstIndex { $0.path == item.path }.map { min(1, hearts[$0] / 1.5) } ?? 0 }

    /// Photos of the next day or journey, the one it was chosen by first, and what that has in common with the one before.
    public mutating func nextDay(count: Int, using random: inout some RandomNumberGenerator) -> (items: [MediaItem], link: Link)? {
        if used.isSuperset(of: fronts) { used = Set(last) }
        if used.isSuperset(of: fronts) { used = [] }
        var found: (photos: [Int], link: Link)?, most = 0
        // A day is worth seeing by how many of its photos show someone. One person among seven views of a hotel room is a record and not a memory.
        for _ in 0..<12 where most < min(4, count) {
            guard let (index, link) = choose(without: used, using: &random) else { break }
            let photos = [index] + others(withThe: index, count: count - 1, using: &random), people = photos.count(where: fronts.contains)
            if people > most { (found, most) = ((photos, link), people) }
        }
        guard let (photos, link) = found else { return nil }
        used.formUnion(photos)
        last = last.suffix(7) + [photos[0]]
        return (photos.map { items[$0] }, link)
    }

    private func others(withThe first: Int, count: Int, using random: inout some RandomNumberGenerator) -> [Int] {
        // A journey of several days is one memory, but a folder that gathers months is not.
        let occasion = (folders[Self.folder(items[first])] ?? []).filter { $0 != first && abs(items[$0].mtime - items[first].mtime) < 14 * 86_400_000 }
        func date(_ index: Int) -> Int { Int((items[index].mtime / 86_400_000).rounded(.down)) }
        var chosen = [first]
        for _ in 0..<count {
            let weights = occasion.map { index -> Double in
                if chosen.contains(index) || used.contains(index) { return 0 }
                // No more views than people.
                if !fronts.contains(index), chosen.count(where: { !fronts.contains($0) }) >= chosen.count(where: fronts.contains) { return 0 }
                // Two shots of the same moment tell no more than one.
                let isAgain = chosen.contains { abs(items[$0].mtime - items[index].mtime) < 60_000 }
                return max(0.15, hearts[index]) * (isAgain ? 0.05 : 1)
                    // From each of its days, and not all from the one with the best photos.
                    * pow(0.25, Double(chosen.count { date($0) == date(index) }))
            }
            guard let next = Self.draw(weights, using: &random) else { break }
            chosen.append(occasion[next])
        }
        return Array(chosen.dropFirst())
    }

    /// A photo for the wall behind a day: of the same occasion, and from elsewhere when there are no more.
    public func around(_ item: MediaItem, without others: Set<String>, using random: inout some RandomNumberGenerator) -> MediaItem? {
        func draw(_ photos: [Int]) -> Int? {
            Self.draw(photos.map { others.contains(items[$0].path) || items[$0].path == item.path ? 0 : max(0.3, hearts[$0]) }, using: &random).map { photos[$0] }
        }
        return (draw(folders[Self.folder(item)] ?? []) ?? self.draw(from: fronts.sorted(), without: Set(items.indices.filter { others.contains(items[$0].path) || items[$0].path == item.path }), using: &random)).map { items[$0] }
    }

    private func choose(without taken: Set<Int>, using random: inout some RandomNumberGenerator) -> (index: Int, link: Link)? {
        let chance = Double.random(in: 0..<1, using: &random)
        // Few of them, as a show of nothing but highlights holds no surprise.
        if last.isEmpty == false, chance < 0.1, let index = draw(from: best, without: taken, using: &random) { return (index, .best) }
        if chance >= 0.22, let now = last.last {
            // First what links them and then the photo. Were all photos drawn at once, the thousands with little in common would win.
            for _ in 0..<4 {
                guard let (link, photos) = link(from: now, using: &random) else { break }
                if let index = draw(from: photos, without: taken, using: &random) { return (index, link) }
            }
        }
        return draw(from: Array(items.indices), without: taken, using: &random).map { ($0, .leap) }
    }

    private func link(from now: Int, using random: inout some RandomNumberGenerator) -> (Link, [Int])? {
        func rarity(_ photos: [Int]) -> Double { log(Double(items.count) / Double(photos.count)) + 0.1 }
        // In a fixed order, as sets have another one at every start and a test must be able to repeat a walk.
        func known(_ words: [String], in photos: [String: [Int]], _ name: (String) -> Link) -> [(link: Link, photos: [Int], weight: Double)] {
            Set(words).sorted().compactMap { word in photos[word].map { (name(word), $0, rarity($0)) } }
        }
        let season = seasons[now].flatMap { season in bySeason[season].map { [(link: Link.season(season), photos: $0, weight: 1.0)] } } ?? []
        let kinds = [known(clues[now].things, in: things, Link.thing), known(clues[now].places, in: places, Link.place), season]
        guard let kind = Self.draw(zip(kinds, mood).map { $0.isEmpty ? 0 : $1 }, using: &random),
              let chosen = Self.draw(kinds[kind].map(\.weight), using: &random) else { return nil }
        return (kinds[kind][chosen].link, kinds[kind][chosen].photos)
    }

    private func draw(from photos: [Int], without taken: Set<Int>, using random: inout some RandomNumberGenerator) -> Int? {
        let recent = Set(last.map { Self.folder(items[$0]) })
        let weights = photos.map { index -> Double in
            guard !taken.contains(index), fronts.contains(index) else { return 0 }
            let item = items[index]
            // A folder of hundreds would otherwise come up all the time.
            var weight = hearts[index] * pow(Double(folders[Self.folder(item)]?.count ?? 1), -0.7)
            if seenBefore.contains(item.path) { weight *= 0.1 }
            if recent.contains(Self.folder(item)) { weight *= 0.1 }
            if let now = last.last, years[now] == years[index] { weight *= 0.5 }
            // Shots of the same moment.
            if last.contains(where: { abs(items[$0].mtime - item.mtime) < 600_000 }) { weight *= 0.05 }
            return weight
        }
        return Self.draw(weights, using: &random).map { photos[$0] }
    }

    /// A lottery in which a place with twice the weight wins twice as often.
    static func draw(_ weights: [Double], using random: inout some RandomNumberGenerator) -> Int? {
        let sum = weights.reduce(0, +)
        guard sum > 0 else { return nil }
        var rest = Double.random(in: 0..<sum, using: &random)
        for (index, weight) in weights.enumerated() where weight > 0 {
            rest -= weight
            if rest < 0 { return index }
        }
        return weights.lastIndex { $0 > 0 }
    }
}
