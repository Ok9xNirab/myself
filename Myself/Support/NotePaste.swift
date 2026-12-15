#if os(macOS)
import AppKit

/// Turns what's pasted from elsewhere into the editor's markdown: a web page's HTML (tables, headings, lists, bold,
/// italic, code and links, as Bear keeps them) or, without HTML, plain text whose tab-separated lines are a table.
enum NotePaste {
    /// The pasteboard's HTML as markdown, when it has HTML with structure worth keeping; nil otherwise.
    static func markdown(fromHTMLIn pasteboard: NSPasteboard) -> String? {
        guard let data = pasteboard.data(forType: .html), data.count < 2_000_000,
              let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) else { return nil }
        let lower = html.lowercased()
        let structured = ["<table", "<li", "<h1", "<h2", "<h3", "<strong", "<b>", "<b ", "<em", "<i>", "<a "].contains { lower.contains($0) }
        guard structured else { return nil }
        return markdown(fromHTML: html)
    }

    static func markdown(fromHTML html: String) -> String? {
        guard let data = html.data(using: .utf8),
              let text = try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.html,
                                                                        .characterEncoding: String.Encoding.utf8.rawValue],
                                                 documentAttributes: nil),
              text.length > 0 else { return nil }
        return markdown(from: text)
    }

    /// Markdown for rich text: one line per paragraph, table cells gathered into GFM tables.
    static func markdown(from text: NSAttributedString) -> String? {
        let ns = text.string as NSString
        let body = bodySize(text)
        var lines: [String] = []
        var code: [String] = []
        var table: (id: ObjectIdentifier, cells: [Int: [Int: String]])?

        func flushTable() {
            guard let current = table else { return }
            table = nil
            let width = (current.cells.values.compactMap { $0.keys.max() }.max() ?? 0) + 1
            let rows = current.cells.keys.sorted().map { r in (0..<width).map { current.cells[r]?[$0] ?? "" } }
            if let markdown = tableMarkdown(rows) { lines.append(markdown) }
        }
        func flushCode() {
            guard !code.isEmpty else { return }
            lines.append((["```"] + code + ["```"]).joined(separator: "\n"))
            code = []
        }

        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: [.byParagraphs, .substringNotRequired]) { _, range, _, _ in
            let style = range.length > 0 ? text.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle
                : (range.location < text.length ? text.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle : nil)
            if let cell = style?.textBlocks.last as? NSTextTableBlock {
                flushCode()
                let id = ObjectIdentifier(cell.table)
                if table?.id != id {
                    flushTable()
                    table = (id, [:])
                }
                // A header cell is bold already.
                let content = inline(text, range, cell: true, plainBold: cell.startingRow == 0)
                let previous = table?.cells[cell.startingRow]?[cell.startingColumn]
                table?.cells[cell.startingRow, default: [:]][cell.startingColumn] = [previous, content].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
                return
            }
            flushTable()
            let raw = ns.substring(with: range)
            if range.length > 0, isMonospaced(text, range) {
                code.append(raw)
                return
            }
            flushCode()
            guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

            if let lists = style?.textLists, let list = lists.last {
                // HTML import writes the marker into the text ("\t•\t", "\t1.\t").
                var content = inline(text, range)
                if let marker = content.range(of: #"^\t*[^\t]{0,8}\t"#, options: .regularExpression) { content.removeSubrange(marker) }
                let ordered = list.markerFormat.rawValue.contains("decimal")
                lines.append(String(repeating: "    ", count: max(0, lists.count - 1)) + (ordered ? "1. " : "- ") + content.trimmingCharacters(in: .whitespaces))
                return
            }
            if let level = headingLevel(text, range, body: body) {
                lines.append(String(repeating: "#", count: level) + " " + inline(text, range, plainBold: true).trimmingCharacters(in: .whitespaces))
                return
            }
            lines.append(inline(text, range).trimmingCharacters(in: .whitespaces))
        }
        flushTable()
        flushCode()
        let result = lines.joined(separator: "\n").trimmingCharacters(in: .newlines)
        return result.isEmpty ? nil : result
    }

    /// Runs of two or more lines with the same number (two or more) of tab-separated cells become tables; a line that
    /// starts with a tab is nesting, not a row.
    static func tablesFromTabs(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        var out: [String] = []
        var run: [[String]] = []
        func flush() {
            if run.count >= 2, let table = tableMarkdown(run) {
                out.append(table)
            } else {
                out.append(contentsOf: run.map { $0.joined(separator: "\t") })
            }
            run = []
        }
        for line in lines {
            let cells = line.hasPrefix("\t") ? [] : line.components(separatedBy: "\t").map { $0.trimmingCharacters(in: .whitespaces) }
            if cells.count >= 2, run.isEmpty || run[0].count == cells.count {
                run.append(cells)
            } else {
                flush()
                if cells.count >= 2 { run.append(cells) } else { out.append(line) }
            }
        }
        flush()
        return out.joined(separator: "\n")
    }

    /// A GFM table with the first row as its header, column-padded.
    static func tableMarkdown(_ rows: [[String]]) -> String? {
        guard let header = rows.first, !header.isEmpty else { return nil }
        func line(_ cells: [String]) -> String {
            "| " + cells.map { $0.replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: " ") }.joined(separator: " | ") + " |"
        }
        let markdown = ([line(header), "| " + header.map { _ in "---" }.joined(separator: " | ") + " |"] + rows.dropFirst().map(line)).joined(separator: "\n")
        return NoteTable(markdown).markdown
    }

    // MARK: Runs

    private struct Style: Equatable {
        var bold = false, italic = false, mono = false
        var link: String?
    }

    /// A paragraph's text with its bold, italic, code and links as markdown.
    private static func inline(_ text: NSAttributedString, _ range: NSRange, cell: Bool = false, plainBold: Bool = false) -> String {
        var runs: [(String, Style)] = []
        text.enumerateAttributes(in: range) { attributes, run, _ in
            var string = (text.string as NSString).substring(with: run)
                .replacingOccurrences(of: "\u{FFFC}", with: "")
                .replacingOccurrences(of: "\u{00A0}", with: " ")
            if cell { string = string.replacingOccurrences(of: "\n", with: " ") }
            guard !string.isEmpty else { return }
            var style = Style()
            if let font = attributes[.font] as? NSFont {
                let traits = font.fontDescriptor.symbolicTraits
                style.bold = traits.contains(.bold) && !plainBold
                style.italic = traits.contains(.italic)
                style.mono = traits.contains(.monoSpace)
            }
            if let url = attributes[.link] as? URL { style.link = url.absoluteString }
            else if let url = attributes[.link] as? String { style.link = url }
            if let last = runs.last, last.1 == style {
                runs[runs.count - 1].0 += string
            } else {
                runs.append((string, style))
            }
        }
        return runs.map { string, style in
            let core = string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !core.isEmpty else { return string }
            let lead = String(string.prefix { $0.isWhitespace }), trail = String(string.reversed().prefix { $0.isWhitespace }.reversed())
            var out = core
            if style.mono { out = "`\(out)`" }
            else if style.bold && style.italic { out = "***\(out)***" }
            else if style.bold { out = "**\(out)**" }
            else if style.italic { out = "*\(out)*" }
            if let link = style.link, !link.isEmpty { out = "[\(out)](\(link))" }
            return lead + out + trail
        }.joined().trimmingCharacters(in: .newlines)
    }

    private static func isMonospaced(_ text: NSAttributedString, _ range: NSRange) -> Bool {
        var mono = true
        text.enumerateAttribute(.font, in: range) { value, run, stop in
            let string = (text.string as NSString).substring(with: run)
            guard !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            if !((value as? NSFont)?.fontDescriptor.symbolicTraits.contains(.monoSpace) ?? false) {
                mono = false
                stop.pointee = true
            }
        }
        return mono
    }

    /// The most used font size, by characters: the text size headings are compared with.
    private static func bodySize(_ text: NSAttributedString) -> CGFloat {
        var counts: [CGFloat: Int] = [:]
        text.enumerateAttribute(.font, in: NSRange(location: 0, length: text.length)) { value, run, _ in
            if let font = value as? NSFont { counts[font.pointSize, default: 0] += run.length }
        }
        return counts.max { $0.value < $1.value }?.key ?? 12
    }

    /// 1–3 for a paragraph set larger than the body (and bold, for the smallest), else nil.
    private static func headingLevel(_ text: NSAttributedString, _ range: NSRange, body: CGFloat) -> Int? {
        guard range.length > 0, range.length < 200, let font = text.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont else { return nil }
        let ratio = font.pointSize / max(body, 1)
        let bold = font.fontDescriptor.symbolicTraits.contains(.bold)
        if ratio >= 1.7 { return 1 }
        if ratio >= 1.35 { return 2 }
        if ratio >= 1.1, bold { return 3 }
        return nil
    }
}
#endif
