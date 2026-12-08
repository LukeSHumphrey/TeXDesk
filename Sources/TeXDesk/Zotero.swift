import AppKit
import ScholarCore

/// Zotero integration through the Better BibTeX add-on's local HTTP endpoints
/// (Zotero listens on 127.0.0.1:23119 while it is running).
///  - Cite-as-you-write picker: /better-bibtex/cayw
///  - Pull export of a .bib file: /better-bibtex/export/...
///  - Collection list: Zotero 7's local API (/api/users/0/collections), which must be
///    enabled in Zotero → Settings → Advanced → “Allow other applications on this computer to communicate with Zotero”.
enum Zotero {
    static let base = "http://127.0.0.1:23119"

    struct ZoteroError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    struct Collection: Identifiable, Hashable {
        let key: String
        let name: String
        var id: String { key }
    }

    private final class Box<T> {
        var value: T
        init(_ v: T) { value = v }
    }

    static func bibFileName() -> String {
        let name = UserDefaults.standard.string(forKey: "zoteroBibFile") ?? ""
        if name.isEmpty { return "references.bib" }
        return name.hasSuffix(".bib") ? name : name + ".bib"
    }

    /// True if Zotero is running with Better BibTeX.
    static func probe(completion: @escaping (Bool) -> Void) {
        var req = URLRequest(url: URL(string: base + "/better-bibtex/cayw?probe=true")!)
        req.timeoutInterval = 3
        URLSession.shared.dataTask(with: req) { data, response, _ in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
                && String(decoding: data ?? Data(), as: UTF8.self).contains("ready")
            DispatchQueue.main.async { completion(ok) }
        }.resume()
    }

