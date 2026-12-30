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

struct GradeBadge: View {
    let grade: Grade
    var compact = false

    var body: some View {
        Text(compact ? grade.shortTitle : grade.title)
            .font(compact ? .caption.weight(.semibold) : .footnote.weight(.semibold))
            .foregroundStyle(grade.colors.text)
            .padding(.horizontal, compact ? 3 : 8)
            .padding(.vertical, compact ? 1 : 3)
            .background(grade.colors.fill, in: Capsule())
            .accessibilityLabel(grade.title)
    }
}

private extension WindRisk {
    var color: Color {
        switch self {
        case .uncomfortable: .yellow
        case .liftHold: Color(red: 0.80, green: 0.14, blue: 0.19)
        }
    }
}

struct WindSpeed: View {
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate
    let kmh: Double?
    let units: Units
    var compact = false

    var body: some View {
        let value = Text(units.wind(kmh, includeUnit: !compact))
        if let risk = WindRisk.at(kmh) {
            HStack(spacing: 2) {
                if differentiate && risk == .liftHold { Image(systemName: "exclamationmark") }
                value
            }
            .fontWeight(.semibold)
            .foregroundStyle(risk == .liftHold ? Color.white : .dusk)
            .padding(.horizontal, compact ? 5 : 7)
            .padding(.vertical, compact ? 1 : 2)
            .background(risk.color, in: Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(units.windDescription(kmh))
        } else {
            value
        }
    }
}

struct WindLegend: View {
    let units: Units

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { items }.fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 5) { items }
        }
        .font(.caption)
        .foregroundStyle(Color.ink)
    }

    private var items: some View {
        ForEach(WindRisk.allCases, id: \.self) { risk in
            HStack(spacing: 4) {
                Capsule().fill(risk.color).frame(width: 14, height: 5)
                Text(verbatim: "≥\(units.wind(risk.rawValue))").fontWeight(.semibold)
                Text(risk.title)
            }
            .accessibilityElement(children: .combine)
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

    var body: some View {
        let saved = store.isFavorite(place)
        Button {
            store.toggle(place)
        } label: {
            Image(systemName: saved ? "star.fill" : "star")
                .foregroundStyle(saved ? Color.orange : .alpine)
                .contentTransition(.symbolEffect(.replace))
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(width: 44, height: 44)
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
        Text(title)
            .font(.title3.bold())
            .foregroundStyle(Color.ink)
            .accessibilityAddTraits(.isHeader)
    }
}

struct InfoPanel<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PanelTitle(title)
            VStack(alignment: .leading, spacing: 13) {
                content
            }
            .foregroundStyle(Color.ink)
            .paperCard()
        }
    }
}

struct PanelHeader<Action: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let action: Action

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                PanelTitle(title).fixedSize()
                Spacer(minLength: 8)
                action.fixedSize()
            }
            VStack(alignment: .leading, spacing: 0) {
                PanelTitle(title)
                action
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    func snowAmount() -> some View {
        font(.system(.title3, design: .rounded, weight: .bold))
            .foregroundStyle(Color.alpine)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    func pageTitle() -> some View {
        font(.largeTitle.bold())
            .tracking(-0.8)
            .foregroundStyle(Color.ink)
            .accessibilityAddTraits(.isHeader)
    }

    func roundAction(prominent: Bool = false) -> some View {
        font(prominent ? .title3.weight(.semibold) : .headline)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .foregroundStyle(prominent ? Color.white : .alpine)
            .frame(width: 42, height: 42)
            .background {
                if prominent {
                    Circle().fill(Color.alpine.gradient)
                } else {
                    Circle().fill(Color.paper)
                }
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }

    func mountainBanner(_ image: ImageResource, alignment: Alignment = .trailing) -> some View {
        padding(.horizontal, 18)
            .padding(.vertical, 19)
            .frame(maxWidth: .infinity, minHeight: 146, alignment: .leading)
            .foregroundStyle(.white)
            .background {
                GeometryReader { proxy in
                    Image(image).resizable().scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: alignment)
                        .overlay(LinearGradient(colors: [Color.dusk.opacity(0.94), Color.dusk.opacity(0.53), .clear],
                                                startPoint: .leading, endPoint: .trailing))
                        .accessibilityHidden(true)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 23))
    }

    func paperCard(padding: CGFloat = 18) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.paper, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    func mistBackground() -> some View {
        scrollContentBackground(.hidden).background(Color.mist)
    }
}
