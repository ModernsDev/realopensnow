import Foundation
import Testing
@testable import Powderly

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
    #expect(daily.days.first?.weather.snow == nil)
    #expect(daily.days.first?.weather.condition() == .snow)
    #expect(daily.snowiestNight(from: at)?.date == "2026-12-08")
    #expect(daily.snowiestNight(from: at, preference: .quality)?.date == "2026-12-09")
    #expect(daily.snowiestNight(from: daily.periods[0].end)?.date == "2026-12-15")
    #expect(daily.periods[0].weather.grade == .wet)
    #expect(daily.periods[0].weather.condition() == .snow)
    #expect(daily.periods[2].weather.agreement == .wide)
    let fields: [String: [Double]] = [
        "temperature_2m_min_ecmwf_ifs025": [-5], "temperature_2m_min_gfs_seamless": [-2],
        "cloud_cover_mean_ecmwf_ifs025": [5],
        "wind_u_10m_mean_ecmwf_ifs025": [1, 5, -4, 0, 10, 1],
        "wind_v_10m_mean_ecmwf_ifs025": [-10, 0, -4, 0, 0, 1],
        "wind_u_10m_mean_gfs_seamless": [-2, 5, -4, 0, -20],
        "wind_v_10m_mean_gfs_seamless": [-10, 0, -4, 0, 0],
        "snowfall_sum_ecmwf_ifs025": [0, 3, 0, 0.3, 4, 13, 2],
        "rain_sum_ecmwf_ifs025": [0, 0, 3, 0, 0, 0, 0],
        "wet_snowfall_sum_ecmwf_ifs025": [0, 3, 0, 0, 0, 0]
    ]
    payload["hourly"] = [
        "time": (0..<31).map { ms - hour / 2 + $0 * hour },
        "fields": fields
    ] as [String: Any]
    let data = try JSONSerialization.data(withJSONObject: payload)
    let hourly = try await engine.forecast(data, point: "alta-base", timezone: "America/Denver")
    #expect(hourly.hours.prefix(6).map(\.windFrom) == [.N, .W, .NE, nil, nil, nil])
    #expect(hourly.hours.prefix(7).map(\.grade) == [.none, .wet, .rain, .light, .good, .excellent, .unknown])
    let current = try #require(hourly.hours.first)
    #expect(current.temperature == -4)
    #expect(current.isCurrent(at: at))
    #expect(!hourly.hours[1].isCurrent(at: at))
    #expect(!current.isCurrent(at: at.addingTimeInterval(1800)))
    let upcoming = hourly.nextHours(from: current.end)
    #expect(upcoming.hours.map(\.start) == hourly.hours[1...24].map(\.start))
    #expect(upcoming.partial)
    let denver = try #require(TimeZone(identifier: hourly.timezone))
    #expect(current.condition(in: denver) == .clear)
    #expect(current.condition(in: .gmt) == .sunny)
    #expect(hourly.hourly(on: dates[0], part: nil).partial)
    #expect(hourly.hourly(on: dates[2], part: nil).hours.isEmpty)
    await #expect(throws: WeatherError.invalid) {
        try await engine.forecast(data, point: "another-point", timezone: "America/Denver")
    }
}

