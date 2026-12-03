import SwiftUI
import AppKit
import ScholarCore

/// Formatting actions offered by the formatting bar and the keyboard.
enum NoteAction {
    case bold, italic, strikethrough, code, link
    case heading(Int)
    case bullet, numbered, checkbox, quote
    case paperLink, tag
}

/// Lets SwiftUI buttons act on the note's text view.
final class NoteCommands: ObservableObject {
    weak var textView: NoteTextView?

    func run(_ action: NoteAction) {
        guard let textView = textView else { return }
        textView.window?.makeFirstResponder(textView)
        textView.run(action)
    }
}

/// The note editor: live-preview Markdown with formatting keys, smart lists, automatic pairs,
/// and completion for [[paper links]] and #tags.
struct NoteEditor: NSViewRepresentable {
    @Binding var text: String
    var papers: [ZoteroItem]
    var tags: [String]
    /// Standalone notes, also offered after "[[".
    var notes: [NoteSummary]
    var onOpenPage: (Int) -> Void
    var onOpenPaper: (String) -> Void
    var commands: NoteCommands
    var theme: Theme

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        // An explicit TextKit 1 stack, so NoteLayoutManager can draw quote bars and list symbols.
        let storage = NSTextStorage()
        let layout = NoteLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layout.addTextContainer(container)

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        let textView = NoteTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 400), textContainer: container)
        scroll.documentView = textView
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.isRichText = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isContinuousSpellCheckingEnabled = true
        textView.textContainerInset = NSSize(width: 14, height: 14)
        // Links keep the colour the styler gives them (paper links and web links differ).
        textView.linkTextAttributes = [.cursor: NSCursor.pointingHand]
        textView.string = text
        textView.noteCoordinator = context.coordinator
        textView.delegate = context.coordinator
        commands.textView = textView
        context.coordinator.apply(theme: theme, to: textView, scroll: scroll)

        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        if let textView = scroll.documentView as? NoteTextView {
            commands.textView = textView
            if context.coordinator.themeID != theme.id {
                context.coordinator.apply(theme: theme, to: textView, scroll: scroll)
            }
        }
        guard let textView = scroll.documentView as? NoteTextView, textView.string != text else { return }
        let caret = min(textView.selectedRange().location, (text as NSString).length)
        // Replace through the text system so the change (an added or removed highlight) can be undone with ⌘Z.
        let full = NSRange(location: 0, length: (textView.string as NSString).length)
        context.coordinator.applyingUpdate = true
        if textView.shouldChangeText(in: full, replacementString: text) {
            textView.textStorage?.replaceCharacters(in: full, with: text)
            textView.didChangeText()
        } else {
            textView.string = text
        }
        textView.setSelectedRange(NSRange(location: caret, length: 0))
        context.coordinator.applyingUpdate = false
        context.coordinator.restyle(textView)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NoteEditor
        /// True while updateNSView is writing text that came from the model.
        var applyingUpdate = false
        var themeID = ""
        private var lastActive: Set<Int> = []

        func apply(theme: Theme, to textView: NSTextView, scroll: NSScrollView) {
            themeID = theme.id
            LiveMarkdown.theme = theme
            textView.backgroundColor = theme.editorBackground
            scroll.backgroundColor = theme.editorBackground
            textView.insertionPointColor = theme.cursor
            textView.selectedTextAttributes = [.backgroundColor: theme.selection]
            restyle(textView)
            textView.needsDisplay = true
        }

        init(_ parent: NoteEditor) {
            self.parent = parent
        }

        func restyle(_ textView: NSTextView) {
            let active = LiveMarkdown.activeStarts(textView)
            lastActive = active
            LiveMarkdown.apply(to: textView, activeStarts: active)
            textView.typingAttributes = LiveMarkdown.baseAttributes
        }

        /// Restyles only if the cursor moved to different lines.
        func selectionSettled(_ textView: NSTextView) {
            if LiveMarkdown.activeStarts(textView) != lastActive { restyle(textView) }
        }

        func textDidChange(_ notification: Notification) {
            guard !applyingUpdate, let textView = notification.object as? NoteTextView else { return }
            parent.text = textView.string
            restyle(textView)
            if textView.typedLastChange, !textView.isCompleting, textView.completionContext() != nil {
                DispatchQueue.main.async { [weak textView] in textView?.complete(nil) }
            }
            textView.typedLastChange = false
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !applyingUpdate, let textView = notification.object as? NoteTextView,
                  !textView.isTrackingMouse, !textView.isCompleting else { return }
            selectionSettled(textView)
        }

        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            let address = (link as? URL)?.absoluteString ?? (link as? String) ?? ""
            if address.hasPrefix(LiveMarkdown.paperScheme) {
                let key = String(address.dropFirst(LiveMarkdown.paperScheme.count))
                parent.onOpenPaper(key.removingPercentEncoding ?? key)
                return true
            }
            if address.hasPrefix("zotero://open-pdf/"),
               let value = URLComponents(string: address)?.queryItems?.first(where: { $0.name == "page" })?.value,
               let page = Int(value) {
                parent.onOpenPage(page)
                return true
            }
            // Open only web, email and Zotero links. Notes can be pasted from anywhere, and a file:
            // or app link could otherwise open a local program or file.
            let scheme = URL(string: address)?.scheme?.lowercased() ?? ""
            if ["http", "https", "mailto", "zotero"].contains(scheme) { return false }
            NSSound.beep()
            return true
        }
    }
}

