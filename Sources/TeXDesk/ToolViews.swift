import SwiftUI
import AppKit

// MARK: - Word count

struct WordCountView: View {
    @EnvironmentObject var project: Project
    @Environment(\.dismiss) private var dismiss
    @ViewState private var includeBib = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Word Count").font(.title2.weight(.semibold))
                Spacer()
                if let main = project.mainFile { Text(main.lastPathComponent).foregroundStyle(.secondary) }
            }
            if let w = project.wordCount {
                HStack(spacing: 24) {
                    stat("Total", w.total, prominent: true)
                    stat("Body text", w.text)
                    stat("Headings", w.headers)
                    stat("Captions", w.captions)
                }
                Text("\(w.headerCount) headings · \(w.floats) figures/tables · \(w.inlineMath) inline and \(w.displayMath) displayed equations")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if !w.sections.isEmpty {
                    List(w.sections) { s in
                        HStack {
                            Text(s.kind.isEmpty ? s.title : "\(s.kind): \(s.title)").lineLimit(1)
                            Spacer()
                            Text("\(s.words)").monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    .frame(minHeight: 180)
                }
                if w.total == 0 && !w.raw.isEmpty {
                    ScrollView { Text(w.raw).font(.system(.caption, design: .monospaced)).textSelection(.enabled) }
                        .frame(maxHeight: 140)
                }
            } else {
                ProgressView("Counting…").frame(maxWidth: .infinity, minHeight: 120)
            }
            HStack {
                Toggle("Include bibliography", isOn: $includeBib)
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            Text("Counted with texcount (from MacTeX), following \\input and \\include files. Maths and commands are not counted as words.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 520, height: 520)
        .onAppear { project.updateWordCount(includeBibliography: includeBib) }
        .onChange(of: includeBib) { v in project.updateWordCount(includeBibliography: v) }
    }

    private func stat(_ label: String, _ n: Int, prominent: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(n.formatted()).font(prominent ? .title.weight(.semibold) : .title3).monospacedDigit()
        }
    }
}

// MARK: - Find and replace in project

struct FindReplaceView: View {
    @EnvironmentObject var project: Project
    @Environment(\.dismiss) private var dismiss
    @ViewState private var query = ""
    @ViewState private var replacement = ""
    @ViewState private var useRegex = false
    @ViewState private var caseSensitive = false
    @ViewState private var wholeWord = false
    @ViewState private var allTextFiles = false
    @ViewState private var results: [ProjectMatch] = []
    @ViewState private var info = ""
    @ViewState private var confirmReplace = false

    private var regex: NSRegularExpression? {
        Project.searchRegex(query, regex: useRegex, caseSensitive: caseSensitive, wholeWord: wholeWord)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Find", text: $query).textFieldStyle(.roundedBorder).onSubmit { search() }
                Button("Find All") { search() }.keyboardShortcut(.defaultAction)
            }
            HStack {
                TextField("Replace with", text: $replacement).textFieldStyle(.roundedBorder)
                Button("Replace All…") { confirmReplace = true }
                    .disabled(results.isEmpty)
            }
            HStack(spacing: 16) {
                Toggle("Regular expression", isOn: $useRegex)
                Toggle("Match case", isOn: $caseSensitive)
                Toggle("Whole words", isOn: $wholeWord)
                Toggle("Include .bib, .sty and other text files", isOn: $allTextFiles)
            }
            .toggleStyle(.checkbox)
            .font(.callout)
            if !query.isEmpty && regex == nil {
                Text("That regular expression isn't valid.").font(.caption).foregroundStyle(.red)
            }
            Text(info).font(.caption).foregroundStyle(.secondary)
            List {
                ForEach(groupedFiles, id: \.self) { file in
                    Section(file.lastPathComponent) {
                        ForEach(results.filter { $0.file == file }) { m in
                            Button {
                                project.open(m.file, selecting: m.range)
                            } label: {
                                HStack(alignment: .firstTextBaseline) {
                                    Text("\(m.line)").font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 36, alignment: .trailing)
                                    Text(m.preview).font(.system(.callout, design: .monospaced)).lineLimit(1)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            HStack {
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(width: 760, height: 560)
        .alert("Replace \(results.count) match\(results.count == 1 ? "" : "es") in \(groupedFiles.count) file\(groupedFiles.count == 1 ? "" : "s")?",
               isPresented: $confirmReplace) {
            Button("Replace All", role: .destructive) { replaceAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Changes to the open file can be undone with ⌘Z. Other files are saved straight away.")
        }
    }

    private var groupedFiles: [URL] {
        var seen = Set<URL>()
        return results.map(\.file).filter { seen.insert($0).inserted }
    }

    private func search() {
        guard let rx = regex else { results = []; info = ""; return }
        results = project.search(rx, includeAll: allTextFiles)
        info = results.isEmpty ? "No matches." : "\(results.count) match\(results.count == 1 ? "" : "es") in \(groupedFiles.count) file\(groupedFiles.count == 1 ? "" : "s")"
    }

    private func replaceAll() {
        guard let rx = regex else { return }
        let n = project.replaceAll(rx, with: replacement, regex: useRegex, includeAll: allTextFiles)
        info = "Replaced \(n) match\(n == 1 ? "" : "es")."
        results = []
    }
}

// MARK: - Table editor

struct TableEditorView: View {
    @EnvironmentObject var project: Project
    @Environment(\.dismiss) private var dismiss
    @ViewState private var cells: [[String]] = Array(repeating: Array(repeating: "", count: 3), count: 3)
    @ViewState private var aligns: [String] = ["l", "c", "c"]
    @ViewState private var style = "booktabs"
    @ViewState private var headerRow = true
    @ViewState private var wrapInTable = true
    @ViewState private var caption = ""
    @ViewState private var label = ""
    @ViewState private var editingRange: NSRange? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(editingRange == nil ? "Insert Table" : "Edit Table").font(.title2.weight(.semibold))
                Spacer()
                Button { addRow() } label: { Label("Row", systemImage: "plus") }
                Button { removeRow() } label: { Label("Row", systemImage: "minus") }.disabled(cells.count <= 1)
                Button { addColumn() } label: { Label("Column", systemImage: "plus") }
                Button { removeColumn() } label: { Label("Column", systemImage: "minus") }.disabled(aligns.count <= 1)
            }
            .controlSize(.small)

            ScrollView([.horizontal, .vertical]) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        ForEach(aligns.indices, id: \.self) { c in
                            Picker("", selection: $aligns[c]) {
                                Text("Left").tag("l")
                                Text("Centre").tag("c")
                                Text("Right").tag("r")
                            }
                            .labelsHidden()
                            .frame(width: 130)
                        }
                    }
                    ForEach(cells.indices, id: \.self) { r in
                        HStack(spacing: 4) {
                            ForEach(cells[r].indices, id: \.self) { c in
                                TextField("", text: $cells[r][c])
                                    .textFieldStyle(.roundedBorder)
                                    .font(r == 0 && headerRow ? .body.weight(.semibold) : .body)
                                    .frame(width: 130)
                            }
                        }
                    }
                }
                .padding(4)
            }
            .frame(minHeight: 160)

            HStack(spacing: 16) {
                Picker("Rules", selection: $style) {
                    Text("booktabs").tag("booktabs")
                    Text("Grid lines").tag("lines")
                    Text("None").tag("plain")
                }
                .frame(width: 220)
                Toggle("First row is a header", isOn: $headerRow)
                if editingRange == nil { Toggle("Wrap in table float", isOn: $wrapInTable) }
            }
            if wrapInTable && editingRange == nil {
                HStack {
                    TextField("Caption", text: $caption).textFieldStyle(.roundedBorder)
                    TextField("Label (e.g. tab:results)", text: $label).textFieldStyle(.roundedBorder).frame(width: 200)
                }
            }
            Text("LaTeX").font(.caption).foregroundStyle(.secondary)
            ScrollView {
                Text(code)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
            }
            .frame(height: 130)
            .background(Color(nsColor: .textBackgroundColor))
            HStack {
                if style == "booktabs" {
                    Text("\\usepackage{booktabs} is added to the preamble if it's missing.").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(editingRange == nil ? "Insert" : "Update") {
                    if style == "booktabs" { project.ensurePackage("booktabs") }
                    // Re-locate the table in case adding the package shifted the text.
                    let range = editingRange == nil ? nil : project.tabularAtCursor()?.range
                    project.insertOrReplace(code, replacing: range)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 720, height: 600)
        .onAppear {
            if let t = project.tabularAtCursor() {
                cells = t.cells
                aligns = t.alignments
                editingRange = t.range
                wrapInTable = false
            }
        }
    }

    private var code: String {
        let lines = style == "lines"
        let spec = lines ? "|" + aligns.joined(separator: "|") + "|" : aligns.joined()
        var rows: [String] = []
        let indent = wrapInTable && editingRange == nil ? "    " : "  "
        let outer = wrapInTable && editingRange == nil ? "  " : ""
        if style == "booktabs" { rows.append(indent + "\\toprule") }
        if lines { rows.append(indent + "\\hline") }
        for (i, row) in cells.enumerated() {
            rows.append(indent + row.joined(separator: " & ") + " \\\\")
            if lines { rows.append(indent + "\\hline") }
            if i == 0 && headerRow && style == "booktabs" && cells.count > 1 { rows.append(indent + "\\midrule") }
        }
        if style == "booktabs" { rows.append(indent + "\\bottomrule") }
        let tabular = outer + "\\begin{tabular}{\(spec)}\n" + rows.joined(separator: "\n") + "\n" + outer + "\\end{tabular}"
        guard wrapInTable && editingRange == nil else { return tabular }
        var out = "\\begin{table}[htbp]\n  \\centering\n"
        if !caption.isEmpty { out += "  \\caption{\(caption)}\n" }
        if !label.isEmpty { out += "  \\label{\(label)}\n" }
        return out + tabular + "\n\\end{table}"
    }

    private func addRow() { cells.append(Array(repeating: "", count: aligns.count)) }
    private func removeRow() { if cells.count > 1 { cells.removeLast() } }
    private func addColumn() {
        aligns.append("c")
        cells = cells.map { $0 + [""] }
    }
    private func removeColumn() {
        guard aligns.count > 1 else { return }
        aligns.removeLast()
        cells = cells.map { Array($0.dropLast()) }
    }
}

// MARK: - Templates and new projects

struct ProjectTemplate: Identifiable {
    let id: String
    let name: String
    let detail: String
    let symbol: String
    let main: String
    let files: [String: String]
}

enum Templates {
    static let bib = """
    @article{example2024,
      author  = {Surname, Firstname and Other, Author},
      title   = {An Example Reference},
      journal = {Journal of Examples},
      year    = {2024},
      volume  = {1},
      pages   = {1--10}
    }

    """

    static let all: [ProjectTemplate] = [
        ProjectTemplate(id: "article", name: "Article", detail: "Paper or report with sections and a bibliography",
                        symbol: "doc.text", main: "main.tex", files: [
            "main.tex": """
            \\documentclass[11pt,a4paper]{article}
            \\usepackage[T1]{fontenc}
            \\usepackage[utf8]{inputenc}
            \\usepackage{lmodern}
            \\usepackage[margin=2.5cm]{geometry}
            \\usepackage{amsmath,amssymb}
            \\usepackage{graphicx}
            \\usepackage{booktabs}
            \\usepackage[numbers]{natbib}
            \\usepackage[hidelinks]{hyperref}

            \\title{Title}
            \\author{Author}
            \\date{\\today}

            \\begin{document}
            \\maketitle

            \\begin{abstract}
            Abstract.
            \\end{abstract}

            \\section{Introduction}
            Text \\citep{example2024}.

            \\bibliographystyle{plainnat}
            \\bibliography{references}
            \\end{document}

            """,
            "references.bib": bib,
        ]),
        ProjectTemplate(id: "thesis", name: "Thesis", detail: "Report class with one file per chapter",
                        symbol: "books.vertical", main: "main.tex", files: [
            "main.tex": """
            \\documentclass[12pt,a4paper,oneside]{report}
            \\usepackage[T1]{fontenc}
            \\usepackage[utf8]{inputenc}
            \\usepackage{lmodern}
            \\usepackage[margin=2.5cm]{geometry}
            \\usepackage{setspace}
            \\onehalfspacing
            \\usepackage{amsmath,amssymb}
            \\usepackage{graphicx}
            \\graphicspath{{figures/}}
            \\usepackage{booktabs}
            \\usepackage[style=authoryear,backend=biber]{biblatex}
            \\addbibresource{references.bib}
            \\usepackage[hidelinks]{hyperref}

            \\title{Thesis Title}
            \\author{Author}
            \\date{\\today}

            \\begin{document}
            \\maketitle
            \\begin{abstract}
            Abstract.
            \\end{abstract}
            \\tableofcontents

            \\include{chapters/introduction}
            \\include{chapters/methods}
            \\include{chapters/results}
            \\include{chapters/discussion}

            \\printbibliography
            \\appendix
            \\end{document}

            """,
            "chapters/introduction.tex": "\\chapter{Introduction}\n\\label{ch:introduction}\n\nText \\autocite{example2024}.\n",
            "chapters/methods.tex": "\\chapter{Methods}\n\\label{ch:methods}\n\n",
            "chapters/results.tex": "\\chapter{Results}\n\\label{ch:results}\n\n",
            "chapters/discussion.tex": "\\chapter{Discussion}\n\\label{ch:discussion}\n\n",
            "references.bib": bib,
        ]),
        ProjectTemplate(id: "beamer", name: "Talk (Beamer)", detail: "Slides with title page and sections",
                        symbol: "play.rectangle", main: "main.tex", files: [
            "main.tex": """
            \\documentclass[aspectratio=169]{beamer}
            \\usetheme{default}
            \\usecolortheme{default}
            \\setbeamertemplate{navigation symbols}{}
            \\usepackage{amsmath}
            \\usepackage{graphicx}
            \\usepackage{booktabs}

            \\title{Talk Title}
            \\author{Author}
            \\institute{Institution}
            \\date{\\today}

            \\begin{document}

            \\begin{frame}
              \\titlepage
            \\end{frame}

            \\section{Motivation}
            \\begin{frame}{Motivation}
              \\begin{itemize}
                \\item First point
                \\item Second point
              \\end{itemize}
            \\end{frame}

            \\end{document}

            """,
        ]),
        ProjectTemplate(id: "letter", name: "Letter", detail: "Formal letter with address and signature",
                        symbol: "envelope", main: "main.tex", files: [
            "main.tex": """
            \\documentclass[11pt,a4paper]{letter}
            \\usepackage[T1]{fontenc}
            \\usepackage[utf8]{inputenc}
            \\usepackage{lmodern}
            \\usepackage[margin=2.5cm]{geometry}

            \\signature{Your Name}
            \\address{Your Address \\\\ City \\\\ Postcode}

            \\begin{document}
            \\begin{letter}{Recipient \\\\ Their Address \\\\ City}
            \\opening{Dear Recipient,}

            Body of the letter.

            \\closing{Yours sincerely,}
            \\end{letter}
            \\end{document}

            """,
        ]),
        ProjectTemplate(id: "empty", name: "Empty", detail: "Minimal document", symbol: "doc", main: "main.tex", files: [
            "main.tex": "\\documentclass{article}\n\\begin{document}\n\n\\end{document}\n",
        ]),
    ]
}

struct NewProjectView: View {
    @EnvironmentObject var project: Project
    @Environment(\.dismiss) private var dismiss
    @ViewState private var mode = "template"
    @ViewState private var templateID = "article"
    @ViewState private var name = "New Project"
    @ViewState private var parent = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents")
    @ViewState private var initGit = true
    @ViewState private var overleafLink = ""
    @ViewState private var token = ""
    @ViewState private var working = false
    @ViewState private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("", selection: $mode) {
                Text("From Template").tag("template")
                Text("Clone from Overleaf").tag("overleaf")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 320)

            if mode == "template" {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    ForEach(Templates.all) { t in
                        VStack(alignment: .leading, spacing: 4) {
                            Image(systemName: t.symbol).font(.title2)
                            Text(t.name).font(.headline)
                            Text(t.detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, minHeight: 100, alignment: .topLeading)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(templateID == t.id ? Color.accentColor : Color.secondary.opacity(0.25),
                                                                         lineWidth: templateID == t.id ? 2 : 1))
                        .contentShape(Rectangle())
                        .onTapGesture { templateID = t.id }
                    }
                }
                Toggle("Initialise a Git repository", isOn: $initGit)
            } else {
                TextField("Overleaf project link (e.g. https://www.overleaf.com/project/…)", text: $overleafLink)
                    .textFieldStyle(.roundedBorder)
                SecureField("Overleaf Git token (Account Settings → Git integration)", text: $token)
                    .textFieldStyle(.roundedBorder)
                Text("Overleaf's Git integration is a premium feature. The token is handed to Git's credential helper (the macOS Keychain); TeXDesk doesn't store it. Leave it blank if it's already saved.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()
            HStack {
                Text("Folder name")
                TextField("", text: $name).textFieldStyle(.roundedBorder).frame(width: 220)
            }
            HStack {
                Text("Location")
                Text(parent.path).lineLimit(1).truncationMode(.head).foregroundStyle(.secondary)
                Button("Choose…") {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    panel.directoryURL = parent
                    if panel.runModal() == .OK, let u = panel.url { parent = u }
                }
            }
            if !message.isEmpty {
                ScrollView { Text(message).font(.caption).foregroundStyle(.red).textSelection(.enabled) }.frame(maxHeight: 80)
            }
            HStack {
                if working { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(mode == "template" ? "Create" : "Clone") { create() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(working || name.trimmingCharacters(in: .whitespaces).isEmpty || (mode == "overleaf" && overleafLink.isEmpty))
            }
        }
        .padding(20)
        .frame(width: 620)
    }

    private func create() {
        let folderName = name.trimmingCharacters(in: .whitespaces)
        if mode == "template" {
            guard let t = Templates.all.first(where: { $0.id == templateID }) else { return }
            project.createProject(from: t, name: folderName, in: parent, initGit: initGit)
            if project.alertMessage == nil { dismiss() }
        } else {
            working = true
            message = ""
            project.cloneOverleaf(link: overleafLink, token: token, name: folderName, in: parent) { err in
                working = false
                if let e = err { message = e } else { dismiss() }
            }
        }
    }
}
