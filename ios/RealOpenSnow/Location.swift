import CoreLocation
import MapKit
import Observation

@MainActor @Observable
final class DeviceLocation: NSObject, @preconcurrency CLLocationManagerDelegate {
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var request: Task<Void, Never>?
    @ObservationIgnored private var target: SnowStore?
    @ObservationIgnored private var lastFix: Date?
    @ObservationIgnored private var awaitingPermission = false
    private(set) var busy = false
    var showSettings = false

    override init() {
        super.init()
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.delegate = self
    }

    func resume(_ store: SnowStore) {
        guard store.followsDevice, !busy else { return }
        if manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted {
            store.setHome(store.home)
            return
        }
        if lastFix.map({ Date.now.timeIntervalSince($0) < 300 }) != true { locate(store) }
    }

    func locate(_ store: SnowStore) {
        guard !busy else { return }
        target = store
        busy = true
        if manager.authorizationStatus == .notDetermined {
            awaitingPermission = true
            manager.requestWhenInUseAuthorization()
        } else {
            requestFix()
        }
    }

    func cancel() {
        request?.cancel()
        request = nil
        awaitingPermission = false
        manager.stopUpdatingLocation()
        target = nil
        busy = false
    }

    private func requestFix() {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            manager.requestLocation()
        case .denied, .restricted:
            cancel()
            showSettings = true
        default: break
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard awaitingPermission, manager.authorizationStatus != .notDetermined else { return }
        awaitingPermission = false
        requestFix()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard busy, request == nil else { return }
        if (error as? CLError)?.code == .denied {
            showSettings = true
        } else {
            target?.message = String(localized: "Couldn’t get a GPS fix. Try again or search for a location.")
        }
        cancel()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard busy, request == nil, let store = target,
              let location = locations.last(where: { $0.horizontalAccuracy >= 0 && CLLocationCoordinate2DIsValid($0.coordinate) }) else { return }
        request = Task {
            let coordinates = Coordinates(lat: location.coordinate.latitude, lon: location.coordinate.longitude)
            let name = await Self.city(for: location) ?? String(localized: "Current location")
            do {
                try Task.checkCancellation()
                let place = try await store.pin(at: coordinates, name: name)
                try Task.checkCancellation()
                store.setHome(place, device: true)
                lastFix = .now
            } catch {
                guard !Task.isCancelled else { return }
                store.message = error.localizedDescription
            }
            busy = false
            request = nil
            target = nil
        }
    }

    private static func city(for location: CLLocation) async -> String? {
        if #available(iOS 26, *) {
            let request = MKReverseGeocodingRequest(location: location)
            return try? await request?.mapItems.first?.addressRepresentations?.cityWithContext
        } else {
            return try? await CLGeocoder().reverseGeocodeLocation(location).first?.locality
        }
    }
}

struct NamedLocation: Identifiable {
    let name: String
    let subtitle: String
    let coordinates: Coordinates
    var id: Coordinates { coordinates }

    @MainActor
    static func find(_ term: String) async throws -> [NamedLocation] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = term
        request.resultTypes = [.address, .pointOfInterest]
        let result = try await MKLocalSearch(request: request).start()
        var seen: Set<Coordinates> = []
        return result.mapItems.compactMap { item in
            let coordinate: CLLocationCoordinate2D
            let subtitle: String?
            if #available(iOS 26, *) {
                coordinate = item.location.coordinate
                subtitle = item.address?.shortAddress
            } else {
                coordinate = item.placemark.coordinate
                subtitle = item.placemark.title
            }
            let pin = Coordinates(lat: coordinate.latitude, lon: coordinate.longitude)
            guard seen.insert(pin).inserted else { return nil }
            return NamedLocation(name: item.name ?? pin.label, subtitle: subtitle ?? pin.label, coordinates: pin)
        }
    }
}
