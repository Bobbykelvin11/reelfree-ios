import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Internet Archive (archive.org) catalog: advancedsearch + metadata APIs.
public enum Archive {
    public static let host = "https://archive.org"

    /// Hand-verified open-licensed movies (Blender Foundation open movies, Nina Paley's CC0 film): their license is credible, so they are
    /// allowed even though they are not marked public domain / are recent.
    public static let openMovieIDs = ["BigBuckBunny_124", "Sintel", "ElephantsDream", "Sita_Sings_the_Blues"]

    /// Only items that (a) have an iOS-playable MP4 derivative, (b) are marked PUBLIC DOMAIN on the Archive (or are a verified open movie;
    /// "CC BY-NC-ND" tags on the Archive are frequently put on ripped studio films, so generic CC tags are NOT trusted), (c) are general-audience.
    static let playable = "mediatype:movies AND format:(\"h.264\" OR \"MPEG4\" OR \"512Kb MPEG4\" OR \"h.264 IA\" OR \"h.264 HD\") AND (licenseurl:*publicdomain* OR identifier:(\(openMovieIDs.joined(separator: " OR ")))) AND -collection:nsfw"

    /// Client-side re-check of the Archive's declared license. Public-domain marks on anything made after 1995 are not believed
    /// (unlicensed recent films carry them), unless the item is on the verified open-movie list.
    public static func isAcceptable(license: String?, year: Int?, id: String) -> Bool {
        if openMovieIDs.contains(id) { return true }
        guard let l = license?.lowercased(), l.contains("publicdomain") else { return false }
        if let y = year, y >= 1996 { return false }
        return true
    }

    static let hideAdult = "-subject:(sexploitation OR nudie OR nudity OR nudist OR erotic OR porn OR xxx OR softcore OR stripping)"
    /// The movie / TV / animation collections the app searches.
    static let searchCollections = "collection:(feature_films OR moviesandfilms OR SciFi_Horror OR classic_tv OR animationandcartoons OR silent_films OR Film_Noir OR classic_cartoons OR prelinger OR opensource_movies)"

    public struct Row: Identifiable, Hashable, Sendable {
        public let id: String
        public let title: String
        public let query: String
        public let sort: String
    }

    /// Home rows (title, collection query, sort).
    public static let homeRows: [Row] = [
        Row(id: "openmovies", title: "Open-licensed movies", query: "identifier:(\(openMovieIDs.joined(separator: " OR ")))", sort: "downloads desc"),
        Row(id: "trending", title: "Trending classics", query: "collection:feature_films", sort: "week desc"),
        Row(id: "horror", title: "Horror", query: "collection:SciFi_Horror AND subject:horror", sort: "downloads desc"),
        Row(id: "scifi", title: "Sci-Fi", query: "collection:SciFi_Horror AND subject:(\"sci-fi\" OR \"science fiction\" OR scifi)", sort: "downloads desc"),
        Row(id: "comedy", title: "Comedy", query: "collection:feature_films AND subject:comedy", sort: "downloads desc"),
        Row(id: "western", title: "Westerns", query: "collection:feature_films AND subject:western", sort: "downloads desc"),
        Row(id: "cartoons", title: "Cartoons", query: "collection:(animationandcartoons OR classic_cartoons)", sort: "downloads desc"),
        Row(id: "tv", title: "Classic TV", query: "collection:classic_tv", sort: "downloads desc"),
        Row(id: "noir", title: "Film noir", query: "collection:feature_films AND subject:\"film noir\"", sort: "downloads desc"),
        Row(id: "action", title: "Action & adventure", query: "collection:feature_films AND subject:(action OR adventure)", sort: "downloads desc"),
        Row(id: "mystery", title: "Mystery & thriller", query: "collection:feature_films AND subject:(thriller OR mystery)", sort: "downloads desc"),
        Row(id: "romance", title: "Romance", query: "collection:feature_films AND subject:romance", sort: "downloads desc"),
        Row(id: "silent", title: "Silent classics", query: "collection:silent_films", sort: "downloads desc"),
        Row(id: "musical", title: "Musicals", query: "collection:feature_films AND subject:musical", sort: "downloads desc"),
        Row(id: "family", title: "Family", query: "collection:feature_films AND subject:(family OR kids)", sort: "downloads desc"),
        Row(id: "war", title: "War", query: "collection:feature_films AND subject:war", sort: "downloads desc"),
        Row(id: "docs", title: "Documentaries", query: "collection:feature_films AND subject:documentary", sort: "downloads desc"),
    ]

