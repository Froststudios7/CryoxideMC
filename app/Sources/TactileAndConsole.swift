// CryoxideMC Tactile iOS Polish & iPad Console Mode:
// - CryoxideHaptics: crisp iPhone/iPad tactile feedback for touch actions & hotbar
// - GyroAimManager: CoreMotion gyroscope fine-aiming for bows / spyglass / camera
// - ControllerHaptics: DualSense / Xbox rumble via CoreHaptics + GCController.haptics
// - ConsoleAndTactileView: SwiftUI settings screen for Haptics, Gyro, Zoom, Mini F3 & Console Mode
import CoreHaptics
import CoreMotion
import GameController
import SwiftUI
import UIKit

enum CryoxidePrefs {
    static var hapticsEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "cryoxide.hapticsEnabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "cryoxide.hapticsEnabled") }
    }
    static var gyroAimEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: "cryoxide.gyroAimEnabled") }
        set { UserDefaults.standard.set(newValue, forKey: "cryoxide.gyroAimEnabled") }
    }
    static var gyroSensitivity: Double {
        get {
            let v = UserDefaults.standard.double(forKey: "cryoxide.gyroSensitivity")
            return v > 0 ? v : 1.0
        }
        set { UserDefaults.standard.set(newValue, forKey: "cryoxide.gyroSensitivity") }
    }
    static var zoomButtonEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "cryoxide.zoomButtonEnabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "cryoxide.zoomButtonEnabled") }
    }
    static var miniF3Enabled: Bool {
        get { UserDefaults.standard.bool(forKey: "cryoxide.miniF3Enabled") }
        set { UserDefaults.standard.set(newValue, forKey: "cryoxide.miniF3Enabled") }
    }
    static var controllerRumbleEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "cryoxide.controllerRumbleEnabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "cryoxide.controllerRumbleEnabled") }
    }
}

enum CryoxideHaptics {
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let selection = UISelectionFeedbackGenerator()

    static func tap() {
        guard CryoxidePrefs.hapticsEnabled else { return }
        light.impactOccurred()
    }

    static func hit() {
        guard CryoxidePrefs.hapticsEnabled else { return }
        medium.impactOccurred()
    }

    static func tick() {
        guard CryoxidePrefs.hapticsEnabled else { return }
        selection.selectionChanged()
    }
}

final class GyroAimManager {
    static let shared = GyroAimManager()
    private let motion = CMMotionManager()
    private var running = false

    func update(playing: Bool) {
        let want = playing && CryoxidePrefs.gyroAimEnabled && motion.isDeviceMotionAvailable
        if want && !running {
            running = true
            motion.deviceMotionUpdateInterval = 1.0 / 60.0
            motion.startDeviceMotionUpdates(to: .main) { motionData, _ in
                guard let rate = motionData?.rotationRate else { return }
                let sens = CryoxidePrefs.gyroSensitivity * 1.8
                // In landscape, rotationRate.x/y map cleanly to yaw/pitch camera deltas.
                let dx = -rate.x * sens
                let dy = rate.y * sens
                if abs(dx) > 0.04 || abs(dy) > 0.04 {
                    cryoxide_touch_look(dx, dy)
                }
            }
        } else if !want && running {
            running = false
            motion.stopDeviceMotionUpdates()
        }
    }
}

final class ControllerHaptics {
    static let shared = ControllerHaptics()
    private var engine: CHHapticEngine?
    private weak var boundController: GCController?

    func pulse(intensity: Float = 0.55, sharpness: Float = 0.5, duration: TimeInterval = 0.06) {
        guard CryoxidePrefs.controllerRumbleEnabled,
              let controller = GCController.current,
              let haptics = controller.haptics else { return }

        if boundController !== controller || engine == nil {
            boundController = controller
            engine = haptics.createEngine(withLocality: .default)
            try? engine?.start()
        }

        let event = CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
            ],
            relativeTime: 0,
            duration: duration
        )
        if let pattern = try? CHHapticPattern(events: [event], parameters: []),
           let player = try? engine?.makePlayer(with: pattern) {
            try? player.start(atTime: 0)
        }
    }
}

