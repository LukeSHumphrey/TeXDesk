import SwiftUI
import AppKit
import ScholarCore

/// Window layout, kept in user defaults so it survives restarts.
enum Layout {
    /// "all" (collections and papers), "papers" (papers list only) or "hidden".
    static let libraryKey = "libraryColumns"
    /// "right", "bottom" or "hidden".
    static let notesKey = "notesPlacement"
    /// Where the notes go when they are shown again.
    static let lastNotesKey = "notesLastPlacement"
    /// Papers list: "column" (its own column), "below" (under the collections) or "hidden".
    static let papersKey = "papersPlacement"
    /// Where the papers list goes when it is shown again.
    static let lastPapersKey = "papersLastPlacement"
}

struct ContentView: View {
    @EnvironmentObject var library: Library
    @AppStorage(Layout.libraryKey) private var libraryColumns = "all"
    @AppStorage(Layout.papersKey) private var papersPlacement = "column"
    @AppStorage("theme") private var themeID = "classic"
    @AppStorage("backdropPattern") private var patternOverride = "theme"
    @ViewState private var toolbarOverlap: CGFloat = 0

    private var theme: Theme { Themes.named(themeID) }

    /// Visibility for the three-column layout (collections | papers | paper).
    private var threeColumnVisibility: Binding<NavigationSplitViewVisibility> {
        Binding(
            get: {
                switch libraryColumns {
                case "papers": return .doubleColumn
                case "hidden": return .detailOnly
                default: return .all
                }
            },
            set: { value in
                let wanted = value == .detailOnly ? "hidden" : value == .doubleColumn ? "papers" : "all"
                // The split view also writes this while laying out; save only real changes, after the update.
                guard value != .automatic, wanted != libraryColumns else { return }
                DispatchQueue.main.async { libraryColumns = wanted }
            }
        )
    }

    /// Visibility for the two-column layout (sidebar | paper).
    private var twoColumnVisibility: Binding<NavigationSplitViewVisibility> {
        Binding(
            get: { libraryColumns == "hidden" ? .detailOnly : .all },
            set: { value in
                guard value != .automatic else { return }
                let wanted = value == .detailOnly ? "hidden" : (libraryColumns == "hidden" ? "all" : libraryColumns)
                guard wanted != libraryColumns else { return }
                DispatchQueue.main.async { libraryColumns = wanted }
            }
        )
    }

    var body: some View {
        splitView
            .toolbarBackground(Color(nsColor: theme.sidebar ?? .windowBackgroundColor), for: .windowToolbar)
            .toolbarBackground(theme.sidebar == nil ? .automatic : .visible, for: .windowToolbar)
            // In full screen the toolbar covers more than macOS reserves for it (measured in WindowChrome);
            // the bottom 6 points of it are its soft edge and don't need clearing.
            .padding(.top, max(0, toolbarOverlap - 6))
            .background(WindowChromeAccessor(color: theme.sidebar, onToolbarOverlap: { toolbarOverlap = $0 }))
            .onAppear { Themes.applyAppearance(theme) }
            .onChange(of: themeID) { _ in Themes.applyAppearance(theme) }
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Button {
                        library.showHome()
                    } label: {
                        LogoMark(size: 22)
                    }
                    .buttonStyle(.plain)
                    .help("Marginalia: go to Home (⇧⌘0)")
                }
            }
            .sheet(isPresented: $library.showNewNote) {
                NewNoteSheet().environmentObject(library)
            }
            .alert("Move this note to the Bin?",
                   isPresented: Binding(get: { library.pendingDeletion != nil },
                                        set: { if !$0 { library.pendingDeletion = nil } }),
                   presenting: library.pendingDeletion) { pending in
                Button("Move to Bin", role: .destructive) { library.confirmDelete(pending) }
                Button("Cancel", role: .cancel) {}
            } message: { pending in
                Text(pending.isPaperNote
                     ? "“\(pending.title)”. Its highlights on the PDF go with it. You can restore the file from the Bin in Finder."
                     : "“\(pending.title)”. You can restore it from the Bin in Finder.")
            }
    }

    @ViewBuilder private var splitView: some View {
        if papersPlacement == "column" {
            NavigationSplitView(columnVisibility: threeColumnVisibility) {
                CollectionsSidebar()
                    .navigationSplitViewColumnWidth(min: 160, ideal: 210)
            } content: {
                LibraryList()
                    .navigationSplitViewColumnWidth(min: 220, ideal: 300)
            } detail: {
                detail
            }
        } else {
            NavigationSplitView(columnVisibility: twoColumnVisibility) {
                Group {
                    if papersPlacement == "below" {
                        SplitPane(.vertical, key: "split.collectionsPapers", defaultFraction: 0.4,
                                  minFirst: 100, minSecond: 140) {
                            CollectionsSidebar()
                        } second: {
                            LibraryList()
                        }
                    } else {
                        CollectionsSidebar()
                    }
                }
                .navigationSplitViewColumnWidth(min: 180, ideal: papersPlacement == "below" ? 280 : 210)
            } detail: {
                detail
            }
        }
    }

    @ViewBuilder private var detail: some View {
        VStack(spacing: 0) {
            if !library.tabs.isEmpty {
                TabStrip()
                Divider()
            }
            if let session = library.session {
                PaperView(session: session)
                    .id(session.tabID)
            } else {
                HomeView()
            }
        }
    }
}

