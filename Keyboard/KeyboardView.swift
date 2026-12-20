import SwiftUI

private enum Palette {
    static let ground = Color(red: 0.055, green: 0.058, blue: 0.071)
    static let key = Color(red: 0.137, green: 0.145, blue: 0.169)
    static let keyDown = Color(red: 0.205, green: 0.215, blue: 0.25)
    static let keyEdge = Color.black.opacity(0.45)
    static let text = Color(red: 0.92, green: 0.93, blue: 0.95)
    static let muted = Color(red: 0.60, green: 0.62, blue: 0.67)
    /// One brand violet for every active state, including Dictate.
    static let accent = Color(red: 0.70, green: 0.55, blue: 1.0)
    static let accentInk = Color(red: 0.09, green: 0.05, blue: 0.16)
    static let brand = UIColor(red: 0.47, green: 0.31, blue: 0.93, alpha: 1)
    static let live = UIColor(red: 0.93, green: 0.27, blue: 0.33, alpha: 1)
}

/// Light key haptics. iOS only plays them for keyboards with Full Access.
@MainActor
enum Haptics {
    static var enabled = false
    private static let generator: UIImpactFeedbackGenerator = {
        let g = UIImpactFeedbackGenerator(style: .light)
        g.prepare()
        return g
    }()
    static func tap() {
        guard enabled else { return }
        generator.impactOccurred(intensity: 0.55)
    }
}

struct KeyboardView: View {
    @ObservedObject var model: KeyboardModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 8) {
            Group {
            switch model.panel {
            case .none: EmptyView()
            case .clipboard: ClipboardPanel(model: model)
            case .edit:
                EditPanel(model: model)
                    .frame(maxWidth: model.isSplit ? 520 : .infinity)
                    .frame(maxWidth: .infinity, alignment: model.isSplit ? .leading : .center)
            case .nav:
                NavPanel(model: model)
                    .frame(maxWidth: model.isSplit ? 640 : .infinity)
                    .frame(maxWidth: .infinity, alignment: model.isSplit ? .trailing : .center)
            case .keys:
                if model.isSplit { SplitKeysPanel(model: model) } else { KeysPanel(model: model) }
            case .emoji:
                EmojiPanel(model: model)
            }
            }
            .transition(.opacity)
            NextKeyboardBar(model: model)
            if model.isSplit { splitRail } else { rail }
        }
        .padding(.horizontal, 6)
        .padding(.top, 8)
        .padding(.bottom, 10)
        // Anchor to the bottom: the row stays put and panels grow upward.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .background(Palette.ground)
        .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: model.panel)
        .foregroundStyle(Palette.text)
    }

    /// Five equal buttons: Nav and Edit on the left, Dictate in the middle,
    /// Keys and Emoji on the right.
    private var rail: some View {
        HStack(alignment: .bottom, spacing: 5) {
            navButton
            editButton
            DictateButton(model: model)
            keysButton
            emojiButton
        }
        .frame(height: 60)
    }

    /// Half-folded and unfolded: the same order, split under each thumb.
    private var splitRail: some View {
        let key: CGFloat = model.isWide ? 72 : 62
        return HStack(alignment: .bottom, spacing: 6) {
            navButton.frame(width: key)
            editButton.frame(width: key)
            Spacer(minLength: 12)
            DictateButton(model: model).frame(width: key)
            Spacer(minLength: 12)
            keysButton.frame(width: key)
            emojiButton.frame(width: key)
        }
        .frame(height: 60)
    }

    private var navButton: some View {
        RailButton(icon: "dpad", title: "Nav", on: model.panel == .nav) { model.toggle(.nav) }
        .frame(height: 60)
    }
    private var editButton: some View {
        RailButton(icon: "scissors", title: "Edit", on: model.panel == .edit || model.panel == .clipboard) { model.toggle(.edit) }
        .frame(height: 60)
    }
    private var keysButton: some View {
        RailButton(icon: "keyboard", title: "Keys", on: model.panel == .keys) { model.toggle(.keys) }
        .frame(height: 60)
    }
    private var emojiButton: some View {
        RailButton(icon: "face.smiling", title: "Emoji", on: model.panel == .emoji) { model.toggle(.emoji) }
        .frame(height: 60)
    }
}

