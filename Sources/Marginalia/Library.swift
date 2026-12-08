import SwiftUI
import AppKit
import ScholarCore

struct CollectionNode: Identifiable, Hashable {
    let id: String
    let name: String
    var children: [CollectionNode]?
}

/// The Zotero library as shown in the window: collections, the items of the selected
/// collection, and the paper that is open.
final class Library: ObservableObject {
    static let allItems = "all-items"
    /// Sidebar row that lists notes instead of Zotero items.
    static let allNotes = "all-notes"

    @Published var tree: [CollectionNode] = []
    @Published var selectedCollection: String? = Library.allItems {
        didSet {
            guard selectedCollection != oldValue else { return }
            if selectedCollection == Library.allNotes {
                refreshNoteIndex()
            } else {
                loadItems()
            }
        }
    }
    @Published var items: [ZoteroItem] = []
    @Published var selectedItem: String? {
        didSet { if selectedItem != oldValue { openSelectedItem() } }
    }
    @Published var search = ""
    @Published var loadingItems = false
    @Published var error: String?
    @Published var noteNames: Set<String> = []
    @Published var notesFolder: URL = ScholarSettings.notesFolder {
        didSet {
            guard notesFolder != oldValue else { return }
            ScholarSettings.notesFolder = notesFolder
            readingLog = ReadingLog(folder: notesFolder)
            reading = readingLog.records
            refreshNoteNames()
            // Reopen the tabs so their notes come from the new folder.
            saveAll()
            let activeIdentity = session?.identity
            tabs = tabs.map { tab in
                if let item = tab.item { return makeSession(item) }
                return makeNoteSession(notesFolder.appendingPathComponent(tab.noteURL?.lastPathComponent ?? "Untitled.md"))
            }
            activeTabID = tabs.first(where: { $0.identity == activeIdentity }).map { ObjectIdentifier($0) }
        }
    }
    /// Open papers, one per tab.
    @Published private(set) var tabs: [ItemSession] = []
    @Published private(set) var activeTabID: ObjectIdentifier?

    /// The paper in the front tab.
    var session: ItemSession? {
        guard let id = activeTabID else { return nil }
        return tabs.first { ObjectIdentifier($0) == id }
    }
    /// Every paper in the library, for [[citekey]] completion.
    @Published var allPapers: [ZoteroItem] = []
    /// Tags used in the notes folder, most used first.
    @Published var tags: [String] = []
    /// Every note in the folder, newest first.
    @Published var noteIndex: [NoteSummary] = []
    @Published var noteSearch = ""
    /// Notes must have all of these tags to be listed.
    @Published var tagFilter: Set<String> = []
    /// Whether the New Note sheet is showing.
    @Published var showNewNote = false
    /// A note waiting for the user to confirm moving it to the Bin.
    @Published var pendingDeletion: PendingDeletion?
    /// Reading progress per Zotero item key (a copy of readingLog's records, for the views).
    @Published private(set) var reading: [String: ReadingRecord] = [:]
    private lazy var readingLog = ReadingLog(folder: notesFolder)
    @Published var selectedNote: String? {
        didSet {
            guard selectedNote != oldValue, let name = selectedNote,
                  let note = noteIndex.first(where: { $0.fileName == name }) else { return }
            open(note)
        }
    }

