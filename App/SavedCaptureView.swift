import SwiftUI

/// Created only by the save callback. Restoring the library or receiving a
/// different clip in the background must not present or replace a selection.
struct CaptureReceipt {
    #if DEBUG && targetEnvironment(simulator)
    // Released builds contain neither this control nor the movie.
    static var testMovie: URL? {
        let environment = ProcessInfo.processInfo.environment
        guard environment["FITNESS_UI_TEST_CAPTURE_SAVE"] == "1",
              let token = environment["FITNESS_UI_TEST_ID"], UUID(uuidString: token) != nil else { return nil }
        return Bundle.main.url(forResource: "squat-observed", withExtension: "mp4")
    }
    #endif
    let id: UUID
    private(set) var reviewing: Bool

    init(_ clip: TrainingClip, offerSelection: Bool = true) {
        id = clip.id
        reviewing = offerSelection && clip.canOfferFirstAnalysis
    }

    mutating func continueCapturing() { reviewing = false }

    func recording(in clips: [TrainingClip]) -> TrainingClip? {
        clips.first { $0.id == id }
    }
}

extension TrainingClip {
    var canOfferFirstAnalysis: Bool {
        canAnalyze && review == nil && pendingAnalysis == nil &&
            analysisFailure == nil && confirmedRepetitions == nil
    }
}

/// This replaces the live camera or import form in place. A save by itself
/// neither selects a person nor writes a set to the workout.
struct SavedCaptureView: View {
    @EnvironmentObject private var store: FitnessStore
    let clip: TrainingClip
    let next: () -> Void
    let done: () -> Void
    @State private var submitted = false
    @State private var checking = false

    private var selecting: Bool {
        !submitted && clip.canOfferFirstAnalysis && store.analysisFailures[clip.id] == nil &&
        store.analyzingClip != clip.id && store.queuedAnalysisPosition(for: clip.id) == nil
    }

    var body: some View {
        Screen {
            VStack(alignment: .leading, spacing: 6) {
                Label((clip.recordedExerciseName ?? clip.station) + " · 已存到本机", systemImage: "checkmark.circle")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Ink.accent)
                    .accessibilityIdentifier("capture.saved")
                if let draft = store.data.workoutDraft, clip.workoutID == draft.id {
                    Text("已加入「" + draft.session.name + "」，练完可在报告里核对次数。")
                        .font(.footnote).foregroundStyle(Ink.muted)
                        .accessibilityIdentifier("clip.attached")
                } else if store.canAttachClip(clip) {
                    ClipWorkoutLink(clip: clip)
                }
            }
            if selecting {
                ClipSelectionPanel(clip: clip, draft: ClipSelectionDraft()) {
                    submitted = true
                }
            } else {
                Panel {
                    if store.analyzingClip == clip.id {
                        AnalysisProgressLine(title: "正在分析这组", pace: store.analysisPace)
                    }
                    NavigationLink {
                        ClipAnalysisView(clip: clip)
                    } label: {
                        ChoiceRow(title: "查看这组录像", subtitle: store.analysisLabel(for: clip), icon: "film")
                    }.buttonStyle(.plain).accessibilityIdentifier("capture.review")
                }
            }
            if selecting || clip.isLegPress {
                Button { checking = true } label: {
                    Label("回看并手动核对", systemImage: "play.circle").frame(minHeight: 44)
                }.accessibilityIdentifier("capture.manual")
            }
        }
        .sheet(isPresented: $checking) {
            ClipCountEditor(clip: clip, suggestion: nil, showsPlayback: true)
        }
        .navigationTitle(selecting ? (clip.isLegPress ? "腿举侧拍计次" : "点选自己") : "刚才这组")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(selecting ? "稍后再选" : "完成", action: done)
                    .accessibilityIdentifier("capture.done")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button(clip.source == .phone ? "再拍一组" : "再接收一段", action: next)
                .buttonStyle(ActionButton(prominent: false))
                .accessibilityIdentifier("capture.next")
                .padding(.horizontal, 20).padding(.vertical, 8)
                .background(Ink.background)
        }
    }
}
