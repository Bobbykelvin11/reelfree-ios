import SwiftUI
import AVFoundation
#if canImport(ReelFreeCore)
import ReelFreeCore
#endif

enum Theme {
    static let bg = Color(red: 0.055, green: 0.055, blue: 0.075)
    static let card = Color(red: 0.13, green: 0.13, blue: 0.16)
    static let accent = Color(red: 1.0, green: 0.35, blue: 0.21)
    static let secondary = Color.white.opacity(0.62)
}

final class AppState: ObservableObject {
    @Published var tab = 0
    @Published var player: PlayerModel?
    private var pipHolder: PlayerModel?

    let settings = SettingsStore()
    let library = LibraryStore()
    let catalog = CatalogModel()
    let downloads = DownloadManager.shared

    /// Opens the full-screen player for a title's episode, resuming where the user left off and preferring a downloaded copy.
    func play(detail: TitleDetail, episode: Episode, startOver: Bool = false) {
        guard !episode.streams.isEmpty || downloads.completed(titleKey: detail.title.key, episodeID: episode.id) != nil else { return }
        // If something is already in Picture in Picture, close that first.
        pipHolder?.teardown(); pipHolder = nil
        player?.teardown()

        var local: [String: URL] = [:]
        for e in detail.episodes {
            if let r = downloads.completed(titleKey: detail.title.key, episodeID: e.id), let u = r.fileURL { local[e.id] = u }
        }
        // Downloaded copies bring their saved captions along.
        var ep = episode
        if let r = downloads.completed(titleKey: detail.title.key, episodeID: episode.id), let su = r.subtitleURL, ep.subtitles.isEmpty {
            ep.subtitles = [SubtitleTrack(url: su, label: r.subtitleLabel ?? "English")]
        }
        let start = startOver ? 0 : (library.progress(titleKey: detail.title.key, episodeID: episode.id)?.resumePosition ?? 0)
        let idx = detail.episodes.firstIndex { $0.id == episode.id } ?? 0
        let model = PlayerModel(title: detail.title, episode: ep, queue: Array(detail.episodes[idx...]), startAt: start,
                                settings: settings, library: library, localFiles: local)
        model.onPiPStarted = { [weak self] m in self?.pipHolder = m; self?.player = nil }
        model.onRestoreFromPiP = { [weak self] m in self?.pipHolder = nil; self?.player = m }
        model.onPiPStopped = { [weak self] m in
            guard let self = self else { return }
            if self.player !== m { m.teardown(); if self.pipHolder === m { self.pipHolder = nil } }
        }
        player = model
    }

    func closePlayer() {
        guard let m = player else { return }
        player = nil
        if m.pipActive { pipHolder = m } else { m.teardown() }
    }

    /// Plays a downloaded file even when offline (no network detail needed).
    func playDownloaded(_ rec: DownloadRecord) {
        guard let url = rec.fileURL, FileManager.default.fileExists(atPath: url.path) else { return }
        var subs: [SubtitleTrack] = []
        if let su = rec.subtitleURL { subs = [SubtitleTrack(url: su, label: rec.subtitleLabel ?? "English")] }
        let stream = StreamOption(url: url, label: "Downloaded", format: "mp4")
        let ep = Episode(id: rec.episodeID, title: rec.episodeTitle ?? rec.title.title, streams: [stream], subtitles: subs)
        let detail = TitleDetail(title: rec.title, episodes: [ep])
        play(detail: detail, episode: ep)
    }
}