    let zotero = ZoteroLibrary.shared
    var store: NotesStore { NotesStore(folder: notesFolder) }
    private var generation = 0
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        reading = readingLog.records
        refresh()
    }

    func refresh() {
        error = nil
        refreshNoteNames()
        DispatchQueue.global(qos: .userInitiated).async { [zotero] in
            let result = Result { try zotero.collections() }
            DispatchQueue.main.async {
                switch result {
                case .success(let list): self.tree = Self.buildTree(list)
                case .failure(let e): self.error = e.localizedDescription
                }
            }
        }
        loadItems()
        loadPaperIndex()
    }

    func loadPaperIndex() {
        DispatchQueue.global(qos: .utility).async { [zotero] in
            guard var list = try? zotero.items(inCollection: nil) else {
                // Zotero isn't reachable: a note waiting for the paper list opens on its own.
                DispatchQueue.main.async {
                    self.paperIndexLoaded = true
                    self.openWaitingNote()
                    self.openWaitingPapers()
                }
                return
            }
            let missing = list.filter { $0.citekey == nil }.map(\.key)
            if !missing.isEmpty {
                let keys = zotero.citationKeys(for: missing)
                list = list.map { item in
                    var copy = item
                    if copy.citekey == nil { copy.citekey = keys[copy.key] }
                    return copy
                }
            }
            DispatchQueue.main.async {
                self.allPapers = list
                self.paperIndexLoaded = true
                self.openWaitingNote()
                self.openWaitingPapers()
            }
        }
    }

    /// Whether the list of all papers has finished loading (or failed to).
    private var paperIndexLoaded = false
    /// Papers TeXDesk asked for before the list had loaded.
    private var waitingPapers: [(citekey: String, reply: ((AppLink.Reply) -> Void)?)] = []

    private func openWaitingPapers() {
        let waiting = waitingPapers
        waitingPapers = []
        for (citekey, reply) in waiting { openPaper(citekey: citekey, reply: reply) }
    }

    /// Opens a paper by citation key (TeXDesk's Open PDF). `reply` answers TeXDesk; without one
    /// (Marginalia was launched with a marginalia:// link) a missing paper is reported here.
    func openPaper(citekey: String, reply: ((AppLink.Reply) -> Void)?) {
        if let item = (allPapers + items).first(where: { $0.citekey == citekey }) {
            AppDelegate.bringForward()
            open(item, newTab: true)
            reply?(.opened)
            return
        }
        if !paperIndexLoaded {
            waitingPapers.append((citekey, reply))
            reply?(.loading)
            return
        }
        if let reply = reply {
            // TeXDesk opens the PDF itself instead.
            reply(.notFound)
        } else {
            AppDelegate.bringForward()
            let alert = NSAlert()
            alert.messageText = "No paper with the citation key “\(citekey)”"
            alert.informativeText = "Marginalia couldn't find it in your Zotero library. Check that Zotero is open and that the paper has this citation key."
            alert.runModal()
        }
    }

    /// A paper note opened from outside before the paper list had loaded.
    private var waitingNote: URL?

    private func openWaitingNote() {
        guard let url = waitingNote else { return }
        waitingNote = nil
        openExternalNote(url, wait: false)
    }

    /// Opens a note file sent by TeXDesk or Finder. A paper's note opens with its PDF.
    func openExternal(_ url: URL) {
        openExternalNote(url, wait: true)
    }

    private func openExternalNote(_ url: URL, wait: Bool) {
        let url = url.standardizedFileURL
        guard url.pathExtension.lowercased() == "md", FileManager.default.fileExists(atPath: url.path) else {
            NSSound.beep()
            return
        }
        let text = store.read(url) ?? ""
        let summary = NoteSummary.parse(fileName: url.lastPathComponent, text: text, modified: Date())
        let citekey = summary.citekey ?? String(url.lastPathComponent.dropLast(3))
        let papers = allPapers + items
        if let item = summary.zoteroKey.flatMap({ key in papers.first { $0.key == key } })
            ?? papers.first(where: { $0.citekey == citekey }) {
            open(item, newTab: true)
            return
        }
        if wait && allPapers.isEmpty && (summary.zoteroKey != nil || summary.citekey != nil) {
            // The paper list is still loading; open when it arrives.
            waitingNote = url
            return
        }
        openNote(url, newTab: true)
    }

    /// Re-reads the notes folder for the notes list, tags and backlinks.
    func refreshNoteIndex() {
        let store = self.store
        DispatchQueue.global(qos: .utility).async {
            let index = store.index()
            DispatchQueue.main.async {
                self.noteIndex = index
                self.tags = NoteSummary.tags(in: index)
                self.tagFilter = self.tagFilter.filter { self.tags.contains($0) }
            }
        }
    }

    var visibleNotes: [NoteSummary] {
        noteIndex.filter { note in
            tagFilter.allSatisfy { note.tags.contains($0) } && note.matches(noteSearch)
        }
    }

    /// Notes whose [[links]] point at this tab's note.
    func backlinks(to session: ItemSession) -> [NoteSummary] {
        guard let name = session.linkName else { return [] }
        let own = session.noteURL?.lastPathComponent
        return noteIndex.filter { $0.links.contains(name) && $0.fileName != own }
    }

    /// Follows a [[link]]: a paper by citation key, otherwise a note by file name. Opens a new tab.
    func openLink(_ name: String) {
        if let item = items.first(where: { $0.citekey == name }) ?? allPapers.first(where: { $0.citekey == name }) {
            open(item, newTab: true)
            return
        }
        // As a note, the name is a file name in the notes folder, never a path.
        guard !name.contains("/"), !name.contains("\\"), !name.contains(":"), !name.hasPrefix(".") else {
            NSSound.beep()
            return
        }
        let url = notesFolder.appendingPathComponent(name + ".md")
        if FileManager.default.fileExists(atPath: url.path) {
            openNote(url, newTab: true)
            return
        }
        NSSound.beep()
    }

    /// Opens a note from the notes list: a paper's note opens with its PDF when the paper is known.
    func open(_ note: NoteSummary, newTab: Bool = false) {
        if let key = note.zoteroKey,
           let item = allPapers.first(where: { $0.key == key }) ?? items.first(where: { $0.key == key }) {
            open(item, newTab: newTab)
        } else {
            openNote(notesFolder.appendingPathComponent(note.fileName), newTab: newTab)
        }
    }

    // MARK: - Reading

    func readingRecord(_ item: ZoteroItem) -> ReadingRecord {
        reading[item.key] ?? ReadingRecord()
    }

    /// Called as the reader shows pages. Published after the current view update, because PDFView
    /// reports page changes while it is being laid out.
    func pageViewed(_ page: Int, of pageCount: Int, itemKey: String) {
        readingLog.pageViewed(page, of: pageCount, itemKey: itemKey)
        let records = readingLog.records
        DispatchQueue.main.async {
            if self.reading != records { self.reading = records }
        }
    }

    /// Ticks or unticks a paper as read; nil returns it to "read once 80% of pages are reached".
    func setRead(_ read: Bool?, for item: ZoteroItem) {
        readingLog.setRead(read, itemKey: item.key)
        reading = readingLog.records
    }

    /// Shows the Home page; the open tabs stay in the tab strip.
    func showHome() {
        activeTabID = nil
        selectedItem = nil
        selectedNote = nil
    }

    // MARK: - Deleting notes

    /// Asks before moving a note from the notes list to the Bin.
    func requestDelete(_ note: NoteSummary) {
        pendingDeletion = PendingDeletion(url: notesFolder.appendingPathComponent(note.fileName),
                                          title: note.title, isPaperNote: note.isPaperNote)
    }

    /// Asks before moving a tab's note to the Bin.
    func requestDelete(noteOf session: ItemSession) {
        guard let url = session.noteURL else { return }
        guard FileManager.default.fileExists(atPath: url.path) else {
            // Never saved: nothing on disk to delete. A standalone note's tab just closes.
            if !session.isPaper { close(session) }
            return
        }
        pendingDeletion = PendingDeletion(url: url, title: session.title, isPaperNote: session.isPaper)
    }

    /// Moves the note to the Bin (recoverable from Finder) and updates any tab showing it.
    func confirmDelete(_ pending: PendingDeletion) {
        pendingDeletion = nil
        let affected = tabs.filter { $0.noteURL?.standardizedFileURL == pending.url.standardizedFileURL }
        // Save any unsaved edits first: the copy in the Bin is then complete, and no save is left
        // pending to write the note back after it has gone.
        affected.forEach { $0.saveNow() }
        do {
            try FileManager.default.trashItem(at: pending.url, resultingItemURL: nil)
        } catch {
            DispatchQueue.main.async {
                let alert = NSAlert()
                alert.messageText = "Couldn't move the note to the Bin"
                alert.informativeText = "\(pending.url.path)\n\n\(error.localizedDescription)"
                alert.runModal()
            }
            return
        }
        affected.forEach { $0.noteWasDeleted() }
        for tab in affected where !tab.isPaper { close(tab) }
        if selectedNote == pending.url.lastPathComponent { selectedNote = nil }
        refreshNoteNames()
    }

    /// Creates a standalone note, saves it and opens it in a new tab.
    func newNote(title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = StandaloneNote.fileName(for: trimmed, existing: store.noteFileNames())
        let url = notesFolder.appendingPathComponent(name)
        do {
            try store.write(StandaloneNote.template(title: trimmed.isEmpty ? "Untitled" : trimmed), to: url)
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't create the note"
            alert.informativeText = "\(url.path)\n\n\(error.localizedDescription)"
            alert.runModal()
            return
        }
        refreshNoteNames()
        openNote(url, newTab: true)
    }

    /// Asks for a title, then creates the note.
    /// Shows the New Note sheet. Set after the click that asked for it, not during a view update.
    func promptForNewNote() {
        DispatchQueue.main.async { self.showNewNote = true }
    }

    // MARK: - Tabs

    private func makeSession(_ item: ZoteroItem) -> ItemSession {
        let session = ItemSession(item: item, store: store, zotero: zotero) { [weak self] url in
            self?.noteNames.insert(url.lastPathComponent)
            self?.refreshNoteIndex()
        }
        session.onPageViewed = { [weak self] page, count in
            self?.pageViewed(page, of: count, itemKey: item.key)
        }
        return session
    }

    private func makeNoteSession(_ url: URL) -> ItemSession {
        ItemSession(noteURL: url, store: store, zotero: zotero) { [weak self] _ in
            self?.refreshNoteIndex()
        }
    }

    /// Shows a standalone note, with the same tab rules as open(_:newTab:).
    func openNote(_ url: URL, newTab: Bool) {
        let session = makeNoteSession(url)
        place(session, newTab: newTab)
    }

    /// Shows the paper: switches to its tab if it is open, otherwise replaces the front tab
    /// if that is still a preview tab, otherwise adds a tab.
    func open(_ item: ZoteroItem, newTab: Bool) {
        if let existing = tabs.first(where: { $0.item?.key == item.key }) {
            if newTab { existing.isPreview = false }
            activate(existing)
            return
        }
        place(makeSession(item), newTab: newTab)
    }

    /// Puts a new tab's session in place: switches to an existing tab for the same paper or note,
    /// else replaces a preview tab, else adds a tab.
    private func place(_ session: ItemSession, newTab: Bool) {
        if let existing = tabs.first(where: { $0.identity == session.identity }) {
            if newTab { existing.isPreview = false }
            activate(existing)
            return
        }
        session.isPreview = !newTab
        if !newTab, let current = self.session, current.isPreview,
           let index = tabs.firstIndex(where: { $0 === current }) {
            current.saveNow()
            tabs[index] = session
        } else {
            tabs.append(session)
        }
        activate(session)
    }

    func activate(_ session: ItemSession) {
        activeTabID = ObjectIdentifier(session)
        // Keep the list's selection in step with the front tab.
        if let item = session.item, items.contains(where: { $0.key == item.key }) {
            selectedItem = item.key
        } else {
            selectedItem = nil
        }
        // A paper's note file is known only once its tab has loaded.
        if let noteName = session.noteURL?.lastPathComponent {
            selectedNote = noteIndex.contains(where: { $0.fileName == noteName }) ? noteName : nil
        }
    }

    func close(_ session: ItemSession) {
        session.saveNow()
        guard let index = tabs.firstIndex(where: { $0 === session }) else { return }
        let wasActive = ObjectIdentifier(session) == activeTabID
        tabs.remove(at: index)
        guard wasActive else { return }
        if tabs.isEmpty {
            activeTabID = nil
            selectedItem = nil
        } else {
            activate(tabs[min(index, tabs.count - 1)])
        }
    }

    func closeOthers(than session: ItemSession) {
        for other in tabs where other !== session { other.saveNow() }
        tabs = tabs.filter { $0 === session }
        activate(session)
    }

    /// Keeps a preview tab open when another paper is chosen.
    func keep(_ session: ItemSession) {
        session.isPreview = false
    }

    func selectTab(offset: Int) {
        guard !tabs.isEmpty else { return }
        let current = tabs.firstIndex(where: { ObjectIdentifier($0) == activeTabID }) ?? 0
        activate(tabs[(current + offset + tabs.count) % tabs.count])
    }

    func saveAll() {
        for tab in tabs { tab.saveNow() }
    }

    static func buildTree(_ list: [ZoteroCollection]) -> [CollectionNode] {
        let keys = Set(list.map(\.key))
        var children: [String: [ZoteroCollection]] = [:]
        var roots: [ZoteroCollection] = []
        for c in list {
            if let parent = c.parentKey, keys.contains(parent) {
                children[parent, default: []].append(c)
            } else {
                roots.append(c)
            }
        }
        let byName: (ZoteroCollection, ZoteroCollection) -> Bool = {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        func node(_ c: ZoteroCollection, depth: Int) -> CollectionNode {
            let kids = depth < 20 ? (children[c.key] ?? []).sorted(by: byName).map { node($0, depth: depth + 1) } : []
            return CollectionNode(id: c.key, name: c.name, children: kids.isEmpty ? nil : kids)
        }
        return roots.sorted(by: byName).map { node($0, depth: 0) }
    }

    func loadItems() {
        generation += 1
        let gen = generation
        let collection = (selectedCollection == nil || selectedCollection == Library.allItems) ? nil : selectedCollection
        loadingItems = true
        DispatchQueue.global(qos: .userInitiated).async { [zotero] in
            let result = Result { try zotero.items(inCollection: collection) }
            DispatchQueue.main.async {
                guard gen == self.generation else { return }
                self.loadingItems = false
                switch result {
                case .success(let list):
                    self.items = list
                    self.error = nil
                    self.fillCitationKeys(gen: gen)
                case .failure(let e):
                    self.items = []
                    self.error = e.localizedDescription
                }
            }
        }
    }

    /// Asks Better BibTeX for the citation keys Zotero didn't include in the listing.
    private func fillCitationKeys(gen: Int) {
        let missing = items.filter { $0.citekey == nil }.map(\.key)
        guard !missing.isEmpty else { return }
        DispatchQueue.global(qos: .utility).async { [zotero] in
            let keys = zotero.citationKeys(for: missing)
            DispatchQueue.main.async {
                guard gen == self.generation, !keys.isEmpty else { return }
                self.items = self.items.map { item in
                    var copy = item
                    if copy.citekey == nil { copy.citekey = keys[copy.key] }
                    return copy
                }
            }
        }
    }

    var visibleItems: [ZoteroItem] {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return items }
        return items.filter {
            $0.title.localizedCaseInsensitiveContains(query)
                || $0.creatorSummary.localizedCaseInsensitiveContains(query)
                || ($0.citekey ?? "").localizedCaseInsensitiveContains(query)
                || $0.year.contains(query)
        }
    }

    func hasNote(_ item: ZoteroItem) -> Bool {
        noteNames.contains(NoteNaming.fileName(citekey: item.citekey, itemKey: item.key))
    }

    func refreshNoteNames() {
        noteNames = store.noteFileNames()
        refreshNoteIndex()
    }

    private func openSelectedItem() {
        guard let key = selectedItem, let item = items.first(where: { $0.key == key }) else { return }
        open(item, newTab: false)
    }

    func showSelectedInZotero() {
        guard let item = session?.item, let url = URL(string: ZoteroLibrary.selectLink(itemKey: item.key)) else { return }
        NSWorkspace.shared.open(url)
    }

    func revealNote() {
        if let url = session?.noteURL, FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            try? FileManager.default.createDirectory(at: notesFolder, withIntermediateDirectories: true)
            NSWorkspace.shared.open(notesFolder)
        }
    }
}

