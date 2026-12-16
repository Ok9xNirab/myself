#if os(macOS)
import PDFKit
#endif
#if DEBUG
import Foundation

/// Debug-only check of the SwiftData layer, run with `Myself -selfTest` (it prints a report and quits). Uses a
/// temporary local store, never the real one: every sample record is saved, read back and compared, then edits,
/// deletes, duplicate merging, folder import and images are exercised.
enum SelfTest {
    static func runIfRequested() {
        #if os(macOS)
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-profileTyping") {
            profileTyping(keystrokes: args.firstIndex(of: "-keystrokes").flatMap { Int(args[$0 + 1]) } ?? 60)
            exit(0)
        }
        if let i = args.firstIndex(of: "-renderNoteEditor"), i + 1 < args.count {
            renderEditor(to: URL(fileURLWithPath: args[i + 1]), dark: args.contains("-dark"))
            exit(0)
        }
        #endif
        guard ProcessInfo.processInfo.arguments.contains("-selfTest") else { return }
        let failures = run()
        print(failures.isEmpty ? "SELFTEST PASSED" : "SELFTEST FAILED\n" + failures.map { "- " + $0 }.joined(separator: "\n"))
        exit(failures.isEmpty ? 0 : 1)
    }

    static func run() -> [String] {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appending(path: "myself-selftest-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        var failures: [String] = []
        func check(_ ok: Bool, _ what: @autoclosure () -> String) { if !ok { failures.append(what()) } }

        let storeURL = dir.appending(path: "Test.store")
        let store = CloudStore(testStoreAt: storeURL)

        let labels = SampleData.labels + SampleData.productLabels
        let categories = SampleData.noteCategories + [SampleData.philosophyCategory]
        let bookCategories = SampleData.bookCategories
        let books = SampleData.books()
        var notes = SampleData.notes()
        if notes.count > 1 {
            (notes[0].icon, notes[0].iconColor, notes[0].cover) = ("function", 2, CoverGradient.lagoon.rawValue)
            (notes[1].iconImage, notes[1].coverImage) = ("icon.jpg", "cover.jpg")
        }
        var todos = SampleData.todos()
        let office = SampleData.office()
        var university = SampleData.university()
        let (products, cards) = SampleData.products()
        var study = SampleData.jobStudy()
        if !study.isEmpty, !study[0].topics.isEmpty, notes.count > 1 { study[0].topics[0].noteIDs = [notes[0].id, notes[1].id] }
        let uniNotes = UniversityNotes(text: "Midterm on chapter 4", updatedAt: .now)

        store.batch {
            labels.forEach { store.save($0) }
            categories.forEach { store.save($0) }
            bookCategories.forEach { store.save($0) }
            books.forEach { store.save($0) }
            products.forEach { store.save($0) }
            notes.forEach { store.save($0) }
            todos.forEach { store.save($0) }
            office.forEach { store.save($0) }
            university.classes.forEach { store.save($0) }
            university.syllabus.forEach { store.save($0) }
            university.assignments.forEach { store.save($0) }
            university.exams.forEach { store.save($0) }
            store.save(uniNotes)
            cards.forEach { store.save($0) }
            study.forEach { store.save($0) }
        }

        func roundTrip<T: CloudBacked & Equatable>(_ saved: [T], _ name: String, _ normalize: @escaping (T) -> T = { $0 }) {
            var loaded: [T] = []
            store.scan { loaded = store.load(T.self, keeping: []) }
            let a = Dictionary(saved.map { ($0.id, normalize($0)) }, uniquingKeysWith: { x, _ in x })
            let b = Dictionary(loaded.map { ($0.id, normalize($0)) }, uniquingKeysWith: { x, _ in x })
            check(loaded.count == b.count, "\(name): duplicate IDs after load")
            check(a.count == b.count, "\(name): \(a.count) saved, \(b.count) loaded")
            for (id, record) in a where b[id] != record {
                failures.append("\(name) \(id) differs\n    saved:  \(record)\n    loaded: \(b[id].map { "\($0)" } ?? "missing")")
            }
        }
        let sortLabels: (Todo) -> Todo = { var t = $0; t.labelIDs.sort(); return t }
        let sortCardLabels: (KanbanCard) -> KanbanCard = { var c = $0; c.labelIDs.sort(); return c }
        let sortTopicNotes: (StudySubject) -> StudySubject = { var s = $0; for i in s.topics.indices { s.topics[i].noteIDs.sort() }; return s }

        roundTrip(labels, "labels")
        roundTrip(categories, "note categories")
        roundTrip(products, "products")
        roundTrip(notes, "notes")
        roundTrip(bookCategories, "book categories")
        roundTrip(books, "books")
        roundTrip(todos, "todos", sortLabels)
        roundTrip(office, "office tasks")
        roundTrip(university.classes, "classes")
        roundTrip(university.syllabus, "syllabus")
        roundTrip(university.assignments, "assignments")
        roundTrip(university.exams, "exams")
        roundTrip([uniNotes], "university notes")
        roundTrip(cards, "cards", sortCardLabels)
        roundTrip(study, "job study", sortTopicNotes)

        // Note links and reading notes.
        check(NoteMarkdown.parse("a [[Plato|np_pl]] b") == [.text("a ", [], link: nil, note: nil), .text("Plato", [], link: nil, note: "np_pl"), .text(" b", [], link: nil, note: nil)],
              "links: parse gave \(NoteMarkdown.parse("a [[Plato|np_pl]] b"))")
        check(NoteMarkdown.parse("[[**Bold**|x1]]") == [.text("Bold", [.bold], link: nil, note: "x1")], "links: markdown in a label")
        check(NoteMarkdown.parse("***Six Books*** (১৫৭৬)") == [.text("Six Books", [.bold, .italic], link: nil, note: nil), .text(" (১৫৭৬)", [], link: nil, note: nil)],
              "markdown: bold italic parsed as \(NoteMarkdown.parse("***Six Books*** (১৫৭৬)"))")
        check(NoteMarkdown.parse("**bold *it***") == [.text("bold ", [.bold], link: nil, note: nil), .text("it", [.bold, .italic], link: nil, note: nil)],
              "markdown: italic closing bold parsed as \(NoteMarkdown.parse("**bold *it***"))")
        #if os(macOS)
        do {
            let source = "***Six Books*** and **bold *it***" as NSString
            let spans = NoteInline.spans(source, NSRange(location: 0, length: source.length)).map { "\($0.kind):\(source.substring(with: $0.inner))" }
            check(Set(spans) == ["bold:*Six Books*", "italic:Six Books", "bold:bold *it*", "italic:it"], "editor: bold italic spans \(spans)")
        }
        #endif
        for text in ["[[", "[[no id]]", "[[|x]]", "[[a|]]", "[[a|b]", "[x](https://a.b)"] {
            check(NoteMarkdown.linkIDs(text).isEmpty, "links: \(text) isn't a link")
        }
        check(NoteMarkdown.linkIDs("`[[a|b]]` [[c|d]]") == ["d"], "links: one in inline code counted")
        check(NoteText.plain("see [[Plato|np_pl]]") == "see Plato", "links: plain text kept the ID")
        check(NoteTable.cells("| [[a|b]] | c |") == ["[[a|b]]", "c"], "links: the pipe split a table cell")
        check(notes.first { $0.id == "bn2" }?.linkIDs == ["np_ar", "np_pl"], "links: wrong IDs for bn2")
        let withLinks = Note(categoryID: "nc1", blocks: [NoteBlock(.p, "[[A|one]] [[A again|one]]"), NoteBlock(.code, "[[B|two]]")])
        check(withLinks.linkIDs == ["one"], "links: got \(withLinks.linkIDs)")
        check(!withLinks.searchText.contains("one") && withLinks.searchText.contains("a again"), "links: search text is \(withLinks.searchText)")

        // The editor's text: every note's blocks are written out and read back unchanged, IDs kept.
        func same(_ a: [NoteBlock], _ b: [NoteBlock]) -> Bool {
            a.count == b.count && zip(a, b).allSatisfy { x, y in
                x.kind == y.kind && x.text == y.text && x.level == y.level && (x.done ?? false) == (y.done ?? false) && x.image == y.image
                    && (x.kind != .code || (x.lang ?? .plaintext) == (y.lang ?? .plaintext))
            }
        }
        var tricky = [NoteBlock(.p, "- not a list"), NoteBlock(.p, "\\# backslash"), NoteBlock(.p, "\tstarts with a tab"), NoteBlock(.p, "two\nlines"),
                      NoteBlock(.toggle, "Toggle"), NoteBlock(.p, "inside"), NoteBlock(.num, "one"), NoteBlock(.num, "nested"), NoteBlock(.todo, "done", done: true),
                      NoteBlock(.code, "let a = 1\n\nlet b = 2", lang: .python), NoteBlock(.math, "x^2"), NoteBlock(.table, NoteTable.template),
                      NoteBlock(.image, "A caption"), NoteBlock(.hr), NoteBlock(.p, ""), NoteBlock(.quote, "")]
        tricky[4].collapsed = true
        tricky[5].indent = 1
        tricky[7].indent = 1
        tricky[12].image = "pic.png"
        for (i, note) in (notes + [Note(categoryID: "nc1", blocks: tricky)]).enumerated() {
            let text = NoteSource.text(note.blocks)
            let parsed = NoteSource.parse(text, previous: note.blocks).map(\.block)
            check(same(parsed, note.blocks), "editor text: note \(i) changed going through \(text.debugDescription)\ngot \(parsed.map { "\($0.kind) \($0.text.debugDescription) \($0.level)" })")
            check(parsed.map(\.id) == note.blocks.map(\.id), "editor text: note \(i) lost its block IDs")
        }
        #if os(macOS)
        failures += editorKeys()
        failures += editorPaste()
        failures += editorCheckbox()
        failures += readerTableColumns()
        #endif
        let reparsed = NoteSource.parse(NoteSource.text(tricky), previous: tricky).map(\.block)
        check(reparsed[4].collapsed == true, "editor text: a toggle lost its folded state")
        check(NoteBlock.hiddenByToggles(tricky) == tricky.indices.map { $0 == 5 }, "toggles: wrong blocks folded")
        check(NoteBlock.listNumbers([NoteBlock(.num), NoteBlock(.num), { var b = NoteBlock(.num); b.indent = 1; return b }(), NoteBlock(.num)]) == [1, 2, 1, 3],
              "lists: nested numbering")
        let nested = NoteBlock.blocks(fromMarkdown: "- a\n  - b\n    - c\n- d")
        check(nested.map(\.level) == [0, 1, 2, 0], "paste: nesting read as \(nested.map(\.level))")
        if let data = try? JSONEncoder().encode(tricky[4]), let json = String(data: data, encoding: .utf8) {
            check(json.contains("\"bullet\"") && json.contains("\"toggle\":true"), "toggles: saved as \(json)")
            check((try? JSONDecoder().decode(NoteBlock.self, from: data))?.kind == .toggle, "toggles: didn't read back")
        }
        #if os(macOS)
        if let pdf = NoteExport.pdf(notes, imageURL: { _ in nil }, isKnownNote: { _ in true }), let doc = PDFDocument(data: pdf) {
            check(doc.pageCount >= notes.count, "pdf export: \(doc.pageCount) pages for \(notes.count) notes")
            check(doc.outlineRoot?.numberOfChildren == notes.count, "pdf export: outline has \(doc.outlineRoot?.numberOfChildren ?? 0) entries")
            check(doc.string?.contains(notes[0].displayTitle) == true, "pdf export: first note's title missing")
        } else {
            failures.append("pdf export: no PDF")
        }
        // Separate PDFs match the single one: the same pages, split where its outline says each note starts.
        let separate = (0..<45).map { notes[$0 % notes.count] }
        if let files = NoteExport.pdfs(separate, imageURL: { _ in nil }, isKnownNote: { _ in true }),
           let whole = NoteExport.pdf(separate, imageURL: { _ in nil }, isKnownNote: { _ in true }).flatMap(PDFDocument.init(data:)),
           let outline = whole.outlineRoot {
            let docs = files.compactMap(PDFDocument.init(data:))
            check(docs.count == separate.count, "separate pdfs: \(docs.count) files for \(separate.count) notes")
            check(docs.reduce(0) { $0 + $1.pageCount } == whole.pageCount, "separate pdfs: page counts don't add up to \(whole.pageCount)")
            for (i, doc) in docs.enumerated() where i < outline.numberOfChildren {
                guard let page = outline.child(at: i)?.destination?.page else { continue }
                // PDFKit reads Bengali back differently per file (it depends on the embedded font subsets), so compare the ASCII text.
                let latin = { (text: String?) in text?.unicodeScalars.filter { $0.isASCII && !CharacterSet.whitespacesAndNewlines.contains($0) }.map(String.init).joined() }
                check(latin(doc.page(at: 0)?.string) == latin(page.string), "separate pdfs: \(separate[i].displayTitle) starts on the wrong page")
            }
        } else {
            failures.append("separate pdfs: no files")
        }
        #endif
        check(notes.first { $0.id == "bn1" }.map { $0.bookID == "bk1" && $0.categoryID.isEmpty && $0.location == "pp. 1–6" } == true, "books: reading note fields")
        if var book = books.first {
            book.title = "Renamed"
            book.status = .done
            book.categoryID = nil
            book.cover = "cover.jpg"
            book.updatedAt = .now
            store.save(book)
            roundTrip([book] + books.dropFirst(), "books after edit")
            store.save(books[0])
        }
        let cover = NoteImages.bookCover(from: Self.tinyPNG)
        check(cover?.starts(with: [0xFF, 0xD8]) == true, "books: cover isn't a JPEG")
        check(NoteImages.bookCover(from: Data([1, 2, 3])) == nil, "books: a non-image made a cover")

        // Edits and deletes.
        if todos.count > 1 {
            todos[0].title = "Edited title"
            todos[0].labelIDs = [labels[0].id]
            todos[0].updatedAt = .now
            store.save(todos[0])
            store.delete(Todo.self, id: todos[1].id)
            todos.remove(at: 1)
            roundTrip(todos, "todos after edit/delete", sortLabels)
        }
        if var subject = university.syllabus.first, subject.topics.count > 2 {
            subject.topics.removeFirst()
            subject.topics.reverse()
            subject.topics.append(SyllabusTopic(name: "New topic"))
            subject.updatedAt = .now
            store.save(subject)
            university.syllabus[0] = subject
            roundTrip(university.syllabus, "syllabus after reorder")
        }

        // Two copies of one record (two devices seeding the same default label): the newest wins, and records
        // pointing at the other copy move to it.
        let other = CloudStore(testStoreAt: storeURL)
        var twin = TaskLabel(id: "dup-label", name: "Old copy", hex: 0xFF0000, updatedAt: Date(timeIntervalSinceNow: -60))
        other.scan { _ = other.load(TaskLabel.self, keeping: []) }  // index built before the first copy exists
        store.save(twin)
        let linked = Todo(title: "Linked to the old copy", labelIDs: ["dup-label"])
        store.save(linked)
        twin.name = "New copy"
        twin.updatedAt = .now
        other.save(twin)
        var merged: [TaskLabel] = []
        var linkedAfter: Todo?
        store.scan {
            merged = store.load(TaskLabel.self, keeping: []).filter { $0.id == "dup-label" }
            linkedAfter = store.load(Todo.self, keeping: []).first { $0.id == linked.id }
        }
        check(merged.count == 1 && merged.first?.name == "New copy", "duplicate merge: got \(merged.map(\.name))")
        check(linkedAfter?.labelIDs == ["dup-label"], "duplicate merge: todo lost its label (\(linkedAfter?.labelIDs ?? []))")

        // Folder import: a newer file replaces the record, an older one doesn't, a new one is added.
        let folder = dir.appending(path: "folder", directoryHint: .isDirectory)
        try? fm.createDirectory(at: folder.appending(path: "office"), withIntermediateDirectories: true)
        try? fm.createDirectory(at: folder.appending(path: "noteimages"), withIntermediateDirectories: true)
        var newer = office[0]
        newer.title = "From the folder"
        newer.updatedAt = .now.addingTimeInterval(60)
        var older = office[1]
        older.title = "Stale"
        older.updatedAt = .distantPast
        let added = OfficeTask(title: "Only in the folder")
        for task in [newer, older, added] {
            try? JSONEncoder().encode(task).write(to: folder.appending(path: "office/\(task.id).json"))
        }
        try? Data([1, 2, 3]).write(to: folder.appending(path: "noteimages/pic.png"))
        let result = FolderImport.run(from: folder, into: store)
        var imported: [OfficeTask] = []
        store.scan { imported = store.load(OfficeTask.self, keeping: []) }
        check(result.imported == 4, "folder import: counted \(result.imported), expected 4")
        check(imported.first { $0.id == newer.id }?.title == "From the folder", "folder import: newer file didn't replace the record")
        check(imported.first { $0.id == older.id }?.title == office[1].title, "folder import: older file replaced the record")
        check(imported.contains { $0.id == added.id }, "folder import: new record missing")
        check(imported.count == office.count + 1, "folder import: \(imported.count) office tasks, expected \(office.count + 1)")
        FolderImport.run(from: folder, into: store)
        store.scan { imported = store.load(OfficeTask.self, keeping: []) }
        check(imported.count == office.count + 1, "folder import twice: \(imported.count) office tasks")

        // Images.
        check(store.imageData("pic.png") == Data([1, 2, 3]), "image: imported data differs")
        if let name = store.saveImage(Data([9, 8, 7]), ext: "jpg") {
            store.scan {}
            if case .ready(let url) = store.imageState(name) {
                check((try? Data(contentsOf: url)) == Data([9, 8, 7]), "image: cached file differs")
            } else {
                failures.append("image: not ready after saving")
            }
            store.deleteImage(name)
            store.scan {}
            if case .missing = store.imageState(name) {} else { failures.append("image: still there after delete") }
        } else {
            failures.append("image: save failed")
        }

        return failures
    }

    /// A 1×1 PNG.
    private static let tinyPNG = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M/wHwAEBgIApD5fRAAAAABJRU5ErkJggg==")!
}
#if os(macOS)
import AppKit
import SwiftUI

