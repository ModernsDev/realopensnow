import SwiftUI

struct ForecastSelection: Identifiable {
    let place: Place
    let forecast: Forecast
    let date: String
    var part: Period.Part? = nil
    var id: String { place.id + date }
}

private enum ForecastRange: CaseIterable {
    case week, tenDays, extended, history

    var title: String {
        switch self {
        case .week: String(localized: "Next 7 days")
        case .tenDays: String(localized: "Next 10 days")
        case .extended: String(localized: "Next 15 days")
        case .history: String(localized: "Past 7 days")
        }
    }
}

struct DailyForecast: View {
    @Environment(SnowStore.self) private var store
    @State private var range = ForecastRange.tenDays
    let place: Place
    let forecast: Forecast
    let select: (ForecastSelection) -> Void

    private var days: [SnowDay] {
        switch range {
        case .week: Array(forecast.days.prefix(7))
        case .tenDays: Array(forecast.days.prefix(10))
        case .extended: forecast.days
        case .history: forecast.past
        }
    }

    var body: some View {
        let days = days
        let units = store.units
        VStack(alignment: .leading, spacing: 4) {
            PanelHeader(title: "Daily") {
                Menu {
                    Picker("Forecast range", selection: $range) {
                        ForEach(ForecastRange.allCases, id: \.self) { range in
                            Text(range.title).tag(range)
                        }
                    }
                } label: {
                    PanelMenuLabel(value: range.title)
                }
                .accessibilityIdentifier("forecast-range")
            }
            if days.isEmpty {
                Text("No data for this period").foregroundStyle(.secondary).paperCard(padding: 12)
            } else {
                ForecastTable(daily: true) {
                    ForEach(days) { day in
                        let today = day.date == forecast.days.first?.date
                        let weather = day.weather
                        Button {
                            select(ForecastSelection(place: place, forecast: forecast, date: day.date))
                        } label: {
                            ForecastColumn(time: today ? String(localized: "Today") : day.label("EEE"),
                                           date: day.label("Md"), condition: weather.condition(),
                                           temperature: units.temperature(weather.high), low: units.temperature(weather.low),
                                           snow: weather.snow, grade: weather.grade, rain: weather.rain,
                                           gust: weather.gust, windFrom: weather.windFrom, cloud: weather.cloud, highlighted: today)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("day-\(day.date)")
                        .accessibilityHint("View hourly forecast and details")
                    }
                }
                .id(range)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Snow 6 am to 6 am · Weather midnight to midnight")
                    if range == .history {
                        Text("Historical estimates from past forecasts")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 5)
            }
        }
    }
}

struct HourlyForecast: View {
    @Environment(SnowStore.self) private var store
    @State private var leadingHour: Date?
    let hours: [Hour]
    let place: Place
    var title: LocalizedStringKey = "Hourly"
    var partial = false

    var body: some View {
        let zone = place.zone
        VStack(alignment: .leading, spacing: 4) {
            PanelHeader(title: title) {
                if let date = leadingHour ?? hours.first?.start {
                    Text(date.local(zone, "MMMEd")).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            ForecastTable(daily: false) {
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
    let daily: Bool
    @ViewBuilder let columns: Columns

    var body: some View {
        let units = store.units
        HStack(spacing: 0) {
            ForecastRows(daily: daily, alignment: .leading) {
                Text(daily ? "Date" : "Time")
            } values: {
                Text("Weather")
                metric(daily ? "High" : "Temp", units.temperatureUnit)
                if daily { metric("Low", units.temperatureUnit) }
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

private struct ForecastRows<Heading: View, Values: View>: View {
    @ScaledMetric(relativeTo: .subheadline) private var rowHeight: CGFloat = 23
    let daily: Bool
    var alignment: HorizontalAlignment = .center
    @ViewBuilder let heading: Heading
    @ViewBuilder let values: Values

    var body: some View {
        VStack(alignment: alignment, spacing: 0) {
            heading.frame(height: daily ? rowHeight * 1.6 : rowHeight)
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
    var date: String?
    let condition: WeatherCondition
    let temperature: String
    var low: String?
    let snow: Double?
    let grade: Grade
    let rain: Double?
    let gust: Double?
    let windFrom: WindDirection?
    let cloud: Double?
    let highlighted: Bool

    private var units: Units { store.units }
    private var clouds: String? { cloud.map { String(Int($0.rounded())) } }
    private var temperatureLabel: String {
        if let low {
            return String(localized: "High \(temperature)") + ", " + String(localized: "Low \(low)")
        }
        return "\(String(localized: "Temperature")) \(temperature)"
    }

    var body: some View {
        let width = minimumWidth
        ForecastRows(daily: date != nil) {
            VStack(spacing: 0) {
                Text(time)
                    .font(.footnote.weight(highlighted ? .bold : .medium))
                    .foregroundStyle(highlighted ? Color.alpine : .ink)
                    .padding(.horizontal, 2)
                if let date {
                    Text(date).font(.caption).foregroundStyle(.secondary)
                }
            }
        } values: {
            WeatherSymbol(condition).font(.body)
            Text(temperature).fontWeight(.semibold)
            if let low { Text(low).foregroundStyle(Color.ink.opacity(0.75)) }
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
            time, date, condition.title, "\(temperatureLabel) (\(units.temperatureUnit))",
            "\(String(localized: "Snowfall")) \(units.amount(snow))",
            "\(String(localized: "Snow quality")) \(grade.title)",
            "\(String(localized: "Rain")) \(units.rain(rain))",
            "\(String(localized: "Peak gust")) \(units.wind(gust))",
            "\(String(localized: "Wind from")) \(windFrom?.title ?? "—")",
            "\(String(localized: "Cloud cover")) \(clouds.map { $0 + "%" } ?? "—")"
        ].compactMap { $0 }.joined(separator: ", "))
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
