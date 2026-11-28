import Foundation

/// Legal free, ad-supported services and libraries. We only build search / deep links; playback happens in their own apps or sites.
public struct FreeService: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let blurb: String
    public let symbol: String          // SF Symbol
    public let searchTemplate: String  // {q} is replaced by the URL-encoded query
    public let homeURL: String
    public let needsLibraryCard: Bool

    public func searchURL(_ query: String) -> URL? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#/")
        let enc = query.trimmingCharacters(in: .whitespacesAndNewlines).addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        let encPath = query.trimmingCharacters(in: .whitespacesAndNewlines).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""
        let s = searchTemplate.replacingOccurrences(of: "{q}", with: enc).replacingOccurrences(of: "{p}", with: encPath)
        return URL(string: s)
    }
    public var home: URL? { URL(string: homeURL) }
}

public struct FreeLink: Identifiable, Hashable, Sendable {
    public let name: String
    public let blurb: String
    public let url: String
    public var id: String { url }
    public var link: URL? { URL(string: url) }
}

public enum FreeServices {
    public static let all: [FreeService] = [
        FreeService(id: "tubi", name: "Tubi", blurb: "Free movies & TV with ads — thousands of titles", symbol: "play.tv",
                    searchTemplate: "https://tubitv.com/search/{p}", homeURL: "https://tubitv.com", needsLibraryCard: false),
        FreeService(id: "pluto", name: "Pluto TV", blurb: "Free live channels and on-demand movies (search inside Pluto)", symbol: "antenna.radiowaves.left.and.right",
                    searchTemplate: "https://pluto.tv/on-demand", homeURL: "https://pluto.tv", needsLibraryCard: false),
        FreeService(id: "plex", name: "Plex (free)", blurb: "Free ad-supported movies and shows from Plex", symbol: "rectangle.stack.badge.play",
                    searchTemplate: "https://watch.plex.tv/search?q={q}", homeURL: "https://watch.plex.tv", needsLibraryCard: false),
        FreeService(id: "roku", name: "The Roku Channel", blurb: "Free movies and shows — works in your browser too", symbol: "tv",
                    searchTemplate: "https://therokuchannel.roku.com/search/{p}", homeURL: "https://therokuchannel.roku.com", needsLibraryCard: false),
        FreeService(id: "ytmovies", name: "YouTube Free Movies", blurb: "Full movies on YouTube, free with ads", symbol: "play.rectangle",
                    searchTemplate: "https://www.youtube.com/results?search_query={q}+full+movie+free", homeURL: "https://www.youtube.com/@youtubemovies", needsLibraryCard: false),
        FreeService(id: "justwatch", name: "JustWatch", blurb: "Shows where any title is streaming — filter by Free", symbol: "magnifyingglass",
                    searchTemplate: "https://www.justwatch.com/us/search?q={q}", homeURL: "https://www.justwatch.com", needsLibraryCard: false),
        FreeService(id: "kanopy", name: "Kanopy", blurb: "Free with a library card — acclaimed films & classics", symbol: "building.columns",
                    searchTemplate: "https://www.kanopy.com/search?query={q}", homeURL: "https://www.kanopy.com", needsLibraryCard: true),
        FreeService(id: "hoopla", name: "Hoopla", blurb: "Free with a library card — movies, shows & more", symbol: "books.vertical",
                    searchTemplate: "https://www.hoopladigital.com/search?q={q}&scope=everything", homeURL: "https://www.hoopladigital.com", needsLibraryCard: true),
    ]

    /// Channels that publish full movies for free on YouTube.
    public static let youtubeChannels: [FreeLink] = [
        FreeLink(name: "FilmRise", blurb: "Full movies and series, free with ads", url: "https://www.youtube.com/@FilmRise"),
        FreeLink(name: "Lionsgate Movies", blurb: "Full movies and trailers", url: "https://www.youtube.com/@LionsgateMovies"),
        FreeLink(name: "Timeless Classic Movies", blurb: "Classic films, free", url: "https://www.youtube.com/@TimelessClassicMovies"),
        FreeLink(name: "Popcornflix", blurb: "Free full-length movies", url: "https://www.youtube.com/@Popcornflix"),
        FreeLink(name: "Movie Central", blurb: "Free full movies", url: "https://www.youtube.com/@MovieCentral"),
        FreeLink(name: "Cinema Cult", blurb: "Cult and indie films", url: "https://www.youtube.com/@CinemaCult"),
        FreeLink(name: "YouTube Movies", blurb: "YouTube's own free-with-ads movie section", url: "https://www.youtube.com/@youtubemovies"),
    ]

    public static let others: [FreeLink] = [
        FreeLink(name: "Wikimedia Commons films", blurb: "Free-licensed films and clips (opens in Safari)", url: "https://commons.wikimedia.org/wiki/Category:Films"),
        FreeLink(name: "Internet Archive Moving Images", blurb: "The full Archive video catalog on the web", url: "https://archive.org/details/movies"),
    ]
}
