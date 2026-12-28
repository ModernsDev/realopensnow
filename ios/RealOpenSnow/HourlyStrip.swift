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
        VStack(spacing: 6) {
            HStack {
                PanelTitle("Hourly")
                Spacer()
                Menu {
                    Picker("Hourly forecast", selection: $metric) {
                        ForEach(HourlyMetric.allCases, id: \.self) { option in
                            Text(option.name).tag(option)
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text("\(metric.name) · \(metric.unit(units))")
                        Image(systemName: "chevron.down").font(.caption.bold())
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 34)
                }
                .accessibilityIdentifier("hourly-metric")
            }
            .padding(.horizontal, 19)
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(hours) { hour in
                        let current = hour.start == hours[0].start
                        let symbol = hour.symbol(in: place.zone)
                        VStack(spacing: 6) {
                            Text(current ? String(localized: "Now") : hour.start.local(place.zone, "jm"))
                                .font(.caption.weight(.medium))
                                .foregroundStyle(current ? Color.alpine : Color.secondary)
                            Image(systemName: symbol)
                                .font(.system(size: 20, weight: .medium))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(symbol.contains("sun.max") ? Color.orange : Color.alpine,
                                                 symbol.contains("sun") ? Color.orange : Color.alpine.opacity(0.7))
                                .frame(height: 22)
                            Text(metric.label(hour, units))
                                .font(.system(.subheadline, design: .rounded, weight: .bold))
                        }
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .frame(minWidth: 57)
                        .padding(.vertical, 8)
                        .background(current ? Color.alpine.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 13))
                        .accessibilityElement(children: .combine)
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .id(place.id)
        }
        .padding(.vertical, 9)
        .background(Color.paper)
    }
}
