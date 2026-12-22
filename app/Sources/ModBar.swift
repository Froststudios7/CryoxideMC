// CryoxideMC Mod Bar & Mod Settings UI:
// - Floating HUD bar during gameplay displaying toggled mods (FPS Counter, Coordinates,
//   CPS Counter, Sprint/Sneak indicator, Server badge) with a built-in Settings gear button.
// - Tapping the Settings button opens ModSettingsView (both in-game and from the launcher)
//   to toggle mods live, switch Sneak between Hold and Toggle, or open the Controls Layout Editor.
import os
import SwiftUI
import UIKit

/// Floating in-game Mod Bar view anchored inside the TouchControls window.
final class ModBarView: UIView {
    private let stack = UIStackView()
    private let textLabel = UILabel()
    private let radialButton = UIButton(type: .system)
    private let recordButton = UIButton(type: .system)
    private let screenshotButton = UIButton(type: .system)
    private let zoomButton = UIButton(type: .system)
    private let settingsButton = UIButton(type: .system)
    private var zoomActive = false

    var onOpenSettings: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: CGRect(x: 0, y: 0, width: 180, height: 34))
        backgroundColor = UIColor(white: 0.08, alpha: 0.78)
        layer.cornerRadius = 10
        layer.borderWidth = 1.5
        layer.borderColor = UIColor(white: 0.45, alpha: 0.75).cgColor
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.45
        layer.shadowOffset = CGSize(width: 0, height: 2)
        layer.shadowRadius = 4

        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        textLabel.font = .monospacedSystemFont(ofSize: 12, weight: .bold)
        textLabel.textColor = .white
        textLabel.numberOfLines = 1
        textLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        stack.addArrangedSubview(textLabel)

        let divider = UIView()
        divider.backgroundColor = UIColor.white.withAlphaComponent(0.24)
        divider.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            divider.widthAnchor.constraint(equalToConstant: 1),
            divider.heightAnchor.constraint(equalToConstant: 16),
        ])
        stack.addArrangedSubview(divider)

        let cfg = UIImage.SymbolConfiguration(pointSize: 13, weight: .bold)
        radialButton.setImage(UIImage(systemName: "circle.grid.hex.fill", withConfiguration: cfg), for: .normal)
        radialButton.tintColor = UIColor(red: 0.45, green: 0.85, blue: 1.0, alpha: 1.0)
        radialButton.accessibilityLabel = "Quick Action Wheel"
        radialButton.addTarget(self, action: #selector(radialTapped), for: .touchUpInside)
        radialButton.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            radialButton.widthAnchor.constraint(equalToConstant: 26),
            radialButton.heightAnchor.constraint(equalToConstant: 26),
        ])
        stack.addArrangedSubview(radialButton)

        recordButton.setImage(UIImage(systemName: "record.circle", withConfiguration: cfg), for: .normal)
        recordButton.tintColor = UIColor(white: 0.90, alpha: 1.0)
        recordButton.accessibilityLabel = "Record Gameplay Clip"
        recordButton.addTarget(self, action: #selector(recordTapped), for: .touchUpInside)
        recordButton.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            recordButton.widthAnchor.constraint(equalToConstant: 26),
            recordButton.heightAnchor.constraint(equalToConstant: 26),
        ])
        stack.addArrangedSubview(recordButton)

        ClipRecorder.shared.onStateChange = { [weak self] recording in
            self?.recordButton.tintColor = recording
                ? UIColor(red: 1.0, green: 0.25, blue: 0.25, alpha: 1.0)
                : UIColor(white: 0.90, alpha: 1.0)
        }

        screenshotButton.setImage(UIImage(systemName: "camera.fill", withConfiguration: cfg), for: .normal)
        screenshotButton.tintColor = UIColor(white: 0.92, alpha: 1.0)
        screenshotButton.accessibilityLabel = "Take Screenshot"
        screenshotButton.addTarget(self, action: #selector(screenshotTapped), for: .touchUpInside)
        screenshotButton.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            screenshotButton.widthAnchor.constraint(equalToConstant: 26),
            screenshotButton.heightAnchor.constraint(equalToConstant: 26),
        ])
        stack.addArrangedSubview(screenshotButton)

        zoomButton.setImage(UIImage(systemName: "magnifyingglass", withConfiguration: cfg), for: .normal)
        zoomButton.tintColor = UIColor(red: 0.45, green: 0.80, blue: 1.0, alpha: 1.0)
        zoomButton.accessibilityLabel = "Toggle Zoom"
        zoomButton.addTarget(self, action: #selector(zoomTapped), for: .touchUpInside)
        zoomButton.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            zoomButton.widthAnchor.constraint(equalToConstant: 26),
            zoomButton.heightAnchor.constraint(equalToConstant: 26),
        ])
        stack.addArrangedSubview(zoomButton)

        settingsButton.setImage(UIImage(systemName: "gearshape.fill", withConfiguration: cfg), for: .normal)
        settingsButton.tintColor = UIColor(red: 1.0, green: 0.62, blue: 0.20, alpha: 1.0)
        settingsButton.accessibilityLabel = "Mod Settings"
        settingsButton.addTarget(self, action: #selector(settingsTapped), for: .touchUpInside)
        settingsButton.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            settingsButton.widthAnchor.constraint(equalToConstant: 26),
            settingsButton.heightAnchor.constraint(equalToConstant: 26),
        ])
        stack.addArrangedSubview(settingsButton)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])

        let tap = UITapGestureRecognizer(target: self, action: #selector(settingsTapped))
        addGestureRecognizer(tap)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func radialTapped() {
        QuickRadialPresenter.toggle()
    }

    @objc private func recordTapped() {
        ClipRecorder.shared.toggle()
    }

    @objc private func screenshotTapped() {
        CryoxideHaptics.hit()
        // HID usage 0x3B = F2 (Minecraft Java screenshot key).
        cryoxide_key(0x3B, true, nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            cryoxide_key(0x3B, false, nil)
        }
        // Subtle camera shutter flash on the button icon.
        screenshotButton.tintColor = UIColor(red: 1.0, green: 0.62, blue: 0.20, alpha: 1.0)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
            self?.screenshotButton.tintColor = UIColor(white: 0.92, alpha: 1.0)
        }
    }

    @objc private func zoomTapped() {
        zoomActive.toggle()
        CryoxideHaptics.tap()
        // HID usage 0x06 = 'C' (Horizon / OptiFine zoom key).
        cryoxide_key(0x06, zoomActive, nil)
        zoomButton.tintColor = zoomActive
            ? UIColor(red: 1.0, green: 0.62, blue: 0.20, alpha: 1.0)
            : UIColor(red: 0.45, green: 0.80, blue: 1.0, alpha: 1.0)
    }

    @objc private func settingsTapped() {
        CryoxideHaptics.tap()
        onOpenSettings?()
    }

    /// Refreshes the bar's displayed HUD items from live game stats and ControlsConfig.
    func update(
        fps: Float,
        coords: (Int, Int, Int)?,
        leftCPS: Int,
        rightCPS: Int,
        sprinting: Bool,
        sneaking: Bool,
        serverLabel: String?
    ) {
        let config = ControlsConfig.shared
        isHidden = !config.modBarEnabled
        guard config.modBarEnabled else { return }

        let attr = NSMutableAttributedString()
        let sep = NSAttributedString(
            string: "  ·  ",
            attributes: [.foregroundColor: UIColor(white: 0.55, alpha: 1)]
        )
        func appendPiece(_ text: String, color: UIColor) {
            if attr.length > 0 { attr.append(sep) }
            attr.append(NSAttributedString(string: text, attributes: [.foregroundColor: color]))
        }

        if config.showFPS {
            let rounded = Int(fps.rounded())
            let fpsColor: UIColor = rounded >= 50
                ? UIColor(red: 0.42, green: 0.94, blue: 0.52, alpha: 1)
                : (rounded >= 30
                    ? UIColor(red: 1.0, green: 0.72, blue: 0.25, alpha: 1)
                    : UIColor(red: 1.0, green: 0.38, blue: 0.38, alpha: 1))
            appendPiece("\(rounded) FPS", color: fpsColor)
        }
        if config.showCoords, let (x, y, z) = coords {
            appendPiece("\(x), \(y), \(z)", color: .white)
        }
        if config.showCPS {
            appendPiece("\(leftCPS)|\(rightCPS) CPS", color: UIColor(red: 0.65, green: 0.85, blue: 1.0, alpha: 1))
        }
        if config.showSprintSneakStatus {
            if sneaking {
                appendPiece("SNEAK", color: UIColor(red: 1.0, green: 0.66, blue: 0.24, alpha: 1))
            } else if sprinting {
                appendPiece("SPRINT", color: UIColor(red: 0.45, green: 0.85, blue: 1.0, alpha: 1))
            }
        }
        if config.showServerBadge, let server = serverLabel, !server.isEmpty {
            appendPiece(server, color: UIColor(white: 0.86, alpha: 1))
        }
        if CryoxidePrefs.miniF3Enabled {
            let thermal: (String, UIColor) = {
                switch ProcessInfo.processInfo.thermalState {
                case .nominal: return ("COOL", UIColor(red: 0.42, green: 0.94, blue: 0.52, alpha: 1))
                case .fair: return ("WARM", UIColor(red: 1.0, green: 0.78, blue: 0.28, alpha: 1))
                case .serious, .critical: return ("HOT", UIColor(red: 1.0, green: 0.36, blue: 0.36, alpha: 1))
                @unknown default: return ("OK", .white)
                }
            }()
            let freeMB = os_proc_available_memory() / (1024 * 1024)
            appendPiece("\(thermal.0) · \(freeMB)MB", color: thermal.1)
        }
        radialButton.isHidden = !CryoxidePrefs.radialWheelEnabled
        zoomButton.isHidden = !CryoxidePrefs.zoomButtonEnabled
        GyroAimManager.shared.update(playing: true)
        if attr.length == 0 {
            appendPiece("MODS", color: UIColor(red: 1.0, green: 0.66, blue: 0.24, alpha: 1))
        }

        textLabel.attributedText = attr
        let fit = systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        let scale = CGFloat(config.placement(for: .modBar).scale)
        let targetSize = CGSize(width: max(96, fit.width), height: max(32, fit.height))
        if abs(bounds.width - targetSize.width) > 1 || abs(bounds.height - targetSize.height) > 1 {
            bounds.size = targetSize
        }
        transform = CGAffineTransform(scaleX: scale, y: scale)
    }
}

