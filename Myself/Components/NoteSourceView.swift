import SwiftUI

/// Layout numbers for the note editor, shared with reader mode so a note looks the same in both.
enum NoteMetrics {
    /// Room left of the text for heading markers (`#`), which hang in the margin as in Bear.
    static let gutter: CGFloat = 40
    /// One nesting level.
    static let indent: CGFloat = 26
    /// The column a bullet, checkbox or toggle arrow sits in.
    static let marker: CGFloat = 26
    /// A quote's bar and the space after it.
    static let quote: CGFloat = 18
    /// Space inside a code block's box.
    static let codePadding: CGFloat = 14

    /// Size, weight, line height and the space before and after a block of each kind.
    static func text(_ kind: NoteBlock.Kind) -> (size: CGFloat, weight: PlatformFont.Weight, line: CGFloat, before: CGFloat, after: CGFloat) {
        let size = NoteTypeface.bodySize
        // Headings get tighter lines than text, scaled with the line height setting; spacing scales with the size.
        let heading = max(1.15, NoteTypeface.lineHeightMultiple * 0.78)
        let k = size / NoteTypeface.defaultSize
        return switch kind {
        case .h1: (size * 1.65, .bold, (size * 1.65 * heading).rounded(), (22 * k).rounded(), (6 * k).rounded())
        case .h2: (size * 1.35, .bold, (size * 1.35 * heading).rounded(), (18 * k).rounded(), (4 * k).rounded())
        case .h3: (size * 1.12, .semibold, max(NoteTypeface.lineHeight(size), (size * 1.12 * heading).rounded()), (12 * k).rounded(), (2 * k).rounded())
        case .bullet, .num, .todo, .toggle: (size, .regular, NoteTypeface.lineHeight(size), 0, (3 * k).rounded())
        case .quote: (size, .regular, NoteTypeface.lineHeight(size), (2 * k).rounded(), (6 * k).rounded())
        default: (size, .regular, NoteTypeface.lineHeight(size), 0, (8 * k).rounded())
        }
    }
}


#if os(macOS)
extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}
#endif

/// What the note editor asks of its text view: focus, the caret, and edits made from outside it (the slash menu,
/// the link picker, images).
final class NoteSourceController {
    #if os(macOS)
    fileprivate weak var coordinator: NoteSourceView.Coordinator?
    var textView: NSTextView? { coordinator?.textView }
    #endif

    /// Puts the caret at `caret` (UTF-16; nil = the end) and focuses the text.
    func focus(caret: Int?) {
        #if os(macOS)
        coordinator?.focus(caret: caret)
        #endif
    }

    var isFocused: Bool {
        #if os(macOS)
        guard let textView else { return false }
        return textView.window?.firstResponder === textView
        #else
        false
        #endif
    }

    /// The note's text as the editor has it.
    var string: String {
        #if os(macOS)
        textView?.string ?? ""
        #else
        ""
        #endif
    }

    /// The selection, UTF-16.
    var selection: NSRange {
        #if os(macOS)
        textView?.selectedRange() ?? NSRange(location: 0, length: 0)
        #else
        NSRange(location: 0, length: 0)
        #endif
    }

    /// Replaces `range` with `string` as one undoable edit and puts the caret at `caret` (default: after the string).
    func replace(_ range: NSRange, with string: String, caret: Int? = nil) {
        #if os(macOS)
        coordinator?.replace([range], with: [string], caret: caret ?? range.location + (string as NSString).length)
        #endif
    }

    /// Turns the line the caret is on (its "/query" is dropped) into a new block of `kind`.
    func apply(_ kind: NoteBlock.Kind) {
        #if os(macOS)
        coordinator?.apply(kind)
        #endif
    }

    /// Inserts image lines for the stored files at the caret, each on its own line.
    func insertImages(_ names: [String]) {
        #if os(macOS)
        coordinator?.insertImages(names)
        #endif
    }

    /// Scrolls the text so the block `id` starts at the top. Returns its offset in the view, if laid out.
    func offset(of id: ID) -> CGFloat? {
        #if os(macOS)
        coordinator?.offset(of: id)
        #else
        nil
        #endif
    }

    /// Every shown block's top in the view, by ID; empty until the text is laid out.
    func blockOffsets() -> [ID: CGFloat] {
        #if os(macOS)
        coordinator?.blockOffsets() ?? [:]
        #else
        [:]
        #endif
    }
}

/// The "/" menu while it's open: the query typed after "/", and the caret's rect in the text view.
struct NoteSlashMenu: Equatable {
    var items: [NoteBlock.Kind]
    var index = 0
    var rect: CGRect
}

#if os(macOS)
import AppKit

extension NSAttributedString.Key {
    /// The character draws nothing (a markdown marker that's hidden, or the indent tabs).
    static let noteHidden = NSAttributedString.Key("MySelfNoteHidden")
    /// The character is drawn as a `NoteGlyph` (a bullet, checkbox, image…) instead.
    static let noteGlyph = NSAttributedString.Key("MySelfNoteGlyph")
    /// The paragraphs of one code block, which share a box (a `NoteBlockTag`).
    static let noteCodeBlock = NSAttributedString.Key("MySelfNoteCodeBlock")
    /// A quote's paragraph, drawn with a bar beside it.
    static let noteQuote = NSAttributedString.Key("MySelfNoteQuote")
    /// A note link's label: the ID of the note it opens.
    static let noteLink = NSAttributedString.Key("MySelfNoteLink")
    /// A web link's label: its URL.
    static let noteURL = NSAttributedString.Key("MySelfNoteURL")
}

/// Ties the paragraphs of one code block together; compared by identity.
final class NoteBlockTag: NSObject {}

/// Something drawn in place of a character: a list bullet, a checkbox, a toggle's arrow, a divider, or a picture
/// (an image block, rendered math or a table).
final class NoteGlyph: NSObject {
    enum Kind {
        case bullet(level: Int)
        case checkbox(done: Bool)
        case toggle(open: Bool)
        case quote
        case divider
        /// `name` is the note image's file, which a click opens.
        case picture(NSImage, name: String?, caption: String?)
        /// Inline math: drawn on the text's baseline, `descent` below it.
        case math(NSImage, descent: CGFloat)
        case placeholder(String)
    }

    let kind: Kind
    let size: NSSize

    init(_ kind: Kind, size: NSSize) {
        self.kind = kind
        self.size = size
    }

    var imageName: String? {
        if case let .picture(_, name, _) = kind { name } else { nil }
    }

    /// Draws the glyph. `x` is where its box starts, `baseline` the line's text baseline, `line` the line's used rect,
    /// `font` the text's.
    func draw(x: CGFloat, baseline: CGFloat, line: NSRect, font: NSFont) {
        let xHeight = font.xHeight
        switch kind {
        case let .bullet(level):
            let d: CGFloat = level % 3 == 2 ? 5 : 6
            let rect = NSRect(x: x + 7, y: baseline - xHeight / 2 - d / 2, width: d, height: d)
            NSColor.controlAccentColor.withAlphaComponent(0.9).set()
            switch level % 3 {
            case 0: NSBezierPath(ovalIn: rect).fill()
            case 1:
                let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 0.6, dy: 0.6))
                ring.lineWidth = 1.3
                ring.stroke()
            default: NSBezierPath(rect: rect).fill()
            }
        case let .checkbox(done):
            // Sized with the text and centred on its cap height, which sits as well beside Bengali as Latin text.
            let side = min(NoteReaderText.checkboxSide(font.pointSize), line.height - 2, size.width - 2)
            let image = NoteReaderText.checkbox(done, side: side)
            image.draw(in: NSRect(x: x + 1, y: (baseline - font.capHeight / 2 - side / 2).rounded(), width: side, height: side))
        case let .toggle(open):
            let config = NSImage.SymbolConfiguration(pointSize: 10, weight: .bold)
                .applying(.init(paletteColors: [NSColor.secondaryLabelColor]))
            guard let image = NSImage(systemSymbolName: open ? "chevron.down" : "chevron.right", accessibilityDescription: nil)?
                .withSymbolConfiguration(config) else { return }
            let s = image.size
            image.draw(in: NSRect(x: x + 3 + (12 - s.width) / 2, y: baseline - xHeight / 2 - s.height / 2, width: s.width, height: s.height))
        case .quote:
            break  // the bar is drawn behind the paragraph
        case .divider:
            NSColor.separatorColor.set()
            NSRect(x: x, y: line.midY.rounded() - 0.5, width: size.width, height: 1).fill()
        case let .picture(image, _, caption):
            let top = line.minY + 8
            let width = size.width
            let height = image.size.height * width / max(image.size.width, 1)
            image.draw(in: NSRect(x: x, y: top, width: width, height: height), from: .zero, operation: .sourceOver, fraction: 1,
                       respectFlipped: true, hints: nil)
            if let caption, !caption.isEmpty {
                let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12.5), .foregroundColor: NSColor.secondaryLabelColor]
                let textSize = (caption as NSString).size(withAttributes: attributes)
                (caption as NSString).draw(at: NSPoint(x: x + (width - textSize.width) / 2, y: top + height + 6), withAttributes: attributes)
            }
        case let .math(image, descent):
            image.draw(in: NSRect(x: x, y: baseline + descent - image.size.height, width: image.size.width, height: image.size.height),
                       from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        case let .placeholder(text):
            let rect = NSRect(x: x, y: line.minY + 8, width: size.width, height: size.height - 16)
            NSColor.quaternaryLabelColor.withAlphaComponent(0.12).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8).fill()
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12.5), .foregroundColor: NSColor.tertiaryLabelColor]
            let s = (text as NSString).size(withAttributes: attributes)
            (text as NSString).draw(at: NSPoint(x: rect.midX - s.width / 2, y: rect.midY - s.height / 2), withAttributes: attributes)
        }
    }
}

/// Draws the editor's glyphs and boxes, and leaves hidden markers out of the layout.
final class NoteLayoutManager: NSLayoutManager, NSLayoutManagerDelegate {
    override init() {
        super.init()
        delegate = self
    }

    required init?(coder: NSCoder) { fatalError() }

    func layoutManager(_ layoutManager: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
                       properties props: UnsafePointer<NSLayoutManager.GlyphProperty>, characterIndexes charIndexes: UnsafePointer<Int>,
                       font aFont: NSFont, forGlyphRange glyphRange: NSRange) -> Int {
        guard let storage = textStorage, glyphRange.length > 0 else { return 0 }
        var changed: [NSLayoutManager.GlyphProperty]?
        for i in 0..<glyphRange.length {
            let index = charIndexes[i]
            guard index < storage.length else { continue }
            var property = props[i]
            // Hidden characters become control glyphs with no width rather than null glyphs: a paragraph that starts
            // with null glyphs loses its spacing before.
            if storage.attribute(.noteGlyph, at: index, effectiveRange: nil) != nil || storage.attribute(.noteHidden, at: index, effectiveRange: nil) != nil {
                property = .controlCharacter
            } else {
                continue
            }
            if changed == nil { changed = Array(UnsafeBufferPointer(start: props, count: glyphRange.length)) }
            changed![i] = property
        }
        guard let changed else { return 0 }
        changed.withUnsafeBufferPointer { setGlyphs(glyphs, properties: $0.baseAddress!, characterIndexes: charIndexes, font: aFont, forGlyphRange: glyphRange) }
        return glyphRange.length
    }

    func layoutManager(_ layoutManager: NSLayoutManager, shouldUse action: NSLayoutManager.ControlCharacterAction,
                       forControlCharacterAt charIndex: Int) -> NSLayoutManager.ControlCharacterAction {
        guard let storage = textStorage, charIndex < storage.length else { return action }
        if storage.attribute(.noteGlyph, at: charIndex, effectiveRange: nil) != nil { return .whitespace }
        if storage.attribute(.noteHidden, at: charIndex, effectiveRange: nil) != nil { return .zeroAdvancement }
        return action
    }

