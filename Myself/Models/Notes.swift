import SwiftUI

/// A Notes category ("Notebook" in the design). Synced as `notecats/<id>.json`.
struct NoteCategory: Identifiable, Hashable, Codable, SyncRecord {
    static let folder = "notecats"

    let id: ID
    var name: String
    var hex: UInt32
    var sortOrder = 0
    var updatedAt = Date.distantPast
    var color: Color { Color(hex: hex) }

    /// Colours handed out to new categories in turn, from the design's `NT_COLORS`.
    static let palette: [UInt32] = [0xAF52DE, 0x007AFF, 0xFF9500, 0x34C759, 0xFF2D55, 0x5AC8FA, 0xA2845E, 0x8E8E93]
}

/// What the notes list shows of a note. The store only replaces it when one of these changes, so typing in a note
/// doesn't redraw the list on every keystroke: the edit date is kept to the minute, the precision the list shows.
struct NoteSummary: Identifiable, Equatable {
    let id: ID
    var categoryID: ID
    var title: String
    var snippet: String
    var pinned: Bool
    var bookID: ID?
    var location: String?
    /// The notes this one links to with `[[label|id]]`, for link counts and "Mentioned in".
    var linkIDs: [ID]
    var createdAt: Date
    var editedAt: Date
    var icon: String?
    var iconColor: Int?
    var iconImage: String?
    var cover: String?
    var coverImage: String?
    /// What the list's badges show: math and code blocks, and the checklist's done / total.
    var hasMath: Bool
    var hasCode: Bool
    var todosDone: Int
    var todos: Int

    var displayTitle: String { title.isEmpty ? "Untitled" : title }

