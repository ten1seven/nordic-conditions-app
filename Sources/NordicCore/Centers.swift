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
    /// What a new install follows until the user picks their own: well-known centers spread across North
    /// America. The first is the default menubar center. The app opens Add Centers on first launch.
    public static let starter: [Center] = [
        area("US-WA-MethowTrails", "Methow Trails", "Winthrop", "US", "WA", "Methow-Trails", 48.4776041, -120.2587884),
        area("US-CA-RoyalGorge", "Royal Gorge", "Soda Springs", "US", "CA", "Royal-Gorge", 39.3135354, -120.3887014),
        area("US-UT-SoldierHollow", "Soldier Hollow", "Midway", "US", "UT", "Soldier-Hollow", 40.4809351, -111.5032569),
        area("US-CO-CrestedButte", "Crested Butte Nordic", "Crested Butte", "US", "CO", "Crested-Butte", 38.866502, -106.9828493),
        area("US-WI-Birkie", "American Birkebeiner Trail", "Cable", "US", "WI", "American-Birkebeiner", 46.194212, -91.277665),
        area("US-NH-Jackson", "Jackson Ski Touring Foundation", "Jackson", "US", "NH", "Jackson-Ski-Touring-Foundation", 44.1485304, -71.1759342),
        area("US-NY-MtVanHoevenberg", "Mt Van Hoevenberg", "Lake Placid", "US", "NY", "Mt-Van-Hoevenberg", 44.219414, -73.923158),
        area("AB-CanmoreNordicCentre", "Canmore Nordic Centre", "Canmore", "CA", "AB", "Canmore-Nordic-Centre", 51.0903, -115.3877566),
    ]

    public static var defaultFeaturedID: String { starter[0].id }

    /// The built-in list before 1.1, and still the home of the custom-source centers. Installs that
    /// never edited their list get it saved on upgrade, so their centers don't change.
    public static let colorado: [Center] = [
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

    /// Every built-in center, for lookups and `nordic-check`.
    public static var all: [Center] { colorado + starter }

    public static func center(id: String) -> Center? { all.first { $0.id == id } }

    /// Centers with their own scrapers. Always offered in the picker alongside Nordic Pulse's areas.
    public static var custom: [Center] {
        colorado.filter(\.isCustom).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// A Nordic Pulse area, built the same way as one picked in Settings (its id is the club id).
    private static func area(_ clubID: String, _ name: String, _ city: String, _ country: String, _ region: String,
                             _ permalink: String, _ lat: Double, _ lon: Double) -> Center {
        Center(area: NordicPulseDirectory.Area(clubID: clubID, name: name, city: city, countryID: country,
                                               regionID: region, permalink: permalink, coordinate: Coordinate(lat, lon)))
    }
}
