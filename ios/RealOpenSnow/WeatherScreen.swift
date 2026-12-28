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
            LazyVStack(spacing: 12) {
                WeatherHero(place: current, forecast: forecast, hour: hour, observation: observation)
                    .padding(.bottom, 12)
                if let message = store.failures[point.id] {
                    RetryMessage(error: message) { await refresh() }
                        .weatherCard()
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
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .id(point.id)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top > 125
        } action: { _, collapsed in
            withAnimation(.easeInOut(duration: 0.2)) { compact = collapsed }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            topBar(today: forecast?.days.first?.weather)
        }
        .background {
            MountainSky(zone: current.zone, now: store.now, cloud: hour?.cloud)
        }
        .toolbarColorScheme(.dark, for: .navigationBar, .tabBar)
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
            HStack(spacing: 0) {
                if place == nil {
                    Button {
                        locator.locate(store)
                    } label: {
                        Group {
                            if locator.busy {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: store.showingDeviceLocation ? "location.fill" : "location")
                            }
                        }
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                    }
                    .disabled(locator.busy)
                    .accessibilityLabel(locator.busy ? "Locating…" : (store.showingDeviceLocation ? "My Location" : "Use my location"))
                    .accessibilityIdentifier("locate")
                    Button { search = true } label: {
                        Image(systemName: "magnifyingglass").frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Find a location")
                    .accessibilityIdentifier("find-location")
                } else {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.backward").frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Back")
                }
            }
            .background(.white.opacity(0.14), in: Capsule())
            .frame(width: 88, alignment: .leading)
            Spacer(minLength: 0)
            if compact {
                VStack(spacing: 2) {
                    Text(current.name).font(.headline)
                    if let today {
                        Label("Today \(store.units.amount(today.snow))", systemImage: "snowflake")
                            .font(.subheadline)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                StarButton(place: current, light: true)
                Button { settings = true } label: {
                    Image(systemName: "gearshape").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Settings")
                .accessibilityIdentifier("settings")
            }
            .background(.white.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain)
        .font(.headline)
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background {
            if compact {
                Rectangle().fill(.ultraThinMaterial).environment(\.colorScheme, .dark).ignoresSafeArea(edges: .top)
            }
        }
    }
}

private struct MountainSky: View {
    let zone: TimeZone
    let now: Date
    let cloud: Double?

    var body: some View {
        let hour = Calendar.current.dateComponents(in: zone, from: now).hour ?? 12
        let night = !(6..<18).contains(hour)
        GeometryReader { area in
            Image("Ridge")
                .resizable()
                .scaledToFill()
                .frame(width: area.size.width, height: area.size.height)
                .offset(x: -max(0, area.size.height - area.size.width) * 0.20)
                .clipped()
                .saturation(1 - (cloud ?? 0) / 160)
                .overlay {
                    LinearGradient(colors: [Color.dusk.opacity(night ? 0.65 : 0.16),
                                            Color.dusk.opacity(night ? 0.38 : 0.19),
                                            Color.dusk.opacity(0.75)],
                                   startPoint: .top, endPoint: .bottom)
                }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

private struct WeatherHero: View {
    @Environment(SnowStore.self) private var store
    @Environment(\.dynamicTypeSize) private var textSize
    let place: Place
    let forecast: Forecast?
    let hour: Hour?
    let observation: Station.Reading?

    private var units: Units { store.units }

    var body: some View {
        let today = forecast?.days.first?.weather
        let active = forecast?.periods.first { $0.start <= store.now && $0.end > store.now }
        VStack(spacing: 0) {
            Text(place.name)
                .font(.largeTitle.weight(.medium))
                .lineLimit(2)
                .minimumScaleFactor(0.72)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            elevation
            if let today {
                VStack(spacing: 0) {
                    Label("Today’s snowfall forecast", systemImage: "snowflake")
                        .font(.headline)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(units.snow(today.snow))
                            .font(.system(size: 78, weight: .medium, design: .rounded))
                        if today.snow != nil {
                            Text(verbatim: units.snowUnit).font(.title.weight(.medium))
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                }
                .padding(.vertical, 6)
                .accessibilityElement(children: .combine)
            } else if store.isLoading(place) || store.failures[store.point(place).id] == nil {
                ProgressView("Loading forecast…").tint(.white).padding(.vertical, 40)
            } else {
                Text("Forecast unavailable").font(.headline).padding(.vertical, 24)
            }
            if let temperature = hour?.temperature ?? observation?.value {
                HStack(spacing: 6) {
                    if let condition = hour?.condition(in: place.zone), condition != .unknown {
                        Text(condition.title)
                    }
                    Text(units.temperature(temperature))
                    if hour?.temperature == nil, let time = observation?.observedAt {
                        Text("Station \(time.local(place.zone, "jm"))")
                    }
                }
                .font(.headline)
            } else if let active {
                HStack {
                    WeatherSymbol(weather: active.weather, night: active.part == .night)
                    Text(active.part == .night ? "Night forecast" : "Day forecast")
                    Text("\(units.temperature(active.weather.low)) – \(units.temperature(active.weather.high))")
                }
                .font(.headline)
            }
            if let today {
                HStack(spacing: 14) {
                    Text("High \(units.temperature(today.high))")
                    Text("Low \(units.temperature(today.low))")
                }
                .font(.subheadline)
                .padding(.top, 2)
            }
        }
        .foregroundStyle(.white)
        .shadow(color: Color.dusk.opacity(0.44), radius: 5, y: 1)
        .environment(\.colorScheme, .dark)
        .frame(maxWidth: .infinity, minHeight: 242)
    }

    private var elevation: some View {
        let point = store.point(place)
        let stacked = textSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 6))
        return layout {
            if !place.isPin || place.name != place.subtitle {
                Text(place.subtitle)
                if !stacked { Text("·") }
            }
            if place.points.count > 1 {
                Menu {
                    Picker("Forecast elevation", selection: Binding(get: { point }, set: { store.select($0, for: place) })) {
                        ForEach(place.points) { p in
                            Text("\(p.kind.title) · \(units.elevation(p.elevation))").tag(p)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("\(point.kind.title) \(units.elevation(point.elevation))")
                        Image(systemName: "chevron.down").font(.caption2.bold())
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("choose-elevation")
                .layoutPriority(1)
            } else {
                Text(units.elevation(point.elevation)).frame(minHeight: 44)
            }
        }
        .padding(.vertical, stacked ? 4 : -6)
        .font(.subheadline.weight(.medium))
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .foregroundStyle(.white.opacity(0.9))
        .tint(.white)
    }
}

private struct SnowSummary: View {
    @Environment(SnowStore.self) private var store
    @Environment(\.dynamicTypeSize) private var textSize
    let place: Place
    let forecast: Forecast
    let select: (ForecastSelection) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label("Snowfall", systemImage: "snowflake").weatherHeading()
            Divider()
            let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 6))
            layout {
                snowStat("Today", forecast.days.first?.weather.snow)
                snowStat("3 days", forecast.days.prefix(3).snowfall)
                snowStat("7 days", forecast.days.prefix(7).snowfall)
            }
            .padding(.vertical, 14)
            if let best = forecast.snowiestNight(from: store.now) {
                Divider()
                Button {
                    select(ForecastSelection(place: place, forecast: forecast, date: best.date, part: .night))
                } label: {
                    HStack(spacing: 11) {
                        Image(systemName: "moon.stars.fill").font(.title3)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Snowiest night").font(.subheadline.bold())
                            Text("\(best.start.local(place.zone, "MMMEd")) → \(best.end.local(place.zone, "EEE"))")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(store.units.amount(best.weather.snow)).font(.headline)
                        Image(systemName: "chevron.forward").font(.caption.bold()).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("snowiest-night")
            }
        }
        .padding(.horizontal, 16)
        .weatherCard()
    }

    private func snowStat(_ label: LocalizedStringKey, _ cm: Double?) -> some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(HStackLayout()) : AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
        return layout {
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            if textSize.isAccessibilitySize { Spacer() }
            Text(store.units.amount(cm)).font(.title2.weight(.medium))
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
            VStack(alignment: .leading, spacing: 0) {
                Label("Day & night", systemImage: "sun.horizon").weatherHeading()
                Divider()
            }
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
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
        .weatherCard()
    }
}

private struct StationView: View {
    @Environment(SnowStore.self) private var store
    let place: Place

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Label("Nearby station", systemImage: "antenna.radiowaves.left.and.right").weatherHeading()
                Divider()
            }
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
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
        .weatherCard()
    }

    private func reading(_ reading: Station.Reading?) -> String {
        reading?.trace == true ? String(localized: "Trace") : store.units.amount(reading?.cm)
    }
}
