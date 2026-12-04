import Foundation

public enum TrailStatus: String, Sendable, Hashable {
    case open, partial, closed, unknown

    public var label: String {
        switch self {
        case .open: "Open"
        case .partial: "Partial"
        case .closed: "Closed"
        case .unknown: "Unknown"
        }
    }

    /// How much of a trail's length counts as open terrain.
    var openWeight: Double {
        switch self {
        case .open: 1
        case .partial: 0.5
        case .closed, .unknown: 0
        }
    }
}

public enum TrailKind: String, Sendable, Hashable {
    case ski, snowshoe
}

public struct Trail: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var kind: TrailKind
    public var group: String?
    public var difficulty: String?
    public var status: TrailStatus
    public var distanceKm: Double?
    public var lastGroomed: Date?
    public var lastTrackset: Date?
    public var note: String?
    /// False for trails the center lists but doesn't maintain (e.g. backcountry),
    /// so they don't drag down the % open figure.
    public var countsTowardTotals: Bool

    public init(
        id: String, name: String, kind: TrailKind, group: String? = nil,
        difficulty: String? = nil, status: TrailStatus, distanceKm: Double? = nil,
        lastGroomed: Date? = nil, lastTrackset: Date? = nil, note: String? = nil,
        countsTowardTotals: Bool = true
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.group = group
        self.difficulty = difficulty
        self.status = status
        self.distanceKm = distanceKm
        self.lastGroomed = lastGroomed
        self.lastTrackset = lastTrackset
        self.note = note
        self.countsTowardTotals = countsTowardTotals
    }
}

