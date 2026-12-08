import Foundation
import ScholarCore

// MARK: - The plan file (texdesk-plan.json in the project folder)

enum ChapterStatus: String, Codable, CaseIterable, Identifiable {
    case planned, drafting, revising, done
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

struct PlanTodo: Codable, Identifiable, Hashable {
    var id = UUID()
    var text: String
    var done = false
}

struct ChapterPlan: Codable {
    var target: Int?
    var due: Date?
    var status: ChapterStatus = .planned
    var todos: [PlanTodo] = []
}

/// Words on one day: the total and each chapter's count (keyed like ProjectPlan.chapters).
struct WordSnapshot: Codable, Hashable {
    var day: String          // yyyy-MM-dd, local time
    var total: Int
    var chapters: [String: Int]
}

struct ProjectPlan: Codable {
    var version = 1
    /// Submission date for the whole project.
    var deadline: Date?
    /// Keyed by the chapter's title, simplified (see PlannerModel.key(for:)).
    var chapters: [String: ChapterPlan] = [:]
    var history: [WordSnapshot] = []
}

// MARK: - What the planner shows for each chapter

struct TodoComment: Identifiable, Hashable {
    let id = UUID()
    let text: String
    let file: URL
    let line: Int
}

struct ChapterInfo: Identifiable {
    let key: String
    let title: String
    let file: URL?
    let line: Int
    var words = 0
    /// Distinct citation keys, in the order first cited.
    var citations: [String] = []
    var missingNotes: [String] = []
    var unread: [String] = []
    var todoComments: [TodoComment] = []
    var id: String { key }

    var withNotes: Int { citations.count - missingNotes.count }
    var read: Int { citations.count - unread.count }
}

/// The thesis or project planner for the open project. Owned by Project, so word counts are
/// recorded after each compile even while the Planner window is closed (once the plan exists).
final class PlannerModel: ObservableObject {
    @Published private(set) var plan = ProjectPlan()
    @Published private(set) var chapters: [ChapterInfo] = []
    /// TODO comments outside any chapter.
    @Published private(set) var generalTodos: [TodoComment] = []
    @Published private(set) var refreshing = false
    /// "chapter" or "section": the level the plan is organised by.
    @Published private(set) var divisionName = "chapter"

    weak var project: Project?
    private var saveWork: DispatchWorkItem?
    private var refreshGeneration = 0

    static let fileName = "texdesk-plan.json"

    init(project: Project) {
        self.project = project
    }

    private var planURL: URL? { project?.root?.appendingPathComponent(Self.fileName) }
    var planExists: Bool { planURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false }

    // MARK: Loading and saving

