import SwiftUI
import AVFoundation
#if canImport(ReelFreeCore)
import ReelFreeCore
#endif

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [])
        try? AVAudioSession.sharedInstance().setActive(true)
        URLCache.shared = URLCache(memoryCapacity: 60 * 1024 * 1024, diskCapacity: 400 * 1024 * 1024)
        _ = NetworkMonitor.shared
        _ = DownloadManager.shared
        return true
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String, completionHandler: @escaping () -> Void) {
        DownloadManager.shared.backgroundCompletion = completionHandler
        _ = DownloadManager.shared.session
    }
}

@main
struct ReelFreeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var app = AppState()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .environmentObject(app.settings)
                .environmentObject(app.library)
                .environmentObject(app.catalog)
                .environmentObject(app.downloads)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var downloads: DownloadManager

    var body: some View {
        TabView(selection: $app.tab) {
            HomeView().tabItem { Label("Home", systemImage: "house.fill") }.tag(0)
            SearchView().tabItem { Label("Search", systemImage: "magnifyingglass") }.tag(1)
            StreamHubView().tabItem { Label("Free TV", systemImage: "play.tv.fill") }.tag(2)
            DownloadsView().tabItem { Label("Downloads", systemImage: "arrow.down.circle.fill") }
                .badge(downloads.records.filter { $0.state == .downloading }.count).tag(3)
            LibraryView().tabItem { Label("My List", systemImage: "heart.fill") }.tag(4)
        }
        .fullScreenCover(item: $app.player) { model in
            PlayerView(model: model) { app.closePlayer() }
                .environmentObject(app.settings)
        }
    }
}
