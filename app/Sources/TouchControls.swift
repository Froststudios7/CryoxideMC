// CryoxideMC's touch controls, laid out cleanly with customizable positions (ControlsConfig.swift),
// drawn as crisp pixel art (PixelArt.swift):
//  - Left side: virtual stick (moves to thumb on land, returns home on release; push all the way up to sprint).
//  - Right side: drag to look. Tap to hit/interact; hold still to break.
//  - Dedicated Right Click / Use button (tap to sit on cushions, interact with villagers/entities/blocks;
//    hold to eat food, draw bows, block with shields).
//  - Sneak button supporting both Hold and Toggle modes (configurable on Home Screen & Mod Settings).
//  - Floating Mod Bar with live FPS, XYZ, CPS, Sprint/Sneak status, and built-in Settings gear button.
//  - Revamped high-DPI PointerView with zero-latency touch tracking and hardware mouse support in menus.
import QuartzCore
import UIKit

enum TouchControls {
    private static var window: TouchControlsWindow?

    /// Puts the controls over the game, in the app's window scene. Once, after Start.
    static func install() {
        guard window == nil,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        else { return }
        let window = TouchControlsWindow(windowScene: scene)
        window.windowLevel = .normal + 2
        window.backgroundColor = .clear
        window.rootViewController = TouchControlsController()
        // Shown, never key: the keyboard stays with the game (chat, signs).
        window.isHidden = false
        self.window = window
        KeyboardMouse.start()
        SoftKeyboard.install()
        Orientation.turn()
    }
}

/// Takes no touches outside play except its own visible menu keys (Escape / Mod Bar):
/// the game's window below gets everything else. Never becomes key so the game keeps focus.
private final class TouchControlsWindow: UIWindow {
    override var canBecomeKey: Bool { false }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let controls = rootViewController?.view as? TouchControlsView else { return nil }
        if controls.active {
            if let modHit = controls.modBarHit(point, event: event) { return modHit }
            return super.hitTest(point, with: event)
        }
        if let pauseHit = controls.pauseButtonHit(point, event: event) { return pauseHit }
        return controls.menuKeyTakes(point) ? controls : nil
    }
}

private final class TouchControlsController: UIViewController {
    override func loadView() { view = TouchControlsView() }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }
    override var prefersStatusBarHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }
}

/// Horizon's controller buttons (bit n is its `Button::ALL[n]`).
private enum Pad: Int {
    case south = 0, east, west, north, leftBumper, rightBumper, leftTrigger, rightTrigger
    case select, start, leftStick, rightStick, up, down, left, right
    var bit: UInt32 { 1 << UInt32(rawValue) }
}

/// What a key does: a controller button, a keyboard key, Sneak (Hold/Toggle), or Right Click / Use.
private enum KeyAction {
    case pad(Pad)
    case key(UInt16)
    case sneak
    case use
}

final class TouchControlsView: UIView {
    /// In play: the controls show and take touches.
    private(set) var active = false

    private enum Role {
        case stick(origin: CGPoint)
        case look(start: CGPoint, last: CGPoint, began: TimeInterval, breaking: Bool)
        case key(ControlKey)
        case hotbar
    }
    private var roles: [ObjectIdentifier: Role] = [:]

    // What goes to the game.
    private var held: UInt32 = 0
    private var sneakLatched = false
    private var sneakHeld = false
    private var stick = CGVector.zero
    private var using: Float = 0
    private var useButtonHeld = false
    private var attacking: Float = 0
    /// A game controller's state (Controller.swift), merged with the touches.
    private var pad = Controller.State()
    private var lastFrame: CFTimeInterval = 0

    // CPS tracking (timestamps within last 1.0s).
    private var leftClickTimes: [CFTimeInterval] = []
    private var rightClickTimes: [CFTimeInterval] = []

    // The hotbar, in points: from the GUI scale and drawing size Horizon reports.
    private var hotbar = CGRect.zero
    private var slotWidth: CGFloat = 0

    private let stickBase = StickBase(diameter: 124)
    private let stickKnob = StickKnob(diameter: 54)
    private var stickRadius: CGFloat = 46
    /// Where the stick rests (customizable via ControlsConfig).
    private var stickHome = CGPoint.zero
    private let breakRing = CAShapeLayer()

    private lazy var jump = ControlKey(id: .jump, icon: PixelArt.jump, size: 80, action: .pad(.south), name: "Jump")
    private lazy var sneak = ControlKey(id: .sneak, icon: PixelArt.sneak, size: 64, action: .sneak, name: "Sneak")
    private lazy var useKey = ControlKey(id: .use, icon: PixelArt.use, size: 66, action: .use, name: "Right Click")
    private lazy var inventory = ControlKey(id: .inventory, icon: PixelArt.chest, size: 64, action: .pad(.north), name: "Inventory")
    private lazy var chat = ControlKey(id: .chat, icon: PixelArt.chat, size: 52, action: .pad(.up), name: "Chat")
    private lazy var camera = ControlKey(id: .camera, icon: PixelArt.camera, size: 52, action: .pad(.select), name: "Camera")
    private var playKeys: [ControlKey] { [jump, sneak, useKey, inventory, chat, camera] }

