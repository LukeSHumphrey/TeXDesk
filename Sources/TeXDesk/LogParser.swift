import Foundation

struct LogIssue: Identifiable, Hashable {
    enum Kind: String {
        case error, warning, badbox, note
    }
    let id = UUID()
    let kind: Kind
    let file: URL?
    let line: Int?
    let message: String
}

/// Turns a TeX .log (and BibTeX/biber .blg) into a list of issues.
/// Errors carry an exact file and line because latexmk runs with -file-line-error.
/// For warnings the file is inferred from TeX's "(file ... )" nesting, which is a heuristic.
enum LogParser {
    private static func rx(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern)
    }

    private static let fileLineRx = rx(#"^(.*?\.(?:tex|sty|cls|bbl|ltx|dtx)):(\d+): (.*)$"#)
    private static let warningRx = rx(#"^(?:LaTeX(?: \S+)?|Package \S+|Class \S+) Warning: (.*)$"#)
    private static let badboxRx = rx(#"^((?:Overfull|Underfull) \\[hv]box.*?)(?:at lines? (\d+)(?:--\d+)?)?$"#)
    private static let inputLineRx = rx(#"on input line (\d+)"#)
    private static let contextLineRx = rx(#"^l\.(\d+)"#)
    private static let pkgPrefixRx = rx(#"^\(\S+\)\s*"#)

    static func parse(log: String, baseDir: URL, mainFile: URL) -> [LogIssue] {
        let lines = unwrap(log)
        var issues: [LogIssue] = []
        var stack: [URL?] = []

        for (i, line) in lines.enumerated() {
            var current: URL? = nil
            for entry in stack.reversed() {
                if let u = entry, u.pathExtension.lowercased() == "tex" { current = u; break }
            }
            let ns = line as NSString
            let full = NSRange(location: 0, length: ns.length)

            if let m = fileLineRx.firstMatch(in: line, range: full) {
                let url = resolve(ns.substring(with: m.range(at: 1)), baseDir)
                let ln = Int(ns.substring(with: m.range(at: 2)))
                var msg = ns.substring(with: m.range(at: 3))
                if let ctx = lines[(i + 1)...].prefix(8).first(where: { $0.hasPrefix("l.") }) {
                    msg += "   [" + ctx.trimmingCharacters(in: .whitespaces) + "]"
                }
                issues.append(LogIssue(kind: .error, file: url, line: ln, message: msg))
            } else if line.hasPrefix("! ") {
                let msg = String(line.dropFirst(2))
                var ln: Int? = nil
                for next in lines[(i + 1)...].prefix(8) {
                    let nn = next as NSString
                    if let c = contextLineRx.firstMatch(in: next, range: NSRange(location: 0, length: nn.length)) {
                        ln = Int(nn.substring(with: c.range(at: 1)))
                        break
                    }
                }
                if !issues.contains(where: { $0.kind == .error && $0.message.hasPrefix(msg) }) {
                    issues.append(LogIssue(kind: .error, file: ln == nil ? nil : (current ?? mainFile), line: ln, message: msg))
                }
            } else if let m = warningRx.firstMatch(in: line, range: full) {
                var msg = ns.substring(with: m.range(at: 1))
                var j = i + 1
                while j < lines.count, j < i + 6 {
                    let next = lines[j]
                    if next.trimmingCharacters(in: .whitespaces).isEmpty { break }
                    guard next.hasPrefix("(") || next.hasPrefix(" ") else { break }
                    let nn = next as NSString
                    let stripped = pkgPrefixRx.stringByReplacingMatches(in: next, range: NSRange(location: 0, length: nn.length), withTemplate: "")
                    msg += " " + stripped.trimmingCharacters(in: .whitespaces)
                    j += 1
                }
                let mn = msg as NSString
                var ln: Int? = nil
                if let lm = inputLineRx.firstMatch(in: msg, range: NSRange(location: 0, length: mn.length)) {
                    ln = Int(mn.substring(with: lm.range(at: 1)))
                }
                issues.append(LogIssue(kind: .warning, file: ln == nil ? nil : (current ?? mainFile), line: ln, message: msg))
            } else if let m = badboxRx.firstMatch(in: line, range: full) {
                let msg = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
                var ln: Int? = nil
                if m.range(at: 2).location != NSNotFound { ln = Int(ns.substring(with: m.range(at: 2))) }
                issues.append(LogIssue(kind: .badbox, file: ln == nil ? nil : (current ?? mainFile), line: ln, message: msg))
            }

            scanParens(line, &stack, baseDir)
        }

        var seen = Set<String>()
        let unique = issues.filter {
            seen.insert("\($0.kind.rawValue)|\($0.file?.path ?? "")|\($0.line ?? 0)|\($0.message)").inserted
        }
        func rank(_ k: LogIssue.Kind) -> Int {
            switch k {
            case .error: return 0
            case .warning: return 1
            case .badbox: return 2
            case .note: return 3
            }
        }
        return unique.enumerated()
            .sorted { (rank($0.element.kind), $0.offset) < (rank($1.element.kind), $1.offset) }
            .map { $0.element }
    }

    /// BibTeX (.blg) and biber (.blg) problems.
    static func parseBibLog(dir: URL, jobName: String) -> [LogIssue] {
        let blg = dir.appendingPathComponent(jobName + ".blg")
        guard let text = try? String(contentsOf: blg, encoding: .utf8) else { return [] }
        var out: [LogIssue] = []
        for line in text.components(separatedBy: .newlines) {
            if line.hasPrefix("Warning--") {
                out.append(LogIssue(kind: .warning, file: nil, line: nil, message: "BibTeX: " + String(line.dropFirst(9))))
            } else if line.hasPrefix("I couldn't open") || line.hasPrefix("I found no") {
                out.append(LogIssue(kind: .error, file: nil, line: nil, message: "BibTeX: " + line))
            } else if let r = line.range(of: "> ERROR - ") {
                out.append(LogIssue(kind: .error, file: nil, line: nil, message: "Biber: " + String(line[r.upperBound...])))
            } else if let r = line.range(of: "> WARN - ") {
                out.append(LogIssue(kind: .warning, file: nil, line: nil, message: "Biber: " + String(line[r.upperBound...])))
            }
        }
        return out
    }

    /// TeX wraps log lines at 79 bytes; join them back together.
    private static func unwrap(_ log: String) -> [String] {
        var lines: [String] = []
        var buffer = ""
        for raw in log.components(separatedBy: "\n") {
            buffer += raw
            if raw.utf8.count == 79 { continue }
            lines.append(buffer)
            buffer = ""
        }
        if !buffer.isEmpty { lines.append(buffer) }
        return lines
    }

    private static func resolve(_ path: String, _ base: URL) -> URL {
        let url = path.hasPrefix("/") ? URL(fileURLWithPath: path) : base.appendingPathComponent(path)
        return url.standardizedFileURL
    }

    private static func scanParens(_ line: String, _ stack: inout [URL?], _ base: URL) {
        let chars = Array(line)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "(" {
                var j = i + 1
                while j < chars.count, !chars[j].isWhitespace, chars[j] != "(", chars[j] != ")" { j += 1 }
                let token = String(chars[(i + 1)..<j])
                stack.append(existingFile(token, base))
                i = j
                continue
            } else if c == ")" {
                if !stack.isEmpty { stack.removeLast() }
            }
            i += 1
        }
    }

    private static func existingFile(_ token: String, _ base: URL) -> URL? {
        guard token.count > 2, token.contains(".") else { return nil }
        let url = resolve(token, base)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}
