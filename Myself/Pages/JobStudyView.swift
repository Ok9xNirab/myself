import SwiftUI

/// Subjects → a revision checklist. Ticking a topic logs one revision for today, ± corrects the count,
/// and topics can link notes, which open in their own window.
struct JobStudyView: View {
    var body: some View {
        GeometryReader { geo in
            if geo.size.width >= 820 {
                // Side by side, the page itself doesn't scroll: the subjects and topics scroll inside their cards.
                JobStudyContent()
                    .padding(.horizontal, 28)
                    .padding(.vertical, 18)
                    .frame(maxWidth: 1140, maxHeight: .infinity, alignment: .topLeading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.pageWidth, geo.size.width)
            } else {
                PageScroll { JobStudyContent() }
            }
        }
        .scapeBackground()
        #if os(macOS)
        // Side by side, no scroll view sits under the toolbar, so macOS would draw its solid title bar; hide it so
        // the theme band shows through as on the scrolling pages.
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        #endif
    }
}

/// Scrolls `content` when `enabled`, filling the card's height (side by side, both cards reach the bottom of the
/// window with their footers pinned); otherwise the page scrolls.
private struct CardScroll<Content: View>: View {
    var enabled: Bool
    @ViewBuilder var content: Content

    var body: some View {
        if enabled {
            ScrollView { content }
                .frame(maxHeight: .infinity, alignment: .top)
        } else {
            content
        }
    }
}

private enum StudyTone {
    static let orangeText = Color.dynamic(light: 0xB25D00, dark: 0xFFAE5C)
    static let greenText = Color.dynamic(light: 0x1F8A4F, dark: 0x5FD393)
    static let soft = Color.primary.opacity(0.045)
    static let line = Color.primary.opacity(0.07)
}

extension EnvironmentValues {
    /// `store.studyDueDays`, passed down so the views that show what's due redraw when Settings changes it.
    @Entry fileprivate var studyDueDays = StudyTopic.defaultDueDays
}

private enum TopicFilter: String, CaseIterable {
    case all = "All", due = "Due", today = "Revised today"

    func includes(_ t: StudyTopic) -> Bool {
        switch self {
        case .all: true
        case .due: t.isDue
        case .today: t.revisedToday
        }
    }
}

private struct JobStudyContent: View {
    @Environment(AppStore.self) private var store
    @Environment(\.undoManager) private var undoManager
    @Environment(\.pageWidth) private var width
    @State private var selection: ID?
    @State private var editing: StudySubject?
    @State private var deleting: StudySubject?

