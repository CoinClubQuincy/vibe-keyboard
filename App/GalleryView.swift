#if DEBUG
import SwiftUI

/// Debug-only: renders the keyboard in a given state over a sample note, for
/// README screenshots. Launch with `-gallery main|edit|nav|keys|emoji|listening`.
struct GalleryView: View {
    let state: String
    @StateObject private var model: KeyboardModel

    init(state: String) {
        self.state = state
        let model = KeyboardModel(controller: UIInputViewController())
        model.previewFullAccess = true
        switch state {
        case "edit": model.panel = .edit; model.status = "Copied 86 characters."
        case "nav": model.panel = .nav
        case "keys": model.panel = .keys
        case "emoji": model.panel = .emoji
        case "listening": model.isListening = true
        default: break
        }
        _model = StateObject(wrappedValue: model)
    }

    private var sample: String {
        state == "nav"
            ? "$ cd ~/code/vibe-coder-keyboard\n$ git status --short\n$ xcodebuild -scheme VibeCoderKeyboard build"
            : "Ship the keyboard build tonight and send the release notes to the team. The dictation path is verified on device"
    }

    private let accent = Color(red: 0.70, green: 0.55, blue: 1.0)
    private var live: Text {
        Text(state == "listening" ? " and the release looks" : "").underline().foregroundStyle(accent)
    }

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(state == "nav" ? "Terminal" : "Notes")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text("\(Text(sample))\(live)\(Text("\u{258F}").foregroundStyle(accent))")
                        .font(state == "nav" ? .system(size: 15, design: .monospaced) : .system(size: 19))
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 20)
                .padding(.top, 56)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color(red: 0.09, green: 0.095, blue: 0.11))
                KeyboardView(model: model)
                    .frame(height: model.preferredHeight)
            }
            .onAppear { model.widthChanged(geo.size.width) }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .statusBarHidden()
    }
}
#endif
