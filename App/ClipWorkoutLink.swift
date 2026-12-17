import SwiftUI

/// A clip is private until the owner explicitly chooses which workout it belongs to.
/// Joining a session only links the movie. Crediting a set remains a separate action.
struct ClipWorkoutLink: View {
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.capturePhoto) private var standalonePhoto
    let clip: TrainingClip
    @State private var asking = false
    @State private var target: Target?
    @State private var failed = false

    private struct Target {
        let draft: WorkoutDraft?
        let plan: TrainingSession?
    }

    var body: some View {
        if let draft = store.data.workoutDraft, draft.id == clip.workoutID {
            Text("已加入「" + draft.session.name + "」")
                .font(.footnote.weight(.medium)).foregroundStyle(Ink.accent)
                .accessibilityIdentifier("clip.attached")
        } else if store.canAttachClip(clip) {
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    failed = false
                    target = Target(draft: store.data.workoutDraft, plan: store.availableSessionForClip(on: .now))
                    asking = true
                } label: {
                    Label(store.data.workoutDraft == nil ? "用这段开始训练" : "加入本次训练", systemImage: "plus.circle")
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityIdentifier("clip.attach")
                .confirmationDialog("这段录像要放在哪场训练？", isPresented: $asking,
                                    titleVisibility: .visible, presenting: target) { destination in
                    if let draft = destination.draft {
                        Button("加入「" + draft.session.name + "」") { attach(.existing(draft.id)) }
                    } else {
                        if let session = destination.plan {
                            Button("开始今天的「" + session.name + "」") { attach(.planned(session.id)) }
                        }
                        Button("开始自由训练") { attach(.free) }
                    }
                    Button("取消", role: .cancel) {}
                } message: { destination in
                    Text((destination.draft == nil ? "新训练记在今天。" : "") +
                         "关联后可从首页继续，结束训练后在报告回看。组数需另行核对。")
                }
                if failed {
                    Text("请确认原片仍在本机，且训练记录没有变动。").font(.footnote).foregroundStyle(Ink.warning)
                }
            }
        }
    }

    private func attach(_ destination: FitnessStore.ClipDestination) {
        failed = !store.attachClip(clip.id, to: destination)
        if !failed, let photo = standalonePhoto, photo.applies(to: clip),
           let draft = store.data.workoutDraft, store.trainingLock == nil {
            // Carry only this newly captured clip's reference into the workout
            // the owner just started. Closing a standalone sheet otherwise forgets it.
            store.setTrainingLock(TrainingPhotoLock(workoutID: draft.id, appearance: photo.appearance,
                                                    created: photo.created), for: draft.id)
        }
    }
}
