import Flutter
import GoogleMaps
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let mapsKey = Bundle.main.object(forInfoDictionaryKey: "DgeGoogleMapsKey") as? String,
       !mapsKey.isEmpty, !mapsKey.hasPrefix("$(") {
      GMSServices.provideAPIKey(mapsKey)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let emailChannel = FlutterMethodChannel(
      name: "dge.app/email", binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    emailChannel.setMethodCallHandler { call, result in
      guard call.method == "openInbox" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let inbox = URL(string: "message://") else {
        result(false)
        return
      }
      UIApplication.shared.open(inbox) { opened in result(opened) }
    }
  }
}
