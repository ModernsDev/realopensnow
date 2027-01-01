import SwiftUI

struct ForecastSelection: Identifiable {
    let place: Place
    let forecast: Forecast
    let date: String
    var part: Period.Part? = nil
    var id: String { place.id + date }
}

enum ForecastRange: CaseIterable {
    case week, tenDays, fifteenDays, history

    var title: String {
        switch self {
        case .week: String(localized: "Next 7 days")
        case .tenDays: String(localized: "Next 10 days")
        case .fifteenDays: String(localized: "Next 15 days")
        case .history: String(localized: "Past 7 days")
        }
    }

    func days(in forecast: Forecast) -> [SnowDay] {
        switch self {
        case .week: Array(forecast.days.prefix(7))
        case .tenDays: Array(forecast.days.prefix(10))
        case .fifteenDays: forecast.days
        case .history: forecast.past
        }
    }
}

struct DailyForecast: View {
    @Environment(SnowStore.self) private var store
    @State private var range = ForecastRange.fifteenDays
    let place: Place
    let forecast: Forecast
    let select: (ForecastSelection) -> Void

    var body: some View {
        let chartDays = range.days(in: forecast)
        VStack(alignment: .leading, spacing: 4) {
            PanelHeader(title: range == .history ? "Daily history" : "Daily") {
                Picker("Forecast range", selection: $range) {
                    ForEach([ForecastRange.history, .fifteenDays], id: \.self) { range in
                        Text(range.title).tag(range)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("forecast-range")
            }
            if chartDays.isEmpty {
                Text("No data for this period").foregroundStyle(.secondary).paperCard(padding: 12)
            } else {
                SnowfallChart(days: chartDays, forecast: forecast, units: store.units) { open($0, part: nil) }
                    .id(range)
                if range == .history {
                    Text("Historical estimates from past forecasts")
                        .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 5)
                }
            }
        }
        if let today = forecast.days.first {
            DailyMetrics(forecast: forecast, zone: place.zone, today: today.weather, units: store.units, select: open)
        }
    }

    private func open(_ day: SnowDay, part: Period.Part?) {
        select(ForecastSelection(place: place, forecast: forecast, date: day.date, part: part))
    }
}

private struct SnowfallChart: View {
    @ScaledMetric(relativeTo: .caption) private var dayWidth: CGFloat = 48
    @ScaledMetric(relativeTo: .caption) private var amountSize: CGFloat = 10
    @ScaledMetric(relativeTo: .caption) private var legendWidth: CGFloat = 76
    @Environment(\.accessibilityDifferentiateWithoutColor) private var showGradeNames
    let days: [SnowDay]
    let forecast: Forecast
    let units: Units
    let select: (SnowDay) -> Void

    var body: some View {
        let periods = days.flatMap { day in Period.Part.allCases.compactMap { forecast.period(day.date, $0) } }
        let maximum = periods.compactMap(\.weather.snow).max() ?? 0
        let digits = max(3, units.snow(maximum).filter(\.isNumber).count)
        let width = max(44, showGradeNames ? dayWidth * 2 : dayWidth * CGFloat(digits) / 3)
        let count = CGFloat(days.count)
        VStack(spacing: 6) {
            HStack {
                Label(units.snowUnit, systemImage: "snowflake")
                    .foregroundStyle(Color.alpine)
                    .accessibilityLabel("\(String(localized: "Snowfall")) \(units.snowUnit)")
                Spacer()
                Text("Tap a day for hourly details").foregroundStyle(.secondary)
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 6)
            ScrollView(.horizontal) {
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(days) { day in
                        Button { select(day) } label: {
                            VStack(spacing: 2) {
                                HStack(alignment: .bottom, spacing: 0) {
                                    ForEach(Period.Part.allCases, id: \.self) { part in
                                        column(day, part: part, maximum: maximum)
                                    }
                                }
                                Text(day.date == forecast.days.first?.date ? String(localized: "Today") : day.label("EEE"))
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(Color.ink)
                                Text(day.label("Md")).font(.caption).foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .accessibilityLabel("\(day.label("MMMEd")), \(String(localized: "Full day")), \(units.amount(day.weather.snow))")
                        .accessibilityValue(Period.Part.allCases.map { part in
                            let weather = forecast.period(day.date, part)?.weather
                            return "\(part.title) \(units.amount(weather?.snow)), \((weather?.grade ?? .unknown).title)"
                        }.joined(separator: ", "))
                        .accessibilityHint("View hourly details")
                        .accessibilityIdentifier("day-\(day.date)")
                        .buttonStyle(.plain)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .containerRelativeFrame(.horizontal) { available, _ in
                            available / min(count, max(1, (available / width).rounded(.down)))
                        }
                        .overlay(alignment: .trailing) {
                            if day.date != days.last?.date {
                                Canvas { context, size in
                                    var line = Path()
                                    line.move(to: CGPoint(x: size.width / 2, y: 0))
                                    line.addLine(to: CGPoint(x: size.width / 2, y: size.height))
                                    context.stroke(line, with: .color(.ink.opacity(0.35)), style: StrokeStyle(dash: [3, 3]))
                                }
                                .frame(width: 1)
                                .allowsHitTesting(false)
                            }
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicatorsFlash(onAppear: true)
            if !showGradeNames {
                let grades = Set(periods.compactMap { $0.weather.snow == nil ? nil : $0.weather.grade })
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) { legendItems(grades) }.fixedSize(horizontal: true, vertical: false)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: legendWidth), alignment: .leading)]) { legendItems(grades) }
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.ink)
                .accessibilityHidden(true)
            }
        }
        .paperCard(padding: 7)
    }

