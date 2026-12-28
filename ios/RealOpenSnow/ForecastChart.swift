import SwiftUI

struct ForecastSelection: Identifiable {
    let place: Place
    let forecast: Forecast
    let date: String
    var part: Period.Part? = nil
    var id: String { place.id + date }
}

private enum ForecastRange: CaseIterable {
    case week, extended, history

    var title: String {
        switch self {
        case .week: String(localized: "Next 7 days")
        case .extended: String(localized: "Next 15 days")
        case .history: String(localized: "Past 7 days")
        }
    }
}

struct ForecastChart: View {
    @Environment(SnowStore.self) private var store
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var range = ForecastRange.week
    let place: Place
    let forecast: Forecast
    let select: (ForecastSelection) -> Void

    private var days: [SnowDay] {
        switch range {
        case .week: Array(forecast.days.prefix(7))
        case .extended: forecast.days
        case .history: forecast.past
        }
    }

    var body: some View {
        let days = days
        let scale = max(1, days.compactMap(\.weather.snow).max() ?? 0)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                PanelTitle("Snowfall")
                Text(verbatim: store.units.snowUnit)
                    .foregroundStyle(.secondary)
                    .font(.subheadline)
                Spacer()
                Menu {
                    Picker("Forecast range", selection: $range) {
                        ForEach(ForecastRange.allCases, id: \.self) { range in
                            Text(range.title).tag(range)
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(range.title)
                        Image(systemName: "chevron.down").font(.caption.bold())
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 34)
                }
                .accessibilityIdentifier("forecast-range")
            }
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(days) { day in
                        let today = day.date == forecast.days.first?.date
                        Button {
                            select(ForecastSelection(place: place, forecast: forecast, date: day.date))
                        } label: {
                            DailyColumn(day: day, today: today, scale: scale, units: store.units)
                                .containerRelativeFrame(.horizontal, count: textSize.isAccessibilitySize ? 4 : 7, spacing: 0)
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(day.label("MMMEd")), \(store.units.amount(day.weather.snow)), \(day.weather.grade.title)")
                        .accessibilityHint("View day, night and model details")
                        .accessibilityIdentifier("day-\(day.date)")
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(range == .extended ? .automatic : .hidden)
            .scrollIndicatorsFlash(trigger: range)
            .scrollTargetBehavior(.viewAligned)
            .id(range)
            if range == .history {
                Text("Historical estimates from past forecasts").font(.footnote).foregroundStyle(.secondary)
            } else if let best = forecast.snowiestNight(from: store.now) {
                Divider()
                Button {
                    select(ForecastSelection(place: place, forecast: forecast, date: best.date, part: .night))
                } label: {
                    HStack(spacing: 11) {
                        Image(systemName: "moon.stars.fill")
                            .foregroundStyle(Color.alpine)
                            .font(.title3)
                            .frame(width: 40, height: 40)
                            .background(Color.alpine.opacity(0.10), in: Circle())
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Snowiest night").font(.subheadline.bold())
                            Text("\(best.start.local(place.zone, "MMMEd")) → \(best.end.local(place.zone, "EEE"))")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(store.units.amount(best.weather.snow)).font(.headline.bold()).foregroundStyle(Color.alpine)
                        Image(systemName: "chevron.forward").font(.caption.bold()).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("snowiest-night")
            }
        }
        .padding(.horizontal, 19)
        .padding(.top, 14)
        .padding(.bottom, 18)
        .background(Color.paper)
    }
}

private struct DailyColumn: View {
    let day: SnowDay
    let today: Bool
    let scale: Double
    let units: Units

    var body: some View {
        let weather = day.weather
        let amount = weather.snow ?? 0
        let height = amount > 0 ? max(4, 67 * amount / scale) : 2
        VStack(spacing: 5) {
            Text(today ? String(localized: "Today") : day.label("EEE"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(today ? Color.alpine : Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(day.label("d")).font(.subheadline.bold())
            WeatherSymbol(weather: weather)
                .font(.system(size: 19, weight: .medium))
                .frame(height: 24)
                .padding(.top, 3)
            VStack(spacing: 4) {
                Spacer(minLength: 0)
                Text(units.snow(weather.snow))
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .foregroundStyle(amount >= 0.1 ? Color.ink : Color.secondary)
                    .minimumScaleFactor(0.65)
                    .lineLimit(1)
                RoundedRectangle(cornerRadius: min(5, height / 2), style: .continuous)
                    .fill(amount > 0 ? weather.grade.color.gradient : Color.secondary.opacity(0.22).gradient)
                    .frame(maxWidth: 24)
                    .frame(height: height)
                    .opacity(weather.snow == nil ? 0 : 1)
            }
            .frame(height: 94)
            .overlay(alignment: .bottom) { Divider() }
            VStack(spacing: 2) {
                Text(units.temperature(weather.high)).fontWeight(.semibold)
                Text(units.temperature(weather.low)).foregroundStyle(.secondary)
            }
            .font(.caption)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.top, 4)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(today ? Color.alpine.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
    }
}
