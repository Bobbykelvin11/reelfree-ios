import SwiftUI
#if canImport(ReelFreeCore)
import ReelFreeCore
#endif

struct StreamHubView: View {
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var catalog: CatalogModel
    @State private var query = ""
    @State private var jfItems: [Title] = []
    @State private var jfLoading = false
    @State private var jfError: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Free movies & TV on the big services — no subscription, just ads. They open in their own app or site.")
                            .font(.footnote).foregroundColor(Theme.secondary)
                        HStack {
                            Image(systemName: "magnifyingglass").foregroundColor(Theme.secondary)
                            TextField("Title to look up on every service", text: $query).textInputAutocapitalization(.never).disableAutocorrection(true)
                                .foregroundColor(.white)
                            if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(Theme.secondary) } }
                        }
                        .padding(12).background(Theme.card).cornerRadius(10)
                    }.padding(.horizontal, 16)

                    section("Free with ads", services: FreeServices.all.filter { !$0.needsLibraryCard })
                    section("Free with a library card", services: FreeServices.all.filter { $0.needsLibraryCard })

                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(text: "Free movie channels on YouTube")
                        ForEach(FreeServices.youtubeChannels) { c in
                            linkRow(icon: "play.rectangle.fill", name: c.name, blurb: c.blurb, url: c.link)
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(text: "More free libraries")
                        ForEach(FreeServices.others) { o in
                            linkRow(icon: "globe", name: o.name, blurb: o.blurb, url: o.link)
                        }
                    }

                    jellyfinSection

                    Text("ReelFree only links to legal services. Availability depends on your country, and each service decides what it offers.")
                        .font(.caption).foregroundColor(Theme.secondary).padding(.horizontal, 16).padding(.bottom, 24)
                }
                .padding(.vertical, 12)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Free TV")
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .navigationDestination(for: Title.self) { DetailView(title: $0) }
        }
        .task(id: settings.jellyfin?.token) { await loadJellyfin() }
    }

    private func section(_ heading: String, services: [FreeService]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(text: heading)
            ForEach(services) { s in
                let url = query.trimmingCharacters(in: .whitespaces).isEmpty ? s.home : s.searchURL(query)
                linkRow(icon: s.symbol, name: s.name, blurb: s.blurb, url: url)
            }
        }
    }

    private func linkRow(icon: String, name: String, blurb: String, url: URL?) -> some View {
        Button { openExternal(url) } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.title3).frame(width: 30).foregroundColor(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.subheadline.weight(.semibold)).foregroundColor(.white)
                    Text(blurb).font(.caption).foregroundColor(Theme.secondary).lineLimit(2).multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "arrow.up.right").font(.caption).foregroundColor(Theme.secondary)
            }
            .padding(12).background(Theme.card).cornerRadius(10).padding(.horizontal, 16)
        }
    }

    @ViewBuilder private var jellyfinSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(text: "My Jellyfin server")
            if settings.jellyfin == nil {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Stream your own movies and shows from your Jellyfin server at home. Connect it in My List > Settings.")
                        .font(.footnote).foregroundColor(Theme.secondary)
                }.padding(12).background(Theme.card).cornerRadius(10).padding(.horizontal, 16)
            } else if jfLoading {
                ProgressView().tint(.white).frame(maxWidth: .infinity)
            } else if let e = jfError {
                Text(e).font(.footnote).foregroundColor(.yellow).padding(.horizontal, 16)
            } else if jfItems.isEmpty {
                Text("No movies or shows found on your server.").font(.footnote).foregroundColor(Theme.secondary).padding(.horizontal, 16)
            } else {
                TitleRowView(heading: "Recently added", items: jfItems)
            }
        }
    }

    private func loadJellyfin() async {
        guard let s = settings.jellyfin else { jfItems = []; return }
        jfLoading = true; jfError = nil
        do { jfItems = try await catalog.client.jellyfinItems(s) }
        catch { jfError = "Couldn't reach your Jellyfin server. Check the address in Settings." }
        jfLoading = false
    }
}