    init(_ note: Note) {
        cover = note.cover
        coverImage = note.coverImage
        var (math, code, done, todos) = (false, false, 0, 0)
        for block in note.blocks {
            switch block.kind {
            case .math: math = true
            case .code: code = true
            case .todo:
                todos += 1
                if block.done == true { done += 1 }
            default: break
            }
        }
        (hasMath, hasCode, todosDone, self.todos) = (math, code, done, todos)
        id = note.id
        categoryID = note.categoryID
        title = note.title
        snippet = note.snippet
        pinned = note.pinned
        bookID = note.bookID
        location = note.location
        linkIDs = note.linkIDs
        icon = note.icon
        iconColor = note.iconColor
        iconImage = note.iconImage
        createdAt = note.createdAt
        editedAt = Date(timeIntervalSinceReferenceDate: (note.editedAt.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }
}

/// A notes page: a title and a list of blocks. Synced as `notes/<id>.json`, one file per page.
struct Note: Identifiable, Equatable, Codable, SyncRecord {
    static let folder = "notes"

    var id = newID()
    var categoryID: ID
    var title = ""
    var pinned = false
    /// Reader mode: the note is shown rendered and can't be edited until it's turned off. Optional so notes saved
    /// before it existed still decode.
    var readerMode: Bool?
    /// The book a reading note belongs to. Reading notes have no category and show only on the Book Notes page.
    var bookID: ID?
    /// Where in the book a reading note is ("pp. 35–43").
    var location: String?
    var blocks: [NoteBlock] = [NoteBlock()]
    /// The page icon: an SF Symbol from `NoteIcon.symbols`, drawn on a gradient from `NoteIcon.colors`
    /// (`iconColor`), or an uploaded image (`iconImage`, a note image file name), which wins when both are set.
    /// All optional so notes saved before icons existed still decode.
    var icon: String?
    var iconColor: Int?
    var iconImage: String?
    /// The cover: a `CoverGradient` raw value, or an uploaded image (`coverImage`), which wins when both are set.
    var cover: String?
    var coverImage: String?
    var createdAt = Date.now
    /// Last change to the title or blocks; shown and sorted as "Date edited".
    var editedAt = Date.now
    /// Last change of any kind, including pinning and moving. Decides which copy wins in sync.
    var updatedAt = Date.now

    var displayTitle: String { title.isEmpty ? "Untitled" : title }

    var isReading: Bool { readerMode == true }

    /// Every note image file this note uses: its image blocks, icon and cover. An image file is kept while any
    /// note uses it.
    var imageNames: [String] { blocks.compactMap(\.image) + [iconImage, coverImage].compactMap { $0 } }

    var hasIcon: Bool { icon != nil || iconImage != nil }
    var hasCover: Bool { cover != nil || coverImage != nil }

    /// Title and block text, lowercased, for search.
    var searchText: String { (title + " " + blocks.map { NoteText.withoutLinkTargets($0.text) }.joined(separator: " ")).lowercased() }

    /// The notes this one links to, in order of first mention, worked out once per version of the note (the store
    /// reads this for every note on every edit). Code and math blocks don't hold links.
    var linkIDs: [ID] {
        if let hit = Self.linkCache[id], hit.updatedAt == updatedAt { return hit.ids }
        var ids: [ID] = []
        for block in blocks where block.kind.isText || block.kind == .table {
            for link in NoteMarkdown.linkIDs(block.text) where !ids.contains(link) { ids.append(link) }
        }
        Self.linkCache[id] = (updatedAt, ids)
        return ids
    }

    private static var linkCache: [ID: (updatedAt: Date, ids: [ID])] = [:]

    /// Second line of a list row: the first non-empty line of text, or what kind of content the page has.
    var snippet: String {
        if let block = blocks.first(where: { $0.kind.isText && !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }) {
            return NoteText.plain(block.text)
        }
        if blocks.contains(where: { $0.kind == .table }) { return "Table" }
        if blocks.contains(where: { $0.kind == .code }) { return "Code" }
        if blocks.contains(where: { $0.kind == .math }) { return "Equation" }
        if blocks.contains(where: { $0.kind == .image }) { return "Image" }
        return "No additional text"
    }

    var wordCount: Int { stats.words }
    var characterCount: Int { stats.characters }

    /// Word and character counts, worked out once per version of the note (the editor shows them twice and redraws
    /// on every keystroke).
    private var stats: (words: Int, characters: Int) {
        if let hit = Self.statsCache[id], hit.updatedAt == updatedAt { return (hit.words, hit.characters) }
        let text = title + " " + blocks.map { NoteText.withoutLinkTargets($0.kind == .table ? NoteTable($0.text).cells.joined(separator: " ") : $0.text) }.joined(separator: " ")
        let words = text.split { $0.isWhitespace || "$`*#=~\\{}()".contains($0) }.count
        let characters = (title + " " + blocks.map { NoteText.withoutLinkTargets($0.text) }.joined(separator: " ")).count
        Self.statsCache[id] = (updatedAt, words, characters)
        return (words, characters)
    }

    private static var statsCache: [ID: (updatedAt: Date, words: Int, characters: Int)] = [:]

    var hasBengali: Bool { NoteText.hasBengali(title) || blocks.contains { NoteText.hasBengali($0.text) } }
}

struct NoteBlock: Identifiable, Equatable, Codable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case p, h1, h2, h3, bullet, num, todo, toggle, quote, code, math, table, image, hr

        var id: Self { self }

        var title: String {
            switch self {
            case .p: "Text"
            case .h1: "Heading 1"
            case .h2: "Heading 2"
            case .h3: "Heading 3"
            case .bullet: "Bulleted list"
            case .num: "Numbered list"
            case .todo: "Checklist"
            case .toggle: "Toggle list"
            case .quote: "Quote"
            case .code: "Code block"
            case .math: "Math block"
            case .table: "Table"
            case .image: "Image"
            case .hr: "Divider"
            }
        }

        var systemImage: String {
            switch self {
            case .p: "text.alignleft"
            case .h1: "textformat.size.larger"
            case .h2: "textformat.size"
            case .h3: "textformat.size.smaller"
            case .bullet: "list.bullet"
            case .num: "list.number"
            case .todo: "checklist"
            case .toggle: "chevron.right.square"
            case .quote: "text.quote"
            case .code: "chevron.left.forwardslash.chevron.right"
            case .math: "sum"
            case .table: "tablecells"
            case .image: "photo"
            case .hr: "minus"
            }
        }

        /// The markdown that turns a text block into this kind, shown in the block menus.
        var markdown: String {
            switch self {
            case .p: ""
            case .h1: "#"
            case .h2: "##"
            case .h3: "###"
            case .bullet: "-"
            case .num: "1."
            case .todo: "[]"
            case .toggle: "+"
            case .quote: ">"
            case .code: "```"
            case .math: "$$"
            case .table: "|"
            case .image: ""
            case .hr: "---"
            }
        }

        /// Blocks edited as one line of inline markdown (everything but code, math, tables, images and dividers).
        var isText: Bool { self != .code && self != .math && self != .table && self != .image && self != .hr }
        /// Blocks with a text view that the arrow keys and Backspace can move the caret into.
        var hasCaret: Bool { self != .image && self != .hr }
        /// Kinds that Return continues onto the next block.
        var continues: Bool { self == .bullet || self == .num || self == .todo || self == .toggle }
        /// List items, which nest with `indent`.
        var isList: Bool { continues }
    }

