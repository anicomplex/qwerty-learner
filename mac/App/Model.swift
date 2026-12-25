import Foundation
import SwiftUI

protocol Sounds: AnyObject {
    func play(_ name: String, volume: Double)
    func ambient(_ kind: String, volume: Double)
    func prepare(_ word: Word, _ language: String, british: Bool)
    func say(_ word: Word, _ language: String, british: Bool, volume: Double, isSentence: Bool)
    func stopSaying()
}

enum Page { case gallery, notes }
enum Notebook { case errors, stars }

/// What happens between a key and the screen. The views only show it.
final class Model: ObservableObject {
    /// How long a finished word, or a wrong letter, stays in view, in seconds.
    static let donePause = 0.14, wrongPause = 0.24, articleWrongPause = 0.12
    static let ambients = [("", "安静"), ("rain", "雨"), ("wind", "风"), ("waves", "海浪")]

    let pack: Pack
    let store: Store
    let sounds: Sounds

    @Published private(set) var book: Book
    @Published private(set) var chapter = 0
    @Published var page: Page?
    @Published var isSettingsOpen = false { didSet { if !isSettingsOpen && !isZen { sounds.ambient("", volume: 0) } } }
    @Published private(set) var isResultShown = false
    @Published private(set) var isZen = false
    @Published private(set) var isWrong = false
    @Published private(set) var isPeeking = false
    @Published private(set) var hasStarted = false
    @Published private(set) var shakes = 0
    /// The words come from here instead of the book.
    @Published private(set) var notebook: Notebook?

    private(set) var session = Session([])
    private var languages: [String] = []
    private var pausedUntil: DispatchWorkItem?
    /// What is typed while a finished word is still in view belongs to the next one.
    private var typedAhead = ""
    private var savedRight = 0, savedWrong = 0, savedMs = 0, unsavedWords = 0
    /// Called when the zen mode begins or ends, for the full screen.
    var onZen: (Bool) -> Void = { _ in }

    init(pack: Pack, store: Store, sounds: Sounds) {
        self.pack = pack; self.store = store; self.sounds = sounds
        book = pack.find(store.get("book", "cet4")) ?? pack.books[0]
        open(book, store.get("chapter", 0), word: store.get("word", 0))
    }

    // MARK: Settings

    func value(_ key: String, _ fallback: String) -> String { store.get(key, fallback) }
    func value(_ key: String, _ fallback: Bool) -> Bool { store.get(key, fallback) }
    func value(_ key: String, _ fallback: Int) -> Int { store.get(key, fallback) }
    func set(_ key: String, _ value: String) { objectWillChange.send(); store.set(key, value); applyRules() }
    func set(_ key: String, _ value: Bool) { set(key, value ? "1" : "0") }
    func set(_ key: String, _ value: Int) { set(key, String(value)) }
    func volume(_ key: String, _ fallback: Int) -> Double { Double(value(key, fallback)) / 100 }

    private func applyRules() {
        session.ignoreCase = value("ignoreCase", true)
        // Nobody wants to type a whole sentence again for one letter.
        session.restartWord = !isArticle && value("restart", true)
    }

    // MARK: Words

    func open(_ book: Book, _ chapter: Int, word: Int = 0) {
        saveCounts()
        self.book = book; self.chapter = max(0, min(chapter, book.chapterCount - 1)); notebook = nil
        var words = pack.words(book, self.chapter)
        let isShuffled = value("shuffle", false) && !book.isArticle
        if isShuffled { words.shuffle() }
        start(words, Array(repeating: book.language, count: words.count), from: isShuffled ? 0 : word)
        savePlace()
    }

    func open(_ which: Notebook) {
        let notes = (which == .errors ? store.errors : store.stars).prefix(Book.chapterLength)
        if notes.isEmpty { return }
        saveCounts()
        notebook = which
        start(notes.map(\.word), notes.map(\.language), from: 0)
    }

