import SwiftUI

/// Reader mode: the whole note as one read-only text view, so a selection can run across blocks with the cursor,
/// as on a web page, and ⌘C copies it. Clicking an image opens it in the viewer.
enum NoteReaderText {
    /// Marks an image's attachment character with its file name, so a click can open it.
    static let imageKey = NSAttributedString.Key("MySelfNoteImage")

    /// Marks a heading's paragraph with its block's ID, so the side rail's outline can scroll to it.
    static let headingKey = NSAttributedString.Key("MySelfNoteHeading")

    /// Marks every block's text with its ID, so switching to and from the editor keeps the place. The whole block,
    /// not its first character: an attribute on one character splits it from its vowel sign into another run, and
    /// a two-part sign (কো) then draws scrambled.
    static let blockKey = NSAttributedString.Key("MySelfNoteBlock")

    /// The top of each block (headings included) in a laid-out text view, by block ID, in the container's coordinates.
    static func headingOffsets(_ layout: NSLayoutManager, _ container: NSTextContainer) -> [ID: CGFloat] {
        guard let storage = layout.textStorage, storage.length > 0 else { return [:] }
        var offsets: [ID: CGFloat] = [:]
        storage.enumerateAttribute(blockKey, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard let id = value as? ID, offsets[id] == nil else { return }
            let glyphs = layout.glyphRange(forCharacterRange: NSRange(location: range.location, length: 1), actualCharacterRange: nil)
            offsets[id] = layout.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil).minY
        }
        return offsets
    }

    /// A `[[label|id]]` link becomes a link to `myself-note:<id>`, so a click reaches the text view's delegate.
    private static let noteLinkScheme = "myself-note"

    static func noteLink(_ id: ID) -> URL? { URL(string: "\(noteLinkScheme):\(id)") }

    /// The note a link attribute points at.
    static func noteID(from link: Any?) -> ID? {
        guard let url = link as? URL, url.scheme == noteLinkScheme else { return nil }
        return url.absoluteString.replacingOccurrences(of: "\(noteLinkScheme):", with: "")
    }

    /// Builds the note for a text view `width` points wide. `imageURL` returns a downloaded image's file, and
    /// `isKnownNote` tells a note link from a broken one. Text blocks can't see the store from here. `absoluteDates`
    /// shows the edit date as a date rather than "3d ago" (for exports).
    static func build(_ note: Note, width: CGFloat, imageURL: (String) -> URL?, isKnownNote: (ID) -> Bool,
                      absoluteDates: Bool = false) -> NSAttributedString {
        let size = NoteTypeface.bodySize
        /// `inline`, with this note's link check.
        func inline(_ source: String, size: CGFloat, weight: PlatformFont.Weight, color: PlatformColor) -> NSMutableAttributedString {
            Self.inline(source, size: size, weight: weight, color: color, isKnownNote: isKnownNote)
        }
        let out = NSMutableAttributedString()

        func paragraph(_ text: NSAttributedString, _ style: NSParagraphStyle) {
            let line = NSMutableAttributedString(attributedString: text)
            line.append(NSAttributedString(string: "\n"))
            line.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: line.length))
            out.append(line)
        }

        func spacer(_ height: CGFloat) {
            let style = NSMutableParagraphStyle()
            style.minimumLineHeight = height
            style.maximumLineHeight = height
            out.append(NSAttributedString(string: "\n", attributes: [.font: PlatformFont.systemFont(ofSize: 1), .paragraphStyle: style]))
        }

        let title = NSAttributedString(string: note.displayTitle, attributes: [
            .font: NoteTypeface.platformFont(size: size * 2, weight: .bold), .foregroundColor: NoteInk.heading,
        ])
        paragraph(title, style(lineSpacing: NoteText.hasBengali(note.title) ? size * 0.4 : size * 0.1, after: 6))
        let place = note.location.map { "\($0) · " } ?? ""
        let meta = NSAttributedString(string: "\(place)Edited \(absoluteDates ? note.editedAt.formatted(date: .abbreviated, time: .shortened) : NoteDates.ago(note.editedAt, now: .now)) · \(note.wordCount) words", attributes: [
            .font: PlatformFont.systemFont(ofSize: 12), .foregroundColor: PlatformColor.tertiaryLabelCompat,
        ])
        paragraph(meta, style(lineSpacing: 0, after: 20))

        let numbers = NoteBlock.listNumbers(note.blocks)
        // Exports show what's folded inside toggles; reader mode keeps it folded, as the editor does.
        let folded = absoluteDates ? Array(repeating: false, count: note.blocks.count) : NoteBlock.hiddenByToggles(note.blocks)
        for (index, block) in note.blocks.enumerated() {
            if folded[index] { continue }
            let start = out.length
            defer {
                if out.length > start { out.addAttribute(blockKey, value: block.id, range: NSRange(location: start, length: out.length - start)) }
            }
            let number = numbers[index]
            let bengali = NoteText.hasBengali(block.text)
            /// Nesting: list items and the blocks inside a toggle move right by a level each.
            let nest = CGFloat(block.level) * NoteMetrics.indent
            switch block.kind {
            case .p, .quote:
                let spacing = NoteTypeface.lineSpacing(size: size, bengali: bengali)
                let color = block.kind == .quote ? NoteInk.quote : NoteInk.text
                var paragraphStyle = style(lineSpacing: spacing, after: 8, indent: nest, lineHeight: lineHeight(size))
                #if os(macOS)
                if block.kind == .quote {
                    paragraphStyle = style(lineSpacing: spacing, after: 0, lineHeight: lineHeight(size), block: quoteBlock(width - nest, nest: nest, spacing: spacing))
                }
                #else
                if block.kind == .quote { paragraphStyle = style(lineSpacing: spacing, after: 6, indent: 14 + nest, lineHeight: lineHeight(size)) }
                #endif
                paragraph(inline(block.text, size: size, weight: .regular, color: color), paragraphStyle)
                #if os(macOS)
                // Reader text sits at the top of its lines, with the line spacing under it, where the editor centres
                // it; the quote's text is centred beside its bar, so the half line it moves up is made up after it.
                if block.kind == .quote { spacer(NoteMetrics.text(.quote).after + (spacing / 2).rounded(.down)) }
                #endif
            case .h1, .h2, .h3:
                let metrics = NoteMetrics.text(block.kind)
                let (weight, before) = (metrics.weight, metrics.before)
                let textSize = metrics.size
                let heading = inline(block.text, size: textSize, weight: weight, color: NoteInk.heading)
                heading.addAttribute(headingKey, value: block.id, range: NSRange(location: 0, length: heading.length))
                let natural = lineHeight(textSize, weight: weight)
                paragraph(heading,
                          style(lineSpacing: max(0, metrics.line - natural), before: before, after: metrics.after + 2, indent: nest, lineHeight: natural))
            case .bullet, .num, .todo, .toggle:
                let done = block.kind == .todo && block.done == true
                let markerFont = PlatformFont.systemFont(ofSize: size)
                let line: NSMutableAttributedString
                // Laid out like the editor: a bullet centred in 18 pt, a number right-aligned in 22 pt (wider when the
                // number needs it, so "10." can't overrun the text's tab stop and wrap), then 6 pt before the text.
                var marker: NSTextTab?
                var indent: CGFloat = NoteMetrics.marker
                if block.kind == .toggle {
                    let arrow = NSMutableAttributedString(string: block.collapsed == true ? "\u{25B8}" : "\u{25BE}", attributes: [
                        .font: PlatformFont.systemFont(ofSize: size * 0.85), .foregroundColor: PlatformColor.secondaryLabelCompat,
                    ])
                    marker = NSTextTab(textAlignment: .center, location: 9)
                    line = NSMutableAttributedString(string: "\t", attributes: [.font: markerFont])
                    line.append(arrow)
                    line.append(NSAttributedString(string: "\t", attributes: [.font: markerFont]))
                } else if block.kind == .todo {
                    // The editor's checkbox, sized with the text and centred on its cap height.
                    let box = checkbox(done, side: checkboxSide(size))
                    let attachment = NSTextAttachment()
                    attachment.image = box
                    attachment.bounds = CGRect(x: 0, y: ((markerFont.capHeight - box.size.height) / 2).rounded(), width: box.size.width, height: box.size.height)
                    line = NSMutableAttributedString(attachment: attachment)
                    line.append(NSAttributedString(string: "\t", attributes: [.font: markerFont]))
                } else if block.kind == .bullet {
                    marker = NSTextTab(textAlignment: .center, location: 9)
                    line = NSMutableAttributedString(string: ["\t•\t", "\t◦\t", "\t▪\t"][block.level % 3], attributes: [
                        .font: markerFont, .foregroundColor: PlatformColor.controlAccentCompat,
                    ])
                } else {
                    let digits = PlatformFont.monospacedDigitSystemFont(ofSize: size, weight: .regular)
                    let label = "\(number)."
                    let end = max(20, ceil((label as NSString).size(withAttributes: [.font: digits]).width))
                    marker = NSTextTab(textAlignment: .right, location: end)
                    indent = max(NoteMetrics.marker, end + 6)
                    line = NSMutableAttributedString(string: "\t\(label)\t", attributes: [
                        .font: digits, .foregroundColor: PlatformColor.secondaryLabelCompat,
                    ])
                }
                let text = inline(block.text, size: size, weight: .regular, color: done ? .tertiaryLabelCompat : NoteInk.text)
                if done {
                    text.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: NSRange(location: 0, length: text.length))
                }
                line.append(text)
                if let tab = marker { marker = NSTextTab(textAlignment: tab.alignment, location: tab.location + nest) }
                paragraph(line, style(lineSpacing: NoteTypeface.lineSpacing(size: size, bengali: bengali), after: 3, indent: indent + nest, tab: indent + nest,
                                      marker: marker, lineHeight: lineHeight(size), lead: nest))
            case .code:
                let code = NSMutableAttributedString(string: block.text.isEmpty ? " " : block.text, attributes: [
                    .font: NoteTypeface.platformFont(size: 12.5, monospaced: true), .foregroundColor: PlatformColor.labelCompat,
                ])
                for (range, token) in CodeHighlighter.tokens(block.text, block.lang ?? .plaintext) where NSMaxRange(range) <= code.length {
                    code.addAttribute(.foregroundColor, value: NoteColors.token(token), range: range)
                }
                #if os(macOS)
                // Paragraph spacing inside a block becomes padding, and a block paints its margins with its background,
                // so empty lines of a set height space the box out.
                spacer(8)
                paragraph(code, style(lineSpacing: 12.5 * 0.45, after: 0, block: codeBlock(width)))
                spacer(14)
                #else
                code.addAttribute(.backgroundColor, value: codeBackground, range: NSRange(location: 0, length: code.length))
                paragraph(code, style(lineSpacing: 12.5 * 0.45, before: 8, after: 14))
                #endif
            case .math:
                let math: NSAttributedString
                if let rendered = MathRenderer.render(block.text, fontSize: size * 1.25, display: true) {
                    math = attachment(tinted(rendered.image), descent: rendered.descent, maxWidth: width)
                } else {
                    math = NSAttributedString(string: block.text, attributes: [
                        .font: NoteTypeface.platformFont(size: 12.5, monospaced: true), .foregroundColor: PlatformColor.systemRed,
                    ])
                }
                paragraph(math, style(lineSpacing: 0, before: 8, after: 14, alignment: .center))
            case .table:
                let table = NoteTable(block.text)
                let cellSize = size * 0.93
                #if os(macOS)
                // Each cell is a paragraph in its own NSTextTableBlock. Column widths are set (the editor's picture uses
                // the same ones): AppKit's automatic table layout put a cell in the wrong column with Bengali text.
                let grid = tableGrid(table, width: width, drawsBorders: absoluteDates)
                let rows = [table.header] + table.rows
                let texts = rows.enumerated().map { r, row in
                    row.map { cell in
                        let text = inline(splitVowelsDecomposed(NoteTable.display(cell)), size: cellSize, weight: r == 0 ? .semibold : .regular, color: NoteInk.text)
                        if text.length == 0 { text.append(NSAttributedString(string: " ", attributes: [.font: PlatformFont.systemFont(ofSize: cellSize)])) }
                        return text
                    }
                }
                let widths = columnWidths(texts, available: width - 8, padding: tableCellPadding)
                spacer(8)
                for (r, row) in rows.enumerated() {
                    for (c, cell) in row.enumerated() {
                        paragraph(texts[r][c], style(lineSpacing: NoteTypeface.lineSpacing(size: cellSize, bengali: NoteText.hasBengali(cell)), after: 0,
                                                     lineHeight: lineHeight(cellSize), alignment: alignment(table.alignments[c]),
                                                     block: tableCell(grid, row: r, column: c, width: widths[c], drawsBorders: absoluteDates)))
                    }
                }
                spacer(14)
                #else
                // No text tables in UIKit: one tab-separated line per row, the header in bold.
                let stops = (1..<max(table.columnCount, 1)).map { NSTextTab(textAlignment: .natural, location: width / CGFloat(table.columnCount) * CGFloat($0)) }
                for (r, row) in ([table.header] + table.rows).enumerated() {
                    let line = NSMutableAttributedString()
                    for (c, cell) in row.enumerated() {
                        if c > 0 { line.append(NSAttributedString(string: "\t", attributes: [.font: PlatformFont.systemFont(ofSize: cellSize)])) }
                        line.append(inline(NoteTable.display(cell), size: cellSize, weight: r == 0 ? .semibold : .regular, color: NoteInk.text))
                    }
                    let paragraphStyle = style(lineSpacing: 0, before: r == 0 ? 8 : 0, after: r == table.rows.count ? 14 : 4) as! NSMutableParagraphStyle
                    paragraphStyle.tabStops = stops
                    paragraph(line, paragraphStyle)
                }
                #endif
            case .image:
                guard let name = block.image else { continue }
                let picture: NSMutableAttributedString
                if let url = imageURL(name), let preview = NoteImages.preview(at: url) {
                    #if os(macOS)
                    let image = NSImage(cgImage: preview, size: NSSize(width: preview.width / 2, height: preview.height / 2))
                    #else
                    let image = UIImage(cgImage: preview, scale: 2, orientation: .up)
                    #endif
                    picture = NSMutableAttributedString(attributedString: attachment(image, descent: 0, maxWidth: width))
                    picture.addAttribute(imageKey, value: name, range: NSRange(location: 0, length: picture.length))
                } else {
                    picture = NSMutableAttributedString(string: "Image not available yet", attributes: [
                        .font: PlatformFont.systemFont(ofSize: 12.5), .foregroundColor: PlatformColor.tertiaryLabelCompat,
                    ])
                }
                paragraph(picture, style(lineSpacing: 0, before: 8, after: block.text.isEmpty ? 14 : 4, alignment: .center))
                if !block.text.isEmpty {
                    let caption = NSAttributedString(string: block.text, attributes: [
                        .font: PlatformFont.systemFont(ofSize: 12.5), .foregroundColor: PlatformColor.secondaryLabelCompat,
                    ])
                    paragraph(caption, style(lineSpacing: 0, after: 14, alignment: .center))
                }
            case .hr:
                #if os(macOS)
                paragraph(NSAttributedString(string: "\u{200B}", attributes: [.font: PlatformFont.systemFont(ofSize: 4)]),
                          style(lineSpacing: 0, after: 0, block: dividerBlock(width)))
                #else
                paragraph(NSAttributedString(string: "⁂", attributes: [.foregroundColor: PlatformColor.tertiaryLabelCompat]),
                          style(lineSpacing: 0, before: 10, after: 10, alignment: .center))
                #endif
            }
        }
        return out
    }

    /// Inline markdown as attributed text, matching `NoteMarkdown.text`.
    private static func inline(_ source: String, size: CGFloat, weight: PlatformFont.Weight, color: PlatformColor, isKnownNote: (ID) -> Bool) -> NSMutableAttributedString {
        let out = NSMutableAttributedString()
        for run in NoteMarkdown.parse(source) {
            switch run {
            case let .text(string, style, link, note):
                let bold = style.contains(.bold) ? NoteTypeface.boldWeight(over: weight) : weight
                var attributes: [NSAttributedString.Key: Any] = [.foregroundColor: color]
                if style.contains(.code) {
                    attributes[.font] = NoteTypeface.platformFont(size: size * 0.86, weight: bold, monospaced: true)
                    attributes[.backgroundColor] = codeBackground
                    if color != PlatformColor.tertiaryLabelCompat { attributes[.foregroundColor] = NoteInk.code }
                } else {
                    attributes[.font] = NoteTypeface.platformFont(size: size, weight: bold, italic: style.contains(.italic))
                }
                if style.contains(.strike) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
                if style.contains(.highlight) { attributes[.backgroundColor] = NoteInk.highlight }
                if let link { attributes[.link] = link }
                if let note {
                    if isKnownNote(note) {
                        attributes[.link] = noteLink(note)
                    } else {
                        attributes[.foregroundColor] = PlatformColor.tertiaryLabelCompat
                        attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
                    }
                }
                out.append(NSAttributedString(string: string, attributes: attributes))
            case let .math(latex):
                if let rendered = MathRenderer.render(latex, fontSize: size * 1.08, display: false) {
                    out.append(attachment(tinted(rendered.image), descent: rendered.descent, maxWidth: .greatestFiniteMagnitude))
                } else {
                    out.append(NSAttributedString(string: latex, attributes: [
                        .font: NoteTypeface.platformFont(size: size * 0.86, monospaced: true), .foregroundColor: PlatformColor.systemRed,
                    ]))
                }
            }
        }
        return out
    }

    private static func style(lineSpacing: CGFloat, before: CGFloat = 0, after: CGFloat, indent: CGFloat = 0, tab: CGFloat? = nil, marker: NSTextTab? = nil,
                              lineHeight: CGFloat? = nil, alignment: NSTextAlignment = .natural, block: AnyObject? = nil, lead: CGFloat = 0) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        if let lineHeight {
            style.minimumLineHeight = lineHeight
            style.maximumLineHeight = lineHeight
        }
        style.lineSpacing = lineSpacing
        style.paragraphSpacingBefore = before
        #if os(macOS)
        style.paragraphSpacing = after  // after the last line's spacing, which `Coordinator` keeps but in text blocks
        #else
        // UIKit adds the line spacing after a paragraph's last line too, so it counts towards the gap.
        style.paragraphSpacing = max(0, after - lineSpacing)
        #endif
        style.alignment = alignment
        style.headIndent = indent
        // A list marker either sits on its own tab stop (the line starts with a tab) or 4 pt in.
        style.firstLineHeadIndent = tab == nil ? indent : marker == nil ? 4 + lead : 0
        if let tab { style.tabStops = (marker.map { [$0] } ?? []) + [NSTextTab(textAlignment: .natural, location: tab)] }
        #if os(macOS)
        if let block = block as? NSTextBlock { style.textBlocks = [block] }
        #endif
        return style
    }

    /// The system font's line height at `size`. The editor's text takes its line height from the system font; a text
    /// view would use the tallest font on the line, and SF Bangla's is much taller.
    private static func lineHeight(_ size: CGFloat, weight: PlatformFont.Weight = .regular) -> CGFloat {
        let font = PlatformFont.systemFont(ofSize: size, weight: weight)
        #if os(macOS)
        return ceil(font.ascender - font.descender + font.leading)
        #else
        return ceil(font.lineHeight)
        #endif
    }

    /// An image scaled down to fit `maxWidth`, sitting `descent` below the baseline.
    private static func attachment(_ image: PlatformImage, descent: CGFloat, maxWidth: CGFloat) -> NSAttributedString {
        let attachment = NSTextAttachment()
        attachment.image = image
        let scale = min(1, (maxWidth - 8) / max(image.size.width, 1))
        attachment.bounds = CGRect(x: 0, y: -descent * scale, width: image.size.width * scale, height: image.size.height * scale)
        return NSAttributedString(attachment: attachment)
    }

    private static func alignment(_ align: NoteTable.Alignment) -> NSTextAlignment {
        switch align {
        case .leading: .natural
        case .center: .center
        case .trailing: .right
        }
    }

    private static var codeBackground: PlatformColor { codeBackgroundColor }
    static var codeBackgroundColor: PlatformColor { .dynamic(light: 0xF6F6F8, dark: 0x202023) }

    /// LaTeX images are black templates; draw them in the label colour, resolved for the current appearance.
    static func tinted(_ image: PlatformImage) -> PlatformImage {
        #if os(macOS)
        NSImage(size: image.size, flipped: false) { rect in
            image.draw(in: rect)
            NSColor.labelColor.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        #else
        image.withTintColor(.label, renderingMode: .alwaysOriginal)
        #endif
    }

    /// The editor's `TodoBox`: a rounded square, filled with the accent colour and ticked when done.
    /// A checkbox's side for text `size` points tall.
    static func checkboxSide(_ size: CGFloat) -> CGFloat {
        min(24, max(12, size.rounded()))
    }

    static func checkbox(_ done: Bool, side: CGFloat) -> PlatformImage {
        #if os(macOS)
        return NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            let box = NSBezierPath(roundedRect: rect.insetBy(dx: 0.6, dy: 0.6), xRadius: side * 0.27, yRadius: side * 0.27)
            if done {
                NSColor.controlAccentColor.setFill()
                box.fill()
                let tick = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?
                    .withSymbolConfiguration(.init(pointSize: side * 0.6, weight: .heavy).applying(.init(paletteColors: [.white])))
                if let tick { tick.draw(in: CGRect(x: (side - tick.size.width) / 2, y: (side - tick.size.height) / 2, width: tick.size.width, height: tick.size.height)) }
            } else {
                NSColor.labelColor.withAlphaComponent(0.3).setStroke()
                box.lineWidth = 1.2
                box.stroke()
            }
            return true
        }
        #else
        let name = done ? "checkmark.square.fill" : "square"
        let config = UIImage.SymbolConfiguration(pointSize: side, weight: .regular)
        return (UIImage(systemName: name, withConfiguration: config) ?? UIImage()).withTintColor(done ? .tintColor : .tertiaryLabel, renderingMode: .alwaysOriginal)
        #endif
    }

    #if os(macOS)
    /// A text block's content width must be set, or it shrinks to a letter per line. `width` is the text view's;
    /// the block's padding and border come off it, as does the line fragment padding on both sides.
    private static func sized(_ block: NSTextBlock, width: CGFloat, inset: CGFloat) -> NSTextBlock {
        block.setContentWidth(max(40, width - 4 - inset), type: .absoluteValueType)
        return block
    }

    private static func codeBlock(_ width: CGFloat) -> NSTextBlock {
        let block = NSTextBlock()
        block.backgroundColor = codeBackground
        block.setWidth(12, type: .absoluteValueType, for: .padding)
        block.setWidth(0.5, type: .absoluteValueType, for: .border)
        block.setBorderColor(.separatorColor)
        return sized(block, width: width, inset: 2 * 12 + 2 * 0.5)
    }

    /// On screen (`drawsBorders` false) the borders and header are drawn by `NoteTableLayoutManager` from the laid-out
    /// cells: AppKit's own table borders draw only in part when the view redraws a piece of itself. Exports keep them.
    private static func tableGrid(_ table: NoteTable, width: CGFloat, drawsBorders: Bool) -> NSTextTable {
        let grid = NSTextTable()
        grid.numberOfColumns = table.columnCount
        grid.collapsesBorders = true
        grid.hidesEmptyCells = false
        grid.layoutAlgorithm = .fixedLayoutAlgorithm
        if drawsBorders {
            grid.setWidth(1, type: .absoluteValueType, for: .border)
            grid.setBorderColor(.separatorColor)
        }
        return sized(grid, width: width, inset: 2) as! NSTextTable
    }

    /// Two-part vowel signs (Bengali ো ৌ, Tamil ொ, …) written as their two halves, which draw the same. One character
    /// drawn as two glyphs on either side of its consonant makes AppKit lay the next table cell out in the wrong column.
    static func splitVowelsDecomposed(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: { splitVowels.contains($0.value) }) else { return text }
        var out = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if splitVowels.contains(scalar.value) {
                out.append(contentsOf: String(scalar).decomposedStringWithCanonicalMapping.unicodeScalars)
            } else {
                out.append(scalar)
            }
        }
        return String(out)
    }

    private static let splitVowels: Set<UInt32> = [
        0x09CB, 0x09CC,                                  // Bengali
        0x0B48, 0x0B4B, 0x0B4C,                          // Oriya
        0x0BCA, 0x0BCB, 0x0BCC,                          // Tamil
        0x0C48,                                          // Telugu
        0x0CC0, 0x0CC7, 0x0CC8, 0x0CCA, 0x0CCB,          // Kannada
        0x0D4A, 0x0D4B, 0x0D4C,                          // Malayalam
        0x0DDA, 0x0DDC, 0x0DDD, 0x0DDE,                  // Sinhala
    ]

    /// A table cell's padding on each side, left and right.
    static let tableCellPadding: CGFloat = 13

    private static func tableCell(_ grid: NSTextTable, row: Int, column: Int, width: CGFloat, drawsBorders: Bool) -> NSTextTableBlock {
        let cell = NSTextTableBlock(table: grid, startingRow: row, rowSpan: 1, startingColumn: column, columnSpan: 1)
        cell.setContentWidth(max(20, width - tableCellPadding * 2), type: .absoluteValueType)
        let border: CGFloat = drawsBorders ? 1 : 0
        if drawsBorders {
            cell.setWidth(1, type: .absoluteValueType, for: .border)
            cell.setBorderColor(.separatorColor)
        }
        cell.setWidth(tableCellPadding - border, type: .absoluteValueType, for: .padding, edge: .minX)
        cell.setWidth(tableCellPadding - border, type: .absoluteValueType, for: .padding, edge: .maxX)
        cell.setWidth(8, type: .absoluteValueType, for: .padding, edge: .minY)
        cell.setWidth(8, type: .absoluteValueType, for: .padding, edge: .maxY)
        if row == 0, drawsBorders { cell.backgroundColor = .dynamic(light: 0xF0F0F2, dark: 0x323234) }
        return cell
    }

    /// A quote: a bar beside text that sits in the middle of its lines (`spacing` is their line spacing, which the
    /// block's last line leaves out), spaced from its neighbours as in the editor (the space after it is a spacer line).
    private static func quoteBlock(_ width: CGFloat, nest: CGFloat = 0, spacing: CGFloat) -> NSTextBlock {
        let block = NSTextBlock()
        let metrics = NoteMetrics.text(.quote)
        if nest > 0 { block.setWidth(nest, type: .absoluteValueType, for: .margin, edge: .minX) }
        block.setWidth(3, type: .absoluteValueType, for: .border, edge: .minX)
        block.setBorderColor(.separatorColor, for: .minX)
        block.setWidth(11, type: .absoluteValueType, for: .padding, edge: .minX)
        block.setWidth((spacing / 2).rounded(.down), type: .absoluteValueType, for: .padding, edge: .minY)
        block.setWidth((spacing / 2).rounded(.up), type: .absoluteValueType, for: .padding, edge: .maxY)
        // The line before already has the spacing under it that the editor splits around a line.
        block.setWidth(max(0, metrics.before - (spacing / 2).rounded(.down)), type: .absoluteValueType, for: .margin, edge: .minY)
        return sized(block, width: width, inset: 3 + 11)
    }

    private static func dividerBlock(_ width: CGFloat) -> NSTextBlock {
        let block = NSTextBlock()
        block.setWidth(1, type: .absoluteValueType, for: .border, edge: .minY)
        block.setBorderColor(.separatorColor, for: .minY)
        block.setWidth(14, type: .absoluteValueType, for: .margin, edge: .minY)
        block.setWidth(10, type: .absoluteValueType, for: .margin, edge: .maxY)
        return sized(block, width: width, inset: 0)
    }
    #endif
}

