import SwiftUI

/// The tabs on the left of a page.
private struct SideTabs: View {
    @Environment(\.theme) private var theme
    let names: [String]
    @Binding var selected: Int?
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(names.indices, id: \.self) { i in
                Button { selected = i } label: {
                    Text(names[i]).font(.system(size: 13)).foregroundColor(selected == i ? theme.accent : theme.text)
                        .padding(.horizontal, 12).padding(.vertical, 7).frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(selected == i ? theme.soft : Color.clear)).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            Spacer()
        }.frame(width: 150).padding(16)
    }
}

struct GalleryView: View {
    @EnvironmentObject private var model: Model
    @Environment(\.theme) private var theme
    @State private var tab: Int?
    @State private var opened: Book?
    @State private var query = ""
    @FocusState private var isSearching: Bool

    var body: some View {
        HStack(spacing: 0) {
            SideTabs(names: model.pack.tabs.map(\.name), selected: Binding(get: { trimmed == "" ? tab : nil }, set: { tab = $0; query = ""; opened = nil }))
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    if opened != nil { Button { opened = nil } label: { Label("词库", systemImage: "chevron.left") }.buttonStyle(.plain).foregroundColor(theme.sub) }
                    Spacer()
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass").foregroundColor(theme.sub)
                        TextField("搜索词库和文章", text: $query).textFieldStyle(.plain).focused($isSearching)
                    }.font(.system(size: 13)).padding(.horizontal, 10).padding(.vertical, 6).frame(width: 240)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(theme.card)).overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.line))
                }.padding(.trailing, 24).padding(.vertical, 12)
                ScrollView {
                    Group {
                        if let opened { BookView(book: opened) }
                        else if trimmed != "" { found }
                        else if let tab { shelves(model.pack.tabs[tab]) }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 24).padding(.bottom, 32)
                }.id("\(tab ?? -1) \(opened?.id ?? "") \(trimmed == "")")
            }
        }
        .foregroundColor(theme.text).background(theme.back)
        .onAppear { tab = model.pack.tabs.firstIndex { $0.shelves.contains { $0.items.contains(where: holdsCurrent) } }; isSearching = true }
        .onChange(of: query) { _ in opened = nil }
    }

    private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }
    private func holdsCurrent(_ item: ShelfItem) -> Bool {
        switch item { case .book(let b): return b === model.book; case .group(let g): return g.volumes.contains { $0 === model.book } }
    }
    private func pick(_ b: Book) { if b.isArticle || b.chapterCount == 1 { model.open(b, 0) } else { opened = b } }

    @ViewBuilder private var found: some View {
        let books = model.pack.search(trimmed)
        if books.isEmpty { Text("没有找到。换个短一点的词试试，比如“雅思”“七年级”。").foregroundColor(theme.sub).padding(.top, 12) }
        else { cards(books) }
    }

    private func cards(_ books: [Book]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 10)], spacing: 10) { ForEach(books) { b in BookCard(book: b) { pick(b) } } }
    }

    private func shelves(_ tab: Tab) -> some View {
        LazyVStack(alignment: .leading, spacing: 8) {
            ForEach(tab.shelves) { shelf in
                Text(shelf.name).font(.system(size: 16, weight: .semibold)).padding(.top, shelf.id == 0 ? 0 : 18)
                if shelf.hint != "" { Text(shelf.hint).font(.system(size: 12)).foregroundColor(theme.sub) }
                let books = shelf.items.compactMap { item -> Book? in if case .book(let b) = item { return b } else { return nil } }
                let groups = shelf.items.compactMap { item -> BookGroup? in if case .group(let g) = item { return g } else { return nil } }
                if !books.isEmpty { cards(books) }
                ForEach(groups.indices, id: \.self) { i in volumes(groups[i]) }
            }
        }
    }

    private func volumes(_ group: BookGroup) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(group.name).font(.system(size: 14))
                if group.note != "" { Text(group.note).font(.system(size: 12)).foregroundColor(theme.sub) }
            }.frame(width: 200, alignment: .leading)
            Flow {
                ForEach(group.volumes) { b in
                    Button { pick(b) } label: { Text(b.label).font(.system(size: 13)).padding(.horizontal, 12).padding(.vertical, 6) }
                        .buttonStyle(CardButton(isOn: b === model.book)).help("\(b.name)，\(b.count) 词")
                }
            }
        }.padding(.vertical, 3)
    }
}

