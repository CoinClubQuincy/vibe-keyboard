import Foundation

// The fake audio engine fails if the keyboard bypasses the ready host.
struct DictationError: Error { init(_ message: String) {} }
@MainActor final class DictationEngine {
    struct Options { let vocabulary: [String]; let addsPunctuation: Bool }
    var onInterruption: (() -> Void)?
    var speechOnset: Date? = nil
    var onDevice = true
    static var starts = 0
    static var prepared = false
    private var finish: ((String?) -> Void)?
    func prepare() throws { Self.prepared = true }
    func start(options: Options, onText: @escaping (String, Bool) -> Void,
               onStop: @escaping (String?) -> Void) throws {
        Self.starts += 1
        try prepare()
        finish = onStop
        onText("test speech", true)
    }
    func releaseAudio() { Self.prepared = false }
    func stop(reason: String? = nil) {
        let callback = finish
        finish = nil
        callback?(reason)
    }
}

@main struct VoiceTests {
    @MainActor static func main() throws {
        let client = VoiceClient()
        var events = [String]()
        try VoiceLink.write(Date(), "ready")
        try client.start(options: .init(vocabulary: ["Codex"], addsPunctuation: false),
                         onText: { events.append(($1 ? "final " : "preview ") + $0) },
                         onStop: { events.append($0 ?? "finished") })
        let cmd: VoiceLink.Command = VoiceLink.read("command")!
        precondition(cmd.vocabulary == ["Codex"] && !cmd.punctuation)
        func poll() { try! VoiceLink.write(Date(), "ready"); RunLoop.main.run(until: Date().addingTimeInterval(0.17)) }
        try VoiceLink.write(VoiceLink.Transcript(id: UUID(), finals: ["stale"]), "result")
        poll()
        precondition(events.isEmpty)
        var result = VoiceLink.Transcript(id: cmd.id, partial: "first")
        try VoiceLink.write(result, "result")
        poll()
        result.finals = ["first phrase", "second phrase"]
        result.partial = "third"
        try VoiceLink.write(result, "result")
        poll()
        client.stop()
        let stop: VoiceLink.Command = VoiceLink.read("command")!
        precondition(stop.id == cmd.id && stop.stop)
        result.finals.append("third phrase")
        result.partial = ""
        result.done = true
        try VoiceLink.write(result, "result")
        poll()
        precondition(events == ["preview first", "final first phrase", "final second phrase",
                                "preview third", "final third phrase", "finished"], String(describing: events))
        precondition(DictationEngine.starts == 0)
        print("PASS stale session, repeated polls, batched segments, stop and late final")
        VoiceLink.clear("ready")
        let session = VoiceSession()
        session.setForeground(true)
        precondition(VoiceLink.ready && !DictationEngine.prepared)
        events = []
        try client.start(options: .init(vocabulary: [], addsPunctuation: true),
                         onText: { text, _ in events.append(text) },
                         onStop: { events.append($0 ?? "stopped") })
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        precondition(session.transcript == "test speech" && DictationEngine.starts == 1)
        client.stop()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        precondition(events == ["test speech", "stopped"] && !DictationEngine.prepared)
        session.setForeground(false)
        precondition(!VoiceLink.ready)
        print("PASS foreground capture on demand and mic release")
    }
}