#if os(macOS)
extension NoteReaderText {
    /// A table block drawn as a picture `width` points wide at most, for the editor to show in place of its markdown.
    /// The picture draws itself again in each appearance, so its colours follow light and dark mode.
    /// Each column's width, cell padding included: its widest cell unwrapped, then the wide ones share what's left
    /// when the table doesn't fit (narrow columns keep their width).
    static func columnWidths(_ cells: [[NSAttributedString]], available: CGFloat, padding: CGFloat) -> [CGFloat] {
        let columns = cells.map(\.count).max() ?? 0
        guard columns > 0 else { return [] }
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        var widths = (0..<columns).map { c in
            max(56, cells.map { c < $0.count ? ceil($0[c].boundingRect(with: NSSize(width: 10_000, height: 10_000), options: options).width) : 0 }.max() ?? 0) + padding * 2
        }
        if widths.reduce(0, +) > available {
            var fair = available / CGFloat(columns)
            var fixed = widths.filter { $0 <= fair }
            for _ in 0..<columns {
                let wide = columns - fixed.count
                guard wide > 0 else { break }
                fair = (available - fixed.reduce(0, +)) / CGFloat(wide)
                let next = widths.filter { $0 <= fair }
                if next.count == fixed.count { break }
                fixed = next
            }
            widths = widths.map { $0 <= fair ? $0 : max(56, floor(fair)) }
        }
        return widths
    }

