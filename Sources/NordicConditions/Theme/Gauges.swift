import NordicCore
import SwiftUI

enum GaugeStyle {
    /// Usage-style colouring (green low, red high). `CardTheme.accent(for:)` relies on it; for open
    /// terrain, where more is better, use `open(_:)` instead.
    static func color(for fraction: Double) -> Color {
        switch fraction {
        case ..<0.6: return .green
        case ..<0.9: return .orange
        default: return .red
        }
    }

    /// Glacier blue: the glow, the glyph, and bars.
    static let brand = Color(red: 0.45, green: 0.76, blue: 1.0)

    /// Open-terrain bars: dim when nothing's open, brand blue while partly open, green once most of it is.
    static func open(_ fraction: Double?) -> Color {
        guard let fraction, fraction > 0 else { return CardTheme.tertiary }
        return fraction >= 0.6 ? CardTheme.positive : brand
    }

    static let glyph = "figure.skiing.crosscountry"
}

/// Open / partly open / closed / failed, for a center as a whole.
enum CenterHealth {
    case open, closed, loading, failed

    init(_ state: CenterState?) {
        guard let state else { self = .loading; return }
        guard let c = state.conditions else { self = state.error == nil ? .loading : .failed; return }
        self = c.openSkiTrailCount > 0 ? .open : .closed
    }

    var color: Color {
        switch self {
        case .open: CardTheme.positive
        case .closed: CardTheme.tertiary
        case .loading: .gray
        case .failed: CardTheme.danger
        }
    }
}

/// Marks a center read by a scraper written for its own website rather than through Nordic Pulse.
struct CustomSourceBadge: View {
    static let symbol = "wrench.adjustable.fill"
    static let help = "Custom source: read from the center's own website, not Nordic Pulse"
    var size: CGFloat = 9
    /// The card views are always dark; Settings follows the system appearance and passes `.secondary`.
    var style: AnyShapeStyle = AnyShapeStyle(CardTheme.tertiary)

    var body: some View {
        Image(systemName: Self.symbol)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(style)
            .help(Self.help)
            .accessibilityLabel("Custom source")
    }
}

struct StatusDot: View {
    let color: Color
    var size: CGFloat = 8

    var body: some View {
        Circle().fill(color).frame(width: size, height: size)
    }
}

/// "Open · groomed 9:42 AM", "Closed · report Nov 29", "Couldn't load".
enum CenterLine {
    static func text(_ state: CenterState?) -> String {
        guard let state else { return "Loading…" }
        guard let c = state.conditions else { return state.error == nil ? "Loading…" : "Couldn't load" }
        var parts = [c.openSkiTrailCount > 0 ? "Open" : "Closed"]
        if let groomed = c.lastGroomed, Calendar.current.isDateInToday(groomed) {
            parts.append("groomed \(Fmt.when(groomed))")
        } else if let date = c.summaryDate {
            parts.append("report \(Fmt.when(date))")
        }
        return parts.joined(separator: " · ")
    }
}

