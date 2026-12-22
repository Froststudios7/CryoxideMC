// CryoxideMC: the launcher turns with the phone, upright or sideways; the game is landscape
// full-screen only. At Start every window controller switches to landscape, hides system chrome,
// and forces winit's view & Metal layer to fill the full screen immediately (no tilting needed).
import ObjectiveC
import QuartzCore
import UIKit

enum Orientation {
    private(set) static var landscapeOnly = false
    private static var swizzled = false

    static var supportedMask: UIInterfaceOrientationMask {
        landscapeOnly ? .landscape : .allButUpsideDown
    }

    /// Patches winit's view controller so it enforces landscape, hides the status bar and home
    /// indicator, and defers system screen-edge gestures.
    static func installWinitHooks() {
        guard !swizzled, let type = NSClassFromString("WinitUIViewController") else { return }
        swizzled = true

        let orientSel = #selector(getter: UIViewController.supportedInterfaceOrientations)
        if let method = class_getInstanceMethod(UIViewController.self, orientSel) {
            let block: @convention(block) (AnyObject) -> UInt = { _ in
                Orientation.supportedMask.rawValue
            }
            class_replaceMethod(type, orientSel, imp_implementationWithBlock(block), method_getTypeEncoding(method))
        }

        let statusSel = #selector(getter: UIViewController.prefersStatusBarHidden)
        if let method = class_getInstanceMethod(UIViewController.self, statusSel) {
            let block: @convention(block) (AnyObject) -> Bool = { _ in true }
            class_replaceMethod(type, statusSel, imp_implementationWithBlock(block), method_getTypeEncoding(method))
        }

        let homeSel = #selector(getter: UIViewController.prefersHomeIndicatorAutoHidden)
        if let method = class_getInstanceMethod(UIViewController.self, homeSel) {
            let block: @convention(block) (AnyObject) -> Bool = { _ in true }
            class_replaceMethod(type, homeSel, imp_implementationWithBlock(block), method_getTypeEncoding(method))
        }

        let edgeSel = #selector(getter: UIViewController.preferredScreenEdgesDeferringSystemGestures)
        if let method = class_getInstanceMethod(UIViewController.self, edgeSel) {
            let block: @convention(block) (AnyObject) -> UInt = { _ in UIRectEdge.all.rawValue }
            class_replaceMethod(type, edgeSel, imp_implementationWithBlock(block), method_getTypeEncoding(method))
        }
    }

    /// From Start on: landscape only. Turns the screen now if the phone is upright, and calls
    /// `ready` once the scene is landscape (or after a brief timeout) so Horizon creates its
    /// Metal surface directly at full landscape size.
    static func lockToLandscape(ready: (() -> Void)? = nil) {
        landscapeOnly = true
        installWinitHooks()
        turn()
        guard let ready else { return }
        if isLandscape() {
            ready()
            return
        }
        waitForLandscape(attemptsLeft: 8, ready: ready)
    }

    private static func isLandscape() -> Bool {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            return true
        }
        return scene.interfaceOrientation.isLandscape || scene.coordinateSpace.bounds.width > scene.coordinateSpace.bounds.height
    }

    private static func waitForLandscape(attemptsLeft: Int, ready: @escaping () -> Void) {
        if isLandscape() || attemptsLeft <= 0 {
            turn()
            ready()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
            waitForLandscape(attemptsLeft: attemptsLeft - 1, ready: ready)
        }
    }

    /// Asks the scene to turn sideways and every window's controller to recheck.
    static func turn() {
        guard landscapeOnly else { return }
        installWinitHooks()
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
                window.rootViewController?.setNeedsStatusBarAppearanceUpdate()
                window.rootViewController?.setNeedsUpdateOfHomeIndicatorAutoHidden()
                window.rootViewController?.setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
            }
            if !scene.interfaceOrientation.isLandscape {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscape)) { error in
                    Log.write("Couldn't turn to landscape: \(error.localizedDescription)", file: "app.txt")
                }
            }
        }
    }

    /// Forces Horizon's UIWindow, WinitUIView, and CAMetalLayer to fill the entire landscape
    /// screen edge-to-edge so no black bars or portrait boxes appear.
    static func enforceFullscreen(on gameView: UIView) {
        if let window = gameView.window, let scene = window.windowScene {
            let targetBounds = scene.coordinateSpace.bounds
            if targetBounds.width > 0, targetBounds.height > 0 {
                if window.frame.size != targetBounds.size {
                    window.frame = targetBounds
                }
                if gameView.superview === window || gameView.superview === window.rootViewController?.view {
                    if gameView.frame.size != targetBounds.size {
                        gameView.frame = CGRect(origin: .zero, size: targetBounds.size)
                        gameView.setNeedsLayout()
                        gameView.layoutIfNeeded()
                    }
                }
            }
        }
        let layers = [gameView.layer] + (gameView.layer.sublayers ?? [])
        for case let metal as CAMetalLayer in layers {
            if metal.frame.size != gameView.bounds.size {
                metal.frame = gameView.bounds
            }
            if metal.contentsGravity != .resize {
                metal.contentsGravity = .resize
            }
            if metal.contentsScale != gameView.contentScaleFactor {
                metal.contentsScale = gameView.contentScaleFactor
            }
        }
    }
}