    /// A table drawn as a picture for the editor, Bear-style: a rounded outline, thin rules, a tinted header row.
    /// Columns take their text's width and share the column when they don't fit; cells wrap.
    static func tableImage(_ markdown: String, width: CGFloat, isKnownNote: (ID) -> Bool) -> NSImage? {
        let table = NoteTable(markdown)
        let columns = table.columnCount
        guard columns > 0, width > 40 else { return nil }
        let size = NoteTypeface.bodySize * 0.93
        let padX: CGFloat = 12, padY: CGFloat = 8
        let rows = [table.header] + table.rows
        let cells: [[NSAttributedString]] = rows.enumerated().map { r, row in
            (0..<columns).map { c in
                let source = c < row.count ? NoteTable.display(row[c]) : ""
                let text = inline(source, size: size, weight: r == 0 ? .semibold : .regular, color: NoteInk.text, isKnownNote: isKnownNote)
                let style = NSMutableParagraphStyle()
                style.alignment = alignment(c < table.alignments.count ? table.alignments[c] : .leading)
                style.lineSpacing = 4
                text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: text.length))
                return text
            }
        }
        let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        let widths = columnWidths(cells, available: width - 1, padding: padX)
        let heights = cells.map { row in
            row.enumerated().map { c, text in
                ceil(text.boundingRect(with: NSSize(width: widths[c] - padX * 2, height: 10_000), options: options).height)
            }.max().map { max($0, ceil(size * 1.4)) + padY * 2 } ?? 0
        }
        let total = NSSize(width: ceil(widths.reduce(0, +)) + 1, height: ceil(heights.reduce(0, +)) + 1)
        return NSImage(size: total, flipped: true) { _ in
            let frame = NSRect(origin: .zero, size: total).insetBy(dx: 0.5, dy: 0.5)
            let outline = NSBezierPath(roundedRect: frame, xRadius: 6, yRadius: 6)
            let dark = NSAppearance.currentDrawing().isDark
            NSGraphicsContext.saveGraphicsState()
            outline.addClip()
            (dark ? NSColor(white: 1, alpha: 0.07) : NSColor(srgbRed: 0.96, green: 0.96, blue: 0.97, alpha: 1)).setFill()
            NSRect(x: 0, y: 0, width: total.width, height: heights[0]).fill()
            let rule = dark ? NSColor(white: 1, alpha: 0.14) : NSColor(srgbRed: 0.87, green: 0.87, blue: 0.89, alpha: 1)
            rule.setFill()
            var y: CGFloat = 0
            for h in heights.dropLast() {
                y += h
                NSRect(x: 0, y: y - 0.5, width: total.width, height: 1).fill()
            }
            var x: CGFloat = 0
            for w in widths.dropLast() {
                x += w
                NSRect(x: x - 0.5, y: 0, width: 1, height: total.height).fill()
            }
            y = 0
            for (r, row) in cells.enumerated() {
                x = 0
                for (c, text) in row.enumerated() {
                    text.draw(with: NSRect(x: x + padX, y: y + padY, width: widths[c] - padX * 2, height: heights[r] - padY * 2), options: options)
                    x += widths[c]
                }
                y += heights[r]
            }
            NSGraphicsContext.restoreGraphicsState()
            rule.setStroke()
            outline.lineWidth = 1
            outline.stroke()
            return true
        }
    }
}
#endif

