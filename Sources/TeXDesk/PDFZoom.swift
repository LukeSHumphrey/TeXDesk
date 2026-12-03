import SwiftUI
import PDFKit

extension Project {
    func zoomPDF(by factor: CGFloat) {
        guard let v = pdfView, v.document != nil else { return }
        v.autoScales = false
        v.scaleFactor = min(max(v.scaleFactor * factor, v.minScaleFactor), v.maxScaleFactor)
    }

    func zoomPDFActualSize() {
        guard let v = pdfView, v.document != nil else { return }
        v.autoScales = false
        v.scaleFactor = 1
    }

    /// Fit the page width to the pane, and keep fitting as the pane is resized.
    func zoomPDFToFit() {
        guard let v = pdfView else { return }
        v.autoScales = true
        pdfAutoFit = true
        pdfScale = v.scaleFactor
    }
}

/// Small floating zoom control over the PDF.
struct PDFZoomBar: View {
    @ObservedObject var project: Project

    var body: some View {
        HStack(spacing: 2) {
            Button { project.zoomPDF(by: 1 / 1.2) } label: { Image(systemName: "minus.magnifyingglass") }
                .help("Zoom out (⌘−)")
            Button { project.zoomPDFActualSize() } label: {
                Text("\(Int((project.pdfScale * 100).rounded()))%")
                    .monospacedDigit()
                    .frame(minWidth: 44)
            }
            .help("Actual size (⌘0)")
            Button { project.zoomPDF(by: 1.2) } label: { Image(systemName: "plus.magnifyingglass") }
                .help("Zoom in (⌘+)")
            Divider().frame(height: 16)
            Button { project.zoomPDFToFit() } label: { Image(systemName: "arrow.left.and.right.square") }
                .help("Fit width (⌘9)")
                .foregroundStyle(project.pdfAutoFit ? Color.accentColor : Color.primary)
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.regularMaterial, in: Capsule())
        .padding(10)
    }
}
