import Foundation

/// A word in the notebooks.
struct Note: Identifiable { let word: Word; let language: String; var count: Int; var day: String; var id: String { word.key } }
struct DayStats { var words = 0, rightKeys = 0, wrongKeys = 0, ms = 0 }
struct ChapterDone { var times = 0, bestWpm = 0, lastAccuracy = 0 }

/// The records of the user, as small text files in one folder: anyone can read them, and copying the folder is a backup.
/// The files are the same as those of the Windows version.
final class Store {
    let folder: URL
    private var settings: [String: String] = [:]
    private(set) var errors: [Note] = [], stars: [Note] = []
    private(set) var days: [String: DayStats] = [:]
    private(set) var done: [String: ChapterDone] = [:]

    init(_ folder: URL) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for l in lines("settings.txt") { if let i = l.firstIndex(of: "=") { settings[String(l[..<i])] = String(l[l.index(after: i)...]) } }
        errors = notes("errors.tsv"); stars = notes("stars.tsv")
        for l in lines("days.tsv") {
            let f = l.pieces("\t"), n = f.dropFirst().compactMap { Int($0) }
            if n.count >= 4 { days[f[0]] = DayStats(words: n[0], rightKeys: n[1], wrongKeys: n[2], ms: n[3]) }
        }
        for l in lines("chapters.tsv") {
            let f = l.pieces("\t"), n = f.dropFirst(2).compactMap { Int($0) }
            if n.count >= 3 { done[f[0] + "\t" + f[1]] = ChapterDone(times: n[0], bestWpm: n[1], lastAccuracy: n[2]) }
        }
    }

    private func lines(_ name: String) -> [String] {
        guard let d = try? Data(contentsOf: folder.appendingPathComponent(name)) else { return [] }
        return String(decoding: d, as: UTF8.self).pieces("\n").map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }.filter { !$0.isEmpty }
    }

    /// Written beside the old file first, so that a crash leaves one of the two.
    private func write(_ name: String, _ lines: [String]) {
        do { try Data(lines.map { $0 + "\n" }.joined().utf8).write(to: folder.appendingPathComponent(name), options: .atomic) }
        catch { NSLog("%@", "\(name): \(error)") }
    }

    func get(_ key: String, _ fallback: String) -> String { settings[key] ?? fallback }
    func get(_ key: String, _ fallback: Bool) -> Bool { settings[key].map { $0 == "1" } ?? fallback }
    func get(_ key: String, _ fallback: Int) -> Int { settings[key].flatMap { Int($0) } ?? fallback }
    func set(_ key: String, _ value: String) {
        if settings[key] == value { return }
        settings[key] = value
        write("settings.txt", settings.sorted { $0.key < $1.key }.map { $0.key + "=" + $0.value })
    }
    func set(_ key: String, _ value: Bool) { set(key, value ? "1" : "0") }
    func set(_ key: String, _ value: Int) { set(key, String(value)) }

    private func notes(_ name: String) -> [Note] {
        lines(name).compactMap { l in
            let f = l.pieces("\t")
            guard f.count >= 4, let count = Int(f[0]) else { return nil }
            return Note(word: Word(f[3...].joined(separator: "\t")), language: f[2], count: count, day: f[1])
        }
    }
    private func write(_ name: String, _ notes: [Note]) { write(name, notes.map { "\($0.count)\t\($0.day)\t\($0.language)\t\($0.word.line)" }) }

    private static let calendar = Calendar(identifier: .gregorian)
    private static func day(_ d: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    /// A mistake puts the word on top of the list. Each time it is typed without one brings it closer to leaving.
    func learn(_ word: Word, _ language: String, mistakes: Int, isErrorPractice: Bool, now: Date) {
        let i = errors.firstIndex { $0.id == word.key }
        if mistakes > 0 {
            var note = i.map { errors.remove(at: $0) } ?? Note(word: word, language: language, count: 0, day: "")
            note.count = min(note.count + 1, 9); note.day = Store.day(now)
            errors.insert(note, at: 0)
        } else if let i, isErrorPractice {
            errors[i].count -= 1
            if errors[i].count <= 0 { errors.remove(at: i) }
        } else { return }
        write("errors.tsv", errors)
    }

    func isStarred(_ word: Word) -> Bool { stars.contains { $0.id == word.key } }
    func toggleStar(_ word: Word, _ language: String, now: Date) {
        if let i = stars.firstIndex(where: { $0.id == word.key }) { stars.remove(at: i) }
        else { stars.insert(Note(word: word, language: language, count: 1, day: Store.day(now)), at: 0) }
        write("stars.tsv", stars)
    }
    func forgetError(_ note: Note) { errors.removeAll { $0.id == note.id }; write("errors.tsv", errors) }
    func forgetStar(_ note: Note) { stars.removeAll { $0.id == note.id }; write("stars.tsv", stars) }

    func count(words: Int, right: Int, wrong: Int, ms: Int, now: Date) {
        if words + right + wrong == 0 { return }
        var d = on(now)
        d.words += words; d.rightKeys += right; d.wrongKeys += wrong; d.ms += ms
        days[Store.day(now)] = d
        write("days.tsv", days.sorted { $0.key < $1.key }.map { "\($0.key)\t\($0.value.words)\t\($0.value.rightKeys)\t\($0.value.wrongKeys)\t\($0.value.ms)" })
    }

    func finish(_ book: String, _ chapter: Int, wpm: Int, accuracy: Int) {
        var c = done["\(book)\t\(chapter)"] ?? ChapterDone()
        c.times += 1; c.bestWpm = max(c.bestWpm, wpm); c.lastAccuracy = accuracy
        done["\(book)\t\(chapter)"] = c
        write("chapters.tsv", done.sorted { $0.key < $1.key }.map { "\($0.key)\t\($0.value.times)\t\($0.value.bestWpm)\t\($0.value.lastAccuracy)" })
    }
    func isDone(_ book: String, _ chapter: Int) -> Bool { done["\(book)\t\(chapter)"] != nil }

    /// Days in a row, up to today or yesterday: the day is not lost before it is over.
    func streak(_ now: Date) -> Int {
        func back(_ n: Int) -> Date { Store.calendar.date(byAdding: .day, value: -n, to: now)! }
        var n = 0
        let first = days[Store.day(now)] == nil ? 1 : 0
        while days[Store.day(back(first + n))] != nil { n += 1 }
        return n
    }
    func on(_ day: Date) -> DayStats { days[Store.day(day)] ?? DayStats() }
}
