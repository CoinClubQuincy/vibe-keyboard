import Foundation

enum VoiceLink {
    struct Command: Codable {
        var id = UUID()
        var date = Date()
        var stop = false
        let vocabulary: [String]
        let punctuation: Bool
    }
    struct Transcript: Codable {
        let id: UUID
        var finals: [String] = []
        var partial = ""
        var done = false
        var error: String?
        var onset: Date? = nil
        var onDevice: Bool? = nil
    }
    private static func url(_ name: String) -> URL? {
        AppGroup.container?.appendingPathComponent(name)
    }
    static func read<T: Decodable>(_ name: String) -> T? {
        guard let file = url(name), let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
    static func write<T: Encodable>(_ value: T, _ name: String) throws {
        guard let file = url(name) else { throw CocoaError(.fileWriteNoPermission) }
        try JSONEncoder().encode(value).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    static func clear(_ name: String) {
        if let file = url(name) { try? FileManager.default.removeItem(at: file) }
    }
    /// Diagnostic trace both sides append to (no transcript text).
    #if DEBUG
    // ISO8601DateFormatter is thread-safe.
    nonisolated(unsafe) private static let stampFormat = ISO8601DateFormatter()
    #endif

    /// Debug builds only; release builds compile this to nothing.
    @inline(__always)
    static func trace(_ line: @autoclosure () -> String, file: String = #fileID) {
        #if DEBUG
        writeTrace(line(), file: file)
        #endif
    }

    #if DEBUG
    private static func writeTrace(_ line: String, file: String) {
        let stamp = stampFormat.string(from: Date())
        let entry = "\(stamp) [\(file.split(separator: "/").last ?? "")] \(line)\n"
        print(entry, terminator: "")
        guard let url = url("trace.log"), let data = entry.data(using: .utf8) else {
            print("TRACE: no app group container")
            return
        }
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile(); handle.write(data); try? handle.close()
        } else {
            do { try data.write(to: url) } catch { print("TRACE write failed: \(error)") }
        }
    }
    #endif

    #if DEBUG
    /// Acceptance metrics, one JSON object per dictation session. No transcript text.
    static func appendMetrics(_ line: [String: Any]) {
        guard let url = url("metrics.jsonl"),
              var data = try? JSONSerialization.data(withJSONObject: line, options: [.sortedKeys]) else { return }
        data.append(0x0A)
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile(); handle.write(data); try? handle.close()
        } else {
            try? data.write(to: url)
        }
    }

    static func readMetrics() -> [[String: Any]] {
        guard let url = url("metrics.jsonl"), let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").compactMap {
            (try? JSONSerialization.jsonObject(with: Data($0.utf8))) as? [String: Any]
        }
    }

    static func clearMetrics() { clear("metrics.jsonl") }
    #endif

    static var ready: Bool {
        guard let date: Date = read("ready") else { return false }
        return abs(date.timeIntervalSinceNow) < 2
    }
}
