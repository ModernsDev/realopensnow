import SwiftUI

struct WeatherScreen: View {
    @Environment(SnowStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var locator = DeviceLocation()
    @State private var search = false
    @State private var settings = false
    @State private var detail: ForecastSelection?
    @State private var nearby: [NearbyPlace] = []
    let place: Place?

    private var current: Place { place ?? store.home }
    private var point: Point { store.point(current) }

    var body: some View {
        let forecast = store.forecast(current)
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        topBar.padding(.bottom, forecast?.hours.isEmpty == false ? 11 : 19)
                        WeatherHero(place: current, forecast: forecast) { detail = $0 }
                    }
                    .padding(.top, proxy.safeAreaInsets.top + 3)
                    .padding(.horizontal, 21)
                    .padding(.bottom, 19)
                    .foregroundStyle(.white)
                    .background {
                        GeometryReader { area in
                            Image("Ridge")
                                .resizable()
                                .scaledToFill()
                                .frame(width: area.size.width, height: area.size.height, alignment: .trailing)
                                .overlay {
                                    LinearGradient(colors: [Color.dusk.opacity(0.52), .clear], startPoint: .leading, endPoint: .trailing)
                                }
                                .overlay {
                                    LinearGradient(colors: [.clear, Color.dusk.opacity(0.86)], startPoint: .center, endPoint: .bottom)
                                }
                                .clipped()
                        }
                    }
                    if let message = store.failures[point.id] {
                        RetryMessage(error: message) { await refresh() }
                            .padding(.horizontal, 16).padding(.top, 14)
                    }
                    if let forecast {
                        let hours = forecast.nextHours(from: store.now)
                        if !hours.isEmpty {
                            HourlyStrip(hours: hours, place: current)
                            Divider()
                        }
                        ForecastChart(place: current, forecast: forecast) { detail = $0 }
                    } else if store.isLoading(current) {
                        ProgressView("Loading forecast…").frame(maxWidth: .infinity, minHeight: 150)
                    }
                    VStack(spacing: 14) {
                        if let forecast {
                            DayNightView(place: current, forecast: forecast) { detail = $0 }
                        }
                        if current.station != nil { StationView(place: current) }
                        if !nearby.isEmpty {
                            NearbyView(place: current, nearby: nearby)
                        }
                        Button { settings = true } label: {
                            Label("Units & data sources", systemImage: "slider.horizontal.3")
                                .font(.subheadline.weight(.medium))
                                .frame(minHeight: 40)
                        }
                    }
                    .padding(15)
                }
            }
            .background(Color.mist)
            .ignoresSafeArea(edges: .top)
            .refreshable { await refresh() }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task(id: point.id) {
            nearby = store.nearby(current)
            await store.load(current, observations: true)
        }
        .task(id: phase) {
            if place == nil, phase == .active { locator.resume(store) }
        }
        .onChange(of: store.now) { old, now in
            guard now.timeIntervalSince(old) >= 30 else { return }
            Task { await store.load(current, observations: true, automatic: true) }
        }
        .sheet(isPresented: $search) {
            PlaceSearch(adding: false) { selection in
                locator.cancel()
                store.setHome(selection)
            }
        }
        .sheet(isPresented: $settings) { SettingsView() }
        .sheet(item: $detail) { ForecastDetail(selection: $0) }
        .alert("Location access is off", isPresented: $locator.showSettings) {
            Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
            Button("Search instead") { search = true }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Allow location while using the app or choose a ski area manually.")
        }
    }

    private func refresh() async {
        if place == nil && store.followsDevice { locator.locate(store) }
        await store.load(current, force: true, observations: true)
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            if place == nil {
                Button {
                    locator.locate(store)
                } label: {
                    HStack(spacing: 7) {
                        if locator.busy {
                            ProgressView().tint(.white).scaleEffect(0.8)
                        } else {
                            Image(systemName: "location.fill").font(.subheadline)
                        }
                        Text(locator.busy ? "Locating…" : (store.showingDeviceLocation ? "My Location" : "Use my location"))
                            .font(.subheadline.weight(.semibold))
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 40)
                    .background(.white.opacity(0.16), in: Capsule())
                }
                .disabled(locator.busy)
                .accessibilityIdentifier("locate")
            } else {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.backward").font(.headline).frame(width: 42, height: 42)
                        .background(.white.opacity(0.16), in: Circle())
                }
                .accessibilityLabel("Back")
            }
            Spacer()
            if place == nil {
                Button { search = true } label: {
                    Image(systemName: "magnifyingglass").font(.headline).frame(width: 42, height: 42)
                        .background(.white.opacity(0.16), in: Circle())
                }
                .accessibilityLabel("Find a location")
                .accessibilityIdentifier("find-location")
            }
            StarButton(place: current, light: true)
                .font(.headline)
                .frame(width: 42, height: 42)
                .background(.white.opacity(0.16), in: Circle())
            Button { settings = true } label: {
                Image(systemName: "slider.horizontal.3").font(.headline).frame(width: 42, height: 42)
                    .background(.white.opacity(0.16), in: Circle())
            }
            .accessibilityLabel("Units & data sources")
        }
        .buttonStyle(.plain)
    }
}

