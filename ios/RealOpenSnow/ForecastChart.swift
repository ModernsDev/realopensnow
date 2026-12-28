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
        case .tenDays: String(localized: "10-Day Forecast")
        case .extended: String(localized: "Next 15 days")
        case .history: String(localized: "Past 7 days")
        }
    }
}

struct ForecastChart: View {
    @Environment(SnowStore.self) private var store
    @Environment(\.dynamicTypeSize) private var textSize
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
        VStack(alignment: .leading, spacing: 0) {
            WeatherHeader {
                Menu {
                    Picker("Forecast range", selection: $range) {
                        ForEach(ForecastRange.allCases, id: \.self) { range in
                            Text(range.title).tag(range)
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "calendar")
                        Text(range.title)
                        Image(systemName: "chevron.down").font(.caption2.bold())
                    }
                    .weatherHeading()
                }
                .accessibilityIdentifier("forecast-range")
            } action: {
                Button {
                    showSnowfall.toggle()
                } label: {
                    Label(showSnowfall ? "Temperature" : "Snowfall",
                          systemImage: showSnowfall ? "list.bullet" : "chart.bar.fill")
                        .font(.subheadline.weight(.medium))
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("forecast-metric")
            }
            Divider()
            if showSnowfall {
                HStack(spacing: 5) {
                    Text("Snowfall")
                    Text(verbatim: store.units.snowUnit)
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.top, 10)
                snowChart(days)
            } else {
                let low = days.compactMap(\.weather.low).min() ?? 0
                let high = days.compactMap(\.weather.high).max() ?? 0
                ForEach(days) { day in
                    let today = day.date == forecast.days.first?.date
                    dayButton(day) {
                        DailyRow(day: day, today: today, units: store.units, minimum: low, maximum: high,
                                 current: today ? currentTemperature : nil)
                    }
                    if day.id != days.last?.id { Divider() }
                }
            }
            if range == .history {
                Text("Historical estimates from past forecasts")
                    .font(.footnote).foregroundStyle(.secondary).padding(.vertical, 12)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
        .weatherCard()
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

    private func snowChart(_ days: [SnowDay]) -> some View {
        let scale = max(1, days.compactMap(\.weather.snow).max() ?? 0)
        return ScrollView(.horizontal) {
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(days) { day in
                    let weather = day.weather
                    let amount = weather.snow ?? 0
                    let today = day.date == forecast.days.first?.date
                    dayButton(day) {
                        VStack(spacing: 6) {
                            Text(today ? String(localized: "Today") : day.label("EEE"))
                            Text(day.label("d")).font(.subheadline.bold())
                            WeatherSymbol(weather: weather).font(.title3).frame(height: 25)
                            VStack(spacing: 4) {
                                Text(store.units.snow(weather.snow)).font(.subheadline.bold())
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(amount > 0 ? weather.grade.color.gradient : Color.white.opacity(0.22).gradient)
                                    .frame(width: 22, height: amount > 0 ? max(4, 68 * amount / scale) : 2)
                                    .opacity(weather.snow == nil ? 0 : 1)
                            }
                            .frame(minHeight: 92, alignment: .bottom)
                            Text(store.units.temperature(weather.high))
                            Text(store.units.temperature(weather.low)).foregroundStyle(.secondary)
                        }
                        .font(.caption)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .padding(.vertical, 9)
                        .containerRelativeFrame(.horizontal, count: textSize.isAccessibilitySize ? 4 : 7, spacing: 0)
                        .background(today ? Color.white.opacity(0.11) : .clear, in: RoundedRectangle(cornerRadius: 12))
                        .contentShape(Rectangle())
                    }
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicatorsFlash(trigger: range)
        .padding(.vertical, 10)
        .id(range)
    }
}

private struct DailyRow: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .title3) private var temperatureWidth = 44
    let day: SnowDay
    let today: Bool
    let units: Units
    let minimum: Double
    let maximum: Double
    let current: Double?

    var body: some View {
        let weather = day.weather
        let layout = textSize >= .xxxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) :
            AnyLayout(HStackLayout(spacing: 8))
        layout {
            HStack(spacing: textSize >= .xxxLarge ? 14 : 0) {
                Text(today ? String(localized: "Today") : day.label("EEE"))
                    .frame(minWidth: 62, alignment: .leading)
                VStack(spacing: 1) {
                    WeatherSymbol(weather: weather).font(.title2)
                    if weather.snow != 0 {
                        Text(units.amount(weather.snow))
                            .foregroundStyle(Color(red: 0.48, green: 0.89, blue: 1))
                            .font(.caption.weight(.semibold))
                    }
                }
                .frame(minWidth: 60)
            }
            HStack(spacing: 9) {
                Text(units.temperature(weather.low))
                    .foregroundStyle(.white.opacity(0.72))
                    .frame(width: temperatureWidth, alignment: .trailing)
                TemperatureBar(low: weather.low, high: weather.high, minimum: minimum, maximum: maximum, current: current)
                Text(units.temperature(weather.high))
                    .frame(width: temperatureWidth, alignment: .trailing)
            }
            .monospacedDigit()
        }
        .font(.title3.weight(.medium))
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .padding(.vertical, textSize.isAccessibilitySize ? 12 : 5)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }
}

private struct TemperatureBar: View {
    let low: Double?
    let high: Double?
    let minimum: Double
    let maximum: Double
    let current: Double?

    private func color(_ celsius: Double) -> Color {
        Color(hue: min(0.62, max(0.02, (170 - celsius * 4.5) / 360)), saturation: 0.68, brightness: 1)
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let position = { (value: Double) in
                maximum > minimum ? (value - minimum) / (maximum - minimum) * width : width / 2
            }
            ZStack(alignment: .leading) {
                Capsule().fill(.black.opacity(0.2))
                if let low, let high, high >= low {
                    let length = min(width, max(6, position(high) - position(low)))
                    Capsule()
                        .fill(.linearGradient(colors: [color(low), color(high)], startPoint: .leading, endPoint: .trailing))
                        .frame(width: length)
                        .offset(x: min(width - length, max(0, position((low + high) / 2) - length / 2)))
                    if let current, (low...high).contains(current) {
                        Circle().fill(.white)
                            .overlay(Circle().stroke(Color.dusk.opacity(0.75), lineWidth: 1.5))
                            .frame(width: 8, height: 8)
                            .offset(x: position(current) - 4)
                    }
                }
            }
            .frame(height: 6)
        }
        .frame(minWidth: 36, minHeight: 6, maxHeight: 6)
        .accessibilityHidden(true)
    }
}
