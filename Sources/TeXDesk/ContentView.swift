import SwiftUI
import ScholarCore

struct ContentView: View {
    @EnvironmentObject var project: Project
    @AppStorage("engine") private var engine = Engine.pdflatex.rawValue
    @AppStorage("spellLanguage") private var spellLanguage = "en_GB"
    @AppStorage("spellEnabled") private var spellEnabled = true
    @AppStorage("theme") private var themeID = "classic"
    @AppStorage("backdropPattern") private var patternOverride = "theme"

    @Environment(\.openWindow) private var openWindow
    @ViewState private var toolbarOverlap: CGFloat = 0
    /// Points taken off the measured full-screen overlap. Raise to tighten, lower if content gets clipped.
    static let fullScreenPaddingTrim: CGFloat = 6

    private var theme: Theme { Themes.named(themeID) }

    var body: some View {
        NavigationSplitView {
            Sidebar(git: project.git, index: project.index)
                .navigationSplitViewColumnWidth(min: 160, ideal: 210, max: 360)
        } detail: {
            if project.root == nil {
                WelcomeView()
            } else {
                SplitPane(.vertical, key: "split.issues", defaultFraction: 0.78,
                          minFirst: 200, minSecond: 70, showSecond: project.showIssues) {
                    SplitPane(.horizontal, key: "split.editorPDF", defaultFraction: 0.5,
                              minFirst: 220, minSecond: 180) {
                        editorPane
                    } second: {
                        pdfPane
                    }
                } second: {
                    IssuesPanel(index: project.index)
                }
            }
        }
        .navigationTitle(title)
        .toolbarBackground(Color(nsColor: theme.sidebar ?? .windowBackgroundColor), for: .windowToolbar)
        .toolbarBackground(theme.sidebar == nil ? .automatic : .visible, for: .windowToolbar)
        // In full screen the toolbar covers more than macOS reserves for it (measured in WindowChrome).
        // The bottom few points of the measured toolbar are its soft edge, so not all of it needs clearing.
        .padding(.top, max(0, toolbarOverlap - Self.fullScreenPaddingTrim))
        .background(WindowChromeAccessor(color: theme.sidebar, onToolbarOverlap: { toolbarOverlap = $0 }))
        .onAppear { applyAppearance() }
        .onChange(of: themeID) { _ in applyAppearance() }
        .toolbar { toolbar }
        .sheet(isPresented: $project.showBibPicker) {
            BibStylePicker().environmentObject(project)
        }
        .sheet(isPresented: $project.showRawLog) { RawLogView().environmentObject(project) }
        .sheet(isPresented: $project.showGit) { GitPanel(git: project.git).environmentObject(project) }
        .sheet(isPresented: $project.showFind) { FindReplaceView().environmentObject(project) }
        .sheet(isPresented: $project.showTableEditor) { TableEditorView().environmentObject(project) }
        .sheet(isPresented: $project.showNewProject) { NewProjectView().environmentObject(project) }
        .sheet(isPresented: $project.showWordCount) { WordCountView().environmentObject(project) }
        .alert("TeXDesk", isPresented: Binding(get: { project.alertMessage != nil },
                                              set: { if !$0 { project.alertMessage = nil } })) {
            Button("OK", role: .cancel) { project.alertMessage = nil }
        } message: {
            Text(project.alertMessage ?? "")
        }
    }

    /// Light/dark controls to suit the theme (nil follows the system setting).
    private func applyAppearance() {
        switch theme.isDark {
        case .some(true): NSApp.appearance = NSAppearance(named: .darkAqua)
        case .some(false): NSApp.appearance = NSAppearance(named: .aqua)
        case .none: NSApp.appearance = nil
        }
    }

    private var title: String {
        guard let f = project.openFile else { return project.root?.lastPathComponent ?? "TeXDesk" }
        return f.lastPathComponent + (project.isDirty ? " — Edited" : "")
    }

