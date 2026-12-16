import SwiftUI

struct SessionTargets: View {
    let progress: TrainingReview.PlanProgress
    let isReference: Bool
    let remaining: TrainingSession?
    let open: (TrainingSession) -> Void

    private var categories: [(String, Int, Color)] {
        [("达到目标", progress.met, Ink.accent),
         ("未达目标", progress.belowTarget, Color(red: 0.66, green: 0.80, blue: 0.91)),
         ("缺重量", progress.missingWeight, Ink.warning),
         ("未记", progress.unrecorded, Ink.muted)].filter { $0.1 > 0 }
    }

    var body: some View {
        Panel {
            HStack {
                Text(isReference ? "对照参考记录" : "对照开练时的计划").font(.headline)
                Spacer()
                Text("已记 \(progress.recorded) / \(progress.planned) 组")
                    .font(.subheadline.weight(.medium)).monospacedDigit()
                    .accessibilityIdentifier("report.planCount")
            }
            let parts = categories
            GeometryReader { box in
                let gap: CGFloat = 3
                let width = max(0, box.size.width - gap * CGFloat(max(0, parts.count - 1)))
                HStack(spacing: gap) {
                    ForEach(parts.indices, id: \.self) { i in
                        Capsule().fill(parts[i].2)
                            .frame(width: width * CGFloat(parts[i].1) / CGFloat(max(1, progress.planned)))
                    }
                }
            }.frame(height: 7).accessibilityHidden(true)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 126), alignment: .leading)],
                      alignment: .leading, spacing: 8) {
                ForEach(parts.indices, id: \.self) { i in
                    HStack(spacing: 7) {
                        Circle().fill(parts[i].2).frame(width: 7, height: 7)
                        Text("\(parts[i].0) \(parts[i].1) 组")
                            .font(.subheadline).foregroundStyle(Ink.text)
                    }
                }
            }
            if let remaining {
                Button { open(remaining) } label: {
                    Label("看看没记的 \(progress.unrecorded) 组", systemImage: "list.bullet")
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .font(.subheadline.weight(.semibold))
                .accessibilityIdentifier("report.remaining")
            }
        }
    }
}

struct UnrecordedPreview: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.dismiss) private var dismiss
    let source: UUID
    let selection: TrainingSession
    @State private var started: WorkoutDraft?
    @State private var changed = false

    var body: some View {
        if let started {
            WorkoutRecorder(draft: started)
        } else {
            Screen {
                VStack(alignment: .leading, spacing: 8) {
                    Text("这几组还没记").font(.title2.bold())
                    Text("已经练过了？先回报告核对一下。想改天练，可以只带上这几组。")
                        .foregroundStyle(Ink.muted).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                }
                Panel {
                    ForEach(selection.exercises.indices, id: \.self) { index in
                        let movement = selection.exercises[index]
                        if index > 0 { Divider() }
                        VStack(alignment: .leading, spacing: 5) {
                            Text(movement.name).font(.headline)
                            let kg = movement.kilograms.map { " · " + $0.formatted() + " kg" } ?? ""
                            Text("\(movement.sets) 组 × \(movement.reps) \(movement.unit)" + kg)
                                .foregroundStyle(Ink.muted)
                                .accessibilityIdentifier("remaining.goal.\(index)")
                        }
                    }
                }
                if store.data.workoutDraft != nil {
                    Text("你还有一场训练没结束。先回首页接着练，结束后可以再来。")
                        .foregroundStyle(Ink.warning)
                } else if changed {
                    Text("记录刚刚改过。请回到报告，重新核对未记组。").foregroundStyle(Ink.warning)
                } else {
                    let count = selection.exercises.reduce(0) { $0 + $1.sets }
                    Button("另开一场练这 \(count) 组") {
                        started = store.startUnrecorded(source, expecting: selection)
                        changed = started == nil
                    }.buttonStyle(ActionButton()).accessibilityIdentifier("remaining.start")
                    Text("从零开始记，原报告和排课不变。")
                        .font(.footnote).foregroundStyle(Ink.muted)
                }
            }
            .navigationTitle("未记组").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
        }
    }
}
