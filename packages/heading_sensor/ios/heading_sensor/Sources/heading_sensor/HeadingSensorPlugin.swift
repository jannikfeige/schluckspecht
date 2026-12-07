import CoreLocation
import Flutter
import UIKit

/// Liefert die Kompass-Richtung des iPhones über CoreLocation.
///
/// `CLHeading.trueHeading` ist nur gültig, solange derselbe Location-Manager auch
/// Standort-Updates bekommt. Deshalb laufen grobe Standort-Updates mit, sobald die
/// App Standortzugriff hat (die Erlaubnis selbst fragt die App über geolocator an).
public class HeadingSensorPlugin: NSObject, FlutterPlugin, FlutterStreamHandler,
  CLLocationManagerDelegate
{
  private let locationManager = CLLocationManager()
  private var eventSink: FlutterEventSink?
  private var isListening = false

  public static func register(with registrar: FlutterPluginRegistrar) {
    let instance = HeadingSensorPlugin()

    let events = FlutterEventChannel(
      name: "de.schluckspecht/heading/events",
      binaryMessenger: registrar.messenger())
    events.setStreamHandler(instance)

    let methods = FlutterMethodChannel(
      name: "de.schluckspecht/heading/methods",
      binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(instance, channel: methods)
  }

  override init() {
    super.init()
    locationManager.delegate = self
    locationManager.headingFilter = 1
    locationManager.headingOrientation = .portrait
    locationManager.desiredAccuracy = kCLLocationAccuracyKilometer
    locationManager.distanceFilter = 500
  }

  // MARK: - FlutterPlugin

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isAvailable":
      result(CLLocationManager.headingAvailable())
    case "updateLocation":
      // iOS rechnet die Missweisung selbst heraus (trueHeading).
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - FlutterStreamHandler

  public func onListen(
    withArguments arguments: Any?,
    eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    guard CLLocationManager.headingAvailable() else {
      return FlutterError(
        code: "UNAVAILABLE", message: "Dieses Gerät hat keinen Kompass.", details: nil)
    }
    eventSink = events
    isListening = true
    locationManager.startUpdatingHeading()
    startLocationUpdatesIfAuthorized()
    return nil
  }

  public func onCancel(withArguments arguments: Any?) -> FlutterError? {
    isListening = false
    eventSink = nil
    locationManager.stopUpdatingHeading()
    locationManager.stopUpdatingLocation()
    return nil
  }

  private func startLocationUpdatesIfAuthorized() {
    let status = locationManager.authorizationStatus
    if status == .authorizedWhenInUse || status == .authorizedAlways {
      locationManager.startUpdatingLocation()
    }
  }

  // MARK: - CLLocationManagerDelegate

  public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    if isListening {
      startLocationUpdatesIfAuthorized()
    }
  }

  public func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading)
  {
    guard let sink = eventSink else { return }
    let useTrueNorth = newHeading.trueHeading >= 0
    let heading = useTrueNorth ? newHeading.trueHeading : newHeading.magneticHeading
    guard heading >= 0 else { return }
    // Negative Genauigkeit = unkalibriert/gestört: trotzdem senden, damit die App
    // den Hinweis „Handy in einer 8 schwenken“ zeigen kann.
    let accuracy = newHeading.headingAccuracy < 0 ? 180.0 : newHeading.headingAccuracy
    let event: [String: Any] = [
      "heading": heading,
      "accuracy": accuracy,
      "trueNorth": useTrueNorth,
    ]
    sink(event)
  }

  public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    // Nur nötig, damit trueHeading gültig ist.
  }

  public func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    // Ohne Standort gibt es eben nur magnetisch Nord.
  }

  public func locationManagerShouldDisplayHeadingCalibration(_ manager: CLLocationManager) -> Bool {
    return true
  }
}
