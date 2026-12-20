import AVFoundation
import Speech

@MainActor
final class DictationEngine {
    struct Options {
        var vocabulary: [String]
        var addsPunctuation: Bool
    }
    private let audio = AVAudioEngine()
    private let box = RequestBox()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    /// When speech started after the last start(): first buffer louder than about -44 dBFS.
    var speechOnset: Date? { box.onset }
    /// Recognition runs on this phone (works offline) when true.
    var onDevice: Bool { recognizer?.supportsOnDeviceRecognition == true }
    private var task: SFSpeechRecognitionTask?
    private var options = Options(vocabulary: [], addsPunctuation: true)
    private var onText: ((String, Bool) -> Void)?
    private var onStop: ((String?) -> Void)?
    private var observers: [NSObjectProtocol] = []
    private var pause, idle, deadline, limit: Timer?
    private var partial = ""
    private var reason: String?
    private var listening = false
    private var prepared = false
    var onInterruption: (() -> Void)?

    func prepare() throws {
        guard !prepared else { return }
        guard AVAudioApplication.shared.recordPermission == .granted,
              SFSpeechRecognizer.authorizationStatus() == .authorized else {
            throw DictationError("Allow microphone and speech in Vibe Coder.")
        }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .measurement,
                                options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP])
        try session.setActive(true)
        prepared = true
        let input = audio.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            releaseAudio()
            throw DictationError("Microphone unavailable.")
        }
        // Runs on the realtime audio thread, never the main actor. @Sendable keeps
        // Swift 6 from inserting a main-actor check that traps on the first buffer.
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { @Sendable [box] buffer, _ in
            box.append(buffer)
        }
        do { try audio.start() } catch { releaseAudio(); throw error }
        for name in [AVAudioSession.interruptionNotification, AVAudioSession.routeChangeNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: session, queue: .main) { [weak self] note in
                let info = note.userInfo
                guard info?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue ||
                    info?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
                MainActor.assumeIsolated {
                    self?.stop(reason: "Audio interrupted. Check your transcript.")
                    self?.releaseAudio()
                    self?.onInterruption?()
                }
            })
        }
    }

    func releaseAudio() {
        guard prepared else { return }
        prepared = false
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
        audio.stop()
        audio.inputNode.removeTap(onBus: 0)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func start(options: Options, onText: @escaping (String, Bool) -> Void,
               onStop: @escaping (String?) -> Void) throws {
        guard task == nil, recognizer?.isAvailable == true else {
            throw DictationError("Speech recognition unavailable.")
        }
        self.options = options
        self.onText = onText
        self.onStop = onStop
        reason = nil
        box.watchOnset()
        listening = true
        do { try prepare() } catch {
            listening = false
            cleanSegment()
            self.onText = nil
            self.onStop = nil
            throw error
        }
        startSegment()
        armIdle()
    }

    func stop(reason: String? = nil) {
        guard listening else { return }
        listening = false
        self.reason = reason
        idle?.invalidate()
        closeSegment()
    }

    private func startSegment() {
        let request = box.takeNext() ?? SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = options.addsPunctuation
        request.contextualStrings = Array(options.vocabulary.prefix(100))
        request.taskHint = .dictation
        request.requiresOnDeviceRecognition = recognizer?.supportsOnDeviceRecognition == true
        partial = ""
        box.set(request)
        let requestID = ObjectIdentifier(request)
        // Results arrive on the recognizer's queue; hop to the main actor below.
        task = recognizer?.recognitionTask(with: request) { @Sendable [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let final = result?.isFinal == true
            DispatchQueue.main.async {
                guard let self, self.box.current.map(ObjectIdentifier.init) == requestID else { return }
                if let text, !text.isEmpty {
                    self.partial = text
                    if !final {
                        self.onText?(text, false)
                        if self.listening && self.deadline == nil {
                            self.armIdle()
                            self.pause?.invalidate()
                            self.pause = self.after(1.4) { $0.closeSegment() }
                        }
                    }
                }
                if final || error != nil { self.finish(final ? nil : error?.localizedDescription) }
            }
        }
        limit = after(48) { $0.closeSegment() }
    }

    private func after(_ seconds: Double, _ action: @escaping @MainActor (DictationEngine) -> Void) -> Timer {
        Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        }
    }
    private func armIdle() {
        idle?.invalidate()
        idle = after(25) { $0.stop(reason: "Stopped after silence.") }
    }
    private func closeSegment() {
        guard deadline == nil else { return }
        pause?.invalidate()
        limit?.invalidate()
        box.end(bufferNext: listening)
        deadline = after(1.6) { $0.finish("Final result delayed. Review the draft.") }
    }
    private func cleanSegment() {
        [pause, limit, deadline].forEach { $0?.invalidate() }
        deadline = nil
        box.clear(keepBuffered: listening)
        task?.cancel()
        task = nil
    }
    private func finish(_ error: String?) {
        if error != nil { listening = false }
        cleanSegment()
        if !partial.isEmpty && error == nil { onText?(partial, true) }
        if listening { startSegment(); return }
        idle?.invalidate()
        let callback = onStop
        onStop = nil
        onText = nil
        callback?(reason ?? error)
    }
}

struct DictationError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

// Queue the next request's audio while the previous recognizer drains.
private final class RequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var current: SFSpeechAudioBufferRecognitionRequest?
    private var next: SFSpeechAudioBufferRecognitionRequest?
    private var ended = false
    func set(_ request: SFSpeechAudioBufferRecognitionRequest) {
        lock.lock(); defer { lock.unlock() }
        current = request
        next = nil
        ended = false
    }
    private var watching = false
    private(set) var onset: Date?

    func watchOnset() {
        lock.lock(); defer { lock.unlock() }
        watching = true
        onset = nil
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        let target = ended ? next : current
        target?.append(buffer)
        if watching, target != nil, let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 {
            var sum: Float = 0
            for i in 0..<Int(buffer.frameLength) { sum += samples[i] * samples[i] }
            if (sum / Float(buffer.frameLength)).squareRoot() > 0.006 {   // about -44 dBFS: quiet speech, above room noise
                onset = Date()
                watching = false
            }
        }
    }
    func end(bufferNext: Bool) {
        lock.lock(); defer { lock.unlock() }
        ended = true
        if bufferNext { next = SFSpeechAudioBufferRecognitionRequest() }
        current?.endAudio()
    }
    func clear(keepBuffered: Bool) {
        lock.lock(); defer { lock.unlock() }
        current = nil
        if !keepBuffered { next = nil }
    }
    func takeNext() -> SFSpeechAudioBufferRecognitionRequest? {
        lock.lock(); defer { lock.unlock() }
        return next
    }
}
