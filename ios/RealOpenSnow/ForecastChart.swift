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

struct ForecastChart: View {
    @Environment(SnowStore.self) private var store
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .subheadline) private var snowLabelHeight = 24
    @State private var range = ForecastRange.tenDays
    @State private var showSnowfall = true
    let place: Place
    let forecast: Forecast
    let currentTemperature: Double?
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
        VStack(alignment: .leading, spacing: 7) {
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
            Picker("Daily", selection: $showSnowfall) {
                Text("\(String(localized: "Snowfall")) · \(units.snowUnit)").tag(true)
                Text("\(String(localized: "Temperature")) · \(units.temperatureUnit)").tag(false)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("forecast-metric")
            if days.isEmpty {
                Text("No data for this period").foregroundStyle(.secondary).paperCard()
            } else {
                chart(days)
                    .paperCard(padding: 10)
                    .padding(.top, 7)
                if range == .history {
                    Text("Historical estimates from past forecasts")
                        .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 5)
                }
            }
        }
    }

    private func dayButton<Content: View>(_ day: SnowDay, @ViewBuilder label: () -> Content) -> some View {
        let weather = day.weather
        let units = store.units
        let low = units.temperature(weather.low)
        let high = units.temperature(weather.high)
        return Button {
            select(ForecastSelection(place: place, forecast: forecast, date: day.date))
        } label: {
            label()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(day.label("MMMEd")), \(units.amount(weather.snow)), \(weather.condition().title), \(low) – \(high)")
        .accessibilityHint("View hourly, day and night details")
        .accessibilityIdentifier("day-\(day.date)")
    }

    private func chart(_ days: [SnowDay]) -> some View {
        let units = store.units
        let scale = max(1, days.compactMap(\.weather.snow).max() ?? 0)
        let minimum = days.compactMap(\.weather.low).min() ?? 0
        let maximum = days.compactMap(\.weather.high).max() ?? 0
        return ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 0) {
                ForEach(days) { day in
                    let weather = day.weather
                    let today = day.date == forecast.days.first?.date
                    dayButton(day) {
                        VStack(spacing: 4) {
                            Text(today ? String(localized: "Today") : day.label("EEE"))
                                .font(.caption.weight(.medium))
                                .foregroundStyle(today ? Color.alpine : .secondary)
                            Text(day.label("d")).font(.subheadline.bold())
                            WeatherSymbol(weather: weather).font(.title3).frame(minHeight: 25)
                            if showSnowfall {
                                snowBar(weather, scale: scale)
                                temperature(weather.high)
                                temperature(weather.low).foregroundStyle(.secondary)
                            } else {
                                temperature(weather.high)
                                TemperatureRange(low: weather.low, high: weather.high, minimum: minimum, maximum: maximum,
                                                 current: today ? currentTemperature : nil)
                                temperature(weather.low).foregroundStyle(.secondary)
                                Text(units.amount(weather.snow))
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(Color.alpine)
                            }
                        }
                        .foregroundStyle(Color.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.68)
                        .padding(.vertical, 7)
                        .containerRelativeFrame(.horizontal, count: textSize.isAccessibilitySize ? 4 : 7, spacing: 0)
                        .background(today ? Color.alpine.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 12))
                        .contentShape(Rectangle())
                    }
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicatorsFlash(onAppear: true)
        .id(range)
    }

    private func snowBar(_ weather: Conditions, scale: Double) -> some View {
        let amount = weather.snow ?? 0
        let barHeight: CGFloat = 52
        return VStack(spacing: 4) {
            Text(store.units.snow(weather.snow))
                .font(.system(.subheadline, design: .rounded, weight: .bold))
                .foregroundStyle(amount > 0 ? Color.alpine : .secondary)
            RoundedRectangle(cornerRadius: 4)
                .fill(amount > 0 ? weather.grade.color.gradient : Color.secondary.opacity(0.22).gradient)
                .frame(width: 21, height: amount > 0 ? max(4, barHeight * amount / scale) : 2)
                .opacity(weather.snow == nil ? 0 : 1)
        }
        .frame(minHeight: barHeight + snowLabelHeight, alignment: .bottom)
    }

    private func temperature(_ value: Double?) -> some View {
        Text(store.units.temperature(value)).font(.footnote.monospacedDigit().weight(.medium))
    }
}

private struct TemperatureRange: View {
    let low: Double?
    let high: Double?
    let minimum: Double
    let maximum: Double
    let current: Double?

    var body: some View {
        let height: CGFloat = 58
        let position = { (value: Double) in
            maximum > minimum ? (maximum - value) / (maximum - minimum) * height : height / 2
        }
        ZStack(alignment: .top) {
            Capsule().fill(Color.secondary.opacity(0.1))
            if let low, let high, high >= low {
                let length = max(6, position(low) - position(high))
                Capsule()
                    .fill(Color.alpine.gradient)
                    .frame(height: length)
                    .offset(y: min(height - length, max(0, position((high + low) / 2) - length / 2)))
                if let current, (low...high).contains(current) {
                    Circle().fill(.white)
                        .overlay(Circle().stroke(Color.dusk, lineWidth: 1.5))
                        .frame(width: 8, height: 8)
                        .offset(y: position(current) - 4)
                }
            }
        }
        .frame(width: 12, height: height)
        .accessibilityHidden(true)
    }
}
