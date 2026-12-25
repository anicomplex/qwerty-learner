import Foundation
#if canImport(Compression)
import Compression
#else
import CZlib // Only for the tests on Linux.
#endif

/// One entry of a dictionary, or one line of an article.
struct Word: Equatable {
    let line, name, us, uk, notation, exampleEn, exampleZh, exampleForm, exampleSource: String
    let trans: [String]

    init(_ line: String) {
        self.line = line
        let f = line.pieces("\t")
        func at(_ i: Int) -> String { i < f.count ? f[i] : "" }
        name = at(0)
        trans = at(1).pieces("\u{1f}").filter { !$0.isEmpty }
        us = at(2); uk = at(3); notation = at(4)
        exampleEn = at(5); exampleZh = at(6); exampleForm = at(7); exampleSource = at(8)
    }

    /// Tells a word in the notebooks: the same spelling can have several meanings.
    var key: String { name + "\t" + trans.joined(separator: "\u{1f}") }
}

extension String {
    /// Splits by an ASCII sign and keeps the empty parts. It works on bytes, because a Character may join the sign with what follows.
    func pieces(_ separator: Unicode.Scalar) -> [String] {
        utf8.split(separator: UInt8(separator.value), omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
    }
}

struct Section { let name: String; let start, end: Int }

final class Book: Identifiable {
    static let chapterLength = 20
    let index, count: Int
    let id, name, description, language, label: String
    let isArticle: Bool
    let sections: [Section]
    fileprivate(set) weak var group: BookGroup?

    fileprivate init(_ f: [String], group: BookGroup?) {
        index = Int(f[1])!; id = f[2]; name = f[3]; description = f[4]; count = Int(f[5])!; language = f[6]
        isArticle = f[7] == "article"; label = f[8]; self.group = group
        sections = f[9].pieces("\u{1e}").filter { !$0.isEmpty }.map { let p = $0.pieces("\u{1f}"); return Section(name: p[0], start: Int(p[1])!, end: Int(p[2])!) }
    }

    var chapterCount: Int { isArticle ? 1 : !sections.isEmpty ? sections.count : (count + Book.chapterLength - 1) / Book.chapterLength }

    func chapter(_ i: Int) -> Section {
        if isArticle { return Section(name: "", start: 0, end: count) }
        if !sections.isEmpty { return sections[i] }
        return Section(name: "第 \(i + 1) 章", start: i * Book.chapterLength, end: min((i + 1) * Book.chapterLength, count))
    }
}

/// Volumes that belong together.
final class BookGroup { let name, note: String; fileprivate(set) var volumes: [Book] = []; init(name: String, note: String) { self.name = name; self.note = note } }
enum ShelfItem { case book(Book), group(BookGroup) }
struct Shelf: Identifiable { let id: Int; let name, hint: String; var items: [ShelfItem] = [] }
struct Tab: Identifiable { let id: Int; let name: String; var shelves: [Shelf] = [] }

struct PackError: Error {}

/// Reads data/words.pack, which tools/pack.js writes.
final class Pack {
    private let data: Data
    private let blockCount, perBlock, bookCount: Int
    private var blocks: [Int: [String]] = [:]
    private var blockOrder: [Int] = []
    private(set) var tabs: [Tab] = []
    private(set) var books: [Book] = []
    private var groups: [BookGroup] = []
    private var byId: [String: Book] = [:]

    init(_ data: Data) throws {
        self.data = data
        func int(_ at: Int) -> Int { Pack.int(data, at) }
        guard data.count > 16, data.prefix(4) == Data("QP01".utf8) else { throw PackError() }
        blockCount = int(4); perBlock = int(8); bookCount = int(12)
        try readCatalog()
    }

    func find(_ id: String) -> Book? { byId[id] }

    private static func int(_ data: Data, _ at: Int) -> Int {
        (0..<4).reduce(0) { $0 | Int(data[data.startIndex + at + $1]) << (8 * $1) }
    }

    private func part(_ i: Int) throws -> [UInt8] {
        let at = 16 + i * 12, offset = Pack.int(data, at), length = Pack.int(data, at + 4), raw = Pack.int(data, at + 8)
        guard offset + length <= data.count else { throw PackError() }
        var result = [UInt8](repeating: 0, count: raw)
        let got = data.withUnsafeBytes { bytes -> Int in
            let source = bytes.bindMemory(to: UInt8.self).baseAddress! + offset
            #if canImport(Compression)
            // What this calls ZLIB is raw deflate, without a header.
            return compression_decode_buffer(&result, raw, source, length, nil, COMPRESSION_ZLIB)
            #else
            return Int(inflate_raw(&result, raw, source, length))
            #endif
        }
        guard got == raw else { throw PackError() }
        return result
    }

    private func readCatalog() throws {
        var group: BookGroup?
        for line in String(decoding: try part(blockCount + bookCount), as: UTF8.self).pieces("\n") {
            let f = line.pieces("\t")
            func add(_ item: ShelfItem) { tabs[tabs.count - 1].shelves[tabs[tabs.count - 1].shelves.count - 1].items.append(item) }
            switch f[0] {
            case "T": tabs.append(Tab(id: tabs.count, name: f[1]))
            case "S": tabs[tabs.count - 1].shelves.append(Shelf(id: tabs[tabs.count - 1].shelves.count, name: f[1], hint: f[2]))
            case "G": let g = BookGroup(name: f[1], note: f[2]); groups.append(g); group = g; add(.group(g))
            case "E": group = nil
            case "D":
                let b = Book(f, group: group)
                books.append(b); byId[b.id] = b
                if let group { group.volumes.append(b) } else { add(.book(b)) }
            default: break
            }
        }
    }

    private func entryNumbers(_ book: Book) throws -> [Int] {
        var numbers: [Int] = [], last = 0, value = 0, shift = 0
        numbers.reserveCapacity(book.count)
        for x in try part(blockCount + book.index) {
            value |= Int(x & 127) << shift; shift += 7
            if x >= 128 { continue }
            last += value & 1 == 0 ? value >> 1 : -((value + 1) >> 1)
            numbers.append(last); value = 0; shift = 0
        }
        return numbers
    }

    private func entry(_ number: Int) throws -> Word {
        let block = number / perBlock
        if blocks[block] == nil {
            // Text is ten times the size of the pack, so only some of it stays in memory.
            if blockOrder.count >= 24 { blocks[blockOrder.removeFirst()] = nil }
            blocks[block] = String(decoding: try part(block), as: UTF8.self).pieces("\n")
            blockOrder.append(block)
        }
        return Word(blocks[block]![number % perBlock])
    }

    func words(_ book: Book, _ chapter: Int) -> [Word] {
        let c = book.chapter(chapter)
        return (try? entryNumbers(book)[c.start..<c.end].map(entry)) ?? []
    }

    /// Books whose name, set or description has every part of the query. Names come first.
    func search(_ query: String) -> [Book] {
        let parts = query.lowercased().split(separator: " ").map(String.init)
        if parts.isEmpty { return [] }
        func name(_ b: Book) -> String { "\(b.name) \(b.group?.name ?? "") \(b.label)".lowercased() }
        func has(_ t: String) -> Bool { parts.allSatisfy { t.contains($0) } }
        let found = books.filter { has(name($0) + " " + $0.description.lowercased()) }
        return Array((found.filter { has(name($0)) } + found.filter { !has(name($0)) }).prefix(60))
    }
}