/// Apple-style split letters: a cluster under each thumb, open space in the middle.
struct SplitKeysPanel: View {
    @ObservedObject var model: KeyboardModel

    private var left: [String] { model.symbols ? ["12345", "-/:;(", ".,?!'"] : ["qwert", "asdfg", "zxcv"] }
    private var right: [String] { model.symbols ? ["67890", ")$&@\"", "#%*+="] : ["yuiop", "hjkl", "bnm"] }

    var body: some View {
        let keyW: CGFloat = model.isWide ? 50 : 44
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(left.enumerated()), id: \.offset) { i, row in
                    HStack(spacing: 5) {
                        if i == 2 && !model.symbols {
                            KeyButton(systemImage: model.shifted ? "shift.fill" : "shift", label: "Shift", width: keyW * 1.3) { model.shifted.toggle() }
                        }
                        letters(row, width: keyW)
                    }
                    .padding(.leading, i == 1 ? keyW * 0.3 : 0)
                }
                HStack(spacing: 5) {
                    KeyButton(text: model.symbols ? "ABC" : "123", label: "Switch symbols", width: keyW * 1.3) { model.symbols.toggle() }
                    KeyButton(text: "space", label: "Space", width: keyW * 3.3) { model.insert(" ") }
                }
            }
            Spacer(minLength: 16)
            VStack(alignment: .trailing, spacing: 8) {
                ForEach(Array(right.enumerated()), id: \.offset) { i, row in
                    HStack(spacing: 5) {
                        letters(row, width: keyW)
                        if i == 2 && !model.symbols {
                            RepeatKey(systemImage: "delete.left", label: "Delete", width: keyW * 1.3) { model.deleteBackward() }
                        }
                    }
                    .padding(.trailing, i == 1 ? keyW * 0.3 : 0)
                }
                HStack(spacing: 5) {
                    KeyButton(text: "space", label: "Space", width: keyW * 2.6) { model.insert(" ") }
                    KeyButton(text: ".", label: "Period", width: keyW) { model.insert(".") }
                    KeyButton(systemImage: "return", label: "Return", width: keyW * 1.6) { model.returnKey() }
                }
            }
        }
        .frame(height: 4 * 50 - 8)
    }

    @ViewBuilder private func letters(_ row: String, width: CGFloat) -> some View {
        ForEach(Array(row), id: \.self) { ch in
            let s = String(ch)
            KeyButton(text: model.shifted ? s.uppercased() : s, label: s, width: width, size: 19) { model.insert(s) }
        }
    }
}

// MARK: - Dictate: tap to toggle, hold for push-to-talk

struct DictateButton: View {
    @ObservedObject var model: KeyboardModel
    var body: some View {
        MicControl(model: model)
            .frame(maxWidth: .infinity)
            .frame(height: 60)
    }
}

