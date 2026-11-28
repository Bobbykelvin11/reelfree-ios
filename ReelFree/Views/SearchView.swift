import SwiftUI
#if canImport(ReelFreeCore)
import ReelFreeCore
#endif

struct SearchView: View {
    @EnvironmentObject var catalog: CatalogModel
    @EnvironmentObject var settings: SettingsStore
    @State private var query = ""
    @State private var archive: [Title] = []
    @State private var nasa: [Title] = []
    @State private var mine: [Title] = []
    @State private var searching = false
    @State private var searched = ""
    @State private var failed = false
    @State private var searchTask: Task<Void, Never>?

    private let suggestions = ["Dracula", "Charlie Chaplin", "Nosferatu", "Film noir", "Popeye", "Sherlock Holmes", "Western", "Alien invasion", "Apollo", "Laurel and Hardy"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if searched.isEmpty && !searching { suggestionsView }
                    if searching && archive.isEmpty && nasa.isEmpty { ProgressView().tint(.white).frame(maxWidth: .infinity).padding(.top, 40) }
                    if !mine.isEmpty {
                        SectionHeader(text: "From your Jellyfin")
                        TitleGrid(items: mine)
                    }
                    if !archive.isEmpty {
                        SectionHeader(text: "Free to watch now")
                        TitleGrid(items: archive)
                    }
                    if !nasa.isEmpty {
                        SectionHeader(text: "NASA video")
                        TitleGrid(items: nasa)
                    }
                    if !searched.isEmpty && !searching && archive.isEmpty && nasa.isEmpty && mine.isEmpty {
                        EmptyState(icon: failed ? "wifi.exclamationmark" : "magnifyingglass",
                                   title: failed ? "Couldn't search" : "Nothing free to stream for “\(searched)”",
                                   message: failed ? "Check your connection and try again." : "Newer or mainstream titles may be on the free services below.")
                    }
                    if !searched.isEmpty { servicesSection }
                }
                .padding(.vertical, 12)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Search")
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .navigationDestination(for: Title.self) { DetailView(title: $0) }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Movies, shows, actors, genres")
            .onSubmit(of: .search) { runSearch(immediately: true) }
            .onChange(of: query) { _ in runSearch(immediately: false) }
        }
    }

    private var suggestionsView: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(text: "Try searching for")
            FlowLayoutChips(items: suggestions) { s in query = s; runSearch(immediately: true) }
            Text("Searches thousands of free public-domain and Creative Commons films and shows. Use the Free TV tab for Tubi, Pluto TV, Plex and more.")
                .font(.footnote).foregroundColor(Theme.secondary).padding(.horizontal, 16)
        }
    }

    private var servicesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(text: "Search free streaming services")
            Text("Opens each service's own app or site for “\(searched)”.").font(.footnote).foregroundColor(Theme.secondary).padding(.horizontal, 16)
            ForEach(FreeServices.all) { s in
                Button { openExternal(s.searchURL(searched)) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: s.symbol).frame(width: 28).foregroundColor(Theme.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.name).font(.subheadline.weight(.semibold)).foregroundColor(.white)
                            Text(s.blurb).font(.caption).foregroundColor(Theme.secondary).lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "arrow.up.right").font(.caption).foregroundColor(Theme.secondary)
                    }
                    .padding(12).background(Theme.card).cornerRadius(10).padding(.horizontal, 16)
                }
            }
        }
    }

    private static func jellyfinSearch(_ client: CatalogClient, _ session: JellyfinSession?, _ q: String) async -> [Title]? {
        guard let session = session else { return nil }
        return try? await client.jellyfinItems(session, search: q)
    }

    private func runSearch(immediately: Bool) {
        searchTask?.cancel()
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.count < 2 {
            if q.isEmpty { archive = []; nasa = []; mine = []; searched = ""; searching = false }
            return
        }
        searchTask = Task {
            if !immediately { try? await Task.sleep(nanoseconds: 450_000_000) }
            if Task.isCancelled { return }
            await MainActor.run { searching = true; failed = false }
            let client = catalog.client
            let jf = settings.jellyfin
            async let a: [Title]? = try? await client.archiveSearch(q)
            async let n: [Title]? = try? await client.nasaSearch(q, count: 12)
            async let j: [Title]? = Self.jellyfinSearch(client, jf, q)
            let (ra, rn, rj) = await (a, n, j)
            if Task.isCancelled { return }
            await MainActor.run {
                archive = ra ?? []; nasa = rn ?? []; mine = rj ?? []
                failed = ra == nil && rn == nil
                searched = q
                searching = false
            }
        }
    }
}

/// Simple wrapping row of tappable chips.
struct FlowLayoutChips: View {
    let items: [String]
    let tap: (String) -> Void
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 8) {
                ForEach(items, id: \.self) { s in
                    Button { tap(s) } label: {
                        Text(s).font(.subheadline.weight(.semibold)).foregroundColor(.white)
                            .padding(.horizontal, 14).padding(.vertical, 9).background(Theme.card).cornerRadius(18)
                    }
                }
            }.padding(.horizontal, 16)
        }
    }
}
