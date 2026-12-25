import Foundation

// The same checks as win/Tests, and after them a run through the flow of the app without windows.
var n = 0, failed = false
func check<T: Equatable>(_ got: T, _ want: T, _ what: String) { n += 1; if got != want { print("FAIL \(what): got \(got), want \(want)"); failed = true } }
func w(_ s: String, _ note: String = "") -> Word { Word(s + "\t释义\t\t\t" + note) }
func ms(_ f: () -> Void) -> Int { let t = DispatchTime.now().uptimeNanoseconds; f(); return Int((DispatchTime.now().uptimeNanoseconds - t) / 1_000_000) }

let pack = try Pack(Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
check(pack.books.count, 742, "books"); check(pack.tabs.count, 8, "tabs")
var words = 0, hash: UInt32 = 2166136261
for b in pack.books { for c in Set([0, b.chapterCount - 1]).sorted() {
    let l = pack.words(b, c); words += l.count
    if l.isEmpty || l.contains(where: { $0.name == "" }) { check(0, 1, "empty \(b.id) \(c)") }
    for x in l { for u in x.line.utf8 { hash = (hash ^ UInt32(u)) &* 16777619 } }
} }
check(words, 19639, "words"); check(hash, 3574719195, "hash")
print("a chapter opens in \(ms { for c in 0..<20 { _ = pack.words(pack.find("cet6")!, c * 3) } } / 20) ms")
let cet = pack.find("cet4")!
check(pack.words(cet, 0)[0].name, "cancel", "first"); check(cet.chapterCount, 131, "chapters"); check(pack.words(cet, 130).count, 7, "last chapter")
check(pack.search("雅思").count > 5, true, "search"); check(pack.search("人教 三上")[0].id, "pep-2024-san1", "search set")

func run(_ s: Session, _ keys: String) -> KeyResult { var r = KeyResult.ignored, t = 0; for c in keys { t += 100; r = s.type(c, at: t) }; return r }
let a = Session([w("ab"), w("c")]); check(run(a, "ab"), .wordDone, "word"); a.advance(); check(a.index, 1, "advance"); check(a.type("x", at: 300), .wrong, "wrong"); a.afterWrong()
check(a.type("C", at: 400), .allDone, "all"); a.advance(); check(a.isDone, true, "done"); check(a.mistakes[1], 1, "mistakes"); check(a.activeMs, 300, "time"); check(a.accuracy, 0.75, "accuracy"); check(a.type("c", at: 1), .ignored, "after")
let b2 = Session([w("abc")]); _ = run(b2, "abx"); b2.afterWrong(); check(b2.position, 0, "restart"); b2.restartWord = false; _ = run(b2, "abx"); b2.afterWrong(); check(b2.position, 2, "wait")
let r2 = Session([w("a"), w("b")]); r2.repeatCount = 2; check(r2.type("a", at: 0), .wordDone, "round 1"); r2.advance(); check(r2.index, 0, "same word"); _ = r2.type("a", at: 9000); r2.advance(); check(r2.index, 1, "next word")
check(r2.activeMs, 3000, "rest"); check(r2.type("b", at: 9100), .wordDone, "last, round 1"); check(r2.type("b", at: 9200), .allDone, "last, round 2")
let m = Session([w("ab"), w("c")]); _ = m.type("a", at: 0); m.move(1); check(m.position, 0, "skip"); m.move(-5); check(m.index, 0, "back"); m.move(9); check(m.isDone, true, "end")
check(run(Session([w("café ß")]), "cafe s"), .allDone, "accents"); check(run(Session([w("好")]), "j"), .allDone, "no key"); check(run(Session([w("it's")]), "it’s"), .allDone, "quote"); check(run(Session([w("a")]), "\u{8}"), .ignored, "control"); check(run(Session([w("ａ！")]), "a!"), .allDone, "full width")
let cs = Session([w("A")]); cs.ignoreCase = false; check(run(cs, "a"), .wrong, "case")
check(HideMode.vowels.hides("e"), true, "vowel"); check(HideMode.consonants.hides("e"), false, "not vowel"); check(HideMode.all.hides(" "), false, "space"); check(HideMode.consonants.hides("b"), true, "consonant")
check(Voice.query(w("a b"), "en", british: true), "audio=a%20b&type=1", "voice"); check(Voice.query(w("ao", "あお"), "romaji", british: false), "audio=%E3%81%82%E3%81%8A&le=jap", "voice ja"); check(Voice.query(w("TV/x (y)"), "en", british: false), "audio=TV&type=2", "voice slash")

let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qq" + UUID().uuidString)
let day = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 10))!
func later(_ d: Int) -> Date { Calendar.current.date(byAdding: .day, value: d, to: day)! }
var st = Store(dir)
st.set("theme", "ink"); st.learn(w("x"), "en", mistakes: 2, isErrorPractice: false, now: day); st.learn(w("y"), "en", mistakes: 1, isErrorPractice: false, now: day); st.learn(w("x"), "en", mistakes: 0, isErrorPractice: false, now: day)
st.toggleStar(w("z"), "de", now: day); st.count(words: 3, right: 10, wrong: 1, ms: 5000, now: day); st.count(words: 2, right: 5, wrong: 0, ms: 1000, now: day); st.count(words: 1, right: 1, wrong: 0, ms: 1, now: later(-1)); st.finish("cet4", 0, wpm: 50, accuracy: 98); st.finish("cet4", 0, wpm: 40, accuracy: 90)
st = Store(dir); check(st.get("theme", ""), "ink", "settings"); check(st.errors.map(\.word.name), ["y", "x"], "errors"); st.learn(w("x"), "en", mistakes: 0, isErrorPractice: true, now: day); check(st.errors.count, 1, "learned"); check(st.isStarred(w("z")), true, "star")
check(st.on(day).words, 5, "day"); check(st.streak(day), 2, "streak"); check(st.streak(later(1)), 2, "streak kept"); check(st.streak(later(2)), 0, "streak lost"); check(st.done["cet4\t0"]!.bestWpm, 50, "best"); check(st.done["cet4\t0"]!.times, 2, "times")
st.plan(w("r"), "en", now: day); st.plan(w("r", "other"), "en", now: later(1)); st.plan(w("s"), "en", now: day); st.plan(w("r"), "de", now: later(1)); check(st.reviewCount, 3, "planned once"); check(st.due(day).count, 0, "not today"); st.saveReviews(); st = Store(dir)
check(st.due(later(1)).map(\.word.name), ["r", "s"], "due tomorrow"); check(st.due(later(9)).count, 3, "stays due"); check(st.dueCount(on: later(2)), 1, "due on")
st.reviewed(w("r"), "en", mistakes: 0, hasPeeked: false, now: later(1)); check(st.dueCount(on: later(3)), 1, "two days later"); st.reviewed(w("r"), "en", mistakes: 1, hasPeeked: false, now: later(1)); check(st.dueCount(on: later(3)), 1, "a slip"); st.reviewed(w("r"), "en", mistakes: 0, hasPeeked: true, now: later(1)); check(st.dueCount(on: later(2)), 2, "peeked")
for _ in 0..<7 { st.reviewed(w("s"), "en", mistakes: 0, hasPeeked: false, now: later(1)) }; check(st.knownCount, 1, "known"); st.saveReviews(); st = Store(dir); check(st.knownCount, 1, "known is kept"); check(st.due(later(999)).count, 2, "known is not due"); st.reviewed(w("s"), "en", mistakes: 2, hasPeeked: false, now: later(1)); check(st.knownCount, 0, "forgotten"); check(HideMode.listen.hides("e"), true, "listen")
if CommandLine.arguments.count > 2 {
    // Records written by the Windows version.
    let other = Store(URL(fileURLWithPath: CommandLine.arguments[2]))
    check(other.get("book", ""), "cet4", "windows settings"); check(other.errors.first?.word.name, "cancel", "windows errors"); check(other.isDone("cet4", 0), true, "windows chapters"); check(other.days.count, 1, "windows days")
}

