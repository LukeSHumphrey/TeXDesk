import Foundation
import CoreGraphics

/// Settings shared by Marginalia and TeXDesk. They live in their own preferences
/// domain so both apps see the same values.
public enum ScholarSettings {
    public static let suiteName = "io.github.lukeshumphrey.scholar"

    public static var defaults: UserDefaults {
        UserDefaults(suiteName: suiteName) ?? .standard
    }

    public static var defaultNotesFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents/Research Notes", isDirectory: true)
    }

    /// The central folder that holds one Markdown note per paper.
    public static var notesFolder: URL {
        get {
            if let path = defaults.string(forKey: "notesFolder"), !path.isEmpty {
                return URL(fileURLWithPath: path, isDirectory: true)
            }
            return defaultNotesFolder
        }
        set { defaults.set(newValue.path, forKey: "notesFolder") }
    }
}

// MARK: - Highlights

/// One highlighted line on one page, in PDF page coordinates (points, origin bottom-left).
public struct HighlightRect: Hashable {
    public let page: Int          // 1-based
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public init(page: Int, x: Double, y: Double, width: Double, height: Double) {
        self.page = page
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}

/// A highlight as stored in a note:
///
///     > The quoted text.
///     > ([p. 3](zotero://open-pdf/library/items/ABCD1234?page=3))
///     <!-- highlight id=1a2b3c4d color=yellow rects=3:72.0,500.1,300.0,11.5;3:72.0,488.0,120.0,11.5 -->
///
/// The comment line carries the position so the highlight can be drawn again. Deleting the
/// block from the note removes the highlight.
public struct Highlight: Identifiable, Hashable {
    public let id: String
    public let color: String
    public let rects: [HighlightRect]
    public let text: String

    public init(id: String, color: String, rects: [HighlightRect], text: String) {
        self.id = id
        self.color = color
        self.rects = rects
        self.text = text
    }

    public static let colors = ["yellow", "green", "blue", "pink", "purple"]

    public var page: Int { rects.first?.page ?? 1 }

    public static func newID() -> String {
        String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8)).lowercased()
    }

    /// The Markdown block for this highlight.
    public func markdown(attachmentKey: String?) -> String {
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { "> " + $0 }
        if let key = attachmentKey {
            lines.append("> ([p. \(page)](\(ZoteroLibrary.openPDFLink(attachmentKey: key, page: page))))")
        } else {
            lines.append("> (p. \(page))")
        }
        let rectText = rects
            .map { String(format: "%ld:%.1f,%.1f,%.1f,%.1f", $0.page, $0.x, $0.y, $0.width, $0.height) }
            .joined(separator: ";")
        lines.append("<!-- highlight id=\(id) color=\(color) rects=\(rectText) -->")
        return lines.joined(separator: "\n")
    }

    /// All highlights in a note, in order.
    public static func parse(_ note: String) -> [Highlight] {
        var result: [Highlight] = []
        var quote: [String] = []
        for raw in note.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix(">") {
                quote.append(String(line.dropFirst()).trimmingCharacters(in: .whitespaces))
                continue
            }
            if line.hasPrefix("<!-- highlight "), let highlight = parseComment(line, quote: quote) {
                result.append(highlight)
            }
            quote = []
        }
        return result
    }

    /// The note without the highlight's block (its quote lines and its comment line).
    /// Returns the note unchanged if the id isn't found.
    public static func removing(id: String, from note: String) -> String {
        var lines = note.components(separatedBy: "\n")
        guard let end = lines.firstIndex(where: { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return trimmed.hasPrefix("<!-- highlight ") && trimmed.contains("id=\(id) ")
        }) else { return note }
        var start = end
        while start > 0 && lines[start - 1].trimmingCharacters(in: .whitespaces).hasPrefix(">") { start -= 1 }
        lines.removeSubrange(start...end)
        // Don't leave two blank lines where the block was.
        if start > 0, start < lines.count,
           lines[start - 1].trimmingCharacters(in: .whitespaces).isEmpty,
           lines[start].trimmingCharacters(in: .whitespaces).isEmpty {
            lines.remove(at: start)
        }
        return lines.joined(separator: "\n")
    }

    static func parseComment(_ line: String, quote: [String]) -> Highlight? {
        let body = String(line.dropFirst("<!-- highlight ".count)).replacingOccurrences(of: "-->", with: "")
        var fields: [String: String] = [:]
        for part in body.split(separator: " ") {
            guard let eq = part.firstIndex(of: "=") else { continue }
            fields[String(part[..<eq])] = String(part[part.index(after: eq)...])
        }
        guard let id = fields["id"], let rectsText = fields["rects"] else { return nil }

        var rects: [HighlightRect] = []
        for item in rectsText.split(separator: ";") {
            let parts = item.split(separator: ":", maxSplits: 1)
            guard parts.count == 2, let page = Int(parts[0]) else { continue }
            let numbers = parts[1].split(separator: ",").compactMap { Double($0) }
            guard numbers.count == 4 else { continue }
            rects.append(HighlightRect(page: page, x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3]))
        }
        guard !rects.isEmpty else { return nil }

        var text = quote
        if let last = text.last, last.hasPrefix("(") && last.contains("p. ") { text.removeLast() }
        return Highlight(id: id, color: fields["color"] ?? "yellow", rects: rects, text: text.joined(separator: " "))
    }
}