private struct WeatherHero: View {
    @Environment(SnowStore.self) private var store
    let place: Place
    let forecast: Forecast?
    let select: (ForecastSelection) -> Void

    private var units: Units { store.units }

    var body: some View {
        let point = store.point(place)
        let station = store.stations[place.id]
        let temp = station?.fresh(station?.tempC, at: store.now)
        let wind = station?.fresh(station?.windKmh, at: store.now)
        let hour = forecast?.nextHours(from: store.now).first
        let active = forecast?.periods.first { $0.start <= store.now && $0.end > store.now }
        VStack(alignment: .leading, spacing: 0) {
            Text(place.name)
                .font(.system(.largeTitle, design: .default, weight: .bold))
                .tracking(-0.8)
                .lineLimit(2)
                .minimumScaleFactor(0.75)
                .shadow(color: Color.dusk.opacity(0.22), radius: 4, y: 1)
            HStack(spacing: 6) {
                if !place.isPin || place.name != place.subtitle {
                    Text(place.subtitle).lineLimit(1).minimumScaleFactor(0.8)
                    Text("·")
                }
                if place.points.count > 1 {
                    Menu {
                        Picker("Forecast elevation", selection: Binding(get: { point }, set: { store.select($0, for: place) })) {
                            ForEach(place.points) { p in
                                Text("\(p.kind.title) · \(units.elevation(p.elevation))").tag(p)
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text("\(point.kind.title) \(units.elevation(point.elevation))")
                            Image(systemName: "chevron.down").font(.caption2.bold())
                        }
                        .padding(.vertical, 9)
                        .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("choose-elevation")
                } else {
                    Text(units.elevation(point.elevation)).padding(.vertical, 9)
                }
            }
            .font(.subheadline.weight(.medium))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(.white.opacity(0.94))
            .tint(.white)

            VStack(alignment: .leading, spacing: 2) {
                if let value = temp?.value ?? hour?.temperature {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(units.temperature(value))
                            .font(.system(size: hour == nil ? 70 : 60, weight: .medium, design: .rounded))
                            .tracking(-2)
                        Text(verbatim: units == .metric ? "C" : "F")
                            .font(.system(size: 28, weight: .medium, design: .rounded))
                            .baselineOffset(26)
                    }
                    HStack(spacing: 8) {
                        if let time = temp?.observedAt {
                            if let speed = wind?.value {
                                Image(systemName: "wind")
                                Text(units.wind(speed))
                                Text("·")
                            }
                            Text("Station \(time.local(place.zone, "jm"))")
                        } else if let hour {
                            Image(systemName: hour.symbol(in: place.zone))
                            Text("Hourly forecast")
                            if let speed = hour.gust {
                                Text("·")
                                Text("Gusts \(units.wind(speed))")
                            }
                        }
                    }
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                } else if let active {
                    Button {
                        if let forecast {
                            select(ForecastSelection(place: place, forecast: forecast, date: active.date, part: active.part))
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            let conditions = active.weather
                            HStack(spacing: 10) {
                                Text("\(units.temperature(conditions.low)) / \(units.temperature(conditions.high))")
                                    .font(.system(size: 47, weight: .semibold, design: .rounded))
                                    .tracking(-1)
                                    .lineLimit(1).minimumScaleFactor(0.65)
                                Image(systemName: conditions.symbol(night: active.part == .night))
                                    .symbolRenderingMode(.multicolor).font(.title)
                            }
                            HStack(spacing: 6) {
                                Text(active.part == .night ? "Night forecast" : "Day forecast")
                                if let gust = conditions.gust {
                                    Text("·")
                                    Text("Gusts \(units.wind(gust))")
                                }
                            }
                            .font(.subheadline.weight(.medium))
                        }
                    }
                    .buttonStyle(.plain)
                } else if store.isLoading(place) {
                    ProgressView().tint(.white)
                } else {
                    Text("Forecast unavailable").font(.headline)
                }
            }
            .shadow(color: Color.dusk.opacity(0.35), radius: 5, y: 1)
            .frame(minHeight: hour == nil ? 103 : 90, alignment: .center)
            .padding(.vertical, hour == nil ? 8 : 2)
            Rectangle().fill(.white.opacity(0.30)).frame(height: 1).padding(.vertical, hour == nil ? 13 : 9)
            HStack(spacing: 0) {
                snowStat("Today", forecast?.days.first?.weather.snow)
                snowStat("3 days", forecast?.days.prefix(3).snowfall)
                snowStat("7 days", forecast?.days.prefix(7).snowfall)
            }
        }
    }

    private func snowStat(_ label: LocalizedStringKey, _ cm: Double?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.subheadline).foregroundStyle(.white.opacity(0.87))
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(units.snow(cm)).font(.system(.title2, design: .rounded, weight: .bold))
                Text(units.snowUnit).font(.subheadline.weight(.medium)).foregroundStyle(.white.opacity(0.9))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct DayNightView: View {
    @Environment(SnowStore.self) private var store
    let place: Place
    let forecast: Forecast
    let select: (ForecastSelection) -> Void

    var body: some View {
        let periods = forecast.periods.filter { $0.end > store.now }.prefix(6)
        VStack(alignment: .leading, spacing: 14) {
            PanelTitle("Day & night")
            ForEach(periods) { period in
                Button {
                    select(ForecastSelection(place: place, forecast: forecast, date: period.date, part: period.part))
                } label: {
                    HStack(spacing: 12) {
                        WeatherSymbol(weather: period.weather, night: period.part == .night)
                            .font(.title3)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 4) {
                                Text(period.start.local(place.zone, "EEE"))
                                Text(period.part == .night ? "night" : "day")
                            }
                            .font(.subheadline.bold())
                            Text(period.weather.grade.title)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 3) {
                            Text(store.units.amount(period.weather.snow)).font(.headline.monospacedDigit())
                            Text("\(store.units.temperature(period.weather.low)) / \(store.units.temperature(period.weather.high))")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Image(systemName: "chevron.forward").font(.caption.bold()).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if period.id != periods.last?.id { Divider() }
            }
        }
        .paperCard()
    }
}

private struct StationView: View {
    @Environment(SnowStore.self) private var store
    let place: Place

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PanelTitle("Nearby station")
            if let info = store.stations[place.id] {
                let snow = info.fresh(info.newSnow, at: store.now)
                let depth = info.fresh(info.depth, at: store.now)
                LabeledContent(place.station == "snotel" ? "24 h depth gain" : "24 h new snow", value: reading(snow))
                LabeledContent("Snow depth", value: reading(depth))
                if let date = (snow ?? depth)?.observedAt {
                    Text(date.local(place.zone, "MMMdjm")).font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text("No recent reading").font(.footnote).foregroundStyle(.secondary)
                }
            } else if store.stationFailures[place.id] == nil {
                ProgressView()
            }
            if let error = store.stationFailures[place.id] {
                Text(error).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .paperCard()
    }

    private func reading(_ reading: Station.Reading?) -> String {
        reading?.trace == true ? String(localized: "Trace") : store.units.amount(reading?.cm)
    }
}
