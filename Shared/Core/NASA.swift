import Foundation

/// NASA Image and Video Library (images-api.nasa.gov): public-domain space video, no key needed.
public enum NASA {
    public static func searchURL(_ q: String, page: Int = 1, size: Int = 24) -> URL? {
        var c = URLComponents(string: "https://images-api.nasa.gov/search")
        c?.queryItems = [URLQueryItem(name: "q", value: q), URLQueryItem(name: "media_type", value: "video"),
                         URLQueryItem(name: "page", value: String(page)), URLQueryItem(name: "page_size", value: String(size))]
        return c?.url
    }

    public static let homeRows: [(id: String, title: String, query: String)] = [
        ("nasa-apollo", "NASA · Apollo & the Moon", "apollo moon"),
        ("nasa-docs", "NASA · Space documentaries", "documentary space"),
    ]

    public static func parseSearch(_ data: Data) -> [Title] {
        guard let root = J.obj(data), let coll = root["collection"] as? [String: Any], let items = coll["items"] as? [[String: Any]] else { return [] }
        var out: [Title] = []
        for it in items {
            guard let d = (it["data"] as? [[String: Any]])?.first, let nid = J.str(d["nasa_id"]), let title = J.str(d["title"]) else { continue }
            let href = J.str(it["href"])
            var thumb: URL?
            if let links = it["links"] as? [[String: Any]] {
                let prev = links.first { J.str($0["rel"]) == "preview" } ?? links.first { J.str($0["render"]) == "image" }
                if let h = J.str(prev?["href"]) { thumb = Net.https(h) }
            }
            let desc = J.str(d["description"]).map { TextUtil.plain(fromHTML: $0) } ?? ""
            let year = J.str(d["date_created"]).flatMap { Int($0.prefix(4)) }
            let tr = desc.range(of: "TRT:\\s*(\\d+:\\d+(:\\d+)?)", options: .regularExpression).map { String(desc[$0]).replacingOccurrences(of: "TRT:", with: "").trimmingCharacters(in: .whitespaces) }
            out.append(Title(source: .nasa, id: nid, title: TextUtil.plain(fromHTML: title), year: year,
                             runtimeMinutes: Runtime.minutes(from: tr), summary: String(desc.prefix(1500)), genres: ["Space"],
                             thumbURL: thumb, ref: href))
        }
        return out
    }

    /// `collection.json` is a JSON array of asset URLs.
    public static func parseCollection(_ data: Data, title: Title) -> TitleDetail {
        let urls = ((try? JSONSerialization.jsonObject(with: data)) as? [String]) ?? []
        let tiers: [(String, String, Int)] = [("~orig.mp4", "Original", 1080), ("~large.mp4", "720p HD", 720), ("~medium.mp4", "480p", 480),
                                              ("~small.mp4", "360p", 360), ("~mobile.mp4", "270p", 270), ("~preview.mp4", "Preview", 240)]
        var streams: [StreamOption] = []
        for (suffix, label, h) in tiers {
            if let u = urls.first(where: { $0.lowercased().hasSuffix(suffix) }), let url = Net.https(u) {
                streams.append(StreamOption(url: url, label: label, height: h, format: "mp4"))
            }
        }
        var subs: [SubtitleTrack] = []
        for u in urls where u.lowercased().hasSuffix(".vtt") || u.lowercased().hasSuffix(".srt") {
            if let url = Net.https(u) { subs.append(SubtitleTrack(url: url, label: "English", language: "en")) }
        }
        let ep = Episode(id: title.id, title: title.title, streams: streams, subtitles: subs)
        let t = title
        return TitleDetail(title: t, description: title.summary ?? "", creator: "NASA", licenseName: "Public domain (NASA)",
                           pageURL: URL(string: "https://images.nasa.gov/details/\(title.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? title.id)"),
                           episodes: streams.isEmpty ? [] : [ep])
    }
}