@Test func snowUsesEachModelsCompleteOpeningCycleWhileWeatherUsesMidnight() async throws {
    let dates = (1...15).map { String(format: "2026-11-%02d", $0) }
    let past = "2026-10-31"
    let start = try Date("2026-10-31T12:00:00Z", strategy: .iso8601)
    let times = [0, 12, 25, 37, 49, 61, 73].map { (Int(start.timeIntervalSince1970) + $0 * 3600) * 1000 }
    let periods: [[String: Any]] = (0..<6).map { i in
        ["date": [past, dates[0], dates[1]][i / 2], "part": i.isMultiple(of: 2) ? "day" : "night",
         "start": times[i], "end": times[i + 1]]
    }
    let cycle: [String: Any] = [
        "snowfall_sum_ecmwf_ifs025": [1, 3, 2, 10, 1, 1],
        "snowfall_sum_gfs_seamless": [1, 3, 1, 2, 8, NSNull()] as [Any],
        "wet_snowfall_sum_ecmwf_ifs025": [0, 0, 0, 0, 0, 0],
        "rain_sum_ecmwf_ifs025": [0, 0, 0, 0, 0, 0]
    ]
    let calendar = [
        "snowfall_sum_ecmwf_ifs025": [0, 1], "rain_sum_ecmwf_ifs025": [3, 0],
        "wet_snowfall_sum_ecmwf_ifs025": [0, 0], "temperature_2m_min_ecmwf_ifs025": [-8, -4],
        "temperature_2m_max_ecmwf_ifs025": [3, 2], "wind_gusts_10m_max_ecmwf_ifs025": [42, 16],
        "wind_u_10m_mean_ecmwf_ifs025": [5, -5], "wind_v_10m_mean_ecmwf_ifs025": [0, 0],
        "cloud_cover_mean_ecmwf_ifs025": [80, 70]
    ]
    let payload: [String: Any] = [
        "fetched": "2026-11-01T09:30:00Z", "timezone": "America/Denver", "query": ["pointId": "alta-base"],
        "dates": Array(dates.prefix(7)), "extended": ["dates": dates, "daily": calendar] as [String: Any],
        "past": ["dates": [past], "daily": ["snowfall_sum_ecmwf_ifs025": [0]]] as [String: Any],
        "periods": ["periods": periods, "daily": cycle] as [String: Any]
    ]
    let forecast = try await WeatherEngine.shared.forecast(JSONSerialization.data(withJSONObject: payload),
                                                           point: "alta-base", timezone: "America/Denver")
    #expect(forecast.past.snowfall == 4)
    let today = forecast.days[0].weather
    #expect(today.snow == 9 && today.models.map(\.snow) == [12, 3])
    #expect(today.grade == .good && today.agreement == .split)
    #expect(today.condition() == .rain && today.rain == 3)
    #expect(today.windFrom == .W && forecast.days[1].weather.windFrom == .E)
    #expect(today.low == -8 && today.high == 3 && today.gust == 42 && today.cloud == 80)
    #expect(forecast.days[1].weather.snow == nil && forecast.days[1].weather.condition() == .snow)
    #expect(forecast.days.prefix(2).snowfall == nil)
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
    let upcoming = forecast.nextHours(from: forecast.hours[330].start.addingTimeInterval(1800))
    #expect(upcoming.hours.map(\.start) == forecast.hours[330..<354].map(\.start))
    #expect(!upcoming.partial)
    let last = forecast.hourly(on: dates[14], part: nil)
    #expect(!last.partial)
    #expect(last.hours.map(\.start) == forecast.hours[336...360].map(\.start))
    let overnight = forecast.hourly(on: dates[13], part: .night)
    #expect(overnight.hours.count == 13 && !overnight.partial)
    #expect(forecast.period(dates[14], .day)?.source == nil)
    let day = forecast.hourly(on: dates[14], part: .day)
    let night = forecast.hourly(on: dates[14], part: .night)
    #expect(day.hours.map(\.start) == forecast.hours[343..<355].map(\.start))
    #expect(night.hours.map(\.start) == forecast.hours[355...366].map(\.start))
}

@Test func windRiskUsesUnroundedKilometersPerHour() {
    #expect(WindRisk.at(nil) == nil)
    #expect(WindRisk.at(39.9) == nil)
    #expect(WindRisk.at(40) == .uncomfortable)
    #expect(WindRisk.at(64.9) == .uncomfortable)
    #expect(WindRisk.at(65) == .liftHold)
    #expect(Units.metric.windDescription(nil) == "—")
    #expect(Units.metric.wind(39.99, includeUnit: false) == "<40.0")
    #expect(Units.metric.wind(40) == "40.0 km/h")
    #expect(Units.imperial.wind(64.99, includeUnit: false) == "<40.4")
    #expect(Units.imperial.wind(64) == "\(39.8.formatted()) mph")
    #expect(Units.imperial.windDescription(65) == "\(40.4.formatted()) mph, \(WindRisk.liftHold.title)")
}