extension PlatformColor {
    static var tertiaryLabelCompat: PlatformColor {
        #if os(macOS)
        .tertiaryLabelColor
        #else
        .tertiaryLabel
        #endif
    }

    static var controlAccentCompat: PlatformColor {
        #if os(macOS)
        .controlAccentColor
        #else
        .tintColor
        #endif
    }
}

#if os(macOS)
import AppKit

struct NoteReaderView: NSViewRepresentable {
    var note: Note
    var imageURL: (String) -> URL?
    var onOpenImage: (String) -> Void
    var isKnownNote: (ID) -> Bool
    var onOpenNote: (ID) -> Void
    /// The note link under the pointer and its rect in the view, or nil when the pointer leaves it.
    var onHoverNote: (ID?, CGRect) -> Void
    /// Where each heading starts in the view, by block ID, reported after every rebuild.
    var onHeadings: ([ID: CGFloat]) -> Void = { _ in }
    /// The typography settings it was built with; a change builds the note again.
    var typography = NoteTypeface.signature

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSTextView {
        let view = ReaderTextView(usingTextLayoutManager: false)
        view.textContainer?.replaceLayoutManager(NoteTableLayoutManager())
        view.coordinator = context.coordinator
        view.delegate = context.coordinator
        view.isEditable = false
        view.isSelectable = true
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 2
        view.textContainer?.widthTracksTextView = true
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.layoutManager?.delegate = context.coordinator
        view.linkTextAttributes = [.foregroundColor: NSColor.controlAccentColor,
                                   .cursor: NSCursor.pointingHand]
        return view
    }

