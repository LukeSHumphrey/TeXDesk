import AppKit

// MARK: - Word count (texcount)

struct WordCountResult {
    struct Section: Identifiable {
        let id = UUID()
        let kind: String
        let title: String
        let words: Int
    }
    var text = 0
    var headers = 0
    var captions = 0
    var headerCount = 0
    var floats = 0
    var inlineMath = 0
    var displayMath = 0
    var sections: [Section] = []
    var raw = ""
    var total: Int { text + headers + captions }
}

enum WordCounter {
    static func count(main: URL, includeBibliography: Bool) -> WordCountResult {
        var args = ["-merge", "-utf8", "-sub=section"]
        if includeBibliography { args.append("-incbib") }
        args.append(main.lastPathComponent)
        let r = TeX.run("texcount", args, cwd: main.deletingLastPathComponent())
        var w = WordCountResult()
        w.raw = r.output
        func number(_ label: String) -> Int {
            Int(Project.firstCapture(NSRegularExpression.escapedPattern(for: label) + #":\s*(\d+)"#, in: r.output) ?? "") ?? 0
        }
        w.text = number("Words in text")
        w.headers = number("Words in headers")
        w.captions = number("Words outside text (captions, etc.)")
        w.headerCount = number("Number of headers")
        w.floats = number("Number of floats/tables/figures")
        w.inlineMath = number("Number of math inlines")
        w.displayMath = number("Number of math displayed")
        guard let rx = try? NSRegularExpression(pattern: #"^\s*(\d+)\+(\d+)\+(\d+)\s+\([^)]*\)\s+(.+)$"#, options: [.anchorsMatchLines]) else { return w }
        let ns = r.output as NSString
        for m in rx.matches(in: r.output, range: NSRange(location: 0, length: ns.length)) {
            let words = (Int(ns.substring(with: m.range(at: 1))) ?? 0) + (Int(ns.substring(with: m.range(at: 2))) ?? 0)
                + (Int(ns.substring(with: m.range(at: 3))) ?? 0)
            let label = ns.substring(with: m.range(at: 4))
            if label == "_top_" {
                if words > 0 { w.sections.append(.init(kind: "", title: "Before first heading", words: words)) }
                continue
            }
            let parts = label.components(separatedBy: ": ")
            if parts.count >= 2 {
                w.sections.append(.init(kind: parts[0], title: parts.dropFirst().joined(separator: ": "), words: words))
            } else {
                w.sections.append(.init(kind: "", title: label, words: words))
            }
        }
        return w
    }
}

// MARK: - Find in project

struct ProjectMatch: Identifiable {
    let id = UUID()
    let file: URL
    let range: NSRange
    let line: Int
    let preview: String
}

extension Project {
    // MARK: Index

    func reindex() {
        guard let root = root else { return }
        var overrides: [URL: String] = [:]
        if let f = openFile { overrides[f] = currentText() }
        var all: [URL] = []
        func walk(_ nodes: [FileNode]) {
            for n in nodes {
                if let c = n.children { walk(c) } else { all.append(n.url) }
            }
        }
        walk(tree)
        index.rebuild(ProjectIndex.Input(root: root, main: mainFile ?? openFile, texFiles: allFiles(ext: "tex"),
                                         bibFiles: bibFiles(), allFiles: all, overrides: overrides))
    }

    /// Debounced re-index while typing.
    func scheduleReindex() {
        reindexWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.reindex() }
        reindexWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    // MARK: Word count

    func updateWordCount(includeBibliography: Bool = false) {
        guard let main = mainFile else { return }
        DispatchQueue.global(qos: .utility).async {
            let result = WordCounter.count(main: main, includeBibliography: includeBibliography)
            DispatchQueue.main.async {
                self.wordCount = result
                self.planner.record(result)
            }
        }
    }

    // MARK: Find and replace

    func textFiles(includeAll: Bool) -> [URL] {
        let exts: Set<String> = includeAll ? Self.textExtensions : ["tex"]
        var out: [URL] = []
        func walk(_ nodes: [FileNode]) {
            for n in nodes {
                if let c = n.children { walk(c) }
                else if exts.contains(n.url.pathExtension.lowercased()) { out.append(n.url) }
            }
        }
        walk(tree)
        return out
    }

    func text(of url: URL) -> String? {
        if url == openFile { return currentText() }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    static func searchRegex(_ query: String, regex: Bool, caseSensitive: Bool, wholeWord: Bool) -> NSRegularExpression? {
        guard !query.isEmpty else { return nil }
        var pattern = regex ? query : NSRegularExpression.escapedPattern(for: query)
        if wholeWord { pattern = "\\b" + pattern + "\\b" }
        return try? NSRegularExpression(pattern: pattern, options: caseSensitive ? [] : [.caseInsensitive])
    }

    func search(_ rx: NSRegularExpression, includeAll: Bool) -> [ProjectMatch] {
        var results: [ProjectMatch] = []
        for f in textFiles(includeAll: includeAll) {
            guard let t = text(of: f) else { continue }
            let ns = t as NSString
            for m in rx.matches(in: t, range: NSRange(location: 0, length: ns.length)).prefix(500) {
                let lineRange = ns.lineRange(for: NSRange(location: m.range.location, length: 0))
                let line = ns.substring(to: m.range.location).utf16.filter { $0 == 10 }.count + 1
                let preview = ns.substring(with: lineRange).trimmingCharacters(in: .whitespacesAndNewlines)
                results.append(ProjectMatch(file: f, range: m.range, line: line,
                                            preview: preview.count > 160 ? String(preview.prefix(160)) + "…" : preview))
            }
        }
        return results
    }

    /// Replaces every match; the open file goes through the editor so it can be undone.
    @discardableResult
    func replaceAll(_ rx: NSRegularExpression, with replacement: String, regex: Bool, includeAll: Bool) -> Int {
        let template = regex ? replacement : NSRegularExpression.escapedTemplate(for: replacement)
        var count = 0
        for f in textFiles(includeAll: includeAll) {
            guard let t = text(of: f) else { continue }
            let n = rx.numberOfMatches(in: t, range: NSRange(location: 0, length: (t as NSString).length))
            guard n > 0 else { continue }
            count += n
            modify(f) { old in
                rx.stringByReplacingMatches(in: old, range: NSRange(location: 0, length: (old as NSString).length), withTemplate: template)
            }
        }
        reindex()
        return count
    }

    // MARK: Tables

    struct TabularBlock {
        var range: NSRange
        var cells: [[String]]
        var alignments: [String]
    }

    /// The tabular environment around the cursor, if any.
    func tabularAtCursor() -> TabularBlock? {
        guard let tv = editor else { return nil }
        let ns = tv.string as NSString
        let cursor = tv.selectedRange().location
        guard let rx = try? NSRegularExpression(pattern: #"\\begin\{tabular\}\s*\{((?:[^{}]|\{[^{}]*\})*)\}([\s\S]*?)\\end\{tabular\}"#) else { return nil }
        for m in rx.matches(in: tv.string, range: NSRange(location: 0, length: ns.length))
        where cursor >= m.range.location && cursor <= NSMaxRange(m.range) {
            let spec = ns.substring(with: m.range(at: 1))
            var aligns: [String] = []
            var i = spec.startIndex
            while i < spec.endIndex {
                let c = spec[i]
                if "lcr".contains(c) { aligns.append(String(c)) }
                if "pmbX".contains(c) { aligns.append("l") }
                if c == "{" { // skip p{..} widths
                    var depth = 0
                    while i < spec.endIndex {
                        if spec[i] == "{" { depth += 1 } else if spec[i] == "}" { depth -= 1; if depth == 0 { break } }
                        i = spec.index(after: i)
                    }
                }
                if i < spec.endIndex { i = spec.index(after: i) }
            }
            var body = ns.substring(with: m.range(at: 2))
            body = body.replacingOccurrences(of: #"\\(?:toprule|midrule|bottomrule|hline)(?:\[[^\]]*\])?|\\cline\{[^}]*\}|\\cmidrule(?:\([^)]*\))?\{[^}]*\}"#,
                                             with: "", options: .regularExpression)
            let rows = body.components(separatedBy: "\\\\")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .map { row -> [String] in
                    row.replacingOccurrences(of: "\\&", with: "\u{1}")
                        .components(separatedBy: "&")
                        .map { $0.replacingOccurrences(of: "\u{1}", with: "\\&").trimmingCharacters(in: .whitespacesAndNewlines) }
                }
            let cols = max(aligns.count, rows.map(\.count).max() ?? 1)
            let padded = rows.map { $0 + Array(repeating: "", count: max(0, cols - $0.count)) }
            while aligns.count < cols { aligns.append("l") }
            return TabularBlock(range: m.range, cells: padded.isEmpty ? [Array(repeating: "", count: cols)] : padded,
                                alignments: aligns)
        }
        return nil
    }

    func insertOrReplace(_ code: String, replacing range: NSRange?) {
        guard let tv = editor else { return }
        let target = range ?? tv.selectedRange()
        if tv.shouldChangeText(in: target, replacementString: code) {
            tv.replaceCharacters(in: target, with: code)
            tv.didChangeText()
            tv.setSelectedRange(NSRange(location: target.location + (code as NSString).length, length: 0))
            tv.window?.makeFirstResponder(tv)
        }
    }

    /// Adds \usepackage{name} to the main preamble when it is missing.
    func ensurePackage(_ name: String) {
        guard let main = mainFile ?? openFile else { return }
        modify(main) { text in
            if text.range(of: #"\\usepackage\s*(\[[^\]]*\])?\s*\{[^}]*\b"# + name + #"\b"#, options: .regularExpression) != nil { return nil }
            guard let r = text.range(of: "\\begin{document}") else { return nil }
            return text.replacingCharacters(in: r.lowerBound..<r.lowerBound, with: "\\usepackage{\(name)}\n")
        }
    }

    // MARK: Change-tracked PDF (latexdiff)

    func comparePDF(with commit: GitCommit) {
        guard let main = mainFile, let top = git.topLevel else {
            alertMessage = "Set a main file and initialise Git first."
            return
        }
        saveIfNeeded()
        status = "Building change-tracked PDF against \(commit.hash)…"
        let engine = Engine(rawValue: UserDefaults.standard.string(forKey: "engine") ?? "") ?? .pdflatex
        DispatchQueue.global(qos: .userInitiated).async {
            let fail: (String) -> Void = { msg in DispatchQueue.main.async { self.status = ""; self.alertMessage = msg } }
            let fm = FileManager.default
            let tmp = fm.temporaryDirectory.appendingPathComponent("TeXDeskDiff-\(commit.hash)")
            try? fm.removeItem(at: tmp)
            do { try fm.createDirectory(at: tmp, withIntermediateDirectories: true) } catch { fail(error.localizedDescription); return }
            let tar = tmp.appendingPathComponent("old.tar")
            let archive = GitModel.run(["archive", "--format=tar", "-o", tar.path, commit.hash], in: top)
            guard archive.status == 0 else { fail("git archive failed:\n" + archive.output); return }
            let untar = TeX.run("tar", ["-xf", tar.path, "-C", tmp.path])
            guard untar.status == 0 else { fail("Couldn't unpack the old version:\n" + untar.output); return }

            let topPath = top.resolvingSymlinksInPath().path
            let mainPath = main.resolvingSymlinksInPath().path
            guard mainPath.hasPrefix(topPath + "/") else { fail("The main file isn't inside the Git repository."); return }
            let rel = String(mainPath.dropFirst(topPath.count + 1))
            let oldMain = tmp.appendingPathComponent(rel)
            guard fm.fileExists(atPath: oldMain.path) else { fail("\(rel) didn't exist in commit \(commit.hash)."); return }

            let dir = main.deletingLastPathComponent()
            let name = main.deletingPathExtension().lastPathComponent + "-diff-" + commit.hash
            let diffTex = dir.appendingPathComponent(name + ".tex")
            let diff = TeX.run("sh", ["-c", "latexdiff --flatten \"$1\" \"$2\" > \"$3\"", "sh", oldMain.path, main.path, diffTex.path], cwd: dir)
            let size = (try? fm.attributesOfItem(atPath: diffTex.path)[.size] as? Int) ?? 0
            guard diff.status == 0, size > 0 else { fail("latexdiff failed:\n" + diff.output); return }

            let build = TeX.run("latexmk", [engine.latexmkFlag, "-interaction=nonstopmode", "-f", diffTex.lastPathComponent], cwd: dir)
            let pdf = diffTex.deletingPathExtension().appendingPathExtension("pdf")
            DispatchQueue.main.async {
                self.refreshTree()
                if fm.fileExists(atPath: pdf.path) {
                    self.status = "Opened \(pdf.lastPathComponent)"
                    NSWorkspace.shared.open(pdf)
                } else {
                    self.status = ""
                    self.alertMessage = "The marked-up document didn't compile.\n\n" + String(build.output.suffix(1500))
                }
            }
        }
    }

    // MARK: New projects

    func createProject(from template: ProjectTemplate, name: String, in parent: URL, initGit: Bool) {
        let folder = parent.appendingPathComponent(name)
        let fm = FileManager.default
        if fm.fileExists(atPath: folder.path),
           let items = try? fm.contentsOfDirectory(atPath: folder.path), !items.isEmpty {
            alertMessage = "A folder called “\(name)” already exists there and isn't empty."
            return
        }
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            for (path, content) in template.files {
                let url = folder.appendingPathComponent(path)
                try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try content.write(to: url, atomically: true, encoding: .utf8)
            }
            try fm.createDirectory(at: folder.appendingPathComponent("figures"), withIntermediateDirectories: true)
            try GitModel.latexGitignore.write(to: folder.appendingPathComponent(".gitignore"), atomically: true, encoding: .utf8)
        } catch {
            alertMessage = "Couldn't create the project: \(error.localizedDescription)"
            return
        }
        if initGit { _ = GitModel.run(["init", "-b", "main"], in: folder) }
        let main = folder.appendingPathComponent(template.main)
        if root == nil {
            load(root: folder)
            setMainFile(main)
            open(main)
        } else {
            // This window has a project already: the new one gets its own window.
            Self.storeMainFile(main, for: folder)
            openProject(folder)
        }
    }

    /// Clones an Overleaf project (Git integration, premium) using an access token.
    func cloneOverleaf(link: String, token: String, name: String, in parent: URL, completion: @escaping (String?) -> Void) {
        guard let id = Overleaf.projectID(from: link) else { completion("That doesn't look like an Overleaf project link or ID."); return }
        let folder = parent.appendingPathComponent(name)
        DispatchQueue.global(qos: .userInitiated).async {
            if !token.isEmpty { _ = Overleaf.storeToken(token) }
            let r = GitModel.run(["clone", Overleaf.gitURL(id), folder.path], in: parent)
            DispatchQueue.main.async {
                if r.status == 0 {
                    self.openProject(folder)
                    completion(nil)
                } else {
                    completion(Overleaf.explain(r.output))
                }
            }
        }
    }
}

// MARK: - Overleaf helpers

enum Overleaf {
    /// Accepts https://www.overleaf.com/project/<id>, https://git.overleaf.com/<id>, or the bare id.
    static func projectID(from link: String) -> String? {
        let s = link.trimmingCharacters(in: .whitespacesAndNewlines)
        if let r = s.range(of: #"(?:/project/|git\.overleaf\.com/)([A-Za-z0-9]+)"#, options: .regularExpression) {
            let match = String(s[r])
            return match.components(separatedBy: "/").last.flatMap { $0.isEmpty ? nil : $0 }
        }
        return s.range(of: #"^[A-Za-z0-9]{6,}$"#, options: .regularExpression) != nil ? s : nil
    }

    static func gitURL(_ id: String) -> String { "https://git@git.overleaf.com/\(id)" }

    /// Hands the token to Git's credential helper (the macOS Keychain with Apple's Git); TeXDesk keeps no copy.
    @discardableResult
    static func storeToken(_ token: String) -> Bool {
        let input = "protocol=https\nhost=git.overleaf.com\nusername=git\npassword=\(token)\n\n"
        let r = TeX.run("git", ["credential", "approve"], cwd: FileManager.default.homeDirectoryForCurrentUser,
                        extraEnv: ["GIT_TERMINAL_PROMPT": "0"], input: input)
        return r.status == 0
    }

    static func explain(_ output: String) -> String {
        if output.contains("Authentication failed") || output.contains("could not read Username") || output.contains("403") {
            return "Overleaf refused the login. Check the token (Overleaf → Account Settings → Git integration). Git access needs an Overleaf premium plan or an institutional licence.\n\n" + output
        }
        return output
    }
}
