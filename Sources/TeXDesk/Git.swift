import Foundation

struct GitFileStatus: Identifiable, Hashable {
    let path: String          // relative to the repository root
    let index: Character      // staged state (X in `git status --porcelain`)
    let worktree: Character   // unstaged state (Y)
    var id: String { path }

    var isUntracked: Bool { index == "?" }
    var isConflicted: Bool {
        index == "U" || worktree == "U" || (index == "A" && worktree == "A") || (index == "D" && worktree == "D")
    }

    /// Single-letter badge for the sidebar.
    var label: String {
        if isUntracked { return "?" }
        if isConflicted { return "!" }
        let c = worktree != " " ? worktree : index
        return String(c)
    }
}

struct GitCommit: Identifiable, Hashable {
    let hash: String
    let subject: String
    let author: String
    let when: String
    var id: String { hash }
}

/// Git state for the open project, from the `git` command-line tool.
final class GitModel: ObservableObject {
    @Published var isRepo = false
    @Published var topLevel: URL?
    @Published var branch = ""
    @Published var upstream: String?
    @Published var hasRemote = false
    @Published var remotes: [String] = []
    var hasOverleaf: Bool { remotes.contains("overleaf") }
    @Published var ahead = 0
    @Published var behind = 0
    @Published var files: [GitFileStatus] = []
    @Published var commits: [GitCommit] = []
    @Published var busy = false
    @Published var message = ""
    @Published var lastFailed = false

    var projectRoot: URL?
    private var byAbsolutePath: [String: GitFileStatus] = [:]

    static let latexGitignore = """
    # LaTeX build files
    *.aux
    *.bbl
    *.bcf
    *.blg
    *.fdb_latexmk
    *.fls
    *.lof
    *.log
    *.lot
    *.nav
    *.out
    *.run.xml
    *.snm
    *.synctex.gz
    *.synctex(busy)
    *.toc
    *.xdv
    .DS_Store

    """

    static func run(_ args: [String], in dir: URL) -> TeX.RunResult {
        // No interactive prompts (they would hang a GUI app); English output for parsing.
        TeX.run("git", args, cwd: dir, extraEnv: ["GIT_TERMINAL_PROMPT": "0", "LC_ALL": "C"])
    }

    func status(for url: URL) -> GitFileStatus? {
        byAbsolutePath[url.resolvingSymlinksInPath().path]
    }

    var hasGitignore: Bool {
        guard let dir = topLevel ?? projectRoot else { return false }
        return FileManager.default.fileExists(atPath: dir.appendingPathComponent(".gitignore").path)
    }

    // MARK: Reading state

    func refresh() {
        guard let root = projectRoot else { reset(); return }
        DispatchQueue.global(qos: .utility).async {
            let top = Self.run(["rev-parse", "--show-toplevel"], in: root)
            guard top.status == 0 else {
                DispatchQueue.main.async { self.reset() }
                return
            }
            let topURL = URL(fileURLWithPath: top.output.trimmingCharacters(in: .whitespacesAndNewlines))
            let st = Self.run(["status", "--porcelain=v1", "-b", "-z", "--untracked-files=all"], in: topURL)
            let parsed = Self.parseStatus(st.output)
            let log = Self.run(["log", "-n", "40", "--pretty=format:%h%x1f%s%x1f%an%x1f%ar"], in: topURL)
            let commits = log.status == 0 ? Self.parseLog(log.output) : []
            let remotes = Self.run(["remote"], in: topURL).output.trimmingCharacters(in: .whitespacesAndNewlines)
            var map: [String: GitFileStatus] = [:]
            for f in parsed.files {
                map[topURL.appendingPathComponent(f.path).resolvingSymlinksInPath().path] = f
            }
            let finalMap = map
            DispatchQueue.main.async {
                self.isRepo = true
                self.topLevel = topURL
                self.branch = parsed.branch
                self.upstream = parsed.upstream
                self.ahead = parsed.ahead
                self.behind = parsed.behind
                self.files = parsed.files
                self.commits = commits
                self.hasRemote = !remotes.isEmpty
                self.remotes = remotes.split(separator: "\n").map { String($0).trimmingCharacters(in: .whitespaces) }
                self.byAbsolutePath = finalMap
            }
        }
    }

