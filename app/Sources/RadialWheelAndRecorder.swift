// CryoxideMC Quick Action Radial Wheel, ReplayKit Clip Recorder, and Auto-Thermal Guardian.
import ReplayKit
import SwiftUI
import UIKit

extension CryoxidePrefs {
    static var radialWheelEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "cryoxide.radialWheelEnabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "cryoxide.radialWheelEnabled") }
    }
    static var thermalGuardianEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "cryoxide.thermalGuardianEnabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "cryoxide.thermalGuardianEnabled") }
    }
}

// MARK: 1. One-Thumb Quick Action Radial Wheel (Optional Control)

enum QuickRadialPresenter {
    private static var wheelWindow: UIWindow?

    static func toggle() {
        if wheelWindow != nil {
            dismiss()
            return
        }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let win = UIWindow(windowScene: scene)
        win.windowLevel = .normal + 5
        win.backgroundColor = .clear
        let host = UIHostingController(rootView: QuickRadialWheelView { dismiss() })
        host.view.backgroundColor = .clear
        win.rootViewController = host
        win.makeKeyAndVisible()
        wheelWindow = win
        CryoxideHaptics.tap()
    }

    static func dismiss() {
        wheelWindow?.isHidden = true
        wheelWindow = nil
    }
}

private struct RadialActionItem: Identifiable {
    let id = UUID()
    let title: String
    let icon: String
    let hidUsage: UInt16
    let tint: Color
}

private struct QuickRadialWheelView: View {
    let onClose: () -> Void

    private let items: [RadialActionItem] = [
        RadialActionItem(title: "Offhand", icon: "arrow.left.arrow.right", hidUsage: 0x09, tint: .cyan),     // F
        RadialActionItem(title: "Drop", icon: "arrow.down.to.line", hidUsage: 0x14, tint: .orange),          // Q
        RadialActionItem(title: "Camera", icon: "video.fill", hidUsage: 0x3E, tint: .purple),                // F5
        RadialActionItem(title: "Players", icon: "person.3.fill", hidUsage: 0x2B, tint: .green),             // Tab
        RadialActionItem(title: "Hide HUD", icon: "eye.slash.fill", hidUsage: 0x3A, tint: .yellow),          // F1
        RadialActionItem(title: "Screenshot", icon: "camera.fill", hidUsage: 0x3B, tint: .pink),             // F2
    ]

    var body: some View {
        ZStack {
            Color.black.opacity(0.38)
                .ignoresSafeArea()
                .onTapGesture { onClose() }

            ZStack {
                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: 248, height: 248)
                    .overlay(Circle().stroke(Color.white.opacity(0.22), lineWidth: 1.5))
                    .shadow(color: .black.opacity(0.45), radius: 18)

                ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                    let angle = (Double(idx) / Double(items.count)) * (.pi * 2.0) - (.pi / 2.0)
                    let r: CGFloat = 82
                    Button {
                        triggerKey(item.hidUsage)
                        onClose()
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: item.icon)
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(item.tint)
                            Text(item.title)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white)
                        }
                        .frame(width: 66, height: 54)
                        .background(Color.black.opacity(0.42), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .offset(x: cos(angle) * r, y: sin(angle) * r)
                }

                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.headline.bold())
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Brand.orange, in: Circle())
                }
            }
        }
    }

    private func triggerKey(_ usage: UInt16) {
        CryoxideHaptics.hit()
        cryoxide_key(usage, true, nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            cryoxide_key(usage, false, nil)
        }
    }
}

// MARK: 2. Built-In ReplayKit Clip Recorder

final class ClipRecorder: NSObject, RPPreviewViewControllerDelegate {
    static let shared = ClipRecorder()
    private(set) var isRecording = false
    var onStateChange: ((Bool) -> Void)?

    func toggle() {
        let recorder = RPScreenRecorder.shared()
        if isRecording {
            recorder.stopRecording { [weak self] preview, error in
                DispatchQueue.main.async {
                    self?.isRecording = false
                    self?.onStateChange?(false)
                    CryoxideHaptics.tap()
                    if let preview, error == nil {
                        preview.previewControllerDelegate = self
                        Self.topViewController()?.present(preview, animated: true)
                    }
                }
            }
        } else {
            guard recorder.isAvailable else { return }
            recorder.isMicrophoneEnabled = false
            recorder.startRecording { [weak self] error in
                DispatchQueue.main.async {
                    if error == nil {
                        self?.isRecording = true
                        self?.onStateChange?(true)
                        CryoxideHaptics.hit()
                    }
                }
            }
        }
    }

    func previewControllerDidFinish(_ previewController: RPPreviewViewController) {
        previewController.dismiss(animated: true)
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let root = scenes.flatMap(\.windows).first(where: { $0.isKeyWindow })?.rootViewController
            ?? scenes.flatMap(\.windows).first?.rootViewController
        var top = root
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}

// MARK: 3. Auto-Thermal Guardian (Protects Older iPads & Long Sessions)

final class ThermalGuardian {
    static let shared = ThermalGuardian()
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { _ in
            guard CryoxidePrefs.thermalGuardianEnabled else { return }
            let state = ProcessInfo.processInfo.thermalState
            if state == .serious || state == .critical {
                // Compact caches + enable Cool Mode optimization flag (bit 4) automatically.
                cryoxide_memory_purge()
                var flags: UInt32 = 0b10000 // Cool Mode
                let cfg = ControlsConfig.shared
                if cfg.cryoRender { flags |= 1 << 0 }
                if cfg.cryoMem { flags |= 1 << 1 }
                if cfg.cryoDynamic { flags |= 1 << 2 }
                if cfg.cryoTick { flags |= 1 << 3 }
                cryoxide_set_optimizations(flags)
            }
        }

        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { _ in
            guard CryoxidePrefs.thermalGuardianEnabled else { return }
            cryoxide_memory_purge()
        }
    }
}
