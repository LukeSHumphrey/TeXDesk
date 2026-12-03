import SwiftUI

struct BibStyle: Identifiable, Hashable {
    enum Kind: String { case bibtex, biblatex }
    let name: String
    let url: URL
    let kind: Kind
    var id: String { kind.rawValue + ":" + name }
}

/// Finds every .bst (BibTeX) and .bbx (biblatex) style installed in the TeX distribution or project.
final class BibStyleLibrary: ObservableObject {
    static let shared = BibStyleLibrary()

    @Published var bst: [BibStyle] = []
    @Published var bbx: [BibStyle] = []
    @Published var loading = false
    private var loadedRoot: URL??

    static let commonBst = ["plain", "unsrt", "abbrv", "alpha", "plainnat", "unsrtnat", "abbrvnat", "apalike",
                            "apacite", "IEEEtran", "ieeetr", "acm", "siam", "naturemag", "vancouver", "agsm",
                            "chicago", "elsarticle-num", "elsarticle-harv", "achemso", "rsc"]
    static let commonBbx = ["numeric", "numeric-comp", "authoryear", "authoryear-comp", "alphabetic", "authortitle",
                            "verbose", "apa", "ieee", "nature", "science", "vancouver", "chem-acs", "phys", "mla",
                            "chicago-authordate", "oxyear"]

