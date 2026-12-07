import Foundation

/// What the desktop widget shows, written by the app after each refresh and read by the widget
/// extension. The app formats everything, so the widget only lays out text.
public struct WidgetSnapshot: Codable, Sendable {
    /// Team-ID-prefixed so it needs no registration or provisioning profile on macOS.
    public static let appGroup = "7G49Y875S8.com.jeremyfields.NordicConditions"
    public static let widgetKind = "NordicConditionsWidget"
    /// While it runs, the app rewrites the snapshot at least this often, even when nothing changed.
    public static let heartbeat: TimeInterval = 3600
    /// Older than this, the app has most likely been quit (or the Mac was asleep) and the widget says so.
    public static let staleAfter: TimeInterval = 3 * 3600

    public var updatedAt: Date
    /// The menubar center, shown by the small and medium widgets.
    public var featuredID: String?
    public var centers: [Entry]

    public init(updatedAt: Date, featuredID: String?, centers: [Entry]) {
        self.updatedAt = updatedAt
        self.featuredID = featuredID
        self.centers = centers
    }

    public var featured: Entry? { centers.first { $0.id == featuredID } ?? centers.first }

    public var staleDate: Date { updatedAt.addingTimeInterval(Self.staleAfter) }
    public func isStale(at date: Date) -> Bool { date >= staleDate }

    public struct Entry: Codable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var shortName: String
        public var location: String
        /// 0...1, nil when unknown.
        public var percentOpen: Double?
        /// "64%" or "–".
        public var openText: String
        /// "12 of 40 km", when trail lengths are known.
        public var kmText: String?
        /// "Open · groomed 7:10 AM".
        public var status: String
        public var isOpen: Bool
        public var failed: Bool
        public var change: Change?
        /// `"3″"`.
        public var snowText: String
        /// "modeled", "reported", "since 5:00 AM".
        public var snowDetail: String
        /// "28°".
        public var tempText: String?
        public var condition: String?
        public var symbol: String?
        public var days: [Day]
        public var alert: Alert?
        /// Apple requires its attribution wherever WeatherKit data appears.
        public var weatherIsWeatherKit: Bool

        public init(id: String, name: String, shortName: String, location: String, percentOpen: Double?,
                    openText: String, kmText: String?, status: String, isOpen: Bool, failed: Bool,
                    change: Change?, snowText: String, snowDetail: String, tempText: String?,
                    condition: String?, symbol: String?, days: [Day], alert: Alert?, weatherIsWeatherKit: Bool) {
            self.id = id
            self.name = name
            self.shortName = shortName
            self.location = location
            self.percentOpen = percentOpen
            self.openText = openText
            self.kmText = kmText
            self.status = status
            self.isOpen = isOpen
            self.failed = failed
            self.change = change
            self.snowText = snowText
            self.snowDetail = snowDetail
            self.tempText = tempText
            self.condition = condition
            self.symbol = symbol
            self.days = days
            self.alert = alert
            self.weatherIsWeatherKit = weatherIsWeatherKit
        }
    }

    public struct Change: Codable, Sendable {
        public enum Direction: String, Codable, Sendable { case up, down, same }
        public var direction: Direction
        /// "1.2 km" or "4 pts", unsigned.
        public var amount: String
        /// "Up 1.2 km since yesterday".
        public var sentence: String

        public init(direction: Direction, amount: String, sentence: String) {
            self.direction = direction
            self.amount = amount
            self.sentence = sentence
        }
    }

    public struct Day: Codable, Sendable, Identifiable {
        public var id: Date { date }
        public var date: Date
        /// "Today", "Sat".
        public var weekday: String
        public var symbol: String
        public var high: String
        public var low: String
        /// `"2″"`, only when snow is expected.
        public var snow: String?

        public init(date: Date, weekday: String, symbol: String, high: String, low: String, snow: String?) {
            self.date = date
            self.weekday = weekday
            self.symbol = symbol
            self.high = high
            self.low = low
            self.snow = snow
        }
    }

    public struct Alert: Codable, Sendable {
        public var title: String
        /// More than one alert in effect.
        public var count: Int

        public init(title: String, count: Int) {
            self.title = title
            self.count = count
        }
    }

    // MARK: - Storage

    public static var fileURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appending(path: "widget-snapshot.json")
    }

    public static func load() -> WidgetSnapshot? {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(WidgetSnapshot.self, from: data)
    }

    public func save() throws {
        guard let url = Self.fileURL else { return }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.encoder.encode(self).write(to: url, options: .atomic)
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
