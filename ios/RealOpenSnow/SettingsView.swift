import SwiftUI

struct SettingsView: View {
    @Environment(SnowStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            Form {
                Section("Units") {
                    Picker("Units", selection: $store.units) {
                        Text("Metric").tag(Units.metric)
                        Text("Imperial").tag(Units.imperial)
                    }
                    .pickerStyle(.segmented)
                    LabeledContent("Snowfall", value: store.units.snowUnit)
                    LabeledContent("Rain", value: store.units.rainUnit)
                    LabeledContent("Temperature", value: store.units.temperatureUnit)
                    LabeledContent("Wind", value: store.units.windUnit)
                    LabeledContent("Elevation", value: store.units == .metric ? "m" : "ft")
                }
                Section {
                    Toggle("Compare weather models", isOn: $store.showModelComparison)
                        .accessibilityIdentifier("model-comparison")
                } header: {
                    Text("Advanced")
                } footer: {
                    Text("Show snowfall by model in forecast details and model agreement in Favorites. The forecast still combines up to 12 models.")
                }
                Section("Forecasts") {
                    Text("Day follows scheduled lift hours where available. Night ends at the next opening. Otherwise day runs from 6 am to 6 pm.")
                    Text("Snow totals combine day and night. Partial hours are prorated for snow and rain. Full-day weather follows the local calendar day.")
                    Text("Snowiest night compares the seven upcoming local nights, including a night in progress. Totals with missing days are shown as —.")
                    Text("Nearby station readings can differ from the selected elevation. Snow depth gain measures the change in snowpack, not snowfall.")
                }
                Section("Location & privacy") {
                    Text("Favorites and preferences are stored on this iPhone. Using GPS or a map pin sends coordinates to RealOpenSnow and Open-Meteo. Service logs may include these coordinates.")
                    Link("Privacy policy", destination: URL(string: "https://snow.moderns.dev/privacy.html")!)
                }
                Section("Data sources") {
                    Link("Open-Meteo · CC BY 4.0", destination: URL(string: "https://open-meteo.com/")!)
                    Link("OpenSkiMap · © OpenStreetMap contributors", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
                    Text("Station data from USDA NRCS, NOAA/NWS, JMA AMeDAS and CoCoRaHS (CC BY 3.0).")
                    Link("RealOpenSnow", destination: URL(string: "https://snow.moderns.dev")!)
                }
            }
            .mistBackground()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