    func updateNSView(_ view: NSTextView, context: Context) {
        context.coordinator.parent = self
        // Before the view has a width, `setFrameSize` builds the text; building it here too would be wasted.
        if context.coordinator.typography != typography {
            context.coordinator.typography = typography
            context.coordinator.forget()
            if context.coordinator.width > 0 { context.coordinator.rebuild(view) }
        } else if context.coordinator.width > 0, context.coordinator.built != note { context.coordinator.rebuild(view) }
    }

    /// Measures in the coordinator's own text system, so SwiftUI's probes at other widths never change the view.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: NSTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 600
        context.coordinator.parent = self
        return CGSize(width: width, height: context.coordinator.height(of: note, width: width))
    }

    /// Builds the shown text for the view's own width whenever that changes.
    final class ReaderTextView: NSTextView {
        weak var coordinator: Coordinator?
        private var rebuildWork: DispatchWorkItem?

        override func setFrameSize(_ newSize: NSSize) {
            super.setFrameSize(newSize)
            guard let coordinator, newSize.width > 0, abs(newSize.width - coordinator.width) > 0.5 else { return }
            // While the width keeps changing (the sidebar sliding), a long note is built again once it settles.
            rebuildWork?.cancel()
            if coordinator.width > 0, (textStorage?.length ?? 0) > NoteSourceView.Coordinator.liveResizeLimit {
                let work = DispatchWorkItem { [weak self] in
                    guard let self, let coordinator = self.coordinator, abs(self.frame.width - coordinator.width) > 0.5 else { return }
                    coordinator.width = self.frame.width
                    coordinator.rebuild(self)
                }
                rebuildWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
                return
            }
            coordinator.width = newSize.width
            coordinator.rebuild(self)
        }

        private var hoveredRange: NSRange?

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.filter { $0.owner === self && $0.options.contains(.mouseMoved) }.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        }

        override func mouseMoved(with event: NSEvent) {
            super.mouseMoved(with: event)
            report(convert(event.locationInWindow, from: nil))
        }

        override func mouseExited(with event: NSEvent) {
            super.mouseExited(with: event)
            report(nil)
        }

        /// Tells the editor when the pointer moves onto or off a note link.
        private func report(_ point: NSPoint?) {
            guard let layout = layoutManager, let container = textContainer, let storage = textStorage else { return }
            var range = NSRange()
            var target: ID?
            if let point, storage.length > 0 {
                let inner = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
                let glyph = layout.glyphIndex(for: inner, in: container)
                if layout.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container).contains(inner) {
                    let index = layout.characterIndexForGlyph(at: glyph)
                    target = NoteReaderText.noteID(from: storage.attribute(.link, at: index, effectiveRange: &range))
                }
            }
            guard target != nil || hoveredRange != nil, range != hoveredRange ?? NSRange() else { return }
            hoveredRange = target == nil ? nil : range
            guard let target else {
                coordinator?.parent?.onHoverNote(nil, .zero)
                return
            }
            let rect = layout.boundingRect(forGlyphRange: layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil), in: container)
            coordinator?.parent?.onHoverNote(target, rect.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y))
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate, NSLayoutManagerDelegate {
        var parent: NoteReaderView?
        var built: Note?
        var typography = NoteTypeface.signature
        /// The view's width; 0 until it's first laid out.
        var width: CGFloat = 0
        /// The note's text and height at each width it was built for. Opening a note measures it at the width it's
        /// then shown at, so the view reuses the measured text instead of building the whole note again.
        private var cached: Note?
        private var strings: [CGFloat: NSAttributedString] = [:]
        private var heights: [CGFloat: CGFloat] = [:]
        private lazy var measureContainer: NSTextContainer = {
            let container = NSTextContainer(size: NSSize(width: 600, height: CGFloat.greatestFiniteMagnitude))
            container.lineFragmentPadding = 2
            let layout = NSLayoutManager()
            layout.delegate = self
            layout.addTextContainer(container)
            measureStorage.addLayoutManager(layout)
            return container
        }()
        private let measureStorage = NSTextStorage()

        /// Drops the measured text, for new typography.
        func forget() {
            cached = nil
            strings = [:]
            heights = [:]
        }

        /// Drops the cache when the note changed.
        private func use(_ note: Note) {
            guard cached != note else { return }
            cached = note
            strings = [:]
            heights = [:]
        }

        private func key(_ width: CGFloat) -> CGFloat { (width * 2).rounded() / 2 }

        private func string(_ note: Note, width: CGFloat) -> NSAttributedString {
            use(note)
            if let hit = strings[key(width)] { return hit }
            let built = NoteReaderText.build(note, width: width, imageURL: parent?.imageURL ?? { _ in nil }, isKnownNote: parent?.isKnownNote ?? { _ in true })
            if strings.count >= 4 { strings = [:] }
            strings[key(width)] = built
            return built
        }

        func height(of note: Note, width: CGFloat) -> CGFloat {
            use(note)
            if let hit = heights[key(width)] { return hit }
            let container = measureContainer
            guard let layout = container.layoutManager else { return 0 }
            measureStorage.setAttributedString(string(note, width: width))
            container.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
            layout.ensureLayout(for: container)
            let height = ceil(layout.usedRect(for: container).maxY)
            heights[key(width)] = height
            return height
        }

        /// Every line of a paragraph is as tall as the editor's, its last included, so a wrapped line sits no farther
        /// from the next than a new paragraph does. A text block (code, a quote) has its own padding, so its last line
        /// drops it; code lines are separate paragraphs in one block, so they keep it between them.
        func layoutManager(_ layoutManager: NSLayoutManager, lineSpacingAfterGlyphAt glyphIndex: Int,
                           withProposedLineFragmentRect rect: NSRect) -> CGFloat {
            guard let storage = layoutManager.textStorage, storage.length > 0 else { return 0 }
            let index = min(layoutManager.characterIndexForGlyph(at: glyphIndex), storage.length - 1)
            let style = storage.attribute(.paragraphStyle, at: index, effectiveRange: nil) as? NSParagraphStyle
            let spacing = style?.lineSpacing ?? 0
            // The line's last glyph can be the line break or the character before it.
            let text = storage.string as NSString
            let lineBreak = text.character(at: index) == 10 ? index : index + 1
            guard lineBreak >= storage.length || text.character(at: lineBreak) == 10 else { return spacing }  // wrapped line
            guard let block = style?.textBlocks.first else { return spacing }
            guard lineBreak + 1 < storage.length,
                  let next = storage.attribute(.paragraphStyle, at: lineBreak + 1, effectiveRange: nil) as? NSParagraphStyle,
                  next.textBlocks.first === block else { return 0 }
            return spacing
        }

        func rebuild(_ view: NSTextView) {
            guard let parent, width > 0 else { return }
            built = parent.note
            view.textStorage?.setAttributedString(string(parent.note, width: width))
            guard let layout = view.layoutManager, let container = view.textContainer else { return }
            layout.ensureLayout(for: container)
            let origin = view.textContainerOrigin.y
            let offsets = NoteReaderText.headingOffsets(layout, container).mapValues { $0 + origin }
            // Reported after this update, since the editor keeps them in state.
            DispatchQueue.main.async { parent.onHeadings(offsets) }
        }

        func textView(_ textView: NSTextView, clickedOn cell: any NSTextAttachmentCellProtocol, in cellFrame: NSRect, at charIndex: Int) {
            guard let name = textView.textStorage?.attribute(NoteReaderText.imageKey, at: charIndex, effectiveRange: nil) as? String else { return }
            parent?.onOpenImage(name)
        }

        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            guard let id = NoteReaderText.noteID(from: link) else { return false }
            parent?.onOpenNote(id)
            return true
        }
    }
}

