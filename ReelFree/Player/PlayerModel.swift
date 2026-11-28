import AVFoundation
import AVKit
import Combine
import MediaPlayer
import SwiftUI
#if canImport(ReelFreeCore)
import ReelFreeCore
#endif

/// Hosts the AVPlayerLayer. Owned by the model (not the SwiftUI view) so Picture in Picture keeps running after the player screen closes.
final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

struct SubtitleChoice: Identifiable, Hashable {
    enum Kind: Hashable { case off, external(SubtitleTrack), embedded(Int) }
    let id: String
    let label: String
    let kind: Kind
    static let off = SubtitleChoice(id: "off", label: "Off", kind: .off)
}

final class PlayerModel: NSObject, ObservableObject, Identifiable, AVPictureInPictureControllerDelegate {
    let id = UUID()
    let title: Title
    private(set) var queue: [Episode]
    private let settings: SettingsStore
    private let library: LibraryStore
    private let localFile: [String: URL]      // episode id -> downloaded file

    let player = AVPlayer()
    let layerView = PlayerLayerView()
    private var pip: AVPictureInPictureController?

    @Published var episode: Episode
    @Published var streams: [StreamOption] = []
    @Published var streamIndex = 0
    @Published var isPlaying = false
    @Published var isBuffering = true
    @Published var position: Double = 0
    @Published var duration: Double = 0
    @Published var controlsVisible = true
    @Published var scrubbing = false
    @Published var subtitleText: String?
    @Published var subtitleChoices: [SubtitleChoice] = [.off]
    @Published var subtitleSelection: SubtitleChoice = .off
    @Published var speed: Float = 1
    @Published var fillScreen = false
    @Published var errorMessage: String?
    @Published var pipActive = false
    @Published var pipSupported = AVPictureInPictureController.isPictureInPictureSupported()

    var onPiPStarted: ((PlayerModel) -> Void)?
    var onRestoreFromPiP: ((PlayerModel) -> Void)?
    var onPiPStopped: ((PlayerModel) -> Void)?

    private var bag = Set<AnyCancellable>()
    private var timeObserver: Any?
    private var cues: [Cue] = []
    private var legibleGroup: AVMediaSelectionGroup?
    private var legibleOptions: [AVMediaSelectionOption] = []
    private var pendingSeek: Double = 0
    private var lastSave = Date.distantPast
    private var hideTask: Task<Void, Never>?
    private var torndown = false
    private var triedStreams = Set<String>()

    init(title: Title, episode: Episode, queue: [Episode], startAt: Double, settings: SettingsStore, library: LibraryStore, localFiles: [String: URL]) {
        self.title = title
        self.episode = episode
        self.queue = queue
        self.settings = settings
        self.library = library
        self.localFile = localFiles
        super.init()
        pendingSeek = startAt
        layerView.backgroundColor = .black
        layerView.playerLayer.player = player
        layerView.playerLayer.videoGravity = .resizeAspect
        player.allowsExternalPlayback = true
        player.automaticallyWaitsToMinimizeStalling = true
        setupPiP()
        observePlayer()
        setupRemoteCommands()
        loadEpisode(episode, startAt: startAt)
    }

    deinit { if let t = timeObserver { player.removeTimeObserver(t) } }

    // MARK: Setup

    private func setupPiP() {
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
        let c = AVPictureInPictureController(playerLayer: layerView.playerLayer)
        c?.delegate = self
        if #available(iOS 14.2, *) { c?.canStartPictureInPictureAutomaticallyFromInline = true }
        pip = c
    }

