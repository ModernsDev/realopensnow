import SwiftUI

struct HourlyForecast: View {
    @Environment(SnowStore.self) private var store
    @State private var leadingHour: Date?
    let hours: [Hour]
    let place: Place
    let title: LocalizedStringKey
    let partial: Bool

    var body: some View {
        let zone = place.zone
        VStack(alignment: .leading, spacing: 4) {
            PanelHeader(title: title) {
                if let date = leadingHour ?? hours.first?.start {
                    Text(date.local(zone, "MMMEd")).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            ForecastTable {
                ForEach(hours) { hour in
                    let now = hour.isCurrent(at: store.now)
                    ForecastColumn(time: now ? String(localized: "Now") : timeLabel(hour.start),
                                   condition: hour.condition(in: zone), temperature: store.units.temperature(hour.temperature),
                                   snow: hour.snow, grade: hour.grade, rain: hour.rain,
                                   gust: hour.gust, windFrom: hour.windFrom, cloud: hour.cloud, highlighted: now)
                }
            }
            .scrollPosition(id: $leadingHour, anchor: .leading)
            .onChange(of: hours.first?.start, initial: true) {
                leadingHour = hours.first(where: { $0.isCurrent(at: store.now) })?.start ?? hours.first?.start
            }
            if partial {
                Text("Partial data").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 5)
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

private struct ForecastTable<Columns: View>: View {
    @Environment(SnowStore.self) private var store
    @ViewBuilder let columns: Columns

    var body: some View {
        let units = store.units
        HStack(spacing: 0) {
            ForecastRows(alignment: .leading) {
                Text("Time")
                Text("Weather")
                metric("Temp", units.temperatureUnit)
                metric("Snowfall", units.snowUnit)
                Text("Quality")
                metric("Rain", units.rainUnit)
                metric("Gust", units.windUnit)
                Text("Wind from")
                metric("Cloud", "%")
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(Color.ink.opacity(0.8))
            .fixedSize(horizontal: true, vertical: false)
            .padding(.leading, 5)
            .padding(.trailing, 8)
            .overlay(alignment: .trailing) { Divider() }
            .accessibilityHidden(true)
            ScrollView(.horizontal) {
                HStack(spacing: 0) { columns }
                    .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
        }
        .foregroundStyle(Color.ink)
        .paperCard(padding: 5)
    }

    private func metric(_ name: LocalizedStringKey, _ unit: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(name)
            Text(verbatim: unit).font(.caption2).foregroundStyle(Color.ink.opacity(0.68))
        }
    }
}

private struct ForecastRows<Values: View>: View {
    @ScaledMetric(relativeTo: .subheadline) private var rowHeight: CGFloat = 23
    var alignment: HorizontalAlignment = .center
    @ViewBuilder let values: Values

    var body: some View {
        VStack(alignment: alignment, spacing: 0) {
            values.frame(height: rowHeight)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

private struct ForecastColumn: View {
    @Environment(SnowStore.self) private var store
    @ScaledMetric(relativeTo: .subheadline) private var minimumWidth: CGFloat = 48
    let time: String
    let condition: WeatherCondition
    let temperature: String
    let snow: Double?
    let grade: Grade
    let rain: Double?
    let gust: Double?
    let windFrom: WindDirection?
    let cloud: Double?
    let highlighted: Bool

    private var units: Units { store.units }
    private var clouds: String? { cloud.map { String(Int($0.rounded())) } }

    var body: some View {
        let width = minimumWidth
        ForecastRows {
            Text(time)
                .font(.footnote.weight(highlighted ? .bold : .medium))
                .foregroundStyle(highlighted ? Color.alpine : .ink)
                .padding(.horizontal, 2)
            WeatherSymbol(condition).font(.body)
            Text(temperature).fontWeight(.semibold)
            Text(units.snow(snow))
                .fontWeight(.bold)
                .foregroundStyle((snow ?? 0) > 0 ? Color.alpine : .ink.opacity(0.6))
            Text(grade.shortTitle)
                .font(.footnote.weight(.medium))
                .foregroundStyle(gradeColor)
            Text(units.rain(rain, includeUnit: false))
            Text(units.wind(gust, includeUnit: false))
            Text(windFrom?.title ?? "—").font(.footnote.weight(.medium))
            Text(clouds ?? "—")
        }
        .font(.subheadline.monospacedDigit())
        .containerRelativeFrame(.horizontal) { available, _ in
            available / max(1, (available / width).rounded(.down))
        }
        .background(highlighted ? Color.alpine.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([
            time, condition.title, "\(String(localized: "Temperature")) \(temperature) (\(units.temperatureUnit))",
            "\(String(localized: "Snowfall")) \(units.amount(snow))",
            "\(String(localized: "Snow quality")) \(grade.title)",
            "\(String(localized: "Rain")) \(units.rain(rain))",
            "\(String(localized: "Peak gust")) \(units.wind(gust))",
            "\(String(localized: "Wind from")) \(windFrom?.title ?? "—")",
            "\(String(localized: "Cloud cover")) \(clouds.map { $0 + "%" } ?? "—")"
        ].joined(separator: ", "))
    }

    private var gradeColor: Color {
        switch grade {
        case .unknown, .none: .ink.opacity(0.6)
        case .light: .ink
        case .good, .excellent: .alpine
        case .wet, .rain: grade.color
        }
    }
}
