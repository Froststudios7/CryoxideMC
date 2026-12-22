// CryoxideMC: persistent configuration for on-screen touch button layout, Sneak mode
// (Hold vs Toggle), button opacity, and built-in Mod Bar / HUD mod toggles.
import Combine
import CoreGraphics
import Foundation

extension Notification.Name {
    static let cryoxideControlsConfigChanged = Notification.Name("cryoxide.controlsConfigChanged")
}

/// Every movable on-screen control (editable on the Home Screen before launching the game).
enum ControlID: String, CaseIterable, Identifiable, Codable {
    case stick
    case jump
    case sneak
    case use
    case inventory
    case chat
    case camera
    case escape
    case modBar

    var id: String { rawValue }

    var title: String {
        switch self {
        case .stick: return "Move Stick"
        case .jump: return "Jump"
        case .sneak: return "Sneak"
        case .use: return "Right Click"
        case .inventory: return "Inventory"
        case .chat: return "Chat"
        case .camera: return "Camera"
        case .escape: return "Pause / Back"
        case .modBar: return "Mod Bar"
        }
    }

    var baseSize: CGSize {
        switch self {
        case .stick: return CGSize(width: 124, height: 124)
        case .jump: return CGSize(width: 80, height: 80)
        case .sneak: return CGSize(width: 64, height: 64)
        case .use: return CGSize(width: 66, height: 66)
        case .inventory: return CGSize(width: 64, height: 64)
        case .chat: return CGSize(width: 52, height: 52)
        case .camera: return CGSize(width: 52, height: 52)
        case .escape: return CGSize(width: 52, height: 52)
        case .modBar: return CGSize(width: 210, height: 36)
        }
    }

    var defaultPlacement: ButtonPlacement {
        switch self {
        case .stick:     return ButtonPlacement(nx: 0.14, ny: 0.74, scale: 1.0)
        case .jump:      return ButtonPlacement(nx: 0.89, ny: 0.74, scale: 1.0)
        case .sneak:     return ButtonPlacement(nx: 0.77, ny: 0.80, scale: 1.0)
        case .use:       return ButtonPlacement(nx: 0.77, ny: 0.56, scale: 1.0)
        case .inventory: return ButtonPlacement(nx: 0.89, ny: 0.49, scale: 1.0)
        case .chat:      return ButtonPlacement(nx: 0.92, ny: 0.13, scale: 1.0)
        case .camera:    return ButtonPlacement(nx: 0.84, ny: 0.13, scale: 1.0)
        case .escape:    return ButtonPlacement(nx: 0.07, ny: 0.13, scale: 1.0)
        case .modBar:    return ButtonPlacement(nx: 0.50, ny: 0.09, scale: 1.0)
        }
    }
}

struct ButtonPlacement: Codable, Equatable {
    /// Normalized center X within the safe-area landscape rect (0...1).
    var nx: Double
    /// Normalized center Y within the safe-area landscape rect (0...1).
    var ny: Double
    /// Size multiplier (0.7...1.5).
    var scale: Double
}

enum SneakMode: String, CaseIterable, Identifiable, Codable {
    case toggle
    case hold

    var id: String { rawValue }

    var title: String {
        switch self {
        case .toggle: return "Toggle"
        case .hold: return "Hold"
        }
    }
}

/// 10 selectable menu/title mouse cursor styles.
enum MouseStyle: String, CaseIterable, Identifiable, Codable {
    case classic
    case pixel
    case diamond
    case emerald
    case amethyst
    case gold
    case neon
    case crosshair
    case dot
    case ruby

    var id: String { rawValue }

    var title: String {
        switch self {
        case .classic:   return "Cryoxide"
        case .pixel:     return "Retro Pixel"
        case .diamond:   return "Diamond"
        case .emerald:   return "Emerald"
        case .amethyst:  return "Amethyst"
        case .gold:      return "Golden"
        case .neon:      return "Neon Cyan"
        case .crosshair: return "Crosshair"
        case .dot:       return "Minimal Ring"
        case .ruby:      return "Crimson"
        }
    }

