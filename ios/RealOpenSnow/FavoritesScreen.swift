import SwiftUI

private enum ComparePeriod: CaseIterable {
    case today, tonight, three, seven, fifteen

    var title: String {
        switch self {
        case .today: String(localized: "Today")
        case .tonight: String(localized: "Tonight")
        case .three: String(localized: "3 days")
        case .seven: String(localized: "7 days")
        case .fifteen: String(localized: "15 days")
        }
    }

    func days(in forecast: Forecast) -> [SnowDay] {
        switch self {
        case .today, .tonight: []
        case .three: Array(forecast.days.prefix(3))
        case .seven: Array(forecast.days.prefix(7))
        case .fifteen: forecast.days
        }
    }

    func amount(_ forecast: Forecast?, now: Date) -> Double? {
        guard let forecast else { return nil }
        if self == .today { return forecast.days.first?.weather.snow }
        if self == .tonight { return forecast.nights(from: now).first?.weather.snow }
        return days(in: forecast).snowfall
    }
}

private enum SortOrder: CaseIterable {
    case manual, snow, name

    var title: String {
        switch self {
        case .manual: String(localized: "My order")
        case .snow: String(localized: "Most snow")
        case .name: String(localized: "Name")
        }
    }
}

struct FavoritesScreen: View {
    @Environment(SnowStore.self) private var store
    @State private var adding = false
    @State private var settings = false
    @State private var edit = false
    @State private var selected: ForecastSelection?
    @State private var period: ComparePeriod = .seven
    @State private var order: SortOrder = .manual
    @AppStorage("favoriteNight") private var preference = NightPreference.snowiest

    private var sorted: [Place] {
        switch order {
        case .manual: store.favorites
        case .name: store.favorites.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .snow: store.favorites.sorted { (amount($0) ?? -1) > (amount($1) ?? -1) }
        }
    }

    private func amount(_ place: Place) -> Double? {
        period.amount(store.forecast(place), now: store.now)
    }

