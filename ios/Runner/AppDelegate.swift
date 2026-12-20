import Flutter
import UIKit
import GoogleMaps

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    let mapsKey = Bundle.main.object(forInfoDictionaryKey: "MAPS_API_KEY") as? String ?? ""
    GMSServices.provideAPIKey(mapsKey)
    GeneratedPluginRegistrant.register(with: self)
    if let registrar = registrar(forPlugin: "RideTrackerBridge") {
      RideTrackerBridge.shared.register(with: registrar.messenger())
      RouteFilmEncoderBridge.shared.register(with: registrar.messenger())
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // A tap on the ride Live Activity opens flettra://ride-tracker/<rideId>.
  // It is answered here so it never reaches app_links or Flutter's router;
  // every other URL goes on to them unchanged.
  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    if RideTrackerBridge.shared.handleOpenURL(url) {
      return true
    }
    return super.application(app, open: url, options: options)
  }
}