    func loadIfNeeded(projectRoot: URL?) {
        if loading { return }
        if let r = loadedRoot, r == projectRoot { return }
        loading = true
        DispatchQueue.global(qos: .userInitiated).async {
            var bstFound: [String: URL] = [:]
            var bbxFound: [String: URL] = [:]
            let fm = FileManager.default
            var searchDirs: [URL] = []
            for tree in TeX.texmfTrees() {
                searchDirs.append(tree.appendingPathComponent("bibtex/bst"))
                searchDirs.append(tree.appendingPathComponent("tex/latex"))
            }
            if let root = projectRoot { searchDirs.insert(root, at: 0) }
            for dir in searchDirs {
                guard let e = fm.enumerator(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
                for case let url as URL in e {
                    let name = url.deletingPathExtension().lastPathComponent
                    switch url.pathExtension {
                    case "bst": if bstFound[name] == nil { bstFound[name] = url }
                    case "bbx": if bbxFound[name] == nil, name != "standard" { bbxFound[name] = url }
                    default: break
                    }
                }
            }
            let bstList = bstFound.map { BibStyle(name: $0.key, url: $0.value, kind: .bibtex) }
                .sorted { $0.name.lowercased() < $1.name.lowercased() }
            let bbxList = bbxFound.map { BibStyle(name: $0.key, url: $0.value, kind: .biblatex) }
                .sorted { $0.name.lowercased() < $1.name.lowercased() }
            DispatchQueue.main.async {
                self.bst = bstList
                self.bbx = bbxList
                self.loading = false
                self.loadedRoot = .some(projectRoot)
            }
        }
    }
}

/// Renders a small PDF showing how a style formats in-text citations and the reference list.
enum BibPreview {
    static let sampleBib = #"""
    @article{hochreiter1997,
      author  = {Hochreiter, Sepp and Schmidhuber, J{\"u}rgen},
      title   = {Long Short-Term Memory},
      journal = {Neural Computation},
      volume  = {9},
      number  = {8},
      pages   = {1735--1780},
      year    = {1997},
      doi     = {10.1162/neco.1997.9.8.1735}
    }
    @inproceedings{vaswani2017,
      author    = {Vaswani, Ashish and Shazeer, Noam and Parmar, Niki and Uszkoreit, Jakob and Jones, Llion and Gomez, Aidan N. and Kaiser, {\L}ukasz and Polosukhin, Illia},
      title     = {Attention Is All You Need},
      booktitle = {Advances in Neural Information Processing Systems},
      volume    = {30},
      year      = {2017}
    }
    @book{goodfellow2016,
      author    = {Goodfellow, Ian and Bengio, Yoshua and Courville, Aaron},
      title     = {Deep Learning},
      publisher = {MIT Press},
      address   = {Cambridge, MA},
      year      = {2016}
    }
    @inproceedings{kipf2017,
      author    = {Kipf, Thomas N. and Welling, Max},
      title     = {Semi-Supervised Classification with Graph Convolutional Networks},
      booktitle = {International Conference on Learning Representations},
      year      = {2017}
    }
    @misc{fey2019,
      author        = {Fey, Matthias and Lenssen, Jan Eric},
      title         = {Fast Graph Representation Learning with {PyTorch Geometric}},
      year          = {2019},
      eprint        = {1903.02428},
      archivePrefix = {arXiv},
      howpublished  = {arXiv:1903.02428}
    }
    """#

    /// Keeps @string definitions plus a varied handful of entries.
    static func trim(_ bib: String, maxEntries: Int = 5) -> (text: String, keys: [String]) {
        guard let rx = try? NSRegularExpression(pattern: #"(?m)^[ \t]*@([A-Za-z]+)\s*[{(]\s*([^,\s]*)"#) else { return ("", []) }
        let ns = bib as NSString
        let matches = rx.matches(in: bib, range: NSRange(location: 0, length: ns.length))
        var strings = ""
        var entries: [(type: String, key: String, text: String)] = []
        for (i, m) in matches.enumerated() {
            let end = i + 1 < matches.count ? matches[i + 1].range.location : ns.length
            let chunk = ns.substring(with: NSRange(location: m.range.location, length: end - m.range.location))
            let type = ns.substring(with: m.range(at: 1)).lowercased()
            let key = ns.substring(with: m.range(at: 2))
            switch type {
            case "string", "preamble": strings += chunk + "\n"
            case "comment": continue
            default: if !key.isEmpty { entries.append((type, key, chunk)) }
            }
        }
        var chosen: [Int] = []
        var perType: [String: Int] = [:]
        for (i, e) in entries.enumerated() where chosen.count < maxEntries && perType[e.type, default: 0] < 2 {
            chosen.append(i)
            perType[e.type, default: 0] += 1
        }
        for i in entries.indices where chosen.count < maxEntries && !chosen.contains(i) { chosen.append(i) }
        let text = strings + chosen.map { entries[$0].text }.joined(separator: "\n")
        return (text, chosen.map { entries[$0].key })
    }

    static func render(style: BibStyle, projectBib: String?) -> (pdf: URL?, error: String?) {
        var trimmed = trim(projectBib ?? sampleBib)
        if trimmed.keys.isEmpty { trimmed = trim(sampleBib) }
        let bib = trimmed.text
        let keys = trimmed.keys
        guard !keys.isEmpty else { return (nil, "No bibliography entries to preview.") }
        let fm = FileManager.default
        let hash = String(UInt(bitPattern: bib.hashValue), radix: 36)
        let safeName = style.name.replacingOccurrences(of: #"[^A-Za-z0-9_-]"#, with: "_", options: .regularExpression)
        let dir = fm.temporaryDirectory.appendingPathComponent("TeXDeskBibPreview/\(style.kind.rawValue)-\(safeName)-\(hash)")
        let pdf = dir.appendingPathComponent("preview.pdf")
        if fm.fileExists(atPath: pdf.path) { return (pdf, nil) }
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try bib.write(to: dir.appendingPathComponent("refs.bib"), atomically: true, encoding: .utf8)
        } catch {
            return (nil, error.localizedDescription)
        }
        let k1 = keys[0]
        let k2 = keys.count > 1 ? keys[1] : keys[0]
        let latex = ["-interaction=nonstopmode", "-halt-on-error", "preview.tex"]
        var log = ""

        switch style.kind {
        case .bibtex:
            let localCopy = dir.appendingPathComponent(style.url.lastPathComponent)
            if !fm.fileExists(atPath: localCopy.path) { try? fm.copyItem(at: style.url, to: localCopy) }
            let companion = TeX.findFile(style.name + ".sty") != nil ? style.name : nil
            let attempts = [bibtexDocument(style: style.name, k1: k1, k2: k2, natbib: companion == nil, package: companion),
                            bibtexDocument(style: style.name, k1: k1, k2: k2, natbib: false, package: companion)]
            for doc in attempts {
                for ext in ["aux", "bbl", "blg", "pdf"] { try? fm.removeItem(at: dir.appendingPathComponent("preview." + ext)) }
                try? doc.write(to: dir.appendingPathComponent("preview.tex"), atomically: true, encoding: .utf8)
                _ = TeX.run("pdflatex", latex, cwd: dir)
                let b = TeX.run("bibtex", ["preview"], cwd: dir)
                _ = TeX.run("pdflatex", latex, cwd: dir)
                let last = TeX.run("pdflatex", latex, cwd: dir)
                log = "BibTeX:\n" + b.output + "\nLaTeX:\n" + String(last.output.suffix(2500))
                if last.status == 0, fm.fileExists(atPath: pdf.path) { return (pdf, nil) }
            }
        case .biblatex:
            for ext in ["aux", "bbl", "bcf", "blg", "pdf"] { try? fm.removeItem(at: dir.appendingPathComponent("preview." + ext)) }
            try? biblatexDocument(style: style.name, k1: k1, k2: k2)
                .write(to: dir.appendingPathComponent("preview.tex"), atomically: true, encoding: .utf8)
            _ = TeX.run("pdflatex", latex, cwd: dir)
            let b = TeX.run("biber", ["preview"], cwd: dir)
            _ = TeX.run("pdflatex", latex, cwd: dir)
            let last = TeX.run("pdflatex", latex, cwd: dir)
            log = "Biber:\n" + String(b.output.suffix(1500)) + "\nLaTeX:\n" + String(last.output.suffix(2500))
            if last.status == 0, fm.fileExists(atPath: pdf.path) { return (pdf, nil) }
        }
        try? fm.removeItem(at: pdf)   // don't cache a failed render
        return (nil, "This style couldn't be rendered in a generic test document. It may need extra packages or a specific document class.\n\n" + log)
    }

    private static func bibtexDocument(style: String, k1: String, k2: String, natbib: Bool, package: String?) -> String {
        let cites = natbib ? "\\citet{\(k1)} \\qquad \\citep{\(k2)}" : "\\cite{\(k1)} \\qquad \\cite{\(k2)}"
        return """
        \\documentclass[11pt]{article}
        \\usepackage[T1]{fontenc}
        \\usepackage[utf8]{inputenc}
        \\usepackage{lmodern}
        \\usepackage[paperwidth=15cm,paperheight=24cm,margin=1cm]{geometry}
        \(natbib ? "\\usepackage{natbib}" : "")
        \(package.map { "\\usepackage{\($0)}" } ?? "")
        \\usepackage{url}
        \\usepackage[hidelinks]{hyperref}
        \\providecommand{\\doi}[1]{\\url{https://doi.org/#1}}
        \\pagestyle{empty}
        \\begin{document}
        \\noindent{\\small\\sffamily In-text citations}\\par\\smallskip
        \\noindent \(cites)
        \\nocite{*}
        \\bibliographystyle{\(style)}
        \\bibliography{refs}
        \\end{document}
        """
    }

    private static func biblatexDocument(style: String, k1: String, k2: String) -> String {
        """
        \\documentclass[11pt]{article}
        \\usepackage[T1]{fontenc}
        \\usepackage[utf8]{inputenc}
        \\usepackage{lmodern}
        \\usepackage[british]{babel}
        \\usepackage{csquotes}
        \\usepackage[paperwidth=15cm,paperheight=24cm,margin=1cm]{geometry}
        \\usepackage[style=\(style),backend=biber]{biblatex}
        \\addbibresource{refs.bib}
        \\usepackage[hidelinks]{hyperref}
        \\pagestyle{empty}
        \\begin{document}
        \\noindent{\\small\\sffamily In-text citations}\\par\\smallskip
        \\noindent \\textcite{\(k1)} \\qquad \\parencite{\(k2)}
        \\nocite{*}
        \\printbibliography
        \\end{document}
        """
    }
}

// MARK: - Picker UI

struct BibStylePicker: View {
    @EnvironmentObject var project: Project
    @ObservedObject var library = BibStyleLibrary.shared
    @Environment(\.dismiss) private var dismiss

    @ViewState private var kind: BibStyle.Kind = .bibtex
    @ViewState private var search = ""
    @ViewState private var selected: BibStyle? = nil
    @ViewState private var previewURL: URL? = nil
    @ViewState private var previewError: String? = nil
    @ViewState private var rendering = false
    @ViewState private var useSample = false
    @ViewState private var renderID = UUID()
    @ViewState private var hasProjectBib = false

    private var all: [BibStyle] { kind == .bibtex ? library.bst : library.bbx }
    private var common: [BibStyle] {
        let names = kind == .bibtex ? BibStyleLibrary.commonBst : BibStyleLibrary.commonBbx
        return names.compactMap { n in all.first { $0.name == n } }
    }
    private var filtered: [BibStyle] {
        search.isEmpty ? all : all.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("", selection: $kind) {
                    Text("BibTeX (.bst)").tag(BibStyle.Kind.bibtex)
                    Text("biblatex").tag(BibStyle.Kind.biblatex)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 240)
                if let current = project.currentBibStyle() {
                    Text("Document currently uses **\(current)**").foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("Preview with sample references", isOn: $useSample)
                    .disabled(!hasProjectBib)
                    .help(hasProjectBib ? "Off: preview uses entries from your own .bib file" : "No .bib file found in this project")
            }
            .padding(12)
            Divider()
            HSplitView {
                VStack(spacing: 6) {
                    TextField("Search \(all.count) styles", text: $search)
                        .textFieldStyle(.roundedBorder)
                        .padding([.horizontal, .top], 8)
                    if library.loading {
                        ProgressView("Finding installed styles…").frame(maxHeight: .infinity)
                    } else {
                        List(selection: $selected) {
                            if search.isEmpty && !common.isEmpty {
                                Section("Common") {
                                    ForEach(common) { style in Text(style.name).tag(style) }
                                }
                            }
                            Section(search.isEmpty ? "All installed" : "Matches") {
                                ForEach(filtered) { style in Text(style.name).tag(style) }
                            }
                        }
                    }
                }
                .frame(minWidth: 220, idealWidth: 250, maxWidth: 320)

                ZStack {
                    if let url = previewURL {
                        SimplePDFView(url: url)
                    } else if let err = previewError {
                        ScrollView {
                            Text(err)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding()
                        }
                    } else if !rendering {
                        Text("Select a style to see how your citations and reference list will look.")
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding()
                    }
                    if rendering {
                        ProgressView("Rendering preview…")
                            .padding()
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                .frame(minWidth: 400, maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            HStack {
                if let s = selected {
                    Text(s.url.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Use \(selected?.name ?? "Style")") {
                    if let s = selected { project.applyBibStyle(s) }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selected == nil)
            }
            .padding(12)
        }
        .frame(width: 900, height: 620)
        .onAppear {
            kind = project.usesBiblatex() ? .biblatex : .bibtex
            hasProjectBib = project.projectBibText() != nil
            useSample = !hasProjectBib
            library.loadIfNeeded(projectRoot: project.root)
        }
        .onChange(of: kind) { _ in
            selected = nil
            previewURL = nil
            previewError = nil
        }
        .onChange(of: selected) { _ in render() }
        .onChange(of: useSample) { _ in render() }
    }

    private func render() {
        guard let style = selected else { return }
        let id = UUID()
        renderID = id
        rendering = true
        previewError = nil
        let bib = useSample ? nil : project.projectBibText()
        DispatchQueue.global(qos: .userInitiated).async {
            let result = BibPreview.render(style: style, projectBib: bib)
            DispatchQueue.main.async {
                guard renderID == id else { return }
                rendering = false
                previewURL = result.pdf
                previewError = result.error
            }
        }
    }
}