/// Bottom of the sidebar: where the papers list goes.
struct PapersPlacementControl: View {
    @AppStorage(Layout.papersKey) private var placement = "column"
    @AppStorage(Layout.lastPapersKey) private var lastPlacement = "column"

    var body: some View {
        HStack {
            Text("Papers")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Picker("Papers", selection: $placement) {
                Image(systemName: "rectangle.split.3x1").tag("column")
                Image(systemName: "rectangle.split.1x2").tag("below")
                Image(systemName: "eye.slash").tag("hidden")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help("Papers list in its own column (⌥⌘5), below the collections (⌥⌘6) or hidden (⌥⌘P shows and hides it)")
            .onChange(of: placement) { value in
                if value != "hidden" { lastPlacement = value }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }
}

struct CollectionsSidebar: View {
    @EnvironmentObject var library: Library
    @AppStorage("theme") private var themeID = "classic"

    var body: some View {
        List(selection: deferred(\.selectedCollection, in: library)) {
            Section("Notes") {
                Label("All Notes", systemImage: "note.text")
                    .tag(Library.allNotes)
            }
            Section("Zotero") {
                Label("My Library", systemImage: "books.vertical")
                    .tag(Library.allItems)
                OutlineGroup(library.tree, children: \.children) { node in
                    Label(node.name, systemImage: "folder")
                        .tag(node.id)
                }
            }
        }
        .listStyle(.sidebar)
        .themedListBackground(Themes.named(themeID).sidebar)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                if let message = library.error {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Can't read Zotero", systemImage: "exclamationmark.triangle")
                            .font(.caption.weight(.semibold))
                        Text(message)
                            .font(.caption)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Try Again") { library.refresh() }
                            .controlSize(.small)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.bar)
                }
                Divider()
                PapersPlacementControl()
            }
        }
    }
}

struct ItemList: View {
    @EnvironmentObject var library: Library
    @AppStorage("theme") private var themeID = "classic"

