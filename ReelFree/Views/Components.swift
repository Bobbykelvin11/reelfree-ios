import SwiftUI
import UIKit
#if canImport(ReelFreeCore)
import ReelFreeCore
#endif

// MARK: - Images

final class ImageCache {
    static let shared = NSCache<NSURL, UIImage>()
}

final class ImageLoader: ObservableObject {
    @Published var image: UIImage?
    private var current: URL?

    func load(_ url: URL?) async {
        guard let url = url else { return }
        if let hit = ImageCache.shared.object(forKey: url as NSURL) { await MainActor.run { image = hit }; return }
        var req = URLRequest(url: url)
        req.setValue(Net.userAgent, forHTTPHeaderField: "User-Agent")
        req.cachePolicy = .returnCacheDataElseLoad
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200, let img = UIImage(data: data) else { return }
        ImageCache.shared.setObject(img, forKey: url as NSURL)
        await MainActor.run { image = img }
    }
}

struct RemoteImage: View {
    let url: URL?
    var contentMode: ContentMode = .fill
    @StateObject private var loader = ImageLoader()

    var body: some View {
        Theme.card
            .overlay(
                Group {
                    if let img = loader.image {
                        Image(uiImage: img).resizable().aspectRatio(contentMode: contentMode)
                    } else {
                        Image(systemName: "film").font(.title2).foregroundColor(.white.opacity(0.18))
                    }
                }
            )
            .clipped()
            .task(id: url) { await loader.load(url) }
    }
}

// MARK: - Cards

struct TitleCard: View {
    let title: Title
    var width: CGFloat = 200
    var progress: Double? = nil
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomLeading) {
                RemoteImage(url: title.thumbURL)
                    .frame(width: width, height: width * 9 / 16)
                    .cornerRadius(10)
                if let p = progress {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Rectangle().fill(Color.black.opacity(0.55))
                            Rectangle().fill(Theme.accent).frame(width: geo.size.width * CGFloat(min(max(p, 0), 1)))
                        }
                    }
                    .frame(width: width, height: 4)
                    .clipShape(RoundedRectangle(cornerRadius: 2))
                    .padding(.bottom, 0)
                }
            }
            Text(title.title).font(.subheadline.weight(.semibold)).foregroundColor(.white).lineLimit(1).frame(width: width, alignment: .leading)
            Text(subtitle ?? (title.subtitleLine.isEmpty ? title.source.displayName : title.subtitleLine))
                .font(.caption).foregroundColor(Theme.secondary).lineLimit(1).frame(width: width, alignment: .leading)
        }
    }
}

struct SectionHeader: View {
    let text: String
    var body: some View {
        Text(text).font(.title3.weight(.bold)).foregroundColor(.white).padding(.horizontal, 16)
    }
}

struct TitleRowView: View {
    let heading: String
    let items: [Title]
    var loading = false
    var failed = false
    var retry: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(text: heading)
            if loading && items.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(0..<4, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 10).fill(Theme.card).frame(width: 200, height: 112)
                        }
                    }.padding(.horizontal, 16)
                }
            } else if failed && items.isEmpty {
                HStack {
                    Text("Couldn't load this row.").font(.footnote).foregroundColor(Theme.secondary)
                    if let retry = retry { Button("Retry", action: retry).font(.footnote.weight(.semibold)) }
                }.padding(.horizontal, 16)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(items) { t in
                            NavigationLink(value: t) { TitleCard(title: t) }.buttonStyle(.plain)
                        }
                    }.padding(.horizontal, 16)
                }
            }
        }
    }
}

struct TitleGrid: View {
    let items: [Title]
    private let cols = [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 12, alignment: .top)]
    var body: some View {
        LazyVGrid(columns: cols, spacing: 16) {
            ForEach(items) { t in
                NavigationLink(value: t) { TitleCard(title: t, width: 160) }.buttonStyle(.plain)
            }
        }.padding(.horizontal, 16)
    }
}

struct Chip: View {
    let text: String
    var icon: String? = nil
    var body: some View {
        HStack(spacing: 4) {
            if let icon = icon { Image(systemName: icon).font(.caption2) }
            Text(text).font(.caption.weight(.semibold))
        }
        .foregroundColor(.white.opacity(0.9))
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(Color.white.opacity(0.13)).cornerRadius(6)
    }
}

struct EmptyState: View {
    let icon: String
    let title: String
    let message: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 44)).foregroundColor(.white.opacity(0.3))
            Text(title).font(.headline).foregroundColor(.white)
            Text(message).font(.subheadline).multilineTextAlignment(.center).foregroundColor(Theme.secondary)
        }
        .padding(.horizontal, 36).padding(.vertical, 50).frame(maxWidth: .infinity)
    }
}

// MARK: - Helpers

func openExternal(_ url: URL?) {
    guard let url = url else { return }
    UIApplication.shared.open(url, options: [:], completionHandler: nil)
}