    func layoutManager(_ layoutManager: NSLayoutManager, boundingBoxForControlGlyphAt glyphIndex: Int, for textContainer: NSTextContainer,
                       proposedLineFragment proposedRect: NSRect, glyphPosition: NSPoint, characterIndex charIndex: Int) -> NSRect {
        guard let storage = textStorage, charIndex < storage.length,
              let glyph = storage.attribute(.noteGlyph, at: charIndex, effectiveRange: nil) as? NoteGlyph else { return .zero }
        return NSRect(x: glyphPosition.x, y: 0, width: glyph.size.width, height: glyph.size.height)
    }

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
        guard let storage = textStorage, let container = textContainers.first, storage.length > 0 else { return }
        let chars = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
        let all = NSRange(location: 0, length: storage.length)
        var seen = Set<ObjectIdentifier>()
        storage.enumerateAttribute(.noteCodeBlock, in: chars) { value, _, _ in
            guard let tag = value as? NoteBlockTag, seen.insert(ObjectIdentifier(tag)).inserted else { return }
            var whole = NSRange()
            _ = storage.attribute(.noteCodeBlock, at: max(chars.location, 0) < storage.length ? locate(tag, in: chars, storage) : 0,
                                  longestEffectiveRange: &whole, in: all)
            let glyphs = glyphRange(forCharacterRange: whole, actualCharacterRange: nil)
            guard glyphs.length > 0 else { return }
            // Line fragments include the block's spacing before and after (`styleFenced`), which the box leaves out
            // but for a margin; used rects aren't reliable for a line whose characters are all hidden.
            let first = lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
            let last = lineFragmentRect(forGlyphAt: NSMaxRange(glyphs) - 1, effectiveRange: nil)
            let style = storage.attribute(.paragraphStyle, at: whole.location, effectiveRange: nil) as? NSParagraphStyle
            let left = (style?.headIndent ?? NoteMetrics.gutter) - NoteMetrics.codePadding
            let right = container.size.width - container.lineFragmentPadding
            let top = first.minY + 14 - 6, bottom = last.maxY - 16 + 6
            let rect = NSRect(x: origin.x + left, y: origin.y + top, width: right - left, height: bottom - top)
            let path = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)
            NoteReaderText.codeBackgroundColor.setFill()
            path.fill()
            NSColor.separatorColor.withAlphaComponent(0.5).setStroke()
            path.lineWidth = 0.5
            path.stroke()
        }
        storage.enumerateAttribute(.noteQuote, in: chars) { value, range, _ in
            guard value != nil else { return }
            let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            guard glyphs.length > 0 else { return }
            let first = lineFragmentUsedRect(forGlyphAt: glyphs.location, effectiveRange: nil)
            let last = lineFragmentUsedRect(forGlyphAt: NSMaxRange(glyphs) - 1, effectiveRange: nil)
            let style = storage.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle
            let x = (style?.firstLineHeadIndent ?? NoteMetrics.gutter) + 2
            NSColor.controlAccentColor.withAlphaComponent(0.55).setFill()
            NSBezierPath(roundedRect: NSRect(x: origin.x + x, y: origin.y + first.minY + 3, width: 3, height: last.maxY - first.minY - 6),
                         xRadius: 1.5, yRadius: 1.5).fill()
        }
    }

    /// A character inside `chars` that carries `tag`.
    private func locate(_ tag: NoteBlockTag, in chars: NSRange, _ storage: NSTextStorage) -> Int {
        var found = chars.location
        storage.enumerateAttribute(.noteCodeBlock, in: chars) { value, range, stop in
            if (value as? NoteBlockTag) === tag {
                found = range.location
                stop.pointee = true
            }
        }
        return found
    }

    override func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        super.drawGlyphs(forGlyphRange: glyphsToShow, at: origin)
        guard let storage = textStorage, storage.length > 0 else { return }
        let chars = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
        storage.enumerateAttribute(.noteGlyph, in: chars) { value, range, _ in
            guard let glyph = value as? NoteGlyph else { return }
            let index = glyphIndexForCharacter(at: range.location)
            guard index < numberOfGlyphs else { return }
            let fragment = lineFragmentRect(forGlyphAt: index, effectiveRange: nil)
            let used = lineFragmentUsedRect(forGlyphAt: index, effectiveRange: nil)
            let location = self.location(forGlyphAt: index)
            // The glyph's location is already on the text's baseline, the line's baseline offset included.
            let font = storage.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont ?? .systemFont(ofSize: NoteTypeface.bodySize)
            glyph.draw(x: origin.x + fragment.minX + location.x, baseline: origin.y + fragment.minY + location.y,
                       line: used.offsetBy(dx: origin.x, dy: origin.y), font: font)
        }
    }
}