    public static func escapeLucene(_ s: String) -> String {
        let special = Set("+-&|!(){}[]^\"~*?:\\/")
        var out = ""
        for ch in s { if special.contains(ch) { out.append(" ") } else { out.append(ch) } }
        return out.split(separator: " ").joined(separator: " ")
    }

    public static func rowQuery(_ q: String) -> String { "(\(q)) AND \(playable) AND \(hideAdult)" }

    public static func searchQuery(_ text: String) -> String? {
        let clean = escapeLucene(text)
        let words = clean.split(separator: " ").map(String.init)
        guard !words.isEmpty else { return nil }
        let titleAll = words.enumerated().map { $0.offset == words.count - 1 && $0.element.count >= 3 ? "\($0.element)*" : $0.element }.joined(separator: " AND ")
        let phrase = "\"\(words.joined(separator: " "))\""
        return "(title:(\(titleAll)) OR subject:(\(phrase)) OR creator:(\(phrase))) AND \(searchCollections) AND \(playable) AND \(hideAdult)"
    }

    public static func searchURL(query: String, sort: String = "downloads desc", rows: Int = 24, page: Int = 1) -> URL? {
        var c = URLComponents(string: "\(host)/advancedsearch.php")
        var items = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "rows", value: String(rows)),
                     URLQueryItem(name: "page", value: String(page)), URLQueryItem(name: "output", value: "json"),
                     URLQueryItem(name: "sort[]", value: sort)]
        for f in ["identifier", "title", "year", "downloads", "runtime", "genre", "subject", "licenseurl"] { items.append(URLQueryItem(name: "fl[]", value: f)) }
        c?.queryItems = items
        // URLComponents leaves "+" and "&" in values unencoded in some versions; force-encode.
        if let q = c?.percentEncodedQuery { c?.percentEncodedQuery = q.replacingOccurrences(of: "+", with: "%2B") }
        return c?.url
    }

    public static func metadataURL(_ id: String) -> URL? { URL(string: "\(host)/metadata/\(id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id)") }

    public static func thumbURL(_ id: String) -> URL? { URL(string: "\(host)/services/img/\(id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id)") }

    public static func downloadURL(id: String, file: String) -> URL? {
        let comps = file.split(separator: "/", omittingEmptySubsequences: false).map { String($0).addingPercentEncoding(withAllowedCharacters: CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/?#[]@!$&'()*+,;=:"))) ?? String($0) }
        let idEnc = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        return URL(string: "\(host)/download/\(idEnc)/\(comps.joined(separator: "/"))")
    }

    public static func detailsURL(_ id: String) -> URL? { URL(string: "\(host)/details/\(id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id)") }

    // MARK: Search parsing

    public static func parseSearch(_ data: Data) -> [Title] {
        guard let root = J.obj(data), let resp = root["response"] as? [String: Any], let docs = resp["docs"] as? [[String: Any]] else { return [] }
        var out: [Title] = []
        var seen = Set<String>()
        for d in docs {
            guard let id = J.str(d["identifier"]), let title = J.str(d["title"]), !seen.contains(id) else { continue }
            let subjects = J.strs(d["subject"])
            if ContentFilter.isBlocked(title: title, subjects: subjects) { continue }
            if !isAcceptable(license: J.str(d["licenseurl"]), year: year(from: d["year"]), id: id) { continue }
            seen.insert(id)
            var genres: [String] = []
            if let g = J.str(d["genre"]) { genres = g.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } }
            if genres.isEmpty { genres = genreTags(from: subjects) }
            out.append(Title(source: .archive, id: id, title: TextUtil.plain(fromHTML: title), year: year(from: d["year"]),
                             runtimeMinutes: Runtime.minutes(from: J.str(d["runtime"])), genres: genres,
                             thumbURL: thumbURL(id), downloads: J.int(d["downloads"])))
        }
        return out
    }

    static func year(from v: Any?) -> Int? {
        guard let s = J.str(v), let m = s.range(of: "(1[89]\\d\\d|20\\d\\d)", options: .regularExpression) else { return nil }
        return Int(s[m])
    }

    static let knownGenres = ["comedy", "drama", "horror", "sci-fi", "science fiction", "western", "romance", "thriller", "mystery", "action", "adventure",
                              "animation", "cartoon", "documentary", "musical", "crime", "fantasy", "war", "family", "film noir", "film-noir", "silent"]

    static func genreTags(from subjects: [String]) -> [String] {
        var seen = Set<String>(); var out: [String] = []
        for s in subjects {
            let l = s.lowercased()
            if knownGenres.contains(l) {
                let name = (l == "film-noir" ? "Film Noir" : l == "sci-fi" ? "Sci-Fi" : l.capitalized)
                if seen.insert(name).inserted { out.append(name) }
            }
        }
        return Array(out.prefix(3))
    }

    // MARK: Metadata parsing

    struct MediaFile {
        var name: String
        var format: String
        var source: String
        var size: Int64?
        var length: Double?
        var width: Int?
        var height: Int?
        var title: String?
    }

    static let langNames = ["en": "English", "es": "Spanish", "fr": "French", "de": "German", "it": "Italian", "pt": "Portuguese", "ru": "Russian", "ja": "Japanese", "zh": "Chinese", "nl": "Dutch"]

    public static func parseMetadata(_ data: Data, id: String) -> TitleDetail? {
        guard let root = J.obj(data), let md = root["metadata"] as? [String: Any] else { return nil }
        let rawFiles = (root["files"] as? [[String: Any]]) ?? []
        let title = TextUtil.plain(fromHTML: J.str(md["title"]) ?? id)
        let subjects = J.strs(md["subject"])
        if ContentFilter.isBlocked(title: title, subjects: subjects) { return nil }
        if !isAcceptable(license: J.str(md["licenseurl"]), year: year(from: md["year"] ?? md["date"]), id: id) { return nil }

        var files: [MediaFile] = []
        for f in rawFiles {
            guard let name = J.str(f["name"]) else { continue }
            files.append(MediaFile(name: name, format: J.str(f["format"]) ?? "", source: J.str(f["source"]) ?? "",
                                   size: J.int(f["size"]).map(Int64.init), length: J.dbl(f["length"]),
                                   width: J.int(f["width"]), height: J.int(f["height"]), title: J.str(f["title"])))
        }

        let videos = files.filter { isPlayableVideo($0) }
        let subs = files.filter { isSubtitleFile($0) }
        let groups = groupVideos(videos)

        var episodes: [Episode] = []
        for g in groups {
            let streams = g.files.compactMap { makeStream(id: id, file: $0) }
            let sorted = StreamPicker.sortBest(streams)
            guard !sorted.isEmpty else { continue }
            let stem = g.key
            let epTitle: String
            if groups.count == 1 { epTitle = title } else { epTitle = prettyStem(g.files.map { $0.name }.min(by: { $0.count < $1.count }) ?? stem) }
            let tracks = subtitleTracks(for: stem, id: id, subs: subs, single: groups.count == 1)
            let firstName = g.files.map { $0.name }.min(by: { $0.count < $1.count }) ?? ""
            let section: String? = firstName.contains("/") ? String(firstName[..<firstName.lastIndex(of: "/")!]) : nil
            episodes.append(Episode(id: g.key, title: epTitle, section: section, durationSeconds: g.files.compactMap { $0.length }.max(),
                                    streams: sorted, subtitles: tracks))
        }
        if groups.count > 1 { episodes.sort { TextUtil.naturalLess($0.id, $1.id) } }
        // A long movie plus a tiny trailer: put the long one first and drop the trailer.
        if episodes.count == 2, let a = episodes[0].durationSeconds, let b = episodes[1].durationSeconds, max(a, b) > 1800, min(a, b) < 300 {
            episodes = [a > b ? episodes[0] : episodes[1]]
            episodes[0].title = title
        }

        let runtimeMin = Runtime.minutes(from: J.str(md["runtime"])) ?? (episodes.count == 1 ? episodes[0].durationSeconds.map { Int($0 / 60) } : nil)
        let license = J.str(md["licenseurl"])
        let t = Title(source: .archive, id: id, title: title, year: year(from: md["year"] ?? md["date"]), runtimeMinutes: runtimeMin,
                      summary: nil, genres: genreTags(from: subjects), thumbURL: thumbURL(id), downloads: J.int(md["downloads"]))
        var detail = TitleDetail(title: t, description: TextUtil.plain(fromHTML: J.strs(md["description"]).joined(separator: "\n\n")),
                                 creator: J.str(md["creator"]) ?? J.str(md["director"]),
                                 licenseURL: license.flatMap { URL(string: $0) }, licenseName: licenseName(license),
                                 pageURL: detailsURL(id), episodes: episodes)
        detail.title.summary = detail.description.isEmpty ? nil : String(detail.description.prefix(400))
        return detail
    }

    static func licenseName(_ url: String?) -> String? {
        guard let u = url?.lowercased() else { return nil }
        if u.contains("publicdomain") || u.contains("/zero/") || u.contains("pdm") { return "Public domain" }
        if u.contains("creativecommons.org/licenses/") {
            let parts = u.components(separatedBy: "/licenses/").last?.split(separator: "/").first.map(String.init) ?? ""
            return parts.isEmpty ? "Creative Commons" : "Creative Commons (\(parts.uppercased()))"
        }
        return "Licensed for free viewing"
    }

    static func isPlayableVideo(_ f: MediaFile) -> Bool {
        let n = f.name.lowercased()
        guard n.hasSuffix(".mp4") || n.hasSuffix(".m4v") else { return false }
        if n.contains(".thumbs/") || n.hasPrefix("__ia_thumb") { return false }
        return true
    }

    static func isSubtitleFile(_ f: MediaFile) -> Bool {
        let n = f.name.lowercased()
        return n.hasSuffix(".srt") || n.hasSuffix(".vtt")
    }

    struct VideoGroup {
        var key: String
        var files: [MediaFile]
        var length: Double { files.compactMap { $0.length }.max() ?? 0 }
        var dir: String { key.contains("/") ? String(key[..<key.lastIndex(of: "/")!]) : "" }
    }

    /// Encoding / device tags the Archive adds to variants of the same video.
    static let variantPattern = "(?i)[ _.\\-]+(512kb|1080p|720p|480p|360p|240p|\\d{3,4}x\\d{3,4}|\\d+kbps|hd|sd|dvd\\d*|ps3|psp|iphone|ipod|ipad|large|medium|small|mobile|ntsc|pal|final|compressed|uncompressed|ia|h264|mpeg4|hq|lq|movie[ _]only|widescreen|fullscreen)(?=$|[ _.\\-])"

    /// Path stem with extension, ".asr" and encoding tags removed (lowercased).
    static func variantKey(_ name: String) -> String {
        var n = name
        if let dot = n.lastIndex(of: ".") { n = String(n[..<dot]) }
        if n.lowercased().hasSuffix(".asr") { n = String(n.dropLast(4)) }
        var prev = ""
        while prev != n {
            prev = n
            n = n.replacingOccurrences(of: variantPattern, with: "", options: .regularExpression)
        }
        return n.trimmingCharacters(in: CharacterSet(charactersIn: " _.-")).lowercased()
    }

    /// Same-name variants merge; near-identical durations in a folder merge; a long movie published in many
    /// differently named encodes collapses to one entry; extras shorter than 60% of the feature are dropped.
    static func groupVideos(_ videos: [MediaFile]) -> [VideoGroup] {
        var groups: [VideoGroup] = []
        for v in videos {
            let k = variantKey(v.name)
            if let i = groups.firstIndex(where: { $0.key == k }) { groups[i].files.append(v) } else { groups.append(VideoGroup(key: k, files: [v])) }
        }
        // Exact-duration merge inside one folder (same video, different file names).
        var merged: [VideoGroup] = []
        for g in groups {
            if g.length > 0, let i = merged.firstIndex(where: { $0.dir == g.dir && $0.length > 0 && abs($0.length - g.length) <= 0.1 }) {
                merged[i].files.append(contentsOf: g.files)
            } else { merged.append(g) }
        }
        groups = merged
        // Feature-length movie in many encodes under different names.
        let longest = groups.map { $0.length }.max() ?? 0
        if longest >= 2700 {
            let near = groups.filter { $0.length >= longest * 0.99 }
            if near.count >= 2 && !looksLikeEpisodes(near.map { $0.key }) {
                var base = near[0]
                for g in near.dropFirst() { base.files.append(contentsOf: g.files) }
                groups = [base] + groups.filter { g in !near.contains { $0.key == g.key } }
            }
            if groups.first(where: { $0.length >= longest * 0.99 }) != nil,
               groups.filter({ $0.length >= longest * 0.6 }).count == 1 {
                groups = groups.filter { $0.length >= longest * 0.6 }
            }
        }
        return groups
    }

    /// "part 1" / "part 2" / "episode 01" style names share most of their text; encodes of a movie do not.
    static func looksLikeEpisodes(_ keys: [String]) -> Bool {
        let stripped = keys.map { $0.replacingOccurrences(of: "[0-9]+", with: "", options: .regularExpression) }
        guard let first = stripped.first, first.count >= 4 else { return false }
        for other in stripped.dropFirst() {
            var n = 0
            for (a, b) in zip(first, other) { if a == b { n += 1 } else { break } }
            if Double(n) < 0.7 * Double(min(first.count, other.count)) { return false }
        }
        return true
    }

    static func makeStream(id: String, file f: MediaFile) -> StreamOption? {
        guard let url = downloadURL(id: id, file: f.name) else { return nil }
        let fmt = f.format
        var height = f.height
        let lowFormat = fmt.lowercased().contains("512kb")
        if height == nil { height = lowFormat ? 240 : nil }
        let label: String
        if let h = height {
            label = h >= 720 ? "\(h)p HD" : "\(h)p"
        } else {
            label = lowFormat ? "Low" : (f.source == "original" ? "Original" : "Standard")
        }
        return StreamOption(url: url, label: label, height: height, sizeBytes: f.size, format: fmt.isEmpty ? "mp4" : fmt)
    }

    static func prettyStem(_ key: String) -> String {
        var s = key.split(separator: "/").last.map(String.init) ?? key
        if let dot = s.lastIndex(of: "."), s.distance(from: dot, to: s.endIndex) <= 5 { s = String(s[..<dot]) }
        var prev = ""
        while prev != s { prev = s; s = s.replacingOccurrences(of: variantPattern, with: "", options: .regularExpression) }
        s = s.replacingOccurrences(of: "_", with: " ")
        return s.trimmingCharacters(in: CharacterSet(charactersIn: " .-"))
    }

    static func subtitleTracks(for stem: String, id: String, subs: [MediaFile], single: Bool) -> [SubtitleTrack] {
        var tracks: [SubtitleTrack] = []
        for s in subs {
            var base = s.name
            if let dot = base.lastIndex(of: ".") { base = String(base[..<dot]) }
            var lang = "en"
            let isASR = base.lowercased().hasSuffix(".asr")
            if isASR { base = String(base.dropLast(4)) }
            if let dot = base.lastIndex(of: "."), base.distance(from: dot, to: base.endIndex) <= 4 {
                let code = String(base[base.index(after: dot)...]).lowercased()
                if code.count >= 2, code.allSatisfy({ $0.isLetter }) { lang = String(code.prefix(2)); base = String(base[..<dot]) }
            }
            let b = variantKey(base + ".srt")
            let matches = single || b == stem || stem.hasPrefix(b) || b.hasPrefix(stem)
            guard matches, let url = downloadURL(id: id, file: s.name) else { continue }
            let langName = langNames[lang] ?? lang.uppercased()
            tracks.append(SubtitleTrack(url: url, label: isASR ? "\(langName) (auto captions)" : langName, language: lang))
        }
        // Human captions before machine ones; no duplicates.
        var seen = Set<String>()
        return tracks.filter { seen.insert($0.label).inserted }.sorted { !$0.label.contains("auto") && $1.label.contains("auto") }
    }
}

