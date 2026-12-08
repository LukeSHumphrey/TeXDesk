import AppKit
import SwiftUI
import PDFKit
import ScholarCore

/// Renders a maths snippet to an image with pdflatex + standalone (cached).
enum MathRenderer {
    private static var cache: [String: NSImage] = [:]   // main thread only

    static func render(_ math: String, macros: String, completion: @escaping (NSImage?, String?) -> Void) {
        let key = macros + "\u{0}" + math
        if let img = cache[key] { completion(img, nil); return }
        DispatchQueue.global(qos: .userInitiated).async {
            var result = renderSync(math, macros: macros)
            if result.0 == nil && !macros.isEmpty { result = renderSync(math, macros: "") }   // a macro line may be the problem
            let final = result
            DispatchQueue.main.async {
                if let img = final.0 { cache[key] = img }
                completion(final.0, final.1)
            }
        }
    }

    private static func renderSync(_ math: String, macros: String) -> (NSImage?, String?) {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("TeXDeskMath/" + String(UInt(bitPattern: (macros + math).hashValue), radix: 36))
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let source = """
        \\documentclass[preview,border=4pt,varwidth=15cm]{standalone}
        \\usepackage{amsmath,amssymb,amsfonts,mathtools,bm}
        \(macros)
        \\begin{document}
        \(math)
        \\end{document}

        """
        try? source.write(to: dir.appendingPathComponent("m.tex"), atomically: true, encoding: .utf8)
        let r = TeX.run("pdflatex", ["-interaction=nonstopmode", "-halt-on-error", "m.tex"], cwd: dir)
        guard r.status == 0, let pdf = PDFDocument(url: dir.appendingPathComponent("m.pdf")), let page = pdf.page(at: 0) else {
            let err = r.output.components(separatedBy: "\n").first(where: { $0.hasPrefix("!") }) ?? "Couldn't render this maths."
            return (nil, err)
        }
        let size = page.bounds(for: .cropBox).size
        let img = page.thumbnail(of: NSSize(width: size.width * 3, height: size.height * 3), for: .cropBox)
        img.size = NSSize(width: size.width * 1.5, height: size.height * 1.5)
        return (img, nil)
    }
}

/// Shows a popover for the maths or citation under the mouse.
final class HoverController {
    weak var textView: LatexTextView?
    weak var project: Project?
    private var popover: NSPopover?
    private var shownRange: NSRange?
    private var pending: DispatchWorkItem?
    private var closeWork: DispatchWorkItem?

    enum Target {
        case math(NSRange, String)
        case citation(NSRange, String)
    }

