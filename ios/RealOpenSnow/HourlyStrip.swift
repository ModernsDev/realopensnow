import SwiftUI

private enum HourlyMetric: CaseIterable {
    case snow, temperature, rain, gust, cloud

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
    @ScaledMetric(relativeTo: .subheadline) private var minimumWidth: CGFloat = 64
    @State private var metric = HourlyMetric.snow
    let hours: [Hour]
    let place: Place
    var title: LocalizedStringKey = "Hourly"
    var partial = false

    var body: some View {
        let units = store.units
        let columnWidth = minimumWidth
        VStack(alignment: .leading, spacing: 7) {
            PanelHeader(title: title) {
                Menu {
                    Picker("Hourly forecast", selection: $metric) {
                        ForEach(HourlyMetric.allCases, id: \.self) { option in
                            Text(option.name).tag(option)
                        }
                    }
                } label: {
                    PanelMenuLabel(value: "\(metric.name) · \(metric.unit(units))")
                }
                .accessibilityIdentifier("hourly-metric")
            }
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(hours) { hour in
                            let current = hour.isCurrent(at: store.now)
                            VStack(spacing: 6) {
                                Text(current ? String(localized: "Now") : timeLabel(hour.start))
                                    .font(.subheadline.weight(current ? .bold : .medium))
                                    .foregroundStyle(current ? Color.alpine : .secondary)
                                WeatherSymbol(hour.condition(in: place.zone))
                                    .font(.title3)
                                    .frame(minHeight: 24)
                                Text(metric.label(hour, units))
                                    .font(.system(.headline, design: .rounded, weight: .bold))
                                    .foregroundStyle(Color.ink)
                            }
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                            .padding(.vertical, 7)
                            .containerRelativeFrame(.horizontal) { width, _ in
                                width / max(1, (width / columnWidth).rounded(.down))
                            }
                            .background(current ? Color.alpine.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 12))
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)
                .onAppear {
                    if let current = hours.first(where: { $0.isCurrent(at: store.now) }), current.id != hours.first?.id {
                        reader.scrollTo(current.id, anchor: .leading)
                    }
                }
            }
            .id(hours.first?.start)
            .paperCard(padding: 8)
            if partial {
                Text("Partial data")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
            }
        }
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