/// Slim full-width bar above the bottom row: switches to the next keyboard.
struct NextKeyboardBar: View {
    @ObservedObject var model: KeyboardModel
    var body: some View {
        Button { model.nextKeyboard() } label: {
            Image(systemName: "globe")
                .font(.system(size: 11, weight: .semibold))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .foregroundStyle(Palette.muted)
                .background(Palette.key, in: Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .frame(height: 18)
        .accessibilityLabel("Next keyboard")
    }
}

// UIKit delivers explicit cancellation and release events, including when
// the keyboard changes height or a finger slides off the microphone.
private struct MicControl: UIViewRepresentable {
    @ObservedObject var model: KeyboardModel

    final class Control: UIButton {
        weak var model: KeyboardModel?
        private var downAt: TimeInterval?
        private var started = false
        private let ring = CAShapeLayer()
        private var pulsing = false

        override init(frame: CGRect) {
            super.init(frame: frame)
            ring.fillColor = UIColor.clear.cgColor
            ring.strokeColor = Palette.live.cgColor
            ring.lineWidth = 2
            ring.opacity = 0
            layer.addSublayer(ring)
        }
        required init?(coder: NSCoder) { fatalError() }

        override func layoutSubviews() {
            super.layoutSubviews()
            ring.frame = bounds
            ring.path = UIBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), cornerRadius: 12).cgPath
        }

        /// A soft ring that breathes while the mic is live.
        func setPulsing(_ on: Bool) {
            guard on != pulsing else { return }
            pulsing = on
            ring.removeAllAnimations()
            guard on, !UIAccessibility.isReduceMotionEnabled else { ring.opacity = 0; return }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.9
            fade.toValue = 0.15
            fade.duration = 0.9
            fade.autoreverses = true
            fade.repeatCount = .infinity
            fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            ring.add(fade, forKey: "pulse")
        }

        @objc func down() {
            guard let model, !model.finishing else { return }
            Haptics.tap()
            downAt = ProcessInfo.processInfo.systemUptime
            started = !model.isListening
            model.toggleDictation()
        }

        @objc func up() {
            guard let downAt else { return }
            if started && ProcessInfo.processInfo.systemUptime - downAt >= 0.45 {
                model?.stopDictation()
            }
            self.downAt = nil
        }

        @objc func cancelled() {
            if downAt != nil && started { model?.stopDictation() }
            downAt = nil
        }

        override func accessibilityActivate() -> Bool {
            model?.toggleDictation()
            return true
        }

        override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: UIView.noIntrinsicMetric) }
    }

    func makeUIView(context: Context) -> Control {
        let button = Control(frame: .zero)
        button.addTarget(button, action: #selector(Control.down), for: .touchDown)
        button.addTarget(button, action: #selector(Control.up), for: .touchUpInside)
        button.addTarget(button, action: #selector(Control.cancelled), for: [.touchUpOutside, .touchCancel])
        return button
    }

    func updateUIView(_ button: Control, context: Context) {
        button.model = model
        var config = UIButton.Configuration.filled()
        // Same metrics as RailButton: 17 pt icon, 9 pt title, 12 pt corners.
        config.image = UIImage(systemName: model.isListening ? "stop.fill" : "mic.fill",
                               withConfiguration: UIImage.SymbolConfiguration(pointSize: 17))
        config.imagePlacement = .top
        config.imagePadding = 3
        config.contentInsets = .zero
        config.cornerStyle = .fixed
        config.background.cornerRadius = 12
        config.title = model.finishing ? "Wait" : (model.isListening ? "Stop"
            : (model.hasFullAccess ? "Dictate" : "Full Access"))
        config.titleLineBreakMode = .byClipping
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var updated = attributes
            updated.font = .systemFont(ofSize: 9, weight: .medium)
            return updated
        }
        config.baseBackgroundColor = model.isListening ? Palette.live : Palette.brand
        config.baseForegroundColor = .white
        button.configuration = config
        button.setPulsing(model.isListening)
        button.accessibilityLabel = config.title
    }
}

// MARK: - Panels

struct ClipboardPanel: View {
    @ObservedObject var model: KeyboardModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if model.clips.isEmpty {
                    Text(model.hasFullAccess ? "Copied text shows up here." : "Clipboard history needs Allow Full Access.")
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.muted)
                        .padding(.horizontal, 8)
                }
                ForEach(model.clips) { clip in
                    Button { model.paste(clip) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 4) {
                                if clip.pinned { Image(systemName: "pin.fill").font(.system(size: 9)) }
                                Text(clip.pinned ? "Pinned" : clip.date.formatted(.relative(presentation: .named)))
                            }
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Palette.accent)
                            Text(clip.text)
                                .font(.system(size: 12, design: .monospaced))
                                .lineLimit(3)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                        .padding(10)
                        .frame(width: model.isWide ? 240 : 170, height: model.isWide ? 116 : 88, alignment: .topLeading)
                        .background(Palette.key, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .contextMenu {
                        Button(clip.pinned ? "Unpin" : "Pin") { model.togglePin(clip) }
                        Button("Remove", role: .destructive) { model.removeClip(clip) }
                    }
                }
            }
        }
        .frame(height: model.isWide ? 116 : 88)
    }
}