    static let mathRx = try! NSRegularExpression(pattern: #"\\begin\{(equation|align|gather|multline|flalign|alignat|eqnarray)(\*?)\}[\s\S]*?\\end\{\1\2\}|\$\$[\s\S]*?\$\$|\\\[[\s\S]*?\\\]|\\\([\s\S]*?\\\)|(?<!\\)\$(?:\\.|[^$\\])+\$"#)
    static let citeRx = try! NSRegularExpression(pattern: #"\\[A-Za-z]*cite[A-Za-z]*\*?(?:\s*\[[^\]]*\])*\s*\{([^}]*)\}"#)

    func mouseMoved(to point: NSPoint?) {
        pending?.cancel()
        guard UserDefaults.standard.bool(forKey: "hoverPreview"), let point = point, let tv = textView,
              let idx = Self.characterIndex(at: point, in: tv) else {
            scheduleClose()
            return
        }
        if let r = shownRange, idx >= r.location && idx <= NSMaxRange(r) {
            closeWork?.cancel()
            return
        }
        scheduleClose()
        let work = DispatchWorkItem { [weak self] in self?.show(at: idx) }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
    }

    func close() {
        pending?.cancel()
        closeWork?.cancel()
        closeWork = nil
        popover?.close()
        popover = nil
        shownRange = nil
    }

    static func characterIndex(at point: NSPoint, in tv: NSTextView) -> Int? {
        guard let lm = tv.layoutManager, let tc = tv.textContainer, lm.numberOfGlyphs > 0 else { return nil }
        let p = NSPoint(x: point.x - tv.textContainerOrigin.x, y: point.y - tv.textContainerOrigin.y)
        var fraction: CGFloat = 0
        let gi = lm.glyphIndex(for: p, in: tc, fractionOfDistanceThroughGlyph: &fraction)
        guard gi < lm.numberOfGlyphs else { return nil }
        let rect = lm.boundingRect(forGlyphRange: NSRange(location: gi, length: 1), in: tc)
        guard rect.insetBy(dx: -2, dy: -2).contains(p) else { return nil }
        return lm.characterIndexForGlyph(at: gi)
    }

    /// The citation key at `idx` (the key under the pointer, or the command's first key).
    static func citationKey(at idx: Int, in text: NSString) -> (String, NSRange)? {
        guard idx <= text.length else { return nil }
        let line = text.lineRange(for: NSRange(location: min(idx, text.length), length: 0))
        let lineStr = text.substring(with: line)
        for m in citeRx.matches(in: lineStr, range: NSRange(location: 0, length: (lineStr as NSString).length)) {
            let whole = NSRange(location: m.range.location + line.location, length: m.range.length)
            guard idx >= whole.location && idx < NSMaxRange(whole) else { continue }
            let keysRange = NSRange(location: m.range(at: 1).location + line.location, length: m.range(at: 1).length)
            var start = keysRange.location
            var first: (String, NSRange)?
            for part in text.substring(with: keysRange).components(separatedBy: ",") {
                let len = (part as NSString).length
                let pr = NSRange(location: start, length: len)
                let key = part.trimmingCharacters(in: .whitespacesAndNewlines)
                if !key.isEmpty {
                    if idx >= pr.location && idx <= NSMaxRange(pr) { return (key, pr) }
                    if first == nil { first = (key, whole) }
                }
                start += len + 1
            }
            return first
        }
        return nil
    }

    static func target(at idx: Int, in text: NSString) -> Target? {
        if let hit = citationKey(at: idx, in: text) { return .citation(hit.1, hit.0) }
        let start = max(0, idx - 4000)
        let window = NSRange(location: start, length: min(text.length, idx + 4000) - start)
        let s = text.substring(with: window)
        for m in mathRx.matches(in: s, range: NSRange(location: 0, length: (s as NSString).length)) {
            let r = NSRange(location: m.range.location + start, length: m.range.length)
            if idx >= r.location && idx < NSMaxRange(r) { return .math(r, text.substring(with: r)) }
            if r.location > idx { break }
        }
        return nil
    }

    private func show(at idx: Int) {
        guard let tv = textView, let project = project else { return }
        let ns = tv.string as NSString
        guard idx < ns.length, let target = Self.target(at: idx, in: ns) else { close(); return }
        switch target {
        case .citation(let r, let key):
            let view = CitationCard(key: key, entry: project.index.bib[key]) { [weak project] in
                project?.noteCitation = key
                UserDefaults.standard.set("notes", forKey: "sidebarMode")
            }
            present(AnyView(view), at: r)
        case .math(let r, let math):
            let view = MathPreview(math: math, macros: project.index.macroPreamble)
            present(AnyView(view), at: r)
        }
    }

    private func present(_ view: AnyView, at range: NSRange) {
        guard let tv = textView, let lm = tv.layoutManager, let tc = tv.textContainer, tv.window != nil else { return }
        close()
        let ns = tv.string as NSString
        let firstLine = NSIntersectionRange(range, ns.lineRange(for: NSRange(location: range.location, length: 0)))
        let glyphs = lm.glyphRange(forCharacterRange: firstLine.length > 0 ? firstLine : range, actualCharacterRange: nil)
        var rect = lm.boundingRect(forGlyphRange: glyphs, in: tc)
        rect.origin.x += tv.textContainerOrigin.x
        rect.origin.y += tv.textContainerOrigin.y
        let host = NSHostingController(rootView: view)
        host.sizingOptions = .preferredContentSize
        let pop = NSPopover()
        pop.contentViewController = host
        pop.behavior = .semitransient
        pop.animates = false
        pop.show(relativeTo: rect, of: tv, preferredEdge: .maxY)
        popover = pop
        shownRange = range
    }

    private func scheduleClose() {
        guard popover != nil else { return }
        if let w = closeWork, !w.isCancelled { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, let pop = self.popover else { return }
            // Keep it open while the pointer is over the popover (so its buttons can be clicked).
            if let win = pop.contentViewController?.view.window,
               win.frame.insetBy(dx: -8, dy: -8).contains(NSEvent.mouseLocation) {
                self.closeWork = nil
                self.scheduleClose()
                return
            }
            self.close()
        }
        closeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }
}

struct CitationCard: View {
    let key: String
    let entry: BibEntry?
    /// Shows this paper in the sidebar's Notes tab.
    var onOpenNotes: (() -> Void)? = nil
    @ViewState private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let e = entry {
                Text(e.title.isEmpty ? key : e.title)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                if !e.fullAuthors.isEmpty {
                    Text(e.fullAuthors)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                let details = [e.venue, e.year].filter { !$0.isEmpty }.joined(separator: " · ")
                if !details.isEmpty {
                    Text(details).font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text("“\(key)” isn't in your .bib files.").font(.callout)
            }
            let note = CitationNote.load(citekey: key)
            HStack(spacing: 6) {
                Image(systemName: "note.text").foregroundStyle(.secondary)
                Text(noteLine(note))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let label = note.readingLabel {
                    Text(label)
                        .font(.caption)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.secondary.opacity(0.15)))
                }
            }
            HStack {
                if let open = onOpenNotes {
                    Button("Notes") { open() }
                        .help("Show your notes on this paper in the sidebar")
                }
                Button("Open PDF") {
                    message = "Opening…"
                    Zotero.openPaper(citekey: key) { err in message = err ?? "" }
                }
                .help("Open the paper in Marginalia, or in your PDF viewer if Marginalia isn't installed")
                Button("Show in Zotero") { Zotero.showInZotero(citekey: key) }
                Spacer()
                Text(key).font(.caption.monospaced()).foregroundStyle(.tertiary)
            }
            .controlSize(.small)
            if !message.isEmpty {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(width: 380, alignment: .leading)
    }

    private func noteLine(_ note: CitationNote) -> String {
        guard note.exists else { return "No notes yet" }
        switch note.highlights.count {
        case 0: return "Note"
        case 1: return "Note · 1 highlight"
        default: return "Note · \(note.highlights.count) highlights"
        }
    }
}

struct MathPreview: View {
    let math: String
    let macros: String
    @ViewState private var image: NSImage? = nil
    @ViewState private var error: String? = nil

    var body: some View {
        Group {
            if let img = image {
                let w = min(img.size.width, 640)
                let h = img.size.width > 0 ? img.size.height * w / img.size.width : img.size.height
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: w, height: h)
                    .padding(8)
                    .background(Color.white)
            } else if let e = error {
                Text(e).font(.caption).padding(10).frame(maxWidth: 360)
            } else {
                ProgressView().controlSize(.small).padding(14)
            }
        }
        .onAppear {
            MathRenderer.render(math, macros: macros) { img, err in
                image = img
                error = img == nil ? (err ?? "Couldn't render this maths.") : nil
            }
        }
    }
}