// MARK: - Notes index

/// What the notes list, search and backlinks need to know about one note file.
public struct NoteSummary: Identifiable, Hashable {
    public let fileName: String
    public let title: String
    public let tags: [String]
    /// Targets of the note's [[links]].
    public let links: [String]
    /// Set for a paper's note (front matter `zotero:`).
    public let zoteroKey: String?
    /// Front matter `citekey:`, if any.
    public var citekey: String? = nil
    public let modified: Date
    /// The whole note, for search.
    public let text: String

    public var id: String { fileName }
    /// The name other notes use to link here: the file name without ".md".
    public var linkName: String { String(fileName.dropLast(3)) }
    public var isPaperNote: Bool { zoteroKey != nil }

    /// True if every word of the query appears in the title or text (case-insensitive).
    public func matches(_ query: String) -> Bool {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return true }
        let haystack = (title + "\n" + text).lowercased()
        return words.allSatisfy { haystack.contains($0) }
    }

    /// About a line of text around the first match of the query's first word.
    public func snippet(for query: String) -> String? {
        guard let word = query.lowercased().split(whereSeparator: \.isWhitespace).first,
              let hit = text.range(of: word, options: .caseInsensitive) else { return nil }
        let start = text.index(hit.lowerBound, offsetBy: -40, limitedBy: text.startIndex) ?? text.startIndex
        let end = text.index(hit.upperBound, offsetBy: 80, limitedBy: text.endIndex) ?? text.endIndex
        var piece = String(text[start..<end])
            .replacingOccurrences(of: "<!--.*?-->", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if start > text.startIndex { piece = "…" + piece }
        if end < text.endIndex { piece += "…" }
        return piece
    }

    private static let frontMatterRE = try! NSRegularExpression(pattern: "\\A---\\n([\\s\\S]*?)\\n---[ \\t]*(\\n|\\z)", options: [])
    private static let tagListRE = try! NSRegularExpression(pattern: "^tags:[ \\t]*\\[([^\\]\\n]*)\\]", options: [.anchorsMatchLines])
    private static let inlineTagRE = try! NSRegularExpression(pattern: "(?<![\\w#])#([A-Za-z][A-Za-z0-9_/-]*)", options: [])
    private static let linkRE = try! NSRegularExpression(pattern: "\\[\\[([^\\[\\]\\n]+)\\]\\]", options: [])
    private static let headingRE = try! NSRegularExpression(pattern: "^#[ \\t]+(.+)$", options: [.anchorsMatchLines])

    public static func parse(fileName: String, text: String, modified: Date) -> NoteSummary {
        let ns = text as NSString
        let all = NSRange(location: 0, length: ns.length)
        var fields: [String: String] = [:]
        var bodyStart = 0
        if let fm = frontMatterRE.firstMatch(in: text, range: all) {
            bodyStart = NSMaxRange(fm.range)
            for line in ns.substring(with: fm.range(at: 1)).split(separator: "\n") {
                guard let colon = line.firstIndex(of: ":") else { continue }
                let key = line[..<colon].trimmingCharacters(in: .whitespaces)
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                if !key.isEmpty && !value.isEmpty { fields[key] = value }
            }
        }
        var tags: [String] = []
        for m in tagListRE.matches(in: text, range: all) {
            for part in ns.substring(with: m.range(at: 1)).split(separator: ",") {
                let tag = part.trimmingCharacters(in: CharacterSet(charactersIn: " \"'#"))
                if !tag.isEmpty { tags.append(tag) }
            }
        }
        let body = NSRange(location: bodyStart, length: ns.length - bodyStart)
        for m in inlineTagRE.matches(in: text, range: body) { tags.append(ns.substring(with: m.range(at: 1))) }
        var seen = Set<String>()
        tags = tags.filter { seen.insert($0).inserted }

        let links = linkRE.matches(in: text, range: all).map { ns.substring(with: $0.range(at: 1)) }
        var title = fields["title"] ?? ""
        if title.isEmpty, let h = headingRE.firstMatch(in: text, range: body) {
            title = ns.substring(with: h.range(at: 1)).trimmingCharacters(in: .whitespaces)
        }
        if title.isEmpty { title = String(fileName.dropLast(3)) }
        return NoteSummary(fileName: fileName, title: title, tags: tags, links: Array(Set(links)),
                           zoteroKey: fields["zotero"], citekey: fields["citekey"],
                           modified: modified, text: ns.substring(with: body))
    }

    /// Tags across notes, most used first.
    public static func tags(in notes: [NoteSummary]) -> [String] {
        var counts: [String: Int] = [:]
        for note in notes { for tag in note.tags { counts[tag, default: 0] += 1 } }
        return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
    }
}

public enum StandaloneNote {
    /// A note that isn't about one paper, such as a chapter plan.
    public static func template(title: String) -> String {
        let quoted = "\"" + title.replacingOccurrences(of: "\"", with: "\\\"") + "\""
        return "---\ntitle: \(quoted)\ntags: []\n---\n\n# \(title)\n\n"
    }