struct ConsoleAndTactileView: View {
    @State private var haptics = CryoxidePrefs.hapticsEnabled
    @State private var radialWheel = CryoxidePrefs.radialWheelEnabled
    @State private var thermalGuard = CryoxidePrefs.thermalGuardianEnabled
    @State private var gyro = CryoxidePrefs.gyroAimEnabled
    @State private var gyroSens = CryoxidePrefs.gyroSensitivity
    @State private var zoomBtn = CryoxidePrefs.zoomButtonEnabled
    @State private var miniF3 = CryoxidePrefs.miniF3Enabled
    @State private var rumble = CryoxidePrefs.controllerRumbleEnabled

    private var controllerName: String {
        GCController.current?.vendorName ?? "No controller connected"
    }
    private var externalDisplayConnected: Bool {
        UIScreen.screens.count > 1
    }

    var body: some View {
        List {
            Section("Tactile iOS Polish") {
                Toggle("Haptic Feedback", isOn: $haptics)
                    .onChange(of: haptics) { v in
                        CryoxidePrefs.hapticsEnabled = v
                        if v { CryoxideHaptics.tap() }
                    }
                Toggle("Mod Bar Touch Zoom Button", isOn: $zoomBtn)
                    .onChange(of: zoomBtn) { CryoxidePrefs.zoomButtonEnabled = $0 }
                Toggle("Quick Action Radial Wheel Button", isOn: $radialWheel)
                    .onChange(of: radialWheel) { CryoxidePrefs.radialWheelEnabled = $0 }
                Toggle("Auto-Thermal Guardian (iPad Protection)", isOn: $thermalGuard)
                    .onChange(of: thermalGuard) { CryoxidePrefs.thermalGuardianEnabled = $0 }
                Toggle("Mini F3 Thermal & RAM HUD", isOn: $miniF3)
                    .onChange(of: miniF3) { CryoxidePrefs.miniF3Enabled = $0 }
            }

            Section("Gyroscope Fine-Aim") {
                Toggle("Enable Gyro Aim (Bows & Spyglass)", isOn: $gyro)
                    .onChange(of: gyro) { CryoxidePrefs.gyroAimEnabled = $0 }
                if gyro {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Gyro Sensitivity")
                            Spacer()
                            Text(String(format: "%.1f×", gyroSens))
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $gyroSens, in: 0.3...3.0, step: 0.1)
                            .tint(Brand.orange)
                            .onChange(of: gyroSens) { CryoxidePrefs.gyroSensitivity = $0 }
                    }
                }
            }

            Section("iPad Console Mode & Controller") {
                HStack {
                    Label("Controller", systemImage: "gamecontroller.fill")
                    Spacer()
                    Text(controllerName)
                        .font(.caption)
                        .foregroundStyle(GCController.current != nil ? .green : .secondary)
                }
                HStack {
                    Label("External Display / HDMI", systemImage: "tv.fill")
                    Spacer()
                    Text(externalDisplayConnected ? "Connected" : "Built-in Display")
                        .font(.caption)
                        .foregroundStyle(externalDisplayConnected ? .cyan : .secondary)
                }
                Toggle("DualSense / Xbox Rumble", isOn: $rumble)
                    .onChange(of: rumble) { v in
                        CryoxidePrefs.controllerRumbleEnabled = v
                        if v { ControllerHaptics.shared.pulse(intensity: 0.7, sharpness: 0.6) }
                    }
                if GCController.current != nil {
                    Button("Test Controller Rumble") {
                        ControllerHaptics.shared.pulse(intensity: 0.85, sharpness: 0.65, duration: 0.12)
                    }
                }
            }
        }
        .navigationTitle("Tactile & Console Mode")
        .navigationBarTitleDisplayMode(.inline)
    }
}
