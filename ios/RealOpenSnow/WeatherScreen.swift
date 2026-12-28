import SwiftUI

struct WeatherScreen: View {
    @Environment(SnowStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var locator = DeviceLocation()
    @State private var search = false
    @State private var settings = false
    @State private var compact = false
    @State private var detail: ForecastSelection?
    @State private var nearby: [NearbyPlace] = []
    let place: Place?

    private var current: Place { place ?? store.home }
    private var point: Point { store.point(current) }

    var body: some View {
        let forecast = store.forecast(current)
        let hours = forecast?.nextHours(from: store.now) ?? []
        let hour = hours.first { $0.isCurrent(at: store.now) }
        let station = store.stations[current.id]
        let observation = station?.fresh(station?.tempC, at: store.now)
        let temperature = hour?.temperature ?? observation?.value
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 17) {
                VStack(alignment: .leading, spacing: 4) {
                    locationInfo
                    SnowBanner(place: current, forecast: forecast, hour: hour, observation: observation)
                }
                if let message = store.failures[point.id] {
                    RetryMessage(error: message) { await refresh() }
                }
                if let forecast {
                    if !hours.isEmpty {
                        HourlyStrip(hours: hours, place: current)
                    }
                    ForecastChart(place: current, forecast: forecast, currentTemperature: temperature) { detail = $0 }
                    SnowSummary(place: current, forecast: forecast) { detail = $0 }
                    DayNightView(place: current, forecast: forecast) { detail = $0 }
                }
                if current.station != nil { StationView(place: current) }
                if !nearby.isEmpty {
                    NearbyView(place: current, nearby: nearby)
                }
            }
            .padding(.horizontal, 17)
            .padding(.bottom, 22)
        }
        .id(point.id)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top > 180
        } action: { _, collapsed in
            withAnimation(.easeInOut(duration: 0.2)) { compact = collapsed }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            topBar(today: forecast?.days.first?.weather)
        }
        .background(Color.mist)
        .refreshable { await refresh() }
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

    private func topBar(today: Conditions?) -> some View {
        HStack(spacing: 8) {
            if place != nil {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.backward").roundAction()
                }
                .accessibilityLabel("Back")
            }
            VStack(alignment: .leading, spacing: 1) {
                if compact {
                    Text(current.name).font(.headline).foregroundStyle(Color.ink)
                    if let today {
                        Text("Today \(store.units.amount(today.snow))")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.alpine)
                    }
                } else {
                    Text(current.name).pageTitle()
                }
            }
            .lineLimit(compact ? 1 : 2)
            .minimumScaleFactor(0.72)
            .frame(maxWidth: .infinity, alignment: .leading)
            StarButton(place: current)
                .font(.headline)
                .background(Circle().fill(Color.paper).padding(1))
            Button { settings = true } label: {
                Image(systemName: "gearshape").roundAction()
            }
            .accessibilityLabel("Settings")
            .accessibilityIdentifier("settings")
            if place == nil {
                Button { search = true } label: {
                    Image(systemName: "magnifyingglass").roundAction(prominent: true)
                }
                .accessibilityLabel("Find a location")
                .accessibilityIdentifier("find-location")
            }
        }
        .padding(.horizontal, 17)
        .padding(.top, 7)
        .padding(.bottom, compact ? 7 : 0)
        .background(Color.mist)
        .overlay(alignment: .bottom) { if compact { Divider() } }
    }

    private var locationInfo: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                region.fixedSize()
                Spacer(minLength: 0)
                elevation.fixedSize()
            }
            VStack(alignment: .leading, spacing: 0) {
                region
                elevation
            }
        }
        .font(.subheadline.weight(.medium))
        .frame(minHeight: 44)
    }

    private var region: some View {
        HStack(spacing: 6) {
            if place == nil {
                Button { locator.locate(store) } label: {
                    Group {
                        if locator.busy {
                            ProgressView()
                        } else {
                            Image(systemName: store.showingDeviceLocation ? "location.fill" : "location")
                        }
                    }
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                }
                .padding(.horizontal, -11)
                .disabled(locator.busy)
                .accessibilityLabel(locator.busy ? "Locating…" : (store.showingDeviceLocation ? "My Location" : "Use my location"))
                .accessibilityIdentifier("locate")
            }
            if !current.isPin || current.name != current.subtitle {
                Text(current.subtitle).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var elevation: some View {
        if current.points.count > 1 {
            Menu {
                Picker("Forecast elevation", selection: Binding(get: { point }, set: { store.select($0, for: current) })) {
                    ForEach(current.points) { point in
                        Text("\(point.kind.title) · \(store.units.elevation(point.elevation))").tag(point)
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Text("\(point.kind.title) \(store.units.elevation(point.elevation))")
                    Image(systemName: "chevron.down").font(.caption2.bold())
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("choose-elevation")
        } else {
            Text(store.units.elevation(point.elevation)).foregroundStyle(.secondary)
        }
    }
}

private struct SnowBanner: View {
    @Environment(SnowStore.self) private var store
    let place: Place
    let forecast: Forecast?
    let hour: Hour?
    let observation: Station.Reading?

    private var units: Units { store.units }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label("Today’s snowfall forecast", systemImage: "snowflake")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.sun)
            if let today = forecast?.days.first?.weather {
                Text(units.amount(today.snow))
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) {
                        currentWeather
                        temperatures(today)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        currentWeather
                        temperatures(today)
                    }
                }
                .font(.subheadline.weight(.medium))
            } else {
                if store.isLoading(place) || store.failures[store.point(place).id] == nil {
                    ProgressView("Loading forecast…").tint(.white)
                } else {
                    Text("Forecast unavailable").font(.headline)
                }
                currentWeather.font(.subheadline.weight(.medium))
            }
        }
        .padding(.trailing, 48)
        .mountainBanner(.ridge, alignment: .topTrailing)
    }

    @ViewBuilder private var currentWeather: some View {
        if let temperature = hour?.temperature ?? observation?.value {
            HStack(spacing: 5) {
                if let condition = hour?.condition(in: place.zone), condition != .unknown {
                    Text(condition.title)
                }
                Text(units.temperature(temperature)).bold()
                if hour?.temperature == nil, let time = observation?.observedAt {
                    Text("Station \(time.local(place.zone, "jm"))")
                }
            }
        } else if let active = forecast?.periods.first(where: { $0.start <= store.now && $0.end > store.now }) {
            HStack(spacing: 5) {
                Image(systemName: active.weather.condition(night: active.part == .night).rawValue)
                Text(active.part == .night ? "Night forecast" : "Day forecast")
                Text("\(units.temperature(active.weather.low)) – \(units.temperature(active.weather.high))")
            }
        }
    }

    private func temperatures(_ today: Conditions) -> some View {
        HStack(spacing: 9) {
            Text("High \(units.temperature(today.high))")
            Text("Low \(units.temperature(today.low))")
        }
    }
}

