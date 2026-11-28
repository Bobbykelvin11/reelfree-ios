import AVKit
import SwiftUI
#if canImport(ReelFreeCore)
import ReelFreeCore
#endif

struct PlayerSurface: UIViewRepresentable {
    let model: PlayerModel
    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = .black
        attach(v)
        return v
    }
    func updateUIView(_ uiView: UIView, context: Context) { attach(uiView) }
    private func attach(_ container: UIView) {
        let lv = model.layerView
        if lv.superview !== container {
            lv.removeFromSuperview()
            lv.frame = container.bounds
            lv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            container.addSubview(lv)
        }
    }
}

struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = .white
        v.activeTintColor = UIColor(red: 1, green: 0.35, blue: 0.21, alpha: 1)
        v.prioritizesVideoDevices = true
        return v
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

struct PlayerView: View {
    @ObservedObject var model: PlayerModel
    @EnvironmentObject var settings: SettingsStore
    let close: () -> Void

    @State private var scrubValue: Double = 0

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            PlayerSurface(model: model).ignoresSafeArea()

            // Tap zones: single tap toggles controls, double tap seeks 10 s.
            HStack(spacing: 0) {
                Color.clear.contentShape(Rectangle())
                    .onTapGesture(count: 2) { model.skip(-10) }
                    .onTapGesture { model.toggleControls() }
                Color.clear.contentShape(Rectangle())
                    .onTapGesture(count: 2) { model.skip(10) }
                    .onTapGesture { model.toggleControls() }
            }
            .ignoresSafeArea()

            subtitleOverlay

            if model.isBuffering && model.errorMessage == nil {
                ProgressView().progressViewStyle(.circular).tint(.white).scaleEffect(1.6)
            }

            if model.controlsVisible { controls.transition(.opacity) }

            if let err = model.errorMessage { errorCard(err) }
        }
        .animation(.easeInOut(duration: 0.2), value: model.controlsVisible)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .preferredColorScheme(.dark)
    }

    // MARK: Subtitles

    private var subtitleOverlay: some View {
        VStack {
            Spacer()
            if let t = model.subtitleText {
                Text(t)
                    .font(.system(size: settings.subtitleFontSize, weight: .semibold))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Color.black.opacity(0.62))
                    .cornerRadius(6)
                    .padding(.horizontal, 40)
                    .padding(.bottom, model.controlsVisible ? 84 : 28)
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: Controls

    private var controls: some View {
        ZStack {
            LinearGradient(colors: [.black.opacity(0.7), .clear, .clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea().allowsHitTesting(false)

            VStack {
                topBar
                Spacer()
                bottomBar
            }
            .padding(.horizontal, 18).padding(.vertical, 10)

            HStack(spacing: 44) {
                roundButton("gobackward.10", size: 34) { model.skip(-10) }
                Button { model.togglePlay() } label: {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 52)).foregroundColor(.white).frame(width: 80, height: 80)
                }
                roundButton("goforward.10", size: 34) { model.skip(10) }
            }
            .opacity(model.isBuffering && model.errorMessage == nil ? 0 : 1)
        }
    }

    private var topBar: some View {
        HStack(spacing: 14) {
            Button { close() } label: {
                Image(systemName: "chevron.down").font(.system(size: 20, weight: .bold)).foregroundColor(.white)
                    .frame(width: 40, height: 40).background(Color.white.opacity(0.14)).clipShape(Circle())
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(model.title.title).font(.headline).foregroundColor(.white).lineLimit(1)
                if model.episode.title != model.title.title {
                    Text(model.episode.title).font(.caption).foregroundColor(.white.opacity(0.75)).lineLimit(1)
                }
            }
            Spacer()
            if model.subtitleChoices.count > 1 {
                Menu {
                    ForEach(model.subtitleChoices) { c in
                        Button { model.selectSubtitle(c) } label: {
                            if c == model.subtitleSelection { Label(c.label, systemImage: "checkmark") } else { Text(c.label) }
                        }
                    }
                } label: { barIcon(model.subtitleSelection == .off ? "captions.bubble" : "captions.bubble.fill") }
            }
            Menu {
                ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { s in
                    Button { model.setSpeed(Float(s)) } label: {
                        if Float(s) == model.speed { Label("\(String(format: "%g", s))×", systemImage: "checkmark") } else { Text("\(String(format: "%g", s))×") }
                    }
                }
            } label: { barIcon("speedometer") }
            if model.streams.count > 1 {
                Menu {
                    ForEach(Array(model.streams.enumerated()), id: \.offset) { i, s in
                        Button { model.selectStream(i) } label: {
                            if i == model.streamIndex { Label(s.label, systemImage: "checkmark") } else { Text(s.label) }
                        }
                    }
                } label: { barIcon("slider.horizontal.3") }
            }
            Button { model.toggleFill() } label: { barIcon(model.fillScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") }
            if model.pipSupported {
                Button { model.startPiP() } label: { barIcon("pip.enter") }
            }
            AirPlayButton().frame(width: 40, height: 40)
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 2) {
            Slider(value: Binding(get: { model.scrubbing ? scrubValue : min(model.position, max(model.duration, 1)) },
                                  set: { scrubValue = $0 }),
                   in: 0...max(model.duration, 1),
                   onEditingChanged: { editing in
                       if editing { scrubValue = model.position; model.scrubbing = true }
                       else { model.seek(to: scrubValue); model.scrubbing = false; model.showControls() }
                   })
                .tint(Theme.accent)
            HStack {
                Text(Runtime.clock(model.scrubbing ? scrubValue : model.position)).font(.caption.monospacedDigit()).foregroundColor(.white)
                Spacer()
                if model.hasNextEpisode {
                    Button { model.playNext() } label: {
                        Label("Next episode", systemImage: "forward.end.fill").font(.caption.weight(.semibold)).foregroundColor(.white)
                            .padding(.horizontal, 10).padding(.vertical, 5).background(Color.white.opacity(0.16)).cornerRadius(14)
                    }
                    Spacer()
                }
                Text("-" + Runtime.clock(max(model.duration - (model.scrubbing ? scrubValue : model.position), 0))).font(.caption.monospacedDigit()).foregroundColor(.white)
            }
        }
    }

    private func barIcon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 17, weight: .semibold)).foregroundColor(.white)
            .frame(width: 40, height: 40).background(Color.white.opacity(0.14)).clipShape(Circle())
    }

    private func roundButton(_ name: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).font(.system(size: size)).foregroundColor(.white).frame(width: 60, height: 60) }
    }

    private func errorCard(_ text: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 34)).foregroundColor(.yellow)
            Text(text).multilineTextAlignment(.center).foregroundColor(.white).font(.callout)
            HStack(spacing: 12) {
                Button("Try again") { model.retry() }.buttonStyle(.borderedProminent).tint(Theme.accent)
                Button("Close") { close() }.buttonStyle(.bordered).tint(.white)
            }
        }
        .padding(22).background(Color.black.opacity(0.85)).cornerRadius(16).padding(30)
    }
}