    /// Reads the project's plan file, or starts an empty plan.
    func load() {
        saveWork?.cancel()
        chapters = []
        generalTodos = []
        guard let url = planURL, let data = try? Data(contentsOf: url) else {
            plan = ProjectPlan()
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        plan = (try? decoder.decode(ProjectPlan.self, from: data)) ?? ProjectPlan()
    }

    /// Writes the plan file now (creating it the first time the planner is used).
    func saveNow() {
        saveWork?.cancel()
        saveWork = nil
        guard let url = planURL else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(plan) else { return }
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            project?.alertMessage = "Couldn't save the plan to \(url.path): \(error.localizedDescription)"
        }
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    // MARK: Editing

    func setDeadline(_ date: Date?) {
        plan.deadline = date
        scheduleSave()
    }

    func chapterPlan(_ key: String) -> ChapterPlan {
        plan.chapters[key] ?? ChapterPlan()
    }

    func update(_ key: String, _ change: (inout ChapterPlan) -> Void) {
        var chapter = chapterPlan(key)
        change(&chapter)
        plan.chapters[key] = chapter
        scheduleSave()
    }

    // MARK: Word history

    private static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func date(ofDay day: String) -> Date? { dayFormat.date(from: day) }

    /// Called after each word count. Keeps one snapshot per day (the latest), and only for
    /// projects that already have a plan file, so other projects get no new file.
    func record(_ count: WordCountResult) {
        guard planExists else { return }
        let byChapter = chapterWords(from: count)
        let snapshot = WordSnapshot(day: Self.dayFormat.string(from: Date()), total: count.total, chapters: byChapter)
        if plan.history.last?.day == snapshot.day {
            plan.history[plan.history.count - 1] = snapshot
        } else {
            plan.history.append(snapshot)
        }
        if plan.history.count > 1000 { plan.history.removeFirst(plan.history.count - 1000) }
        scheduleSave()
        for index in chapters.indices {
            chapters[index].words = byChapter[chapters[index].key] ?? 0
        }
    }

    // MARK: Chapters

    /// Lower-case letters, digits and single spaces, with LaTeX commands and braces removed,
    /// so a chapter matches between the outline, texcount and the plan file.
    static func key(for title: String) -> String {
        var t = title.replacingOccurrences(of: #"\\[A-Za-z]+\*?"#, with: " ", options: .regularExpression)
        t = t.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : " " }.joined()
        return t.split(separator: " ").joined(separator: " ")
    }

    /// Words per chapter from texcount's per-heading breakdown: a chapter's own text plus the
    /// sections under it, up to the next chapter.
    func chapterWords(from count: WordCountResult) -> [String: Int] {
        // Decided from the outline each time, since a count can arrive before the Planner is opened.
        let division = (project?.index.outline.contains { $0.kind == .chapter } ?? true) ? "chapter" : "section"
        var words: [String: Int] = [:]
        var current: String?
        for section in count.sections {
            let kind = section.kind.lowercased()
            if kind == division {
                current = Self.key(for: section.title)
            } else if kind == "part" || (division == "section" && kind == "chapter") {
                current = nil
            }
            if let key = current { words[key, default: 0] += section.words }
        }
        return words
    }

    /// Rebuilds the chapter list: titles from the outline, words from the last count, citations
    /// and their notes, and TODO comments. File reading happens off the main thread.
    func refresh() {
        guard let project = project else { return }
        let outline = project.index.outline
        let citations = project.index.citations
        let files = project.textFiles(includeAll: false)
        let hasChapters = outline.contains { $0.kind == .chapter }
        divisionName = hasChapters ? "chapter" : "section"
        let heads = outline.enumerated().filter { _, item in
            hasChapters ? item.kind == .chapter : (item.kind == .section && item.level <= 2)
        }
        let words = project.wordCount.map { chapterWords(from: $0) } ?? [:]

        refreshGeneration += 1
        let generation = refreshGeneration
        refreshing = true
        DispatchQueue.global(qos: .userInitiated).async {
            // Which chapter a file position belongs to: the last outline entry in the same file at or
            // before the line, then the last chapter at or before that entry in document order.
            func chapterIndex(file: URL, line: Int) -> Int? {
                guard let entry = outline.indices.last(where: {
                    outline[$0].file.standardizedFileURL == file.standardizedFileURL && outline[$0].line <= line
                }) else { return nil }
                return heads.lastIndex { $0.offset <= entry }
            }

            var infos = heads.map { _, item -> ChapterInfo in
                let key = Self.key(for: item.title)
                return ChapterInfo(key: key, title: item.title, file: item.file, line: item.line, words: words[key] ?? 0)
            }

            for ref in citations {
                guard let i = chapterIndex(file: ref.file, line: ref.line) else { continue }
                if !infos[i].citations.contains(ref.name) { infos[i].citations.append(ref.name) }
            }

            // Notes and reading progress from Marginalia's notes folder.
            let folder = ScholarSettings.notesFolder
            let log = ReadingLog(folder: folder)
            var cache: [String: (note: Bool, read: Bool)] = [:]
            func status(_ key: String) -> (note: Bool, read: Bool) {
                if let known = cache[key] { return known }
                let url = folder.appendingPathComponent(NoteNaming.fileName(citekey: key, itemKey: ""))
                var result = (note: false, read: false)
                if let text = try? String(contentsOf: url, encoding: .utf8) {
                    result.note = true
                    let summary = NoteSummary.parse(fileName: url.lastPathComponent, text: text, modified: Date())
                    if let zoteroKey = summary.zoteroKey { result.read = log.record(for: zoteroKey).isRead }
                }
                cache[key] = result
                return result
            }
            for i in infos.indices {
                for key in infos[i].citations {
                    let s = status(key)
                    if !s.note { infos[i].missingNotes.append(key) }
                    if !s.read { infos[i].unread.append(key) }
                }
            }

            // "% TODO …" and "% FIXME …" comments.
            var general: [TodoComment] = []
            let todoRE = try? NSRegularExpression(pattern: #"%+\s*(?:TODO|FIXME)\b[:\-\s]*(.*)$"#, options: [])
            for file in files {
                guard let text = try? String(contentsOf: file, encoding: .utf8), let re = todoRE else { continue }
                for (n, line) in text.components(separatedBy: "\n").enumerated() {
                    let ns = line as NSString
                    guard let m = re.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { continue }
                    // Skip an escaped \% (a literal percent sign, not a comment).
                    if m.range.location > 0, ns.substring(with: NSRange(location: m.range.location - 1, length: 1)) == "\\" { continue }
                    let body = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
                    let comment = TodoComment(text: body.isEmpty ? "TODO" : body, file: file, line: n + 1)
                    if let i = chapterIndex(file: file, line: n + 1) {
                        infos[i].todoComments.append(comment)
                    } else {
                        general.append(comment)
                    }
                }
            }

            DispatchQueue.main.async {
                guard generation == self.refreshGeneration else { return }
                self.chapters = infos
                self.generalTodos = general
                self.refreshing = false
            }
        }
    }

    // MARK: Summaries

    var totalWords: Int { project?.wordCount?.total ?? plan.history.last?.total ?? 0 }

    var totalTarget: Int {
        chapters.reduce(0) { $0 + (plan.chapters[$1.key]?.target ?? 0) }
    }

    static func daysUntil(_ date: Date) -> Int {
        let calendar = Calendar.current
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: Date()), to: calendar.startOfDay(for: date)).day ?? 0
    }

    static func describeDays(_ days: Int) -> String {
        switch days {
        case ..<(-1): return "\(-days) days overdue"
        case -1: return "1 day overdue"
        case 0: return "due today"
        case 1: return "1 day left"
        default: return "\(days) days left"
        }
    }
}