    var body: some View {
        let active = store.jobStudy.first { $0.id == selection } ?? store.jobStudy.first

        VStack(alignment: .leading, spacing: 18) {
            SpaceHeader(page: .jobStudy, detail: headerDetail)
            if width >= 820 {
                HStack(alignment: .top, spacing: 14) {
                    sidebar(active: active).frame(width: 250).frame(maxHeight: .infinity, alignment: .top)
                    main(active).frame(maxHeight: .infinity, alignment: .top)
                }
                .frame(maxHeight: .infinity, alignment: .top)
            } else {
                VStack(spacing: 16) {
                    sidebar(active: active)
                    main(active)
                }
            }
        }
        .environment(\.studyDueDays, store.studyDueDays)
        .sheet(item: $editing) { subject in
            StudySubjectSheet(draft: subject, undoManager: undoManager) { selection = $0 }
        }
        .confirmationDialog("Delete \u{201C}\(deleting?.subject ?? "")\u{201D}?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete Subject", role: .destructive) {
                if let deleting { withAnimation { store.deleteStudySubject(deleting.id, undoManager: undoManager) } }
            }
        } message: {
            Text("Its \(deleting?.topics.count ?? 0) topics are deleted too.")
        }
    }

    /// "9 subjects · 171 topics due for revision"
    private var headerDetail: String? {
        let n = store.jobStudy.count
        guard n > 0 else { return nil }
        let due = store.jobStudy.reduce(0) { $0 + $1.dueCount }
        return "\(n) \(n == 1 ? "subject" : "subjects") \u{00B7} \(due) \(due == 1 ? "topic" : "topics") due for revision"
    }

    // MARK: Subjects

    private func sidebar(active: StudySubject?) -> some View {
        let all = store.jobStudy.flatMap(\.topics)
        let covered = Int((100 * Double(all.filter { $0.revisions > 0 }.count) / Double(max(1, all.count))).rounded())

        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Subjects").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink2)
                Spacer()
                IconButton(systemImage: "plus", help: "Add subject", action: newSubject)
            }
            .padding(.leading, 16)
            .padding(.trailing, 10)
            .padding(.top, 14)
            .padding(.bottom, 6)

            Group {
                if width >= 820 {
                    CardScroll(enabled: true) {
                        VStack(spacing: 4) { subjectButtons(active: active) }
                            .padding(.horizontal, 7)
                            .padding(.bottom, 8)
                    }
                } else {
                    FlowLayout(spacing: 4, lineSpacing: 4) { subjectButtons(active: active) }
                        .padding(.horizontal, 7)
                        .padding(.bottom, 8)
                }
            }

            if store.jobStudy.isEmpty {
                Text("No subjects yet.").font(.system(size: 12)).foregroundStyle(Palette.ink3).padding(.horizontal, 16).padding(.bottom, 10)
            }

            HStack(spacing: 0) {
                footerStat(all.reduce(0) { $0 + $1.revisions }.formatted(), "revisions")
                footerStat("\(all.filter(\.isDue).count)", "due")
                footerStat("\(covered)%", "covered")
            }
            .padding(.vertical, 12)
            .overlay(alignment: .top) { Rectangle().fill(StudyTone.line).frame(height: 0.5) }
        }
        .cardBackground(radius: 18)
    }

    @ViewBuilder
    private func subjectButtons(active: StudySubject?) -> some View {
        ForEach(store.jobStudy) { s in
            SubjectButton(subject: s, isSelected: s.id == active?.id, fixedWidth: width < 820) { selection = s.id }
        }
    }

    private func footerStat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 1) {
            Text(value).font(.system(size: 13, weight: .semibold)).monospacedDigit()
            Text(label).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Palette.ink2)
        }
        .frame(maxWidth: .infinity)
    }

    private func newSubject() {
        editing = StudySubject(subject: "", hex: Palette.swatches[store.jobStudy.count % Palette.swatches.count])
    }

    // MARK: Topics

    @ViewBuilder
    private func main(_ active: StudySubject?) -> some View {
        if let active {
            SubjectChecklist(subject: active, onEdit: { editing = active }, onDelete: {
                if active.topics.isEmpty {
                    withAnimation { store.deleteStudySubject(active.id, undoManager: undoManager) }
                } else {
                    deleting = active
                }
            })
            .id(active.id)
        } else {
            EmptyStateView(systemImage: "book", title: "No subjects yet", subtitle: "Add a subject and list topics to track revisions.")
                .frame(maxWidth: .infinity, maxHeight: width >= 820 ? .infinity : nil, alignment: .top)
                .cardBackground(radius: 18)
        }
    }
}

private struct SubjectButton: View {
    var subject: StudySubject
    var isSelected: Bool
    /// In the narrow layout the subjects wrap, so each one gets a fixed width instead of the column's.
    var fixedWidth: Bool
    var action: () -> Void
    @Environment(\.studyDueDays) private var dueDays
    @State private var hover = HoverState()

