import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  private var appDelegate: AppDelegate? {
    UIApplication.shared.delegate as? AppDelegate
  }

  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    if let context = connectionOptions.urlContexts.first {
      appDelegate?.receiveLink(context.url, isInitial: true)
    } else if let activity = connectionOptions.userActivities.first,
              let url = activity.webpageURL {
      appDelegate?.receiveLink(url, isInitial: true)
    }
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    super.scene(scene, openURLContexts: URLContexts)
    URLContexts.forEach { appDelegate?.receiveLink($0.url, isInitial: false) }
  }

  override func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
    super.scene(scene, continue: userActivity)
    if let url = userActivity.webpageURL {
      appDelegate?.receiveLink(url, isInitial: false)
    }
  }
}