/// A note the user has asked to delete, waiting for confirmation.
struct PendingDeletion: Identifiable {
    let url: URL
    let title: String
    let isPaperNote: Bool
    var id: String { url.path }
}

/// Asks the reader to show a page. The token makes repeated requests for the same page distinct.
struct PageRequest: Equatable {
    let page: Int
    let token = UUID()
}

/// One open tab: a paper (its PDF and note) or a standalone note.
final class ItemSession: ObservableObject {
    var tabID: ObjectIdentifier { ObjectIdentifier(self) }
    /// The Zotero item, or nil for a note that isn't about one paper.
    @Published private(set) var item: ZoteroItem?
    @Published var noteText = "" {
        didSet {
            guard noteText != oldValue else { return }
            highlights = Highlight.parse(noteText)
            if !suppressDirty {
                dirty = true
                isPreview = false
                scheduleSave()
            }
        }
    }
    /// A preview tab is replaced by the next paper you open, until you edit its note or keep it.
    @Published var isPreview = true
    @Published private(set) var highlights: [Highlight] = []
    @Published private(set) var noteLoaded = false
    @Published private(set) var pdfURL: URL?
    @Published private(set) var pdfMessage: String? = "Looking for the PDF…"
    @Published var pageRequest: PageRequest?
    @Published private(set) var saveError: String?

