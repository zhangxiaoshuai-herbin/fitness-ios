import AVFoundation
import SwiftUI
import Combine

struct CoachOutput: Equatable, Identifiable {
    let id: String
    let name: String
    let bluetooth: Bool

    init?(kind: AVAudioSession.Port, uid: String, name: String, count: Int) {
        guard count == 1, !uid.isEmpty, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        switch kind {
        case .headphones: bluetooth = false
        case .bluetoothA2DP, .bluetoothLE, .bluetoothHFP: bluetooth = true
        default: return nil
        }
        id = uid
        self.name = name
    }

    static var current: Self? {
        let ports = AVAudioSession.sharedInstance().currentRoute.outputs
        guard let port = ports.first else { return nil }
        return Self(kind: port.portType, uid: port.uid, name: port.portName, count: ports.count)
    }
}

struct VoiceRecording {
    let id: UUID
    let station: GymStation
    let photo: TrainingPhotoLock
    let send: @MainActor @Sendable (UUID, LiveCoachEvent, Double) -> Void
}

@MainActor
final class HeadphoneCoach: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var output: CoachOutput?
    @Published var mode: LiveVoicePolicy.Mode = .full
    @Published var confirmation: CoachOutput?
    @Published private(set) var message: String?
    @Published private(set) var recordingID: UUID?
    private var policy: LiveVoicePolicy?
    private var observers = Set<AnyCancellable>()
    private var synth: AVSpeechSynthesizer?
    private var timeout: Task<Void, Never>?
    private var restore: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?
    var enabled: Bool { output != nil }

    override init() {
        super.init()
        let center = NotificationCenter.default
        center.publisher(for: AVAudioSession.routeChangeNotification)
            .receive(on: DispatchQueue.main).sink { [weak self] note in
                guard let self, let output = self.output else { return }
                let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                if raw == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue ||
                    CoachOutput.current != output {
                    self.disable("耳机连接有变化，语音已关。")
                }
            }.store(in: &observers)
        for name in [AVAudioSession.interruptionNotification, AVAudioSession.mediaServicesWereLostNotification,
                     UIApplication.willResignActiveNotification] {
            center.publisher(for: name).receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.disable() }.store(in: &observers)
        }
    }

    func request() {
        guard let route = CoachOutput.current else { disable("请先连接耳机"); return }
        // A2DP also carries speakers. Treat no Bluetooth route as consent.
        if route.bluetooth { confirmation = route }
        else { enable(route) }
    }

    func enable(_ route: CoachOutput) {
        confirmation = nil
        guard CoachOutput.current == route, UIApplication.shared.applicationState == .active else {
            disable("请重新检查耳机连接"); return
        }
        output = route
        message = "本次拍摄使用「" + route.name + "」"
    }

    func preview() {
        guard recordingID == nil else { return }
        speak("耳机已连接。每次只提醒一件事。")
    }

    func begin(_ station: GymStation?, photo: TrainingPhotoLock?, previous: SideViewCue.Issue?) -> VoiceRecording? {
        stopSpeech()
        guard let station, station.voiceStart != nil, let photo, enabled, recordingID == nil else { return nil }
        guard output == CoachOutput.current else { disable("请重新检查耳机连接"); return nil }
        let id = UUID()
        recordingID = id
        message = "请在镜头里摆好起始姿势"
        policy = LiveVoicePolicy(station: station, mode: mode, previous: previous)
        return VoiceRecording(id: id, station: station, photo: photo) { [weak self] key, event, sampled in
            self?.receive(key, event, sampled)
        }
    }

    private func receive(_ key: UUID, _ event: LiveCoachEvent, _ sampled: Double) {
        guard key == recordingID, enabled else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let cue = policy?.handle(event, sampled: sampled, now: now)
        if policy?.ended == true {
            disable("没能持续确认本人，语音已关。录像继续。")
            return
        }
        if event == .matched { message = mode == .rest ? "已匹配本人，组间再提醒" : "已匹配本人，动作回位后提醒" }
        if let cue { speak(cue) }
    }

    func finish() {
        guard recordingID != nil else { return }
        recordingID = nil
        let cue = policy?.finish()
        policy = nil
        stopSpeech()
        if let cue { speak(cue) }
        else { message = nil }
    }

    func disable(_ text: String? = nil) {
        recordingID = nil
        policy = nil
        output = nil
        confirmation = nil
        stopSpeech()
        message = text
    }

    private func speak(_ text: String) {
        guard let output, synth == nil else { return }
        let session = AVAudioSession.sharedInstance()
        guard output == CoachOutput.current, UIApplication.shared.applicationState == .active,
              let voice = AVSpeechSynthesisVoice(language: "zh-CN") else {
            disable("暂时不能在耳机播报，请看文字提示。"); return
        }
        restore = (session.category, session.mode, session.categoryOptions)
        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers, .duckOthers])
            try session.setActive(true)
        } catch {
            disable("暂时不能使用耳机语音"); return
        }
        guard output == CoachOutput.current else { disable("耳机连接有变化，语音已关。"); return }
        let engine = AVSpeechSynthesizer()
        engine.usesApplicationAudioSession = true
        engine.delegate = self
        let request = AVSpeechUtterance(string: text)
        request.voice = voice
        request.rate = AVSpeechUtteranceDefaultSpeechRate
        synth = engine
        message = text
        engine.speak(request)
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(7)) } catch { return }
            self?.stopSpeech()
        }
    }

    private func stopSpeech() {
        timeout?.cancel()
        timeout = nil
        let engine = synth
        synth = nil
        engine?.delegate = nil
        engine?.stopSpeaking(at: .immediate)
        if let saved = restore {
            restore = nil
            let session = AVAudioSession.sharedInstance()
            try? session.setActive(false, options: [.notifyOthersOnDeactivation])
            try? session.setCategory(saved.0, mode: saved.1, options: saved.2)
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let key = ObjectIdentifier(synthesizer)
        Task { @MainActor [weak self] in
            guard let self, let engine = self.synth, ObjectIdentifier(engine) == key else { return }
            self.stopSpeech()
        }
    }
}

struct HeadphoneCoachControls: View {
    @ObservedObject var coach: HeadphoneCoach
    let busy: Bool
    let hasPhoto: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !busy || coach.enabled {
                HStack {
                    Button {
                        if coach.enabled { coach.disable() }
                        else if hasPhoto { coach.request() }
                        else { coach.disable("请先返回上一页，点「拍照锁定本人」。") }
                    } label: {
                        Label(coach.enabled ? "关闭语音" : "耳机语音教练", systemImage: "headphones")
                            .font(.subheadline.bold()).frame(minHeight: 44)
                    }.accessibilityIdentifier("voice.toggle")
                    Spacer()
                    if coach.enabled && !busy { Button("试听") { coach.preview() }.frame(minHeight: 44) }
                }.foregroundStyle(Ink.accent)
            }
            if coach.enabled && !busy {
                Picker("提醒时机", selection: $coach.mode) {
                    ForEach(LiveVoicePolicy.Mode.allCases, id: \.rawValue) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
            }
            if let text = coach.message {
                Text(text).font(.footnote).foregroundStyle(Ink.muted).accessibilityIdentifier("voice.message")
            }
        }.alert(item: $coach.confirmation) { route in
            Alert(title: Text("这是你戴的耳机吗？"),
                  message: Text("现在连着「\(route.name)」。如果是音箱，请取消。"),
                  primaryButton: .default(Text("是，开启语音")) { coach.enable(route) },
                  secondaryButton: .cancel(Text("取消")))
        }
    }
}
