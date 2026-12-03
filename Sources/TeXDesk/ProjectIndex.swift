import Foundation

// MARK: - Bibliography entries

struct BibEntry: Identifiable, Hashable {
    let key: String
    let type: String
    let fields: [String: String]
    let file: URL
    let line: Int
    var id: String { key }

    var title: String { BibText.clean(fields["title"] ?? "") }
    var year: String {
        if let y = fields["year"], !y.isEmpty { return BibText.clean(y) }
        return String((fields["date"] ?? "").prefix(4))
    }
    var venue: String {
        BibText.clean(fields["journal"] ?? fields["journaltitle"] ?? fields["booktitle"]
                      ?? fields["publisher"] ?? fields["howpublished"] ?? fields["school"] ?? "")
    }
    var authorList: [String] {
        let raw = fields["author"] ?? fields["editor"] ?? ""
        return raw.components(separatedBy: " and ")
            .map { BibText.clean($0) }
            .filter { !$0.isEmpty }
    }
    /// "Hochreiter & Schmidhuber" / "Vaswani et al."
    var shortAuthors: String {
        let last = authorList.map { name -> String in
            if let comma = name.firstIndex(of: ",") { return String(name[..<comma]) }
            return name.split(separator: " ").last.map(String.init) ?? name
        }
        switch last.count {
        case 0: return ""
        case 1: return last[0]
        case 2: return last[0] + " & " + last[1]
        default: return last[0] + " et al."
        }
    }
    /// "Sepp Hochreiter, Jürgen Schmidhuber"
    var fullAuthors: String {
        let names = authorList.map { name -> String in
            let parts = name.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            return parts.count == 2 ? parts[1] + " " + parts[0] : name
        }
        if names.count > 6 { return names.prefix(6).joined(separator: ", ") + ", et al." }
        return names.joined(separator: ", ")
    }
}

enum BibText {
    private static let accents: [(String, String)] = [
        ("\\\"a", "ä"), ("\\\"o", "ö"), ("\\\"u", "ü"), ("\\\"A", "Ä"), ("\\\"O", "Ö"), ("\\\"U", "Ü"),
        ("\\'e", "é"), ("\\'a", "á"), ("\\'i", "í"), ("\\'o", "ó"), ("\\'u", "ú"), ("\\'E", "É"),
        ("\\`e", "è"), ("\\`a", "à"), ("\\^e", "ê"), ("\\^o", "ô"), ("\\~n", "ñ"), ("\\c{c}", "ç"), ("\\c c", "ç"),
        ("\\ss", "ß"), ("\\o", "ø"), ("\\O", "Ø"), ("\\aa", "å"), ("\\AA", "Å"), ("\\L", "Ł"), ("\\l", "ł"),
        ("\\&", "&"), ("\\%", "%"), ("\\_", "_"), ("--", "–"), ("~", " "),
    ]

