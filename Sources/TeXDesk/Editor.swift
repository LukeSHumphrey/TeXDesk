import SwiftUI
import AppKit
import ScholarCore

// MARK: - Text view with LaTeX-aware spelling menu

final class LatexTextView: NSTextView {
    var misspelled: [NSRange] = []
    var grammarIssues: [GrammarIssue] = []
    var spellLanguage = "en_GB"
    let spellTag = NSSpellChecker.uniqueSpellDocumentTag()
    var onSpellingChanged: (() -> Void)?
    var onMessage: ((String) -> Void)?
    var onHover: ((NSPoint?) -> Void)?
    weak var index: ProjectIndex?
    private(set) var isCompleting = false
    private var hoverArea: NSTrackingArea?

    // MARK: Context menu (grammar, spelling, citations)

    private func makeItem(_ title: String, _ action: Selector?, _ object: Any?) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.representedObject = object
        if action == nil { item.isEnabled = false }
        return item
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        let point = convert(event.locationInWindow, from: nil)
        let idx = characterIndexForInsertion(at: point)
        let ns = string as NSString
        var items: [NSMenuItem] = []

        if let g = grammarIssues.first(where: { idx >= $0.range.location && idx <= NSMaxRange($0.range) }),
           NSMaxRange(g.range) <= ns.length {
            let msg = g.message.count > 90 ? String(g.message.prefix(88)) + "…" : g.message
            items.append(makeItem(msg, nil, nil))
            for rep in g.replacements {
                items.append(makeItem(rep.isEmpty ? "(delete)" : rep, #selector(tdApplyGuess(_:)), [NSValue(range: g.range), rep] as [Any]))
            }
            items.append(makeItem("Ignore Suggestion", #selector(tdIgnoreGrammar(_:)), NSValue(range: g.range)))
            items.append(NSMenuItem.separator())
        }

        if let range = misspelled.first(where: { idx >= $0.location && idx <= NSMaxRange($0) }), NSMaxRange(range) <= ns.length {
            let word = ns.substring(with: range)
            let guesses = NSSpellChecker.shared.guesses(forWordRange: range, in: string, language: spellLanguage,
                                                        inSpellDocumentWithTag: spellTag) ?? []
            if guesses.isEmpty { items.append(makeItem("No Guesses Found", nil, nil)) }
            for guess in guesses.prefix(6) {
                items.append(makeItem(guess, #selector(tdApplyGuess(_:)), [NSValue(range: range), guess] as [Any]))
            }
            items.append(NSMenuItem.separator())
            items.append(makeItem("Learn “\(word)”", #selector(tdLearn(_:)), word))
            items.append(makeItem("Ignore “\(word)”", #selector(tdIgnore(_:)), word))
            items.append(NSMenuItem.separator())
        }

        if let hit = HoverController.citationKey(at: idx, in: ns) {
            items.append(makeItem("Open Paper for “\(hit.0)”", #selector(tdOpenPaper(_:)), hit.0))
            items.append(makeItem("Show “\(hit.0)” in Zotero", #selector(tdShowInZotero(_:)), hit.0))
            items.append(NSMenuItem.separator())
        }

        for (i, item) in items.enumerated() { menu.insertItem(item, at: i) }
        return menu
    }

    @objc func tdApplyGuess(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [Any], pair.count == 2,
              let range = (pair[0] as? NSValue)?.rangeValue, let guess = pair[1] as? String,
              NSMaxRange(range) <= (string as NSString).length else { return }
        if shouldChangeText(in: range, replacementString: guess) {
            replaceCharacters(in: range, with: guess)
            didChangeText()
        }
    }

    @objc func tdLearn(_ sender: NSMenuItem) {
        guard let w = sender.representedObject as? String else { return }
        NSSpellChecker.shared.learnWord(w)
        onSpellingChanged?()
    }

    @objc func tdIgnore(_ sender: NSMenuItem) {
        guard let w = sender.representedObject as? String else { return }
        NSSpellChecker.shared.ignoreWord(w, inSpellDocumentWithTag: spellTag)
        onSpellingChanged?()
    }

    @objc func tdIgnoreGrammar(_ sender: NSMenuItem) {
        guard let r = (sender.representedObject as? NSValue)?.rangeValue else { return }
        grammarIssues.removeAll { $0.range == r }
        if NSMaxRange(r) <= (string as NSString).length {
            layoutManager?.removeTemporaryAttribute(.underlineStyle, forCharacterRange: r)
            layoutManager?.removeTemporaryAttribute(.underlineColor, forCharacterRange: r)
        }
    }

    @objc func tdOpenPaper(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        Zotero.openPaper(citekey: key) { [weak self] err in if let e = err { self?.onMessage?(e) } }
    }

    @objc func tdShowInZotero(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        Zotero.showInZotero(citekey: key)
    }

    // MARK: Autocomplete

    enum CompletionKind { case command, citation, label, environment, inputFile, graphic }

    private static let argRx = try! NSRegularExpression(pattern:
        #"\\([A-Za-z]*cite[A-Za-z]*|[A-Za-z]*ref|begin|end|input|include|includegraphics|subfile|label)\*?(?:\[[^\]]*\])*\{(?:[^{},]*,\s*)*([^{},\s]*)$"#)
    private static let commandRx = try! NSRegularExpression(pattern: #"\\[A-Za-z@]*$"#)

    /// What is being typed at the cursor, and the range a completion would replace.
    func completionContext() -> (NSRange, CompletionKind)? {
        let ns = string as NSString
        let sel = selectedRange()
        guard sel.length == 0, sel.location <= ns.length else { return nil }
        let cursor = sel.location
        let lineStart = ns.lineRange(for: NSRange(location: cursor, length: 0)).location
        let before = ns.substring(with: NSRange(location: lineStart, length: cursor - lineStart))
        let bns = before as NSString
        let full = NSRange(location: 0, length: bns.length)
        if let m = Self.argRx.firstMatch(in: before, range: full) {
            let cmd = bns.substring(with: m.range(at: 1))
            let partialLength = m.range(at: 2).length
            let range = NSRange(location: cursor - partialLength, length: partialLength)
            if cmd == "label" { return nil }
            if cmd.hasSuffix("cite") || cmd.contains("cite") { return (range, .citation) }
            if cmd.hasSuffix("ref") { return (range, .label) }
            if cmd == "begin" || cmd == "end" { return (range, .environment) }
            if cmd == "includegraphics" { return (range, .graphic) }
            return (range, .inputFile)
        }
        if let m = Self.commandRx.firstMatch(in: before, range: full) {
            return (NSRange(location: lineStart + m.range.location, length: m.range.length), .command)
        }
        return nil
    }

    private func candidates(_ kind: CompletionKind, partial: String) -> [String] {
        let all: [String]
        switch kind {
        case .command:
            let names = ProjectIndex.commonCommands + (index?.userCommands ?? [])
            all = Array(Set(names)).map { "\\" + $0 }
        case .citation:
            all = Array((index?.bib ?? [:]).keys)
        case .label:
            all = Array(Set((index?.labels ?? []).map(\.name)))
        case .environment:
            all = Array(Set(ProjectIndex.commonEnvironments + (index?.userEnvironments ?? [])))
        case .inputFile:
            all = (index?.relativeFiles ?? []).filter { $0.hasSuffix(".tex") }.map { String($0.dropLast(4)) }
        case .graphic:
            let exts = ["pdf", "png", "jpg", "jpeg", "eps", "svg"]
            all = (index?.relativeFiles ?? []).filter { exts.contains(($0 as NSString).pathExtension.lowercased()) }
        }
        let p = partial.lowercased()
        let matches = all.filter { p.isEmpty || $0.lowercased().hasPrefix(p) || (kind != .command && $0.lowercased().contains(p)) }
        return Array(matches.sorted { a, b in
            let ap = a.lowercased().hasPrefix(p), bp = b.lowercased().hasPrefix(p)
            if ap != bp { return ap }
            return a.lowercased() < b.lowercased()
        }.prefix(300))
    }

    func hasCompletions() -> Bool {
        guard let ctx = completionContext() else { return false }
        let kind = ctx.1
        let partial = (string as NSString).substring(with: ctx.0)
        if kind == .command && (partial as NSString).length < 3 { return false }   // "\" plus two letters
        let list = candidates(kind, partial: partial)
        return !list.isEmpty && !(list.count == 1 && list[0] == partial)
    }

    override var rangeForUserCompletion: NSRange {
        completionContext()?.0 ?? super.rangeForUserCompletion
    }

    override func completions(forPartialWordRange charRange: NSRange, indexOfSelectedItem index: UnsafeMutablePointer<Int>) -> [String]? {
        guard let ctx = completionContext(), ctx.0 == charRange else {
            return super.completions(forPartialWordRange: charRange, indexOfSelectedItem: index)
        }
        index.pointee = 0
        return candidates(ctx.1, partial: (string as NSString).substring(with: charRange))
    }

    override func insertCompletion(_ word: String, forPartialWordRange charRange: NSRange, movement: Int, isFinal flag: Bool) {
        isCompleting = !flag
        super.insertCompletion(word, forPartialWordRange: charRange, movement: movement, isFinal: flag)
        if flag { isCompleting = false }
    }

    // MARK: \begin{…} → \end{…}

    override func insertText(_ insertString: Any, replacementRange: NSRange) {
        super.insertText(insertString, replacementRange: replacementRange)
        let typed = (insertString as? String) ?? (insertString as? NSAttributedString)?.string ?? ""
        guard typed == "}", UserDefaults.standard.bool(forKey: "autoCloseEnvironments") else { return }
        let ns = string as NSString
        let cursor = selectedRange().location
        let lineStart = ns.lineRange(for: NSRange(location: cursor, length: 0)).location
        let before = ns.substring(with: NSRange(location: lineStart, length: cursor - lineStart))
        guard let env = Project.firstCapture(#"\\begin\{([^}]+)\}$"#, in: before) else { return }
        // Skip if this environment is already closed further on.
        let after = ns.substring(with: NSRange(location: cursor, length: min(6000, ns.length - cursor)))
        if let endR = after.range(of: "\\end{\(env)}"), !after[..<endR.lowerBound].contains("\\begin{\(env)}") { return }
        let indent = String(before.prefix(while: { $0 == " " || $0 == "\t" }))
        let insertion = "\n" + indent + "  \n" + indent + "\\end{\(env)}"
        let target = NSRange(location: cursor, length: 0)
        if shouldChangeText(in: target, replacementString: insertion) {
            replaceCharacters(in: target, with: insertion)
            didChangeText()
            setSelectedRange(NSRange(location: cursor + 1 + (indent as NSString).length + 2, length: 0))
        }
    }

    // MARK: Hover

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = hoverArea { removeTrackingArea(a) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                               owner: self, userInfo: nil)
        addTrackingArea(a)
        hoverArea = a
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        onHover?(convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onHover?(nil)
    }
}

// MARK: - Syntax highlighting

enum LatexHighlighter {
    enum Role { case math, command, environment, citation, comment }

    static var theme: Theme = Themes.all[0]
    static var fontSize: CGFloat = 13
    static var font: NSFont { NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular) }
    static var boldFont: NSFont { NSFont.monospacedSystemFont(ofSize: fontSize, weight: .bold) }

    private static func rx(_ p: String, _ o: NSRegularExpression.Options = []) -> NSRegularExpression {
        try! NSRegularExpression(pattern: p, options: o)
    }

    // Later rules override earlier ones.
    private static let rules: [(NSRegularExpression, Role)] = [
        (rx(#"\$\$[\s\S]*?\$\$|(?<!\\)\$(?:\\.|[^$\\])*\$|\\\[[\s\S]*?\\\]|\\\([\s\S]*?\\\)"#), .math),
        (rx(#"\\[A-Za-z@]+\*?|\\."#), .command),
        (rx(#"\\(?:begin|end)\s*\{[^}]*\}"#), .environment),
        (rx(#"\\[A-Za-z]*cite[A-Za-z]*\*?(?:\[[^\]]*\])*\{[^}]*\}|\\(?:ref|eqref|autoref|cref|Cref|label|pageref)\{[^}]*\}"#), .citation),
        (rx(#"(?<!\\)%.*$"#, [.anchorsMatchLines]), .comment),
    ]

    static func color(_ role: Role) -> NSColor {
        switch role {
        case .math: return theme.math
        case .command: return theme.command
        case .environment: return theme.environment
        case .citation: return theme.citation
        case .comment: return theme.comment
        }
    }
    private static let sectionRx = rx(#"\\(?:part|chapter|section|subsection|subsubsection|paragraph)\*?(?:\[[^\]]*\])?\{[^}]*\}"#)

    static func apply(_ ts: NSTextStorage) {
        let full = NSRange(location: 0, length: ts.length)
        let s = ts.string
        ts.beginEditing()
        ts.setAttributes([.font: font, .foregroundColor: theme.text], range: full)
        sectionRx.enumerateMatches(in: s, range: full) { m, _, _ in
            if let r = m?.range { ts.addAttribute(.font, value: boldFont, range: r) }
        }
        for (regex, role) in rules {
            let c = color(role)
            regex.enumerateMatches(in: s, range: full) { m, _, _ in
                if let r = m?.range { ts.addAttribute(.foregroundColor, value: c, range: r) }
            }
        }
        ts.endEditing()
    }
}

// MARK: - Line numbers

final class LineNumberRuler: NSRulerView {
    weak var textView: NSTextView?

    init(textView: NSTextView, scrollView: NSScrollView) {
        self.textView = textView
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = 44
        NotificationCenter.default.addObserver(self, selector: #selector(refresh),
                                               name: NSText.didChangeNotification, object: textView)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh),
                                               name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc func refresh() { needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        LatexHighlighter.theme.gutterBackground.setFill()
        dirtyRect.fill()
        drawHashMarksAndLabels(in: dirtyRect)
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let tv = textView, let lm = tv.layoutManager, let tc = tv.textContainer else { return }
        let ns = tv.string as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: max(LatexHighlighter.fontSize - 3, 9), weight: .regular),
            .foregroundColor: LatexHighlighter.theme.gutterText,
        ]
        if ns.length == 0 { return }
        let visibleGlyphs = lm.glyphRange(forBoundingRect: tv.visibleRect, in: tc)
        let visibleChars = lm.characterRange(forGlyphRange: visibleGlyphs, actualGlyphRange: nil)

        // Line number of the first visible line.
        var line = 1
        var idx = 0
        while idx < visibleChars.location {
            let r = ns.lineRange(for: NSRange(location: idx, length: 0))
            if NSMaxRange(r) > visibleChars.location { break }
            idx = NSMaxRange(r)
            line += 1
        }

        while idx < ns.length && idx <= NSMaxRange(visibleChars) {
            let lr = ns.lineRange(for: NSRange(location: idx, length: 0))
            let glyph = lm.glyphIndexForCharacter(at: lr.location)
            let frag = lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let y = convert(NSPoint(x: 0, y: frag.minY + tv.textContainerOrigin.y), from: tv).y
            let label = "\(line)" as NSString
            let size = label.size(withAttributes: attrs)
            label.draw(at: NSPoint(x: ruleThickness - size.width - 8, y: y + (frag.height - size.height) / 2),
                       withAttributes: attrs)
            line += 1
            if lr.length == 0 { break }
            idx = NSMaxRange(lr)
        }
    }
}

// MARK: - SwiftUI wrapper

struct EditorView: NSViewRepresentable {
    @ObservedObject var project: Project
    @AppStorage("spellLanguage") var spellLanguage = "en_GB"
    @AppStorage("spellEnabled") var spellEnabled = true
    @AppStorage("editorFontSize") var fontSize = 13.0
    @AppStorage("theme") var themeID = "classic"

    func makeCoordinator() -> Coordinator { Coordinator(project: project) }

    func makeNSView(context: Context) -> NSScrollView {
        // Explicit TextKit 1 stack: the spelling underline and line numbers use NSLayoutManager.
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layout.addTextContainer(container)

        let tv = LatexTextView(frame: .zero, textContainer: container)
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = false   // replaced by LaTeX-aware checking below
        tv.isGrammarCheckingEnabled = false
        tv.isAutomaticLinkDetectionEnabled = false
        tv.smartInsertDeleteEnabled = false
        tv.usesFindBar = true
        tv.isIncrementalSearchingEnabled = true
        tv.textContainerInset = NSSize(width: 6, height: 10)
        LatexHighlighter.fontSize = CGFloat(fontSize)
        tv.font = LatexHighlighter.font
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.minSize = NSSize(width: 0, height: 0)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.spellLanguage = spellLanguage
        tv.delegate = context.coordinator

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        scroll.documentView = tv
        scroll.contentView.postsBoundsChangedNotifications = true
        let ruler = LineNumberRuler(textView: tv, scrollView: scroll)
        scroll.verticalRulerView = ruler
        scroll.hasVerticalRuler = true
        scroll.rulersVisible = true

        let coordinator = context.coordinator
        coordinator.textView = tv
        coordinator.themeID = themeID
        Self.applyTheme(Themes.named(themeID), to: tv, scroll: scroll)
        tv.onSpellingChanged = { [weak coordinator] in coordinator?.scheduleSpell(delay: 0) }
        tv.index = project.index
        let p = project
        tv.onMessage = { msg in p.alertMessage = msg }
        coordinator.hover.textView = tv
        coordinator.hover.project = project
        tv.onHover = { [weak coordinator] point in coordinator?.hover.mouseMoved(to: point) }
        project.editor = tv
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let c = context.coordinator
        guard let tv = c.textView else { return }
        var respell = false

        if c.language != spellLanguage || c.spellEnabled != spellEnabled {
            c.language = spellLanguage
            c.spellEnabled = spellEnabled
            tv.spellLanguage = spellLanguage
            respell = true
        }
        if c.fontSize != fontSize {
            c.fontSize = fontSize
            LatexHighlighter.fontSize = CGFloat(fontSize)
            tv.typingAttributes = [.font: LatexHighlighter.font, .foregroundColor: LatexHighlighter.theme.text]
            if let ts = tv.textStorage { LatexHighlighter.apply(ts) }
            scroll.verticalRulerView?.needsDisplay = true
        }
        if c.themeID != themeID {
            c.themeID = themeID
            Self.applyTheme(Themes.named(themeID), to: tv, scroll: scroll)
        }
        if c.token != project.documentToken {
            c.token = project.documentToken
            c.clearGrammar()
            c.hover.close()
            tv.string = project.initialText
            tv.undoManager?.removeAllActions()
            if let ts = tv.textStorage { LatexHighlighter.apply(ts) }
            tv.setSelectedRange(NSRange(location: 0, length: 0))
            tv.scrollRangeToVisible(NSRange(location: 0, length: 0))
            scroll.verticalRulerView?.needsDisplay = true
            respell = true
        }
        if let sel = project.pendingSelection {
            let p = project
            DispatchQueue.main.async {
                p.pendingSelection = nil
                let len = (tv.string as NSString).length
                let loc = min(sel.location, len)
                let r = NSRange(location: loc, length: min(sel.length, len - loc))
                tv.setSelectedRange(r)
                tv.scrollRangeToVisible(r)
                tv.showFindIndicator(for: r)
                tv.window?.makeFirstResponder(tv)
            }
        }
        if respell {
            c.scheduleSpell(delay: 0.05)
            c.scheduleGrammar(delay: 0.5)
        }
    }

    static func applyTheme(_ theme: Theme, to tv: LatexTextView, scroll: NSScrollView) {
        LatexHighlighter.theme = theme
        tv.drawsBackground = true
        tv.backgroundColor = theme.editorBackground
        scroll.backgroundColor = theme.editorBackground
        tv.insertionPointColor = theme.cursor
        tv.selectedTextAttributes = [.backgroundColor: theme.selection]
        tv.typingAttributes = [.font: LatexHighlighter.font, .foregroundColor: theme.text]
        if let ts = tv.textStorage { LatexHighlighter.apply(ts) }
        scroll.verticalRulerView?.needsDisplay = true
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        let project: Project
        weak var textView: LatexTextView?
        var token: UUID?
        var themeID = ""
        var language = ""
        var spellEnabled = true
        var fontSize = 13.0
        let hover = HoverController()
        private var highlightWork: DispatchWorkItem?
        private var spellWork: DispatchWorkItem?
        private var grammarWork: DispatchWorkItem?
        private var lastTyped = ""
        private var grammarErrorShown = false

        init(project: Project) { self.project = project }

        func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?) -> Bool {
            lastTyped = replacementString ?? ""
            return true
        }

        /// Keeps the Notes tab on the paper whose citation the cursor is in.
        func textViewDidChangeSelection(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            let location = tv.selectedRange().location
            guard let key = HoverController.citationKey(at: location, in: tv.string as NSString)?.0,
                  key != project.noteCitation else { return }
            DispatchQueue.main.async { [project] in project.noteCitation = key }
        }

        func textDidChange(_ notification: Notification) {
            if !project.isDirty { project.isDirty = true }
            project.scheduleAutosave()
            hover.close()
            scheduleHighlight()
            scheduleSpell()
            clearGrammar()
            scheduleGrammar()
            project.scheduleReindex()
            maybeAutocomplete()
        }

        /// Opens the completion list while typing a command, a citation key, a label, etc.
        private func maybeAutocomplete() {
            guard let tv = textView, !tv.isCompleting, UserDefaults.standard.bool(forKey: "autoComplete") else { return }
            let typed = lastTyped
            guard (typed as NSString).length == 1,
                  let c = typed.unicodeScalars.first,
                  CharacterSet.alphanumerics.contains(c) || "{,:-_".unicodeScalars.contains(c) else { return }
            guard tv.hasCompletions() else { return }
            DispatchQueue.main.async { [weak tv] in
                guard let tv = tv, !tv.isCompleting else { return }
                tv.complete(nil)
            }
        }

        // MARK: Grammar (LanguageTool)

        func clearGrammar() {
            guard let tv = textView, !tv.grammarIssues.isEmpty, let lm = tv.layoutManager else { return }
            let full = NSRange(location: 0, length: (tv.string as NSString).length)
            lm.removeTemporaryAttribute(.underlineStyle, forCharacterRange: full)
            lm.removeTemporaryAttribute(.underlineColor, forCharacterRange: full)
            tv.grammarIssues = []
        }

        func scheduleGrammar(delay: Double = 2.5) {
            grammarWork?.cancel()
            guard UserDefaults.standard.bool(forKey: "grammarEnabled") else { return }
            let work = DispatchWorkItem { [weak self] in self?.runGrammar() }
            grammarWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }

        private func runGrammar() {
            guard let tv = textView, let file = project.openFile, file.pathExtension.lowercased() == "tex" else { return }
            let snapshot = tv.string
            let masked = LatexSpell.mask(snapshot)
            let lang = language.isEmpty ? "en-GB" : language.replacingOccurrences(of: "_", with: "-")
            let server = UserDefaults.standard.string(forKey: "grammarServer") ?? "http://localhost:8081"
            LanguageTool.check(text: masked, language: lang, server: server) { [weak self] result in
                guard let self = self, let tv = self.textView, tv.string == snapshot, let lm = tv.layoutManager else { return }
                switch result {
                case .failure(let e):
                    if !self.grammarErrorShown {
                        self.grammarErrorShown = true
                        self.project.status = "Grammar check unavailable: \(e.localizedDescription)"
                    }
                case .success(let issues):
                    self.grammarErrorShown = false
                    let length = (snapshot as NSString).length
                    let valid = issues.filter { NSMaxRange($0.range) <= length && $0.range.length > 0 }
                    tv.grammarIssues = valid
                    let style = NSUnderlineStyle.thick.rawValue | NSUnderlineStyle.patternDot.rawValue
                    for g in valid {
                        lm.addTemporaryAttribute(.underlineStyle, value: style, forCharacterRange: g.range)
                        lm.addTemporaryAttribute(.underlineColor, value: NSColor.systemBlue, forCharacterRange: g.range)
                    }
                }
            }
        }

        func scheduleHighlight() {
            highlightWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let ts = self?.textView?.textStorage else { return }
                LatexHighlighter.apply(ts)
            }
            highlightWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
        }

        func scheduleSpell(delay: Double = 0.6) {
            spellWork?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.runSpell() }
            spellWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }

        private func runSpell() {
            guard let tv = textView, let lm = tv.layoutManager else { return }
            let full = NSRange(location: 0, length: (tv.string as NSString).length)
            lm.removeTemporaryAttribute(.spellingState, forCharacterRange: full)
            guard spellEnabled else { tv.misspelled = []; return }
            let cursor = tv.selectedRange().location
            let ranges = LatexSpell.misspelledRanges(in: tv.string, language: language, tag: tv.spellTag)
                .filter { NSMaxRange($0) != cursor }   // don't flag the word being typed
            tv.misspelled = ranges
            for r in ranges {
                // 1 == NSSpellingStateSpellingFlag: draws the standard red underline.
                lm.addTemporaryAttribute(.spellingState, value: 1, forCharacterRange: r)
            }
        }
    }
}
