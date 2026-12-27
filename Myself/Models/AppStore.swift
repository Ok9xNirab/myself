import SwiftUI

enum Page: String, CaseIterable, Identifiable, Hashable {
    case dashboard, todos, university, office, jobStudy, products, workout, notes, books

    var id: Self { self }

    var title: String {
        switch self {
        case .dashboard: "Dashboard"
        case .todos: "TODOs"
        case .university: "University"
        case .office: "Office Tasks"
        case .jobStudy: "Job Study"
        case .products: "Product Dev"
        case .workout: "Workout"
        case .notes: "Notes"
        case .books: "Book Notes"
        }
    }

    var subtitle: String {
        switch self {
        case .dashboard: "Everything that matters, at a glance"
        case .todos: "Your personal task list"
        case .university: "Classes, syllabus, assignments & exams"
        case .office: "Work items — always high priority"
        case .jobStudy: "Interview prep with revision tracking"
        case .products: "Your solo company, on Kanban boards"
        case .workout: "Programs, streaks & progress"
        case .notes: "Pages by category"
        case .books: "Reading notes, linked to everything you know"
        }
    }

    var systemImage: String {
        switch self {
        // The v2 design's icons; each has a `.fill` variant, which the sidebar lays under the outline as a tint.
        case .dashboard: "square.grid.2x2"
        case .todos: "checkmark.circle"
        case .university: "graduationcap"
        case .office: "briefcase"
        case .jobStudy: "book.closed"
        case .products: "square.stack.3d.up"
        case .workout: "flame"
        case .notes: "doc.text"
        case .books: "book"
        }
    }

    var group: String {
        switch self {
        case .dashboard: "Overview"
        case .todos, .university, .office, .jobStudy: "Plan & Track"
        case .products: "Build"
        case .notes, .books: "Capture"
        case .workout: "Health"
        }
    }

    /// Pages that Settings › Features can turn off. Dashboard and TODOs are always on.
    var isOptional: Bool { self != .dashboard && self != .todos }

    /// One-line description shown in Settings › Features.
    var featureDescription: String {
        switch self {
        case .dashboard: "Everything that matters, at a glance"
        case .todos: "Your personal task list"
        case .university: "Classes, syllabus, assignments and exams"
        case .office: "Work items with reference links"
        case .jobStudy: "Interview prep with revision tracking"
        case .products: "Kanban boards for your products"
        case .workout: "Programs, streaks and progress"
        case .notes: "Pages by category with LaTeX, code and Bengali"
        case .books: "Reading notes per book, linked to your other notes"
        }
    }

    /// Pages that render as a blurred, non-interactive preview behind a "Coming soon" card.
    var isComingSoon: Bool { self == .workout }

    /// False for pages left out of this build. Unfinished ("Coming soon") pages only ship in the DMG, because App
    /// Review rejects placeholder features; App Store builds hide them everywhere, including Settings › Features.
    var isAvailable: Bool {
        #if DIRECT_DISTRIBUTION
        true
        #else
        !isComingSoon
        #endif
    }

    /// Icon tile colour in Settings › Features.
    /// The page's colour in the sidebar and headers (the design's `--c`).
    var tint: Color {
        switch self {
        case .dashboard: Color.dynamic(light: 0x5856D6, dark: 0x8E8CF2)
        case .todos: Color.dynamic(light: 0x1F9A5A, dark: 0x5FD393)
        case .office: Color.dynamic(light: 0x2F6FEC, dark: 0x7AA6FF)
        case .university: Color.dynamic(light: 0x7A4FE0, dark: 0xB9A0FF)
        case .jobStudy: Color.dynamic(light: 0xE06A00, dark: 0xFFAE5C)
        case .products: Color.dynamic(light: 0x1F8A4F, dark: 0x5FD393)
        case .workout: Color.dynamic(light: 0xD63A3A, dark: 0xFF7B7B)
        case .notes: Color.dynamic(light: 0x11808E, dark: 0x4CC9D8)
        case .books: Color.dynamic(light: 0x8F5A26, dark: 0xD49A60)
        }
    }

    /// Order of the sidebar's "Spaces" (everything but Dashboard and TODOs).
    static let spaceOrder: [Page] = [.office, .university, .jobStudy, .products, .workout, .notes, .books]

    var featureColor: Color { tint }


    /// Sidebar section order. `allCases` order can't drive it: new pages go last to keep the ⌘1–⌘9 shortcuts stable.
    private static let groupOrder = ["Overview", "Plan & Track", "Capture", "Build", "Health"]

    /// Sidebar sections, in order, holding only the given pages.
    static func groups(_ pages: [Page]) -> [(name: String, pages: [Page])] {
        var out: [(String, [Page])] = []
        for page in pages {
            if let i = out.firstIndex(where: { $0.0 == page.group }) { out[i].1.append(page) } else { out.append((page.group, [page])) }
        }
        return out.sorted { (groupOrder.firstIndex(of: $0.0) ?? .max) < (groupOrder.firstIndex(of: $1.0) ?? .max) }
    }
}

enum SettingsTab: Hashable { case appearance, typography, features, system, iCloud, data }

enum NoteRequest: Equatable { case open(ID), new }

/// A University record open in its editor sheet; one that isn't in the store yet is a new one.
enum UniversityEditor: Identifiable {
    case klass(UniClass), assignment(Assignment), exam(Exam), subject(SyllabusSubject)

    var id: ID {
        switch self {
        case .klass(let r): r.id
        case .assignment(let r): r.id
        case .exam(let r): r.id
        case .subject(let r): r.id
        }
    }
}

/// App state. TODOs, labels, office tasks, notes, books, University and Job Study are persisted and synced through `CloudStore`; the other features are still
/// in-memory sample content. Feature visibility is stored in UserDefaults.
@Observable
final class AppStore {
    /// TODO and Product Dev labels together, as they're stored; read `labels` or `productLabels`.
    private(set) var allLabels: [TaskLabel] = []
    var labels: [TaskLabel] { allLabels.filter { !$0.isProduct } }
    var productLabels: [TaskLabel] { allLabels.filter(\.isProduct) }
    private(set) var todos: [Todo] = []
    private(set) var office: [OfficeTask] = []
    private(set) var university = University()
    private(set) var universityNotes = UniversityNotes()
    private(set) var products: [Product] = []
    private(set) var cards: [KanbanCard] = []
    private(set) var jobStudy: [StudySubject] = []
    var workout = SampleData.workout()
    private(set) var noteCategories: [NoteCategory] = []
    private(set) var notes: [Note] = [] {
        didSet {
            let summaries = notes.map { NoteSummary($0) }
            if summaries != noteSummaries { noteSummaries = summaries }
        }
    }
    /// The notes list's view of `notes`; read it instead of `notes` where only these fields are shown.
    private(set) var noteSummaries: [NoteSummary] = []
    private(set) var bookCategories: [BookCategory] = []
    private(set) var books: [Book] = []

    // Navigation history (⌘[ / ⌘])
    private(set) var history: [Page] = [.dashboard]
    private(set) var historyIndex = 0
    var isQuickOpenPresented = false
    var isSettingsPresented = false
    var settingsTab: SettingsTab = .appearance
    /// The todo open in the editor sheet; a todo that isn't in `todos` yet is a new one.
    var editingTodo: Todo?
    /// Asks the Notes page to open or create a note (Quick Open, File › New Note); the page clears it.
    var noteRequest: NoteRequest?
    /// Asks the Book Notes page to open a reading note; the page clears it.
    var bookNoteRequest: ID?
    /// Set when the current page is clicked again in the sidebar: Notes goes back to its list, Book Notes to its
    /// library. The page clears it.
    var homeRequest: Page?
    var editingUniversity: UniversityEditor?
    /// The office task open in the editor sheet; one that isn't in `office` yet is a new one.
    var editingOffice: OfficeTask?
    /// The board Product Dev shows; nil means the first one.
    var selectedProduct: ID?


    let sync: CloudStore
    /// The small message at the bottom of the main window ("iCloud synced"); `showToast` sets it.
    private(set) var toast: Toast?
    @ObservationIgnored private var toastDismiss: Task<Void, Never>?
    /// Last appearance/feature snapshot pushed to or pulled from iCloud key-value storage.
    @ObservationIgnored private var syncedSettings: SyncedSettings?
    @ObservationIgnored private var applyingRemoteSettings = false
    @ObservationIgnored private var defaultsObserver: NSObjectProtocol?
    /// Notes edited in memory but not written yet; typing is saved in one write once it pauses.
    @ObservationIgnored private var unsavedNotes: Set<ID> = []
    @ObservationIgnored private var noteSave = SaveDebounce()
    /// Books edited in memory but not written yet, like `unsavedNotes`: their fields save once typing pauses.
    @ObservationIgnored private var unsavedBooks: Set<ID> = []
    @ObservationIgnored private var bookSave = SaveDebounce()
    @ObservationIgnored private var universityNotesUnsaved = false
    @ObservationIgnored private var universityNotesSave = SaveDebounce()
    @ObservationIgnored private var terminateObserver: NSObjectProtocol?

