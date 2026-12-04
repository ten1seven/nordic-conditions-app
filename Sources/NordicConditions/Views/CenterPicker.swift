import NordicCore
import SwiftUI

/// Choose centers to follow: any area Nordic Pulse lists, plus the centers with custom scrapers.
/// Styled like the dropdown and details window: dark surface, glacier-blue accents, card rows.
struct CenterPicker: View {
    @Environment(ConditionsStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @FocusState private var searchFocused: Bool
    /// Opened on its own on a new install, rather than as a sheet from Settings.
    var isWelcome = false
    /// Closes the window when the picker isn't a sheet.
    var onDone: (() -> Void)? = nil

    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            header
            searchField
                .padding(.horizontal, 20)
                .padding(.bottom, 14)
            if !isSearching { following }
            Rectangle().fill(CardTheme.hairline).frame(height: 1)
            results
            Rectangle().fill(CardTheme.hairline).frame(height: 1)
            footer
        }
        .frame(width: 520, height: 640)
        .background(CardBackground(accent: GaugeStyle.brand, glowRadius: 420, glowOpacity: 0.18))
        .environment(\.colorScheme, .dark)
        .task { await store.loadDirectory() }
        .onAppear { searchFocused = true }
    }

    // MARK: - Header and search

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: GaugeStyle.glyph)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(LinearGradient(colors: [GaugeStyle.brand, GaugeStyle.brand.opacity(0.55)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                )
            VStack(alignment: .leading, spacing: 3) {
                Text(isWelcome ? "Pick your home trails" : "Add Centers")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(CardTheme.primary)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(CardTheme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 16)
    }

    private var subtitle: String {
        let count = store.directory.map { "\($0.areas.count) areas on Nordic Pulse" } ?? "Every area on Nordic Pulse"
        return isWelcome
            ? "We started you with a few well-known centers. Add the ones you ski and remove the rest. You can change them any time in Settings."
            : "\(count), plus centers with their own custom sources."
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(CardTheme.tertiary)
            TextField("", text: $query, prompt: Text("Search by name, town, state or province").foregroundStyle(CardTheme.tertiary))
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(CardTheme.primary)
                .focused($searchFocused)
            if isSearching {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(CardTheme.tertiary)
                }
                .buttonStyle(.plain)
                .help("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 34)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.07)))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(searchFocused ? GaugeStyle.brand.opacity(0.7) : CardTheme.panelStroke, lineWidth: 1)
        )
    }

    // MARK: - Following chips

    private var following: some View {
        VStack(alignment: .leading, spacing: 8) {
            CardLabel("Following")
            FlowLayout(spacing: 6) {
                ForEach(store.centers) { center in
                    FollowChip(center: center, canRemove: store.centers.count > 1) { store.unfollow(center) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.bottom, 14)
    }

    // MARK: - Results

    private var results: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18, pinnedViews: []) {
                let custom = Centers.custom.filter { matches(name: $0.name, place: $0.location) }
                if !custom.isEmpty {
                    group(title: "Custom sources", symbol: CustomSourceBadge.symbol,
                          note: "Read from each center's own website by a scraper written for it.") {
                        ForEach(custom) { row($0, detail: $0.location) }
                    }
                }

                if let directory = store.directory {
                    let sections = sections(directory)
                    ForEach(sections, id: \.title) { section in
                        group(title: section.title, count: section.areas.count) {
                            ForEach(section.areas) { area in row(Center(area: area), detail: area.city) }
                        }
                    }
                    if sections.isEmpty && custom.isEmpty {
                        placeholder(symbol: "magnifyingglass", text: "No centers match “\(query)”.")
                    }
                } else if let error = store.directoryError {
                    VStack(spacing: 10) {
                        placeholder(symbol: "wifi.exclamationmark", text: "Couldn't load Nordic Pulse's list of areas: \(error)")
                        Button("Try Again") { Task { await store.loadDirectory(force: true) } }
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Loading Nordic Pulse's list of areas…")
                            .font(.system(size: 12)).foregroundStyle(CardTheme.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 30)
                }
            }
            .padding(20)
        }
        .scrollIndicators(.automatic)
    }

    /// A titled card of rows, like the dropdown's "All centers" panel.
    private func group<Content: View>(title: String, symbol: String? = nil, count: Int? = nil, note: String? = nil,
                                      @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 9, weight: .bold)).foregroundStyle(CardTheme.label)
                }
                CardLabel(title)
                if let count {
                    Text("\(count)").font(.system(size: 10, weight: .semibold)).foregroundStyle(CardTheme.tertiary)
                }
            }
            VStack(spacing: 0) { content() }
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(CardTheme.panelFill))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(CardTheme.panelStroke))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            if let note {
                Text(note).font(.system(size: 11)).foregroundStyle(CardTheme.tertiary)
            }
        }
    }

    private func row(_ center: Center, detail: String) -> some View {
        let following = store.isFollowing(center)
        let isLast = following && store.centers.count == 1
        return PickerRow(center: center, detail: detail, isFollowing: following, isLocked: isLast) {
            following ? store.unfollow(center) : store.follow(center)
        }
    }

    private func placeholder(symbol: String, text: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 22, weight: .light)).foregroundStyle(CardTheme.tertiary)
            Text(text).font(.system(size: 12)).foregroundStyle(CardTheme.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
    }

    // MARK: - Footer

    private var footer: some View {
        HStack {
            Text(store.centers.count == 1 ? "1 center followed" : "\(store.centers.count) centers followed")
                .font(.system(size: 12))
                .foregroundStyle(CardTheme.secondary)
            Spacer()
            Button { if let onDone { onDone() } else { dismiss() } } label: {
                Text("Done")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(red: 0.02, green: 0.07, blue: 0.12))
                    .padding(.horizontal, 18)
                    .frame(height: 30)
                    .background(Capsule().fill(GaugeStyle.brand))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    // MARK: - Data

    private struct RegionSection {
        var title: String
        var areas: [NordicPulseDirectory.Area]
    }

    /// One section per country and region. Regions you already follow a center in come first.
    private func sections(_ directory: NordicPulseDirectory) -> [RegionSection] {
        let followedRegions = Set(store.centers.compactMap(\.nordicPulseClubID)
            .compactMap { directory.area(clubID: $0) }
            .map { "\($0.countryID)-\($0.regionID)" })
        let filtered = directory.areas.filter {
            matches(name: $0.name, place: "\($0.city) \(directory.regionName(for: $0)) \(country($0.countryID))")
        }
        let grouped = Dictionary(grouping: filtered) { "\($0.countryID)-\($0.regionID)" }
        return grouped.map { key, areas in
            let first = areas[0]
            let title = "\(directory.regionName(for: first)), \(country(first.countryID))"
            let sorted = areas.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            return (followedRegions.contains(key), title, RegionSection(title: title, areas: sorted))
        }
        .sorted { a, b in a.0 != b.0 ? a.0 : a.1.localizedStandardCompare(b.1) == .orderedAscending }
        .map(\.2)
    }

    private func country(_ code: String) -> String {
        Locale.current.localizedString(forRegionCode: code) ?? code
    }

    private func matches(name: String, place: String) -> Bool {
        let terms = query.split(separator: " ").map(String.init)
        guard !terms.isEmpty else { return true }
        let haystack = "\(name) \(place)"
        return terms.allSatisfy { haystack.localizedStandardContains($0) }
    }
}

/// One center in the results: click anywhere on the row to follow or unfollow it.
private struct PickerRow: View {
    let center: Center
    let detail: String
    let isFollowing: Bool
    let isLocked: Bool
    let toggle: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(center.name)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(CardTheme.primary)
                        if center.isCustom { CustomSourceBadge(size: 9) }
                    }
                    if !detail.isEmpty {
                        Text(detail).font(.system(size: 11)).foregroundStyle(CardTheme.tertiary)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                Image(systemName: isFollowing ? "checkmark.circle.fill" : "plus.circle")
                    .font(.system(size: 17, weight: isFollowing ? .semibold : .regular))
                    .foregroundStyle(isFollowing ? GaugeStyle.brand : (hovering ? CardTheme.emphasis : CardTheme.tertiary))
                    .contentTransition(.symbolEffect(.replace))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(hovering && !isLocked ? Color.white.opacity(0.05) : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isLocked)
        .onHover { hovering = $0 }
        .help(isLocked ? "Keep at least one center" : (isFollowing ? "Stop following \(center.name)" : "Follow \(center.name)"))
        .accessibilityLabel(center.name)
        .accessibilityValue(isFollowing ? "Following" : "Not following")
        .overlay(alignment: .bottom) {
            Rectangle().fill(CardTheme.hairline).frame(height: 1).padding(.leading, 12)
        }
    }
}

/// A followed center as a removable chip.
private struct FollowChip: View {
    let center: Center
    let canRemove: Bool
    let remove: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 5) {
            Text(center.name)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(CardTheme.primary)
                .lineLimit(1)
            if canRemove {
                Button(action: remove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(hovering ? CardTheme.primary : CardTheme.secondary)
                        .frame(width: 14, height: 14)
                        .background(Circle().fill(Color.white.opacity(hovering ? 0.2 : 0.1)))
                }
                .buttonStyle(.plain)
                .onHover { hovering = $0 }
                .help("Stop following \(center.name)")
                .accessibilityLabel("Stop following \(center.name)")
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, canRemove ? 5 : 10)
        .frame(height: 26)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(GaugeStyle.brand.opacity(0.16))
                .strokeBorder(GaugeStyle.brand.opacity(0.35), lineWidth: 1)
        }
        .fixedSize()
    }
}

/// Lays children out left to right, wrapping onto new lines.
private struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0,
                      height: rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows = [Row()]
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            if !rows[rows.count - 1].indices.isEmpty, rows[rows.count - 1].width + spacing + size.width > width {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width += (row.indices.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
            rows[rows.count - 1] = row
        }
        return rows
    }
}