    var id: ID
    var kind: Kind
    /// Nesting level (0 or nil = top level): a list item under another, or a block inside a toggle.
    var indent: Int?
    /// A toggle whose children (the blocks after it with a deeper `indent`) are folded away.
    var collapsed: Bool?
    /// The line of markdown, code or LaTeX; an image block's caption.
    var text: String
    var lang: CodeLanguage?
    var done: Bool?
    /// An image block's file name in the sync folder's `noteimages/`; nil until an image is chosen.
    var image: String?

    init(id: ID = newID(), _ kind: Kind = .p, _ text: String = "", lang: CodeLanguage? = nil, done: Bool? = nil) {
        self.id = id
        self.kind = kind
        self.text = text
        self.lang = lang ?? (kind == .code ? .python : nil)
        self.done = done ?? (kind == .todo ? false : nil)
    }

    var level: Int { max(0, indent ?? 0) }

    private enum CodingKeys: String, CodingKey { case id, kind, text, lang, done, image, indent, collapsed, toggle }

    /// A toggle is saved as a bullet with `toggle: true`, so versions from before toggles still read the note (they
    /// show it as a bullet) instead of failing on an unknown kind.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(ID.self, forKey: .id)
        let raw = try c.decode(String.self, forKey: .kind)
        kind = try c.decodeIfPresent(Bool.self, forKey: .toggle) == true ? .toggle : Kind(rawValue: raw) ?? .p
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        lang = try c.decodeIfPresent(CodeLanguage.self, forKey: .lang)
        done = try c.decodeIfPresent(Bool.self, forKey: .done)
        image = try c.decodeIfPresent(String.self, forKey: .image)
        indent = try c.decodeIfPresent(Int.self, forKey: .indent)
        collapsed = try c.decodeIfPresent(Bool.self, forKey: .collapsed)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(kind == .toggle ? Kind.bullet.rawValue : kind.rawValue, forKey: .kind)
        if kind == .toggle { try c.encode(true, forKey: .toggle) }
        try c.encode(text, forKey: .text)
        try c.encodeIfPresent(lang, forKey: .lang)
        try c.encodeIfPresent(done, forKey: .done)
        try c.encodeIfPresent(image, forKey: .image)
        if level > 0 { try c.encode(level, forKey: .indent) }
        if collapsed == true { try c.encode(true, forKey: .collapsed) }
    }
}

extension NoteBlock {
    /// The blocks as markdown, the reverse of `blocks(fromMarkdown:)`: list items of one kind on consecutive lines,
    /// other blocks separated by a blank line. An image block gives its caption.
    static func markdown(_ blocks: [NoteBlock]) -> String {
        var out = ""
        let numbers = listNumbers(blocks)
        for (i, block) in blocks.enumerated() {
            let number = numbers[i]
            let pad = String(repeating: "    ", count: block.level)
            let body = switch block.kind {
            case .p, .image: block.text
            case .h1: "# " + block.text
            case .h2: "## " + block.text
            case .h3: "### " + block.text
            case .bullet: "- " + block.text
            case .num: "\(number). " + block.text
            case .todo: "- [\(block.done == true ? "x" : " ")] " + block.text
            case .toggle: "- " + block.text
            case .quote: "> " + block.text
            case .code: "```\(block.lang == .plaintext ? "" : block.lang?.rawValue ?? "")\n\(block.text)\n```"
            case .math: "$$\n\(block.text)\n$$"
            case .table: block.text
            case .hr: "---"
            }
            let line = pad + body
            if i > 0 { out += block.kind.isList && (blocks[i - 1].kind.isList || block.level > 0) ? "\n" : "\n\n" }
            out += line
        }
        return out
    }