    /// Features turned off in Settings. Their data is kept; they're only hidden.
    private(set) var disabledPages: Set<Page> = Set(
        (UserDefaults.standard.stringArray(forKey: "disabledFeatures") ?? []).compactMap(Page.init(rawValue:))
    ) {
        didSet { if disabledPages != oldValue { shareDisabledFeatures() } }
    }

    /// Copies Settings › Features into the App Group, where widgets of turned-off features read it.
    private func shareDisabledFeatures() {
        SharedStore.defaults.set(Page.allCases.filter { !isEnabled($0) }.map(\.rawValue).sorted(), forKey: SharedStore.disabledFeaturesKey)
        WidgetRefresh.schedule()
    }

    convenience init() {
        self.init(sync: CloudStore())
    }

    #if DEBUG
    /// A store on a temporary file, for the self-test and profiling; it never syncs.
    convenience init(testStoreAt url: URL) {
        self.init(sync: CloudStore(testStoreAt: url))
    }
    #endif

    private init(sync: CloudStore) {
        self.sync = sync
        loadSampleFeatures()
        shareDisabledFeatures()
        shareStudyDueDays()
        sync.onChange = { [weak self] in self?.reloadSynced() }
        reloadSynced()
        importLocalFolderOnce()
        #if os(macOS)
        terminateObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveTypedText() }
        }
        #endif
        // Fresh folder: create the default labels. Their fixed IDs stop two Macs from seeding duplicates.
        if labels.isEmpty, !sync.hasRecords(TaskLabel.self) {
            for label in SampleData.labels { sync.save(label, onlyIfNewer: true) }
            reloadSynced()
        }
        if noteCategories.isEmpty, !sync.hasRecords(NoteCategory.self) {
            for category in SampleData.noteCategories { sync.save(category, onlyIfNewer: true) }
            reloadSynced()
        }
        // Product Dev's default labels, once per Mac (so deleting them all doesn't bring them back). Fixed IDs and
        // `onlyIfNewer` keep a second Mac from duplicating them or undoing renames.
        if productLabels.isEmpty, !UserDefaults.standard.bool(forKey: Self.seededProductLabels) {
            for label in SampleData.productLabels { sync.save(label, onlyIfNewer: true) }
            reloadSynced()
        }
        UserDefaults.standard.set(true, forKey: Self.seededProductLabels)
        syncedSettings = localSettings()
        defaultsObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pushSettings() }
        }
    }

    /// Settings › Reset: replaces todos, labels, office tasks, notes, University, Job Study and Product Dev (in iCloud too) and every other feature with the samples.
    func loadSampleData() {
        sync.batch(replaceWithSamples)
        reloadSynced()
    }

    private func replaceWithSamples() {
        for todo in todos { sync.delete(Todo.self, id: todo.id) }
        allLabels = SampleData.labels + SampleData.productLabels
        todos = SampleData.todos()
        for label in allLabels { sync.save(label) }
        for todo in todos { sync.save(todo) }
        for task in office { sync.delete(OfficeTask.self, id: task.id) }
        office = SampleData.office()
        for task in office { sync.save(task) }
        unsavedNotes = []
        for note in notes { sync.delete(Note.self, id: note.id) }
        for category in noteCategories { sync.delete(NoteCategory.self, id: category.id) }
        noteCategories = SampleData.noteCategories + [SampleData.philosophyCategory]
        notes = SampleData.notes()
        for category in noteCategories { sync.save(category) }
        for note in notes { sync.save(note) }
        unsavedBooks = []
        for book in books {
            if let cover = book.cover { sync.deleteImage(cover) }
            sync.delete(Book.self, id: book.id)
        }
        for category in bookCategories { sync.delete(BookCategory.self, id: category.id) }
        bookCategories = SampleData.bookCategories
        books = SampleData.books()
        for category in bookCategories { sync.save(category) }
        for book in books { sync.save(book) }
        loadSampleUniversity()
        for subject in jobStudy { sync.delete(StudySubject.self, id: subject.id) }
        jobStudy = SampleData.jobStudy()
        for subject in jobStudy { sync.save(subject) }
        for product in products { sync.delete(Product.self, id: product.id) }
        for card in cards { sync.delete(KanbanCard.self, id: card.id) }
        (products, cards) = SampleData.products()
        for product in products { sync.save(product) }
        for card in cards { sync.save(card) }
        loadSampleFeatures()
    }

    /// The records that came from the samples (Settings › Reset, or a test build's data leaking in): the samples' fixed
    /// IDs, and for records whose sample copies get random IDs, an exact title match. The default labels and note
    /// categories (`l1`…, `pl1`…, `nc1`…`nc4`) are kept, since every install has them.
    struct SampleMatches {
        var todos: [ID] = [], office: [ID] = [], notes: [ID] = [], noteCategories: [ID] = []
        var books: [Book] = [], bookCategories: [ID] = []
        var classes: [ID] = [], syllabus: [ID] = [], assignments: [ID] = [], exams: [ID] = []
        var universityNotes = false
        var studySubjects: [ID] = [], products: [ID] = [], cards: [ID] = []

        var count: Int {
            todos.count + office.count + notes.count + noteCategories.count + books.count + bookCategories.count
                + classes.count + syllabus.count + assignments.count + exams.count + (universityNotes ? 1 : 0)
                + studySubjects.count + products.count + cards.count
        }
    }

    func sampleMatches() -> SampleMatches {
        var m = SampleMatches()
        m.todos = todos.filter { Set(SampleData.todos().map(\.title)).contains($0.title) }.map(\.id)
        m.office = office.filter { Set(SampleData.office().map(\.title)).contains($0.title) }.map(\.id)

        let sampleNotes = Set(SampleData.notes().map(\.id))
        m.notes = notes.filter { sampleNotes.contains($0.id) }.map(\.id)
        // The sample-only Philosophy category, unless the user filed their own notes in it.
        let philosophy = SampleData.philosophyCategory.id
        if noteCategories.contains(where: { $0.id == philosophy }),
           !notes.contains(where: { $0.categoryID == philosophy && !sampleNotes.contains($0.id) }) {
            m.noteCategories = [philosophy]
        }

        let sampleBooks = Set(SampleData.books().map(\.id))
        m.books = books.filter { sampleBooks.contains($0.id) }
        m.bookCategories = SampleData.bookCategories.map(\.id).filter { id in
            bookCategories.contains { $0.id == id } && !books.contains { $0.categoryID == id && !sampleBooks.contains($0.id) }
        }

        let u = SampleData.university()
        m.classes = university.classes.filter { Set(u.classes.map(\.id)).contains($0.id) }.map(\.id)
        m.syllabus = university.syllabus.filter { Set(u.syllabus.map(\.id)).contains($0.id) }.map(\.id)
        m.assignments = university.assignments.filter { Set(u.assignments.map(\.title)).contains($0.title) }.map(\.id)
        m.exams = university.exams.filter { exam in
            u.exams.contains { $0.subject == exam.subject && $0.kind == exam.kind && $0.prep == exam.prep }
        }.map(\.id)
        m.universityNotes = universityNotes.text == SampleData.universityNotes

        m.studySubjects = jobStudy.filter { Set(SampleData.jobStudy().map(\.id)).contains($0.id) }.map(\.id)
        let sample = SampleData.products()
        m.products = products.filter { Set(sample.products.map(\.id)).contains($0.id) }.map(\.id)
        m.cards = cards.filter { card in
            m.products.contains(card.productID) || sample.cards.contains { $0.title == card.title && $0.productID == card.productID }
        }.map(\.id)
        return m
    }

    /// Settings › Remove Sample Data: deletes `sampleMatches()` here and in iCloud, keeping everything else.
    func removeSampleData() {
        saveTypedText()
        let m = sampleMatches()
        guard m.count > 0 else { return }
        sync.batch {
            for id in m.todos { sync.delete(Todo.self, id: id) }
            for id in m.office { sync.delete(OfficeTask.self, id: id) }
            for id in m.notes { sync.delete(Note.self, id: id) }
            for id in m.noteCategories { sync.delete(NoteCategory.self, id: id) }
            for book in m.books {
                if let cover = book.cover { sync.deleteImage(cover) }
                sync.delete(Book.self, id: book.id)
            }
            for id in m.bookCategories { sync.delete(BookCategory.self, id: id) }
            for id in m.classes { sync.delete(UniClass.self, id: id) }
            for id in m.syllabus { sync.delete(SyllabusSubject.self, id: id) }
            for id in m.assignments { sync.delete(Assignment.self, id: id) }
            for id in m.exams { sync.delete(Exam.self, id: id) }
            if m.universityNotes {
                universityNotesUnsaved = false
                universityNotes = UniversityNotes(text: "", updatedAt: .now)
                sync.save(universityNotes)
            }
            for id in m.studySubjects { sync.delete(StudySubject.self, id: id) }
            for id in m.cards { sync.delete(KanbanCard.self, id: id) }
            for id in m.products { sync.delete(Product.self, id: id) }
        }
        reloadSynced()
    }

    private func loadSampleFeatures() {
        workout = SampleData.workout()
    }

    private func loadSampleUniversity() {
        let u = university
        for r in u.classes { sync.delete(UniClass.self, id: r.id) }
        for r in u.syllabus { sync.delete(SyllabusSubject.self, id: r.id) }
        for r in u.assignments { sync.delete(Assignment.self, id: r.id) }
        for r in u.exams { sync.delete(Exam.self, id: r.id) }
        university = SampleData.university()
        for r in university.classes { sync.save(r) }
        for r in university.syllabus { sync.save(r) }
        for r in university.assignments { sync.save(r) }
        for r in university.exams { sync.save(r) }
        universityNotesUnsaved = false
        universityNotes = UniversityNotes(text: SampleData.universityNotes, updatedAt: .now)
        sync.save(universityNotes)
    }

    // MARK: Navigation

    var page: Page { history[historyIndex] }
    /// What the toolbar breadcrumb shows after a page's name ("Notes / University"), set by the page itself. It only
    /// shows while `crumb.page` is the current page.
    var crumb: (page: Page, detail: String)?
    var canGoBack: Bool { historyIndex > 0 }
    var canGoForward: Bool { historyIndex < history.count - 1 }

    /// The sidebar's click: goes to the page, or, if it's already open, asks it to show its top level.
    func select(_ page: Page) {
        guard page == self.page else { return go(page) }
        if page == .notes || page == .books { homeRequest = page }
    }

    func go(_ page: Page) {
        isQuickOpenPresented = false
        guard page != self.page, isEnabled(page) else { return }
        history = Array(history.prefix(historyIndex + 1)) + [page]
        historyIndex += 1
    }

    /// Follows a `myself://` link from a widget. A turned-off feature's link lands on the Dashboard.
    func open(_ link: DeepLink) {
        switch link {
        case .dashboard: go(.dashboard)
        case .todos: go(.todos)
        case .newTodo: newTodo()
        case .office: go(isEnabled(.office) ? .office : .dashboard)
        case .university: go(isEnabled(.university) ? .university : .dashboard)
        case .jobStudy: go(isEnabled(.jobStudy) ? .jobStudy : .dashboard)
        case .notes: go(isEnabled(.notes) ? .notes : .dashboard)
        case .newNote: if isEnabled(.notes) { newNote() } else { newTodo() }
        }
    }

    func back() { if canGoBack { historyIndex -= 1 } }
    func forward() { if canGoForward { historyIndex += 1 } }

    func openSettings(_ tab: SettingsTab) {
        settingsTab = tab
        isQuickOpenPresented = false
        isSettingsPresented = true
    }

    // MARK: Features

    /// Job Study: a topic is due again this many days after its last revision (Settings › Features).
    private(set) var studyDueDays = StudyTopic.validDueDays(UserDefaults.standard.integer(forKey: PrefKey.studyDueDays))

    func setStudyDueDays(_ days: Int) {
        let days = StudyTopic.validDueDays(days)
        guard days != studyDueDays else { return }
        studyDueDays = days
        shareStudyDueDays()
        UserDefaults.standard.set(days, forKey: PrefKey.studyDueDays)
    }

    /// Hands the interval to the due rule (`StudyTopic.isDue`) and to the App Group, where widgets read it.
    private func shareStudyDueDays() {
        StudyTopic.dueDays = studyDueDays
        SharedStore.defaults.set(studyDueDays, forKey: SharedStore.studyDueDaysKey)
        WidgetRefresh.schedule()
    }

    func isEnabled(_ page: Page) -> Bool { page.isAvailable && !disabledPages.contains(page) }

    var enabledPages: [Page] { Page.allCases.filter(isEnabled) }

    func setEnabled(_ page: Page, _ enabled: Bool) {
        guard page.isOptional else { return }
        if enabled { disabledPages.remove(page) } else { disabledPages.insert(page) }
        UserDefaults.standard.set(disabledPages.map(\.rawValue).sorted(), forKey: "disabledFeatures")
        if !enabled { removeFromHistory(page) }
    }

    /// Drops a hidden page from back/forward history; if it was showing, you land on the page before it (or the Dashboard).
    private func removeFromHistory(_ hidden: Page) {
        var kept: [Page] = []
        var index = 0
        for (i, page) in history.enumerated() {
            if page != hidden, page != kept.last { kept.append(page) }
            if i == historyIndex { index = max(0, kept.count - 1) }
        }
        if kept.isEmpty { kept = [.dashboard] }
        history = kept
        historyIndex = min(index, kept.count - 1)
    }

    // MARK: Derived

    func label(_ id: ID) -> TaskLabel? { allLabels.first { $0.id == id } }

    /// Sidebar badge counts.
    /// A class on a particular day, for the sidebar's "Up next".
    struct ClassSession {
        var uniClass: UniClass
        var dayOffset: Int
        var id: String { "\(uniClass.id)-\(dayOffset)" }

        var dayLabel: String {
            switch dayOffset {
            case 0: "Today"
            case 1: "Tomorrow"
            default: Day.calendar.date(byAdding: .day, value: dayOffset, to: .now)?.formatted(.dateTime.weekday(.wide)) ?? ""
            }
        }
    }

    /// The next class that hasn't started yet, within a week.
    func nextClass(now: Date = .now) -> ClassSession? {
        let calendar = Day.calendar
        let minute = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        for offset in 0..<8 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: now) else { continue }
            let weekday = Weekday.of(day)
            let next = university.classes
                .filter { $0.days.contains(weekday) && (offset > 0 || $0.time.hour * 60 + $0.time.minute > minute) }
                .min { $0.time < $1.time }
            if let next { return ClassSession(uniClass: next, dayOffset: offset) }
        }
        return nil
    }

    func count(for page: Page) -> Int {
        switch page {
        case .dashboard, .notes: 0
        case .books: books.filter { $0.status == .reading }.count
        case .todos: todos.filter { !$0.done }.count
        case .office: office.filter { !$0.done }.count
        case .university: university.assignments.filter { !$0.done }.count
        case .products: cards(in: .inProgress).count
        case .workout: workout.streak
        case .jobStudy:
            // Read here so views showing the count redraw when the interval changes.
            studyDueDays > 0 ? jobStudy.reduce(0) { $0 + $1.dueCount } : 0
        }
    }

    // MARK: Mutations

    func newTodo() {
        go(.todos)
        editingTodo = Todo(title: "")
    }

    /// Adds or updates a todo and saves it.
    func saveTodo(_ todo: Todo, undoManager: UndoManager? = nil) {
        var todo = todo
        todo.updatedAt = .now
        let old = todos.first { $0.id == todo.id }
        if let i = todos.firstIndex(where: { $0.id == todo.id }) { todos[i] = todo } else { todos.append(todo) }
        sync.save(todo)
        undoManager?.registerUndo(withTarget: self) { store in
            if let old { store.saveTodo(old, undoManager: undoManager) } else { store.deleteTodo(todo.id, undoManager: undoManager) }
        }
        undoManager?.setActionName(old == nil ? "Add Todo" : "Edit Todo")
    }

    func toggleTodo(_ id: ID, undoManager: UndoManager? = nil) {
        guard var todo = todos.first(where: { $0.id == id }) else { return }
        todo.done.toggle()
        todo.completedAt = todo.done ? .now : nil
        saveTodo(todo, undoManager: undoManager)
        undoManager?.setActionName(todo.done ? "Complete Todo" : "Reopen Todo")
    }

    func deleteTodo(_ id: ID, undoManager: UndoManager? = nil) {
        guard let todo = todos.first(where: { $0.id == id }) else { return }
        todos.removeAll { $0.id == id }
        sync.delete(Todo.self, id: id)
        undoManager?.registerUndo(withTarget: self) { $0.saveTodo(todo, undoManager: undoManager) }
        undoManager?.setActionName("Delete Todo")
    }

    @discardableResult
    func addLabel(name: String, hex: UInt32, scope: TaskLabel.Scope = .todo) -> TaskLabel? {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return nil }
        let siblings = scope == .product ? productLabels : labels
        let label = TaskLabel(id: newID(), name: name, hex: hex, sortOrder: (siblings.map(\.sortOrder).max() ?? -1) + 1, updatedAt: .now,
                              scope: scope == .product ? .product : nil)
        allLabels.append(label)
        sync.save(label)
        return label
    }

    /// Deletes a label and takes it off every todo and card.
    func deleteLabel(_ id: ID) {
        allLabels.removeAll { $0.id == id }
        sync.delete(TaskLabel.self, id: id)
        for var todo in todos where todo.labelIDs.contains(id) {
            todo.labelIDs.removeAll { $0 == id }
            saveTodo(todo)
        }
        for var card in cards where card.labelIDs.contains(id) {
            card.labelIDs.removeAll { $0 == id }
            saveCard(card)
        }
    }

    // Debug builds have their own store (`SharedStore`) but share these defaults with the installed app.
    #if DEBUG
    private static let seededProductLabels = "seededProductLabels-debug"
    #else
    private static let seededProductLabels = "seededProductLabels"
    #endif

    /// Cards used to share the TODO labels. Each TODO label a card still points at gets a Product Dev copy, with an
    /// ID derived from the original so two Macs migrating at once make the same copy, and the card moves to it.
    private func moveCardsToProductLabels() {
        let todoLabels = Dictionary(labels.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for var card in cards where card.labelIDs.contains(where: { todoLabels[$0] != nil }) {
            card.labelIDs = card.labelIDs.map { id in
                guard let original = todoLabels[id] else { return id }
                let copyID = "p-\(id)"
                if label(copyID) == nil {
                    let copy = TaskLabel(id: copyID, name: original.name, hex: original.hex,
                                         sortOrder: (productLabels.map(\.sortOrder).max() ?? -1) + 1, updatedAt: .now, scope: .product)
                    allLabels.append(copy)
                    sync.save(copy, onlyIfNewer: true)
                }
                return copyID
            }
            saveCard(card)
        }
    }

    // MARK: Office

    func newOfficeTask() {
        go(.office)
        editingOffice = OfficeTask(title: "", due: Day.offset(0))
    }

    func saveOfficeTask(_ task: OfficeTask, undoManager: UndoManager? = nil) {
        let isNew = !office.contains { $0.id == task.id }
        put(task, in: \.office, undoManager: undoManager, action: isNew ? "Add Office Task" : "Edit Office Task")
    }

    func toggleOffice(_ id: ID, undoManager: UndoManager? = nil) {
        guard var task = office.first(where: { $0.id == id }) else { return }
        task.done.toggle()
        task.completedAt = task.done ? .now : nil
        put(task, in: \.office, undoManager: undoManager, action: task.done ? "Complete Office Task" : "Reopen Office Task")
    }

    func deleteOfficeTask(_ id: ID, undoManager: UndoManager? = nil) {
        remove(id, from: \.office, undoManager: undoManager, action: "Delete Office Task")
    }

    // MARK: Notes

    func noteCategory(_ id: ID) -> NoteCategory? { noteCategories.first { $0.id == id } }

    /// File › New Note: opens the Notes page and asks it for a new note in the category it shows.
    func newNote() {
        go(.notes)
        noteRequest = .new
    }

    /// Opens a note from outside its page: Notes, or Book Notes for a reading note.
    func openNote(_ id: ID) {
        if notes.first(where: { $0.id == id })?.bookID != nil {
            go(.books)
            bookNoteRequest = id
        } else {
            go(.notes)
            noteRequest = .open(id)
        }
    }

    @discardableResult
    func addNote(in categoryID: ID, title: String = "") -> Note {
        let note = Note(categoryID: categoryID, title: title)
        notes.append(note)
        sync.save(note)
        return note
    }

    /// Edits a note's content. Memory updates straight away; the store saves once typing pauses.
    /// Returns the data of image files the edit deleted, for an undo.
    @discardableResult
    func editNote(_ id: ID, _ edit: (inout Note) -> Void) -> [String: Data] {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return [:] }
        var note = notes[i]
        edit(&note)
        guard note != notes[i] else { return [:] }
        note.editedAt = .now
        note.updatedAt = .now
        let images = Set(notes[i].imageNames)
        notes[i] = note
        // An image block removed, replaced or turned into text takes its file with it.
        let released = releaseImages(images.subtracting(note.imageNames))
        unsavedNotes.insert(id)
        noteSave.schedule { [weak self] in self?.saveUnsavedNotes() }
        return released
    }

    /// Replaces a note's blocks as one undoable step (deleting blocks); image files it deletes come back on undo.
    func setNoteBlocks(_ id: ID, _ blocks: [NoteBlock], actionName: String, undoManager: UndoManager?) {
        guard let old = notes.first(where: { $0.id == id })?.blocks, old != blocks else { return }
        let released = editNote(id) { $0.blocks = blocks }
        undoManager?.registerUndo(withTarget: self) { store in
            for (name, data) in released { store.sync.saveImage(data, name: name) }
            store.setNoteBlocks(id, old, actionName: actionName, undoManager: undoManager)
        }
        undoManager?.setActionName(actionName)
    }

    /// Stores an image for a note's image block and returns its file name (`NoteBlock.image`).
    func addNoteImage(_ data: Data, ext: String) -> String? {
        sync.saveImage(data, ext: ext)
    }

    /// Deletes the image files no note refers to any more (a duplicated note shares its images) and returns
    /// their data, so undoing a deletion can write them back.
    @discardableResult
    private func releaseImages(_ names: some Collection<String>) -> [String: Data] {
        guard !names.isEmpty else { return [:] }
        let used = Set(notes.flatMap(\.imageNames))
        var released: [String: Data] = [:]
        for name in names where !used.contains(name) {
            released[name] = sync.imageData(name)
            sync.deleteImage(name)
        }
        return released
    }

    /// Writes notes edited with `editNote` that haven't been saved yet.
    func saveUnsavedNotes() {
        noteSave.cancel()
        for id in unsavedNotes {
            if let note = notes.first(where: { $0.id == id }) { sync.save(note) }
        }
        unsavedNotes = []
    }

    /// Changes that aren't edits (pin, move): saved at once and they keep the "Date edited".
    private func updateNotes(_ ids: [ID], _ change: (inout Note) -> Void) {
        for i in notes.indices where ids.contains(notes[i].id) {
            change(&notes[i])
            notes[i].updatedAt = .now
            unsavedNotes.remove(notes[i].id)
            sync.save(notes[i])
        }
    }

    func setPinned(_ ids: [ID], _ pinned: Bool) { updateNotes(ids) { $0.pinned = pinned } }

    // MARK: Note icon and cover

    /// Changes a note's icon or cover. Like pinning it isn't an edit, so "Date edited" stays; an uploaded image it
    /// replaces is deleted unless another note shares it, and comes back on undo.
    func setNoteLook(_ id: ID, actionName: String, undoManager: UndoManager?, _ change: (inout Note) -> Void) {
        guard let old = notes.first(where: { $0.id == id }) else { return }
        var note = old
        change(&note)
        guard note != old else { return }
        updateNotes([id], change)
        let released = releaseImages(Set(old.imageNames).subtracting(note.imageNames))
        undoManager?.registerUndo(withTarget: self) { store in
            for (name, data) in released { store.sync.saveImage(data, name: name) }
            store.setNoteLook(id, actionName: actionName, undoManager: undoManager) {
                ($0.icon, $0.iconColor, $0.iconImage, $0.cover, $0.coverImage) = (old.icon, old.iconColor, old.iconImage, old.cover, old.coverImage)
            }
        }
        undoManager?.setActionName(actionName)
    }

    /// Stores an uploaded icon (PNG, 256 px) or cover (JPEG, 2000 px) image and returns its file name.
    func addNoteLookImage(_ data: Data, icon: Bool) -> String? {
        guard let image = NoteImages.downsized(from: data, maxPixels: icon ? 256 : 2000, png: icon) else { return nil }
        return sync.saveImage(image, ext: icon ? "png" : "jpg")
    }

    /// Turns reader mode on or off; like pinning, it isn't an edit, so "Date edited" stays.
    func setReaderMode(_ id: ID, _ on: Bool) { updateNotes([id]) { $0.readerMode = on ? true : nil } }

    func moveNotes(_ ids: [ID], to categoryID: ID) { updateNotes(ids) { $0.categoryID = categoryID } }

    @discardableResult
    func duplicateNote(_ id: ID) -> Note? {
        guard var copy = notes.first(where: { $0.id == id }) else { return nil }
        copy.id = newID()
        copy.title += " copy"
        copy.pinned = false
        copy.blocks = copy.blocks.map { var b = $0; b.id = newID(); return b }
        (copy.createdAt, copy.editedAt, copy.updatedAt) = (.now, .now, .now)
        notes.append(copy)
        sync.save(copy)
        return copy
    }

    /// Returns the data of the images deleted with the notes, for an undo registered by the caller.
    @discardableResult
    func deleteNotes(_ ids: [ID], undoManager: UndoManager? = nil) -> [String: Data] {
        let removed = notes.filter { ids.contains($0.id) }
        guard !removed.isEmpty else { return [:] }
        notes.removeAll { ids.contains($0.id) }
        for note in removed {
            unsavedNotes.remove(note.id)
            sync.delete(Note.self, id: note.id)
        }
        let images = releaseImages(removed.flatMap(\.imageNames))
        undoManager?.registerUndo(withTarget: self) { $0.restore(notes: removed, categories: [], images: images, undoManager: undoManager) }
        undoManager?.setActionName(removed.count == 1 ? "Delete Note" : "Delete Notes")
        return images
    }

    @discardableResult
    func addNoteCategory(name: String, hex: UInt32? = nil) -> NoteCategory? {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return nil }
        let category = NoteCategory(id: newID(), name: name, hex: hex ?? NoteCategory.palette[noteCategories.count % NoteCategory.palette.count],
                                    sortOrder: (noteCategories.map(\.sortOrder).max() ?? -1) + 1, updatedAt: .now)
        noteCategories.append(category)
        sync.save(category)
        return category
    }

    func renameNoteCategory(_ id: ID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, let i = noteCategories.firstIndex(where: { $0.id == id }), noteCategories[i].name != name else { return }
        noteCategories[i].name = name
        noteCategories[i].updatedAt = .now
        sync.save(noteCategories[i])
    }

    /// Deletes a category together with its notes.
    func deleteNoteCategory(_ id: ID, undoManager: UndoManager? = nil) {
        guard let category = noteCategory(id) else { return }
        let removed = notes.filter { $0.categoryID == id }
        noteCategories.removeAll { $0.id == id }
        sync.delete(NoteCategory.self, id: id)
        let images = deleteNotes(removed.map(\.id))
        undoManager?.registerUndo(withTarget: self) { $0.restore(notes: removed, categories: [category], images: images, undoManager: undoManager) }
        undoManager?.setActionName("Delete Category")
    }

    private func restore(notes restored: [Note], categories: [NoteCategory], images: [String: Data], undoManager: UndoManager?) {
        for (name, data) in images { sync.saveImage(data, name: name) }
        for var category in categories {
            category.updatedAt = .now
            noteCategories.append(category)
            sync.save(category)
        }
        noteCategories.sort { ($0.sortOrder, $0.name) < ($1.sortOrder, $1.name) }
        for var note in restored {
            note.updatedAt = .now
            notes.append(note)
            sync.save(note)
        }
        undoManager?.registerUndo(withTarget: self) { store in
            if let category = categories.first {
                store.deleteNoteCategory(category.id, undoManager: undoManager)
            } else {
                store.deleteNotes(restored.map(\.id), undoManager: undoManager)
            }
        }
    }

    // MARK: University

    func newClass() {
        let hex = Palette.swatches[university.classes.count % Palette.swatches.count]
        editingUniversity = .klass(UniClass(subject: "", code: "", days: [], time: ClockTime(hour: 9, minute: 0), room: "", hex: hex))
    }

    func newAssignment() {
        editingUniversity = .assignment(Assignment(title: "", subject: university.subjects.first ?? "", due: Day.offset(7)))
    }

    func newExam() {
        editingUniversity = .exam(Exam(subject: university.subjects.first ?? "", kind: .midterm, date: Day.offset(14), prep: 0))
    }

    func newSyllabusSubject() {
        let taken = Set(university.syllabus.map(\.subject))
        editingUniversity = .subject(SyllabusSubject(subject: university.classes.map(\.subject).first { !taken.contains($0) } ?? "", topics: []))
    }

    /// Adds or updates a class. Renaming its subject renames it on assignments, exams and the syllabus too.
    func saveClass(_ klass: UniClass, undoManager: UndoManager? = nil) {
        let old = university.classes.first { $0.id == klass.id }
        put(klass, in: \.university.classes, undoManager: undoManager, action: old == nil ? "Add Class" : "Edit Class")
        if let old, old.subject != klass.subject { renameSubject(old.subject, to: klass.subject, undoManager: undoManager) }
    }

    func deleteClass(_ id: ID, undoManager: UndoManager? = nil) {
        remove(id, from: \.university.classes, undoManager: undoManager, action: "Delete Class")
    }

    func saveAssignment(_ assignment: Assignment, undoManager: UndoManager? = nil) {
        let isNew = !university.assignments.contains { $0.id == assignment.id }
        put(assignment, in: \.university.assignments, undoManager: undoManager, action: isNew ? "Add Assignment" : "Edit Assignment")
    }

    func toggleAssignment(_ id: ID, undoManager: UndoManager? = nil) {
        guard var assignment = university.assignments.first(where: { $0.id == id }) else { return }
        assignment.done.toggle()
        put(assignment, in: \.university.assignments, undoManager: undoManager, action: assignment.done ? "Complete Assignment" : "Reopen Assignment")
    }

    func deleteAssignment(_ id: ID, undoManager: UndoManager? = nil) {
        remove(id, from: \.university.assignments, undoManager: undoManager, action: "Delete Assignment")
    }

    func saveExam(_ exam: Exam, undoManager: UndoManager? = nil) {
        let isNew = !university.exams.contains { $0.id == exam.id }
        put(exam, in: \.university.exams, undoManager: undoManager, action: isNew ? "Add Exam" : "Edit Exam")
    }

    func deleteExam(_ id: ID, undoManager: UndoManager? = nil) {
        remove(id, from: \.university.exams, undoManager: undoManager, action: "Delete Exam")
    }

    func saveSyllabusSubject(_ subject: SyllabusSubject, undoManager: UndoManager? = nil) {
        let isNew = !university.syllabus.contains { $0.id == subject.id }
        put(subject, in: \.university.syllabus, undoManager: undoManager, action: isNew ? "Add Subject" : "Edit Subject")
    }

    func deleteSyllabusSubject(_ id: ID, undoManager: UndoManager? = nil) {
        remove(id, from: \.university.syllabus, undoManager: undoManager, action: "Delete Subject")
    }

    func toggleSyllabusTopic(subject: ID, topic: ID) {
        editSyllabus(subject) { s in
            if let t = s.topics.firstIndex(where: { $0.id == topic }) { s.topics[t].done.toggle() }
        }
    }

    func addSyllabusTopic(subject: ID, name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        editSyllabus(subject) { $0.topics.append(SyllabusTopic(name: name)) }
    }

    func deleteSyllabusTopic(subject: ID, topic: ID) {
        editSyllabus(subject) { $0.topics.removeAll { $0.id == topic } }
    }

    private func editSyllabus(_ id: ID, _ change: (inout SyllabusSubject) -> Void) {
        guard var subject = university.syllabus.first(where: { $0.id == id }) else { return }
        change(&subject)
        put(subject, in: \.university.syllabus, undoManager: nil, action: "")
    }

    private func renameSubject(_ old: String, to new: String, undoManager: UndoManager?) {
        for var a in university.assignments where a.subject == old {
            a.subject = new
            put(a, in: \.university.assignments, undoManager: undoManager, action: "Edit Class")
        }
        for var e in university.exams where e.subject == old {
            e.subject = new
            put(e, in: \.university.exams, undoManager: undoManager, action: "Edit Class")
        }
        for var s in university.syllabus where s.subject == old {
            s.subject = new
            put(s, in: \.university.syllabus, undoManager: undoManager, action: "Edit Class")
        }
    }

    /// Adds or replaces a record in one of the synced lists (office tasks, University, Product Dev) and saves it.
    private func put<T: CloudBacked & Equatable>(_ record: T, in list: ReferenceWritableKeyPath<AppStore, [T]>, undoManager: UndoManager?, action: String) {
        var record = record
        record.updatedAt = .now
        let old = self[keyPath: list].first { $0.id == record.id }
        if let i = self[keyPath: list].firstIndex(where: { $0.id == record.id }) { self[keyPath: list][i] = record } else { self[keyPath: list].append(record) }
        sync.save(record)
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { store in
            if let old { store.put(old, in: list, undoManager: undoManager, action: action) } else { store.remove(record.id, from: list, undoManager: undoManager, action: action) }
        }
        undoManager.setActionName(action)
    }

    private func remove<T: CloudBacked & Equatable>(_ id: ID, from list: ReferenceWritableKeyPath<AppStore, [T]>, undoManager: UndoManager?, action: String) {
        guard let record = self[keyPath: list].first(where: { $0.id == id }) else { return }
        self[keyPath: list].removeAll { $0.id == id }
        sync.delete(T.self, id: id)
        undoManager?.registerUndo(withTarget: self) { $0.put(record, in: list, undoManager: undoManager, action: action) }
        undoManager?.setActionName(action)
    }

    /// Edits the University notes. Memory updates straight away; the store saves once typing pauses.
    func editUniversityNotes(_ text: String) {
        guard text != universityNotes.text else { return }
        universityNotes.text = text
        universityNotes.updatedAt = .now
        universityNotesUnsaved = true
        universityNotesSave.schedule { [weak self] in self?.saveUniversityNotes() }
    }

    /// Writes typing that's still waiting for its debounced save: when the app leaves the foreground or quits.
    func saveTypedText() {
        saveUnsavedNotes()
        saveUnsavedBooks()
        saveUniversityNotes()
    }

    func saveUniversityNotes() {
        universityNotesSave.cancel()
        guard universityNotesUnsaved else { return }
        universityNotesUnsaved = false
        sync.save(universityNotes)
    }

    // MARK: Job Study

    /// Adds or updates a subject (name and colour; topics are changed with the methods below).
    func saveStudySubject(_ subject: StudySubject, undoManager: UndoManager? = nil) {
        let isNew = !jobStudy.contains { $0.id == subject.id }
        put(subject, in: \.jobStudy, undoManager: undoManager, action: isNew ? "Add Subject" : "Edit Subject")
    }

    func deleteStudySubject(_ id: ID, undoManager: UndoManager? = nil) {
        remove(id, from: \.jobStudy, undoManager: undoManager, action: "Delete Subject")
    }

    /// Ticking a topic logs one revision for today; un-ticking the same day undoes it.
    func reviseTopic(subject: ID, topic: ID) {
        editStudyTopic(subject, topic) { t in
            if t.revisedToday {
                t.revisions = max(0, t.revisions - 1)
                t.lastRevised = t.previousRevised
                t.previousRevised = nil
            } else {
                t.revisions += 1
                t.previousRevised = t.lastRevised
                t.lastRevised = Day.offset(0)
            }
        }
    }

    /// The ± stepper: corrects the revision count. Adding dates the revision today; removing the last one clears the date.
    func adjustRevisions(subject: ID, topic: ID, by delta: Int) {
        editStudyTopic(subject, topic) { t in
            t.revisions = max(0, t.revisions + delta)
            if delta > 0 {
                if !t.revisedToday { t.previousRevised = t.lastRevised }
                t.lastRevised = Day.offset(0)
            } else if t.revisions == 0 {
                t.lastRevised = nil
                t.previousRevised = nil
            }
        }
    }

    func addStudyTopic(subject: ID, name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        editStudySubject(subject) { $0.topics.append(StudyTopic(name: name)) }
    }

    func renameStudyTopic(subject: ID, topic: ID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        editStudyTopic(subject, topic) { $0.name = name }
    }

    func deleteStudyTopic(subject: ID, topic: ID, undoManager: UndoManager? = nil) {
        editStudySubject(subject, undoManager: undoManager, action: "Delete Topic") { $0.topics.removeAll { $0.id == topic } }
    }

    /// Moves a topic above `before`, or to the end when it's nil.
    func moveStudyTopic(subject: ID, topic: ID, before: ID? = nil, undoManager: UndoManager? = nil) {
        guard topic != before else { return }
        editStudySubject(subject, undoManager: undoManager, action: "Move Topic") { s in
            guard let from = s.topics.firstIndex(where: { $0.id == topic }) else { return }
            let moved = s.topics.remove(at: from)
            let to = before.flatMap { b in s.topics.firstIndex { $0.id == b } } ?? s.topics.endIndex
            s.topics.insert(moved, at: to)
        }
    }

    /// Links a note to a topic, or unlinks it if it's linked already.
    func toggleTopicNote(subject: ID, topic: ID, note: ID) {
        editStudyTopic(subject, topic) { t in
            if t.noteIDs.contains(note) { t.noteIDs.removeAll { $0 == note } } else { t.noteIDs.append(note) }
        }
    }

    /// Creates a note in the "Job Study" category (added if missing) and links it to the topic.
    @discardableResult
    func addTopicNote(subject: ID, topic: ID, title: String) -> Note {
        let category = noteCategories.first { $0.name == "Job Study" } ?? {
            let category = NoteCategory(id: newID(), name: "Job Study", hex: 0xFF9500,
                                        sortOrder: (noteCategories.map(\.sortOrder).max() ?? -1) + 1, updatedAt: .now)
            noteCategories.append(category)
            sync.save(category)
            return category
        }()
        let note = Note(categoryID: category.id, title: title)
        notes.append(note)
        sync.save(note)
        toggleTopicNote(subject: subject, topic: topic, note: note.id)
        return note
    }

    private func editStudyTopic(_ subject: ID, _ topic: ID, _ change: (inout StudyTopic) -> Void) {
        editStudySubject(subject) { s in
            if let t = s.topics.firstIndex(where: { $0.id == topic }) { change(&s.topics[t]) }
        }
    }

    private func editStudySubject(_ id: ID, undoManager: UndoManager? = nil, action: String = "", _ change: (inout StudySubject) -> Void) {
        guard var subject = jobStudy.first(where: { $0.id == id }) else { return }
        change(&subject)
        put(subject, in: \.jobStudy, undoManager: undoManager, action: action)
    }

    // MARK: Product Dev

    /// A board's cards in one column, in order.
    func cards(of product: ID, in status: KanbanStatus) -> [KanbanCard] {
        cards.filter { $0.productID == product && $0.status == status }
    }

    /// Every board's cards in one column (a card whose product was deleted elsewhere is left out).
    func cards(in status: KanbanStatus) -> [KanbanCard] {
        let products = Set(products.map(\.id))
        return cards.filter { $0.status == status && products.contains($0.productID) }
    }

    func product(_ id: ID) -> Product? { products.first { $0.id == id } }

    func saveProduct(_ product: Product, undoManager: UndoManager? = nil) {
        let isNew = !products.contains { $0.id == product.id }
        put(product, in: \.products, undoManager: undoManager, action: isNew ? "Add Project" : "Edit Project")
    }

    /// Deletes a project together with its cards.
    func deleteProduct(_ id: ID, undoManager: UndoManager? = nil) {
        guard let product = product(id) else { return }
        let removed = cards.filter { $0.productID == id }
        for card in removed { remove(card.id, from: \.cards, undoManager: nil, action: "") }
        remove(id, from: \.products, undoManager: nil, action: "")
        undoManager?.registerUndo(withTarget: self) { store in
            store.put(product, in: \.products, undoManager: nil, action: "")
            for card in removed { store.put(card, in: \.cards, undoManager: nil, action: "") }
            store.cards.sort(by: Self.cardOrder)
            undoManager?.registerUndo(withTarget: store) { $0.deleteProduct(id, undoManager: undoManager) }
        }
        undoManager?.setActionName("Delete Project")
    }

    /// A new card for the add-card sheet, placed at the bottom of its column.
    func newCard(in product: ID, status: KanbanStatus) -> KanbanCard {
        KanbanCard(productID: product, status: status, title: "", order: nextOrder(product, status))
    }

    /// Adds or updates a card. One that changed column in the sheet goes to the bottom of its new column.
    func saveCard(_ card: KanbanCard, undoManager: UndoManager? = nil) {
        var card = card
        let old = cards.first { $0.id == card.id }
        if let old, old.status != card.status { card.order = nextOrder(card.productID, card.status) }
        put(card, in: \.cards, undoManager: undoManager, action: old == nil ? "Add Card" : "Edit Card")
        cards.sort(by: Self.cardOrder)
    }

    func deleteCard(_ id: ID, undoManager: UndoManager? = nil) {
        remove(id, from: \.cards, undoManager: undoManager, action: "Delete Card")
    }

    /// Moves a card to a column, just above `before` or at the bottom when that's nil. Only the moved card is saved.
    func moveCard(_ id: ID, to status: KanbanStatus, before: ID? = nil, undoManager: UndoManager? = nil) {
        guard var card = cards.first(where: { $0.id == id }), before != id else { return }
        let column = cards(of: card.productID, in: status).filter { $0.id != id }
        if let before, let i = column.firstIndex(where: { $0.id == before }) {
            let above = i > 0 ? column[i - 1].order : column[i].order - 1
            card.order = (above + column[i].order) / 2
        } else if card.status != status || column.last.map({ $0.order > card.order }) == true {
            card.order = (column.last?.order ?? -1) + 1
        } else {
            return
        }
        card.status = status
        put(card, in: \.cards, undoManager: undoManager, action: "Move Card")
        cards.sort(by: Self.cardOrder)
    }

    private func nextOrder(_ product: ID, _ status: KanbanStatus) -> Double {
        (cards(of: product, in: status).last?.order ?? -1) + 1
    }

    nonisolated private static func cardOrder(_ a: KanbanCard, _ b: KanbanCard) -> Bool { (a.order, a.createdAt) < (b.order, b.createdAt) }

    // MARK: Book Notes

    func book(_ id: ID) -> Book? { books.first { $0.id == id } }

    func bookCategory(_ id: ID) -> BookCategory? { bookCategories.first { $0.id == id } }

    /// Adds an untitled book for the user to fill in.
    func addBook(status: BookStatus, categoryID: ID?) -> Book {
        let book = Book(hex: Book.palette[books.count % Book.palette.count], status: status, categoryID: categoryID)
        books.append(book)
        sync.save(book)
        return book
    }

    /// Edits a book. Memory updates straight away; the store saves once typing pauses.
    func editBook(_ id: ID, _ edit: (inout Book) -> Void) {
        guard let i = books.firstIndex(where: { $0.id == id }) else { return }
        var book = books[i]
        edit(&book)
        guard book != books[i] else { return }
        book.updatedAt = .now
        books[i] = book
        unsavedBooks.insert(id)
        bookSave.schedule { [weak self] in self?.saveUnsavedBooks() }
    }

    func saveUnsavedBooks() {
        bookSave.cancel()
        for id in unsavedBooks {
            if let book = book(id) { sync.save(book) }
        }
        unsavedBooks = []
    }

    /// Stores an uploaded cover and deletes the one it replaces.
    func setBookCover(_ id: ID, data: Data) {
        guard let cover = NoteImages.bookCover(from: data), let name = sync.saveImage(cover, ext: "jpg") else { return }
        let old = book(id)?.cover
        editBook(id) { $0.cover = name }
        if let old { sync.deleteImage(old) }
    }

    func removeBookCover(_ id: ID) {
        guard let cover = book(id)?.cover else { return }
        editBook(id) { $0.cover = nil }
        sync.deleteImage(cover)
    }

    /// Deletes a book together with its reading notes and cover.
    func deleteBook(_ id: ID, undoManager: UndoManager? = nil) {
        guard let book = book(id) else { return }
        let removed = notes.filter { $0.bookID == id }
        let cover = book.cover.flatMap { name in sync.imageData(name).map { (name, $0) } }
        unsavedBooks.remove(id)
        books.removeAll { $0.id == id }
        sync.delete(Book.self, id: id)
        if let name = book.cover { sync.deleteImage(name) }
        let images = deleteNotes(removed.map(\.id))
        undoManager?.registerUndo(withTarget: self) { store in
            if let cover { store.sync.saveImage(cover.1, name: cover.0) }
            store.put(book, in: \.books, undoManager: nil, action: "")
            store.books.sort { $0.createdAt < $1.createdAt }
            store.restore(notes: removed, categories: [], images: images, undoManager: nil)
            undoManager?.registerUndo(withTarget: store) { $0.deleteBook(id, undoManager: undoManager) }
        }
        undoManager?.setActionName("Delete Book")
    }

    @discardableResult
    func addBookNote(to bookID: ID) -> Note {
        let page = book(bookID)?.currentPage ?? 0
        let note = Note(categoryID: "", bookID: bookID, location: page > 0 ? "p. \(page)" : nil)
        notes.append(note)
        sync.save(note)
        return note
    }

    @discardableResult
    func addBookCategory(name: String, hex: UInt32? = nil) -> BookCategory? {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return nil }
        let category = BookCategory(id: newID(), name: name, hex: hex ?? NoteCategory.palette[bookCategories.count % NoteCategory.palette.count],
                                    sortOrder: (bookCategories.map(\.sortOrder).max() ?? -1) + 1)
        bookCategories.append(category)
        sync.save(category)
        return category
    }

    func renameBookCategory(_ id: ID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, let i = bookCategories.firstIndex(where: { $0.id == id }), bookCategories[i].name != name else { return }
        bookCategories[i].name = name
        bookCategories[i].updatedAt = .now
        sync.save(bookCategories[i])
    }

    func setBookCategoryColor(_ id: ID, hex: UInt32) {
        guard let i = bookCategories.firstIndex(where: { $0.id == id }), bookCategories[i].hex != hex else { return }
        bookCategories[i].hex = hex
        bookCategories[i].updatedAt = .now
        sync.save(bookCategories[i])
    }

    /// Moves a category in front of `before` (to the end when nil) and renumbers the ones whose place changed.
    func moveBookCategory(_ id: ID, before: ID?) {
        guard id != before, let from = bookCategories.firstIndex(where: { $0.id == id }) else { return }
        var list = bookCategories
        let moved = list.remove(at: from)
        list.insert(moved, at: before.flatMap { b in list.firstIndex { $0.id == b } } ?? list.endIndex)
        sync.batch {
            for i in list.indices where list[i].sortOrder != i {
                list[i].sortOrder = i
                list[i].updatedAt = .now
                sync.save(list[i])
            }
        }
        bookCategories = list
    }

    /// Deletes a shelf; its books stay, uncategorized.
    func deleteBookCategory(_ id: ID) {
        bookCategories.removeAll { $0.id == id }
        sync.delete(BookCategory.self, id: id)
        for book in books where book.categoryID == id { editBook(book.id) { $0.categoryID = nil } }
    }

    // MARK: Note links

    /// Whether a note's page is turned on. Links and pickers leave out notes from a hidden feature.
    func isNoteVisible(_ note: NoteSummary) -> Bool { isEnabled(note.bookID == nil ? .notes : .books) }

    /// What a note belongs to, shown beside it in the link picker, previews and "Mentioned in": its book or category.
    func noteOrigin(of note: NoteSummary) -> (name: String, color: Color) {
        if let bookID = note.bookID {
            let book = book(bookID)
            return (book?.displayTitle ?? "Book", book?.color ?? Palette.ink3)
        }
        let category = noteCategory(note.categoryID)
        return (category?.name ?? "Uncategorized", category?.color ?? Palette.ink3)
    }

    /// The category a note created from a link in `note` goes in: the same one, or the first for a reading note.
    func linkHomeCategory(for note: Note) -> NoteCategory? {
        noteCategory(note.categoryID) ?? noteCategories.first
    }

    // MARK: Sync

    /// Re-reads todos, labels, office tasks, notes, books, University, Job Study and Product Dev from the store and pulls shared settings.
    func reloadSynced() {
        sync.scan {
            let todos = sync.load(Todo.self, keeping: todos).sorted { $0.createdAt < $1.createdAt }
            if todos != self.todos { self.todos = todos }
            let labels = sync.load(TaskLabel.self, keeping: allLabels).sorted { ($0.sortOrder, $0.name) < ($1.sortOrder, $1.name) }
            if labels != self.allLabels { self.allLabels = labels }
            let office = sync.load(OfficeTask.self, keeping: office).sorted { $0.createdAt < $1.createdAt }
            if office != self.office { self.office = office }
            let categories = sync.load(NoteCategory.self, keeping: noteCategories).sorted { ($0.sortOrder, $0.name) < ($1.sortOrder, $1.name) }
            if categories != self.noteCategories { self.noteCategories = categories }
            var notes = sync.load(Note.self, keeping: notes).sorted { $0.createdAt < $1.createdAt }
            // A note being typed in is newer than its file until the debounced save writes it, so the reload keeps
            // the text in memory instead of bringing back the file's (or forcing a write on every reload).
            if !unsavedNotes.isEmpty {
                let typed = Dictionary(self.notes.filter { unsavedNotes.contains($0.id) }.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                notes = notes.map { typed[$0.id] ?? $0 }
            }
            if notes != self.notes { self.notes = notes }
            let bookCategories = sync.load(BookCategory.self, keeping: bookCategories).sorted { ($0.sortOrder, $0.name) < ($1.sortOrder, $1.name) }
            if bookCategories != self.bookCategories { self.bookCategories = bookCategories }
            var books = sync.load(Book.self, keeping: books).sorted { $0.createdAt < $1.createdAt }
            if !unsavedBooks.isEmpty {
                let typed = Dictionary(self.books.filter { unsavedBooks.contains($0.id) }.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                books = books.map { typed[$0.id] ?? $0 }
            }
            if books != self.books { self.books = books }

            var u = University()
            u.classes = sync.load(UniClass.self, keeping: university.classes).sorted { $0.createdAt < $1.createdAt }
            u.syllabus = sync.load(SyllabusSubject.self, keeping: university.syllabus).sorted { $0.createdAt < $1.createdAt }
            u.assignments = sync.load(Assignment.self, keeping: university.assignments).sorted { $0.createdAt < $1.createdAt }
            u.exams = sync.load(Exam.self, keeping: university.exams).sorted { $0.date < $1.date }
            if u != university { university = u }
            if !universityNotesUnsaved {
                let uniNotes = sync.load(UniversityNotes.self, keeping: [universityNotes]).first ?? UniversityNotes()
                if uniNotes != universityNotes { universityNotes = uniNotes }
            }
            let jobStudy = sync.load(StudySubject.self, keeping: jobStudy).sorted { $0.createdAt < $1.createdAt }
            if jobStudy != self.jobStudy { self.jobStudy = jobStudy }
            let products = sync.load(Product.self, keeping: products).sorted { $0.createdAt < $1.createdAt }
            if products != self.products { self.products = products }
            let cards = sync.load(KanbanCard.self, keeping: cards).sorted(by: Self.cardOrder)
            if cards != self.cards { self.cards = cards }
        }
        moveCardsToProductLabels()
        pullSettings()
    }

    func setICloudSync(_ on: Bool) {
        saveTypedText()
        sync.setCloudEnabled(on)
        syncedSettings = nil
        reloadSynced()
    }

    /// Settings › iCloud › Sync automatically. Off, data syncs only when the user picks Sync Now (⌘S).
    func setAutoSync(_ on: Bool) {
        saveTypedText()
        sync.setAutoSync(on)
        reloadSynced()
    }

    /// Sync Now (⌘S), when automatic sync is off: writes pending typing, syncs with iCloud, then reloads.
    func syncNow() {
        guard sync.isManual, !sync.isManualSyncing else { return }
        saveTypedText()
        showToast(Toast(text: "Syncing with iCloud\u{2026}", systemImage: "arrow.triangle.2.circlepath.icloud", isProgress: true), for: nil)
        Task {
            let failure = await sync.syncNow { [weak self] in
                guard let self else { return }
                reloadSynced()
                pushSettings()
            }
            reloadSynced()
            if let failure {
                showToast(Toast(text: failure, systemImage: "exclamationmark.icloud", isError: true), for: .seconds(5))
            } else {
                showToast(Toast(text: "iCloud synced", systemImage: "checkmark.icloud"), for: .seconds(2))
            }
        }
    }

    /// Shows a toast; it hides after `duration`, or stays until the next one when that's nil.
    func showToast(_ toast: Toast, for duration: Duration?) {
        toastDismiss?.cancel()
        self.toast = toast
        guard let duration else { return }
        toastDismiss = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    /// Imports the pre-CloudKit local folder (`Application Support/<bundle id>/`) the first time this version runs.
    private func importLocalFolderOnce() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: PrefKey.importedLocalFolder) else { return }
        defaults.set(true, forKey: PrefKey.importedLocalFolder)
        guard FolderImport.isDataFolder(FolderImport.localFolder) else { return }
        if FolderImport.run(from: FolderImport.localFolder, into: sync).imported > 0 { reloadSynced() }
    }

    /// Settings › iCloud › Import: brings in a folder the earlier versions synced through. Newer records already
    /// here are kept.
    func importFolder(_ url: URL) throws -> FolderImport.Result {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard FolderImport.isDataFolder(url) else { throw FolderImportError.notDataFolder }
        saveTypedText()
        let result = FolderImport.run(from: url, into: sync)
        reloadSynced()
        return result
    }

    #if os(macOS)
    /// True on what looks like a fresh install that hasn't been asked yet about importing from the old bundle ID.
    var shouldOfferLegacyImport: Bool {
        !UserDefaults.standard.bool(forKey: PrefKey.legacyImportOffered)
            && todos.isEmpty && office.isEmpty && notes.isEmpty && jobStudy.isEmpty && products.isEmpty
            && university.classes.isEmpty && university.assignments.isEmpty
    }

    func declineLegacyImport() {
        UserDefaults.standard.set(true, forKey: PrefKey.legacyImportOffered)
    }

    /// Asks for the old app's container and imports from it. Returns an error message, or nil when it worked or was
    /// cancelled. Opens Settings › iCloud afterwards when the old app synced through an iCloud Drive folder, which
    /// has to be imported from there.
    func runLegacyImport() -> String? {
        guard let picked = LegacyImport.choose() else { return nil }
        do {
            if try importLegacyData(from: picked) { openSettings(.iCloud) }
        } catch {
            return error.localizedDescription
        }
        return nil
    }

    /// Brings over records and settings from MySelf 1.3.1 and earlier (bundle ID `com.ok9xnirab.myself`), keeping
    /// newer records already here. Returns true if that app synced through an iCloud Drive folder.
    @discardableResult
    func importLegacyData(from picked: URL) throws -> Bool {
        let scoped = picked.startAccessingSecurityScopedResource()
        defer { if scoped { picked.stopAccessingSecurityScopedResource() } }
        let source = LegacyImport.locate(in: picked)
        guard source.data != nil || source.preferences != nil else { throw LegacyImport.Failure.notFound }
        saveTypedText()
        if let data = source.data { FolderImport.run(from: data, into: sync) }
        if let preferences = source.preferences { LegacyImport.apply(preferences) }
        UserDefaults.standard.set(true, forKey: PrefKey.legacyImportOffered)
        disabledPages = Set((UserDefaults.standard.stringArray(forKey: "disabledFeatures") ?? []).compactMap(Page.init(rawValue:)))
        syncedSettings = nil
        reloadSynced()
        return source.preferences?[LegacyImport.folderBookmarkKey] != nil
    }
    #endif

    private static let appearanceKeys = [PrefKey.appearance, PrefKey.sidebarStyle, PrefKey.rowDensity, PrefKey.spaceTheme, PrefKey.themeAppearance, PrefKey.paperWidth,
                                                  PrefKey.noteFont, PrefKey.noteFontSize, PrefKey.noteLineHeight]
    private static let numericKeys: Set<String> = [PrefKey.noteFontSize, PrefKey.noteLineHeight]
    private static let settingsSyncedAtKey = "settingsSyncedAt"

    /// This Mac's share of the synced settings: only the groups turned on under Settings › iCloud › Also sync.
    private func localSettings() -> SyncedSettings {
        let defaults = UserDefaults.standard
        var settings = SyncedSettings()
        if defaults.object(forKey: PrefKey.syncAppearance) as? Bool ?? true {
            settings.appearance = Dictionary(uniqueKeysWithValues: Self.appearanceKeys.compactMap { key in defaults.string(forKey: key).map { (key, $0) } })
        }
        if defaults.object(forKey: PrefKey.syncFeatures) as? Bool ?? true {
            settings.disabledFeatures = disabledPages.map(\.rawValue).sorted()
            settings.studyDueDays = studyDueDays
        }
        return settings
    }

    /// Writes local appearance/feature changes to iCloud key-value storage.
    private func pushSettings() {
        guard sync.usesCloud, !applyingRemoteSettings else { return }
        let local = localSettings()
        guard local != syncedSettings else { return }
        syncedSettings = local
        var out = local
        out.updatedAt = .now
        // Keep the groups this Mac doesn't sync as other Macs left them.
        if let remote = sync.readSettings() {
            out.appearance = out.appearance ?? remote.appearance
            out.disabledFeatures = out.disabledFeatures ?? remote.disabledFeatures
            out.studyDueDays = out.studyDueDays ?? remote.studyDueDays
        }
        sync.writeSettings(out)
        UserDefaults.standard.set(out.updatedAt.timeIntervalSince1970, forKey: Self.settingsSyncedAtKey)
    }

    /// Applies the synced settings when another device changed them since this one last synced.
    private func pullSettings() {
        guard sync.usesCloud else { return }
        guard let remote = sync.readSettings() else {
            if syncedSettings == nil { syncedSettings = SyncedSettings() }
            pushSettings()
            return
        }
        let defaults = UserDefaults.standard
        guard remote.updatedAt.timeIntervalSince1970 > defaults.double(forKey: Self.settingsSyncedAtKey) else {
            if syncedSettings == nil { syncedSettings = localSettings() }
            return
        }
        applyingRemoteSettings = true
        defer {
            applyingRemoteSettings = false
            syncedSettings = localSettings()
        }
        if defaults.object(forKey: PrefKey.syncAppearance) as? Bool ?? true, let appearance = remote.appearance {
            for (key, value) in appearance where Self.appearanceKeys.contains(key) && defaults.string(forKey: key) != value {
                // Numbers travel as strings; @AppStorage reads a Double only from a number.
                if Self.numericKeys.contains(key) {
                    if let number = Double(value) { defaults.set(number, forKey: key) }
                } else {
                    defaults.set(value, forKey: key)
                }
            }
        }
        if defaults.object(forKey: PrefKey.syncFeatures) as? Bool ?? true, let disabled = remote.disabledFeatures {
            for page in Page.allCases where page.isOptional && isEnabled(page) == disabled.contains(page.rawValue) {
                setEnabled(page, !disabled.contains(page.rawValue))
            }
        }
        if defaults.object(forKey: PrefKey.syncFeatures) as? Bool ?? true, let days = remote.studyDueDays {
            setStudyDueDays(days)
        }
        defaults.set(remote.updatedAt.timeIntervalSince1970, forKey: Self.settingsSyncedAtKey)
    }

    // MARK: Other features

    func toggleTrainedToday() {
        let already = workout.trainedToday
        workout.history[workout.history.count - 1] = !already
        workout.streak = already ? max(0, workout.streak - 1) : workout.streak + 1
    }

    func updateProgram(_ program: WorkoutProgram) {
        if let i = workout.programs.firstIndex(where: { $0.id == program.id }) { workout.programs[i] = program }
    }
}

/// Waits for a pause in typing before saving, but saves at least every `maxWait` seconds while typing goes on,
/// so a long run of typing is never only in memory for long.
struct SaveDebounce {
    var pause: TimeInterval = 2
    var maxWait: TimeInterval = 10
    private var task: Task<Void, Never>?
    /// When the first edit not yet saved was made.
    private var since: Date?

    mutating func schedule(_ save: @escaping @MainActor () -> Void) {
        let since = self.since ?? .now
        self.since = since
        let delay = min(pause, max(0, maxWait - Date.now.timeIntervalSince(since)))
        task?.cancel()
        task = Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            save()
        }
    }

    /// Called by the save itself (or a save forced earlier), so the next edit starts a new wait.
    mutating func cancel() {
        task?.cancel()
        task = nil
        since = nil
    }
}

enum FolderImportError: LocalizedError {
    case notDataFolder
    var errorDescription: String? {
        "That folder doesn\u{2019}t hold MySelf data. Choose the folder you picked under Settings \u{203A} iCloud in the earlier version, such as iCloud Drive \u{203A} MySelf."
    }
}
