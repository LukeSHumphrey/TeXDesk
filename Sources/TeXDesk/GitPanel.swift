import SwiftUI

struct GitPanel: View {
    @EnvironmentObject var project: Project
    @ObservedObject var git: GitModel
    @Environment(\.dismiss) private var dismiss

    @ViewState private var excluded: Set<String> = []
    @ViewState private var focused: String? = nil
    @ViewState private var diffText = ""
    @ViewState private var commitMessage = ""
    @ViewState private var remoteURL = ""
    @ViewState private var showHistory = false
    @ViewState private var overleafLink = ""
    @ViewState private var overleafToken = ""
    @ViewState private var showOverleaf = false

    private var included: [String] { git.files.map(\.path).filter { !excluded.contains($0) } }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if git.isRepo {
                HSplitView {
                    changesColumn.frame(minWidth: 280, idealWidth: 320, maxWidth: 420)
                    rightColumn.frame(minWidth: 380, maxWidth: .infinity)
                }
            } else {
                notARepo
            }
            Divider()
            footer
        }
        .frame(width: 920, height: 620)
        .onAppear { git.refresh() }
        .onChange(of: focused) { _ in loadDiff() }
        .onChange(of: git.files) { files in
            let paths = Set(files.map(\.path))
            excluded = excluded.intersection(paths)
            if let f = focused, !paths.contains(f) { focused = nil; diffText = "" } else { loadDiff() }
        }
    }

    // MARK: Sections

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.triangle.branch")
            Text(git.isRepo ? git.branch : "No repository").font(.headline)
            if let up = git.upstream {
                Text(up).foregroundStyle(.secondary)
            }
            if git.ahead > 0 { Text("↑\(git.ahead)").help("\(git.ahead) commit(s) not yet pushed") }
            if git.behind > 0 { Text("↓\(git.behind)").help("\(git.behind) commit(s) to pull") }
            Spacer()
            if git.busy { ProgressView().controlSize(.small) }
            if git.isRepo {
                Button { pull() } label: { Label("Pull", systemImage: "arrow.down.circle") }
                    .disabled(git.busy || !git.hasRemote)
                Button { git.push() } label: { Label("Push", systemImage: "arrow.up.circle") }
                    .disabled(git.busy || !git.hasRemote)
            }
            Button { git.refresh() } label: { Image(systemName: "arrow.clockwise") }
                .help("Refresh")
        }
        .padding(12)
    }

    private var notARepo: some View {
        VStack(spacing: 12) {
            Image(systemName: "arrow.triangle.branch").font(.largeTitle).foregroundStyle(.tertiary)
            Text("This project isn't in a Git repository.")
            Button("Initialise Repository") { git.initRepository() }
                .controlSize(.large)
                .disabled(git.busy)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var changesColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Changes (\(git.files.count))").font(.subheadline.weight(.semibold))
                Spacer()
                if !git.files.isEmpty {
                    Button(excluded.isEmpty ? "Select None" : "Select All") {
                        excluded = excluded.isEmpty ? Set(git.files.map(\.path)) : []
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                }
            }
            .padding([.horizontal, .top], 10)

            if git.files.isEmpty {
                Text("No changes since the last commit.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(git.files, selection: $focused) { file in
                    HStack(spacing: 6) {
                        Toggle("", isOn: includeBinding(file.path))
                            .labelsHidden()
                            .toggleStyle(.checkbox)
                        Text(file.label)
                            .font(.system(.caption, design: .monospaced).weight(.bold))
                            .foregroundStyle(GitPanel.color(for: file))
                            .frame(width: 14)
                        Text(file.path).lineLimit(1).truncationMode(.middle)
                    }
                    .tag(file.path)
                }
            }

            if !git.hasGitignore {
                Button("Add .gitignore for LaTeX build files") { git.addLatexGitignore() }
                    .buttonStyle(.link)
                    .padding(.horizontal, 10)
            }

            VStack(alignment: .leading, spacing: 6) {
                TextField("Commit message", text: $commitMessage, axis: .vertical)
                    .lineLimit(2...5)
                    .textFieldStyle(.roundedBorder)
                Button {
                    project.saveIfNeeded()
                    let msg = commitMessage
                    git.commit(message: msg, paths: included) { if !git.lastFailed { commitMessage = "" } }
                } label: {
                    Text("Commit \(included.count) File\(included.count == 1 ? "" : "s")").frame(maxWidth: .infinity)
                }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(git.busy || included.isEmpty || commitMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                DisclosureGroup("Overleaf", isExpanded: $showOverleaf) {
                    if git.hasOverleaf {
                        HStack {
                            Button { pullOverleaf() } label: { Label("Pull from Overleaf", systemImage: "arrow.down") }
                            Button { git.overleafPush() } label: { Label("Push to Overleaf", systemImage: "arrow.up") }
                        }
                        .disabled(git.busy)
                        Text("Commit your changes first. Pull merges Overleaf's edits into your copy.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        TextField("Overleaf project link", text: $overleafLink).textFieldStyle(.roundedBorder)
                        SecureField("Git token (if not saved yet)", text: $overleafToken).textFieldStyle(.roundedBorder)
                        Button("Link to Overleaf") { git.linkOverleaf(link: overleafLink, token: overleafToken); overleafToken = "" }
                            .disabled(overleafLink.isEmpty || git.busy)
                        Text("Needs Overleaf's Git integration (premium). Make the token in Overleaf → Account Settings.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.top, 4)
            }
            .padding(10)
        }
    }

    private var rightColumn: some View {
        VStack(spacing: 0) {
            Picker("", selection: $showHistory) {
                Text("Diff").tag(false)
                Text("History").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 200)
            .padding(8)
            Divider()
            if showHistory {
                if git.commits.isEmpty {
                    Text("No commits yet.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(git.commits) { c in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.subject).lineLimit(2)
                                Text("\(c.hash) · \(c.author) · \(c.when)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Compare PDF") { project.comparePDF(with: c) }
                                .controlSize(.small)
                                .help("Make a PDF marking every change since this commit (latexdiff)")
                        }
                        .padding(.vertical, 2)
                    }
                }
            } else if focused == nil {
                Text("Select a changed file to see its diff.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                DiffView(text: diffText)
            }
        }
    }

    private var footer: some View {
        HStack(alignment: .top) {
            if git.isRepo && !git.hasRemote {
                TextField("Remote URL (e.g. git@github.com:you/thesis.git)", text: $remoteURL)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 340)
                Button("Add Remote") { git.addRemote(remoteURL) }
                    .disabled(remoteURL.isEmpty || git.busy)
            }
            Text(git.message)
                .font(.caption)
                .foregroundStyle(git.lastFailed ? Color.red : Color.secondary)
                .textSelection(.enabled)
                .lineLimit(6)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Close") { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(12)
    }

    // MARK: Helpers

    private func pullOverleaf() {
        project.saveIfNeeded()
        git.overleafPull {
            project.reloadOpenFile()
            project.refreshTree()
        }
    }

    private func pull() {
        project.saveIfNeeded()
        git.pull {
            project.reloadOpenFile()
            project.refreshTree()
        }
    }

    private func includeBinding(_ path: String) -> Binding<Bool> {
        Binding(
            get: { !excluded.contains(path) },
            set: { on in
                if on { excluded.remove(path) } else { excluded.insert(path) }
            }
        )
    }

    private func loadDiff() {
        guard let path = focused, let file = git.files.first(where: { $0.path == path }) else { return }
        git.diff(for: file) { text in
            if focused == path { diffText = text }
        }
    }

    static func color(for file: GitFileStatus) -> Color {
        switch file.label {
        case "M": return .orange
        case "A", "?": return .green
        case "D", "!": return .red
        case "R", "C": return .blue
        default: return .secondary
        }
    }
}

/// Unified diff with +/- lines tinted.
struct DiffView: View {
    let text: String

    var body: some View {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).prefix(4000).map(String.init)
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line.isEmpty ? " " : line)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(foreground(line))
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(background(line))
                }
            }
            .textSelection(.enabled)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private func background(_ line: String) -> Color {
        if line.hasPrefix("+++") || line.hasPrefix("---") { return .clear }
        if line.hasPrefix("+") { return Color.green.opacity(0.15) }
        if line.hasPrefix("-") { return Color.red.opacity(0.15) }
        return .clear
    }

    private func foreground(_ line: String) -> Color {
        if line.hasPrefix("@@") { return .blue }
        if line.hasPrefix("diff ") || line.hasPrefix("index ") || line.hasPrefix("+++") || line.hasPrefix("---") { return .secondary }
        return .primary
    }
}