    var isArticle: Bool { notebook == nil && book.isArticle }
    var title: String {
        switch notebook {
        case .errors: return "错题本"
        case .stars: return "生词本"
        case nil:
            guard let group = book.group, !book.name.contains(book.label) else { return book.name }
            return group.name + " " + book.label
        }
    }
    var subtitle: String { notebook != nil ? "\(session.words.count) 词" : isArticle ? "" : book.chapter(chapter).name }
    var language: String { languages.isEmpty ? "en" : languages[min(session.index, languages.count - 1)] }
    private var isBritish: Bool { value("accent", "us") == "uk" }

    private func start(_ words: [Word], _ wordLanguages: [String], from: Int) {
        pausedUntil?.cancel(); pausedUntil = nil; typedAhead = ""; isWrong = false; isPeeking = false
        languages = wordLanguages
        session = Session(words, start: from)
        session.repeatCount = isArticle ? 1 : value("repeat", 1)
        applyRules()
        savedRight = 0; savedWrong = 0; savedMs = 0
        hasStarted = isZen
        isResultShown = false; page = nil
        showWord()
    }

    private func showWord() {
        objectWillChange.send()
        isPeeking = false
        guard hasStarted else { return }
        say()
        let next = session.index + 1
        if value("say", true) && !isArticle && next < session.words.count { sounds.prepare(session.words[next], languages[next], british: isBritish) }
    }

