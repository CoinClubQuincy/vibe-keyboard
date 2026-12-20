import UIKit
import Combine

enum Panel: Equatable { case none, clipboard, edit, nav, keys, emoji }

@MainActor
final class KeyboardModel: ObservableObject {
    weak var controller: UIInputViewController?

    @Published var panel: Panel = .none { didSet { onHeightChange?(preferredHeight) } }
    @Published var style: OutputStyle {
        didSet { UserDefaults.standard.set(style.rawValue, forKey: "style") }
    }
    @Published var status = "Tap Dictate to talk. Hold it for push-to-talk."
    @Published var isListening = false
    @Published var ctrlArmed = false
    @Published var shifted = false
    @Published var symbols = false
    @Published var clips: [Clip] = []

    var onHeightChange: ((CGFloat) -> Void)?

    private let dictation = VoiceClient()
    private var lastAnchor: InsertionAnchor?
    private var preview = ""
    /// Live words shown in the text field as marked text until they are final.
    private var marked = ""

    #if DEBUG
    /// One dictation session's acceptance numbers. No transcript text.
    private struct SessionMetrics {
        let tap = Date()
        var firstPartial: Date?
        var stop: Date?
        var lastCommit: Date?
        var finals = 0
        var inserted = 0
        var dropped = 0
    }
    private var metrics: SessionMetrics?

    private func recordSession(reason: String?) {
        guard let m = metrics else { return }
        metrics = nil
        func ms(_ a: Date?, _ b: Date?) -> Any {
            guard let a, let b, b >= a else { return NSNull() }
            return Int(b.timeIntervalSince(a) * 1000)
        }
        let onset = dictation.speechOnset
        VoiceLink.trace("session engine=\(dictation.engineName) onDevice=\(dictation.onDevice.map(String.init) ?? "?") firstWordsMs=\(ms(onset, m.firstPartial)) fromTapMs=\(ms(m.tap, m.firstPartial)) finalAfterStopMs=\(ms(m.stop, m.lastCommit)) finals=\(m.finals) inserted=\(m.inserted) dropped=\(m.dropped) end=\(reason ?? "stopped")")
        VoiceLink.appendMetrics([
            "date": ISO8601DateFormatter().string(from: m.tap),
            "engine": dictation.engineName,
            "onDevice": dictation.onDevice.map { $0 as Any } ?? NSNull(),
            "style": style.rawValue,
            "firstPartialFromOnsetMs": ms(onset, m.firstPartial),
            "firstPartialFromTapMs": ms(m.tap, m.firstPartial),
            "finalAfterStopMs": ms(m.stop, m.lastCommit),
            "durationMs": ms(m.tap, Date()),
            "finals": m.finals,
            "inserted": m.inserted,
            "dropped": m.dropped,
            "endReason": reason ?? "stopped",
        ])
    }
    #endif
    @Published var finishing = false
    private let clipStore = ClipStore()
    private var lastPasteboardChange = -1
    private var lastCommitted: String?
    private var segmentPrefix = ""
    private var segmentAtSentenceStart = true

    init(controller: UIInputViewController) {
        self.controller = controller
        style = OutputStyle(rawValue: UserDefaults.standard.string(forKey: "style") ?? "") ?? .natural
        clips = clipStore.items
    }

    // MARK: Foldable posture

    @Published private(set) var posture: Posture = .folded
    @Published private(set) var width: CGFloat = 0
    private var hingePosture: Posture?
    private(set) var hingeReported = false

    var isSplit: Bool { Posture.isSplit(posture, width: width) }
    var isWide: Bool { posture == .unfolded && isSplit && width >= 720 }

    func hingeChanged(_ p: Posture?) {
        hingeReported = hingeReported || p != nil
        hingePosture = p
        recomputePosture()
    }

    func widthChanged(_ w: CGFloat) {
        guard abs(w - width) > 1 else { return }
        width = w
        recomputePosture()
    }

    private func recomputePosture() {
        let p = Posture.resolve(hinge: hingePosture, width: width)
        if p != posture {
            posture = p
            onHeightChange?(preferredHeight)
        }
    }

