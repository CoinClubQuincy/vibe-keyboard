import SwiftUI
import Combine
#if os(iOS)
import AVFoundation
#endif

@MainActor
final class VoiceSession: ObservableObject {
    @Published var ready = false
    @Published var message = ""
    @Published var transcript = ""
    private let engine = DictationEngine()
    private var timer: Timer?
    private var expires = Date()
    private var heartbeat = Date.distantPast
    private var result: VoiceLink.Transcript?
    private var lastID: UUID?
    private var lastCommand = Date.distantPast

    private var foreground = false
    private var recovery: [NSObjectProtocol] = []

    /// Keep the mic until turned off, instead of for 10 minutes.
    @Published var keepOn = UserDefaults.standard.object(forKey: "keepMicOn") as? Bool ?? false {
        didSet {
            UserDefaults.standard.set(keepOn, forKey: "keepMicOn")
            if ready {
                expires = keepOn ? .distantFuture : Date().addingTimeInterval(600)
                message = keepOn ? "Mic on until you turn it off." : "Mic on for 10 minutes."
            }
        }
    }

    /// The person wants the mic on. Survives interruptions and app relaunches;
    /// cleared only by turning it off or by the 10-minute timer.
    private var wanted: Bool {
        get { UserDefaults.standard.bool(forKey: "micWanted") }
        set { UserDefaults.standard.set(newValue, forKey: "micWanted") }
    }

    init() {
        #if os(iOS)
        // A call, Siri or another recording app takes the mic. Take it back after.
        let center = NotificationCenter.default
        let audio = AVAudioSession.sharedInstance()
        recovery.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: audio, queue: .main) { [weak self] note in
            guard note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.ended.rawValue else { return }
            MainActor.assumeIsolated { self?.recover() }
        })
        for name in [AVAudioSession.routeChangeNotification, AVAudioSession.mediaServicesWereResetNotification] {
            recovery.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.recover() }
            })
        }
        #endif
    }

    private var recovering = false

    private func recover(attempt: Int = 0) {
        guard wanted, keepOn, !ready, attempt > 0 || !recovering else { return }
        recovering = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(attempt + 1) * 0.6) { [weak self] in
            guard let self else { return }
            guard self.wanted, self.keepOn, !self.ready else { self.recovering = false; return }
            self.enable()
            if !self.ready && attempt < 4 { self.recover(attempt: attempt + 1) } else { self.recovering = false }
        }
    }

    // Advertise availability without opening the microphone. The keyboard
    // can request capture while this app is visible, even with standby off.
    func setForeground(_ active: Bool) {
        foreground = active
        VoiceLink.trace("foreground=\(active) wanted=\(wanted) keepOn=\(keepOn) ready=\(ready)")
        // Relaunched by iOS or after a restart: turn the mic back on if it was on.
        if active && wanted && keepOn && !ready { enable() }
        if active || ready {
            listenForCommands()
        } else {
            disable()
        }
    }

    private func listenForCommands() {
        guard timer == nil else { return }
        lastID = (VoiceLink.read("command") as VoiceLink.Command?)?.id
        heartbeat = Date.distantPast
        tick()
        guard foreground || ready else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.06, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func enable() {
        do {
            VoiceLink.clear("result")
            try engine.prepare()
            engine.onInterruption = { [weak self] in self?.disable() }
            try VoiceLink.write(Date(), "ready")
            expires = keepOn ? .distantFuture : Date().addingTimeInterval(600)
            ready = true
            wanted = true
            VoiceLink.trace("mic enabled")
            message = keepOn ? "Mic on until you turn it off. Switch to your keyboard."
                : "Mic on for 10 minutes. Switch to your keyboard."
            listenForCommands()
        } catch {
            VoiceLink.trace("enable failed: \(error)")
            disable()
            message = error.localizedDescription
        }
    }

    /// The person turned it off.
    func turnOff() {
        wanted = false
        disable()
    }

    func disable() {
        if !foreground {
            timer?.invalidate()
            timer = nil
            VoiceLink.clear("ready")
        }
        ready = false
        engine.stop()
        engine.releaseAudio()
        VoiceLink.clear("command")
        message = "Microphone off"
    }

    #if DEBUG
    private var traceOffset: UInt64 = 0
    /// Echo the keyboard's trace lines to this app's console for debugging.
    private func echoKeyboardTrace() {
        guard let url = AppGroup.container?.appendingPathComponent("trace.log"),
              let handle = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? handle.close() }
        let end = handle.seekToEndOfFile()
        if traceOffset > end { traceOffset = 0 }
        handle.seek(toFileOffset: traceOffset)
        let data = handle.readDataToEndOfFile()
        traceOffset = end
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n")
        where !line.contains("[VoiceSession.swift]") && !line.contains("[VibeCoderKeyboardApp.swift]") {
            print("KB> \(line)")
        }
    }
    #endif

    private func tick() {
        #if DEBUG
        echoKeyboardTrace()
        #endif
        if heartbeat.timeIntervalSinceNow < -0.5 {
            heartbeat = Date()
            do { try VoiceLink.write(heartbeat, "ready") }
            catch { VoiceLink.trace("heartbeat write failed: \(error)"); disable(); message = "Keyboard connection unavailable."; return }
        }
        if ready && result?.done != false && Date() >= expires { turnOff(); return }
        if result?.done == false && lastCommand.timeIntervalSinceNow < -3 {
            engine.stop(reason: "Keyboard disconnected.")
        }
        guard let cmd: VoiceLink.Command = VoiceLink.read("command"),
              abs(cmd.date.timeIntervalSinceNow) < 2 else { return }
        if cmd.id == lastID {
            lastCommand = cmd.date
            if cmd.stop { engine.stop() }
            return
        }
        guard result?.done != false, !cmd.stop else { return }
        lastCommand = cmd.date
        lastID = cmd.id
        VoiceLink.trace("command received")
        result = VoiceLink.Transcript(id: cmd.id)
        message = "Transcribing…"
        publish()
        do {
            try engine.start(options: .init(vocabulary: cmd.vocabulary, addsPunctuation: cmd.punctuation),
                onText: { [weak self] text, final in
                    guard let self else { return }
                    if self.result?.onset == nil { self.result?.onset = self.engine.speechOnset }
                    self.result?.onDevice = self.engine.onDevice
                    if final { self.result?.finals.append(text) }
                    self.result?.partial = final ? "" : text
                    self.publish()
                }, onStop: { [weak self] reason in self?.finish(reason) })
        } catch { VoiceLink.trace("engine start failed: \(error)"); finish(error.localizedDescription) }
    }

    private func finish(_ error: String?) {
        if !ready { engine.releaseAudio() }
        result?.done = true
        result?.error = error
        message = error ?? (ready ? "Mic ready" : "Microphone off")
        publish()
        let id = lastID
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) {
            if let saved: VoiceLink.Transcript = VoiceLink.read("result"), saved.id == id {
                VoiceLink.clear("result")
            }
        }
    }

    private func publish() {
        guard let result else { return }
        transcript = (result.finals + [result.partial]).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        do { try VoiceLink.write(result, "result") }
        catch { disable(); message = "Cannot share text. Copy your draft here." }
    }
}
