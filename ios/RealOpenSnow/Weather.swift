import CoreLocation
import Foundation

struct Coordinates: Codable, Hashable {
    let lat: Double
    let lon: Double

    init(lat: Double, lon: Double) {
        self.lat = (lat * 100_000).rounded() / 100_000
        self.lon = (lon * 100_000).rounded() / 100_000
    }

    var location: CLLocation { CLLocation(latitude: lat, longitude: lon) }
    var label: String { String(format: "%.4f, %.4f", lat, lon) }
    var query: [URLQueryItem] {
        [URLQueryItem(name: "lat", value: String(lat)), URLQueryItem(name: "lon", value: String(lon))]
    }
}

struct Point: Codable, Hashable, Identifiable {
    let id: String
    let kind: Kind
    let elevation: Double
    let lat: Double
    let lon: Double

    var coordinates: Coordinates { Coordinates(lat: lat, lon: lon) }

    enum Kind: String, Codable {
        case base, mid, top, reference, site, custom

        var title: String {
            switch self {
            case .base: String(localized: "Base")
            case .mid: String(localized: "Mid-mountain")
            case .top: String(localized: "Summit")
            case .reference: String(localized: "Station site")
            case .site: String(localized: "Resort")
            case .custom: String(localized: "Elevation")
            }
        }
    }
}

struct Place: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    let timezone: String
    let country: String
    let region: String
    let station: String?
    let points: [Point]

    var isPin: Bool { points.first?.kind == .custom }
    var zone: TimeZone { TimeZone(identifier: timezone)! }
    var subtitle: String {
        if isPin { return points[0].coordinates.label }
        let countryName = Locale.current.localizedString(forRegionCode: country) ?? country
        return [region, countryName].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    static func pin(_ coordinates: Coordinates, name: String, elevation: Double, timezone: String) -> Place {
        let id = "custom-" + UUID().uuidString
        let point = Point(id: id + "-point", kind: .custom, elevation: elevation, lat: coordinates.lat, lon: coordinates.lon)
        return Place(id: id, name: name, timezone: timezone, country: "", region: "", station: nil, points: [point])
    }

    func forecastPath(_ point: Point) -> URL {
        let hours = [URLQueryItem(name: "hourly", value: "1"), URLQueryItem(name: "hourlyRange", value: "full")]
        if !isPin { return WeatherAPI.url("forecast/" + point.id, hours) }
        return WeatherAPI.url("forecast", point.coordinates.query + hours + [
            URLQueryItem(name: "elevation", value: String(point.elevation)),
            URLQueryItem(name: "timezone", value: timezone),
            URLQueryItem(name: "resortId", value: id),
            URLQueryItem(name: "pointId", value: point.id)
        ])
    }
}

struct Catalog: Decodable {
    let defaults: [String]
    let places: [Place]
}

struct Matches: Decodable {
    let ids: [String]
    let coordinates: Coordinates?
}

enum Grade: String, Decodable {
    case unknown, none, light, good, excellent, wet, rain

    var shortTitle: String {
        switch self {
        case .unknown: "—"
        case .none: String(localized: "None")
        case .light: String(localized: "Light")
        case .good: String(localized: "Good")
        case .excellent: String(localized: "Excellent")
        case .wet: String(localized: "Wet")
        case .rain: String(localized: "Rain")
        }
    }

    var title: String {
        switch self {
        case .unknown: String(localized: "Unknown")
        case .none: String(localized: "No new snow")
        case .light: String(localized: "Light snow")
        case .good: String(localized: "Good snow")
        case .excellent: String(localized: "Excellent snow")
        case .wet: String(localized: "Wet snow")
        case .rain: String(localized: "Rain")
        }
    }
}

enum WindRisk: Double, CaseIterable {
    case uncomfortable = 40, liftHold = 65

    static func at(_ kmh: Double?) -> Self? {
        guard let kmh else { return nil }
        return allCases.last { kmh >= $0.rawValue }
    }