#else

struct NoteReaderView: UIViewRepresentable {
    var note: Note
    var imageURL: (String) -> URL?
    var onOpenImage: (String) -> Void
    var isKnownNote: (ID) -> Bool
    var onOpenNote: (ID) -> Void
    /// macOS only: touch has no hover.
    var onHoverNote: (ID?, CGRect) -> Void
    var onHeadings: ([ID: CGFloat]) -> Void = { _ in }
    var typography = NoteTypeface.signature

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.isEditable = false
        view.isSelectable = true
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 2
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.built != note || context.coordinator.typography != typography {
            context.coordinator.typography = typography
            context.coordinator.rebuild(view)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: UITextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 360
        if abs(width - context.coordinator.width) > 0.5 {
            context.coordinator.width = width
            context.coordinator.rebuild(view)
        }
        return CGSize(width: width, height: ceil(view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height))
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: NoteReaderView?
        var built: Note?
        var typography = NoteTypeface.signature
        var width: CGFloat = 360

        func rebuild(_ view: UITextView) {
            guard let parent else { return }
            built = parent.note
            view.attributedText = NoteReaderText.build(parent.note, width: width, imageURL: parent.imageURL, isKnownNote: parent.isKnownNote)
            let layout = view.layoutManager
            layout.ensureLayout(for: view.textContainer)
            let offsets = NoteReaderText.headingOffsets(layout, view.textContainer).mapValues { $0 + view.textContainerInset.top }
            DispatchQueue.main.async { parent.onHeadings(offsets) }
        }

        func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction) -> UIAction? {
            if case .link(let url) = textItem.content, let id = NoteReaderText.noteID(from: url) {
                return UIAction { [weak self] _ in self?.parent?.onOpenNote(id) }
            }
            guard case .textAttachment = textItem.content,
                  let name = textView.attributedText.attribute(NoteReaderText.imageKey, at: textItem.range.location, effectiveRange: nil) as? String
            else { return defaultAction }
            return UIAction { [weak self] _ in self?.parent?.onOpenImage(name) }
        }
    }
}

