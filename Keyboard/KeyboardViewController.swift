import UIKit
import SwiftUI

final class KeyboardViewController: UIInputViewController {
    private var model: KeyboardModel!
    private var host: UIHostingController<KeyboardView>!
    private var heightConstraint: NSLayoutConstraint?

    override func viewDidLoad() {
        super.viewDidLoad()
        model = KeyboardModel(controller: self)
        host = UIHostingController(rootView: KeyboardView(model: model))
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        host.didMove(toParent: self)

        let h = view.heightAnchor.constraint(equalToConstant: model.preferredHeight)
        h.priority = UILayoutPriority(999)
        h.isActive = true
        heightConstraint = h
        // Glide between heights so the host app and the bottom row don't jump.
        model.onHeightChange = { [weak self] value in
            guard let self, let constraint = self.heightConstraint, constraint.constant != value else { return }
            guard self.view.window != nil, !UIAccessibility.isReduceMotionEnabled else {
                constraint.constant = value
                return
            }
            UIView.animate(withDuration: 0.22, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0,
                           options: [.beginFromCurrentState, .allowUserInteraction]) {
                constraint.constant = value
                (self.view.superview ?? self.view).layoutIfNeeded()
            }
        }

        // Foldable posture: follow the hinge when iOS reports it to the keyboard.
        #if HAS_HINGE_API
        if #available(iOS 27.1, *) {
            let hinge = UIHingeInteraction { [weak self] _, update in
                guard let self else { return }
                guard let status = update.hinge?.status else {
                    self.model.hingeChanged(nil)
                    return
                }
                switch status {
                case .closed: self.model.hingeChanged(.folded)
                case .partiallyOpen: self.model.hingeChanged(.halfFolded)
                case .fullyOpen: self.model.hingeChanged(.unfolded)
                default: self.model.hingeChanged(nil)
                }
            }
            view.addInteraction(hinge)
        }
        #endif
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        model.widthChanged(view.bounds.width)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        model.keyboardWillAppear()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        model.keyboardWillDisappear()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        model.textDidChange()
    }
}
