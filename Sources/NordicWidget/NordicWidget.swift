import NordicCore
import SwiftUI
import WidgetKit

@main
struct NordicWidgets: WidgetBundle {
    var body: some Widget { ConditionsWidget() }
}

struct ConditionsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetSnapshot.widgetKind, intent: SelectCenterIntent.self, provider: Provider()) { entry in
            ConditionsWidgetView(entry: entry)
        }
        .configurationDisplayName("Nordic Conditions")
        .description("Open terrain, new snow, and the forecast. Edit the widget to pick its center; large lists them all.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct Entry: TimelineEntry {
    var date: Date
    var snapshot: WidgetSnapshot?
}

struct Provider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, snapshot: .sample) }

    func snapshot(for configuration: SelectCenterIntent, in context: Context) async -> Entry {
        // The gallery shows real data when there is some, the sample otherwise.
        let snapshot = WidgetSnapshot.load() ?? (context.isPreview ? .sample : nil)
        return Entry(date: .now, snapshot: snapshot?.featuring(configuration.center?.id))
    }

    func timeline(for configuration: SelectCenterIntent, in context: Context) async -> Timeline<Entry> {
        // The app reloads the widget whenever it writes, at least hourly while it runs. If those writes stop
        // (the app was quit), the second entry switches the widget to its out-of-date look.
        let snapshot = WidgetSnapshot.load()?.featuring(configuration.center?.id)
        var entries = [Entry(date: .now, snapshot: snapshot)]
        if let snapshot, !snapshot.isStale(at: .now) {
            entries.append(Entry(date: snapshot.staleDate, snapshot: snapshot))
        }
        return Timeline(entries: entries, policy: .never)
    }
}

extension WidgetSnapshot {
    /// The snapshot with the widget's chosen center featured. A center the app no longer follows, or no choice,
    /// keeps the app's menu bar center.
    func featuring(_ id: String?) -> WidgetSnapshot {
        guard let id, centers.contains(where: { $0.id == id }) else { return self }
        var copy = self
        copy.featuredID = id
        return copy
    }
}

// MARK: - Look

enum Palette {
    static let surfaceTop = Color(red: 0.07, green: 0.07, blue: 0.08)
    static let surfaceBottom = Color(red: 0.02, green: 0.02, blue: 0.03)
    static let primary = Color.white
    static let secondary = Color.white.opacity(0.6)
    static let label = Color.white.opacity(0.5)
    static let tertiary = Color.white.opacity(0.4)
    static let track = Color.white.opacity(0.1)
    static let hairline = Color.white.opacity(0.08)
    static let positive = Color(red: 0.45, green: 0.86, blue: 0.55)
    static let warning = Color(red: 1.0, green: 0.74, blue: 0.38)
    static let danger = Color(red: 1.0, green: 0.52, blue: 0.48)
    static let brand = Color(red: 0.45, green: 0.76, blue: 1.0)
    static let glyph = "figure.skiing.crosscountry"

    static func open(_ fraction: Double?) -> Color {
        guard let fraction, fraction > 0 else { return tertiary }
        return fraction >= 0.6 ? positive : brand
    }
}

struct ConditionsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    var body: some View {
        content
            .foregroundStyle(Palette.primary)
            .environment(\.colorScheme, .dark)
            .containerBackground(for: .widget) {
                ZStack {
                    LinearGradient(colors: [Palette.surfaceTop, Palette.surfaceBottom], startPoint: .top, endPoint: .bottom)
                    RadialGradient(colors: [Palette.brand.opacity(0.22), .clear], center: .topTrailing,
                                   startRadius: 0, endRadius: family == .systemSmall ? 160 : 300)
                }
            }
    }

    @ViewBuilder private var content: some View {
        if let snapshot = entry.snapshot, let featured = snapshot.featured {
            let staleSince = snapshot.isStale(at: entry.date) ? snapshot.updatedAt : nil
            switch family {
            case .systemMedium: MediumView(center: featured, staleSince: staleSince, now: entry.date)
            case .systemLarge: LargeView(snapshot: snapshot, staleSince: staleSince, now: entry.date)
            default: SmallView(center: featured, staleSince: staleSince, now: entry.date)
            }
        } else {
            EmptyStateView()
        }
    }
}

