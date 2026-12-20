import UIKit

/// Only final text is inserted. Compare both sides of the cursor and the
/// document identity, even when the host exposes a truncated window.
struct InsertionAnchor: Equatable {
    let document: UUID
    let before: String?
    let after: String?
    let selection: String?

    @MainActor init(_ proxy: UITextDocumentProxy) {
        document = proxy.documentIdentifier
        before = proxy.documentContextBeforeInput
        after = proxy.documentContextAfterInput
        selection = proxy.selectedText
    }

    @MainActor func insert(_ text: String, into proxy: UITextDocumentProxy) -> Bool {
        guard self == InsertionAnchor(proxy), selection?.isEmpty != false, !text.isEmpty else { return false }
        proxy.insertText(text)
        return true
    }
}

enum OutputStyle: String, CaseIterable {
    case natural = "Natural"
    case verbatim = "Verbatim"
    case message = "Message"
    case code = "Code"
    case terminal = "Terminal"

    var addsPunctuation: Bool { self == .natural || self == .message }
}

/// L3: normalization per output style. Pure functions, so they can be tested
/// against the golden set without a device.
enum Normalizer {
    static func apply(_ raw: String, style: OutputStyle, atSentenceStart: Bool) -> String {
        var text = raw
        switch style {
        case .verbatim:
            return text
        case .natural, .message:
            text = spokenLayout(text)
            text = removeFillers(text)
            text = collapseRepeats(text)
            text = applySelfCorrection(text)
            text = smooth(text)
            text = atSentenceStart ? capitalizeFirst(text) : lowercaseFirstWord(text)
            if style == .message, text.hasSuffix("."), !text.dropLast().contains(".") {
                text.removeLast()
            }
            return text
        case .code, .terminal:
            text = symbols(text)
            if style == .terminal { text = lowercaseFirstWord(text) }

            return text
        }
    }

    /// Spoken commands recognized at the end of a finished segment.
    enum Command { case scratchThat, enter }
    static func command(in finalText: String) -> Command? {
        let t = finalText.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        switch t {
        case "scratch that", "delete that", "undo that": return .scratchThat
        case "press enter", "press return", "run it", "run that": return .enter
        default: return nil
        }
    }

    static func spokenLayout(_ s: String) -> String {
        var t = s
        for (spoken, out) in [("new paragraph", "\n\n"), ("new line", "\n")] {
            t = t.replacingOccurrences(of: "[,.]? ?\(spoken)[,.]? ?", with: out,
                                       options: [.regularExpression, .caseInsensitive])
        }
        return t
    }

