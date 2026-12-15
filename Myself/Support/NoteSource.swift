import Foundation

/// The note editor's text: a note's blocks written out as one markdown document and parsed back after every edit.
///
/// Each block is one line (code, math and tables span several): `# ` headings, `- ` bullets, `1. ` numbers,
/// `- [ ] ` checklist items, `+ ` toggles, `> ` quotes, fenced code, `$$` math, `|` tables, `---` dividers and
/// `![caption](myself-image:name)` images; anything else is a paragraph. Leading tabs are the nesting level. A line
/// break inside a block (⇧↩) is U+2028, which the text view treats as a line break within the paragraph, so a block
/// stays one paragraph. A paragraph that would read as another kind starts with `\`.
enum NoteSource {
    static let imageScheme = "myself-image"
    static let lineBreak = "\u{2028}"
    static let maxLevel = 6

    /// One block and where it sits in the text (UTF-16).
    struct Item: Equatable {
        var block: NoteBlock
        /// The block's lines, without the newline after the last.
        var range: NSRange
        /// The leading tabs (the nesting level).
        var tabs: Int
        /// The marker after the tabs ("# ", "- [ ] ", "```swift", "\"), empty for a plain paragraph.
        var marker: NSRange
        /// Where the block's text starts.
        var content: Int { NSMaxRange(marker) }
    }

    // MARK: Writing

    static func text(_ blocks: [NoteBlock]) -> String {
        let numbers = NoteBlock.listNumbers(blocks)
        return blocks.indices.map { line(blocks[$0], number: numbers[$0]) }.joined(separator: "\n")
    }

    static func line(_ block: NoteBlock, number: Int = 1) -> String {
        let tabs = String(repeating: "\t", count: min(block.level, maxLevel))
        let text = block.text.replacingOccurrences(of: "\n", with: lineBreak)
        switch block.kind {
        case .p: return tabs + (needsEscape(text) ? "\\" + text : text)
        case .h1: return tabs + "# " + text
        case .h2: return tabs + "## " + text
        case .h3: return tabs + "### " + text
        case .bullet: return tabs + "- " + text
        case .num: return tabs + "\(max(number, 1)). " + text
        case .todo: return tabs + (block.done == true ? "- [x] " : "- [ ] ") + text
        case .toggle: return tabs + "+ " + text
        case .quote: return tabs + "> " + text
        case .code:
            let lang: String = block.lang.map { $0 == CodeLanguage.plaintext ? "" : $0.rawValue } ?? ""
            let open: String = tabs + "```" + lang
            return [open, block.text, tabs + "```"].joined(separator: "\n")
        case .math: return tabs + "$$\n" + block.text + "\n" + tabs + "$$"
        case .table:
            let rows = block.text.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            return (rows.isEmpty ? ["|  |"] : rows).map { tabs + $0 }.joined(separator: "\n")
        case .image: return tabs + "![\(block.text.replacingOccurrences(of: "\n", with: " "))](\(imageScheme):\(block.image ?? ""))"
        case .hr: return tabs + "---"
        }
    }

    /// The line of markdown that starts a new block of `kind` (the slash menu and "Turn into").
    static func marker(for kind: NoteBlock.Kind, number: Int = 1) -> String {
        switch kind {
        case .p, .image, .code, .math, .table, .hr: ""
        case .h1: "# "
        case .h2: "## "
        case .h3: "### "
        case .bullet: "- "
        case .num: "\(number). "
        case .todo: "- [ ] "
        case .toggle: "+ "
        case .quote: "> "
        }
    }

    /// A paragraph whose text would read as another kind, or starts with a tab or `\`, is written with a `\` first.
    private static func needsEscape(_ text: String) -> Bool {
        guard let first = text.first else { return false }
        if first == "\t" || first == "\\" { return true }
        guard "#-*+>0123456789|$`!_".contains(first) else { return false }
        return classify(text as NSString, NSRange(location: 0, length: (text as NSString).length)).0 != .p
    }

    // MARK: Reading