@Test func stationReadingsExpireAndUseSelectedUnits() async throws {
    let data = Data(#"[{"station":"ALT","observations":[{"time":"2026-12-09T09:00:00Z","tempC":-5,"windKmh":16.1}]}]"#.utf8)
    let now = try Date("2026-12-09T09:30:00Z", strategy: .iso8601)
    let station = try await WeatherEngine.shared.station(data, id: "alta", now: now)
    #expect(Units.imperial.temperature(station.fresh(station.tempC, at: now)?.value) == "23°")
    #expect(Units.imperial.wind(station.windKmh?.value) == "10.0 mph")
    #expect(station.fresh(station.tempC, at: now.addingTimeInterval(9000)) == nil)
}

@Test func measurementPrecisionIsConsistentAcrossViews() {
    #expect(Units.imperial.rain(25.4) == "1.00 in")
    #expect(Units.imperial.rain(2.54, includeUnit: false) == "0.10")
    #expect(Units.imperial.rain(0.2) == "<0.01 in")
    #expect(Units.metric.rain(0, includeUnit: false) == "0.0")
    #expect(Units.metric.rain(1.27) == "1.3 mm")
    #expect(Units.imperial.amount(2.54) == "1.0 in")
    #expect(Units.metric.snow(0) == "0.0")
    #expect(Units.metric.snow(0.02) == "<0.1")
    #expect(Units.metric.amount(nil) == "—")
    #expect(Units.metric.distance(1000) == "1.0 km")
    #expect(Units.imperial.distance(1609.344) == "1.0 mi")
}

@Test func liftHoursSplitSnowAndHourlyDetailsAcrossSpringForward() async throws {
    let dates = (13...27).map { "2027-03-\($0)" }
    let start = try Date("2027-03-13T13:00:00Z", strategy: .iso8601)
    let ms = Int(start.timeIntervalSince1970) * 1000
    let hour = 3_600_000
    let periods: [[String: Any]] = [
        ["date": dates[0], "part": "day", "start": ms, "end": ms + 12 * hour],
        ["date": dates[0], "part": "night", "start": ms + 12 * hour, "end": ms + 23 * hour]
    ]
    let fields = [
        "snowfall_sum_gfs_seamless": Array(repeating: 4, count: 27),
        "rain_sum_gfs_seamless": Array(repeating: 1, count: 27),
        "wet_snowfall_sum_gfs_seamless": Array(repeating: 0, count: 27),
        "temperature_2m_min_gfs_seamless": Array(0..<27),
        "freezing_level_height_min_gfs_seamless": Array(1000..<1027)
    ]
    let payload: [String: Any] = [
        "fetched": start.ISO8601Format(), "timezone": "America/Denver",
        "query": ["pointId": "alta-base", "resortId": "alta"],
        "dates": Array(dates.prefix(7)), "extended": ["dates": dates, "daily": [:]] as [String: Any],
        "past": ["dates": [], "daily": [:]] as [String: Any],
        "periods": ["periods": periods, "daily": [:]] as [String: Any],
        "hourly": ["time": (0..<27).map { ms + $0 * hour }, "fields": fields] as [String: Any]
    ]
    let data = try JSONSerialization.data(withJSONObject: payload)
    let forecast = try await WeatherEngine.shared.forecast(data, point: "alta-base", timezone: "America/Denver")
    let day = try #require(forecast.period(dates[0], .day))
    let night = try #require(forecast.period(dates[0], .night))
    #expect(day.source?.host == "www.alta.com")
    #expect(day.end == night.start)
    #expect(day.weather.snow == 29 && day.weather.rain == 7.25)
    #expect(day.weather.low == 3 && day.weather.high == 10)
    #expect(day.weather.freezingLow == 1003 && day.weather.freezingHigh == 1010)
    #expect(night.weather.snow == 63 && forecast.days[0].weather.snow == 92)
    let sun = forecast.hourly(on: dates[0], part: .day)
    let moon = forecast.hourly(on: dates[0], part: .night)
    #expect(!sun.partial && !moon.partial)
    #expect(sun.hours.first?.start == day.start && sun.hours.first?.snow == 3)
    #expect(sun.hours.last?.end == night.start && sun.hours.last?.snow == 2)
    #expect(moon.hours.first?.start == night.start && moon.hours.first?.snow == 2)
    #expect(moon.hours.last?.end == night.end && moon.hours.last?.snow == 1)
    #expect(moon.hours.last?.isCurrent(at: night.end) == false)
}