    private func legendItems(_ visible: Set<Grade>) -> some View {
        ForEach(Grade.legendOrder.filter(visible.contains), id: \.self) { grade in
            HStack(spacing: 4) {
                Circle().fill(grade.colors.fill).frame(width: 9, height: 9)
                Text(grade == .unknown ? grade.title : grade.shortTitle)
            }
        }
    }

    private func column(_ day: SnowDay, part: Period.Part, maximum: Double) -> some View {
        let weather = forecast.period(day.date, part)?.weather
        let grade = weather?.grade ?? .unknown
        let amount = weather?.snow ?? 0
        let height = maximum > 0 ? 80.0 : 8.0
        let barHeight = amount > 0 ? max(3, height * amount / maximum) : 2
        return VStack(spacing: 3) {
            VStack(spacing: 2) {
                Text(units.snow(weather?.snow))
                    .font(.system(size: amountSize, weight: .bold, design: .rounded).monospacedDigit())
                    .kerning(-amountSize * 0.04)
                    .fixedSize()
                    .foregroundStyle(amount > 0 ? Color.ink : .secondary)
                UnevenRoundedRectangle(topLeadingRadius: barHeight, topTrailingRadius: barHeight, style: .circular)
                    .fill(grade.colors.fill)
                    .frame(height: barHeight)
                    .padding(.horizontal, 2)
                    .opacity(weather?.snow == nil ? 0 : 1)
            }
            .padding(.top, height - barHeight)
            Image(systemName: part.icon)
                .font(.caption)
                .foregroundStyle(part == .day ? Color.orange : Color.alpine)
                .frame(height: 16)
            if showGradeNames { GradeBadge(grade: grade, compact: true) }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct DailyMetrics: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric private var iconWidth: CGFloat = 24
    @State private var part: Period.Part?
    let forecast: Forecast
    let zone: TimeZone
    let today: Conditions
    let units: Units
    let select: (SnowDay, Period.Part?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PanelHeader(title: "Forecast details") {
                Text("Today").font(.subheadline).foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                if let date = forecast.days.first?.date, let day = forecast.period(date, .day), day.source != nil {
                    LiftHours(day: day, zone: zone).padding(.vertical, 10)
                    Divider()
                }
                group(today.condition().rawValue) {
                    metric("Weather") { weather, night in
                        Label { Text(weather.condition(night: night).title) } icon: {
                            WeatherSymbol(weather: weather, night: night).accessibilityHidden(true)
                        }
                    }
                    metric("Cloud cover") { weather, _ in
                        Text(weather.cloud.map { "\(Int($0.rounded()))%" } ?? "—")
                    }
                }
                Divider()
                group("thermometer.medium") {
                    metric("High") { weather, _ in Text(units.temperature(weather.high, includeUnit: true)) }
                    metric("Low") { weather, _ in Text(units.temperature(weather.low, includeUnit: true)) }
                }
                Divider()
                group("snowflake") {
                    let compact = textSize > .large && !textSize.isAccessibilitySize
                    metric("Snowfall") { weather, _ in Text(units.amount(weather.snow)) }
                    metric(compact ? "Quality" : "Snow quality") { weather, _ in GradeBadge(grade: weather.grade, compact: compact) }
                    metric("Rain") { weather, _ in Text(units.rain(weather.rain)) }
                }
                Divider()
                group("wind") {
                    metric("Peak gust", showWindLegend: true) { weather, _ in WindSpeed(kmh: weather.gust, units: units) }
                    metric("Wind from") { weather, _ in Text(weather.windFrom?.title ?? "—") }
                }
            }
            .padding(.horizontal, 10)
            .paperCard(padding: 6)
        }
    }

    private func group<Content: View>(_ icon: String, @ViewBuilder content: () -> Content) -> some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        return HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(Color.alpine)
                .frame(width: iconWidth)
                .accessibilityHidden(true)
            layout { content() }
        }
        .padding(.vertical, 8)
    }

    private func metric<Value: View>(_ title: LocalizedStringKey, showWindLegend: Bool = false,
                                     @ViewBuilder value: @escaping (Conditions, Bool) -> Value) -> some View {
        NavigationLink {
            List {
                Section {
                    ForEach(forecast.days) { day in
                        Button { select(day, part) } label: {
                            row(day, value: value)
                        }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16))
                        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                        .accessibilityHint("View hourly forecast and details")
                    }
                } header: {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(ForecastRange.fifteenDays.title)
                        PeriodPicker(part: $part).textCase(nil)
                        if showWindLegend {
                            WindLegend(units: units).textCase(nil)
                        }
                    }
                } footer: {
                    Text("Day follows scheduled lift hours where available. Night ends at the next opening. Otherwise day runs from 6 am to 6 pm.")
                }
            }
            .mistBackground()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline).underline().foregroundStyle(Color.ink.opacity(0.72))
                value(today, false).labelStyle(.titleOnly).fontWeight(.bold).monospacedDigit()
            }
            .foregroundStyle(Color.ink)
            .lineLimit(textSize.isAccessibilitySize ? nil : 1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: 46, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func row<Value: View>(_ day: SnowDay, value: (Conditions, Bool) -> Value) -> some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 10))
        return HStack(spacing: 10) {
            layout {
                Text(day.label("MMMEd"))
                if !textSize.isAccessibilitySize { Spacer(minLength: 0) }
                if let weather = part == nil ? day.weather : part.flatMap({ forecast.period(day.date, $0)?.weather }) {
                    value(weather, part == .night).fontWeight(.semibold).monospacedDigit()
                } else {
                    Text("—")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.forward").font(.caption.bold()).foregroundStyle(.tertiary)
        }
        .foregroundStyle(Color.ink)
        .padding(.vertical, textSize.isAccessibilitySize ? 8 : 0)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }
}
