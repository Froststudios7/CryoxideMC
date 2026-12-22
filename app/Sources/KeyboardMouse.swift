// CryoxideMC: a hardware keyboard and mouse (Bluetooth or USB, an iPad's Magic Keyboard),
// through Apple's Game Controller framework.
//
//  - Keys reach the game as a desktop keyboard's: WASD, space, shift, E, Esc, numbers, F keys,
//    and typing in chat and on signs.
//  - In play the mouse turns the view (Mouse Sensitivity applies); left attacks, right uses,
//    the middle button picks a block and the wheel steps through the hotbar. On iPad the
//    pointer is locked and hidden while you play, as on a computer, and free in menus.
//  - While a keyboard or mouse is in use the touch controls fade away; a touch brings them back.
import GameController
import ObjectiveC
import UIKit

enum KeyboardMouse {
    /// When the keyboard or mouse was last used: the touch controls step aside for a while.
    private(set) static var lastUsed: CFTimeInterval = 0
    private static var shift = false
    private static var playing = false

    /// Starts listening for a keyboard and a mouse, now and as they connect.
    static func start() {
        let center = NotificationCenter.default
        center.addObserver(forName: .GCKeyboardDidConnect, object: nil, queue: .main) { _ in attachKeyboard() }
        center.addObserver(forName: .GCMouseDidConnect, object: nil, queue: .main) { note in
            if let mouse = note.object as? GCMouse { attach(mouse) }
        }
        attachKeyboard()
        GCMouse.mice().forEach(attach)
        PointerLock.install()
    }

    /// The touch controls report play starting and stopping: the pointer locks in play.
    static func setPlaying(_ on: Bool) {
        guard on != playing else { return }
        playing = on
        PointerLock.set(on && GCMouse.current != nil)
    }

    private static func used() { lastUsed = CACurrentMediaTime() }
    /// A controller was used: the touch controls step aside as for a keyboard.
    static func noteUsed() { used() }

    // MARK: Keyboard

    private static func attachKeyboard() {
        GCKeyboard.coalesced?.keyboardInput?.keyChangedHandler = { _, _, code, pressed in
            let usage = UInt16(truncatingIfNeeded: code.rawValue)
            if usage == 0xE1 || usage == 0xE5 { shift = pressed }
            used()
            // A text field the system types into (the game's chat, with its keyboard up)
            // gets the characters and Backspace from iOS already: send only the key then.
            let typing = TextInputWatch.systemTyping
            if typing, usage == 0x2A || usage == 0x28 { return }
            let text = (pressed && !typing) ? character(usage, shift: shift) : nil
            if let text {
                text.withCString { cryoxide_key(usage, pressed, $0) }
            } else {
                cryoxide_key(usage, pressed, nil)
            }
        }
    }

    /// The character a key types, on a US layout.
    private static func character(_ usage: UInt16, shift: Bool) -> String? {
        switch usage {
        case 0x04...0x1D:
            let c = Character(UnicodeScalar(UInt8(97 + usage - 0x04)))
            return shift ? String(c).uppercased() : String(c)
        case 0x1E...0x27:
            let plain = Array("1234567890"), shifted = Array("!@#$%^&*()")
            return String((shift ? shifted : plain)[Int(usage - 0x1E)])
        case 0x2C: return " "
        default:
            let pairs: [UInt16: (String, String)] = [
                0x2D: ("-", "_"), 0x2E: ("=", "+"), 0x2F: ("[", "{"), 0x30: ("]", "}"),
                0x31: ("\\", "|"), 0x33: (";", ":"), 0x34: ("'", "\""), 0x35: ("`", "~"),
                0x36: (",", "<"), 0x37: (".", ">"), 0x38: ("/", "?"),
            ]
            return pairs[usage].map { shift ? $0.1 : $0.0 }
        }
    }

    // MARK: Mouse

    private static func attach(_ mouse: GCMouse) {
        guard let input = mouse.mouseInput else { return }
        input.mouseMovedHandler = { _, dx, dy in
            used()
            if playing {
                // Up is positive here, down in the game's turn.
                cryoxide_mouse_move(Double(dx), Double(-dy))
            } else {
                // In menus / title screen: drive Horizon's menu cursor smoothly.
                cryoxide_menu_mouse_move(Double(dx) * 1.6, Double(-dy) * 1.6)
            }
        }
        input.leftButton.pressedChangedHandler = { _, _, down in button(0, down) }
        input.rightButton?.pressedChangedHandler = { _, _, down in button(1, down) }
        input.middleButton?.pressedChangedHandler = { _, _, down in button(2, down) }
        input.scroll.valueChangedHandler = { _, x, y in
            used()
            cryoxide_mouse_wheel(Double(x), Double(y))
        }
        if playing { PointerLock.set(true) }
    }

    private static func button(_ index: UInt8, _ down: Bool) {
        used()
        if playing {
            cryoxide_mouse_button(index, down)
        } else {
            cryoxide_menu_mouse_button(index, down)
        }
    }
}

/// Whether iOS is typing into a text field of the game's (its view is first responder).
private enum TextInputWatch {
    private static weak var found: UIResponder?

    static var systemTyping: Bool {
        found = nil
        UIApplication.shared.sendAction(#selector(UIResponder.cryoxideFindFirstResponder), to: nil, from: nil, for: nil)
        return found is UIView
    }

    fileprivate static func report(_ responder: UIResponder) { found = responder }
}

extension UIResponder {
    @objc fileprivate func cryoxideFindFirstResponder() {
        TextInputWatch.report(self)
    }
}

/// The iPad pointer locked (hidden, raw movement) while you play. The game's window is the key
/// window, so its view controller (winit's) is the one iPadOS asks: it answers from here.
private enum PointerLock {
    private static var locked = false

    static func install() {
        guard let type = NSClassFromString("WinitUIViewController") else { return }
        let getter = #selector(getter: UIViewController.prefersPointerLocked)
        let block: @convention(block) (AnyObject) -> Bool = { _ in locked }
        let types = method_getTypeEncoding(class_getInstanceMethod(UIViewController.self, getter)!)
        class_replaceMethod(type, getter, imp_implementationWithBlock(block), types)
    }

    static func set(_ on: Bool) {
        guard on != locked else { return }
        locked = on
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                window.rootViewController?.setNeedsUpdateOfPrefersPointerLocked()
            }
        }
    }
}
