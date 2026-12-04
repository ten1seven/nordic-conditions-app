import NordicCore
import SwiftUI

/// Choose centers to follow: any area Nordic Pulse lists, plus the centers with custom scrapers.
struct CenterPicker: View {
    @Environment(ConditionsStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Add Centers").font(.headline)
                Spacer()
                if let directory = store.directory {
                    Text("\(directory.areas.count) Nordic Pulse areas")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding([.horizontal, .top], 16)
            .padding(.bottom, 10)
            TextField("Search by name, town or region", text: $query)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
            Divider()
            list
            Divider()
            HStack {
                Text("\(store.centers.count) followed").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 480, height: 560)
        .task { await store.loadDirectory() }
    }

    @ViewBuilder private var list: some View {
        List {
            let custom = Centers.custom.filter { matches(name: $0.name, place: $0.location) }
            if !custom.isEmpty {
                Section {
                    ForEach(custom) { row($0, detail: $0.location, isCustom: true) }
                } header: {
                    Label("Custom sources", systemImage: CustomSourceBadge.symbol)
                } footer: {
                    Text("Read from each center's own website by a scraper written for it.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            if let directory = store.directory {
                ForEach(sections(directory), id: \.title) { section in
                    Section(section.title) {
                        ForEach(section.areas) { area in
                            row(Center(area: area), detail: area.city, isCustom: false)
                        }
                    }
                }
            } else if store.isLoadingDirectory {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Loading Nordic Pulse's list of areas…").foregroundStyle(.secondary)
                }
            } else if let error = store.directoryError {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Couldn't load Nordic Pulse's list of areas: \(error)").foregroundStyle(.secondary)
                    Button("Try Again") { Task { await store.loadDirectory(force: true) } }
                }
            }
        }
        .listStyle(.inset)
    }

    private func row(_ center: Center, detail: String, isCustom: Bool) -> some View {
        let following = store.isFollowing(center)
        let isLast = following && store.centers.count == 1
        return Toggle(isOn: Binding(
            get: { following },
            set: { $0 ? store.follow(center) : store.unfollow(center) }
        )) {
            HStack(spacing: 5) {
                Text(center.name)
                if isCustom { CustomSourceBadge(size: 10, style: AnyShapeStyle(.secondary)) }
                if !detail.isEmpty {
                    Text(detail).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
        }
        .toggleStyle(.checkbox)
        .disabled(isLast)
        .help(isLast ? "Keep at least one center" : "")
    }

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