// MARK: - Pieces

struct CapsLabel: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 9, weight: .semibold))
            .tracking(0.8)
            .foregroundStyle(Palette.label)
            .lineLimit(1)
    }
}

struct OpenBar: View {
    let fraction: Double?
    var height: CGFloat = 5
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.track)
                Capsule().fill(Palette.open(fraction))
                    .frame(width: max((fraction ?? 0) > 0 ? height : 0, geo.size.width * min(max(fraction ?? 0, 0), 1)))
            }
        }
        .frame(height: height)
    }
}

struct ChangeText: View {
    let change: WidgetSnapshot.Change?
    var size: CGFloat = 11
    var body: some View {
        if let change {
            HStack(spacing: 3) {
                switch change.direction {
                case .up:
                    Image(systemName: "arrowtriangle.up.fill").foregroundStyle(Palette.positive)
                    Text(change.amount)
                case .down:
                    Image(systemName: "arrowtriangle.down.fill").foregroundStyle(Palette.danger)
                    Text(change.amount)
                case .same:
                    Text("No change")
                }
            }
            .font(.system(size: size, weight: .medium))
            .imageScale(.small)
            .foregroundStyle(Palette.secondary)
            .lineLimit(1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(change.sentence)
        }
    }
}

struct Header: View {
    let center: WidgetSnapshot.Entry
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: Palette.glyph)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.brand)
            // The full name when it fits, else the short one ("SMR") rather than a truncated name.
            ViewThatFits(in: .horizontal) {
                Text(center.name).fixedSize()
                Text(center.shortName).lineLimit(1)
            }
            .font(.system(size: 12, weight: .semibold))
            Spacer(minLength: 0)
            if center.alert != nil {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.warning)
                    .accessibilityLabel("Weather alert")
            }
        }
    }
}

/// Says the numbers are old: the app hasn't written for a few hours, most likely because it was quit.
struct StaleNote: View {
    let since: Date
    let now: Date
    var long = false

    private var when: String {
        Calendar.current.isDate(since, inSameDayAs: now)
            ? since.formatted(date: .omitted, time: .shortened)
            : since.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "clock.badge.exclamationmark")
            Text(long ? "Last updated \(when)" : "As of \(when)")
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(Palette.warning)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Out of date. Last updated \(when). Open Nordic Conditions to update.")
    }
}

/// Dims the numbers while they're out of date.
private struct StaleDimming: ViewModifier {
    let stale: Bool
    func body(content: Content) -> some View { content.opacity(stale ? 0.5 : 1) }
}

extension View {
    func dimmed(_ stale: Bool) -> some View { modifier(StaleDimming(stale: stale)) }
}

struct OpenFigure: View {
    let center: WidgetSnapshot.Entry
    var staleSince: Date? = nil
    var now: Date = .now
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Group {
                CapsLabel(text: center.isOpen ? "Open terrain" : (center.failed ? "Couldn't load" : "Closed"))
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(center.openText)
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    ChangeText(change: center.change)
                }
                OpenBar(fraction: center.percentOpen)
            }
            .dimmed(staleSince != nil)
            if let staleSince {
                StaleNote(since: staleSince, now: now)
            } else if let km = center.kmText {
                Text(km)
                    .font(.system(size: 10))
                    .foregroundStyle(Palette.tertiary)
                    .lineLimit(1)
            }
        }
    }
}