/// Drop-up from Edit. iOS doesn't let keyboards select text, so "all" actions
/// work on the whole field directly.
struct EditPanel: View {
    @ObservedObject var model: KeyboardModel

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                KeyButton(text: "Cut", label: "Cut selection") { model.cut() }
                KeyButton(text: "Copy", label: "Copy selection") { model.copy() }
                KeyButton(text: "Paste", label: "Paste", prominent: true) { model.paste() }
                KeyButton(text: "History", label: "Clipboard history") { model.toggle(.clipboard) }
            }
            HStack(spacing: 6) {
                KeyButton(text: "Copy all", label: "Copy all text") { model.copyAll() }
                KeyButton(text: "Cut all", label: "Cut all text") { model.cutAll() }
                RepeatKey(text: "Delete word", label: "Delete word") { model.deleteWord() }
                KeyButton(text: "Undo dictation", label: "Undo last dictation") { model.undoDictation() }
            }
            HStack(spacing: 8) {
                Text(model.status)
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                // Output style: how dictated text is cleaned up.
                Button { model.cycleStyle() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "textformat").font(.system(size: 11, weight: .semibold))
                        Text("Style: \(model.style.rawValue)").font(.system(size: 12, weight: .semibold))
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(Palette.key, in: Capsule())
                    .overlay(Capsule().strokeBorder(Palette.accent.opacity(0.5), lineWidth: 1))
                    .foregroundStyle(Palette.accent)
                }
                .buttonStyle(PressStyle())
                .disabled(model.isListening || model.finishing)
                .accessibilityLabel("Output style \(model.style.rawValue). Tap to change.")
            }
            .padding(.horizontal, 4)
            .frame(height: 28)
        }
        .frame(height: 132)
    }
}

/// Cursor and terminal keys in one place. The Shell switch decides whether the
/// arrows move the text cursor or send terminal arrow keys.
struct NavPanel: View {
    @ObservedObject var model: KeyboardModel

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                KeyButton(text: "Esc", label: "Escape", mono: true) { model.sendEscape() }
                KeyButton(text: "Tab", label: "Tab", mono: true) { model.sendTab() }
                KeyButton(text: "Ctrl", label: "Control", mono: true, on: model.ctrlArmed) { model.toggleCtrl() }
                KeyButton(text: "^C", label: "Interrupt", mono: true) { model.interrupt() }
                KeyButton(text: "Shell", label: "Arrows send terminal keys", on: model.shellArrows) { model.shellArrows.toggle() }
                KeyButton(systemImage: "return", label: "Return", prominent: true) { model.run() }
            }
            HStack(spacing: 6) {
                RepeatKey(text: "‹ Word", label: "Previous word") { model.wordLeft() }
                RepeatKey(systemImage: "arrow.left", label: "Left") { model.arrow("l") }
                RepeatKey(systemImage: "arrow.up", label: "Up") { model.arrow("u") }
                RepeatKey(systemImage: "arrow.down", label: "Down") { model.arrow("d") }
                RepeatKey(systemImage: "arrow.right", label: "Right") { model.arrow("r") }
                RepeatKey(text: "Word ›", label: "Next word") { model.wordRight() }
            }
            HStack(spacing: 6) {
                KeyButton(text: "Line start", label: "Move to line start") { model.lineStart() }
                KeyButton(text: "Line end", label: "Move to line end") { model.lineEnd() }
                KeyButton(text: "|", label: "Pipe", mono: true) { model.insert("|") }
                KeyButton(text: "~/", label: "Home", mono: true) { model.insert("~/") }
                KeyButton(text: "-", label: "Dash", mono: true) { model.insert("-") }
                KeyButton(text: "Teach", label: "Teach the word before the cursor") { model.teachWordBeforeCursor() }
            }
        }
        .frame(height: 156)
    }
}

/// Emoji keyboard: recents plus categories, scrolling sideways like the system one.
struct EmojiPanel: View {
    @ObservedObject var model: KeyboardModel
    @State private var category = 0

