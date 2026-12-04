import NordicCore
import SwiftUI

/// Full conditions for every center, in the same dark card style as the dropdown.
struct DetailView: View {
    static let windowID = "detail"
    @Environment(ConditionsStore.self) private var store

    var body: some View {
        HStack(spacing: 0) {
            Sidebar()
                .frame(width: 272)
            Rectangle().fill(CardTheme.hairline).frame(width: 1)
            if let id = store.selectedCenterID, let center = store.center(id: id) {
                CenterDetail(center: center, state: store.states[id])
                    .id(id)
            } else {
                Text("Pick a center").foregroundStyle(CardTheme.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(CardBackground(accent: GaugeStyle.brand, glowRadius: 700, glowOpacity: 0.18))
        .environment(\.colorScheme, .dark)
        .foregroundStyle(CardTheme.primary)
        .tint(.white)
    }
}

private struct Sidebar: View {
    @Environment(ConditionsStore.self) private var store
    @AppStorage(Prefs.menubarCenter) private var menubarID = Centers.defaultFeaturedID

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: GaugeStyle.glyph)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(GaugeStyle.brand)
                Text("Nordic Conditions").font(.system(size: 14, weight: .semibold))
            }
            .padding(.horizontal, 18)
            .padding(.top, 44) // clear of the traffic lights
            .padding(.bottom, 16)

            CardLabel("Centers", size: 9).padding(.horizontal, 18).padding(.bottom, 6)
            // Scrolls once the list outgrows the window.
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(store.centers) { center in
                        SidebarRow(center: center, state: store.states[center.id],
                                   selected: center.id == store.selectedCenterID, pinned: center.id == menubarID)
                            .onTapGesture { store.selectedCenterID = center.id }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            }
            .scrollIndicators(.never)

            CardHairline()
            HStack(spacing: 8) {
                if store.isRefreshing {
                    ProgressView().controlSize(.small)
                    Text("Refreshing…")
                } else {
                    Button { Task { await store.refresh() } } label: {
                        Image(systemName: "arrow.clockwise").font(.system(size: 12, weight: .medium))
                    }
                    .buttonStyle(.borderless)
                    .keyboardShortcut("r")
                    .help("Refresh all centers")
                    Text("Updated \(Fmt.relative(store.lastRefresh))")
                }
                Spacer()
            }
            .font(.system(size: 11))
            .foregroundStyle(CardTheme.tertiary)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .background(Color.black.opacity(0.18))
    }
}

private struct SidebarRow: View {
    let center: Center
    let state: CenterState?
    let selected: Bool
    let pinned: Bool
    @State private var hovering = false