extension SelfTest {
    /// Types into the editor's text view offscreen and checks the blocks it reports.
    static func editorKeys() -> [String] {
        var failures: [String] = []
        var latest: [NoteBlock] = []
        let controller = NoteSourceController()
        let note = Note(categoryID: "nc1", blocks: [NoteBlock(.bullet, "one")])
        let view = NoteSourceView(note: note, controller: controller, hideMarkdown: false, knownNotes: [], imageURL: { _ in nil }, height: 0,
                                  onChange: { latest = $0 }, onHeight: { _ in }, onExitTop: {}, onOpenImage: { _ in }, onOpenNote: { _ in },
                                  onHoverNote: { _, _ in }, onPasteImage: { _, _ in }, onSlash: { _ in }, slashKey: { _ in false },
                                  onLinkPicker: { _, _ in }, onHeadings: { _ in }).frame(width: 600)
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 600, height: 400)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        guard let text = controller.textView else { return ["editor keys: no text view"] }
        window.makeFirstResponder(text)
        func type(_ s: String) { text.insertText(s, replacementRange: text.selectedRange()) }
        func key(_ selector: Selector) { text.doCommand(by: selector) }
        func expect(_ what: String, _ kinds: [(NoteBlock.Kind, String, Int)]) {
            let got = latest.map { ($0.kind, $0.text, $0.level) }
            if got.count != kinds.count || !zip(got, kinds).allSatisfy({ $0.0 == $1.0 && $0.1 == $1.1 && $0.2 == $1.2 }) {
                failures.append("editor keys: \(what): got \(got) text \(text.string.debugDescription)")
            }
        }
        text.setSelectedRange(NSRange(location: text.string.utf16.count, length: 0))
        key(#selector(NSResponder.insertNewline(_:)))
        type("two")
        expect("Return continues a list", [(.bullet, "one", 0), (.bullet, "two", 0)])
        key(#selector(NSResponder.insertTab(_:)))
        expect("Tab nests", [(.bullet, "one", 0), (.bullet, "two", 1)])
        key(#selector(NSResponder.insertNewline(_:)))
        key(#selector(NSResponder.insertNewline(_:)))
        expect("Return on an empty nested item goes out a level", [(.bullet, "one", 0), (.bullet, "two", 1), (.bullet, "", 0)])
        key(#selector(NSResponder.insertNewline(_:)))
        expect("Return on an empty item ends the list", [(.bullet, "one", 0), (.bullet, "two", 1), (.p, "", 0)])
        type("+ ")
        type("fold")
        key(#selector(NSResponder.insertNewline(_:)))
        type("child")
        expect("Return in an open toggle adds a child", [(.bullet, "one", 0), (.bullet, "two", 1), (.toggle, "fold", 0), (.p, "child", 1)])
        key(#selector(NSResponder.insertNewline(_:)))
        key(#selector(NSResponder.insertNewline(_:)))
        type("- [ ] task")
        key(#selector(NSResponder.insertNewline(_:)))
        type("next")
        expect("checklist continues", [(.bullet, "one", 0), (.bullet, "two", 1), (.toggle, "fold", 0), (.p, "child", 1), (.todo, "task", 0), (.todo, "next", 0)])
        text.setSelectedRange(NSRange(location: (text.string as NSString).length - 2, length: 0))
        key(#selector(NSResponder.deleteBackward(_:)))
        expect("Backspace inside an item keeps its marker", [(.bullet, "one", 0), (.bullet, "two", 1), (.toggle, "fold", 0), (.p, "child", 1), (.todo, "task", 0), (.todo, "nxt", 0)])
        type("e")
        text.setSelectedRange(NSRange(location: (text.string as NSString).length - 4, length: 0))
        key(#selector(NSResponder.deleteBackward(_:)))
        expect("Backspace takes the marker off", [(.bullet, "one", 0), (.bullet, "two", 1), (.toggle, "fold", 0), (.p, "child", 1), (.todo, "task", 0), (.p, "next", 0)])
        text.setSelectedRange(NSRange(location: (text.string as NSString).length, length: 0))
        key(#selector(NSResponder.insertNewline(_:)))
        type("```")
        key(#selector(NSResponder.insertNewline(_:)))
        type("x = 1")
        if latest.last?.kind != .code || latest.last?.text != "x = 1" || !text.string.hasSuffix("```\nx = 1\n```") {
            failures.append("editor keys: ``` and Return should open a code block, got \(text.string.debugDescription)")
        }
        // The text wraps at the view's width, whatever width it was last measured at; a long note once resizing settles.
        type(String(repeating: "Long enough to wrap again only after the resize. ", count: 60))
        for width in [900.0, 420.0] {
            host.frame.size.width = width
            host.layoutSubtreeIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
            host.layoutSubtreeIfNeeded()
            let wraps = text.textContainer?.containerSize.width ?? 0
            if abs(wraps - text.frame.width) > 1 {
                failures.append("editor: text wraps at \(wraps) in a view \(text.frame.width) wide")
            }
        }
        window.contentView = nil
        return failures
    }

    /// Types into the note editor, as the app hosts it, on a long Bengali note in a temporary store, and prints the
    /// time each keystroke takes to be handled, laid out and drawn (`-profileTyping [-keystrokes n]`).
    static func profileTyping(keystrokes: Int) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("MySelfProfile-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = AppStore(testStoreAt: dir.appendingPathComponent("Profile.store"))
        let section = """
        ## ১. রাষ্ট্রের ধারণা
        ### শব্দগত উৎস
        - ইংরেজি **State** শব্দটি এসেছে ল্যাটিন **Status** থেকে, যার অর্থ **অবস্থা বা মর্যাদা**।
        - প্রাচীন গ্রিসে রাষ্ট্রকে বলা হতো **Polis** (নগর-রাষ্ট্র), আর রোমে **Civitas**।
        - আধুনিক অর্থে **"State"** শব্দটি প্রথম ব্যবহার করেন **নিকোলো ম্যাকিয়াভেলি**, তাঁর গ্রন্থ **The Prince** (১৫১৩)-এ।
        > **মনে রাখুন:** স্বাধীনতার আগে বাংলাদেশের (পূর্ব পাকিস্তান) জনসমষ্টি, ভূখণ্ড ও প্রাদেশিক সরকার ছিল, কিন্তু **সার্বভৌমত্ব ছিল না**।
        | মতবাদ | প্রবক্তা | মূল কথা |
        | --- | --- | --- |
        | ঐশ্বরিক মতবাদ | **স্যার রবার্ট ফিলমার** | সৃষ্টিকর্তা রাষ্ট্র সৃষ্টি করেছেন |
        | বলপ্রয়োগ মতবাদ | **জেঙ্কস, ট্রিটস্কে** | শক্তিশালী দুর্বলকে জয় করে রাষ্ট্র গড়েছে |
        **লিখিত পরীক্ষার টিপ:** "রাষ্ট্রের উপাদান" প্রশ্নে গার্নারের সংজ্ঞা দিয়ে শুরু করে চারটি উপাদান ব্যাখ্যা করুন, তারপর যুক্তি দিন কেন সার্বভৌমত্ব সবচেয়ে গুরুত্বপূর্ণ। ==তোলে==।
        """
        let md = Array(repeating: section, count: ProcessInfo.processInfo.environment["SECTIONS"].flatMap(Int.init) ?? 9).joined(separator: "\n---\n")
        let created = store.addNote(in: store.noteCategories.first?.id ?? "nc1", title: "রাষ্ট্র")
        _ = store.editNote(created.id) { $0.blocks = NoteBlock.blocks(fromMarkdown: md) }
        guard let note = store.notes.first(where: { $0.id == created.id }) else { return print("profile: no note") }
        let view = NoteEditor(note: note, isFresh: false, showsBrowser: nil, onDuplicate: {}, onDelete: {}).environment(store)
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1300, height: 900), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.contentView = host
        func pump() {
            for _ in 0..<4 { RunLoop.current.run(mode: .default, before: Date()) }
            host.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
        }
        for _ in 0..<20 { pump() }
        func find(_ view: NSView) -> NoteSourceTextView? {
            if let text = view as? NoteSourceTextView { return text }
            for sub in view.subviews { if let found = find(sub) { return found } }
            return nil
        }
        guard let text = find(host) else { return print("profile: no text view") }
        print("profile: \((text.string as NSString).length) characters, \(note.blocks.count) blocks")
        window.makeFirstResponder(text)
        let middle = (text.string as NSString).range(of: "শক্তিশালী দুর্বলকে", options: .backwards)
        text.setSelectedRange(NSRange(location: middle.location == NSNotFound ? 100 : middle.location, length: 0))
        pump()
        var times: [Double] = []
        for i in 0..<keystrokes {
            let start = CFAbsoluteTimeGetCurrent()
            text.insertText(i % 8 == 7 ? " " : "ক", replacementRange: text.selectedRange())
            pump()
            times.append((CFAbsoluteTimeGetCurrent() - start) * 1000)
        }
        let sorted = times.sorted()
        print(String(format: "profile: keystroke median %.1f ms, p90 %.1f ms, max %.1f ms", sorted[sorted.count / 2], sorted[sorted.count * 9 / 10], sorted.last ?? 0))
        // "[[" opens the note link picker.
        window.orderFront(nil)
        text.insertText("\n", replacementRange: text.selectedRange())
        pump()
        text.insertText("[", replacementRange: text.selectedRange())
        pump()
        text.insertText("[", replacementRange: text.selectedRange())
        for _ in 0..<20 { pump() }
        let popover = NSApp.windows.contains { $0.isVisible && String(describing: type(of: $0)).contains("Popover") }
        print("profile: [[ picker \(popover ? "opened" : "did not open"); windows \(NSApp.windows.map { String(describing: type(of: $0)) })")
        window.contentView = nil
    }

    /// Clicks a checklist item's checkbox in the editor, on its own block and with the caret in it.
    static func editorCheckbox() -> [String] {
        var failures: [String] = []
        var latest: [NoteBlock] = []
        let controller = NoteSourceController()
        let note = Note(categoryID: "nc1", blocks: [NoteBlock(.p, "Intro"), NoteBlock(.todo, "অনুশীলনী ৩.২ সমাধান করা"), NoteBlock(.p, "After")])
        let view = NoteSourceView(note: note, controller: controller, hideMarkdown: true, knownNotes: [],
                                  imageURL: { _ in nil }, height: 0, onChange: { latest = $0 }, onHeight: { _ in }, onExitTop: {},
                                  onOpenImage: { _ in }, onOpenNote: { _ in }, onHoverNote: { _, _ in }, onPasteImage: { _, _ in },
                                  onSlash: { _ in }, slashKey: { _ in false }, onLinkPicker: { _, _ in }, onHeadings: { _ in }).frame(width: 600, height: 300)
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 600, height: 300)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        guard let text = controller.textView as? NoteSourceTextView, let layout = text.layoutManager else { return ["checkbox: no text view"] }
        window.makeFirstResponder(text)
        func click() {
            let ns = text.string as NSString
            let box = ns.range(of: "- [")
            let glyph = layout.glyphIndexForCharacter(at: box.location)
            let fragment = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let location = layout.location(forGlyphAt: glyph)
            let font = text.textStorage?.attribute(.font, at: box.location, effectiveRange: nil) as? NSFont ?? .systemFont(ofSize: 15)
            // The middle of the drawn box.
            let side = NoteReaderText.checkboxSide(font.pointSize)
            let inView = NSPoint(x: fragment.minX + location.x + 1 + side / 2 + text.textContainerOrigin.x,
                                 y: fragment.minY + location.y - font.capHeight / 2 + text.textContainerOrigin.y)
            if text.coordinator?.click(at: inView, count: 1) != true { failures.append("checkbox: the click wasn't handled") }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        text.setSelectedRange(NSRange(location: 0, length: 0))
        click()
        if latest.first(where: { $0.kind == .todo })?.done != true { failures.append("checkbox: a click didn't tick it: \(latest.map { ($0.kind, $0.done) })") }
        // With the caret in the item.
        text.setSelectedRange(NSRange(location: (text.string as NSString).range(of: "সমাধান").location, length: 0))
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        click()
        if latest.first(where: { $0.kind == .todo })?.done == true { failures.append("checkbox: a click with the caret in it didn't untick it") }
        window.contentView = nil
        return failures
    }

    /// Pastes a web page's table (HTML, and the same as tab-separated text) and pastes into a scrolled note.
    static func editorPaste() -> [String] {
        var failures: [String] = []
        let tsv = """
        গুরুত্বপূর্ণ কবি

        কবি\tকেন মনে রাখবেন
        লুইপা ⭐\tচর্যাপদের আদি কবি; প্রথম পদটি তাঁর রচিত
        কাহ্নপা ⭐\tসবচেয়ে বেশি পদ (১৩টি); অন্য নাম কৃষ্ণাচার্য
        সরহপা\t৪টি পদ
        """
        let html = """
        <meta charset="utf-8"><h3>গুরুত্বপূর্ণ কবি</h3><table><thead><tr><th>কবি</th><th>কেন মনে রাখবেন</th></tr></thead>
        <tbody><tr><td><strong>লুইপা</strong> ⭐</td><td>চর্যাপদের <strong>আদি কবি</strong>; প্রথম পদটি</td></tr>
        <tr><td>সরহপা</td><td>৪টি পদ | দুই</td></tr></tbody></table><p>After <em>the</em> table.</p><ul><li>one</li><li>two</li></ul>
        """
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("MySelfSelfTest-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }

        func paste(_ fill: (NSPasteboard) -> Void) -> [NoteBlock] {
            var latest: [NoteBlock] = []
            let controller = NoteSourceController()
            let view = NoteSourceView(note: Note(categoryID: "nc1", blocks: [NoteBlock()]), controller: controller, hideMarkdown: true, knownNotes: [],
                                      imageURL: { _ in nil }, height: 0, onChange: { latest = $0 }, onHeight: { _ in }, onExitTop: {},
                                      onOpenImage: { _ in }, onOpenNote: { _ in }, onHoverNote: { _, _ in }, onPasteImage: { _, _ in },
                                      onSlash: { _ in }, slashKey: { _ in false }, onLinkPicker: { _, _ in }, onHeadings: { _ in }).frame(width: 600)
            let host = NSHostingView(rootView: view)
            host.frame = NSRect(x: 0, y: 0, width: 600, height: 400)
            host.layoutSubtreeIfNeeded()
            pasteboard.clearContents()
            fill(pasteboard)
            (controller.textView as? NoteSourceTextView)?.paste(from: pasteboard)
            return latest
        }

        let fromText = paste { $0.setString(tsv, forType: .string) }
        if let table = fromText.first(where: { $0.kind == .table }).map({ NoteTable($0.text) }) {
            if table.header != ["কবি", "কেন মনে রাখবেন"] || table.rows.count != 3 || table.rows[0][0] != "লুইপা ⭐" {
                failures.append("paste: tab-separated table read as \(table.header) \(table.rows)")
            }
        } else {
            failures.append("paste: tab-separated lines didn't become a table: \(fromText.map { ($0.kind, $0.text) })")
        }

        let fromHTML = paste {
            $0.setString(html, forType: .html)
            $0.setString(tsv, forType: .string)
        }
        let kinds = fromHTML.map(\.kind)
        if let table = fromHTML.first(where: { $0.kind == .table }).map({ NoteTable($0.text) }) {
            if table.header != ["কবি", "কেন মনে রাখবেন"] || table.rows.count != 2 || table.rows[0][0] != "**লুইপা** ⭐"
                || table.rows[0][1] != "চর্যাপদের **আদি কবি**; প্রথম পদটি" || NoteTable.display(table.rows[1][1]) != "৪টি পদ | দুই" {
                failures.append("paste: HTML table read as \(table.header) \(table.rows)")
            }
        } else {
            failures.append("paste: HTML table didn't become a table: \(fromHTML.map { ($0.kind, $0.text) })")
        }
        if kinds.first != .h3 || !kinds.contains(.bullet) || !fromHTML.contains(where: { $0.text == "After *the* table." }) {
            failures.append("paste: HTML read as \(fromHTML.map { ($0.kind, $0.text) })")
        }

        // Pasting in the middle of a long, scrolled note keeps the page where it is.
        let long = Note(categoryID: "nc1", blocks: (0..<120).map { NoteBlock(.p, "Paragraph \($0) with enough words to fill a line or so of the page.") })
        let harness = PasteHarness(note: long)
        let host = NSHostingView(rootView: harness)
        host.frame = NSRect(x: 0, y: 0, width: 640, height: 500)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        func scrollView(_ view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView { return scroll }
            for sub in view.subviews { if let found = scrollView(sub) { return found } }
            return nil
        }
        guard let scroll = scrollView(host), let text = harness.controller.textView as? NoteSourceTextView else {
            return failures + ["paste: no scroll view in the harness"]
        }
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 2000))
        scroll.reflectScrolledClipView(scroll.contentView)
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        let before = scroll.contentView.bounds.minY
        // The caret on a line in view.
        let visible = text.convert(scroll.contentView.bounds, from: scroll.contentView)
        let glyph = text.layoutManager!.glyphIndex(for: NSPoint(x: 10, y: visible.midY), in: text.textContainer!)
        let location = text.layoutManager!.characterIndexForGlyph(at: glyph)
        window.makeFirstResponder(text)
        text.setSelectedRange(NSRange(location: location, length: 0))
        pasteboard.clearContents()
        pasteboard.setString((0..<30).map { "Pasted line \($0)" }.joined(separator: "\n"), forType: .string)
        text.paste(from: pasteboard)
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        host.layoutSubtreeIfNeeded()
        let after = scroll.contentView.bounds.minY
        let caret = text.convert(text.layoutManager!.boundingRect(forGlyphRange: NSRange(location: max(0, text.layoutManager!.glyphIndexForCharacter(at: text.selectedRange().location) - 1), length: 1), in: text.textContainer!), to: scroll.contentView)
        if after < before - 1 || !scroll.contentView.bounds.insetBy(dx: 0, dy: -2).intersects(caret) {
            failures.append("paste: the page moved from \(before) to \(after); caret at \(caret.minY), view \(scroll.contentView.bounds)")
        }
        window.contentView = nil
        return failures
    }

    /// Reader mode's table cells each land in their own column, Bengali two-part vowels ("য়ো") included.
    static func readerTableColumns() -> [String] {
        let table = NoteBlock(.table, "| বলপ্রয়োগ মতবাদ | **জেঙ্কস** | শক্তিশালী দুর্বলকে জয় করে |\n| --- | --- | --- |\n| কৌশল | গোপন | তৃতীয় |")
        let note = Note(categoryID: "nc1", title: "T", blocks: [table])
        let storage = NSTextStorage(attributedString: NoteReaderText.build(note, width: 720, imageURL: { _ in nil }, isKnownNote: { _ in true }))
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: 720, height: 1e7))
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        var columns: [Int: Set<Int>] = [:]
        let ns = storage.string as NSString
        ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: [.byParagraphs, .substringNotRequired]) { _, range, _, _ in
            guard range.length > 0, let cell = (storage.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle)?.textBlocks.last as? NSTextTableBlock else { return }
            let x = Int(layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: range.location), effectiveRange: nil).minX)
            columns[cell.startingColumn, default: []].insert(x)
        }
        let xs = (0..<3).compactMap { columns[$0] }
        if xs.count != 3 || xs.contains(where: { $0.count != 1 }) || Set(xs.flatMap { $0 }).count != 3 {
            return ["reader: table cells out of their columns: \(columns)"]
        }
        return []
    }

    /// The editor as the note page holds it: in a scroll view, its height fed back through state.
    struct PasteHarness: View {
        let note: Note
        let controller = NoteSourceController()
        @State private var height: CGFloat = 0

        var body: some View {
            ScrollView {
                VStack(spacing: 0) {
                    Color.clear.frame(height: 300)
                    NoteSourceView(note: note, controller: controller, hideMarkdown: true, knownNotes: [], imageURL: { _ in nil }, height: height,
                                   onChange: { _ in }, onHeight: { height = $0 }, onExitTop: {}, onOpenImage: { _ in }, onOpenNote: { _ in },
                                   onHoverNote: { _, _ in }, onPasteImage: { _, _ in }, onSlash: { _ in }, slashKey: { _ in false },
                                   onLinkPicker: { _, _ in }, onHeadings: { _ in })
                        .frame(minHeight: height, alignment: .top)
                    Color.clear.frame(height: 160)
                }
                .frame(width: 600)
            }
        }
    }

    /// Draws the note editor's text for a sample note into a PNG (`Myself -renderNoteEditor out.png [-dark]`), to check
    /// its look without touching any store.
    static func renderEditor(to url: URL, dark: Bool) {
        let md = """
        Intro paragraph with **bold**, *italic*, `code`, ==highlight== and a [link](https://example.com). Math $x^2 + y^2$ inline. This line is long enough to wrap onto a second line so the line height can be compared.
        ## Heading two
        Update a prior belief $P(A)$ after observing evidence $B$, off the caret's block.
        A lone variable $x$ and $n$ in a line that stays its normal height.
        - First bullet that is long enough to wrap onto the next line so wrapped spacing shows clearly here.
          - Nested bullet
            - Third level
        - Second bullet
        1. One
        2. Two
        - [ ] Open task
        - [x] Done task
        - [ ] অনুশীলনী ৩.২ সমাধান করা
        - [x] ল্যাব রিপোর্ট জমা দেওয়া
        > A quote that is also fairly long so that it wraps over more than one line in the editor column.
        ২. ভাষাবংশ অনুযায়ী (লিখিত উত্তরে এই শ্রেণিবিভাগ দিন)
        - **অসমিয়া, ওড়িয়া:** বাংলার সবচেয়ে কাছের "সহোদর" ভাষা। শহীদুল্লাহ্‌র চিত্রে অসমিয়া (আসামী) আর বাংলা একই বঙ্গ-কামরূপী শাখার।
        - **নেপালি:** ইন্দো-আর্য, তবে ভিন্ন (পাহাড়ি) শাখার।
        - **Sovereignty** শব্দ ও ধারণার প্রবক্তা: **জাঁ বোঁদা (Jean Bodin)**, গ্রন্থ ***Six Books of the Commonwealth*** (১৫৭৬)।
        ```python
        def f(x):
            return x * 2
        ```
        $$
        \\int_0^1 x^2 dx = \\frac{1}{3}
        $$
        | Name | Value |
        | --- | --- |
        | a | 1 |
        | উপাদান | রাষ্ট্রের চারটি উপাদান: জনসমষ্টি, নির্দিষ্ট ভূখণ্ড, সরকার এবং সার্বভৌমত্ব। এগুলোর একটি না থাকলে রাষ্ট্র গঠিত হয় না, তাই এই ঘরটি কয়েক লাইনে ভাঙবে। |

        | মতবাদ | প্রবক্তা | মূল কথা |
        | --- | --- | --- |
        | ঐশ্বরিক মতবাদ (Divine Origin) | **স্যার রবার্ট ফিলমার** (*Patriarcha*), রাজা **প্রথম জেমস** | সৃষ্টিকর্তা রাষ্ট্র সৃষ্টি করেছেন; রাজা ঈশ্বরের প্রতিনিধি, শুধু ঈশ্বরের কাছে দায়ী (**রাজার দৈব অধিকার**) |
        | বলপ্রয়োগ মতবাদ (Force Theory) | **জেঙ্কস, ট্রিটস্কে, ওপেনহাইমার** | শক্তিশালী দুর্বলকে জয় করে রাষ্ট্র গড়েছে। ট্রিটস্কের মতে, **রাষ্ট্রই শক্তি** |
        | সামাজিক চুক্তি মতবাদ | **হবস, লক, রুশো** | চুক্তির মাধ্যমে রাষ্ট্র সৃষ্টি *(বিস্তারিত সমাজ নোটে আছে)* |
        | মার্কসীয় মতবাদ | **কার্ল মার্কস, এঙ্গেলস** | শ্রেণিসংগ্রামের ফলে রাষ্ট্রের উদ্ভব; রাষ্ট্র শোষক শ্রেণির হাতিয়ার। শ্রেণিহীন সমাজে **রাষ্ট্র বিলুপ্ত হবে** (Withering away of the state) |
        ---
        ## দ্বিতীয় সূত্র
        কোনো বস্তুর ভরবেগের পরিবর্তনের হার তার উপর প্রযুক্ত বলের সমানুপাতিক। ভর স্থির থাকলে লেখা যায় $F = ma$।
        Last line.
        """
        var blocks = NoteBlock.blocks(fromMarkdown: md)
        var toggle = NoteBlock(.toggle, "A toggle (open)")
        var child = NoteBlock(.p, "Inside the toggle")
        child.indent = 1
        var closed = NoteBlock(.toggle, "A folded toggle")
        closed.collapsed = true
        var hidden = NoteBlock(.p, "hidden child")
        hidden.indent = 1
        blocks.insert(contentsOf: [toggle, child, closed, hidden], at: 5)
        toggle.text = ""
        let note = Note(categoryID: "nc1", title: "Test", blocks: blocks)
        for hide in [false, true] {
            let view = NoteSourceView(note: note, controller: NoteSourceController(), hideMarkdown: hide, knownNotes: [], imageURL: { _ in nil }, height: 0,
                                      onChange: { _ in }, onHeight: { _ in }, onExitTop: {}, onOpenImage: { _ in }, onOpenNote: { _ in },
                                      onHoverNote: { _, _ in }, onPasteImage: { _, _ in }, onSlash: { _ in }, slashKey: { _ in false },
                                      onLinkPicker: { _, _ in }, onHeadings: { _ in })
                .frame(width: 720)
                .padding(20)
                .background(Color(nsColor: .textBackgroundColor))
                .environment(\.colorScheme, dark ? .dark : .light)
            let host = NSHostingView(rootView: view)
            host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            host.frame = NSRect(x: 0, y: 0, width: 760, height: 2400)
            host.layoutSubtreeIfNeeded()
            let size = host.fittingSize
            host.frame = NSRect(origin: .zero, size: NSSize(width: 760, height: max(200, size.height)))
            host.layoutSubtreeIfNeeded()
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { continue }
            host.cacheDisplay(in: host.bounds, to: rep)
            let out = hide ? url.deletingPathExtension().appendingPathExtension("hidden.png") : url
            try? rep.representation(using: .png, properties: [:])?.write(to: out)
        }
        // Reader mode, drawn whole and then in 50 pt strips, as a scrolling view redraws itself.
        let reader = NoteReaderView(note: note, imageURL: { _ in nil }, onOpenImage: { _ in }, isKnownNote: { _ in true },
                                    onOpenNote: { _ in }, onHoverNote: { _, _ in })
            .frame(width: 720)
            .padding(20)
            .background(Color(nsColor: .textBackgroundColor))
            .environment(\.colorScheme, dark ? .dark : .light)
        let host = NSHostingView(rootView: reader)
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        host.frame = NSRect(x: 0, y: 0, width: 760, height: 2400)
        host.layoutSubtreeIfNeeded()
        host.frame = NSRect(origin: .zero, size: NSSize(width: 760, height: max(200, host.fittingSize.height)))
        host.layoutSubtreeIfNeeded()
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: url.deletingPathExtension().appendingPathExtension("reader.png"))
            let strips = NSImage(size: host.bounds.size)
            strips.lockFocus()
            var y: CGFloat = 0
            while y < host.bounds.height {
                let strip = NSRect(x: 0, y: y, width: host.bounds.width, height: min(50, host.bounds.height - y))
                if let piece = host.bitmapImageRepForCachingDisplay(in: strip) {
                    host.cacheDisplay(in: strip, to: piece)
                    // The host is flipped; the image isn't.
                    piece.draw(in: NSRect(x: 0, y: host.bounds.height - strip.maxY, width: strip.width, height: strip.height))
                }
                y += 50
            }
            strips.unlockFocus()
            if let tiff = strips.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) {
                try? bitmap.representation(using: .png, properties: [:])?.write(to: url.deletingPathExtension().appendingPathExtension("strips.png"))
            }
        }
    }
}
#endif
#endif
