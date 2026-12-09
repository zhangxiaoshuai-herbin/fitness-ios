import AVKit
import SwiftUI

enum GymStation: String, CaseIterable, Identifiable {
    case rack = "深蹲架", bench = "卧推凳", cable = "高位下拉"
    var id: Self { self }
    var guide: String {
        switch self {
        case .rack: "三脚架放在深蹲架侧面，将立柱和底座对准虚线，确认头、髋、脚都在画面内。"
        case .bench: "从卧推凳侧面取景，将凳面和支架对准虚线，留出推举时的手部空间。"
        case .cable: "从器械侧面取景，将顶梁、配重立柱和坐垫对准虚线，保留拉杆的完整行程。"
        }
    }
    var outline: [[CGPoint]] {
        func line(_ points: [(Double, Double)]) -> [CGPoint] { points.map { CGPoint(x: $0.0, y: $0.1) } }
        switch self {
        case .rack: return [line([(0.22,0.83),(0.22,0.21),(0.76,0.21),(0.76,0.83)]), line([(0.12,0.83),(0.85,0.83)])]
        case .bench: return [line([(0.19,0.64),(0.72,0.64),(0.72,0.68),(0.19,0.68),(0.19,0.64)]), line([(0.24,0.68),(0.22,0.79)]), line([(0.66,0.68),(0.70,0.79)]), line([(0.73,0.8),(0.73,0.35),(0.67,0.35)])]
        case .cable: return [line([(0.70,0.83),(0.70,0.19),(0.32,0.19),(0.32,0.28)]), line([(0.61,0.79),(0.61,0.31),(0.69,0.31)]), line([(0.28,0.68),(0.48,0.68),(0.48,0.82)]), line([(0.2,0.83),(0.8,0.83)])]
        }
    }
}

struct PhoneCaptureView: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @StateObject private var camera = PhoneCamera()
    @State private var station: GymStation = .rack
    @State private var confirmed = false
    @State private var savedClipID: UUID?
    let workoutID: UUID?
    private var busy: Bool { camera.state == .recording || camera.state == .saving }
    var body: some View {
        Screen {
            Picker("取景器械", selection: $station) {
                ForEach(GymStation.allCases) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).disabled(busy)
            Text(station.guide).font(.subheadline)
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
                    Text(camera.outlineReady ? "主要轮廓已对齐" : "轮廓覆盖 \(camera.fitPercent)% · 移动三脚架，使器械边缘贴合虚线")
                        .font(.subheadline).foregroundStyle(camera.outlineReady ? Ink.accent : Ink.muted)
                    Toggle("器械已与虚线重合，训练者已完整入画", isOn: $confirmed)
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
                    ClipAnalysisView(clip: clip)
                } label: {
                    ChoiceRow(title: "刚拍的这组", subtitle: store.analysisLabel(for: clip), icon: "figure.strengthtraining.traditional")
                }.buttonStyle(.plain)
            }
        }.navigationTitle("三脚架取景")
        .navigationBarBackButtonHidden(busy)
        .interactiveDismissDisabled(busy)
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
                    NavigationLink {
                        ClipAnalysisView(clip: clip)
                    } label: { Text(store.analysisLabel(for: clip)) }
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