    /// The page being read (1-based); not published, so page turns don't redraw SwiftUI views.
    var currentPage = 1
    /// Told about each page shown (page, page count), for reading progress.
    var onPageViewed: ((Int, Int) -> Void)?
    private(set) var attachmentKey: String?
    private(set) var noteURL: URL?
    private var dirty = false
    private var suppressDirty = false
    private var saveWork: DispatchWorkItem?
    private var loadedModificationDate: Date?
    private let store: NotesStore
    private let zotero: ZoteroLibrary
    private let onSaved: (URL) -> Void

    init(item: ZoteroItem, store: NotesStore, zotero: ZoteroLibrary, onSaved: @escaping (URL) -> Void) {
        self.item = item
        self.store = store
        self.zotero = zotero
        self.onSaved = onSaved
        load(item)
    }

    /// A standalone note: no PDF.
    init(noteURL: URL, store: NotesStore, zotero: ZoteroLibrary, onSaved: @escaping (URL) -> Void) {
        self.item = nil
        self.noteURL = noteURL
        self.store = store
        self.zotero = zotero
        self.onSaved = onSaved
        pdfMessage = nil
        let text = store.read(noteURL) ?? StandaloneNote.template(title: noteURL.deletingPathExtension().lastPathComponent)
        loadedModificationDate = store.modificationDate(noteURL)
        setText(text)
        noteLoaded = true
    }

