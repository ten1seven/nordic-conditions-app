import Foundation

public enum DataSource: Sendable, Hashable, Codable {
    /// A Nordic Pulse grooming page. `clubID` is Nordic Pulse's id for the area.
    case nordicPulse(clubID: String)
    case breckenridgeNordic
    case friscoNordic
}

public struct Center: Identifiable, Sendable, Hashable, Codable {
    public var id: String
    public var name: String
    public var shortName: String
    public var location: String
    /// The page the data comes from; also what "Open report" opens.
    public var reportURL: URL
    public var source: DataSource
    /// Used for weather. Nordic Pulse pages supply their own; this is the fallback.
    public var coordinate: Coordinate

    public init(id: String, name: String, shortName: String, location: String, reportURL: URL,
                source: DataSource, coordinate: Coordinate) {
        self.id = id
        self.name = name
        self.shortName = shortName
        self.location = location
        self.reportURL = reportURL
        self.source = source
        self.coordinate = coordinate
    }

    /// Read from the center's own website by a scraper written for it, rather than from Nordic Pulse.
    public var isCustom: Bool {
        if case .nordicPulse = source { return false }
        return true
    }

    public var nordicPulseClubID: String? {
        if case .nordicPulse(let clubID) = source { return clubID }
        return nil
    }
}

public enum Centers {
    /// The starting list, before the user picks their own in Settings.
    public static let all: [Center] = [
        Center(
            id: "eldora", name: "Eldora Nordic Center", shortName: "Eldora",
            location: "Nederland, CO",
            reportURL: URL(string: "https://nordic-pulse.com/ski-areas/US/CO/Eldora-Nordic-Center")!,
            source: .nordicPulse(clubID: "US-CO-Eldora"),
            coordinate: Coordinate(39.9361, -105.5794)
        ),
        Center(
            id: "frisco", name: "Frisco Nordic Center", shortName: "Frisco",
            location: "Frisco, CO",
            reportURL: URL(string: "https://www.townoffrisco.com/things-to-do/frisco-nordic-center/trail-conditions/")!,
            source: .friscoNordic,
            coordinate: Coordinate(39.5745, -106.0833)
        ),
        Center(
            id: "breckenridge", name: "Breckenridge Nordic Center", shortName: "Breck",
            location: "Breckenridge, CO",
            reportURL: URL(string: "https://www.breckenridgenordic.com/trail-reports-in-breckenridge/")!,
            source: .breckenridgeNordic,
            coordinate: Coordinate(39.4878, -106.0665)
        ),
        Center(
            id: "snow-mountain-ranch", name: "Snow Mountain Ranch", shortName: "SMR",
            location: "Granby, CO",
            reportURL: URL(string: "https://nordic-pulse.com/ski-areas/US/CO/Snow-Mountain-Ranch-Nordic")!,
            source: .nordicPulse(clubID: "US-CO-SnowMountainRanch"),
            coordinate: Coordinate(39.9830, -105.9300)
        ),
        Center(
            id: "devils-thumb", name: "Devil's Thumb Ranch", shortName: "DTR",
            location: "Tabernash, CO",
            reportURL: URL(string: "https://nordic-pulse.com/ski-areas/US/CO/Devils-Thumb-Ranch")!,
            source: .nordicPulse(clubID: "US-CO-DevilsThumb"),
            coordinate: Coordinate(39.9700, -105.8000)
        ),
        Center(
            id: "tennessee-pass", name: "Tennessee Pass Nordic Center", shortName: "Tenn Pass",
            location: "Leadville, CO",
            reportURL: URL(string: "https://nordic-pulse.com/ski-areas/US/CO/Tennessee-Pass-Nordic-Center")!,
            source: .nordicPulse(clubID: "US-CO-TennesseePassNordicCenter"),
            coordinate: Coordinate(39.3606, -106.3030)
        ),
        Center(
            id: "boulder-nordic", name: "Boulder Nordic Club", shortName: "Boulder",
            location: "Boulder, CO",
            reportURL: URL(string: "https://nordic-pulse.com/ski-areas/US/CO/Boulder-Nordic-Club")!,
            source: .nordicPulse(clubID: "US-CO-Boulder"),
            coordinate: Coordinate(40.0287, -105.2875)
        ),
        Center(
            id: "mineral-belt", name: "Mineral Belt Trail", shortName: "Mineral Belt",
            location: "Leadville, CO",
            reportURL: URL(string: "https://nordic-pulse.com/ski-areas/US/CO/Leadville-Town-Trails")!,
            source: .nordicPulse(clubID: "US-CO-MineralBelt"),
            coordinate: Coordinate(39.2392, -106.3039)
        ),
    ]

    public static func center(id: String) -> Center? { all.first { $0.id == id } }

    /// Centers with their own scrapers. Always offered in the picker alongside Nordic Pulse's areas.
    public static var custom: [Center] {
        all.filter(\.isCustom).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