private struct SnowSummary: View {
    @Environment(SnowStore.self) private var store
    @Environment(\.dynamicTypeSize) private var textSize
    let place: Place
    let forecast: Forecast
    let select: (ForecastSelection) -> Void

    var body: some View {
        InfoPanel(title: "Snowfall") {
            let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 6))
            layout {
                snowStat("Today", forecast.days.first?.weather.snow)
                snowStat("3 days", forecast.days.prefix(3).snowfall)
                snowStat("7 days", forecast.days.prefix(7).snowfall)
            }
            if let best = forecast.snowiestNight(from: store.now) {
                Divider()
                Button {
                    select(ForecastSelection(place: place, forecast: forecast, date: best.date, part: .night))
                } label: {
                    HStack(spacing: 11) {
                        Image(systemName: "moon.stars.fill").font(.title3).foregroundStyle(Color.alpine)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Snowiest night").font(.subheadline.bold())
                            Text("\(best.start.local(place.zone, "MMMEd")) → \(best.end.local(place.zone, "EEE"))")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(store.units.amount(best.weather.snow)).snowAmount()
                        Image(systemName: "chevron.forward").font(.caption.bold()).foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("snowiest-night")
            }
        }
    }

    private func snowStat(_ label: LocalizedStringKey, _ cm: Double?) -> some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(HStackLayout()) : AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
        return layout {
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            if textSize.isAccessibilitySize { Spacer() }
            Text(store.units.amount(cm)).snowAmount()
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
        if !periods.isEmpty {
            InfoPanel(title: "Day & night") {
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
                                Text(store.units.amount(period.weather.snow)).snowAmount()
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
        }
    }
}

private struct StationView: View {
    @Environment(SnowStore.self) private var store
    let place: Place

    var body: some View {
        InfoPanel(title: "Nearby station") {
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
                if let temp = info.fresh(info.tempC, at: store.now), let value = temp.value {
                    LabeledContent("Temperature", value: "\(store.units.temperature(value)) · \(temp.observedAt.local(place.zone, "jm"))")
                }
                if let wind = info.fresh(info.windKmh, at: store.now), let value = wind.value {
                    LabeledContent("Wind", value: "\(store.units.wind(value)) · \(wind.observedAt.local(place.zone, "jm"))")
                }
            } else if store.stationFailures[place.id] == nil {
                ProgressView()
            }
            if let error = store.stationFailures[place.id] {
                Text(error).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func reading(_ reading: Station.Reading?) -> String {
        reading?.trace == true ? String(localized: "Trace") : store.units.amount(reading?.cm)
    }
}