    var isPaper: Bool { item != nil }

    /// Identifies what the tab shows, so the same paper or note isn't opened twice.
    var identity: String {
        if let item = item { return "paper:" + item.key }
        return "note:" + (noteURL?.lastPathComponent ?? "")
    }

    /// The name other notes use in [[links]] to this one.
    var linkName: String? { noteURL?.deletingPathExtension().lastPathComponent }

    var title: String {
        if let item = item { return item.title }
        return Self.firstHeading(in: noteText) ?? linkName ?? "Note"
    }

    var subtitle: String {
        guard let item = item else { return "Note" }
        return [item.creatorSummary, item.year].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Short label for the tab strip.
    var tabTitle: String {
        guard let item = item else { return title }
        let short = [item.creatorSummary, item.year].filter { !$0.isEmpty }.joined(separator: " ")
        return short.isEmpty ? item.title : short
    }

    private static func firstHeading(in text: String) -> String? {
        for line in text.split(separator: "\n", maxSplits: 40) where line.hasPrefix("# ") {
            let heading = line.dropFirst(2).trimmingCharacters(in: .whitespaces)
            if !heading.isEmpty { return heading }
        }
        return nil
    }

    private func load(_ original: ZoteroItem) {
        DispatchQueue.global(qos: .userInitiated).async { [zotero, store] in
            var resolved = original
            if resolved.citekey == nil {
                resolved.citekey = zotero.citationKeys(for: [original.key])[original.key]
            }
            let url = store.url(for: resolved)
            let existing = store.read(url)
            let modified = store.modificationDate(url)
            DispatchQueue.main.async {
                self.item = resolved
                self.noteURL = url
                self.loadedModificationDate = modified
                self.setText(existing ?? NoteTemplate.new(for: resolved))
                self.noteLoaded = true
            }

            let pdf = Result { try zotero.locatePDF(for: resolved) }
            DispatchQueue.main.async {
                switch pdf {
                case .success(let location):
                    self.attachmentKey = location.attachmentKey
                    self.pdfURL = location.url
                    self.pdfMessage = nil
                case .failure(let e):
                    self.pdfMessage = e.localizedDescription
                }
            }
        }
    }

    /// Replaces the note text without marking it as edited.
    private func setText(_ text: String) {
        suppressDirty = true
        noteText = text
        suppressDirty = false
        dirty = false
    }

    func addHighlight(text: String, rects: [HighlightRect], color: String) {
        guard noteLoaded, !rects.isEmpty else { return }
        let highlight = Highlight(id: Highlight.newID(), color: color, rects: rects, text: text)
        noteText = NoteTemplate.inserting(highlight.markdown(attachmentKey: attachmentKey), into: noteText)
        saveNow()
    }

    func removeHighlight(id: String) {
        guard noteLoaded else { return }
        let updated = Highlight.removing(id: id, from: noteText)
        guard updated != noteText else { return }
        noteText = updated
        saveNow()
    }

    /// The note file was moved to the Bin. A paper's tab keeps the paper with a fresh, unsaved note;
    /// its highlights disappear from the PDF because they lived in the note.
    func noteWasDeleted() {
        saveWork?.cancel()
        saveWork = nil
        loadedModificationDate = nil
        if let item = item {
            setText(NoteTemplate.new(for: item))
        } else {
            dirty = false
        }
    }

    func goTo(page: Int) {
        pageRequest = PageRequest(page: page)
    }

    func pdfCouldNotOpen() {
        pdfURL = nil
        pdfMessage = "The PDF couldn't be opened. If it is kept in cloud storage, check that it has downloaded to this Mac."
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
    }

    func saveNow() {
        saveWork?.cancel()
        saveWork = nil
        guard dirty, let url = noteURL else { return }
        do {
            try store.write(noteText, to: url)
            dirty = false
            loadedModificationDate = store.modificationDate(url)
            saveError = nil
            onSaved(url)
        } catch {
            saveError = "Couldn't save the note: \(error.localizedDescription)"
        }
    }

    /// Picks up edits made in another app, as long as there are no unsaved edits here.
    func reloadIfChangedOnDisk() {
        guard !dirty, let url = noteURL,
              let modified = store.modificationDate(url), modified != loadedModificationDate,
              let text = store.read(url) else { return }
        loadedModificationDate = modified
        setText(text)
    }
}