final class NoteTextView: NSTextView {
    weak var noteCoordinator: NoteEditor.Coordinator?
    var isTrackingMouse = false
    var isCompleting = false
    /// Set when the last change came from typing, so completion can open automatically.
    var typedLastChange = false

    enum CompletionKind { case paper, tag }

    // MARK: - Editing helper

    /// Replaces text through the text system, so the change is undoable and the delegate is told.
    func replace(_ range: NSRange, with text: String, select: NSRange? = nil) {
        guard shouldChangeText(in: range, replacementString: text) else { return }
        textStorage?.replaceCharacters(in: range, with: text)
        didChangeText()
        setSelectedRange(select ?? NSRange(location: range.location + (text as NSString).length, length: 0))
    }

    private var ns: NSString { string as NSString }

    private func character(at index: Int) -> String {
        guard index >= 0, index < ns.length else { return "" }
        return ns.substring(with: NSRange(location: index, length: 1))
    }

    /// The current line, without its line break.
    private func lineRange(at location: Int) -> NSRange {
        var line = ns.paragraphRange(for: NSRange(location: location, length: 0))
        while line.length > 0, ["\n", "\r"].contains(character(at: NSMaxRange(line) - 1)) { line.length -= 1 }
        return line
    }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        if toggleCheckbox(at: event) { return }
        isTrackingMouse = true
        super.mouseDown(with: event)
        isTrackingMouse = false
        noteCoordinator?.selectionSettled(self)
    }

    private func toggleCheckbox(at event: NSEvent) -> Bool {
        guard let layout = layoutManager, let container = textContainer, let storage = textStorage, storage.length > 0 else { return false }
        var point = convert(event.locationInWindow, from: nil)
        point.x -= textContainerOrigin.x
        point.y -= textContainerOrigin.y
        var fraction: CGFloat = 0
        let glyph = layout.glyphIndex(for: point, in: container, fractionOfDistanceThroughGlyph: &fraction)
        let index = layout.characterIndexForGlyph(at: glyph)
        guard index < storage.length else { return false }
        var marker = NSRange()
        guard storage.attribute(.noteCheckbox, at: index, effectiveRange: &marker) != nil else { return false }
        let rect = layout.boundingRect(forGlyphRange: layout.glyphRange(forCharacterRange: marker, actualCharacterRange: nil), in: container)
        guard rect.insetBy(dx: -2, dy: -2).contains(point) else { return false }
        let open = ns.range(of: "[", options: [], range: marker)
        guard open.location != NSNotFound else { return false }
        let box = NSRange(location: open.location + 1, length: 1)
        replace(box, with: character(at: box.location) == " " ? "x" : " ", select: selectedRange())
        return true
    }

    // MARK: - Formatting keys

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        // The key without Shift or Option applied, so ⇧⌘8 reads as "8" on any layout.
        let key = (event.characters(byApplyingModifiers: []) ?? event.charactersIgnoringModifiers ?? "").lowercased()
        var action: NoteAction?
        if flags == .command {
            switch key {
            case "b": action = .bold
            case "i": action = .italic
            case "e": action = .code
            case "k": action = .link
            case "0", "1", "2", "3": action = .heading(Int(key) ?? 0)
            default: break
            }
        } else if flags == [.command, .shift] {
            switch key {
            case "x": action = .strikethrough
            case ".": action = .quote
            case "7": action = .numbered
            case "8": action = .bullet
            case "9": action = .checkbox
            default: break
            }
        } else if flags == [.command, .option], key == "k" {
            action = .paperLink
        }
        if let action = action {
            run(action)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    func run(_ action: NoteAction) {
        switch action {
        case .bold: toggleWrap("**")
        case .italic: toggleWrap("*")
        case .strikethrough: toggleWrap("~~")
        case .code: toggleWrap("`")
        case .link: insertLink()
        case .heading(let level): setHeading(level)
        case .bullet: toggleList(.bullet)
        case .numbered: toggleList(.numbered)
        case .checkbox: toggleList(.checkbox)
        case .quote: toggleQuote()
        case .paperLink: insertPaperLink()
        case .tag: replace(selectedRange(), with: "#")
        }
    }

    enum ListKind { case bullet, numbered, checkbox }

    private static let anyListMarker = try! NSRegularExpression(
        pattern: "^([ \\t]*)(?:([-*+] \\[[ xX]\\] )|([-*+] )|(\\d+[.)] ))", options: [])

    /// Makes the selected lines a list of this kind, or plain lines if they all already are.
    func toggleList(_ kind: ListKind) {
        let block = ns.paragraphRange(for: selectedRange())
        let text = ns.substring(with: block)
        let hasTrailingBreak = text.hasSuffix("\n")
        var lines = text.components(separatedBy: "\n")
        if hasTrailingBreak { lines.removeLast() }

        func parts(_ line: String) -> (indent: String, body: String, kind: ListKind?) {
            let lineNS = line as NSString
            guard let m = Self.anyListMarker.firstMatch(in: line, range: NSRange(location: 0, length: lineNS.length)) else {
                let indent = String(line.prefix { $0 == " " || $0 == "\t" })
                return (indent, String(line.dropFirst(indent.count)), nil)
            }
            let indent = lineNS.substring(with: m.range(at: 1))
            let body = lineNS.substring(from: m.range.length)
            if m.range(at: 2).location != NSNotFound { return (indent, body, .checkbox) }
            if m.range(at: 3).location != NSNotFound { return (indent, body, .bullet) }
            return (indent, body, .numbered)
        }

        let nonEmpty = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let allAlready = !nonEmpty.isEmpty && nonEmpty.allSatisfy { parts($0).kind == kind }
        var number = 0
        lines = lines.map { line in
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { return line }
            let p = parts(line)
            if allAlready { return p.indent + p.body }
            switch kind {
            case .bullet: return p.indent + "- " + p.body
            case .checkbox: return p.indent + "- [ ] " + p.body
            case .numbered:
                number += 1
                return p.indent + "\(number). " + p.body
            }
        }
        if lines.isEmpty { lines = [""] }
        var updated = lines.joined(separator: "\n")
        // On an empty line, start a new item.
        if nonEmpty.isEmpty && !allAlready {
            updated = kind == .bullet ? "- " : kind == .checkbox ? "- [ ] " : "1. "
        }
        updated += hasTrailingBreak ? "\n" : ""
        let caretEnd = block.location + (updated as NSString).length - (hasTrailingBreak ? 1 : 0)
        replace(block, with: updated, select: NSRange(location: caretEnd, length: 0))
    }

    /// Wraps the selection in [[ ]], or inserts [[ ]] and opens paper suggestions.
    func insertPaperLink() {
        let selection = selectedRange()
        if selection.length > 0 {
            replace(selection, with: "[[" + ns.substring(with: selection) + "]]")
            return
        }
        replace(selection, with: "[[]]", select: NSRange(location: selection.location + 2, length: 0))
        DispatchQueue.main.async { [weak self] in self?.complete(nil) }
    }

    /// Adds or removes a marker around the selection (or at the cursor).
    func toggleWrap(_ marker: String) {
        let selection = selectedRange()
        let m = (marker as NSString).length
        // Markers just outside the selection: remove them.
        if selection.location >= m, NSMaxRange(selection) + m <= ns.length,
           ns.substring(with: NSRange(location: selection.location - m, length: m)) == marker,
           ns.substring(with: NSRange(location: NSMaxRange(selection), length: m)) == marker {
            let outer = NSRange(location: selection.location - m, length: selection.length + 2 * m)
            replace(outer, with: ns.substring(with: selection),
                    select: NSRange(location: selection.location - m, length: selection.length))
            return
        }
        let selected = ns.substring(with: selection)
        // Markers inside the selection: remove them.
        if (selected as NSString).length >= 2 * m, selected.hasPrefix(marker), selected.hasSuffix(marker) {
            let inner = (selected as NSString).substring(with: NSRange(location: m, length: (selected as NSString).length - 2 * m))
            replace(selection, with: inner, select: NSRange(location: selection.location, length: (inner as NSString).length))
            return
        }
        replace(selection, with: marker + selected + marker,
                select: NSRange(location: selection.location + m, length: selection.length))
    }

    func insertLink() {
        let selection = selectedRange()
        let selected = ns.substring(with: selection)
        if selected.hasPrefix("http://") || selected.hasPrefix("https://") {
            replace(selection, with: "[](\(selected))", select: NSRange(location: selection.location + 1, length: 0))
        } else {
            let text = "[\(selected)]()"
            replace(selection, with: text, select: NSRange(location: selection.location + (text as NSString).length - 1, length: 0))
        }
    }

    /// ⌘1–3 set the heading level of the current line; the same level again, or ⌘0, removes it.
    func setHeading(_ level: Int) {
        let selection = selectedRange()
        let line = lineRange(at: selection.location)
        let text = ns.substring(with: line)
        var body = text
        var current = 0
        if let match = text.range(of: "^#{1,6}[ \\t]+", options: .regularExpression) {
            current = text[match].filter { $0 == "#" }.count
            body = String(text[match.upperBound...])
        }
        let newLevel = (level == current) ? 0 : level
        let prefix = newLevel > 0 ? String(repeating: "#", count: newLevel) + " " : ""
        let updated = prefix + body
        let shift = (updated as NSString).length - (text as NSString).length
        replace(line, with: updated, select: NSRange(location: max(line.location, selection.location + shift), length: 0))
    }

    /// ⇧⌘. adds "> " to each selected line, or removes it if every line already has it.
    func toggleQuote() {
        let selection = selectedRange()
        let block = ns.paragraphRange(for: selection)
        let text = ns.substring(with: block)
        let hasTrailingBreak = text.hasSuffix("\n")
        var lines = text.components(separatedBy: "\n")
        if hasTrailingBreak { lines.removeLast() }
        let allQuoted = lines.allSatisfy { $0.hasPrefix(">") || $0.trimmingCharacters(in: .whitespaces).isEmpty }
        lines = lines.map { line in
            if allQuoted {
                if line.hasPrefix("> ") { return String(line.dropFirst(2)) }
                if line.hasPrefix(">") { return String(line.dropFirst(1)) }
                return line
            }
            return line.isEmpty ? line : "> " + line
        }
        let updated = lines.joined(separator: "\n") + (hasTrailingBreak ? "\n" : "")
        replace(block, with: updated, select: NSRange(location: block.location, length: (updated as NSString).length - (hasTrailingBreak ? 1 : 0)))
    }

    // MARK: - Smart lists

    private static let listMarker = try! NSRegularExpression(
        pattern: "^([ \\t]*)(?:([-*+]) \\[[ xX]\\] |([-*+]) |(\\d+)([.)]) |(>) ?)", options: [])

    override func insertNewline(_ sender: Any?) {
        guard !hasMarkedText(), selectedRange().length == 0 else { super.insertNewline(sender); return }
        let caret = selectedRange().location
        let line = lineRange(at: caret)
        let text = ns.substring(with: line)
        let textNS = text as NSString
        guard let match = Self.listMarker.firstMatch(in: text, range: NSRange(location: 0, length: textNS.length)),
              caret - line.location >= match.range.length else {
            super.insertNewline(sender)
            return
        }
        let rest = textNS.substring(from: match.range.length).trimmingCharacters(in: .whitespaces)
        if rest.isEmpty {
            // Return on an empty item ends the list.
            replace(NSRange(location: line.location, length: match.range.length), with: "")
            return
        }
        let indent = textNS.substring(with: match.range(at: 1))
        var next = indent
        if match.range(at: 2).location != NSNotFound {
            next += textNS.substring(with: match.range(at: 2)) + " [ ] "
        } else if match.range(at: 3).location != NSNotFound {
            next += textNS.substring(with: match.range(at: 3)) + " "
        } else if match.range(at: 4).location != NSNotFound {
            let number = Int(textNS.substring(with: match.range(at: 4))) ?? 0
            next += "\(number + 1)" + textNS.substring(with: match.range(at: 5)) + " "
        } else {
            next += "> "
        }
        replace(selectedRange(), with: "\n" + next)
    }

    private func isListLine(_ line: NSRange) -> Bool {
        let text = ns.substring(with: line)
        guard let match = Self.listMarker.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) else { return false }
        return match.range(at: 6).location == NSNotFound   // not a quote
    }

    override func insertTab(_ sender: Any?) {
        let selection = selectedRange()
        let line = lineRange(at: selection.location)
        guard !hasMarkedText(), isListLine(line) else { super.insertTab(sender); return }
        replace(NSRange(location: line.location, length: 0), with: "    ",
                select: NSRange(location: selection.location + 4, length: selection.length))
    }

    override func insertBacktab(_ sender: Any?) {
        let selection = selectedRange()
        let line = lineRange(at: selection.location)
        guard isListLine(line) else { super.insertBacktab(sender); return }
        let text = ns.substring(with: line)
        var remove = 0
        if text.hasPrefix("\t") {
            remove = 1
        } else {
            while remove < 4, remove < text.count, text[text.index(text.startIndex, offsetBy: remove)] == " " { remove += 1 }
        }
        guard remove > 0 else { return }
        replace(NSRange(location: line.location, length: remove), with: "",
                select: NSRange(location: max(line.location, selection.location - remove), length: selection.length))
    }

    // MARK: - Automatic pairs

    private static let pairs = ["(": ")", "[": "]", "`": "`"]

    override func insertText(_ string: Any, replacementRange: NSRange) {
        typedLastChange = true
        guard !isCompleting, !hasMarkedText(), replacementRange.location == NSNotFound,
              let typed = string as? String, (typed as NSString).length == 1 else {
            super.insertText(string, replacementRange: replacementRange)
            return
        }
        let selection = selectedRange()
        let next = character(at: NSMaxRange(selection))
        let previous = character(at: selection.location - 1)

        // Typing a closing character that is already there steps over it.
        if selection.length == 0, [")", "]", "`", "*"].contains(typed), next == typed {
            setSelectedRange(NSRange(location: selection.location + 1, length: 0))
            typedLastChange = false
            return
        }
        if let close = Self.pairs[typed] {
            if selection.length > 0 {
                replace(selection, with: typed + ns.substring(with: selection) + close,
                        select: NSRange(location: selection.location + 1, length: selection.length))
                return
            }
            let nextIsFree = next.isEmpty || next == "\n" || next == " " || next == ")" || next == "]"
            if nextIsFree && !(typed == "`" && previous == "`") {
                replace(selection, with: typed + close, select: NSRange(location: selection.location + 1, length: 0))
                return
            }
        }
        // A second * makes **|** for bold.
        if typed == "*", selection.length == 0, previous == "*", character(at: selection.location - 2) != "*", next != "*" {
            replace(selection, with: "***", select: NSRange(location: selection.location + 1, length: 0))
            return
        }
        super.insertText(string, replacementRange: replacementRange)
    }

    override func deleteBackward(_ sender: Any?) {
        let selection = selectedRange()
        if selection.length == 0, selection.location > 0, !hasMarkedText() {
            let previous = character(at: selection.location - 1)
            let next = character(at: selection.location)
            if let close = Self.pairs[previous], close == next {
                replace(NSRange(location: selection.location - 1, length: 2), with: "")
                return
            }
        }
        super.deleteBackward(sender)
    }

    // MARK: - Completion

    /// What is being completed at the cursor: a citation key after "[[", or a tag after "#".
    func completionContext() -> (kind: CompletionKind, range: NSRange)? {
        let selection = selectedRange()
        guard selection.length == 0 else { return nil }
        let caret = selection.location
        let lineStart = ns.paragraphRange(for: NSRange(location: caret, length: 0)).location
        let before = ns.substring(with: NSRange(location: lineStart, length: caret - lineStart))

        if let open = before.range(of: "[[", options: .backwards) {
            let query = String(before[open.upperBound...])
            if !query.contains("]"), !query.contains("["), query.count <= 60 {
                let length = (query as NSString).length
                return (.paper, NSRange(location: caret - length, length: length))
            }
        }

        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_/-"))
        var start = caret
        while start > lineStart, let scalar = UnicodeScalar(ns.character(at: start - 1)), allowed.contains(scalar) {
            start -= 1
        }
        guard caret > start, start > lineStart, character(at: start - 1) == "#" else { return nil }
        if start - 2 >= lineStart, let scalar = UnicodeScalar(ns.character(at: start - 2)),
           !CharacterSet.whitespaces.contains(scalar) { return nil }
        guard let first = UnicodeScalar(ns.character(at: start)), CharacterSet.letters.contains(first) else { return nil }
        return (.tag, NSRange(location: start, length: caret - start))
    }

    override var rangeForUserCompletion: NSRange {
        completionContext()?.range ?? super.rangeForUserCompletion
    }

    override func completions(forPartialWordRange charRange: NSRange, indexOfSelectedItem index: UnsafeMutablePointer<Int>) -> [String]? {
        guard let context = completionContext(), let parent = noteCoordinator?.parent else { return nil }
        index.pointee = 0
        let query = ns.substring(with: context.range).lowercased()
        switch context.kind {
        case .paper:
            let withKeys = parent.papers.filter { $0.citekey != nil }
            let matches = withKeys.filter { item in
                query.isEmpty
                    || (item.citekey ?? "").lowercased().contains(query)
                    || item.title.lowercased().contains(query)
                    || item.creatorSummary.lowercased().contains(query)
            }
            let ranked = matches.sorted { a, b in
                let aPrefix = (a.citekey ?? "").lowercased().hasPrefix(query)
                let bPrefix = (b.citekey ?? "").lowercased().hasPrefix(query)
                return aPrefix && !bPrefix
            }
            let paperLabels: [String] = ranked.prefix(40).map { item in
                let who = [item.creatorSummary, item.year].filter { !$0.isEmpty }.joined(separator: " ")
                var label = "\(item.citekey ?? "")  —  \(who): \(item.title)"
                if label.count > 90 { label = String(label.prefix(89)) + "…" }
                return label
            }
            // Note names can contain spaces, so they are offered as-is (no "  —  " description).
            let noteLabels: [String] = parent.notes
                .filter { query.isEmpty || $0.linkName.lowercased().contains(query) || $0.title.lowercased().contains(query) }
                .prefix(20)
                .map(\.linkName)
            return noteLabels + paperLabels
        case .tag:
            return parent.tags.filter { $0.lowercased().hasPrefix(query) && $0.lowercased() != query }
        }
    }

    override func insertCompletion(_ word: String, forPartialWordRange charRange: NSRange, movement: Int, isFinal flag: Bool) {
        // Paper suggestions show "key  —  authors: title"; only the key goes into the note.
        let value = word.components(separatedBy: "  —  ").first ?? word
        isCompleting = true
        super.insertCompletion(value, forPartialWordRange: charRange, movement: movement, isFinal: flag)
        isCompleting = false
        guard flag, movement != NSTextMovement.cancel.rawValue else { return }
        let caret = selectedRange().location
        if caret + 2 <= ns.length, ns.substring(with: NSRange(location: caret, length: 2)) == "]]" {
            setSelectedRange(NSRange(location: caret + 2, length: 0))
        }
        noteCoordinator?.selectionSettled(self)
    }
}