    var body: some View {
        let list = sorted
        let maximum = max(1, list.compactMap { store.forecast($0) }
            .flatMap { period.days(in: $0) }.compactMap(\.weather.snow).max() ?? 0)
        ScrollView {
            VStack(alignment: .leading, spacing: 17) {
                header
                if list.isEmpty {
                    ContentUnavailableView {
                        Label("No favorites yet", systemImage: "star")
                    } description: {
                        Text("Save ski areas and locations to compare their snow forecasts.")
                    } actions: {
                        Button("Find a location") { adding = true }.buttonStyle(.borderedProminent)
                    }
                    .padding(.top, 60)
                } else {
                    banner(list)
                    if preference == .quality {
                        Text(store.showModelComparison
                             ? "The most snow over seven nights rated good or excellent, excluding wide, uncertain or single-model forecasts."
                             : "The snowiest of the next seven nights with good or excellent snow and a consistent forecast.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, -6)
                    }
                    HStack {
                        PanelTitle("Compare snowfall")
                        Spacer()
                        Menu {
                            Picker("Sort by", selection: $order) {
                                ForEach(SortOrder.allCases, id: \.self) { option in
                                    Text(option.title).tag(option)
                                }
                            }
                        } label: {
                            Label(order.title, systemImage: "arrow.up.arrow.down")
                                .font(.subheadline.weight(.medium))
                                .labelStyle(.titleAndIcon)
                                .frame(minHeight: 36)
                        }
                        .accessibilityIdentifier("sort")
                    }
                    .padding(.bottom, -10)
                    Picker("Snowfall period", selection: $period) {
                        ForEach(ComparePeriod.allCases, id: \.self) { range in
                            Text(range.title).tag(range)
                        }
                    }
                    .pickerStyle(.segmented)
                    VStack(spacing: 0) {
                        ForEach(list) { place in
                            let forecast = store.forecast(place)
                            let failure = store.failures[store.point(place).id]
                            NavigationLink(value: place) {
                                FavoriteRow(place: place, forecast: forecast, snow: amount(place),
                                            maxSnow: maximum, failure: failure, period: period)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Remove from favorites", systemImage: "star.slash", role: .destructive) {
                                    store.toggle(place)
                                }
                            }
                            .accessibilityIdentifier("compare-\(place.id)")
                            if place.id != list.last?.id { Divider().padding(.horizontal, 16) }
                        }
                    }
                    .background(Color.paper, in: RoundedRectangle(cornerRadius: 21))
                    Text("Totals use local time at each location. Blue is snow, purple is wet snow and orange is rain.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                }
            }
            .padding(.horizontal, 17)
            .padding(.top, 7)
            .padding(.bottom, 22)
        }
        .background(Color.mist)
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await store.compare(force: true) }
        .task(id: store.favorites.map { store.point($0).id }) { await store.compare() }
        .onChange(of: store.now) { old, now in
            if now.timeIntervalSince(old) >= 30 { Task { await store.compare(automatic: true) } }
        }
        .sheet(isPresented: $adding) {
            PlaceSearch(adding: true) { place in
                if !store.isFavorite(place) { store.toggle(place) }
            }
        }
        .sheet(isPresented: $settings) { SettingsView() }
        .sheet(isPresented: $edit) { FavoriteEditor() }
        .sheet(item: $selected) { ForecastDetail(selection: $0) }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("Favorites").font(.largeTitle.bold()).tracking(-0.8).foregroundStyle(Color.ink)
            Spacer()
            Menu {
                Button("Edit favorites", systemImage: "list.bullet") { order = .manual; edit = true }
                    .disabled(store.favorites.isEmpty)
                Button("Settings", systemImage: "gearshape") { settings = true }
            } label: {
                Image(systemName: "ellipsis").font(.headline)
                    .frame(width: 42, height: 42).background(Color.paper, in: Circle())
            }
            .accessibilityLabel("Manage favorites")
            Button { adding = true } label: {
                Image(systemName: "plus").font(.title3.weight(.semibold)).foregroundStyle(.white)
                    .frame(width: 42, height: 42).background(Color.alpine.gradient, in: Circle())
            }
            .accessibilityLabel("Add favorites")
            .accessibilityIdentifier("add-favorites")
        }
    }

