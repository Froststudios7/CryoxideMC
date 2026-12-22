// CryoxideMC: game controllers (Xbox, PlayStation, MFi) through Game Controller. In play the
// controller drives Horizon's own controller input, merged with the touch controls, so every
// button follows the game's controller bindings: A jump, Y inventory, LT use, RT attack,
// L3 sprint, R3 sneak, View camera, Menu pause, bumpers the hotbar, the d-pad chat, pick
// and drop. The right stick looks around. In menus, B goes back (Esc); the rest is touch.
import GameController
import QuartzCore

enum Controller {
    /// What the controller holds now, in the touch controls' terms.
    struct State {
        var buttons: UInt32 = 0
        var move = CGVector.zero
        var look = CGVector.zero
        var use: Float = 0
        var attack: Float = 0
    }

    private static var eastWasDown = false
    private static var attackWasDown = false
    private static var useWasDown = false

    static var connected: Bool { GCController.current?.extendedGamepad != nil }

    /// The controller's state, or nil with none connected. `playing`: out of play, B is Esc.
    static func read(playing: Bool) -> State? {
        guard let pad = GCController.current?.extendedGamepad else { return nil }
        var s = State()
        func bit(_ on: Bool, _ n: Int) { if on { s.buttons |= 1 << UInt32(n) } }
        // Horizon's Button::ALL order.
        bit(pad.buttonA.isPressed, 0)
        bit(pad.buttonB.isPressed, 1)
        bit(pad.buttonX.isPressed, 2)
        bit(pad.buttonY.isPressed, 3)
        bit(pad.leftShoulder.isPressed, 4)
        bit(pad.rightShoulder.isPressed, 5)
        bit(pad.buttonOptions?.isPressed ?? false, 8)
        bit(pad.buttonMenu.isPressed, 9)
        bit(pad.leftThumbstickButton?.isPressed ?? false, 10)
        bit(pad.rightThumbstickButton?.isPressed ?? false, 11)
        bit(pad.dpad.up.isPressed, 12)
        bit(pad.dpad.down.isPressed, 13)
        bit(pad.dpad.left.isPressed, 14)
        bit(pad.dpad.right.isPressed, 15)
        s.move = deadZone(pad.leftThumbstick.xAxis.value, pad.leftThumbstick.yAxis.value)
        s.look = deadZone(pad.rightThumbstick.xAxis.value, pad.rightThumbstick.yAxis.value)
        s.use = pad.leftTrigger.value
        s.attack = pad.rightTrigger.value
        let attackNow = s.attack > 0.35
        let useNow = s.use > 0.35
        if playing {
            if attackNow && !attackWasDown {
                ControllerHaptics.shared.pulse(intensity: 0.55, sharpness: 0.65, duration: 0.05)
            }
            if useNow && !useWasDown {
                ControllerHaptics.shared.pulse(intensity: 0.35, sharpness: 0.4, duration: 0.04)
            }
        }
        attackWasDown = attackNow
        useWasDown = useNow
        GyroAimManager.shared.update(playing: playing)
        if s.buttons != 0 || s.move != .zero || s.look != .zero || s.use > 0.1 || s.attack > 0.1 {
            KeyboardMouse.noteUsed()
        }
        // Out of play: B is Esc (closes the inventory, a chest, the pause menu).
        let east = pad.buttonB.isPressed
        if !playing, east != eastWasDown { cryoxide_key(0x29, east, nil) }
        eastWasDown = east
        return s
    }

    private static func deadZone(_ x: Float, _ y: Float) -> CGVector {
        let length = (x * x + y * y).squareRoot()
        guard length > 0.15 else { return .zero }
        let k = min(1, (length - 0.15) / 0.85) / length
        return CGVector(dx: CGFloat(x * k), dy: CGFloat(y * k))
    }
}
