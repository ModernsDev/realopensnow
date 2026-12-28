import SwiftUI

extension Color {
    static let alpine = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.39, green: 0.72, blue: 1, alpha: 1)
            : UIColor(red: 0.06, green: 0.34, blue: 0.76, alpha: 1)
    })
    static let ink = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.91, green: 0.95, blue: 1, alpha: 1)
            : UIColor(red: 0.07, green: 0.16, blue: 0.26, alpha: 1)
    })
    static let mist = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.035, green: 0.073, blue: 0.12, alpha: 1)
            : UIColor(red: 0.94, green: 0.96, blue: 0.98, alpha: 1)
    })
    static let paper = Color(uiColor: .secondarySystemGroupedBackground)
    static let dusk = Color(red: 0.025, green: 0.10, blue: 0.23)
    static let sun = Color(red: 1, green: 0.75, blue: 0.38)
}

extension Grade {
    var color: Color {
        switch self {
        case .unknown, .none: .secondary
        case .light: Color(red: 0.33, green: 0.66, blue: 0.97)
        case .good: Color(red: 0.12, green: 0.48, blue: 0.9)
        case .excellent: .alpine
        case .wet: Color(red: 0.57, green: 0.38, blue: 0.79)
        case .rain: Color(red: 0.9, green: 0.47, blue: 0.13)
        }
    }
}

extension Date {
    func local(_ zone: TimeZone, _ template: String) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = zone
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: self)
    }
}

struct WeatherSymbol: View {
    @Environment(\.colorScheme) private var scheme
    let condition: WeatherCondition

    init(_ condition: WeatherCondition) { self.condition = condition }

    init(weather: Conditions, night: Bool = false) {
        condition = weather.condition(night: night)
    }

    var body: some View {
        let sun: Color = scheme == .dark ? .yellow : .orange
        let cloud: Color = scheme == .dark ? .white : .alpine
        let accent: Color = scheme == .dark ? .cyan : .alpine
        Image(systemName: condition.rawValue)
            .symbolRenderingMode(.palette)
            .foregroundStyle(condition == .sunny ? sun : cloud, condition == .partlySunny ? sun : accent)
            .accessibilityLabel(condition.title)
    }
}

struct StarButton: View {
    @Environment(SnowStore.self) private var store
    let place: Place
    var light = false

    var body: some View {
        let saved = store.isFavorite(place)
        Button {
            store.toggle(place)
        } label: {
            Image(systemName: saved ? "star.fill" : "star")
                .foregroundStyle(saved ? Color.orange : (light ? .white : .alpine))
                .contentTransition(.symbolEffect(.replace))
                .frame(minWidth: light ? 44 : 32, minHeight: light ? 44 : 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(saved ? Text("Remove from favorites") : Text("Add to favorites"))
        .accessibilityIdentifier("favorite-\(place.id)")
        .sensoryFeedback(.selection, trigger: saved)
    }
}

struct RetryMessage: View {
    let error: String
    let retry: () async -> Void

    var body: some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(error).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
            Button("Retry") { Task { await retry() } }
                .buttonStyle(.bordered)
        }
        .padding()
        .background(.orange.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct PanelTitle: View {
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) { self.title = title }

    var body: some View {
        Text(title).font(.title3.bold()).foregroundStyle(Color.ink)
    }
}

struct WeatherHeader<Title: View, Action: View>: View {
    @ViewBuilder let title: Title
    @ViewBuilder let action: Action

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                title.fixedSize()
                Spacer(minLength: 8)
                action.fixedSize()
            }
            VStack(alignment: .leading, spacing: 0) {
                title
                action
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    func weatherCard() -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return self
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.ultraThinMaterial, in: shape)
            .overlay(shape.strokeBorder(.white.opacity(0.14), lineWidth: 0.7))
            .foregroundStyle(.white)
            .tint(.white)
            .environment(\.colorScheme, .dark)
    }

    func weatherHeading() -> some View {
        font(.subheadline.weight(.semibold))
            .foregroundStyle(.white.opacity(0.82))
            .frame(minHeight: 44)
            .accessibilityAddTraits(.isHeader)
    }

    func paperCard() -> some View {
        self.padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.paper, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
