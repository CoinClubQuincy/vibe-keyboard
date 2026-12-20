import SwiftUI
import AVFoundation
import Speech

@main
struct VibeCoderKeyboardApp: App {
    init() {
        #if DEBUG
        // Debug: `-add-words "Term one,Term two"` imports words without typing them.
        if let i = CommandLine.arguments.firstIndex(of: "-add-words"), i + 1 < CommandLine.arguments.count {
            CommandLine.arguments[i + 1].split(separator: ",").forEach { Vocabulary.teach(String($0)) }
            VoiceLink.trace("imported words: \(Vocabulary.learned.count) in your list")
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if let i = CommandLine.arguments.firstIndex(of: "-gallery") {
                GalleryView(state: CommandLine.arguments.dropFirst(i + 1).first ?? "main")
            } else {
                SetupView()
            }
            #else
            SetupView()
            #endif
        }
    }
}

/// The container app exists for two reasons: keyboards cannot show iOS permission
/// prompts, and people need one place that explains how to turn the keyboard on.
struct SetupView: View {
    @StateObject private var session = VoiceSession()
    @State private var mic = AVAudioApplication.shared.recordPermission
    @State private var speech = SFSpeechRecognizer.authorizationStatus()
    @State private var testText = ""
    @Environment(\.scenePhase) private var phase

    var body: some View {
        NavigationStack {
            List {
                Section("1 · Turn the keyboard on") {
                    Text("Settings › General › Keyboard › Keyboards › Add New Keyboard › Vibe Coder. Then tap Vibe Coder and turn on Allow Full Access (needed for the microphone and clipboard).")
                        .font(.callout)
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                }
                Section("2 · Allow dictation") {
                    row("Microphone", ok: mic == .granted)
                    row("Speech recognition", ok: speech == .authorized)
                    Button("Allow microphone and speech") { requestPermissions() }
                        .disabled(mic == .granted && speech == .authorized)
                }
                Section("3 · Backup microphone (optional)") {
                    Toggle("Keep mic on", isOn: $session.keepOn)
                    Button(session.ready ? "Turn microphone off"
                               : (session.keepOn ? "Turn microphone on" : "Turn on for 10 minutes"),
                           systemImage: session.ready ? "stop.circle.fill" : "mic.fill") {
                        if session.ready { session.turnOff() } else { session.enable() }
                    }
                    .disabled(mic != .granted || speech != .authorized)
                    if !session.message.isEmpty { Text(session.message) }
                    Text("Normally the keyboard records by itself and you never need this. It's a backup for when the keyboard can't use the mic. While on, iOS shows the orange mic dot. Audio is discarded as it arrives and nothing is saved. Only while you're dictating does audio go to speech recognition.")
                        .font(.footnote)
                    if !session.transcript.isEmpty {
                        Text(session.transcript).textSelection(.enabled)
                        Button("Copy last transcript") { UIPasteboard.general.string = session.transcript }
                    }
                }
                WordsSection()
                Section("4 · Try it") {
                    Text("Tap below, choose Vibe Coder with the globe and tap Dictate. No background session needed here.")
                        .font(.callout)
                    TextField("Dictate here", text: $testText, axis: .vertical)
                        .lineLimit(4...10)
                }
                #if DEBUG
                AcceptanceSection()
                #endif
                Section("Privacy") {
                    Text("Vibe does not save audio. Apple Speech runs on device when supported and may otherwise send audio to Apple. The latest draft and vocabulary are shared locally with the keyboard. Clipboard history stays on this phone.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Vibe Coder Keyboard")
            .navigationBarTitleDisplayMode(.inline)
            .tint(.purple)
        }
        // Opened by the keyboard's Dictate: turn the mic on, then the person swipes back.
        .onOpenURL { url in
            guard url.scheme == "vibecoder" else { return }
            let host = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "return" })?.value
            VoiceLink.trace("opened by keyboard: \(url.host ?? "") return=\(host ?? "unknown")")
            refresh()
            if url.host == "setup" {
                // Settings › Vibe Coder Keyboard › Keyboards › Allow Full Access.
                if let settings = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(settings) }
                return
            }
            guard mic == .granted && speech == .authorized else {
                requestPermissions { if mic == .granted && speech == .authorized { startAndReturn(to: host) } }
                return
            }
            startAndReturn(to: host)
        }
        .onChange(of: phase, initial: true) { _, newPhase in
            refresh()
            session.setForeground(newPhase == .active)
        }
    }

    private func row(_ title: String, ok: Bool) -> some View {
        HStack {
            Text(title)
            Spacer()
            Image(systemName: ok ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(ok ? .green : .secondary)
                .accessibilityLabel(ok ? "Allowed" : "Not allowed yet")
        }
    }

    private func refresh() {
        mic = AVAudioApplication.shared.recordPermission
        speech = SFSpeechRecognizer.authorizationStatus()
        #if DEBUG
        try? VoiceLink.write(["mic": mic == .granted, "speech": speech == .authorized], "permissions")
        #endif
    }

    private func requestPermissions(then done: (() -> Void)? = nil) {
        AVAudioApplication.requestRecordPermission { _ in
            SFSpeechRecognizer.requestAuthorization { _ in
                DispatchQueue.main.async { refresh(); done?() }
            }
        }
    }

    /// Turn the mic on for the keyboard, then go back to the app the person was typing in.
    private func startAndReturn(to host: String?) {
        if !session.ready { session.enable() }
        guard session.ready else { return }
        if let host, HostReturn.open(host) {
            VoiceLink.trace("returned to \(host)")
        } else {
            session.message = "Mic on. Tap ◀ at the top left to go back and start talking."
        }
    }
}

