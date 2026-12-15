import SwiftUI
import UniformTypeIdentifiers

/// The editor for one note: its header (icon, cover, breadcrumb, title) above the whole note as one text view
/// (`NoteSourceView`), the way Bear edits markdown, and a status bar.
///
/// The text view holds the note's markdown and parses it back into blocks after each edit, so the note is still
/// stored, synced and exported as blocks.
struct NoteEditor: View {
    var note: Note
    var isFresh: Bool
    /// The Notes page's list toggle; nil in a note's own window, which has no list.
    var showsBrowser: Binding<Bool>?
    /// The list is a page of its own (Notes), so the toggle is a Back button rather than a sidebar switch.
    var backToList = false
    var onDuplicate: () -> Void
    var onDelete: () -> Void

    @Environment(AppStore.self) private var store
    @Environment(\.undoManager) private var undoManager
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #else
    /// An image opened from reader mode.
    @State private var viewingImage: String?
    #endif
    @State private var source = NoteSourceController()
    @State private var titleFocus: NoteFocusRequest?
    @State private var sourceHeight: CGFloat = 0
    @State private var slash: NoteSlashMenu?
    @State private var paperWidth: CGFloat = 780
    @State private var scrollHeight: CGFloat = 0
    /// Width of the editor, which decides whether the side rail fits.
    @State private var editorWidth: CGFloat = 0
    @AppStorage(PrefKey.paperWidth) private var paperWidthSetting = PaperWidth.comfortable
    /// Bear's "Hide Markdown": markers show only on the block being typed in.
    @AppStorage(PrefKey.hideMarkdown) private var hideMarkdown = true
    /// Read so the editor draws again when Settings › Typography changes; the fonts read them through
    /// `NoteTypeface`.
    @AppStorage(PrefKey.noteFont) private var fontFamily = NoteFontFamily.system.rawValue
    @AppStorage(PrefKey.noteFontSize) private var fontSize = Double(NoteTypeface.defaultSize)
    @AppStorage(PrefKey.noteLineHeight) private var lineHeight = Double(NoteTypeface.defaultLineHeight)
    /// The toolbar's sidebar button: hides the rail even when it fits.
    @AppStorage(PrefKey.noteSidebar) private var sidebarOn = true
    /// Pointer over the top of the note, which shows Add icon / Add cover.
    @State private var headerHover = HoverState()
    /// The open panel for an image from the "/" menu.
    @State private var choosingImage = false
    /// The "[[" note picker: the range the link replaces, and the caret's rect to show it at.
    @State private var linkPicker: NoteLinkPicker?
    @State private var linkPickerRect: CGRect = .zero
    /// The note link under the pointer, once it has rested there (`NoteLinkPreview`).
    @State private var hoveredLink: NoteLinkHover?
    @State private var linkHoverTask: Task<Void, Never>?
    /// The note text's position in the scroll area, for placing link previews and scrolling to headings.
    @State private var textOrigin = NoteLinkOrigin()
    /// Where each heading sits in the text, so the side rail's outline can scroll to it.
    @State private var headings: [ID: CGFloat] = [:]
    /// The page's scroll offset (y) and top inset (x), kept out of SwiftUI state so scrolling doesn't redraw the editor.
    @State private var scrollOffset = NoteLinkOrigin()
    @State private var scrollPosition = ScrollPosition()
    /// Image files an edit deleted, kept so an undo that brings the image back can write the file again.
    @State private var releasedImages = ReleasedImages()
    /// The scroll area, where link previews are drawn so the page can't clip them.
    static let linkSpace = "noteLinks"

    /// The note as the store has it now; `note` can lag behind within one event.
    private var current: Note { store.notes.first { $0.id == note.id } ?? note }
    private var size: CGFloat { NoteTypeface.bodySize }
    /// Reader mode: everything renders, nothing can be changed.
    fileprivate var reading: Bool { current.isReading }

    /// The rail beside the note ("On this page", links), when the editor is wide enough for it; otherwise links
    /// show under the note. A note's own window has no list beside it, so the rail fits in a narrower window.
    private var showsRail: Bool { sidebarOn && railFits }
    private var railFits: Bool { editorWidth >= (showsBrowser == nil ? 760 : 980) }

