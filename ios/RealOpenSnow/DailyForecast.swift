import SwiftUI

struct ForecastSelection: Identifiable {
    let place: Place
    let forecast: Forecast
    let date: String
    var part: Period.Part? = nil
    var id: String { place.id + date }
}

private enum ForecastRange: CaseIterable {
    case history, upcoming

    var title: String {
        switch self {
        case .history: String(localized: "Past 7 days")
        case .upcoming: String(localized: "Next 15 days")
        }
    }
}

struct DailyForecast: View {
    @Environment(SnowStore.self) private var store
    @State private var range = ForecastRange.upcoming
    let place: Place
    let forecast: Forecast
    let select: (ForecastSelection) -> Void

    var body: some View {
        let days = range == .history ? forecast.past : forecast.days
        VStack(alignment: .leading, spacing: 4) {
            PanelHeader(title: "Daily") {
                Picker("Forecast range", selection: $range) {
                    ForEach(ForecastRange.allCases, id: \.self) { range in
                        Text(range.title).tag(range)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("forecast-range")
            }
            if days.isEmpty {
                Text("No data for this period").foregroundStyle(.secondary).paperCard(padding: 12)
            } else {
                SnowfallChart(days: days, today: forecast.days.first?.date, units: store.units, select: open)
                    .id(range)
                if range == .history {
                    Text("Historical estimates from past forecasts")
                        .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 5)
                }
            }
        }
        if let preview = range == .history ? days.last : days.first {
            DailyMetrics(days: days, preview: preview, range: range, units: store.units, select: open)
        }
    }

    private func open(_ day: SnowDay) {
        select(ForecastSelection(place: place, forecast: forecast, date: day.date))
    }
}

private struct SnowfallChart: View {
    @ScaledMetric(relativeTo: .subheadline) private var columnWidth: CGFloat = 48
    @ScaledMetric(relativeTo: .caption) private var legendWidth: CGFloat = 76
    @Environment(\.accessibilityDifferentiateWithoutColor) private var showGradeNames
    let days: [SnowDay]
    let today: String?
    let units: Units
    let select: (SnowDay) -> Void

    var body: some View {
        let maximum = days.compactMap(\.weather.snow).max() ?? 0
        let width = max(44, columnWidth)
        let count = CGFloat(days.count)
        VStack(spacing: 8) {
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
                HStack(spacing: 0) {
                    ForEach(days) { day in
                        let current = day.date == today
                        Button { select(day) } label: {
                            VStack(spacing: 2) {
                                bar(day.weather, maximum: maximum)
                                Text(current ? String(localized: "Today") : day.label("EEE"))
                                    .font(.footnote.weight(current ? .bold : .medium))
                                    .foregroundStyle(current ? Color.alpine : .ink)
                                Text(day.label("Md")).font(.caption).foregroundStyle(.secondary)
                                if showGradeNames { GradeBadge(grade: day.weather.grade, compact: true) }
                            }
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .padding(.vertical, 6)
                            .containerRelativeFrame(.horizontal) { available, _ in
                                available / min(count, max(1, (available / width).rounded(.down)))
                            }
                            .background(current ? Color.alpine.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 12))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(day.label("MMMEd")), \(String(localized: "Snowfall")) \(units.amount(day.weather.snow)), \(String(localized: "Snow quality")) \(day.weather.grade.title)")
                        .accessibilityHint("View hourly forecast and details")
                        .accessibilityIdentifier("day-\(day.date)")
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicatorsFlash(onAppear: true)
            if !showGradeNames {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) { legendItems }.fixedSize(horizontal: true, vertical: false)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: legendWidth), alignment: .leading)]) { legendItems }
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.ink)
                .accessibilityHidden(true)
            }
        }
        .paperCard(padding: 10)
    }

    private var legendItems: some View {
        let visible = Set(days.compactMap { $0.weather.snow == nil ? nil : $0.weather.grade })
        return ForEach(Grade.legendOrder.filter(visible.contains), id: \.self) { grade in
            HStack(spacing: 4) {
                Circle().fill(grade.colors.fill).frame(width: 9, height: 9)
                Text(grade == .unknown ? grade.title : grade.shortTitle)
            }
        }
    }

    private func bar(_ weather: Conditions, maximum: Double) -> some View {
        let amount = weather.snow ?? 0
        let height = maximum > 0 ? 80.0 : 8.0
        let barHeight = amount > 0 ? max(3, height * amount / max(1, maximum)) : 2
        return VStack(spacing: 4) {
            Text(units.snow(weather.snow))
                .font(.system(.subheadline, design: .rounded, weight: .bold))
                .foregroundStyle(amount > 0 ? Color.ink : .secondary)
            RoundedRectangle(cornerRadius: 4)
                .fill(weather.grade.colors.fill)
                .frame(width: 22, height: barHeight)
                .opacity(weather.snow == nil ? 0 : 1)
        }
        .padding(.top, height - barHeight)
        .padding(.bottom, 5)
    }
}

