import NordicCore
import SwiftUI

/// The menubar dropdown. The featured center is the one shown in the menubar; the header switches it.
struct MenuView: View {
    @Environment(ConditionsStore.self) private var store
    @Environment(Updater.self) private var updater
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openURL) private var openURL
    /// In a MenuBarExtra window, dismiss closes the dropdown.
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Prefs.menubarCenter) private var featuredID = Centers.defaultFeaturedID
    @State private var contentHeight: CGFloat = 0

    static let width: CGFloat = 380
    /// Snapshots raise this to render everything.
    static var maxContentHeight: CGFloat = 520

    private var featured: Center { store.centerOrFirst(id: featuredID) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if let version = updater.availableVersion {
                UpdateBanner(version: version) {
                    dismiss()
                    updater.installAvailableUpdate()
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            CardHairline()
            // A ScrollView in a MenuBarExtra window gets no height proposal, so measure and cap it.
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    FeaturedSection(center: featured, state: store.states[featured.id], attribution: store.weatherAttribution)
                    CardHairline()
                    AllCentersSection(featuredID: $featuredID, showDetail: showDetail)
                }
                .padding(16)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .frame(height: min(max(contentHeight, 1), Self.maxContentHeight))
            CardHairline()
            footer
        }
        .frame(width: Self.width)
        .background(CardBackground(accent: GaugeStyle.brand, glowRadius: 420, glowOpacity: 0.2))
        .environment(\.colorScheme, .dark)
        .foregroundStyle(CardTheme.primary)
        .tint(.white)
    }

    private var header: some View {
        let state = store.states[featured.id]
        return HStack(alignment: .center, spacing: 12) {
            Image(systemName: GaugeStyle.glyph)
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(GaugeStyle.brand)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                CenterSwitcher(featuredID: $featuredID)
                HStack(spacing: 6) {
                    StatusDot(color: CenterHealth(state).color, size: 7)
                    Text("\(featured.location) · \(CenterLine.text(state))")
                        .font(.system(size: 12))
                        .foregroundStyle(CardTheme.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            if let error = state?.error, !store.isRefreshing {
                Image(systemName: "wifi.exclamationmark")
                    .foregroundStyle(.orange)
                    .help("Last refresh failed: \(error)")
            }
            if store.isRefreshing {
                ProgressView().controlSize(.small)
            } else {
                Button { Task { await store.refresh() } } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(CardTheme.secondary)
                }
                .buttonStyle(.borderless)
                .help(store.lastRefresh.map { "Updated \(Fmt.relative($0))" } ?? "Refresh")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private var footer: some View {
        HStack(spacing: 14) {
            Button { showSettings() } label: {
                Image(systemName: "gearshape").font(.system(size: 14, weight: .medium))
                    .overlay(alignment: .topTrailing) {
                        // An update is waiting.
                        if updater.availableVersion != nil {
                            Circle().fill(GaugeStyle.brand).frame(width: 7, height: 7)
                                .overlay(Circle().strokeBorder(CardTheme.surfaceBottom, lineWidth: 1.5))
                                .offset(x: 3, y: -2)
                        }
                    }
            }
            .keyboardShortcut(",")
            .help("Settings")
            .accessibilityLabel("Settings")
            Button {
                dismiss()
                BugReport.open(store: store, featuredID: featuredID)
            } label: {
                Image(systemName: "ladybug").font(.system(size: 13, weight: .medium))
            }
            .help("Report a bug")
            .accessibilityLabel("Report a bug")
            Button("Details") { showDetail(featured.id) }
                .keyboardShortcut("d")
            Button("Report") { openURL(featured.reportURL) }
                .help("Open \(featured.reportURL.host() ?? "the report")")
            Spacer()
            if let last = store.lastRefresh {
                Text(Fmt.relative(last))
                    .font(.system(size: 10))
                    .foregroundStyle(CardTheme.tertiary)
            }
            Button("Quit") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(CardTheme.secondary)
        .buttonStyle(.borderless)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // Both close the dropdown first, so it doesn't sit on top of the window being opened.
    private func showDetail(_ id: String) {
        store.selectedCenterID = id
        dismiss()
        NSApp.activate(ignoringOtherApps: true)
        openWindow(id: DetailView.windowID)
    }

    private func showSettings() {
        dismiss()
        NSApp.activate(ignoringOtherApps: true)
        openSettings()
    }
}

/// The featured center's name as a menu of every center, with each one's % open.
struct CenterSwitcher: View {
    @Environment(ConditionsStore.self) private var store
    @Binding var featuredID: String

    var body: some View {
        let featured = store.centerOrFirst(id: featuredID)
        Menu {
            ForEach(store.centers) { center in
                Toggle(isOn: Binding(get: { center.id == featuredID }, set: { if $0 { featuredID = center.id } })) {
                    if center.isCustom {
                        Label(label(center), systemImage: CustomSourceBadge.symbol)
                    } else {
                        Text(label(center))
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(featured.name)
                    .font(.system(size: 17, weight: .semibold))
                    .lineLimit(1)
                if featured.isCustom { CustomSourceBadge(size: 10) }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(CardTheme.secondary)
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .fixedSize()
        .help("Choose the center shown in the menubar")
    }

    private func label(_ center: Center) -> String {
        guard let c = store.conditions(for: center.id) else { return center.name }
        return "\(center.name)  ·  \(Fmt.percent(c.percentOpen)) open  ·  \(Fmt.inches(c.snow24hIn))"
    }
}

/// Open terrain hero and condition tiles for the featured center. (The groomer's report is in Details.)
private struct FeaturedSection: View {
    let center: Center
    let state: CenterState?
    let attribution: WeatherKitSource.Attribution?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                CardLabel("Conditions")
                Spacer()
                if let c = state?.conditions {
                    Text(Fmt.freshness(c))
                        .font(.system(size: 11))
                        .foregroundStyle(CardTheme.tertiary)
                        .lineLimit(1)
                }
            }
            if let c = state?.conditions {
                if let alerts = c.weather?.alerts, !alerts.isEmpty { AlertBanner(alerts: alerts) }
                OpenTerrainHero(conditions: c, change: state?.change)
                ConditionTiles(conditions: c)
                if let weather = c.weather, !weather.daily.isEmpty {
                    ForecastStrip(days: Array(weather.daily.prefix(3)), compact: true)
                    if weather.isWeatherKit, let attribution {
                        WeatherAttributionView(attribution: attribution, height: 10)
                    }
                }
            } else if let error = state?.error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(CardTheme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardPanel(cornerRadius: 12, padding: 12)
            } else {
                Text("Loading conditions…").font(.system(size: 12)).foregroundStyle(CardTheme.secondary)
            }
        }
    }
}

/// Every center at a glance. Click one to feature it (and show it in the menubar).
private struct AllCentersSection: View {
    @Environment(ConditionsStore.self) private var store
    @Binding var featuredID: String
    let showDetail: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardLabel("All centers")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(sortedCenters.enumerated()), id: \.element.id) { index, center in
                    if index > 0 { CardHairline().padding(.horizontal, 8) }
                    CenterRow(center: center, state: store.states[center.id], isFeatured: center.id == featuredID,
                              feature: { withAnimation(.easeOut(duration: 0.15)) { featuredID = center.id } },
                              showDetail: { showDetail(center.id) })
                }
            }
            .cardPanel(cornerRadius: 14, padding: 4)
        }
    }

    /// Most km open first, then alphabetical. Centers without lengths (Frisco) or data count as 0 km.
    private var sortedCenters: [Center] {
        store.centers.sorted { a, b in
            let kmA = store.conditions(for: a.id)?.kmOpen ?? 0
            let kmB = store.conditions(for: b.id)?.kmOpen ?? 0
            if abs(kmA - kmB) > 0.001 { return kmA > kmB }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
}

private struct CenterRow: View {
    let center: Center
    let state: CenterState?
    let isFeatured: Bool
    let feature: () -> Void
    let showDetail: () -> Void
    @State private var hovering = false

    var body: some View {
        let c = state?.conditions
        let fraction = c?.percentOpen
        VStack(alignment: .leading, spacing: 7) {
        HStack(spacing: 10) {
            StatusDot(color: CenterHealth(state).color, size: 7)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(center.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    if center.isCustom { CustomSourceBadge(size: 8.5) }
                    AlertIcon(alerts: c?.weather?.alerts ?? [])
                    if isFeatured {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(GaugeStyle.brand)
                            .help("Shown in the menubar")
                    }
                }
                HStack(spacing: 4) {
                    Text(CenterLine.text(state))
                    if let c {
                        Text("·")
                        Text("\(Image(systemName: "snowflake")) \(Fmt.inches(c.snow24hIn))")
                            .help("Snow: \(Fmt.snowSource(c))")
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(CardTheme.label)
                .lineLimit(1)
            }
            Spacer(minLength: 8)
            CardBar(fraction: fraction ?? 0, color: GaugeStyle.open(fraction), height: 4)
                .frame(width: 40)
                .help(c.flatMap { c in c.kmOpen.map { "\(Fmt.km($0)) of \(Fmt.km(c.kmTotal)) open" } } ?? "")
            VStack(alignment: .trailing, spacing: 3) {
                HStack(spacing: 4) {
                    if let change = state?.change { OpenChangeBadge(change: change) }
                    Text(Fmt.percent(fraction))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                }
                Text(openAmount(c))
                    .font(.system(size: 10.5))
                    .monospacedDigit()
                    .foregroundStyle(CardTheme.label)
                    .lineLimit(1)
            }
            .fixedSize()
            .frame(minWidth: 40, alignment: .trailing)
        }
            if let weather = c?.weather, weather.current != nil || !weather.daily.isEmpty {
                // Lined up under the name, past the status dot.
                MiniForecast(weather: weather).padding(.leading, 17)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(hovering ? Color.white.opacity(0.08) : isFeatured ? Color.white.opacity(0.05) : .clear,
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: showDetail)
        .contextMenu {
            Button("Show Details", action: showDetail)
            Button("Show in Menubar", action: feature).disabled(isFeatured)
            Link("Open Report", destination: center.reportURL)
        }
        .help("Show \(center.name) details")
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: "Show Details", showDetail)
    }

    /// Open length under the %: "1.9 km", "0 km", or for centers that don't publish lengths, "0/18 trails".
    private func openAmount(_ c: CenterConditions?) -> String {
        guard let c else { return "" }
        if let km = c.kmOpen { return km < 0.05 ? "0 km" : Fmt.km(km) }
        return "\(c.openSkiTrailCount)/\(c.skiTrails.count) trails"
    }
}

/// Shown at the top of the dropdown when the daily check found a newer version.
private struct UpdateBanner: View {
    let version: String
    let install: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 16))
                .foregroundStyle(GaugeStyle.brand)
            VStack(alignment: .leading, spacing: 1) {
                Text("Update available").font(.system(size: 12.5, weight: .semibold))
                Text("Nordic Conditions \(version) is ready to install.")
                    .font(.system(size: 10.5)).foregroundStyle(CardTheme.secondary)
            }
            Spacer(minLength: 6)
            Button(action: install) {
                Text("Install")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(red: 0.02, green: 0.07, blue: 0.12))
                    .padding(.horizontal, 12)
                    .frame(height: 24)
                    .background(Capsule().fill(GaugeStyle.brand))
            }
            .buttonStyle(.plain)
            .help("See what's new and install")
        }
        .padding(10)
        .background(GaugeStyle.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(GaugeStyle.brand.opacity(0.35)))
    }
}
