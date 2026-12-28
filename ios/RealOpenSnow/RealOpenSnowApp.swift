import SwiftUI

@main
struct RealOpenSnowApp: App {
    @State private var store: SnowStore?
    @State private var error: String?

    var body: some Scene {
        WindowGroup {
            Group {
                if let store {
                    SnowTabs()
                        .environment(store)
                } else if let error {
                    ContentUnavailableView(error, systemImage: "exclamationmark.triangle")
                } else {
                    ProgressView()
                        .task {
                            do { store = SnowStore(catalog: try await WeatherEngine.shared.catalog()) }
                            catch { self.error = error.localizedDescription }
                        }
                }
            }
            .tint(Color.alpine)
        }
    }
}

struct SnowTabs: View {
    @Environment(SnowStore.self) private var store
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TabView {
            Tab("My Location", systemImage: "location.fill") {
                NavigationStack {
                    WeatherScreen(place: nil)
                        .navigationDestination(for: Place.self) { WeatherScreen(place: $0) }
                }
            }
            Tab("Favorites", systemImage: "star.fill") {
                NavigationStack {
                    FavoritesScreen()
                        .navigationDestination(for: Place.self) { WeatherScreen(place: $0) }
                }
            }
        }
        .tabViewStyle(.tabBarOnly)
        .task(id: phase) {
            guard phase == .active else { return }
            while !Task.isCancelled {
                store.now = .now
                try? await Task.sleep(for: .seconds(60))
            }
        }
        .alert("RealOpenSnow", isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(store.message ?? "") }
    }
}
