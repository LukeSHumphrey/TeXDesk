import SwiftUI
import PDFKit
import ScholarCore

/// PDFView that reports ⌘-clicks (for SyncTeX inverse search).
final class SyncPDFView: PDFView {
    var onCommandClick: ((Int, CGPoint) -> Void)?

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command), let doc = document {
            let p = convert(event.locationInWindow, from: nil)
            if let page = page(for: p, nearest: true) {
                let pp = convert(p, to: page)
                let height = page.bounds(for: .mediaBox).height
                // SyncTeX measures from the top-left corner; PDFKit from the bottom-left.
                onCommandClick?(doc.index(for: page) + 1, CGPoint(x: pp.x, y: height - pp.y))
                return
            }
        }
        super.mouseDown(with: event)
    }
}

struct PDFPane: NSViewRepresentable {
    @ObservedObject var project: Project
    @AppStorage("theme") var themeID = "classic"
    @AppStorage("backdropPattern") var patternOverride = "theme"

    final class Coordinator {
        var scaleObserver: NSObjectProtocol?
        deinit { if let o = scaleObserver { NotificationCenter.default.removeObserver(o) } }
        var token: UUID?
        var hitID: UUID?
        var highlight: PDFAnnotation?
        var backdropKey = ""
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> SyncPDFView {
        let view = SyncPDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displaysPageBreaks = true
        view.minScaleFactor = 0.1
        view.maxScaleFactor = 8
        let p = project
        view.onCommandClick = { page, point in p.inverseSearch(page: page, point: point) }
        p.pdfView = view
        context.coordinator.scaleObserver = NotificationCenter.default.addObserver(
            forName: .PDFViewScaleChanged, object: view, queue: .main) { [weak view] _ in
            guard let v = view else { return }
            p.pdfScale = v.scaleFactor
            p.pdfAutoFit = v.autoScales
        }
        return view
    }

    func updateNSView(_ view: SyncPDFView, context: Context) {
        let c = context.coordinator
        let key = themeID + "|" + patternOverride
        if c.backdropKey != key {
            c.backdropKey = key
            view.backgroundColor = Themes.backdropColor(for: Themes.named(themeID), override: patternOverride)
        }
        if c.token != project.pdfReloadToken {
            c.token = project.pdfReloadToken
            reload(view)
        }
        if let hit = project.forwardHit, hit.id != c.hitID {
            c.hitID = hit.id
            show(hit, in: view, coordinator: c)
        }
    }

    /// Reloads the PDF while keeping the page, scroll position and zoom.
    private func reload(_ view: SyncPDFView) {
        guard let url = project.pdfURL, let doc = PDFDocument(url: url) else {
            view.document = nil
            return
        }
        let hadDocument = view.document != nil
        let pageIndex = view.currentPage.flatMap { view.document?.index(for: $0) }
        let point = view.currentDestination?.point
        let autoScales = view.autoScales
        let scale = view.scaleFactor
        view.document = doc
        guard hadDocument else { return }
        // Keep the reader's zoom across recompiles.
        view.autoScales = autoScales
        if !autoScales { view.scaleFactor = scale }
        if let i = pageIndex, let pt = point, i < doc.pageCount, let page = doc.page(at: i) {
            view.go(to: PDFDestination(page: page, at: pt))
        }
    }

    private func show(_ hit: TeX.ForwardHit, in view: PDFView, coordinator c: Coordinator) {
        guard let doc = view.document, hit.page >= 1, hit.page <= doc.pageCount,
              let page = doc.page(at: hit.page - 1) else { return }
        let pageHeight = page.bounds(for: .mediaBox).height
        let rect = CGRect(x: hit.h, y: pageHeight - hit.v,
                          width: max(hit.width, 60), height: max(hit.height, 12)).insetBy(dx: -3, dy: -3)
        if let old = c.highlight { old.page?.removeAnnotation(old) }
        let marker = PDFAnnotation(bounds: rect, forType: .square, withProperties: nil)
        marker.color = NSColor.systemOrange
        marker.interiorColor = NSColor.systemYellow.withAlphaComponent(0.3)
        let border = PDFBorder()
        border.lineWidth = 1
        marker.border = border
        page.addAnnotation(marker)
        c.highlight = marker
        view.go(to: PDFDestination(page: page, at: CGPoint(x: 0, y: min(rect.maxY + 120, pageHeight))))
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            if c.highlight === marker {
                marker.page?.removeAnnotation(marker)
                c.highlight = nil
            }
        }
    }
}

/// Minimal read-only PDF view used by the bibliography-style preview.
struct SimplePDFView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.displayMode = .singlePageContinuous
        v.backgroundColor = NSColor.underPageBackgroundColor
        v.document = PDFDocument(url: url)
        return v
    }

    func updateNSView(_ v: PDFView, context: Context) {
        if v.document?.documentURL != url { v.document = PDFDocument(url: url) }
    }
}