    /// ESC: pauses in play, closes non-pause screens over the world (hidden on Pause menu).
    private lazy var escape = ControlKey(id: .escape, icon: PixelArt.pause, size: 52, action: .key(0x29), name: "Escape")
    /// Custom CryoxideMC button shown on the Pause menu (opens Controls Editor, 10 Mouse Styles & Mods).
    private let pauseCustomizeButton = PauseCustomizeButton()
    /// Floating Mod Bar (FPS, XYZ, CPS, Sprint/Sneak, Settings gear button).
    private let modBar = ModBarView()
    /// Revamped pointer drawn in menus & title screen (supports 10 selectable styles).
    private let pointer = PointerView()

    private let tap = UIImpactFeedbackGenerator(style: .light)
    private let click = UISelectionFeedbackGenerator()
    private let thud = UIImpactFeedbackGenerator(style: .medium)
    private var link: CADisplayLink?
    /// winit's view, where the game draws.
    private weak var gameView: UIView?
    /// Watches touches on the game's window (taking none) so the pointer follows the finger
    /// with zero-frame latency.
    private let fingerWatch = FingerWatch()
    private var lastGamePointer = CGPoint.zero
    private var pointerDrivenByTouch = false
    private var lastTouch: CFTimeInterval = 0
    private var steppedAside = false
    private var lastSlot = -1
    private var modTickCounter = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isMultipleTouchEnabled = true
        alpha = 0
        for view in [stickBase, stickKnob] as [UIView] {
            addSubview(view)
        }
        playKeys.forEach(addSubview)
        breakRing.fillColor = UIColor.clear.cgColor
        breakRing.strokeColor = UIColor.white.withAlphaComponent(0.9).cgColor
        breakRing.lineWidth = 3
        breakRing.lineCap = .round
        breakRing.opacity = 0
        layer.addSublayer(breakRing)

        modBar.alpha = 0
        modBar.onOpenSettings = { ModSettingsPresenter.present(fromPause: false) }

        pauseCustomizeButton.alpha = 0
        pauseCustomizeButton.onTap = { ModSettingsPresenter.present(fromPause: true) }

        for view in [escape, pointer] as [UIView] { view.alpha = 0 }
        pointer.apply(style: ControlsConfig.shared.mouseStyle)

        // Direct zero-latency pointer tracking right on UIKit's touch callback!
        fingerWatch.onTouch = { [weak self] point, pressed in
            guard let self, !self.active, let window = self.window else { return }
            self.pointerDrivenByTouch = true
            let local = window.convert(point, from: nil)
            self.pointer.move(to: local)
            self.pointer.setPressed(pressed)
            if self.pointer.alpha < 0.99 {
                self.pointer.alpha = 1
            }
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(configChanged),
            name: .cryoxideControlsConfigChanged,
            object: nil
        )