    var title: String {
        switch self {
        case .uncomfortable: String(localized: "Uncomfortable wind")
        case .liftHold: String(localized: "Possible lift hold")
        }
    }
}

enum WindDirection: String, Decodable {
    case N, NNE, NE, ENE, E, ESE, SE, SSE, S, SSW, SW, WSW, W, WNW, NW, NNW

    var title: String { NSLocalizedString(rawValue, comment: "") }
}

enum Agreement: String, Decodable {
    case agree, split, wide, uncertain

    var title: String {
        switch self {
        case .agree: String(localized: "Models agree")
        case .split: String(localized: "Mixed outlook")
        case .wide: String(localized: "Wide spread")
        case .uncertain: String(localized: "Snow uncertain")
        }
    }
}

struct ModelSnow: Identifiable, Decodable {
    let name: String
    let snow: Double

    var id: String { name }
}

enum WeatherCondition: String {
    case sunny = "sun.max.fill"
    case clear = "moon.stars.fill"
    case partlySunny = "cloud.sun.fill"
    case partlyClear = "cloud.moon.fill"
    case cloudy = "cloud.fill"
    case snow = "cloud.snow.fill"
    case sleet = "cloud.sleet.fill"
    case rain = "cloud.rain.fill"
    case unknown = "minus"

    var title: String {
        switch self {
        case .sunny: String(localized: "Sunny")
        case .clear: String(localized: "Clear")
        case .partlySunny, .partlyClear: String(localized: "Partly cloudy")
        case .cloudy: String(localized: "Cloudy")
        case .snow: String(localized: "Snow")
        case .sleet: String(localized: "Rain and snow")
        case .rain: String(localized: "Rain")
        case .unknown: String(localized: "Unknown")
        }
    }

    static func sky(_ cloud: Double?, night: Bool) -> Self {
        guard let cloud else { return .unknown }
        if cloud >= 75 { return .cloudy }
        if cloud >= 30 { return night ? .partlyClear : .partlySunny }
        return night ? .clear : .sunny
    }
}

struct Conditions: Decodable {
    private let weatherSnow: Double?
    private let weatherGrade: Grade
    let snow: Double?
    let low: Double?
    let high: Double?
    let gust: Double?
    let windFrom: WindDirection?
    let cloud: Double?
    let rain: Double?
    let freezingLow: Double?
    let freezingHigh: Double?
    let grade: Grade
    let agreement: Agreement?
    let models: [ModelSnow]

    func condition(night: Bool = false) -> WeatherCondition {
        if weatherGrade == .rain { return .rain }
        if weatherGrade == .wet, let rain, rain >= 1 { return .sleet }
        if let weatherSnow, weatherSnow >= 0.1 { return .snow }
        return .sky(cloud, night: night)
    }
}

struct SnowDay: Identifiable, Decodable {
    let date: String
    let weather: Conditions
    var id: String { date }

    func label(_ template: String) -> String {
        let parser = Date.ISO8601FormatStyle().year().month().day()
        guard let day = try? parser.parse(date) else { return date }
        let format = DateFormatter()
        format.timeZone = .gmt
        format.setLocalizedDateFormatFromTemplate(template)
        return format.string(from: day)
    }
}

struct Period: Identifiable, Decodable {
    let date: String
    let part: Part
    let start: Date
    let end: Date
    let weather: Conditions
    let source: URL?
    let edges: [Hour]?
    var id: Date { start }

    enum Part: String, Decodable, CaseIterable {
        case day, night

        var title: String { self == .day ? String(localized: "Day") : String(localized: "Night") }
        var icon: String { self == .day ? "sun.max.fill" : "moon.fill" }
    }
}

struct Hour: Identifiable, Decodable {
    let start: Date
    let end: Date
    let temperature: Double?
    let snow: Double?
    let grade: Grade
    let rain: Double?
    let gust: Double?
    let windFrom: WindDirection?
    let cloud: Double?
    var id: Date { start }

