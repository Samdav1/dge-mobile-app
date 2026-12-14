import AVFoundation
import Flutter
import GoogleMaps
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var mapsReady = false

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let mapsKey = Bundle.main.object(forInfoDictionaryKey: "DgeGoogleMapsKey") as? String,
       !mapsKey.isEmpty, !mapsKey.hasPrefix("$(") {
      mapsReady = GMSServices.provideAPIKey(mapsKey)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let mobileChannel = FlutterMethodChannel(
      name: "dge.app/mobile", binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    mobileChannel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "initializeGoogleMaps":
        guard let self, let key = call.arguments as? String, !key.isEmpty else {
          result(false)
          return
        }
        if !self.mapsReady {
          self.mapsReady = GMSServices.provideAPIKey(key)
        }
        result(self.mapsReady)
      case "requestMicrophone":
        let reply: (Bool) -> Void = { allowed in
          DispatchQueue.main.async { result(allowed) }
        }
        if #available(iOS 17.0, *) {
          AVAudioApplication.requestRecordPermission(completionHandler: reply)
        } else {
          AVAudioSession.sharedInstance().requestRecordPermission(reply)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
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
