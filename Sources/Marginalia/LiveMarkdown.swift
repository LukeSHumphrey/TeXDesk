import AppKit
import ScholarCore

extension NSAttributedString.Key {
    /// NSColor: draw a quote bar and tint behind these lines.
    static let noteQuote = NSAttributedString.Key("MarginaliaQuote")
    /// String: a symbol drawn over the (transparent) list marker, e.g. "•" or "☐".
    static let noteGlyph = NSAttributedString.Key("MarginaliaGlyph")
    /// Bool: the range is a clickable checkbox marker.
    static let noteCheckbox = NSAttributedString.Key("MarginaliaCheckbox")
}

enum HighlightPalette {
    static func base(named name: String) -> NSColor {
        switch name {
        case "green": return .systemGreen
        case "blue": return .systemBlue
        case "pink": return .systemPink
        case "purple": return .systemPurple
        default: return .systemYellow
        }
    }

    /// Colour for highlight annotations drawn on the PDF.
    static func pdf(named name: String) -> NSColor {
        switch name {
        case "green": return base(named: name).withAlphaComponent(0.45)
        case "blue", "purple": return base(named: name).withAlphaComponent(0.35)
        case "pink": return base(named: name).withAlphaComponent(0.4)
        default: return base(named: name).withAlphaComponent(0.5)
        }
    }
}

/// Styles a note as rendered Markdown. Markup characters are hidden (shrunk and made
/// transparent) on every line except the ones holding the cursor, where the raw text is shown.
enum LiveMarkdown {
    /// Colours come from the current theme (set by NoteEditor).
    static var theme: Theme = Themes.all[0]