    var body: some View {
        let due = dueDays > 0 ? subject.dueCount : 0
        let color = subject.color
        Button(action: action) {
            HStack(spacing: 12) {
                Circle().fill(color).frame(width: 9, height: 9)
                    .padding(isSelected ? 3 : 0)
                    .background { if isSelected { Circle().fill(color.opacity(0.22)) } }
                    .frame(width: 16)
                VStack(alignment: .leading, spacing: 1) {
                    Text(subject.subject).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Text("\(subject.topics.count) topics" + (due > 0 ? " \u{00B7} \(due) due" : ""))
                        .font(.system(size: 12.5))
                        .foregroundStyle(Palette.ink2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Donut(value: Double(subject.percent), size: 16, lineWidth: 3, color: color) { EmptyView() }
                Text("\(subject.percent)%")
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? color : Palette.ink2)
                    .frame(minWidth: 34, alignment: .trailing)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(width: fixedWidth ? 220 : nil)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? AnyShapeStyle(color.opacity(0.12)) : AnyShapeStyle(hover.isOn ? StudyTone.soft : .clear))
            }
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(color.opacity(0.3), lineWidth: 1)
                }
            }
            .overlay(alignment: .leading) {
                // The selected subject's edge bar, on the card's edge.
                if isSelected && !fixedWidth {
                    UnevenRoundedRectangle(bottomTrailingRadius: 3, topTrailingRadius: 3).fill(color)
                        .frame(width: 3)
                        .padding(.vertical, 6)
                        .offset(x: -7)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.isOn = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct SubjectChecklist: View {
    @Environment(AppStore.self) private var store
    @Environment(\.pageWidth) private var width
    @Environment(\.studyDueDays) private var dueDays
    var subject: StudySubject
    var onEdit: () -> Void
    var onDelete: () -> Void
    @State private var filter = TopicFilter.all

    var body: some View {
        let pct = subject.percent
        let shown = subject.topics.filter(filter.includes)

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 4) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Circle().fill(subject.color).frame(width: 9, height: 9)
                        Text(subject.subject).font(.system(size: 22, weight: .bold)).lineLimit(1)
                    }
                    if let desc = subject.desc, !desc.isEmpty {
                        Text(desc)
                            .font(.system(size: 13.5))
                            .foregroundStyle(Palette.ink2)
                            .lineLimit(4)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                            .padding(.top, -4)
                    }
                    HStack(spacing: 12) {
                        ProgressBar(value: Double(pct), color: subject.color, height: 5)
                            .frame(width: 190)
                        Text("\(pct)% revised at least once \u{00B7} \(subject.topics.count) topics \u{00B7} \(subject.dueCount) due")
                            .font(.system(size: 13))
                            .foregroundStyle(Palette.ink2)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                IconButton(systemImage: "pencil", help: "Edit subject", action: onEdit)
                IconButton(systemImage: "trash", help: "Delete subject", action: onDelete)
            }
            .padding(.leading, 20)
            .padding(.trailing, 16)
            .padding(.top, 20)
            .padding(.bottom, 14)

            HStack(spacing: 4) {
                ForEach(TopicFilter.allCases, id: \.self) { f in
                    FilterPill(title: f.rawValue, count: subject.topics.filter(f.includes).count, isOn: filter == f) { filter = f }
                }
                Spacer(minLength: 8)
                if width >= 640 {
                    Text("Tick = +1 revision today \u{00B7} \u{00B1} to correct")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Palette.ink2)
                        .lineLimit(1)
                        .help("Double-click a topic to rename it; drag to reorder.")
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
            Rectangle().fill(StudyTone.line).frame(height: 0.5)

            CardScroll(enabled: width >= 820) {
                VStack(alignment: .leading, spacing: 0) {
                    // Lazy, so opening a subject with many topics builds only the rows on screen, not all of them at once.
                    LazyVStack(spacing: 0) {
                        ForEach(shown) { t in
                            TopicRow(subject: subject.id, topic: t)
                        }
                    }
                    if shown.isEmpty {
                        Text(emptyMessage).font(.system(size: 12.5)).foregroundStyle(Palette.ink2).padding(20)
                    }
                    // Dropping here moves a topic to the end.
                    Color.clear.frame(height: 12).modifier(TopicDrop(subject: subject.id, before: nil))
                }
            }

            HStack(spacing: 12) {
                TopicAdder(tint: StudyTone.orangeText) { store.addStudyTopic(subject: subject.id, name: $0) }
                    .modifier(TopicDrop(subject: subject.id, before: nil))
                Text("Showing \(shown.count) of \(subject.topics.count) topics")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.ink2)
                    .fixedSize()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .overlay(alignment: .top) { Rectangle().fill(StudyTone.line).frame(height: 0.5) }
        }
        .frame(maxHeight: width >= 820 ? .infinity : nil, alignment: .top)
        .cardBackground(radius: 18)
    }

    private var emptyMessage: String {
        if subject.topics.isEmpty { return "No topics yet." }
        switch filter {
        case .due: return "Nothing due \u{2014} every topic was revised in the last \(dueDays == 1 ? "day" : "\(dueDays) days")."
        case .today: return "Nothing revised today yet."
        case .all: return ""
        }
    }
}

private struct FilterPill: View {
    var title: String
    var count: Int
    var isOn: Bool
    var action: () -> Void
    @State private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Text(title)
                Text("\(count)").monospacedDigit()
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(isOn ? Color.primary : Palette.ink2)
            .padding(.horizontal, 11)
            .frame(height: 28)
            .background(isOn ? Color.primary.opacity(0.06) : hover.isOn ? StudyTone.soft : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover.isOn = $0 }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// "+ Add topic" in the checklist's footer: a field in the space's colour that adds on Return.
private struct TopicAdder: View {
    var tint: Color
    var onAdd: (String) -> Void
    @State private var text = ""

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "plus").font(.system(size: 13, weight: .semibold)).foregroundStyle(tint)
            TextField("Add topic", text: $text, prompt: Text("Add topic").foregroundStyle(tint))
                .textFieldStyle(.plain)
                .font(.system(size: 14, weight: .semibold))
                .onSubmit {
                    onAdd(text)
                    text = ""
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct TopicRow: View {
    @Environment(AppStore.self) private var store
    @Environment(\.undoManager) private var undoManager
    @Environment(\.pageWidth) private var width
    @Environment(\.studyDueDays) private var dueDays
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #endif
    var subject: ID
    var topic: StudyTopic
    @State private var hover = HoverState()
    @State private var renaming = false
    @State private var name = ""
    @State private var picking = false
    @FocusState private var nameFocused: Bool

    var body: some View {
        let compact = width < 640
        HStack(alignment: compact ? .top : .center, spacing: 12) {
            RevisionCheck(isOn: topic.revisedToday) { withAnimation { store.reviseTopic(subject: subject, topic: topic.id) } }
                .help(topic.revisedToday ? "Undo today\u{2019}s revision" : "Revised today")
            if compact {
                VStack(alignment: .leading, spacing: 6) {
                    topicBody
                    HStack {
                        lastRevised
                        Spacer()
                        stepper
                    }
                }
                actions.opacity(1)
            } else {
                topicBody.frame(maxWidth: .infinity, alignment: .leading)
                lastRevised.frame(minWidth: 80, alignment: .trailing)
                stepper
                actions
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 60)
        .background { HoverFill(hover: hover, color: Color.primary.opacity(0.03)) }
        .overlay(alignment: .bottom) { Rectangle().fill(StudyTone.line).frame(height: 0.5) }
        .onHover { hover.isOn = $0 }
        .modifier(TopicDrag(topic: topic.id, enabled: !renaming))
        .modifier(TopicDrop(subject: subject, before: topic.id))
    }

    // MARK: Parts

    private var topicBody: some View {
        // Summaries, not notes: they only change when a title does, so typing in a note doesn't redraw every topic.
        let linked = topic.noteIDs.compactMap { id in store.noteSummaries.first { $0.id == id } }
        return VStack(alignment: .leading, spacing: 6) {
            if renaming {
                TextField("Topic", text: $name)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.accentColor.opacity(0.5)) }
                    .padding(.horizontal, -7)
                    .padding(.vertical, -4)
                    .focused($nameFocused)
                    .onSubmit(commitRename)
                    .onChange(of: nameFocused) { _, focused in if !focused { commitRename() } }
                    #if os(macOS)
                    .onExitCommand { renaming = false }
                    #endif
            } else {
                Text(topic.name)
                    .font(.system(size: 15))
                    .foregroundStyle(topic.revisedToday ? Palette.ink2 : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2, perform: startRename)
            }
            if !linked.isEmpty, store.isEnabled(.notes) {
                FlowLayout(spacing: 5, lineSpacing: 5) {
                    ForEach(linked) { note in
                        NoteChip(title: note.displayTitle, open: { open(note.id) }) {
                            store.toggleTopicNote(subject: subject, topic: topic.id, note: note.id)
                        }
                    }
                }
            }
        }
    }

    /// "Today" in green, "2d ago" in grey, and due topics ("9d ago", "Not revised") in orange.
    private var lastRevised: some View {
        let text: String = {
            guard let last = topic.lastRevised, let ago = Day.fromToday(last).map({ -$0 }) else { return "Not revised" }
            return ago <= 0 ? "Today" : ago == 1 ? "Yesterday" : ago < 60 ? "\(ago)d ago" : last.monthDay
        }()
        return Text(text)
            .font(.system(size: 13.5, weight: topic.isDue || topic.revisedToday ? .semibold : .regular))
            .foregroundStyle(topic.revisedToday ? StudyTone.greenText : topic.isDue ? StudyTone.orangeText : Palette.ink2)
            .lineLimit(1)
            .help(topic.isDue ? "Due \u{2014} not revised in the last \(dueDays == 1 ? "day" : "\(dueDays) days")" : "Last revised")
    }

    private var stepper: some View {
        HStack(spacing: 0) {
            stepButton("minus", "Remove a revision", delta: -1).disabled(topic.revisions == 0)
            Text("\(topic.revisions)\u{00D7}")
                .font(.system(size: 13.5, weight: .bold))
                .monospacedDigit()
                .frame(minWidth: 30)
            stepButton("plus", "Add a revision", delta: 1)
        }
        .padding(.horizontal, 2)
        .background(Palette.surface, in: Capsule())
        .overlay { Capsule().strokeBorder(Color.primary.opacity(0.08)) }
        .shadow(color: .black.opacity(0.04), radius: 1, y: 1)
    }

    private func stepButton(_ systemImage: String, _ help: String, delta: Int) -> some View {
        Button { withAnimation { store.adjustRevisions(subject: subject, topic: topic.id, by: delta) } } label: {
            Image(systemName: systemImage)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(Palette.ink2)
                .frame(width: 26, height: 28)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var actions: some View {
        HStack(spacing: 2) {
            if store.isEnabled(.notes) {
                IconButton(systemImage: "link", help: "Link notes") { picking.toggle() }
                    .popover(isPresented: $picking, arrowEdge: .bottom) {
                        NotePicker(topicName: topic.name, linked: topic.noteIDs,
                                   onToggle: { store.toggleTopicNote(subject: subject, topic: topic.id, note: $0) },
                                   onCreate: createNote)
                    }
            }
            IconButton(systemImage: "trash", help: "Delete topic") {
                withAnimation { store.deleteStudyTopic(subject: subject, topic: topic.id, undoManager: undoManager) }
            }
        }
        .modifier(HoverOpacity(hover: hover, off: 0.35, forced: picking))
    }

    // MARK: Actions

    private func startRename() {
        name = topic.name
        renaming = true
        nameFocused = true
    }

    private func commitRename() {
        guard renaming else { return }
        renaming = false
        store.renameStudyTopic(subject: subject, topic: topic.id, to: name)
    }

    private func createNote(_ title: String) {
        picking = false
        let note = store.addTopicNote(subject: subject, topic: topic.id, title: title.isEmpty ? topic.name : title)
        open(note.id)
    }

    /// Opens a linked note in its own window on macOS, or on the Notes page elsewhere.
    private func open(_ id: ID) {
        #if os(macOS)
        openWindow(id: NoteWindow.id, value: id)
        #else
        store.openNote(id)
        #endif
    }
}

/// Topics drag as `topic:<id>`, so a card or note dragged in from elsewhere isn't taken for one.
private let topicDragPrefix = "topic:"

private struct TopicDrag: ViewModifier {
    var topic: ID
    var enabled: Bool

    func body(content: Content) -> some View {
        // Off while renaming, so dragging in the text field selects text.
        if enabled { content.draggable(topicDragPrefix + topic) } else { content }
    }
}

/// Dropping a topic on a row moves it above that row; on the adder (`before` nil), to the end.
private struct TopicDrop: ViewModifier {
    @Environment(AppStore.self) private var store
    @Environment(\.undoManager) private var undoManager
    var subject: ID
    var before: ID?
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if isTargeted {
                    Capsule().fill(Color.accentColor).frame(height: 3).offset(y: -1.5).padding(.horizontal, 12)
                }
            }
            .dropDestination(for: String.self) { items, _ in
                guard let item = items.first, item.hasPrefix(topicDragPrefix) else { return false }
                let topic = String(item.dropFirst(topicDragPrefix.count))
                withAnimation(.snappy) { store.moveStudyTopic(subject: subject, topic: topic, before: before, undoManager: undoManager) }
                return true
            } isTargeted: { isTargeted = $0 }
    }
}

/// A linked note under a topic: click to open it, × to unlink.
private struct NoteChip: View {
    var title: String
    var open: () -> Void
    var unlink: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "doc.text").font(.system(size: 11))
            Text(title).lineLimit(1).truncationMode(.tail)
            Button(action: unlink) {
                Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Palette.ink3)
            }
            .buttonStyle(.plain)
            .help("Unlink note")
            #if os(macOS)
            .opacity(hovering ? 1 : 0)
            #endif
        }
        .font(.system(size: 12.5))
        .foregroundStyle(hovering ? Color.accentColor : Palette.ink2)
        .padding(.leading, 8)
        .padding(.trailing, 7)
        .padding(.vertical, 4)
        .frame(maxWidth: 280, alignment: .leading)
        .background(hovering ? Color.accentColor.opacity(0.12) : StudyTone.soft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(hovering ? Color.accentColor.opacity(0.4) : StudyTone.line) }
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
        .onHover { hovering = $0 }
        .help("Open in new window")
    }
}