private struct BookCard: View {
    @EnvironmentObject private var model: Model
    @Environment(\.theme) private var theme
    let book: Book
    let action: () -> Void
    var body: some View {
        let done = (0..<book.chapterCount).filter { model.store.isDone(book.id, $0) }.count
        let state = book.isArticle ? "\(book.count) 句" + (done > 0 ? "，打过" : "") : "\(book.count) 词" + (done > 0 ? "，已打 \(done) / \(book.chapterCount) 章" : "")
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Text(book.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                Text(book.description).font(.system(size: 12)).foregroundColor(theme.sub).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text(state).font(.system(size: 12)).foregroundColor(done > 0 ? theme.accent : theme.sub)
            }.padding(12).frame(maxWidth: .infinity, minHeight: 104, maxHeight: 104, alignment: .leading)
        }.buttonStyle(CardButton(isOn: book === model.book)).help(book.name + "\n" + book.description)
    }
}

private struct BookView: View {
    @EnvironmentObject private var model: Model
    @Environment(\.theme) private var theme
    let book: Book

    private func chapter(_ i: Int, isPlace: Bool) -> some View {
        let isDone = model.store.isDone(book.id, i), isNamed = !book.sections.isEmpty
        return Button { model.open(book, i) } label: {
            Text(isNamed ? book.chapter(i).name : "\(i + 1)").font(.system(size: 13)).foregroundColor(isDone ? theme.accent : theme.text)
                .padding(.horizontal, isNamed ? 12 : 0).frame(minWidth: 48, minHeight: 34)
        }.buttonStyle(CardButton(isOn: isPlace, isSoft: isDone)).help(tip(i))
    }

    private func tip(_ i: Int) -> String {
        guard let c = model.store.done["\(book.id)\t\(i)"] else { return "" }
        return "打过 \(c.times) 遍，最快 \(c.bestWpm) WPM，上次正确率 \(c.lastAccuracy)%"
    }

    var body: some View {
        let place = min(model.value("place." + book.id, 0), book.chapterCount - 1)
        VStack(alignment: .leading, spacing: 0) {
            Text(book.name).font(.system(size: 24, weight: .semibold))
            Text(book.description).font(.system(size: 14)).foregroundColor(theme.sub).padding(.top, 6)
            Button(place == 0 ? "从头开始" : "从“\(book.chapter(place).name)”继续") { model.open(book, place) }.buttonStyle(MainButton()).padding(.top, 18)
            Text("\(book.count) 词，\(book.chapterCount) 章").font(.system(size: 13)).foregroundColor(theme.sub).padding(.top, 26).padding(.bottom, 8)
            if book.sections.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 48), spacing: 6)], spacing: 6) { ForEach(0..<book.chapterCount, id: \.self) { chapter($0, isPlace: $0 == place) } }
            } else { Flow { ForEach(0..<book.chapterCount, id: \.self) { chapter($0, isPlace: $0 == place) } } }
        }
    }
}

struct NotesView: View {
    @EnvironmentObject private var model: Model
    @Environment(\.theme) private var theme
    @State private var tab: Int? = 0

    var body: some View {
        HStack(spacing: 0) {
            SideTabs(names: ["每日复习", "错题本", "生词本", "统计"], selected: $tab)
            ScrollView {
                Group { if tab == 0 { ReviewView() } else if tab == 3 { StatsView() } else { list(tab == 1 ? .errors : .stars) } }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 16).padding(.trailing, 24).padding(.bottom, 32)
            }.id(tab ?? 0).padding(.top, 1)
        }.foregroundColor(theme.text).background(theme.back)
    }

    @ViewBuilder private func list(_ which: Notebook) -> some View {
        let notes = which == .errors ? model.store.errors : model.store.stars
        if notes.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(which == .errors ? "还没有错题" : "还没有生词").font(.system(size: 18, weight: .semibold))
                Text(which == .errors ? "打错的词会自动记到这里。" : "练习时按 ⌘S，或者点右上角的星，把词收进来。").foregroundColor(theme.sub)
            }
        } else {
            LazyVStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 14) {
                    Button(notes.count > Book.chapterLength ? "练最近的 \(Book.chapterLength) 个" : "练这 \(notes.count) 个") { model.open(which) }.buttonStyle(MainButton())
                    Text(which == .errors ? "共 \(notes.count) 个。在这里练对了，次数减一，减到零就移出。" : "共 \(notes.count) 个").font(.system(size: 13)).foregroundColor(theme.sub)
                }.padding(.bottom, 14)
                ForEach(notes) { note in
                    HStack(spacing: 8) {
                        Text(note.word.name).font(.system(size: 16, weight: .semibold)).frame(width: 200, alignment: .leading)
                        Text(note.word.trans.joined(separator: "　")).font(.system(size: 13)).foregroundColor(theme.sub).frame(maxWidth: .infinity, alignment: .leading)
                        if which == .errors { Text("\(note.count) 次").font(.system(size: 13)).foregroundColor(theme.wrong) }
                        Button { model.forget(note, which) } label: { Image(systemName: "xmark").font(.system(size: 11)).foregroundColor(theme.sub).padding(8).contentShape(Rectangle()) }.buttonStyle(.plain).help("移出")
                    }.padding(.vertical, 7)
                    theme.line.frame(height: 1)
                }
            }
        }
    }
}

