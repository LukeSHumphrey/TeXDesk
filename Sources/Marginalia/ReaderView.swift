import SwiftUI
import PDFKit
import ScholarCore

extension Notification.Name {
    static let highlightSelection = Notification.Name("MarginaliaHighlightSelection")
}

/// PDFView with "Highlight Selection" and "Remove Highlight" at the top of its context menu.
final class ReaderPDFView: PDFView {
    var onHighlight: (() -> Void)?
    var onRemoveHighlight: ((String) -> Void)?
    private var highlightUnderMenu: String?

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        var index = 0
        if let selection = currentSelection, !(selection.string ?? "").isEmpty {
            let item = NSMenuItem(title: "Highlight Selection", action: #selector(highlightFromMenu), keyEquivalent: "")
            item.target = self
            menu.insertItem(item, at: index)
            index += 1
        }
        highlightUnderMenu = highlightID(at: event)
        if highlightUnderMenu != nil {
            let item = NSMenuItem(title: "Remove Highlight", action: #selector(removeFromMenu), keyEquivalent: "")
            item.target = self
            menu.insertItem(item, at: index)
            index += 1
        }
        if index > 0 { menu.insertItem(.separator(), at: index) }
        return menu
    }

    /// Id of the Marginalia highlight under the mouse, if any.
    private func highlightID(at event: NSEvent) -> String? {
        let point = convert(event.locationInWindow, from: nil)
        guard let page = page(for: point, nearest: false) else { return nil }
        let pagePoint = convert(point, to: page)
        for annotation in page.annotations.reversed() {
            guard let name = annotation.userName, name.hasPrefix("marginalia:"),
                  annotation.bounds.contains(pagePoint) else { continue }
            return String(name.dropFirst("marginalia:".count))
        }
        return nil
    }

    @objc private func highlightFromMenu() {
        onHighlight?()
    }

    @objc private func removeFromMenu() {
        if let id = highlightUnderMenu { onRemoveHighlight?(id) }
        highlightUnderMenu = nil
    }
}

/// Shows the paper and draws the highlights stored in its note. Highlights are added to the
/// view only; the PDF file itself is never written.
struct PDFReader: NSViewRepresentable {
    let url: URL
    @ObservedObject var session: ItemSession
    let color: String
    let themeID: String
    let pattern: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> ReaderPDFView {
        let view = ReaderPDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displaysPageBreaks = true
        let coordinator = context.coordinator
        coordinator.view = view
        coordinator.session = session
        view.onHighlight = { [weak coordinator] in coordinator?.highlightSelection(fromMenu: true) }
        view.onRemoveHighlight = { [weak coordinator] id in coordinator?.session?.removeHighlight(id: id) }
        coordinator.observePageChanges(of: view)
        coordinator.load(url)
        return view
    }

    func updateNSView(_ view: ReaderPDFView, context: Context) {
        let coordinator = context.coordinator
        coordinator.session = session
        coordinator.color = color
        let backdropKey = themeID + "|" + pattern
        if coordinator.backdropKey != backdropKey {
            coordinator.backdropKey = backdropKey
            view.backgroundColor = Themes.backdropColor(for: Themes.named(themeID), override: pattern)
        }
        if coordinator.loadedURL != url { coordinator.load(url) }
        coordinator.syncAnnotations(session.highlights)
        if let request = session.pageRequest, request != coordinator.lastPageRequest {
            coordinator.lastPageRequest = request
            coordinator.go(toPage: request.page)
        }
    }

    final class Coordinator: NSObject {
        weak var view: ReaderPDFView?
        weak var session: ItemSession?
        var color = "yellow"
        var loadedURL: URL?
        var backdropKey = ""
        var lastPageRequest: PageRequest?
        /// Annotations currently drawn, keyed by highlight id and colour.
        private var shown: [String: [PDFAnnotation]] = [:]
        private var observer: NSObjectProtocol?
        private var pageObserver: NSObjectProtocol?