/// Popover for linking notes to a topic: search, tick to link or unlink, or create a new note.
private struct NotePicker: View {
    @Environment(AppStore.self) private var store
    var topicName: String
    var linked: [ID]
    var onToggle: (ID) -> Void
    var onCreate: (String) -> Void
    @State private var query = ""

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        let results = store.notes
            .filter { $0.bookID == nil || store.isEnabled(.books) }
            .filter { q.isEmpty || $0.displayTitle.localizedCaseInsensitiveContains(q) }
            .sorted { a, b in
                let (la, lb) = (linked.contains(a.id), linked.contains(b.id))
                return la != lb ? la : a.editedAt > b.editedAt
            }
            .prefix(40)

        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(Palette.ink3)
                TextField("Search notes to link", text: $query).textFieldStyle(.plain).font(.system(size: 13))
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            Divider().overlay(Palette.border)

            ScrollView {
                LazyVStack(spacing: 0) {
                    if results.isEmpty {
                        Text(q.isEmpty ? "No notes yet." : "No notes match \u{201C}\(q)\u{201D}")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Palette.ink3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                    }
                    ForEach(results) { note in
                        PickerRow(note: note, category: store.noteCategory(note.categoryID), isOn: linked.contains(note.id)) { onToggle(note.id) }
                    }
                }
                .padding(4)
            }
            .frame(height: 260)
            Divider().overlay(Palette.border)

