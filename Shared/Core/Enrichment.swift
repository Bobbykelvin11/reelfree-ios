import Foundation

/// Poster + synopsis from free sources: Wikipedia (no key) or TMDB (optional user key).
public struct Enrichment: Codable, Hashable, Sendable {
    public var posterURL: URL?
    public var overview: String?
    public var pageURL: URL?
    public var rating: Double?
    public var sourceName: String
}

public enum Wikipedia {
    public static func searchURL(title: String, year: Int?) -> URL? {
        var c = URLComponents(string: "https://en.wikipedia.org/w/api.php")
        let q = [title, year.map(String.init) ?? "", "film"].filter { !$0.isEmpty }.joined(separator: " ")
        c?.queryItems = [URLQueryItem(name: "action", value: "query"), URLQueryItem(name: "generator", value: "search"),
                         URLQueryItem(name: "gsrsearch", value: q), URLQueryItem(name: "gsrlimit", value: "3"),
                         URLQueryItem(name: "prop", value: "pageimages|extracts|info"), URLQueryItem(name: "inprop", value: "url"),
                         URLQueryItem(name: "piprop", value: "thumbnail"), URLQueryItem(name: "pithumbsize", value: "600"),
                         URLQueryItem(name: "exintro", value: "1"), URLQueryItem(name: "explaintext", value: "1"),
                         URLQueryItem(name: "exsentences", value: "5"), URLQueryItem(name: "exlimit", value: "3"),
                         URLQueryItem(name: "redirects", value: "1"), URLQueryItem(name: "format", value: "json")]
        return c?.url
    }

    /// Accepts a page only when its title matches the movie and it really is about a film (guards against wrong matches).
    public static func parse(_ data: Data, title: String, year: Int?) -> Enrichment? {
        guard let root = J.obj(data), let q = root["query"] as? [String: Any], let pages = q["pages"] as? [String: Any] else { return nil }
        let want = TextUtil.normalized(title)
        let ranked = pages.values.compactMap { $0 as? [String: Any] }.sorted { (J.int($0["index"]) ?? 99) < (J.int($1["index"]) ?? 99) }
        for p in ranked {
            guard let pt = J.str(p["title"]) else { continue }
            var base = pt
            if let r = base.range(of: " \\((\\d{4} )?(American |British |French |Italian |German )?(film|TV series|miniseries|animated film|short film)\\)$", options: .regularExpression) { base = String(base[..<r.lowerBound]) }
            let got = TextUtil.normalized(base)
            let wantNoArticle = want.replacingOccurrences(of: "^(the|a|an) ", with: "", options: .regularExpression)
            let gotNoArticle = got.replacingOccurrences(of: "^(the|a|an) ", with: "", options: .regularExpression)
            guard got == want || gotNoArticle == wantNoArticle else { continue }
            let extract = J.str(p["extract"]) ?? ""
            let lower = extract.lowercased()
            guard lower.contains("film") || lower.contains("movie") || lower.contains("series") || lower.contains("cartoon") || lower.contains("short") else { continue }
            if let y = year, !(extract.contains(String(y)) || extract.contains(String(y - 1)) || extract.contains(String(y + 1)) || pt.contains(String(y))) {
                // Year is off: only accept an exact, un-disambiguated title match.
                if got != want { continue }
            }
            let thumb = (p["thumbnail"] as? [String: Any]).flatMap { J.str($0["source"]) }.flatMap { URL(string: $0) }
            return Enrichment(posterURL: thumb, overview: extract.isEmpty ? nil : extract, pageURL: J.str(p["fullurl"]).flatMap { URL(string: $0) },
                              rating: nil, sourceName: "Wikipedia")
        }
        return nil
    }
}

public enum TMDB {
    public static func searchURL(title: String, year: Int?, key: String) -> URL? {
        var c = URLComponents(string: "https://api.themoviedb.org/3/search/multi")
        var q = [URLQueryItem(name: "api_key", value: key), URLQueryItem(name: "query", value: title), URLQueryItem(name: "include_adult", value: "false")]
        if let y = year { q.append(URLQueryItem(name: "year", value: String(y))) }
        c?.queryItems = q
        return c?.url
    }

    public static func parse(_ data: Data, title: String, year: Int?) -> Enrichment? {
        guard let root = J.obj(data), let results = root["results"] as? [[String: Any]] else { return nil }
        let want = TextUtil.normalized(title)
        for r in results {
            let mt = J.str(r["media_type"]) ?? ""
            guard mt == "movie" || mt == "tv" else { continue }
            let name = J.str(r["title"]) ?? J.str(r["name"]) ?? ""
            guard TextUtil.normalized(name) == want else { continue }
            let poster = J.str(r["poster_path"]).flatMap { URL(string: "https://image.tmdb.org/t/p/w500\($0)") }
            let id = J.int(r["id"])
            return Enrichment(posterURL: poster, overview: J.str(r["overview"]),
                              pageURL: id.flatMap { URL(string: "https://www.themoviedb.org/\(mt)/\($0)") },
                              rating: J.dbl(r["vote_average"]), sourceName: "TMDB")
        }
        return nil
    }
}
