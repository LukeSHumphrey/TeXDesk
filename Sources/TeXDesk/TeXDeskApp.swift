import SwiftUI
import AppKit
import ScholarCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var project: Project?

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
        ])
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        project?.saveIfNeeded()
        return .terminateNow
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct TeXDeskApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var project = Project()
    @AppStorage("theme") private var themeID = "classic"

    var body: some Scene {
        WindowGroup("TeXDesk") {
            ContentView()
                .environmentObject(project)
                .frame(minWidth: 1000, minHeight: 620)
                .onAppear {
                    appDelegate.project = project
                    project.restoreLastProject()
                }
        }
        .windowToolbarStyle(.unifiedCompact)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Project Folder…") { project.chooseFolder() }
                    .keyboardShortcut("o")
                Button("New File…") { project.newFile() }
                    .keyboardShortcut("n")
                Button("New Project…") { project.showNewProject = true }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save") { project.save() }
                    .keyboardShortcut("s")
            }
            CommandGroup(after: .toolbar) {
                Button("Zoom In PDF") { project.zoomPDF(by: 1.2) }
                    .keyboardShortcut("+", modifiers: .command)
                Button("Zoom Out PDF") { project.zoomPDF(by: 1 / 1.2) }
                    .keyboardShortcut("-", modifiers: .command)
                Button("Actual Size PDF") { project.zoomPDFActualSize() }
                    .keyboardShortcut("0", modifiers: .command)
                Button("Fit PDF Width") { project.zoomPDFToFit() }
                    .keyboardShortcut("9", modifiers: .command)
                Divider()
                Picker("Theme", selection: $themeID) {
                    ForEach(Themes.all) { Text($0.name).tag($0.id) }
                }
            }
            CommandGroup(after: .textEditing) {
                Button("Find in Project…") { project.showFind = true }
                    .keyboardShortcut("f", modifiers: [.command, .shift])
            }
            CommandMenu("LaTeX") {
                Button("Compile") { project.compile() }
                    .keyboardShortcut("b")
                Button("Word Count") { project.showWordCount = true }
                Button("Insert Table…") { project.showTableEditor = true }
                    .keyboardShortcut("t", modifiers: [.command, .option])
                Button("Check Citations") {
                    project.reindex()
                    project.showIssues = true
                }
                Button("Show Cursor Position in PDF") { project.forwardSearch() }
                    .keyboardShortcut("j")
                Divider()
                Button("Insert Citation from Zotero…") { project.citeFromZotero() }
                    .keyboardShortcut("c", modifiers: [.command, .shift])
                Button("Update .bib from Zotero") { project.refreshZoteroBib() }
                Divider()
                Button("Bibliography Style…") { project.showBibPicker = true }
                    .keyboardShortcut("y", modifiers: [.command, .shift])
                Divider()
                Button("Source Control…") { project.showGit = true }
                    .keyboardShortcut("g", modifiers: [.command, .control])
            }
        }

        Settings {
            SettingsView()
        }
    }
}