    /// Space between the paper's edge and the text.
    private var paperInset: CGFloat { paperWidth < 640 ? 28 : 56 }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                ScrollView {
                    paper
                        // Settings › Paper width decides the measure.
                        .frame(maxWidth: paperWidthSetting.note)
                        .padding(.horizontal, paperInset)
                        .padding(.top, current.hasCover ? 0 : 40)
                        // The paper reaches the bottom of the window however short the note is.
                        .frame(minHeight: max(0, scrollHeight - 18), alignment: .top)
                        .background {
                            UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22, style: .continuous)
                                .fill(Palette.surface)
                                .shadow(color: Color(red: 30 / 255, green: 30 / 255, blue: 70 / 255).opacity(0.08), radius: 20, y: 10)
                                .overlay {
                                    UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
                                }
                        }
                        .padding(.horizontal, paperWidth < 640 ? 12 : 28)
                        .padding(.top, 18)
                        .frame(maxWidth: .infinity)
                }
                .scrollPosition($scrollPosition)
                .onScrollGeometryChange(for: CGPoint.self) { CGPoint(x: $0.contentInsets.top, y: $0.contentOffset.y) } action: { scrollOffset.point = $1 }
                // Only the breakpoints the page uses are kept, so resizing (the sidebar sliding in) doesn't redraw the editor
                // on every frame.
                .onGeometryChange(for: CGFloat.self) { $0.size.width < 560 ? 500 : $0.size.width < 640 ? 600 : 780 } action: { paperWidth = $0 }
                .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded() } action: { scrollHeight = $0 }
                .onScrollPhaseChange { _, phase in if phase.isScrolling { hoverLink(nil, rect: .zero) } }
                .coordinateSpace(.named(Self.linkSpace))
                .overlay(alignment: .topLeading) {
                    if let hoveredLink { NoteLinkPreviewPlacement(hover: hoveredLink) }
                }
                if showsRail {
                    NoteSideRail(note: current, onOpen: followLink) { id in
                        // The text's top in the scroll content, plus the heading's place in it, brought to the top
                        // of the visible area (below any inset).
                        guard let y = reading ? headings[id] : source.offset(of: id) ?? headings[id] else { return }
                        let inset = scrollOffset.point.x
                        let target = max(-inset, scrollOffset.point.y + textOrigin.point.y + y - inset - 12)
                        withAnimation(.smooth) { scrollPosition.scrollTo(y: target) }
                    }
                    .frame(width: 236)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            // Nothing scrolls under the toolbar: views drawn in their own layer (a clipped icon tile) were painted
            // over the toolbar's edge effect, on top of the breadcrumb.
            .clipped()
            .onGeometryChange(for: CGFloat.self) { $0.size.width >= 980 ? 980 : $0.size.width >= 760 ? 760 : 0 } action: { editorWidth = $0 }
            Divider()
            statusBar
        }
        .scapeBackground(height: 260)
        .toolbar { toolbar }
        .onAppear {
            if isFresh && !reading { titleFocus = NoteFocusRequest(caret: nil) }
        }
        .fileImporter(isPresented: $choosingImage, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            guard let urls = try? result.get() else { return }
            let names = urls.compactMap { url -> String? in
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                return NoteImages.read(url).flatMap { store.addNoteImage($0.data, ext: $0.ext) }
            }
            source.insertImages(names)
        }
        #if !os(macOS)
        .sheet(isPresented: Binding(get: { viewingImage != nil }, set: { if !$0 { viewingImage = nil } })) {
            if let viewingImage { NavigationStack { NoteImageViewer(name: viewingImage) } }
        }
        #endif
    }

    // MARK: Page

    private var paper: some View {
        let category = store.noteCategory(note.categoryID)
        let book = note.bookID.flatMap(store.book)
        // Links whose note is gone show as broken; the note list is only read if this note has links.
        let known = note.blocks.contains { NoteMarkdown.mayHaveLink($0.text) } ? Set(store.noteSummaries.map(\.id)) : []
        return VStack(alignment: .leading, spacing: 0) {
            NoteLookHeader(note: current, bleed: paperInset, editable: !reading, hover: headerHover)
                .onHover { headerHover.isOn = $0 }
            HStack(spacing: 6) {
                ColorDot(color: book?.color ?? category?.color ?? Palette.ink3, size: 8)
                Text(book?.displayTitle ?? category?.name ?? "Uncategorized").lineLimit(1)
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                Text(note.displayTitle).lineLimit(1)
            }
            .font(.system(size: 12))
            .foregroundStyle(Palette.ink3)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onHover { headerHover.isOn = $0 }

            if reading {
                NoteReaderView(note: current, imageURL: imageURL, onOpenImage: openImage, isKnownNote: { known.contains($0) },
                               onOpenNote: followLink, onHoverNote: { id, rect in hoverLink(id, rect: rect.offsetBy(dx: textOrigin.point.x, dy: textOrigin.point.y)) },
                               onHeadings: { if headings != $0 { headings = $0 } }, typography: "\(fontFamily)|\(fontSize)|\(lineHeight)")
                    .onGeometryChange(for: CGPoint.self) { $0.frame(in: .named(Self.linkSpace)).origin } action: { textOrigin.point = $0 }
                Color.clear.frame(height: 40)
                if !showsRail { NoteLinksSection(noteID: note.id, onOpen: followLink) }
                Color.clear.frame(height: 120)
            } else {
                NoteTextView(text: Binding(get: { current.title }, set: { title in store.editNote(note.id) { $0.title = title.replacingOccurrences(of: "\n", with: "") } }),
                             font: NoteTypeface.platformFont(size: size * 2.1, weight: .bold),
                             lineSpacing: size * 0.25,
                             placeholder: "Untitled",
                             focus: titleFocus,
                             onKey: titleKey)
                    .padding(.bottom, 4)
                    .onHover { headerHover.isOn = $0 }

                HStack(spacing: 10) {
                    if note.bookID != nil {
                        NoteLocationField(text: Binding(get: { current.location ?? "" }, set: { value in
                            store.editNote(note.id) { $0.location = value.isEmpty ? nil : value }
                        }))
                    }
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        Text("Edited \(NoteDates.ago(note.editedAt, now: context.date)) · \(note.wordCount) words")
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(Palette.ink3)
                .padding(.bottom, 22)

                text(known: known)

                Color.clear
                    .frame(height: 160)
                    .contentShape(Rectangle())
                    .onTapGesture { source.focus(caret: nil) }

                if !showsRail {
                    NoteLinksSection(noteID: note.id, onOpen: followLink)
                        .padding(.bottom, 48)
                }
            }
        }
    }

    private func text(known: Set<ID>) -> some View {
        NoteSourceView(note: current, controller: source, hideMarkdown: hideMarkdown, knownNotes: known, imageURL: imageURL,
                       height: sourceHeight, typography: "\(fontFamily)|\(fontSize)|\(lineHeight)",
                       onChange: change,
                       onHeight: { sourceHeight = $0 },
                       onExitTop: { titleFocus = NoteFocusRequest(caret: nil) },
                       onOpenImage: openImage,
                       onOpenNote: followLink,
                       onHoverNote: { id, rect in hoverLink(id, rect: rect.offsetBy(dx: textOrigin.point.x, dy: textOrigin.point.y)) },
                       onPasteImage: { data, ext in
                           if let name = store.addNoteImage(data, ext: ext) { source.insertImages([name]) }
                       },
                       onSlash: { slash = $0 },
                       slashKey: slashKey,
                       onLinkPicker: openLinkPicker,
                       onHeadings: { if headings != $0 { headings = $0 } })
            // The text hangs into the paper's margin by the gutter, where heading markers sit.
            .padding(.leading, -NoteMetrics.gutter)
            .frame(minHeight: sourceHeight, alignment: .top)
            .onGeometryChange(for: CGPoint.self) { $0.frame(in: .named(Self.linkSpace)).origin } action: { textOrigin.point = $0 }
            .overlay(alignment: .topLeading) {
                if let slash, !slash.items.isEmpty {
                    SlashMenuView(menu: slash) { pickSlash($0) }
                        .offset(x: max(0, slash.rect.minX - 6), y: slash.rect.maxY + 6)
                }
            }
            .overlay(alignment: .topLeading) {
                // The anchor is laid out at the caret (padding, not an offset, which only moves its drawing).
                Color.clear
                    .frame(width: 1, height: max(1, linkPickerRect.height))
                    .popover(isPresented: Binding(get: { linkPicker != nil }, set: { if !$0 { closeLinkPicker() } }), arrowEdge: .bottom) {
                        if let linkPicker {
                            NoteLinkPickerView(picker: linkPicker, noteID: note.id, home: store.linkHomeCategory(for: note),
                                               onPick: { insertLink(to: $0, title: $1) },
                                               onCreate: { insertLinkToNewNote(title: $0) },
                                               onCancel: closeLinkPicker)
                        }
                    }
                    .allowsHitTesting(false)
                    .padding(.leading, max(0, linkPickerRect.minX))
                    .padding(.top, max(0, linkPickerRect.minY))
            }
            .zIndex(1)
    }

    /// The text view parsed an edit into blocks. Image files the edit drops are deleted by the store, and kept here
    /// so an undo that brings their lines back writes them again.
    private func change(_ blocks: [NoteBlock]) {
        for name in blocks.compactMap(\.image) {
            if let data = releasedImages.files.removeValue(forKey: name) { store.sync.saveImage(data, name: name) }
        }
        let released = store.editNote(note.id) { $0.blocks = blocks.isEmpty ? [NoteBlock()] : blocks }
        releasedImages.files.merge(released) { new, _ in new }
    }

    private func imageURL(_ name: String) -> URL? {
        if case .ready(let url) = store.sync.imageState(name) { url } else { nil }
    }

    private func openImage(_ name: String) {
        #if os(macOS)
        openWindow(id: NoteImageViewer.windowID, value: name)
        #else
        viewingImage = name
        #endif
    }

    // MARK: Slash menu

    private func slashKey(_ key: NoteKey) -> Bool {
        guard var menu = slash, !menu.items.isEmpty else { return false }
        switch key {
        case .down: menu.index = (menu.index + 1) % menu.items.count
        case .up: menu.index = (menu.index - 1 + menu.items.count) % menu.items.count
        case .return:
            pickSlash(menu.items[menu.index])
            return true
        case .escape:
            slash = nil
            return true
        default: return false
        }
        slash = menu
        return true
    }

    private func pickSlash(_ kind: NoteBlock.Kind) {
        slash = nil
        if kind == .image {
            source.apply(.p)
            choosingImage = true
        } else {
            source.apply(kind)
        }
    }

    // MARK: Note links

    /// Opens the "[[" picker. `range` (UTF-16) is what the link will replace: the "[[" just typed, or the selection,
    /// which becomes the link's label.
    private func openLinkPicker(_ range: NSRange, rect: CGRect) {
        let text = source.string as NSString
        guard !reading, NSMaxRange(range) <= text.length else { return }
        let selected = text.substring(with: range)
        slash = nil
        hoverLink(nil, rect: .zero)
        linkPickerRect = rect
        linkPicker = NoteLinkPicker(blockID: note.id, range: range, label: selected == "[[" ? "" : NoteLinkPicker.cleanLabel(selected))
    }

    /// Replaces the picker's range with a link to `target` and puts the caret after it.
    private func insertLink(to target: ID, title: String) {
        guard let picker = linkPicker else { return }
        linkPicker = nil
        let label = picker.label.isEmpty ? NoteLinkPicker.cleanLabel(title.isEmpty ? "Untitled" : title) : picker.label
        source.replace(picker.range, with: "[[\(label)|\(target)]]")
        source.focus(caret: picker.range.location + ("[[\(label)|\(target)]]" as NSString).length)
    }

    /// Creates the note a picked "Create" row names, in the category `store.linkHomeCategory` chooses, and links to it.
    private func insertLinkToNewNote(title: String) {
        guard let home = store.linkHomeCategory(for: current) else { return }
        insertLink(to: store.addNote(in: home.id, title: title).id, title: title)
    }

    /// The picker was dismissed: the text stays as it was and typing carries on.
    private func closeLinkPicker() {
        guard let picker = linkPicker else { return }
        linkPicker = nil
        source.focus(caret: NSMaxRange(picker.range))
    }

    /// Opens a linked note beside this one: in its own window on macOS.
    private func followLink(_ id: ID) {
        hoverLink(nil, rect: .zero)
        guard store.notes.contains(where: { $0.id == id }) else { return }
        #if os(macOS)
        openWindow(id: NoteWindow.id, value: id)
        #else
        store.openNote(id)
        #endif
    }

    /// The pointer moved onto a note link (in the scroll area's coordinates), or off one. The preview waits a moment,
    /// so it doesn't flash while the pointer passes over.
    private func hoverLink(_ id: ID?, rect: CGRect) {
        linkHoverTask?.cancel()
        guard let id, linkPicker == nil else {
            if hoveredLink != nil { hoveredLink = nil }
            return
        }
        linkHoverTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(320))
            guard !Task.isCancelled else { return }
            hoveredLink = NoteLinkHover(id: id, rect: rect)
        }
    }

    // MARK: Title

    private func titleKey(_ key: NoteKey, _ context: NoteKeyContext) -> Bool {
        switch key {
        case .return, .tab:
            source.focus(caret: 0)
            return true
        case .down where context.atEnd:
            source.focus(caret: 0)
            return true
        case .escape:
            #if os(macOS)
            NSApp.keyWindow?.makeFirstResponder(nil)
            #endif
            return true
        default:
            return false
        }
    }

    // MARK: Toolbar

    /// Back, Reader mode and the page menu sit in the window's toolbar: the editor has no bar of its own, since
    /// formatting is markdown and shortcuts (Help › Markdown Guidelines).
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if let showsBrowser {
            ToolbarItem(placement: .primaryAction) {
                if backToList {
                    Button("All Notes", systemImage: "chevron.left") { showsBrowser.wrappedValue = true }
                        .help("Back to all notes")
                } else {
                    Button("Show Note List", systemImage: "sidebar.left") { showsBrowser.wrappedValue.toggle() }
                        .help(showsBrowser.wrappedValue ? "Hide note list" : "Show note list")
                }
            }
        }
        #if os(macOS)
        // Only on a page: a note in its own window is already there.
        if showsBrowser != nil {
            ToolbarItem(placement: .primaryAction) {
                Button("Open in New Window", systemImage: "macwindow") {
                    store.saveUnsavedNotes()
                    openWindow(id: NoteWindow.id, value: note.id)
                }
                .help("Open this note in a new window")
            }
        }
        #endif
        if railFits {
            ToolbarItem(placement: .primaryAction) {
                Button(sidebarOn ? "Hide Sidebar" : "Show Sidebar", systemImage: "sidebar.right") {
                    withAnimation(.smooth) { sidebarOn.toggle() }
                }
                .help(sidebarOn ? "Hide the outline and links" : "Show the outline and links")
            }
        }
        ToolbarItem(placement: .primaryAction) {
            Button(reading ? "Turn Off Reader Mode" : "Reader Mode", systemImage: reading ? "book.fill" : "book", action: toggleReader)
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .help(reading ? "Turn off reader mode (⇧⌘R)" : "Reader mode (⇧⌘R)")
        }
        ToolbarItem(placement: .primaryAction) { pageMenu }
    }

    /// Entering reader mode leaves any text being typed (saving it) and drops a block selection.
    private func toggleReader() {
        if !reading {
            #if os(macOS)
            NSApp.keyWindow?.makeFirstResponder(nil)
            #endif
            slash = nil
            store.saveUnsavedNotes()
        }
        // Keep the place: the block at the top of the view, and how far into it the page is scrolled.
        let inset = scrollOffset.point.x
        let top = inset - textOrigin.point.y
        let offsets = reading ? headings : source.blockOffsets()
        let anchor = offsets.filter { $0.value <= top + 1 }.max { $0.value < $1.value }
        headings = [:]
        store.setReaderMode(note.id, !reading)
        guard let (id, y) = anchor else { return }
        let delta = top - y
        let toReader = reading
        Task { @MainActor in
            // The other view lays out and reports its blocks over the next frames.
            for _ in 0..<40 {
                try? await Task.sleep(for: .milliseconds(25))
                guard reading == toReader, let offset = toReader ? headings[id] : source.offset(of: id) else { continue }
                try? await Task.sleep(for: .milliseconds(25))
                let fresh = (toReader ? headings[id] : source.offset(of: id)) ?? offset
                scrollPosition.scrollTo(y: max(-inset, scrollOffset.point.y + textOrigin.point.y + fresh + delta - inset))
                return
            }
        }
    }

    private var pageMenu: some View {
        Menu {
            // A reading note belongs to its book: it has no category and isn't in a list that could pin it.
            if note.bookID == nil {
                Picker("Move to", selection: Binding(get: { note.categoryID }, set: { store.moveNotes([note.id], to: $0) })) {
                    ForEach(store.noteCategories) { Text($0.name).tag($0.id) }
                }
                .pickerStyle(.inline)
                Divider()
                Button(note.pinned ? "Unpin Note" : "Pin Note", systemImage: note.pinned ? "pin.slash" : "pin") { store.setPinned([note.id], !note.pinned) }
            }
            Button(reading ? "Turn Off Reader Mode" : "Reader Mode", systemImage: "book", action: toggleReader)
            Toggle("Hide Markdown", systemImage: "eye.slash", isOn: $hideMarkdown)
            Divider()
            Button("Duplicate Page", systemImage: "plus.square.on.square", action: onDuplicate)
            Button("Delete Page", systemImage: "trash", role: .destructive, action: onDelete)
        } label: {
            // The menu leads with Move to, so it shows the folder a note is filed in; a reading note has no category.
            Label("Page Options", systemImage: note.bookID == nil ? "folder" : "ellipsis")
        }
        .menuIndicator(.hidden)
        .help(note.bookID == nil ? "Move to a category and page options" : "Page options")
    }

    // MARK: Status bar

    private var statusBar: some View {
        let characters = note.characterCount
        let codeCount = note.blocks.filter { $0.kind == .code }.count
        return HStack(spacing: 14) {
            Text("\(note.wordCount) words")
            if paperWidth > 560 { Text("\(characters) characters") }
            Spacer()
            if reading {
                Label("Reader mode", systemImage: "book.fill")
                    .foregroundStyle(Color.accentColor)
                    .help("Reader mode is on (⇧⌘R to turn it off)")
            }
            if paperWidth > 560 { Text("Markdown · LaTeX · \(codeCount) code").lineLimit(1) }
        }
        .font(.system(size: 11))
        .foregroundStyle(Palette.ink3)
        .monospacedDigit()
        .padding(.horizontal, 14)
        .frame(height: 26)
    }
}