    var preferredHeight: CGFloat {
        let base: CGFloat = 104
        switch panel {
        case .none: return base
        case .clipboard: return base + (isWide ? 124 : 96)
        case .edit: return base + 140
        case .nav: return base + 164
        case .keys: return base + 4 * 50 + 8
        case .emoji: return base + 212
        }
    }

    private var proxy: UITextDocumentProxy? { controller?.textDocumentProxy }
    #if DEBUG
    /// Screenshot gallery only: render as if Full Access were on.
    var previewFullAccess: Bool?
    var hasFullAccess: Bool { previewFullAccess ?? controller?.hasFullAccess ?? false }
    #else
    var hasFullAccess: Bool { controller?.hasFullAccess ?? false }
    #endif
    // MARK: Lifecycle

    func keyboardWillAppear() {
        Haptics.enabled = hasFullAccess
        if !hasFullAccess {
            status = "Enable Full Access in Settings."
        }
        resumeAfterBounce()
    }

    // MARK: Bounce to the app

    // iOS keyboards cannot record. When Vibe Coder isn't holding the mic,
    // Dictate opens it; it turns the mic on, and dictation starts as soon as
    // the person swipes back to the app they were typing in.
    private static let pendingKey = "pendingDictation"

    /// The app the person is typing in, so Vibe Coder can send them straight back.
    private var hostBundleID: String? {
        let candidates: [NSObject?] = [controller?.parent, controller]
        for case let target? in candidates {
            for key in ["_hostBundleID", "_hostApplicationBundleIdentifier"] {
                let selector = NSSelectorFromString(key)
                guard target.responds(to: selector),
                      let id = target.perform(selector)?.takeUnretainedValue() as? String,
                      !id.isEmpty, id != "<null>" else { continue }
                return id
            }
        }
        return nil
    }

    private func openApp(_ action: String = "dictate") {
        if action == "dictate" { UserDefaults.standard.set(Date(), forKey: Self.pendingKey) }
        var parts = URLComponents()
        parts.scheme = "vibecoder"
        parts.host = action
        let host = hostBundleID
        VoiceLink.trace("host app: \(host ?? "unknown")")
        if let host { parts.queryItems = [URLQueryItem(name: "return", value: host)] }
        guard let url = parts.url else { return }
        // Only UIApplication's openURL:options:completionHandler: takes a dictionary of
        // options. UIWindowScene has a method with the same name that expects a
        // UISceneOpenExternalURLOptions object; sending it a dictionary crashes the
        // keyboard, and iOS falls back to the system keyboard.
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        var responder: UIResponder? = controller
        while let current = responder {
            if current is UIApplication, current.responds(to: selector), let imp = current.method(for: selector) {
                typealias Open = @convention(c) (AnyObject, Selector, NSURL, NSDictionary,
                                                 (@convention(block) (Bool) -> Void)?) -> Void
                VoiceLink.trace("openApp via UIApplication")
                let done: @convention(block) @Sendable (Bool) -> Void = { opened in
                    VoiceLink.trace("openApp opened=\(opened)")
                }
                unsafeBitCast(imp, to: Open.self)(current, selector, url as NSURL, NSDictionary(), done)
                status = "Opening Vibe Coder…"
                return
            }
            responder = current.next
        }
        status = "Open Vibe Coder and tap Enable."
        VoiceLink.trace("openApp: no responder can open URLs")
    }

