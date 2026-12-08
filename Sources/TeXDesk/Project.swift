import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum Engine: String, CaseIterable, Identifiable {
    case pdflatex, xelatex, lualatex
    var id: String { rawValue }
    var latexmkFlag: String {
        switch self {
        case .pdflatex: return "-pdf"
        case .xelatex: return "-xelatex"
        case .lualatex: return "-lualatex"
        }
    }
}

final class FileNode: Identifiable, Hashable {
    let url: URL
    let isDirectory: Bool
    var children: [FileNode]?
    var id: URL { url }

    init(url: URL, isDirectory: Bool, children: [FileNode]?) {
        self.url = url
        self.isDirectory = isDirectory
        self.children = children
    }

    static func == (a: FileNode, b: FileNode) -> Bool { a.url == b.url }
    func hash(into hasher: inout Hasher) { hasher.combine(url) }

    static let hiddenExtensions: Set<String> = [
        "aux", "log", "out", "toc", "fls", "fdb_latexmk", "gz", "bbl", "blg", "bcf",
        "run", "lof", "lot", "nav", "snm", "xdv", "synctex", "auxlock", "idx", "ilg", "ind"
    ]

    static func scan(_ dir: URL, depth: Int = 0) -> [FileNode] {
        guard depth < 6 else { return [] }
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey],
                                                      options: [.skipsHiddenFiles]) else { return [] }
        let nodes: [FileNode] = items.compactMap { item in
            let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir {
                return FileNode(url: item, isDirectory: true, children: scan(item, depth: depth + 1))
            }
            if hiddenExtensions.contains(item.pathExtension.lowercased()) { return nil }
            if item.lastPathComponent.hasSuffix(".synctex.gz") { return nil }
            return FileNode(url: item, isDirectory: false, children: nil)
        }
        return nodes.sorted {
            ($0.isDirectory ? 0 : 1, $0.url.lastPathComponent.lowercased()) <
            ($1.isDirectory ? 0 : 1, $1.url.lastPathComponent.lowercased())
        }
    }
}

final class Project: ObservableObject {
    // Project
    @Published var root: URL?
    @Published var tree: [FileNode] = []
    @Published var mainFile: URL?

    // Open document. The NSTextView holds the live text; `initialText` + `documentToken`
    // tell the editor when to load a new file.
    @Published var openFile: URL?
    @Published var documentToken = UUID()
    @Published var isDirty = false
    var initialText = ""
    weak var editor: LatexTextView?
    @Published var pendingSelection: NSRange?

    // Compile / PDF
    @Published var isCompiling = false
    @Published var issues: [LogIssue] = []
    @Published var compileOutput = ""
    @Published var pdfURL: URL?
    @Published var pdfReloadToken = UUID()
    @Published var forwardHit: TeX.ForwardHit?
    @Published var status = ""

    // UI
    @Published var showIssues = true
    @Published var showBibPicker = false
    @Published var showRawLog = false
    @Published var showGit = false
    @Published var showFind = false
    @Published var showTableEditor = false
    @Published var showNewProject = false
    @Published var showWordCount = false
    @Published var alertMessage: String?
    @Published var wordCount: WordCountResult?
    /// Citation key shown in the sidebar's Notes tab: the last one the cursor was on.
    @Published var noteCitation: String?

    weak var pdfView: SyncPDFView?
    /// The project's window, and whether it has closed (see ProjectWindowObserver).
    weak var window: NSWindow?
    var windowClosed = false
    @Published var pdfScale: CGFloat = 1
    @Published var pdfAutoFit = true

    let git = GitModel()
    let index = ProjectIndex()
    /// Thesis or project planner (texdesk-plan.json in the project folder).
    lazy var planner = PlannerModel(project: self)
    var reindexWork: DispatchWorkItem?

    static let textExtensions: Set<String> = [
        "tex", "bib", "sty", "cls", "bst", "txt", "md", "bbx", "cbx", "lbx", "ltx", "dtx", "ins", "cfg", "def", "latexmkrc"
    ]

