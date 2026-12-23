import SwiftUI

struct RepComparisonView: View {
    let comparison: RepComparison
    let url: URL
    let station: GymStation
    let onPlay: (Int) -> Void
    @State private var reader = RepFrameReader()
    @State private var progress = 0.5
    @State private var showingBends = false
    @State private var loaded: (position: RepFrameReader.Position, frames: RepFrameReader.Pair)?
    @State private var failed = false

    private var position: RepFrameReader.Position { showingBends ? .bends : .progress(progress) }
    private var hasBends: Bool { comparison.first.frame != nil && comparison.second.frame != nil }
    private var cue: String {
        switch station {
        case .rack, .airSquat: "看两次蹲下时，髋部和膝盖的相对位置有没有变。"
        case .bench: "看看两次下放，杠铃停在胸前的什么位置。"
        case .pushup: "看两次撑起前，胸口离地面还有多远。"
        case .cable: "看拉杆接近身体时，两次上身后仰的幅度。"
        case .legPress: "看两次踏板靠近身体时，膝盖停在哪里。"
        }
    }

    var body: some View {
        let request = position
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(comparison.title).font(.headline)
                Spacer()
                if !failed && loaded?.position != request { ProgressView().controlSize(.small) }
                if hasBends {
                    Button {
                        showingBends.toggle()
                    } label: {
                        Label(showingBends ? "回到进度" : "定格看关节", systemImage: showingBends ? "slider.horizontal.3" : "viewfinder")
                            .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                    }
                    .foregroundStyle(Ink.accent)
                    .accessibilityIdentifier("compare.bend")
                }
            }
            if let loaded, !failed {
                let frames = loaded.frames
                let stacked = frames.first.image.width > frames.first.image.height
                let layout = stacked ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    shot(frames.first, entry: comparison.first, tint: Ink.accent)
                    shot(frames.second, entry: comparison.second, tint: Ink.warning)
                }
                .opacity(loaded.position == request ? 1 : 0.65)
            } else if failed {
                Panel {
                    Text(showingBends ? "找不到原来的定格帧，已收起关节线。" : "这个位置的两张画面没能一起读到。")
                    Button("单独慢放第 \(comparison.first.index + 1) 次") { onPlay(comparison.first.index) }
                    Button("单独慢放第 \(comparison.second.index + 1) 次") { onPlay(comparison.second.index) }
                }
            } else {
                Color.black.aspectRatio(0.9, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay { ProgressView("正在取两张画面") }
            }
            if showingBends {
                Text("连线标出各自弯曲时的\(station == .rack || station == .airSquat || station == .legPress ? "膝" : "肘")夹角。画面里的角度受机位影响。")
                    .font(.footnote).foregroundStyle(Ink.muted)
            } else {
                HStack(spacing: 12) {
                    Text("起点")
                    Slider(value: $progress, in: 0...1, step: 0.01)
                        .accessibilityLabel("两次动作的共同进度")
                        .accessibilityIdentifier("compare.progress")
                    Text("回位")
                    Text("\(Int((progress * 100).rounded()))%").monospacedDigit()
                        .frame(minWidth: 42, alignment: .trailing).foregroundStyle(Ink.accent)
                }.font(.footnote)
                Text("拖动同时看两次动作。进度按各自用时计算，姿势不一定同步。")
                    .font(.footnote).foregroundStyle(Ink.muted)
            }
            Text(cue).font(.subheadline.weight(.medium))
            if !failed, loaded?.position == request, let split = comparison.splitSummary {
                Text(split)
                    .font(.subheadline.monospacedDigit())
                    .accessibilityIdentifier("compare.split")
                Text("按各自弯曲时的一帧分段。点画面，再选对应片段慢放。")
                    .font(.footnote).foregroundStyle(Ink.muted)
            }
            Text(comparison.summary + comparison.detail)
                .accessibilityIdentifier("compare.summary")
                .font(.footnote).foregroundStyle(Ink.muted)
        }
        .task(id: request) {
            failed = false
            if loaded?.position == request { return }
            if showingBends != (loaded?.position == .bends) { loaded = nil }
            do {
                if loaded != nil { try await Task.sleep(for: .milliseconds(65)) }
                let pair = try await reader.read(comparison, from: url, at: request)
                try Task.checkCancellation()
                loaded = (request, pair)
            } catch {
                guard !Task.isCancelled else { return }
                loaded = nil
                failed = true
            }
        }
    }

    private func shot(_ still: RepFrameReader.Still, entry: RepComparison.Entry, tint: Color) -> some View {
        let number = entry.index + 1
        let time = String(format: "%.2f", still.time)
        let angle = still.bend.map { "  ·  约 \(Int($0.angle.rounded()))°" } ?? ""
        return Button { onPlay(entry.index) } label: {
            Image(decorative: still.image, scale: 1).resizable().aspectRatio(contentMode: .fit)
                .overlay { if let bend = still.bend { BendOverlay(frame: bend) } }
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 5) {
                        Image(systemName: "play.fill").font(.caption2)
                        Text("第 \(number) 次").bold()
                        Text("\(time) 秒\(angle)").foregroundStyle(.white)
                    }
                    .font(.caption.monospacedDigit()).foregroundStyle(tint)
                    .padding(.horizontal, 9).padding(.vertical, 6)
                    .background(.black.opacity(0.78), in: Capsule()).padding(7)
                }
                .clipShape(RoundedRectangle(cornerRadius: 13))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("第 \(number) 次，原片 \(time) 秒\(angle)")
        .accessibilityHint("单独慢放这一次")
        .accessibilityIdentifier("compare.rep.\(number)")
    }
}
