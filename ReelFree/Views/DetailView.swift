import SwiftUI
#if canImport(ReelFreeCore)
import ReelFreeCore
#endif

struct DetailView: View {
    let title: Title
    @EnvironmentObject var app: AppState
    @EnvironmentObject var catalog: CatalogModel
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var downloads: DownloadManager

    @State private var detail: TitleDetail?
    @State private var enrichment: Enrichment?
    @State private var error: String?
    @State private var loading = true
    @State private var expanded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if loading { ProgressView().tint(.white).frame(maxWidth: .infinity).padding(.top, 30) }
                if let e = error { errorView(e) }
                if let d = detail { content(d) }
            }
            .padding(.bottom, 40)
        }
        .background(Theme.bg.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button { library.toggleFavorite(title) } label: {
                    Image(systemName: library.isFavorite(title) ? "heart.fill" : "heart").foregroundColor(Theme.accent)
                }
                if let url = detail?.pageURL { ShareLink(item: url) { Image(systemName: "square.and.arrow.up") } }
            }
        }
        .task(id: title.key) { await load() }
    }

    private func load() async {
        loading = true; error = nil
        do {
            let d = try await catalog.detail(for: title, jellyfin: settings.jellyfin)
            detail = d
            loading = false
            if !d.isPlayable { error = "This title has no video that plays on iPhone (the Archive only has it in formats iOS can't open)." }
            enrichment = await catalog.enrichment(for: d.title, tmdbKey: settings.tmdbKey)
        } catch {
            loading = false
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't load this title. Check your connection and try again."
        }
    }

    // MARK: Header

    private var header: some View {
        ZStack(alignment: .bottomLeading) {
            RemoteImage(url: title.thumbURL).frame(height: 250).blur(radius: 0)
            LinearGradient(colors: [.black.opacity(0.35), .clear, Theme.bg], startPoint: .top, endPoint: .bottom)
            HStack(alignment: .bottom, spacing: 14) {
                if let poster = enrichment?.posterURL {
                    RemoteImage(url: poster).frame(width: 100, height: 150).cornerRadius(8)
                        .shadow(color: .black.opacity(0.5), radius: 8)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(title.title).font(.title2.weight(.heavy)).foregroundColor(.white).lineLimit(3)
                    HStack(spacing: 6) {
                        if let y = title.year ?? detail?.title.year { Chip(text: String(y)) }
                        if let m = detail?.title.runtimeMinutes ?? title.runtimeMinutes { Chip(text: Runtime.pretty(minutes: m)) }
                        if detail?.hasSubtitles == true { Chip(text: "CC", icon: "captions.bubble") }
                        if let r = enrichment?.rating, r > 0 { Chip(text: String(format: "%.1f", r), icon: "star.fill") }
                    }
                    let genres = (detail?.title.genres ?? title.genres)
                    if !genres.isEmpty { Text(genres.joined(separator: " · ")).font(.footnote).foregroundColor(Theme.secondary) }
                }
            }.padding(16)
        }
        .frame(height: 250).clipped()
    }

    // MARK: Content

    @ViewBuilder private func content(_ d: TitleDetail) -> some View {
        if d.isPlayable {
            actionButtons(d).padding(.horizontal, 16)
        }
        let text = enrichment?.overview ?? (d.description.isEmpty ? (d.title.summary ?? "") : d.description)
        if !text.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(text).font(.callout).foregroundColor(.white.opacity(0.88)).lineLimit(expanded ? nil : 5)
                if text.count > 260 { Button(expanded ? "Less" : "More") { withAnimation { expanded.toggle() } }.font(.footnote.weight(.semibold)) }
            }.padding(.horizontal, 16)
        }
        if d.isSeries { episodeList(d) }
        sourceInfo(d)
        whereElse(d)
    }

    private func primaryEpisode(_ d: TitleDetail) -> Episode? {
        if let last = library.latest(titleKey: d.title.key), let e = d.episodes.first(where: { $0.id == last.episodeID }), !last.isFinished { return e }
        if let last = library.latest(titleKey: d.title.key), last.isFinished, let idx = d.episodes.firstIndex(where: { $0.id == last.episodeID }), idx + 1 < d.episodes.count { return d.episodes[idx + 1] }
        return d.episodes.first
    }

    @ViewBuilder private func actionButtons(_ d: TitleDetail) -> some View {
        if let ep = primaryEpisode(d) {
            let prog = library.progress(titleKey: d.title.key, episodeID: ep.id)
            let resuming = (prog?.resumePosition ?? 0) > 0
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Button { app.play(detail: d, episode: ep) } label: {
                        HStack {
                            Image(systemName: "play.fill")
                            Text(resuming ? "Resume \(Runtime.clock(prog?.resumePosition ?? 0))" : (d.isSeries ? "Play \(shortEpisodeName(ep))" : "Play"))
                        }
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 13)
                        .background(Color.white).foregroundColor(.black).cornerRadius(10)
                    }
                    if !d.isSeries { downloadButton(d, ep) }
                }
                if resuming {
                    Button { app.play(detail: d, episode: ep, startOver: true) } label: {
                        Label("Start from the beginning", systemImage: "gobackward").font(.footnote.weight(.semibold))
                    }
                }
            }
        }
    }

    private func shortEpisodeName(_ e: Episode) -> String { e.title.count > 26 ? String(e.title.prefix(26)) + "…" : e.title }

    @ViewBuilder private func downloadButton(_ d: TitleDetail, _ ep: Episode) -> some View {
        let rec = downloads.record(titleKey: d.title.key, episodeID: ep.id)
        if let rec = rec, rec.state == .completed {
            Label("Downloaded", systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold)).foregroundColor(.green)
                .padding(.horizontal, 14).padding(.vertical, 13).background(Theme.card).cornerRadius(10)
        } else if let rec = rec, rec.state == .downloading {
            HStack(spacing: 8) {
                ProgressView(value: rec.fraction).tint(Theme.accent).frame(width: 60)
                Text("\(Int(rec.fraction * 100))%").font(.subheadline.monospacedDigit())
            }.padding(.horizontal, 14).padding(.vertical, 13).background(Theme.card).cornerRadius(10)
        } else {
            Menu {
                ForEach(StreamPicker.sortBest(ep.streams)) { s in
                    Button { downloads.start(title: d.title, episode: ep, stream: s) } label: { Text(s.detailLabel) }
                }
            } label: {
                Label("Download", systemImage: "arrow.down.circle")
                    .font(.headline).padding(.horizontal, 16).padding(.vertical, 13).background(Theme.card).foregroundColor(.white).cornerRadius(10)
            }
        }
    }

    private func episodeList(_ d: TitleDetail) -> some View {
        let sections = Dictionary(grouping: d.episodes, by: { $0.section ?? "" })
        let keys = sections.keys.sorted { TextUtil.naturalLess($0, $1) }
        return VStack(alignment: .leading, spacing: 8) {
            SectionHeader(text: "Episodes · \(d.episodes.count)")
            ForEach(keys, id: \.self) { k in
                if !k.isEmpty && keys.count > 1 { Text(k).font(.subheadline.weight(.semibold)).foregroundColor(Theme.secondary).padding(.horizontal, 16).padding(.top, 8) }
                ForEach(sections[k] ?? []) { ep in episodeRow(d, ep) }
            }
        }
    }

    private func episodeRow(_ d: TitleDetail, _ ep: Episode) -> some View {
        let prog = library.progress(titleKey: d.title.key, episodeID: ep.id)
        return HStack(spacing: 12) {
            Button { app.play(detail: d, episode: ep) } label: {
                HStack(spacing: 12) {
                    Image(systemName: prog?.isFinished == true ? "checkmark.circle.fill" : "play.circle.fill")
                        .font(.title2).foregroundColor(prog?.isFinished == true ? .green : Theme.accent)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(ep.title).font(.subheadline.weight(.semibold)).foregroundColor(.white).lineLimit(2).multilineTextAlignment(.leading)
                        HStack(spacing: 6) {
                            if let s = ep.durationSeconds { Text(Runtime.pretty(minutes: max(Int(s / 60), 1))).font(.caption).foregroundColor(Theme.secondary) }
                            if let p = prog, p.isInProgress { ProgressView(value: p.fraction).tint(Theme.accent).frame(width: 60) }
                        }
                    }
                    Spacer()
                }
            }.buttonStyle(.plain)
            episodeDownload(d, ep)
        }
        .padding(12).background(Theme.card).cornerRadius(10).padding(.horizontal, 16)
    }

    @ViewBuilder private func episodeDownload(_ d: TitleDetail, _ ep: Episode) -> some View {
        let rec = downloads.record(titleKey: d.title.key, episodeID: ep.id)
        if let rec = rec, rec.state == .completed {
            Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
        } else if let rec = rec, rec.state == .downloading {
            ProgressView(value: rec.fraction).progressViewStyle(.circular).tint(Theme.accent)
        } else {
            Menu {
                ForEach(StreamPicker.sortBest(ep.streams)) { s in
                    Button { downloads.start(title: d.title, episode: ep, stream: s) } label: { Text(s.detailLabel) }
                }
            } label: { Image(systemName: "arrow.down.circle").font(.title3).foregroundColor(.white.opacity(0.85)) }
        }
    }

    // MARK: Info

    private func sourceInfo(_ d: TitleDetail) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(text: "About this title")
            VStack(alignment: .leading, spacing: 6) {
                infoRow("Source", d.title.source.displayName)
                if let c = d.creator { infoRow("From", c) }
                if let l = d.licenseName { infoRow("Rights", l) }
                HStack(spacing: 16) {
                    if let u = d.licenseURL { Button("License") { openExternal(u) } }
                    if let u = d.pageURL { Button("Open original page") { openExternal(u) } }
                    if let u = enrichment?.pageURL { Button("Read on \(enrichment?.sourceName ?? "web")") { openExternal(u) } }
                }.font(.footnote.weight(.semibold))
                if enrichment != nil {
                    Text("Poster and summary from \(enrichment?.sourceName ?? "the web"). Video from \(d.title.source.displayName).")
                        .font(.caption2).foregroundColor(Theme.secondary)
                }
            }.padding(14).background(Theme.card).cornerRadius(12).padding(.horizontal, 16)
        }
    }

    private func infoRow(_ k: String, _ v: String) -> some View {
        HStack(alignment: .top) {
            Text(k).font(.footnote).foregroundColor(Theme.secondary).frame(width: 60, alignment: .leading)
            Text(v).font(.footnote).foregroundColor(.white)
        }
    }

    @ViewBuilder private func whereElse(_ d: TitleDetail) -> some View {
        if d.title.source != .jellyfin {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(text: "Looking for a newer version?")
                Text("Search free ad-supported services for “\(d.title.title)”.").font(.footnote).foregroundColor(Theme.secondary).padding(.horizontal, 16)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(FreeServices.all.filter { !$0.needsLibraryCard }) { s in
                            Button { openExternal(s.searchURL(d.title.title)) } label: {
                                Label(s.name, systemImage: s.symbol).font(.footnote.weight(.semibold)).foregroundColor(.white)
                                    .padding(.horizontal, 12).padding(.vertical, 8).background(Theme.card).cornerRadius(18)
                            }
                        }
                    }.padding(.horizontal, 16)
                }
            }
        }
    }

    private func errorView(_ text: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle").font(.title).foregroundColor(.yellow)
            Text(text).font(.subheadline).multilineTextAlignment(.center).foregroundColor(.white.opacity(0.85))
            Button("Try again") { Task { await load() } }.buttonStyle(.bordered)
        }.frame(maxWidth: .infinity).padding(20)
    }
}
