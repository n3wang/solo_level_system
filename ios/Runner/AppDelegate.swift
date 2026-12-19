import CoreMotion
import Flutter
import GoogleMaps
import UIKit

private let runPedometer = CMPedometer()

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let key = Bundle.main.object(forInfoDictionaryKey: "MapsApiKey") as? String,
       !key.isEmpty {
      GMSServices.provideAPIKey(key)
    }
    GeneratedPluginRegistrant.register(with: self)
    let ok = super.application(application, didFinishLaunchingWithOptions: launchOptions)
    if let controller = window?.rootViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(
        name: "solo_level_system/run_clock",
        binaryMessenger: controller.binaryMessenger
      )
      channel.setMethodCallHandler { call, result in
        switch call.method {
        case "elapsedRealtime":
          result(ProcessInfo.processInfo.systemUptime * 1000.0)
        case "stepsSince":
          guard CMPedometer.isStepCountingAvailable(),
                let args = call.arguments as? [String: Any],
                let startMs = args["startMs"] as? NSNumber else {
            result(nil)
            return
          }
          let start = Date(timeIntervalSince1970: startMs.doubleValue / 1000.0)
          runPedometer.queryPedometerData(from: start, to: Date()) { data, _ in
            DispatchQueue.main.async {
              if let steps = data?.numberOfSteps {
                result(steps.intValue)
              } else {
                result(nil)
              }
            }
          }
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }
    return ok
  }
}
