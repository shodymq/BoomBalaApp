import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let paymentReturnChannelName = "kz.boombala/payment_return"
  private var paymentReturnChannel: FlutterMethodChannel?
  private var initialPaymentLink: String?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: paymentReturnChannelName,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    paymentReturnChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "getInitialLink" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(self?.initialPaymentLink)
      self?.initialPaymentLink = nil
    }
    #if BB_STAGE_DEVICE_KEY
    // Closed iPhone staging (Profile-dev only); absent from every other build.
    StageDeviceKey.register(with: engineBridge.applicationRegistrar.messenger())
    #endif
  }

  /// Only the app's own payment-return scheme reaches the payment channel.
  /// OAuth callbacks (Google reversed client id, Apple) are left to plugins.
  static func isPaymentReturn(_ url: URL) -> Bool {
    return url.scheme?.lowercased() == "starkids"
  }

  static func forwardPaymentReturn(_ url: URL) {
    guard isPaymentReturn(url) else { return }
    (UIApplication.shared.delegate as? AppDelegate)?.handlePaymentURL(url)
  }

  func handlePaymentURL(_ url: URL) {
    guard AppDelegate.isPaymentReturn(url) else { return }
    let link = url.absoluteString
    initialPaymentLink = link
    paymentReturnChannel?.invokeMethod("paymentLink", arguments: link)
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    if AppDelegate.isPaymentReturn(url) {
      handlePaymentURL(url)
    }
    return super.application(app, open: url, options: options)
  }
}
