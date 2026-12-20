import Foundation

@MainActor
final class VoiceClient {
    private let local = DictationEngine()
    private var command: VoiceLink.Command?
    private var timer: Timer?
    private var delivered = 0
    private var preview = ""
    private var began = Date()
    private var stopping: Date?
    private var acknowledged = false
    private var onText: ((String, Bool) -> Void)?
    private var onStop: ((String?) -> Void)?
    private var appOnset: Date?
    private var appOnDevice: Bool?
    private(set) var engineName = ""

    /// For acceptance metrics.
    var speechOnset: Date? { command != nil || engineName == "app" ? appOnset : local.speechOnset }
    var onDevice: Bool? { engineName == "app" ? appOnDevice : local.onDevice }

    func start(options: DictationEngine.Options, onText: @escaping (String, Bool) -> Void,
               onStop: @escaping (String?) -> Void) throws {
        // In-keyboard engine first (needs Full Access plus mic and speech permission
        // granted in the app). Use the app only when it is already holding the mic,
        // so the two never compete for it.
        guard VoiceLink.ready else {
            do {
                try local.start(options: options, onText: onText) { [weak self] reason in
                    self?.local.releaseAudio()
                    onStop(reason)
                }
                engineName = "keyboard"
                VoiceLink.trace("engine: in-keyboard")
            } catch {
                VoiceLink.trace("in-keyboard engine failed: \(error)")
                throw DictationError("Open Vibe Coder and enable the mic.")
            }
            return
        }
        engineName = "app"
        appOnset = nil
        appOnDevice = nil
        VoiceLink.trace("engine: app session")
        let cmd = VoiceLink.Command(vocabulary: options.vocabulary, punctuation: options.addsPunctuation)
        try VoiceLink.write(cmd, "command")
        command = cmd
        self.onText = onText
        self.onStop = onStop
        delivered = 0
        preview = ""
        began = Date()
        stopping = nil
        acknowledged = false
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                self.tick()
            }
        }
    }

    func stop() {
        guard command != nil else { local.stop(); local.releaseAudio(); return }
        if stopping == nil { stopping = Date() }
        send()
    }

    private func send() {
        guard var cmd = command else { return }
        cmd.stop = stopping != nil && acknowledged
        cmd.date = Date()
        command = cmd
        do { try VoiceLink.write(cmd, "command") }
        catch { finish("Connection lost. Check Vibe Coder.") }
    }

    private func tick() {
        guard let command else { return }
        if let result: VoiceLink.Transcript = VoiceLink.read("result"), result.id == command.id {
            acknowledged = true
            if appOnset == nil { appOnset = result.onset }
            if let d = result.onDevice { appOnDevice = d }
            for text in result.finals.dropFirst(delivered) {
                delivered += 1
                preview = ""
                onText?(text, true)
            }
            if result.partial != preview {
                preview = result.partial
                if !preview.isEmpty { onText?(preview, false) }
            }
            if result.done { finish(result.error); return }
        }
        if (!acknowledged && began.timeIntervalSinceNow < -2) ||
            (stopping?.timeIntervalSinceNow ?? 0) < -3 || !VoiceLink.ready {
            finish("Check your draft in Vibe Coder.")
        } else if command.date.timeIntervalSinceNow < -0.6 || (acknowledged && stopping != nil && !command.stop) {
            send()
        }
    }

    private func finish(_ error: String?) {
        timer?.invalidate()
        if let saved: VoiceLink.Command = VoiceLink.read("command"), saved.id == command?.id {
            VoiceLink.clear("command")
        }
        if let saved: VoiceLink.Transcript = VoiceLink.read("result"), saved.id == command?.id && saved.done {
            VoiceLink.clear("result")
        }
        command = nil
        onText = nil
        let callback = onStop
        onStop = nil
        callback?(error)
    }
}
