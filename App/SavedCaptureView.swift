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
    private(set) var preview: ClipPreviewReader?
    private(set) var directPhotoID: UUID?

    init(_ clip: TrainingClip, offerSelection: Bool = true, offerPlayback: Bool = false,
         preview: ClipPreviewReader? = nil, directPhotoID: UUID? = nil) {
        id = clip.id
        reviewing = (offerSelection && clip.canOfferFirstAnalysis) || (offerPlayback && clip.station == ImportedExercise.other.station)
        if reviewing && clip.canOfferFirstAnalysis {
            self.preview = preview
            if clip.source == .phone, clip.workoutID != nil, !clip.isLegPress, preview != nil {
                self.directPhotoID = directPhotoID
            }
        }
    }

    mutating func continueCapturing() {
        preview = nil
        directPhotoID = nil
        reviewing = false
    }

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
    var preview: ClipPreviewReader? = nil
    var directPhotoID: UUID? = nil
    var precedingClipID: UUID? = nil
    @Environment(\.scenePhase) private var phase
    @State private var declined = false
    @State private var direct = false
    @State private var submitted = false
    @State private var checking = false

    private var selecting: Bool {
        !submitted && clip.canOfferFirstAnalysis && store.analysisFailures[clip.id] == nil &&
        store.analyzingClip != clip.id && store.queuedAnalysisPosition(for: clip.id) == nil
    }

    private var directLock: TrainingPhotoLock? {
        guard !declined, !direct, selecting, phase == .active, let directPhotoID,
              let lock = store.trainingLock, lock.id == directPhotoID, lock.applies(to: clip),
              clip.source == .phone, !clip.isLegPress, let workout = clip.workoutID,
              store.data.workoutDraft?.id == workout, store.clips.contains(clip),
              preview?.matches(url: store.clipURL(clip), station: clip.station) == true else { return nil }
        return lock
    }

    // Only an explicit stop on this recording has a photo ID. The task
    // disappears on "next", manual selection, or leaving the active scene.
    @MainActor private func verify(_ lock: TrainingPhotoLock) async {
        guard let preview, await preview.verifiedOriginal,
              let selection = try? await preview.directOpening(for: lock.appearance),
              !Task.isCancelled, directLock?.id == lock.id else {
            if !Task.isCancelled { declined = true }
            return
        }
        declined = true
        if store.enqueueAnalysis(for: clip.id, selection: selection) {
            submitted = true
            direct = true
        }
    }

    private var finishTitle: String {
        if selecting { return "稍后再选" }
        if !clip.canAnalyze, let workout = clip.workoutID, workout == store.data.workoutDraft?.id {
            return "返回记组"
        }
        return "完成"
    }

    private var saved: some View {
        Screen {
            VStack(alignment: .leading, spacing: 6) {
                Label((clip.recordedExerciseName ?? clip.displayStation) + " · 已存到本机", systemImage: "checkmark.circle")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Ink.accent)
                    .accessibilityIdentifier("capture.saved")
                if let draft = store.data.workoutDraft, clip.workoutID == draft.id {
                    Text("已加入「" + draft.session.name + "」" + (clip.canAnalyze ? "，练完可在报告里核对次数。" : "，回到训练页手动记组。"))
                        .font(.footnote).foregroundStyle(Ink.muted)
                        .accessibilityIdentifier("clip.attached")
                } else if store.canAttachClip(clip) {
                    ClipWorkoutLink(clip: clip)
                }
            }
            if !clip.canAnalyze {
                SavedMoviePreview(clip: clip, url: store.clipURL(clip))
                    .id(clip.id)
            } else if let lock = directLock {
                ProgressView("正在核对开录画面")
                    .task(id: lock.id) { await verify(lock) }
                Button("自己选人和起点") { declined = true }
                    .accessibilityIdentifier("capture.pickInstead")
            } else if selecting {
                ClipSelectionPanel(clip: clip, draft: ClipSelectionDraft(), preview: preview) {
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
            if (selecting && directLock == nil) || clip.isLegPress {
                Button { checking = true } label: {
                    Label("回看并手动核对", systemImage: "play.circle").frame(minHeight: 44)
                }.accessibilityIdentifier("capture.manual")
            }
        }
        .sheet(isPresented: $checking) {
            ClipCountEditor(clip: clip, suggestion: nil, showsPlayback: true)
        }
        .navigationTitle(selecting && directLock == nil ? (clip.isLegPress ? "腿举侧拍计次" : "点选自己") : "刚才这组")
    }

    var body: some View {
        Group {
            if direct {
                ClipAnalysisView(clip: clip, precedingClipID: precedingClipID)
            } else {
                saved
            }
        }
        .onChange(of: phase) { _, next in if next != .active { declined = true } }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(finishTitle) { declined = true; done() }
                    .accessibilityIdentifier("capture.done")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button(clip.source == .phone ? "再拍一组" : "再接收一段") { declined = true; next() }
                .buttonStyle(ActionButton(prominent: false))
                .accessibilityIdentifier("capture.next")
                .padding(.horizontal, 20).padding(.vertical, 8)
                .background(Ink.background)
        }
    }
}

/// Only decode an image from the saved file. No subject detection, frame
/// uploads or additional files on disk. Playback also works without a poster.
private struct SavedMoviePreview: View {
    let clip: TrainingClip
    let url: URL
    @State private var poster: CGImage?
    @State private var length: Double?
    @State private var loading = true

    private var lengthText: String {
        guard let length else { return "" }
        return String(format: "%.1f 秒", length)
    }

    private var sourceTitle: String {
        #if DEBUG && targetEnvironment(simulator)
        if CaptureReceipt.testMovie != nil { return "模拟器样片" }
        #endif
        return clip.source?.rawValue ?? "本机录像"
    }

    var body: some View {
        NavigationLink {
            ClipPlayer(url: url)
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                ZStack {
                    if let poster {
                        Image(decorative: poster, scale: 1)
                            .resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 420)
                    } else {
                        Color.black.frame(height: 186)
                    }
                    if loading {
                        ProgressView()
                    } else {
                        Image(systemName: "play.fill")
                            .font(.title3).padding(.leading, 3)
                            .frame(width: 54, height: 54)
                            .background(.black.opacity(0.62), in: Circle())
                            .foregroundStyle(.white)
                    }
                }
                .frame(maxWidth: .infinity).background(Color.black)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                HStack {
                    Text("回看刚才这组").font(.headline)
                    Spacer()
                    Text(lengthText).monospacedDigit()
                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Ink.muted)
                }
                HStack(spacing: 6) {
                    Text(sourceTitle)
                    Text("·")
                    Text(clip.date, style: .time)
                    Text("· 仅录像，手动记组")
                }.font(.footnote).foregroundStyle(Ink.muted)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("回看刚才这组，" + clip.displayStation)
        .accessibilityValue(poster == nil ? "仅录像" : "录像预览，" + lengthText)
        .accessibilityIdentifier("capture.playback")
        .task(id: url) {
            guard poster == nil else { return }
            loading = true
            do {
                let reader = ClipPreviewReader(url: url, station: clip.station)
                let seconds = try await reader.duration()
                try Task.checkCancellation()
                length = seconds
                let frame = try await reader.decode(at: seconds * 0.5)
                try Task.checkCancellation()
                poster = frame.image
            } catch {
                if Task.isCancelled { return }
            }
            loading = false
        }
    }
}
