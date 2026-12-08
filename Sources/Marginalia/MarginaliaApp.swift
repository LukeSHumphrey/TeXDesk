import SwiftUI
import AppKit
import ScholarCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var library: Library? {
        didSet { flushPendingOpens() }
    }
    /// Requests that arrived before the window (and so the library) was ready.
    private var pendingOpens: [(AppLink.Request, ((AppLink.Reply) -> Void)?)] = []
    private var openRequests: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        // Run from Xcode there is no app bundle, so no .icns: give the Dock the logo instead.
        if Bundle.main.bundleURL.pathExtension != "app" {
            NSApp.applicationIconImage = LogoArtwork.appIcon()
        }
        NSApp.activate(ignoringOtherApps: true)
        UserDefaults.standard.register(defaults: ["highlightColor": "yellow"])
        // TeXDesk's Open PDF, Open Note and Create Note.
        openRequests = AppLink.observeRequests { [weak self] request, reply in
            self?.handle(request, reply: reply)
        }
    }

    /// Notes opened from Finder ("Open With"), and notes or marginalia://paper links that
    /// TeXDesk launched Marginalia with.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if let request = AppLink.request(from: url) { handle(request, reply: nil) }
        }
    }

    private func handle(_ request: AppLink.Request, reply: ((AppLink.Reply) -> Void)?) {
        guard let library = library else {
            pendingOpens.append((request, reply))
            reply?(.loading)
            return
        }
        switch request {
        case .note(let url):
            Self.bringForward()
            library.openExternal(url)
            reply?(.opened)
        case .paper(let citekey):
            library.openPaper(citekey: citekey, reply: reply)
        }
    }

    static func bringForward() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first { $0.isVisible && $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
    }

    private func flushPendingOpens() {
        guard library != nil, !pendingOpens.isEmpty else { return }
        let requests = pendingOpens
        pendingOpens = []
        DispatchQueue.main.async {
            for (request, reply) in requests { self.handle(request, reply: reply) }
        }
    }

    /// Save as soon as you switch to another app (TeXDesk reads the notes when it comes forward).
    func applicationWillResignActive(_ notification: Notification) {
        library?.saveAll()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        library?.tabs.forEach { $0.reloadIfChangedOnDisk() }
        library?.refreshNoteNames()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        library?.saveAll()
        return .terminateNow
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct MarginaliaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var library = Library()
    @AppStorage(Layout.libraryKey) private var libraryColumns = "all"
    @AppStorage(Layout.notesKey) private var notesPlacement = "right"
    @AppStorage(Layout.lastNotesKey) private var lastNotesPlacement = "right"
    @AppStorage(Layout.papersKey) private var papersPlacement = "column"
    @AppStorage("theme") private var themeID = "classic"
    @AppStorage(Layout.lastPapersKey) private var lastPapersPlacement = "column"

    var body: some Scene {
        WindowGroup("Marginalia") {
            ContentView()
                .environmentObject(library)
                .frame(minWidth: 560, minHeight: 420)
                // Files opened from outside go to this window rather than a new one.
                .handlesExternalEvents(preferring: Set(["*"]), allowing: Set(["*"]))
                .onAppear {
                    appDelegate.library = library
                    library.start()
                }
        }
        .commands {
            // One window: the library and the open tabs are shared state, so no New Window.
            CommandGroup(replacing: .newItem) {
                Button("New Note…") { library.promptForNewNote() }
                    .keyboardShortcut("n")
                Button("Show All Notes") { library.selectedCollection = Library.allNotes }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .saveItem) {
                Button("Close Tab") {
                    if let session = library.session {
                        library.close(session)
                    } else {
                        NSApp.keyWindow?.performClose(nil)
                    }
                }
                .keyboardShortcut("w")
                Button("Save Note") { library.session?.saveNow() }
                    .keyboardShortcut("s")
            }
            CommandGroup(after: .sidebar) {
                Divider()
                Picker("Theme", selection: $themeID) {
                    ForEach(Themes.all) { Text($0.name).tag($0.id) }
                }
                Divider()
                Button("Show Collections and Papers") { libraryColumns = "all" }
                    .keyboardShortcut("1", modifiers: [.command, .option])
                Button("Show Papers Only") { libraryColumns = "papers" }
                    .keyboardShortcut("2", modifiers: [.command, .option])
                Button("Hide Library") { libraryColumns = "hidden" }
                    .keyboardShortcut("0", modifiers: [.command, .option])
                Divider()
                Button("Papers in Own Column") { papersPlacement = "column"; lastPapersPlacement = "column" }
                    .keyboardShortcut("5", modifiers: [.command, .option])
                Button("Papers Below Collections") { papersPlacement = "below"; lastPapersPlacement = "below" }
                    .keyboardShortcut("6", modifiers: [.command, .option])
                Button(papersPlacement == "hidden" ? "Show Papers List" : "Hide Papers List") {
                    papersPlacement = papersPlacement == "hidden" ? lastPapersPlacement : "hidden"
                }
                .keyboardShortcut("p", modifiers: [.command, .option])
                Divider()
                Button("Notes Beside Paper") { notesPlacement = "right"; lastNotesPlacement = "right" }
                    .keyboardShortcut("3", modifiers: [.command, .option])
                Button("Notes Below Paper") { notesPlacement = "bottom"; lastNotesPlacement = "bottom" }
                    .keyboardShortcut("4", modifiers: [.command, .option])
                Button(notesPlacement == "hidden" ? "Show Notes" : "Hide Notes") {
                    notesPlacement = notesPlacement == "hidden" ? lastNotesPlacement : "hidden"
                }
                .keyboardShortcut("n", modifiers: [.command, .option])
                Divider()
            }
            CommandMenu("Paper") {
                Button("Home") { library.showHome() }
                    .keyboardShortcut("0", modifiers: [.command, .shift])
                Divider()
                Button("Highlight Selection") {
                    NotificationCenter.default.post(name: .highlightSelection, object: nil)
                }
                .keyboardShortcut("h", modifiers: [.command, .shift])
                Divider()
                Button("Keep Tab Open") {
                    if let session = library.session { library.keep(session) }
                }
                Button("Next Tab") { library.selectTab(offset: 1) }
                    .keyboardShortcut("]", modifiers: [.command, .shift])
                Button("Previous Tab") { library.selectTab(offset: -1) }
                    .keyboardShortcut("[", modifiers: [.command, .shift])
                Divider()
                Button("Show in Zotero") { library.showSelectedInZotero() }
                Button("Show Note in Finder") { library.revealNote() }
                Button("Move Note to Bin…") {
                    if let session = library.session { library.requestDelete(noteOf: session) }
                }
                Divider()
                Button("Refresh Library") { library.refresh() }
                    .keyboardShortcut("r")
            }
        }

        Settings {
            SettingsView()
                .environmentObject(library)
        }
    }
}

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings()
                .tabItem { Label("General", systemImage: "gearshape") }
            AppearanceSettings()
                .tabItem { Label("Appearance", systemImage: "paintpalette") }
        }
        .frame(width: 560)
    }
}

struct GeneralSettings: View {
    @EnvironmentObject var library: Library
    @AppStorage("highlightColor") private var highlightColor = "yellow"

    var body: some View {
        Form {
            Section {
                HStack {
                    Text(library.notesFolder.path)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    Spacer()
                    Button("Choose…") { chooseFolder() }
                    Button("Show") {
                        try? FileManager.default.createDirectory(at: library.notesFolder, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(library.notesFolder)
                    }
                }
                Text("One Markdown file per paper, named after its Better BibTeX citation key. They are plain text, so any Markdown editor can open them.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text("Notes folder")
            }

            Section {
                Picker("Highlight colour", selection: $highlightColor) {
                    ForEach(Highlight.colors, id: \.self) { name in
                        Text(name.capitalized).tag(name)
                    }
                }
            } header: {
                Text("Reading")
            }

            Section {
                Text("Marginalia reads your library through Zotero's local API and never changes it. " + ZoteroLibrary.localAPIHint + " Better BibTeX supplies the citation keys.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text("Zotero")
            }
        }
        .padding(20)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Use Folder"
        panel.directoryURL = library.notesFolder
        if panel.runModal() == .OK, let url = panel.url {
            library.notesFolder = url
        }
    }
}