    /// True for centered reticles (hotspot at center instead of top-left tip).
    var isCentered: Bool {
        self == .crosshair || self == .dot
    }
}

private struct StoredControlsConfig: Codable {
    var placements: [String: ButtonPlacement]
    var sneakMode: SneakMode
    var buttonOpacity: Double
    var mouseStyle: MouseStyle?
    var modBarEnabled: Bool
    var showFPS: Bool
    var showCoords: Bool
    var showCPS: Bool
    var showSprintSneakStatus: Bool
    var showServerBadge: Bool
    var cryoRender: Bool?
    var cryoMem: Bool?
    var cryoDynamic: Bool?
    var cryoTick: Bool?
    var coolMode: Bool?
}

final class ControlsConfig: ObservableObject {
    static let shared = ControlsConfig()

    private static let defaultsKey = "cryoxide.controlsConfig.v1"

    @Published var placements: [ControlID: ButtonPlacement] {
        didSet { save() }
    }
    @Published var sneakMode: SneakMode {
        didSet { save() }
    }
    @Published var buttonOpacity: Double {
        didSet { save() }
    }
    @Published var mouseStyle: MouseStyle {
        didSet { save() }
    }

    // Built-in Mod Bar & HUD mod toggles
    @Published var modBarEnabled: Bool {
        didSet { save() }
    }
    @Published var showFPS: Bool {
        didSet { save() }
    }
    @Published var showCoords: Bool {
        didSet { save() }
    }
    @Published var showCPS: Bool {
        didSet { save() }
    }
    @Published var showSprintSneakStatus: Bool {
        didSet { save() }
    }
    @Published var showServerBadge: Bool {
        didSet { save() }
    }

    // Engine performance & memory optimization mods
    @Published var cryoRender: Bool {
        didSet { save() }
    }
    @Published var cryoMem: Bool {
        didSet { save() }
    }
    @Published var cryoDynamic: Bool {
        didSet { save() }
    }
    @Published var cryoTick: Bool {
        didSet { save() }
    }
    @Published var coolMode: Bool {
        didSet { save() }
    }

    /// Bitmask sent to Horizon's `cryoxide_set_optimizations`.
    var optimizationFlags: UInt32 {
        var flags: UInt32 = 0
        if cryoRender  { flags |= 1 << 0 }
        if cryoMem     { flags |= 1 << 1 }
        if cryoDynamic { flags |= 1 << 2 }
        if cryoTick    { flags |= 1 << 3 }
        if coolMode    { flags |= 1 << 4 }
        return flags
    }

    func syncOptimizationsToEngine() {
        cryoxide_set_optimizations(optimizationFlags)
    }

    private var loading = true

    private init() {
        var defaultsMap: [ControlID: ButtonPlacement] = [:]
        for id in ControlID.allCases {
            defaultsMap[id] = id.defaultPlacement
        }

        if let data = UserDefaults.standard.data(forKey: Self.defaultsKey),
           let stored = try? JSONDecoder().decode(StoredControlsConfig.self, from: data) {
            for (raw, p) in stored.placements {
                if let id = ControlID(rawValue: raw) {
                    defaultsMap[id] = ButtonPlacement(
                        nx: min(max(p.nx, 0.03), 0.97),
                        ny: min(max(p.ny, 0.05), 0.95),
                        scale: min(max(p.scale, 0.7), 1.5)
                    )
                }
            }
            placements = defaultsMap
            sneakMode = stored.sneakMode
            buttonOpacity = min(max(stored.buttonOpacity, 0.35), 1.0)
            mouseStyle = stored.mouseStyle ?? .classic
            modBarEnabled = stored.modBarEnabled
            showFPS = stored.showFPS
            showCoords = stored.showCoords
            showCPS = stored.showCPS
            showSprintSneakStatus = stored.showSprintSneakStatus
            showServerBadge = stored.showServerBadge
            cryoRender = stored.cryoRender ?? true
            cryoMem = stored.cryoMem ?? true
            cryoDynamic = stored.cryoDynamic ?? true
            cryoTick = stored.cryoTick ?? true
            coolMode = stored.coolMode ?? false
        } else {
            placements = defaultsMap
            sneakMode = .toggle
            buttonOpacity = 0.85
            mouseStyle = .classic
            modBarEnabled = true
            showFPS = true
            showCoords = false
            showCPS = false
            showSprintSneakStatus = true
            showServerBadge = false
            cryoRender = true
            cryoMem = true
            cryoDynamic = true
            cryoTick = true
            coolMode = false
        }
        loading = false
        syncOptimizationsToEngine()
    }

