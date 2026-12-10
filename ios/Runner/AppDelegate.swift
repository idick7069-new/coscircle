import Flutter
import UIKit
import GoogleMaps
import CoreLocation

@main
@objc class AppDelegate: FlutterAppDelegate {
  private let headingHandler = HeadingStreamHandler()
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let key = Bundle.main.object(forInfoDictionaryKey: "GMSApiKey") as? String,
       key.hasPrefix("AIza") {
      GMSServices.provideAPIKey(key)
    }
    GeneratedPluginRegistrant.register(with: self)
    if let controller = window?.rootViewController as? FlutterViewController {
      FlutterMethodChannel(name: "coscircle/heading-capability", binaryMessenger: controller.binaryMessenger).setMethodCallHandler { call, result in
        if call.method == "available" { result(CLLocationManager.headingAvailable()) } else { result(FlutterMethodNotImplemented) }
      }
      FlutterEventChannel(name: "coscircle/heading", binaryMessenger: controller.binaryMessenger).setStreamHandler(headingHandler)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}


private final class HeadingStreamHandler: NSObject, FlutterStreamHandler, CLLocationManagerDelegate {
  private let manager = CLLocationManager()
  private var sink: FlutterEventSink?
  private var lastEmission: TimeInterval = 0
  override init() { super.init(); manager.delegate = self; manager.headingFilter = kCLHeadingFilterNone }
  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    guard CLLocationManager.headingAvailable() else { events(["reliable": false]); return nil }
    // Uses existing location authorization; never requests background access.
    manager.startUpdatingHeading()
    return nil
  }
  func onCancel(withArguments arguments: Any?) -> FlutterError? { manager.stopUpdatingHeading(); sink = nil; return nil }
  func locationManager(_ manager: CLLocationManager, didUpdateHeading heading: CLHeading) {
    let instant = ProcessInfo.processInfo.systemUptime
    guard instant - lastEmission >= 0.15 else { return }
    lastEmission = instant
    guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }) else { sink?(["reliable": false]); return }
    let orientation: CLDeviceOrientation
    // Interface landscape direction is the inverse of physical device orientation.
    switch scene.interfaceOrientation {
    case .portrait: orientation = .portrait
    case .portraitUpsideDown: orientation = .portraitUpsideDown
    case .landscapeLeft: orientation = .landscapeRight
    case .landscapeRight: orientation = .landscapeLeft
    default: sink?(["reliable": false]); return
    }
    if manager.headingOrientation != orientation {
      manager.headingOrientation = orientation
      sink?(["reliable": false])
      return // This reading still uses the previous reference orientation.
    }
    let value = heading.trueHeading >= 0 ? heading.trueHeading : heading.magneticHeading
    let age = -heading.timestamp.timeIntervalSinceNow
    sink?(["reliable": heading.headingAccuracy >= 0 && heading.headingAccuracy <= 25 && age >= 0 && age < 5,
           "degrees": value, "accuracy": heading.headingAccuracy, "source": heading.trueHeading >= 0 ? "true" : "magnetic"])
  }
  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { sink?(["reliable": false]) }
  func locationManagerShouldDisplayHeadingCalibration(_ manager: CLLocationManager) -> Bool { false }
}