    init() {
        ProjectRegistry.shared.add(self)
    }

    // MARK: Project loading

    func restoreLastProject() {
        guard root == nil, let path = UserDefaults.standard.string(forKey: "lastProject"),
              FileManager.default.fileExists(atPath: path) else { return }
        load(root: URL(fileURLWithPath: path))
    }

    /// Asks for a project folder.
    static func chooseProjectFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Open Project"
        panel.message = "Choose the folder that contains your LaTeX project"
        return panel.runModal() == .OK ? panel.url : nil
    }

    func chooseFolder() {
        if let url = Self.chooseProjectFolder() { openProject(url) }
    }

    /// Opens a project folder: in this window if it has no project yet, otherwise in a new window.
    /// A folder that is already open in a window is brought forward instead.
    func openProject(_ url: URL) {
        let registry = ProjectRegistry.shared
        if let existing = registry.project(for: url) {
            existing.window?.makeKeyAndOrderFront(nil)
            return
        }
        if root != nil, let openWindow = registry.openWindow {
            openWindow(url)
        } else {
            load(root: url)
        }
    }

    func load(root url: URL) {
        saveIfNeeded()
        root = url
        ProjectRegistry.shared.changed()
        UserDefaults.standard.set(url.path, forKey: "lastProject")
        git.projectRoot = url
        refreshTree()
        issues = []
        status = ""
        mainFile = storedMainFile(for: url) ?? detectMainFile()
        openFile = nil
        if let m = mainFile { open(m) }
        let pdf = mainFile?.deletingPathExtension().appendingPathExtension("pdf")
        if let pdf = pdf, FileManager.default.fileExists(atPath: pdf.path) {
            pdfURL = pdf
        } else {
            pdfURL = nil
        }
        pdfReloadToken = UUID()
        wordCount = nil
        planner.load()
        reindex()
        updateWordCount()
    }

    func refreshTree() {
        guard let root = root else { tree = []; return }
        tree = FileNode.scan(root)
        git.refresh()
        reindex()
    }

    func allFiles(ext: String) -> [URL] {
        var out: [URL] = []
        func walk(_ nodes: [FileNode]) {
            for n in nodes {
                if let c = n.children { walk(c) }
                else if n.url.pathExtension.lowercased() == ext { out.append(n.url) }
            }
        }
        walk(tree)
        return out
    }

    private func detectMainFile() -> URL? {
        let candidates = allFiles(ext: "tex").filter {
            guard let t = try? String(contentsOf: $0, encoding: .utf8) else { return false }
            return t.contains("\\documentclass") && t.contains("\\begin{document}")
        }
        if let m = candidates.first(where: { $0.lastPathComponent.lowercased() == "main.tex" }) { return m }
        return candidates.sorted { $0.pathComponents.count < $1.pathComponents.count }.first
    }

    private func storedMainFile(for root: URL) -> URL? {
        let map = UserDefaults.standard.dictionary(forKey: "mainFiles") as? [String: String] ?? [:]
        guard let p = map[root.path], FileManager.default.fileExists(atPath: p) else { return nil }
        return URL(fileURLWithPath: p)
    }

    func setMainFile(_ url: URL) {
        guard let root = root else { return }
        mainFile = url
        Self.storeMainFile(url, for: root)
        reindex()
        updateWordCount()
    }

    static func storeMainFile(_ url: URL, for root: URL) {
        var map = UserDefaults.standard.dictionary(forKey: "mainFiles") as? [String: String] ?? [:]
        map[root.path] = url.path
        UserDefaults.standard.set(map, forKey: "mainFiles")
    }

    // MARK: Files

    func open(_ url: URL, line: Int? = nil, selecting: NSRange? = nil) {
        let switching = url != openFile
        if switching {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else { return }
            let ext = url.pathExtension.lowercased()
            guard Self.textExtensions.contains(ext) || url.lastPathComponent == "latexmkrc" else {
                NSWorkspace.shared.open(url)
                return
            }
            saveIfNeeded()
            let content: String
            if let s = try? String(contentsOf: url, encoding: .utf8) {
                content = s
            } else if let s = try? String(contentsOf: url, encoding: .isoLatin1) {
                content = s
            } else {
                alertMessage = "Couldn't read \(url.lastPathComponent)."
                return
            }
            initialText = content
            openFile = url
            isDirty = false
            documentToken = UUID()
        }
        if let range = selecting {
            pendingSelection = range
        } else if let line = line {
            // A just-loaded file isn't in the editor yet, so measure lines in the loaded text.
            pendingSelection = lineRange(line, in: switching ? initialText : currentText())
        }
    }

    /// Re-reads the open file from disk (used after an external update such as a Zotero export).
    func reloadOpenFile() {
        guard let url = openFile, !isDirty, let s = try? String(contentsOf: url, encoding: .utf8) else { return }
        initialText = s
        documentToken = UUID()
    }

    func currentText() -> String { editor?.string ?? initialText }

    func lineRange(_ line: Int, in text: String) -> NSRange {
        let ns = text as NSString
        var current = 1
        var loc = 0
        while current < line && loc < ns.length {
            let r = ns.lineRange(for: NSRange(location: loc, length: 0))
            loc = NSMaxRange(r)
            current += 1
        }
        let safe = min(loc, ns.length)
        var r = ns.lineRange(for: NSRange(location: safe, length: 0))
        // Exclude the trailing newline from the highlight.
        if r.length > 0, NSMaxRange(r) <= ns.length, ns.character(at: NSMaxRange(r) - 1) == 10 { r.length -= 1 }
        return r
    }

    func save() {
        autosaveWork?.cancel()
        autosaveWork = nil
        guard let url = openFile else { return }
        if isDirty {
            do {
                try currentText().write(to: url, atomically: true, encoding: .utf8)
                isDirty = false
            } catch {
                alertMessage = "Couldn't save: \(error.localizedDescription)"
                return
            }
        }
        // ⌘S still compiles when autosave has already written the file.
        if UserDefaults.standard.bool(forKey: "compileOnSave"), url.pathExtension.lowercased() == "tex" {
            compile()
        } else {
            git.refresh()
            reindex()
        }
    }

    private var autosaveWork: DispatchWorkItem?

    /// Saves a couple of seconds after typing stops (Settings → Save automatically).
    /// Unlike ⌘S this never compiles.
    func scheduleAutosave() {
        autosaveWork?.cancel()
        guard UserDefaults.standard.bool(forKey: "autosave") else { return }
        let work = DispatchWorkItem { [weak self] in self?.autosave() }
        autosaveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    /// Saves now if autosave is on (used when the window or app loses focus).
    func autosave() {
        autosaveWork?.cancel()
        autosaveWork = nil
        guard isDirty, UserDefaults.standard.bool(forKey: "autosave") else { return }
        saveIfNeeded()
        if !isDirty { git.refresh() }
    }

    func saveIfNeeded() {
        autosaveWork?.cancel()
        autosaveWork = nil
        guard let url = openFile, isDirty else { return }
        do {
            try currentText().write(to: url, atomically: true, encoding: .utf8)
            isDirty = false
        } catch {
            alertMessage = "Couldn't save: \(error.localizedDescription)"
        }
    }

    func newFile() {
        guard let root = root else { chooseFolder(); return }
        let panel = NSSavePanel()
        panel.directoryURL = root
        panel.nameFieldStringValue = "untitled.tex"
        if panel.runModal() == .OK, let url = panel.url {
            if !FileManager.default.fileExists(atPath: url.path) {
                try? "".write(to: url, atomically: true, encoding: .utf8)
            }
            refreshTree()
            open(url)
        }
    }

    func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// Applies a text transform to a file, through the editor (undoable) if it is open.
    @discardableResult
    func modify(_ url: URL, _ transform: (String) -> String?) -> Bool {
        if url == openFile, let tv = editor {
            let old = tv.string
            guard let new = transform(old), new != old else { return false }
            let (range, replacement) = Self.diff(old as NSString, new as NSString)
            if tv.shouldChangeText(in: range, replacementString: replacement) {
                tv.replaceCharacters(in: range, with: replacement)
                tv.didChangeText()
                tv.scrollRangeToVisible(NSRange(location: range.location, length: (replacement as NSString).length))
            }
            return true
        }
        guard let old = try? String(contentsOf: url, encoding: .utf8), let new = transform(old), new != old else { return false }
        do {
            try new.write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            alertMessage = error.localizedDescription
            return false
        }
    }

    private static func diff(_ a: NSString, _ b: NSString) -> (NSRange, String) {
        let la = a.length, lb = b.length
        var p = 0
        while p < la && p < lb && a.character(at: p) == b.character(at: p) { p += 1 }
        var s = 0
        while s < la - p && s < lb - p && a.character(at: la - 1 - s) == b.character(at: lb - 1 - s) { s += 1 }
        return (NSRange(location: p, length: la - p - s), b.substring(with: NSRange(location: p, length: lb - p - s)))
    }

    func insertAtCursor(_ s: String) {
        guard let tv = editor else { return }
        let r = tv.selectedRange()
        tv.insertText(s, replacementRange: r)
        tv.window?.makeFirstResponder(tv)
    }

    // MARK: Main-document inspection

    func mainText() -> String? {
        guard let main = mainFile ?? openFile else { return nil }
        if main == openFile { return currentText() }
        return try? String(contentsOf: main, encoding: .utf8)
    }

    static func firstCapture(_ pattern: String, in s: String, group: Int = 1) -> String? {
        guard let rx = try? NSRegularExpression(pattern: pattern),
              let m = rx.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)),
              m.range(at: group).location != NSNotFound else { return nil }
        return (s as NSString).substring(with: m.range(at: group))
    }

    func usesBiblatex() -> Bool {
        guard let t = mainText() else { return false }
        return Self.firstCapture(#"\\usepackage\s*(\[[^\]]*\])?\s*\{[^}]*\bbiblatex\b[^}]*\}"#, in: t, group: 0) != nil
    }

    func currentBibStyle() -> String? {
        guard let t = mainText() else { return nil }
        if usesBiblatex() {
            guard let opts = Self.firstCapture(#"\\usepackage\s*\[([^\]]*)\]\s*\{biblatex\}"#, in: t) else { return nil }
            return Self.firstCapture(#"(?<![a-z])style\s*=\s*([^,\s\]]+)"#, in: opts)
        }
        return Self.firstCapture(#"\\bibliographystyle\s*\{([^}]*)\}"#, in: t)
    }

    /// Text of the .bib files the main document uses (or every .bib in the project).
    func projectBibText() -> String? {
        let text = bibFiles().compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
        return text.contains("@") ? text : nil
    }

    /// The .bib files the main document uses (or every .bib in the project).
    func bibFiles() -> [URL] {
        guard let main = mainFile ?? openFile else { return allFiles(ext: "bib") }
        let dir = main.deletingLastPathComponent()
        var files: [URL] = []
        if let t = mainText(), let rx = try? NSRegularExpression(pattern: #"\\(?:bibliography|addbibresource)\s*(?:\[[^\]]*\])?\s*\{([^}]*)\}"#) {
            let ns = t as NSString
            for m in rx.matches(in: t, range: NSRange(location: 0, length: ns.length)) {
                for name in ns.substring(with: m.range(at: 1)).split(separator: ",") {
                    var n = name.trimmingCharacters(in: .whitespaces)
                    if !n.hasSuffix(".bib") { n += ".bib" }
                    let u = dir.appendingPathComponent(n)
                    if FileManager.default.fileExists(atPath: u.path) { files.append(u) }
                }
            }
        }
        if files.isEmpty { files = allFiles(ext: "bib") }
        return files
    }

    func applyBibStyle(_ style: BibStyle) {
        guard let main = mainFile ?? openFile else {
            alertMessage = "Open a project with a main .tex file first."
            return
        }
        let name = style.name
        let changed = modify(main) { text in
            switch style.kind {
            case .bibtex:
                if let r = text.range(of: #"\\bibliographystyle\s*\{[^}]*\}"#, options: .regularExpression) {
                    return text.replacingCharacters(in: r, with: "\\bibliographystyle{\(name)}")
                }
                if let r = text.range(of: #"\\bibliography\s*\{"#, options: .regularExpression) {
                    return text.replacingCharacters(in: r.lowerBound..<r.lowerBound, with: "\\bibliographystyle{\(name)}\n")
                }
                if let r = text.range(of: "\\end{document}") {
                    return text.replacingCharacters(in: r.lowerBound..<r.lowerBound,
                                                    with: "\\bibliographystyle{\(name)}\n\\bibliography{references}\n\n")
                }
                return nil
            case .biblatex:
                guard let r = text.range(of: #"\\usepackage\s*(\[[^\]]*\])?\s*\{biblatex\}"#, options: .regularExpression) else { return nil }
                var cmd = String(text[r])
                if let o = cmd.range(of: #"(?<![a-z])style\s*=\s*[^,\]\s]+"#, options: .regularExpression) {
                    cmd.replaceSubrange(o, with: "style=\(name)")
                } else if let b = cmd.firstIndex(of: "[") {
                    cmd.insert(contentsOf: "style=\(name),", at: cmd.index(after: b))
                } else {
                    cmd = "\\usepackage[style=\(name)]{biblatex}"
                }
                return text.replacingCharacters(in: r, with: cmd)
            }
        }
        if changed {
            status = "Bibliography style set to \(name)"
        } else if style.kind == .biblatex && !usesBiblatex() {
            alertMessage = "This document doesn't load biblatex. Add \\usepackage[style=\(name)]{biblatex} and \\addbibresource{yourfile.bib} to the preamble."
        }
    }

    // MARK: Compile

    func compile() {
        guard !isCompiling else { return }
        guard let main = mainFile ?? (openFile?.pathExtension.lowercased() == "tex" ? openFile : nil) else {
            alertMessage = "Choose a main .tex file: right-click it in the sidebar and pick “Set as Main File”."
            return
        }
        saveIfNeeded()
        isCompiling = true
        status = "Compiling…"
        let engine = Engine(rawValue: UserDefaults.standard.string(forKey: "engine") ?? "") ?? .pdflatex
        let dir = main.deletingLastPathComponent()
        let refreshZotero = UserDefaults.standard.bool(forKey: "zoteroAutoRefresh")
        let biblatex = usesBiblatex()

        DispatchQueue.global(qos: .userInitiated).async {
            var notes: [LogIssue] = []
            if refreshZotero, let err = Zotero.syncBib(into: dir, biblatex: biblatex) {
                notes.append(LogIssue(kind: .warning, file: nil, line: nil, message: "Zotero: \(err)"))
            }
            let start = Date()
            let result = TeX.run("latexmk", [engine.latexmkFlag, "-synctex=1", "-interaction=nonstopmode",
                                             "-file-line-error", "-f", main.lastPathComponent], cwd: dir)
            let logURL = main.deletingPathExtension().appendingPathExtension("log")
            let logText = (try? String(contentsOf: logURL, encoding: .utf8))
                ?? (try? String(contentsOf: logURL, encoding: .isoLatin1)) ?? ""
            var issues = notes
            if result.status == 127 || result.output.contains("latexmk: No such file") {
                issues.append(LogIssue(kind: .error, file: nil, line: nil,
                                       message: "latexmk was not found. Install MacTeX from tug.org/mactex (TeXDesk looks in /Library/TeX/texbin)."))
            }
            issues += LogParser.parse(log: logText, baseDir: dir, mainFile: main)
            issues += LogParser.parseBibLog(dir: dir, jobName: main.deletingPathExtension().lastPathComponent)
            let pdf = main.deletingPathExtension().appendingPathExtension("pdf")
            let elapsed = Date().timeIntervalSince(start)
            let finalIssues = issues
            let output = result.output

            DispatchQueue.main.async {
                self.isCompiling = false
                self.issues = finalIssues
                self.compileOutput = output
                if FileManager.default.fileExists(atPath: pdf.path) {
                    self.pdfURL = pdf
                    self.pdfReloadToken = UUID()
                }
                let errors = finalIssues.filter { $0.kind == .error }.count
                let warnings = finalIssues.filter { $0.kind == .warning }.count
                if errors > 0 {
                    self.status = "\(errors) error\(errors == 1 ? "" : "s"), \(warnings) warning\(warnings == 1 ? "" : "s")"
                    self.showIssues = true
                } else {
                    self.status = String(format: "Compiled in %.1fs", elapsed) + (warnings > 0 ? " · \(warnings) warning\(warnings == 1 ? "" : "s")" : "")
                }
                self.refreshTree()
                self.updateWordCount()
            }
        }
    }

    func reveal(_ issue: LogIssue) {
        guard let file = issue.file ?? (issue.line != nil ? mainFile : nil) else { return }
        open(file, line: issue.line)
    }

    // MARK: SyncTeX

    func forwardSearch() {
        guard let file = openFile, file.pathExtension.lowercased() == "tex", let pdf = pdfURL, let tv = editor else {
            status = "Compile first to sync with the PDF"
            return
        }
        let ns = tv.string as NSString
        let loc = min(tv.selectedRange().location, ns.length)
        let prefix = ns.substring(to: loc)
        let line = prefix.utf16.filter { $0 == 10 }.count + 1
        DispatchQueue.global(qos: .userInitiated).async {
            let hit = TeX.forward(line: line, column: 0, texFile: file, pdf: pdf)
            DispatchQueue.main.async {
                if let h = hit { self.forwardHit = h } else { self.status = "No SyncTeX match for line \(line) — try recompiling" }
            }
        }
    }

    func inverseSearch(page: Int, point: CGPoint) {
        guard let pdf = pdfURL else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let target = TeX.inverse(page: page, x: Double(point.x), y: Double(point.y), pdf: pdf)
            DispatchQueue.main.async {
                if let t = target { self.open(t.file, line: t.line) } else { self.status = "No SyncTeX match here" }
            }
        }
    }

    // MARK: Zotero

    func citeFromZotero() {
        guard editor != nil, openFile != nil else { return }
        let biblatex = usesBiblatex()
        let d = UserDefaults.standard
        let command = biblatex ? (d.string(forKey: "citeCommandBiblatex") ?? "autocite")
                               : (d.string(forKey: "citeCommandBibtex") ?? "cite")
        status = "Waiting for Zotero…"
        Zotero.probe { ok in
            guard ok else {
                self.status = ""
                self.alertMessage = "Couldn't reach Zotero. Start Zotero and check that the Better BibTeX add-on is installed (retorque.re/zotero-better-bibtex)."
                return
            }
            Zotero.pickCitation(format: biblatex ? "biblatex" : "natbib", command: command) { result in
                NSApp.activate(ignoringOtherApps: true)
                self.status = ""
                switch result {
                case .success(let text):
                    if !text.isEmpty { self.insertAtCursor(text) }
                case .failure(let error):
                    self.alertMessage = "Zotero: \(error.localizedDescription)"
                }
            }
        }
    }

    func refreshZoteroBib() {
        guard let dir = (mainFile ?? openFile)?.deletingLastPathComponent() ?? root else { return }
        let biblatex = usesBiblatex()
        status = "Exporting from Zotero…"
        DispatchQueue.global(qos: .userInitiated).async {
            let err = Zotero.syncBib(into: dir, biblatex: biblatex)
            DispatchQueue.main.async {
                if let e = err {
                    self.status = ""
                    self.alertMessage = e
                } else {
                    self.status = "Updated \(Zotero.bibFileName()) from Zotero"
                    self.refreshTree()
                    let written = dir.appendingPathComponent(Zotero.bibFileName())
                    if written.standardizedFileURL == self.openFile?.standardizedFileURL { self.reloadOpenFile() }
                }
            }
        }
    }
}
