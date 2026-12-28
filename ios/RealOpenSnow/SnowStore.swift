import Foundation
import Observation
import CoreLocation

private struct Preferences: Codable {
    var favorites: [String]
    var pins: [Place] = []
    var elevations: [String: String] = [:]
    var home: String?
    var followDevice = false
    var units = Units.metric
    var showModelComparison: Bool?
}

struct NearbyPlace: Identifiable {
    let place: Place
    let meters: Double
    var id: String { place.id }
}

struct SnowPick: Identifiable {
    let place: Place
    let night: Period
    var id: String { place.id }
}

@Observable @MainActor
final class SnowStore {
    let catalog: [Place]
    private let byID: [String: Place]
    private let defaults: UserDefaults
    private static let key = "snow.preferences"
    private var preferences: Preferences {
        didSet {
            do { defaults.set(try JSONEncoder().encode(preferences), forKey: Self.key) }
            catch { message = String(localized: "Changes could not be saved on this iPhone.") }
        }
    }

    private(set) var home: Place
    private(set) var forecasts: [String: Forecast] = [:]
    private(set) var stations: [String: Station] = [:]
    private(set) var failures: [String: String] = [:]
    private(set) var stationFailures: [String: String] = [:]
    private var refreshes: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var stationUpdates: [String: Date] = [:]
    var message: String?
    var now = Date.now

    init(catalog: Catalog, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.catalog = catalog.places
        let index = Dictionary(uniqueKeysWithValues: catalog.places.map { ($0.id, $0) })
        byID = index
        var prefs = Preferences(favorites: catalog.defaults)
        if let data = defaults.data(forKey: Self.key) {
            do {
                prefs = try JSONDecoder().decode(Preferences.self, from: data)
            } catch {
                prefs.favorites = []
                message = String(localized: "The saved list could not be read.")
            }
        }
        preferences = prefs
        home = prefs.home.flatMap { id in index[id] ?? prefs.pins.first { $0.id == id } } ?? catalog.places[0]
    }

    var units: Units {
        get { preferences.units }
        set { preferences.units = newValue }
    }

    var showModelComparison: Bool {
        get { preferences.showModelComparison ?? false }
        set { preferences.showModelComparison = newValue }
    }

    var followsDevice: Bool { preferences.followDevice }
    var showingDeviceLocation: Bool { followsDevice && home.isPin }
    var favorites: [Place] { preferences.favorites.compactMap(place) }

    func place(_ id: String) -> Place? {
        byID[id] ?? preferences.pins.first { $0.id == id }
    }

    func isFavorite(_ place: Place) -> Bool { preferences.favorites.contains(place.id) }

    func setHome(_ place: Place, device: Bool = false) {
        home = place
        preferences.followDevice = device
        preferences.home = !device && (!place.isPin || isFavorite(place)) ? place.id : nil
    }

    func pin(at coordinates: Coordinates, name: String) async throws -> Place {
        if let pin = preferences.pins.first(where: { $0.points[0].coordinates == coordinates }) { return pin }
        if home.isPin && home.points[0].coordinates == coordinates { return home }
        return try await WeatherAPI.resolve(coordinates, name: name)
    }

    func toggle(_ place: Place) {
        if isFavorite(place) {
            preferences.favorites.removeAll { $0 == place.id }
            preferences.pins.removeAll { $0.id == place.id }
            if place.isPin && preferences.home == place.id { preferences.home = nil }
        } else {
            if place.isPin {
                preferences.pins.append(place)
                if !followsDevice && home.id == place.id { preferences.home = place.id }
            }
            preferences.favorites.append(place.id)
        }
    }

    func move(_ ordered: [Place]) {
        preferences.favorites = ordered.map(\.id)
    }

    func point(_ place: Place) -> Point {
        let id = preferences.elevations[place.id]
        return place.points.first { $0.id == id } ?? place.points[0]
    }

    func select(_ point: Point, for place: Place) {
        preferences.elevations[place.id] = point.id
    }

    func nearby(_ place: Place, count: Int = 5) -> [NearbyPlace] {
        let location = point(place).coordinates.location
        return catalog.filter { $0.id != place.id }.map {
            NearbyPlace(place: $0, meters: location.distance(from: $0.points[0].coordinates.location))
        }.sorted { $0.meters < $1.meters }.prefix(count).map { $0 }
    }

    func forecast(_ place: Place) -> Forecast? {
        guard let forecast = forecasts[point(place).id], forecast.fresh(at: now) else { return nil }
        return forecast
    }

    func isLoading(_ place: Place) -> Bool { refreshes[point(place).id] != nil }

    func bestNight(_ places: [Place], preference: NightPreference) -> SnowPick? {
        places.compactMap { place -> SnowPick? in
            guard let forecast = forecast(place),
                  let night = forecast.snowiestNight(from: now, preference: preference) else { return nil }
            return SnowPick(place: place, night: night)
        }.max { ($0.night.weather.snow ?? 0) < ($1.night.weather.snow ?? 0) }
    }

    func load(_ place: Place, force: Bool = false, observations: Bool = false, automatic: Bool = false) async {
        let point = point(place)
        let requestStation = observations && place.station != nil && (!automatic || stationFailures[place.id] == nil) &&
            (force || now.timeIntervalSince(stationUpdates[place.id] ?? .distantPast) > 900)
        if requestStation && refreshes[place.id] == nil {
            refreshes[place.id] = Task {
                defer { refreshes[place.id] = nil }
                do {
                    stations[place.id] = try await WeatherAPI.station(place)
                    stationUpdates[place.id] = .now
                    stationFailures[place.id] = nil
                } catch { stationFailures[place.id] = error.localizedDescription }
            }
        }
        if refreshes[point.id] == nil && (!automatic || failures[point.id] == nil) &&
            (force || forecasts[point.id]?.fresh(at: now) != true) {
            refreshes[point.id] = Task {
                defer { refreshes[point.id] = nil }
                do {
                    forecasts[point.id] = try await WeatherAPI.forecast(place, point: point)
                    failures[point.id] = nil
                } catch { failures[point.id] = error.localizedDescription }
            }
        }
        await refreshes[point.id]?.value
        if observations { await refreshes[place.id]?.value }
        now = .now
    }

    func compare(force: Bool = false, automatic: Bool = false) async {
        let list = favorites
        await withTaskGroup(of: Void.self) { group in
            for (index, place) in list.enumerated() {
                if index >= 4 { await group.next() }
                if Task.isCancelled { break }
                group.addTask { await self.load(place, force: force, automatic: automatic) }
            }
        }
    }
}
