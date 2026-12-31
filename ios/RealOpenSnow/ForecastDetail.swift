import SwiftUI

struct ForecastDetail: View {
    @Environment(SnowStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let selection: ForecastSelection
    @State private var part: Period.Part?

    init(selection: ForecastSelection) {
        self.selection = selection
        _part = State(initialValue: selection.part)
    }

    private var period: Period? {
        part.flatMap { selection.forecast.period(selection.date, $0) }
    }

    var body: some View {
        let day = selection.forecast.day(selection.date)
        let past = selection.forecast.past.contains { $0.date == selection.date }
        let historical = past && (period?.end ?? .distantPast) <= store.now
        let hourly = selection.forecast.hourly(on: selection.date, part: part)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(day?.label("MMMMEEEEd") ?? selection.date).pageTitle()
                    PeriodPicker(part: $part)
                    LiftHours(day: selection.forecast.period(selection.date, .day), zone: selection.place.zone)
                        .padding(.horizontal, 6)
                    if let weather = part == nil ? day?.weather : period?.weather {
                        if hourly.hours.isEmpty {
                            Label("Hourly data unavailable for this period", systemImage: "clock.badge.exclamationmark")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .paperCard()
                        } else {
                            HourlyForecast(hours: hourly.hours, part: part, place: selection.place,
                                           title: historical ? "Hourly estimates" : "Hourly forecast", partial: hourly.partial)
                        }
                        if WindRisk.at(weather.gust) != nil || hourly.hours.contains(where: { WindRisk.at($0.gust) != nil }) {
                            WindLegend(units: store.units).padding(.horizontal, 5)
                        }
                        overview(weather, historical: historical)
                        if store.showModelComparison && !weather.models.isEmpty {
                            modelChart(weather, past: past)
                        }
                        Text("Snow quality depends on snowfall, rain and the proportion of wet snow. The estimated snow level is 300 m below freezing level.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                    } else {
                        ContentUnavailableView("No data for this period", systemImage: "cloud.slash")
                    }
                }
                .padding(12)
                .foregroundStyle(Color.ink)
            }
            .background(Color.mist)
            .navigationTitle(selection.place.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDragIndicator(.visible)
    }

    private func overview(_ weather: Conditions, historical: Bool) -> some View {
        let units = store.units
        let point = store.point(selection.place)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(historical ? "Historical estimate" : "Snow forecast")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Text(units.amount(weather.snow))
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    GradeBadge(grade: weather.grade)
                }
                Spacer()
                WeatherSymbol(weather: weather, night: part == .night)
                    .font(.system(size: 44))
                    .padding(.trailing, 8)
            }
            if let period {
                let zone = selection.place.zone
                Text("\(period.start.local(zone, "MMMEdjm")) – \(period.end.local(zone, "MMMEdjm")) · \(zone.abbreviation(for: period.start) ?? zone.identifier)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text("Snow \(selection.forecast.snowWindow(selection.date, in: selection.place.zone)) · Weather midnight to midnight")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Divider()
            LabeledContent(point.kind.title, value: units.elevation(point.elevation))
            LabeledContent("Low / High", value: "\(units.temperature(weather.low)) / \(units.temperature(weather.high))")
            LabeledContent("Peak gust") { WindSpeed(kmh: weather.gust, units: units) }
            LabeledContent("Wind from", value: weather.windFrom?.title ?? "—")
            LabeledContent("Cloud cover", value: weather.cloud.map { "\(Int($0.rounded()))%" } ?? "—")
            LabeledContent("Rain", value: units.rain(weather.rain))
            if let low = weather.freezingLow, let high = weather.freezingHigh {
                LabeledContent("Snow level", value: "\(units.elevation(low - 300)) – \(units.elevation(high - 300))")
            }
        }
        .font(.subheadline)
        .paperCard(padding: 12)
    }

    private func modelChart(_ weather: Conditions, past: Bool) -> some View {
        let maximum = max(0.1, weather.models.map(\.snow).max() ?? 0)
        let units = store.units
        return InfoPanel(title: "Model comparison") {
            if let agreement = weather.agreement, !past {
                Label(agreement.title, systemImage: "chart.bar.xaxis")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.alpine)
            }
            ForEach(weather.models.sorted { $0.snow > $1.snow }) { model in
                HStack(spacing: 12) {
                    Text(model.name).font(.caption.weight(.semibold)).frame(width: 75, alignment: .leading)
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.mist)
                            Capsule().fill(Color.alpine.gradient)
                                .frame(width: geometry.size.width * model.snow / maximum)
                        }
                    }
                    .frame(height: 9)
                    Text(units.amount(model.snow))
                        .font(.footnote.monospacedDigit())
                        .frame(minWidth: 70, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
            if !past {
                Text("Agreement compares snowfall amounts across models. It does not measure the chance of snow.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct PeriodPicker: View {
    @Binding var part: Period.Part?

    var body: some View {
        Picker("Period", selection: $part) {
            Text("Full day").tag(Period.Part?.none)
            ForEach(Period.Part.allCases, id: \.self) { option in
                Text(option.title).tag(Optional(option))
            }
        }
        .pickerStyle(.segmented)
    }
}

struct LiftHours: View {
    let day: Period?
    let zone: TimeZone

    var body: some View {
        if let day, let source = day.source {
            Link(destination: source) {
                LabeledContent {
                    HStack(spacing: 5) {
                        Text("\(day.start.local(zone, "jm")) – \(day.end.local(zone, "jm"))")
                            .monospacedDigit()
                        Image(systemName: "arrow.up.right").font(.caption)
                    }
                } label: {
                    Label("Scheduled lift hours", systemImage: "clock")
                }
            }
            .font(.subheadline.weight(.medium))
            .accessibilityIdentifier("lift-hours")
        }
    }
}
