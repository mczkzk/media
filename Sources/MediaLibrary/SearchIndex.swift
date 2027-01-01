import Foundation

/// Finds photos by their path and tags, in Japanese, English or Japanese in letters.
public struct SearchIndex: Sendable {
    /// Many short texts in one block of memory, which is far quicker to look through than each alone.
    private struct Block: Sendable {
        private var bytes: [UInt8] = []
        private var starts: [Int] = []

        init(_ texts: [String]) {
            for text in texts {
                starts.append(bytes.count)
                bytes += text.utf8
                bytes.append(0)
            }
        }

        /// Marks every text that holds `part`. With `next`, one of those has to follow right after it.
        func find(_ part: String, before next: [String]? = nil, in found: inout [Bool]) {
            let part = Array(part.utf8), next = next?.map { Array($0.utf8) }
            guard !part.isEmpty else { return }
            bytes.withUnsafeBytes { all in
                var place = 0
                while place < all.count, let hit = memmem(all.baseAddress! + place, all.count - place, part, part.count) {
                    let start = UnsafeRawPointer(hit) - all.baseAddress!, end = start + part.count
                    if let next, !next.contains(where: { all[end...].starts(with: $0) }) {
                        place = start + 1
                        continue
                    }
                    let text = self.text(at: start)
                    found[text] = true
                    // The rest of this text does not matter any more.
                    place = text + 1 < starts.count ? starts[text + 1] : all.count
                }
            }
        }

        private func text(at place: Int) -> Int {
            var low = 0, high = starts.count
            while low + 1 < high {
                let middle = (low + high) / 2
                if starts[middle] <= place { low = middle } else { high = middle }
            }
            return low
        }
    }

    private let plain: Block
    private let readings: Block
    private let shortReadings: Block
    /// Which texts belong to a photo: its path and its tags.
    private let texts: [String: [Int]]
    private let count: Int

    /// `readings` are the ones worked out earlier. New ones are added to it, and ones no longer needed taken out.
    public init(items: [MediaItem], tags: [String: [String]], readings known: inout [String: String]) {
        var numbers: [String: Int] = [:], all: [String] = []
        func number(_ text: String) -> Int {
            let text = Self.plain(text)
            if let number = numbers[text] { return number }
            numbers[text] = all.count
            all.append(text)
            return all.count - 1
        }
        var texts: [String: [Int]] = [:]
        for item in items {
            // Most photos have a name from the camera, so the folder is looked at once for all of them.
            let parts = item.path.split(separator: "/").map(String.init)
            texts[item.path] = [number(parts.dropLast().joined(separator: "/")), number(parts.last ?? "")] + (tags[item.path] ?? []).map(number)
        }
        var readings: [String: String] = [:]
        for text in all {
            let reading = known[text] ?? Japanese.reading(of: text)
            if !reading.isEmpty { readings[text] = reading }
        }
        known = readings
        self.texts = texts
        count = all.count
        plain = Block(all)
        let fromWords = all.map { Self.fromEachWord(readings[$0] ?? "") }
        self.readings = Block(fromWords.map { $0.map { Self.wordStart + $0 }.joined() })
        shortReadings = Block(fromWords.map { $0.map { Self.wordStart + Japanese.short($0) }.joined() })
    }

    private static let wordStart = "\u{1}"

    /// The reading from the beginning of each word on. Looked for anywhere, きょうと would also be found in とうきょうと, which is Tokyo.
    private static func fromEachWord(_ reading: String) -> [String] {
        reading.split(separator: " ").flatMap { part in
            let words = part.split(separator: "|")
            // Nobody types more than this, and a long text would otherwise be repeated for each of its words.
            return words.indices.map { String(words[$0...].prefix(12).joined().prefix(24)) }
        }
    }

    /// Capitals, full-width letters and the two ways of storing が and the like make no difference.
    private static func plain(_ text: String) -> String { text.precomposedStringWithCompatibilityMapping.lowercased() }

    /// Paths of the photos that have every word. Nil if nothing is asked for.
    public func paths(for query: String) -> Set<String>? {
        let words = Self.plain(query).split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return nil }
        let found = words.map(texts(with:))
        return Set(texts.lazy.filter { _, texts in found.allSatisfy { found in texts.contains { found[$0] } } }.map(\.key))
    }

    private func texts(with word: String) -> [Bool] {
        var found = [Bool](repeating: false, count: count)
        plain.find(word, in: &found)
        if Japanese.isKana(word) {
            let kana = Japanese.hiragana(word), short = Japanese.short(kana)
            readings.find(Self.wordStart + kana, in: &found)
            if !short.isEmpty { shortReadings.find(Self.wordStart + short, in: &found) }
            plain.find(kana, in: &found)
            plain.find(Japanese.katakana(word), in: &found)
            // Folders are often named in letters.
            plain.find(Japanese.latin(of: kana), in: &found)
            plain.find(Japanese.latin(of: short), in: &found)
        } else if let (kana, rest) = Japanese.kana(ofLatin: word), !kana.isEmpty {
            let next = rest.isEmpty ? nil : Japanese.sounds(startingWith: rest)
            readings.find(Self.wordStart + kana, before: next, in: &found)
            shortReadings.find(Self.wordStart + kana, before: next, in: &found)
            // What is written in kana already may be found within a word too, as the words are only guessed.
            plain.find(kana, before: next, in: &found)
            plain.find(Japanese.katakana(kana), before: next?.map(Japanese.katakana), in: &found)
        }
        return found
    }
}