// MARK: Sound
let mix = Mix(); var out = [Float](repeating: 0, count: 441)
func loud(_ blocks: Int) -> Float { var p: Float = 0; for _ in 0..<blocks { mix.fill(&out, 441); p = max(p, out.map { abs($0) }.max()!) }; return p }
let sounds = URL(fileURLWithPath: CommandLine.arguments[1]).deletingLastPathComponent().appendingPathComponent("sounds")
let files = try FileManager.default.contentsOfDirectory(at: sounds, includingPropertiesForKeys: nil)
check(files.count, 16, "sounds")
for f in files { let s = Mix.samples(try Data(contentsOf: f)); mix.play(s, volume: 0.6); check(loud(s.count / 441 + 1) > 0.02, true, "loud " + f.lastPathComponent); check(mix.isActive, false, "ends " + f.lastPathComponent) }
for k in ["rain", "wind", "waves"] { mix.setAmbient(k, volume: 0.4); _ = loud(300); let p = loud(900); check(p > 0.02 && p < 0.9, true, "ambient \(k) \(p)"); mix.setAmbient("", volume: 0); _ = loud(500); check(mix.isActive, false, "ambient ends") }
mix.setAmbient("rain", volume: 0.4); print("10 s of rain take \(ms { _ = loud(1000) }) ms")