/// Reopens the app the keyboard was used in. Uses a private system API, as
/// KeyboardKit's host plugin does; fine for a personally signed build.
enum HostReturn {
    static func open(_ bundleID: String) -> Bool {
        guard let type = NSClassFromString("LSApplicationWorkspace") as? NSObject.Type,
              type.responds(to: NSSelectorFromString("defaultWorkspace")),
              let workspace = type.perform(NSSelectorFromString("defaultWorkspace"))?.takeUnretainedValue() as? NSObject
        else { return false }
        let open = NSSelectorFromString("openApplicationWithBundleID:")
        guard workspace.responds(to: open), let imp = workspace.method(for: open) else { return false }
        typealias Open = @convention(c) (AnyObject, Selector, NSString) -> Bool
        return unsafeBitCast(imp, to: Open.self)(workspace, open, bundleID as NSString)
    }
}

#if DEBUG
/// Debug builds: summary of measured dictation sessions against the release targets.
struct AcceptanceSection: View {
    @State private var rows: [[String: Any]] = []

    var body: some View {
        Section {
            if rows.isEmpty {
                Text("No sessions yet. Dictate in any app, then come back.").font(.callout).foregroundStyle(.secondary)
            } else {
                metric("Sessions", "\(rows.count)", ok: nil)
                latency("First words after you start speaking", key: "firstPartialFromOnsetMs", target: 300)
                latency("Final text after Stop", key: "finalAfterStopMs", target: 2000)
                integrity()
                onDevice()
            }
            HStack {
                Button("Refresh") { rows = VoiceLink.readMetrics() }
                Spacer()
                Button("Clear", role: .destructive) { VoiceLink.clearMetrics(); rows = [] }
            }
        } header: {
            Text("Acceptance (debug build)")
        } footer: {
            Text("Measured on this phone. No transcript text is stored. Targets: first words \u{2264}300 ms, final \u{2264}2 s, no dropped text.")
        }
        .onAppear { rows = VoiceLink.readMetrics() }
    }

    private func values(_ key: String) -> [Int] { rows.compactMap { $0[key] as? Int }.sorted() }

    private func percentile(_ v: [Int], _ p: Double) -> Int {
        v[min(v.count - 1, Int((Double(v.count - 1) * p).rounded()))]
    }

    @ViewBuilder private func latency(_ title: String, key: String, target: Int) -> some View {
        let v = values(key)
        if v.isEmpty {
            metric(title, "not measured", ok: nil)
        } else {
            let median = percentile(v, 0.5), p95 = percentile(v, 0.95)
            metric(title, "median \(median) ms · p95 \(p95) ms · n=\(v.count)", ok: p95 <= target)
        }
    }

    @ViewBuilder private func integrity() -> some View {
        let finals = rows.reduce(0) { $0 + ($1["finals"] as? Int ?? 0) }
        let inserted = rows.reduce(0) { $0 + ($1["inserted"] as? Int ?? 0) }
        let dropped = rows.reduce(0) { $0 + ($1["dropped"] as? Int ?? 0) }
        metric("Phrases inserted", "\(inserted) of \(finals) recognized · \(dropped) dropped",
               ok: dropped == 0 && inserted >= finals)
    }

    @ViewBuilder private func onDevice() -> some View {
        let flags = rows.compactMap { $0["onDevice"] as? Bool }
        let on = flags.filter { $0 }.count
        metric("On-device recognition (works offline)", flags.isEmpty ? "unknown" : "\(on) of \(flags.count) sessions",
               ok: flags.isEmpty ? nil : on == flags.count)
    }

    private func metric(_ title: String, _ value: String, ok: Bool?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            if let ok {
                Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .foregroundStyle(ok ? .green : .red)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(value).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
    }
}
#endif

/// Names and terms dictation should recognize. Stored only on this phone.
struct WordsSection: View {
    @State private var words = Vocabulary.learned
    @State private var draft = ""

    var body: some View {
        Section {
            HStack {
                TextField("Add a name or term", text: $draft)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit(add)
                Button("Add", action: add).disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            ForEach(words, id: \.self) { Text($0) }
                .onDelete { offsets in
                    offsets.map { words[$0] }.forEach(Vocabulary.forget)
                    words = Vocabulary.learned
                }
        } header: {
            Text("Your words")
        } footer: {
            Text("Dictation favors these spellings. You can also select a word while typing and tap Teach in Nav. Stored only on this phone.")
        }
        .onAppear { words = Vocabulary.learned }
    }

    private func add() {
        Vocabulary.teach(draft)
        draft = ""
        words = Vocabulary.learned
    }
}