/// Label, big number, caption, optional thin bar — the family's stat tile.
struct StatTile: View {
    let title: String
    let value: String
    let detail: String
    var bar: (fraction: Double, color: Color)? = nil
    var valueSize: CGFloat = 18

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            CardLabel(title, size: 9).lineLimit(1)
            Text(value)
                .font(.system(size: valueSize, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(detail)
                .font(.system(size: 10))
                .foregroundStyle(CardTheme.label)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .help(detail)
            if let bar {
                CardBar(fraction: bar.fraction, color: bar.color, height: 3).padding(.top, 3)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .cardPanel(cornerRadius: 12, padding: 11)
    }
}

/// Big % open with km / trail counts and a bar.
struct OpenTerrainHero: View {
    let conditions: CenterConditions
    var change: OpenChange?
    var size: CGFloat = 40
    /// Stretch to the height offered (e.g. to match a neighbouring panel), with the bar at the bottom.
    var fillsHeight = false

    var body: some View {
        let fraction = conditions.percentOpen ?? 0
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(Fmt.percent(conditions.percentOpen))
                    .font(.system(size: size, weight: .bold, design: .rounded))
                    .monospacedDigit()
                VStack(alignment: .leading, spacing: 1) {
                    Text("open terrain")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(CardTheme.emphasis)
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(CardTheme.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                    if let change {
                        OpenChangeBadge(change: change, style: .full)
                            .fixedSize()
                            .padding(.top, 5)
                    }
                }
                Spacer(minLength: 0)
            }
            if fillsHeight { Spacer(minLength: 0) }
            CardBar(fraction: fraction, color: GaugeStyle.open(fraction), height: 10)
        }
        .frame(maxHeight: fillsHeight ? .infinity : nil, alignment: .topLeading)
        .cardPanel(cornerRadius: 16, padding: 16)
    }

    private var detail: String {
        let trails = "\(conditions.openSkiTrailCount) of \(conditions.skiTrails.count) trails"
        guard let open = conditions.kmOpen, let total = conditions.kmTotal else { return trails }
        return "\(Fmt.km(open)) of \(Fmt.km(total)) · \(trails)"
    }
}

/// Up or down since yesterday. `.full` reads "▲ 1.2 km since yesterday"; `.compact` is the arrow alone,
/// and shows nothing when there's no change.
struct OpenChangeBadge: View {
    enum Style { case full, compact }
    let change: OpenChange
    var style: Style = .compact

    var body: some View {
        let direction = change.direction
        if style == .full || direction != .same {
            HStack(spacing: 3) {
                Image(systemName: symbol(direction))
                    .font(.system(size: style == .full ? 9 : 7.5, weight: .heavy))
                if style == .full {
                    Text(direction == .same ? "same as \(Fmt.changeSince(change))"
                                            : "\(Fmt.changeAmount(change)) since \(Fmt.changeSince(change))")
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                }
            }
            .foregroundStyle(color(direction))
            .padding(.horizontal, style == .full ? 8 : 0)
            .padding(.vertical, style == .full ? 4 : 0)
            .background(style == .full ? fill(direction) : .clear, in: Capsule())
            .help(Fmt.changeSentence(change))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Fmt.changeSentence(change))
        }
    }

    private func symbol(_ direction: OpenChange.Direction) -> String {
        switch direction {
        case .up: "arrowtriangle.up.fill"
        case .down: "arrowtriangle.down.fill"
        case .same: "equal"
        }
    }

    /// The full badge's background: green up, red down. Deep enough for white text to stay readable.
    private func fill(_ direction: OpenChange.Direction) -> Color {
        switch direction {
        case .up: Color(red: 0.13, green: 0.52, blue: 0.27)
        case .down: Color(red: 0.72, green: 0.18, blue: 0.18)
        case .same: Color.white.opacity(0.1)
        }
    }

    private func color(_ direction: OpenChange.Direction) -> Color {
        // White either way: green and orange were hard to read on the dark cards. The arrow gives the direction.
        switch direction {
        case .up, .down: .white
        case .same: CardTheme.secondary
        }
    }
}

/// Snow 24h, snow next 24h, temperature, groomed today.
struct ConditionTiles: View {
    let conditions: CenterConditions

