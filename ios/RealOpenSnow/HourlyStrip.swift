import SwiftUI

private enum HourlyMetric: CaseIterable {
    case temperature, snow, rain, gust, cloud

    var name: String {
        switch self {
        case .temperature: String(localized: "Temperature")
        case .snow: String(localized: "Snowfall")
        case .rain: String(localized: "Rain")
        case .gust: String(localized: "Peak gust")
        case .cloud: String(localized: "Cloud cover")
        }
    }

    func unit(_ units: Units) -> String {
        switch self {
        case .temperature: units.temperatureUnit
        case .snow: units.snowUnit
        case .rain: units.rainUnit
        case .gust: units.windUnit
        case .cloud: "%"
        }
    }

    func label(_ hour: Hour, _ units: Units) -> String {
        switch self {
        case .temperature: units.temperature(hour.temperature)
        case .snow: units.snow(hour.snow)
        case .rain: units.rain(hour.rain, includeUnit: false)
        case .gust: units.wind(hour.gust, includeUnit: false)
        case .cloud: hour.cloud.map { "\(Int($0.rounded()))%" } ?? "—"
        }
    }
}

struct HourlyStrip: View {
    @Environment(SnowStore.self) private var store
    @State private var metric = HourlyMetric.temperature
    let hours: [Hour]
    let place: Place

    var body: some View {
        let units = store.units
        VStack(spacing: 0) {
            WeatherHeader {
                Label("Hourly", systemImage: "clock")
                    .weatherHeading()
            } action: {
                Menu {
                    Picker("Hourly forecast", selection: $metric) {
                        ForEach(HourlyMetric.allCases, id: \.self) { option in
                            Text(option.name).tag(option)
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text("\(metric.name) · \(metric.unit(units))")
                        Image(systemName: "chevron.down").font(.caption2.bold())
                    }
                    .font(.subheadline.weight(.medium))
                    .frame(minHeight: 44)
                }
                .accessibilityIdentifier("hourly-metric")
            }
            .padding(.horizontal, 16)
            Divider().padding(.horizontal, 16)
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    ForEach(hours) { hour in
                        let current = hour.isCurrent(at: store.now)
                        let interval = place.zone.secondsFromGMT(for: hour.start).isMultiple(of: 3600) ? "j" : "jm"
                        VStack(spacing: 10) {
                            Text(current ? String(localized: "Now") : hour.start.local(place.zone, interval))
                                .font(.subheadline.weight(.medium))
                            WeatherSymbol(hour.condition(in: place.zone))
                                .font(.system(size: 23))
                                .frame(height: 26)
                            Text(metric.label(hour, units))
                                .font(.title3.weight(.medium))
                        }
                        .lineLimit(1)
                        .frame(minWidth: 45)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.vertical, 15)
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, 12, for: .scrollContent)
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .id(place.id)
        }
        .weatherCard()
    }
}
