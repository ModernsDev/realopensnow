import Foundation
import Testing
@testable import RealOpenSnow

@Test func catalogAndLocationSearch() async throws {
    let engine = WeatherEngine.shared
    let catalog = try await engine.catalog()
    let ids = Set(catalog.places.map(\.id))
    #expect(ids.count == catalog.places.count)
    #expect(Set(catalog.defaults).isSubset(of: ids))
    #expect(catalog.places.allSatisfy { !$0.points.isEmpty && TimeZone(identifier: $0.timezone) != nil })
    let whistler = try await engine.search("惠斯勒")
    #expect(whistler.ids.contains("ca-bc-whistler-blackcomb"))
    let valid = try await engine.search("40.58，-111.64")
    #expect(valid.coordinates == Coordinates(lat: 40.58, lon: -111.64))
    let invalid = try await engine.search("91, -181")
    #expect(invalid.coordinates == nil)
}

@Test @MainActor func localStateRestoresOnlySavedLocations() async throws {
    let catalog = try await WeatherEngine.shared.catalog()
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let initial = SnowStore(catalog: catalog, defaults: defaults)
    let resort = try #require(initial.place("niseko"))
    let summit = try #require(resort.points.first { $0.kind == .top })
    initial.select(summit, for: resort)
    initial.units = .imperial
    let pin = Place.pin(Coordinates(lat: 40.58, lon: -111.64), name: "Cabin", elevation: 2800, timezone: "America/Denver")
    initial.setHome(pin, device: true)
    #expect(initial.showingDeviceLocation)
    let reopened = SnowStore(catalog: catalog, defaults: defaults)
    #expect(reopened.followsDevice && !reopened.showingDeviceLocation)
    #expect(reopened.place(pin.id) == nil)
    #expect(!reopened.showModelComparison)
    initial.showModelComparison = true
    initial.setHome(pin)
    initial.toggle(pin)
    initial.move(initial.favorites.reversed())
    let restored = SnowStore(catalog: catalog, defaults: defaults)
    #expect(restored.favorites.first == pin)
    #expect(restored.home == pin)
    #expect(restored.point(resort) == summit)
    #expect(restored.units == .imperial)
    #expect(restored.showModelComparison)
    restored.showModelComparison = false
    for place in restored.favorites { restored.toggle(place) }
    let empty = SnowStore(catalog: catalog, defaults: defaults)
    #expect(empty.favorites.isEmpty)
    #expect(!empty.showModelComparison)
    #expect(!empty.home.isPin && empty.place(pin.id) == nil)
}

@Test func sharedForecastHandlesMissingDataAndLocalNights() async throws {
    let engine = WeatherEngine.shared
    let at = try Date("2026-12-09T09:30:00Z", strategy: .iso8601)
    let ms = Int(at.timeIntervalSince1970) * 1000
    let hour = 3_600_000
    let dates = (9...23).map { String(format: "2026-12-%02d", $0) }
    let nights: [[String: Any]] = (0...7).map { i in
        let start = ms - 8 * hour - hour / 2 + i * 24 * hour
        return ["date": String(format: "2026-12-%02d", 8 + i),
                "part": "night", "start": start, "end": start + 12 * hour]
    }
    let snow: [String: Any] = [
        "snowfall_sum_ecmwf_ifs025": [12, 4, 9, 0, 1, 0, 0, 50],
        "snowfall_sum_gfs_seamless": [9, 4, 0, 0, NSNull(), 0, 0, 50] as [Any],
        "wet_snowfall_sum_ecmwf_ifs025": [8, 0, 0, 0, 0, 0, 0, 0],
        "rain_sum_ecmwf_ifs025": Array(repeating: 0, count: 8)
    ]
    var payload: [String: Any] = [
        "fetched": at.ISO8601Format(), "timezone": "America/Denver", "query": ["pointId": "alta-base"],
        "dates": Array(dates.prefix(7)), "extended": ["dates": dates, "daily": snow] as [String: Any],
        "past": ["dates": ["2026-12-08"], "daily": [:]] as [String: Any],
        "periods": ["periods": nights, "daily": snow] as [String: Any]
    ]
    let daily = try await engine.forecast(JSONSerialization.data(withJSONObject: payload),
                                          point: "alta-base", timezone: "America/Denver")
    #expect(daily.hours.isEmpty)
    #expect(daily.hourly(on: dates[0], part: nil).hours.isEmpty)
    #expect(daily.fresh(at: at))
    #expect(!daily.fresh(at: at.addingTimeInterval(6 * 3600)))
    #expect(!daily.isToday(at.addingTimeInterval(-3 * 3600)))
    #expect(daily.days.prefix(3).snowfall == 21)
    #expect(daily.days.prefix(7).snowfall == nil)
    #expect(daily.snowiestNight(from: at)?.date == "2026-12-08")
    #expect(daily.snowiestNight(from: at, preference: .quality)?.date == "2026-12-09")
    #expect(daily.snowiestNight(from: daily.periods[0].end)?.date == "2026-12-15")
    #expect(daily.periods[0].weather.grade == .wet)
    #expect(daily.periods[0].weather.condition() == .snow)
    #expect(daily.periods[2].weather.agreement == .wide)
    payload["hourly"] = [
        "time": (0..<31).map { ms - hour / 2 + $0 * hour },
        "fields": ["temperature_2m_min_ecmwf_ifs025": [-5], "temperature_2m_min_gfs_seamless": [-2],
                   "cloud_cover_mean_ecmwf_ifs025": [5]]
    ] as [String: Any]
    let data = try JSONSerialization.data(withJSONObject: payload)
    let hourly = try await engine.forecast(data, point: "alta-base", timezone: "America/Denver")
    #expect(hourly.nextHours(from: at).first?.temperature == -4)
    let current = try #require(hourly.hours.first)
    #expect(current.isCurrent(at: at))
    #expect(!hourly.hours[1].isCurrent(at: at))
    #expect(!current.isCurrent(at: at.addingTimeInterval(1800)))
    let denver = try #require(TimeZone(identifier: hourly.timezone))
    #expect(current.condition(in: denver) == .clear)
    #expect(current.condition(in: .gmt) == .sunny)
    let later = hourly.nextHours(from: at.addingTimeInterval(1800))
    #expect(later.count == 24 && later.first?.start == hourly.hours[1].start)
    #expect(hourly.hourly(on: dates[0], part: nil).partial)
    #expect(hourly.hourly(on: dates[2], part: nil).hours.isEmpty)
    await #expect(throws: WeatherError.invalid) {
        try await engine.forecast(data, point: "another-point", timezone: "America/Denver")
    }
}

