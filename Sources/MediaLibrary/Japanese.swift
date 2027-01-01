import Foundation

/// Between ways of writing Japanese, so that "sakura", さくら and サクラ all find 桜.
public enum Japanese {
    /// How the Japanese parts of a text are read, in hiragana, with "|" between words and a space between parts. Empty if there are none.
    public static func reading(of text: String) -> String {
        guard text.unicodeScalars.contains(where: isJapanese) else { return "" }
        // Only those parts are looked at: file names are full of letters and numbers that say nothing here.
        return text.split { !$0.unicodeScalars.allSatisfy(isJapanese) }.map { readingOfPart(String($0)) }.joined(separator: " ")
    }

    private static func isJapanese(_ letter: Unicode.Scalar) -> Bool {
        switch letter.value {
        case 0x3005, 0x3041...0x3096, 0x3099...0x309A, 0x30A1...0x30FA, 0x30FC, 0x3400...0x4DBF, 0x4E00...0x9FFF: true
        default: false
        }
    }

    private static func readingOfPart(_ text: String) -> String {
        let whole = CFRange(location: 0, length: text.utf16.count)
        guard let words = CFStringTokenizerCreate(nil, text as CFString, whole, kCFStringTokenizerUnitWord, Locale(identifier: "ja") as CFLocale) else { return hiragana(text) }
        var reading: [String] = []
        while CFStringTokenizerAdvanceToNextToken(words) != [] {
            let range = CFStringTokenizerGetCurrentTokenRange(words)
            let word = (text as NSString).substring(with: NSRange(location: range.location, length: range.length))
            let latin = CFStringTokenizerCopyCurrentTokenAttribute(words, kCFStringTokenizerAttributeLatinTranscription) as? String
            reading.append(latin?.applyingTransform(.latinToHiragana, reverse: false) ?? hiragana(word))
        }
        return reading.joined(separator: "|")
    }

    static func hiragana(_ text: String) -> String { text.applyingTransform(.hiraganaToKatakana, reverse: true) ?? text }

    static func katakana(_ text: String) -> String { text.applyingTransform(.hiraganaToKatakana, reverse: false) ?? text }

    static func isKana(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy { (0x3041...0x3096).contains($0.value) || (0x30A1...0x30F6).contains($0.value) || $0.value == 0x30FC }
    }

    private static let ends: [Character: Set<Character>] = [
        "a": Set("あかさたなはまやらわがざだばぱぁゃ"), "i": Set("いきしちにひみりぎじぢびぴぃ"), "u": Set("うくすつぬふむゆるぐずづぶぷぅゅ"),
        "e": Set("えけせてねへめれげぜでべぺぇ"), "o": Set("おこそとのほもよろをごぞどぼぽぉょ"),
    ]
    /// The vowels that only make the one before longer.
    private static let longer: [Character: Set<Character>] = ["a": ["あ"], "i": ["い"], "u": ["う"], "e": ["え"], "o": ["お", "う"]]

    /// Without long vowels, as they are mostly left out in letters: とうきょう becomes ときょ, which is "tokyo".
    static func short(_ kana: String) -> String {
        var result = "", vowel: Character?
        for letter in kana {
            if letter == "ー" || vowel.map({ longer[$0]!.contains(letter) }) == true { continue }
            result.append(letter)
            vowel = ends.first { $0.value.contains(letter) }?.key
        }
        return result
    }

