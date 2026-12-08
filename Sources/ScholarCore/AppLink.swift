import AppKit

/// Opens notes and papers in Marginalia from TeXDesk.
///
/// A running Marginalia (including one started from Xcode, which has no app bundle) is asked
/// first, with a distributed notification it answers. If none answers, the installed Marginalia
/// is launched with the note file or a `marginalia://paper?citekey=…` link. If Marginalia isn't
/// installed, or doesn't have the paper, `fallback` runs instead.
public enum AppLink {
    public static let marginaliaBundleID = "io.github.lukeshumphrey.marginalia"
    public static let urlScheme = "marginalia"
    static let requestName = Notification.Name("io.github.lukeshumphrey.marginalia.openNote")
    static let replyName = Notification.Name("io.github.lukeshumphrey.marginalia.openedNote")

    public enum Outcome { case marginalia, fallback }

    /// What TeXDesk asks Marginalia to open.
    public enum Request {
        case note(URL)
        case paper(citekey: String)
    }

    /// Marginalia's answer. `loading` means the paper list is still loading and a second answer follows.
    public enum Reply: String {
        case opened, notFound, loading
    }

    /// State shared by the callbacks of one request. A class, because those callbacks are
    /// @Sendable and can't change captured variables.
    private final class Pending: @unchecked Sendable {
        var finished = false
        var acknowledged = false
        var observer: NSObjectProtocol?

        /// True the first time it is called.
        func finish() -> Bool {
            guard !finished else { return false }
            finished = true
            if let observer = observer {
                DistributedNotificationCenter.default().removeObserver(observer)
            }
            observer = nil
            return true
        }
    }

    /// Opens a note file in Marginalia, or in the default app if Marginalia isn't installed.
    /// Calls back on the main queue.
    public static func openInMarginalia(_ url: URL, completion: ((Outcome) -> Void)? = nil) {
        send(["path": url.path], launch: url, fallback: { NSWorkspace.shared.open(url) }, completion: completion)
    }

    /// Opens a paper (its PDF with your note) in Marginalia. `fallback` runs if Marginalia isn't
    /// installed or has no paper with this citation key. Calls back on the main queue.
    public static func openPaperInMarginalia(citekey: String, fallback: @escaping () -> Void,
                                             completion: ((Outcome) -> Void)? = nil) {
        send(["citekey": citekey], launch: paperURL(citekey: citekey), fallback: fallback, completion: completion)
    }

    /// `marginalia://paper?citekey=…`
    public static func paperURL(citekey: String) -> URL? {
        var components = URLComponents()
        components.scheme = urlScheme
        components.host = "paper"
        components.queryItems = [URLQueryItem(name: "citekey", value: citekey)]
        return components.url
    }

    /// For Marginalia: what a file or `marginalia://` URL it was asked to open refers to.
    public static func request(from url: URL) -> Request? {
        if url.isFileURL { return .note(url) }
        guard url.scheme?.lowercased() == urlScheme,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.host == "paper",
              let key = components.queryItems?.first(where: { $0.name == "citekey" })?.value,
              !key.isEmpty else { return nil }
        return .paper(citekey: key)
    }

    private static func send(_ info: [String: String], launch: URL?, fallback: @escaping () -> Void,
                             completion: ((Outcome) -> Void)?) {
        let center = DistributedNotificationCenter.default()
        let token = UUID().uuidString
        let pending = Pending()
        pending.observer = center.addObserver(forName: replyName, object: token, queue: .main) { note in
            let reply = (note.userInfo?["status"] as? String).flatMap(Reply.init(rawValue:)) ?? .opened
            switch reply {
            case .loading:
                // Marginalia is still loading its paper list; wait for its second answer.
                pending.acknowledged = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
                    guard pending.finish() else { return }
                    fallback()
                    completion?(.fallback)
                }
            case .opened:
                guard pending.finish() else { return }
                completion?(.marginalia)
            case .notFound:
                guard pending.finish() else { return }
                fallback()
                completion?(.fallback)
            }
        }
        center.postNotificationName(requestName, object: token, userInfo: info, deliverImmediately: true)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            guard !pending.acknowledged, pending.finish() else { return }
            guard let launch = launch,
                  let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: marginaliaBundleID) else {
                fallback()
                completion?(.fallback)
                return
            }
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.open([launch], withApplicationAt: app, configuration: config) { _, error in
                DispatchQueue.main.async {
                    if error != nil { fallback() }
                    completion?(error == nil ? .marginalia : .fallback)
                }
            }
        }
    }

    /// For Marginalia: calls `handler` with each request from TeXDesk. The handler must call
    /// `reply` (more than once only after `.loading`). Keep the returned observer.
    public static func observeRequests(
        _ handler: @escaping (Request, _ reply: @escaping (Reply) -> Void) -> Void
    ) -> NSObjectProtocol {
        let center = DistributedNotificationCenter.default()
        return center.addObserver(forName: requestName, object: nil, queue: .main) { note in
            guard let token = note.object as? String else { return }
            let request: Request
            if let path = note.userInfo?["path"] as? String, path.hasPrefix("/") {
                request = .note(URL(fileURLWithPath: path))
            } else if let key = note.userInfo?["citekey"] as? String, !key.isEmpty {
                request = .paper(citekey: key)
            } else {
                return
            }
            handler(request) { reply in
                center.postNotificationName(replyName, object: token, userInfo: ["status": reply.rawValue],
                                            deliverImmediately: true)
            }
        }
    }
}
