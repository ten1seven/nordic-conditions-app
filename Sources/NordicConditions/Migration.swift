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

    /// Settles the followed list before anything reads it. Must run before `run()`, which marks every
    /// install as migrated. The list used to be saved only once edited, so an install that never edited
    /// it was reading the built-in list each launch. Built-ins are now a different starter set:
    /// - an existing install with no saved list keeps the old Colorado list (and Eldora pinned);
    /// - a new install saves the starter list and opens Add Centers on first launch.
    static func prepareCenters() {
        let defaults = UserDefaults.standard
        guard defaults.data(forKey: Prefs.centers) == nil else { return }
        // Old-domain settings get copied by run(); that install has used the app before too.
        let usedBefore = defaults.object(forKey: Prefs.openHistory) != nil || defaults.bool(forKey: doneKey)
            || UserDefaults(suiteName: oldDomain)?.data(forKey: Prefs.centers) != nil
        if usedBefore {
            if UserDefaults(suiteName: oldDomain)?.data(forKey: Prefs.centers) != nil, !defaults.bool(forKey: doneKey) {
                return  // run() copies the saved list from the old domain.
            }
            save(Centers.colorado, defaults)
            if defaults.string(forKey: Prefs.menubarCenter) == nil { defaults.set("eldora", forKey: Prefs.menubarCenter) }
        } else {
            save(Centers.starter, defaults)
            defaults.set(Centers.defaultFeaturedID, forKey: Prefs.menubarCenter)
            defaults.set(true, forKey: Prefs.showWelcomePicker)
        }
    }

    private static func save(_ centers: [Center], _ defaults: UserDefaults) {
        let sorted = centers.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        if let data = try? JSONEncoder().encode(sorted) { defaults.set(data, forKey: Prefs.centers) }
    }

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
