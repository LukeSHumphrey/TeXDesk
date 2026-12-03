import Foundation

struct GrammarIssue {
    let range: NSRange
    let message: String
    let replacements: [String]
    let ruleID: String
}

/// Client for a LanguageTool server (e.g. `brew install languagetool && brew services start languagetool`,
/// which listens on http://localhost:8081). Only the prose is sent: LaTeX markup is blanked out first.
enum LanguageTool {
    /// Rules that misfire on LaTeX with its markup removed, or that duplicate the spellchecker.
    static let disabledRules = [
        "WHITESPACE_RULE", "CONSECUTIVE_SPACES", "SENTENCE_WHITESPACE", "COMMA_PARENTHESIS_WHITESPACE",
        "UPPERCASE_SENTENCE_START", "EN_UNPAIRED_BRACKETS", "EN_UNPAIRED_QUOTES", "EN_QUOTES",
        "DOUBLE_PUNCTUATION", "PUNCTUATION_PARAGRAPH_END",
        "MORFOLOGIK_RULE_EN_GB", "MORFOLOGIK_RULE_EN_US", "MORFOLOGIK_RULE_EN_AU", "MORFOLOGIK_RULE_EN_CA",
        "MORFOLOGIK_RULE_EN_NZ", "MORFOLOGIK_RULE_EN_ZA",
    ]

    struct LTError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func check(text: String, language: String, server: String,
                      completion: @escaping (Result<[GrammarIssue], Error>) -> Void) {
        let base = server.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: base + "/v2/check") else {
            completion(.failure(LTError(message: "Invalid LanguageTool server address.")))
            return
        }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: allowed) ?? "" }
        let body = "text=\(enc(text))&language=\(enc(language))&disabledRules=\(enc(disabledRules.joined(separator: ",")))"
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data(body.utf8)
        req.timeoutInterval = 30
        URLSession.shared.dataTask(with: req) { data, response, error in
            let result: Result<[GrammarIssue], Error>
            if let e = error {
                result = .failure(e)
            } else if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                result = .failure(LTError(message: "LanguageTool returned HTTP \(http.statusCode): " + String(decoding: data ?? Data(), as: UTF8.self).prefix(200)))
            } else if let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let matches = json["matches"] as? [[String: Any]] {
                result = .success(matches.compactMap { m in
                    guard let offset = m["offset"] as? Int, let length = m["length"] as? Int,
                          let message = m["message"] as? String else { return nil }
                    let reps = (m["replacements"] as? [[String: Any]] ?? []).compactMap { $0["value"] as? String }
                    let rule = (m["rule"] as? [String: Any])?["id"] as? String ?? ""
                    return GrammarIssue(range: NSRange(location: offset, length: length), message: message,
                                        replacements: Array(reps.prefix(5)), ruleID: rule)
                })
            } else {
                result = .failure(LTError(message: "Unexpected reply from LanguageTool."))
            }
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }
}
