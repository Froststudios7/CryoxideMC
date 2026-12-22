// CryoxideMC: the scene lifecycle, which apps built with the iOS 27 SDK must use or UIKit
// stops them at launch. The app has one window scene (Info.plist's UIApplicationSceneManifest).
// The launcher finds it through connectedScenes (LauncherOverlay), and windows made without a
// scene, like Horizon's (winit's UIWindow initWithFrame:), are put in it by SceneSupport.m.
// winit learns about the app going to the background and back from UIApplication's
// notifications, which iOS still posts with scenes.
import UIKit

final class CryoxideSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func windowScene(
        _ windowScene: UIWindowScene,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        switch shortcutItem.type {
        case QuickActions.safeModeType:
            SafeModeManager.applySafeMode()
            LauncherOverlay.start()
            completionHandler(true)
        case QuickActions.launchType:
            LauncherOverlay.start()
            completionHandler(true)
        default:
            completionHandler(false)
        }
    }
}
