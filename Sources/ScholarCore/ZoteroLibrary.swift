import Foundation

/// A Zotero collection, as listed by Zotero's local API.
public struct ZoteroCollection: Identifiable, Hashable {
    public let key: String
    public let name: String
    public let parentKey: String?
    public var id: String { key }
}

/// A top-level Zotero item (not an attachment or note).
public struct ZoteroItem: Identifiable, Hashable {
    public let key: String
    public let title: String
    public let creatorSummary: String
    /// "Last, First" for people, or the full name for organisations.
    public let authors: [String]
    public let year: String
    public let itemType: String
    public let publication: String
    /// Better BibTeX citation key, if known.
    public var citekey: String?
    /// Key of the item's PDF attachment, if Zotero reported one in the item listing.
    public var pdfAttachmentKey: String?
    /// When the item was added to Zotero.
    public let dateAdded: Date?
    public var id: String { key }
}

/// Where an item's PDF lives on disk.
public struct PDFLocation {
    public let url: URL
    public let attachmentKey: String?
}

public struct ZoteroError: LocalizedError {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

/// Read-only access to the Zotero desktop app while it is running.
///  - Zotero's local API (Zotero 7 and later) for collections, items and attachment files:
///    http://127.0.0.1:23119/api/users/0/...
///    It must be enabled in Zotero → Settings → Advanced →
///    “Allow other applications on this computer to communicate with Zotero”.
///  - Better BibTeX's JSON-RPC endpoint for citation keys and attachment paths.
///
/// All methods are synchronous and may block for several seconds: call them from a background queue.
public final class ZoteroLibrary {
    public static let shared = ZoteroLibrary()
    public let base: String

    public init(base: String = "http://127.0.0.1:23119") {
        self.base = base
    }

    public static let localAPIHint =
        "In Zotero, turn on Settings → Advanced → “Allow other applications on this computer to communicate with Zotero”."

    // MARK: - HTTP

    private final class Box {
        var data = Data()
        var response: HTTPURLResponse?
        var error: Error?
    }

    func request(_ path: String,
                 query: [URLQueryItem] = [],
                 method: String = "GET",
                 body: Data? = nil,
                 timeout: TimeInterval = 15) throws -> (Data, HTTPURLResponse) {
        guard var comps = URLComponents(string: base + path) else {
            throw ZoteroError("Bad Zotero address: \(path)")
        }
        if !query.isEmpty { comps.queryItems = query }
        guard let url = comps.url else { throw ZoteroError("Bad Zotero address: \(path)") }

        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        if let body = body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
        }

        let box = Box()
        let done = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: req) { data, response, error in
            box.data = data ?? Data()
            box.response = response as? HTTPURLResponse
            box.error = error
            done.signal()
        }.resume()
        done.wait()