        let link = CADisplayLink(target: self, selector: #selector(frameTick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    required init?(coder: NSCoder) { fatalError() }

    /// ESC, Mod Bar, and the pointer live on the window, so they stay properly layered while
    /// gameplay controls fade in/out.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let window, pointer.superview == nil {
            window.addSubview(escape)
            window.addSubview(pauseCustomizeButton)
            window.addSubview(modBar)
            window.addSubview(pointer)
            applyConfigLayout()
        }
    }

    @objc private func configChanged() {
        if ControlsConfig.shared.sneakMode == .hold && sneakLatched {
            sneakLatched = false
            sneak.toggled = false
            send()
        }
        pointer.apply(style: ControlsConfig.shared.mouseStyle)
        applyConfigLayout()
    }

    // MARK: Layout (driven by ControlsConfig so Home Screen layout edits apply directly)

    override func layoutSubviews() {
        super.layoutSubviews()
        applyConfigLayout()
    }

    private func applyConfigLayout() {
        let config = ControlsConfig.shared
        let safe = bounds.inset(by: safeAreaInsets)
        guard safe.width > 10, safe.height > 10 else { return }

        let buttonAlpha = CGFloat(config.buttonOpacity)

        for key in playKeys {
            let sz = config.size(for: key.controlID)
            key.bounds = CGRect(origin: .zero, size: sz)
            key.center = config.center(for: key.controlID, in: safe, viewSize: sz)
            key.alpha = buttonAlpha
        }

        let escSize = config.size(for: .escape)
        escape.bounds = CGRect(origin: .zero, size: escSize)
        escape.center = config.center(for: .escape, in: safe, viewSize: escSize)

        let stickSize = config.size(for: .stick)
        let knobDiameter = (stickSize.width * 0.435).rounded()
        stickBase.bounds = CGRect(origin: .zero, size: stickSize)
        stickKnob.bounds = CGRect(origin: .zero, size: CGSize(width: knobDiameter, height: knobDiameter))
        stickRadius = stickSize.width * 0.37
        stickHome = config.center(for: .stick, in: safe, viewSize: stickSize)
        if !roles.values.contains(where: { if case .stick = $0 { true } else { false } }) {
            stickBase.center = stickHome
            stickKnob.center = stickHome
            stickBase.alpha = buttonAlpha * 0.85
            stickKnob.alpha = buttonAlpha * 0.9
        }

        let modSize = modBar.bounds.size
        modBar.center = config.center(for: .modBar, in: safe, viewSize: modSize)

        pauseCustomizeButton.frame.origin = CGPoint(x: safe.minX + 16, y: safe.minY + 14)
    }

    func modBarHit(_ point: CGPoint, event: UIEvent?) -> UIView? {
        guard !modBar.isHidden, modBar.alpha > 0.5 else { return nil }
        let local = modBar.convert(point, from: window)
        return modBar.hitTest(local, with: event)
    }

    func pauseButtonHit(_ point: CGPoint, event: UIEvent?) -> UIView? {
        guard pauseCustomizeButton.alpha > 0.5 else { return nil }
        let local = pauseCustomizeButton.convert(point, from: window)
        return pauseCustomizeButton.hitTest(local, with: event)
    }

    // MARK: Following the game

    @objc private func frameTick() {
        var scale: UInt32 = 0, width: UInt32 = 0, height: UInt32 = 0
        let playing = cryoxide_touch_state(&scale, &width, &height)

        if gameView?.window == nil {
            gameView = SoftKeyboard.gameView()
            gameView?.backgroundColor = .black
        }
        if let gameView {
            Orientation.enforceFullscreen(on: gameView)
        }

        let pixelsPerPoint = gameView?.contentScaleFactor ?? UIScreen.main.scale
        let view = gameView.map { convert($0.bounds, from: $0) } ?? bounds
        let drawn = width > 0 && height > 0
            ? CGSize(width: CGFloat(width) / pixelsPerPoint, height: CGFloat(height) / pixelsPerPoint)
            : view.size
        let game = CGRect(x: view.midX - drawn.width / 2, y: view.midY - drawn.height / 2,
                          width: drawn.width, height: drawn.height)
        let perPoint = width > 0 ? pixelsPerPoint : 0
        if perPoint > 0, scale > 0 {
            let s = CGFloat(scale) / perPoint
            hotbar = CGRect(x: game.minX + (game.width - 182 * s) / 2, y: game.minY + CGFloat(height) / perPoint - 22 * s,
                            width: 182 * s, height: 22 * s)
            slotWidth = 20 * s
        }

        let now = CACurrentMediaTime()
        // Out of play: show the revamped cursor smoothly without lag or snap-back.
        var px: Float = 0, py: Float = 0
        let flags = cryoxide_menu_state(&px, &py)
        let overWorld = flags & 1 != 0
        let pointerShown = flags & 2 != 0 && !playing
        let isPaused = flags & 4 != 0 && !playing

        if let window = gameView?.window, fingerWatch.view !== window {
            fingerWatch.view?.removeGestureRecognizer(fingerWatch)
            window.addGestureRecognizer(fingerWatch)
        }

        if playing {
            pointerDrivenByTouch = false
            fade(pointer, in: false, duration: 0.1)
        } else {
            let gamePoint = perPoint > 0
                ? CGPoint(x: game.minX + CGFloat(px) / perPoint, y: game.minY + CGFloat(py) / perPoint)
                : .zero
            let gameMoved = hypot(gamePoint.x - lastGamePointer.x, gamePoint.y - lastGamePointer.y) > 0.75
            if gameMoved {
                lastGamePointer = gamePoint
                // Only hand pointer position back to Horizon when a hardware mouse/controller moves it
                // (not right after a touch, which avoids jump-back jitter).
                if now - fingerWatch.lastSeen > 0.25 {
                    pointerDrivenByTouch = false
                }
            }
            let fingerRecent = now - fingerWatch.lastSeen < 1.2
            let showPointer = pointerShown || fingerRecent
            fade(pointer, in: showPointer, duration: 0.12)
            if !pointerDrivenByTouch, pointerShown, perPoint > 0 {
                pointer.move(to: gamePoint)
            }
        }

        escape.setIcon(playing ? PixelArt.pause : PixelArt.back)
        let escAlpha = CGFloat(ControlsConfig.shared.buttonOpacity)
        // Hide Back button on the Pause menu (it already has "Back to Game"); show Custom button there.
        fade(escape, in: (overWorld && !isPaused) || (playing && !steppedAside), targetAlpha: escAlpha)
        fade(pauseCustomizeButton, in: isPaused, targetAlpha: 1.0)
        fade(modBar, in: playing && ControlsConfig.shared.modBarEnabled && !steppedAside, targetAlpha: 1.0)

        // Refresh Mod Bar HUD stats ~10x/second while playing.
        modTickCounter += 1
        if playing, modTickCounter % 6 == 0 {
            refreshModBar(now: now)
        }

        if playing != active { setActive(playing) }
        let dt = min(0.05, lastFrame > 0 ? now - lastFrame : 0)
        lastFrame = now
        if let state = Controller.read(playing: playing) {
            let changed = state.buttons != pad.buttons || state.move != pad.move
                || state.use != pad.use || state.attack != pad.attack
            pad = state
            if active {
                if changed { send() }
                if state.look != .zero {
                    cryoxide_touch_look(Double(state.look.dx) * 700 * dt, Double(-state.look.dy) * 700 * dt)
                }
            }
        } else if pad.buttons != 0 || pad.move != .zero || pad.use > 0 || pad.attack > 0 {
            pad = Controller.State()
            if active { send() }
        }
        if active {
            updateBreaking()
            let away = KeyboardMouse.lastUsed > lastTouch && roles.isEmpty
            if away != steppedAside {
                steppedAside = away
                UIView.animate(withDuration: away ? 0.4 : 0.2, delay: 0, options: [.beginFromCurrentState]) {
                    self.alpha = away ? 0 : 1
                }
            }
        }
    }

    private func refreshModBar(now: CFTimeInterval) {
        leftClickTimes.removeAll { now - $0 > 1.0 }
        rightClickTimes.removeAll { now - $0 > 1.0 }

        var fps: Float = 0
        var x: Double = 0, y: Double = 0, z: Double = 0
        var hasPos = false
        _ = cryoxide_hud_stats(&fps, &x, &y, &z, &hasPos)
        let coords: (Int, Int, Int)? = hasPos ? (Int(x.rounded(.down)), Int(y.rounded(.down)), Int(z.rounded(.down))) : nil

        var serverLabel: String?
        if ControlsConfig.shared.showServerBadge {
            var statusBuf = [CChar](repeating: 0, count: 32)
            var serverBuf = [CChar](repeating: 0, count: 256)
            if cryoxide_presence_state(&statusBuf, statusBuf.count, &serverBuf, serverBuf.count) {
                let st = String(cString: statusBuf)
                let srv = String(cString: serverBuf)
                if st == "server", !srv.isEmpty {
                    serverLabel = srv
                } else if st == "singleplayer" {
                    serverLabel = "Singleplayer"
                }
            }
        }

        let isSneaking = sneakHeld || sneakLatched
        let isSprinting = stickKnob.sprinting
        modBar.update(
            fps: fps,
            coords: coords,
            leftCPS: leftClickTimes.count,
            rightCPS: rightClickTimes.count,
            sprinting: isSprinting,
            sneaking: isSneaking,
            serverLabel: serverLabel
        )
        let safe = bounds.inset(by: safeAreaInsets)
        if safe.width > 10, safe.height > 10 {
            modBar.center = ControlsConfig.shared.center(for: .modBar, in: safe, viewSize: modBar.bounds.size)
        }
    }

    private func fade(_ view: UIView, in shown: Bool, targetAlpha: CGFloat = 1.0, delay: TimeInterval = 0, duration: TimeInterval = 0.2) {
        let desired = shown ? targetAlpha : 0
        guard abs(view.alpha - desired) > 0.02 else { return }
        UIView.animate(withDuration: duration, delay: shown ? delay : 0, options: [.beginFromCurrentState, .curveEaseOut]) {
            view.alpha = desired
        }
    }

    private func setActive(_ playing: Bool) {
        active = playing
        KeyboardMouse.setPlaying(playing)
        if !playing { letGoOfEverything() }
        UIView.animate(withDuration: playing ? 0.3 : 0.18, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
            self.alpha = playing && !self.steppedAside ? 1 : 0
        }
        if playing {
            tap.prepare()
            click.prepare()
        }
    }

    private func letGoOfEverything() {
        roles.removeAll()
        held = 0
        sneakHeld = false
        sneakLatched = false
        sneak.toggled = false
        useButtonHeld = false
        stick = .zero
        using = 0
        attacking = 0
        for key in playKeys { key.setPressed(false) }
        returnStick()
        breakRing.opacity = 0
        send()
    }

    private func send() {
        var buttons = held | pad.buttons
        if sneakHeld || sneakLatched {
            buttons |= Pad.rightStick.bit
        }
        if stick.dy > 0.92, abs(stick.dx) < 0.5 { buttons |= Pad.leftStick.bit } // sprint
        let move = stick == .zero ? pad.move : stick
        let effUse: Float = useButtonHeld ? 1.0 : max(using, pad.use)
        cryoxide_touch_pad(buttons, Float(move.dx), Float(move.dy), effUse, max(attacking, pad.attack))
        stickKnob.sprinting = buttons & Pad.leftStick.bit != 0
    }

    // MARK: Keys outside play

    /// ESC is showing and `point` (in the window) is on it.
    func menuKeyTakes(_ point: CGPoint) -> Bool {
        [escape].contains { $0.alpha > 0.5 && $0.frame.insetBy(dx: -10, dy: -10).contains(point) }
    }

    private func menuKey(at point: CGPoint) -> ControlKey? {
        [escape].first { $0.alpha > 0.5 && $0.frame.insetBy(dx: -10, dy: -10).contains(point) }
    }

    // MARK: Touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        lastTouch = CACurrentMediaTime()
        for touch in touches {
            let id = ObjectIdentifier(touch)
            if let window, let key = menuKey(at: touch.location(in: window)) {
                roles[id] = .key(key)
                press(key)
                continue
            }
            guard active else { continue }
            let at = touch.location(in: self)
            if let key = playKeys.first(where: { $0.frame.insetBy(dx: -8, dy: -8).contains(at) }) {
                roles[id] = .key(key)
                press(key)
            } else if hotbar.insetBy(dx: 0, dy: -8).contains(at) {
                roles[id] = .hotbar
                pickSlot(at)
            } else if at.x < bounds.width * 0.42, !roles.values.contains(where: { if case .stick = $0 { true } else { false } }) {
                let origin = stickOrigin(for: at)
                roles[id] = .stick(origin: origin)
                grabStick(at: origin)
                moveStick(origin: origin, to: at)
            } else {
                roles[id] = .look(start: at, last: at, began: touch.timestamp, breaking: false)
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard active else { return }
        for touch in touches {
            let id = ObjectIdentifier(touch)
            let at = touch.location(in: self)
            switch roles[id] {
            case .stick(let origin):
                moveStick(origin: origin, to: at)
            case .look(let start, let last, let began, let breaking):
                cryoxide_touch_look(Double(at.x - last.x), Double(at.y - last.y))
                roles[id] = .look(start: start, last: at, began: began, breaking: breaking)
            case .hotbar:
                pickSlot(at)
            case .key, .none:
                break
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        finish(touches, cancelled: false)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        finish(touches, cancelled: true)
    }

    private func finish(_ touches: Set<UITouch>, cancelled: Bool) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            switch roles.removeValue(forKey: id) {
            case .stick:
                stick = .zero
                returnStick()
                send()
            case .look(let start, let last, let began, let breaking):
                if breaking {
                    attacking = 0
                    hideBreakRing()
                    send()
                } else if !cancelled, distance(start, last) < 12, touch.timestamp - began < 0.3 {
                    useOnce()
                }
            case .key(let key):
                release(key)
            case .hotbar, .none:
                break
            }
        }
    }

    // MARK: Stick

    private func stickOrigin(for at: CGPoint) -> CGPoint {
        let r = stickBase.bounds.width / 2 + 8
        let safe = bounds.inset(by: safeAreaInsets)
        return CGPoint(x: min(max(at.x, safe.minX + r), safe.maxX - r),
                       y: min(max(at.y, safe.minY + r), safe.maxY - r))
    }

    private func grabStick(at origin: CGPoint) {
        UIView.animate(withDuration: 0.14, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) {
            self.stickBase.center = origin
            self.stickKnob.center = origin
            self.stickBase.alpha = 1
            self.stickKnob.alpha = 1
        }
    }

    private func returnStick() {
        let baseAlpha = CGFloat(ControlsConfig.shared.buttonOpacity)
        UIView.animate(withDuration: 0.28, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0, options: [.beginFromCurrentState]) {
            self.stickBase.center = self.stickHome
            self.stickKnob.center = self.stickHome
            self.stickBase.alpha = baseAlpha * 0.85
            self.stickKnob.alpha = baseAlpha * 0.9
        }
    }

    private func moveStick(origin: CGPoint, to at: CGPoint) {
        var dx = at.x - origin.x, dy = at.y - origin.y
        let length = (dx * dx + dy * dy).squareRoot()
        if length > stickRadius {
            dx *= stickRadius / length
            dy *= stickRadius / length
        }
        stickKnob.center = CGPoint(x: origin.x + dx, y: origin.y + dy)
        stick = CGVector(dx: dx / stickRadius, dy: -dy / stickRadius)
        send()
    }

    // MARK: Use and break

    /// A quick tap on the world: hits an entity under the crosshair, or uses/places on blocks.
    /// For guaranteed Right Click (sitting on cushions, villagers, eating, bows, shields), use `useKey`.
    private func useOnce() {
        let hit = cryoxide_aiming_at_entity()
        let now = CACurrentMediaTime()
        if hit {
            attacking = 1
            leftClickTimes.append(now)
        } else {
            using = 1
            rightClickTimes.append(now)
        }
        send()
        if hit { thud.impactOccurred(intensity: 0.8) } else { tap.impactOccurred(intensity: 0.6) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self else { return }
            if hit { self.attacking = 0 } else { self.using = 0 }
            self.send()
        }
    }

    private func updateBreaking() {
        let now = CACurrentMediaTime()
        for (id, role) in roles {
            guard case .look(let start, let last, let began, false) = role,
                  distance(start, last) < 12 else { continue }
            let held = now - began
            if held > 0.12 { showBreakRing(at: last, progress: min(1, (held - 0.12) / 0.18)) }
            if held >= 0.3 {
                roles[id] = .look(start: start, last: last, began: began, breaking: true)
                attacking = 1
                leftClickTimes.append(now)
                send()
                thud.impactOccurred(intensity: 0.7)
            }
        }
    }

    private func showBreakRing(at point: CGPoint, progress: Double) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        breakRing.path = UIBezierPath(arcCenter: point, radius: 26, startAngle: -.pi / 2, endAngle: 1.5 * .pi, clockwise: true).cgPath
        breakRing.strokeEnd = progress
        breakRing.opacity = Float(0.4 + 0.6 * progress)
        CATransaction.commit()
    }

    private func hideBreakRing() {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = breakRing.opacity
        fade.toValue = 0
        fade.duration = 0.2
        breakRing.opacity = 0
        breakRing.add(fade, forKey: "fade")
    }

    // MARK: Keys and hotbar

    private func press(_ key: ControlKey) {
        tap.impactOccurred()
        key.setPressed(true)
        switch key.action {
        case .pad(let pad):
            held |= pad.bit
            send()
        case .key(let usage):
            cryoxide_key(usage, true, nil)
        case .sneak:
            if ControlsConfig.shared.sneakMode == .toggle {
                sneakLatched.toggle()
                sneak.toggled = sneakLatched
            } else {
                sneakHeld = true
                sneak.toggled = true
            }
            send()
        case .use:
            useButtonHeld = true
            rightClickTimes.append(CACurrentMediaTime())
            useKey.toggled = true
            send()
        }
    }

    private func release(_ key: ControlKey) {
        key.setPressed(false)
        switch key.action {
        case .pad(let pad):
            held &= ~pad.bit
            send()
        case .key(let usage):
            cryoxide_key(usage, false, nil)
        case .sneak:
            if ControlsConfig.shared.sneakMode == .hold {
                sneakHeld = false
                sneak.toggled = false
                send()
            }
        case .use:
            useButtonHeld = false
            useKey.toggled = false
            send()
        }
    }

    private func pickSlot(_ at: CGPoint) {
        guard slotWidth > 0 else { return }
        let slot = Int(((at.x - hotbar.minX - slotWidth * 0.05) / slotWidth).rounded(.down))
        guard (0...8).contains(slot) else { return }
        if slot != lastSlot {
            lastSlot = slot
            click.selectionChanged()
        }
        cryoxide_touch_slot(UInt8(slot))
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot()
    }
}

