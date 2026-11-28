import Foundation
import SwiftUI
import Security
import Network
#if canImport(ReelFreeCore)
import ReelFreeCore
#endif

// MARK: - Folders

enum Paths {
    static var documents: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    /// Visible in the Files app: Files > On My iPhone > ReelFree > Movies.
    static var movies: URL {
        let u = documents.appendingPathComponent("Movies", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    static var support: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
}

// MARK: - Settings

final class SettingsStore: ObservableObject {
    private let d = UserDefaults.standard

    @Published var quality: StreamPicker.Preference { didSet { d.set(quality.rawValue, forKey: "quality") } }
    @Published var wifiOnlyDownloads: Bool { didSet { d.set(wifiOnlyDownloads, forKey: "wifiOnly") } }
    @Published var captionsByDefault: Bool { didSet { d.set(captionsByDefault, forKey: "captionsDefault") } }
    @Published var subtitleSize: Int { didSet { d.set(subtitleSize, forKey: "subSize") } }
    @Published var autoplayNext: Bool { didSet { d.set(autoplayNext, forKey: "autoplayNext") } }
    @Published var tmdbKey: String { didSet { d.set(tmdbKey, forKey: "tmdbKey") } }
    @Published var jellyfin: JellyfinSession? { didSet { Keychain.save(jellyfin) } }

    init() {
        quality = StreamPicker.Preference(rawValue: d.string(forKey: "quality") ?? "") ?? .auto
        wifiOnlyDownloads = d.bool(forKey: "wifiOnly")
        captionsByDefault = d.object(forKey: "captionsDefault") as? Bool ?? false
        subtitleSize = d.object(forKey: "subSize") as? Int ?? 1
        autoplayNext = d.object(forKey: "autoplayNext") as? Bool ?? true
        tmdbKey = d.string(forKey: "tmdbKey") ?? ""
        jellyfin = Keychain.load()
    }

    var subtitleFontSize: CGFloat { [15, 19, 24][min(max(subtitleSize, 0), 2)] }
    var deviceID: String {
        if let s = d.string(forKey: "deviceID") { return s }
        let s = UUID().uuidString
        d.set(s, forKey: "deviceID")
        return s
    }
}

enum Keychain {
    private static let service = "com.bobbymedia.reelfree.jellyfin"

    static func save(_ session: JellyfinSession?) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "session"]
        SecItemDelete(q as CFDictionary)
        guard let s = session, let data = try? JSONEncoder().encode(s) else { return }
        var add = q
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static func load() -> JellyfinSession? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "session",
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return try? JSONDecoder().decode(JellyfinSession.self, from: data)
    }
}

// MARK: - Network type

final class NetworkMonitor {
    static let shared = NetworkMonitor()
    private let monitor = NWPathMonitor()
    private(set) var isExpensive = false
    private init() {
        monitor.pathUpdateHandler = { [weak self] path in self?.isExpensive = path.isExpensive }
        monitor.start(queue: DispatchQueue(label: "reelfree.net"))
    }
}

// MARK: - Library: My List + continue watching

struct LibraryData: Codable {
    var favorites: [Title] = []
    var progress: [String: WatchProgress] = [:]
}

final class LibraryStore: ObservableObject {
    @Published private(set) var data = LibraryData()
    private let url = Paths.support.appendingPathComponent("library.json")
    private var lastSave = Date.distantPast

    init() {
        if let d = try? Data(contentsOf: url), let lib = try? JSONDecoder().decode(LibraryData.self, from: d) { data = lib }
    }

    private func save(force: Bool = true) {
        if !force && Date().timeIntervalSince(lastSave) < 4 { return }
        lastSave = Date()
        if let d = try? JSONEncoder().encode(data) { try? d.write(to: url, options: .atomic) }
    }

    // Favorites
    func isFavorite(_ t: Title) -> Bool { data.favorites.contains { $0.key == t.key } }
    func toggleFavorite(_ t: Title) {
        if let i = data.favorites.firstIndex(where: { $0.key == t.key }) { data.favorites.remove(at: i) } else { data.favorites.insert(t, at: 0) }
        save()
    }
    var favorites: [Title] { data.favorites }

    // Progress
    private func pkey(_ titleKey: String, _ episodeID: String) -> String { "\(titleKey)|\(episodeID)" }

    func progress(titleKey: String, episodeID: String) -> WatchProgress? { data.progress[pkey(titleKey, episodeID)] }

    /// Most recently watched episode (or the movie) of a title.
    func latest(titleKey: String) -> WatchProgress? {
        data.progress.values.filter { $0.titleKey == titleKey }.max { $0.updated < $1.updated }
    }