/// The note editor's text: the whole note as one editable text view, styled as it's typed (Bear's way of editing
/// markdown). Markers are dimmed, or hidden except on the caret's block when `hideMarkdown` is on; list markers,
/// checkboxes and toggles are drawn; images, math, tables and dividers are drawn in place until the caret enters them.
struct NoteSourceView: NSViewRepresentable {
    var note: Note
    var controller: NoteSourceController
    var hideMarkdown: Bool
    /// Notes that exist; links to others show as broken.
    var knownNotes: Set<ID>
    var imageURL: (String) -> URL?
    /// The view's height, which the editor keeps in state so a change resizes the view.
    var height: CGFloat
    /// The typography settings when the view was made; a change restyles the whole note.
    var typography = NoteTypeface.signature
    var placeholder = "Start writing, or type \u{201C}/\u{201D} for blocks"
    var onChange: ([NoteBlock]) -> Void
    var onHeight: (CGFloat) -> Void
    /// ↑ on the first line: back to the title.
    var onExitTop: () -> Void
    var onOpenImage: (String) -> Void
    var onEditCaption: (ID) -> Void = { _ in }
    var onOpenNote: (ID) -> Void
    var onHoverNote: (ID?, CGRect) -> Void
    var onPasteImage: (Data, String) -> Void
    /// The "/" menu opened, moved or closed (nil).
    var onSlash: (NoteSlashMenu?) -> Void
    /// A key while the slash menu is open; true if the menu took it.
    var slashKey: (NoteKey) -> Bool
    /// "[[" typed, or ⇧⌘L: the range the link replaces and the caret's rect.
    var onLinkPicker: (NSRange, CGRect) -> Void
    /// Each heading's top in the view, by block ID.
    var onHeadings: ([ID: CGFloat]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NoteSourceTextView {
        let storage = NSTextStorage()
        let layout = NoteLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 600, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 2
        container.widthTracksTextView = false
        layout.addTextContainer(container)
        let view = NoteSourceTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 100), textContainer: container)
        let coordinator = context.coordinator
        coordinator.textView = view
        coordinator.parent = self
        controller.coordinator = coordinator
        view.coordinator = coordinator
        view.delegate = coordinator
        storage.delegate = coordinator
        view.isRichText = false
        view.importsGraphics = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isAutomaticLinkDetectionEnabled = false
        view.smartInsertDeleteEnabled = false
        view.textContainerInset = NSSize(width: 0, height: 0)
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.insertionPointColor = .controlAccentColor
        view.usesFindBar = true
        view.isIncrementalSearchingEnabled = true
        view.registerForDraggedTypes([.fileURL, .png, .tiff])
        // The view is as tall as the note and grows as you type; by default AppKit redraws all of it on every
        // resize. The text system already marks the lines that moved.
        view.layerContentsRedrawPolicy = .onSetNeedsDisplay
        view.layerContentsPlacement = .top
        coordinator.load(note)
        return view
    }

    func updateNSView(_ view: NoteSourceTextView, context: Context) {
        let coordinator = context.coordinator
        let old = coordinator.parent
        coordinator.parent = self
        if coordinator.heightPending, abs(height - coordinator.measuredHeight) < 0.5 {
            // The new height is in; once SwiftUI has laid the view out at it, scroll to the caret.
            coordinator.heightPending = false
            DispatchQueue.main.async { [weak view] in view?.flushScroll() }
        }
        controller.coordinator = coordinator
        view.placeholder = placeholder
        if coordinator.blocks != note.blocks, !coordinator.isEditing {
            coordinator.load(note)
        } else if old?.typography != typography {
            coordinator.restyleForTypography()
        } else if old?.hideMarkdown != hideMarkdown || old?.knownNotes != knownNotes {
            coordinator.restyleAll()
        } else {
            coordinator.refreshPendingImages()
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: NoteSourceTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? context.coordinator.width
        return CGSize(width: width, height: context.coordinator.measure(width: width))
    }

    static func dismantleNSView(_ view: NoteSourceTextView, coordinator: Coordinator) {
        coordinator.flushHeadings()
    }

    // MARK: - Coordinator

    final class Coordinator: NSObject, NSTextViewDelegate, NSTextStorageDelegate {
        var parent: NoteSourceView?
        weak var textView: NoteSourceTextView?
        /// The blocks the text was last parsed into, as the store has them.
        private(set) var blocks: [NoteBlock] = []
        private var items: [NoteSource.Item] = []
        private var folded: [Bool] = []
        /// What each block was last styled as, to restyle only what changed.
        private var looks: [Look] = []
        private var revealed: Int?
        /// Characters edited since the text was last parsed.
        private var edited: NSRange?
        /// True while handling an edit, so the store's update doesn't reload the text.
        private(set) var isEditing = false
        private(set) var width: CGFloat = 600
        var measuredHeight: CGFloat = 0
        /// Images that weren't downloaded yet, restyled once they are.
        private var pendingImages: Set<String> = []
        private var pictureCache: [String: NSImage] = [:]
        private var headingTask: DispatchWorkItem?
        private var slashOpen = false

        private struct Look: Equatable {
            var block: NoteBlock
            var folded: Bool
            var revealed: Bool
        }

        private var hideMarkdown: Bool { parent?.hideMarkdown ?? false }
        private var storage: NSTextStorage? { textView?.textStorage }

        // MARK: Loading and parsing

        /// Shows `note` from scratch: text written from its blocks, the caret kept where it was.
        func load(_ note: Note) {
            guard let textView, let storage else { return }
            let text = NoteSource.text(note.blocks)
            let selection = textView.selectedRange()
            blocks = note.blocks
            if storage.string != text {
                textView.undoManager?.removeAllActions(withTarget: storage)
                textView.undoManager?.removeAllActions(withTarget: textView)
                storage.beginEditing()
                storage.replaceCharacters(in: NSRange(location: 0, length: storage.length), with: text)
                storage.endEditing()
                let length = storage.length
                textView.setSelectedRange(NSRange(location: min(selection.location, length), length: 0))
            }
            edited = nil
            items = NoteSource.parse(text, previous: note.blocks)
            // The text came from these blocks, so they're the same ones; keep the store's copies (IDs and all).
            if items.count == note.blocks.count {
                for i in items.indices { items[i].block = note.blocks[i] }
            }
            looks = []
            restyleAll()
        }

        func restyleAll() {
            looks = []
            refresh(reparse: false)
        }

        /// The font, size or line height changed: everything is styled again, pictures included.
        func restyleForTypography() {
            pictureCache = [:]
            textView?.typingAttributes = Self.typing
            restyleAll()
        }

        /// Re-reads the text after an edit (or the caret moved, with `reparse` false) and restyles the blocks that changed.
        private func refresh(reparse: Bool) {
            guard let textView, let storage else { return }
            let text = storage.string
            if reparse {
                items = NoteSource.parse(text, previous: blocks)
            }
            folded = NoteBlock.hiddenByToggles(items.map(\.block))
            revealed = revealedIndex(textView.selectedRange())
            let newLooks = items.indices.map { Look(block: items[$0].block, folded: folded[$0], revealed: $0 == revealed) }
            var dirty = IndexSet()
            if looks.isEmpty {
                dirty.insert(integersIn: 0..<newLooks.count)
            } else {
                var head = 0
                while head < min(looks.count, newLooks.count), looks[head] == newLooks[head] { head += 1 }
                var tail = 0
                while tail < min(looks.count, newLooks.count) - head, looks[looks.count - 1 - tail] == newLooks[newLooks.count - 1 - tail] { tail += 1 }
                dirty.insert(integersIn: head..<max(head, newLooks.count - tail))
            }
            if let edited {
                for (i, item) in items.enumerated() where NSIntersectionRange(item.range, edited).length > 0
                    || NSLocationInRange(edited.location, NSRange(location: item.range.location, length: item.range.length + 1)) {
                    dirty.insert(i)
                }
            }
            edited = nil
            looks = newLooks
            guard !dirty.isEmpty else { return }
            let ns = text as NSString
            storage.beginEditing()
            for i in dirty where i < items.count { style(i, ns, storage) }
            storage.endEditing()
            textView.typingAttributes = Self.typing
            // Only the restyled blocks are drawn again: the view is as tall as the note, and redrawing all of it on
            // every keystroke made typing lag.
            if let layout = textView.layoutManager {
                for i in dirty where i < items.count {
                    let range = items[i].range
                    layout.invalidateDisplay(forCharacterRange: NSRange(location: range.location, length: min(range.length + 1, storage.length - range.location)))
                }
            }
            remeasure()
        }

        /// The block the caret is in, whose markers show (and whose image, math or table shows as source).
        private func revealedIndex(_ selection: NSRange) -> Int? {
            guard let i = itemIndex(at: selection.location) else { return nil }
            let item = items[i]
            guard NSMaxRange(selection) <= NSMaxRange(item.range) else { return nil }
            if item.block.kind == .image { return nil }
            return i
        }

        /// The block whose lines hold UTF-16 `location` (the end of a line counts as in it).
        func itemIndex(at location: Int) -> Int? {
            guard !items.isEmpty else { return nil }
            var lo = 0, hi = items.count - 1
            while lo < hi {
                let mid = (lo + hi + 1) / 2
                if items[mid].range.location <= location { lo = mid } else { hi = mid - 1 }
            }
            return lo
        }

        // MARK: Edits

        func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions, range editedRange: NSRange,
                         changeInLength delta: Int) {
            guard editedMask.contains(.editedCharacters) else { return }
            if var old = edited {
                // Earlier edits move with this one.
                if old.location >= editedRange.location { old.location = max(editedRange.location, old.location + delta) }
                edited = NSUnionRange(old, editedRange)
            } else {
                edited = editedRange
            }
            if NSMaxRange(edited!) > textStorage.length { edited!.length = max(0, textStorage.length - edited!.location) }
        }

        func textDidChange(_ notification: Notification) {
            guard let textView else { return }
            let single = edited.map { $0.length == 1 } ?? false
            refresh(reparse: true)
            let newBlocks = items.map(\.block)
            if newBlocks != blocks {
                blocks = newBlocks
                isEditing = true
                parent?.onChange(newBlocks)
                isEditing = false
            }
            scheduleHeadings()
            updateSlash()
            // "[[" just typed opens the note picker.
            let caret = textView.selectedRange()
            if single, caret.length == 0, caret.location >= 2,
               (storage!.string as NSString).substring(with: NSRange(location: caret.location - 2, length: 2)) == "[[",
               let i = itemIndex(at: caret.location), items[i].block.kind.isText {
                parent?.onLinkPicker(NSRange(location: caret.location - 2, length: 2), caretRect())
            }
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard edited == nil, let textView else { return }
            textView.typingAttributes = Self.typing
            if revealedIndex(textView.selectedRange()) != revealed { refresh(reparse: false) }
            if slashOpen { updateSlash() }
        }

        /// Keeps the caret out of what isn't drawn: the indent tabs, a drawn list marker, an image's markdown and
        /// blocks folded inside a toggle.
        func textView(_ textView: NSTextView, willChangeSelectionFromCharacterRange old: NSRange, toCharacterRange new: NSRange) -> NSRange {
            guard new.length == 0, edited == nil, let i = itemIndex(at: new.location) else { return new }
            let item = items[i]
            let p = new.location
            let movingLeft = old.length == 0 && p < old.location
            if i < folded.count, folded[i] {
                // Up to the end of the toggle line that hides it.
                var t = i - 1
                while t >= 0, folded[t] || items[t].block.level >= item.block.level { t -= 1 }
                guard t >= 0 else { return new }
                return NSRange(location: NSMaxRange(items[t].range), length: 0)
            }
            if item.block.kind == .image {
                let start = item.range.location, end = NSMaxRange(item.range)
                guard p > start, p < end else { return new }
                return NSRange(location: movingLeft ? start : end, length: 0)
            }
            let drawn: Bool = switch item.block.kind {
            case .bullet, .todo, .toggle, .quote: true
            default: false
            }
            let contentStart = drawn ? item.content : item.range.location + item.tabs
            guard p >= item.range.location, p < contentStart, contentStart <= NSMaxRange(item.range) else { return new }
            if movingLeft, old.location == contentStart, i > 0 {
                return NSRange(location: NSMaxRange(items[i - 1].range), length: 0)
            }
            return NSRange(location: contentStart, length: 0)
        }

        /// Text typed next to an image goes onto a line of its own, so the image's markdown stays whole.
        func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString string: String?) -> Bool {
            guard let string, !string.isEmpty, range.length == 0, edited == nil, let i = itemIndex(at: range.location),
                  items[i].block.kind == .image else { return true }
            let item = items[i]
            if range.location == NSMaxRange(item.range), !string.hasPrefix("\n") {
                DispatchQueue.main.async { self.replace([range], with: ["\n" + string], caret: range.location + 1 + (string as NSString).length) }
                return false
            }
            if range.location == item.range.location, !string.hasSuffix("\n") {
                DispatchQueue.main.async { self.replace([range], with: [string + "\n"], caret: range.location + (string as NSString).length) }
                return false
            }
            return true
        }

        /// Replaces several ranges as one undoable edit, then puts the caret at `caret` (in the new text).
        func replace(_ ranges: [NSRange], with strings: [String], caret: Int?) {
            guard let textView, let storage else { return }
            let order = ranges.indices.sorted { ranges[$0].location > ranges[$1].location }
            guard textView.shouldChangeText(inRanges: ranges.map { NSValue(range: $0) }, replacementStrings: strings) else { return }
            storage.beginEditing()
            for i in order {
                storage.replaceCharacters(in: ranges[i], with: NSAttributedString(string: strings[i], attributes: Self.typing))
            }
            storage.endEditing()
            if let caret { textView.setSelectedRange(NSRange(location: min(caret, storage.length), length: 0)) }
            textView.didChangeText()
            textView.scrollRangeToVisible(textView.selectedRange())
        }

        func focus(caret: Int?) {
            guard let textView, let storage else { return }
            DispatchQueue.main.async {
                textView.window?.makeFirstResponder(textView)
                let location = min(caret ?? storage.length, storage.length)
                textView.setSelectedRange(NSRange(location: location, length: 0))
                textView.scrollRangeToVisible(textView.selectedRange())
            }
        }

        // MARK: Keys

        /// The editor's keys: lists continue and end with Return, Tab nests, Backspace takes a marker off first.
        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            let event = NSApp.currentEvent
            let command = event?.modifierFlags.contains(.command) == true
            if slashOpen, let parent {
                let key: NoteKey? = switch selector {
                case #selector(NSResponder.moveUp(_:)): .up
                case #selector(NSResponder.moveDown(_:)): .down
                case #selector(NSResponder.insertNewline(_:)): .return
                case #selector(NSResponder.cancelOperation(_:)): .escape
                default: nil
                }
                if let key, parent.slashKey(key) { return true }
            }
            switch selector {
            case #selector(NSResponder.insertNewline(_:)):
                return command ? toggleTodo() : newline()
            case #selector(NSResponder.insertTab(_:)):
                return tab(outdent: false)
            case #selector(NSResponder.insertBacktab(_:)):
                return tab(outdent: true)
            case #selector(NSResponder.deleteBackward(_:)):
                return backspace()
            case #selector(NSResponder.deleteForward(_:)):
                return deleteForward()
            case #selector(NSResponder.moveUp(_:)):
                return moveUp()
            default:
                return false
            }
        }

        private var text: NSString { (storage?.string ?? "") as NSString }

        private func currentItem() -> (Int, NoteSource.Item)? {
            guard let textView, let i = itemIndex(at: textView.selectedRange().location) else { return nil }
            return (i, items[i])
        }

        private func newline() -> Bool {
            guard let textView, let (i, item) = currentItem() else { return false }
            let selection = textView.selectedRange()
            let block = item.block
            let tabs = String(repeating: "\t", count: item.tabs)
            let end = NSMaxRange(item.range)
            switch block.kind {
            case .code, .math:
                let lines = text.substring(with: item.range).components(separatedBy: "\n")
                let fence = block.kind == .code ? "```" : "$$"
                let closed = lines.count > 1 && lines.last!.trimmingCharacters(in: CharacterSet(charactersIn: "\t ")).hasPrefix(fence)
                let firstLineEnd = item.range.location + (lines[0] as NSString).length
                if !closed, selection.location == firstLineEnd, lines.count == 1 {
                    // Typing ``` (or $$) and Return closes the block and puts the caret inside it.
                    replace([selection], with: ["\n" + tabs + "\n" + tabs + fence], caret: selection.location + 1 + item.tabs)
                    return true
                }
                guard block.kind == .code, selection.location > firstLineEnd else { return false }
                // Code keeps the line's indentation.
                let lineStart = text.lineRange(for: NSRange(location: selection.location, length: 0)).location
                let line = text.substring(with: NSRange(location: lineStart, length: selection.location - lineStart))
                let indent = String(line.prefix { $0 == " " || $0 == "\t" })
                replace([selection], with: ["\n" + indent], caret: nil)
                return true
            case .bullet, .num, .todo, .toggle, .quote:
                let content = NSRange(location: item.content, length: end - item.content)
                if content.length == 0 {
                    // Return on an empty item: out one level, then out of the list.
                    if item.tabs > 0 {
                        replace([NSRange(location: item.range.location, length: 1)], with: [""], caret: nil)
                    } else {
                        replace([NSRange(location: item.range.location, length: item.content - item.range.location)], with: [""], caret: item.range.location)
                    }
                    return true
                }
                guard selection.location >= item.content else { return false }
                var marker = text.substring(with: item.marker)
                var level = item.tabs
                var at = selection
                switch block.kind {
                case .num:
                    let digits = marker.prefix { $0.isNumber }
                    marker = "\((Int(digits) ?? 0) + 1)" + marker.dropFirst(digits.count)
                case .todo:
                    marker = marker.replacingOccurrences(of: "[x]", with: "[ ]").replacingOccurrences(of: "[X]", with: "[ ]")
                    if !marker.hasSuffix(" ") { marker += " " }
                case .toggle where selection.location == end:
                    if block.collapsed == true {
                        // A new toggle after this one's hidden children.
                        var last = i
                        while last + 1 < items.count, items[last + 1].block.level > block.level { last += 1 }
                        at = NSRange(location: NSMaxRange(items[last].range), length: 0)
                    } else {
                        // Inside an open toggle: its first child.
                        marker = ""
                        level += 1
                    }
                default: break
                }
                let insert = "\n" + String(repeating: "\t", count: level) + marker
                replace([at], with: [insert], caret: at.location + (insert as NSString).length)
                return true
            case .p where item.tabs > 0:
                if item.content == end {
                    replace([NSRange(location: item.range.location, length: 1)], with: [""], caret: nil)
                } else {
                    replace([selection], with: ["\n" + tabs], caret: nil)
                }
                return true
            default:
                return false
            }
        }

        /// ⌘↩ ticks the checklist item the caret is on.
        private func toggleTodo() -> Bool {
            guard let (_, item) = currentItem(), item.block.kind == .todo else { return false }
            let box = text.range(of: item.block.done == true ? "[x]" : "[ ]", options: [.literal, .caseInsensitive], range: item.marker)
            guard box.location != NSNotFound else { return false }
            let selection = textView?.selectedRange()
            replace([box], with: [item.block.done == true ? "[ ]" : "[x]"], caret: selection?.location)
            return true
        }

        /// Tab nests the selected blocks (and what's inside them) one level deeper, under the block before; ⇧Tab
        /// brings them out. In code it inserts spaces; in a table it moves to the next cell.
        private func tab(outdent: Bool) -> Bool {
            guard let textView, let (first, item) = currentItem() else { return false }
            let selection = textView.selectedRange()
            switch item.block.kind {
            case .code:
                if outdent { return true }
                replace([selection], with: ["    "], caret: nil)
                return true
            case .table:
                if !outdent, let cell = nextCell(in: text, after: NSMaxRange(selection), limit: NSMaxRange(item.range)) {
                    textView.setSelectedRange(cell)
                }
                return true
            default: break
            }
            let last = itemIndex(at: NSMaxRange(selection)) ?? first
            var end = last
            while end + 1 < items.count, items[end + 1].block.level > items[last].block.level { end += 1 }
            let chosen = Array(first...end)
            if outdent {
                let ranges = chosen.filter { items[$0].tabs > 0 }.map { NSRange(location: items[$0].range.location, length: 1) }
                guard !ranges.isEmpty else { return true }
                let shift = ranges.filter { $0.location < selection.location }.count
                replace(ranges, with: ranges.map { _ in "" }, caret: nil)
                textView.setSelectedRange(NSRange(location: max(0, selection.location - shift), length: selection.length - (ranges.count - shift)))
            } else {
                // Only as deep as one level under the block before.
                guard first > 0, items[first].block.level <= items[first - 1].block.level, items[first].block.level < NoteSource.maxLevel else { return true }
                let ranges = chosen.map { NSRange(location: items[$0].range.location, length: 0) }
                replace(ranges, with: ranges.map { _ in "\t" }, caret: nil)
                textView.setSelectedRange(NSRange(location: selection.location + 1, length: selection.length + max(0, ranges.count - 1)))
            }
            return true
        }

        private func backspace() -> Bool {
            guard let textView, let (i, item) = currentItem() else { return false }
            let selection = textView.selectedRange()
            guard selection.length == 0 else { return false }
            let p = selection.location
            // A `where` on a case with several patterns guards only the last one, so these check the caret in the body.
            switch item.block.kind {
            case .image:
                if p == NSMaxRange(item.range) {
                    deleteLine(item)
                    return true
                }
            case .bullet, .num, .todo, .toggle, .quote:
                if p == item.content {
                    replace([NSRange(location: item.range.location + item.tabs, length: item.content - item.range.location - item.tabs)], with: [""],
                            caret: item.range.location + item.tabs)
                    return true
                }
            case .h1, .h2, .h3:
                if p == item.content && hideMarkdown {
                    replace([item.marker], with: [""], caret: item.marker.location)
                    return true
                }
            default: break
            }
            if p == item.range.location + item.tabs, item.tabs > 0 {
                replace([NSRange(location: item.range.location, length: 1)], with: [""], caret: p - 1)
                return true
            }
            // Backspace at the start of the line after an image selects nothing and keeps the image whole.
            if p == item.range.location, i > 0, items[i - 1].block.kind == .image, item.range.length > 0 {
                textView.setSelectedRange(NSRange(location: NSMaxRange(items[i - 1].range), length: 0))
                return true
            }
            return false
        }

        private func deleteForward() -> Bool {
            guard let textView, let (_, item) = currentItem() else { return false }
            let selection = textView.selectedRange()
            guard selection.length == 0, item.block.kind == .image, selection.location == item.range.location else { return false }
            deleteLine(item)
            return true
        }

        /// Removes a whole block's lines, with the line break before (or after) them.
        private func deleteLine(_ item: NoteSource.Item) {
            var range = item.range
            if range.location > 0 {
                range.location -= 1
                range.length += 1
            } else if NSMaxRange(range) < text.length {
                range.length += 1
            }
            replace([range], with: [""], caret: range.location)
        }

        private func moveUp() -> Bool {
            guard let textView, let layout = textView.layoutManager, layout.numberOfGlyphs > 0 else {
                parent?.onExitTop()
                return true
            }
            let selection = textView.selectedRange()
            let glyph = layout.glyphIndexForCharacter(at: min(selection.location, max(0, text.length - 1)))
            let line = layout.lineFragmentRect(forGlyphAt: min(glyph, layout.numberOfGlyphs - 1), effectiveRange: nil)
            let first = layout.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil)
            guard selection.location == 0 || (line.minY <= first.minY && text.length > 0 && selection.location <= text.length) else { return false }
            if selection.location == 0 || line.minY <= first.minY {
                parent?.onExitTop()
                return true
            }
            return false
        }

        /// Tab in a table: the text of the cell after `location`, skipping the alignment row; nil after the last.
        private func nextCell(in ns: NSString, after location: Int, limit: Int) -> NSRange? {
            var i = location
            while i < limit {
                let pipe = ns.range(of: "|", options: .literal, range: NSRange(location: i, length: limit - i))
                guard pipe.location != NSNotFound else { return nil }
                i = pipe.location + 1
                let line = ns.lineRange(for: pipe)
                let lineEnd = min(limit, line.location + (ns.substring(with: line).hasSuffix("\n") ? line.length - 1 : line.length))
                let escaped = pipe.location > 0 && ns.character(at: pipe.location - 1) == 92
                guard i < lineEnd, !escaped, !NoteTable.isAlignmentRow(ns.substring(with: line).trimmingCharacters(in: CharacterSet(charactersIn: "\t"))) else { continue }
                let next = ns.range(of: "|", options: .literal, range: NSRange(location: i, length: lineEnd - i))
                let end = next.location == NSNotFound ? lineEnd : next.location
                let cell = ns.substring(with: NSRange(location: i, length: end - i))
                let lead = cell.prefix { $0 == " " }.utf16.count
                let trimmed = cell.trimmingCharacters(in: .whitespaces)
                return trimmed.isEmpty
                    ? NSRange(location: i + min(1, cell.utf16.count), length: 0)
                    : NSRange(location: i + lead, length: trimmed.utf16.count)
            }
            return nil
        }

        // MARK: Slash menu and blocks from outside

        private func updateSlash() {
            guard let textView, let (_, item) = currentItem() else { return close() }
            let selection = textView.selectedRange()
            guard item.block.kind == .p, selection.length == 0, selection.location == NSMaxRange(item.range),
                  let match = item.block.text.wholeMatch(of: /\/(\S*)/) else { return close() }
            let query = match.1.lowercased()
            let kinds = NoteBlock.Kind.allCases.filter { $0 != .p && ($0.title.lowercased().contains(query) || $0.rawValue.hasPrefix(query)) }
            slashOpen = true
            parent?.onSlash(NoteSlashMenu(items: kinds, rect: caretRect()))

            func close() {
                if slashOpen {
                    slashOpen = false
                    parent?.onSlash(nil)
                }
            }
        }

        func closeSlash() {
            slashOpen = false
        }

        /// The slash menu (or "Turn into") picked `kind`: the line's "/query" goes and the line becomes that block.
        func apply(_ kind: NoteBlock.Kind) {
            guard let textView, let (_, item) = currentItem() else { return }
            slashOpen = false
            let tabs = String(repeating: "\t", count: item.tabs)
            let body = NSRange(location: item.range.location + item.tabs, length: item.range.length - item.tabs)
            let current = item.block.text
            let keep = current.hasPrefix("/") ? "" : current.replacingOccurrences(of: "\n", with: NoteSource.lineBreak)
            let replacement: String
            var caret: Int
            switch kind {
            case .code:
                replacement = "```\n" + tabs + keep + "\n" + tabs + "```"
                caret = body.location + 4 + item.tabs + (keep as NSString).length
            case .math:
                replacement = "$$\n" + tabs + keep + "\n" + tabs + "$$"
                caret = body.location + 3 + item.tabs + (keep as NSString).length
            case .table:
                let table = NoteTable.template.components(separatedBy: "\n").joined(separator: "\n" + tabs)
                replacement = table
                caret = body.location + 2
            case .hr:
                replacement = "---\n" + tabs + keep
                caret = body.location + 4 + item.tabs + (keep as NSString).length
            case .image:
                return
            default:
                let marker = NoteSource.marker(for: kind)
                replacement = marker + keep
                caret = body.location + (replacement as NSString).length
            }
            replace([body], with: [replacement], caret: caret)
            _ = textView
        }

        func insertImages(_ names: [String]) {
            guard let textView, !names.isEmpty else { return }
            let selection = textView.selectedRange()
            let (_, item) = currentItem() ?? (0, items.first!)
            let lines = names.map { "![](\(NoteSource.imageScheme):\($0))" }.joined(separator: "\n")
            // An empty paragraph (or a "/image" one) becomes the image; otherwise it goes after the caret's block.
            if item.block.kind == .p, item.block.text.isEmpty || item.block.text.hasPrefix("/") {
                replace([item.range], with: [lines + "\n"], caret: item.range.location + (lines as NSString).length + 1)
            } else {
                let end = NSMaxRange(item.range)
                replace([NSRange(location: end, length: 0)], with: ["\n" + lines + "\n"], caret: end + (lines as NSString).length + 2)
            }
            _ = selection
        }

        func caretRect() -> CGRect {
            guard let textView, let layout = textView.layoutManager, let container = textView.textContainer else { return .zero }
            let location = textView.selectedRange().location
            if layout.numberOfGlyphs == 0 || location >= text.length {
                let extra = layout.extraLineFragmentRect
                if extra.height > 0 { return extra.offsetBy(dx: textView.textContainerOrigin.x, dy: textView.textContainerOrigin.y) }
            }
            let glyphs = layout.glyphRange(forCharacterRange: NSRange(location: min(location, max(0, text.length - 1)), length: text.length > 0 ? 1 : 0),
                                           actualCharacterRange: nil)
            var rect = layout.boundingRect(forGlyphRange: glyphs, in: container)
            if location >= text.length { rect.origin.x = rect.maxX }
            rect.size.width = 1
            return rect.offsetBy(dx: textView.textContainerOrigin.x, dy: textView.textContainerOrigin.y)
        }

        func offset(of id: ID) -> CGFloat? {
            guard let textView, let layout = textView.layoutManager, let item = items.first(where: { $0.block.id == id }),
                  item.range.location < text.length || text.length == 0 else { return nil }
            guard layout.numberOfGlyphs > 0 else { return 0 }
            let glyph = layout.glyphIndexForCharacter(at: min(item.range.location, text.length - 1))
            return layout.lineFragmentRect(forGlyphAt: min(glyph, layout.numberOfGlyphs - 1), effectiveRange: nil).minY + textView.textContainerOrigin.y
        }

        func blockOffsets() -> [ID: CGFloat] {
            guard let textView, let layout = textView.layoutManager, layout.numberOfGlyphs > 0 else { return [:] }
            var offsets: [ID: CGFloat] = [:]
            for item in items where item.range.location < text.length {
                let glyph = min(layout.glyphIndexForCharacter(at: item.range.location), layout.numberOfGlyphs - 1)
                offsets[item.block.id] = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY + textView.textContainerOrigin.y
            }
            return offsets
        }

        private func scheduleHeadings() {
            headingTask?.cancel()
            let task = DispatchWorkItem { [weak self] in self?.flushHeadings() }
            headingTask = task
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: task)
        }

        func flushHeadings() {
            headingTask?.cancel()
            var offsets: [ID: CGFloat] = [:]
            for item in items where [.h1, .h2, .h3].contains(item.block.kind) {
                if let y = offset(of: item.block.id) { offsets[item.block.id] = y }
            }
            parent?.onHeadings(offsets)
        }

        // MARK: Size

        func measure(width: CGFloat) -> CGFloat {
            guard let textView, let layout = textView.layoutManager, let container = textView.textContainer else { return 0 }
            // SwiftUI can probe with widths the view is never shown at; laying the whole note out for them is wasted.
            guard width >= 120 else { return measuredHeight }
            if abs(width - self.width) > 0.5 {
                // A long note keeps its old wrapping while the width is changing (the sidebar sliding in or out, a
                // window being resized), and wraps once it settles: laying it all out on every frame stalls the animation.
                if self.width > 0, measuredHeight > 0, text.length > Self.liveResizeLimit {
                    widthWork?.cancel()
                    let work = DispatchWorkItem { [weak self] in self?.settle(width: width) }
                    widthWork = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
                    return measuredHeight
                }
                apply(width: width)
            }
            layout.ensureLayout(for: container)
            let height = ceil(max(layout.usedRect(for: container).maxY, layout.extraLineFragmentRect.maxY)) + 4
            measuredHeight = height
            return height
        }

        /// A new height was reported and the view hasn't been given it yet.
        var heightPending = false

        /// Notes longer than this (in UTF-16 units) wrap again only once a resize settles.
        static let liveResizeLimit = 2_000
        private var widthWork: DispatchWorkItem?

        private func apply(width: CGFloat) {
            guard let container = textView?.textContainer else { return }
            self.width = width
            container.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
            pictureCache = [:]
            restyleWidthDependent()
        }

        /// The width stopped changing: wrap the text there and resize the view to fit.
        private func settle(width: CGFloat) {
            widthWork = nil
            let target = textView.map { $0.frame.width >= 120 ? $0.frame.width : width } ?? width
            guard abs(target - self.width) > 0.5 else { return }
            apply(width: target)
            remeasure()
        }

        /// The view was laid out at a width it wasn't last measured at: wrap there, and report the new height.
        func frameWidthChanged(_ width: CGFloat) {
            guard width >= 120, abs(width - self.width) > 0.5 else { return }
            _ = measure(width: width)
            remeasure()
        }

        /// After a change that can move the text's height, tells the editor so the view is resized.
        private func remeasure() {
            guard let textView, let layout = textView.layoutManager, let container = textView.textContainer else { return }
            layout.ensureLayout(for: container)
            let height = ceil(max(layout.usedRect(for: container).maxY, layout.extraLineFragmentRect.maxY)) + 4
            guard abs(height - (parent?.height ?? 0)) > 0.5 else { return }
            measuredHeight = height
            heightPending = true
            let parent = parent
            DispatchQueue.main.async { parent?.onHeight(height) }
        }

        private func restyleWidthDependent() {
            guard let storage, !items.isEmpty else { return }
            let ns = storage.string as NSString
            storage.beginEditing()
            for i in items.indices where [.image, .hr, .table, .math].contains(items[i].block.kind) { style(i, ns, storage) }
            storage.endEditing()
        }

        func refreshPendingImages() {
            guard !pendingImages.isEmpty, let parent, let storage else { return }
            let ready = pendingImages.filter { parent.imageURL($0) != nil }
            guard !ready.isEmpty else { return }
            pendingImages.subtract(ready)
            let ns = storage.string as NSString
            storage.beginEditing()
            for i in items.indices where items[i].block.image.map(ready.contains) == true { style(i, ns, storage) }
            storage.endEditing()
            remeasure()
        }

        // MARK: Styling

        /// A plain paragraph's attributes, for typed text. Built again after a typography setting changes.
        static var typing: [NSAttributedString.Key: Any] {
            if let typingCache, typingCache.signature == NoteTypeface.signature { return typingCache.attributes }
            let (size, weight, line, _, after) = NoteMetrics.text(.p)
            let attributes: [NSAttributedString.Key: Any] = [.font: NoteTypeface.platformFont(size: size, weight: weight), .foregroundColor: NoteInk.text,
                    .paragraphStyle: paragraph(first: NoteMetrics.gutter, head: NoteMetrics.gutter, line: line, before: 0, after: after),
                    .baselineOffset: NoteTypeface.baselineOffset(size: size, line: line)]
            typingCache = (NoteTypeface.signature, attributes)
            return attributes
        }

        private static var typingCache: (signature: String, attributes: [NSAttributedString.Key: Any])?

        static func paragraph(first: CGFloat, head: CGFloat, line: CGFloat?, before: CGFloat, after: CGFloat, tail: CGFloat = 0,
                              alignment: NSTextAlignment = .natural) -> NSParagraphStyle {
            let style = NSMutableParagraphStyle()
            style.firstLineHeadIndent = first
            style.headIndent = head
            style.tailIndent = tail
            if let line {
                style.minimumLineHeight = line
                style.maximumLineHeight = line
            }
            style.paragraphSpacingBefore = before
            style.paragraphSpacing = after
            style.alignment = alignment
            return style
        }

        private static let foldedStyle: NSParagraphStyle = {
            let style = NSMutableParagraphStyle()
            style.minimumLineHeight = 0.1
            style.maximumLineHeight = 0.1
            return style
        }()

        private var dim: NSColor { .tertiaryLabelColor }

        /// Styles block `i` from scratch.
        private func style(_ i: Int, _ ns: NSString, _ storage: NSTextStorage) {
            let item = items[i]
            var range = item.range
            if NSMaxRange(range) < ns.length { range.length += 1 }  // its line break
            guard NSMaxRange(range) <= ns.length else { return }
            let block = item.block
            let shown = i == revealed
            let x0 = NoteMetrics.gutter + CGFloat(block.level) * NoteMetrics.indent
            storage.setAttributes(Self.typing, range: range)
            if i < folded.count, folded[i] {
                storage.addAttributes([.paragraphStyle: Self.foldedStyle, .font: NSFont.systemFont(ofSize: 1)], range: range)
                hide(item.range, ns, storage)
                return
            }
            switch block.kind {
            case .code: styleCode(item, ns, storage, x0: x0, shown: shown)
            case .math:
                if shown || !styleMath(item, ns, storage, x0: x0) { styleFenced(item, ns, storage, x0: x0, shown: true, highlight: nil) }
            case .table:
                if shown || !styleTable(item, ns, storage, x0: x0) { styleTableSource(item, ns, storage, x0: x0) }
            case .image: styleImage(item, ns, storage, x0: x0)
            case .hr: styleDivider(item, ns, storage, x0: x0, shown: shown)
            default: styleText(item, ns, storage, x0: x0, shown: shown, range: range)
            }
            if item.tabs > 0 { storage.addAttribute(.noteHidden, value: true, range: NSRange(location: item.range.location, length: item.tabs)) }
        }

        /// Hides every character in `range` but the line breaks.
        private func hide(_ range: NSRange, _ ns: NSString, _ storage: NSTextStorage) {
            var start = range.location
            let end = NSMaxRange(range)
            while start < end {
                let found = ns.range(of: "\n", options: .literal, range: NSRange(location: start, length: end - start))
                let stop = found.location == NSNotFound ? end : found.location
                if stop > start { storage.addAttribute(.noteHidden, value: true, range: NSRange(location: start, length: stop - start)) }
                start = stop + 1
            }
        }

        /// Draws `glyph` in place of `range`'s first character and hides the rest.
        private func draw(_ glyph: NoteGlyph, over range: NSRange, _ ns: NSString, _ storage: NSTextStorage) {
            guard range.length > 0 else { return }
            storage.addAttribute(.noteGlyph, value: glyph, range: NSRange(location: range.location, length: 1))
            if range.length > 1 { hide(NSRange(location: range.location + 1, length: range.length - 1), ns, storage) }
        }

        private func lines(_ range: NSRange, _ ns: NSString) -> [NSRange] {
            var out: [NSRange] = []
            var start = range.location
            let end = NSMaxRange(range)
            while true {
                let found = ns.range(of: "\n", options: .literal, range: NSRange(location: start, length: end - start))
                if found.location == NSNotFound {
                    out.append(NSRange(location: start, length: end - start))
                    return out
                }
                out.append(NSRange(location: start, length: found.location - start))
                start = found.location + 1
            }
        }

        /// A line's range with its line break, when it has one.
        private func withBreak(_ line: NSRange, _ ns: NSString) -> NSRange {
            NSMaxRange(line) < ns.length ? NSRange(location: line.location, length: line.length + 1) : line
        }

        private func styleText(_ item: NoteSource.Item, _ ns: NSString, _ storage: NSTextStorage, x0: CGFloat, shown: Bool, range: NSRange) {
            let block = item.block
            let kind = block.kind
            let metrics = NoteMetrics.text(kind)
            let markersShown = !hideMarkdown || shown
            let font = NoteTypeface.platformFont(size: metrics.size, weight: metrics.weight)
            let content = NSRange(location: item.content, length: NSMaxRange(item.range) - item.content)
            let spans = NoteInline.spans(ns, content)
            // Inline math drawn as a picture can be taller than a line.
            var line = metrics.line
            var maths: [(NoteInline.Span, MathRenderer.Rendered)] = []
            if !shown {
                for span in spans where span.kind == .math {
                    if let rendered = MathRenderer.render(ns.substring(with: span.inner), fontSize: metrics.size * 1.08, display: false) {
                        maths.append((span, rendered))
                        line = max(line, ceil(rendered.image.size.height + 10))
                    }
                }
            }
            var first = x0, head = x0
            let markerFont = NoteTypeface.platformFont(size: 13, weight: .semibold)
            switch kind {
            case .h1, .h2, .h3:
                if markersShown {
                    let width = (ns.substring(with: item.marker) as NSString).size(withAttributes: [.font: markerFont]).width
                    first = max(0, x0 - width - 2)
                }
            case .bullet, .todo, .toggle: head = x0 + NoteMetrics.marker
            case .num:
                head = x0 + (ns.substring(with: item.marker) as NSString).size(withAttributes: [.font: font]).width
            case .quote:
                first = x0
                head = x0 + NoteMetrics.quote
            default: break
            }
            let style = Self.paragraph(first: first, head: head, line: line, before: metrics.before, after: metrics.after)
            let color: NSColor = switch kind {
            case .quote: NoteInk.quote
            case .h1, .h2, .h3: NoteInk.heading
            default: NoteInk.text
            }
            storage.addAttributes([.font: font, .foregroundColor: color, .paragraphStyle: style,
                                   .baselineOffset: NoteTypeface.baselineOffset(size: metrics.size, line: line)], range: range)

            let marker = item.marker
            switch kind {
            case .h1, .h2, .h3:
                storage.addAttributes([.font: markerFont, .foregroundColor: dim, .baselineOffset: NoteTypeface.baselineOffset(size: metrics.size, line: line)],
                                      range: marker)
                if !markersShown { storage.addAttribute(.noteHidden, value: true, range: marker) }
            case .bullet:
                draw(NoteGlyph(.bullet(level: block.level), size: NSSize(width: NoteMetrics.marker, height: 10)), over: marker, ns, storage)
            case .todo:
                draw(NoteGlyph(.checkbox(done: block.done == true), size: NSSize(width: NoteMetrics.marker, height: 10)), over: marker, ns, storage)
            case .toggle:
                draw(NoteGlyph(.toggle(open: block.collapsed != true), size: NSSize(width: NoteMetrics.marker, height: 10)), over: marker, ns, storage)
            case .quote:
                draw(NoteGlyph(.quote, size: NSSize(width: NoteMetrics.quote, height: 10)), over: marker, ns, storage)
                storage.addAttribute(.noteQuote, value: true, range: range)
            case .num:
                storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: marker)
            default:
                if marker.length > 0 {  // the "\" that escapes a paragraph
                    storage.addAttribute(.foregroundColor, value: dim, range: marker)
                    if !markersShown { storage.addAttribute(.noteHidden, value: true, range: marker) }
                }
            }
            styleInline(spans, maths: maths, ns, storage, size: metrics.size, weight: metrics.weight, markersShown: markersShown, shown: shown)
            if kind == .todo, block.done == true, content.length > 0 {
                storage.addAttributes([.foregroundColor: NSColor.tertiaryLabelColor, .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                                       .strikethroughColor: NSColor.tertiaryLabelColor], range: content)
            }
        }

        private func styleInline(_ spans: [NoteInline.Span], maths: [(NoteInline.Span, MathRenderer.Rendered)], _ ns: NSString, _ storage: NSTextStorage,
                                 size: CGFloat, weight: PlatformFont.Weight, markersShown: Bool, shown: Bool) {
            // Fonts first: bold and italic can overlap, so each character's traits are gathered before setting fonts.
            var traits: [Int: (bold: Bool, italic: Bool, code: Bool)] = [:]
            for span in spans {
                for k in span.inner.location..<NSMaxRange(span.inner) {
                    var t = traits[k] ?? (false, false, false)
                    switch span.kind {
                    case .bold: t.bold = true
                    case .italic: t.italic = true
                    case .code: t.code = true
                    default: continue
                    }
                    traits[k] = t
                }
            }
            if !traits.isEmpty {
                for (k, t) in traits {
                    let font = NoteTypeface.platformFont(size: t.code ? size * 0.88 : size, weight: t.bold ? NoteTypeface.boldWeight(over: weight) : weight,
                                                         italic: t.italic, monospaced: t.code)
                    storage.addAttribute(.font, value: font, range: NSRange(location: k, length: 1))
                }
            }
            for span in spans {
                switch span.kind {
                case .code:
                    storage.addAttribute(.backgroundColor, value: NoteReaderText.codeBackgroundColor, range: span.inner)
                    storage.addAttribute(.foregroundColor, value: NoteInk.code, range: span.inner)
                case .strike:
                    storage.addAttributes([.strikethroughStyle: NSUnderlineStyle.single.rawValue, .foregroundColor: NSColor.secondaryLabelColor], range: span.inner)
                case .highlight:
                    storage.addAttribute(.backgroundColor, value: NoteInk.highlight, range: span.inner)
                case .noteLink:
                    let known = span.target.map { parent?.knownNotes.contains($0) ?? true } ?? false
                    var attributes: [NSAttributedString.Key: Any] = [
                        .foregroundColor: known ? NSColor.controlAccentColor : NSColor.tertiaryLabelColor,
                    ]
                    if known, let target = span.target { attributes[.noteLink] = target }
                    storage.addAttributes(attributes, range: span.inner)
                case .link:
                    var attributes: [NSAttributedString.Key: Any] = [.foregroundColor: NSColor.controlAccentColor]
                    if let target = span.target, let url = URL(string: target) { attributes[.noteURL] = url }
                    storage.addAttributes(attributes, range: span.inner)
                case .math where shown:
                    storage.addAttribute(.foregroundColor, value: NSColor.systemPurple, range: span.inner)
                default: break
                }
                for marker in span.markers {
                    storage.addAttribute(.foregroundColor, value: dim, range: marker)
                    if !markersShown { storage.addAttribute(.noteHidden, value: true, range: marker) }
                }
                // A note link's ID is never shown.
                if let hidden = span.alwaysHidden { storage.addAttribute(.noteHidden, value: true, range: hidden) }
            }
            for (span, rendered) in maths {
                let image = NoteReaderText.tinted(rendered.image)
                draw(NoteGlyph(.math(image, descent: rendered.descent), size: image.size), over: span.whole, ns, storage)
            }
        }

        private func styleCode(_ item: NoteSource.Item, _ ns: NSString, _ storage: NSTextStorage, x0: CGFloat, shown: Bool) {
            styleFenced(item, ns, storage, x0: x0, shown: shown, highlight: item.block.lang ?? .plaintext)
        }

        /// A code block, or math or a table as source: fence lines dim (hidden with Hide Markdown, unless the caret is
        /// in the block), the lines between in a box.
        private func styleFenced(_ item: NoteSource.Item, _ ns: NSString, _ storage: NSTextStorage, x0: CGFloat, shown: Bool, highlight: CodeLanguage?) {
            let all = lines(item.range, ns)
            let tag = NoteBlockTag()
            let codeSize: CGFloat = 13.5
            let mono = NoteTypeface.platformFont(size: codeSize, monospaced: true)
            let fenceFont = NoteTypeface.platformFont(size: 12, weight: .medium, monospaced: true)
            let fence = item.block.kind == .code ? "```" : "$$"
            let closed = all.count > 1 && ns.substring(with: all.last!).trimmingCharacters(in: CharacterSet(charactersIn: "\t ")).hasPrefix(fence)
            let inset = x0 + NoteMetrics.codePadding
            let bodyLine: CGFloat = 21
            let fencesShown = !hideMarkdown || shown
            for (n, line) in all.enumerated() {
                let isFence = n == 0 || (closed && n == all.count - 1)
                let isFirst = n == 0, isLast = n == all.count - 1
                let lineHeight: CGFloat = isFence ? (fencesShown ? 18 : 6) : bodyLine
                let style = Self.paragraph(first: inset, head: inset, line: lineHeight, before: isFirst ? 14 : 0, after: isLast ? 16 : 0,
                                           tail: -NoteMetrics.codePadding)
                let full = withBreak(line, ns)
                storage.addAttributes([.font: isFence ? fenceFont : mono, .foregroundColor: isFence ? dim : NSColor.labelColor, .paragraphStyle: style,
                                       .baselineOffset: isFence ? 0 : NoteTypeface.baselineOffset(size: codeSize, line: bodyLine, monospaced: true),
                                       .noteCodeBlock: tag], range: full)
                if isFence {
                    let tabs = ns.substring(with: line).prefix { $0 == "\t" }.count
                    if tabs > 0 { storage.addAttribute(.noteHidden, value: true, range: NSRange(location: line.location, length: tabs)) }
                    if !fencesShown { hide(line, ns, storage) }
                }
            }
            guard let highlight, highlight != .plaintext, all.count > 1 else { return }
            let bodyLines = closed ? Array(all.dropFirst().dropLast()) : Array(all.dropFirst())
            guard let firstBody = bodyLines.first, let lastBody = bodyLines.last else { return }
            let body = NSRange(location: firstBody.location, length: NSMaxRange(lastBody) - firstBody.location)
            for (range, token) in CodeHighlighter.tokens(ns.substring(with: body), highlight) where NSMaxRange(range) <= body.length {
                storage.addAttribute(.foregroundColor, value: NoteColors.token(token), range: NSRange(location: body.location + range.location, length: range.length))
            }
        }

        /// The space a picture block takes: `height` tall, with room above and below.
        private func pictureParagraphs(_ item: NoteSource.Item, _ ns: NSString, _ storage: NSTextStorage, height: CGFloat,
                                       x0: CGFloat, alignment: NSTextAlignment = .natural) {
            let all = lines(item.range, ns)
            for (n, line) in all.enumerated() {
                let full = withBreak(line, ns)
                if n == 0 {
                    storage.addAttribute(.paragraphStyle, value: Self.paragraph(first: x0, head: x0, line: height + 16, before: 4, after: 6, alignment: alignment),
                                         range: full)
                } else {
                    storage.addAttributes([.paragraphStyle: Self.foldedStyle, .font: NSFont.systemFont(ofSize: 1)], range: full)
                }
            }
        }

        private var columnWidth: CGFloat { max(80, width - 4) }

        private func styleMath(_ item: NoteSource.Item, _ ns: NSString, _ storage: NSTextStorage, x0: CGFloat) -> Bool {
            let latex = item.block.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !latex.isEmpty, let rendered = MathRenderer.render(latex, fontSize: NoteTypeface.bodySize * 1.25, display: true) else { return false }
            var image = NoteReaderText.tinted(rendered.image)
            let available = columnWidth - x0
            if image.size.width > available {
                let scaled = NSImage(size: NSSize(width: available, height: image.size.height * available / image.size.width))
                let source = image
                scaled.lockFocusFlipped(false)
                source.draw(in: NSRect(origin: .zero, size: scaled.size))
                scaled.unlockFocus()
                image = scaled
            }
            let body = NSRange(location: item.range.location + item.tabs, length: item.range.length - item.tabs)
            pictureParagraphs(item, ns, storage, height: image.size.height, x0: x0, alignment: .center)
            draw(NoteGlyph(.picture(image, name: nil, caption: nil), size: image.size), over: body, ns, storage)
            return true
        }

        private func styleTable(_ item: NoteSource.Item, _ ns: NSString, _ storage: NSTextStorage, x0: CGFloat) -> Bool {
            let available = columnWidth - x0
            let key = "table|\(available)|\(item.block.text)|\(parent?.knownNotes.count ?? 0)"
            let image: NSImage
            if let hit = pictureCache[key] {
                image = hit
            } else {
                guard let rendered = NoteReaderText.tableImage(item.block.text, width: available, isKnownNote: { [weak self] in self?.parent?.knownNotes.contains($0) ?? true })
                else { return false }
                pictureCache[key] = rendered
                image = rendered
            }
            let body = NSRange(location: item.range.location + item.tabs, length: item.range.length - item.tabs)
            pictureParagraphs(item, ns, storage, height: image.size.height, x0: x0)
            draw(NoteGlyph(.picture(image, name: nil, caption: nil), size: image.size), over: body, ns, storage)
            return true
        }

        private func styleTableSource(_ item: NoteSource.Item, _ ns: NSString, _ storage: NSTextStorage, x0: CGFloat) {
            let mono = NoteTypeface.platformFont(size: 13.5, monospaced: true)
            let all = lines(item.range, ns)
            for (n, line) in all.enumerated() {
                let style = Self.paragraph(first: x0, head: x0, line: 22, before: n == 0 ? 6 : 0, after: n == all.count - 1 ? 10 : 0)
                storage.addAttributes([.font: mono, .paragraphStyle: style, .baselineOffset: NoteTypeface.baselineOffset(size: 13.5, line: 22, monospaced: true)],
                                      range: withBreak(line, ns))
                let tabs = ns.substring(with: line).prefix { $0 == "\t" }.count
                if tabs > 0 { storage.addAttribute(.noteHidden, value: true, range: NSRange(location: line.location, length: tabs)) }
                // Pipes and the alignment row are markup.
                var search = NSRange(location: line.location, length: line.length)
                while search.length > 0 {
                    let pipe = ns.range(of: "|", options: .literal, range: search)
                    guard pipe.location != NSNotFound else { break }
                    storage.addAttribute(.foregroundColor, value: dim, range: pipe)
                    search = NSRange(location: NSMaxRange(pipe), length: NSMaxRange(line) - NSMaxRange(pipe))
                }
                if NoteTable.isAlignmentRow(ns.substring(with: line).trimmingCharacters(in: CharacterSet(charactersIn: "\t"))) {
                    storage.addAttribute(.foregroundColor, value: dim, range: line)
                }
            }
        }

        private func styleImage(_ item: NoteSource.Item, _ ns: NSString, _ storage: NSTextStorage, x0: CGFloat) {
            let body = NSRange(location: item.range.location + item.tabs, length: item.range.length - item.tabs)
            let available = min(columnWidth - x0, 720)
            let caption = item.block.text.isEmpty ? nil : item.block.text
            let captionHeight: CGFloat = caption == nil ? 0 : 24
            guard let name = item.block.image, let url = parent?.imageURL(name) else {
                if let name = item.block.image { pendingImages.insert(name) }
                let size = NSSize(width: min(available, 320), height: 64)
                pictureParagraphs(item, ns, storage, height: size.height - 16, x0: x0)
                draw(NoteGlyph(.placeholder(item.block.image == nil ? "No image" : "Image not available yet"), size: size), over: body, ns, storage)
                return
            }
            let key = "image|\(name)"
            let image: NSImage
            if let hit = pictureCache[key] {
                image = hit
            } else if let preview = NoteImages.preview(at: url) {
                image = NSImage(cgImage: preview, size: NSSize(width: CGFloat(preview.width) / 2, height: CGFloat(preview.height) / 2))
                pictureCache[key] = image
            } else {
                let size = NSSize(width: min(available, 320), height: 64)
                pictureParagraphs(item, ns, storage, height: size.height - 16, x0: x0)
                draw(NoteGlyph(.placeholder("Image can\u{2019}t be shown"), size: size), over: body, ns, storage)
                return
            }
            let width = min(available, image.size.width)
            let height = image.size.height * width / max(1, image.size.width)
            pictureParagraphs(item, ns, storage, height: height + captionHeight, x0: x0)
            draw(NoteGlyph(.picture(image, name: name, caption: caption), size: NSSize(width: width, height: height + captionHeight)), over: body, ns, storage)
        }

        private func styleDivider(_ item: NoteSource.Item, _ ns: NSString, _ storage: NSTextStorage, x0: CGFloat, shown: Bool) {
            let style = Self.paragraph(first: x0, head: x0, line: 26, before: 4, after: 8)
            storage.addAttributes([.paragraphStyle: style, .foregroundColor: dim], range: withBreak(item.range, ns))
            guard !shown else { return }
            let body = NSRange(location: item.range.location + item.tabs, length: item.range.length - item.tabs)
            draw(NoteGlyph(.divider, size: NSSize(width: max(20, columnWidth - x0), height: 10)), over: body, ns, storage)
        }

        // MARK: Clicks

        /// What's drawn under `point` (in the text view), with the character it stands for.
        func glyph(at point: NSPoint) -> (NoteGlyph, Int)? {
            guard let textView, let layout = textView.layoutManager, let container = textView.textContainer, let storage, storage.length > 0 else { return nil }
            let inner = NSPoint(x: point.x - textView.textContainerOrigin.x, y: point.y - textView.textContainerOrigin.y)
            var fraction: CGFloat = 0
            let glyphIndex = layout.glyphIndex(for: inner, in: container, fractionOfDistanceThroughGlyph: &fraction)
            for candidate in [glyphIndex, glyphIndex + 1] where candidate < layout.numberOfGlyphs {
                let index = layout.characterIndexForGlyph(at: candidate)
                guard index < storage.length, let glyph = storage.attribute(.noteGlyph, at: index, effectiveRange: nil) as? NoteGlyph else { continue }
                // A glyph's location is from its line fragment's origin, as when it's drawn: the used rect starts at
                // the text's indent.
                let fragment = layout.lineFragmentRect(forGlyphAt: candidate, effectiveRange: nil)
                let location = layout.location(forGlyphAt: candidate)
                let rect = NSRect(x: fragment.minX + location.x, y: fragment.minY, width: glyph.size.width, height: fragment.height)
                if rect.insetBy(dx: -2, dy: -2).contains(inner) { return (glyph, index) }
            }
            return nil
        }

        /// A note link or web link under `point`, with its rect in the view.
        func link(at point: NSPoint) -> (Any, NSRange, CGRect)? {
            guard let textView, let layout = textView.layoutManager, let container = textView.textContainer, let storage, storage.length > 0 else { return nil }
            let inner = NSPoint(x: point.x - textView.textContainerOrigin.x, y: point.y - textView.textContainerOrigin.y)
            let glyphIndex = layout.glyphIndex(for: inner, in: container)
            guard layout.boundingRect(forGlyphRange: NSRange(location: glyphIndex, length: 1), in: container).contains(inner) else { return nil }
            let index = layout.characterIndexForGlyph(at: glyphIndex)
            var range = NSRange()
            let value: Any? = storage.attribute(.noteLink, at: index, effectiveRange: &range) ?? storage.attribute(.noteURL, at: index, effectiveRange: &range)
            guard let value else { return nil }
            let rect = layout.boundingRect(forGlyphRange: layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil), in: container)
            return (value, range, rect.offsetBy(dx: textView.textContainerOrigin.x, dy: textView.textContainerOrigin.y))
        }

        /// A click on a checkbox, toggle arrow, image, math or table. True if it was handled.
        func click(at point: NSPoint, count: Int) -> Bool {
            if let (glyph, index) = glyph(at: point), let i = itemIndex(at: index) {
                let item = items[i]
                switch glyph.kind {
                case .checkbox:
                    let box = text.range(of: item.block.done == true ? "[x]" : "[ ]", options: [.literal, .caseInsensitive], range: item.marker)
                    guard box.location != NSNotFound else { return true }
                    let selection = textView?.selectedRange()
                    replace([box], with: [item.block.done == true ? "[ ]" : "[x]"], caret: nil)
                    if let selection { textView?.setSelectedRange(selection) }
                    return true
                case .toggle:
                    var changed = blocks
                    guard i < changed.count else { return true }
                    changed[i].collapsed = changed[i].collapsed == true ? nil : true
                    items[i].block.collapsed = changed[i].collapsed
                    blocks = changed
                    isEditing = true
                    parent?.onChange(changed)
                    isEditing = false
                    refresh(reparse: false)
                    // A caret left inside the folded blocks moves to the toggle.
                    if let textView, let caretItem = itemIndex(at: textView.selectedRange().location), caretItem < folded.count, folded[caretItem] {
                        textView.setSelectedRange(NSRange(location: NSMaxRange(item.range), length: 0))
                    }
                    scheduleHeadings()
                    return true
                case let .picture(_, name, _):
                    if let name {
                        parent?.onOpenImage(name)
                    } else {
                        // Math or a table: the caret goes in, which shows its source.
                        textView?.window?.makeFirstResponder(textView)
                        let target = item.block.kind == .math ? min(NSMaxRange(item.range), item.content + 1) : item.content
                        textView?.setSelectedRange(NSRange(location: target, length: 0))
                    }
                    return true
                case .math:
                    textView?.window?.makeFirstResponder(textView)
                    textView?.setSelectedRange(NSRange(location: index + 1, length: 0))
                    return true
                case .divider, .placeholder:
                    return false
                default:
                    return false
                }
            }
            if count == 1, let (value, _, _) = link(at: point) {
                if let id = value as? String {
                    parent?.onOpenNote(id)
                    return true
                }
                if let url = value as? URL {
                    NSWorkspace.shared.open(url)
                    return true
                }
            }
            return false
        }

        func imageBlock(at point: NSPoint) -> NoteBlock? {
            guard let (glyph, index) = glyph(at: point), glyph.imageName != nil, let i = itemIndex(at: index) else { return nil }
            return items[i].block
        }

        func deleteBlock(_ id: ID) {
            guard let item = items.first(where: { $0.block.id == id }) else { return }
            deleteLine(item)
        }

        /// Rewrites an image block's caption.
        func setCaption(_ id: ID, _ caption: String) {
            guard let item = items.first(where: { $0.block.id == id }), item.block.kind == .image else { return }
            let range = NoteSource.imageCaption(text, NSRange(location: item.content, length: NSMaxRange(item.range) - item.content))
            replace([range], with: [caption.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "]", with: "")], caret: nil)
        }
    }
}

