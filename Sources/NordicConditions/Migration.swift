import NordicCore
import Foundation

/// One-time carry-over of settings from the app's original bundle id (`local.nordic-conditions`),
/// which changed so the app could be signed for WeatherKit. Settings live under the bundle id.
enum Migration {
    private static let oldDomain = "local.nordic-conditions"
    private static let doneKey = "migratedFromLocalDomain"
    private static let keys = [
        Prefs.centers, Prefs.openHistory, Prefs.menubarCenter, Prefs.showName, Prefs.showOpen,
        Prefs.showSnow, Prefs.showChange,
    ]

    static func run() {
        let defaults = UserDefaults.standard
        guard Bundle.main.bundleIdentifier != oldDomain, !defaults.bool(forKey: doneKey),
              let old = UserDefaults(suiteName: oldDomain) else { return }
        for key in keys where defaults.object(forKey: key) == nil {
            if let value = old.object(forKey: key) { defaults.set(value, forKey: key) }
        }
        defaults.set(true, forKey: doneKey)
    }

    /// The first migration copied the old history only when there was none, and the new copy then overwrote
    /// today's reading. Merge the old entries back in as each day's first reading.
    static func mergeOldHistory() {
        let defaults = UserDefaults.standard
        let key = "mergedOldOpenHistory"
        guard Bundle.main.bundleIdentifier != oldDomain, !defaults.bool(forKey: key) else { return }
        defaults.set(true, forKey: key)
        guard let oldData = UserDefaults(suiteName: oldDomain)?.data(forKey: Prefs.openHistory),
              let old = try? JSONDecoder().decode(OpenHistory.self, from: oldData) else { return }
        var history = defaults.data(forKey: Prefs.openHistory)
            .flatMap { try? JSONDecoder().decode(OpenHistory.self, from: $0) } ?? OpenHistory()
        history.adoptFirstReadings(from: old)
        if let data = try? JSONEncoder().encode(history) { defaults.set(data, forKey: Prefs.openHistory) }
    }
}