    var body: some View {
        let fraction = state?.conditions?.percentOpen
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                StatusDot(color: CenterHealth(state).color, size: 6)
                Text(center.name).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                if center.isCustom { CustomSourceBadge(size: 8.5) }
                AlertIcon(alerts: state?.conditions?.weather?.alerts ?? [])
                if pinned {
                    Image(systemName: "pin.fill").font(.system(size: 8, weight: .bold)).foregroundStyle(GaugeStyle.brand)
                        .help("Shown in the menubar")
                }
                Spacer(minLength: 4)
                if let change = state?.change { OpenChangeBadge(change: change) }
                Text(Fmt.percent(fraction))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(selected ? CardTheme.primary : CardTheme.secondary)
            }
            CardBar(fraction: fraction ?? 0, color: GaugeStyle.open(fraction), height: 3)
            Text(CenterLine.text(state))
                .font(.system(size: 10.5))
                .foregroundStyle(CardTheme.label)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(selected ? Color.white.opacity(0.1) : hovering ? Color.white.opacity(0.04) : .clear,
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            if selected { RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(CardTheme.panelStroke) }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}

private struct CenterDetail: View {
    let center: Center
    let state: CenterState?
    @Environment(ConditionsStore.self) private var store
    @AppStorage(Prefs.menubarCenter) private var menubarID = Centers.defaultFeaturedID
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                if let alerts = state?.conditions?.weather?.alerts, !alerts.isEmpty {
                    AlertBanner(alerts: alerts)
                }
                if let error = state?.error {
                    banner(state?.conditions == nil ? error : "Last refresh failed: \(error) Showing earlier data.")
                }
                if let c = state?.conditions {
                    HStack(alignment: .top, spacing: 12) {
                        OpenTerrainHero(conditions: c, change: state?.change, size: 44, fillsHeight: c.summary != nil)
                            .frame(maxWidth: .infinity)
                        if let summary = c.summary {
                            ReportPanel(text: summary, date: c.summaryDate)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    ConditionTiles(conditions: c)
                    if let weather = c.weather, !weather.daily.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                CardLabel("Forecast", size: 9)
                                Spacer()
                                if weather.isWeatherKit, let attribution = store.weatherAttribution {
                                    WeatherAttributionView(attribution: attribution)
                                } else {
                                    Text(weather.source).font(.system(size: 10)).foregroundStyle(CardTheme.tertiary)
                                }
                            }
                            ForecastStrip(days: Array(weather.daily.prefix(5)))
                        }
                    }
                    TrailPanel(title: "Ski trails", trails: c.trails.filter { $0.kind == .ski && $0.countsTowardTotals })
                    TrailPanel(title: "Snowshoe trails", trails: c.snowshoeTrails)
                    TrailPanel(title: "Not counted toward % open", trails: c.trails.filter { !$0.countsTowardTotals },
                               startCollapsed: true)
                    footnote(c)
                } else if state?.error == nil {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(40)
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 36)
            .padding(.bottom, 28)
            .frame(maxWidth: 920, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.automatic)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(center.name).font(.system(size: 26, weight: .semibold))
                    if center.isCustom { CustomSourceBadge(size: 13) }
                }
                HStack(spacing: 6) {
                    StatusDot(color: CenterHealth(state).color, size: 7)
                    Text("\(center.location) · \(CenterLine.text(state))")
                        .font(.system(size: 12.5))
                        .foregroundStyle(CardTheme.secondary)
                }
            }
            Spacer()
            HStack(spacing: 8) {
                pill(center.id == menubarID ? "In menubar" : "Show in menubar",
                     symbol: center.id == menubarID ? "pin.fill" : "pin",
                     active: center.id == menubarID) { menubarID = center.id }
                pill("Open report", symbol: "arrow.up.right") { openURL(center.reportURL) }
            }
        }
    }

    private func pill(_ title: String, symbol: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 10, weight: .semibold))
                Text(title).font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundStyle(active ? GaugeStyle.brand : CardTheme.emphasis)
            .padding(.horizontal, 11).padding(.vertical, 6)
            .background(active ? GaugeStyle.brand.opacity(0.14) : CardTheme.panelFill, in: Capsule())
            .overlay(Capsule().strokeBorder(active ? GaugeStyle.brand.opacity(0.3) : CardTheme.panelStroke))
        }
        .buttonStyle(.plain)
        .disabled(active)
    }

    private func banner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(.orange)
            Text(text).font(.system(size: 12)).foregroundStyle(CardTheme.emphasis)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.orange.opacity(0.25)))
    }

    private func footnote(_ c: CenterConditions) -> some View {
        var parts = ["Trails fetched \(Fmt.relative(c.fetchedAt)) from \(center.reportURL.host() ?? "").",
                     "Snow: \(Fmt.snowSource(c))."]
        if let w = c.weather { parts.append("Weather from \(w.source), updated \(Fmt.relative(w.fetchedAt)).") }
        if let e = c.weatherError {
            parts.append(c.weather == nil ? "Weather unavailable: \(e)" : "Last weather update failed: \(e)")
        }
        return Text(parts.joined(separator: " "))
            .font(.system(size: 10))
            .foregroundStyle(CardTheme.tertiary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// One panel of trails: open ones first; closed ones fold away when there are many.
private struct TrailPanel: View {
    let title: String
    let trails: [Trail]
    var startCollapsed = false
    @State private var showClosed: Bool?

    var body: some View {
        if !trails.isEmpty {
            let open = sorted(trails.filter { $0.status != .closed })
            let closed = sorted(trails.filter { $0.status == .closed })
            // Fold closed trails away when there's something open to look at.
            let expanded = showClosed ?? (!startCollapsed && (open.isEmpty || closed.count <= 6))
            let showGroomed = trails.contains { $0.lastGroomed != nil }
            let showLength = trails.contains { $0.distanceKm != nil }

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    CardLabel(title)
                    Spacer()
                    Text("\(open.count) of \(trails.count) open")
                        .font(.system(size: 11))
                        .foregroundStyle(CardTheme.tertiary)
                }
                VStack(alignment: .leading, spacing: 0) {
                    let visible = expanded ? open + closed : open
                    ForEach(Array(visible.enumerated()), id: \.element.id) { index, trail in
                        if index > 0 { CardHairline().padding(.leading, 34) }
                        TrailRow(trail: trail, showGroomed: showGroomed, showLength: showLength)
                    }
                    if !closed.isEmpty && !(open.isEmpty && expanded) {
                        if !visible.isEmpty { CardHairline() }
                        Button {
                            withAnimation(.easeOut(duration: 0.15)) { showClosed = !expanded }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 9, weight: .bold))
                                Text(expanded ? "Hide closed trails" : "\(closed.count) closed trail\(closed.count == 1 ? "" : "s")")
                                Spacer()
                            }
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(CardTheme.secondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .cardPanel(cornerRadius: 14, padding: 4)
            }
        }
    }

    private func sorted(_ trails: [Trail]) -> [Trail] {
        trails.sorted { a, b in
            if a.status != b.status { return rank(a.status) < rank(b.status) }
            if a.lastGroomed != b.lastGroomed { return (a.lastGroomed ?? .distantPast) > (b.lastGroomed ?? .distantPast) }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    private func rank(_ status: TrailStatus) -> Int {
        switch status {
        case .open: 0
        case .partial: 1
        case .unknown: 2
        case .closed: 3
        }
    }
}

private struct TrailRow: View {
    let trail: Trail
    let showGroomed: Bool
    let showLength: Bool
    @State private var hovering = false

    var body: some View {
        let closed = trail.status == .closed
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            DifficultyBadge(difficulty: trail.difficulty)
                .frame(width: 14)
            VStack(alignment: .leading, spacing: 3) {
                Text(trail.name)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(closed ? CardTheme.secondary : CardTheme.primary)
                if let note = trail.note {
                    Text(note)
                        .font(.system(size: 11))
                        .foregroundStyle(CardTheme.label)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .help(note)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if showLength {
                Text(trail.distanceKm.map { String(format: "%.1f km", $0) } ?? "–")
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(CardTheme.secondary)
                    .frame(width: 56, alignment: .trailing)
            }
            if showGroomed {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(trail.lastGroomed.map { "Groomed \(Fmt.when($0))" } ?? "Not groomed")
                        .foregroundStyle(groomedToday ? CardTheme.emphasis : CardTheme.tertiary)
                    if let set = trail.lastTrackset, Calendar.current.isDateInToday(set) {
                        Text("Trackset \(Fmt.when(set))").foregroundStyle(CardTheme.tertiary)
                    }
                }
                .font(.system(size: 11))
                .monospacedDigit()
                .frame(width: 150, alignment: .trailing)
            }
            StatusChip(status: trail.status)
                .frame(width: 66, alignment: .trailing)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(hovering ? Color.white.opacity(0.04) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onHover { hovering = $0 }
    }

    private var groomedToday: Bool { trail.lastGroomed.map(Calendar.current.isDateInToday) ?? false }
}
