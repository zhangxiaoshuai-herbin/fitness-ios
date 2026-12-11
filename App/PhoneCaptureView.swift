import AVKit
import SwiftUI

struct PhoneCaptureView: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @StateObject private var camera = PhoneCamera()
    @State private var station: GymStation
    @State private var confirmed = false
    @State private var savedClipID: UUID?
    let workoutID: UUID?

    init(workoutID: UUID?, suggestedStation: GymStation?) {
        self.workoutID = workoutID
        _station = State(initialValue: suggestedStation ?? .rack)
    }

    private var busy: Bool { camera.state == .recording || camera.state == .saving }
    var body: some View {
        Screen {
            Picker("取景器械", selection: $station) {
                ForEach(GymStation.allCases) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.menu).disabled(busy)
            Text(station.guide).font(.subheadline)
            if !station.supportsAutomaticCounting {
                Text("录像可回看，组数和次数在训练页手动记录。")
                    .font(.footnote).foregroundStyle(Ink.muted)
            }
            if camera.state == .denied || camera.state == .unavailable {
                Text(camera.state == .denied ? "需要允许使用相机，才能看到取景画面。" : "没有可用的后置相机，请在 iPhone 上打开。")
                if camera.state == .denied, let url = URL(string: UIApplication.openSettingsURLString) {
                    Button("打开系统设置") { openURL(url) }
                }
            } else {
                ZStack {
                    CameraPreview(session: camera.session)
                    Canvas { context, size in
                        var path = Path()
                        for line in station.outline {
                            for (index, p) in line.enumerated() {
                                let point = CGPoint(x: p.x * size.width, y: p.y * size.height)
                                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
                            }
                        }
                        context.stroke(path, with: .color(.black.opacity(0.7)), style: StrokeStyle(lineWidth: 4, dash: [8,5]))
                        context.stroke(path, with: .color(Ink.accent), style: StrokeStyle(lineWidth: 2, dash: [8,5]))
                    }.allowsHitTesting(false)
                    if camera.state == .preparing { ProgressView() }
                }.aspectRatio(9.0/16, contentMode: .fit).background(.black)
                if busy {
                    Button(camera.state == .saving ? "正在保存…" : "结束并保存录像") { camera.stop() }
                        .buttonStyle(ActionButton()).disabled(camera.state == .saving)
                } else {
                    Label(camera.level ? "手机已摆正" : "请竖放手机，调平左右和前后倾角",
                          systemImage: camera.level ? "checkmark.circle" : "level")
                    Text(camera.outlineReady ? "主要轮廓已对齐" : "轮廓覆盖 \(camera.fitPercent)% · 让\(station == .pushup ? "训练垫" : "器械")边缘贴合虚线")
                        .font(.subheadline).foregroundStyle(camera.outlineReady ? Ink.accent : Ink.muted)
                    Toggle("\(station == .pushup ? "训练垫" : "器械")已与虚线重合，训练者已完整入画", isOn: $confirmed)
                        .disabled(!camera.level || !camera.outlineReady)
                    Button("开始录像") {
                        let name = station.rawValue
                        camera.message = nil
                        camera.record { file in
                            if store.saveClip(file: file, station: name, workoutID: workoutID) {
                                camera.message = "已存入本机录像"
                                savedClipID = store.clips.first?.id
                            }
                        }
                    }.buttonStyle(ActionButton()).disabled(!confirmed || !camera.level || !camera.outlineReady || camera.state != .ready)
                    Text("每段最多 3 分钟，静音录像保存在本机。")
                        .font(.footnote).foregroundStyle(Ink.muted)
                }
            }
            if let message = camera.message { Text(message).foregroundStyle(Ink.muted) }
            if !busy, let savedClipID, let clip = store.clips.first(where: { $0.id == savedClipID }) {
                NavigationLink {
                    if clip.recordedExerciseName != nil { ClipAnalysisView(clip: clip) }
                    else { ClipPlayer(url: store.clipURL(clip)) }
                } label: {
                    ChoiceRow(title: "刚拍的这组", subtitle: store.analysisLabel(for: clip),
                              icon: "figure.strengthtraining.traditional")
                }.buttonStyle(.plain)
            }
        }.navigationTitle("三脚架取景")
        .navigationBarBackButtonHidden(busy)
        .interactiveDismissDisabled(busy)
        .onAppear {
            confirmed = false
            camera.select(station)
        }
        .onChange(of: station) { _, next in confirmed = false; camera.select(next) }
        .onChange(of: camera.level) { _, aligned in if !aligned { confirmed = false } }
        .onChange(of: camera.outlineReady) { _, aligned in if !aligned { confirmed = false } }
        .task(id: phase) {
            if phase == .active { await camera.open() }
            else { confirmed = false; camera.close() }
        }.onDisappear { camera.close() }
    }
}

struct ClipLibrary: View {
    @EnvironmentObject private var store: FitnessStore
    @State private var deleting: TrainingClip?
    var workoutID: UUID?
    private var clips: [TrainingClip] { store.clips.filter { workoutID == nil || $0.workoutID == workoutID } }
    var body: some View {
        Screen {
            if clips.isEmpty {
                EmptyMessage(title: "暂无训练录像", message: "在手机三脚架入口拍一组动作，保存后可在这里回看。", icon: "film")
            }
            ForEach(clips) { clip in
                Panel {
                    NavigationLink {
                        ClipPlayer(url: store.clipURL(clip))
                    } label: {
                        ChoiceRow(title: clip.station, subtitle: clip.date.formatted(date: .abbreviated, time: .shortened), icon: "play.circle")
                    }.buttonStyle(.plain)
                    if clip.recordedExerciseName != nil {
                        NavigationLink {
                            ClipAnalysisView(clip: clip)
                        } label: { Text(store.analysisLabel(for: clip)) }
                    }
                    if let source = clip.source { Text(source.rawValue).font(.caption).foregroundStyle(Ink.muted) }
                    Button("删除录像", role: .destructive) { deleting = clip }
                }
            }
        }.navigationTitle("本机录像")
        .confirmationDialog("从本机删除这段录像？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("删除", role: .destructive) { if let deleting { store.removeClip(deleting) } }
            Button("取消", role: .cancel) {}
        }
    }
}

struct ClipPlayer: View {
    let url: URL
    var startTime: Double = 0
    @State private var player: AVPlayer?
    var body: some View {
        VideoPlayer(player: player).onAppear {
            let video = AVPlayer(url: url)
            player = video
            if startTime > 0 {
                video.seek(to: CMTime(seconds: startTime, preferredTimescale: 600),
                           toleranceBefore: .zero, toleranceAfter: .zero)
            }
        }
            .onDisappear { player?.pause(); player = nil }.navigationTitle("回看训练")
    }
}
