import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Loose JSON access (Internet Archive returns String or [String] for most fields)

public enum J {
    public static func str(_ v: Any?) -> String? {
        if let s = v as? String { let t = s.trimmingCharacters(in: .whitespacesAndNewlines); return t.isEmpty ? nil : t }
        if let a = v as? [Any] { for x in a { if let s = str(x) { return s } }; return nil }
        if let n = v as? NSNumber { return n.stringValue }
        return nil
    }
    public static func strs(_ v: Any?) -> [String] {
        if let a = v as? [Any] { return a.compactMap { str($0) } }
        if let s = str(v) { return [s] }
        return []
    }
    public static func int(_ v: Any?) -> Int? {
        if let n = v as? Int { return n }
        if let n = v as? NSNumber { return n.intValue }
        if let s = str(v) {
            if let i = Int(s) { return i }
            if let d = Double(s) { return Int(d) }
        }
        return nil
    }
    public static func dbl(_ v: Any?) -> Double? {
        if let n = v as? Double { return n }
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = str(v) { return Double(s) }
        return nil
    }
    public static func obj(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}

// MARK: - Text helpers

public enum TextUtil {
    /// Strips tags, decodes common entities, collapses whitespace. Keeps paragraph breaks.
    public static func plain(fromHTML html: String) -> String {
        var s = html
        s = s.replacingOccurrences(of: "(?i)<br\\s*/?>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)</p>|</div>|</li>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let entities: [(String, String)] = [("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"),
                                            ("&apos;", "'"), ("&nbsp;", " "), ("&#x27;", "'"), ("&rsquo;", "’"), ("&lsquo;", "‘"),
                                            ("&ldquo;", "“"), ("&rdquo;", "”"), ("&ndash;", "–"), ("&mdash;", "—"), ("&hellip;", "…")]
        for (k, v) in entities { s = s.replacingOccurrences(of: k, with: v) }
        s = s.replacingOccurrences(of: "&#(\\d+);", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: " ?\\n ?", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Case-insensitive natural ordering ("Ep 2" before "Ep 10").
    public static func naturalLess(_ a: String, _ b: String) -> Bool {
        a.compare(b, options: [.caseInsensitive, .numeric], range: nil, locale: nil) == .orderedAscending
    }

    /// Lowercased, alphanumerics only (for fuzzy title matching).
    public static func normalized(_ s: String) -> String {
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        var out = ""
        for ch in folded.unicodeScalars { if CharacterSet.alphanumerics.contains(ch) { out.unicodeScalars.append(ch) } else if ch == " " { out.append(" ") } }
        return out.split(separator: " ").joined(separator: " ")
    }
}

public enum Runtime {
    /// "1:31:44", "01:14:43", "59:07", "108 min", "89 min.", "42", "1 hour 20 minutes" -> minutes.
    public static func minutes(from raw: String?) -> Int? {
        guard var s = raw?.trimmingCharacters(in: .whitespaces).lowercased(), !s.isEmpty else { return nil }
        if s.contains(":") {
            let parts = s.split(separator: ":").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            if parts.count == 3 { return Int((parts[0] * 60 + parts[1] + parts[2] / 60).rounded()) }
            if parts.count == 2 { return Int((parts[0] + parts[1] / 60).rounded()) }
            return nil
        }
        if let m = s.range(of: "(\\d+)\\s*(h|hr|hrs|hour|hours)", options: .regularExpression) {
            let h = Int(s[m].prefix(while: { $0.isNumber })) ?? 0
            var total = h * 60
            if let mm = s.range(of: "(\\d+)\\s*(m|min|mins|minute|minutes)\\b", options: .regularExpression) {
                total += Int(s[mm].prefix(while: { $0.isNumber })) ?? 0
            }
            return total
        }
        s = s.replacingOccurrences(of: "[^0-9.]", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        if let first = s.split(separator: " ").first, let d = Double(first) {
            let v = Int(d.rounded())
            return v > 0 && v < 1000 ? v : nil
        }
        return nil
    }

    public static func pretty(minutes: Int) -> String {
        if minutes < 60 { return "\(minutes)m" }
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }

    public static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let t = Int(seconds)
        let h = t / 3600, m = (t % 3600) / 60, s = t % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

public enum ByteSize {
    public static func pretty(_ bytes: Int64) -> String {
        let b = Double(bytes)
        if b >= 1_000_000_000 { return String(format: "%.1f GB", b / 1_000_000_000) }
        if b >= 1_000_000 { return String(format: "%.0f MB", b / 1_000_000) }
        return String(format: "%.0f KB", max(b / 1000, 1))
    }
}

// MARK: - Content filter: keep the catalog general-audience (no explicit/adult uploads)

public enum ContentFilter {
    static let blockedSubjectWords = ["nudity", "nudie", "nudist", "sexploitation", "sexploit", "erotic", "erotica", "adult", "porn",
                                      "xxx", "softcore", "hardcore", "striptease", "stripper", "stripping", "sex", "perversion", "nympho", "orgy"]
    static let titlePattern = "(?i)\\b(porn\\w*|xxx|erotic\\w*|sexploit\\w*|nudist\\w*|nudie\\w*|striptease|stripper\\w*|hardcore|sex|perversions?|nympho\\w*|orgy|orgies|naked(?! (city|spur|prey|jungle|kiss|gun)))\\b"

    public static func isBlocked(title: String, subjects: [String] = []) -> Bool {
        if title.range(of: titlePattern, options: .regularExpression) != nil { return true }
        for s in subjects {
            let l = s.lowercased()
            for w in blockedSubjectWords where l == w || l.contains("\(w) ") || l.contains(" \(w)") || (w.count > 4 && l.contains(w)) { return true }
        }
        return false
    }
}

// MARK: - Networking

public typealias Fetcher = @Sendable (URLRequest) async throws -> (Data, Int)

public enum NetError: Error, LocalizedError {
    case http(Int)
    case badData
    case unavailable(String)

    public var errorDescription: String? {
        switch self {
        case .http(let c): return "The server answered with error \(c)."
        case .badData: return "The server sent something unexpected."
        case .unavailable(let m): return m
        }
    }
}

public enum Net {
    public static let userAgent = "ReelFree/1.0 (iOS free-movies app; https://github.com/Bobbykelvin11/reelfree-ios)"

    /// Live fetcher with one retry (the Archive's search API occasionally times out).
    public static let live: Fetcher = { req in
        var lastError: Error = NetError.badData
        for attempt in 0..<2 {
            do { return try await once(req) } catch {
                lastError = error
                if attempt == 0 { try? await Task.sleep(nanoseconds: 700_000_000) }
            }
        }
        throw lastError
    }

    public static func once(_ request: URLRequest) async throws -> (Data, Int) {
        var req = request
        if req.value(forHTTPHeaderField: "User-Agent") == nil { req.setValue(userAgent, forHTTPHeaderField: "User-Agent") }
        req.timeoutInterval = 30
        return try await withCheckedThrowingContinuation { cont in
            URLSession.shared.dataTask(with: req) { data, resp, err in
                if let err = err { cont.resume(throwing: err); return }
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                cont.resume(returning: (data ?? Data(), code))
            }.resume()
        }
    }

    public static func get(_ url: URL, headers: [String: String] = [:], fetch: Fetcher = Net.live) async throws -> Data {
        var req = URLRequest(url: url)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        let (d, code) = try await fetch(req)
        guard (200..<300).contains(code) else { throw NetError.http(code) }
        return d
    }

    /// Upgrade http to https (App Transport Security friendly; NASA lists http URLs).
    public static func https(_ s: String) -> URL? {
        var t = s
        if t.hasPrefix("http://") { t = "https://" + t.dropFirst("http://".count) }
        return URL(string: t) ?? URL(string: t.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? t)
    }
}