    var body: some View {
        let c = conditions
        let groomedToday = c.groomedCount(since: Calendar.current.startOfDay(for: .now))
        HStack(spacing: 10) {
            StatTile(title: "Snow 24h", value: Fmt.inches(c.snow24hIn), detail: Fmt.snowSourceShort(c))
                .help(Fmt.snowSource(c))
            StatTile(title: "Next 24h", value: Fmt.inches(c.weather?.snowNext24hIn), detail: "forecast")
            StatTile(title: "Now", value: Fmt.temperature(c.weather?.temperatureF),
                     detail: c.weather?.current?.condition ?? "modeled now")
                .help(Fmt.currentWeather(c.weather))
            StatTile(title: "Groomed", value: c.lastGroomed == nil ? "–" : "\(groomedToday)",
                     detail: c.lastGroomed == nil ? "not published" : "trails today")
                .help(c.lastGroomed.map { "Last groomed \(Fmt.when($0))" } ?? "This center doesn't publish grooming times")
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

extension WeatherAlertInfo.Severity {
    var color: Color {
        switch self {
        case .extreme, .severe: .red
        case .moderate: .orange
        case .minor, .unknown: .yellow
        }
    }
}

/// Small warning triangle for list rows, tinted by the most severe alert.
struct AlertIcon: View {
    let alerts: [WeatherAlertInfo]
    var size: CGFloat = 9

    var body: some View {
        if let top = alerts.first {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(top.severity.color)
                .help(alerts.map(\.title).joined(separator: ", "))
                .accessibilityLabel(alerts.map(\.title).joined(separator: ", "))
        }
    }
}

/// One row per active alert. Click one to open its full text.
struct AlertBanner: View {
    let alerts: [WeatherAlertInfo]
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(alerts) { alert in
                Button {
                    if let url = alert.detailsURL { openURL(url) }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(alert.severity.color)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(alert.title).font(.system(size: 12.5, weight: .semibold))
                            Text(Fmt.alertDetail(alert))
                                .font(.system(size: 10.5))
                                .foregroundStyle(CardTheme.secondary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 4)
                        if alert.detailsURL != nil {
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(CardTheme.tertiary)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(alert.severity.color.opacity(0.13), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(alert.severity.color.opacity(0.35)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(alert.detailsURL == nil)
                .help(alert.detailsURL == nil ? "" : "Read the full alert")
            }
        }
    }
}

/// The next few days: one column per day with conditions, high/low and expected snow.
struct ForecastStrip: View {
    let days: [DayForecast]
    var compact = false

    var body: some View {
        HStack(spacing: compact ? 6 : 10) {
            ForEach(days) { day in
                VStack(spacing: compact ? 4 : 6) {
                    Text(Fmt.weekday(day.date))
                        .font(.system(size: compact ? 10 : 11, weight: .semibold))
                        .foregroundStyle(CardTheme.secondary)
                        .lineLimit(1)
                    Image(systemName: day.symbol)
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: compact ? 16 : 22))
                        .frame(height: compact ? 20 : 28)
                    Text("\(Fmt.degrees(day.highF)) / \(Fmt.degrees(day.lowF))")
                        .font(.system(size: compact ? 11 : 12.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    snow(day)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, compact ? 9 : 12)
                .cardPanel(cornerRadius: 12, padding: 0)
                .help(Fmt.dayForecast(day))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Fmt.dayForecast(day))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func snow(_ day: DayForecast) -> some View {
        let hasSnow = day.snowIn >= 0.05
        return HStack(spacing: 2) {
            Image(systemName: "snowflake").font(.system(size: compact ? 8 : 9, weight: .semibold))
            Text(hasSnow ? Fmt.inches(day.snowIn) : "0\"")
        }
        .font(.system(size: compact ? 10 : 11, weight: hasSnow ? .semibold : .regular))
        .monospacedDigit()
        .foregroundStyle(hasSnow ? GaugeStyle.brand : CardTheme.tertiary)
    }
}

/// One line for a list row: conditions now, then the next three days. Each day shows its expected snow
/// in blue when there is any, otherwise its high, so snowy days stand out at a glance.
struct MiniForecast: View {
    let weather: WeatherSummary

    var body: some View {
        HStack(spacing: 0) {
            if let now = weather.current {
                HStack(spacing: 3) {
                    Image(systemName: now.symbol).symbolRenderingMode(.multicolor)
                    Text(Fmt.degrees(now.temperatureF)).fontWeight(.semibold)
                }
                .frame(width: 56, alignment: .leading)
                .help(Fmt.currentWeather(weather))
            }
            ForEach(weather.daily.prefix(3)) { day in
                HStack(spacing: 3) {
                    Text(Fmt.weekday(day.date))
                        .foregroundStyle(CardTheme.tertiary)
                    Image(systemName: day.symbol).symbolRenderingMode(.multicolor)
                    if day.snowIn >= 0.05 {
                        Text(Fmt.inches(day.snowIn)).fontWeight(.semibold).foregroundStyle(GaugeStyle.brand)
                    } else {
                        Text(Fmt.degrees(day.highF)).foregroundStyle(CardTheme.label)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(Fmt.dayForecast(day))
            }
        }
        .font(.system(size: 10.5))
        .monospacedDigit()
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// Apple requires its Weather mark and a link to its data sources wherever WeatherKit data appears.
struct WeatherAttributionView: View {
    let attribution: WeatherKitSource.Attribution
    var height: CGFloat = 11

    var body: some View {
        HStack(spacing: 6) {
            AsyncImage(url: attribution.markDarkURL) { image in
                image.resizable().scaledToFit()
            } placeholder: {
                Text("\u{F8FF} Weather").font(.system(size: height - 1, weight: .medium))
            }
            .frame(height: height)
            .accessibilityLabel("Apple Weather")
            Link("Other data sources", destination: attribution.legalPageURL)
                .font(.system(size: height - 1))
                .foregroundStyle(CardTheme.tertiary)
        }
        .buttonStyle(.plain)
    }
}

/// The groomer's note or the center's status message.
struct ReportPanel: View {
    let text: String
    let date: Date?
    var lineLimit: Int? = nil
    var more: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                CardLabel(date == nil ? "Status" : "Groomer report", size: 9)
                Spacer()
                if let date {
                    Text(Fmt.when(date)).font(.system(size: 10)).foregroundStyle(CardTheme.tertiary)
                }
            }
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(CardTheme.emphasis)
                .lineSpacing(2)
                .lineLimit(lineLimit)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            if let more {
                Button("Read more", action: more)
                    .buttonStyle(.borderless)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(GaugeStyle.brand)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardPanel(cornerRadius: 14, padding: 14)
    }
}

struct DifficultyBadge: View {
    let difficulty: String?
    var size: CGFloat = 9

    var body: some View {
        Group {
            switch difficulty?.lowercased() {
            case "easy"?, "novice"?, "beginner"?:
                Image(systemName: "circle.fill").foregroundStyle(CardTheme.positive)
            case "intermediate"?:
                Image(systemName: "square.fill").foregroundStyle(Color(red: 0.4, green: 0.62, blue: 1.0))
            case "advanced"?, "difficult"?, "expert"?, "freeride"?:
                Image(systemName: "diamond.fill").foregroundStyle(CardTheme.primary)
            default:
                Image(systemName: "circle").foregroundStyle(CardTheme.tertiary)
            }
        }
        .font(.system(size: size))
        .help(difficulty?.capitalized ?? "No rating")
    }
}

/// Small tinted capsule for a trail's status.
struct StatusChip: View {
    let status: TrailStatus

    var body: some View {
        let tint = status.tint
        Text(status.label.uppercased())
            .font(.system(size: 9, weight: .bold))
            .tracking(0.6)
            .foregroundStyle(status == .closed || status == .unknown ? CardTheme.label : tint)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(tint.opacity(status == .closed ? 0.08 : 0.14), in: Capsule())
            .overlay(Capsule().strokeBorder(tint.opacity(status == .closed ? 0.12 : 0.28)))
            .fixedSize()
    }
}

extension TrailStatus {
    var tint: Color {
        switch self {
        case .open: CardTheme.positive
        case .partial: CardTheme.warning
        case .closed, .unknown: .white
        }
    }
}