        if let error = box.error {
            if let urlError = error as? URLError,
               [.cannotConnectToHost, .cannotFindHost, .networkConnectionLost, .timedOut].contains(urlError.code) {
                throw ZoteroError("Zotero isn't responding. Start Zotero and try again.")
            }
            throw error
        }
        guard let http = box.response else { throw ZoteroError("No response from Zotero.") }
        return (box.data, http)
    }

    /// GET on the local API, decoded as JSON.
    func apiJSON(_ path: String, query: [URLQueryItem] = []) throws -> Any {
        let (data, http) = try request(path, query: query)
        switch http.statusCode {
        case 200:
            break
        case 403:
            throw ZoteroError("Zotero refused the request. " + Self.localAPIHint)
        case 404:
            let body = String(decoding: data, as: UTF8.self)
            if body.contains("No endpoint") {
                throw ZoteroError("This version of Zotero has no local API (it needs Zotero 7 or later). " + Self.localAPIHint)
            }
            throw ZoteroError("Zotero couldn't find \(path).")
        default:
            throw ZoteroError("Zotero returned HTTP \(http.statusCode).")
        }
        return try JSONSerialization.jsonObject(with: data)
    }

    /// Fetches every page of a list endpoint (100 objects per page).
    func pagedList(_ path: String, extra: [URLQueryItem] = []) throws -> [[String: Any]] {
        var all: [[String: Any]] = []
        var start = 0
        while true {
            let query = extra + [URLQueryItem(name: "limit", value: "100"),
                                 URLQueryItem(name: "start", value: String(start))]
            guard let page = try apiJSON(path, query: query) as? [[String: Any]] else {
                throw ZoteroError("Unexpected reply from Zotero's local API.")
            }
            all += page
            if page.count < 100 || start > 200_000 { break }
            start += 100
        }
        return all
    }

    /// Better BibTeX JSON-RPC call. Returns the "result" member.
    func rpc(_ method: String, _ params: [Any], timeout: TimeInterval = 15) throws -> Any? {
        let payload: [String: Any] = ["jsonrpc": "2.0", "method": method, "params": params, "id": 1]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let (data, http) = try request("/better-bibtex/json-rpc", method: "POST", body: body, timeout: timeout)
        guard http.statusCode == 200 else {
            throw ZoteroError("Better BibTeX returned HTTP \(http.statusCode). Is Better BibTeX installed?")
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ZoteroError("Unexpected reply from Better BibTeX.")
        }
        if let err = json["error"] as? [String: Any] {
            throw ZoteroError(err["message"] as? String ?? "Better BibTeX reported an error.")
        }
        return json["result"]
    }

    // MARK: - Library

    public func collections() throws -> [ZoteroCollection] {
        try pagedList("/api/users/0/collections").compactMap { obj in
            guard let key = obj["key"] as? String, let data = obj["data"] as? [String: Any] else { return nil }
            // parentCollection is `false` for top-level collections, so the cast gives nil.
            return ZoteroCollection(key: key,
                                    name: data["name"] as? String ?? key,
                                    parentKey: data["parentCollection"] as? String)
        }
    }

    /// Top-level items in a collection, or in the whole library when `collectionKey` is nil. Newest first.
    public func items(inCollection collectionKey: String?) throws -> [ZoteroItem] {
        let path = collectionKey.map { "/api/users/0/collections/\($0)/items/top" } ?? "/api/users/0/items/top"
        let raw = try pagedList(path, extra: [URLQueryItem(name: "sort", value: "dateAdded"),
                                              URLQueryItem(name: "direction", value: "desc")])
        return raw.compactMap(Self.parseItem)
    }

    static func parseItem(_ obj: [String: Any]) -> ZoteroItem? {
        guard let key = obj["key"] as? String, let data = obj["data"] as? [String: Any] else { return nil }
        let type = data["itemType"] as? String ?? ""
        if ["attachment", "note", "annotation"].contains(type) { return nil }
        let meta = obj["meta"] as? [String: Any] ?? [:]

        let creators = data["creators"] as? [[String: Any]] ?? []
        let authors: [String] = creators.compactMap { c in
            if let name = c["name"] as? String, !name.isEmpty { return name }
            let last = c["lastName"] as? String ?? ""
            let first = c["firstName"] as? String ?? ""
            if last.isEmpty { return first.isEmpty ? nil : first }
            return first.isEmpty ? last : "\(last), \(first)"
        }
        var summary = meta["creatorSummary"] as? String ?? ""
        if summary.isEmpty { summary = summarise(creators) }

        let date = (meta["parsedDate"] as? String) ?? (data["date"] as? String) ?? ""
        let year = date.range(of: "[0-9]{4}", options: .regularExpression).map { String(date[$0]) } ?? ""

        var pdfKey: String?
        if let links = obj["links"] as? [String: Any],
           let attachment = links["attachment"] as? [String: Any],
           (attachment["attachmentType"] as? String) == "application/pdf",
           let href = attachment["href"] as? String {
            pdfKey = href.split(separator: "/").last.map(String.init)
        }

        let publication = ["publicationTitle", "bookTitle", "proceedingsTitle", "university", "publisher"]
            .compactMap { data[$0] as? String }
            .first { !$0.isEmpty } ?? ""

        let title = (data["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "(untitled)"

        return ZoteroItem(key: key,
                          title: title,
                          creatorSummary: summary,
                          authors: authors,
                          year: year,
                          itemType: type,
                          publication: publication,
                          citekey: citationKey(in: data),
                          pdfAttachmentKey: pdfKey,
                          dateAdded: (data["dateAdded"] as? String).flatMap { isoDate.date(from: $0) })
    }

    private static let isoDate = ISO8601DateFormatter()

    static func summarise(_ creators: [[String: Any]]) -> String {
        let names = creators.compactMap { c -> String? in
            if let last = c["lastName"] as? String, !last.isEmpty { return last }
            if let name = c["name"] as? String, !name.isEmpty { return name }
            return nil
        }
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        case 2: return "\(names[0]) and \(names[1])"
        default: return "\(names[0]) et al."
        }
    }

    /// Citation key stored in Zotero itself: the native citationKey field, or a
    /// "Citation Key: …" line in Extra (how Better BibTeX records pinned keys).
    static func citationKey(in data: [String: Any]) -> String? {
        if let key = data["citationKey"] as? String, !key.isEmpty { return key }
        guard let extra = data["extra"] as? String else { return nil }
        for line in extra.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let prefix = "citation key:"
            if trimmed.lowercased().hasPrefix(prefix) {
                let key = trimmed.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
                if !key.isEmpty { return key }
            }
        }
        return nil
    }

    // MARK: - Citation keys (Better BibTeX)

    /// Maps Zotero item keys to Better BibTeX citation keys. Missing keys are left out.
    /// Returns an empty dictionary if Better BibTeX isn't available.
    public func citationKeys(for itemKeys: [String]) -> [String: String] {
        var out: [String: String] = [:]
        var index = 0
        while index < itemKeys.count {
            let chunk = Array(itemKeys[index..<min(index + 200, itemKeys.count)])
            index += 200
            // Better BibTeX accepts "libraryID:itemKey"; the user library is 1. Plain keys are tried as a fallback.
            for keys in [chunk.map { "1:" + $0 }, chunk] {
                guard let result = (try? rpc("item.citationkey", [keys])) as? [String: Any] else { continue }
                var found = 0
                for (key, value) in result {
                    guard let citekey = value as? String, !citekey.isEmpty else { continue }
                    let itemKey = key.split(separator: ":").last.map(String.init) ?? key
                    out[itemKey] = citekey
                    found += 1
                }
                if found > 0 { break }
            }
        }
        return out
    }

    // MARK: - PDFs

    /// Key of the first PDF attachment under an item.
    public func pdfAttachmentKey(forItem key: String) throws -> String? {
        for child in try pagedList("/api/users/0/items/\(key)/children") {
            guard let data = child["data"] as? [String: Any],
                  (data["itemType"] as? String) == "attachment",
                  (data["contentType"] as? String) == "application/pdf" else { continue }
            return child["key"] as? String
        }
        return nil
    }

    /// file:// URL of an attachment, from the local API's /file/view/url endpoint.
    public func fileURL(attachmentKey: String) throws -> URL? {
        let (data, http) = try request("/api/users/0/items/\(attachmentKey)/file/view/url")
        guard http.statusCode == 200 else { return nil }
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text), url.isFileURL else { return nil }
        return url
    }

    /// Attachment paths reported by Better BibTeX for a citation key.
    public func betterBibTeXAttachmentPaths(citekey: String) -> [String] {
        guard let list = (try? rpc("item.attachments", [citekey])) as? [[String: Any]] else { return [] }
        return list.compactMap { $0["path"] as? String }
    }

    /// Finds the item's PDF on disk: Zotero's local API first, then Better BibTeX.
    public func locatePDF(for item: ZoteroItem) throws -> PDFLocation {
        let fm = FileManager.default
        var attachmentKey = item.pdfAttachmentKey
        if attachmentKey == nil {
            attachmentKey = try pdfAttachmentKey(forItem: item.key)
        }
        if let key = attachmentKey, let url = try? fileURL(attachmentKey: key), fm.fileExists(atPath: url.path) {
            return PDFLocation(url: url, attachmentKey: key)
        }
        if let citekey = item.citekey {
            for path in betterBibTeXAttachmentPaths(citekey: citekey)
            where path.lowercased().hasSuffix(".pdf") && fm.fileExists(atPath: path) {
                return PDFLocation(url: URL(fileURLWithPath: path), attachmentKey: attachmentKey)
            }
        }
        if attachmentKey != nil {
            throw ZoteroError("Zotero lists a PDF for this item, but the file isn't on this Mac.")
        }
        throw ZoteroError("No PDF is attached to this item in Zotero.")
    }

    // MARK: - Links

    /// Opens the PDF in Zotero's own reader at a page (1-based).
    public static func openPDFLink(attachmentKey: String, page: Int) -> String {
        "zotero://open-pdf/library/items/\(attachmentKey)?page=\(page)"
    }

    /// Selects the item in Zotero's main window.
    public static func selectLink(itemKey: String) -> String {
        "zotero://select/library/items/\(itemKey)"
    }
}