    /// The phonetic of a word in English, or how a word of another language is read.
    var phonetic: String {
        guard let w = session.current else { return "" }
        guard language == "en" || language == "code" else { return w.notation }
        let p = [isBritish ? w.uk : w.us, w.us, w.uk].map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "/[] ")) }.first { $0 != "" }
        return p.map { "/\($0)/" } ?? ""
    }

    var hiding: HideMode { isArticle ? .none : HideMode(rawValue: value("hide", 0)) ?? .none }
    /// In dictation the example leaves the word out until it is typed.
    var isExampleHidden: Bool { hiding != .none && !isPeeking && session.position < session.letters.count }
    var isStarred: Bool { session.current.map(store.isStarred) ?? false }

    // MARK: Typing

    var isCovered: Bool { page != nil || isSettingsOpen || isResultShown }

    func type(_ c: Character) {
        if isCovered || c.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) { return }
        if pausedUntil != nil { if !isWrong { typedAhead.append(c) }; return }
        if !hasStarted { hasStarted = true; say() }
        let result = session.type(c, at: Int(DispatchTime.now().uptimeNanoseconds / 1_000_000))
        if result == .ignored { return }
        objectWillChange.send()
        sounds.play(value("keySound", "Default"), volume: volume("keyVolume", 60))
        switch result {
        case .wrong:
            isWrong = true; shakes += 1
            hint("_wrong")
            wait(isArticle ? Model.articleWrongPause : Model.wrongPause)
        case .wordDone, .allDone:
            hint("_right")
            if session.round >= session.repeatCount { finishWord() }
            wait(Model.donePause)
        default: break
        }
    }

    private func hint(_ sound: String) {
        if value("hint", true) && !(isArticle && sound == "_right") { sounds.play(sound, volume: volume("hintVolume", 40)) }
    }

    private func wait(_ seconds: Double) {
        let item = DispatchWorkItem { [weak self] in self?.pausedUntil = nil; self?.afterPause() }
        pausedUntil = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    private func afterPause() {
        objectWillChange.send()
        if isWrong { isWrong = false; session.afterWrong(); return }
        session.advance()
        if session.isDone { finishChapter(); return }
        showWord()
        let ahead = typedAhead; typedAhead = ""
        for c in ahead { type(c) }
    }

    private func say() {
        if value("say", true), let w = session.current { sounds.say(w, language, british: isBritish, volume: volume("sayVolume", 90), isSentence: isArticle) }
    }
    func sayAgain() {
        if let w = session.current { sounds.say(w, language, british: isBritish, volume: max(0.3, volume("sayVolume", 90)), isSentence: isArticle) }
    }

    private func finishWord() {
        if !isArticle, let w = session.current { store.learn(w, language, mistakes: session.mistakes[session.index], isErrorPractice: notebook == .errors, now: Date()) }
        unsavedWords += 1
        if unsavedWords >= 10 { saveCounts() }
    }

    private func saveCounts() {
        store.count(words: isArticle ? 0 : unsavedWords, right: session.rightKeys - savedRight, wrong: session.wrongKeys - savedWrong, ms: session.activeMs - savedMs, now: Date())
        unsavedWords = 0; savedRight = session.rightKeys; savedWrong = session.wrongKeys; savedMs = session.activeMs
    }

    private func savePlace() {
        if notebook != nil { return }
        store.set("book", book.id); store.set("chapter", chapter); store.set("word", session.isDone ? 0 : session.index)
        store.set("place." + book.id, chapter)
    }

    /// Before the app quits.
    func save() { saveCounts(); savePlace() }

    func move(_ step: Int) {
        // The last word is not skipped: that would finish a chapter which was not typed.
        if isCovered || pausedUntil != nil || session.isDone || step > 0 && session.index + 1 >= session.words.count { return }
        session.move(step); hasStarted = true
        showWord()
    }

    // MARK: Results

    var missed: [String] {
        var seen = Set<String>()
        return session.words.indices.filter { session.mistakes[$0] > 0 }.map { session.words[$0].name }.filter { seen.insert($0).inserted }
    }

    private func finishChapter() {
        saveCounts()
        if notebook == nil { store.finish(book.id, chapter, wpm: Int(session.wpm.rounded()), accuracy: Int(session.accuracy * 100)); savePlace() }
        if isZen && openNext() { return }
        if isZen { toggleZen() }
        isResultShown = true
    }

    var hasNext: Bool {
        switch notebook {
        // Practiced stars stay, so there is no next part that would ever end.
        case .stars: return false
        case .errors: return !store.errors.isEmpty
        case nil: return chapter + 1 < book.chapterCount || nextVolume != nil
        }
    }
    private var nextVolume: Book? {
        guard let volumes = book.group?.volumes, let i = volumes.firstIndex(where: { $0 === book }), i + 1 < volumes.count else { return nil }
        return volumes[i + 1]
    }

    /// False when nothing follows.
    private func openNext() -> Bool {
        guard hasNext else { return false }
        if notebook == .errors { open(.errors) }
        else if chapter + 1 < book.chapterCount { open(book, chapter + 1) }
        else if let nextVolume { open(nextVolume, 0) }
        return true
    }

    func goOn() { if !openNext() { page = .gallery } }

    func again(hide: Bool = false) {
        if hide { set("hide", HideMode.all.rawValue) }
        guard let notebook else { open(book, chapter); return }
        if (notebook == .errors ? store.errors : store.stars).isEmpty { isResultShown = false; page = .gallery } else { open(notebook) }
    }

    // MARK: Commands

    func peek(_ on: Bool) { if isPeeking != on && (!on || !isCovered) { isPeeking = on } }

    func toggleDictation() {
        if isArticle || isCovered { return }
        if hiding == .none { set("hide", value("lastHide", 1)) } else { store.set("lastHide", hiding.rawValue); set("hide", 0) }
    }

    func toggleStar() {
        guard !isArticle, !isCovered, let w = session.current else { return }
        objectWillChange.send(); store.toggleStar(w, language, now: Date())
    }

    func forget(_ note: Note, _ from: Notebook) { objectWillChange.send(); if from == .errors { store.forgetError(note) } else { store.forgetStar(note) } }

    func show(_ page: Page) { sounds.stopSaying(); if isZen { toggleZen() }; isSettingsOpen = false; self.page = page }

    func toggleZen() {
        if !isZen {
            isSettingsOpen = false; page = nil
            if isResultShown { goOn() }
            if page != nil { return }
            isZen = true; hasStarted = true
            sounds.ambient(value("ambient", ""), volume: volume("ambientVolume", 40))
        } else {
            isZen = false
            sounds.ambient("", volume: 0)
        }
        onZen(isZen)
    }

    /// False when there was nothing to leave.
    func escape() -> Bool {
        if isSettingsOpen { isSettingsOpen = false } else if page != nil { page = nil } else if isZen { toggleZen() } else { return false }
        return true
    }
}