    private static let kana: [String: String] = {
        var table = ["n'": "ん", "wo": "を", "-": "ー"]
        // Each row for the vowels a, i, u, e, o. A gap is a sound that is written in another way.
        let rows: [(String, String)] = [
            ("", "あいうえお"), ("k", "かきくけこ"), ("s", "さしすせそ"), ("t", "たちつてと"), ("n", "なにぬねの"), ("h", "はひふへほ"), ("m", "まみむめも"),
            ("y", "や ゆ よ"), ("r", "らりるれろ"), ("w", "わ   を"), ("g", "がぎぐげご"), ("z", "ざじずぜぞ"), ("d", "だぢづでど"), ("b", "ばびぶべぼ"), ("p", "ぱぴぷぺぽ"),
        ]
        for (consonant, row) in rows {
            for (vowel, letter) in zip("aiueo", row) where letter != " " { table[consonant + String(vowel)] = String(letter) }
        }
        let small: [(String, String)] = [
            ("ky", "き"), ("sh", "し"), ("sy", "し"), ("ch", "ち"), ("ty", "ち"), ("cy", "ち"), ("ny", "に"), ("hy", "ひ"), ("my", "み"), ("ry", "り"),
            ("gy", "ぎ"), ("j", "じ"), ("jy", "じ"), ("zy", "じ"), ("by", "び"), ("py", "ぴ"),
        ]
        for (consonant, letter) in small {
            for (vowel, end) in zip("aueo", "ゃゅぇょ") { table[consonant + String(vowel)] = letter + String(end) }
        }
        for (latin, letters) in ["shi": "し", "chi": "ち", "tsu": "つ", "fu": "ふ", "ji": "じ", "fa": "ふぁ", "fi": "ふぃ", "fe": "ふぇ", "fo": "ふぉ"] { table[latin] = letters }
        return table
    }()

    /// Reads small letters as Japanese. `rest` is what is left at the end because it is not a whole sound yet, as while typing.
    /// Nil if it cannot be Japanese.
    static func kana(ofLatin text: String) -> (kana: String, rest: String)? {
        let letters = Array(text)
        var result = "", place = 0
        scan: while place < letters.count {
            for length in [3, 2, 1] where place + length <= letters.count {
                if let sound = kana[String(letters[place..<place + length])] {
                    result += sound
                    place += length
                    continue scan
                }
            }
            let letter = letters[place], next = place + 1 < letters.count ? letters[place + 1] : nil
            guard letter.isASCII, letter.isLetter else { return nil }
            guard let next else { return (result, String(letter)) }
            if letter == "n" {
                // Typed twice on a keyboard, where one is not enough.
                let isTwice = next == "n" && (place + 2 == letters.count || !"aiueoy".contains(letters[place + 2]))
                if next == "y", place + 2 == letters.count { return (result, "ny") }
                result += "ん"
                place += isTwice ? 2 : 1
            } else if letter == next || (letter == "t" && next == "c") {
                result += "っ"
                place += 1
            } else if place + 2 == letters.count, kana[String([letter, next, "a"])] != nil {
                return (result, String([letter, next]))
            } else {
                return nil
            }
        }
        return (result, "")
    }

    /// The usual spelling of each sound first, as in names: し is "shi" and not "si".
    private static let latin: [String: String] = {
        let unusual: Set = ["si", "ti", "tu", "hu", "zi", "di", "du", "n'", "-"]
        let pairs = kana.filter { latin, _ in !unusual.contains(latin) && !["sy", "ty", "cy", "jy", "zy"].contains { latin.hasPrefix($0) } }.map { ($1, $0) }
        return Dictionary(pairs, uniquingKeysWith: { first, _ in first }).merging(["ん": "n", "ぢ": "ji", "づ": "zu"]) { $1 }
    }()

    static func latin(of hiragana: String) -> String {
        let letters = Array(hiragana)
        var result = "", place = 0, isDoubled = false
        while place < letters.count {
            var sound = String(letters[place])
            if letters[place] == "っ" { isDoubled = true; place += 1; continue }
            if place + 1 < letters.count, let both = latin[String(letters[place...(place + 1)])] {
                sound = both
                place += 2
            } else {
                sound = latin[sound] ?? sound
                place += 1
            }
            if isDoubled, let first = sound.first { result.append(first == "c" ? "t" : first) }
            isDoubled = false
            result += sound
        }
        return result
    }

    /// Every kana that may come once the sound begun with these letters is finished.
    static func sounds(startingWith letters: String) -> [String] { kana.filter { $0.key.hasPrefix(letters) }.map(\.value) }
}
