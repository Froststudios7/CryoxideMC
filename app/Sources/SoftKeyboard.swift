// CryoxideMC: iOS's on-screen keyboard for the game's text boxes (chat, server addresses,
// signs, searches).
// - Shows a live preview of what you're typing right above the keyboard so the keyboard never
//   hides the Minecraft chat bar or server input field.
// - In in-game chat: shows a Send button (presses Enter) plus a compact Hide button.
// - On the Server tab & other screens: shows a Close / Done button that dismisses the keyboard.
// - While sleeping in a bed: auto-dismisses so the keyboard never pops up over the bed screen.
import UIKit

enum SoftKeyboard {
    /// The keyboard is on screen.
    private(set) static var visible = false

    /// Hooks the bar onto the game's view and follows the keyboard. Once.
    static func install() {
        let center = NotificationCenter.default
        center.addObserver(forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main) { _ in
            if cryoxide_in_bed() {
                hide()
                return
            }
            visible = true
            bar?.startLiveSync()
        }
        center.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main) { _ in
            visible = false
            bar?.stopLiveSync()
        }
        // Made now, before any keyboard: making it while iOS sets the keyboard up asked for it
        // again from inside its own making (a crash: "trying to lock recursively").
        _ = accessory()
        guard let type = NSClassFromString("WinitUIView") else { return }
        let getter = #selector(getter: UIResponder.inputAccessoryView)
        let block: @convention(block) (AnyObject) -> UIView? = { _ in accessory() }
        let types = method_getTypeEncoding(class_getInstanceMethod(UIResponder.self, getter)!)
        class_replaceMethod(type, getter, imp_implementationWithBlock(block), types)
    }

    /// Brings the keyboard back to the focused text box.
    static func show() {
        guard !cryoxide_in_bed() else { return }
        gameView()?.becomeFirstResponder()
    }

    /// Puts the keyboard away; the text box keeps its focus and what's typed.
    static func hide() {
        gameView()?.resignFirstResponder()
    }

    /// Reads the live text currently inside Horizon's focused text box.
    static func liveText() -> String {
        var buf = [CChar](repeating: 0, count: 1024)
        let len = cryoxide_input_text(&buf, buf.count)
        guard len > 0 else { return "" }
        return String(cString: buf)
    }

    private static var bar: KeyboardBar?
    private static var making = false

    /// The bar, made once; nil if asked for while it's being made.
    private static func accessory() -> UIView? {
        if let bar { return bar }
        guard !making else { return nil }
        making = true
        defer { making = false }
        let made = KeyboardBar()
        bar = made
        return made
    }

    /// winit's view, the one Horizon types through.
    static func gameView() -> UIView? {
        guard let type = NSClassFromString("WinitUIView") else { return nil }
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                if let view = find(type, in: window) { return view }
            }
        }
        return nil
    }

    private static func find(_ type: AnyClass, in view: UIView) -> UIView? {
        if view.isKind(of: type) { return view }
        for sub in view.subviews {
            if let found = find(type, in: sub) { return found }
        }
        return nil
    }
}

/// The strip over the keyboard:
/// - Left (in chat): compact hide-keyboard button.
/// - Center: dark Minecraft-style live preview showing what you are typing + blinking cursor.
/// - Right: "Send" in chat (presses Enter), or "Close" on Server/menu screens (hides keyboard).
private final class KeyboardBar: UIView {
    private let dismissButton = UIControl()
    private let dismissFace = PixelImageView(frame: .zero)
    private let dismissIcon = PixelImageView(frame: .zero)
    private var dismissWidthConstraint: NSLayoutConstraint!
    private var previewLeadingConstraint: NSLayoutConstraint!

    private let previewBox = UIView()
    private let previewScroll = UIScrollView()
    private let previewLabel = UILabel()

    private let actionButton = UIControl()
    private let actionFace = PixelImageView(frame: .zero)
    private let actionLabel = UILabel()
    private let actionIcon = PixelImageView(frame: .zero)