    /// "deploy it Tuesday, actually Thursday" -> "deploy it Thursday".
    /// Only fires on a single word right after "actually"/"I mean" that replaces
    /// the single word right before it, so it can't eat a whole clause.
    static func applySelfCorrection(_ s: String) -> String {
        let pattern = "\\b(\\w+)[,]? (?:actually|I mean|no wait)[,]? (\\w+)\\b"
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return s }
        var t = s
        // Only apply when both words look like the same kind of thing (both capitalized or both digits).
        for m in re.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed() {
            guard let whole = Range(m.range, in: t),
                  let r1 = Range(m.range(at: 1), in: t),
                  let r2 = Range(m.range(at: 2), in: t) else { continue }
            let w1 = String(t[r1]), w2 = String(t[r2])
            let sameKind = (w1.first?.isUppercase == true && w2.first?.isUppercase == true)
                || (w1.allSatisfy(\.isNumber) && w2.allSatisfy(\.isNumber))
            if sameKind { t.replaceSubrange(whole, with: w2) }
        }
        return t
    }

    /// "um", "uh", "erm" and friends, with the commas the recognizer puts around them.
    static func removeFillers(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "(^|[\\s,])(?:u+m+|u+h+|e+r+m+|u+h+m+|h+m+)[,.]?(?=\\s|$)",
                                       with: "$1", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: ",(\\s*,)+", with: ",", options: .regularExpression)
        t = t.replacingOccurrences(of: "^[\\s,]+", with: "", options: .regularExpression)
        return t
    }

    /// Stutters: "the the plan" -> "the plan". Keeps legit doubles like "that that" and "had had".
    static func collapseRepeats(_ s: String) -> String {
        guard let re = try? NSRegularExpression(pattern: "\\b(\\w+)(?:\\s+\\1\\b)+", options: [.caseInsensitive]) else { return s }
        var t = s
        for m in re.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed() {
            guard let whole = Range(m.range, in: t), let word = Range(m.range(at: 1), in: t) else { continue }
            let w = String(t[word])
            if ["that", "had", "is"].contains(w.lowercased()) { continue }
            t.replaceSubrange(whole, with: w)
        }
        return t
    }

    /// Spacing, "i" -> "I", and capitals after sentence ends.
    static func smooth(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "[ \\t]+([,.;:?!])", with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: "([,;:])(?=[A-Za-z])", with: "$1 ", options: .regularExpression)
        t = t.replacingOccurrences(of: "[ \\t]{2,}", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\bi(?=\\b|'m\\b|'ll\\b|'d\\b|'ve\\b)", with: "I", options: .regularExpression)
        // Capitalize the first letter after . ? ! or a new line.
        guard let re = try? NSRegularExpression(pattern: "([.?!]\\s+|\\n)([a-z])") else { return t }
        for m in re.matches(in: t, range: NSRange(t.startIndex..., in: t)).reversed() {
            guard let r = Range(m.range(at: 2), in: t) else { continue }
            t.replaceSubrange(r, with: t[r].uppercased())
        }
        return t.trimmingCharacters(in: .whitespaces)
    }

    static func capitalizeFirst(_ s: String) -> String {
        guard let i = s.firstIndex(where: { !$0.isWhitespace }), s[i].isLowercase else { return s }
        return s.replacingCharacters(in: i...i, with: s[i].uppercased())
    }

    /// A segment that carries on the previous thought after a pause.
    static let continuations: Set<String> = ["and", "but", "so", "or", "because", "then", "which",
                                             "that", "plus", "also", "since", "until", "while", "though"]
    static func continuesSentence(_ s: String) -> Bool {
        let first = s.trimmingCharacters(in: .whitespaces)
            .prefix { $0.isLetter }.lowercased()
        return continuations.contains(first)
    }

    static func lowercaseFirstWord(_ s: String) -> String {
        guard let first = s.first, first.isUppercase else { return s }
        let word = s.prefix { !$0.isWhitespace && !$0.isPunctuation }
        if word == "I" || Vocabulary.isProperNoun(String(word)) { return s }
        if word.count > 1 && word.dropFirst().contains(where: \.isUppercase) { return s } // GitHub, AWS
        return first.lowercased() + s.dropFirst()
    }

    /// Spoken symbols for Code and Terminal styles.
    static func symbols(_ s: String) -> String {
        let phrases: [(String, String)] = [
            ("dash dash", "--"), ("double dash", "--"), ("dash", "-"), ("hyphen", "-"),
            ("dot", "."), ("period", "."), ("slash", "/"), ("backslash", "\\"),
            ("pipe", "|"), ("tilde", "~"), ("underscore", "_"), ("equals", "="),
            ("colon", ":"), ("semicolon", ";"), ("star", "*"), ("asterisk", "*"),
            ("at sign", "@"), ("dollar sign", "$"), ("dollar", "$"), ("hash", "#"),
            ("open paren", "("), ("close paren", ")"), ("open bracket", "["), ("close bracket", "]"),
            ("open brace", "{"), ("close brace", "}"), ("greater than", ">"), ("less than", "<"),
            ("ampersand", "&"), ("double quote", "\""), ("quote", "'"), ("comma", ","),
            ("new line", "\n"),
        ]
        var t = " " + s.replacingOccurrences(of: "[.,?!]+(\\s|$)", with: "$1", options: .regularExpression) + " "
        for (spoken, sym) in phrases {
            t = t.replacingOccurrences(of: "\\b\(spoken)\\b", with: " \(NSRegularExpression.escapedTemplate(for: sym)) ",
                                       options: [.regularExpression, .caseInsensitive])
        }
        let tokens = t.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        // Glue: no space after these, no space before those.
        let glueAfter: Set<String> = ["-", "--", "/", "~", ".", "_", "$", "(", "[", "{", "@", "\\", "\n"]
        let glueBefore: Set<String> = ["/", ".", "_", ")", "]", "}", ",", ":", ";", "\n"]
        var out = ""
        for (i, tok) in tokens.enumerated() {
            if i > 0 {
                let prev = tokens[i - 1]
                if !(glueAfter.contains(prev) || glueBefore.contains(tok)) { out += " " }
            }
            out += tok
        }
        return out
    }
}

/// Recent and pinned clipboard items, stored on this phone only.
struct Clip: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String
    var pinned = false
    var date = Date()
}

@MainActor
final class ClipStore {
    private let key = "clips.v1"
    private(set) var items: [Clip] = []

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([Clip].self, from: data) {
            items = decoded
        }
    }

    func add(_ text: String) {
        let t = text
        guard !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, t.count < 20_000 else { return }
        if let i = items.firstIndex(where: { $0.text == t }) {
            var existing = items.remove(at: i)
            existing.date = Date()
            items.insert(existing, at: 0)
        } else {
            items.insert(Clip(text: t), at: 0)
        }
        let pinned = items.filter(\.pinned)
        let recent = items.filter { !$0.pinned }.prefix(25)
        items = (pinned + recent).sorted { ($0.pinned ? 1 : 0, $0.date) > ($1.pinned ? 1 : 0, $1.date) }
        save()
    }

    func togglePin(_ clip: Clip) {
        guard let i = items.firstIndex(of: clip) else { return }
        items[i].pinned.toggle()
        save()
    }

    func remove(_ clip: Clip) {
        items.removeAll { $0.id == clip.id }
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) { UserDefaults.standard.set(data, forKey: key) }
    }
}

/// Foldable posture. The hinge reading wins when iOS provides one; otherwise the
/// keyboard's width decides, so the layout is right even without hinge updates.
enum Posture: String {
    case folded = "Folded"
    case halfFolded = "Half-folded"
    case unfolded = "Unfolded"

    static let wideWidth: CGFloat = 600
    static let splitMinWidth: CGFloat = 620

    static func resolve(hinge: Posture?, width: CGFloat) -> Posture {
        if let hinge {
            // A closed hinge means the cover screen, unless the keyboard is clearly wide.
            if hinge == .folded && width >= wideWidth { return .unfolded }
            return hinge
        }
        return width >= wideWidth ? .unfolded : .folded
    }

    static func isSplit(_ posture: Posture, width: CGFloat) -> Bool {
        posture != .folded && width >= splitMinWidth
    }
}