    /// Each numbered item's number: it counts up through the items at its level, and restarts after a block at a
    /// shallower level or of another kind at the same level. Other blocks get 0.
    static func listNumbers(_ blocks: [NoteBlock]) -> [Int] {
        var counters: [Int] = []  // by level
        return blocks.map { block in
            let level = block.level
            if counters.count > level + 1 { counters.removeLast(counters.count - level - 1) }
            while counters.count <= level { counters.append(0) }
            guard block.kind == .num else {
                counters[level] = 0
                return 0
            }
            counters[level] += 1
            return counters[level]
        }
    }

    /// Which blocks are folded away inside a collapsed toggle.
    static func hiddenByToggles(_ blocks: [NoteBlock]) -> [Bool] {
        var foldLevel: Int?  // the level of the collapsed toggle being skipped
        return blocks.map { block in
            if let level = foldLevel {
                if block.level > level { return true }
                foldLevel = nil
            }
            if block.kind == .toggle, block.collapsed == true { foldLevel = block.level }
            return false
        }
    }

    /// Splits pasted markdown into blocks: headings, lists, checklists, quotes, fenced code, `$$` math and dividers
    /// become their kinds, runs of `|` lines tables, other lines paragraphs. Blank lines only separate.
    /// A list item indented under another (a tab, or two or more spaces per level) nests.
    static func blocks(fromMarkdown markdown: String) -> [NoteBlock] {
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var blocks: [NoteBlock] = []
        var i = 0
        /// Lines up to (not including) the closing `fence`, which is skipped; or to the end if it never comes.
        func body(until fence: (String) -> Bool) -> String {
            var collected: [String] = []
            while i < lines.count, !fence(lines[i].trimmingCharacters(in: .whitespaces)) {
                collected.append(lines[i])
                i += 1
            }
            i += 1
            return collected.joined(separator: "\n")
        }
        /// Leading indentation widths seen on list lines, to turn spaces into levels.
        var stops: [Int] = []
        func level(_ raw: String) -> Int {
            var width = 0
            for ch in raw {
                if ch == "\t" { width += 4 } else if ch == " " { width += 1 } else { break }
            }
            guard width > 1 else {
                stops = []
                return 0
            }
            while let last = stops.last, last > width { stops.removeLast() }
            if stops.last != width { stops.append(width) }
            return min(stops.count, 6)
        }
        while i < lines.count {
            let raw = lines[i]
            let line = raw.trimmingCharacters(in: .whitespaces)
            i += 1
            if line.isEmpty { continue }
            let count = blocks.count
            defer {
                // List items keep their nesting; so does text under a nested item.
                if blocks.count == count + 1, blocks[count].kind.isList || blocks[count].kind == .p {
                    let depth = level(raw)
                    if depth > 0, count > 0, blocks[count - 1].kind.isList || blocks[count - 1].level > 0 {
                        blocks[count].indent = min(depth, blocks[count - 1].level + 1)
                    }
                } else if blocks.count > count {
                    stops = []
                }
            }
            if line.hasPrefix("```") {
                let lang = CodeLanguage(fence: String(line.dropFirst(3)))
                blocks.append(NoteBlock(.code, body { $0.hasPrefix("```") }, lang: lang))
            } else if line == "$$" {
                blocks.append(NoteBlock(.math, body { $0 == "$$" }))
            } else if line.count > 4, line.hasPrefix("$$"), line.hasSuffix("$$") {
                blocks.append(NoteBlock(.math, String(line.dropFirst(2).dropLast(2))))
            } else if line.hasPrefix("|") {
                var rows = [line]
                while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("|") {
                    rows.append(lines[i].trimmingCharacters(in: .whitespaces))
                    i += 1
                }
                blocks.append(NoteBlock(.table, rows.joined(separator: "\n")))
            } else if line.wholeMatch(of: /(-\s*){3,}|(\*\s*){3,}|(_\s*){3,}/) != nil {
                blocks.append(NoteBlock(.hr))
            } else if let m = line.wholeMatch(of: /(#{1,6})\s+(.*)/) {
                let kind: Kind = switch m.1.count { case 1: .h1; case 2: .h2; default: .h3 }
                blocks.append(NoteBlock(kind, String(m.2)))
            } else if let m = line.wholeMatch(of: /(?:[-*+]\s+)?\[([ xX])\]\s+(.*)/) {
                blocks.append(NoteBlock(.todo, String(m.2), done: m.1 != " "))
            } else if let m = line.wholeMatch(of: /[-*+]\s+(.*)/) {
                blocks.append(NoteBlock(.bullet, String(m.1)))
            } else if let m = line.wholeMatch(of: /[0-9]+[.)]\s+(.*)/) {
                blocks.append(NoteBlock(.num, String(m.1)))
            } else if line.hasPrefix(">") {
                let quote = line.dropFirst().trimmingCharacters(in: .whitespaces)
                if !quote.isEmpty { blocks.append(NoteBlock(.quote, quote)) }
            } else {
                blocks.append(NoteBlock(.p, line))
            }
        }
        return blocks
    }
}

