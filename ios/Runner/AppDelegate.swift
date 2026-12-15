import AVFoundation
import Flutter
import GoogleMaps
import MapKit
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
        guard let self else {
          result(false)
          return
        }
        if !self.mapsReady, let key = call.arguments as? String, !key.isEmpty {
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
      case "searchRideAddress":
        self?.searchRideAddress(call.arguments as? String, result: result)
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

  private func searchRideAddress(_ input: String?, result: @escaping FlutterResult) {
    let query = (input ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard (3...200).contains(query.count) else {
      result([])
      return
    }
    let request = MKLocalSearch.Request()
    request.naturalLanguageQuery = query
    MKLocalSearch(request: request).start { response, error in
      DispatchQueue.main.async {
        if let error = error as NSError?, error.domain == MKErrorDomain,
           error.code == MKError.Code.placemarkNotFound.rawValue {
          result([])
          return
        }
        guard let items = response?.mapItems else {
          result(FlutterError(code: "geocoder_failed", message: nil, details: nil))
          return
        }
        result(items.prefix(6).compactMap { item -> [String: Any]? in
          let name = item.name ?? ""
          let address = item.placemark.title ?? ""
          let label = name.isEmpty || address.localizedCaseInsensitiveContains(name)
            ? address : [name, address].filter { !$0.isEmpty }.joined(separator: ", ")
          guard !label.isEmpty else { return nil }
          let location = item.placemark.coordinate
          return ["label": label, "latitude": location.latitude, "longitude": location.longitude]
        })
      }
    }
  }
}