    private var timer: Timer?
    private var isChatMode = true
    private var lastText = ""
    private var blinkOn = true
    private var tickCount = 0

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: 54))
        autoresizingMask = .flexibleWidth
        backgroundColor = UIColor(white: 0.11, alpha: 0.97)

        let topLine = UIView()
        topLine.backgroundColor = UIColor(white: 0.42, alpha: 1)
        topLine.translatesAutoresizingMaskIntoConstraints = false
        addSubview(topLine)

        // Compact hide-keyboard button (shown on the left during chat so you can close without sending).
        dismissFace.image = PixelArt.tile(16, pressed: false, lit: false, icon: [])
        dismissIcon.image = PixelArt.image(13) { put in PixelArt.stamp(PixelArt.hideKeyboard, in: 13, put: put) }
        for v in [dismissFace, dismissIcon] as [UIView] {
            v.isUserInteractionEnabled = false
            v.translatesAutoresizingMaskIntoConstraints = false
            dismissButton.addSubview(v)
        }
        dismissButton.translatesAutoresizingMaskIntoConstraints = false
        dismissButton.accessibilityLabel = "Close keyboard"
        dismissButton.addTarget(self, action: #selector(dismissDown), for: [.touchDown, .touchDragEnter])
        dismissButton.addTarget(self, action: #selector(dismissUp), for: [.touchDragExit, .touchCancel])
        dismissButton.addTarget(self, action: #selector(dismissKeyboard), for: .touchUpInside)
        addSubview(dismissButton)

        // Live typed-text preview box so you can always see what you're typing above the keyboard.
        previewBox.backgroundColor = UIColor(white: 0.05, alpha: 0.95)
        previewBox.layer.borderColor = UIColor(white: 0.35, alpha: 1).cgColor
        previewBox.layer.borderWidth = 1.5
        previewBox.layer.cornerRadius = 6
        previewBox.clipsToBounds = true
        previewBox.translatesAutoresizingMaskIntoConstraints = false
        addSubview(previewBox)

        previewScroll.showsHorizontalScrollIndicator = false
        previewScroll.showsVerticalScrollIndicator = false
        previewScroll.alwaysBounceHorizontal = false
        previewScroll.translatesAutoresizingMaskIntoConstraints = false
        previewBox.addSubview(previewScroll)

        previewLabel.font = .monospacedSystemFont(ofSize: 15, weight: .semibold)
        previewLabel.textColor = .white
        previewLabel.numberOfLines = 1
        previewLabel.translatesAutoresizingMaskIntoConstraints = false
        previewScroll.addSubview(previewLabel)

        // Right primary action button: "Send" in chat, "Close" on server/other screens.
        actionFace.image = PixelArt.wideTile(28, 10, pressed: false)
        actionLabel.font = .monospacedSystemFont(ofSize: 16, weight: .heavy)
        actionLabel.textColor = .white
        actionLabel.shadowColor = UIColor(white: 0.1, alpha: 1)
        actionLabel.shadowOffset = CGSize(width: 2, height: 2)
        for v in [actionFace, actionIcon, actionLabel] as [UIView] {
            v.isUserInteractionEnabled = false
            v.translatesAutoresizingMaskIntoConstraints = false
            actionButton.addSubview(v)
        }
        actionButton.translatesAutoresizingMaskIntoConstraints = false
        actionButton.addTarget(self, action: #selector(pressDown), for: [.touchDown, .touchDragEnter])
        actionButton.addTarget(self, action: #selector(pressUp), for: [.touchDragExit, .touchCancel])
        actionButton.addTarget(self, action: #selector(actionTapped), for: .touchUpInside)
        addSubview(actionButton)

        dismissWidthConstraint = dismissButton.widthAnchor.constraint(equalToConstant: 40)
        previewLeadingConstraint = previewBox.leadingAnchor.constraint(equalTo: dismissButton.trailingAnchor, constant: 8)

        NSLayoutConstraint.activate([
            topLine.topAnchor.constraint(equalTo: topAnchor),
            topLine.leadingAnchor.constraint(equalTo: leadingAnchor),
            topLine.trailingAnchor.constraint(equalTo: trailingAnchor),
            topLine.heightAnchor.constraint(equalToConstant: 2),

            dismissButton.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 10),
            dismissButton.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 1),
            dismissWidthConstraint,
            dismissButton.heightAnchor.constraint(equalToConstant: 40),
            dismissFace.leadingAnchor.constraint(equalTo: dismissButton.leadingAnchor),
            dismissFace.trailingAnchor.constraint(equalTo: dismissButton.trailingAnchor),
            dismissFace.topAnchor.constraint(equalTo: dismissButton.topAnchor),
            dismissFace.bottomAnchor.constraint(equalTo: dismissButton.bottomAnchor),
            dismissIcon.centerXAnchor.constraint(equalTo: dismissButton.centerXAnchor),
            dismissIcon.centerYAnchor.constraint(equalTo: dismissButton.centerYAnchor),
            dismissIcon.widthAnchor.constraint(equalToConstant: 24),
            dismissIcon.heightAnchor.constraint(equalToConstant: 24),

            previewLeadingConstraint,
            previewBox.trailingAnchor.constraint(equalTo: actionButton.leadingAnchor, constant: -10),
            previewBox.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 1),
            previewBox.heightAnchor.constraint(equalToConstant: 38),

            previewScroll.leadingAnchor.constraint(equalTo: previewBox.leadingAnchor, constant: 10),
            previewScroll.trailingAnchor.constraint(equalTo: previewBox.trailingAnchor, constant: -10),
            previewScroll.topAnchor.constraint(equalTo: previewBox.topAnchor),
            previewScroll.bottomAnchor.constraint(equalTo: previewBox.bottomAnchor),

            previewLabel.leadingAnchor.constraint(equalTo: previewScroll.contentLayoutGuide.leadingAnchor),
            previewLabel.trailingAnchor.constraint(equalTo: previewScroll.contentLayoutGuide.trailingAnchor),
            previewLabel.topAnchor.constraint(equalTo: previewScroll.contentLayoutGuide.topAnchor),
            previewLabel.bottomAnchor.constraint(equalTo: previewScroll.contentLayoutGuide.bottomAnchor),
            previewLabel.heightAnchor.constraint(equalTo: previewScroll.frameLayoutGuide.heightAnchor),

            actionButton.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -10),
            actionButton.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 1),
            actionButton.widthAnchor.constraint(equalToConstant: 114),
            actionButton.heightAnchor.constraint(equalToConstant: 40),
            actionFace.leadingAnchor.constraint(equalTo: actionButton.leadingAnchor),
            actionFace.trailingAnchor.constraint(equalTo: actionButton.trailingAnchor),
            actionFace.topAnchor.constraint(equalTo: actionButton.topAnchor),
            actionFace.bottomAnchor.constraint(equalTo: actionButton.bottomAnchor),
            actionIcon.leadingAnchor.constraint(equalTo: actionButton.leadingAnchor, constant: 12),
            actionIcon.centerYAnchor.constraint(equalTo: actionButton.centerYAnchor),
            actionIcon.widthAnchor.constraint(equalToConstant: 24),
            actionIcon.heightAnchor.constraint(equalToConstant: 24),
            actionLabel.leadingAnchor.constraint(equalTo: actionIcon.trailingAnchor, constant: 8),
            actionLabel.centerYAnchor.constraint(equalTo: actionButton.centerYAnchor),
        ])

        applyMode(chat: true)
        renderPreview(text: "")
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: 54) }

    func startLiveSync() {
        stopLiveSync()
        tickCount = 0
        blinkOn = true
        syncFromGame()
        let t = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            self?.syncFromGame()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stopLiveSync() {
        timer?.invalidate()
        timer = nil
    }

    private func syncFromGame() {
        if cryoxide_in_bed() {
            SoftKeyboard.hide()
            return
        }
        let ctx = cryoxide_input_context()
        let chat = (ctx == 1)
        if chat != isChatMode {
            applyMode(chat: chat)
        }
        tickCount += 1
        let blinkChanged = (tickCount % 10 == 0)
        if blinkChanged { blinkOn.toggle() }
        let live = SoftKeyboard.liveText()
        if live != lastText || blinkChanged {
            lastText = live
            renderPreview(text: live)
        }
    }

    private func applyMode(chat: Bool) {
        isChatMode = chat
        if chat {
            actionIcon.image = PixelArt.image(13) { put in PixelArt.stamp(PixelArt.send, in: 13, put: put) }
            actionLabel.text = "Send"
            actionButton.accessibilityLabel = "Send chat message"
            dismissButton.isHidden = false
            dismissWidthConstraint.constant = 40
            previewLeadingConstraint.constant = 8
        } else {
            actionIcon.image = PixelArt.image(13) { put in PixelArt.stamp(PixelArt.hideKeyboard, in: 13, put: put) }
            actionLabel.text = "Close"
            actionButton.accessibilityLabel = "Close keyboard"
            dismissButton.isHidden = true
            dismissWidthConstraint.constant = 0
            previewLeadingConstraint.constant = 0
        }
        renderPreview(text: lastText)
    }

    private func renderPreview(text: String) {
        let caret = blinkOn ? "_" : " "
        if text.isEmpty {
            let placeholder = isChatMode ? "Type in chat…" : "Type here…"
            let attr = NSMutableAttributedString(
                string: placeholder,
                attributes: [.foregroundColor: UIColor(white: 0.55, alpha: 1)]
            )
            if blinkOn {
                attr.insert(NSAttributedString(string: "|", attributes: [.foregroundColor: UIColor.systemOrange]), at: 0)
            }
            previewLabel.attributedText = attr
        } else {
            let attr = NSMutableAttributedString(
                string: text,
                attributes: [.foregroundColor: UIColor.white]
            )
            attr.append(NSAttributedString(
                string: caret,
                attributes: [.foregroundColor: UIColor.systemOrange]
            ))
            previewLabel.attributedText = attr
        }
        previewScroll.layoutIfNeeded()
        let maxOffset = max(0, previewScroll.contentSize.width - previewScroll.bounds.width)
        if maxOffset > 0 {
            previewScroll.setContentOffset(CGPoint(x: maxOffset, y: 0), animated: false)
        }
    }

    @objc private func dismissDown() {
        dismissFace.image = PixelArt.tile(16, pressed: true, lit: false, icon: [])
    }

    @objc private func dismissUp() {
        dismissFace.image = PixelArt.tile(16, pressed: false, lit: false, icon: [])
    }

    @objc private func dismissKeyboard() {
        dismissUp()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        SoftKeyboard.hide()
    }

    @objc private func pressDown() {
        actionFace.image = PixelArt.wideTile(28, 10, pressed: true)
        UIView.animate(withDuration: 0.06) { self.actionButton.transform = CGAffineTransform(translationX: 0, y: 3) }
    }

    @objc private func pressUp() {
        actionFace.image = PixelArt.wideTile(28, 10, pressed: false)
        UIView.animate(withDuration: 0.08) { self.actionButton.transform = .identity }
    }

    @objc private func actionTapped() {
        pressUp()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if isChatMode {
            // In chat: press Enter to send the chat message.
            cryoxide_key(0x28, true, nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { cryoxide_key(0x28, false, nil) }
        } else {
            // On the Server tab & other screens: close the keyboard cleanly.
            SoftKeyboard.hide()
        }
    }
}