    private static let categories: [(icon: String, label: String, emoji: String)] = [
        ("clock", "Recent", ""),
        ("face.smiling", "Smileys", "😀😃😄😁😆😅😂🤣🥲☺️😊😇🙂🙃😉😌😍🥰😘😗😙😚😋😛😝😜🤪🤨🧐🤓😎🥸🤩🥳😏😒😞😔😟😕🙁☹️😣😖😫😩🥺😢😭😤😠😡🤬🤯😳🥵🥶😱😨😰😥😓🤗🤔🫡🤭🫢🤫🤥😶😐😑😬🙄😯😦😧😮😲🥱😴🤤😪😵🤐🥴🤢🤮🤧😷🤒🤕🤑🤠😈👿👻💀☠️👽🤖💩😺😸😹😻😼😽🙀😿😾"),
        ("hand.wave", "People", "👋🤚🖐️✋🖖👌🤌🤏✌️🤞🫰🤟🤘🤙👈👉👆🖕👇☝️🫵👍👎✊👊🤛🤜👏🙌🫶👐🤲🤝🙏✍️💅🤳💪🦾🧠🫀🫁🦷🦴👀👁️👅👄🫦👶🧒👦👧🧑👱👨🧔👩🧓👴👵🙋🙌🤷🤦🙇💁🙆🙅🧑‍💻👩‍💻👨‍💻🧑‍🚀🧑‍🍳🧑‍🎨🧑‍🔧🦸🦹🧙🧚🧛🧜🧝🧞🧟"),
        ("heart", "Hearts", "❤️🧡💛💚💙💜🖤🤍🤎💔❤️‍🔥❤️‍🩹❣️💕💞💓💗💖💘💝💟💯✨⭐🌟💫⚡🔥💥☄️🎉🎊🎈🎁🏆🥇🥈🥉🏅🎖️"),
        ("pawprint", "Nature", "🐶🐱🐭🐹🐰🦊🐻🐼🐻‍❄️🐨🐯🦁🐮🐷🐸🐵🙈🙉🙊🐔🐧🐦🐤🦆🦅🦉🦇🐺🐗🐴🦄🐝🪲🐛🦋🐌🐞🐜🪰🐢🐍🦎🐙🦑🦐🦞🦀🐡🐠🐟🐬🐳🐋🦈🐊🐅🐆🦓🦍🐘🦛🦏🐪🦒🦘🌵🎄🌲🌳🌴🌱🌿☘️🍀🍃🍂🍁🍄🌾💐🌷🌹🥀🌺🌸🌼🌻🌞🌝🌛🌚🌍🌎🌏🌙⭐☀️⛅☁️🌧️⛈️🌩️❄️☃️🌈🌊"),
        ("fork.knife", "Food", "🍏🍎🍐🍊🍋🍌🍉🍇🍓🫐🍈🍒🍑🥭🍍🥥🥝🍅🍆🥑🥦🥬🥒🌶️🫑🌽🥕🧄🧅🥔🍠🥐🥯🍞🥖🥨🧀🥚🍳🧈🥞🧇🥓🥩🍗🍖🌭🍔🍟🍕🥪🌮🌯🥗🍝🍜🍲🍛🍣🍱🥟🍤🍙🍚🍘🍥🥮🍢🍡🍧🍨🍦🥧🧁🍰🎂🍮🍭🍬🍫🍿🍩🍪🌰🥜🍯☕🍵🧃🥤🧋🍺🍻🥂🍷🥃🍸🍹🍾🧊"),
        ("sportscourt", "Activity", "⚽🏀🏈⚾🥎🎾🏐🏉🥏🎱🏓🏸🏒🏑🥍🏏⛳🏹🎣🥊🥋🛹🛼⛸️🥌🎿⛷️🏂🏋️🤸⛹️🤺🏌️🏇🧘🏄🏊🚴🚵🎮🕹️🎲♟️🎯🎳🎰🧩🎨🎬🎤🎧🎼🎹🥁🎷🎺🎸🪕🎻"),
        ("lightbulb", "Objects", "⌚📱💻⌨️🖥️🖨️🖱️💾💿📷📸📹🎥📞☎️📺📻🎙️⏱️⏰🔋🔌💡🔦🕯️🧯💸💵💰💳💎⚖️🧰🔧🔨⚒️🛠️⛏️🔩⚙️🧱🔫💣🔪🗡️🛡️🔮🧿💊💉🧬🦠🧪🌡️🧹🧺🧻🚽🛁🔑🗝️🚪🛋️🛏️🧸🎁📦📫📮📝📁📂📅📆📇📈📉📊📋📌📍📎🖇️📏📐✂️🗃️🗄️🗑️🔒🔓🔐🔏🚗🚕🚙🚌🏎️🚓🚑🚒🚚🚜🛵🏍️🚲🛴✈️🚀🛸🚁⛵🚤🚢🏠🏢🏰🗽🗼"),
        ("number", "Symbols", "✅☑️✔️❌❎➕➖➗✖️♾️‼️⁉️❓❔❕❗〰️💲⚠️🚫⛔📛🔞🚸♻️✳️❇️🔆🔅〽️🔱⚜️🔰⭕🟢🟡🟠🔴🟣🔵⚪⚫🟤🔺🔻🔸🔹🔶🔷🔳🔲▪️▫️◾◽◼️◻️🟥🟧🟨🟩🟦🟪⬛⬜🟫🔈🔇🔉🔊🔔🔕📣📢💬💭🗯️♠️♣️♥️♦️🃏🎴🀄🕐🕑🕒➡️⬅️⬆️⬇️↗️↘️↙️↖️↕️↔️🔄🔃🔀🔁🔂▶️⏸️⏹️⏺️⏭️⏮️⏩⏪🔼🔽#️⃣*️⃣0️⃣1️⃣2️⃣3️⃣4️⃣5️⃣6️⃣7️⃣8️⃣9️⃣🔟🆗🆕🆓🆒🆙🆘"),
    ]