// MARK: The look

private final class ControlKey: UIView {
    let controlID: ControlID
    let action: KeyAction
    var toggled = false {
        didSet {
            guard toggled != oldValue else { return }
            refresh()
        }
    }
    private var pressed = false
    private var icon: [String]
    private let face = PixelImageView(frame: .zero)

    init(id: ControlID, icon: [String], size: CGFloat, action: KeyAction, name: String) {
        self.controlID = id
        self.icon = icon
        self.action = action
        super.init(frame: CGRect(x: 0, y: 0, width: size, height: size))
        isUserInteractionEnabled = false
        face.frame = bounds
        face.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(face)
        accessibilityLabel = name
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    func setIcon(_ rows: [String]) {
        guard rows != icon else { return }
        icon = rows
        refresh()
    }

    func setPressed(_ on: Bool) {
        pressed = on
        refresh()
        UIView.animate(withDuration: on ? 0.05 : 0.2, delay: 0, usingSpringWithDamping: 0.72, initialSpringVelocity: 0,
                       options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.transform = on ? CGAffineTransform(scaleX: 0.93, y: 0.93) : .identity
        }
    }

    private func refresh() {
        face.image = PixelArt.tile(16, pressed: pressed, lit: toggled, icon: icon)
    }
}

private final class StickBase: PixelImageView {
    init(diameter: CGFloat) {
        super.init(frame: CGRect(x: 0, y: 0, width: diameter, height: diameter))
        image = PixelArt.stickBase(32)
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError() }
}

private final class StickKnob: PixelImageView {
    var sprinting = false {
        didSet {
            guard sprinting != oldValue else { return }
            image = PixelArt.knob(13, sprinting: sprinting)
        }
    }

