import SwiftUI
import UniformTypeIdentifiers

/// Settings window (⌘,): Appearance, Typography, Features, System (macOS), iCloud and Data tabs.
struct SettingsView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        TabView(selection: $store.settingsTab) {
            Tab("Appearance", systemImage: "paintbrush", value: .appearance) { AppearanceSettings() }
            Tab("Typography", systemImage: "textformat", value: .typography) { TypographySettings() }
            Tab("Features", systemImage: "square.grid.2x2", value: .features) { FeatureSettings() }
            #if os(macOS)
            Tab("System", systemImage: "gearshape", value: .system) { SystemSettings() }
            #endif
            Tab("iCloud", systemImage: "icloud", value: .iCloud) { ICloudSettings() }
            Tab("Data", systemImage: "externaldrive", value: .data) { DataSettings() }
        }
        #if os(macOS)
        .frame(width: 520)
        .scenePadding(.vertical)
        #endif
    }
}

// MARK: Appearance

/// The app icon, theme, light or dark, sidebar style and row density.
private struct AppearanceSettings: View {
    @AppStorage(PrefKey.appearance) private var appearance = ""
    @AppStorage(PrefKey.sidebarStyle) private var sidebarStyle = SidebarStyle.floating
    @AppStorage(PrefKey.rowDensity) private var density = RowDensity.regular
    @AppStorage(PrefKey.spaceTheme) private var theme = SpaceTheme.default
    @AppStorage(PrefKey.themeAppearance) private var themeAppearance = ThemeAppearance.system
    @AppStorage(PrefKey.paperWidth) private var paperWidth = PaperWidth.comfortable

