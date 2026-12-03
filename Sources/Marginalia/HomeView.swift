import SwiftUI
import ScholarCore

/// The landing page: reading at a glance, recently added papers with read tick boxes,
/// and recently edited notes. Shown when no tab is in front.
struct HomeView: View {
    @EnvironmentObject var library: Library
    @AppStorage("theme") private var themeID = "classic"
    @AppStorage("homeShowsReadPapers") private var showRead = true

    private var theme: Theme { Themes.named(themeID) }

    /// Newest-added first. Zotero already lists them so; sorting again keeps it true after a refresh.
    private var recentPapers: [ZoteroItem] {
        Array(library.allPapers
            .sorted { ($0.dateAdded ?? .distantPast) > ($1.dateAdded ?? .distantPast) }
            .prefix(60))
    }

    var body: some View {
        let recent = recentPapers
        let shown = Array((showRead ? recent : recent.filter { !library.readingRecord($0).isRead }).prefix(25))
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                HStack(spacing: 14) {
                    LogoMark(size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Home")
                            .font(.title.weight(.semibold))
                        Text(summary(recent))
                            .foregroundStyle(.secondary)
                    }
                }

                stats

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Recently added")
                            .font(.title3.weight(.semibold))
                        Spacer()
                        Toggle("Show read papers", isOn: $showRead)
                            .toggleStyle(.checkbox)
                            .font(.callout)
                    }
                    Text("A paper ticks itself once you have reached 80% of its pages in the reader. Click a box to set it yourself.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if library.allPapers.isEmpty {
                        Text(library.error == nil ? "Loading your Zotero library…" : "Your Zotero papers appear here once Marginalia can read Zotero.")
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 8)
                    } else if shown.isEmpty {
                        Text("You have read all of your recent papers.")
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 8)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(shown) { item in
                                PaperHomeRow(item: item)
                                Divider()
                            }
                        }
                    }
                }

                if !library.noteIndex.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Recent notes")
                            .font(.title3.weight(.semibold))
                        ForEach(library.noteIndex.prefix(8)) { note in
                            Button {
                                library.open(note)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: note.isPaperNote ? "doc.richtext" : "note.text")
                                        .foregroundStyle(.secondary)
                                    Text(note.title)
                                        .lineLimit(1)
                                    Spacer()
                                    Text(HomeView.relative.localizedString(for: note.modified, relativeTo: Date()))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.vertical, 3)
                        }
                    }
                }
            }
            .padding(28)
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Color(nsColor: theme.editorBackground))
        .navigationTitle("")
    }

    static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return f
    }()

    private func summary(_ recent: [ZoteroItem]) -> String {
        guard !recent.isEmpty else { return "Your reading and notes" }
        let unread = recent.prefix(25).filter { !library.readingRecord($0).isRead }.count
        switch unread {
        case 0: return "You're up to date with your 25 most recent papers."
        case 1: return "1 unread among your 25 most recent papers."
        default: return "\(unread) unread among your 25 most recent papers."
        }
    }

    private var stats: some View {
        let papers = library.allPapers
        let monthAgo = Date().addingTimeInterval(-30 * 24 * 3600)
        let added = papers.filter { ($0.dateAdded ?? .distantPast) > monthAgo }.count
        let read = papers.filter { library.readingRecord($0).isRead }.count
        let inProgress = papers.filter { library.readingRecord($0).isInProgress }.count
        return HStack(spacing: 12) {
            StatCard(value: added, label: "added in the last 30 days")
            StatCard(value: inProgress, label: "in progress")
            StatCard(value: read, label: "read")
            StatCard(value: library.noteIndex.count, label: "notes")
        }
    }
}

struct StatCard: View {
    let value: Int
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)")
                .font(.title2.weight(.semibold))
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.08)))
    }
}

/// One recently added paper: read tick box, title (opens it), authors, when added, and progress.
struct PaperHomeRow: View {
    let item: ZoteroItem
    @EnvironmentObject var library: Library

    var body: some View {
        let record = library.readingRecord(item)
        HStack(alignment: .top, spacing: 10) {
            Toggle("Read", isOn: Binding(get: { record.isRead }, set: { library.setRead($0, for: item) }))
                .toggleStyle(.checkbox)
                .labelsHidden()
                .help(record.manual == nil
                      ? "Ticks itself once you have reached 80% of the pages. Click to set it yourself."
                      : "Set by you. Right-click the paper to let it tick itself again.")
            VStack(alignment: .leading, spacing: 3) {
                Button {
                    library.open(item, newTab: false)
                } label: {
                    Text(item.title)
                        .font(.body.weight(.medium))
                        .multilineTextAlignment(.leading)
                        .foregroundStyle(record.isRead ? .secondary : .primary)
                }
                .buttonStyle(.plain)
                .help("Open this paper")
                Text(meta)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if record.isInProgress {
                    HStack(spacing: 8) {
                        ProgressView(value: record.progress)
                            .frame(width: 120)
                        Text("p. \(record.furthestPage) of \(record.pageCount)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 8)
            if library.hasNote(item) {
                Image(systemName: "note.text")
                    .foregroundStyle(.secondary)
                    .help("Has a note")
            }
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .contextMenu {
            Button("Open in New Tab") { library.open(item, newTab: true) }
            Divider()
            Button("Mark as Read") { library.setRead(true, for: item) }
            Button("Mark as Unread") { library.setRead(false, for: item) }
            Button("Tick Automatically") { library.setRead(nil, for: item) }
                .disabled(record.manual == nil)
        }
    }

    private var meta: String {
        var parts = [item.creatorSummary, item.year].filter { !$0.isEmpty }
        if let added = item.dateAdded {
            parts.append("added " + HomeView.relative.localizedString(for: added, relativeTo: Date()))
        }
        return parts.joined(separator: " · ")
    }
}