    /// Parses the editor's text into blocks, reusing the IDs (and fold state) of `previous` where blocks match.
    static func parse(_ string: String, previous: [NoteBlock] = []) -> [Item] {
        let ns = string as NSString
        var lines: [NSRange] = []
        var start = 0
        let length = ns.length
        while start <= length {
            let found = ns.range(of: "\n", options: .literal, range: NSRange(location: start, length: length - start))
            let end = found.location == NSNotFound ? length : found.location
            lines.append(NSRange(location: start, length: end - start))
            start = end + 1
        }

        var items: [Item] = []
        var i = 0
        while i < lines.count {
            let lineRange = lines[i]
            let tabs = leadingTabs(ns, lineRange)
            let body = NSRange(location: lineRange.location + tabs, length: lineRange.length - tabs)
            let level = min(tabs, maxLevel)
            let first = body.length > 0 ? ns.character(at: body.location) : 0
            i += 1

            // Blocks that span lines.
            if first == 96, ns.substring(with: body).hasPrefix("```") {  // `
                let fence = ns.substring(with: NSRange(location: body.location + 3, length: body.length - 3))
                var bodyLines: [NSRange] = []
                var end = lineRange
                while i < lines.count {
                    let l = lines[i]
                    i += 1
                    end = l
                    if trimmedTabs(ns, l).hasPrefix("```") { break }
                    bodyLines.append(l)
                }
                var block = NoteBlock(.code, bodyLines.map { ns.substring(with: $0) }.joined(separator: "\n"), lang: CodeLanguage(fence: fence))
                block.indent = level
                items.append(Item(block: block, range: union(lineRange, end), tabs: tabs, marker: body))
                continue
            }
            if first == 36, trimmedTabs(ns, lineRange).trimmingCharacters(in: .whitespaces) == "$$" {  // $
                var bodyLines: [NSRange] = []
                var end = lineRange
                while i < lines.count {
                    let l = lines[i]
                    i += 1
                    end = l
                    if trimmedTabs(ns, l).trimmingCharacters(in: .whitespaces) == "$$" { break }
                    bodyLines.append(l)
                }
                var block = NoteBlock(.math, bodyLines.map { ns.substring(with: $0) }.joined(separator: "\n"))
                block.indent = level
                items.append(Item(block: block, range: union(lineRange, end), tabs: tabs, marker: body))
                continue
            }
            if first == 124 {  // |
                var end = lineRange
                var rows = [ns.substring(with: body)]
                while i < lines.count, trimmedTabs(ns, lines[i]).hasPrefix("|") {
                    end = lines[i]
                    rows.append(trimmedTabs(ns, lines[i]))
                    i += 1
                }
                var block = NoteBlock(.table, rows.joined(separator: "\n"))
                block.indent = level
                items.append(Item(block: block, range: union(lineRange, end), tabs: tabs, marker: NSRange(location: body.location, length: 0)))
                continue
            }

            let (kind, markerLength, extra) = classify(ns, body)
            let content = NSRange(location: body.location + markerLength, length: body.length - markerLength)
            var text = ns.substring(with: content)
            if ns.range(of: lineBreak, options: .literal, range: content).location != NSNotFound {
                text = text.replacingOccurrences(of: lineBreak, with: "\n", options: .literal)
            }
            var block = NoteBlock(kind, text)
            switch kind {
            case .todo: block.done = extra == "x"
            case .image:
                block.text = ns.substring(with: imageCaption(ns, NSRange(location: body.location + markerLength, length: body.length - markerLength)))
                block.image = extra.flatMap { $0.isEmpty ? nil : $0 }
            case .hr: block.text = ""
            default: break
            }
            block.indent = level
            items.append(Item(block: block, range: lineRange, tabs: tabs, marker: NSRange(location: body.location, length: markerLength)))
        }
        reuseIDs(&items, previous)
        return items
    }

