import Foundation

/// The note behind a citation key, as TeXDesk shows it: highlights, your own notes and
/// how far you have read the paper.
public struct CitationNote {
    public let citekey: String
    public let url: URL
    /// The note's text; nil when there is no note yet.
    public let text: String?
    public let summary: NoteSummary?
    public let highlights: [Highlight]
    /// Reading progress, when the note names its Zotero item and the paper has been opened or ticked.
    public let reading: ReadingRecord?

    public var exists: Bool { text != nil }

    /// Reads the note "<citekey>.md" from the notes folder. Small files: fine on the main thread.
    public static func load(citekey: String, folder: URL = ScholarSettings.notesFolder) -> CitationNote {
        let url = folder.appendingPathComponent(NoteNaming.fileName(citekey: citekey, itemKey: ""))
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            return CitationNote(citekey: citekey, url: url, text: nil, summary: nil, highlights: [], reading: nil)
        }
        let modified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        let summary = NoteSummary.parse(fileName: url.lastPathComponent, text: text, modified: modified ?? Date())
        var reading: ReadingRecord?
        if let key = summary.zoteroKey {
            let record = ReadingLog(folder: folder).record(for: key)
            if record.furthestPage > 0 || record.manual != nil { reading = record }
        }
        return CitationNote(citekey: citekey, url: url, text: text, summary: summary,
                            highlights: Highlight.parse(text), reading: reading)
    }

    /// Your own writing: the text after "## Notes", without highlight position lines.
    public var notesSection: String {
        guard let text = text else { return "" }
        let body: Substring
        if let range = text.range(of: "\n## Notes[ \t]*(\n|$)", options: .regularExpression) {
            body = text[range.upperBound...]
        } else {
            body = ""
        }
        return body
            .replacingOccurrences(of: "<!--.*?-->", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// e.g. "Read", "In progress · p. 12 of 30", or nil if there is nothing to say.
    public var readingLabel: String? {
        guard let record = reading else { return nil }
        if record.isRead { return "Read" }
        if record.isInProgress { return "In progress · p. \(record.furthestPage) of \(record.pageCount)" }
        return "Unread"
    }
}

/// Turns text copied from a PDF into something LaTeX accepts.
public enum LaTeXText {
    public static func escape(_ s: String) -> String {
        var out = ""
        for ch in s {
            switch ch {
            case "\\": out += "\\textbackslash{}"
            case "&", "%", "$", "#", "_", "{", "}": out += "\\" + String(ch)
            case "~": out += "\\textasciitilde{}"
            case "^": out += "\\textasciicircum{}"
            case "\u{FB00}": out += "ff"
            case "\u{FB01}": out += "fi"
            case "\u{FB02}": out += "fl"
            case "\u{FB03}": out += "ffi"
            case "\u{FB04}": out += "ffl"
            default: out.append(ch)
            }
        }
        return out
    }

    /// A highlight as a quotation followed by its citation, e.g. ``text'' \cite[p.~3]{key}.
    public static func quotation(_ highlight: Highlight, citekey: String) -> String {
        "``\(escape(highlight.text))'' \\cite[p.~\(highlight.page)]{\(citekey)}"
    }
}
