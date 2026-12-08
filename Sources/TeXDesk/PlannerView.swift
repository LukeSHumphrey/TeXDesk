import SwiftUI
import Charts
import ScholarCore

/// Opens the Planner window. A view, so it can read openWindow from the environment in menus.
struct OpenPlannerButton: View {
    /// The project folder; each project has its own Planner window.
    let root: URL?
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Planner") {
            if let root = root { openWindow(id: "planner", value: root) }
        }
        .keyboardShortcut("p", modifiers: [.command, .shift])
        .disabled(root == nil)
    }
}

struct PlannerView: View {
    @EnvironmentObject var project: Project

    var body: some View {
        PlannerContent(planner: project.planner, index: project.index)
    }
}

struct PlannerContent: View {
    @EnvironmentObject var project: Project
    @ObservedObject var planner: PlannerModel
    @ObservedObject var index: ProjectIndex
    @AppStorage("theme") private var themeID = "classic"

    var body: some View {
        Group {
            if project.root == nil {
                Text("Open a project to plan it.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        header
                        chart
                        chapterList
                        if !planner.generalTodos.isEmpty {
                            todoCommentList("Elsewhere in the project", planner.generalTodos)
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(minWidth: 520, minHeight: 420)
        .background(Color(nsColor: Themes.named(themeID).editorBackground))
        .onAppear(perform: start)
        .onChange(of: project.root) { _ in start() }
        .onChange(of: index.outline) { _ in planner.refresh() }
        .onChange(of: index.citations) { _ in planner.refresh() }
    }

    /// Creates the plan file the first time the planner is opened for a project, so word counts
    /// are recorded from then on, and fills in the chapters.
    private func start() {
        guard project.root != nil else { return }
        if !planner.planExists {
            planner.saveNow()
            if let count = project.wordCount { planner.record(count) }
        }
        planner.refresh()
    }

    // MARK: Header

    private var header: some View {
        let total = planner.totalWords
        let target = planner.totalTarget
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(project.root?.lastPathComponent ?? "Project")
                    .font(.title.weight(.semibold))
                Spacer()
                Button {
                    project.updateWordCount()
                    planner.refresh()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .help("Count words again and re-read citations, notes and TODO comments")
            }
            HStack(spacing: 14) {
                OptionalDatePicker(label: "Submission",
                                   date: Binding(get: { planner.plan.deadline }, set: { planner.setDeadline($0) }))
                if let deadline = planner.plan.deadline {
                    let days = PlannerModel.daysUntil(deadline)
                    Text(PlannerModel.describeDays(days))
                        .foregroundColor(days < 0 ? .red : .secondary)
                }
            }
            HStack(spacing: 12) {
                Text(target > 0 ? "\(total.formatted()) of \(target.formatted()) words" : "\(total.formatted()) words")
                    .font(.headline)
                    .monospacedDigit()
                if target > 0 {
                    ProgressView(value: min(1, Double(total) / Double(target)))
                        .frame(width: 220)
                }
                Spacer()
                Text(statusSummary)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var statusSummary: String {
        let statuses = planner.chapters.map { planner.chapterPlan($0.key).status }
        return ChapterStatus.allCases.reversed().compactMap { status -> String? in
            let n = statuses.filter { $0 == status }.count
            return n > 0 ? "\(n) \(status.rawValue)" : nil
        }.joined(separator: " · ")
    }

    // MARK: Chart

    private struct ChartPoint: Identifiable {
        let date: Date
        let words: Int
        var id: Date { date }
    }

    private var chart: some View {
        let points = planner.plan.history.compactMap { snapshot -> ChartPoint? in
            PlannerModel.date(ofDay: snapshot.day).map { ChartPoint(date: $0, words: snapshot.total) }
        }
        let target = planner.totalTarget
        return VStack(alignment: .leading, spacing: 8) {
            Text("Words over time")
                .font(.headline)
            if points.count < 2 {
                Text("Each compile records the day's word count. The chart appears once there are two days.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                Chart {
                    ForEach(points) { point in
                        LineMark(x: .value("Day", point.date, unit: .day), y: .value("Words", point.words))
                        PointMark(x: .value("Day", point.date, unit: .day), y: .value("Words", point.words))
                            .symbolSize(18)
                    }
                    if target > 0 {
                        RuleMark(y: .value("Target", target))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            .foregroundStyle(.secondary)
                            .annotation(position: .top, alignment: .leading) {
                                Text("Target").font(.caption).foregroundStyle(.secondary)
                            }
                    }
                }
                .frame(height: 180)
            }
        }
    }

    // MARK: Chapters

    private var chapterList: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(planner.divisionName == "chapter" ? "Chapters" : "Sections")
                    .font(.headline)
                if planner.refreshing {
                    ProgressView().controlSize(.small)
                }
            }
            if planner.chapters.isEmpty && !planner.refreshing {
                Text(project.mainFile == nil
                     ? "Set a main file to see its chapters."
                     : "No \\chapter or \\section headings found yet.")
                    .foregroundStyle(.secondary)
            }
            ForEach(planner.chapters) { info in
                ChapterRow(info: info, planner: planner)
                Divider()
            }
        }
    }

    private func todoCommentList(_ title: String, _ comments: [TodoComment]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            TodoCommentLinks(comments: comments)
        }
    }
}

/// One chapter: status, title, words against target, due date and citation coverage.
/// Expands to edit the target, due date and to-dos, and to list TODO comments and papers to read.
struct ChapterRow: View {
    let info: ChapterInfo
    @ObservedObject var planner: PlannerModel
    @EnvironmentObject var project: Project
    @ViewState private var expanded = false
    @ViewState private var newTodo = ""

    private static let dueFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return f
    }()

    var body: some View {
        let plan = planner.chapterPlan(info.key)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Button {
                    expanded.toggle()
                } label: {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .frame(width: 14, height: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .help(expanded ? "Hide details" : "Target, due date, to-dos and papers")

                Picker("Status", selection: Binding(get: { plan.status },
                                                    set: { value in planner.update(info.key) { $0.status = value } })) {
                    ForEach(ChapterStatus.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .frame(width: 104)

                Button {
                    if let file = info.file { project.open(file, line: info.line) }
                } label: {
                    Text(info.title)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
                .help("Open in the editor")

                Spacer(minLength: 8)

                words(plan).frame(width: 170, alignment: .trailing)
                due(plan).frame(width: 150, alignment: .trailing)
                coverage.frame(width: 170, alignment: .trailing)
            }
            if expanded {
                details(plan).padding(.leading, 26)
            }
        }
        .padding(.vertical, 4)
    }

    private func words(_ plan: ChapterPlan) -> some View {
        VStack(alignment: .trailing, spacing: 3) {
            if let target = plan.target, target > 0 {
                Text("\(info.words.formatted()) / \(target.formatted())")
                    .monospacedDigit()
                ProgressView(value: min(1, Double(info.words) / Double(target)))
                    .frame(width: 120)
            } else {
                Text("\(info.words.formatted()) words")
                    .monospacedDigit()
            }
        }
    }

    private func due(_ plan: ChapterPlan) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            if let date = plan.due {
                let days = PlannerModel.daysUntil(date)
                Text(Self.dueFormat.string(from: date))
                Text(plan.status == .done ? "Done" : PlannerModel.describeDays(days))
                    .font(.caption)
                    .foregroundColor(days < 0 && plan.status != .done ? .red : .secondary)
            } else {
                Text("No due date")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var coverage: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(info.citations.count == 1 ? "1 paper cited" : "\(info.citations.count) papers cited")
            if !info.citations.isEmpty {
                Text("\(info.withNotes) with notes · \(info.read) read")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .help("Papers cited in this \(planner.divisionName), how many have notes in Marginalia, and how many you have read")
    }

    @ViewBuilder private func details(_ plan: ChapterPlan) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("Target").foregroundStyle(.secondary).frame(width: 60, alignment: .leading)
                TextField("Words", value: Binding<Int?>(get: { plan.target },
                                                         set: { value in planner.update(info.key) { $0.target = value } }),
                          format: .number)
                    .frame(width: 90)
                Text("words").foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Text("Due").foregroundStyle(.secondary).frame(width: 60, alignment: .leading)
                OptionalDatePicker(label: "",
                                   date: Binding(get: { plan.due },
                                                 set: { value in planner.update(info.key) { $0.due = value } }))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("To-dos").font(.subheadline.weight(.semibold))
                ForEach(plan.todos) { todo in
                    HStack(spacing: 8) {
                        Toggle("Done", isOn: Binding(get: { todo.done }, set: { value in
                            planner.update(info.key) { chapter in
                                if let i = chapter.todos.firstIndex(where: { $0.id == todo.id }) { chapter.todos[i].done = value }
                            }
                        }))
                        .toggleStyle(.checkbox)
                        .labelsHidden()
                        TextField("To-do", text: Binding(get: { todo.text }, set: { value in
                            planner.update(info.key) { chapter in
                                if let i = chapter.todos.firstIndex(where: { $0.id == todo.id }) { chapter.todos[i].text = value }
                            }
                        }))
                        .textFieldStyle(.plain)
                        .foregroundColor(todo.done ? .secondary : .primary)
                        Button {
                            planner.update(info.key) { $0.todos.removeAll { $0.id == todo.id } }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .help("Remove this to-do")
                    }
                }
                HStack(spacing: 8) {
                    TextField("Add a to-do", text: $newTodo)
                        .onSubmit(addTodo)
                        .frame(maxWidth: 360)
                    Button("Add", action: addTodo)
                        .disabled(newTodo.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }

            if !info.todoComments.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("TODO comments in the text").font(.subheadline.weight(.semibold))
                    TodoCommentLinks(comments: info.todoComments)
                }
            }

            if !info.missingNotes.isEmpty {
                PaperKeys(title: "Cited without notes", keys: info.missingNotes)
            }
            let unreadWithNotes = info.unread.filter { !info.missingNotes.contains($0) }
            if !unreadWithNotes.isEmpty {
                PaperKeys(title: "Notes but not marked read", keys: unreadWithNotes)
            }
        }
    }

    private func addTodo() {
        let text = newTodo.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        planner.update(info.key) { $0.todos.append(PlanTodo(text: text)) }
        newTodo = ""
    }
}

/// "% TODO" comments as links that open the line in the editor.
struct TodoCommentLinks: View {
    let comments: [TodoComment]
    @EnvironmentObject var project: Project

    var body: some View {
        ForEach(comments) { comment in
            Button {
                project.open(comment.file, line: comment.line)
            } label: {
                HStack(spacing: 6) {
                    Text("\(comment.file.lastPathComponent):\(comment.line)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    Text(comment.text)
                        .lineLimit(1)
                }
            }
            .buttonStyle(.plain)
            .help("Open this line in the editor")
        }
    }
}

/// A short, selectable list of citation keys.
struct PaperKeys: View {
    let title: String
    let keys: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.semibold))
            Text(keys.prefix(12).joined(separator: ", ") + (keys.count > 12 ? " and \(keys.count - 12) more" : ""))
                .font(.callout.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A date that may be unset: "Set date" until one is chosen, then a date field and a clear button.
struct OptionalDatePicker: View {
    let label: String
    @Binding var date: Date?

    var body: some View {
        HStack(spacing: 6) {
            if !label.isEmpty {
                Text(label).foregroundStyle(.secondary)
            }
            if let current = date {
                DatePicker(label.isEmpty ? "Date" : label,
                           selection: Binding(get: { current }, set: { date = $0 }),
                           displayedComponents: .date)
                    .labelsHidden()
                Button {
                    date = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Remove the date")
            } else {
                Button("Set date") {
                    date = Calendar.current.date(byAdding: .month, value: 1, to: Date())
                }
                .buttonStyle(.link)
            }
        }
    }
}