/// Presents the Mod Settings sheet over the running game in its own temporary modal window
/// so the player can toggle mods without leaving their world.
enum ModSettingsPresenter {
    private static var modalWindow: UIWindow?

    static func present(fromPause: Bool = false) {
        guard modalWindow == nil,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        else { return }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .normal + 4
        window.backgroundColor = .clear
        let host = ModModalHostingController(
            rootView: ModSettingsSheet(inGame: true, fromPause: fromPause, onDismiss: { dismiss() }).tint(Brand.orange)
        )
        host.view.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        window.rootViewController = host
        window.makeKeyAndVisible()
        modalWindow = window
    }

    static func dismiss() {
        guard let window = modalWindow else { return }
        window.isHidden = true
        modalWindow = nil
        // Return focus to Horizon's window cleanly.
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for w in scene.windows where w.windowLevel == .normal && !w.isHidden {
                w.makeKeyAndVisible()
                break
            }
        }
    }
}

private final class ModModalHostingController<Content: View>: UIHostingController<Content> {
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        Orientation.supportedMask
    }
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
}

/// The Mod Settings & Customization UI (opened from the Pause menu's Custom button,
/// the Mod Bar gear button in-game, or the Launcher Home Screen).
struct ModSettingsSheet: View {
    var inGame: Bool = false
    var fromPause: Bool = false
    var onDismiss: (() -> Void)? = nil

