import CoreLocation
import Foundation

/// Native one-shot location for the home screen weather / sunset
/// cards; results arrive as {lat, lng} or {error}.
final class LocationManager: NSObject, CLLocationManagerDelegate {
    static let shared = LocationManager()
    private let manager = CLLocationManager()
    var onResult: (([String: Any]) -> Void)?
    // Only answer requests the page actually made. Without this flag,
    // the authorization-change callback (fired once when the delegate
    // is set, and again if the user changes permission in Settings)
    // would fetch and dispatch locations nobody asked for, and a
    // stale callback would be invoked repeatedly.
    private var pending = false
    private var generation = 0

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func request() {
        // A second request while one is in flight only swaps
        // the callback (already done by the caller); restarting
        // would let the first timeout kill the second request.
        guard !pending else { return }
        pending = true
        generation += 1
        let gen = generation
        // requestLocation can hang indoors; fail after 10s
        // instead of leaving the card waiting forever.
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            guard let self, self.generation == gen else { return }
            self.deliver(["error": "timeout"])
        }
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        default:
            deliver(["error": "denied"])
        }
    }

    private func deliver(_ result: [String: Any]) {
        guard pending else { return }
        pending = false
        let callback = onResult
        onResult = nil
        callback?(result)
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard pending else { return }
        if manager.authorizationStatus == .authorizedWhenInUse
            || manager.authorizationStatus == .authorizedAlways {
            manager.requestLocation()
        } else if manager.authorizationStatus == .denied
            || manager.authorizationStatus == .restricted {
            deliver(["error": "denied"])
        }
    }

    func locationManager(_ manager: CLLocationManager,
                         didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        deliver(["lat": location.coordinate.latitude,
                 "lng": location.coordinate.longitude])
    }

    func locationManager(_ manager: CLLocationManager,
                         didFailWithError error: Error) {
        // locationUnknown is transient (indoors, cold GPS):
        // a fix may still land before the 10s timeout.
        if let clError = error as? CLError,
           clError.code == .locationUnknown {
            return
        }
        deliver(["error": error.localizedDescription])
    }
}
