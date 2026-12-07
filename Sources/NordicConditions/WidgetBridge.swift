import Foundation
import NordicCore
import WidgetKit

/// Hands the desktop widget a formatted copy of the store's data through the shared App Group container.
@MainActor
enum WidgetBridge {
    /// Builds without the widget (ad-hoc, unsigned) have no App Group entitlement, and touching the
    /// group container there would prompt for access to other apps' data.
    static let isAvailable: Bool = {
        guard let plugins = Bundle.main.builtInPlugInsURL else { return false }
        return FileManager.default.fileExists(atPath: plugins.appending(path: "NordicWidget.appex").path)
    }()

    private static var lastWritten: Data?
    private static var lastWriteDate = Date.distantPast

    /// Called after every refresh and on the app's minute tick. Writes when the data changed, and at least
    /// every `WidgetSnapshot.heartbeat` otherwise, so `updatedAt` tells the widget the app is still running.
    static func publish(_ store: ConditionsStore) {
        guard isAvailable else { return }
        let featuredID = UserDefaults.standard.string(forKey: Prefs.menubarCenter) ?? Centers.defaultFeaturedID
        let entries = store.centers.map { entry(for: $0, state: store.states[$0.id]) }
        // Skip unchanged data so WidgetKit's reload budget goes on real changes and the heartbeat.
        let fingerprint = try? JSONEncoder().encode(Fingerprint(featuredID: featuredID, centers: entries))
        guard fingerprint != lastWritten || lastWriteDate < .now.addingTimeInterval(-WidgetSnapshot.heartbeat) else { return }
        do {
            try WidgetSnapshot(updatedAt: .now, featuredID: featuredID, centers: entries).save()
            lastWritten = fingerprint
            lastWriteDate = .now
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.widgetKind)
        } catch {
            NSLog("Nordic Conditions: couldn't write widget snapshot: \(error.localizedDescription)")
        }
    }

    private struct Fingerprint: Encodable {
        var featuredID: String
        var centers: [WidgetSnapshot.Entry]
    }

    private static func entry(for center: Center, state: CenterState?) -> WidgetSnapshot.Entry {
        let c = state?.conditions
        let weather = c?.weather
        var kmText: String?
        if let open = c?.kmOpen, let total = c?.kmTotal {
            kmText = "\(Fmt.km(open).replacingOccurrences(of: " km", with: "")) of \(Fmt.km(total))"
        }
        let change = state?.change.map { change in
            WidgetSnapshot.Change(direction: .init(change.direction), amount: Fmt.changeAmount(change),
                                  sentence: Fmt.changeSentence(change))
        }
        let alerts = (weather?.alerts ?? []).sorted { $0.severity > $1.severity }
        let days = (weather?.daily ?? []).prefix(5).map { day in
            WidgetSnapshot.Day(date: day.date, weekday: Fmt.weekday(day.date), symbol: day.symbol,
                               high: Fmt.degrees(day.highF), low: Fmt.degrees(day.lowF),
                               snow: day.snowIn >= 0.05 ? Fmt.inches(day.snowIn).inchMark : nil)
        }
        return WidgetSnapshot.Entry(
            id: center.id, name: center.name, shortName: center.shortName, location: center.location,
            percentOpen: c?.percentOpen, openText: Fmt.percent(c?.percentOpen), kmText: kmText,
            status: CenterLine.text(state), isOpen: (c?.openSkiTrailCount ?? 0) > 0,
            failed: c == nil && state?.error != nil, change: change,
            snowText: Fmt.inches(c?.snow24hIn).inchMark, snowDetail: c.map(Fmt.snowSourceShort) ?? "",
            tempText: (weather?.current?.temperatureF ?? weather?.temperatureF).map { Fmt.degrees($0) },
            condition: weather?.current?.condition, symbol: weather?.current?.symbol ?? weather?.daily.first?.symbol,
            days: Array(days), alert: alerts.first.map { .init(title: $0.title, count: alerts.count) },
            weatherIsWeatherKit: weather?.isWeatherKit ?? false)
    }
}

private extension WidgetSnapshot.Change.Direction {
    init(_ direction: OpenChange.Direction) {
        switch direction {
        case .up: self = .up
        case .down: self = .down
        case .same: self = .same
        }
    }
}

private extension String {
    /// The menubar's double prime instead of a straight quote.
    var inchMark: String { replacingOccurrences(of: "\"", with: "″") }
}
