import CoreLocation
import Foundation

@MainActor
final class CheckInLocationService: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var completion: ((Result<CLLocation, VisitCheckInError>) -> Void)?
    private var waitingForAuthorization = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    func locate(_ completion: @escaping (Result<CLLocation, VisitCheckInError>) -> Void) {
        guard self.completion == nil else { return }
        self.completion = completion
        if let error = VisitCheckInPolicy.authorizationError(for: manager.authorizationStatus) {
            finish(.failure(error))
        } else if manager.authorizationStatus == .notDetermined {
            waitingForAuthorization = true
            manager.requestWhenInUseAuthorization()
        } else {
            manager.requestLocation()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard completion != nil, waitingForAuthorization else { return }
        if let error = VisitCheckInPolicy.authorizationError(for: manager.authorizationStatus) {
            finish(.failure(error))
        } else if manager.authorizationStatus == .authorizedWhenInUse
                    || manager.authorizationStatus == .authorizedAlways {
            waitingForAuthorization = false
            manager.requestLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.max(by: { $0.timestamp < $1.timestamp }) else {
            finish(.failure(.locationUnavailable))
            return
        }
        finish(.success(location))
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let issue = (error as? CLError)?.code == .denied
            ? VisitCheckInError.permissionDenied : .locationUnavailable
        finish(.failure(issue))
    }

    private func finish(_ result: Result<CLLocation, VisitCheckInError>) {
        let callback = completion
        completion = nil
        waitingForAuthorization = false
        callback?(result)
    }
}
