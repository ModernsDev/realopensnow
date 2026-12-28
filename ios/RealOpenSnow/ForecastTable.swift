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
        ForecastTable(daily: true) {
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
        } rows: {
            if days.isEmpty {
                Text("No data for this period").foregroundStyle(.secondary).padding(.vertical, 10)
            }
            ForEach(days) { day in
                let today = day.date == forecast.days.first?.date
                let weather = day.weather
                Button {
                    select(ForecastSelection(place: place, forecast: forecast, date: day.date))
                } label: {
                    ForecastRow(time: today ? String(localized: "Today") : day.label("EEEd"),
                                condition: weather.condition(),
                                temperature: "\(units.temperature(weather.low)) / \(units.temperature(weather.high))",
                                snow: weather.snow, rain: weather.rain, gust: weather.gust, cloud: weather.cloud,
                                highlighted: today, daily: true)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("day-\(day.date)")
                .accessibilityHint("View hourly forecast and details")
                if day.id != days.last?.id { Divider() }
            }
            if !days.isEmpty {
                Divider()
                Text("Snow 6 am to 6 am · Weather midnight to midnight")
                    .font(.caption).foregroundStyle(.secondary).padding(.vertical, 6)
                if range == .history {
                    Text("Historical estimates from past forecasts")
                        .font(.caption).foregroundStyle(.secondary).padding(.bottom, 6)
                }
            }
        }
    }
}

struct HourlyForecast: View {
    @Environment(SnowStore.self) private var store
    let hours: [Hour]
    let place: Place
    var title: LocalizedStringKey = "Hourly"
    var partial = false

    var body: some View {
        let zone = place.zone
        ForecastTable(daily: false) {
            PanelHeader(title: title) {
                if let first = hours.first {
                    Text(first.start.local(zone, "MMMEd")).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        } rows: {
            ForEach(hours) { hour in
                let now = hour.isCurrent(at: store.now)
                if hour.start != hours.first?.start && Calendar.current.dateComponents(in: zone, from: hour.start).hour == 0 {
                    Text(hour.start.local(zone, "MMMEd"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                        .accessibilityAddTraits(.isHeader)
                }
                ForecastRow(time: now ? String(localized: "Now") : timeLabel(hour.start),
                            condition: hour.condition(in: zone), temperature: store.units.temperature(hour.temperature),
                            snow: hour.snow, rain: hour.rain, gust: hour.gust, cloud: hour.cloud,
                            highlighted: now, daily: false)
                if hour.id != hours.last?.id { Divider() }
            }
            if partial {
                Text("Partial data").font(.footnote).foregroundStyle(.secondary).padding(.vertical, 5)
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
        return date.local(zone, time)
    }
}

private struct ForecastTable<Heading: View, Rows: View>: View {
    @Environment(SnowStore.self) private var store
    @Environment(\.dynamicTypeSize) private var textSize
    let daily: Bool
    @ViewBuilder let heading: Heading
    @ViewBuilder let rows: Rows

    var body: some View {
        let units = store.units
        VStack(alignment: .leading, spacing: 6) {
            heading
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                Section {
                    rows
                } header: {
                    if textSize < .xxLarge {
                        ForecastColumns {
                            Text(daily ? "Date" : "Time")
                        } temperature: {
                            column(daily ? "Low / High" : "Temp", units.temperatureUnit)
                        } metrics: {
                            column("Snowfall", units.snowUnit)
                            column("Rain", units.rainUnit)
                            column("Gust", units.windUnit)
                            column("Cloud", "%")
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.ink.opacity(0.75))
                        .padding(.vertical, 5)
                        .background(Color.paper)
                        .overlay(alignment: .bottom) { Divider() }
                        .accessibilityHidden(true)
                    }
                }
            }
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .paperCard(padding: 0)
        }
    }

    private func column(_ name: LocalizedStringKey, _ unit: String) -> some View {
        VStack(spacing: 0) {
            Text(name)
            Text(verbatim: unit).font(.caption2)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct ForecastColumns<Leading: View, Temperature: View, Metrics: View>: View {
    @ViewBuilder let leading: Leading
    @ViewBuilder let temperature: Temperature
    @ViewBuilder let metrics: Metrics

    var body: some View {
        HStack(spacing: 2) {
            leading.frame(width: 82, alignment: .leading)
            temperature.padding(.horizontal, 3).frame(width: 78)
            metrics
        }
        .lineLimit(1)
        .minimumScaleFactor(0.72)
    }
}

private struct ForecastRow: View {
    @Environment(SnowStore.self) private var store
    @Environment(\.dynamicTypeSize) private var textSize
    let time: String
    let condition: WeatherCondition
    let temperature: String
    let snow: Double?
    let rain: Double?
    let gust: Double?
    let cloud: Double?
    let highlighted: Bool
    let daily: Bool

    private var units: Units { store.units }
    private var clouds: String? { cloud.map { String(Int($0.rounded())) } }
    private var cloudPercent: String { clouds.map { $0 + "%" } ?? "—" }
    private var temperatureLabel: String {
        daily ? String(localized: "Low / High") : String(localized: "Temperature")
    }

    var body: some View {
        Group {
            if textSize >= .xxLarge {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        timestamp
                        WeatherSymbol(condition)
                        Text(condition.title)
                    }
                    LabeledContent("\(temperatureLabel) (\(units.temperatureUnit))", value: temperature)
                    LabeledContent("Snowfall", value: units.amount(snow)).foregroundStyle(snowColor)
                    LabeledContent("Rain", value: units.rain(rain))
                    LabeledContent("Peak gust", value: units.wind(gust))
                    LabeledContent("Cloud cover", value: cloudPercent)
                }
                .padding(.vertical, 6)
            } else {
                ForecastColumns {
                    HStack(spacing: 2) {
                        timestamp
                        Spacer(minLength: 0)
                        WeatherSymbol(condition).font(.body).frame(width: 23)
                    }
                } temperature: {
                    Text(temperature).fontWeight(.medium)
                } metrics: {
                    Text(units.snow(snow))
                        .fontWeight(.semibold)
                        .foregroundStyle(snowColor)
                        .frame(maxWidth: .infinity)
                    Text(units.rain(rain, includeUnit: false)).frame(maxWidth: .infinity)
                    Text(units.wind(gust, includeUnit: false)).frame(maxWidth: .infinity)
                    Text(clouds ?? "—").frame(maxWidth: .infinity)
                }
            }
        }
        .font(.subheadline.monospacedDigit())
        .frame(minHeight: daily ? 44 : 34)
        .background(highlighted ? Color.alpine.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 9))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([
            time, condition.title, "\(temperatureLabel) (\(units.temperatureUnit)) \(temperature)",
            "\(String(localized: "Snowfall")) \(units.amount(snow))",
            "\(String(localized: "Rain")) \(units.rain(rain))",
            "\(String(localized: "Peak gust")) \(units.wind(gust))",
            "\(String(localized: "Cloud cover")) \(cloudPercent)"
        ].joined(separator: ", "))
    }

    private var timestamp: some View {
        Text(time).fontWeight(highlighted ? .bold : .medium)
            .foregroundStyle(highlighted ? Color.alpine : .ink)
    }

    private var snowColor: Color {
        (snow ?? 0) > 0 ? Color.alpine : .ink.opacity(0.65)
    }
}