    @Environment(\.dismiss) private var envDismiss
    @ObservedObject private var config = ControlsConfig.shared
    @State private var openControlsEditor = false
    @State private var availableMB = SetupDiag.availableMemoryMB()
    @State private var purgedRecently = false

    private func close() {
        if let onDismiss {
            onDismiss()
        } else {
            envDismiss()
        }
    }

    var body: some View {
        Group {
            if inGame {
                ZStack {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { close() }
                    NavigationStack { content }
                        .frame(maxWidth: 560, maxHeight: 440)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .stroke(Color.white.opacity(0.18), lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.45), radius: 24, y: 8)
                        .padding(16)
                }
            } else {
                NavigationStack { content }
            }
        }
        .fullScreenCover(isPresented: $openControlsEditor) {
            ControlsEditorView()
        }
    }

    private var content: some View {
        List {
            if fromPause {
                controlsSection
                mouseSection
                performanceModsSection
                modBarSection
                builtInModsSection
            } else {
                performanceModsSection
                modBarSection
                builtInModsSection
                mouseSection
                controlsSection
            }
        }
        .onAppear {
            availableMB = SetupDiag.availableMemoryMB()
        }
        .navigationTitle(fromPause ? "CryoxideMC Customize" : "CryoxideMC Mods")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { close() }
            }
        }
    }

    private var modBarSection: some View {
        Section {
            Toggle(isOn: $config.modBarEnabled) {
                modRow("Mod Bar", "Show the floating HUD bar while playing", "rectangle.topthird.inset.filled", Brand.orange)
            }
        }
    }

    private var builtInModsSection: some View {
        Section("Built-in HUD Mods") {
            Toggle(isOn: $config.showFPS) {
                modRow("FPS Counter", "Live frames per second from the engine", "speedometer", .green)
            }
            .disabled(!config.modBarEnabled)

            Toggle(isOn: $config.showCoords) {
                modRow("Coordinates (XYZ)", "Show your live X, Y, Z position", "location.north.fill", .blue)
            }
            .disabled(!config.modBarEnabled)

            Toggle(isOn: $config.showCPS) {
                modRow("CPS Counter", "Live left & right clicks per second", "cursorarrow.click.2", .cyan)
            }
            .disabled(!config.modBarEnabled)

            Toggle(isOn: $config.showSprintSneakStatus) {
                modRow("Sprint & Sneak Status", "Shows SPRINT or SNEAK badge when active", "figure.run", .orange)
            }
            .disabled(!config.modBarEnabled)

            Toggle(isOn: $config.showServerBadge) {
                modRow("Server Indicator", "Displays the server address or Singleplayer", "server.rack", .indigo)
            }
            .disabled(!config.modBarEnabled)
        }
    }

    private var mouseSection: some View {
        Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 8)], spacing: 8) {
                ForEach(MouseStyle.allCases) { style in
                    let selected = config.mouseStyle == style
                    Button {
                        config.mouseStyle = style
                        UISelectionFeedbackGenerator().selectionChanged()
                    } label: {
                        VStack(spacing: 6) {
                            MouseStylePreview(style: style)
                                .frame(width: 34, height: 34)
                            Text(style.title)
                                .font(.caption2.weight(selected ? .bold : .medium))
                                .foregroundStyle(selected ? Brand.orange : .primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(selected ? Brand.orange.opacity(0.16) : Color.primary.opacity(0.05))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(selected ? Brand.orange : Color.primary.opacity(0.08), lineWidth: selected ? 2 : 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("Mouse Cursor (10 Styles)")
        }
    }

    private var controlsSection: some View {
        Section("Touch Controls") {
            Button {
                openControlsEditor = true
            } label: {
                HStack {
                    modRow("Edit Button Positions", "Drag & resize every touch control", "hand.draw.fill", Brand.orange)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)

            HStack {
                modRow("Sneak Mode", "Choose whether Sneak holds or toggles", "figure.walk", .purple)
                Spacer()
                Picker("Sneak", selection: $config.sneakMode) {
                    ForEach(SneakMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 140)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Button Opacity").font(.subheadline.weight(.medium))
                    Spacer()
                    Text("\(Int(config.buttonOpacity * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: $config.buttonOpacity, in: 0.4...1.0, step: 0.05)
            }
        }
    }

    private var performanceModsSection: some View {
        Section {
            Toggle(isOn: $config.cryoRender) {
                modRow("CryoRender (Sodium-style)", "GPU, cave, leaf & async entity/particle culling, block-entity caching", "bolt.fill", .orange)
            }
            Toggle(isOn: $config.cryoMem) {
                modRow("CryoMem (FerriteCore-style)", "96 MB texture cap, SDR buffers & auto RAM compaction", "memorychip", .teal)
            }
            Toggle(isOn: $config.cryoDynamic) {
                modRow("CryoDynamic (Dynamic Res)", "Scales 3D world 75–100% to hold 60 FPS with a crisp HUD", "sparkles.tv", .blue)
            }
            Toggle(isOn: $config.cryoTick) {
                modRow("CryoTick (Lithium-style)", "Parallel world ticking & efficient frame pacing", "cpu", .purple)
            }
            Toggle(isOn: $config.coolMode) {
                modRow("Cool Phone Mode", "30 FPS menus, 60 FPS cap & lighter background threads", "snowflake", .cyan)
            }
            Button {
                cryoxide_memory_purge()
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                purgedRecently = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    availableMB = SetupDiag.availableMemoryMB()
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                    purgedRecently = false
                }
            } label: {
                HStack(spacing: 10) {
                    IconTile(symbol: purgedRecently ? "checkmark.circle.fill" : "trash.slash.fill",
                             color: purgedRecently ? .green : .teal,
                             size: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(purgedRecently ? "Memory Compacted!" : "Purge Memory Now")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("Frees unused chunk & allocator RAM immediately")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(availableMB) MB free")
                        .font(.caption2.monospacedDigit().weight(.bold))
                        .foregroundStyle(availableMB < 350 ? .orange : .secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                }
            }
            .buttonStyle(.plain)
        } header: {
            Text("Optimization Mods")
        } footer: {
            Text("All optimization mods apply live. CryoMem's 96 MB texture cap takes full effect from launch.")
        }
    }

    private func modRow(_ title: String, _ detail: String, _ symbol: String, _ color: Color) -> some View {
        HStack(spacing: 10) {
            IconTile(symbol: symbol, color: color, size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// Live SwiftUI preview thumbnail for each of the 10 MouseStyle options.
struct MouseStylePreview: View {
    let style: MouseStyle

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.black.opacity(0.75))
            switch style {
            case .pixel:
                Image(uiImage: PixelArt.pointer())
                    .resizable()
                    .interpolation(.none)
                    .scaledToFit()
                    .frame(width: 22, height: 22)
            case .crosshair:
                ZStack {
                    Rectangle().fill(Color.white).frame(width: 18, height: 2.2)
                    Rectangle().fill(Color.white).frame(width: 2.2, height: 18)
                    Circle().fill(Brand.orange).frame(width: 4, height: 4)
                }
            case .dot:
                ZStack {
                    Circle()
                        .stroke(Color.white, lineWidth: 2)
                        .frame(width: 18, height: 18)
                    Circle()
                        .fill(Brand.orange)
                        .frame(width: 5, height: 5)
                }
            default:
                arrowPreview(fill: arrowFill, accent: arrowAccent)
                    .frame(width: 20, height: 24)
            }
        }
    }

    private var arrowFill: Color {
        switch style {
        case .classic:  return .white
        case .diamond:  return Color(red: 0.32, green: 0.90, blue: 1.0)
        case .emerald:  return Color(red: 0.25, green: 0.92, blue: 0.45)
        case .amethyst: return Color(red: 0.74, green: 0.48, blue: 1.0)
        case .gold:     return Color(red: 1.0, green: 0.84, blue: 0.22)
        case .neon:     return Color(red: 0.0, green: 0.96, blue: 0.96)
        case .ruby:     return Color(red: 0.96, green: 0.24, blue: 0.30)
        default:        return .white
        }
    }

    private var arrowAccent: Color {
        switch style {
        case .classic:  return Brand.orange
        case .diamond:  return .white
        case .emerald:  return Color(red: 0.82, green: 1.0, blue: 0.86)
        case .amethyst: return Color(red: 0.94, green: 0.84, blue: 1.0)
        case .gold:     return Color(red: 1.0, green: 0.97, blue: 0.75)
        case .neon:     return .white
        case .ruby:     return Color(red: 1.0, green: 0.76, blue: 0.78)
        default:        return Brand.orange
        }
    }

    private func arrowPreview(fill: Color, accent: Color) -> some View {
        Canvas { ctx, size in
            var p = Path()
            p.move(to: CGPoint(x: 2, y: 2))
            p.addLine(to: CGPoint(x: 2, y: 20))
            p.addLine(to: CGPoint(x: 6.8, y: 15.6))
            p.addLine(to: CGPoint(x: 10.4, y: 22.4))
            p.addLine(to: CGPoint(x: 13.2, y: 21.0))
            p.addLine(to: CGPoint(x: 9.7, y: 14.3))
            p.addLine(to: CGPoint(x: 16.5, y: 14.3))
            p.closeSubpath()
            ctx.fill(p, with: .color(fill))
            ctx.stroke(p, with: .color(.black), lineWidth: 1.6)

            var inner = Path()
            inner.move(to: CGPoint(x: 4.2, y: 6.0))
            inner.addLine(to: CGPoint(x: 4.2, y: 15.0))
            inner.addLine(to: CGPoint(x: 7.0, y: 12.6))
            inner.addLine(to: CGPoint(x: 11.4, y: 12.6))
            inner.closeSubpath()
            ctx.fill(inner, with: .color(accent.opacity(0.42)))
        }
    }
}
