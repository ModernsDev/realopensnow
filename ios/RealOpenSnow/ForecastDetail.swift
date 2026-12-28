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
                VStack(alignment: .leading, spacing: 16) {
                    Text(day?.label("MMMMEEEEd") ?? selection.date).font(.title.bold())
                    Picker("Period", selection: $part) {
                        Text("Full day").tag(Period.Part?.none)
                        Text("Day").tag(Period.Part.day as Period.Part?)
                        Text("Night").tag(Period.Part.night as Period.Part?)
                    }
                    .pickerStyle(.segmented)
                    if let weather = part == nil ? day?.weather : period?.weather {
                        if hourly.hours.isEmpty {
                            Label("Hourly data unavailable for this period", systemImage: "clock.badge.exclamationmark")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .paperCard()
                        } else {
                            HourlyStrip(hours: hourly.hours, place: selection.place,
                                        title: historical ? "Hourly estimates" : "Hourly forecast", partial: hourly.partial)
                                .background(
                                    LinearGradient(colors: [Color(red: 0.13, green: 0.36, blue: 0.61), .dusk],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                                    in: RoundedRectangle(cornerRadius: 22, style: .continuous)
                                )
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
                .padding(18)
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
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(historical ? "Historical estimate" : "Snow forecast")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Text(units.amount(weather.snow))
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    Label(weather.grade.title, systemImage: "circle.fill")
                        .labelStyle(.titleAndIcon)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(weather.grade.color)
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
            }
            Divider()
            LabeledContent(point.kind.title, value: units.elevation(point.elevation))
            LabeledContent("Low / High", value: "\(units.temperature(weather.low)) / \(units.temperature(weather.high))")
            LabeledContent("Peak gust", value: units.wind(weather.gust))
            LabeledContent("Cloud cover", value: weather.cloud.map { "\(Int($0.rounded()))%" } ?? "—")
            LabeledContent("Rain", value: units.rain(weather.rain))
            if let low = weather.freezingLow, let high = weather.freezingHigh {
                LabeledContent("Snow level", value: "\(units.elevation(low - 300)) – \(units.elevation(high - 300))")
            }
        }
        .font(.subheadline)
        .paperCard()
    }

    private func modelChart(_ weather: Conditions, past: Bool) -> some View {
        let maximum = max(0.1, weather.models.map(\.snow).max() ?? 0)
        let units = store.units
        return VStack(alignment: .leading, spacing: 13) {
            PanelTitle("Model comparison")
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
        .paperCard()
    }
}
