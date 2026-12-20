// Run: Tests/run.sh  (compiles TextPipeline.swift on macOS with a fake text field)
import Foundation

final class FakeField: UITextDocumentProxy {
    var documentIdentifier = UUID()
    var documentContextAfterInput: String? = ""
    var selectedText: String?
    var text = ""
    var documentContextBeforeInput: String? { text }
    func deleteBackward() { if !text.isEmpty { text.removeLast() } }
    func insertText(_ s: String) { text += s }
}

var failures = 0
@MainActor func check(_ name: String, _ got: String, _ want: String) {
    if got == want { print("PASS \(name)") } else { failures += 1; print("FAIL \(name)\n  got:  \(got.debugDescription)\n  want: \(want.debugDescription)") }
}

MainActor.assumeIsolated {
    let f = FakeField()
    f.text = "Note: "
    let anchor = InsertionAnchor(f)
    _ = anchor.insert("Deploy it to staging tonight.", into: f)
    _ = anchor.insert("Deploy it to staging tonight.", into: f)
    check("no replay", f.text, "Note: Deploy it to staging tonight.")
    let snapshot = InsertionAnchor(f)
    f.documentContextAfterInput = "moved"
    check("cursor change", String(snapshot.insert("unsafe", into: f)), "false")
    f.documentContextAfterInput = ""
    f.documentIdentifier = UUID()
    check("changed field with identical contents", String(snapshot.insert("unsafe", into: f)), "false")
    f.selectedText = "do not replace"
    check("selection", String(InsertionAnchor(f).insert("unsafe", into: f)), "false")
    f.selectedText = nil
    let edit = InsertionAnchor(f)
    f.text += "👩🏽‍💻"
    check("manual edit", String(edit.insert("unsafe", into: f)), "false")
    let longField = FakeField()
    let phrase = "hello 👩🏽‍💻 "
    for _ in 0..<1000 {
        _ = InsertionAnchor(longField).insert(phrase, into: longField)
    }
    check("long dictation", longField.text, String(repeating: phrase, count: 1000))
    check("literal dollar", Normalizer.apply("echo dollar HOME", style: .terminal, atSentenceStart: true), "echo $HOME")
    check("trailing comma", Normalizer.apply("item comma", style: .code, atSentenceStart: true), "item,")
    // L3: Terminal and Code symbols.
    check("terminal --help", Normalizer.apply("Git dash dash help", style: .terminal, atSentenceStart: true), "git --help")
    check("terminal cd path", Normalizer.apply("cd tilde slash code slash app", style: .terminal, atSentenceStart: true), "cd ~/code/app")
    check("terminal ls -la", Normalizer.apply("ls dash la.", style: .terminal, atSentenceStart: true), "ls -la")
    check("terminal file.txt", Normalizer.apply("cat notes dot txt pipe grep error", style: .terminal, atSentenceStart: true), "cat notes.txt | grep error")
    // L3: verbatim is untouched.
    check("verbatim untouched", Normalizer.apply("um so like deploy it", style: .verbatim, atSentenceStart: true), "um so like deploy it")
    // L3: self-correction, only same-kind words.
    check("self-correction day", Normalizer.apply("Deploy it Tuesday, actually Thursday.", style: .natural, atSentenceStart: true), "Deploy it Thursday.")
    check("self-correction number", Normalizer.apply("Set it to 5 actually 6.", style: .natural, atSentenceStart: true), "Set it to 6.")
    check("no false self-correction", Normalizer.apply("It actually works.", style: .natural, atSentenceStart: true), "It actually works.")
    // L3: mid-sentence continuation keeps proper nouns capitalized.
    check("lowercase continuation", Normalizer.apply("Then ship it.", style: .natural, atSentenceStart: false), "then ship it.")
    check("keep GitHub", Normalizer.apply("GitHub is live.", style: .natural, atSentenceStart: false), "GitHub is live.")
    // L3: smoothing.
    check("fillers", Normalizer.apply("Um, so we should, uh, ship it.", style: .natural, atSentenceStart: true), "So we should, ship it.")
    check("stutter", Normalizer.apply("the the plan is is ready", style: .natural, atSentenceStart: true), "The plan is is ready")
    check("pronoun i", Normalizer.apply("i think i'm done.", style: .natural, atSentenceStart: true), "I think I'm done.")
    check("sentence caps", Normalizer.apply("it works. now ship it.", style: .natural, atSentenceStart: true), "It works. Now ship it.")
    check("space before comma", Normalizer.apply("yes , ship it", style: .natural, atSentenceStart: true), "Yes, ship it")
    check("continuation", String(Normalizer.continuesSentence("And then we ship.")), "true")
    check("not continuation", String(Normalizer.continuesSentence("Android is next.")), "false")
    check("keep vocabulary word", Normalizer.apply("Xcode is live.", style: .natural, atSentenceStart: false), "Xcode is live.")
    check("new paragraph", Normalizer.apply("First point new paragraph second point", style: .natural, atSentenceStart: true), "First point\n\nSecond point")
    // Foldable posture: hinge wins, width is the fallback.
    check("posture cover screen", Posture.resolve(hinge: .folded, width: 390).rawValue, "Folded")
    check("posture half-folded", Posture.resolve(hinge: .halfFolded, width: 700).rawValue, "Half-folded")
    check("posture open", Posture.resolve(hinge: .unfolded, width: 760).rawValue, "Unfolded")
    check("posture no hinge, wide", Posture.resolve(hinge: nil, width: 760).rawValue, "Unfolded")
    check("posture no hinge, narrow", Posture.resolve(hinge: nil, width: 402).rawValue, "Folded")
    check("closed hinge but wide", Posture.resolve(hinge: .folded, width: 760).rawValue, "Unfolded")
    check("split only when wide enough", "\(Posture.isSplit(.halfFolded, width: 700)) \(Posture.isSplit(.halfFolded, width: 420)) \(Posture.isSplit(.folded, width: 700))", "true false false")
    check("scratch command", "\(Normalizer.command(in: "Scratch that.") == .scratchThat)", "true")
}
print(failures == 0 ? "ALL PASS" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