/// A markdown (GFM) table: a header row, a `| --- | :-: |` row setting each column's alignment, then body rows.
/// A table block keeps its markdown in `text`; this parses it for display and rebuilds it after adding rows or columns.
struct NoteTable: Equatable {
    enum Alignment: Equatable { case leading, center, trailing }

    var header: [String]
    var alignments: [Alignment]
    var rows: [[String]]

    var columnCount: Int { alignments.count }
    /// Every cell's text, header first, for search and word counts.
    var cells: [String] { (header + rows.flatMap { $0 }).filter { !$0.isEmpty } }

    /// What a new table block starts with.
    static let template = "| Column 1 | Column 2 |\n| --- | --- |\n|  |  |"

    /// Parses lines of `|`-separated cells. Without an alignment row the first line is still the header. Short rows are
    /// padded and long ones widen the table, so every row has `columnCount` cells.
    init(_ markdown: String) {
        var lines = markdown.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let head = lines.isEmpty ? [] : Self.cells(lines.removeFirst())
        var aligns: [Alignment] = []
        if let first = lines.first, Self.isAlignmentRow(first) {
            aligns = Self.cells(lines.removeFirst()).map { cell in
                switch (cell.hasPrefix(":"), cell.hasSuffix(":")) {
                case (true, true): .center
                case (false, true): .trailing
                default: .leading
                }
            }
        }
        let body = lines.map(Self.cells)
        let count = max(1, ([head.count] + body.map(\.count)).max() ?? 1)
        func padded(_ row: [String]) -> [String] { row + Array(repeating: "", count: max(0, count - row.count)) }
        header = padded(head)
        alignments = Array((aligns + Array(repeating: .leading, count: count)).prefix(count))
        rows = body.map(padded)
    }

    /// The table as markdown, with each column padded to its widest cell so the source lines up.
    var markdown: String {
        let widths = (0..<columnCount).map { c in max(3, ([header] + rows).map { $0[c].count }.max() ?? 0) }
        func line(_ row: [String]) -> String {
            // Padded by characters: NSString's `padding(toLength:)` counts UTF-16 units and cut Bengali and emoji cells short.
            "| " + row.enumerated().map { c, cell in cell + String(repeating: " ", count: max(0, widths[c] - cell.count)) }.joined(separator: " | ") + " |"
        }
        let rule = alignments.enumerated().map { c, align -> String in
            let dashes = String(repeating: "-", count: widths[c] - (align == .leading ? 0 : align == .center ? 2 : 1))
            return switch align {
            case .leading: dashes
            case .center: ":" + dashes + ":"
            case .trailing: dashes + ":"
            }
        }
        return ([line(header), "| " + rule.joined(separator: " | ") + " |"] + rows.map(line)).joined(separator: "\n")
    }

    mutating func addRow() { rows.append(Array(repeating: "", count: columnCount)) }

    mutating func addColumn() {
        header.append("Column \(columnCount + 1)")
        alignments.append(.leading)
        for i in rows.indices { rows[i].append("") }
    }

    /// A cell's inline markdown for display, with escaped pipes (`\|`) unescaped.
    static func display(_ cell: String) -> String { cell.replacingOccurrences(of: "\\|", with: "|") }