    private var items: [String] {
        category == 0 ? model.recentEmoji : Self.categories[category].emoji.map(String.init)
    }

    var body: some View {
        VStack(spacing: 6) {
            Group {
                if items.isEmpty {
                    Text("Emoji you use show up here.")
                        .font(.system(size: 13))
                        .foregroundStyle(Palette.muted)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHGrid(rows: Array(repeating: GridItem(.fixed(38), spacing: 4), count: 4), spacing: 2) {
                            ForEach(Array(items.enumerated()), id: \.offset) { _, emoji in
                                Button { model.insertEmoji(emoji) } label: {
                                    Text(emoji).font(.system(size: 28)).frame(width: 42, height: 38)
                                }
                                .buttonStyle(PressStyle())
                                .accessibilityLabel(emoji)
                            }
                        }
                        .padding(.horizontal, 2)
                    }
                    .id(category)   // start each category at the beginning
                }
            }
            .frame(height: 4 * 38 + 3 * 4)
            HStack(spacing: 4) {
                ForEach(Self.categories.indices, id: \.self) { i in
                    Button { category = i } label: {
                        Image(systemName: Self.categories[i].icon)
                            .font(.system(size: 15, weight: .medium))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .foregroundStyle(category == i ? Palette.accent : Palette.muted)
                            .background(category == i ? Palette.keyDown : .clear, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(Self.categories[i].label)
                }
                RepeatKey(systemImage: "delete.left", label: "Delete", width: 46) { model.deleteBackward() }
            }
            .frame(height: 34)
        }
        .frame(height: 204)
        .onAppear { if model.recentEmoji.isEmpty { category = 1 } }
    }
}

struct KeysPanel: View {
    @ObservedObject var model: KeyboardModel

    private var rows: [String] {
        model.symbols
            ? ["1234567890", "-/:;()$&@\"", ".,?!'#%*+="]
            : ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
    }

    var body: some View {
        VStack(spacing: 8) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                HStack(spacing: 5) {
                    if i == 2 && !model.symbols {
                        KeyButton(systemImage: model.shifted ? "shift.fill" : "shift", label: "Shift", width: 44) { model.shifted.toggle() }
                    }
                    ForEach(Array(row), id: \.self) { ch in
                        let s = String(ch)
                        KeyButton(text: model.shifted ? s.uppercased() : s, label: s, size: 19) { model.insert(s) }
                    }
                    if i == 2 && !model.symbols {
                        RepeatKey(systemImage: "delete.left", label: "Delete", width: 44) { model.deleteBackward() }
                    }
                }
                .padding(.horizontal, i == 1 && !model.symbols ? 16 : 0)
            }
            HStack(spacing: 5) {
                KeyButton(text: model.symbols ? "ABC" : "123", label: "Switch symbols", width: 52) { model.symbols.toggle() }
                KeyButton(text: "space", label: "Space") { model.insert(" ") }
                KeyButton(text: ".", label: "Period", width: 44) { model.insert(".") }
                KeyButton(systemImage: "return", label: "Return", width: 52) { model.returnKey() }
            }
        }
        .frame(height: 4 * 50 - 8)
    }
}