    static func clean(_ s: String) -> String {
        var out = s
        for (from, to) in accents { out = out.replacingOccurrences(of: from, with: to) }
        out = out.replacingOccurrences(of: #"\\(?:textit|textbf|emph|textsc|mathrm|text)\b"#, with: "", options: .regularExpression)
        out = out.replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: "")
        out = out.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// A forgiving .bib parser (works on bytes so large Zotero exports stay fast).
enum BibParser {
    static func parse(_ text: String, file: URL) -> [BibEntry] {
        let b = Array(text.utf8)
        let n = b.count
        var i = 0
        var line = 1
        var entries: [BibEntry] = []

        func isSpace(_ c: UInt8) -> Bool { c == 32 || c == 9 || c == 10 || c == 13 }
        func isName(_ c: UInt8) -> Bool {
            (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95 || c == 45 || c == 58 || c == 46 || c == 43 || c == 47
        }
        func string(_ from: Int, _ to: Int) -> String {
            guard from < to else { return "" }
            return String(decoding: b[from..<to], as: UTF8.self)
        }
        func skipSpace() {
            while i < n, isSpace(b[i]) { if b[i] == 10 { line += 1 }; i += 1 }
        }
        /// Reads a balanced {...} group starting at b[i] == '{'; returns inner text.
        func readBraced() -> String {
            var depth = 0
            let start = i + 1
            while i < n {
                let c = b[i]
                if c == 10 { line += 1 }
                if c == 123 { depth += 1 }
                else if c == 125 { depth -= 1; if depth == 0 { let s = string(start, i); i += 1; return s } }
                i += 1
            }
            return string(start, n)
        }
        func readQuoted() -> String {
            var depth = 0
            i += 1
            let start = i
            while i < n {
                let c = b[i]
                if c == 10 { line += 1 }
                if c == 123 { depth += 1 } else if c == 125 { depth -= 1 }
                else if c == 34 && depth == 0 { let s = string(start, i); i += 1; return s }
                i += 1
            }
            return string(start, n)
        }

        while i < n {
            if b[i] == 10 { line += 1 }
            guard b[i] == 64 else { i += 1; continue }   // '@'
            let entryLine = line
            i += 1
            let typeStart = i
            while i < n, isName(b[i]) { i += 1 }
            let type = string(typeStart, i).lowercased()
            skipSpace()
            guard i < n, b[i] == 123 || b[i] == 40 else { continue }
            let close: UInt8 = b[i] == 123 ? 125 : 41
            if type == "comment" || type == "preamble" || type == "string" {
                if b[i] == 123 { _ = readBraced() } else { i += 1 }
                continue
            }
            i += 1
            skipSpace()
            let keyStart = i
            while i < n, b[i] != 44, b[i] != close, !isSpace(b[i]) { i += 1 }
            let key = string(keyStart, i)
            var fields: [String: String] = [:]
            // fields
            while i < n {
                skipSpace()
                guard i < n else { break }
                if b[i] == 44 { i += 1; continue }
                if b[i] == close { i += 1; break }
                if b[i] == 64 { break }   // malformed: next entry starts
                let nameStart = i
                while i < n, isName(b[i]) { i += 1 }
                let name = string(nameStart, i).lowercased()
                skipSpace()
                guard i < n, b[i] == 61, !name.isEmpty else {
                    // not a field; skip a character to avoid looping forever
                    if i < n { i += 1 }
                    continue
                }
                i += 1
                var value = ""
                while i < n {
                    skipSpace()
                    guard i < n else { break }
                    if b[i] == 123 { value += readBraced() }
                    else if b[i] == 34 { value += readQuoted() }
                    else {
                        let s = i
                        while i < n, b[i] != 44, b[i] != close, b[i] != 35, !isSpace(b[i]) { i += 1 }
                        value += string(s, i)
                    }
                    skipSpace()
                    if i < n, b[i] == 35 { i += 1; continue }   // '#' concatenation
                    break
                }
                fields[name] = value
            }
            if !key.isEmpty {
                entries.append(BibEntry(key: key, type: type, fields: fields, file: file, line: entryLine))
            }
        }
        return entries
    }
}

// MARK: - Index of the project's LaTeX sources

struct OutlineItem: Identifiable, Hashable {
    enum Kind: String { case part, chapter, section, subsection, subsubsection, paragraph, figure, table }
    let id = UUID()
    let kind: Kind
    let level: Int
    let title: String
    let file: URL
    let line: Int
}

struct SourceRef: Hashable {
    let name: String
    let file: URL
    let line: Int
}

final class ProjectIndex: ObservableObject {
    @Published private(set) var outline: [OutlineItem] = []
    @Published private(set) var bib: [String: BibEntry] = [:]
    @Published private(set) var labels: [SourceRef] = []
    @Published private(set) var citations: [SourceRef] = []
    @Published private(set) var userCommands: [String] = []
    @Published private(set) var userEnvironments: [String] = []
    @Published private(set) var citationIssues: [LogIssue] = []
    @Published private(set) var relativeFiles: [String] = []   // project files relative to the main file's folder
    @Published private(set) var macroPreamble = ""             // \newcommand lines, for maths previews

    private var generation = 0

    struct Input {
        var root: URL
        var main: URL?
        var texFiles: [URL]
        var bibFiles: [URL]
        var allFiles: [URL]
        var overrides: [URL: String]   // unsaved text of the open file
    }

    func rebuild(_ input: Input) {
        generation += 1
        let gen = generation
        DispatchQueue.global(qos: .utility).async {
            let result = Self.build(input)
            DispatchQueue.main.async {
                guard gen == self.generation else { return }
                self.outline = result.outline
                self.bib = result.bib
                self.labels = result.labels
                self.citations = result.citations
                self.userCommands = result.commands
                self.userEnvironments = result.environments
                self.citationIssues = result.issues
                self.relativeFiles = result.relativeFiles
                self.macroPreamble = result.macros
            }
        }
    }

    // MARK: Building

    private struct Result {
        var outline: [OutlineItem] = []
        var bib: [String: BibEntry] = [:]
        var labels: [SourceRef] = []
        var citations: [SourceRef] = []
        var commands: [String] = []
        var environments: [String] = []
        var issues: [LogIssue] = []
        var relativeFiles: [String] = []
        var macros = ""
    }

    private static func rx(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static let commentRx = rx(#"(?<!\\)%[^\n]*"#)
    private static let labelRx = rx(#"\\label\s*\{([^}]+)\}"#)
    private static let citeRx = rx(#"\\[A-Za-z]*cite[A-Za-z]*\*?(?:\s*\[[^\]]*\])*\s*\{([^}]*)\}"#)
    private static let newCommandRx = rx(#"\\(?:re)?newcommand\*?\s*\{?\\([A-Za-z@]+)\}?|\\DeclareMathOperator\*?\s*\{?\\([A-Za-z]+)\}?|\\def\s*\\([A-Za-z@]+)"#)
    private static let newEnvRx = rx(#"\\(?:newenvironment|newtheorem)\s*\{([^}]+)\}"#)
    private static let headingRx = rx(#"\\(part|chapter|section|subsection|subsubsection|paragraph)\*?\s*(?:\[[^\]]*\])?\s*\{((?:[^{}]|\{[^{}]*\})*)\}"#)
    private static let includeRx = rx(#"\\(?:input|include|subfile)\s*\{([^}]+)\}"#)
    private static let floatRx = rx(#"\\begin\s*\{(figure|table)\*?\}"#)
    private static let captionRx = rx(#"\\caption\s*(?:\[[^\]]*\])?\s*\{((?:[^{}]|\{[^{}]*\})*)\}"#)

    static func stripComments(_ s: String) -> String {
        let ns = NSMutableString(string: s)
        let matches = commentRx.matches(in: s, range: NSRange(location: 0, length: ns.length))
        for m in matches.reversed() {
            ns.replaceCharacters(in: m.range, with: String(repeating: " ", count: m.range.length))
        }
        return ns as String
    }

    /// Start offset of every line, for converting offsets to line numbers.
    private static func lineStarts(_ s: NSString) -> [Int] {
        var starts = [0]
        var i = 0
        let n = s.length
        while i < n {
            if s.character(at: i) == 10 { starts.append(i + 1) }
            i += 1
        }
        return starts
    }

    private static func lineNumber(_ offset: Int, _ starts: [Int]) -> Int {
        var lo = 0, hi = starts.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if starts[mid] <= offset { lo = mid } else { hi = mid - 1 }
        }
        return lo + 1
    }

    private static func cleanTitle(_ s: String) -> String {
        var t = s.replacingOccurrences(of: #"\\[A-Za-z]+\*?"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: "")
        t = t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        return t.count > 90 ? String(t.prefix(88)) + "…" : t
    }

    private static func read(_ url: URL, _ overrides: [URL: String]) -> String? {
        if let o = overrides[url.standardizedFileURL] { return o }
        return (try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, encoding: .isoLatin1))
    }

    private static func build(_ input: Input) -> Result {
        var r = Result()
        var overrides: [URL: String] = [:]
        for (k, v) in input.overrides { overrides[k.standardizedFileURL] = v }

        // .bib
        for f in input.bibFiles {
            guard let t = read(f, overrides) else { continue }
            for e in BibParser.parse(t, file: f) where r.bib[e.key] == nil { r.bib[e.key] = e }
        }

        // .tex scan
        var commands = Set<String>()
        var envs = Set<String>()
        var nociteAll = false
        for f in input.texFiles {
            guard let raw = read(f, overrides) else { continue }
            let text = stripComments(raw)
            let ns = text as NSString
            let starts = lineStarts(ns)
            let full = NSRange(location: 0, length: ns.length)
            for m in labelRx.matches(in: text, range: full) {
                r.labels.append(SourceRef(name: ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces),
                                          file: f, line: lineNumber(m.range.location, starts)))
            }
            for m in citeRx.matches(in: text, range: full) {
                let ln = lineNumber(m.range.location, starts)
                for k in ns.substring(with: m.range(at: 1)).split(separator: ",") {
                    let key = k.trimmingCharacters(in: .whitespacesAndNewlines)
                    if key == "*" { nociteAll = true; continue }
                    if !key.isEmpty { r.citations.append(SourceRef(name: key, file: f, line: ln)) }
                }
            }
            for m in newCommandRx.matches(in: text, range: full) {
                for g in 1...3 where m.range(at: g).location != NSNotFound {
                    commands.insert(ns.substring(with: m.range(at: g)))
                }
            }
            for m in newEnvRx.matches(in: text, range: full) {
                envs.insert(ns.substring(with: m.range(at: 1)))
            }
        }
        r.commands = commands.sorted()
        r.environments = envs.sorted()

        // Macros for maths previews: whole-line definitions from the main file's preamble.
        if let main = input.main, let t = read(main, overrides) {
            let preamble = t.components(separatedBy: "\\begin{document}").first ?? ""
            r.macros = preamble.components(separatedBy: .newlines).filter {
                let s = $0.trimmingCharacters(in: .whitespaces)
                return (s.hasPrefix("\\newcommand") || s.hasPrefix("\\renewcommand") || s.hasPrefix("\\DeclareMathOperator")
                        || s.hasPrefix("\\providecommand") || s.hasPrefix("\\def\\")) && !s.contains("%")
            }.joined(separator: "\n")
        }

        // Outline, following \input/\include from the main file.
        if let main = input.main {
            var visited = Set<URL>()
            outline(of: main, baseDir: main.deletingLastPathComponent(), overrides: overrides, depth: 0,
                    visited: &visited, into: &r.outline)
        }

        // Relative paths for \input / \includegraphics completion.
        let base = (input.main?.deletingLastPathComponent() ?? input.root).standardizedFileURL.path
        let prefix = base.hasSuffix("/") ? base : base + "/"
        r.relativeFiles = input.allFiles.map { $0.standardizedFileURL.path }.filter { $0.hasPrefix(prefix) }
            .map { String($0.dropFirst(prefix.count)) }.sorted()

        // Citation checks.
        if !input.bibFiles.isEmpty {
            var seenMissing = Set<String>()
            for c in r.citations where r.bib[c.name] == nil {
                guard seenMissing.insert(c.name + "|" + c.file.path + "|\(c.line)").inserted else { continue }
                r.issues.append(LogIssue(kind: .warning, file: c.file, line: c.line,
                                         message: "Citation “\(c.name)” isn't in any .bib file"))
            }
            if !nociteAll {
                let cited = Set(r.citations.map(\.name))
                let unused = r.bib.values.filter { !cited.contains($0.key) }.sorted { $0.key < $1.key }
                for e in unused.prefix(150) {
                    r.issues.append(LogIssue(kind: .note, file: e.file, line: e.line,
                                             message: "Unused .bib entry “\(e.key)”"))
                }
                if unused.count > 150 {
                    r.issues.append(LogIssue(kind: .note, file: nil, line: nil,
                                             message: "…and \(unused.count - 150) more unused .bib entries"))
                }
            }
        }
        return r
    }

    private static func outline(of file: URL, baseDir: URL, overrides: [URL: String], depth: Int,
                                visited: inout Set<URL>, into items: inout [OutlineItem]) {
        guard depth < 8, visited.insert(file.standardizedFileURL).inserted, let raw = read(file, overrides) else { return }
        let text = stripComments(raw)
        let ns = text as NSString
        let starts = lineStarts(ns)
        let full = NSRange(location: 0, length: ns.length)

        enum Hit { case heading(NSTextCheckingResult), include(NSTextCheckingResult), float(NSTextCheckingResult) }
        var hits: [(Int, Hit)] = []
        for m in headingRx.matches(in: text, range: full) { hits.append((m.range.location, Hit.heading(m))) }
        for m in includeRx.matches(in: text, range: full) { hits.append((m.range.location, Hit.include(m))) }
        for m in floatRx.matches(in: text, range: full) { hits.append((m.range.location, Hit.float(m))) }
        hits.sort { $0.0 < $1.0 }

        let levels: [String: Int] = ["part": 0, "chapter": 1, "section": 2, "subsection": 3, "subsubsection": 4, "paragraph": 5]
        for (_, hit) in hits {
            switch hit {
            case .heading(let m):
                let cmd = ns.substring(with: m.range(at: 1))
                items.append(OutlineItem(kind: OutlineItem.Kind(rawValue: cmd) ?? .section, level: levels[cmd] ?? 2,
                                         title: cleanTitle(ns.substring(with: m.range(at: 2))),
                                         file: file, line: lineNumber(m.range.location, starts)))
            case .include(let m):
                var name = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
                if (name as NSString).pathExtension.isEmpty { name += ".tex" }
                let child = baseDir.appendingPathComponent(name)
                outline(of: child, baseDir: baseDir, overrides: overrides, depth: depth + 1, visited: &visited, into: &items)
            case .float(let m):
                let env = ns.substring(with: m.range(at: 1))
                let rest = NSRange(location: m.range.location, length: min(6000, ns.length - m.range.location))
                let segment = ns.substring(with: rest)
                let endMarker = "\\end{\(env)"
                let scope = segment.range(of: endMarker).map { String(segment[..<$0.lowerBound]) } ?? segment
                let sns = scope as NSString
                var title = env == "figure" ? "Figure" : "Table"
                if let c = captionRx.firstMatch(in: scope, range: NSRange(location: 0, length: sns.length)) {
                    let caption = cleanTitle(sns.substring(with: c.range(at: 1)))
                    if !caption.isEmpty { title = caption }
                }
                let parentLevel = items.last(where: { $0.kind != .figure && $0.kind != .table })?.level ?? 1
                items.append(OutlineItem(kind: env == "figure" ? .figure : .table, level: parentLevel + 1,
                                         title: title, file: file, line: lineNumber(m.range.location, starts)))
            }
        }
    }

    // MARK: Completion data

    static let commonCommands: [String] = [
        "section", "subsection", "subsubsection", "chapter", "paragraph", "part",
        "textbf", "textit", "emph", "underline", "texttt", "textsc", "textsf", "textrm",
        "cite", "citep", "citet", "citeauthor", "citeyear", "parencite", "textcite", "autocite", "footcite", "nocite",
        "ref", "eqref", "autoref", "cref", "Cref", "pageref", "label",
        "begin", "end", "item", "caption", "centering", "includegraphics", "input", "include",
        "footnote", "url", "href", "newline", "newpage", "clearpage", "vspace", "hspace", "noindent",
        "maketitle", "tableofcontents", "listoffigures", "listoftables", "appendix",
        "title", "author", "date", "usepackage", "documentclass", "bibliography", "bibliographystyle",
        "addbibresource", "printbibliography", "newcommand", "renewcommand",
        "frac", "dfrac", "sqrt", "sum", "prod", "int", "lim", "infty", "partial", "nabla", "cdot", "times",
        "alpha", "beta", "gamma", "delta", "epsilon", "varepsilon", "theta", "lambda", "mu", "sigma", "tau",
        "phi", "varphi", "psi", "omega", "Gamma", "Delta", "Theta", "Lambda", "Sigma", "Phi", "Omega",
        "mathbb", "mathcal", "mathbf", "mathrm", "boldsymbol", "operatorname", "text",
        "left", "right", "leq", "geq", "neq", "approx", "sim", "in", "subset", "mathbb",
        "toprule", "midrule", "bottomrule", "hline", "multicolumn", "multirow",
        "small", "footnotesize", "large", "Large", "textwidth", "linewidth",
    ]

    static let commonEnvironments: [String] = [
        "figure", "figure*", "table", "table*", "tabular", "itemize", "enumerate", "description",
        "equation", "equation*", "align", "align*", "gather", "gather*", "multline", "split", "cases",
        "matrix", "pmatrix", "bmatrix", "abstract", "center", "flushleft", "flushright", "quote",
        "verbatim", "minipage", "theorem", "lemma", "proof", "definition", "corollary", "remark",
        "frame", "columns", "column", "block", "subfigure", "algorithm", "algorithmic", "lstlisting",
        "document", "thebibliography", "appendices",
    ]
}