    func update(title: Title, episode: Episode, position: Double, duration: Double, force: Bool = false) {
        guard duration > 1, position >= 0 else { return }
        let ep = episode.title == title.title ? nil : episode.title
        data.progress[pkey(title.key, episode.id)] = WatchProgress(titleKey: title.key, episodeID: episode.id, title: title,
                                                                    episodeTitle: ep, position: position, duration: duration)
        save(force: force)
    }

    /// One entry per title: its latest in-progress item, newest first.
    var continueWatching: [WatchProgress] {
        var best: [String: WatchProgress] = [:]
        for p in data.progress.values {
            if let cur = best[p.titleKey], cur.updated >= p.updated { continue }
            best[p.titleKey] = p
        }
        return best.values.filter { $0.isInProgress }.sorted { $0.updated > $1.updated }
    }

    func removeProgress(titleKey: String) {
        data.progress = data.progress.filter { $0.value.titleKey != titleKey }
        save()
    }

    func clearHistory() { data.progress = [:]; save() }
}

// MARK: - Catalog (home rows, search)

struct HomeRowState: Identifiable {
    let id: String
    let title: String
    var items: [Title] = []
    var loading = true
    var failed = false
}

final class CatalogModel: ObservableObject {
    @Published var rows: [HomeRowState] = []
    @Published var hero: [Title] = []
    let client = CatalogClient()
    private var started = false

    private var loaders: [String: @Sendable () async throws -> [Title]] = [:]

    init() { buildRows() }

    private func buildRows() {
        var list: [(String, String, @Sendable () async throws -> [Title])] = []
        let c = client
        for r in Archive.homeRows { list.append((r.id, r.title, { try await c.archiveRow(r) })) }
        let nasa = NASA.homeRows
        func nasaLoader(_ q: String) -> @Sendable () async throws -> [Title] { { try await c.nasaSearch(q) } }
        if nasa.count > 0 { list.insert((nasa[0].id, nasa[0].title, nasaLoader(nasa[0].query)), at: min(3, list.count)) }
        if nasa.count > 1 { list.append((nasa[1].id, nasa[1].title, nasaLoader(nasa[1].query))) }
        rows = list.map { HomeRowState(id: $0.0, title: $0.1) }
        for l in list { loaders[l.0] = l.2 }
    }

    func loadHome(force: Bool = false) async {
        if started && !force { return }
        started = true
        if force { await MainActor.run { for i in rows.indices { rows[i].loading = true; rows[i].failed = false } } }
        let ids = rows.map { $0.id }
        // First screenful first, then the rest a few at a time.
        let batches = [Array(ids.prefix(3)), Array(ids.dropFirst(3).prefix(4)), Array(ids.dropFirst(7))]
        for batch in batches {
            await withTaskGroup(of: Void.self) { group in
                for id in batch { group.addTask { await self.loadRow(id) } }
            }
        }
    }

    func loadRow(_ id: String) async {
        guard let loader = loaders[id] else { return }
        do {
            let items = try await loader()
            await MainActor.run {
                if let i = rows.firstIndex(where: { $0.id == id }) {
                    rows[i].items = items; rows[i].loading = false; rows[i].failed = items.isEmpty
                    if id == "trending" { hero = Array(items.filter { $0.thumbURL != nil }.prefix(6)) }
                }
            }
        } catch {
            await MainActor.run {
                if let i = rows.firstIndex(where: { $0.id == id }) { rows[i].loading = false; rows[i].failed = true }
            }
        }
    }

    // Detail cache
    private var detailCache: [String: TitleDetail] = [:]
    private var enrichCache: [String: Enrichment] = [:]

    func detail(for t: Title, jellyfin: JellyfinSession?) async throws -> TitleDetail {
        if let d = detailCache[t.key] { return d }
        let d: TitleDetail
        switch t.source {
        case .archive: d = try await client.archiveDetail(id: t.id)
        case .nasa: d = try await client.nasaDetail(t)
        case .jellyfin:
            guard let s = jellyfin else { throw NetError.unavailable("Connect your Jellyfin server in Settings first.") }
            d = try await client.jellyfinDetail(s, title: t)
        }
        detailCache[t.key] = d
        return d
    }

    func enrichment(for t: Title, tmdbKey: String) async -> Enrichment? {
        if let e = enrichCache[t.key] { return e }
        let e = await client.enrichment(for: t, tmdbKey: tmdbKey)
        if let e = e { enrichCache[t.key] = e }
        return e
    }
}