    private func reset() {
        isRepo = false
        topLevel = nil
        branch = ""
        upstream = nil
        hasRemote = false
        remotes = []
        ahead = 0
        behind = 0
        files = []
        commits = []
        byAbsolutePath = [:]
    }

    struct ParsedStatus {
        var branch = ""
        var upstream: String?
        var ahead = 0
        var behind = 0
        var files: [GitFileStatus] = []
    }

    static func parseStatus(_ out: String) -> ParsedStatus {
        var p = ParsedStatus()
        let items = out.split(separator: "\0", omittingEmptySubsequences: true).map(String.init)
        var i = 0
        while i < items.count {
            let item = items[i]
            if item.hasPrefix("## ") {
                parseBranch(String(item.dropFirst(3)), into: &p)
            } else if item.count > 3 {
                let chars = Array(item)
                let x = chars[0]
                let y = chars[1]
                p.files.append(GitFileStatus(path: String(chars[3...]), index: x, worktree: y))
                if x == "R" || x == "C" { i += 1 }   // with -z, a rename is followed by its old path
            }
            i += 1
        }
        p.files.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        return p
    }

    private static func parseBranch(_ header: String, into p: inout ParsedStatus) {
        var s = header
        for prefix in ["No commits yet on ", "Initial commit on "] where s.hasPrefix(prefix) {
            p.branch = String(s.dropFirst(prefix.count))
            return
        }
        if let r = s.range(of: " [") {
            let info = String(s[r.upperBound...])
            p.ahead = Int(Project.firstCapture(#"ahead (\d+)"#, in: info) ?? "") ?? 0
            p.behind = Int(Project.firstCapture(#"behind (\d+)"#, in: info) ?? "") ?? 0
            s = String(s[..<r.lowerBound])
        }
        if let r = s.range(of: "...") {
            p.branch = String(s[..<r.lowerBound])
            p.upstream = String(s[r.upperBound...])
        } else {
            p.branch = s.hasPrefix("HEAD") ? "detached HEAD" : s
        }
    }

    static func parseLog(_ out: String) -> [GitCommit] {
        out.split(separator: "\n").compactMap { line in
            let f = line.split(separator: "\u{1f}", omittingEmptySubsequences: false).map(String.init)
            guard f.count == 4 else { return nil }
            return GitCommit(hash: f[0], subject: f[1], author: f[2], when: f[3])
        }
    }

    func diff(for file: GitFileStatus, completion: @escaping (String) -> Void) {
        guard let dir = topLevel else { completion(""); return }
        DispatchQueue.global(qos: .userInitiated).async {
            let result: TeX.RunResult
            if file.isUntracked {
                result = Self.run(["diff", "--no-index", "--", "/dev/null", file.path], in: dir)
            } else {
                let vsHead = Self.run(["diff", "HEAD", "--", file.path], in: dir)
                // Before the first commit there is no HEAD; fall back to the staged diff.
                result = vsHead.status == 0 ? vsHead : Self.run(["diff", "--cached", "--", file.path], in: dir)
            }
            let text = result.output
            DispatchQueue.main.async { completion(text) }
        }
    }

    // MARK: Actions

    private func perform(_ label: String, _ work: @escaping (URL) -> TeX.RunResult, completion: (() -> Void)? = nil) {
        guard !busy, let dir = topLevel ?? projectRoot else { return }
        busy = true
        message = label + "…"
        DispatchQueue.global(qos: .userInitiated).async {
            let r = work(dir)
            let text = r.output.trimmingCharacters(in: .whitespacesAndNewlines)
            DispatchQueue.main.async {
                self.busy = false
                self.lastFailed = r.status != 0
                if r.status == 0 {
                    let last = text.split(separator: "\n").last.map(String.init) ?? ""
                    self.message = label + " finished" + (last.isEmpty ? "" : " — " + last)
                } else if text.contains("Please tell me who you are") {
                    self.message = "Git doesn't know your name and email yet. In Terminal run:\n  git config --global user.name \"Your Name\"\n  git config --global user.email \"you@example.com\""
                } else {
                    self.message = text.isEmpty ? "\(label) failed." : text
                }
                completion?()
                self.refresh()
            }
        }
    }

    func initRepository() {
        guard let root = projectRoot else { return }
        perform("Initialise") { _ in Self.run(["init", "-b", "main"], in: root) }
    }

    func addLatexGitignore() {
        guard let dir = topLevel ?? projectRoot else { return }
        let url = dir.appendingPathComponent(".gitignore")
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            try Self.latexGitignore.write(to: url, atomically: true, encoding: .utf8)
            message = "Added .gitignore for LaTeX build files"
            lastFailed = false
        } catch {
            message = error.localizedDescription
            lastFailed = true
        }
        refresh()
    }

    func commit(message msg: String, paths: [String], completion: (() -> Void)? = nil) {
        guard !paths.isEmpty else { return }
        perform("Commit", { dir in
            let add = Self.run(["add", "-A", "--"] + paths, in: dir)
            if add.status != 0 { return add }
            return Self.run(["commit", "-m", msg, "--"] + paths, in: dir)
        }, completion: completion)
    }

    func pull(completion: (() -> Void)? = nil) {
        perform("Pull", { dir in
            let r = Self.run(["pull", "--ff-only"], in: dir)
            if r.status != 0, r.output.contains("Not possible to fast-forward") || r.output.contains("diverged") {
                return TeX.RunResult(status: r.status, output: "Your branch and the remote have both changed, so a fast-forward pull isn't possible. Resolve it in Terminal (git pull, then fix any conflicts).\n\n" + r.output)
            }
            return r
        }, completion: completion)
    }

    func push() {
        let branchName = branch
        let needsUpstream = upstream == nil
        perform("Push") { dir in
            needsUpstream ? Self.run(["push", "-u", "origin", branchName], in: dir) : Self.run(["push"], in: dir)
        }
    }

    // MARK: Overleaf (its Git integration: https://git.overleaf.com/<project id>, branch "master")

    func linkOverleaf(link: String, token: String) {
        guard let id = Overleaf.projectID(from: link) else {
            message = "That doesn't look like an Overleaf project link or ID."
            lastFailed = true
            return
        }
        perform("Link Overleaf") { dir in
            if !token.isEmpty { Overleaf.storeToken(token) }
            return Self.run(["remote", "add", "overleaf", Overleaf.gitURL(id)], in: dir)
        }
    }

    func overleafPull(completion: (() -> Void)? = nil) {
        perform("Pull from Overleaf", { dir in
            let r = Self.run(["pull", "--no-rebase", "--no-edit", "--allow-unrelated-histories", "overleaf", "master"], in: dir)
            if r.status != 0 && r.output.contains("CONFLICT") {
                return TeX.RunResult(status: r.status, output: "Your copy and Overleaf both changed the same lines. The conflicting files are marked ! — edit them to keep the right text (remove the <<<<<<< / >>>>>>> markers), then commit.\n\n" + r.output)
            }
            return TeX.RunResult(status: r.status, output: r.status == 0 ? r.output : Overleaf.explain(r.output))
        }, completion: completion)
    }

    func overleafPush() {
        perform("Push to Overleaf") { dir in
            let r = Self.run(["push", "overleaf", "HEAD:master"], in: dir)
            if r.status != 0 && (r.output.contains("rejected") || r.output.contains("fetch first")) {
                return TeX.RunResult(status: r.status, output: "Overleaf has changes you don't have yet. Pull from Overleaf first, then push.\n\n" + r.output)
            }
            return TeX.RunResult(status: r.status, output: r.status == 0 ? r.output : Overleaf.explain(r.output))
        }
    }

    func addRemote(_ url: String) {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        // A leading "-" would make Git read the URL as an option.
        guard !trimmed.isEmpty, !trimmed.hasPrefix("-") else { return }
        perform("Add remote") { dir in Self.run(["remote", "add", "origin", trimmed], in: dir) }
    }
}