private struct DailyMetrics: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric private var iconWidth: CGFloat = 24
    let days: [SnowDay]
    let preview: SnowDay
    let range: ForecastRange
    let units: Units
    let select: (SnowDay) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PanelHeader(title: "Forecast details") {
                Text(range == .history ? preview.label("MMMEd") : String(localized: "Today"))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                group(preview.weather.condition().rawValue) {
                    metric("Weather") { weather in
                        Label { Text(weather.condition().title) } icon: {
                            WeatherSymbol(weather: weather).accessibilityHidden(true)
                        }
                    }
                    metric("Cloud cover") { weather in
                        Text(weather.cloud.map { "\(Int($0.rounded()))%" } ?? "—")
                    }
                }
                Divider()
                group("thermometer.medium") {
                    metric("High") { Text(units.temperature($0.high, includeUnit: true)) }
                    metric("Low") { Text(units.temperature($0.low, includeUnit: true)) }
                }
                Divider()
                group("snowflake") {
                    let compact = textSize > .large && !textSize.isAccessibilitySize
                    metric("Snowfall") { Text(units.amount($0.snow)) }
                    metric(compact ? "Quality" : "Snow quality") { GradeBadge(grade: $0.grade, compact: compact) }
                    metric("Rain") { Text(units.rain($0.rain)) }
                }
                Divider()
                group("wind") {
                    metric("Peak gust", showWindLegend: true) { WindSpeed(kmh: $0.gust, units: units) }
                    metric("Wind from") { Text($0.windFrom?.title ?? "—") }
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
                                     @ViewBuilder value: @escaping (Conditions) -> Value) -> some View {
        NavigationLink {
            List {
                Section {
                    ForEach(days) { day in
                        Button { select(day) } label: {
                            row(day, value: value)
                        }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16))
                        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                        .accessibilityHint("View hourly forecast and details")
                    }
                } header: {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(range.title)
                        if showWindLegend {
                            WindLegend(units: units).textCase(nil)
                        }
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 3) {
                        if range == .history { Text("Historical estimates from past forecasts") }
                        Text("Snow 6 am to 6 am · Weather midnight to midnight")
                    }
                }
            }
            .mistBackground()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline).underline().foregroundStyle(Color.ink.opacity(0.72))
                value(preview.weather).labelStyle(.titleOnly).fontWeight(.bold).monospacedDigit()
            }
            .foregroundStyle(Color.ink)
            .lineLimit(textSize.isAccessibilitySize ? nil : 1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: 46, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func row<Value: View>(_ day: SnowDay, value: (Conditions) -> Value) -> some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 10))
        return HStack(spacing: 10) {
            layout {
                Text(day.label("MMMEd"))
                if !textSize.isAccessibilitySize { Spacer(minLength: 0) }
                value(day.weather).fontWeight(.semibold).monospacedDigit()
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