    /// A file name for a new note: slashes and colons become dashes; " 2", " 3"… avoid clashes.
    public static func fileName(for title: String, existing: Set<String>) -> String {
        var stem = String(title.map { "/:\\".contains($0) ? "-" : $0 }).trimmingCharacters(in: .whitespacesAndNewlines)
        if stem.isEmpty || stem.hasPrefix(".") { stem = "Untitled" + stem }
        var name = stem + ".md"
        var n = 2
        while existing.contains(name) {
            name = "\(stem) \(n).md"
            n += 1
        }
        return name
    }
}

// MARK: - Note files

public enum NoteNaming {
    /// "<citekey>.md", or "zotero-<itemKey>.md" when the item has no citation key.
    public static func fileName(citekey: String?, itemKey: String) -> String {
        if let key = citekey, !key.isEmpty {
            let safe = String(key.map { "/:\\".contains($0) ? "-" : $0 })
            return safe + ".md"
        }
        return "zotero-\(itemKey).md"
    }
}

public enum NoteTemplate {
    /// A new note with YAML front matter and empty Highlights and Notes sections.
    public static func new(for item: ZoteroItem) -> String {
        new(title: item.title, authors: item.authors, year: item.year, citekey: item.citekey, zoteroKey: item.key)
    }

    /// A paper note from bibliography fields (TeXDesk uses this when it only has the .bib entry).
    public static func new(title: String, authors: [String], year: String, citekey: String?, zoteroKey: String?) -> String {
        func quoted(_ s: String) -> String {
            "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        var lines = ["---", "title: \(quoted(title))"]
        if !authors.isEmpty {
            lines.append("authors:")
            lines += authors.map { "  - \(quoted($0))" }
        }
        if !year.isEmpty { lines.append("year: \(year)") }
        if let key = citekey { lines.append("citekey: \(key)") }
        if let key = zoteroKey { lines.append("zotero: \(key)") }
        lines.append("tags: []")
        lines += ["---", "", "# \(title)", "", "## Highlights", "", "## Notes", "", ""]
        return lines.joined(separator: "\n")
    }

    /// Inserts a block at the end of the Highlights section (just before "## Notes"),
    /// or at the end of the note if there is no Notes heading.
    public static func inserting(_ block: String, into note: String) -> String {
        if let range = note.range(of: "\n## Notes[ \t]*(\n|$)", options: .regularExpression) {
            var before = String(note[..<range.lowerBound])
            while before.hasSuffix("\n") { before.removeLast() }
            return before + "\n\n" + block + "\n" + String(note[range.lowerBound...])
        }
        var text = note
        while text.hasSuffix("\n") { text.removeLast() }
        return text + "\n\n" + block + "\n"
    }
}

/// The notes folder on disk.
public struct NotesStore {
    public let folder: URL

    public init(folder: URL = ScholarSettings.notesFolder) {
        self.folder = folder
    }

    public func url(for item: ZoteroItem) -> URL {
        folder.appendingPathComponent(NoteNaming.fileName(citekey: item.citekey, itemKey: item.key))
    }

    public func read(_ url: URL) -> String? {
        try? String(contentsOf: url, encoding: .utf8)
    }

    public func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    public func modificationDate(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    /// Tags used across all notes, most used first: front-matter `tags: [a, b]` and inline `#tag`.
    public func allTags() -> [String] {
        let frontMatter = try! NSRegularExpression(pattern: "^tags:[ \\t]*\\[([^\\]\\n]*)\\]", options: [.anchorsMatchLines])
        let inline = try! NSRegularExpression(pattern: "(?<![\\w#])#([A-Za-z][A-Za-z0-9_/-]*)", options: [])
        var counts: [String: Int] = [:]
        for name in noteFileNames() {
            guard let text = read(folder.appendingPathComponent(name)) else { continue }
            let ns = text as NSString
            let all = NSRange(location: 0, length: ns.length)
            for match in frontMatter.matches(in: text, range: all) {
                for part in ns.substring(with: match.range(at: 1)).split(separator: ",") {
                    let tag = part.trimmingCharacters(in: CharacterSet(charactersIn: " \"'#"))
                    if !tag.isEmpty { counts[tag, default: 0] += 1 }
                }
            }
            for match in inline.matches(in: text, range: all) {
                counts[ns.substring(with: match.range(at: 1)), default: 0] += 1
            }
        }
        return counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
    }

    /// Every note in the folder, newest first. Reads each file: call from a background queue.
    public func index() -> [NoteSummary] {
        noteFileNames().compactMap { name -> NoteSummary? in
            let url = folder.appendingPathComponent(name)
            guard let text = read(url) else { return nil }
            return NoteSummary.parse(fileName: name, text: text, modified: modificationDate(url) ?? .distantPast)
        }
        .sorted { $0.modified > $1.modified }
    }

    /// File names of all notes in the folder.
    public func noteFileNames() -> Set<String> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return Set(names.filter { $0.hasSuffix(".md") })
    }
}