    var hasData: Bool {
        temperature != nil || snow != nil || rain != nil || gust != nil || windFrom != nil || cloud != nil
    }

    func isCurrent(at date: Date) -> Bool {
        start <= date && date < end
    }

    func condition(in zone: TimeZone, part: Period.Part? = nil) -> WeatherCondition {
        if (snow ?? 0) > 0 && (rain ?? 0) > 0 { return .sleet }
        if (snow ?? 0) > 0 { return .snow }
        if (rain ?? 0) > 0 { return .rain }
        if let part { return .sky(cloud, night: part == .night) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let night = !(6..<18).contains(calendar.component(.hour, from: start))
        return .sky(cloud, night: night)
    }
}

enum NightPreference: String, CaseIterable {
    case snowiest, quality

    var title: String {
        switch self {
        case .snowiest: String(localized: "Snowiest night")
        case .quality: String(localized: "Quality snow")
        }
    }

    func includes(_ weather: Conditions) -> Bool {
        guard (weather.snow ?? 0) >= 0.1 else { return false }
        if self == .snowiest { return true }
        return (weather.grade == .good || weather.grade == .excellent) &&
            (weather.agreement == .agree || weather.agreement == .split)
    }
}

struct Forecast: Decodable {
    let fetched: Date
    let timezone: String
    let days: [SnowDay]
    let past: [SnowDay]
    let periods: [Period]
    let hours: [Hour]

    func nextHours(from now: Date) -> (hours: [Hour], partial: Bool) {
        let selected = Array(hours.drop { $0.end <= now }.prefix(24))
        guard selected.contains(where: \.hasData) else { return ([], false) }
        return (selected, selected.count < 24 || selected.contains { !$0.hasData })
    }

    func hourly(on date: String, part: Period.Part?) -> (hours: [Hour], partial: Bool) {
        let range: Range<Date>
        var edges: [Hour]?
        if let part {
            guard let period = period(date, part) else { return ([], false) }
            range = period.start..<period.end
            edges = period.edges
        } else {
            guard let zone = TimeZone(identifier: timezone),
                  let start = try? Date.ISO8601FormatStyle(timeZone: zone).year().month().day().parse(date)
            else { return ([], false) }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            guard let day = calendar.dateInterval(of: .day, for: start) else { return ([], false) }
            range = day.start..<day.end
        }
        if let edges {
            let full = hours.filter { $0.start >= range.lowerBound && $0.end <= range.upperBound }
            let selected = (full + edges).sorted { $0.start < $1.start }
            guard selected.contains(where: \.hasData) else { return ([], false) }
            let duration = selected.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
            return (selected, duration < range.upperBound.timeIntervalSince(range.lowerBound) || selected.contains { !$0.hasData })
        }
        let selected = hours.filter { range.contains($0.start) }
        guard selected.contains(where: \.hasData) else { return ([], false) }
        let expected = ceil(range.upperBound.timeIntervalSince1970 / 3600) - ceil(range.lowerBound.timeIntervalSince1970 / 3600)
        let partial = selected.count < Int(expected) || selected.contains { !$0.hasData }
        return (selected, partial)
    }

    func isToday(_ now: Date) -> Bool {
        guard let zone = TimeZone(identifier: timezone) else { return false }
        let date = now.formatted(Date.ISO8601FormatStyle(timeZone: zone).year().month().day())
        return date == days.first?.date
    }

    func fresh(at now: Date) -> Bool {
        now.timeIntervalSince(fetched) < 6 * 3600 && isToday(now)
    }

    func nights(from now: Date) -> [Period] {
        Array(periods.lazy.filter { $0.part == .night && $0.end > now }.prefix(7))
    }

    func snowiestNight(from now: Date, preference: NightPreference = .snowiest) -> Period? {
        let candidates = nights(from: now).filter { preference.includes($0.weather) }
        return candidates.max { ($0.weather.snow ?? 0) < ($1.weather.snow ?? 0) }
    }

