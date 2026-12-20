import Foundation

/// Biases recognition toward the words this person uses.
///
/// The built-in list is generic developer vocabulary. Personal names and terms
/// live only on the phone, in the app group, so the keyboard and the app share
/// them and they never ship with the source.
enum Vocabulary {
    static let seed: [String] = [
        "Claude", "Claude Code", "Codex", "ChatGPT", "LLM", "API", "SDK",
        "AWS", "Lambda", "S3", "CloudFront", "CloudFormation", "DynamoDB", "Kubernetes",
        "GitHub", "pull request", "PR", "repo", "commit", "rebase", "worktree", "main branch",
        "Xcode", "SwiftUI", "TypeScript", "JavaScript", "pnpm", "npm", "Node", "Python", "Playwright",
        "ssh", "sudo", "grep", "curl", "kubectl", "terraform", "localhost", "JSON", "YAML",
    ]

    private static let key = "vocabulary.learned"
    // UserDefaults is thread-safe.
    nonisolated(unsafe) private static let store = (AppGroup.id.isEmpty ? nil : UserDefaults(suiteName: AppGroup.id)) ?? .standard

    /// Words you added with Teach or in the app.
    static var learned: [String] {
        get {
            // Earlier builds kept taught words in the keyboard's own defaults.
            let legacy = UserDefaults.standard.stringArray(forKey: key) ?? []
            return Array(Set((store.stringArray(forKey: key) ?? []) + legacy)).sorted()
        }
        set {
            store.set(Array(Set(newValue)).sorted(), forKey: key)
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    static var all: [String] { Array(Set(seed + learned)).sorted() }

    static func teach(_ word: String) {
        let w = word.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ",.;:!?\"'"))
        guard !w.isEmpty, w.count < 60 else { return }
        learned = learned + [w]
    }

    static func forget(_ word: String) { learned = learned.filter { $0 != word } }

    static func isProperNoun(_ w: String) -> Bool { all.contains(w) }
}
