import Foundation

/// Every ski area Nordic Pulse lists, for the center picker.
///
/// Nordic Pulse's home page embeds the whole directory (`/v3/ski-areas/static`) and its region
/// names (`/v3/regions`) in the same transfer-state block the area pages use.
public struct NordicPulseDirectory: Codable, Sendable, Equatable {
    public struct Area: Codable, Sendable, Hashable, Identifiable {
        public var clubID: String
        public var name: String
        public var city: String
        public var countryID: String
        public var regionID: String
        public var permalink: String
        public var coordinate: Coordinate?

        public var id: String { clubID }

        public var pageURL: URL {
            var url = URL(string: "https://nordic-pulse.com/ski-areas")!
            for part in [countryID, regionID, permalink] { url.append(path: part) }
            return url
        }
    }

    public var areas: [Area]
    /// Region id → display name, keyed "\(countryID)-\(regionID)" (region ids repeat across countries).
    public var regionNames: [String: String]
    public var fetchedAt: Date

    public init(areas: [Area], regionNames: [String: String], fetchedAt: Date = .now) {
        self.areas = areas
        self.regionNames = regionNames
        self.fetchedAt = fetchedAt
    }

    public static let homeURL = URL(string: "https://nordic-pulse.com/")!

    public func regionName(for area: Area) -> String {
        regionNames["\(area.countryID)-\(area.regionID)"] ?? area.regionID
    }

    public func area(clubID: String) -> Area? { areas.first { $0.clubID == clubID } }

    public static func fetch() async throws -> NordicPulseDirectory {
        try parse(html: try await Fetch.html(homeURL))
    }

    public static func parse(html: String) throws -> NordicPulseDirectory {
        guard let root = try NordicPulseParser.transferState(in: html) else {
            throw SourceError.missing("Nordic Pulse data")
        }
        let entries = root.values.compactMap { $0 as? [String: Any] }
        func body(_ path: String) -> [[String: Any]]? {
            entries.first { ($0["u"] as? String)?.contains(path) ?? false }?["b"] as? [[String: Any]]
        }
        guard let rawAreas = body("/ski-areas/static") else { throw SourceError.missing("the ski area directory") }

        var regionNames: [String: String] = [:]
        for region in body("/regions") ?? [] {
            guard let id = region["regionId"] as? String, let country = region["countryId"] as? String,
                  let name = NordicPulseParser.localized(region["name"]) else { continue }
            regionNames["\(country)-\(id)"] = name
        }

        let areas: [Area] = rawAreas.compactMap { a in
            // Skip areas Nordic Pulse doesn't show publicly.
            guard a["active"] as? Bool != false, a["hidden"] as? Bool != true, a["private"] as? Bool != true,
                  let clubID = a["clubId"] as? String, let country = a["countryId"] as? String,
                  let region = a["regionId"] as? String, let permalink = a["permalink"] as? String,
                  let name = NordicPulseParser.localized(a["name"]) else { return nil }
            var coordinate: Coordinate?
            if let c = a["coordinates"] as? [Any], c.count == 2,
               let lat = NordicPulseParser.number(c[0]), let lon = NordicPulseParser.number(c[1]) {
                coordinate = Coordinate(lat, lon)
            }
            return Area(clubID: clubID, name: name.trimmingCharacters(in: .whitespaces),
                        city: NordicPulseParser.localized(a["city"]) ?? "",
                        countryID: country, regionID: region, permalink: permalink, coordinate: coordinate)
        }
        guard !areas.isEmpty else { throw SourceError.missing("any ski areas in the directory") }
        return NordicPulseDirectory(areas: areas, regionNames: regionNames)
    }
}

extension Center {
    /// A center for a Nordic Pulse area picked from the directory. Its id is the club id.
    public init(area: NordicPulseDirectory.Area) {
        self.init(
            id: area.clubID,
            name: area.name,
            shortName: Center.shortName(for: area.name),
            location: area.city.isEmpty ? area.regionID : "\(area.city), \(area.regionID)",
            reportURL: area.pageURL,
            source: .nordicPulse(clubID: area.clubID),
            // Nordic Pulse pages carry coordinates too; this is just the fallback.
            coordinate: area.coordinate ?? Coordinate(0, 0)
        )
    }

    /// "Grand Lake Nordic Center" → "Grand Lake".
    static func shortName(for name: String) -> String {
        let suffixes = [" Nordic Center", " Nordic Centre", " Nordic Club", " Nordic Ski Club", " Ski Club",
                        " Nordic Trails", " Nordic", " Trails", " Ski Area"]
        for suffix in suffixes where name.count > suffix.count + 2 && name.hasSuffix(suffix) {
            return String(name.dropLast(suffix.count))
        }
        return name
    }
}