    func placement(for id: ControlID) -> ButtonPlacement {
        placements[id] ?? id.defaultPlacement
    }

    func size(for id: ControlID) -> CGSize {
        let s = CGFloat(placement(for: id).scale)
        let base = id.baseSize
        return CGSize(width: (base.width * s).rounded(), height: (base.height * s).rounded())
    }

    /// Computes a clamped center point in `safe` for a control of `viewSize`.
    func center(for id: ControlID, in safe: CGRect, viewSize: CGSize? = nil) -> CGPoint {
        let p = placement(for: id)
        let sz = viewSize ?? size(for: id)
        let halfW = sz.width / 2
        let halfH = sz.height / 2
        let rawX = safe.minX + safe.width * CGFloat(p.nx)
        let rawY = safe.minY + safe.height * CGFloat(p.ny)
        let minX = safe.minX + halfW + 4
        let maxX = max(minX, safe.maxX - halfW - 4)
        let minY = safe.minY + halfH + 4
        let maxY = max(minY, safe.maxY - halfH - 4)
        return CGPoint(
            x: min(max(rawX, minX), maxX),
            y: min(max(rawY, minY), maxY)
        )
    }

    func setCenter(_ point: CGPoint, for id: ControlID, in safe: CGRect, snapToGrid: Bool = false) {
        guard safe.width > 1, safe.height > 1 else { return }
        var nx = Double((point.x - safe.minX) / safe.width)
        var ny = Double((point.y - safe.minY) / safe.height)
        if snapToGrid {
            nx = (nx * 24).rounded() / 24
            ny = (ny * 14).rounded() / 14
        }
        var p = placement(for: id)
        p.nx = min(max(nx, 0.03), 0.97)
        p.ny = min(max(ny, 0.05), 0.95)
        placements[id] = p
    }

    func setScale(_ scale: Double, for id: ControlID) {
        var p = placement(for: id)
        p.scale = min(max(scale, 0.7), 1.5)
        placements[id] = p
    }

    func resetLayout() {
        var defaultsMap: [ControlID: ButtonPlacement] = [:]
        for id in ControlID.allCases {
            defaultsMap[id] = id.defaultPlacement
        }
        placements = defaultsMap
        buttonOpacity = 0.85
    }

    private func save() {
        guard !loading else { return }
        var rawMap: [String: ButtonPlacement] = [:]
        for (k, v) in placements {
            rawMap[k.rawValue] = v
        }
        let stored = StoredControlsConfig(
            placements: rawMap,
            sneakMode: sneakMode,
            buttonOpacity: buttonOpacity,
            mouseStyle: mouseStyle,
            modBarEnabled: modBarEnabled,
            showFPS: showFPS,
            showCoords: showCoords,
            showCPS: showCPS,
            showSprintSneakStatus: showSprintSneakStatus,
            showServerBadge: showServerBadge,
            cryoRender: cryoRender,
            cryoMem: cryoMem,
            cryoDynamic: cryoDynamic,
            cryoTick: cryoTick,
            coolMode: coolMode
        )
        if let data = try? JSONEncoder().encode(stored) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
        syncOptimizationsToEngine()
        NotificationCenter.default.post(name: .cryoxideControlsConfigChanged, object: nil)
    }
}