/// Picks which stream to open first and the fallback order.
public enum StreamPicker {
    public enum Preference: String, Codable, CaseIterable, Sendable {
        case auto, best, dataSaver
        public var title: String {
            switch self { case .auto: return "Auto"; case .best: return "Highest quality"; case .dataSaver: return "Data saver" }
        }
    }

    /// Highest quality first. Unknown heights sort by size.
    public static func sortBest(_ streams: [StreamOption]) -> [StreamOption] {
        let sorted = streams.sorted { a, b in
            let ha = a.height ?? rankByFormat(a), hb = b.height ?? rankByFormat(b)
            if ha != hb { return ha > hb }
            return (a.sizeBytes ?? 0) > (b.sizeBytes ?? 0)
        }
        // One entry per resolution (the bigger-bitrate file wins); unknown heights are kept.
        var seen = Set<Int>()
        return sorted.filter { s in
            guard let h = s.height else { return true }
            return seen.insert(h).inserted
        }
    }

    static func rankByFormat(_ s: StreamOption) -> Int { s.label.lowercased().contains("low") ? 240 : 480 }

    /// Order to try: the preferred one first, then the rest as fallbacks (never empty if input isn't).
    public static func ordered(_ streams: [StreamOption], preference: Preference, onCellular: Bool = false) -> [StreamOption] {
        let best = sortBest(streams)
        guard best.count > 1 else { return best }
        let target: Int
        switch preference {
        case .best: target = Int.max
        case .dataSaver: target = 360
        case .auto: target = onCellular ? 480 : 720
        }
        let capped = best.filter { ($0.height ?? rankByFormat($0)) <= target }
        let head = capped.first ?? best.last!
        // Fallbacks: other streams in descending quality, but prefer ones at or below the head first.
        let rest = best.filter { $0.id != head.id }
        let lower = rest.filter { ($0.height ?? rankByFormat($0)) <= (head.height ?? rankByFormat(head)) }
        let higher = rest.filter { !lower.contains($0) }
        return [head] + lower + higher
    }
}