    var body: some View {
        Form {
            Section("Theme") {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Space background")
                        Text("The colours behind the top of every page. Ink is a dark theme; None leaves pages plain.")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    SpaceThemePicker(selection: $theme)
                }
                .padding(.vertical, 4)
                Picker(selection: $themeAppearance) {
                    ForEach(ThemeAppearance.allCases) { Text($0.title).tag($0) }
                } label: {
                    Text("Match system appearance")
                    Text(themeAppearance == .system ? "Light or dark follows Appearance below." : "The theme sets light or dark: Ink is dark, the others light.")
                }
                Picker(selection: $paperWidth) {
                    ForEach(PaperWidth.allCases) { Text($0.title).tag($0) }
                } label: {
                    Text("Paper width")
                    Text(paperWidth == .comfortable ? "Pages and notes keep a readable width." : "Pages use the whole window; notes get a wider column.")
                }
            }
            .pickerStyle(.segmented)

            Section("Layout") {
                Picker("Appearance", selection: $appearance) {
                    Text("Auto").tag("")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
                .disabled(themeAppearance == .theme)
                Picker("Sidebar style", selection: $sidebarStyle) {
                    ForEach(SidebarStyle.allCases) { Text($0.title).tag($0) }
                }
                Picker("Row density", selection: $density) {
                    ForEach(RowDensity.allCases) { Text($0.title).tag($0) }
                }
            }
            .pickerStyle(.segmented)
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: Typography

/// Settings › Typography: the font, size and line height of notes, in the editor, reader mode and PDFs.
private struct TypographySettings: View {
    @AppStorage(PrefKey.noteFont) private var family = NoteFontFamily.system.rawValue
    @AppStorage(PrefKey.noteFontSize) private var size = Double(NoteTypeface.defaultSize)
    @AppStorage(PrefKey.noteLineHeight) private var lineHeight = Double(NoteTypeface.defaultLineHeight)
    @AppStorage(PrefKey.hideMarkdown) private var hideMarkdown = true

    private var isDefault: Bool {
        family == NoteFontFamily.system.rawValue && size == Double(NoteTypeface.defaultSize) && lineHeight == Double(NoteTypeface.defaultLineHeight)
    }

    var body: some View {
        Form {
            Section {
                fields
            } header: {
                Text("Note text")
            } footer: {
                Text("Used by the note editor, reader mode and PDF export. Bengali text is always set in SF Bangla.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Section("Preview") { preview }
            Section("Editor") {
                Toggle(isOn: $hideMarkdown) {
                    Text("Hide Markdown")
                    Text("Markers like ** and ## show only on the line you're editing.")
                }
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var fields: some View {
            Picker("Font", selection: $family) {
                ForEach(NoteFontFamily.available) { Text($0.title).tag($0.rawValue) }
            }
            .pickerStyle(.menu)
            LabeledContent {
                HStack(spacing: 10) {
                    Slider(value: $size, in: Double(NoteTypeface.sizes.lowerBound)...Double(NoteTypeface.sizes.upperBound), step: 0.5)
                    Text("\(size.formatted(.number.precision(.fractionLength(0...1)))) pt")
                        .monospacedDigit()
                        .frame(width: 48, alignment: .trailing)
                }
            } label: {
                Text("Size")
            }
            LabeledContent {
                HStack(spacing: 10) {
                    Slider(value: $lineHeight, in: Double(NoteTypeface.lineHeights.lowerBound)...Double(NoteTypeface.lineHeights.upperBound), step: 0.05)
                    Text("\(lineHeight.formatted(.number.precision(.fractionLength(2))))\u{00D7}")
                        .monospacedDigit()
                        .frame(width: 48, alignment: .trailing)
                }
            } label: {
                Text("Line height")
                Text("Wrapped lines and new lines get the same height.")
            }
            LabeledContent("") {
                Button("Restore Defaults") {
                    family = NoteFontFamily.system.rawValue
                    size = Double(NoteTypeface.defaultSize)
                    lineHeight = Double(NoteTypeface.defaultLineHeight)
                }
                .disabled(isDefault)
            }
    }

    /// Two paragraphs, Latin and Bengali, set the way a note sets them.
    private var preview: some View {
        let _ = (family, size, lineHeight)  // redraw on every change
        let fontSize = NoteTypeface.bodySize
        let spacing = max(0, NoteTypeface.lineHeight(fontSize) - NoteTypeface.naturalHeight(fontSize))
        return VStack(alignment: .leading, spacing: 8) {
            Text("The quick brown fox jumps over the lazy dog, and the line below shows how a wrapped paragraph sits.")
            Text("বাংলার সবচেয়ে কাছের \"সহোদর\" ভাষা। শহীদুল্লাহ্‌র চিত্রে অসমিয়া আর বাংলা একই শাখার।")
        }
        .font(NoteTypeface.font(size: fontSize))
        .lineSpacing(spacing)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.border))
    }
}

#if os(macOS)
// MARK: System

/// How MySelf fits into the Mac: the search shortcut, the menu bar icon and, in the DMG, updates.
private struct SystemSettings: View {
    @AppStorage(PrefKey.menuBarIcon) private var showsMenuBarIcon = true
    #if DIRECT_DISTRIBUTION
    @AppStorage(PrefKey.checkForUpdates) private var checksForUpdates = true
    @State private var updates = UpdateChecker.shared
    #endif

    private var shortcutNote: String {
        let shortcut = SearchShortcut.shared
        if shortcut.hotKey == nil { return "Off. Click to set a shortcut that opens search from any app." }
        if !shortcut.isRegistered { return "Another app is using this shortcut. Choose a different one." }
        return "Opens search from any app. ⌘K still works inside MySelf."
    }

    #if DIRECT_DISTRIBUTION
    private var updateNote: String {
        guard let date = updates.lastChecked else { return "Not checked yet." }
        return "Last checked " + date.formatted(.relative(presentation: .named)) + "."
    }
    #endif

    var body: some View {
        Form {
            Section("Shortcuts") {
                LabeledContent {
                    ShortcutRecorder()
                } label: {
                    Text("Search MySelf")
                    Text(shortcutNote)
                }
                Toggle(isOn: $showsMenuBarIcon) {
                    Text("Show in menu bar")
                    Text("Add todos, office tasks and notes, search, or jump to a page from the menu bar.")
                }
            }

            #if DIRECT_DISTRIBUTION
            Section("Updates") {
                Toggle(isOn: $checksForUpdates) {
                    Text("Check for updates automatically")
                    Text("Looks for a new release on GitHub once a day.")
                }
                LabeledContent {
                    Button(updates.isChecking ? "Checking\u{2026}" : "Check Now", action: updates.checkNow)
                        .disabled(updates.isChecking)
                } label: {
                    Text("Version \(UpdateChecker.currentVersion)")
                    Text(updateNote)
                }
            }
            #endif
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }
}
#endif

// MARK: Data

/// Importing from an earlier MySelf, and removing or resetting the sample content.
private struct DataSettings: View {
    @Environment(AppStore.self) private var store
    @State private var confirmingReset = false
    /// The number of sample records found, while Remove Sample Data's confirmation shows.
    @State private var sampleCount: Int?
    @State private var importError: String?

    var body: some View {
        Form {
            #if os(macOS)
            Section("Import") {
                LabeledContent {
                    Button("Import\u{2026}") { importError = store.runLegacyImport() }
                } label: {
                    Text("Import from an earlier MySelf")
                    Text("Brings over todos, notes and settings from MySelf 1.3.1 or earlier on this Mac, keeping what\u{2019}s already here.")
                }
            }
            #endif

            Section("Sample data") {
                LabeledContent {
                    Button("Remove\u{2026}") { sampleCount = store.sampleMatches().count }
                } label: {
                    Text("Remove sample data")
                    Text("Deletes the sample todos, notes, books, classes, subjects and boards, here and on your other devices, and keeps everything you added.")
                }
                LabeledContent {
                    Button("Reset…") { confirmingReset = true }
                } label: {
                    Text("Reset sample data")
                    Text("Replaces everything with the original sample content, including synced todos, labels, office tasks, notes and University.")
                }
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .confirmationDialog("Reset sample data?", isPresented: $confirmingReset) {
            Button("Reset", role: .destructive, action: store.loadSampleData)
        } message: {
            Text("Your todos, labels, office tasks, notes, classes, boards and workouts will be replaced with the original sample content. Synced data is replaced on all your devices.")
        }
        .alert(sampleCount == 0 ? "No sample data" : "Remove \(sampleCount ?? 0) sample items?",
               isPresented: Binding(get: { sampleCount != nil }, set: { if !$0 { sampleCount = nil } })) {
            if sampleCount == 0 {
                Button("OK", role: .cancel) {}
            } else {
                Button("Remove", role: .destructive, action: store.removeSampleData)
                Button("Cancel", role: .cancel) {}
            }
        } message: {
            Text(sampleCount == 0 ? "Nothing here matches the sample content."
                 : "They\u{2019}re deleted on all your devices. Your own todos, notes and other data stay.")
        }
        .alert("Couldn\u{2019}t import", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importError ?? "")
        }
    }
}

// MARK: Features

private struct FeatureSettings: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let optional = Page.allCases.filter { $0.isOptional && $0.isAvailable }
        Form {
            Section {
                ForEach(optional) { page in
                    Toggle(isOn: Binding(get: { store.isEnabled(page) }, set: { on in withAnimation { store.setEnabled(page, on) } })) {
                        HStack(spacing: 10) {
                            Image(systemName: page.systemImage)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 22, height: 22)
                                .background(page.featureColor.gradient, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(page.title)
                                Text(page.featureDescription).font(.system(size: 11)).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .toggleStyle(.switch)
                }
            } header: {
                HStack {
                    Text("Show in MySelf")
                    Spacer()
                    Text("\(optional.filter(store.isEnabled).count) of \(optional.count) on")
                        .font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
                }
            } footer: {
                Text("Turning a feature off hides it from the sidebar, Dashboard, search and shortcuts. Its data is kept, so turning it back on restores everything. Dashboard and TODOs are always on.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if store.isEnabled(.jobStudy) {
                let days = store.studyDueDays
                Section {
                    Stepper(value: Binding(get: { store.studyDueDays }, set: { store.setStudyDueDays($0) }), in: StudyTopic.dueDaysRange) {
                        HStack {
                            Text("Revise topics every")
                            Spacer()
                            Text("\(days) \(days == 1 ? "day" : "days")").foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                } header: {
                    Text("Job Study")
                } footer: {
                    Text("A topic is due again once it hasn\u{2019}t been revised for this long. Topics never revised are always due.")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: iCloud

/// Sync goes through the user's private CloudKit database (see `CloudStore`); settings through iCloud key-value storage.
private struct ICloudSettings: View {
    @Environment(AppStore.self) private var store
    @AppStorage(PrefKey.syncFeatures) private var syncFeatures = true
    @AppStorage(PrefKey.syncAppearance) private var syncAppearance = true
    @State private var choosingFolder = false
    @State private var importMessage: (title: String, text: String)?

    var body: some View {
        let sync = store.sync
        Form {
            Section {
                Toggle(isOn: Binding(get: { sync.isCloudEnabled }, set: { on in withAnimation { store.setICloudSync(on) } })) {
                    HStack(spacing: 10) {
                        Image(systemName: "icloud.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(Palette.blue.gradient, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Sync with iCloud")
                            Text("Keeps your devices in step through your iCloud account.").font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                    }
                }
                .toggleStyle(.switch)

                Toggle(isOn: Binding(get: { sync.isAutoSync }, set: { on in withAnimation { store.setAutoSync(on) } })) {
                    Text("Sync automatically")
                    Text("When off, changes sync only when you choose File \u{203A} Sync Now (\u{2318}S).")
                }
                .toggleStyle(.switch)
                .disabled(!sync.isCloudEnabled || sync.isManualSyncing)

                LabeledContent {
                    if sync.isManual {
                        Button("Sync Now", action: store.syncNow)
                            .disabled(sync.isManualSyncing)
                    }
                } label: {
                    HStack(spacing: 6) {
                        Circle().fill(sync.status.color).frame(width: 7, height: 7)
                        Text(statusTitle(sync.status))
                    }
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        Text(statusDetail(sync, now: context.date))
                    }
                }
            }

            Section {
                Toggle(isOn: $syncFeatures) {
                    Text("Feature visibility")
                    Text("Use the same features on all your devices.")
                }
                Toggle(isOn: $syncAppearance) {
                    Text("Appearance")
                    Text("Theme, light or dark, paper width, sidebar style and row density.")
                }
            } header: {
                Text("Also sync")
            } footer: {
                Text("Todos, office tasks, notes, University, Job Study and Product Dev sync when iCloud is on. Workouts stay on this device for now.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .disabled(!sync.usesCloud && !sync.isManual)

            Section {
                LabeledContent {
                    Button("Import\u{2026}") { choosingFolder = true }
                } label: {
                    Text("Import a sync folder")
                    Text("Earlier versions synced through a folder in iCloud Drive, such as iCloud Drive \u{203A} MySelf. Choose it to bring its data in; newer changes here are kept.")
                }
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            do {
                let imported = try store.importFolder(result.get())
                var text = imported.imported == 1 ? "1 item was imported." : "\(imported.imported) items were imported."
                if imported.pending > 0 {
                    text += " \(imported.pending) files are still downloading from iCloud Drive; import the folder again in a minute to add them."
                }
                importMessage = ("Import finished", text)
            } catch {
                importMessage = ("Couldn\u{2019}t import that folder", error.localizedDescription)
            }
        }
        #if os(macOS)
        .fileDialogDefaultDirectory(ICloudSettings.iCloudDriveURL)
        .fileDialogMessage("Choose the folder earlier versions of MySelf synced through.")
        .fileDialogConfirmationLabel("Import")
        #endif
        .alert(importMessage?.title ?? "", isPresented: Binding(get: { importMessage != nil }, set: { if !$0 { importMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importMessage?.text ?? "")
        }
    }

    #if os(macOS)
    /// The user's iCloud Drive folder, the import panel's starting point.
    private static var iCloudDriveURL: URL? {
        guard let home = getpwuid(getuid())?.pointee.pw_dir else { return nil }
        let url = URL(filePath: String(cString: home)).appending(path: "Library/Mobile Documents/com~apple~CloudDocs", directoryHint: .isDirectory)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
    #endif

    private func statusTitle(_ status: CloudStore.Status) -> String {
        switch status {
        case .local: "Sync is off"
        case .noAccount: "Not signed in to iCloud"
        case .syncing: "Syncing\u{2026}"
        case .upToDate: "Up to date"
        case .manual: "Syncs when you press \u{2318}S"
        case .failed: "Sync problem"
        }
    }

    private func statusDetail(_ sync: CloudStore, now: Date) -> String {
        switch sync.status {
        case .local: return "Data stays on this device."
        case .noAccount: return "Sign in to iCloud in System Settings to sync. Until then, changes are saved on this device."
        case .failed(let message): return message
        case .syncing, .upToDate, .manual:
            guard let date = sync.lastSynced else { return sync.status == .manual ? "Not synced yet" : "Waiting for iCloud" }
            if now.timeIntervalSince(date) < 45 { return "Last synced just now" }
            return "Last synced " + RelativeDateTimeFormatter().localizedString(for: date, relativeTo: now)
        }
    }
}

#Preview {
    SettingsView().environment(AppStore())
}
