import AppKit

/// Spell-checks only the prose in a LaTeX document.
/// Commands, maths, comments, labels, citation keys, file names, URLs and similar
/// are blanked out (replaced with spaces, keeping offsets) before the macOS spellchecker runs.
enum LatexSpell {
    private static func rx(_ p: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: p)
    }

    /// Commands whose arguments are never prose: all brace groups are masked.
    private static let allArgCommands = [
        "newcommand", "renewcommand", "providecommand", "newenvironment", "renewenvironment",
        "DeclareMathOperator", "definecolor", "newtheorem", "setlength", "addtolength", "setcounter",
        "usepackage", "RequirePackage", "documentclass", "hypersetup", "numberwithin", "def",
    ].joined(separator: "|")

    /// Commands whose first brace group is not prose.
    private static let firstArgCommands = [
        "[A-Za-z]*cite[A-Za-z]*", "nocite", "ref", "eqref", "autoref", "cref", "Cref", "pageref", "nameref",
        "label", "input", "include", "includeonly", "includegraphics", "bibliography", "bibliographystyle",
        "addbibresource", "begin", "end", "url", "href", "textcolor", "color", "pagestyle", "thispagestyle",
        "graphicspath", "usetikzlibrary", "lstinputlisting", "inputminted", "hyperref", "path", "verb",
    ].joined(separator: "|")

    // Applied in order; each pass runs on the text left by the previous one.
    // `true` = leave a one-letter placeholder ("X") so the sentence still has a word there
    // (used for maths and citations, which stand for words in the prose).
    private static let masks: [(NSRegularExpression, Bool)] = [
        (rx(#"(?<!\\)%[^\n]*"#), false),
        (rx(#"\\begin\s*\{(equation|align|alignat|gather|multline|flalign|eqnarray|math|displaymath|verbatim|Verbatim|lstlisting|minted|tikzpicture|comment)(\*?)\}[\s\S]*?\\end\s*\{\1\2\}"#), true),
        (rx(#"\$\$[\s\S]*?\$\$"#), true),
        (rx(#"\\\[[\s\S]*?\\\]"#), true),
        (rx(#"\\\([\s\S]*?\\\)"#), true),
        (rx(#"(?<!\\)\$(?:\\.|[^$\\])*\$"#), true),
        (rx(#"\\(?:"# + allArgCommands + #")\*?(?:\s*\[[^\]]*\])*(?:\s*\{[^{}]*\})*"#), false),
        (rx(#"\\(?:[A-Za-z]*cite[A-Za-z]*|[A-Za-z]*ref)\*?(?:\s*\[[^\]]*\])*\s*\{[^{}]*\}"#), true),
        (rx(#"\\(?:"# + firstArgCommands + #")\*?(?:\s*\[[^\]]*\])*\s*\{[^{}]*\}"#), false),
        (rx(#"\\begin\s*\{[^}]*\}(?:\[[^\]]*\])?(?:\{[^}]*\})?"#), false),
        (rx(#"https?://\S+"#), true),
        (rx(#"\\[A-Za-z@]+\*?|\\.|[{}~]"#), false),
    ]

    /// The text with everything except prose blanked out. Same length as the input, so offsets match.
    static func mask(_ text: String) -> String {
        let ns = text as NSString
        let length = ns.length
        guard length > 0 else { return text }
        var buffer = [unichar](repeating: 0, count: length)
        ns.getCharacters(&buffer, range: NSRange(location: 0, length: length))
        let full = NSRange(location: 0, length: length)

        var current = text
        for (mask, placeholder) in masks {
            let matches = mask.matches(in: current, range: full)
            if matches.isEmpty { continue }
            for m in matches {
                let r = m.range
                for i in r.location..<NSMaxRange(r) where buffer[i] != 10 {
                    buffer[i] = 32
                }
                if placeholder, r.length > 0, buffer[r.location] != 10 { buffer[r.location] = 88 }   // "X"
            }
            current = String(utf16CodeUnits: buffer, count: length)
        }
        return current
    }

    static func misspelledRanges(in text: String, language: String, tag: Int) -> [NSRange] {
        let length = (text as NSString).length
        guard length > 0 else { return [] }
        let current = mask(text)

        let checker = NSSpellChecker.shared
        var result: [NSRange] = []
        var start = 0
        while start < length {
            let r = checker.checkSpelling(of: current, startingAt: start, language: language,
                                          wrap: false, inSpellDocumentWithTag: tag, wordCount: nil)
            if r.location == NSNotFound || r.length == 0 { break }
            result.append(r)
            start = NSMaxRange(r)
        }
        return result
    }
}