struct SnowAndTemp: View {
    let center: WidgetSnapshot.Entry
    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 3) {
                Image(systemName: "snowflake").foregroundStyle(Palette.brand)
                Text(center.snowText)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(center.snowText) new snow, \(center.snowDetail)")
            if let temp = center.tempText {
                HStack(spacing: 3) {
                    if let symbol = center.symbol {
                        Image(systemName: symbol).symbolRenderingMode(.multicolor)
                    }
                    Text(temp)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(.system(size: 12, weight: .medium))
        .monospacedDigit()
        .lineLimit(1)
    }
}

struct WeatherMark: View {
    let show: Bool
    var body: some View {
        if show {
            Text("\u{F8FF} Weather")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(Palette.tertiary)
                .accessibilityLabel("Weather data from Apple Weather")
        }
    }
}

// MARK: - Sizes

struct SmallView: View {
    let center: WidgetSnapshot.Entry
    var staleSince: Date? = nil
    var now: Date = .now
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Header(center: center)
            Spacer(minLength: 6)
            OpenFigure(center: center, staleSince: staleSince, now: now)
            Spacer(minLength: 6)
            SnowAndTemp(center: center).dimmed(staleSince != nil)
        }
    }
}

struct MediumView: View {
    let center: WidgetSnapshot.Entry
    var staleSince: Date? = nil
    var now: Date = .now
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Header(center: center)
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 0) {
                    OpenFigure(center: center).dimmed(staleSince != nil)
                    Spacer(minLength: 4)
                    if let staleSince {
                        StaleNote(since: staleSince, now: now, long: true)
                    } else {
                        Text(center.status)
                            .font(.system(size: 10))
                            .foregroundStyle(Palette.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 6) {
                    Group {
                        SnowAndTemp(center: center)
                        ForecastRow(days: Array(center.days.prefix(4)))
                    }
                    .dimmed(staleSince != nil)
                    Spacer(minLength: 0)
                    WeatherMark(show: center.weatherIsWeatherKit)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct ForecastRow: View {
    let days: [WidgetSnapshot.Day]
    var body: some View {
        if days.isEmpty {
            Text("No forecast")
                .font(.system(size: 10))
                .foregroundStyle(Palette.tertiary)
        } else {
            HStack(alignment: .top, spacing: 0) {
                ForEach(days) { day in
                    VStack(spacing: 3) {
                        Text(day.weekday)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Palette.label)
                        Image(systemName: day.symbol)
                            .symbolRenderingMode(.multicolor)
                            .font(.system(size: 13))
                            .frame(height: 16)
                        Text(day.high)
                            .font(.system(size: 10, weight: .medium))
                        Text(day.low)
                            .font(.system(size: 10))
                            .foregroundStyle(Palette.tertiary)
                        if let snow = day.snow {
                            Text(snow)
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(Palette.brand)
                        }
                    }
                    .monospacedDigit()
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

struct LargeView: View {
    let snapshot: WidgetSnapshot
    var staleSince: Date? = nil
    var now: Date = .now
    private static let maxRows = 7

    var body: some View {
        let rows = Array(snapshot.centers.prefix(Self.maxRows))
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: Palette.glyph)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.brand)
                Text("Nordic Conditions")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                if let staleSince {
                    StaleNote(since: staleSince, now: now, long: true)
                } else {
                    Text(snapshot.updatedAt, style: .time)
                        .font(.system(size: 10))
                        .foregroundStyle(Palette.tertiary)
                }
            }
            .padding(.bottom, 8)
            HStack {
                CapsLabel(text: "Center")
                Spacer()
                CapsLabel(text: "Open").frame(width: 86, alignment: .leading)
                CapsLabel(text: "24h").frame(width: 34, alignment: .trailing)
                CapsLabel(text: "Now").frame(width: 34, alignment: .trailing)
            }
            .padding(.bottom, 4)
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, center in
                if index > 0 { Rectangle().fill(Palette.hairline).frame(height: 1) }
                LargeRow(center: center, pinned: center.id == snapshot.featuredID)
                    .dimmed(staleSince != nil)
                    .frame(maxHeight: .infinity)
            }
            if snapshot.centers.count > rows.count {
                Text("+\(snapshot.centers.count - rows.count) more in the menu bar")
                    .font(.system(size: 10))
                    .foregroundStyle(Palette.tertiary)
            }
            if rows.count < 4 { Spacer(minLength: 0) }
            HStack {
                Spacer()
                WeatherMark(show: rows.contains { $0.weatherIsWeatherKit })
            }
        }
    }
}

struct LargeRow: View {
    let center: WidgetSnapshot.Entry
    let pinned: Bool

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    ViewThatFits(in: .horizontal) {
                        Text(center.name).fixedSize()
                        Text(center.shortName).lineLimit(1)
                    }
                    .font(.system(size: 12, weight: .semibold))
                    if pinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 8))
                            .foregroundStyle(Palette.brand)
                            .accessibilityLabel("Menu bar center")
                    }
                    if center.alert != nil {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(Palette.warning)
                            .accessibilityLabel("Weather alert")
                    }
                }
                Text(center.status)
                    .font(.system(size: 10))
                    .foregroundStyle(center.failed ? Palette.danger : Palette.tertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(center.openText)
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                    ChangeText(change: center.change, size: 9)
                }
                OpenBar(fraction: center.percentOpen, height: 3)
            }
            .frame(width: 86, alignment: .leading)
            Text(center.snowText)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(center.snowText.hasPrefix("0") || center.snowText == "–" ? Palette.secondary : Palette.brand)
                .frame(width: 34, alignment: .trailing)
            Text(center.tempText ?? "–")
                .font(.system(size: 12, weight: .medium))
                .frame(width: 34, alignment: .trailing)
        }
        .monospacedDigit()
    }
}