// MARK: - Keys

struct RailButton: View {
    let icon: String
    let title: String
    var on = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .medium))
                    .symbolRenderingMode(.hierarchical)
                Text(title).font(.system(size: 9, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                RoundedRectangle(cornerRadius: 12)
                    .fill(on ? Palette.keyDown : Palette.key)
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(on ? Palette.accent.opacity(0.55) : .clear, lineWidth: 1))
                    .shadow(color: Palette.keyEdge, radius: 0, x: 0, y: 1)
            }
            .foregroundStyle(on ? Palette.accent : Palette.text)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(title)
    }
}

struct KeyButton: View {
    var text: String? = nil
    var systemImage: String? = nil
    let label: String
    var width: CGFloat? = nil
    var mono = false
    var size: CGFloat = 14
    var prominent = false
    var on = false
    let action: () -> Void

    init(text: String? = nil, systemImage: String? = nil, label: String, width: CGFloat? = nil,
         mono: Bool = false, size: CGFloat = 14, prominent: Bool = false, on: Bool = false,
         action: @escaping () -> Void) {
        self.text = text; self.systemImage = systemImage; self.label = label; self.width = width
        self.mono = mono; self.size = size; self.prominent = prominent; self.on = on; self.action = action
    }

    var body: some View {
        Button(action: action) {
            KeyFace(text: text, systemImage: systemImage, mono: mono, size: size, prominent: prominent, on: on)
                .frame(width: width)
                .frame(maxWidth: width == nil ? .infinity : nil, maxHeight: .infinity)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }
}

/// Repeats while held: delete and arrows.
struct RepeatKey: View {
    var text: String? = nil
    var systemImage: String? = nil
    let label: String
    var width: CGFloat? = nil
    let action: () -> Void
    @State private var timer: Timer?
    @State private var pressed = false

    var body: some View {
        KeyFace(text: text, systemImage: systemImage, mono: false, size: 14, prominent: false, on: pressed)
            .frame(width: width)
            .frame(maxWidth: width == nil ? .infinity : nil, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !pressed else { return }
                        pressed = true
                        Haptics.tap()
                        action()
                        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { _ in
                            Task { @MainActor in
                                guard pressed else { return }
                                timer = Timer.scheduledTimer(withTimeInterval: 0.07, repeats: true) { _ in
                                    Task { @MainActor in if pressed { action() } }
                                }
                            }
                        }
                    }
                    .onEnded { _ in
                        pressed = false
                        timer?.invalidate()
                        timer = nil
                    }
            )
            .onDisappear {
                pressed = false
                timer?.invalidate()
                timer = nil
            }
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { action() }
    }
}

struct KeyFace: View {
    let text: String?
    let systemImage: String?
    let mono: Bool
    let size: CGFloat
    let prominent: Bool
    let on: Bool

    var body: some View {
        Group {
            if let systemImage {
                Image(systemName: systemImage).font(.system(size: 16, weight: .medium))
            } else {
                Text(text ?? "")
                    .font(.system(size: size, weight: prominent ? .semibold : .medium,
                                  design: mono ? .monospaced : .default))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 10)
                .fill(background)
                .shadow(color: Palette.keyEdge, radius: 0, x: 0, y: 1)
        }
        .foregroundStyle(prominent ? Palette.ground : (on ? Palette.accentInk : Palette.text))
    }

    private var background: Color {
        if prominent { return Palette.text }
        if on { return Palette.accent }
        return Palette.key
    }
}

/// Quick spring and a light haptic on press.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .brightness(configuration.isPressed ? 0.06 : 0)
            .animation(.spring(response: 0.18, dampingFraction: 0.7), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, pressed in if pressed { Haptics.tap() } }
    }
}
