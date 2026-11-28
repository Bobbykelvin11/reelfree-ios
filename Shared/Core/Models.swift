import Foundation

/// Where a title comes from. Everything here is a legal, free source.
public enum Source: String, Codable, Hashable, Sendable {
    case archive   // Internet Archive (public domain / Creative Commons / archive-hosted films)
    case nasa      // NASA Image and Video Library (public domain)
    case jellyfin  // the user's own Jellyfin server

    public var displayName: String {
        switch self {
        case .archive: return "Internet Archive"
        case .nasa: return "NASA"
        case .jellyfin: return "My Jellyfin"
        }
    }
}

public struct Title: Codable, Hashable, Identifiable, Sendable {
    public var source: Source
    public var id: String            // archive identifier / nasa_id / jellyfin item id
    public var title: String
    public var year: Int?
    public var runtimeMinutes: Int?
    public var summary: String?
    public var genres: [String]
    public var thumbURL: URL?
    public var downloads: Int?
    public var ref: String?          // NASA: collection.json URL; Jellyfin: item type (Movie/Series)

    public init(source: Source, id: String, title: String, year: Int? = nil, runtimeMinutes: Int? = nil,
                summary: String? = nil, genres: [String] = [], thumbURL: URL? = nil, downloads: Int? = nil, ref: String? = nil) {
        self.source = source; self.id = id; self.title = title; self.year = year
        self.runtimeMinutes = runtimeMinutes; self.summary = summary; self.genres = genres
        self.thumbURL = thumbURL; self.downloads = downloads; self.ref = ref
    }

    /// Stable key used for favorites / history.
    public var key: String { "\(source.rawValue):\(id)" }

    public var subtitleLine: String {
        var parts: [String] = []
        if let y = year { parts.append(String(y)) }
        if let m = runtimeMinutes, m > 0 { parts.append(Runtime.pretty(minutes: m)) }
        return parts.joined(separator: " · ")
    }
}

public struct StreamOption: Codable, Hashable, Identifiable, Sendable {
    public var url: URL
    public var label: String         // "480p", "Low (240p)"
    public var height: Int?
    public var sizeBytes: Int64?
    public var format: String
    public var isHLS: Bool

    public var id: String { url.absoluteString }

    public init(url: URL, label: String, height: Int? = nil, sizeBytes: Int64? = nil, format: String = "mp4", isHLS: Bool = false) {
        self.url = url; self.label = label; self.height = height; self.sizeBytes = sizeBytes; self.format = format; self.isHLS = isHLS
    }

    public var detailLabel: String {
        if let s = sizeBytes, s > 0 { return "\(label) · \(ByteSize.pretty(s))" }
        return label
    }
}

public struct SubtitleTrack: Codable, Hashable, Identifiable, Sendable {
    public var url: URL
    public var label: String
    public var language: String
    public var id: String { url.absoluteString }
    public init(url: URL, label: String, language: String = "en") { self.url = url; self.label = label; self.language = language }
}

public struct Episode: Codable, Hashable, Identifiable, Sendable {
    public var id: String            // path stem (archive) / item id
    public var title: String
    public var section: String?      // season / folder
    public var durationSeconds: Double?
    public var streams: [StreamOption]   // best first
    public var subtitles: [SubtitleTrack]
    public var overview: String?

    public init(id: String, title: String, section: String? = nil, durationSeconds: Double? = nil,
                streams: [StreamOption], subtitles: [SubtitleTrack] = [], overview: String? = nil) {
        self.id = id; self.title = title; self.section = section; self.durationSeconds = durationSeconds
        self.streams = streams; self.subtitles = subtitles; self.overview = overview
    }
}

public struct TitleDetail: Codable, Hashable, Sendable {
    public var title: Title
    public var description: String
    public var creator: String?
    public var licenseURL: URL?
    public var licenseName: String?
    public var pageURL: URL?
    public var episodes: [Episode]

    public init(title: Title, description: String = "", creator: String? = nil, licenseURL: URL? = nil,
                licenseName: String? = nil, pageURL: URL? = nil, episodes: [Episode] = []) {
        self.title = title; self.description = description; self.creator = creator
        self.licenseURL = licenseURL; self.licenseName = licenseName; self.pageURL = pageURL; self.episodes = episodes
    }

    public var isSeries: Bool { episodes.count > 1 }
    public var isPlayable: Bool { episodes.contains { !$0.streams.isEmpty } }
    public var hasSubtitles: Bool { episodes.contains { !$0.subtitles.isEmpty } }
}

/// Resume bookkeeping for one playable (a movie or one episode).
public struct WatchProgress: Codable, Hashable, Sendable {
    public var titleKey: String
    public var episodeID: String
    public var title: Title
    public var episodeTitle: String?
    public var position: Double
    public var duration: Double
    public var updated: Date

    public init(titleKey: String, episodeID: String, title: Title, episodeTitle: String?, position: Double, duration: Double, updated: Date = Date()) {
        self.titleKey = titleKey; self.episodeID = episodeID; self.title = title
        self.episodeTitle = episodeTitle; self.position = position; self.duration = duration; self.updated = updated
    }

    public var fraction: Double { duration > 0 ? min(max(position / duration, 0), 1) : 0 }
    /// Worth showing in "Continue watching": started (>20 s) and not basically finished.
    public var isInProgress: Bool { position > 20 && fraction < 0.95 }
    public var isFinished: Bool { fraction >= 0.95 }
    /// Where playback should start: nothing if barely started or finished.
    public var resumePosition: Double { (position > 20 && fraction < 0.95) ? max(position - 3, 0) : 0 }
}