            Button { onCreate(q) } label: {
                Label("New note \u{201C}\(q.isEmpty ? topicName : q)\u{201D}", systemImage: "plus")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .frame(width: 320)
    }
}

private struct PickerRow: View {
    var note: Note
    var category: NoteCategory?
    var isOn: Bool
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(isOn ? Color.accentColor : .clear)
                    .strokeBorder(isOn ? Color.accentColor : Palette.border)
                    .frame(width: 16, height: 16)
                    .overlay { if isOn { Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(.white) } }
                Text(note.displayTitle).font(.system(size: 13)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                if let category {
                    HStack(spacing: 5) {
                        ColorDot(color: category.color, size: 7)
                        Text(category.name)
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.ink3)
                    .lineLimit(1)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(hovering ? Palette.surface2 : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Borderless icon button used in the Job Study headers and rows.
private struct IconButton: View {
    var systemImage: String
    var help: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage).font(.system(size: 13)).foregroundStyle(Palette.ink2).frame(width: 28, height: 28)
        }
        .buttonStyle(.borderless)
        .help(help)
    }
}

/// The square revision checkbox: ticking logs a revision for today.
private struct RevisionCheck: View {
    var isOn: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 5.5, style: .continuous).fill(isOn ? Color.accentColor : .clear)
                RoundedRectangle(cornerRadius: 5.5, style: .continuous).strokeBorder(isOn ? Color.accentColor : Palette.ink3, lineWidth: 1.6)
                if isOn { Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(.white) }
            }
            .frame(width: 20, height: 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Add / edit sheet for a subject's name and colour, in the quick-add style.
private struct StudySubjectSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var draft: StudySubject
    var undoManager: UndoManager?
    /// Called with the subject's ID after saving, so the page can select a new subject.
    var onSave: (ID) -> Void
    @FocusState private var focused: Bool

    private var isNew: Bool { !store.jobStudy.contains { $0.id == draft.id } }
    private var canSave: Bool { !trimmed(draft.subject).isEmpty }

    var body: some View {
        QuickSheet(isNew: isNew, addTitle: "Add subject", canSave: canSave, onSave: save) {
            SheetIcon(systemImage: Page.jobStudy.systemImage, color: draft.color)
        } header: {
            SheetTitleField(title: "Subject", prompt: "System Design", text: $draft.subject) {
                guard canSave else { return }
                save()
                dismiss()
            }
            .focused($focused)
            TextField("Description", text: Binding(get: { draft.desc ?? "" }, set: { draft.desc = $0 }),
                      prompt: Text("Add a description"), axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .lineLimit(1...6)
            Text(isNew ? "Add topics once it\u{2019}s created" : "\(draft.topics.count) topics \u{00B7} \(draft.dueCount) due")
                .font(.system(size: 14)).foregroundStyle(Palette.ink2)
        } rows: {
            SheetRow(title: "Colour", systemImage: "paintpalette", last: true) {
                SwatchPicker(hex: $draft.hex, size: 20).padding(.top, 4)
            }
        }
        .onAppear { focused = true }
    }

    private func save() {
        draft.subject = trimmed(draft.subject)
        let desc = trimmed(draft.desc ?? "")
        draft.desc = desc.isEmpty ? nil : desc
        // Topics may have changed while the sheet was open; only the name and colour come from it.
        if let current = store.jobStudy.first(where: { $0.id == draft.id }) { draft.topics = current.topics }
        store.saveStudySubject(draft, undoManager: undoManager)
        onSave(draft.id)
    }
}

#Preview {
    JobStudyView().environment(AppStore()).frame(width: 900, height: 700)
}