/// The note text view: the editor's keys and clicks, pasting and dropping images, and link hovering.
final class NoteSourceTextView: NSTextView {
    weak var coordinator: NoteSourceView.Coordinator?
    var placeholder = ""
    private var hoveredRange: NSRange?

    /// A scroll to the caret waits until the view has its new height: the editor learns it a moment after an edit,
    /// and scrolling a view that's still too short moved the page (pasting jumped away from the caret).
    private var pendingScroll: NSRange?

    override func scrollRangeToVisible(_ range: NSRange) {
        pendingScroll = range
        DispatchQueue.main.async { [weak self] in self?.flushScroll() }
        // In case the height never arrives (it didn't change after all, or the view went away).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.flushScroll(force: true) }
    }

    func flushScroll(force: Bool = false) {
        guard let range = pendingScroll, force || coordinator?.heightPending != true else { return }
        pendingScroll = nil
        guard NSMaxRange(range) <= (textStorage?.length ?? 0) else { return }
        super.scrollRangeToVisible(range)
    }

    /// The text wraps at the width the view is given, which can differ from the last width SwiftUI measured it at.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        coordinator?.frameWidthChanged(newSize.width)
    }

    /// Typing registers undo actions that point at this view without retaining it; they go with the view.
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow !== window, let undoManager = window?.undoManager {
            undoManager.removeAllActions(withTarget: self)
            if let textStorage { undoManager.removeAllActions(withTarget: textStorage) }
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if event.modifierFlags.intersection([.shift, .command, .option]).isEmpty, coordinator?.click(at: point, count: event.clickCount) == true {
            return
        }
        super.mouseDown(with: event)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self && $0.options.contains(.mouseMoved) }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let link = coordinator?.link(at: point)
        let glyph = coordinator?.glyph(at: point)
        let clickable: Bool = {
            guard let glyph = glyph?.0 else { return false }
            switch glyph.kind {
            case .checkbox, .toggle, .picture, .math: return true
            default: return false
            }
        }()
        if link != nil || clickable {
            NSCursor.pointingHand.set()
        } else {
            super.mouseMoved(with: event)
        }
        report(link)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        report(nil)
    }

    /// Tells the editor when the pointer moves onto or off a note link.
    private func report(_ link: (Any, NSRange, CGRect)?) {
        let id = link?.0 as? String
        let range = id == nil ? nil : link?.1
        guard range != hoveredRange else { return }
        hoveredRange = range
        coordinator?.parent?.onHoverNote(id, link?.2 ?? .zero)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self, event.modifierFlags.contains(.command),
              let key = event.charactersIgnoringModifiers?.lowercased() else { return super.performKeyEquivalent(with: event) }
        let shift = event.modifierFlags.contains(.shift)
        if event.isCommand("v", keyCode: 9), pasteImage() { return true }
        if shift, key == "l" {
            coordinator?.parent?.onLinkPicker(selectedRange(), coordinator?.caretRect() ?? .zero)
            return true
        }
        let markers: (String, String, String)? = switch (shift, key) {
        case (false, "b"): ("**", "**", "text")
        case (false, "i"): ("*", "*", "text")
        case (false, "e"): ("`", "`", "code")
        case (false, "k"): ("[", "](https://)", "link")
        case (true, "x"): ("~~", "~~", "text")
        case (true, "m"): ("$", "$", "x^2")
        case (true, "h"): ("==", "==", "text")
        default: nil
        }
        guard let markers else { return super.performKeyEquivalent(with: event) }
        wrap(markers.0, markers.1, placeholder: markers.2)
        return true
    }

    // MARK: Pasteboard

    static let sourceType = NSPasteboard.PasteboardType("com.quorrelapps.myself.note-source")

    /// Copies the selection as markdown, plus the editor's own text for pasting back into a note.
    override func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        let source = (string as NSString).substring(with: selectedRange())
        guard !source.isEmpty else { return false }
        pboard.declareTypes([.string, Self.sourceType], owner: nil)
        let blocks = NoteSource.parse(source).map(\.block)
        let markdown = blocks.count == 1 && blocks[0].kind == .p ? source.replacingOccurrences(of: NoteSource.lineBreak, with: "\n") : NoteBlock.markdown(blocks)
        pboard.setString(markdown, forType: .string)
        pboard.setString(source, forType: Self.sourceType)
        return true
    }

    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string, Self.sourceType] }

    override func paste(_ sender: Any?) {
        if pasteImage() { return }
        if !paste(from: .general) { super.paste(sender) }
    }

    /// Pastes the pasteboard's text: the editor's own as is, HTML (a web page's tables, lists and bold) and other
    /// text as markdown. False when it has no text.
    @discardableResult
    func paste(from pasteboard: NSPasteboard) -> Bool {
        if let source = pasteboard.string(forType: Self.sourceType) {
            insertText(source, replacementRange: selectedRange())
            return true
        }
        let html = NotePaste.markdown(fromHTMLIn: pasteboard)
        guard var text = html ?? pasteboard.string(forType: .string) else { return false }
        text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        if html == nil { text = NotePaste.tablesFromTabs(text) }
        if text.contains("\n") {
            // Markdown from elsewhere: its lists, nesting and fences in the editor's own form.
            let blocks = NoteBlock.blocks(fromMarkdown: text)
            if !blocks.isEmpty { text = NoteSource.text(blocks) }
        }
        insertText(text, replacementRange: selectedRange())
        return true
    }

    override func pasteAsPlainText(_ sender: Any?) { paste(sender) }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(paste(_:)), NoteImages.fromPasteboard(.general) != nil { return true }
        return super.validateUserInterfaceItem(item)
    }

    private func pasteImage() -> Bool {
        guard let image = NoteImages.fromPasteboard(.general) else { return false }
        coordinator?.parent?.onPasteImage(image.data, image.ext)
        return true
    }

    // MARK: Dropping images

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        if Self.images(in: sender.draggingPasteboard).isEmpty { return super.draggingEntered(sender) }
        return .copy
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let files = Self.images(in: sender.draggingPasteboard)
        guard !files.isEmpty else { return super.performDragOperation(sender) }
        let point = convert(sender.draggingLocation, from: nil)
        setSelectedRange(NSRange(location: characterIndexForInsertion(at: point), length: 0))
        window?.makeFirstResponder(self)
        for file in files { coordinator?.parent?.onPasteImage(file.data, file.ext) }
        return true
    }

    private static func images(in pasteboard: NSPasteboard) -> [(data: Data, ext: String)] {
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] else { return [] }
        return urls.compactMap { NoteImages.read($0) }
    }

    // MARK: Image menu

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        let point = convert(event.locationInWindow, from: nil)
        guard let block = coordinator?.imageBlock(at: point) else { return menu }
        let items: [NSMenuItem] = [
            NSMenuItem(title: "Open Image", action: #selector(openImageItem(_:)), keyEquivalent: ""),
            NSMenuItem(title: "Edit Caption\u{2026}", action: #selector(editCaptionItem(_:)), keyEquivalent: ""),
            NSMenuItem(title: "Delete Image", action: #selector(deleteImageItem(_:)), keyEquivalent: ""),
            .separator(),
        ]
        for (n, item) in items.enumerated() {
            item.target = self
            item.representedObject = block.id
            if n == 0 { item.representedObject = block.image }
            menu.insertItem(item, at: n)
        }
        return menu
    }

    @objc private func openImageItem(_ item: NSMenuItem) {
        if let name = item.representedObject as? String { coordinator?.parent?.onOpenImage(name) }
    }

    @objc private func editCaptionItem(_ item: NSMenuItem) {
        guard let id = item.representedObject as? ID, let coordinator else { return }
        let current = coordinator.blocks.first { $0.id == id }?.text ?? ""
        let alert = NSAlert()
        alert.messageText = "Image Caption"
        alert.informativeText = "Shown under the image."
        let field = NSTextField(string: current)
        field.frame = NSRect(x: 0, y: 0, width: 280, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard let window else { return }
        alert.beginSheetModal(for: window) { response in
            if response == .alertFirstButtonReturn { coordinator.setCaption(id, field.stringValue) }
        }
    }

    @objc private func deleteImageItem(_ item: NSMenuItem) {
        if let id = item.representedObject as? ID { coordinator?.deleteBlock(id) }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty || string == "\n", !placeholder.isEmpty else { return }
        let attributes = NoteSourceView.Coordinator.typing
        let font = attributes[.font] as? NSFont ?? .systemFont(ofSize: NoteTypeface.bodySize)
        let origin = NSPoint(x: textContainerOrigin.x + NoteMetrics.gutter + (textContainer?.lineFragmentPadding ?? 0),
                             y: textContainerOrigin.y + (NoteTypeface.lineHeight(NoteTypeface.bodySize) - font.ascender + font.descender) / 2)
        (placeholder as NSString).draw(at: origin, withAttributes: [.font: font, .foregroundColor: NSColor.placeholderTextColor])
    }
}

extension NSTextView {
    /// Wraps the selection in markdown markers, or unwraps it if they're already there.
    func wrap(_ before: String, _ after: String, placeholder: String) {
        let ns = string as NSString
        let r = selectedRange()
        let b = (before as NSString).length, a = (after as NSString).length
        if r.location >= b, NSMaxRange(r) + a <= ns.length,
           ns.substring(with: NSRange(location: r.location - b, length: b)) == before,
           ns.substring(with: NSRange(location: NSMaxRange(r), length: a)) == after {
            let inner = ns.substring(with: r)
            let outer = NSRange(location: r.location - b, length: r.length + b + a)
            insertText(inner, replacementRange: outer)
            setSelectedRange(NSRange(location: outer.location, length: r.length))
            return
        }
        let inner = r.length > 0 ? ns.substring(with: r) : placeholder
        insertText(before + inner + after, replacementRange: r)
        setSelectedRange(NSRange(location: r.location + b, length: (inner as NSString).length))
    }
}

#else

/// iOS and iPadOS: the note's markdown in a plain text editor.
struct NoteSourceView: View {
    var note: Note
    var controller: NoteSourceController
    var hideMarkdown: Bool
    var knownNotes: Set<ID>
    var imageURL: (String) -> URL?
    var height: CGFloat
    var typography = NoteTypeface.signature
    var placeholder = "Start writing"
    var onChange: ([NoteBlock]) -> Void
    var onHeight: (CGFloat) -> Void
    var onExitTop: () -> Void
    var onOpenImage: (String) -> Void
    var onEditCaption: (ID) -> Void = { _ in }
    var onOpenNote: (ID) -> Void
    var onHoverNote: (ID?, CGRect) -> Void
    var onPasteImage: (Data, String) -> Void
    var onSlash: (NoteSlashMenu?) -> Void
    var slashKey: (NoteKey) -> Bool
    var onLinkPicker: (NSRange, CGRect) -> Void
    var onHeadings: ([ID: CGFloat]) -> Void

    @State private var text = ""

    var body: some View {
        TextField(placeholder, text: $text, axis: .vertical)
            .font(NoteTypeface.font(size: NoteTypeface.bodySize))
            .lineSpacing(NoteTypeface.lineSpacing(size: NoteTypeface.bodySize, bengali: false))
            .onAppear { text = NoteSource.text(note.blocks) }
            .onChange(of: text) {
                let blocks = NoteSource.parse(text, previous: note.blocks).map(\.block)
                if blocks != note.blocks { onChange(blocks) }
            }
    }
}

#endif

/// Inline markdown in the editor's text, with where each part sits, for styling (`NoteMarkdown` renders it).
enum NoteInline {
    enum Kind { case code, math, noteLink, link, bold, italic, strike, highlight }

    struct Span {
        var kind: Kind
        var whole: NSRange
        /// The text between the markers.
        var inner: NSRange
        var markers: [NSRange]
        /// Hidden even when markers show: a note link's "|id".
        var alwaysHidden: NSRange?
        /// A note link's ID or a web link's URL.
        var target: String?
    }

    private static let patterns: [(Kind, NSRegularExpression)] = {
        func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
        return [
            (.code, re(#"`([^`\n]+)`"#)),
            (.math, re(#"(?<![\\$])\$([^$\n]+)\$(?!\$)"#)),
            (.noteLink, re(#"\[\[([^\]|\n]+)(\|[\w-]+)\]\]"#)),
            (.link, re(#"(?<!\[)\[([^\[\]\n]+)\]\((https?://[^)\s]+)\)"#)),
            // Bold closes on the last two stars of a run, so `***both***` and `**bold *italic***` leave the
            // single star to italic, whose stars may touch a bold marker's but not stand alone beside another.
            (.bold, re(#"\*\*(?=\S)([^\n]+?)(?<=\S)\*\*(?!\*)"#)),
            (.italic, re(#"(?<!\w)(?<!(?<!\*)\*)\*(?=[^\s*])([^*\n]+?)(?<=[^\s*])\*(?!\*(?!\*))(?!\w)"#)),
            (.strike, re(#"~~(?=\S)([^\n]+?)(?<=\S)~~"#)),
            (.highlight, re(#"==(?=\S)([^\n]+?)(?<=\S)=="#)),
        ]
    }()

    static func spans(_ ns: NSString, _ range: NSRange) -> [Span] {
        guard range.length > 0 else { return [] }
        let text = ns.substring(with: range)
        // Fast path: nothing that could be markup.
        guard text.contains(where: { "`$[*~=".contains($0) }) else { return [] }
        var out: [Span] = []
        var taken: [NSRange] = []  // code and math, which nothing else styles inside
        let local = text as NSString
        let shift = range.location
        func moved(_ r: NSRange) -> NSRange { r.location == NSNotFound ? r : NSRange(location: r.location + shift, length: r.length) }
        for (kind, regex) in patterns {
            for match in regex.matches(in: text, range: NSRange(location: 0, length: local.length)) {
                let whole = moved(match.range)
                if taken.contains(where: { NSIntersectionRange($0, whole).length > 0 }) { continue }
                let inner = moved(match.range(at: 1))
                var span = Span(kind: kind, whole: whole, inner: inner, markers: [])
                switch kind {
                case .noteLink:
                    let id = moved(match.range(at: 2))
                    span.markers = [NSRange(location: whole.location, length: 2), NSRange(location: NSMaxRange(whole) - 2, length: 2)]
                    span.alwaysHidden = id
                    span.target = ns.substring(with: NSRange(location: id.location + 1, length: id.length - 1))
                case .link:
                    let url = moved(match.range(at: 2))
                    span.markers = [NSRange(location: whole.location, length: 1),
                                    NSRange(location: NSMaxRange(inner), length: NSMaxRange(whole) - NSMaxRange(inner))]
                    span.target = ns.substring(with: url)
                default:
                    let open = inner.location - whole.location
                    span.markers = [NSRange(location: whole.location, length: open),
                                    NSRange(location: NSMaxRange(inner), length: NSMaxRange(whole) - NSMaxRange(inner))]
                }
                if kind == .code || kind == .math { taken.append(whole) }
                out.append(span)
            }
        }
        return out
    }
}
