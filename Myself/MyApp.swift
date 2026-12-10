import SwiftUI

@main struct MyApp: App {
    #if DEBUG
    /// `Myself -selfTest` checks the SwiftData layer and quits; declared first so it runs before the store opens.
    private let selfTest: Void = SelfTest.runIfRequested()
    #endif
    @State private var store = AppStore()
    @AppStorage(PrefKey.appearance) private var appearance = ""
    @AppStorage(PrefKey.menuBarIcon) private var showsMenuBarIcon = true

    var body: some Scene {
        WindowGroup(id: "main") {
            ContentView()
                .environment(store)
                .appPreferences()
        }
        .defaultSize(width: 1240, height: 820)
        // Widget links open in the main window (a new one only if it was closed), never a note or image window.
        .handlesExternalEvents(matching: ["*"])
        .commands {
            #if os(macOS)
            CommandGroup(replacing: .appInfo) {
                AboutCommand()
                #if DIRECT_DISTRIBUTION
                CheckForUpdatesCommand()
                #endif
            }
            #endif
            SidebarCommands()
            CommandGroup(replacing: .newItem) { NewItemCommands(store: store) }
            CommandGroup(after: .toolbar) {
                Picker("Appearance", selection: $appearance) {
                    Text("System").tag("")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
            }
            CommandMenu("Go") { GoCommands(store: store) }
            #if os(macOS)
            CommandGroup(replacing: .help) { HelpCommands() }
            #endif
        }

        #if os(macOS)
        Settings {
            SettingsView()
                .environment(store)
                .appPreferences()
        }

        // A note opened on its own (double-click in the note list). Opening a note that already has a window brings that window forward.
        WindowGroup("Note", id: NoteWindow.id, for: ID.self) { $noteID in
            if let noteID {
                NoteWindow(noteID: noteID)
                    .environment(store)
                    .appPreferences()
            }
        }
        .defaultSize(width: 1000, height: 720)
        .handlesExternalEvents(matching: [])

        // An image from a note at full size, opened by clicking it or its zoom button.
        WindowGroup("Image", id: NoteImageViewer.windowID, for: String.self) { $name in
            if let name {
                NoteImageViewer(name: name)
                    .environment(store)
                    .appPreferences()
            }
        }
        .defaultSize(width: 900, height: 700)
        .handlesExternalEvents(matching: [])

        Window("Markdown Guidelines", id: MarkdownGuideView.windowID) {
            MarkdownGuideView()
                .appPreferences()
        }
        .defaultSize(width: 680, height: 760)
        .restorationBehavior(.disabled)
        .handlesExternalEvents(matching: [])

        Window("About \(AppInfo.name)", id: "about") {
            AboutView()
                .appPreferences()
                .windowMinimizeBehavior(.disabled)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)
        .defaultPosition(.center)
        .handlesExternalEvents(matching: [])

        MenuBarExtra(AppInfo.name, image: "MenuBarIcon", isInserted: $showsMenuBarIcon) {
            MenuBarMenu()
                .environment(store)
        }
        #endif
    }
}

// The menu items that read the store are views of their own: if `MyApp.body` read it, every page switch (which
// changes Back/Forward) would rebuild every scene and the whole main menu.

/// ⌘N makes a todo (⇧⌘N an office task, ⌥⌘N a note) instead of a window: MySelf is a single-window app with one shared store.
private struct NewItemCommands: View {
    var store: AppStore

    var body: some View {
        Button("New Todo", action: store.newTodo)
            .keyboardShortcut("n")
        if store.isEnabled(.office) {
            Button("New Office Task", action: store.newOfficeTask)
                .keyboardShortcut("n", modifiers: [.command, .shift])
        }
        if store.isEnabled(.notes) {
            Button("New Note", action: store.newNote)
                .keyboardShortcut("n", modifiers: [.command, .option])
        }
        Button("Quick Open…") { store.isQuickOpenPresented = true }
            .keyboardShortcut("k")
        Divider()
        SyncCommands(store: store)
    }
}

/// Sync Now (⌘S). It only does something when Settings › iCloud › Sync automatically is off; otherwise it's
/// disabled, since iCloud already syncs on its own.
private struct SyncCommands: View {
    var store: AppStore

    var body: some View {
        Button("Sync Now", action: store.syncNow)
            .keyboardShortcut("s")
            .disabled(!store.sync.isManual || store.sync.isManualSyncing)
    }
}

private struct GoCommands: View {
    var store: AppStore

    var body: some View {
        Button("Back", action: store.back)
            .keyboardShortcut("[")
            .disabled(!store.canGoBack)
        Button("Forward", action: store.forward)
            .keyboardShortcut("]")
            .disabled(!store.canGoForward)
        Divider()
        // Shortcuts stay tied to a page's position, so ⌘7 is always Workout (⌘8 Notes) even when others are hidden.
        ForEach(Array(Page.allCases.enumerated()), id: \.element) { index, page in
            if store.isEnabled(page) {
                Button(page.title) { store.go(page) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
            }
        }
    }
}
