import Foundation

enum KeyResult { case ignored, right, wrong, wordDone, allDone }

/// One run through a list of words. It knows nothing of windows or sounds; the time comes in with each key.
final class Session {
    /// A longer gap between two keys counts as a rest, of which only this much is practice.
    static let maxGap = 3000

    let words: [Word]
    private(set) var mistakes: [Int]
    var ignoreCase = true
    /// After a wrong key the word starts over. Otherwise it waits for the right key.
    var restartWord = true
    /// How often each word is typed.
    var repeatCount = 1

    private(set) var index: Int, position = 0, round = 0, rightKeys = 0, wrongKeys = 0, activeMs = 0
    /// The letters of the current word.
    private(set) var letters: [Character] = []
    private var lastKey: Int?

    init(_ words: [Word], start: Int = 0) {
        self.words = words
        mistakes = Array(repeating: 0, count: words.count)
        index = max(0, min(start, words.count - 1))
        letters = current.map { Array($0.name) } ?? []
    }

    var isDone: Bool { index >= words.count }
    var current: Word? { isDone ? nil : words[index] }
    var accuracy: Double { rightKeys + wrongKeys == 0 ? 1 : Double(rightKeys) / Double(rightKeys + wrongKeys) }
    /// Five right keys are a word, as everywhere.
    var wpm: Double { activeMs < 1000 ? 0 : Double(rightKeys) / 5 / (Double(activeMs) / 60000) }

    func type(_ c: Character, at now: Int) -> KeyResult {
        if isDone || position >= letters.count || c.unicodeScalars.first!.properties.generalCategory == .control { return .ignored }
        if let lastKey, now > lastKey { activeMs += min(now - lastKey, Session.maxGap) }
        lastKey = now
        guard Session.matches(letters[position], c, ignoreCase) else {
            wrongKeys += 1; mistakes[index] += 1
            return .wrong
        }
        rightKeys += 1; position += 1
        if position < letters.count { return .right }
        round += 1
        if round < repeatCount { position = 0; return .wordDone }
        return index + 1 >= words.count ? .allDone : .wordDone
    }

    /// To be called once the wrong letter has been shown for a moment.
    func afterWrong() { if restartWord { position = 0 } }

    /// Goes on after wordDone or allDone, unless the word has another round.
    func advance() { if !isDone && position >= letters.count { move(1) } }

    /// Skips a word, or goes back to one. Past the last word, the run is done.
    func move(_ step: Int) {
        index = max(0, min(index + step, words.count))
        position = 0; round = 0
        letters = current.map { Array($0.name) } ?? []
    }

    /// "e" also types é, and "s" types ß, because most keyboards have no key for them. A character that no
    /// keyboard has at all, such as γ or a Chinese one, takes any key.
    static func matches(_ expected: Character, _ typed: Character, _ ignoreCase: Bool) -> Bool {
        let e = fold(expected), t = fold(typed)
        if expected == typed || e == t || !e.isASCII { return true }
        return ignoreCase && e.lowercased() == t.lowercased()
    }

    private static func fold(_ c: Character) -> Character {
        if c.isASCII { return c }
        switch c {
        case "\u{2018}", "\u{2019}": return "'"
        case "\u{201c}", "\u{201d}": return "\""
        case "ß": return "s"
        case "\u{3000}": return " "
        default: break
        }
        let first = c.unicodeScalars.first!
        if (0xff01...0xff5e).contains(first.value) { return Character(Unicode.Scalar(first.value - 0xfee0)!) }
        let base = String(c).decomposedStringWithCanonicalMapping.unicodeScalars.first!
        return base.isASCII ? Character(base) : c
    }
}

enum HideMode: Int {
    /// `listen` also hides the meaning: only the voice tells the word.
    case none, all, vowels, consonants, listen

    func hides(_ c: Character) -> Bool {
        if self == .none || !(c.isLetter || c.isNumber) { return false }
        return self == .all || self == .listen || "aeiouAEIOU".contains(c) == (self == .vowels)
    }
}

/// What to ask Youdao for. Nil when it has no such recordings.
enum Voice {
    static func text(_ w: Word, _ language: String) -> String {
        func isCyrillic(_ s: String) -> Bool { s.unicodeScalars.contains { (0x400...0x4ff).contains($0.value) } }
        var s = w.name
        if language == "romaji" && w.notation != "" { s = w.notation }
        if language == "hapin" { s = isCyrillic(w.notation) ? w.notation : w.trans.first(where: isCyrillic) ?? "" }
        // Youdao refuses brackets, quotation marks and slashes.
        let head = s.prefix { !"/(（".contains($0) }
        return head.replacingOccurrences(of: "&", with: " and ").filter { !"\"“”「」)）~～".contains($0) }.trimmingCharacters(in: .whitespaces)
    }

    static func query(_ w: Word, _ language: String, british: Bool) -> String? {
        let text = text(w, language)
        if text == "" { return nil }
        let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.~")
        let q = "audio=" + text.addingPercentEncoding(withAllowedCharacters: plain)!
        switch language {
        case "romaji", "ja": return q + "&le=jap"
        case "zh", "de", "id": return q + "&le=" + language
        case "kk", "hapin": return q + "&le=ru"
        default: return q + (british ? "&type=1" : "&type=2")
        }
    }

    static func culture(_ language: String, british: Bool) -> String {
        switch language {
        case "romaji", "ja": return "ja-JP"
        case "zh": return "zh-CN"
        case "de": return "de-DE"
        case "id": return "id-ID"
        case "kk", "hapin": return "kk-KZ"
        default: return british ? "en-GB" : "en-US"
        }
    }
}
