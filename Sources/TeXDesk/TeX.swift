import Foundation

/// Thin wrapper around the command-line tools that ship with MacTeX.
/// GUI apps do not inherit the shell PATH, so /Library/TeX/texbin is added explicitly.
enum TeX {
    static let searchPath = "/Library/TeX/texbin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

    struct RunResult {
        let status: Int32
        let output: String
    }

    /// Runs a tool synchronously. Call from a background queue.
    @discardableResult
    static func run(_ tool: String, _ args: [String], cwd: URL? = nil, extraEnv: [String: String] = [:], input: String? = nil) -> RunResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [tool] + args
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = searchPath + ":" + (env["PATH"] ?? "")
        for (k, v) in extraEnv { env[k] = v }
        process.environment = env
        if let cwd = cwd { process.currentDirectoryURL = cwd }
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        let inPipe = input == nil ? nil : Pipe()
        if let inPipe = inPipe {
            process.standardInput = inPipe
        } else {
            process.standardInput = FileHandle.nullDevice
        }
        do {
            try process.run()
        } catch {
            return RunResult(status: -1, output: "Could not start \(tool): \(error.localizedDescription)")
        }
        if let inPipe = inPipe, let input = input {
            inPipe.fileHandleForWriting.write(Data(input.utf8))
            try? inPipe.fileHandleForWriting.close()
        }
        // Read before waiting so a full pipe buffer cannot deadlock the process.
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return RunResult(status: process.terminationStatus, output: String(decoding: data, as: UTF8.self))
    }

    /// TEXMF trees in priority order (personal, local, distribution).
    static func texmfTrees() -> [URL] {
        ["TEXMFHOME", "TEXMFLOCAL", "TEXMFDIST"].compactMap { variable in
            let out = run("kpsewhich", ["-var-value=\(variable)"]).output
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !out.isEmpty, FileManager.default.fileExists(atPath: out) else { return nil }
            return URL(fileURLWithPath: out)
        }
    }

    static func findFile(_ name: String) -> URL? {
        let r = run("kpsewhich", [name])
        let path = r.output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard r.status == 0, !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path)
    }

    // MARK: SyncTeX

    struct ForwardHit: Equatable {
        let id = UUID()
        let page: Int
        let h: Double
        let v: Double
        let width: Double
        let height: Double
    }

    /// Source position -> PDF position.
    static func forward(line: Int, column: Int, texFile: URL, pdf: URL) -> ForwardHit? {
        let r = run("synctex", ["view", "-i", "\(line):\(column):\(texFile.path)", "-o", pdf.path],
                    cwd: pdf.deletingLastPathComponent())
        var page: Int?
        var h: Double?
        var v: Double?
        var w = 0.0
        var hh = 0.0
        for row in r.output.split(separator: "\n") {
            let parts = row.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            let value = parts[1].trimmingCharacters(in: .whitespaces)
            switch parts[0] {
            case "Page": if page == nil { page = Int(value) }
            case "h": if h == nil { h = Double(value) }
            case "v": if v == nil { v = Double(value) }
            case "W": if w == 0 { w = Double(value) ?? 0 }
            case "H": if hh == 0 { hh = Double(value) ?? 0 }
            default: break
            }
        }
        guard let p = page, let x = h, let y = v else { return nil }
        return ForwardHit(page: p, h: x, v: y, width: w, height: hh)
    }

    /// PDF position (1-based page, points from the top-left corner) -> source file and line.
    static func inverse(page: Int, x: Double, y: Double, pdf: URL) -> (file: URL, line: Int)? {
        let r = run("synctex", ["edit", "-o", "\(page):\(x):\(y):\(pdf.path)"],
                    cwd: pdf.deletingLastPathComponent())
        var input: String?
        var line: Int?
        for row in r.output.split(separator: "\n") {
            if row.hasPrefix("Input:"), input == nil { input = String(row.dropFirst(6)) }
            if row.hasPrefix("Line:"), line == nil { line = Int(row.dropFirst(5)) }
        }
        guard let path = input, let l = line else { return nil }
        let url = URL(fileURLWithPath: path, relativeTo: pdf.deletingLastPathComponent()).standardizedFileURL
        return (url, max(l, 1))
    }
}
