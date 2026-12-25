import Flutter
import Speech
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private static let linksChannelName = "gr.carpool.app/links"
  private let linkLock = NSLock()
  private var linksChannel: FlutterMethodChannel?
  private var dartListening = false
  private var initialLink: String?
  private var pendingWarmLinks: [String] = []

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    // Whether this phone recognises Greek by itself; asks for nothing.
    FlutterMethodChannel(
      name: "gr.carpool.app/voice",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    ).setMethodCallHandler { call, result in
      guard call.method == "greek" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let greek = SFSpeechRecognizer(locale: Locale(identifier: "el-GR"))
      result(greek?.supportsOnDeviceRecognition ?? false)
    }

    let channel = FlutterMethodChannel(
      name: Self.linksChannelName,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    linkLock.lock()
    linksChannel = channel
    linkLock.unlock()

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(nil)
        return
      }
      if call.method == "getInitialLink" {
        let (initial, warm) = self.takeInitialAndMarkListening()
        result(initial)
        warm.forEach { channel.invokeMethod("onLink", arguments: $0) }
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  func receiveLink(_ url: URL, isInitial: Bool) {
    let value = url.absoluteString
    linkLock.lock()
    let channel = linksChannel
    let ready = dartListening
    if isInitial && initialLink == nil {
      initialLink = value
      linkLock.unlock()
      return
    }
    if !ready || channel == nil {
      pendingWarmLinks.append(value)
      linkLock.unlock()
      return
    }
    linkLock.unlock()

    DispatchQueue.main.async {
      channel?.invokeMethod("onLink", arguments: value)
    }
  }

  private func takeInitialAndMarkListening() -> (String?, [String]) {
    linkLock.lock()
    defer { linkLock.unlock() }
    dartListening = true
    let value = initialLink
    initialLink = nil
    let warm = pendingWarmLinks
    pendingWarmLinks.removeAll()
    return (value, warm)
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    receiveLink(url, isInitial: false)
    _ = super.application(app, open: url, options: options)
    return true
  }

  override func application(
    _ application: UIApplication,
    continue userActivity: NSUserActivity,
    restorationHandler: @escaping ([UIUserActivityRestoring]?) -> Void
  ) -> Bool {
    if let url = userActivity.webpageURL {
      receiveLink(url, isInitial: false)
      _ = super.application(application, continue: userActivity, restorationHandler: restorationHandler)
      return true
    }
    return super.application(application, continue: userActivity, restorationHandler: restorationHandler)
  }
}