// MARK: The flow of the app
final class Fake: Sounds {
    var log: [String] = []
    func play(_ name: String, volume: Double) { if name.hasPrefix("_") { log.append(name) } }
    func ambient(_ kind: String, volume: Double) { log.append("ambient:" + kind) }
    func prepare(_ word: Word, _ language: String, british: Bool) { log.append("prepare:" + word.name) }
    func say(_ word: Word, _ language: String, british: Bool, volume: Double, isSentence: Bool) { log.append("say:" + word.name) }
    func stopSaying() {}
    var onSilent: () -> Void = {}
}
let folder = dir.appendingPathComponent("flow"), fake = Fake(); let model = Model(pack: pack, store: Store(folder), sounds: fake)
func rest(_ s: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: s)) }
func type(_ s: String) { for c in s { model.type(c) } }
func typeChapter() { for x in model.session.words[model.session.index...] { type(x.name); rest(0.16) } }
check(model.book.id, "cet4", "start"); check(model.phonetic, "/'kænsl/", "phonetic")
type("cx"); check(model.isWrong, true, "is wrong"); type("zz"); check(model.session.wrongKeys, 1, "keys after a mistake do not count"); rest(0.27); check(model.session.position, 0, "word starts over"); check(model.isWrong, false, "wrong ends")
type("cancelexp"); check(model.session.index, 0, "word still in view"); rest(0.17); check(model.session.index, 1, "next"); check(model.session.position, 3, "typed ahead")
check(fake.log, ["say:cancel", "_wrong", "_right", "say:explosive", "prepare:numerous"], "sounds")
model.toggleDictation(); check(model.hiding, .all, "dictation"); check(model.isExampleHidden, true, "example hidden"); model.peek(true); check(model.isExampleHidden, false, "peek"); model.peek(false); model.toggleDictation(); check(model.hiding, HideMode.none, "dictation off")
model.toggleStar(); check(model.isStarred, true, "starred"); model.show(.gallery); type("abc"); check(model.session.position, 3, "covered"); check(model.escape(), true, "leave page"); check(model.escape(), false, "nothing to leave")
model.move(-1); model.move(1); typeChapter(); check(model.isResultShown, true, "result"); check(model.missed, ["cancel"], "missed"); check(model.store.done["cet4\t0"]?.times, 1, "finished"); check(model.store.on(Date()).words, 20, "day words")
model.goOn(); check(model.chapter, 1, "next chapter"); check(model.isResultShown, false, "result closed"); model.toggleZen(); check(model.isZen, true, "zen"); typeChapter(); check(model.chapter, 2, "zen goes on"); check(model.isResultShown, false, "no result in zen"); _ = model.escape(); check(model.isZen, false, "zen left")
type(model.session.words[0].name); rest(0.16); model.save(); let again = Model(pack: pack, store: Store(folder), sounds: Fake()); check(again.chapter, 2, "resume chapter"); check(again.session.index, 1, "resume word")
model.open(.errors); check(model.title, "错题本", "notebook"); check(model.hasNext, true, "more errors"); type("cancel"); rest(0.16); check(model.store.errors.count, 0, "learned"); check(model.isResultShown, true, "notebook done"); check(model.hasNext, false, "no more"); model.again(); check(model.page, .gallery, "nothing to repeat")
model.open(pack.find("article:fox")!, 0); check(model.isArticle, true, "article"); type("One x"); rest(0.14); check(model.session.position, 4, "article waits"); check(model.isResultShown, false, "article runs")
let volumes = pack.books.first { $0.group != nil }!; model.open(volumes, volumes.chapterCount - 1); check(model.hasNext, true, "next volume"); model.goOn(); check(model.book === volumes.group!.volumes[1], true, "opened volume")
// Listening: the first key only asks for the voice, and the meaning comes once the word is typed or cannot be heard.
model.open(pack.find("cet4")!, 0); fake.log = []; model.set("hide", HideMode.listen.rawValue); type("c"); check(model.session.position, 0, "first key only starts"); check(fake.log.first, "say:cancel", "says it"); check(model.isSecret, true, "secret")
type("cancel"); check(model.isSecret, false, "told when typed"); rest(0.93); check(model.session.index, 1, "listening goes on"); check(model.isSecret, true, "secret again"); fake.onSilent(); check(model.isSecret, false, "silent word"); check(model.hintText, "这个词没有发音，看释义写", "silent hint"); model.toggleListening(); check(model.hiding, HideMode.none, "listening off")
type("explosive"); rest(0.17); check(model.session.index, 2, "typing again")
// Review: planned words are due tomorrow, so the clock is turned back in the file.
model.save(); let rf = folder.appendingPathComponent("review.tsv"), planned = (try! String(contentsOf: rf, encoding: .utf8)).pieces("\n").filter { $0 != "" }; check(planned.count > 40, true, "planned \(planned.count)"); check(planned.contains { $0.contains("article") && $0.contains("One ") }, false, "no sentences")
try! planned.prefix(3).map { "2020-01-01" + $0.dropFirst(10) }.joined(separator: "\n").write(to: rf, atomically: true, encoding: .utf8)
let r = Model(pack: pack, store: Store(folder), sounds: Fake()); check(r.dueCount, 3, "due"); check(r.hintText.contains("3 个词该复习"), true, "due hint"); r.startReview(); check(r.title, "每日复习", "review"); check(r.hiding, .all, "review hides"); r.toggleDictation(); check(r.hiding, .all, "review stays hidden")
r.peek(true); r.peek(false); for w in r.session.words { for c in w.name { r.type(c) }; rest(0.43) }; check(r.isResultShown, true, "review done"); check(r.hasNext, false, "nothing due"); r.save()
check((try! String(contentsOf: rf, encoding: .utf8)).pieces("\n").filter { $0 != "" }.map { $0.pieces("\t")[1] }, ["0", "1", "1"], "peeked starts over"); r.goOn(); check(r.notebook == nil && r.book.id == "cet4" && r.session.index == 2, true, "back in the book"); check(r.isResultShown, false, "result closed after review")
r.startReview(); check(r.page, .notes, "nothing to review")
try? FileManager.default.removeItem(at: dir)
print("\(n) checks, " + (failed ? "FAILED" : "ok")); exit(failed ? 1 : 0)
