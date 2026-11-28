import SwiftUI
#if canImport(ReelFreeCore)
import ReelFreeCore
#endif

struct HomeView: View {
    @EnvironmentObject var catalog: CatalogModel
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var app: AppState
    @State private var heroIndex = 0
    private let timer = Timer.publish(every: 6, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    hero
                    let cont = library.continueWatching
                    if !cont.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeader(text: "Continue watching")
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 12) {
                                    ForEach(cont, id: \.titleKey) { p in
                                        NavigationLink(value: p.title) {
                                            TitleCard(title: p.title, progress: p.fraction, subtitle: continueSubtitle(p))
                                        }.buttonStyle(.plain)
                                        .contextMenu {
                                            Button(role: .destructive) { library.removeProgress(titleKey: p.titleKey) } label: { Label("Remove from Continue watching", systemImage: "xmark") }
                                        }
                                    }
                                }.padding(.horizontal, 16)
                            }
                        }
                    }
                    ForEach(catalog.rows) { row in
                        if row.id != "trending" || !row.items.isEmpty || row.loading {
                            TitleRowView(heading: row.title, items: row.items, loading: row.loading, failed: row.failed) {
                                Task { await catalog.loadRow(row.id) }
                            }
                        }
                    }
                    Text("Free to watch: public-domain and Creative Commons films from the Internet Archive and NASA. For new releases, see the Free TV tab.")
                        .font(.caption).foregroundColor(Theme.secondary).padding(.horizontal, 16).padding(.bottom, 24)
                }
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("ReelFree")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .navigationDestination(for: Title.self) { DetailView(title: $0) }
            .refreshable { await catalog.loadHome(force: true) }
        }
        .task { await catalog.loadHome() }
    }

    private func continueSubtitle(_ p: WatchProgress) -> String {
        if let e = p.episodeTitle, !e.isEmpty { return e }
        return "\(Runtime.clock(p.position)) of \(Runtime.clock(p.duration))"
    }

    @ViewBuilder private var hero: some View {
        if !catalog.hero.isEmpty {
            let items = catalog.hero
            let t = items[min(heroIndex, items.count - 1)]
            NavigationLink(value: t) {
                ZStack(alignment: .bottomLeading) {
                    RemoteImage(url: t.thumbURL).frame(height: 230)
                    LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("TRENDING").font(.caption2.weight(.heavy)).foregroundColor(Theme.accent)
                        Text(t.title).font(.title2.weight(.heavy)).foregroundColor(.white).lineLimit(2)
                        HStack(spacing: 8) {
                            Label("Watch free", systemImage: "play.fill").font(.subheadline.weight(.bold)).foregroundColor(.black)
                                .padding(.horizontal, 14).padding(.vertical, 7).background(Color.white).cornerRadius(8)
                            if !t.subtitleLine.isEmpty { Text(t.subtitleLine).font(.footnote).foregroundColor(.white.opacity(0.8)) }
                        }
                    }.padding(16)
                }
                .frame(height: 230).cornerRadius(14).padding(.horizontal, 16)
            }
            .buttonStyle(.plain)
            .onReceive(timer) { _ in withAnimation { heroIndex = (heroIndex + 1) % max(items.count, 1) } }
        }
    }
}
