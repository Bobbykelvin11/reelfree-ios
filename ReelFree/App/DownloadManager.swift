import Foundation
import Photos
import SwiftUI
#if canImport(ReelFreeCore)
import ReelFreeCore
#endif

struct DownloadRecord: Codable, Identifiable, Hashable {
    enum State: String, Codable { case downloading, paused, completed, failed }
    var id: String
    var title: Title
    var episodeID: String
    var episodeTitle: String?
    var streamURL: URL
    var quality: String
    var state: State
    var receivedBytes: Int64 = 0
    var totalBytes: Int64 = 0
    var fileName: String?
    var subtitleFileName: String?
    var subtitleLabel: String?
    var error: String?
    var added: Date = Date()
    var resumeData: Data?

    var displayName: String { episodeTitle.map { "\(title.title) · \($0)" } ?? title.title }
    var fraction: Double { totalBytes > 0 ? min(Double(receivedBytes) / Double(totalBytes), 1) : 0 }
    var fileURL: URL? { fileName.map { Paths.movies.appendingPathComponent($0) } }
    var subtitleURL: URL? { subtitleFileName.map { Paths.movies.appendingPathComponent($0) } }
}

/// Background downloads (keep going while the app is closed) into Documents/Movies, which shows up in the Files app.
final class DownloadManager: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let shared = DownloadManager()
    static let sessionID = "com.bobbymedia.reelfree.downloads"

    @Published private(set) var records: [DownloadRecord] = []
    var backgroundCompletion: (() -> Void)?

    private let store = Paths.support.appendingPathComponent("downloads.json")
    private var lastPublish: [String: Date] = [:]

    lazy var session: URLSession = {
        let c = URLSessionConfiguration.background(withIdentifier: DownloadManager.sessionID)
        c.sessionSendsLaunchEvents = true
        c.isDiscretionary = false
        c.waitsForConnectivity = true
        c.httpMaximumConnectionsPerHost = 2
        return URLSession(configuration: c, delegate: self, delegateQueue: .main)
    }()

    private override init() {
        super.init()
        if let d = try? Data(contentsOf: store), let r = try? JSONDecoder().decode([DownloadRecord].self, from: d) { records = r }
        // Re-attach to tasks the system kept running while we were closed.
        session.getAllTasks { [weak self] tasks in
            DispatchQueue.main.async {
                guard let self = self else { return }
                let live = Set(tasks.compactMap { $0.taskDescription })
                for i in self.records.indices where self.records[i].state == .downloading && !live.contains(self.records[i].id) {
                    self.records[i].state = .paused
                }
                self.persist()
            }
        }
    }

    private func persist() {
        if let d = try? JSONEncoder().encode(records) { try? d.write(to: store, options: .atomic) }
    }

    // MARK: Queries

    func record(titleKey: String, episodeID: String) -> DownloadRecord? {
        records.first { $0.title.key == titleKey && $0.episodeID == episodeID }
    }
    func completed(titleKey: String, episodeID: String) -> DownloadRecord? {
        guard let r = record(titleKey: titleKey, episodeID: episodeID), r.state == .completed,
              let u = r.fileURL, FileManager.default.fileExists(atPath: u.path) else { return nil }
        return r
    }
    var totalBytesOnDisk: Int64 {
        var sum: Int64 = 0
        for r in records where r.state == .completed {
            guard let u = r.fileURL else { continue }
            let attrs = try? FileManager.default.attributesOfItem(atPath: u.path)
            sum += (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        }
        return sum
    }

    // MARK: Start / pause / resume / delete

    @discardableResult
    func start(title: Title, episode: Episode, stream: StreamOption) -> DownloadRecord? {
        if let existing = record(titleKey: title.key, episodeID: episode.id) {
            if existing.state == .completed { return existing }
            resume(existing.id)
            return existing
        }
        let rec = DownloadRecord(id: UUID().uuidString, title: title, episodeID: episode.id,
                                 episodeTitle: episode.title == title.title ? nil : episode.title,
                                 streamURL: stream.url, quality: stream.label, state: .downloading,
                                 totalBytes: stream.sizeBytes ?? 0)
        records.insert(rec, at: 0)
        persist()
        begin(rec.id)
        // Captions are tiny: keep a copy for offline viewing.
        if let sub = episode.subtitles.first { fetchSubtitle(sub, for: rec.id) }
        return rec
    }

    private func begin(_ id: String) {
        guard let i = records.firstIndex(where: { $0.id == id }) else { return }
        var req = URLRequest(url: records[i].streamURL)
        req.allowsCellularAccess = !UserDefaults.standard.bool(forKey: "wifiOnly")
        req.setValue(Net.userAgent, forHTTPHeaderField: "User-Agent")
        let task: URLSessionDownloadTask
        if let rd = records[i].resumeData { task = session.downloadTask(withResumeData: rd) } else { task = session.downloadTask(with: req) }
        task.taskDescription = id
        records[i].state = .downloading
        records[i].error = nil
        records[i].resumeData = nil
        persist()
        task.resume()
    }

    func pause(_ id: String) {
        guard let i = records.firstIndex(where: { $0.id == id }), records[i].state == .downloading else { return }
        records[i].state = .paused
        persist()
        session.getAllTasks { tasks in
            guard let t = tasks.first(where: { $0.taskDescription == id }) as? URLSessionDownloadTask else { return }
            t.cancel(byProducingResumeData: { data in
                DispatchQueue.main.async {
                    if let j = self.records.firstIndex(where: { $0.id == id }) { self.records[j].resumeData = data; self.persist() }
                }
            })
        }
    }

    func resume(_ id: String) {
        guard let i = records.firstIndex(where: { $0.id == id }), records[i].state != .completed else { return }
        session.getAllTasks { tasks in
            DispatchQueue.main.async {
                // If an old task is somehow still alive, let it run.
                if tasks.contains(where: { $0.taskDescription == id && $0.state == .running }) { return }
                self.begin(id)
            }
        }
    }

    func delete(_ id: String) {
        guard let i = records.firstIndex(where: { $0.id == id }) else { return }
        let rec = records[i]
        records.remove(at: i)
        persist()
        session.getAllTasks { tasks in tasks.filter { $0.taskDescription == id }.forEach { $0.cancel() } }
        if let u = rec.fileURL { try? FileManager.default.removeItem(at: u) }
        if let u = rec.subtitleURL { try? FileManager.default.removeItem(at: u) }
    }

    // MARK: Captions

    private func fetchSubtitle(_ sub: SubtitleTrack, for id: String) {
        URLSession.shared.dataTask(with: sub.url) { data, resp, _ in
            guard let data = data, (resp as? HTTPURLResponse)?.statusCode == 200 else { return }
            DispatchQueue.main.async {
                guard let i = self.records.firstIndex(where: { $0.id == id }) else { return }
                let base = self.baseName(for: self.records[i])
                let ext = sub.url.pathExtension.isEmpty ? "srt" : sub.url.pathExtension
                let name = "\(base).\(ext)"
                try? data.write(to: Paths.movies.appendingPathComponent(name), options: .atomic)
                self.records[i].subtitleFileName = name
                self.records[i].subtitleLabel = sub.label
                self.persist()
            }
        }.resume()
    }

    // MARK: File names

    private func baseName(for r: DownloadRecord) -> String {
        var n = r.title.title
        if let y = r.title.year { n += " (\(y))" }
        if let e = r.episodeTitle { n += " - \(e)" }
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|\n\r\t")
        n = n.components(separatedBy: bad).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        if n.count > 90 { n = String(n.prefix(90)) }
        return n.isEmpty ? "Movie" : n
    }

    private func uniqueFileName(_ base: String, ext: String) -> String {
        var name = "\(base).\(ext)"
        var n = 2
        while FileManager.default.fileExists(atPath: Paths.movies.appendingPathComponent(name).path) {
            name = "\(base) \(n).\(ext)"; n += 1
        }
        return name
    }

    // MARK: URLSessionDownloadDelegate

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let id = downloadTask.taskDescription, let i = records.firstIndex(where: { $0.id == id }) else { return }
        let now = Date()
        if let last = lastPublish[id], now.timeIntervalSince(last) < 0.5, totalBytesWritten < totalBytesExpectedToWrite { return }
        lastPublish[id] = now
        records[i].receivedBytes = totalBytesWritten
        if totalBytesExpectedToWrite > 0 { records[i].totalBytes = totalBytesExpectedToWrite }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let id = downloadTask.taskDescription, let i = records.firstIndex(where: { $0.id == id }) else { return }
        let code = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 200
        guard (200..<300).contains(code) else {
            records[i].state = .failed
            records[i].error = "The server answered with error \(code)."
            persist()
            return
        }
        let ext = records[i].streamURL.pathExtension.isEmpty ? "mp4" : records[i].streamURL.pathExtension
        let name = uniqueFileName(baseName(for: records[i]), ext: ext)
        var dest = Paths.movies.appendingPathComponent(name)
        do {
            try FileManager.default.moveItem(at: location, to: dest)
            var rv = URLResourceValues(); rv.isExcludedFromBackup = true
            try? dest.setResourceValues(rv)
            records[i].fileName = name
            records[i].state = .completed
            records[i].receivedBytes = records[i].totalBytes
            records[i].error = nil
            records[i].resumeData = nil
        } catch {
            records[i].state = .failed
            records[i].error = "Couldn't save the file: \(error.localizedDescription)"
        }
        persist()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error = error, let id = task.taskDescription, let i = records.firstIndex(where: { $0.id == id }) else { return }
        let ns = error as NSError
        if records[i].state == .paused || records[i].state == .completed { return }
        if ns.code == NSURLErrorCancelled && !records.contains(where: { $0.id == id }) { return }
        records[i].state = .failed
        records[i].error = ns.code == NSURLErrorNotConnectedToInternet ? "No internet connection." : ns.localizedDescription
        if let rd = ns.userInfo[NSURLSessionDownloadTaskResumeData] as? Data { records[i].resumeData = rd }
        persist()
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        DispatchQueue.main.async {
            self.persist()
            self.backgroundCompletion?()
            self.backgroundCompletion = nil
        }
    }

    // MARK: Export

    func saveToPhotos(_ id: String) async throws {
        guard let rec = records.first(where: { $0.id == id }), let url = rec.fileURL else { throw NetError.unavailable("File not found.") }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw NetError.unavailable("Allow photo access in Settings > ReelFree > Photos to save videos to your gallery.")
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }
    }
}
