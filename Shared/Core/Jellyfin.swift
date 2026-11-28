import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Optional connection to the user's own Jellyfin server (their own media).
public struct JellyfinSession: Codable, Hashable, Sendable {
    public var baseURL: URL
    public var token: String
    public var userID: String
    public var userName: String
    public var deviceID: String

    public init(baseURL: URL, token: String, userID: String, userName: String, deviceID: String) {
        self.baseURL = baseURL; self.token = token; self.userID = userID; self.userName = userName; self.deviceID = deviceID
    }
}

public enum Jellyfin {
    public static let client = "ReelFree"

    /// "jellyfin.example.com:8096" or "http://192.168.1.5:8096/" -> clean base URL.
    public static func normalizeServer(_ raw: String) -> URL? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") { s = "http://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        guard let u = URL(string: s), u.host != nil else { return nil }
        return u
    }

    public static func authHeader(deviceID: String, token: String? = nil) -> String {
        var h = "MediaBrowser Client=\"\(client)\", Device=\"iPhone\", DeviceId=\"\(deviceID)\", Version=\"1.0.0\""
        if let t = token { h += ", Token=\"\(t)\"" }
        return h
    }

    public static func authRequest(base: URL, user: String, password: String, deviceID: String) -> URLRequest {
        var req = URLRequest(url: base.appendingPathComponent("Users/AuthenticateByName"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(authHeader(deviceID: deviceID), forHTTPHeaderField: "X-Emby-Authorization")
        req.setValue(authHeader(deviceID: deviceID), forHTTPHeaderField: "Authorization")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["Username": user, "Pw": password])
        return req
    }

    public static func parseAuth(_ data: Data, base: URL, deviceID: String) -> JellyfinSession? {
        guard let o = J.obj(data), let token = J.str(o["AccessToken"]), let user = o["User"] as? [String: Any],
              let uid = J.str(user["Id"]) else { return nil }
        return JellyfinSession(baseURL: base, token: token, userID: uid, userName: J.str(user["Name"]) ?? "", deviceID: deviceID)
    }

    public static func itemsURL(_ s: JellyfinSession, types: String = "Movie,Series", search: String? = nil, limit: Int = 60, sort: String = "DateCreated") -> URL? {
        var c = URLComponents(url: s.baseURL.appendingPathComponent("Users/\(s.userID)/Items"), resolvingAgainstBaseURL: false)
        var q = [URLQueryItem(name: "IncludeItemTypes", value: types), URLQueryItem(name: "Recursive", value: "true"),
                 URLQueryItem(name: "SortBy", value: sort), URLQueryItem(name: "SortOrder", value: "Descending"),
                 URLQueryItem(name: "Limit", value: String(limit)),
                 URLQueryItem(name: "Fields", value: "Overview,Genres,MediaSources,ProductionYear,RunTimeTicks")]
        if let search = search, !search.isEmpty { q.append(URLQueryItem(name: "searchTerm", value: search)) }
        c?.queryItems = q
        return c?.url
    }

    public static func episodesURL(_ s: JellyfinSession, seriesID: String) -> URL? {
        var c = URLComponents(url: s.baseURL.appendingPathComponent("Shows/\(seriesID)/Episodes"), resolvingAgainstBaseURL: false)
        c?.queryItems = [URLQueryItem(name: "UserId", value: s.userID), URLQueryItem(name: "Fields", value: "Overview,MediaSources,RunTimeTicks")]
        return c?.url
    }

    public static func itemURL(_ s: JellyfinSession, id: String) -> URL? {
        var c = URLComponents(url: s.baseURL.appendingPathComponent("Users/\(s.userID)/Items/\(id)"), resolvingAgainstBaseURL: false)
        c?.queryItems = nil
        return c?.url
    }

    public static func imageURL(_ s: JellyfinSession, id: String, tag: String?) -> URL? {
        var c = URLComponents(url: s.baseURL.appendingPathComponent("Items/\(id)/Images/Primary"), resolvingAgainstBaseURL: false)
        var q = [URLQueryItem(name: "maxHeight", value: "500"), URLQueryItem(name: "quality", value: "85")]
        if let t = tag { q.append(URLQueryItem(name: "tag", value: t)) }
        q.append(URLQueryItem(name: "api_key", value: s.token))
        c?.queryItems = q
        return c?.url
    }

    public static func parseItems(_ data: Data, session s: JellyfinSession) -> [Title] {
        guard let o = J.obj(data), let items = o["Items"] as? [[String: Any]] else { return [] }
        return items.compactMap { title(from: $0, session: s) }
    }

    static func title(from it: [String: Any], session s: JellyfinSession) -> Title? {
        guard let id = J.str(it["Id"]), let name = J.str(it["Name"]) else { return nil }
        let tags = it["ImageTags"] as? [String: Any]
        let ticks = J.dbl(it["RunTimeTicks"])
        return Title(source: .jellyfin, id: id, title: name, year: J.int(it["ProductionYear"]),
                     runtimeMinutes: ticks.map { Int($0 / 600_000_000) }, summary: J.str(it["Overview"]),
                     genres: Array(J.strs(it["Genres"]).prefix(3)),
                     thumbURL: imageURL(s, id: id, tag: J.str(tags?["Primary"])), ref: J.str(it["Type"]))
    }

    /// Direct file stream (works for mp4 / m4v / mov containers) and an HLS transcode that handles everything else.
    public static func streams(for id: String, container: String?, session s: JellyfinSession, sizeBytes: Int64? = nil) -> [StreamOption] {
        var out: [StreamOption] = []
        let c = (container ?? "").lowercased()
        let directOK = c.split(separator: ",").contains { ["mp4", "m4v", "mov"].contains(String($0)) }
        if directOK {
            var comps = URLComponents(url: s.baseURL.appendingPathComponent("Videos/\(id)/stream"), resolvingAgainstBaseURL: false)
            comps?.queryItems = [URLQueryItem(name: "static", value: "true"), URLQueryItem(name: "MediaSourceId", value: id),
                                 URLQueryItem(name: "DeviceId", value: s.deviceID), URLQueryItem(name: "api_key", value: s.token)]
            if let u = comps?.url { out.append(StreamOption(url: u, label: "Original file", height: 720, sizeBytes: sizeBytes, format: c.isEmpty ? "mp4" : c)) }
        }
        var h = URLComponents(url: s.baseURL.appendingPathComponent("Videos/\(id)/master.m3u8"), resolvingAgainstBaseURL: false)
        h?.queryItems = [URLQueryItem(name: "MediaSourceId", value: id), URLQueryItem(name: "DeviceId", value: s.deviceID),
                         URLQueryItem(name: "PlaySessionId", value: UUID().uuidString), URLQueryItem(name: "api_key", value: s.token),
                         URLQueryItem(name: "VideoCodec", value: "h264"), URLQueryItem(name: "AudioCodec", value: "aac,mp3"),
                         URLQueryItem(name: "SegmentContainer", value: "ts"), URLQueryItem(name: "MinSegments", value: "1"),
                         URLQueryItem(name: "BreakOnNonKeyFrames", value: "true"), URLQueryItem(name: "TranscodingMaxAudioChannels", value: "2")]
        if let u = h?.url { out.append(StreamOption(url: u, label: "Streaming (transcoded)", height: 360, format: "hls", isHLS: true)) }
        return out
    }

    static func container(from it: [String: Any]) -> (String?, Int64?) {
        let src = (it["MediaSources"] as? [[String: Any]])?.first
        return (J.str(src?["Container"]) ?? J.str(it["Container"]), J.int(src?["Size"]).map(Int64.init))
    }

    /// Builds the detail for one item (movie) or a list of episodes.
    public static func detail(movie data: Data, session s: JellyfinSession) -> TitleDetail? {
        guard let it = J.obj(data), let t = title(from: it, session: s) else { return nil }
        let (cont, size) = container(from: it)
        let ep = Episode(id: t.id, title: t.title, durationSeconds: J.dbl(it["RunTimeTicks"]).map { $0 / 10_000_000 },
                         streams: streams(for: t.id, container: cont, session: s, sizeBytes: size))
        return TitleDetail(title: t, description: t.summary ?? "", creator: nil, licenseName: "Your own media (Jellyfin)", episodes: [ep])
    }

    public static func detail(series: Title, episodes data: Data, session s: JellyfinSession) -> TitleDetail {
        var eps: [(Int, Int, Episode)] = []
        if let o = J.obj(data), let items = o["Items"] as? [[String: Any]] {
            for it in items {
                guard let id = J.str(it["Id"]), let name = J.str(it["Name"]) else { continue }
                let season = J.int(it["ParentIndexNumber"]) ?? 0, num = J.int(it["IndexNumber"]) ?? 0
                let (cont, size) = container(from: it)
                let label = num > 0 ? "E\(num) · \(name)" : name
                let e = Episode(id: id, title: label, section: "Season \(season)", durationSeconds: J.dbl(it["RunTimeTicks"]).map { $0 / 10_000_000 },
                                streams: streams(for: id, container: cont, session: s, sizeBytes: size), overview: J.str(it["Overview"]))
                eps.append((season, num, e))
            }
        }
        eps.sort { ($0.0, $0.1) < ($1.0, $1.1) }
        return TitleDetail(title: series, description: series.summary ?? "", licenseName: "Your own media (Jellyfin)", episodes: eps.map { $0.2 })
    }
}