#endif

#if os(macOS)
/// Draws reader mode's tables: a rounded outline, a tinted header and thin rules, from each cell's laid-out frame.
/// Every cell of a table is drawn whenever any of it is, so a partial redraw never leaves a border out.
final class NoteTableLayoutManager: NSLayoutManager {
    private struct Cell { let row: Int, column: Int, rect: NSRect }

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        let tables = self.tables(in: glyphsToShow)
        let dark = NSAppearance.currentDrawing().isDark
        let header = dark ? NSColor(white: 1, alpha: 0.07) : NSColor(srgbRed: 0.96, green: 0.96, blue: 0.97, alpha: 1)
        let rule = dark ? NSColor(white: 1, alpha: 0.14) : NSColor(srgbRed: 0.87, green: 0.87, blue: 0.89, alpha: 1)
        let drawn = tables.map { cells -> (NSBezierPath, [Cell], NSRect) in
            let frame = cells.reduce(NSRect.null) { $0.union($1.rect) }.offsetBy(dx: origin.x, dy: origin.y).insetBy(dx: 0.5, dy: 0.5)
            return (NSBezierPath(roundedRect: frame, xRadius: 6, yRadius: 6), cells, frame)
        }
        // The header first, so a selection drawn by `super` shows over it.
        for (outline, cells, _) in drawn {
            NSGraphicsContext.saveGraphicsState()
            outline.addClip()
            header.setFill()
            for cell in cells where cell.row == 0 { cell.rect.offsetBy(dx: origin.x, dy: origin.y).fill() }
            NSGraphicsContext.restoreGraphicsState()
        }
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
        for (outline, cells, frame) in drawn {
            rule.setFill()
            for cell in cells {
                let rect = cell.rect.offsetBy(dx: origin.x, dy: origin.y)
                if rect.maxY < frame.maxY - 2 { NSRect(x: rect.minX, y: rect.maxY - 0.5, width: rect.width, height: 1).fill() }
                if rect.maxX < frame.maxX - 2 { NSRect(x: rect.maxX - 0.5, y: rect.minY, width: 1, height: rect.height).fill() }
            }
            rule.setStroke()
            outline.lineWidth = 1
            outline.stroke()
        }
    }

    /// The cells of every table that has a glyph in `glyphs`.
    private func tables(in glyphs: NSRange) -> [[Cell]] {
        guard let storage = textStorage, storage.length > 0 else { return [] }
        let chars = characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        var seen = Set<ObjectIdentifier>()
        var ranges: [NSRange] = []
        storage.enumerateAttribute(.paragraphStyle, in: chars) { value, range, _ in
            guard let cell = (value as? NSParagraphStyle)?.textBlocks.last as? NSTextTableBlock,
                  seen.insert(ObjectIdentifier(cell.table)).inserted else { return }
            ranges.append(storage.range(of: cell.table, at: range.location))
        }
        return ranges.map { range in
            var cells: [Cell] = []
            var seenCells = Set<ObjectIdentifier>()
            storage.enumerateAttribute(.paragraphStyle, in: range) { value, run, _ in
                guard let block = (value as? NSParagraphStyle)?.textBlocks.last as? NSTextTableBlock,
                      seenCells.insert(ObjectIdentifier(block)).inserted else { return }
                let glyph = glyphIndexForCharacter(at: run.location)
                guard glyph < numberOfGlyphs else { return }
                cells.append(Cell(row: block.startingRow, column: block.startingColumn, rect: boundsRect(for: block, at: glyph, effectiveRange: nil)))
            }
            return cells
        }
    }
}
#endif
