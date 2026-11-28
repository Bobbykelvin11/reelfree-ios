import SwiftUI
#if canImport(ReelFreeCore)
import ReelFreeCore
#endif

struct LibraryView: View {
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var app: AppState

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    let cont = library.continueWatching
                    if !cont.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeader(text: "Continue watching")
                            ForEach(cont, id: \.titleKey) { p in
                                NavigationLink(value: p.title) { continueRow(p) }.buttonStyle(.plain)
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeader(text: "My List")
                        if library.favorites.isEmpty {
                            EmptyState(icon: "heart", title: "Your list is empty", message: "Tap the heart on any title to keep it here.")
                        } else {
                            TitleGrid(items: library.favorites)
                        }
                    }
                }
                .padding(.vertical, 12)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("My List")
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    NavigationLink { SettingsView() } label: { Image(systemName: "gearshape.fill") }
                }
            }
            .navigationDestination(for: Title.self) { DetailView(title: $0) }
        }
    }

    private func continueRow(_ p: WatchProgress) -> some View {
        HStack(spacing: 12) {
            ZStack(alignment: .bottom) {
                RemoteImage(url: p.title.thumbURL).frame(width: 130, height: 73)
                ProgressView(value: p.fraction).tint(Theme.accent).frame(width: 130)
            }.cornerRadius(8)
            VStack(alignment: .leading, spacing: 4) {
                Text(p.title.title).font(.subheadline.weight(.semibold)).foregroundColor(.white).lineLimit(2)
                if let e = p.episodeTitle { Text(e).font(.caption).foregroundColor(Theme.secondary).lineLimit(1) }
                Text("\(Runtime.clock(p.position)) of \(Runtime.clock(p.duration))").font(.caption).foregroundColor(Theme.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundColor(Theme.secondary)
        }
        .padding(10).background(Theme.card).cornerRadius(12).padding(.horizontal, 16)
    }
}