@Test func hourlyDetailsFollowLocalDaysAndOvernightPeriods() async throws {
    let dates = (18...31).map { "2026-10-\($0)" } + ["2026-11-01"]
    let start = try Date("2026-10-18T06:00:00Z", strategy: .iso8601)
    let times = (0..<(15 * 24 + 7)).map { (Int(start.timeIntervalSince1970) + $0 * 3600) * 1000 }
    let periods: [[String: Any]] = [
        ["date": dates[13], "part": "night", "start": times[330], "end": times[343]],
        ["date": dates[14], "part": "day", "start": times[343], "end": times[355]],
        ["date": dates[14], "part": "night", "start": times[355], "end": times.last! + 3_600_000]
    ]
    let payload: [String: Any] = [
        "fetched": start.ISO8601Format(), "timezone": "America/Denver", "query": ["pointId": "alta-base"],
        "dates": Array(dates.prefix(7)), "extended": ["dates": dates, "daily": [:]] as [String: Any],
        "past": ["dates": [], "daily": [:]] as [String: Any],
        "periods": ["periods": periods, "daily": [:]] as [String: Any],
        "hourly": ["time": times, "fields": ["temperature_2m_min_gfs_seamless": Array(repeating: -5, count: times.count)]] as [String: Any]
    ]
    let data = try JSONSerialization.data(withJSONObject: payload)
    let forecast = try await WeatherEngine.shared.forecast(data, point: "alta-base", timezone: "America/Denver")
    let last = forecast.hourly(on: dates[14], part: nil)
    #expect(!last.partial)
    #expect(last.hours.map(\.start) == forecast.hours[336...360].map(\.start))
    let overnight = forecast.hourly(on: dates[13], part: .night)
    #expect(overnight.hours.count == 13 && !overnight.partial)
    let day = forecast.hourly(on: dates[14], part: .day)
    let night = forecast.hourly(on: dates[14], part: .night)
    #expect(day.hours.map(\.start) == forecast.hours[343..<355].map(\.start))
    #expect(night.hours.map(\.start) == forecast.hours[355...366].map(\.start))
    #expect(forecast.nextHours(from: start).count == 24)
}

@Test func stationReadingsExpireAndUseSelectedUnits() async throws {
    let data = Data(#"[{"station":"ALT","observations":[{"time":"2026-12-09T09:00:00Z","tempC":-5,"windKmh":16.1}]}]"#.utf8)
    let now = try Date("2026-12-09T09:30:00Z", strategy: .iso8601)
    let station = try await WeatherEngine.shared.station(data, id: "alta", now: now)
    #expect(Units.imperial.temperature(station.fresh(station.tempC, at: now)?.value) == "23°")
    #expect(Units.imperial.wind(station.windKmh?.value) == "10 mph")
    #expect(station.fresh(station.tempC, at: now.addingTimeInterval(9000)) == nil)
    #expect(Units.imperial.rain(25.4) == "1 in")
    #expect(Units.imperial.amount(2.54) == "1 in")
    #expect(Units.metric.amount(nil) == "—")
}
