import AVFoundation
import SwiftUI
import UIKit

struct RepTempoLink: View {
    let tempo: RepTempo
    let station: GymStation
    let url: URL
    let isExcerpt: Bool
    let comparison: RepComparison?
    let showsSummary: Bool

    private enum Destination: Hashable { case slowMotion, compare }
    @State private var destination: Destination?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label(isExcerpt ? "选段节奏" : "逐次节奏", systemImage: "chart.bar.fill")
                    .font(.subheadline.bold())
                Spacer()
                Text("单次中位 \(seconds(tempo.median)) 秒")
                    .font(.footnote.monospacedDigit()).foregroundStyle(Ink.muted)
            }
            if showsSummary {
                Text(comparison.flatMap { $0.hasContrast ? $0.summary : nil } ?? tempo.summary)
                    .font(.subheadline).foregroundStyle(Ink.text).fixedSize(horizontal: false, vertical: true)
            }
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 6))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                action("逐次慢放", icon: "play.fill", target: .slowMotion)
                if let comparison {
                    action("两次对照", icon: "rectangle.split.2x1", target: .compare)
                        .accessibilityHint("并排查看\(comparison.title)")
                }
            }
        }
        .padding(12)
        .background(Ink.background, in: RoundedRectangle(cornerRadius: 14))
        .navigationDestination(item: $destination) { target in
            RepTempoView(tempo: tempo, station: station, url: url, isExcerpt: isExcerpt,
                         comparison: comparison, startsInComparison: target == .compare)
        }
    }

    private func action(_ title: String, icon: String, target: Destination) -> some View {
        Button { destination = target } label: {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold)).foregroundStyle(Ink.accent)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Ink.surface, in: RoundedRectangle(cornerRadius: 11))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(target == .compare ? "tempo.compare" : "tempo.open")
    }
}

private func seconds(_ t: Double) -> String { String(format: "%.1f", t) }

private struct RepTempoView: View {
    let tempo: RepTempo
    let station: GymStation
    let url: URL
    let isExcerpt: Bool
    let comparison: RepComparison?
    @State private var comparing = false
    @State private var selected = 0
    @State private var part = RepBreakdown.Part.whole
    @State private var speed = 0.5
    private struct PlaybackRequest: Equatable {
        let url: URL
        let window: ClosedRange<Double>
        let attempt: Int
    }
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var attempt = 0
    @StateObject private var playback = RepPlayback()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(tempo: RepTempo, station: GymStation, url: URL, isExcerpt: Bool, comparison: RepComparison?, startsInComparison: Bool) {
        _comparing = State(initialValue: startsInComparison && comparison != nil)
        self.comparison = comparison
        self.tempo = tempo
        self.station = station
        self.url = url
        self.isExcerpt = isExcerpt
        _selected = State(initialValue: tempo.showsContrast ? tempo.longestIndex : 0)
    }

    private var breakdown: RepBreakdown? {
        guard !isExcerpt, let splits = comparison?.breakdowns, splits.count == tempo.cycles.count,
              splits.indices.contains(selected) else { return nil }
        return splits[selected]
    }

    private var playbackRange: ClosedRange<Double> {
        let cycle = tempo.cycles[selected]
        return breakdown?.range(for: part) ?? cycle.start...cycle.end
    }

    private var currentLabel: String {
        let name = "\(isExcerpt ? "选段内" : "")第 \(selected + 1) 次  ·  "
        if let breakdown, part != .whole {
            return name + part.rawValue + " " + seconds(breakdown.duration(for: part)) + " 秒"
        }
        return name + seconds(tempo.durations[selected]) + " 秒"
    }

