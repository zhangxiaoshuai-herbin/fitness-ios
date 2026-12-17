import AVFoundation
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

struct ExternalCaptureView: View {
    let source: CaptureSource
    private let initialWorkoutID: UUID?
    private var workoutID: UUID? { initialWorkoutID ?? store.data.workoutDraft?.id }
    @EnvironmentObject private var store: FitnessStore
    @Environment(\.openURL) private var openURL
    @State private var scanning = false
    @State private var browsing = false
    @State private var picking = false
    @State private var invitation: URL?
    private let plan: CapturePlan
    @State private var exercise: ImportedExercise
    @State private var confirmPreset = false
    @State private var processing = false
    @State private var status = ""
    @State private var browserProblem = ""
    @State private var receipt: CaptureReceipt?
    private let done: () -> Void

    init(source: CaptureSource, workoutID: UUID?, plan: CapturePlan, done: @escaping () -> Void) {
        self.done = done
        self.source = source
        initialWorkoutID = workoutID
        self.plan = plan
        _exercise = State(initialValue: plan.suggestion)
    }

    var body: some View {
        Group {
            if !processing, !browsing, !scanning, !picking, let receipt, receipt.reviewing,
               let clip = receipt.recording(in: store.clips) {
                SavedCaptureView(clip: clip, next: { self.receipt?.continueCapturing() }, done: done)
                    .id(clip.id)
            } else {
                importForm
            }
        }
        .navigationBarBackButtonHidden(processing)
        .interactiveDismissDisabled(processing)
        .sheet(isPresented: $scanning, onDismiss: {
            if invitation != nil { openInvitation() }
        }) {
            NavigationStack {
                InvitationScanner { value in
                    if accept(value) { scanning = false }
                } failed: {
                    scanning = false; status = "扫码暂不可用，可粘贴工位链接。"
                }.navigationTitle("对准设备上的二维码")
                    .toolbar { Button("取消") { scanning = false } }
            }
        }
        .alert("工位和当前动作不同", isPresented: $confirmPreset) {
            Button("取消", role: .cancel) { invitation = nil }
            if let fixed = invitation.flatMap(StationInvitation.exercise(in:)) {
                Button("按\(fixed.rawValue)拍摄") { browsing = true }
            }
        } message: {
            Text("目前选择「\(plan.title(for: exercise))」。这个工位有固定的取景模板，继续后会按工位动作保存本段录像。")
        }
        .onChange(of: browsing) { _, open in
            if !open { invitation = nil }
        }
        .navigationDestination(isPresented: $browsing) {
            if let invitation {
                VStack(spacing: 0) {
                    if !browserProblem.isEmpty {
                        Text(browserProblem).font(.footnote).padding(8)
                    }
                    if processing { ProgressView("正在保存本组录像…") }
                    StationBrowser(invitation: exercise.captureURL(invitation)) { url in
                        receive(url, temporary: true)
                    } problem: { browserProblem = $0 }
                    .allowsHitTesting(!processing)
                }.navigationTitle(StationInvitation.exercise(in: invitation).map { $0.rawValue + " · 工位取景" } ?? "工位取景").navigationBarTitleDisplayMode(.inline)
                    .navigationBarBackButtonHidden(true)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        Button("退出工位") { browsing = false }
                            .buttonStyle(ActionButton(prominent: false))
                            .disabled(processing)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(Ink.surface)
                    }
                    .toolbar {
                        ToolbarItem(placement: .primaryAction) {
                            SwiftUI.Menu {
                                Button("改用 Safari 打开") {
                                    browsing = false
                                    openURL(exercise.captureURL(invitation))
                                }
                            } label: { Label("其他打开方式", systemImage: "ellipsis.circle") }
                            .disabled(processing)
                        }
                    }
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.movie], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls): if let url = urls.first { receive(url, temporary: false) }
            case .failure(let error):
                if (error as NSError).code != NSUserCancelledError { status = "文件未能打开，请重新选择。" }
            }
        }
    }

    private var importForm: some View {
        Screen {
            #if DEBUG && targetEnvironment(simulator)
            if let movie = CaptureReceipt.testMovie {
                Button("用当前动作导入样片") {
                    receive(movie, temporary: false)
                }.accessibilityIdentifier("capture.importFixture")
            }
            #endif
            Panel {
                Label(source == .gym ? "器械旁的工位" : "自己的拍摄设备", systemImage: "qrcode.viewfinder").font(.headline)
                Text(source == .gym ? "将手机和器械旁的工位接入同一可互访的 Wi-Fi。" : "支持网页和摄像头的设备可显示连接码。将它与 iPhone 接入同一可互访的 Wi-Fi。")
                Button(source == .gym ? "扫描工位二维码" : "扫描设备二维码") {
                    Task { await startScan() }
                }.buttonStyle(ActionButton())
                HStack {
                    Text("已复制设备链接？").font(.subheadline)
                    Spacer()
                    PasteButton(payloadType: String.self) { values in
                        if let link = values.first, accept(link) { openInvitation() }
                    }
                    .labelStyle(.titleAndIcon)
                    .accessibilityLabel("粘贴设备链接")
                    .accessibilityIdentifier("station.pasteInvitation")
                }
                if source == .owned {
                    DisclosureGroup("设备怎样显示二维码？") {
                        Text("在拍摄设备的浏览器打开设置页，登录试点账号，点「启用这台设备」并允许使用相机。屏幕出现二维码后，用这部 iPhone 扫描。")
                        ShareLink(item: StationInvitation.setupURL) {
                            Label("分享设备设置页", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
            Panel {
                Text("已有录像").font(.headline)
                Text(workoutID == nil ? "录像将存入本机录像库。" : "录像将附到本次训练，完成后可从训练报告回看。")
                    .font(.footnote).foregroundStyle(Ink.muted)
                exercisePicker
                if source == .owned {
                    Text("先在相机配套应用中把片段导出到 iPhone 的「文件」。推荐 MP4 或 MOV。")
                } else {
                    Text("录完点「保存到健身日历」。用 Safari 拍摄时，可先下载，再从「文件」导入。")
                }
                Button("从文件导入录像") { picking = true }.buttonStyle(ActionButton(prominent: false))
            }
            if processing { ProgressView("正在整理静音录像…") }
            if !status.isEmpty { Text(status).font(.footnote).accessibilityLabel(status) }
            if let current = receipt?.recording(in: store.clips) {
                NavigationLink {
                    if current.recordedExerciseName != nil { ClipAnalysisView(clip: current) }
                    else { ClipPlayer(url: store.clipURL(current)) }
                } label: {
                    ChoiceRow(title: current.displayStation, subtitle: store.analysisLabel(for: current), icon: "film")
                }
                ClipWorkoutLink(clip: current)
            }
        }
        .disabled(processing)
        .navigationTitle(source.rawValue)
        .navigationBarTitleDisplayMode(.inline)

    }

    private var exercisePicker: some View {
        Picker("通用工位或导入录像的动作", selection: $exercise) {
            ForEach(ImportedExercise.allCases) { Text(plan.title(for: $0)).tag($0) }
        }
    }

    private func openInvitation() {
        guard let invitation else { return }
        if plan.needsConfirmation(for: StationInvitation.exercise(in: invitation), selected: exercise) {
            confirmPreset = true
        } else {
            browsing = true
        }
    }

    private func accept(_ value: String) -> Bool {
        invitation = StationInvitation.parse(value)
        status = invitation == nil ? "请使用设备上健身日历生成的最新连接码或链接。" : ""
        browserProblem = ""
        return invitation != nil
    }
    @MainActor private func startScan() async {
        guard DataScannerViewController.isSupported else { status = "这台设备不支持相机扫码，可粘贴工位链接。"; return }
        guard await AVCaptureDevice.requestAccess(for: .video), DataScannerViewController.isAvailable else {
            status = "当前无法使用相机扫码，可在设置中允许相机权限，或粘贴工位链接。"
            return
        }
        invitation = nil
        scanning = true
    }
    private func receive(_ input: URL, temporary: Bool) {
        guard !processing else {
            if temporary { try? FileManager.default.removeItem(at: input) }
            return
        }
        processing = true
        status = ""
        receipt = nil
        let destination = workoutID
        let selected = temporary ? (invitation.flatMap { StationInvitation.exercise(in: $0) } ?? exercise) : exercise
        let manual = plan.manualName(for: selected)
        Task { @MainActor in
            let scoped = !temporary && input.startAccessingSecurityScopedResource()
            defer {
                if scoped { input.stopAccessingSecurityScopedResource() }
                if temporary { try? FileManager.default.removeItem(at: input) }
                processing = false
            }
            do {
                let output = try await ExternalRecording.silentMovie(from: input)
                defer { try? FileManager.default.removeItem(at: output) }
                if let clip = await store.saveImportedClip(file: output, station: selected.station, workoutID: destination,
                                                           source: source, manualMovement: manual) {
                    receipt = CaptureReceipt(clip, offerPlayback: true)
                    status = destination == nil ? "录像已存入本机录像库。" : "录像已保存到本次训练。"
                    if temporary { browsing = false; browserProblem = "" }
                } else {
                    status = store.storageError ?? "录像未能保存，请重试。"
                    if temporary { browserProblem = status }
                }
            } catch {
                status = (error as? ExternalRecording.Failure)?.errorDescription ?? "导入失败，请确认文件已下载且能在 iPhone 上播放。"
                if temporary { browserProblem = status + " 原录像仍在当前工位页面。" }
            }
        }
    }
}

private struct InvitationScanner: UIViewControllerRepresentable {
    let picked: (String) -> Void
    let failed: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(picked: picked, failed: failed) }
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])],
                                                recognizesMultipleItems: false, isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        Task { @MainActor in
            do { try scanner.startScanning() } catch { failed() }
        }
        return scanner
    }
    func updateUIViewController(_ uiViewController: DataScannerViewController, context: Context) {}
    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let picked: (String) -> Void
        let failed: () -> Void
        private var finished = false
        init(picked: @escaping (String) -> Void, failed: @escaping () -> Void) {
            self.picked = picked
            self.failed = failed
        }
        func dataScanner(_ scanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in addedItems { select(item, in: scanner) }
        }
        func dataScanner(_ scanner: DataScannerViewController, didTapOn item: RecognizedItem) {
            select(item, in: scanner)
        }
        private func select(_ item: RecognizedItem, in scanner: DataScannerViewController) {
            guard !finished, case .barcode(let barcode) = item, let text = barcode.payloadStringValue,
                  StationInvitation.parse(text) != nil else { return }
            finished = true
            scanner.stopScanning()
            picked(text)
        }
        func dataScanner(_ scanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            if !finished { failed() }
        }
    }
}
