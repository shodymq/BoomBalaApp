import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    for context in connectionOptions.urlContexts {
      AppDelegate.forwardPaymentReturn(context.url)
    }
  }

  override func scene(
    _ scene: UIScene,
    openURLContexts URLContexts: Set<UIOpenURLContext>
  ) {
    // Plugins (Google Sign-In, Clerk) must see their own callback URLs;
    // before, this override swallowed every URL.
    super.scene(scene, openURLContexts: URLContexts)
    for context in URLContexts {
      AppDelegate.forwardPaymentReturn(context.url)
    }
  }
}