private struct ReviewView: View {
    @EnvironmentObject private var model: Model
    @Environment(\.theme) private var theme

    private func day(_ i: Int) -> some View {
        let date = Calendar.current.date(byAdding: .day, value: i, to: Date())!, n = model.store.dueCount(on: date)
        let c = Calendar.current.dateComponents([.month, .day], from: date)
        return VStack(alignment: .leading, spacing: 2) {
            Text("\(n)").font(.system(size: 22, weight: .semibold, design: .rounded)).foregroundColor(n > 0 ? theme.accent : theme.sub)
            Text(i == 1 ? "明天" : i == 2 ? "后天" : "\(c.month ?? 0) 月 \(c.day ?? 0) 日").font(.system(size: 12)).foregroundColor(theme.sub)
        }.frame(width: 74, alignment: .leading)
    }

    var body: some View {
        let store = model.store, due = store.due(Date()).count, all = store.reviewCount
        VStack(alignment: .leading, spacing: 0) {
            Text(due > 0 ? "今天有 \(due) 个词该复习" : all == 0 ? "还没有要复习的词" : "今天没有要复习的词").font(.system(size: 24, weight: .semibold))
            Text(all == 0 ? "打过的词会自动排进来，第二天开始复习。" : "看释义写单词。记住了就隔更久再来：第 1、2、4、7、15、30、60 天。偷看或者错两次以上，从头开始。").font(.system(size: 14)).foregroundColor(theme.sub).padding(.top, 6)
            if due > 0 { Button(due > Book.chapterLength ? "先复习 \(Book.chapterLength) 个" : "开始复习") { model.open(.review) }.buttonStyle(MainButton()).padding(.top, 18) }
            if all > 0 {
                Text("接下来七天").font(.system(size: 16, weight: .semibold)).padding(.top, 32).padding(.bottom, 12)
                Flow(spacing: 0) { ForEach(1..<8, id: \.self) { day($0) } }
                Text("一共排了 \(all) 个词，\(store.knownCount) 个已经记牢。").font(.system(size: 13)).foregroundColor(theme.sub).padding(.top, 28)
            }
        }
    }
}

private struct StatsView: View {
    @EnvironmentObject private var model: Model
    @Environment(\.theme) private var theme
    private struct Day: Identifiable { let id: Int; let date: Date; let stats: DayStats }

    private var weeks: [[Day]] {
        let calendar = Calendar(identifier: .gregorian), today = calendar.startOfDay(for: Date())
        let last = 26 * 7 + (calendar.component(.weekday, from: today) + 5) % 7
        let days = (0...last).map { i -> Day in let d = calendar.date(byAdding: .day, value: i - last, to: today)!; return Day(id: i, date: d, stats: model.store.on(d)) }
        return stride(from: 0, to: days.count, by: 7).map { Array(days[$0..<min($0 + 7, days.count)]) }
    }

    private func number(_ value: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 30, weight: .semibold, design: .rounded)).foregroundColor(theme.accent)
            Text(name).font(.system(size: 12)).foregroundColor(theme.sub)
        }.frame(width: 118, alignment: .leading)
    }

    private func cell(_ d: Day) -> some View {
        let isUsed = d.stats.rightKeys > 0, w = d.stats.words
        let c = Calendar.current.dateComponents([.month, .day], from: d.date)
        return RoundedRectangle(cornerRadius: 3).fill(isUsed ? theme.accent.opacity(w < 20 ? 0.35 : w < 60 ? 0.6 : w < 120 ? 0.8 : 1) : theme.line)
            .frame(width: 13, height: 13).help("\(c.month ?? 0) 月 \(c.day ?? 0) 日，\(w) 词")
    }

    var body: some View {
        let store = model.store, today = store.on(Date()), all = store.days.values
        let right = all.reduce(0) { $0 + $1.rightKeys }, keys = right + all.reduce(0) { $0 + $1.wrongKeys }, words = all.reduce(0) { $0 + $1.words }
        VStack(alignment: .leading, spacing: 0) {
            Flow(spacing: 14) {
                number("\(today.words)", "今天的词"); number("\(today.ms / 60000)", "今天的分钟"); number("\(store.streak(Date()))", "连续天数")
                number(words.formatted(), "一共的词"); number(keys == 0 ? "-" : "\(right * 100 / keys)%", "总正确率")
            }
            Text("最近半年").font(.system(size: 16, weight: .semibold)).padding(.top, 28).padding(.bottom, 10)
            HStack(alignment: .top, spacing: 4) {
                ForEach(weeks.indices, id: \.self) { i in VStack(spacing: 4) { ForEach(weeks[i]) { cell($0) } } }
            }
        }
    }
}