    static let body = NSFont.systemFont(ofSize: 14)
    static let mono = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
    static let small = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
    static let caption = NSFont.systemFont(ofSize: 11)
    static let hidden: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 0.1),
        .foregroundColor: NSColor.clear,
    ]

    static let bodyParagraph: NSParagraphStyle = {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 2
        p.paragraphSpacing = 6
        return p
    }()

    static let quoteParagraph: NSParagraphStyle = {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 2
        p.firstLineHeadIndent = 14
        p.headIndent = 14
        p.paragraphSpacing = 0
        return p
    }()

    static let headingParagraph: NSParagraphStyle = {
        let p = NSMutableParagraphStyle()
        p.paragraphSpacingBefore = 10
        p.paragraphSpacing = 4
        return p
    }()

    static var baseAttributes: [NSAttributedString.Key: Any] {
        [.font: body, .foregroundColor: theme.text, .paragraphStyle: bodyParagraph]
    }

    static func headingFont(level: Int) -> NSFont {
        switch level {
        case 1: return NSFont.systemFont(ofSize: 24, weight: .bold)
        case 2: return NSFont.systemFont(ofSize: 19, weight: .semibold)
        case 3: return NSFont.systemFont(ofSize: 16, weight: .semibold)
        default: return NSFont.systemFont(ofSize: 14, weight: .semibold)
        }
    }

    private static func re(_ pattern: String) -> NSRegularExpression {
        // Fixed patterns: a failure here is a programming error.
        try! NSRegularExpression(pattern: pattern, options: [])
    }

    static let headingRE = re("^(#{1,6})[ \\t]+")
    static let quoteRE = re("^[ \\t]*>[ \\t]?")
    static let pageLineRE = re("^[ \\t]*>[ \\t]*\\(\\[?p\\. ")
    static let checkboxRE = re("^([ \\t]*)([-*+] \\[([ xX])\\] )")
    static let bulletRE = re("^([ \\t]*)([-*+] )")
    static let numberRE = re("^([ \\t]*)(\\d+[.)] )")
    static let colorRE = re("color=([A-Za-z]+)")
    static let codeRE = re("(`)([^`\\n]+)(`)")
    static let boldRE = re("(\\*\\*|__)(?=\\S)(.+?)(?<=\\S)\\1")
    static let italicStarRE = re("(?<![*\\w])(\\*)(?=[^*\\s])([^*\\n]+?)(?<=[^*\\s])(\\*)(?![*\\w])")
    static let italicUnderscoreRE = re("(?<![_\\w])(_)(?=[^_\\s])([^_\\n]+?)(?<=[^_\\s])(_)(?![_\\w])")
    static let strikeRE = re("(~~)(?=\\S)(.+?)(?<=\\S)(~~)")
    static let wikiRE = re("(\\[\\[)([^\\[\\]\\n]+)(\\]\\])")
    static let linkRE = re("(?<!\\[)(\\[)([^\\[\\]\\n]+)(\\]\\(([^)\\s]+)\\))")
    static let tagRE = re("(?<![\\w#])#[A-Za-z][A-Za-z0-9_/-]*")
    static let inlineCommentRE = re("<!--.*?-->")

    static let paperScheme = "marginalia-paper:"

    static func paperURL(citekey: String) -> URL? {
        let encoded = citekey.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? citekey
        return URL(string: paperScheme + encoded)
    }

    /// Start locations of the paragraphs touched by the selection.
    static func activeStarts(_ textView: NSTextView) -> Set<Int> {
        let ns = textView.string as NSString
        var starts = Set<Int>()
        for value in textView.selectedRanges {
            let selection = value.rangeValue
            guard selection.location <= ns.length else { continue }
            let span = ns.paragraphRange(for: selection)
            var location = span.location
            repeat {
                let paragraph = ns.paragraphRange(for: NSRange(location: location, length: 0))
                starts.insert(paragraph.location)
                if paragraph.length == 0 { break }
                location = NSMaxRange(paragraph)
            } while location < NSMaxRange(span)
        }
        return starts
    }

    static func apply(to textView: NSTextView, activeStarts: Set<Int>) {
        guard let storage = textView.textStorage, !textView.hasMarkedText() else { return }
        let ns = storage.string as NSString
        let length = ns.length

        storage.beginEditing()
        storage.setAttributes(baseAttributes, range: NSRange(location: 0, length: length))

        // YAML front matter: small and grey.
        var start = 0
        if ns.hasPrefix("---\n"), length > 4 {
            let close = ns.range(of: "\n---", options: [], range: NSRange(location: 3, length: length - 3))
            if close.location != NSNotFound {
                let end = NSMaxRange(ns.paragraphRange(for: NSRange(location: close.location + 1, length: 0)))
                storage.addAttributes([.font: small, .foregroundColor: theme.comment],
                                      range: NSRange(location: 0, length: end))
                start = end
            }
        }

        // Quote lines wait here until we know whether a highlight comment follows them.
        var pendingQuotes: [NSRange] = []
        func flushQuotes(_ color: NSColor) {
            for range in pendingQuotes { storage.addAttribute(.noteQuote, value: color, range: range) }
            pendingQuotes.removeAll()
        }

        ns.enumerateSubstrings(in: NSRange(location: start, length: length - start),
                               options: [.byParagraphs, .substringNotRequired]) { _, lineRange, enclosing, _ in
            let line = ns.substring(with: lineRange)
            let lineNS = line as NSString
            let local = NSRange(location: 0, length: lineNS.length)
            let active = activeStarts.contains(lineRange.location)
            func doc(_ r: NSRange) -> NSRange { NSRange(location: lineRange.location + r.location, length: r.length) }
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // Highlight position line: hidden unless the cursor is on it.
            if trimmed.hasPrefix("<!-- highlight ") {
                var color = HighlightPalette.base(named: "yellow")
                if let m = colorRE.firstMatch(in: line, range: local) {
                    color = HighlightPalette.base(named: lineNS.substring(with: m.range(at: 1)))
                }
                flushQuotes(color)
                if active {
                    storage.addAttributes([.font: small, .foregroundColor: theme.comment.withAlphaComponent(0.7)], range: enclosing)
                } else {
                    storage.addAttributes(hidden, range: enclosing)
                }
                return
            }

            if let quote = quoteRE.firstMatch(in: line, range: local) {
                pendingQuotes.append(enclosing)
                storage.addAttribute(.paragraphStyle, value: quoteParagraph, range: enclosing)
                if pageLineRE.firstMatch(in: line, range: local) != nil {
                    storage.addAttributes([.font: caption, .foregroundColor: theme.comment], range: lineRange)
                }
                if !active { storage.addAttributes(hidden, range: doc(quote.range)) }
                styleInline(storage, line: line, lineRange: lineRange, from: quote.range.length, active: active)
                return
            }
            flushQuotes(theme.comment)

            if trimmed.hasPrefix("<!--") {
                storage.addAttributes([.font: small, .foregroundColor: theme.comment.withAlphaComponent(0.7)], range: lineRange)
                return
            }

            if let heading = headingRE.firstMatch(in: line, range: local) {
                storage.addAttributes([.font: headingFont(level: heading.range(at: 1).length),
                                       .paragraphStyle: headingParagraph], range: enclosing)
                if !active { storage.addAttributes(hidden, range: doc(heading.range)) }
                styleInline(storage, line: line, lineRange: lineRange, from: heading.range.length, active: active)
                return
            }

            var contentStart = 0
            if let box = checkboxRE.firstMatch(in: line, range: local) {
                let marker = doc(box.range(at: 2))
                let checked = lineNS.substring(with: box.range(at: 3)) != " "
                if !active {
                    storage.addAttributes([.foregroundColor: NSColor.clear,
                                           .noteGlyph: checked ? "☑" : "☐",
                                           .noteCheckbox: true], range: marker)
                }
                if checked {
                    storage.addAttributes([.strikethroughStyle: NSUnderlineStyle.single.rawValue,
                                           .foregroundColor: theme.comment],
                                          range: NSRange(location: NSMaxRange(marker), length: NSMaxRange(lineRange) - NSMaxRange(marker)))
                }
                contentStart = box.range.length
            } else if let bullet = bulletRE.firstMatch(in: line, range: local) {
                if !active {
                    storage.addAttributes([.foregroundColor: NSColor.clear, .noteGlyph: "•"], range: doc(bullet.range(at: 2)))
                }
                contentStart = bullet.range.length
            } else if let number = numberRE.firstMatch(in: line, range: local) {
                storage.addAttribute(.foregroundColor, value: theme.comment, range: doc(number.range(at: 2)))
                contentStart = number.range.length
            }
            styleInline(storage, line: line, lineRange: lineRange, from: contentStart, active: active)
        }
        flushQuotes(theme.comment)
        storage.endEditing()
    }

    /// Bold, italic, code, strikethrough, links, [[paper links]], #tags and inline comments.
    static func styleInline(_ storage: NSTextStorage, line: String, lineRange: NSRange, from offset: Int, active: Bool) {
        let lineNS = line as NSString
        let range = NSRange(location: offset, length: lineNS.length - offset)
        guard range.length > 0 else { return }
        func doc(_ r: NSRange) -> NSRange { NSRange(location: lineRange.location + r.location, length: r.length) }
        func hide(_ r: NSRange) {
            if !active && r.location != NSNotFound { storage.addAttributes(hidden, range: doc(r)) }
        }
        func addTrait(_ trait: NSFontTraitMask, _ r: NSRange) {
            storage.enumerateAttribute(.font, in: doc(r)) { value, sub, _ in
                let font = (value as? NSFont) ?? body
                storage.addAttribute(.font, value: NSFontManager.shared.convert(font, toHaveTrait: trait), range: sub)
            }
        }

        for m in codeRE.matches(in: line, range: range) {
            storage.addAttributes([.font: mono, .backgroundColor: theme.text.withAlphaComponent(0.08)],
                                  range: doc(m.range(at: 2)))
            hide(m.range(at: 1))
            hide(m.range(at: 3))
        }
        for m in boldRE.matches(in: line, range: range) {
            addTrait(.boldFontMask, m.range(at: 2))
            let markerLength = m.range(at: 1).length
            hide(NSRange(location: m.range.location, length: markerLength))
            hide(NSRange(location: NSMaxRange(m.range) - markerLength, length: markerLength))
        }
        for expression in [italicStarRE, italicUnderscoreRE] {
            for m in expression.matches(in: line, range: range) {
                addTrait(.italicFontMask, m.range(at: 2))
                hide(m.range(at: 1))
                hide(m.range(at: 3))
            }
        }
        for m in strikeRE.matches(in: line, range: range) {
            storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: doc(m.range(at: 2)))
            hide(m.range(at: 1))
            hide(m.range(at: 3))
        }
        for m in wikiRE.matches(in: line, range: range) {
            var attributes: [NSAttributedString.Key: Any] = [.foregroundColor: theme.citation]
            if let url = paperURL(citekey: lineNS.substring(with: m.range(at: 2))) { attributes[.link] = url }
            storage.addAttributes(attributes, range: doc(m.range(at: 2)))
            hide(m.range(at: 1))
            hide(m.range(at: 3))
        }
        for m in linkRE.matches(in: line, range: range) {
            var attributes: [NSAttributedString.Key: Any] = [.foregroundColor: theme.command]
            if let url = URL(string: lineNS.substring(with: m.range(at: 4))) { attributes[.link] = url }
            storage.addAttributes(attributes, range: doc(m.range(at: 2)))
            hide(m.range(at: 1))
            hide(m.range(at: 3))
        }
        for m in tagRE.matches(in: line, range: range) {
            storage.addAttribute(.foregroundColor, value: theme.environment, range: doc(m.range))
        }
        for m in inlineCommentRE.matches(in: line, range: range) {
            storage.addAttributes([.font: small, .foregroundColor: theme.comment.withAlphaComponent(0.7)], range: doc(m.range))
        }
    }
}