    /// Opens Zotero's citation picker and returns e.g. "\cite{key1,key2}" (empty if cancelled).
    static func pickCitation(format: String, command: String, completion: @escaping (Result<String, Error>) -> Void) {
        var comps = URLComponents(string: base + "/better-bibtex/cayw")!
        comps.queryItems = [
            URLQueryItem(name: "format", value: format),
            URLQueryItem(name: "command", value: command),
            URLQueryItem(name: "minimize", value: "true"),
        ]
        var req = URLRequest(url: comps.url!)
        req.timeoutInterval = 900   // the request stays open while you pick
        URLSession.shared.dataTask(with: req) { data, response, error in
            let result: Result<String, Error>
            if let e = error {
                result = .failure(e)
            } else if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                result = .failure(ZoteroError(message: "Better BibTeX returned HTTP \(http.statusCode)."))
            } else {
                result = .success(String(decoding: data ?? Data(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
            }
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }

    static func exportURL(source: String, format: String) -> URL? {
        if source.isEmpty || source == "library" {
            return URL(string: base + "/better-bibtex/export/library?/1/library.\(format)")
        }
        guard let encoded = source.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return URL(string: base + "/better-bibtex/export/collection?/1/\(encoded).\(format)")
    }

    /// Synchronous GET. Call from a background queue.
    static func fetch(_ url: URL, timeout: TimeInterval = 30) throws -> String {
        let box = Box<Result<String, Error>>(.failure(ZoteroError(message: "No response from Zotero.")))
        let done = DispatchSemaphore(value: 0)
        var req = URLRequest(url: url)
        req.timeoutInterval = timeout
        URLSession.shared.dataTask(with: req) { data, response, error in
            let body = String(decoding: data ?? Data(), as: UTF8.self)
            if let e = error {
                box.value = .failure(e)
            } else if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                box.value = .failure(ZoteroError(message: "HTTP \(http.statusCode): \(body.prefix(200))"))
            } else {
                box.value = .success(body)
            }
            done.signal()
        }.resume()
        done.wait()
        return try box.value.get()
    }

    /// Exports the configured Zotero library/collection into `dir`. Returns an error message, or nil on success.
    static func syncBib(into dir: URL, biblatex: Bool) -> String? {
        let d = UserDefaults.standard
        let source = d.string(forKey: "zoteroSource") ?? "library"
        let formatSetting = d.string(forKey: "zoteroFormat") ?? "auto"
        let format = formatSetting == "auto" ? (biblatex ? "biblatex" : "bibtex") : formatSetting
        guard let url = exportURL(source: source, format: format) else { return "Invalid Zotero collection name." }
        do {
            let text = try fetch(url)
            guard text.contains("@") else { return "Zotero returned an empty export." }
            try text.write(to: dir.appendingPathComponent(bibFileName()), atomically: true, encoding: .utf8)
            return nil
        } catch {
            return "Couldn't export from Zotero (\(error.localizedDescription)). Check that Zotero is running with Better BibTeX."
        }
    }

    struct Attachment {
        let path: String?
        let open: String?
    }

    /// Attachments of the item with this citation key (Better BibTeX JSON-RPC `item.attachments`).
    static func attachments(citekey: String, completion: @escaping (Result<[Attachment], Error>) -> Void) {
        var req = URLRequest(url: URL(string: base + "/better-bibtex/json-rpc")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 10
        let payload: [String: Any] = ["jsonrpc": "2.0", "method": "item.attachments", "params": [citekey], "id": 1]
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        URLSession.shared.dataTask(with: req) { data, _, error in
            let result: Result<[Attachment], Error>
            if let e = error {
                result = .failure(e)
            } else if let data = data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let list = json["result"] as? [[String: Any]] {
                    result = .success(list.map { Attachment(path: $0["path"] as? String, open: $0["open"] as? String) })
                } else {
                    let msg = ((json["error"] as? [String: Any])?["message"] as? String) ?? "No attachments found."
                    result = .failure(ZoteroError(message: msg))
                }
            } else {
                result = .failure(ZoteroError(message: "Unexpected reply from Better BibTeX."))
            }
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }

    /// Opens the paper in Marginalia, with your note beside the PDF. If Marginalia isn't
    /// installed or doesn't have the paper, opens the PDF from Zotero in the default viewer.
    static func openPaper(citekey: String, completion: @escaping (String?) -> Void) {
        AppLink.openPaperInMarginalia(citekey: citekey, fallback: {
            openPDF(citekey: citekey, completion: completion)
        }, completion: { outcome in
            if outcome == .marginalia { completion(nil) }
        })
    }

    /// Opens the first PDF attached to the item; falls back to Zotero's own viewer link.
    static func openPDF(citekey: String, completion: @escaping (String?) -> Void) {
        attachments(citekey: citekey) { result in
            switch result {
            case .failure(let e):
                completion("Couldn't get attachments from Zotero: \(e.localizedDescription)")
            case .success(let list):
                if let pdf = list.first(where: { ($0.path ?? "").lowercased().hasSuffix(".pdf") && FileManager.default.fileExists(atPath: $0.path ?? "") }),
                   let path = pdf.path {
                    NSWorkspace.shared.open(URL(fileURLWithPath: path))
                    completion(nil)
                } else if let link = list.first(where: { $0.open != nil })?.open, let url = URL(string: link) {
                    NSWorkspace.shared.open(url)
                    completion(nil)
                } else {
                    completion("No PDF is attached to “\(citekey)” in Zotero (or its file isn't on this Mac).")
                }
            }
        }
    }

    static func showInZotero(citekey: String) {
        let key = citekey.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? citekey
        if let url = URL(string: "zotero://select/items/@\(key)") { NSWorkspace.shared.open(url) }
    }

    /// Lists collections via Zotero's local API, with parent names prefixed (“Parent / Child”).
    static func collections(completion: @escaping (Result<[Collection], Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var raw: [[String: Any]] = []
            var start = 0
            do {
                while true {
                    guard let url = URL(string: base + "/api/users/0/collections?limit=100&start=\(start)") else { break }
                    let text = try fetch(url, timeout: 10)
                    guard let page = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [[String: Any]] else {
                        throw ZoteroError(message: "Unexpected reply from Zotero's local API.")
                    }
                    raw += page
                    if page.count < 100 { break }
                    start += 100
                }
            } catch {
                let e = ZoteroError(message: "Couldn't list collections. In Zotero, enable Settings → Advanced → “Allow other applications on this computer to communicate with Zotero”. (\(error.localizedDescription))")
                DispatchQueue.main.async { completion(.failure(e)) }
                return
            }
            var names: [String: String] = [:]
            var parents: [String: String] = [:]
            for item in raw {
                guard let key = item["key"] as? String, let data = item["data"] as? [String: Any] else { continue }
                names[key] = data["name"] as? String ?? key
                if let p = data["parentCollection"] as? String { parents[key] = p }
            }
            func path(_ key: String, depth: Int = 0) -> String {
                let own = names[key] ?? key
                guard depth < 10, let p = parents[key] else { return own }
                return path(p, depth: depth + 1) + " / " + own
            }
            let list = names.keys.map { Collection(key: $0, name: path($0)) }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            DispatchQueue.main.async { completion(.success(list)) }
        }
    }
}