    @ViewBuilder private var editorPane: some View {
        if project.openFile != nil {
            EditorView(project: project)
        } else {
            Text("Select a file in the sidebar").foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private var pdfPane: some View {
        if project.pdfURL != nil {
            PDFPane(project: project)
                .overlay(alignment: .bottomTrailing) { PDFZoomBar(project: project) }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "doc.richtext").font(.largeTitle).foregroundStyle(.tertiary)
                Text("Press ⌘B to compile").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(BackdropView(theme: theme, override: patternOverride))
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button { project.compile() } label: {
                if project.isCompiling {
                    ProgressView().controlSize(.small)
                } else {
                    Label("Compile", systemImage: "play.fill")
                }
            }
            .help("Compile (⌘B)")
            .disabled(project.root == nil)

            Picker("Engine", selection: $engine) {
                ForEach(Engine.allCases) { Text($0.rawValue).tag($0.rawValue) }
            }
            .frame(width: 100)
            .help("TeX engine used by latexmk")

            Button { project.forwardSearch() } label: { Label("Show in PDF", systemImage: "arrow.right.doc.on.clipboard") }
                .help("Jump to the cursor position in the PDF (⌘J). ⌘-click in the PDF jumps back to the source.")

            Button { project.citeFromZotero() } label: { Label("Cite", systemImage: "quote.opening") }
                .help("Insert a citation from Zotero (⇧⌘C)")

            Button { project.showBibPicker = true } label: { Label("Bibliography Style", systemImage: "books.vertical") }
                .help("Choose a bibliography style (⇧⌘Y)")
                .disabled(project.root == nil)

            Menu {
                Toggle("Check Spelling", isOn: $spellEnabled)
                Divider()
                Picker("Language", selection: $spellLanguage) {
                    ForEach(NSSpellChecker.shared.availableLanguages, id: \.self) { code in
                        Text(Locale.current.localizedString(forIdentifier: code) ?? code).tag(code)
                    }
                }
            } label: {
                Label("Spelling", systemImage: "textformat.abc")
            }
            .help("Spelling language")

            Button { project.showWordCount = true } label: {
                Text(project.wordCount.map { "\($0.total.formatted()) words" } ?? "Words")
                    .monospacedDigit()
            }
            .help("Word count (texcount)")
            .disabled(project.mainFile == nil)

            Button {
                if let root = project.root { openWindow(id: "planner", value: root) }
            } label: { Label("Planner", systemImage: "calendar") }
                .help("Thesis planner: word targets, deadlines, citations and to-dos (⇧⌘P)")
                .disabled(project.root == nil)

            Button { project.showFind = true } label: { Label("Find in Project", systemImage: "magnifyingglass") }
                .help("Find and replace across the project (⇧⌘F)")
                .disabled(project.root == nil)

            Button { project.showTableEditor = true } label: { Label("Table", systemImage: "tablecells") }
                .help("Insert or edit a table (⌥⌘T)")
                .disabled(project.openFile == nil)

            Button { project.showGit = true } label: { Label("Source Control", systemImage: "arrow.triangle.branch") }
                .help("Commit, pull and push with Git (⌃⌘G)")
                .disabled(project.root == nil)

            Button { project.showIssues.toggle() } label: {
                Label("Issues", systemImage: project.issues.contains { $0.kind == .error }
                      ? "exclamationmark.triangle.fill" : "list.bullet.rectangle")
            }
            .help("Show or hide compile messages")
        }
    }
}

struct Sidebar: View {
    @EnvironmentObject var project: Project
    @ObservedObject var git: GitModel
    @ObservedObject var index: ProjectIndex
    @AppStorage("theme") private var themeID = "classic"
    @AppStorage("sidebarMode") private var mode = "files"

    var body: some View {
        Group {
            if mode == "outline" {
                outlineList
            } else if mode == "notes" {
                NotesTab(index: index, header: modePicker)
            } else {
                fileList
            }
        }
        .listStyle(.sidebar)
        .themedListBackground(Themes.named(themeID).sidebar)
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button { project.newFile() } label: { Image(systemName: "plus") }
                    .buttonStyle(.borderless)
                    .help("New file")
                Button { project.refreshTree() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
                    .help("Refresh")
                Spacer()
                if git.isRepo {
                    Button { project.showGit = true } label: {
                        Label(git.branch + (git.files.isEmpty ? "" : " · \(git.files.count)"), systemImage: "arrow.triangle.branch")
                            .lineLimit(1)
                    }
                    .buttonStyle(.borderless)
                    .help("Source Control")
                }
                Button("Open…") { project.chooseFolder() }
                    .buttonStyle(.borderless)
            }
            .padding(8)
        }
    }