    var body: some View {
        let items = library.visibleItems
        List(items, selection: deferred(\.selectedItem, in: library)) { item in
            ItemRow(item: item, hasNote: library.hasNote(item))
                .contextMenu {
                    Button("Open in New Tab") { library.open(item, newTab: true) }
                    Button("Show in Zotero") {
                        if let url = URL(string: ZoteroLibrary.selectLink(itemKey: item.key)) {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
        }
        .themedListBackground(Themes.named(themeID).sidebar)
        .searchable(text: $library.search, prompt: "Title, author, key or year")
        .overlay {
            if library.loadingItems && library.items.isEmpty {
                ProgressView()
            } else if !library.loadingItems && items.isEmpty {
                Text(library.search.isEmpty ? "No items" : "No matches")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct ItemRow: View {
    let item: ZoteroItem
    let hasNote: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.title)
                .font(.body.weight(.medium))
                .lineLimit(2)
            HStack(spacing: 6) {
                Text([item.creatorSummary, item.year].filter { !$0.isEmpty }.joined(separator: " · "))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if item.pdfAttachmentKey != nil {
                    Image(systemName: "doc.richtext").help("PDF attached")
                }
                if hasNote {
                    Image(systemName: "note.text").help("Has a note")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

struct PaperView: View {
    @ObservedObject var session: ItemSession
    @EnvironmentObject var library: Library
    @AppStorage("highlightColor") private var highlightColor = "yellow"
    @AppStorage(Layout.notesKey) private var notesPlacement = "right"
    @AppStorage(Layout.lastNotesKey) private var lastNotesPlacement = "right"
    @AppStorage("theme") private var themeID = "classic"
    @AppStorage("backdropPattern") private var patternOverride = "theme"

    var body: some View {
        Group {
            if !session.isPaper {
                // A standalone note has no PDF: the note fills the tab.
                NotePane(session: session)
            } else {
                paperLayout
            }
        }
        .onChange(of: notesPlacement) { value in
            if value != "hidden" { lastNotesPlacement = value }
        }
        .navigationTitle(session.title)
        .navigationSubtitle(session.subtitle)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if session.isPaper {
                    Picker("Notes", selection: $notesPlacement) {
                        Image(systemName: "rectangle.split.2x1").tag("right")
                        Image(systemName: "rectangle.split.1x2").tag("bottom")
                        Image(systemName: "rectangle").tag("hidden")
                    }
                    .pickerStyle(.segmented)
                    .help("Notes beside the paper (⌥⌘3), below it (⌥⌘4) or hidden (⌥⌘N shows and hides)")

                    Picker("Colour", selection: $highlightColor) {
                        ForEach(Highlight.colors, id: \.self) { name in
                            Text(name.capitalized).tag(name)
                        }
                    }
                    .pickerStyle(.menu)
                    .help("Highlight colour")

                    Button {
                        NotificationCenter.default.post(name: .highlightSelection, object: nil)
                    } label: {
                        Label("Highlight", systemImage: "highlighter")
                    }
                    .help("Highlight the selected text (⇧⌘H)")
                    .disabled(session.pdfURL == nil)

                    Button {
                        library.showSelectedInZotero()
                    } label: {
                        Label("Show in Zotero", systemImage: "arrow.up.forward.app")
                    }
                    .help("Select this item in Zotero")
                }
                Button {
                    library.revealNote()
                } label: {
                    Label("Show Note in Finder", systemImage: "folder")
                }
                .help("Show the note file in Finder")
            }
        }
    }

    @ViewBuilder private var paperLayout: some View {
        Group {
            switch notesPlacement {
            case "bottom":
                SplitPane(.vertical, key: "split.readerNoteBelow", defaultFraction: 0.62,
                          minFirst: 200, minSecond: 140) {
                    reader
                } second: {
                    NotePane(session: session)
                }
            case "hidden":
                reader
            default:
                SplitPane(.horizontal, key: "split.readerNote", defaultFraction: 0.56,
                          minFirst: 260, minSecond: 240) {
                    reader
                } second: {
                    NotePane(session: session)
                }
            }
        }
    }


    @ViewBuilder private var reader: some View {
        if let url = session.pdfURL {
            PDFReader(url: url, session: session, color: highlightColor, themeID: themeID, pattern: patternOverride)
        } else {
            VStack(spacing: 8) {
                Image(systemName: "doc").font(.system(size: 36))
                Text(session.pdfMessage ?? "")
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
            }
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(BackdropView(theme: Themes.named(themeID), override: patternOverride))
        }
    }
}

struct NotePane: View {
    @ObservedObject var session: ItemSession
    @EnvironmentObject var library: Library
    @StateObject private var commands = NoteCommands()
    @AppStorage("theme") private var themeID = "classic"

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                // Scrolls sideways when the note pane is too narrow for it.
                ViewThatFits(in: .horizontal) {
                    FormattingBar(commands: commands)
                    ScrollView(.horizontal, showsIndicators: false) {
                        FormattingBar(commands: commands)
                    }
                }
                .layoutPriority(1)
                Spacer(minLength: 8)
                if let error = session.saveError {
                    Text(error).font(.caption).foregroundColor(.red).lineLimit(1)
                } else {
                    Text(noteStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(session.noteURL?.path ?? "")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color(nsColor: Themes.named(themeID).panel ?? .windowBackgroundColor))
            Divider()
            if session.noteLoaded {
                NoteEditor(text: $session.noteText,
                           papers: library.allPapers,
                           tags: library.tags,
                           notes: library.noteIndex.filter { !$0.isPaperNote },
                           onOpenPage: { page in session.goTo(page: page) },
                           onOpenPaper: { key in library.openLink(key) },
                           commands: commands,
                           theme: Themes.named(themeID))
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            let backlinks = library.backlinks(to: session)
            if !backlinks.isEmpty {
                Divider()
                BacklinksBar(notes: backlinks)
                    .background(Color(nsColor: Themes.named(themeID).panel ?? .windowBackgroundColor))
            }
        }
    }

    private var noteStatus: String {
        let name = session.noteURL?.lastPathComponent ?? "Note"
        switch session.highlights.count {
        case 0: return name
        case 1: return name + " · 1 highlight"
        default: return name + " · \(session.highlights.count) highlights"
        }
    }
}

/// Buttons for Markdown formatting. Hovering shows the keyboard shortcut.
struct FormattingBar: View {
    let commands: NoteCommands

    var body: some View {
        HStack(spacing: 2) {
            tool("bold", "Bold (⌘B)", .bold)
            tool("italic", "Italic (⌘I)", .italic)
            tool("strikethrough", "Strikethrough (⇧⌘X)", .strikethrough)
            tool("chevron.left.forwardslash.chevron.right", "Inline code (⌘E)", .code)
            Menu {
                Button("Heading 1    ⌘1") { commands.run(.heading(1)) }
                Button("Heading 2    ⌘2") { commands.run(.heading(2)) }
                Button("Heading 3    ⌘3") { commands.run(.heading(3)) }
                Divider()
                Button("Body text    ⌘0") { commands.run(.heading(0)) }
            } label: {
                Image(systemName: "textformat.size")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Heading (⌘1, ⌘2, ⌘3; ⌘0 for body text)")
            Divider().frame(height: 16).padding(.horizontal, 3)
            tool("list.bullet", "Bulleted list (⇧⌘8)", .bullet)
            tool("list.number", "Numbered list (⇧⌘7)", .numbered)
            tool("checklist", "Checklist (⇧⌘9)", .checkbox)
            tool("text.quote", "Quote (⇧⌘.)", .quote)
            Divider().frame(height: 16).padding(.horizontal, 3)
            tool("link", "Link (⌘K)", .link)
            tool("text.book.closed", "Link to a paper: [[citation key]] (⌥⌘K)", .paperLink)
            tool("number", "Tag (type # then a word)", .tag)
        }
        .controlSize(.small)
    }

    private func tool(_ symbol: String, _ help: String, _ action: NoteAction) -> some View {
        Button {
            commands.run(action)
        } label: {
            Image(systemName: symbol)
                .frame(width: 22, height: 20)
        }
        .buttonStyle(.borderless)
        .help(help)
        .accessibilityLabel(Text(help))
    }
}

/// One tab per open paper. A preview tab (italic title) is replaced by the next paper you open.
struct TabStrip: View {
    @EnvironmentObject var library: Library
    @AppStorage("theme") private var themeID = "classic"

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                Button {
                    library.showHome()
                } label: {
                    Image(systemName: "house")
                        .frame(width: 34, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(library.activeTabID == nil ? Color(nsColor: Themes.named(themeID).editorBackground) : Color.clear)
                .overlay(alignment: .bottom) {
                    if library.activeTabID == nil {
                        Rectangle().fill(Color.accentColor).frame(height: 2)
                    }
                }
                .help("Home (⇧⌘0)")
                Divider().frame(height: 18)
                ForEach(library.tabs, id: \.tabID) { session in
                    PaperTab(session: session, isActive: session.tabID == library.activeTabID)
                    Divider().frame(height: 18)
                }
            }
        }
        .frame(height: 30)
        .background(Color(nsColor: Themes.named(themeID).panel ?? .windowBackgroundColor))
    }
}

struct PaperTab: View {
    @ObservedObject var session: ItemSession
    let isActive: Bool
    @EnvironmentObject var library: Library
    @AppStorage("theme") private var themeID = "classic"


    var body: some View {
        HStack(spacing: 6) {
            if !session.isPaper {
                Image(systemName: "note.text").font(.caption).foregroundStyle(.secondary)
            }
            Text(session.tabTitle)
                .italic(session.isPreview)
                .lineLimit(1)
                .foregroundStyle(isActive ? .primary : .secondary)
            Button {
                library.close(session)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .frame(width: 14, height: 14)
            }
            .buttonStyle(.borderless)
            .help("Close tab (⌘W)")
        }
        .font(.callout)
        .padding(.horizontal, 10)
        .frame(maxWidth: 220, minHeight: 30, maxHeight: 30)
        .background(isActive ? Color(nsColor: Themes.named(themeID).editorBackground) : Color.clear)
        .overlay(alignment: .bottom) {
            if isActive {
                Rectangle().fill(Color.accentColor).frame(height: 2)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { library.keep(session) }
        .onTapGesture { library.activate(session) }
        .help(session.title + (session.isPreview ? "\nPreview tab: the next paper or note you open replaces it. Double-click to keep it open." : ""))
        .contextMenu {
            Button("Keep Open") { library.keep(session) }
                .disabled(!session.isPreview)
            Button("Close Tab") { library.close(session) }
            Button("Close Other Tabs") { library.closeOthers(than: session) }
                .disabled(library.tabs.count < 2)
            Divider()
            Button("Move Note to Bin…", role: .destructive) { library.requestDelete(noteOf: session) }
        }
    }
}

/// A binding for a List's selection that ignores repeated values and applies a change after the
/// current view update. Lists write their selection while laying out (for example when the item they
/// had selected is filtered away), and changing app state during an update is not allowed.
func deferred<Value: Equatable>(_ keyPath: ReferenceWritableKeyPath<Library, Value>, in library: Library) -> Binding<Value> {
    Binding(
        get: { library[keyPath: keyPath] },
        set: { value in
            guard value != library[keyPath: keyPath] else { return }
            DispatchQueue.main.async {
                if value != library[keyPath: keyPath] { library[keyPath: keyPath] = value }
            }
        }
    )
}

/// The middle list: Zotero items, or notes when "All Notes" is chosen in the sidebar.
struct LibraryList: View {
    @EnvironmentObject var library: Library

    var body: some View {
        if library.selectedCollection == Library.allNotes {
            NoteList()
        } else {
            ItemList()
        }
    }
}

struct NoteList: View {
    @EnvironmentObject var library: Library
    @AppStorage("theme") private var themeID = "classic"

    var body: some View {
        let notes = library.visibleNotes
        List(notes, selection: deferred(\.selectedNote, in: library)) { note in
            NoteRow(note: note, query: library.noteSearch)
                .contextMenu {
                    Button("Open in New Tab") { library.open(note, newTab: true) }
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([library.notesFolder.appendingPathComponent(note.fileName)])
                    }
                    Divider()
                    Button("Move to Bin…", role: .destructive) { library.requestDelete(note) }
                }
        }
        .onDeleteCommand {
            if let name = library.selectedNote, let note = library.noteIndex.first(where: { $0.fileName == name }) {
                library.requestDelete(note)
            }
        }
        .themedListBackground(Themes.named(themeID).sidebar)
        .overlay {
            if notes.isEmpty {
                Text(library.noteIndex.isEmpty ? "No notes yet" : "No matches")
                    .foregroundStyle(.secondary)
            }
        }
        // The tag filter sits in the list's top inset, so it stays below the toolbar and takes clicks.
        .safeAreaInset(edge: .top, spacing: 0) {
            if !library.tags.isEmpty {
                VStack(spacing: 0) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(library.tags.prefix(30), id: \.self) { tag in
                                TagChip(tag: tag, selected: library.tagFilter.contains(tag)) {
                                    if library.tagFilter.contains(tag) {
                                        library.tagFilter.remove(tag)
                                    } else {
                                        library.tagFilter.insert(tag)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                    }
                    Divider()
                }
                .background(Color(nsColor: Themes.named(themeID).sidebar ?? .windowBackgroundColor))
            }
        }
        .searchable(text: $library.noteSearch, prompt: "Search notes")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    library.promptForNewNote()
                } label: {
                    Label("New Note", systemImage: "square.and.pencil")
                }
                .help("New note (⌘N)")
            }
        }
    }
}

struct TagChip: View {
    let tag: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("#" + tag)
                .font(.caption)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(selected ? Color.accentColor.opacity(0.25) : Color.secondary.opacity(0.12)))
                .overlay(Capsule().stroke(selected ? Color.accentColor : Color.clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help(selected ? "Stop filtering by #\(tag)" : "Show only notes tagged #\(tag)")
    }
}

struct NoteRow: View {
    let note: NoteSummary
    let query: String

    private static let dateFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Image(systemName: note.isPaperNote ? "doc.richtext" : "note.text")
                    .foregroundStyle(.secondary)
                    .help(note.isPaperNote ? "Note on a paper" : "Note")
                Text(note.title)
                    .font(.body.weight(.medium))
                    .lineLimit(2)
            }
            if let snippet = query.isEmpty ? nil : note.snippet(for: query) {
                Text(snippet)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            } else {
                Text(([Self.dateFormat.string(from: note.modified)] + note.tags.prefix(4).map { "#" + $0 }).joined(separator: "  "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }
}

/// Notes that link to the open note with [[its name]].
struct BacklinksBar: View {
    let notes: [NoteSummary]
    @EnvironmentObject var library: Library

    var body: some View {
        HStack(spacing: 6) {
            Text("Linked from")
                .font(.caption)
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(notes) { note in
                        Button(note.title) { library.open(note) }
                            .buttonStyle(.link)
                            .font(.caption)
                            .lineLimit(1)
                            .help("Open " + note.fileName)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
    }
}

/// Asks for a new note's title.
struct NewNoteSheet: View {
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) private var dismiss
    @ViewState private var title = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("New note")
                .font(.headline)
            Text("For notes that aren't about one paper, such as a chapter plan. Link to it from other notes with [[its name]].")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Chapter 2 plan", text: $title)
                .textFieldStyle(.roundedBorder)
                .onSubmit(create)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Create", action: create)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 380)
    }

    private func create() {
        let chosen = title
        dismiss()
        // Create once the sheet has closed, so the new tab isn't opened underneath it.
        DispatchQueue.main.async { library.newNote(title: chosen) }
    }
}
