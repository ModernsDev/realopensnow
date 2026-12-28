import Foundation
import JavaScriptCore

enum WeatherError: LocalizedError, Equatable {
    case engine, invalid, expired, limited, server(Int)

    var errorDescription: String? {
        switch self {
        case .engine: String(localized: "Could not load the forecast engine.")
        case .invalid: String(localized: "The weather service sent an invalid response.")
        case .expired: String(localized: "The latest forecast is out of date.")
        case .limited: String(localized: "Too many requests. Try again in a minute.")
        case .server(let status): String(localized: "Weather service unavailable (\(status)).")
        }
    }
}

actor WeatherEngine {
    static let shared = WeatherEngine()
    private var engine: JSValue?

    private func run<T: Decodable>(_ name: String, _ inputs: [Any] = []) throws -> T {
        if engine == nil {
            guard let context = JSContext(), let url = Bundle.main.url(forResource: "SnowEngine", withExtension: "js") else {
                throw WeatherError.engine
            }
            context.evaluateScript(try String(contentsOf: url, encoding: .utf8), withSourceURL: url)
            guard context.exception == nil else { throw WeatherError.engine }
            engine = context.objectForKeyedSubscript("SnowEngine")
        }
        guard let engine, let result = engine.invokeMethod(name, withArguments: inputs), result.isString,
              let output = result.toString() else {
            engine?.context.exception = nil
            throw WeatherError.invalid
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return try decoder.decode(T.self, from: Data(output.utf8))
    }

    func catalog() throws -> Catalog { try run("catalog") }

    func search(_ text: String) throws -> Matches { try run("search", [text]) }

    func forecast(_ data: Data, point: String, timezone: String) throws -> Forecast {
        try run("forecast", [String(decoding: data, as: UTF8.self), point, timezone])
    }

    func station(_ data: Data, id: String, now: Date) throws -> Station {
        try run("station", [String(decoding: data, as: UTF8.self), id, now.timeIntervalSince1970 * 1000])
    }
}

enum WeatherAPI {
    static func url(_ path: String, _ query: [URLQueryItem] = []) -> URL {
        var components = URLComponents(string: "https://snow.moderns.dev/api/" + path)!
        #if DEBUG && targetEnvironment(simulator)
        if let value = ProcessInfo.processInfo.environment["REALOPENSNOW_LOCAL_PORT"], let port = UInt16(value) {
            components.scheme = "http"
            components.host = "127.0.0.1"
            components.port = Int(port)
        }
        #endif
        if !query.isEmpty { components.queryItems = query }
        return components.url!
    }

    private static func get(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        let chinese = Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true
        request.setValue(chinese ? "zh" : "en", forHTTPHeaderField: "Accept-Language")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw WeatherError.invalid }
        switch http.statusCode {
        case 200: return data
        case 429: throw WeatherError.limited
        default: throw WeatherError.server(http.statusCode)
        }
    }

    static func resolve(_ coordinates: Coordinates, name: String) async throws -> Place {
        struct LocationInfo: Decodable {
            let elevation: Double
            let timezone: String
        }
        let data = try await get(url("location", coordinates.query))
        let info = try JSONDecoder().decode(LocationInfo.self, from: data)
        guard TimeZone(identifier: info.timezone) != nil, (-500...9000).contains(info.elevation) else {
            throw WeatherError.invalid
        }
        return Place.pin(coordinates, name: name, elevation: info.elevation, timezone: info.timezone)
    }

    static func forecast(_ place: Place, point: Point) async throws -> Forecast {
        let data = try await get(place.forecastPath(point))
        let result = try await WeatherEngine.shared.forecast(data, point: point.id, timezone: place.timezone)
        guard result.fresh(at: .now) else { throw WeatherError.expired }
        return result
    }

    static func station(_ place: Place) async throws -> Station {
        let data = try await get(url("observations/" + place.id))
        return try await WeatherEngine.shared.station(data, id: place.id, now: .now)
    }
}
