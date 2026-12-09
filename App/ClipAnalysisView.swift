import AVFoundation
import SwiftUI

struct ClipAnalysisView: View {
    @EnvironmentObject private var store: FitnessStore
    let clip: TrainingClip
    @State private var duration = 0.0
    @State private var timestamp = 0.0
    @State private var seedTime = 0.0
    @State private var seed: PoseFrame?
    @State private var selection: Int?
    @State private var analyzing = false
    @State private var progress = 0.0
    @State private var message: String?
    @State private var run: Task<Void, Never>?
    private var review: MotionReview? { store.clips.first { $0.id == clip.id }?.review }
    var body: some View {
        Screen {
            if let review {
                Panel {
                    Text(review.headline).font(.title2.bold())
                    Text("片段 \(stamp(review.start))–\(stamp(review.end)) · 关节可见 \(review.visibleSamples)/\(review.samples) 帧")
                        .font(.footnote).foregroundStyle(Ink.muted)
                    Text(review.interrupted ? "训练者被遮挡或与旁人难以区分，统计到最后一次确认的位置。" : "已分析至片段结尾。可回看录像核对次数。")
                    if let seconds = review.processingSeconds {
                        Text("本机分析用时 " + seconds.formatted(.number.precision(.fractionLength(1))) + " 秒")
                            .font(.footnote).foregroundStyle(Ink.muted)
                    }
                    if review.hasUsableCoverage && !review.completions.isEmpty {
                        Text("完成时刻 · " + review.completions.map { stamp($0) }.joined(separator: "、"))
                            .font(.footnote).foregroundStyle(Ink.muted)
                    }
                }
            }
            Text("先找到准备动作的画面，点选自己的编号。应用跟踪选中的人，统计可见的伸展、弯曲及回位。结果供回看参考。")
                .font(.subheadline)
            if duration > 0.4 {
                Text("从 \(stamp(timestamp)) 开始")
                Slider(value: $timestamp, in: 0...max(0.01, duration-0.26), step: 0.25) { editing in
                    if !editing { seedTime = timestamp }
                }.disabled(analyzing)
            }
            if let seed {
                ZStack {
                    Image(decorative: seed.image, scale: 1).resizable()
                    GeometryReader { proxy in
                        ForEach(seed.people.indices, id: \.self) { i in
                            let box = seed.people[i].box
                            Button { selection = i } label: {
                                Text("\(i + 1)").bold().padding(5).background(.black.opacity(0.8)).foregroundStyle(.white)
                                    .frame(width: max(44, box.width * proxy.size.width), height: max(44, box.height * proxy.size.height))
                                    .overlay { Rectangle().strokeBorder(selection == i ? Ink.accent : .white, lineWidth: 2) }
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain).disabled(analyzing)
                            .position(x: box.midX * proxy.size.width, y: (1-box.midY)*proxy.size.height)
                            .accessibilityLabel("选择训练者 \(i+1)")
                        }
                    }
                }.aspectRatio(CGFloat(seed.image.width)/CGFloat(seed.image.height), contentMode: .fit)
                if seed.people.isEmpty { Text("这帧没有清晰的训练者。拖动时间条换一帧。").foregroundStyle(Ink.muted) }
            } else if message == nil { ProgressView("读取录像画面") }
            if let message { Text(message).foregroundStyle(Ink.warning) }
            if analyzing {
                ProgressView(value: progress)
                Button("取消分析") { run?.cancel() }.buttonStyle(ActionButton(prominent: false))
            } else if let seed, let selection {
                Button(review == nil ? "分析选中的训练者" : "重新分析并替换结果") { analyze(seed, selection) }.buttonStyle(ActionButton())
            }
        }.navigationTitle("训练录像分析")
        .task(id: seedTime) {
            selection = nil; seed = nil; message = nil
            do {
                let asset = AVURLAsset(url: store.clipURL(clip))
                let length = try await asset.load(.duration).seconds
                guard length.isFinite, length > 0.25 else { throw CocoaError(.fileReadCorruptFile) }
                try Task.checkCancellation()
                duration = length
                let frame = try await ClipPoseReader(asset: asset, station: clip.station).frame(seedTime)
                try Task.checkCancellation()
                seed = frame
            } catch {
                if !Task.isCancelled { message = "无法读取这一帧，请换一个时间点或检查本机录像。" }
            }
        }.onDisappear { run?.cancel() }
    }

    private func stamp(_ t: Double) -> String { String(format: "%d:%04.1f", Int(t)/60, t.truncatingRemainder(dividingBy: 60)) }

    private func analyze(_ frame: PoseFrame, _ index: Int) {
        let reader = ClipPoseReader(asset: AVURLAsset(url: store.clipURL(clip)), station: clip.station)
        guard reader.angle(frame.people[index], side: .left, image: frame.image) != nil ||
              reader.angle(frame.people[index], side: .right, image: frame.image) != nil else {
            message = "当前侧面的动作关节不清晰，请换一帧。"; return
        }
        analyzing = true; progress = 0; message = nil
        run = Task {
            defer { analyzing = false }
            do {
                let result = try await reader.analyze(seed: frame, index: index, duration: duration) { fraction in
                    await MainActor.run { progress = fraction }
                }
                try Task.checkCancellation()
                _ = store.saveReview(result, for: clip.id)
            } catch {
                if !Task.isCancelled { message = "这一段未能分析完成。可重新选择起点后再试。" }
            }
        }
    }
}
