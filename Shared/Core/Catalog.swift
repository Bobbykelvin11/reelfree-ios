import Foundation

/// Network-facing catalog functions. Everything goes through an injectable `Fetcher` so tests and the probe can run offline or live.
public struct CatalogClient: Sendable {
    public var fetch: Fetcher

    public init(fetch: @escaping Fetcher = Net.live) { self.fetch = fetch }

    private func data(_ url: URL?, headers: [String: String] = [:]) async throws -> Data {
        guard let url = url else { throw NetError.badData }
        return try await Net.get(url, headers: headers, fetch: fetch)
    }

    public func archiveRow(_ row: Archive.Row, count: Int = 24, page: Int = 1) async throws -> [Title] {
        Archive.parseSearch(try await data(Archive.searchURL(query: Archive.rowQuery(row.query), sort: row.sort, rows: count, page: page)))
    }

    public func archiveSearch(_ text: String, count: Int = 30) async throws -> [Title] {
        guard let q = Archive.searchQuery(text) else { return [] }
        return Archive.parseSearch(try await data(Archive.searchURL(query: q, rows: count)))
    }

    public func archiveDetail(id: String) async throws -> TitleDetail {
        let d = try await data(Archive.metadataURL(id))
        guard let detail = Archive.parseMetadata(d, id: id) else { throw NetError.unavailable("This title isn't available.") }
        return detail
    }

    public func nasaSearch(_ q: String, count: Int = 24) async throws -> [Title] {
        NASA.parseSearch(try await data(NASA.searchURL(q, size: count)))
    }

    public func nasaDetail(_ title: Title) async throws -> TitleDetail {
        guard let ref = title.ref, let url = URL(string: ref) else { throw NetError.unavailable("This NASA video has no files.") }
        return NASA.parseCollection(try await data(url), title: title)
    }

    public func enrichment(for title: Title, tmdbKey: String?) async -> Enrichment? {
        if title.source != .archive && title.source != .nasa { return nil }
        if title.source == .nasa { return nil }
        if let key = tmdbKey, !key.isEmpty, let url = TMDB.searchURL(title: title.title, year: title.year, key: key),
           let d = try? await data(url), let e = TMDB.parse(d, title: title.title, year: title.year), e.posterURL != nil || e.overview != nil {
            return e
        }
        if let url = Wikipedia.searchURL(title: title.title, year: title.year),
           let d = try? await data(url, headers: ["Accept": "application/json"]) {
            return Wikipedia.parse(d, title: title.title, year: title.year)
        }
        return nil
    }

    // MARK: Jellyfin

    public func jellyfinLogin(server: URL, user: String, password: String, deviceID: String) async throws -> JellyfinSession {
        let (d, code) = try await fetch(Jellyfin.authRequest(base: server, user: user, password: password, deviceID: deviceID))
        guard (200..<300).contains(code) else { throw code == 401 ? NetError.unavailable("Wrong username or password.") : NetError.http(code) }
        guard let s = Jellyfin.parseAuth(d, base: server, deviceID: deviceID) else { throw NetError.unavailable("That doesn't look like a Jellyfin server.") }
        return s
    }

    public func jellyfinItems(_ s: JellyfinSession, types: String = "Movie,Series", search: String? = nil) async throws -> [Title] {
        let headers = ["X-Emby-Authorization": Jellyfin.authHeader(deviceID: s.deviceID, token: s.token)]
        return Jellyfin.parseItems(try await data(Jellyfin.itemsURL(s, types: types, search: search), headers: headers), session: s)
    }

    public func jellyfinDetail(_ s: JellyfinSession, title: Title) async throws -> TitleDetail {
        let headers = ["X-Emby-Authorization": Jellyfin.authHeader(deviceID: s.deviceID, token: s.token)]
        if title.ref == "Series" {
            return Jellyfin.detail(series: title, episodes: try await data(Jellyfin.episodesURL(s, seriesID: title.id), headers: headers), session: s)
        }
        guard let d = Jellyfin.detail(movie: try await data(Jellyfin.itemURL(s, id: title.id), headers: headers), session: s) else { throw NetError.badData }
        return d
    }

    public func subtitles(_ track: SubtitleTrack) async throws -> [Cue] {
        let d = try await data(track.url)
        let text = String(data: d, encoding: .utf8) ?? String(data: d, encoding: .isoLatin1) ?? ""
        return SubtitleParser.parse(text)
    }
}