    private var cue: String {
        if breakdown != nil, part != .whole {
            let approach = part == .approach
            switch station {
            case .rack, .airSquat: return approach ? "看下蹲时，脚跟和脚尖的位置有没有变。" : "看站起时，肩和髋是不是同时开始上移。"
            case .bench: return approach ? "看杠铃下放时，杠铃杆靠近胸前的哪个位置。" : "看推起时，杠铃杆往哪个方向移动。"
            case .pushup: return approach ? "看身体下放时，胸口和髋部是否一起靠近地面。" : "看撑起时，肩和髋有没有一起抬高。"
            case .cable: return approach ? "看拉杆靠近时，上身有没有跟着向后摆。" : "看拉杆上放时，肩膀和身体怎么移动。"
            case .legPress: return approach ? "看踏板靠近时，髋部与靠垫的位置有没有变。" : "看推远踏板时，双脚在踏板上的位置有没有变。"
            }
        }
        return switch station {
        case .rack, .airSquat: "对照下蹲和站起，看看用时差别出现在下蹲、底部停留还是站起。"
        case .bench: "对照杠铃下放、停留和推起，看看哪个阶段用时不同。"
        case .pushup: "对照身体下放和撑起，看看最低点停留的时间有没有变化。"
        case .cable: "对照拉杆下拉和上放，看看哪一段节奏有变化。"
        case .legPress: "对照踏板靠近和推远的过程，看看换向前后节奏的变化。"
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            Screen {
                if comparison != nil {
                    Picker("回看方式", selection: $comparing) {
                        Text("逐次慢放").tag(false)
                        Text("两次对照").tag(true)
                    }.pickerStyle(.segmented)
                }
                if comparing, let comparison {
                    RepComparisonView(comparison: comparison, url: url, station: station) { index in
                        selected = index
                        part = .whole
                        comparing = false
                    }
                } else {
                    playbackContent
                }
            }
            .onChange(of: selected) { _, _ in
                proxy.scrollTo("repPreview", anchor: .top)
            }
        }
        .navigationTitle("逐次节奏").navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            if let exercise = ImportedExercise.allCases.first(where: { $0.cameraStation == station }) {
                ToolbarItem(placement: .primaryAction) {
                    MovementReminderButton(action: TrainingReview.Action(exercise.rawValue, "次"),
                                           placement: .replay, idea: station.reminderIdea)
                }
            }
        }
        .task(id: comparing ? nil : PlaybackRequest(url: url, window: playbackRange, attempt: attempt)) {
            guard !comparing, !Task.isCancelled else { return }
            await playback.load(url: url, window: playbackRange, speed: speed,
                                autoplay: !reduceMotion && scenePhase == .active)
        }
        .onChange(of: comparing) { _, next in
            if next { playback.clear() }
        }
        .onChange(of: scenePhase) { _, value in
            if value != .active { playback.pause() }
        }
        .onDisappear { playback.clear() }
    }

    @ViewBuilder private var playbackContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(tempo.summary).font(.title3.bold())
                .accessibilityIdentifier("tempo.summary")
            if breakdown == nil { Text(cue).font(.subheadline).foregroundStyle(Ink.muted) }
            preview.id("repPreview")
            if playback.failed {
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
                layout {
                    Button("重试慢放") { attempt += 1 }
                        .buttonStyle(ActionButton())
                        .accessibilityIdentifier("tempo.retry")
                    NavigationLink {
                        ClipPlayer(url: url, startTime: playbackRange.lowerBound)
                    } label: {
                        Text("看原片")
                    }.buttonStyle(ActionButton(prominent: false))
                        .accessibilityIdentifier("tempo.original")
                }
            } else {
                controls
            }
            if let breakdown {
                Picker("回放片段", selection: $part) {
                    ForEach(RepBreakdown.Part.allCases, id: \.self) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("tempo.part")
                Text("到定格 \(seconds(breakdown.duration(for: .approach))) 秒 · 定格到回位 \(seconds(breakdown.duration(for: .returning))) 秒")
                    .font(.subheadline.weight(.medium).monospacedDigit())
                    .accessibilityIdentifier("tempo.split")
                Text(cue).font(.subheadline).foregroundStyle(Ink.muted)
                Text("以弯曲时的一帧为界，分段用时是估计值。")
                    .font(.footnote).foregroundStyle(Ink.muted)
            }
        }
        Panel {
            HStack {
                Text(isExcerpt ? "选段内的往返" : "每次往返用时").font(.headline)
                Spacer()
                Text("单次中位 \(seconds(tempo.median)) 秒").font(.footnote.monospacedDigit())
                    .foregroundStyle(Ink.muted)
            }
            Text("点任一行循环回看，竖线标出中位用时。")
                .font(.footnote).foregroundStyle(Ink.muted)
            VStack(spacing: 3) {
                ForEach(tempo.cycles.indices, id: \.self) { index in
                    row(index)
                }
            }
            Text("只计入画面中从伸展、弯曲到再次伸展的时间，不含两次之间的等待。计时受机位和采样影响。")
                .font(.footnote).foregroundStyle(Ink.muted)
        }
    }

    private var preview: some View {
        ZStack(alignment: .topLeading) {
            Color.black
            RepVideoLayer(player: playback.player)
            if playback.failed {
                Text("这段慢放暂时打不开")
                    .font(.subheadline).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !playback.ready {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Text(currentLabel)
                .font(.caption.bold().monospacedDigit()).padding(.horizontal, 10).padding(.vertical, 6)
                .background(.black.opacity(0.75), in: Capsule()).padding(10)
                .accessibilityIdentifier("tempo.current")
        }
        .aspectRatio(playback.portrait ? 1.05 : 1.65, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Button {
                if playback.playing { playback.pause() } else { playback.play(speed: speed) }
            } label: {
                Label(playback.playing ? "暂停" : "循环", systemImage: playback.playing ? "pause.fill" : "repeat")
                    .font(.subheadline.bold()).frame(minWidth: 80, minHeight: 44)
            }.disabled(!playback.ready).accessibilityIdentifier("tempo.play")
            Picker("回放速度", selection: $speed) {
                Text("0.25×").tag(0.25)
                Text("0.5×").tag(0.5)
                Text("原速").tag(1.0)
            }.pickerStyle(.segmented).disabled(!playback.ready)
            .onChange(of: speed) { _, next in
                if playback.playing { playback.play(speed: next) }
            }
        }
    }

    private func row(_ index: Int) -> some View {
        let current = index == selected
        let duration = tempo.durations[index]
        return Button {
            if current {
                if playback.playing { playback.pause() } else { playback.play(speed: speed) }
            }
            else { selected = index }
        } label: {
            HStack(spacing: 10) {
                Text(String(format: "%02d", index + 1)).font(.subheadline.bold().monospacedDigit())
                GeometryReader { geo in
                    let scale = geo.size.width / CGFloat(tempo.longest)
                    ZStack(alignment: .leading) {
                        Capsule().fill(Ink.border).frame(height: 9)
                        Capsule().fill(current ? Ink.accent : Ink.muted)
                            .frame(width: CGFloat(duration) * scale, height: 9)
                        Rectangle().fill(Ink.text).frame(width: 2, height: 17)
                            .offset(x: max(0, CGFloat(tempo.median) * scale - 2))
                    }
                }.frame(height: 17)
                Text(seconds(duration) + " 秒").font(.subheadline.monospacedDigit())
                Image(systemName: current ? "repeat" : "play.circle").frame(width: 20)
            }
            .padding(.horizontal, 10).frame(minHeight: 46)
            .foregroundStyle(current ? Ink.accent : Ink.text)
            .background(current ? Ink.accent.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("第 \(index + 1) 次，\(seconds(duration)) 秒")
        .accessibilityAddTraits(current ? .isSelected : [])
        .accessibilityIdentifier("tempo.rep.\(index + 1)")
    }
}

private struct RepVideoLayer: UIViewRepresentable {
    let player: AVQueuePlayer
    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
    }
    func makeUIView(context: Context) -> Surface { Surface() }
    func updateUIView(_ view: Surface, context: Context) {
        guard let layer = view.layer as? AVPlayerLayer else { return }
        if layer.player !== player { layer.player = player }
        layer.videoGravity = .resizeAspect
    }
    static func dismantleUIView(_ view: Surface, coordinator: ()) {
        (view.layer as? AVPlayerLayer)?.player = nil
    }
}

@MainActor
final class RepPlayback: ObservableObject {
    let player = AVQueuePlayer()
    private(set) var loop: AVPlayerLooper?
    private var token = UUID()
    private var allowAutoplay = false
    @Published private(set) var portrait = false
    @Published private(set) var ready = false
    @Published private(set) var playing = false
    @Published private(set) var failed = false

    typealias BeforeInspection = @MainActor () async throws -> Void
    private let timeout: Duration
    private let beforeInspection: BeforeInspection?

    init(timeout: Duration = .seconds(8), beforeInspection: BeforeInspection? = nil) {
        self.timeout = timeout
        self.beforeInspection = beforeInspection
    }

    private static func inspectVideo(_ asset: AVURLAsset, _ window: ClosedRange<Double>) async throws -> Bool {
        let length = try await asset.load(.duration).seconds
        let tracks = try await asset.loadTracks(withMediaType: .video)
        guard let track = tracks.first, length.isFinite, window.lowerBound >= 0, window.upperBound <= length,
              window.upperBound - window.lowerBound >= RepBreakdown.minimumPlaybackDuration
        else { throw CocoaError(.fileReadCorruptFile) }
        let size = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let display = size.applying(transform)
        return abs(display.height) > abs(display.width)
    }

    func load(url: URL, window: ClosedRange<Double>, speed: Double, autoplay: Bool) async {
        guard !Task.isCancelled else { return }
        clear()
        let id = token
        allowAutoplay = autoplay
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        let asset = AVURLAsset(url: url)
        // Keep the deadline independent of AVFoundation's first asynchronous
        // read. A cancelled decoder can return late, even after a new request.
        let prepare = Task { @MainActor [weak self, beforeInspection = self.beforeInspection] in
            do {
                #if DEBUG && targetEnvironment(simulator)
                if ProcessInfo.processInfo.environment["FITNESS_UI_TEST_REPLAY_STALL"] == "1",
                   self?.didStall == false {
                    self?.didStall = true
                    try await Task.sleep(for: .seconds(30))
                }
                #endif
                try await beforeInspection?()
                try Task.checkCancellation()
                let vertical = try await Self.inspectVideo(asset, window)
                guard let self, self.token == id, !Task.isCancelled else { return }
                self.portrait = vertical
                let range = CMTimeRange(start: CMTime(seconds: window.lowerBound, preferredTimescale: 6000),
                                        end: CMTime(seconds: window.upperBound, preferredTimescale: 6000))
                self.player.isMuted = true
                self.loop = AVPlayerLooper(player: self.player, templateItem: AVPlayerItem(asset: asset), timeRange: range)
            } catch {
                guard let self, self.token == id, !Task.isCancelled else { return }
                self.clear()
                self.failed = true
            }
        }
        defer {
            prepare.cancel()
            if token != id || !ready { asset.cancelLoading() }
        }
        while token == id && !Task.isCancelled && clock.now < deadline {
            if loop?.status == .failed || player.currentItem?.status == .failed { break }
            if loop?.status == .ready, player.currentItem?.status == .readyToPlay {
                ready = true
                if allowAutoplay { play(speed: speed) }
                return
            }
            do { try await Task.sleep(for: .milliseconds(50)) } catch { break }
        }
        guard token == id else { return }
        clear()
        failed = true
    }

    #if DEBUG && targetEnvironment(simulator)
    private var didStall = false
    #endif

    func play(speed: Double) {
        guard ready else { return }
        player.defaultRate = Float(speed)
        player.rate = Float(speed)
        playing = true
    }

    func pause() {
        allowAutoplay = false
        playing = false
        player.pause()
    }

    func clear() {
        token = UUID()
        pause()
        loop?.disableLooping()
        loop = nil
        player.removeAllItems()
        ready = false
        failed = false
    }
}
