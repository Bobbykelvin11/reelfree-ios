import SwiftUI
#if canImport(ReelFreeCore)
import ReelFreeCore
#endif

struct SettingsView: View {
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var catalog: CatalogModel
    @EnvironmentObject var downloads: DownloadManager

    @State private var jfServer = ""
    @State private var jfUser = ""
    @State private var jfPass = ""
    @State private var jfBusy = false
    @State private var jfMessage: String?
    @State private var confirmClear = false

    var body: some View {
        Form {
            Section("Playback") {
                Picker("Streaming quality", selection: $settings.quality) {
                    ForEach(StreamPicker.Preference.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Toggle("Play next episode automatically", isOn: $settings.autoplayNext)
                Toggle("Show captions when available", isOn: $settings.captionsByDefault)
                Picker("Caption size", selection: $settings.subtitleSize) {
                    Text("Small").tag(0); Text("Medium").tag(1); Text("Large").tag(2)
                }
            }
            Section(header: Text("Downloads"), footer: Text("Downloads continue in the background. Files are saved in Files > On My iPhone > ReelFree > Movies.")) {
                Toggle("Download on Wi-Fi only", isOn: $settings.wifiOnlyDownloads)
                HStack { Text("Space used"); Spacer(); Text(ByteSize.pretty(downloads.totalBytesOnDisk)).foregroundColor(.secondary) }
            }
            Section(header: Text("Posters & summaries"), footer: Text("Optional. Without a key, ReelFree uses Wikipedia for posters and summaries. A free TMDB key (themoviedb.org/settings/api) adds ratings and more posters.")) {
                TextField("TMDB API key (optional)", text: $settings.tmdbKey)
                    .textInputAutocapitalization(.never).disableAutocorrection(true)
            }
            jellyfinSection
            Section(header: Text("Library")) {
                Button("Clear watch history") { confirmClear = true }.foregroundColor(.red)
            }
            Section(header: Text("About")) {
                Text("ReelFree streams and downloads free, legal video: public-domain and Creative Commons films and shows from the Internet Archive (only titles the Archive marks public domain, plus a few verified open movies), NASA's public-domain video library, and your own Jellyfin server. For mainstream titles it links to free ad-supported services such as Tubi, Pluto TV and Plex, which open in their own apps.")
                    .font(.footnote).foregroundColor(.secondary)
                HStack { Text("Version"); Spacer(); Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0").foregroundColor(.secondary) }
            }
        }
        .navigationTitle("Settings")
        .confirmationDialog("Clear your watch history?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear history", role: .destructive) { library.clearHistory() }
        }
    }

    @ViewBuilder private var jellyfinSection: some View {
        Section(header: Text("Jellyfin (your own media)"),
                footer: Text("Connect to a Jellyfin server you run. Your password is only sent to your server; the login token is kept in the iPhone Keychain.")) {
            if let s = settings.jellyfin {
                HStack { Text("Connected"); Spacer(); Text("\(s.userName) @ \(s.baseURL.host ?? "")").foregroundColor(.secondary).lineLimit(1) }
                Button("Disconnect", role: .destructive) { settings.jellyfin = nil }
            } else {
                TextField("Server address (e.g. 192.168.1.5:8096)", text: $jfServer)
                    .textInputAutocapitalization(.never).disableAutocorrection(true).keyboardType(.URL)
                TextField("Username", text: $jfUser).textInputAutocapitalization(.never).disableAutocorrection(true)
                SecureField("Password", text: $jfPass)
                Button {
                    connect()
                } label: { if jfBusy { ProgressView() } else { Text("Connect") } }
                .disabled(jfBusy || jfServer.isEmpty || jfUser.isEmpty)
                if let m = jfMessage { Text(m).font(.footnote).foregroundColor(.yellow) }
            }
        }
    }

    private func connect() {
        guard let base = Jellyfin.normalizeServer(jfServer) else { jfMessage = "That address doesn't look right."; return }
        jfBusy = true; jfMessage = nil
        let client = catalog.client
        let user = jfUser, pass = jfPass, device = settings.deviceID
        Task {
            do {
                let s = try await client.jellyfinLogin(server: base, user: user, password: pass, deviceID: device)
                await MainActor.run { settings.jellyfin = s; jfPass = ""; jfBusy = false }
            } catch {
                await MainActor.run {
                    jfBusy = false
                    jfMessage = (error as? LocalizedError)?.errorDescription ?? "Couldn't connect. Check the address, and that your phone can reach the server."
                }
            }
        }
    }
}