/// Draws quote bars, bullets and checkboxes behind the text.
final class NoteLayoutManager: NSLayoutManager {
    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
        guard let storage = textStorage, let container = textContainers.first else { return }
        let characters = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
        let padding = container.lineFragmentPadding

        storage.enumerateAttribute(.noteQuote, in: characters) { value, range, _ in
            guard let color = value as? NSColor else { return }
            let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            enumerateLineFragments(forGlyphRange: glyphs) { rect, usedRect, _, _, _ in
                guard usedRect.height > 2 else { return }   // a hidden line
                let r = rect.offsetBy(dx: origin.x, dy: origin.y)
                let x = r.minX + padding
                color.withAlphaComponent(0.10).setFill()
                NSRect(x: x, y: r.minY, width: max(0, r.width - 2 * padding), height: r.height).fill()
                color.withAlphaComponent(0.9).setFill()
                NSRect(x: x, y: r.minY, width: 3, height: r.height).fill()
            }
        }

        storage.enumerateAttribute(.noteGlyph, in: characters) { value, range, _ in
            guard let symbol = value as? String else { return }
            let glyphs = glyphRange(forCharacterRange: NSRange(location: range.location, length: 1), actualCharacterRange: nil)
            let rect = boundingRect(forGlyphRange: glyphs, in: container).offsetBy(dx: origin.x, dy: origin.y)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: symbol == "•" ? 14 : 15),
                .foregroundColor: LiveMarkdown.theme.comment,
            ]
            let size = (symbol as NSString).size(withAttributes: attributes)
            (symbol as NSString).draw(at: NSPoint(x: rect.minX, y: rect.midY - size.height / 2), withAttributes: attributes)
        }
    }
}
