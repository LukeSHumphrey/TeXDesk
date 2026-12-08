import SwiftUI
import AppKit
import ScholarCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        UserDefaults.standard.register(defaults: [
            "spellEnabled": true,
            "spellLanguage": "en_GB",
            "engine": "pdflatex",
            "zoteroFormat": "auto",
            "zoteroSource": "library",
            "zoteroBibFile": "references.bib",
            "autoComplete": true,
            "autoCloseEnvironments": true,
            "hoverPreview": true,
            "grammarEnabled": false,
            "grammarServer": "http://localhost:8081",
            "autosave": true,
        ])
    }

    /// Autosave when switching to another app (for example to Marginalia or the PDF viewer).
    func applicationWillResignActive(_ notification: Notification) {
        ProjectRegistry.shared.projects.forEach { $0.autosave() }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        ProjectRegistry.shared.saveAll()
        return .terminateNow
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct TeXDeskApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // One window per project; the window's value is the project folder.
        WindowGroup("TeXDesk", id: "project", for: URL.self) { $root in
            ProjectWindow(root: $root)
        }
        .windowToolbarStyle(.unifiedCompact)
        .commands { TeXDeskCommands() }

        WindowGroup("Planner", id: "planner", for: URL.self) { $root in
            PlannerWindow(root: root)
        }
        .defaultSize(width: 980, height: 760)

        Settings {
            SettingsView()
        }
    }
}

/// Menu commands. They act on the project in the focused window.
struct TeXDeskCommands: Commands {
    @FocusedValue(\.project) private var project
    @Environment(\.openWindow) private var openWindow
    @AppStorage("theme") private var themeID = "classic"

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Window") { openWindow(id: "project") }
                .keyboardShortcut("n", modifiers: [.command, .option])
            Button("Open Project Folder…") {
                if let project = project {
                    project.chooseFolder()
                } else if let url = Project.chooseProjectFolder() {
                    openWindow(id: "project", value: url)
                }
            }
            .keyboardShortcut("o")
            Button("New File…") { project?.newFile() }
                .keyboardShortcut("n")
                .disabled(project == nil)
            Button("New Project…") { project?.showNewProject = true }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(project == nil)
        }
        CommandGroup(replacing: .saveItem) {
            Button("Save") { project?.save() }
                .keyboardShortcut("s")
                .disabled(project == nil)
        }
        CommandGroup(after: .toolbar) {
            Button("Zoom In PDF") { project?.zoomPDF(by: 1.2) }
                .keyboardShortcut("+", modifiers: .command)
            Button("Zoom Out PDF") { project?.zoomPDF(by: 1 / 1.2) }
                .keyboardShortcut("-", modifiers: .command)
            Button("Actual Size PDF") { project?.zoomPDFActualSize() }
                .keyboardShortcut("0", modifiers: .command)
            Button("Fit PDF Width") { project?.zoomPDFToFit() }
                .keyboardShortcut("9", modifiers: .command)
            Divider()
            Picker("Theme", selection: $themeID) {
                ForEach(Themes.all) { Text($0.name).tag($0.id) }
            }
        }
        CommandGroup(after: .textEditing) {
            Button("Find in Project…") { project?.showFind = true }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                .disabled(project?.root == nil)
        }
        CommandMenu("LaTeX") {
            Group {
                Button("Compile") { project?.compile() }
                    .keyboardShortcut("b")
                Button("Word Count") { project?.showWordCount = true }
                OpenPlannerButton(root: project?.root)
                Button("Insert Table…") { project?.showTableEditor = true }
                    .keyboardShortcut("t", modifiers: [.command, .option])
                Button("Check Citations") {
                    project?.reindex()
                    project?.showIssues = true
                }
                Button("Show Cursor Position in PDF") { project?.forwardSearch() }
                    .keyboardShortcut("j")
            }
            .disabled(project?.root == nil)
            Divider()
            Group {
                Button("Insert Citation from Zotero…") { project?.citeFromZotero() }
                    .keyboardShortcut("c", modifiers: [.command, .shift])
                Button("Update .bib from Zotero") { project?.refreshZoteroBib() }
                Divider()
                Button("Bibliography Style…") { project?.showBibPicker = true }
                    .keyboardShortcut("y", modifiers: [.command, .shift])
                Divider()
                Button("Source Control…") { project?.showGit = true }
                    .keyboardShortcut("g", modifiers: [.command, .control])
            }
            .disabled(project?.root == nil)
        }
    }
}
