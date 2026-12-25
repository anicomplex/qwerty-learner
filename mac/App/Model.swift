import Foundation
import SwiftUI

protocol Sounds: AnyObject {
    func play(_ name: String, volume: Double)
    func ambient(_ kind: String, volume: Double)
    func prepare(_ word: Word, _ language: String, british: Bool)
    func say(_ word: Word, _ language: String, british: Bool, volume: Double, isSentence: Bool)
    func stopSaying()
    /// Called when there was neither a recording nor a voice for the word.
    var onSilent: () -> Void { get set }
}

enum Page { case gallery, notes }
enum Notebook { case errors, stars, review }

/// What happens between a key and the screen. The views only show it.
final class Model: ObservableObject {
    /// How long a finished word, or a wrong letter, stays in view, in seconds.
    static let donePause = 0.14, reviewPause = 0.4, listenPause = 0.9, wrongPause = 0.24, articleWrongPause = 0.12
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
    /// The answer was looked at, so the word was not remembered.
    private var hasPeeked = false
    /// While listening: nothing can be heard for this word.
    @Published private(set) var isSilent = false
    /// How many words are to be reviewed today.
    private(set) var dueCount = 0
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
        sounds.onSilent = { [weak self] in if let self, self.isListening { self.isSilent = true } }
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
        let words = words(of: which).prefix(Book.chapterLength)
        if words.isEmpty { return }
        saveCounts(); savePlace()
        notebook = which
        start(words.map(\.0), words.map(\.1), from: 0)
    }

    private func words(of which: Notebook) -> [(Word, String)] {
        switch which {
        case .errors: return store.errors.map { ($0.word, $0.language) }
        case .stars: return store.stars.map { ($0.word, $0.language) }
        case .review: return store.due(Date()).map { ($0.word, $0.language) }
        }
    }

    var isReview: Bool { notebook == .review }

    func startReview() { if store.due(Date()).isEmpty { show(.notes) } else { open(.review) } }

    /// From a notebook back to where the book was left.
    private func backToBook() { open(book, chapter, word: store.get("word", 0)) }

    var isArticle: Bool { notebook == nil && book.isArticle }
    var title: String {
        switch notebook {
        case .errors: return "错题本"
        case .stars: return "生词本"
        case .review: return "每日复习"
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
        session.repeatCount = isArticle || isReview ? 1 : value("repeat", 1)
        applyRules()
        savedRight = 0; savedWrong = 0; savedMs = 0
        hasStarted = isZen
        isResultShown = false; page = nil
        showWord()
    }

    private func showWord() {
        objectWillChange.send()
        isPeeking = false; hasPeeked = false; isSilent = false
        dueCount = store.due(Date()).count
        guard hasStarted else { return }
        say()
        let next = session.index + 1
        if (value("say", true) || isListening) && !isArticle && next < session.words.count { sounds.prepare(session.words[next], languages[next], british: isBritish) }
    }

    /// The phonetic of a word in English, or how a word of another language is read.
    var phonetic: String {
        guard let w = session.current else { return "" }
        guard language == "en" || language == "code" else { return w.notation }
        let p = [isBritish ? w.uk : w.us, w.us, w.uk].map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "/[] ")) }.first { $0 != "" }
        return p.map { "/\($0)/" } ?? ""
    }

    /// A review asks for the word, so it is hidden whatever the settings say.
    var hiding: HideMode {
        if isArticle { return .none }
        let hide = HideMode(rawValue: value("hide", 0)) ?? .none
        return isReview && hide != .listen ? .all : hide
    }
    var isDictation: Bool { hiding != .none && hiding != .listen }
    var isListening: Bool { hiding == .listen }
    /// While listening, what would tell the word stays away until it is typed, or for good if nothing can be heard.
    var isSecret: Bool { isListening && !isPeeking && !isSilent && session.position < session.letters.count }
    /// Without its meaning, nobody could tell a word that is asked for.
    var isTransShown: Bool { value("trans", true) || isReview || isSilent }

    var hintText: String {
        if isSilent { return "这个词没有发音，看释义写" }
        if hasStarted { return isListening ? "⌘J 再听一遍　　按住 Tab 看答案" : isReview ? "想不起来就按住 Tab 看，这个词会从头排" : "" }
        let due = notebook == nil && dueCount > 0 ? "　　今天有 \(dueCount) 个词该复习，按 ⌘R" : ""
        return (isListening ? "按空格键开始听写" : isReview ? "看释义写单词" : "直接打字就开始") + due
    }
    /// In dictation the example leaves the word out until it is typed.
    var isExampleHidden: Bool { hiding != .none && !isPeeking && session.position < session.letters.count }
    var isStarred: Bool { session.current.map(store.isStarred) ?? false }

    // MARK: Typing

    var isCovered: Bool { page != nil || isSettingsOpen || isResultShown }

    func type(_ c: Character) {
        if isCovered || c.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) { return }
        if pausedUntil != nil { if !isWrong { typedAhead.append(c) }; return }
        if !hasStarted {
            begin()
            // The first key only asks for the voice: nobody can know the word yet.
            if isListening { return }
        }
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
            wait(isListening ? Model.listenPause : isReview ? Model.reviewPause : Model.donePause)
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
        if isWrong { isWrong = false; session.afterWrong(); if isListening { say() }; return }
        session.advance()
        if session.isDone { finishChapter(); return }
        showWord()
        let ahead = typedAhead; typedAhead = ""
        for c in ahead { type(c) }
    }

    /// Starts without waiting for a key.
    private func begin() { hasStarted = true; say() }

    private func say() {
        if isListening { sayAgain() }
        else if value("say", true), let w = session.current { sounds.say(w, language, british: isBritish, volume: volume("sayVolume", 90), isSentence: isArticle) }
    }
    func sayAgain() {
        if let w = session.current { sounds.say(w, language, british: isBritish, volume: max(0.3, volume("sayVolume", 90)), isSentence: isArticle) }
    }

    private func finishWord() {
        if !isArticle, let w = session.current {
            let mistakes = session.mistakes[session.index], now = Date()
            store.learn(w, language, mistakes: mistakes, isErrorPractice: notebook == .errors, now: now)
            if isReview { store.reviewed(w, language, mistakes: mistakes, hasPeeked: hasPeeked, now: now) }
            else if value("plan", true) { store.plan(w, language, now: now) }
        }
        unsavedWords += 1
        if unsavedWords >= 10 { saveCounts() }
    }

    private func saveCounts() {
        store.count(words: isArticle ? 0 : unsavedWords, right: session.rightKeys - savedRight, wrong: session.wrongKeys - savedWrong, ms: session.activeMs - savedMs, now: Date())
        store.saveReviews()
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
        saveCounts(); dueCount = store.due(Date()).count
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
        case .review: return dueCount > 0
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
        if let notebook { open(notebook) }
        else if chapter + 1 < book.chapterCount { open(book, chapter + 1) }
        else if let nextVolume { open(nextVolume, 0) }
        if !hasStarted { begin() }
        return true
    }

    func goOn() { if openNext() { return }; if isReview { backToBook() } else { page = .gallery } }

    func again(_ hide: HideMode = .none) {
        if hide != .none { set("hide", hide.rawValue) }
        if let notebook {
            if words(of: notebook).isEmpty { isResultShown = false; page = .gallery; return }
            open(notebook)
        } else { open(book, chapter) }
        if isListening && !hasStarted { begin() }
    }

    // MARK: Commands

    func peek(_ on: Bool) {
        if isPeeking == on || on && (isCovered || session.isDone) { return }
        isPeeking = on
        if on && session.position < session.letters.count { hasPeeked = true }
    }

    func toggleDictation() {
        if isArticle || isReview || isCovered { return }
        set("hide", hiding == .none || isListening ? value("lastHide", 1) : 0)
    }

    func toggleListening() {
        if isArticle || isCovered { return }
        set("hide", isListening ? 0 : HideMode.listen.rawValue)
        isSilent = false
        if isListening { begin() }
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
        if isSettingsOpen { isSettingsOpen = false } else if page != nil { page = nil } else if isZen { toggleZen() } else if notebook != nil { backToBook() } else { return false }
        return true
    }
}
