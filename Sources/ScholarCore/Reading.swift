import Foundation

/// How far through one paper you have read.
public struct ReadingRecord: Codable, Hashable {
    /// Furthest page reached (1-based); 0 if the PDF has never been opened.
    public var furthestPage: Int = 0
    public var pageCount: Int = 0
    public var lastOpened: Date?
    /// Set when you tick or untick the paper yourself; nil means "decide from the pages read".
    public var manual: Bool?

    public init() {}

    public var progress: Double {
        pageCount > 0 ? min(1, Double(furthestPage) / Double(pageCount)) : 0
    }

    /// Read if you said so, otherwise once ReadingLog.readThreshold of the pages have been reached.
    public var isRead: Bool {
        manual ?? (pageCount > 0 && progress >= ReadingLog.readThreshold)
    }

    /// Opened but not yet read.
    public var isInProgress: Bool { !isRead && furthestPage > 0 }
}

/// Reading progress per Zotero item key, kept in a hidden file in the notes folder
/// (.marginalia-reading.json) so it travels with the notes. Use from the main thread.
public final class ReadingLog {
    /// The share of a paper's pages that counts as having read it.
    public static let readThreshold = 0.8
    public static let fileName = ".marginalia-reading.json"

    public let url: URL
    public private(set) var records: [String: ReadingRecord] = [:]

    public init(folder: URL) {
        url = folder.appendingPathComponent(Self.fileName)
        if let data = try? Data(contentsOf: url) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            records = (try? decoder.decode([String: ReadingRecord].self, from: data)) ?? [:]
        }
    }

    public func record(for itemKey: String) -> ReadingRecord {
        records[itemKey] ?? ReadingRecord()
    }

    /// Notes that a page was shown. Saves only when progress changes, or when the last
    /// "opened" time is more than five minutes old, so turning pages doesn't write constantly.
    public func pageViewed(_ page: Int, of pageCount: Int, itemKey: String) {
        var record = self.record(for: itemKey)
        let before = record
        record.pageCount = pageCount
        record.furthestPage = max(record.furthestPage, min(page, pageCount))
        let stale = record.lastOpened.map { Date().timeIntervalSince($0) > 300 } ?? true
        if stale { record.lastOpened = Date() }
        guard record != before else { return }
        records[itemKey] = record
        save()
    }

    /// Ticks or unticks a paper; nil returns it to the automatic rule.
    public func setRead(_ read: Bool?, itemKey: String) {
        var record = self.record(for: itemKey)
        record.manual = read
        records[itemKey] = record
        save()
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(records) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}