struct EmptyStateView: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: Palette.glyph)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Palette.brand)
            Text("Open Nordic Conditions")
                .font(.system(size: 12, weight: .semibold))
            Text("Conditions appear here once the menu bar app has loaded them.")
                .font(.system(size: 10))
                .foregroundStyle(Palette.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Sample

extension WidgetSnapshot {
    /// Gallery preview before the app has written anything.
    static let sample: WidgetSnapshot = {
        func day(_ offset: Int, _ name: String, _ symbol: String, _ hi: Int, _ lo: Int, _ snow: String? = nil) -> Day {
            Day(date: Calendar.current.date(byAdding: .day, value: offset, to: .now)!, weekday: name,
                symbol: symbol, high: "\(hi)°", low: "\(lo)°", snow: snow)
        }
        let days = [day(0, "Today", "cloud.snow.fill", 28, 14, "3″"), day(1, "Tue", "cloud.sun.fill", 31, 12),
                    day(2, "Wed", "sun.max.fill", 35, 15), day(3, "Thu", "cloud.snow.fill", 27, 10, "5″")]
        func entry(_ id: String, _ name: String, _ pct: Double, _ snow: String, _ temp: String,
                   _ change: Change? = nil) -> Entry {
            Entry(id: id, name: name, shortName: name, location: "", percentOpen: pct,
                  openText: "\(Int(pct * 100))%", kmText: "\(Int(pct * 60)) of 60 km",
                  status: "Open · groomed 7:10 AM", isOpen: pct > 0, failed: false, change: change,
                  snowText: snow, snowDetail: "modeled", tempText: temp, condition: "Snow",
                  symbol: "cloud.snow.fill", days: days, alert: nil, weatherIsWeatherKit: true)
        }
        return WidgetSnapshot(updatedAt: .now, featuredID: "a", centers: [
            entry("a", "Snow Mountain Ranch", 0.64, "3″", "24°", Change(direction: .up, amount: "8 km", sentence: "Up 8 km since yesterday")),
            entry("b", "Methow Trails", 0.82, "1″", "19°"),
            entry("c", "Soldier Hollow", 0.4, "0″", "31°"),
            entry("d", "Royal Gorge", 0.9, "6″", "27°"),
        ])
    }()
}