    /// A row's cells, trimmed and still escaped. Pipes split cells unless escaped (`\|`) or inside backticks; the
    /// outer pipes are optional.
    nonisolated static func cells(_ line: String) -> [String] {
        var cells: [String] = []
        var cell = ""
        var code = false
        var escaped = false
        /// Inside a `[[label|id]]` note link, whose pipe doesn't split the cell.
        var link = false
        for ch in line {
            if escaped {
                cell.append("\\")
                cell.append(ch)
                escaped = false
            } else if ch == "\\" {
                escaped = true
            } else if ch == "`" {
                code.toggle()
                cell.append(ch)
            } else if ch == "|", !code, !link {
                cells.append(cell.trimmingCharacters(in: .whitespaces))
                cell = ""
            } else {
                cell.append(ch)
                if cell.hasSuffix("[[") { link = true } else if cell.hasSuffix("]]") { link = false }
            }
        }
        if escaped { cell.append("\\") }
        cells.append(cell.trimmingCharacters(in: .whitespaces))
        if line.hasPrefix("|") { cells.removeFirst() }
        if line.hasSuffix("|"), cells.last == "" { cells.removeLast() }
        return cells
    }

    /// The `| --- | :-: | --: |` line under the header.
    static func isAlignmentRow(_ line: String) -> Bool {
        let cells = cells(line)
        return !cells.isEmpty && cells.allSatisfy { $0.wholeMatch(of: NoteText.Patterns.rule) != nil }
    }
}

extension CodeLanguage {
    /// The language named after a markdown code fence (```js), plain text when it's missing or unknown.
    init(fence: String) {
        let name = fence.trimmingCharacters(in: .whitespaces).lowercased()
        let aliases: [String: CodeLanguage] = ["py": .python, "js": .javascript, "jsx": .javascript, "ts": .typescript, "tsx": .typescript,
                                               "c++": .cpp, "cc": .cpp, "sh": .bash, "shell": .bash, "zsh": .bash, "html": .xml,
                                               "golang": .go, "rs": .rust, "text": .plaintext, "txt": .plaintext]
        self = CodeLanguage(rawValue: name) ?? aliases[name] ?? .plaintext
    }
}

enum CodeLanguage: String, Codable, CaseIterable, Identifiable {
    case python, javascript, typescript, cpp, c, java, go, rust, sql, bash, json, xml, css, plaintext

    var id: Self { self }

    var title: String {
        switch self {
        case .python: "Python"
        case .javascript: "JavaScript"
        case .typescript: "TypeScript"
        case .cpp: "C++"
        case .c: "C"
        case .java: "Java"
        case .go: "Go"
        case .rust: "Rust"
        case .sql: "SQL"
        case .bash: "Shell"
        case .json: "JSON"
        case .xml: "HTML"
        case .css: "CSS"
        case .plaintext: "Plain text"
        }
    }
}

/// Plain-text helpers for inline note markdown.
enum NoteText {
    /// Built once: a regex literal is parsed again each time it's evaluated.
    enum Patterns {
        nonisolated(unsafe) static let noteLink = /\[\[([^\]|\n]+)\|[\w-]+\]\]/
        nonisolated(unsafe) static let link = /\[([^\]]+)\]\([^)]+\)/
        nonisolated(unsafe) static let command = /\\[a-zA-Z]+/
        nonisolated(unsafe) static let markers = /[*~=`$#>{}\\_^]/
        nonisolated(unsafe) static let spaces = /\s+/
        nonisolated(unsafe) static let rule = /:?-+:?/
    }

    static func hasBengali(_ s: String) -> Bool {
        s.unicodeScalars.contains { (0x0980...0x09FF).contains($0.value) }
    }

    /// Turns `[[label|id]]` note links into their labels, so the IDs don't count as words or match searches.
    static func withoutLinkTargets(_ s: String) -> String {
        guard NoteMarkdown.mayHaveLink(s) else { return s }
        return s.replacing(Patterns.noteLink) { String($0.1) }
    }

    /// Strips inline markdown and LaTeX commands, for list snippets and search excerpts.
    static func plain(_ s: String) -> String {
        withoutLinkTargets(s)
            .replacing(Patterns.link) { String($0.1) }
            .replacing(Patterns.command, with: " ")
            .replacing(Patterns.markers, with: "")
            .replacing(Patterns.spaces, with: " ")
            .trimmingCharacters(in: .whitespaces)
    }
}