    private func resumeAfterBounce(attempt: Int = 0) {
        guard let asked = UserDefaults.standard.object(forKey: Self.pendingKey) as? Date,
              asked.timeIntervalSinceNow > -60 else { return }
        guard VoiceLink.ready else {
            // The app's heartbeat can lag the switch back by a moment.
            if attempt < 6 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    self?.resumeAfterBounce(attempt: attempt + 1)
                }
            }
            return
        }
        UserDefaults.standard.removeObject(forKey: Self.pendingKey)
        if !isListening && !finishing { startDictation() }
    }

    func keyboardWillDisappear() {
        if isListening { stopDictation() }
        if !marked.isEmpty { commit(preview); preview = "" }
        lastAnchor = nil
    }

    func textDidChange() {}

    // MARK: Dictation

    func toggleDictation() {
        isListening ? stopDictation() : startDictation()
    }

    func startDictation() {
        VoiceLink.trace("dictate tap fullAccess=\(hasFullAccess) appReady=\(VoiceLink.ready) listening=\(isListening) finishing=\(finishing)")
        guard !isListening, !finishing else { return }
        guard hasFullAccess else {
            // Without Full Access iOS blocks the mic and clipboard. Take the person to the switch.
            status = "Enable Full Access in Settings."
            openApp("setup")
            return
        }
        guard VoiceLink.ready else {
            // The app's microphone is off: open the app to turn it on. It comes straight
            // back here and dictation starts by itself.
            status = "Turning on the microphone…"
            VoiceLink.trace("mic off: opening the app")
            openApp()
            return
        }
        beginSegment()
        do {
            try dictation.start(
                options: .init(vocabulary: Vocabulary.all, addsPunctuation: style.addsPunctuation),
                onText: { [weak self] text, isFinal in self?.handle(text: text, isFinal: isFinal) },
                onStop: { [weak self] reason in
                    guard let self else { return }
                    VoiceLink.trace("stopped: \(reason ?? "normal")")
                    self.isListening = false
                    self.finishing = false
                    // A partial that never became final is still what was said: commit it.
                    if !self.preview.isEmpty || !self.marked.isEmpty {
                        self.commit(self.preview)
                        self.preview = ""
                    }
                    self.status = reason ?? "Stopped"
                    #if DEBUG
                    self.recordSession(reason: reason)
                    #endif
                }
            )
            isListening = true
            status = "Listening · \(style.rawValue)"
            #if DEBUG
            metrics = SessionMetrics()
            #endif
        } catch {
            status = error.localizedDescription
            VoiceLink.trace("start failed: \(error.localizedDescription)")
            if !VoiceLink.ready { openApp() }
        }
    }

    func stopDictation() {
        guard isListening else { return }
        finishing = true
        isListening = false
        status = "Finishing…"
        #if DEBUG
        metrics?.stop = Date()
        #endif
        dictation.stop()
    }

    private func beginSegment() {
        let before = proxy?.documentContextBeforeInput ?? ""
        let trimmed = before.trimmingCharacters(in: .whitespaces)
        segmentAtSentenceStart = trimmed.isEmpty || trimmed.hasSuffix(".") || trimmed.hasSuffix("?")
            || trimmed.hasSuffix("!") || trimmed.hasSuffix("\n") || trimmed.hasSuffix(":")
        if let last = before.last, !last.isWhitespace, !(style == .terminal && "/~-=".contains(last)) {
            segmentPrefix = " "
        } else {
            segmentPrefix = ""
        }
    }

    private func handle(text: String, isFinal: Bool) {
        let normalized = Normalizer.apply(text, style: style, atSentenceStart: segmentAtSentenceStart)
        preview = normalized
        guard isFinal else {
            #if DEBUG
            if metrics?.firstPartial == nil { metrics?.firstPartial = Date() }
            #endif
            showLive(normalized)
            return
        }
        preview = ""
        #if DEBUG
        metrics?.finals += 1
        #endif
        #if DEBUG
        if style != .verbatim, Normalizer.command(in: text) != nil { metrics?.inserted += 1 }   // handled as a command
        #endif
        if style != .verbatim, Normalizer.command(in: text) == .scratchThat {
            clearLive()
            scratchLast()
        } else if style != .verbatim, Normalizer.command(in: text) == .enter {
            clearLive()
            proxy?.insertText("\n")
        } else {
            commit(normalized)
        }
        beginSegment()
    }

    /// Partial words go straight into the field as marked (underlined) text.
    private func showLive(_ normalized: String) {
        guard let proxy, !normalized.isEmpty else { return }
        let live = (normalized.first?.isWhitespace == true ? "" : segmentPrefix) + normalized
        guard live != marked else { return }
        proxy.setMarkedText(live, selectedRange: NSRange(location: (live as NSString).length, length: 0))
        marked = live
    }

    private func clearLive() {
        guard let proxy, !marked.isEmpty else { return }
        proxy.setMarkedText("", selectedRange: NSRange(location: 0, length: 0))
        proxy.unmarkText()
        marked = ""
    }

    /// Final words replace the live text in place.
    private func commit(_ normalized: String) {
        guard let proxy else {
            #if DEBUG
            if !normalized.isEmpty { metrics?.dropped += 1 }
            #endif
            return
        }
        var normalized = normalized
        // "We shipped it." + pause + "And it works." -> "We shipped it and it works."
        // Only undoes a period this dictation added itself, never one you typed.
        if style == .natural || style == .message, Normalizer.continuesSentence(normalized),
           let last = lastCommitted, last.hasSuffix("."), lastAnchor != nil {
            if !marked.isEmpty {
                proxy.setMarkedText("", selectedRange: NSRange(location: 0, length: 0))
                proxy.unmarkText()
                marked = ""
            }
            if proxy.documentContextBeforeInput?.hasSuffix(last) == true {
                proxy.deleteBackward()
                normalized = Normalizer.lowercaseFirstWord(normalized)
            }
        }
        let target = normalized.isEmpty ? "" : (normalized.first?.isWhitespace == true ? "" : segmentPrefix) + normalized
        if !marked.isEmpty {
            proxy.setMarkedText(target, selectedRange: NSRange(location: (target as NSString).length, length: 0))
            proxy.unmarkText()
            marked = ""
        } else if !target.isEmpty {
            proxy.insertText(target)
        }
        guard !target.isEmpty else { return }
        #if DEBUG
        metrics?.inserted += 1
        metrics?.lastCommit = Date()
        #endif
        lastCommitted = target
        lastAnchor = InsertionAnchor(proxy)
    }

    private func scratchLast() {
        guard let proxy, let last = lastCommitted, !last.isEmpty else {
            status = "Nothing to scratch."
            return
        }
        let before = proxy.documentContextBeforeInput ?? ""
        guard lastAnchor == InsertionAnchor(proxy), proxy.selectedText?.isEmpty != false, before.hasSuffix(last) else {
            status = "Couldn't scratch safely: the text changed."
            return
        }
        for _ in 0..<last.count { proxy.deleteBackward() }
        lastCommitted = nil
        status = "Scratched the last phrase."
    }

    /// "Teach that spelling": the word before the cursor joins the private vocabulary.
    func teachWordBeforeCursor() {
        let before = proxy?.selectedText ?? proxy?.documentContextBeforeInput ?? ""
        let word = before.split(whereSeparator: { $0.isWhitespace }).last.map(String.init) ?? ""
        guard !word.isEmpty else { status = "Select or type the word first."; return }
        Vocabulary.teach(word)
        status = "Learned \u{201C}\(word)\u{201D}."
    }

    func cycleStyle() {
        guard !isListening, !finishing else { return }
        let all = OutputStyle.allCases
        style = all[(all.firstIndex(of: style)! + 1) % all.count]
        status = "Output style: \(style.rawValue)"
    }

    // MARK: Clipboard

    func captureClipboard() {
        guard hasFullAccess else { return }
        let pb = UIPasteboard.general
        guard pb.changeCount != lastPasteboardChange else { return }
        lastPasteboardChange = pb.changeCount
        if pb.hasStrings, let s = pb.string {
            clipStore.add(s)
            clips = clipStore.items
        }
    }

    func copy() {
        guard let sel = proxy?.selectedText, !sel.isEmpty else {
            status = "Select text first, or use Copy all."
            return
        }
        guard hasFullAccess else { status = "Copy needs Allow Full Access."; return }
        putOnPasteboard(sel)
        status = "Copied \(sel.count) characters."
    }

    func cut() {
        guard let proxy, let sel = proxy.selectedText, !sel.isEmpty else {
            status = "Select text first, or use Cut all."
            return
        }
        guard hasFullAccess else { status = "Cut needs Allow Full Access."; return }
        putOnPasteboard(sel)
        proxy.deleteBackward()   // deletes the selection
        status = "Cut \(sel.count) characters."
    }

    private func putOnPasteboard(_ text: String) {
        UIPasteboard.general.string = text
        lastPasteboardChange = UIPasteboard.general.changeCount
        clipStore.add(text)
        clips = clipStore.items
    }

    /// iOS doesn't let keyboards select text, so "all" walks the field: jump to
    /// the end, read backward through the context the field exposes, then copy it.
    private var walking = false

    /// Moves the cursor and waits until the field reports the new position,
    /// so a slow app can't make us read the same chunk twice.
    private func move(_ proxy: UITextDocumentProxy, by offset: Int) async -> Bool {
        let before = proxy.documentContextBeforeInput, after = proxy.documentContextAfterInput
        proxy.adjustTextPosition(byCharacterOffset: offset)
        for _ in 0..<20 {
            try? await Task.sleep(for: .milliseconds(15))
            if proxy.documentContextBeforeInput != before || proxy.documentContextAfterInput != after { return true }
        }
        return false
    }

    private func readWholeField() async -> String? {
        guard let proxy else { return nil }
        // To the end of the field.
        for _ in 0..<400 {
            let after = proxy.documentContextAfterInput ?? ""
            if after.isEmpty { break }
            guard await move(proxy, by: after.count) else { return nil }
        }
        // Read backward chunk by chunk.
        var text = ""
        var moved = 0
        var reachedStart = false
        for _ in 0..<400 {
            let before = proxy.documentContextBeforeInput ?? ""
            if before.isEmpty { reachedStart = true; break }
            text = before + text
            moved += before.count
            guard await move(proxy, by: -before.count) else { break }
        }
        if moved > 0 { _ = await move(proxy, by: moved) }   // back to the end
        // Only trust a read that really reached the start of the field.
        return reachedStart ? text : nil
    }

    func copyAll() {
        guard hasFullAccess else { status = "Copy needs Allow Full Access."; return }
        guard !walking else { return }
        walking = true
        status = "Copying…"
        Task {
            defer { walking = false }
            guard let text = await readWholeField() else { status = "Couldn't read this field."; return }
            guard !text.isEmpty else { status = "Nothing to copy."; return }
            putOnPasteboard(text)
            status = "Copied all (\(text.count) characters)."
        }
    }

    func cutAll() {
        guard hasFullAccess else { status = "Cut needs Allow Full Access."; return }
        guard !walking else { return }
        walking = true
        status = "Cutting…"
        Task {
            defer { walking = false }
            guard let proxy, let text = await readWholeField() else { status = "Couldn't read this field."; return }
            guard !text.isEmpty else { status = "Nothing to cut."; return }
            putOnPasteboard(text)   // on the clipboard first, so nothing is lost
            for _ in 0..<text.count { proxy.deleteBackward() }
            status = "Cut all (\(text.count) characters). Paste brings it back."
        }
    }

    func deleteWord() {
        guard let proxy else { return }
        let before = Array(proxy.documentContextBeforeInput ?? "")
        var i = before.count
        while i > 0 && before[i - 1].isWhitespace { i -= 1 }
        while i > 0 && !before[i - 1].isWhitespace { i -= 1 }
        for _ in 0..<max(1, before.count - i) { proxy.deleteBackward() }
    }

    func undoDictation() { scratchLast() }

    // MARK: Arrows: cursor in text fields, escape codes in terminals.

    @Published var shellArrows: Bool = UserDefaults.standard.bool(forKey: "shellArrows") {
        didSet { UserDefaults.standard.set(shellArrows, forKey: "shellArrows") }
    }

    func arrow(_ direction: Character) {
        if shellArrows {
            shellArrow(["l": "D", "u": "A", "d": "B", "r": "C"][direction] ?? "")
            return
        }
        switch direction {
        case "l": moveLeft()
        case "r": moveRight()
        case "u": moveUp()
        default: moveDown()
        }
    }

    func paste() {
        guard hasFullAccess else { status = "Paste needs Allow Full Access."; return }
        guard let s = UIPasteboard.general.string, !s.isEmpty else { status = "Clipboard is empty."; return }
        proxy?.insertText(s)
        status = "Pasted."
    }

    func paste(_ clip: Clip) {
        proxy?.insertText(clip.text)
        status = "Pasted."
    }

    func togglePin(_ clip: Clip) {
        clipStore.togglePin(clip)
        clips = clipStore.items
    }

    func removeClip(_ clip: Clip) {
        clipStore.remove(clip)
        clips = clipStore.items
    }

    // MARK: Panels

    func toggle(_ p: Panel) {
        if p == .clipboard { captureClipboard() }
        panel = panel == p ? .none : p
    }

    // MARK: Editing and navigation

    func deleteBackward() { proxy?.deleteBackward() }


    // MARK: Emoji

    @Published private(set) var recentEmoji: [String] = UserDefaults.standard.stringArray(forKey: "emoji.recent") ?? []

    func insertEmoji(_ emoji: String) {
        proxy?.insertText(emoji)
        recentEmoji = Array(([emoji] + recentEmoji.filter { $0 != emoji }).prefix(32))
        UserDefaults.standard.set(recentEmoji, forKey: "emoji.recent")
    }

    func insert(_ s: String) {
        guard let proxy else { return }
        if ctrlArmed, s.count == 1, let scalar = s.lowercased().unicodeScalars.first,
           scalar.value >= 97, scalar.value <= 122 {
            proxy.insertText(String(UnicodeScalar(UInt8(scalar.value - 96))))
            ctrlArmed = false
            status = "Sent Ctrl-\(s.uppercased())"
            return
        }
        proxy.insertText(shifted && s.count == 1 ? s.uppercased() : s)
        if shifted { shifted = false }
    }

    func returnKey() {
        proxy?.insertText("\n")
    }

    func nextKeyboard() { controller?.advanceToNextInputMode() }

    func moveLeft() { proxy?.adjustTextPosition(byCharacterOffset: -1) }
    func moveRight() { proxy?.adjustTextPosition(byCharacterOffset: 1) }

    func moveUp() {
        guard let proxy else { return }
        let before = proxy.documentContextBeforeInput ?? ""
        let lines = before.components(separatedBy: "\n")
        guard lines.count >= 2 else { proxy.adjustTextPosition(byCharacterOffset: -before.count); return }
        let col = lines[lines.count - 1].count
        let prevLen = lines[lines.count - 2].count
        proxy.adjustTextPosition(byCharacterOffset: -(col + 1 + max(0, prevLen - col)))
    }

    func moveDown() {
        guard let proxy else { return }
        let before = proxy.documentContextBeforeInput ?? ""
        let after = proxy.documentContextAfterInput ?? ""
        let col = before.components(separatedBy: "\n").last?.count ?? 0
        let lines = after.components(separatedBy: "\n")
        guard lines.count >= 2 else { proxy.adjustTextPosition(byCharacterOffset: after.count); return }
        proxy.adjustTextPosition(byCharacterOffset: lines[0].count + 1 + min(col, lines[1].count))
    }

    func wordLeft() {
        guard let proxy else { return }
        let before = Array(proxy.documentContextBeforeInput ?? "")
        var i = before.count
        while i > 0 && before[i - 1].isWhitespace { i -= 1 }
        while i > 0 && !before[i - 1].isWhitespace { i -= 1 }
        proxy.adjustTextPosition(byCharacterOffset: i - before.count)
    }

    func wordRight() {
        guard let proxy else { return }
        let after = Array(proxy.documentContextAfterInput ?? "")
        var i = 0
        while i < after.count && after[i].isWhitespace { i += 1 }
        while i < after.count && !after[i].isWhitespace { i += 1 }
        proxy.adjustTextPosition(byCharacterOffset: i)
    }

    func lineStart() {
        guard let proxy else { return }
        let col = (proxy.documentContextBeforeInput ?? "").components(separatedBy: "\n").last?.count ?? 0
        proxy.adjustTextPosition(byCharacterOffset: -col)
    }

    func lineEnd() {
        guard let proxy else { return }
        let rest = (proxy.documentContextAfterInput ?? "").components(separatedBy: "\n").first?.count ?? 0
        proxy.adjustTextPosition(byCharacterOffset: rest)
    }

    // MARK: Console (terminal control characters)

    func sendEscape() { proxy?.insertText("\u{1B}"); status = "Sent Esc" }
    func sendTab() { proxy?.insertText("\t"); status = "Sent Tab" }
    func interrupt() { proxy?.insertText("\u{03}"); ctrlArmed = false; status = "Sent Ctrl-C" }
    func toggleCtrl() { ctrlArmed.toggle(); status = ctrlArmed ? "Ctrl held: the next letter is a control key." : "Ctrl off" }
    func shellArrow(_ code: String) { proxy?.insertText("\u{1B}[\(code)") }
    func run() { proxy?.insertText("\n"); status = "Sent Return" }
}