    init(diameter: CGFloat) {
        super.init(frame: CGRect(x: 0, y: 0, width: diameter, height: diameter))
        image = PixelArt.knob(13, sprinting: false)
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError() }
}

/// Custom pixel-art button shown on the Pause menu so you can edit button positions,
/// pick from the 10 mouse styles, and toggle mods directly while paused.
private final class PauseCustomizeButton: UIControl {
    private let face = PixelImageView(frame: .zero)
    private let icon = PixelImageView(frame: .zero)
    private let label = UILabel()
    var onTap: (() -> Void)?

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 158, height: 42))
        face.image = PixelArt.wideTile(34, 10, pressed: false)
        icon.image = PixelArt.image(13) { put in PixelArt.stamp(PixelArt.mods, in: 13, put: put) }
        label.text = "Customize"
        label.font = .monospacedSystemFont(ofSize: 14, weight: .heavy)
        label.textColor = .white
        label.shadowColor = UIColor(white: 0.1, alpha: 1)
        label.shadowOffset = CGSize(width: 1.5, height: 1.5)

        for v in [face, icon, label] as [UIView] {
            v.isUserInteractionEnabled = false
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        NSLayoutConstraint.activate([
            face.leadingAnchor.constraint(equalTo: leadingAnchor),
            face.trailingAnchor.constraint(equalTo: trailingAnchor),
            face.topAnchor.constraint(equalTo: topAnchor),
            face.bottomAnchor.constraint(equalTo: bottomAnchor),
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 22),
            icon.heightAnchor.constraint(equalToConstant: 22),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])

        accessibilityLabel = "CryoxideMC Customize"
        addTarget(self, action: #selector(down), for: [.touchDown, .touchDragEnter])
        addTarget(self, action: #selector(up), for: [.touchDragExit, .touchCancel])
        addTarget(self, action: #selector(tapped), for: .touchUpInside)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func down() {
        face.image = PixelArt.wideTile(34, 10, pressed: true)
        UIView.animate(withDuration: 0.06) { self.transform = CGAffineTransform(scaleX: 0.95, y: 0.95) }
    }

    @objc private func up() {
        face.image = PixelArt.wideTile(34, 10, pressed: false)
        UIView.animate(withDuration: 0.1) { self.transform = .identity }
    }

    @objc private func tapped() {
        up()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onTap?()
    }
}

/// Revamped high-DPI CryoxideMC menu pointer supporting 10 selectable styles (`MouseStyle`).
private final class PointerView: UIView {
    private let mainLayer = CAShapeLayer()
    private let accentLayer = CAShapeLayer()
    private let rippleLayer = CAShapeLayer()
    private let pixelView = PixelImageView(frame: CGRect(x: 0, y: 0, width: 24, height: 24))
    private var style: MouseStyle = .classic
    private var isPressed = false
    private var normalFill: UIColor = .white

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 28, height: 28))
        isUserInteractionEnabled = false
        backgroundColor = .clear
        layer.anchorPoint = CGPoint(x: 0, y: 0)

        rippleLayer.path = UIBezierPath(arcCenter: .zero, radius: 10, startAngle: 0, endAngle: .pi * 2, clockwise: true).cgPath
        rippleLayer.fillColor = UIColor.clear.cgColor
        rippleLayer.lineWidth = 2.0
        rippleLayer.opacity = 0
        layer.addSublayer(rippleLayer)

        mainLayer.lineJoin = .round
        mainLayer.lineCap = .round
        mainLayer.shadowColor = UIColor.black.cgColor
        mainLayer.shadowOpacity = 0.55
        mainLayer.shadowOffset = CGSize(width: 0, height: 2)
        mainLayer.shadowRadius = 3
        layer.addSublayer(mainLayer)
        layer.addSublayer(accentLayer)

        pixelView.image = PixelArt.pointer()
        pixelView.isUserInteractionEnabled = false
        pixelView.isHidden = true
        addSubview(pixelView)

        apply(style: ControlsConfig.shared.mouseStyle)
    }

    required init?(coder: NSCoder) { fatalError() }

    func apply(style newStyle: MouseStyle) {
        style = newStyle
        let centered = newStyle.isCentered
        layer.anchorPoint = centered ? CGPoint(x: 0.5, y: 0.5) : CGPoint(x: 0, y: 0)
        let rippleCenter = centered ? CGPoint(x: bounds.midX, y: bounds.midY) : .zero
        rippleLayer.path = UIBezierPath(arcCenter: rippleCenter, radius: 10, startAngle: 0, endAngle: .pi * 2, clockwise: true).cgPath

        pixelView.isHidden = (newStyle != .pixel)
        mainLayer.isHidden = (newStyle == .pixel)
        accentLayer.isHidden = (newStyle == .pixel)

        switch newStyle {
        case .pixel:
            rippleLayer.strokeColor = UIColor.white.withAlphaComponent(0.9).cgColor
        case .crosshair:
            let cx = bounds.midX, cy = bounds.midY
            let p = UIBezierPath()
            p.move(to: CGPoint(x: cx - 10, y: cy))
            p.addLine(to: CGPoint(x: cx + 10, y: cy))
            p.move(to: CGPoint(x: cx, y: cy - 10))
            p.addLine(to: CGPoint(x: cx, y: cy + 10))
            mainLayer.path = p.cgPath
            mainLayer.fillColor = UIColor.clear.cgColor
            mainLayer.strokeColor = UIColor.white.cgColor
            mainLayer.lineWidth = 2.4
            let dot = UIBezierPath(ovalIn: CGRect(x: cx - 2.5, y: cy - 2.5, width: 5, height: 5))
            accentLayer.path = dot.cgPath
            accentLayer.fillColor = UIColor(red: 1.0, green: 0.58, blue: 0.14, alpha: 1).cgColor
            accentLayer.strokeColor = UIColor.black.cgColor
            accentLayer.lineWidth = 0.8
            normalFill = .clear
            rippleLayer.strokeColor = UIColor(red: 1.0, green: 0.62, blue: 0.18, alpha: 0.9).cgColor
        case .dot:
            let cx = bounds.midX, cy = bounds.midY
            let ring = UIBezierPath(ovalIn: CGRect(x: cx - 9, y: cy - 9, width: 18, height: 18))
            mainLayer.path = ring.cgPath
            mainLayer.fillColor = UIColor.white.withAlphaComponent(0.18).cgColor
            mainLayer.strokeColor = UIColor.white.cgColor
            mainLayer.lineWidth = 2.2
            let core = UIBezierPath(ovalIn: CGRect(x: cx - 2.6, y: cy - 2.6, width: 5.2, height: 5.2))
            accentLayer.path = core.cgPath
            accentLayer.fillColor = UIColor(red: 1.0, green: 0.58, blue: 0.14, alpha: 1).cgColor
            accentLayer.strokeColor = UIColor.clear.cgColor
            accentLayer.lineWidth = 0
            normalFill = UIColor.white.withAlphaComponent(0.18)
            rippleLayer.strokeColor = UIColor.white.withAlphaComponent(0.9).cgColor
        default:
            let arrow = UIBezierPath()
            arrow.move(to: CGPoint(x: 0.5, y: 0.5))
            arrow.addLine(to: CGPoint(x: 0.5, y: 20.5))
            arrow.addLine(to: CGPoint(x: 5.5, y: 15.8))
            arrow.addLine(to: CGPoint(x: 9.2, y: 23.2))
            arrow.addLine(to: CGPoint(x: 12.2, y: 21.7))
            arrow.addLine(to: CGPoint(x: 8.6, y: 14.4))
            arrow.addLine(to: CGPoint(x: 15.6, y: 14.4))
            arrow.close()

            let (fill, accent, stroke) = arrowColors(for: newStyle)
            normalFill = fill
            mainLayer.path = arrow.cgPath
            mainLayer.fillColor = fill.cgColor
            mainLayer.strokeColor = stroke.cgColor
            mainLayer.lineWidth = 1.8

            let inner = UIBezierPath()
            inner.move(to: CGPoint(x: 2.6, y: 4.5))
            inner.addLine(to: CGPoint(x: 2.6, y: 15.2))
            inner.addLine(to: CGPoint(x: 5.6, y: 12.4))
            inner.addLine(to: CGPoint(x: 10.6, y: 12.4))
            inner.close()
            accentLayer.path = inner.cgPath
            accentLayer.fillColor = accent.withAlphaComponent(0.38).cgColor
            accentLayer.strokeColor = UIColor.clear.cgColor
            accentLayer.lineWidth = 0
            rippleLayer.strokeColor = accent.withAlphaComponent(0.9).cgColor
        }
    }

    private func arrowColors(for style: MouseStyle) -> (UIColor, UIColor, UIColor) {
        switch style {
        case .diamond:
            return (UIColor(red: 0.32, green: 0.90, blue: 1.0, alpha: 1), .white, UIColor(red: 0.04, green: 0.22, blue: 0.30, alpha: 1))
        case .emerald:
            return (UIColor(red: 0.25, green: 0.92, blue: 0.45, alpha: 1), UIColor(red: 0.85, green: 1.0, blue: 0.88, alpha: 1), UIColor(red: 0.05, green: 0.24, blue: 0.10, alpha: 1))
        case .amethyst:
            return (UIColor(red: 0.74, green: 0.48, blue: 1.0, alpha: 1), UIColor(red: 0.95, green: 0.86, blue: 1.0, alpha: 1), UIColor(red: 0.20, green: 0.07, blue: 0.34, alpha: 1))
        case .gold:
            return (UIColor(red: 1.0, green: 0.84, blue: 0.22, alpha: 1), UIColor(red: 1.0, green: 0.97, blue: 0.75, alpha: 1), UIColor(red: 0.34, green: 0.20, blue: 0.02, alpha: 1))
        case .neon:
            return (UIColor(red: 0.0, green: 0.96, blue: 0.96, alpha: 1), .white, UIColor(white: 0.05, alpha: 1))
        case .ruby:
            return (UIColor(red: 0.96, green: 0.24, blue: 0.30, alpha: 1), UIColor(red: 1.0, green: 0.78, blue: 0.80, alpha: 1), UIColor(red: 0.28, green: 0.03, blue: 0.05, alpha: 1))
        default:
            return (.white, UIColor(red: 1.0, green: 0.58, blue: 0.14, alpha: 1), UIColor(white: 0.08, alpha: 0.96))
        }
    }

    func move(to point: CGPoint) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.position = point
        CATransaction.commit()
    }

    func setPressed(_ down: Bool) {
        guard down != isPressed else { return }
        isPressed = down
        if style != .pixel && style != .crosshair && style != .dot {
            mainLayer.fillColor = down
                ? UIColor(red: 1.0, green: 0.92, blue: 0.80, alpha: 1).cgColor
                : normalFill.cgColor
        }
        UIView.animate(withDuration: down ? 0.06 : 0.14, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) {
            self.transform = down ? CGAffineTransform(scaleX: 0.86, y: 0.86) : .identity
        }
        if down {
            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = 0.35
            scale.toValue = 1.45
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.85
            fade.toValue = 0.0
            let group = CAAnimationGroup()
            group.animations = [scale, fade]
            group.duration = 0.24
            group.timingFunction = CAMediaTimingFunction(name: .easeOut)
            rippleLayer.removeAllAnimations()
            rippleLayer.add(group, forKey: "clickRipple")
        }
    }
}

/// Sees where a finger is on the game's window without taking the touch from the game: it
/// never recognises, cancels or delays anything, and forwards zero-latency updates to PointerView.
private final class FingerWatch: UIGestureRecognizer {
    private(set) var location: CGPoint?
    private(set) var lastSeen: CFTimeInterval = 0
    var onTouch: ((CGPoint, Bool) -> Void)?

    init() {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    private func note(_ touches: Set<UITouch>, pressed: Bool) {
        guard let touch = touches.first else { return }
        let pt = touch.location(in: nil)
        location = pt
        lastSeen = CACurrentMediaTime()
        onTouch?(pt, pressed)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { note(touches, pressed: true) }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) { note(touches, pressed: true) }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        note(touches, pressed: false)
        state = .failed
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        note(touches, pressed: false)
        state = .failed
    }
    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}