public struct Coordinate: Sendable, Hashable, Codable {
    public var latitude: Double
    public var longitude: Double
    public init(_ latitude: Double, _ longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// Modeled weather for a center's coordinates.
public struct WeatherSummary: Sendable, Hashable {
    /// Snow from `pastWindowStart` until now: 24h, or less when the source
    /// doesn't reach back that far (NWS starts early today).
    public var snowPast24hIn: Double
    public var snowNext24hIn: Double
    public var temperatureF: Double?
    public var pastWindowStart: Date
    public var source: String
    /// Conditions right now, when the source has them.
    public var current: CurrentWeather?
    /// Today first. Empty when the source has no daily forecast.
    public var daily: [DayForecast]
    /// Active warnings, watches and advisories, most severe first.
    public var alerts: [WeatherAlertInfo] = []
    public var fetchedAt: Date

    public init(snowPast24hIn: Double, snowNext24hIn: Double, temperatureF: Double?, pastWindowStart: Date,
                source: String, current: CurrentWeather? = nil, daily: [DayForecast] = [], fetchedAt: Date = .now) {
        self.snowPast24hIn = snowPast24hIn
        self.snowNext24hIn = snowNext24hIn
        self.temperatureF = temperatureF
        self.pastWindowStart = pastWindowStart
        self.source = source
        self.current = current
        self.daily = daily
        self.fetchedAt = fetchedAt
    }

    /// True when the "past" figure covers less than ~23 hours.
    public var pastWindowIsPartial: Bool { Date.now.timeIntervalSince(pastWindowStart) < 23 * 3600 }
    public var isWeatherKit: Bool { source == WeatherKitSource.name }
}

public struct CurrentWeather: Sendable, Hashable {
    public var temperatureF: Double
    public var feelsLikeF: Double?
    /// "Light Snow"
    public var condition: String
    /// An SF Symbol name.
    public var symbol: String
    public var windMph: Double?
    public var gustMph: Double?
    public var asOf: Date

    public init(temperatureF: Double, feelsLikeF: Double? = nil, condition: String, symbol: String,
                windMph: Double? = nil, gustMph: Double? = nil, asOf: Date) {
        self.temperatureF = temperatureF
        self.feelsLikeF = feelsLikeF
        self.condition = condition
        self.symbol = symbol
        self.windMph = windMph
        self.gustMph = gustMph
        self.asOf = asOf
    }
}

/// A weather warning, watch or advisory, e.g. "Winter Storm Warning".
public struct WeatherAlertInfo: Sendable, Hashable, Identifiable {
    public enum Severity: Int, Sendable, Comparable {
        case unknown, minor, moderate, severe, extreme
        public static func < (a: Severity, b: Severity) -> Bool { a.rawValue < b.rawValue }
    }

    public var title: String
    public var severity: Severity
    /// Issuing agency, e.g. "National Weather Service".
    public var source: String
    public var region: String?
    public var detailsURL: URL?
    /// When it ends, when the source says.
    public var ends: Date?

    public var id: String { title + (region ?? "") }

    public init(title: String, severity: Severity, source: String, region: String? = nil, detailsURL: URL? = nil,
                ends: Date? = nil) {
        self.title = title
        self.severity = severity
        self.source = source
        self.region = region
        self.detailsURL = detailsURL
        self.ends = ends
    }

    /// Most severe first; one entry per title.
    public static func sorted(_ alerts: [WeatherAlertInfo]) -> [WeatherAlertInfo] {
        var seen = Set<String>()
        return alerts.sorted { $0.severity > $1.severity }.filter { seen.insert($0.title).inserted }
    }
}

public struct DayForecast: Sendable, Hashable, Identifiable {
    /// Start of the day, local time.
    public var date: Date
    public var highF: Double?
    public var lowF: Double?
    public var snowIn: Double
    /// 0...1
    public var precipitationChance: Double?
    public var condition: String
    public var symbol: String

    public var id: Date { date }

    public init(date: Date, highF: Double?, lowF: Double?, snowIn: Double, precipitationChance: Double?,
                condition: String, symbol: String) {
        self.date = date
        self.highF = highF
        self.lowF = lowF
        self.snowIn = snowIn
        self.precipitationChance = precipitationChance
        self.condition = condition
        self.symbol = symbol
    }
}

public struct CenterConditions: Sendable {
    public var centerID: String
    public var fetchedAt: Date
    public var trails: [Trail]
    /// The groomer's report or the center's status message, as plain text.
    public var summary: String?
    public var summaryDate: Date?
    /// Snowfall the center itself reported (Nordic Pulse only, when filled in).
    public var reportedSnow24hIn: Double?
    public var reportedDepthIn: Double?
    public var coordinate: Coordinate?
    public var weather: WeatherSummary?
    public var weatherError: String?

    public init(centerID: String, fetchedAt: Date = .now, trails: [Trail]) {
        self.centerID = centerID
        self.fetchedAt = fetchedAt
        self.trails = trails
    }

    public var skiTrails: [Trail] { trails.filter { $0.kind == .ski && $0.countsTowardTotals } }
    public var snowshoeTrails: [Trail] { trails.filter { $0.kind == .snowshoe && $0.countsTowardTotals } }

    /// Share of ski terrain that is open, 0...1. Weighted by length when every
    /// trail has one, otherwise by trail count. Partial trails count as half.
    public var percentOpen: Double? {
        let trails = skiTrails
        guard !trails.isEmpty else { return nil }
        if trails.allSatisfy({ ($0.distanceKm ?? 0) > 0 }) {
            let total = trails.reduce(0) { $0 + ($1.distanceKm ?? 0) }
            let open = trails.reduce(0) { $0 + ($1.distanceKm ?? 0) * $1.status.openWeight }
            return total > 0 ? open / total : nil
        }
        let open = trails.reduce(0) { $0 + $1.status.openWeight }
        return open / Double(trails.count)
    }

    public var kmOpen: Double? {
        let trails = skiTrails.filter { $0.distanceKm != nil }
        guard !trails.isEmpty else { return nil }
        return trails.reduce(0) { $0 + ($1.distanceKm ?? 0) * $1.status.openWeight }
    }

    public var kmTotal: Double? {
        let trails = skiTrails.filter { $0.distanceKm != nil }
        guard !trails.isEmpty else { return nil }
        return trails.reduce(0) { $0 + ($1.distanceKm ?? 0) }
    }

    public var openSkiTrailCount: Int { skiTrails.filter { $0.status == .open || $0.status == .partial }.count }

    public var lastGroomed: Date? { trails.compactMap(\.lastGroomed).max() }

    public func groomedCount(since date: Date) -> Int {
        skiTrails.filter { ($0.lastGroomed ?? .distantPast) >= date }.count
    }

    /// The 24h snowfall to show: the center's own number when it reports one,
    /// otherwise the modeled value.
    public var snow24hIn: Double? { reportedSnow24hIn ?? weather?.snowPast24hIn }
    public var snow24hIsReported: Bool { reportedSnow24hIn != nil }
}

public enum SourceError: LocalizedError {
    case http(Int, URL)
    case missing(String)

    public var errorDescription: String? {
        switch self {
        case .http(let code, let url): "HTTP \(code) from \(url.host() ?? url.absoluteString)"
        case .missing(let what): "Couldn't find \(what) on the page. The site may have changed."
        }
    }
}