    private func observePlayer() {
        player.publisher(for: \.timeControlStatus).receive(on: DispatchQueue.main).sink { [weak self] status in
            guard let self = self else { return }
            self.isPlaying = status == .playing
            self.isBuffering = status == .waitingToPlayAtSpecifiedRate
            if status == .playing { self.scheduleHide() } else { self.showControls() }
            self.updateNowPlaying()
        }.store(in: &bag)

        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] t in
            self?.tick(t.seconds)
        }

        NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime).receive(on: DispatchQueue.main).sink { [weak self] n in
            guard let self = self, (n.object as? AVPlayerItem) === self.player.currentItem else { return }
            self.finished()
        }.store(in: &bag)

        NotificationCenter.default.publisher(for: .AVPlayerItemFailedToPlayToEndTime).receive(on: DispatchQueue.main).sink { [weak self] n in
            guard let self = self, (n.object as? AVPlayerItem) === self.player.currentItem else { return }
            self.failedCurrentStream()
        }.store(in: &bag)
    }

    // MARK: Loading

    func loadEpisode(_ ep: Episode, startAt: Double) {
        episode = ep
        triedStreams = []
        errorMessage = nil
        cues = []
        subtitleText = nil
        position = startAt
        duration = ep.durationSeconds ?? 0
        pendingSeek = startAt
        if let local = localFile[ep.id] {
            streams = [StreamOption(url: local, label: "Downloaded", format: "mp4")]
        } else {
            streams = StreamPicker.ordered(ep.streams, preference: settings.quality, onCellular: NetworkMonitor.shared.isExpensive)
        }
        streamIndex = 0
        var choices: [SubtitleChoice] = [.off]
        for t in ep.subtitles { choices.append(SubtitleChoice(id: t.id, label: t.label, kind: .external(t))) }
        subtitleChoices = choices
        subtitleSelection = .off
        openStream(0)
        updateNowPlaying()
    }

    private func openStream(_ index: Int) {
        guard index < streams.count else { errorMessage = "This video couldn't be played. Try another quality or download it instead."; return }
        streamIndex = index
        let s = streams[index]
        triedStreams.insert(s.id)
        errorMessage = nil
        let asset = AVURLAsset(url: s.url)
        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = .timeDomain
        item.publisher(for: \.status).receive(on: DispatchQueue.main).sink { [weak self, weak item] status in
            guard let self = self, let item = item, item === self.player.currentItem else { return }
            switch status {
            case .readyToPlay:
                let d = item.duration.seconds
                if d.isFinite, d > 0 { self.duration = d }
                self.loadEmbeddedSubtitles(asset)
                if self.pendingSeek > 1 {
                    let target = self.pendingSeek
                    self.pendingSeek = 0
                    self.player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
                }
                self.player.rate = self.speed
            case .failed:
                self.failedCurrentStream()
            default: break
            }
        }.store(in: &bag)
        player.replaceCurrentItem(with: item)
        try? AVAudioSession.sharedInstance().setActive(true)
        player.playImmediately(atRate: speed)
    }

    private func failedCurrentStream() {
        let keepPos = position > 1 ? position : pendingSeek
        pendingSeek = keepPos
        if let next = streams.indices.first(where: { !triedStreams.contains(streams[$0].id) }) { openStream(next) }
        else { errorMessage = "This video couldn't be played. Check your connection, or try again later."; isBuffering = false }
    }

    func retry() {
        triedStreams = []
        pendingSeek = position
        openStream(0)
    }

    func selectStream(_ index: Int) {
        guard index != streamIndex, index < streams.count else { return }
        pendingSeek = position
        openStream(index)
    }

    private func loadEmbeddedSubtitles(_ asset: AVAsset) {
        Task { [weak self] in
            guard let group = try? await asset.loadMediaSelectionGroup(for: .legible) else { return }
            await MainActor.run {
                guard let self = self else { return }
                self.legibleGroup = group
                self.legibleOptions = group.options.filter { !$0.hasMediaCharacteristic(.containsOnlyForcedSubtitles) }
                var choices = self.subtitleChoices.filter { if case .embedded = $0.kind { return false }; return true }
                for (i, o) in self.legibleOptions.enumerated() { choices.append(SubtitleChoice(id: "emb\(i)", label: o.displayName, kind: .embedded(i))) }
                self.subtitleChoices = choices
                if self.settings.captionsByDefault, self.subtitleSelection.kind == .off, choices.count > 1 { self.selectSubtitle(choices[1]) }
            }
        }
    }

    // MARK: Subtitles

    func selectSubtitle(_ choice: SubtitleChoice) {
        subtitleSelection = choice
        subtitleText = nil
        cues = []
        if let g = legibleGroup, let item = player.currentItem { item.select(nil, in: g) }
        switch choice.kind {
        case .off: break
        case .embedded(let i):
            if let g = legibleGroup, i < legibleOptions.count, let item = player.currentItem { item.select(legibleOptions[i], in: g) }
        case .external(let track):
            Task { [weak self] in
                let parsed: [Cue]
                if track.url.isFileURL {
                    let d = (try? Data(contentsOf: track.url)) ?? Data()
                    parsed = SubtitleParser.parse(String(data: d, encoding: .utf8) ?? String(data: d, encoding: .isoLatin1) ?? "")
                } else {
                    parsed = (try? await CatalogClient().subtitles(track)) ?? []
                }
                await MainActor.run { if self?.subtitleSelection == choice { self?.cues = parsed } }
            }
        }
    }

    /// Selects captions on first load if the user prefers them.
    func autoSelectCaptionsIfWanted() {
        if settings.captionsByDefault, subtitleSelection.kind == .off, let first = subtitleChoices.dropFirst().first { selectSubtitle(first) }
    }

    // MARK: Ticking

    private func tick(_ t: Double) {
        guard t.isFinite, !scrubbing else { return }
        position = t
        if !cues.isEmpty { let c = SubtitleParser.cue(at: t, in: cues)?.text; if c != subtitleText { subtitleText = c } }
        if Date().timeIntervalSince(lastSave) > 5 { saveProgress() }
    }

    func saveProgress(force: Bool = false) {
        lastSave = Date()
        guard duration > 1, position > 0 else { return }
        library.update(title: title, episode: episode, position: position, duration: duration, force: force)
    }

    private func finished() {
        library.update(title: title, episode: episode, position: duration, duration: duration, force: true)
        if settings.autoplayNext, let idx = queue.firstIndex(where: { $0.id == episode.id }), idx + 1 < queue.count {
            let next = queue[idx + 1]
            loadEpisode(next, startAt: library.progress(titleKey: title.key, episodeID: next.id)?.resumePosition ?? 0)
        } else {
            isPlaying = false
            showControls(autoHide: false)
        }
    }

    var hasNextEpisode: Bool {
        guard let idx = queue.firstIndex(where: { $0.id == episode.id }) else { return false }
        return idx + 1 < queue.count
    }
    func playNext() {
        guard let idx = queue.firstIndex(where: { $0.id == episode.id }), idx + 1 < queue.count else { return }
        saveProgress(force: true)
        let next = queue[idx + 1]
        loadEpisode(next, startAt: library.progress(titleKey: title.key, episodeID: next.id)?.resumePosition ?? 0)
    }

    // MARK: Controls

    func togglePlay() {
        if player.timeControlStatus == .paused { if position >= duration - 1, duration > 0 { seek(to: 0) }; player.playImmediately(atRate: speed) } else { player.pause() }
        showControls()
    }

    func seek(to seconds: Double) {
        let t = min(max(seconds, 0), max(duration - 0.5, 0))
        position = t
        player.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }
    func skip(_ delta: Double) { seek(to: position + delta); showControls() }

    func setSpeed(_ s: Float) {
        speed = s
        if player.timeControlStatus == .playing { player.rate = s }
    }

    func toggleFill() {
        fillScreen.toggle()
        layerView.playerLayer.videoGravity = fillScreen ? .resizeAspectFill : .resizeAspect
    }

    func showControls(autoHide: Bool = true) {
        controlsVisible = true
        hideTask?.cancel()
        if autoHide && isPlaying { scheduleHide() }
    }

    func toggleControls() {
        if controlsVisible { hideTask?.cancel(); controlsVisible = false } else { showControls() }
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run { if self?.isPlaying == true, self?.scrubbing == false { self?.controlsVisible = false } }
        }
    }

    // MARK: PiP

    func startPiP() { if pip?.isPictureInPicturePossible == true { pip?.startPictureInPicture() } }

    func pictureInPictureControllerWillStartPictureInPicture(_ c: AVPictureInPictureController) {
        pipActive = true
        onPiPStarted?(self)
    }
    func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) {
        pipActive = false
        onPiPStopped?(self)
    }
    func pictureInPictureController(_ c: AVPictureInPictureController,
                                    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        onRestoreFromPiP?(self)
        completionHandler(true)
    }

    // MARK: Lock screen / Control Center

    private func setupRemoteCommands() {
        let cc = MPRemoteCommandCenter.shared()
        cc.playCommand.removeTarget(nil); cc.pauseCommand.removeTarget(nil); cc.togglePlayPauseCommand.removeTarget(nil)
        cc.skipForwardCommand.removeTarget(nil); cc.skipBackwardCommand.removeTarget(nil); cc.changePlaybackPositionCommand.removeTarget(nil)
        cc.playCommand.addTarget { [weak self] _ in self?.player.playImmediately(atRate: self?.speed ?? 1); return .success }
        cc.pauseCommand.addTarget { [weak self] _ in self?.player.pause(); return .success }
        cc.togglePlayPauseCommand.addTarget { [weak self] _ in self?.togglePlay(); return .success }
        cc.skipForwardCommand.preferredIntervals = [15]
        cc.skipBackwardCommand.preferredIntervals = [15]
        cc.skipForwardCommand.addTarget { [weak self] _ in self?.skip(15); return .success }
        cc.skipBackwardCommand.addTarget { [weak self] _ in self?.skip(-15); return .success }
        cc.changePlaybackPositionCommand.addTarget { [weak self] e in
            if let e = e as? MPChangePlaybackPositionCommandEvent { self?.seek(to: e.positionTime) }
            return .success
        }
    }

    private func updateNowPlaying() {
        guard !torndown else { return }
        var info: [String: Any] = [MPMediaItemPropertyTitle: episode.title == title.title ? title.title : "\(title.title) – \(episode.title)",
                                   MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
                                   MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(speed) : 0.0]
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: Teardown

    func teardown() {
        guard !torndown else { return }
        saveProgress(force: true)
        torndown = true
        hideTask?.cancel()
        if pipActive { pip?.stopPictureInPicture() }
        player.pause()
        player.replaceCurrentItem(with: nil)
        let cc = MPRemoteCommandCenter.shared()
        cc.playCommand.removeTarget(nil); cc.pauseCommand.removeTarget(nil); cc.togglePlayPauseCommand.removeTarget(nil)
        cc.skipForwardCommand.removeTarget(nil); cc.skipBackwardCommand.removeTarget(nil); cc.changePlaybackPositionCommand.removeTarget(nil)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        bag.removeAll()
    }
}
