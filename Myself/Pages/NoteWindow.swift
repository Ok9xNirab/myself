#if os(macOS)
import AppKit
import SwiftUI

/// A note in its own window, opened by double-clicking it in the note list. Edits go through the same store as the Notes page.
struct NoteWindow: View {
    static let id = "note"

    var noteID: ID

    @Environment(AppStore.self) private var store
    @Environment(\.undoManager) private var undoManager
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let note = store.notes.first(where: { $0.id == noteID }) {
                NoteEditor(note: note, isFresh: false,
                           onDuplicate: duplicate, onDelete: delete)
                    .navigationTitle(note.displayTitle)
                    // The window keeps its title (Window menu, Mission Control), but the toolbar draws its own: the
                    // system's title field over a subtitle is too short for Bengali and cuts off signs under the line.
                    .toolbar(removing: .title)
            } else {
                EmptyStateView(systemImage: "note.text", title: "Note not found", subtitle: "It may have been deleted on another Mac.")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .navigationTitle("Note")
            }
        }
        .frame(minWidth: 480, minHeight: 360)
        .background(Palette.surface)
        .toolbar {
            if let note = store.notes.first(where: { $0.id == noteID }) {
                ToolbarItem(placement: .navigation) {
                    NoteWindowTitle(title: note.displayTitle,
                                    subtitle: note.bookID.flatMap { store.book($0)?.displayTitle } ?? store.noteCategory(note.categoryID)?.name ?? "")
                }
                .sharedBackgroundVisibility(.hidden)
                // With the title removed nothing else fills the bar; this keeps the buttons (the editor's too) on the right.
                ToolbarSpacer(.flexible)
            }
            ToolbarItem(placement: .primaryAction) {
                let page: Page = store.notes.first { $0.id == noteID }?.bookID == nil ? .notes : .books
                Button("Show in \(page.title)", systemImage: "arrow.up.forward.app", action: showInNotes)
                    .help("Show this note on the \(page.title) page")
            }
        }
        .onDisappear { store.saveUnsavedNotes() }
    }

    private func duplicate() {
        guard let copy = store.duplicateNote(noteID) else { return }
        openWindow(id: Self.id, value: copy.id)
    }

    private func delete() {
        store.deleteNotes([noteID], undoManager: undoManager)
        dismiss()
    }

    /// Opens the note on the Notes page and brings the main window forward, opening one if it was closed.
    private func showInNotes() {
        store.openNote(noteID)
        if let main = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true }) {
            main.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: "main")
        }
    }
}

/// The note's title over its category (or book) in the window toolbar, with room for scripts taller than Latin.
private struct NoteWindowTitle: View {
    var title: String
    var subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 13, weight: .semibold))
            if !subtitle.isEmpty {
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .truncationMode(.tail)
        .frame(maxWidth: 420, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, 6)
        .accessibilityElement(children: .combine)
    }
}
#endif
