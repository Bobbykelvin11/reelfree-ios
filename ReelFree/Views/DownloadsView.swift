import SwiftUI
#if canImport(ReelFreeCore)
import ReelFreeCore
#endif

struct DownloadsView: View {
    @EnvironmentObject var downloads: DownloadManager
    @EnvironmentObject var app: AppState
    @State private var message: String?
    @State private var showMessage = false

    var body: some View {
        NavigationStack {
            List {
                let active = downloads.records.filter { $0.state != .completed }
                let done = downloads.records.filter { $0.state == .completed }
                if downloads.records.isEmpty {
                    EmptyState(icon: "arrow.down.circle", title: "No downloads yet",
                               message: "Open any title and tap Download. Downloads keep going in the background, play offline, and show up in the Files app under ReelFree.")
                        .listRowBackground(Color.clear).listRowSeparator(.hidden)
                }
                if !active.isEmpty {
                    Section("Downloading") { ForEach(active) { row($0) } }
                }
                if !done.isEmpty {
                    Section("Saved on this iPhone · \(ByteSize.pretty(downloads.totalBytesOnDisk))") { ForEach(done) { row($0) } }
                }
                if !done.isEmpty {
                    Section {
                        Text("Find these files in the Files app: On My iPhone > ReelFree > Movies. Use Save to Photos to put one in your gallery.")
                            .font(.caption).foregroundColor(Theme.secondary)
                    }
                }
            }
            .scrollContentBackgroundCompat()
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Downloads")
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .alert(message ?? "", isPresented: $showMessage) { Button("OK", role: .cancel) {} }
        }
    }

    private func row(_ r: DownloadRecord) -> some View {
        HStack(spacing: 12) {
            RemoteImage(url: r.title.thumbURL).frame(width: 96, height: 54).cornerRadius(8)
            VStack(alignment: .leading, spacing: 4) {
                Text(r.displayName).font(.subheadline.weight(.semibold)).foregroundColor(.white).lineLimit(2)
                switch r.state {
                case .downloading:
                    ProgressView(value: r.fraction).tint(Theme.accent)
                    Text("\(ByteSize.pretty(r.receivedBytes)) of \(r.totalBytes > 0 ? ByteSize.pretty(r.totalBytes) : "?") · \(r.quality)")
                        .font(.caption).foregroundColor(Theme.secondary)
                case .paused:
                    ProgressView(value: r.fraction).tint(.gray)
                    Text("Paused · \(Int(r.fraction * 100))%").font(.caption).foregroundColor(Theme.secondary)
                case .failed:
                    Text(r.error ?? "Failed").font(.caption).foregroundColor(.yellow).lineLimit(2)
                case .completed:
                    Text("\(r.quality) · \(r.totalBytes > 0 ? ByteSize.pretty(r.totalBytes) : "")").font(.caption).foregroundColor(Theme.secondary)
                }
            }
            Spacer()
            trailing(r)
        }
        .contentShape(Rectangle())
        .onTapGesture { if r.state == .completed { app.playDownloaded(r) } }
        .listRowBackground(Theme.card)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { downloads.delete(r.id) } label: { Label("Delete", systemImage: "trash") }
        }
    }

    @ViewBuilder private func trailing(_ r: DownloadRecord) -> some View {
        switch r.state {
        case .downloading:
            Button { downloads.pause(r.id) } label: { Image(systemName: "pause.circle.fill").font(.title2) }.buttonStyle(.plain).foregroundColor(.white)
        case .paused, .failed:
            Button { downloads.resume(r.id) } label: { Image(systemName: "arrow.clockwise.circle.fill").font(.title2) }.buttonStyle(.plain).foregroundColor(Theme.accent)
        case .completed:
            Menu {
                Button { app.playDownloaded(r) } label: { Label("Play", systemImage: "play.fill") }
                if let url = r.fileURL { ShareLink(item: url) { Label("Save to Files / Share", systemImage: "folder") } }
                Button { saveToPhotos(r) } label: { Label("Save to Photos", systemImage: "photo.on.rectangle") }
                Button(role: .destructive) { downloads.delete(r.id) } label: { Label("Delete", systemImage: "trash") }
            } label: { Image(systemName: "ellipsis.circle").font(.title2).foregroundColor(.white) }
        }
    }

    private func saveToPhotos(_ r: DownloadRecord) {
        Task {
            do { try await downloads.saveToPhotos(r.id); message = "Saved to your Photos."; showMessage = true }
            catch { message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription; showMessage = true }
        }
    }
}

extension View {
    /// Hides the default list background on iOS 16+ so the dark theme shows through.
    @ViewBuilder func scrollContentBackgroundCompat() -> some View {
        if #available(iOS 16.4, *) { self.scrollContentBackground(.hidden) } else { self }
    }
}
