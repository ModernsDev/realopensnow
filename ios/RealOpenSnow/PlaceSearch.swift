import SwiftUI
import MapKit

struct PlaceSearch: View {
    @Environment(SnowStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var matches: Matches?
    @State private var found: [NamedLocation] = []
    @State private var pin: NamedLocation?
    @State private var lookingUp = false
    @State private var failure: String?
    @State private var mapSearch: Task<Void, Never>?

    let adding: Bool
    let choose: (Place) -> Void

    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func select(_ place: Place) {
        choose(place)
        dismiss()
    }

    var body: some View {
        NavigationStack {
            List {
                if term.isEmpty {
                    if adding && !store.isFavorite(store.home) {
                        Section("On My Location") { row(store.home) }
                    } else if !adding && !store.favorites.isEmpty {
                        Section("Favorites") { ForEach(store.favorites) { row($0) } }
                    }
                    Section("Closest to \(store.home.name)") {
                        ForEach(store.nearby(store.home)) { near in
                            row(near.place, distance: store.units.distance(near.meters))
                        }
                    }
                    Section("All ski areas") { ForEach(store.catalog) { row($0) } }
                } else {
                    if let coordinates = matches?.coordinates {
                        Button {
                            pin = NamedLocation(name: "", subtitle: coordinates.label, coordinates: coordinates)
                        } label: {
                            Label("Use \(coordinates.label)", systemImage: "mappin.and.ellipse")
                        }
                    } else {
                        Button(action: searchMap) {
                            HStack {
                                Label("Search Maps for “\(term)”", systemImage: "map")
                                Spacer()
                                if lookingUp { ProgressView() }
                            }
                        }
                        .disabled(lookingUp)
                    }
                    if let failure { Text(failure).font(.footnote).foregroundStyle(.secondary) }
                    if !found.isEmpty {
                        Section("Map results") {
                            ForEach(found) { item in
                                Button { pin = item } label: {
                                    PlaceLabel(name: item.name, subtitle: item.subtitle, symbol: "mappin")
                                }
                            }
                        }
                    }
                    if let matches {
                        let results = matches.ids.compactMap { store.place($0) }
                        let pins = store.favorites.filter { $0.isPin && $0.name.localizedStandardContains(term) }
                        if !pins.isEmpty { Section("Saved locations") { ForEach(pins) { row($0) } } }
                        if !results.isEmpty {
                            Section("Ski areas") { ForEach(results) { row($0) } }
                        } else if pins.isEmpty && found.isEmpty && matches.coordinates == nil {
                            ContentUnavailableView("No matching ski areas", systemImage: "mountain.2", description: Text("Search Maps for a town, or enter latitude and longitude."))
                        }
                    }
                }
            }
            .navigationTitle(adding ? "Add favorites" : "Find a location")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Ski area, city or coordinates")
            .onSubmit(of: .search) { if !term.isEmpty && matches?.coordinates == nil { searchMap() } }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task(id: term) {
                mapSearch?.cancel()
                lookingUp = false
                failure = nil
                found = []
                matches = nil
                guard !term.isEmpty else { return }
                do {
                    let result = try await WeatherEngine.shared.search(term)
                    try Task.checkCancellation()
                    matches = result
                } catch {
                    if !Task.isCancelled { failure = error.localizedDescription }
                }
            }
            .onDisappear { mapSearch?.cancel() }
            .sheet(item: $pin) { item in
                PinEditor(item: item, adding: adding) { place in
                    pin = nil
                    select(place)
                }
            }
        }
    }

    private func row(_ place: Place, distance: String? = nil) -> some View {
        HStack {
            Button { select(place) } label: {
                PlaceLabel(name: place.name, subtitle: [distance, place.subtitle].compactMap { $0 }.joined(separator: " · "),
                           symbol: place.isPin ? "mappin" : "mountain.2.fill")
            }
            .buttonStyle(.plain)
            StarButton(place: place)
        }
    }

    private func searchMap() {
        mapSearch?.cancel()
        failure = nil
        lookingUp = true
        mapSearch = Task {
            do {
                let places = try await NamedLocation.find(term)
                try Task.checkCancellation()
                found = places
                if places.isEmpty { failure = String(localized: "No locations found on Maps.") }
            } catch {
                if !Task.isCancelled { failure = error.localizedDescription }
            }
            if !Task.isCancelled { lookingUp = false }
        }
    }
}

struct PlaceLabel: View {
    let name: String
    let subtitle: String
    let symbol: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(Color.alpine)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.headline).foregroundStyle(Color.ink)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

private struct PinEditor: View {
    @Environment(SnowStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var resolving = false
    @State private var failure: String?
    let item: NamedLocation
    let adding: Bool
    let select: (Place) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Location name", text: $name)
                    LabeledContent("Coordinates", value: item.coordinates.label)
                } footer: {
                    Text("RealOpenSnow sends these coordinates to its weather service to look up elevation, time zone and forecast.")
                }
                if let failure { Text(failure).foregroundStyle(.red) }
                if resolving { ProgressView() }
            }
            .navigationTitle("Custom location")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { name = item.name }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(adding ? "Add" : "View") { resolving = true }.disabled(resolving)
                }
            }
            .task(id: resolving) {
                guard resolving else { return }
                do {
                    let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    let place = try await store.pin(at: item.coordinates, name: title.isEmpty ? item.coordinates.label : title)
                    try Task.checkCancellation()
                    select(place)
                } catch {
                    if !Task.isCancelled {
                        failure = error.localizedDescription
                        resolving = false
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct NearbyView: View {
    @Environment(SnowStore.self) private var store
    let place: Place
    let nearby: [NearbyPlace]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Nearby ski areas", systemImage: "mountain.2").weatherHeading()
            let point = store.point(place)
            Map(interactionModes: [.pan, .zoom]) {
                Marker(place.name, systemImage: "location.fill", coordinate: point.coordinates.location.coordinate)
                    .tint(Color.alpine)
                ForEach(nearby) { item in
                    Annotation(item.place.name, coordinate: item.place.points[0].coordinates.location.coordinate) {
                        NavigationLink(value: item.place) {
                            Image(systemName: "mountain.2.fill")
                                .font(.caption)
                                .foregroundStyle(.white)
                                .padding(7)
                                .background(Color.dusk, in: Circle())
                        }
                        .accessibilityLabel(item.place.name)
                    }
                }
            }
            .id(point.id)
            .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll))
            .frame(height: 175)
            .clipShape(RoundedRectangle(cornerRadius: 15))
            ForEach(nearby) { item in
                HStack {
                    NavigationLink(value: item.place) {
                        HStack {
                            Text(item.place.name).font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(store.units.distance(item.meters)).foregroundStyle(.secondary).font(.footnote)
                            Image(systemName: "chevron.forward").font(.caption2.bold()).foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                        .frame(minHeight: 38)
                    }
                    .buttonStyle(.plain)
                    StarButton(place: item.place)
                }
                if item.id != nearby.last?.id { Divider() }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
        .weatherCard()
    }
}
