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
    var title: LocalizedStringKey = "Hourly"
    var partial = false

    var body: some View {
        let units = store.units
        VStack(spacing: 0) {
            WeatherHeader {
                Label(title, systemImage: "clock")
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
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    HStack(spacing: 12) {
                        ForEach(hours) { hour in
                            let current = hour.isCurrent(at: store.now)
                            VStack(spacing: 10) {
                                Text(current ? String(localized: "Now") : timeLabel(hour.start))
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
                .mask {
                    LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.04),
                                           .init(color: .black, location: 0.96), .init(color: .clear, location: 1)],
                                   startPoint: .leading, endPoint: .trailing)
                }
                .onAppear {
                    if let current = hours.first(where: { $0.isCurrent(at: store.now) }), current.id != hours.first?.id {
                        reader.scrollTo(current.id, anchor: .center)
                    }
                }
            }
            .id(hours.first?.start)
            if partial {
                Text("Partial data")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 12)
            }
        }
        .weatherCard()
    }

    private func timeLabel(_ date: Date) -> String {
        let zone = place.zone
        let repeated = zone.secondsFromGMT(for: date.addingTimeInterval(-3600)) >
            zone.secondsFromGMT(for: date.addingTimeInterval(3600))
        let time = zone.secondsFromGMT(for: date).isMultiple(of: 3600) ? "j" : "jm"
        if repeated, let abbreviation = zone.abbreviation(for: date) {
            return "\(date.local(zone, time)) \(abbreviation)"
        }
        let midnight = date != hours.first?.start && Calendar.current.dateComponents(in: zone, from: date).hour == 0
        return date.local(zone, midnight ? "E" + time : time)
    }
}
