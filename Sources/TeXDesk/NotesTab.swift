import SwiftUI
import AppKit
import ScholarCore

/// Sidebar Notes tab: your Marginalia note on the paper whose \cite the cursor was last in.
/// `header` is the Files / Outline / Notes switch, kept as the list's first row like the other tabs.
struct NotesTab<Header: View>: View {
    @EnvironmentObject var project: Project
    @ObservedObject var index: ProjectIndex
    let header: Header
    /// Changes whenever the note should be read again from disk.
    @ViewState private var reloadToken = UUID()

    var body: some View {
        // Read the note on each render (the file is small), so edits made in Marginalia show up.
        // Reading reloadToken makes Reload and returning to TeXDesk render again.
        let _ = reloadToken
        let note = project.noteCitation.map { CitationNote.load(citekey: $0) }
        List {
            header
            if let note = note {
                content(note)
            } else {
                Text("Put the cursor in a \\cite{…} to see your notes on that paper.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            reloadToken = UUID()
        }
    }

    @ViewBuilder private func content(_ note: CitationNote) -> some View {
        let entry = index.bib[note.citekey]
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.map { $0.title.isEmpty ? note.citekey : $0.title } ?? note.summary?.title ?? note.citekey)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                if let entry = entry {
                    Text([entry.fullAuthors, entry.year].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 6) {
                    Text(note.citekey)
                        .font(.caption.monospaced())
                        .foregroundStyle(.tertiary)
                    if let label = note.readingLabel {
                        Text(label)
                            .font(.caption)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.secondary.opacity(0.15)))
                    }
                }
            }
            .padding(.vertical, 2)
        }

        if !note.exists {
            Section {
                Text("No notes on this paper yet. Notes you make in Marginalia appear here.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Create Note") { create(note, entry: entry) }
                    .help("Make a note on this paper and open it in Marginalia")
            }
        } else {
            if !note.highlights.isEmpty {
                Section("Highlights") {
                    ForEach(note.highlights) { highlight in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .top, spacing: 6) {
                                Circle()
                                    .fill(Self.color(highlight.color))
                                    .frame(width: 7, height: 7)
                                    .padding(.top, 5)
                                Text(highlight.text)
                                    .font(.callout)
                                    .lineLimit(8)
                                    .textSelection(.enabled)
                            }
                            HStack {
                                Text("p. \(highlight.page)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("Insert Quote") { insertQuote(highlight, key: note.citekey) }
                                    .controlSize(.small)
                                    .help("Insert ``…'' \\cite[p.~\(highlight.page)]{\(note.citekey)} at the cursor")
                            }
                        }
                        .padding(.vertical, 3)
                    }
                }
            }
            let notes = note.notesSection
            if !notes.isEmpty {
                Section("Notes") {
                    Text(notes)
                        .font(.callout)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if note.highlights.isEmpty && notes.isEmpty {
                Text("The note is empty so far.")
                    .foregroundStyle(.secondary)
            }
        }

        Section {
            HStack(spacing: 10) {
                if note.exists {
                    Button("Open Note") { openInMarginalia(note.url) }
                        .help("Open the note in Marginalia")
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([note.url]) }
                }
                Button("Zotero") { Zotero.showInZotero(citekey: note.citekey) }
                    .help("Show this paper in Zotero")
                Spacer()
                Button {
                    reloadToken = UUID()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Read the note again")
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
        }
    }

    /// Inserts the highlight as a quotation with its citation, replacing any selection. One undo step.
    private func insertQuote(_ highlight: Highlight, key: String) {
        guard let tv = project.editor else { return }
        let snippet = LaTeXText.quotation(highlight, citekey: key)
        let range = tv.selectedRange()
        tv.window?.makeFirstResponder(tv)
        // Replace directly rather than through insertText, which would run the editor's typing aids.
        if tv.shouldChangeText(in: range, replacementString: snippet) {
            tv.replaceCharacters(in: range, with: snippet)
            tv.didChangeText()
            tv.setSelectedRange(NSRange(location: range.location + (snippet as NSString).length, length: 0))
        }
    }

    /// Writes a new paper note from the .bib entry, named after the citation key as Marginalia does.
    private func create(_ note: CitationNote, entry: BibEntry?) {
        let text = NoteTemplate.new(title: entry.map { $0.title.isEmpty ? note.citekey : $0.title } ?? note.citekey,
                                    authors: entry?.authorList ?? [],
                                    year: entry?.year ?? "",
                                    citekey: note.citekey,
                                    zoteroKey: nil)
        do {
            try NotesStore().write(text, to: note.url)
            reloadToken = UUID()
            openInMarginalia(note.url)
        } catch {
            project.alertMessage = "Couldn't create the note at \(note.url.path): \(error.localizedDescription)"
        }
    }

    private func openInMarginalia(_ url: URL) {
        AppLink.openInMarginalia(url) { outcome in
            if outcome == .fallback {
                project.status = "Marginalia isn't installed, so the note opened in your default app. Build it with ./build.sh Marginalia."
            }
        }
    }

    static func color(_ name: String) -> Color {
        switch name {
        case "green": return Color(nsColor: .systemGreen)
        case "blue": return Color(nsColor: .systemBlue)
        case "pink": return Color(nsColor: .systemPink)
        case "purple": return Color(nsColor: .systemPurple)
        default: return Color(nsColor: .systemYellow)
        }
    }
}