    /// Files / Outline / Notes switch. It sits inside the list (as its first row) so the list's
    /// automatic toolbar inset keeps it visible in full screen too.
    private var modePicker: some View {
        Picker("", selection: $mode) {
            Text("Files").tag("files")
            Text("Outline").tag("outline")
            Text("Notes").tag("notes")
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .padding(.vertical, 2)
        .listRowSeparator(.hidden)
    }

    private var fileList: some View {
        List(selection: Binding<URL?>(get: { project.openFile },
                                      set: { if let u = $0 { project.open(u) } })) {
            modePicker
            if let root = project.root {
                Section(root.lastPathComponent) {
                    OutlineGroup(project.tree, children: \.children) { node in
                        row(node)
                    }
                }
            }
        }
    }

    private var outlineList: some View {
        List {
            modePicker
            if index.outline.isEmpty {
                Text(project.mainFile == nil ? "Set a main file to see its outline." : "No sections yet.")
                    .foregroundStyle(.secondary)
            }
            ForEach(index.outline) { item in
                Button {
                    project.open(item.file, line: item.line)
                } label: {
                    Label {
                        Text(item.title.isEmpty ? item.kind.rawValue.capitalized : item.title)
                            .lineLimit(1)
                            .fontWeight(item.level <= 1 ? .semibold : .regular)
                    } icon: {
                        Image(systemName: outlineIcon(item.kind)).foregroundStyle(.secondary)
                    }
                    .padding(.leading, CGFloat(max(0, item.level - 1)) * 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("\(item.file.lastPathComponent), line \(item.line)")
            }
        }
    }

    private func outlineIcon(_ kind: OutlineItem.Kind) -> String {
        switch kind {
        case .part, .chapter: return "book.closed"
        case .section: return "number"
        case .subsection, .subsubsection, .paragraph: return "text.alignleft"
        case .figure: return "photo"
        case .table: return "tablecells"
        }
    }

    @ViewBuilder private func row(_ node: FileNode) -> some View {
        let isMain = node.url == project.mainFile
        Label {
            HStack(spacing: 4) {
                Text(node.url.lastPathComponent)
                    .fontWeight(isMain ? .semibold : .regular)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if !node.isDirectory, let st = git.status(for: node.url) {
                    Text(st.label)
                        .font(.system(.caption, design: .monospaced).weight(.bold))
                        .foregroundStyle(GitPanel.color(for: st))
                }
            }
        } icon: {
            Image(systemName: icon(for: node)).foregroundStyle(isMain ? Color.accentColor : Color.secondary)
        }
        .tag(node.url)
        .contextMenu {
            if node.url.pathExtension.lowercased() == "tex" {
                Button("Set as Main File") { project.setMainFile(node.url) }
            }
            Button("Reveal in Finder") { project.revealInFinder(node.url) }
        }
        .help(isMain ? "Main file (compiled with ⌘B)" : "")
    }

    private func icon(for node: FileNode) -> String {
        if node.isDirectory { return "folder" }
        switch node.url.pathExtension.lowercased() {
        case "tex": return node.url == project.mainFile ? "star.square" : "doc.text"
        case "bib": return "books.vertical"
        case "pdf": return "doc.richtext"
        case "png", "jpg", "jpeg", "eps", "svg": return "photo"
        case "sty", "cls", "bst", "bbx", "cbx": return "gearshape"
        default: return "doc"
        }
    }
}

struct IssuesPanel: View {
    @EnvironmentObject var project: Project
    @ObservedObject var index: ProjectIndex
    @AppStorage("theme") private var themeID = "classic"
    @ViewState private var showBadBoxes = false
    @AppStorage("showUnusedBib") private var showUnused = false

    private var visible: [LogIssue] {
        let compile = showBadBoxes ? project.issues : project.issues.filter { $0.kind != .badbox }
        let checks = showUnused ? index.citationIssues : index.citationIssues.filter { $0.kind != .note }
        return compile + checks
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(project.status.isEmpty ? "Ready" : project.status)
                    .font(.callout)
                    .foregroundStyle(project.issues.contains { $0.kind == .error } ? Color.red : Color.secondary)
                Spacer()
                Toggle("Unused .bib entries", isOn: $showUnused).toggleStyle(.checkbox).controlSize(.small)
                Toggle("Bad boxes", isOn: $showBadBoxes).toggleStyle(.checkbox).controlSize(.small)
                Button("Raw Log") { project.showRawLog = true }
                    .controlSize(.small)
                    .disabled(project.compileOutput.isEmpty)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            Divider()
            if visible.isEmpty {
                Text(project.compileOutput.isEmpty ? "Compile messages appear here." : "No errors or warnings.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(visible) { issue in
                    Button { project.reveal(issue) } label: { IssueRow(issue: issue) }
                        .buttonStyle(.plain)
                }
                .listStyle(.plain)
                .themedListBackground(Themes.named(themeID).panel)
            }
        }
        .background(Color(nsColor: Themes.named(themeID).panel ?? .windowBackgroundColor))
    }
}

struct IssueRow: View {
    let issue: LogIssue

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 2) {
                Text(issue.message).lineLimit(3).textSelection(.enabled)
                if let loc = location {
                    Text(loc).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .padding(.vertical, 2)
    }

    private var symbol: String {
        switch issue.kind {
        case .error: return "xmark.octagon.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .badbox: return "rectangle.dashed"
        case .note: return "info.circle"
        }
    }

    private var color: Color {
        switch issue.kind {
        case .error: return .red
        case .warning: return .orange
        case .badbox: return .secondary
        case .note: return .blue
        }
    }

    private var location: String? {
        switch (issue.file, issue.line) {
        case let (f?, l?): return "\(f.lastPathComponent), line \(l)"
        case let (f?, nil): return f.lastPathComponent
        case let (nil, l?): return "line \(l)"
        default: return nil
        }
    }
}

struct RawLogView: View {
    @EnvironmentObject var project: Project
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                Text(project.compileOutput)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            Divider()
            HStack {
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(10)
        }
        .frame(width: 760, height: 520)
    }
}

struct WelcomeView: View {
    @EnvironmentObject var project: Project
    @AppStorage("theme") private var themeID = "classic"
    @AppStorage("backdropPattern") private var patternOverride = "theme"

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "function").font(.system(size: 48)).foregroundStyle(.tertiary)
            Text("TeXDesk").font(.largeTitle.weight(.semibold))
            Text("Open a folder that contains your LaTeX project.").foregroundStyle(.secondary)
            HStack {
                Button("Open Project Folder…") { project.chooseFolder() }
                    .keyboardShortcut("o")
                Button("New Project…") { project.showNewProject = true }
            }
            .controlSize(.large)
        }
        .padding(32)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(BackdropView(theme: Themes.named(themeID), override: patternOverride))
    }
}