        override init() {
            super.init()
            observer = NotificationCenter.default.addObserver(forName: .highlightSelection, object: nil, queue: .main) { [weak self] _ in
                self?.highlightSelection(fromMenu: false)
            }
        }

        deinit {
            if let observer = observer { NotificationCenter.default.removeObserver(observer) }
            if let pageObserver = pageObserver { NotificationCenter.default.removeObserver(pageObserver) }
        }

        /// Remembers the page being read, so changing the layout (which rebuilds this view) keeps your place.
        func observePageChanges(of view: PDFView) {
            pageObserver = NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: view, queue: .main) { [weak self, weak view] _ in
                guard let view = view, let page = view.currentPage, let document = view.document else { return }
                let number = document.index(for: page) + 1
                self?.session?.currentPage = number
                self?.session?.onPageViewed?(number, document.pageCount)
            }
        }

        func load(_ url: URL) {
            loadedURL = url
            shown = [:]
            guard let view = view else { return }
            let resumePage = session?.currentPage ?? 1
            if let document = PDFDocument(url: url) {
                view.document = document
                if resumePage > 1 {
                    DispatchQueue.main.async { [weak self] in self?.go(toPage: resumePage) }
                }
            } else {
                view.document = nil
                DispatchQueue.main.async { [weak self] in self?.session?.pdfCouldNotOpen() }
            }
        }

        func syncAnnotations(_ highlights: [Highlight]) {
            guard let document = view?.document else { return }
            var wanted: [String: Highlight] = [:]
            for highlight in highlights { wanted[highlight.id + "|" + highlight.color] = highlight }

            for (key, annotations) in shown where wanted[key] == nil {
                for annotation in annotations { annotation.page?.removeAnnotation(annotation) }
                shown[key] = nil
            }
            for (key, highlight) in wanted where shown[key] == nil {
                var made: [PDFAnnotation] = []
                for r in highlight.rects {
                    guard r.page >= 1, r.page <= document.pageCount, let page = document.page(at: r.page - 1) else { continue }
                    let annotation = PDFAnnotation(bounds: r.rect, forType: .highlight, withProperties: nil)
                    annotation.color = Self.color(named: highlight.color)
                    annotation.userName = "marginalia:" + highlight.id
                    page.addAnnotation(annotation)
                    made.append(annotation)
                }
                shown[key] = made
            }
        }

        func highlightSelection(fromMenu: Bool) {
            guard let view = view, let document = view.document else { return }
            // The menu command reaches every reader; only the one in the front window acts on it.
            if !fromMenu && view.window?.isKeyWindow != true { return }
            guard let selection = view.currentSelection else { NSSound.beep(); return }
            let text = Self.clean(selection.string ?? "")
            guard !text.isEmpty else { NSSound.beep(); return }

            var rects: [HighlightRect] = []
            for line in selection.selectionsByLine() {
                for page in line.pages {
                    let b = line.bounds(for: page)
                    guard b.width > 0.5, b.height > 0.5 else { continue }
                    rects.append(HighlightRect(page: document.index(for: page) + 1,
                                               x: Double(b.minX), y: Double(b.minY),
                                               width: Double(b.width), height: Double(b.height)))
                }
            }
            guard !rects.isEmpty else { NSSound.beep(); return }
            session?.addHighlight(text: text, rects: rects, color: color)
            view.clearSelection()
        }

        func go(toPage number: Int) {
            guard let view = view, let document = view.document,
                  number >= 1, number <= document.pageCount,
                  let page = document.page(at: number - 1) else { return }
            view.go(to: page)
        }

        /// Joins the selected lines into one paragraph, undoing line-break hyphenation.
        static func clean(_ s: String) -> String {
            var text = s.replacingOccurrences(of: "\r", with: "\n")
            text = text.replacingOccurrences(of: "\u{00AD}", with: "")
            text = text.replacingOccurrences(of: "-\n(?=[a-z])", with: "", options: .regularExpression)
            text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        static func color(named name: String) -> NSColor {
            HighlightPalette.pdf(named: name)
        }
    }
}