    func period(_ date: String, _ part: Period.Part) -> Period? {
        periods.first { $0.date == date && $0.part == part }
    }

    func snowWindow(_ date: String, in zone: TimeZone) -> String {
        guard let day = period(date, .day), let night = period(date, .night) else { return "—" }
        return String(localized: "\(day.start.local(zone, "jm")) to next day \(night.end.local(zone, "jm"))")
    }

    func day(_ date: String) -> SnowDay? {
        days.first { $0.date == date } ?? past.first { $0.date == date }
    }
}

extension Collection where Element == SnowDay {
    var snowfall: Double? {
        let amounts = compactMap(\.weather.snow)
        return !isEmpty && amounts.count == count ? amounts.reduce(0, +) : nil
    }
}

struct Station: Decodable {
    struct Reading: Decodable {
        let cm: Double?
        let trace: Bool?
        let value: Double?
        let observedAt: Date
    }

    let newSnow: Reading?
    let depth: Reading?
    let tempC: Reading?
    let windKmh: Reading?
    let maxAgeHours: Double

    func fresh(_ reading: Reading?, at now: Date) -> Reading? {
        guard let reading, (0..<(maxAgeHours * 3600)).contains(now.timeIntervalSince(reading.observedAt)) else {
            return nil
        }
        return reading
    }
}

enum Units: String, Codable, CaseIterable {
    case metric, imperial

    var snowUnit: String { self == .metric ? "cm" : "in" }
    var temperatureUnit: String { self == .metric ? "°C" : "°F" }
    var rainUnit: String { self == .metric ? "mm" : "in" }
    var windUnit: String { self == .metric ? "km/h" : "mph" }

    private func precipitation(_ value: Double, hundredths: Bool = false) -> String {
        let threshold = hundredths ? 0.01 : 0.1
        let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(hundredths ? 2 : 1))
        return value > 0 && value < threshold ? "<" + threshold.formatted(format) : value.formatted(format)
    }

    func snow(_ cm: Double?) -> String {
        guard let cm else { return "—" }
        return precipitation(self == .metric ? cm : cm / 2.54)
    }

    func amount(_ cm: Double?) -> String {
        cm == nil ? "—" : "\(snow(cm)) \(snowUnit)"
    }

    func temperature(_ celsius: Double?, includeUnit: Bool = false) -> String {
        guard let celsius else { return "—" }
        let n = self == .metric ? celsius : celsius * 1.8 + 32
        return "\(Int(n.rounded()))\(includeUnit ? temperatureUnit : "°")"
    }

    func wind(_ kmh: Double?, includeUnit: Bool = true) -> String {
        guard let kmh else { return "—" }
        let factor = self == .metric ? 1.0 : 1.609344
        let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1))
        var value = (kmh / factor).formatted(format)
        if WindRisk.allCases.contains(where: { kmh < $0.rawValue && value == ($0.rawValue / factor).formatted(format) }) {
            value = "<" + value
        }
        return includeUnit ? "\(value) \(windUnit)" : value
    }

    func windDescription(_ kmh: Double?) -> String {
        guard let risk = WindRisk.at(kmh) else { return wind(kmh) }
        return "\(wind(kmh)), \(risk.title)"
    }

    func rain(_ mm: Double?, includeUnit: Bool = true) -> String {
        guard let mm else { return "—" }
        let amount = precipitation(self == .metric ? mm : mm / 25.4, hundredths: self == .imperial)
        return includeUnit ? "\(amount) \(rainUnit)" : amount
    }

    func elevation(_ meters: Double) -> String {
        let n = self == .metric ? meters : meters / 0.3048
        return "\(Int(n.rounded()).formatted()) \(self == .metric ? "m" : "ft")"
    }

    func distance(_ meters: Double) -> String {
        let n = meters / (self == .metric ? 1000 : 1609.344)
        return "\(n.formatted(.number.precision(.fractionLength(1)))) \(self == .metric ? "km" : "mi")"
    }
}