    private func banner(_ list: [Place]) -> some View {
        let pick = store.bestNight(list, preference: preference)
        let waiting = list.contains { store.forecast($0) == nil && store.failures[store.point($0).id] == nil }
        let complete = list.allSatisfy { store.forecast($0)?.nights(from: store.now).compactMap(\.weather.snow).count == 7 }
        return VStack(alignment: .leading, spacing: 7) {
            Menu {
                Picker("Compare seven nights", selection: $preference) {
                    ForEach(NightPreference.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "moon.stars.fill")
                    Text(preference.title)
                    Image(systemName: "chevron.down").font(.caption.bold())
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.sun)
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("night-preference")
            .padding(.vertical, -7)
            if let pick, !waiting {
                Button {
                    if let forecast = store.forecast(pick.place) {
                        selected = ForecastSelection(place: pick.place, forecast: forecast, date: pick.night.date, part: .night)
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(pick.place.name)
                            .font(.title2.bold()).lineLimit(2).minimumScaleFactor(0.8)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(store.units.amount(pick.night.weather.snow))
                                .font(.system(.title2, design: .rounded, weight: .bold))
                            Text(pick.night.start.local(pick.place.zone, "MMMEd"))
                                .font(.subheadline.weight(.medium))
                            Image(systemName: "chevron.forward").font(.caption.bold())
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        let weather = pick.night.weather
                        Text([weather.grade.title, store.showModelComparison ? weather.agreement?.title : nil].compactMap { $0 }.joined(separator: " · "))
                            .font(.footnote.weight(.medium))
                    }
                    .padding(.trailing, 64)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("night-pick")
            } else if waiting {
                ProgressView().tint(.white)
            } else {
                Text(preference == .quality ? "No qualifying night in the next seven" :
                        (complete ? "No snow in the next seven nights" : "No complete overnight forecast"))
                    .font(.headline).padding(.trailing, 72)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 19)
        .frame(maxWidth: .infinity, minHeight: 146, alignment: .leading)
        .foregroundStyle(.white)
        .background {
            GeometryReader { proxy in
                Image("FirstLight").resizable().scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .trailing)
                    .overlay(LinearGradient(colors: [Color.dusk.opacity(0.94), Color.dusk.opacity(0.53), .clear],
                                            startPoint: .leading, endPoint: .trailing))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 23))
        .overlay(alignment: .topTrailing) {
            if !waiting && !complete {
                Text("Partial data").font(.caption.bold()).foregroundStyle(.white)
                    .padding(.vertical, 5).padding(.horizontal, 9)
                    .background(Color.dusk.opacity(0.74), in: Capsule())
                    .padding(12)
            }
        }
    }
}

private struct FavoriteRow: View {
    @Environment(SnowStore.self) private var store
    let place: Place
    let forecast: Forecast?
    let snow: Double?
    let maxSnow: Double
    let failure: String?
    let period: ComparePeriod

    var body: some View {
        let point = store.point(place)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(place.name)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(2)
                Spacer(minLength: 4)
                if forecast == nil && failure == nil {
                    ProgressView()
                } else {
                    Text(store.units.amount(snow))
                        .font(.system(.title3, design: .rounded, weight: .bold))
                        .foregroundStyle(Color.alpine)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .layoutPriority(1)
                }
                Image(systemName: "chevron.forward").font(.caption.bold()).foregroundStyle(.tertiary)
            }
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    if let failure {
                        Text(failure).font(.caption).foregroundStyle(.orange)
                    } else {
                        Text(place.subtitle).font(.subheadline)
                        Text("\(point.kind.title) · \(store.units.elevation(point.elevation))").font(.caption)
                    }
                }
                .foregroundStyle(.secondary)
                .lineLimit(2)
                Spacer()
                if let forecast, period == .today, let weather = forecast.days.first?.weather {
                    VStack(alignment: .trailing, spacing: 4) {
                        HStack(spacing: 5) {
                            WeatherSymbol(weather: weather)
                            Text("\(store.units.temperature(weather.low)) / \(store.units.temperature(weather.high))")
                        }
                        .font(.subheadline.bold())
                        Text("Gusts \(store.units.wind(weather.gust))").font(.caption).foregroundStyle(.secondary)
                    }
                } else if let forecast, period == .tonight,
                          let night = forecast.nights(from: store.now).first {
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(night.weather.grade.title)
                            .foregroundStyle(night.weather.grade.color)
                            .font(.footnote.bold())
                        if store.showModelComparison, let agreement = night.weather.agreement {
                            Text(agreement.title).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } else if let forecast {
                    HStack(alignment: .bottom, spacing: period == .fifteen ? 2 : 4) {
                        ForEach(period.days(in: forecast)) { day in
                            let value = day.weather.snow ?? 0
                            RoundedRectangle(cornerRadius: 3)
                                .fill(value > 0 ? day.weather.grade.color.gradient : Color.secondary.opacity(0.22).gradient)
                                .frame(width: period == .fifteen ? 5 : period == .three ? 20 : 12, height: max(value > 0 ? 4 : 2, value / maxSnow * 38))
                                .opacity(day.weather.snow == nil ? 0 : 1)
                        }
                    }
                    .frame(height: 38, alignment: .bottom)
                    .accessibilityHidden(true)
                }
            }
        }
        .padding(.horizontal, 17)
        .padding(.vertical, 16)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct FavoriteEditor: View {
    @Environment(SnowStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.favorites) { place in Text(place.name) }
                    .onDelete { indices in
                        let places = store.favorites
                        for index in indices { store.toggle(places[index]) }
                    }
                    .onMove { from, to in
                        var ordered = store.favorites
                        ordered.move(fromOffsets: from, toOffset: to)
                        store.move(ordered)
                    }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Edit favorites")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