    /// Built once: a regex literal is parsed again each time it's evaluated, and these run on every line on
    /// every keystroke.
    private enum Patterns {
        nonisolated(unsafe) static let todo = /[-*] \[([ xX])\](?: |$)/
        nonisolated(unsafe) static let number = /[0-9]{1,9}[.)][ ]/
        nonisolated(unsafe) static let image = /!\[(.*)\]\(myself-image:([^)\s]*)\)/
    }

    /// What a line (without its tabs) is: its kind, the length of its marker, and for a checklist item "x" or " ",
    /// for an image the file name (the text after the marker is then the caption).
    static func classify(_ ns: NSString, _ body: NSRange) -> (NoteBlock.Kind, Int, String?) {
        // Most lines are paragraphs: settle those from the first character without building a String.
        guard body.length > 0 else { return (.p, 0, nil) }
        switch ns.character(at: body.location) {
        case 35, 45, 42, 95, 43, 62, 48...57, 33, 92: break  // # - * _ + > 0-9 ! \
        default: return (.p, 0, nil)
        }
        let line = ns.substring(with: body)
        guard let first = line.first else { return (.p, 0, nil) }
        switch first {
        case "#":
            let hashes = line.prefix { $0 == "#" }.count
            guard hashes <= 6, line.dropFirst(hashes).first == " " else { break }
            return (hashes == 1 ? .h1 : hashes == 2 ? .h2 : .h3, hashes + 1, nil)
        case "-", "*", "_":
            if line.count >= 3, line.allSatisfy({ $0 == first || $0 == " " }), line.filter({ $0 == first }).count >= 3 {
                return (.hr, (line as NSString).length, nil)
            }
            guard first != "_", line.dropFirst().first == " " else { break }
            if let m = line.prefixMatch(of: Patterns.todo) {
                return (.todo, (String(m.0) as NSString).length, m.1 == " " ? " " : "x")
            }
            return (.bullet, 2, nil)
        case "+":
            if line.dropFirst().first == " " { return (.toggle, 2, nil) }
        case ">":
            return (.quote, line.hasPrefix("> ") ? 2 : 1, nil)
        case "0"..."9":
            if let m = line.prefixMatch(of: Patterns.number) { return (.num, (String(m.0) as NSString).length, nil) }
        case "!":
            if let m = line.wholeMatch(of: Patterns.image) {
                // The caption is the text between the brackets.
                return (.image, 2, String(m.2))
            }
        case "\\":
            let rest = String(line.dropFirst())
            if let next = rest.first, next == "\t" || next == "\\"
                || classify(rest as NSString, NSRange(location: 0, length: (rest as NSString).length)).0 != .p {
                return (.p, 1, nil)
            }
        default: break
        }
        return (.p, 0, nil)
    }

    /// Where an image line's caption sits: `content` is the line after its "![".
    static func imageCaption(_ ns: NSString, _ content: NSRange) -> NSRange {
        let close = ns.range(of: "](\(imageScheme):", options: [.backwards, .literal], range: content)
        guard close.location != NSNotFound else { return NSRange(location: content.location, length: 0) }
        return NSRange(location: content.location, length: close.location - content.location)
    }

    private static func leadingTabs(_ ns: NSString, _ range: NSRange) -> Int {
        var n = 0
        while n < range.length, ns.character(at: range.location + n) == 9 { n += 1 }
        return n
    }

    private static func trimmedTabs(_ ns: NSString, _ range: NSRange) -> String {
        let tabs = leadingTabs(ns, range)
        return ns.substring(with: NSRange(location: range.location + tabs, length: range.length - tabs))
    }

    private static func union(_ a: NSRange, _ b: NSRange) -> NSRange {
        NSRange(location: a.location, length: NSMaxRange(b) - a.location)
    }

    /// Gives the parsed blocks the IDs of the blocks they came from: unchanged blocks at the start and end keep theirs,
    /// and the edited ones between take the IDs of the old blocks in the same places.
    private static func reuseIDs(_ items: inout [Item], _ previous: [NoteBlock]) {
        guard !previous.isEmpty else { return }
        // Exact UTF-16 comparison: `==` on strings normalizes them first, which is slow for Bengali, and every
        // keystroke compares the whole note.
        func exactly(_ a: String, _ b: String) -> Bool { a.utf16.count == b.utf16.count && a.utf16.elementsEqual(b.utf16) }
        func same(_ a: NoteBlock, _ b: NoteBlock) -> Bool {
            a.kind == b.kind && a.level == b.level && (a.done ?? false) == (b.done ?? false) && a.image == b.image
                && (a.kind != .code || a.lang == b.lang) && exactly(a.text, b.text)
        }
        func take(_ i: Int, _ old: NoteBlock) {
            items[i].block.id = old.id
            if items[i].block.kind == .toggle, old.kind == .toggle { items[i].block.collapsed = old.collapsed }
        }
        /// An unchanged block is the previous value itself: its strings share storage, so comparing the note later
        /// (the editor, SwiftUI) is instant for it.
        func keep(_ i: Int, _ old: NoteBlock) { items[i].block = old }
        let n = items.count, m = previous.count
        var head = 0
        while head < min(n, m), same(items[head].block, previous[head]) { keep(head, previous[head]); head += 1 }
        var tail = 0
        while tail < min(n, m) - head, same(items[n - 1 - tail].block, previous[m - 1 - tail]) {
            keep(n - 1 - tail, previous[m - 1 - tail])
            tail += 1
        }
        // In the edited stretch, blocks pair up in order; when it grew or shrank, the extra blocks are new.
        let newCount = n - head - tail, oldCount = m - head - tail
        for k in 0..<min(newCount, oldCount) { take(head + k, previous[head + k]) }
    }
}