/// Image files an edit deleted, by name; a class so keeping them doesn't redraw the editor.
private final class ReleasedImages {
    var files: [String: Data] = [:]
}

private struct SlashMenuView: View {
    var menu: NoteSlashMenu
    var onPick: (NoteBlock.Kind) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Blocks").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.ink3).padding(.horizontal, 8).padding(.vertical, 4)
            ForEach(Array(menu.items.enumerated()), id: \.element) { i, kind in
                let on = i == menu.index
                Button { onPick(kind) } label: {
                    HStack(spacing: 9) {
                        Image(systemName: kind.systemImage)
                            .font(.system(size: 11))
                            .frame(width: 22, height: 22)
                            .background(on ? Color.white.opacity(0.2) : Palette.surface, in: RoundedRectangle(cornerRadius: 5))
                        Text(kind.title)
                        Spacer(minLength: 16)
                        Text(kind.markdown).font(.system(size: 11, design: .monospaced)).foregroundStyle(on ? .white.opacity(0.8) : Palette.ink3)
                    }
                    .font(.system(size: 13))
                    .foregroundStyle(on ? .white : .primary)
                    .padding(.horizontal, 4)
                    .frame(height: 28)
                    .background(on ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(5)
        .frame(width: 230)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .shadow(color: .black.opacity(0.22), radius: 16, y: 8)
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.border, lineWidth: 0.5))
    }
}

extension PlatformColor {
    static var labelCompat: PlatformColor {
        #if os(macOS)
        .labelColor
        #else
        .label
        #endif
    }

    static var secondaryLabelCompat: PlatformColor {
        #if os(macOS)
        .secondaryLabelColor
        #else
        .secondaryLabel
        #endif
    }
}

func copyToPasteboard(_ string: String) {
    #if os(macOS)
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(string, forType: .string)
    #else
    UIPasteboard.general.string = string
    #endif
}
