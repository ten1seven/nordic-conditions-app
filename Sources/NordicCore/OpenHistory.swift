import Foundation

/// How much terrain each center had open on recent days, so we can show the change since yesterday.
///
/// None of the sources publish history, so the app keeps its own: one entry per center per day,
/// overwritten with each refresh, so a day's entry is the last reading taken that day.
public struct OpenHistory: Codable, Sendable, Equatable {
    public struct Day: Codable, Sendable, Equatable {
        /// Local calendar day, "yyyy-MM-dd".
        public var day: String
        /// The day's latest reading.
        public var percentOpen: Double?
        public var kmOpen: Double?
        /// The day's first reading, for "since this morning" when there's no earlier day on record.
        public var firstPercentOpen: Double?
        public var firstKmOpen: Double?
        /// When the first reading was taken; nil for readings carried over without a time.
        public var firstAt: Date?
    }

    /// Center id → days, oldest first.
    public private(set) var days: [String: [Day]] = [:]
    /// Days kept per center.
    static let keep = 14

    public init() {}

    public mutating func record(_ conditions: CenterConditions, at date: Date = .now, calendar: Calendar = .current) {
        let key = Self.key(date, calendar)
        let existing = days[conditions.centerID]?.first { $0.day == key }
        var entry = Day(day: key, percentOpen: conditions.percentOpen, kmOpen: conditions.kmOpen,
                        firstPercentOpen: conditions.percentOpen, firstKmOpen: conditions.kmOpen, firstAt: date)
        if let existing {
            // Keep the day's first reading. Entries saved before first readings existed use their own values.
            let hasFirst = existing.firstPercentOpen != nil || existing.firstKmOpen != nil
            entry.firstPercentOpen = hasFirst ? existing.firstPercentOpen : existing.percentOpen
            entry.firstKmOpen = hasFirst ? existing.firstKmOpen : existing.kmOpen
            entry.firstAt = hasFirst ? existing.firstAt : nil
        }
        var list = days[conditions.centerID, default: []].filter { $0.day != entry.day }
        list.append(entry)
        list.sort { $0.day < $1.day }
        days[conditions.centerID] = Array(list.suffix(Self.keep))
    }

    /// The change from the latest earlier day on record (normally yesterday) to `conditions`. With no
    /// earlier day yet, the change since the first reading today, so a center that closes the day
    /// tracking starts still shows it.
    public func change(for conditions: CenterConditions, at date: Date = .now, calendar: Calendar = .current) -> OpenChange? {
        let today = Self.key(date, calendar)
        let list = days[conditions.centerID] ?? []
        if let previous = list.last(where: { $0.day < today }) {
            let since = Self.formatter(calendar).date(from: previous.day) ?? date
            return Self.change(from: previous.kmOpen, previous.percentOpen, to: conditions, since: since, sinceIsDay: true)
        }
        if let todays = list.first(where: { $0.day == today }) {
            return Self.change(from: todays.firstKmOpen ?? todays.kmOpen, todays.firstPercentOpen ?? todays.percentOpen,
                               to: conditions, since: todays.firstAt ?? calendar.startOfDay(for: date),
                               sinceIsDay: todays.firstAt == nil)
        }
        return nil
    }

    private static func change(from km: Double?, _ percent: Double?, to conditions: CenterConditions,
                               since: Date, sinceIsDay: Bool) -> OpenChange? {
        if let now = conditions.kmOpen, let then = km {
            return OpenChange(amount: now - then, unit: .km, since: since, sinceIsDay: sinceIsDay)
        }
        if let now = conditions.percentOpen, let then = percent {
            return OpenChange(amount: (now - then) * 100, unit: .percentPoints, since: since, sinceIsDay: sinceIsDay)
        }
        return nil
    }

    /// Carries over readings from another history (e.g. one saved under the app's old bundle id) as the
    /// first reading of the same day, where this history's entry for that day doesn't have one yet.
    public mutating func adoptFirstReadings(from earlier: OpenHistory) {
        for (center, earlierDays) in earlier.days {
            guard var list = days[center] else { days[center] = earlierDays; continue }
            for old in earlierDays {
                guard let i = list.firstIndex(where: { $0.day == old.day }) else { list.append(old); continue }
                // Take the other reading if this day has no timed first reading, or the other one is earlier.
                let isEarlier = list[i].firstAt.map { current in old.firstAt.map { $0 < current } ?? false } ?? true
                if isEarlier {
                    list[i].firstKmOpen = old.firstKmOpen ?? old.kmOpen
                    list[i].firstPercentOpen = old.firstPercentOpen ?? old.percentOpen
                    list[i].firstAt = old.firstAt
                }
            }
            days[center] = Array(list.sorted { $0.day < $1.day }.suffix(Self.keep))
        }
    }

    /// Drops centers no longer followed.
    public mutating func keepOnly(_ centerIDs: Set<String>) {
        days = days.filter { centerIDs.contains($0.key) }
    }

    static func key(_ date: Date, _ calendar: Calendar) -> String { formatter(calendar).string(from: date) }

    private static func formatter(_ calendar: Calendar) -> DateFormatter {
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }
}

/// The change in open terrain since an earlier day: km when the center publishes trail lengths,
/// otherwise percentage points.
public struct OpenChange: Sendable, Equatable {
    public enum Unit: Sendable { case km, percentPoints }
    public enum Direction: Sendable { case up, down, same }

    public var amount: Double
    public var unit: Unit
    /// The day compared against (`sinceIsDay`), or the time of today's first reading.
    public var since: Date
    public var sinceIsDay: Bool

    public init(amount: Double, unit: Unit, since: Date, sinceIsDay: Bool = true) {
        self.amount = amount
        self.unit = unit
        self.since = since
        self.sinceIsDay = sinceIsDay
    }

    public var direction: Direction {
        // Ignore rounding noise: under 0.05 km or half a percentage point.
        let threshold = unit == .km ? 0.05 : 0.5
        if amount >= threshold { return .up }
        if amount <= -threshold { return .down }
        return .same
    }
}
